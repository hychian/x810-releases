#!/bin/bash
# Publica una build de LineageOS (gts9pwifi) como Release de GitHub y actualiza el
# JSON que lee el Updater (lineage.updater.uri ->
#   https://raw.githubusercontent.com/hychian/x810-releases/main/updater/gts9pwifi.json).
#
#   tools/publish-lineage.sh <OUT> [notas.md]
#     <OUT>     out/target/product/gts9pwifi del árbol ya compilado
#     notas.md  opcional: cuerpo del Release
#
# Requiere gh autenticado con permiso de escritura en hychian/x810-releases y
# estar en la rama main de este repo (el Updater lee el JSON de main).
# DRY_RUN=1 prepara el JSON sin subir nada.
set -euo pipefail

REPO="${REPO:-hychian/x810-releases}"
DEVICE=gts9pwifi
KEEP="${KEEP:-5}"   # builds que quedan en el JSON
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
JSON="$ROOT/updater/$DEVICE.json"
OUT="$(cd "${1:?ruta a out/target/product/$DEVICE}" && pwd)"
NOTES="${2:-}"

die() { echo "ERROR: $*" >&2; exit 1; }
# En LineageOS 24 las ro.lineage.* están en product/etc/build.prop, no en system.
prop() {
  { grep -h -m1 "^$1=" "$OUT/system/build.prop" "$OUT/product/etc/build.prop" \
      "$OUT/system_ext/etc/build.prop" 2>/dev/null || true; } | head -1 | cut -d= -f2-
}

[ -f "$OUT/system/build.prop" ] || die "no hay $OUT/system/build.prop"
ZIP="$(ls -t "$OUT"/lineage-*-"$DEVICE".zip 2>/dev/null | head -1)"
[ -n "$ZIP" ] || die "no hay lineage-*-$DEVICE.zip en $OUT"
NAME="$(basename "$ZIP")"

DATETIME="$(prop ro.build.date.utc)"
VERSION="$(prop ro.lineage.build.version)"
SDK="$(prop ro.build.version.sdk)"
PATCH="$(prop ro.build.version.security_patch)"
TYPE="$(prop ro.lineage.releasetype | tr '[:upper:]' '[:lower:]')"
for v in DATETIME VERSION SDK PATCH TYPE; do [ -n "${!v}" ] || die "falta $v en build.prop"; done
# el zip debe ser el de este build.prop
# (±1 día: la fecha del nombre y ro.build.date.utc se toman en momentos distintos)
DATE="$(echo "$NAME" | grep -oE -- '-[0-9]{8}-' | tr -d -)" || die "$NAME no lleva fecha"
ok=; for d in -1 0 1; do [ "$(date -u -d "@$((DATETIME + d*86400))" +%Y%m%d)" = "$DATE" ] && ok=1; done
[ -n "$ok" ] || die "$NAME no es del build de $(date -u -d "@$DATETIME" +%F) (build.prop); ¿zip viejo?"

SIZE="$(stat -c %s "$ZIP")"
[ "$SIZE" -lt 2147483648 ] || die "$NAME pasa de 2 GiB, límite de un asset de GitHub"
SHA256="$(sha256sum "$ZIP" | cut -d' ' -f1)"
TAG="lineage-$VERSION-$DATE"
URL="https://github.com/$REPO/releases/download/$TAG/$NAME"

echo "== $NAME ($SIZE bytes, sdk $SDK, parche $PATCH, $TYPE) -> $TAG"

if [ -z "${DRY_RUN:-}" ]; then
  [ "$(git -C "$ROOT" branch --show-current)" = main ] || die "cambia $ROOT a la rama main"
  git -C "$ROOT" pull -q --ff-only
  # firma: avisar si el zip sale firmado con test-keys
  if unzip -p "$ZIP" META-INF/com/android/metadata 2>/dev/null | grep -q 'test-keys'; then
    echo "AVISO: la build se firmó con test-keys (¿faltan tus claves en vendor/lineage-priv/keys?)" >&2
  fi
  echo "$SHA256  $NAME" > "$OUT/$NAME.sha256sum"
  if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
    gh release upload "$TAG" "$ZIP" "$OUT/$NAME.sha256sum" --repo "$REPO" --clobber
  else
    nf="$(mktemp)"; trap 'rm -f "$nf"' EXIT
    if [ -n "$NOTES" ]; then cp "$NOTES" "$nf"; else
      printf 'Unofficial LineageOS %s for the Galaxy Tab S9+ Wi-Fi (SM-X810).\n\nSecurity patch: %s\nSHA-256: `%s`\n' "$VERSION" "$PATCH" "$SHA256" > "$nf"
    fi
    gh release create "$TAG" "$ZIP" "$OUT/$NAME.sha256sum" --repo "$REPO" \
      --title "LineageOS $VERSION for SM-X810 — $DATE" --notes-file "$nf"
  fi
fi

mkdir -p "$(dirname "$JSON")"
python3 - "$JSON" "$KEEP" <<PY
import json, os, sys
path, keep = sys.argv[1], int(sys.argv[2])
entry = {
    "datetime": $DATETIME,
    "type": "$TYPE",
    "version": "$VERSION",
    "files": [{
        "filename": "$NAME",
        "os_patch_level": "$PATCH",
        "os_sdk_level": $SDK,
        "sha256": "$SHA256",
        "size": $SIZE,
        "url": "$URL",
    }],
}
builds = json.load(open(path)) if os.path.exists(path) else []
builds = [b for b in builds if b["files"][0]["filename"] != entry["files"][0]["filename"]]
builds = sorted([entry] + builds, key=lambda b: b["datetime"], reverse=True)[:keep]
json.dump(builds, open(path, "w"), indent=2)
open(path, "a").write("\n")
PY
echo "== $JSON actualizado ($(python3 -c "import json;print(len(json.load(open('$JSON'))))" ) builds)"

if [ -z "${DRY_RUN:-}" ]; then
  git -C "$ROOT" add "updater/$DEVICE.json"
  git -C "$ROOT" commit -q -m "updater: $NAME"
  git -C "$ROOT" push -q origin main
  echo "Publicado. El Updater de la tablet lo verá en «Buscar actualizaciones»."
fi
