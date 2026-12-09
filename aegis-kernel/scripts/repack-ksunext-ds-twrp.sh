#!/bin/bash
# Build a TWRP-flashable zip for the KernelSU-Next + Droidspaces kernel,
# reusing the previous package's installer (update-binary) with the new
# payload hash and labels. Host-side only; no device access.
set -euo pipefail

BASE=${BASE:-$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)}
BOOT=${BOOT:-$BASE/out/boot-ksunext-ds/new-boot-avb-none.img}
TEMPLATE=${TEMPLATE:-$BASE/out/twrp-pkg/KernelSU-SM-X810-EZI2-v3.3.1-TWRP.zip}
OUT=${OUT:-$BASE/out/twrp-ksunext-ds}
NAME=${NAME:-KernelSU-Next-Droidspaces-SM-X810-EZI2-v3.4.2-TWRP}
KERNEL_LABEL=${KERNEL_LABEL:-KernelSU-Next + Droidspaces kernel - SM-X810 (gts9pwifi)}
ROOT_LABEL=${ROOT_LABEL:-KernelSU-Next v3.4.2 (built-in)}
README_TITLE=${README_TITLE:-KernelSU-Next + Droidspaces para Galaxy Tab S9+ SM-X810 (gts9pwifi)}

[ -f "$BOOT" ] || { echo "missing $BOOT" >&2; exit 1; }
[ -f "$TEMPLATE" ] || { echo "missing $TEMPLATE" >&2; exit 1; }

SHA=$(sha256sum "$BOOT" | cut -d' ' -f1)
mkdir -p "$OUT"
WORK=$OUT/work
rm -rf "$WORK"
mkdir -p "$WORK"
unzip -oq "$TEMPLATE" -d "$WORK"

cp "$BOOT" "$WORK/boot.img"

python3 -I - "$WORK/META-INF/com/google/android/update-binary" "$SHA" \
    "$KERNEL_LABEL" "$ROOT_LABEL" <<'PY'
import re
import sys
path, sha, kernel_label, root_label = sys.argv[1:5]
text = open(path).read()
text, n = re.subn(r'EXPECT_SHA=[0-9a-f]{64}', 'EXPECT_SHA=' + sha, text)
assert n == 1, f'EXPECT_SHA replacements: {n}'
text = text.replace('KernelSU kernel - SM-X810 (gts9pwifi)', kernel_label)
text = text.replace('KernelSU v3.3.1 (built-in, kprobe)', root_label)
text = text.replace('KernelSU kernel for Galaxy Tab S9+', 'Aegis kernel for Galaxy Tab S9+')
text = text.replace('Install the KernelSU manager APK (v3.3.1) to get root.',
                    'Install the KernelSU Next manager APK (v3.4.2) to get root.')
text = text.replace('ksu-boot-backup', 'ksunext-boot-backup')
open(path, 'w').write(text)
PY

cat > "$WORK/README.txt" <<EOF
$README_TITLE
===================================================================
Firmware X810XXS6EZI2 — kernel 5.15.189-android13-8-33413632-abX810XXS6EZI2

Paquete flashable por recovery (TWRP). Requiere bootloader desbloqueado.
Escribe una imagen boot completa (kernel + SEANDROIDENFORCE + AVB NONE) en
/dev/block/by-name/boot, tras respaldar la actual en /sdcard.

boot.img: 100663296 bytes
sha256:   $SHA

El backup del boot actual se guarda como
/sdcard/ksunext-boot-backup-<fecha>.img. La escritura se relee y se verifica
por sha256 antes de dar el flash por bueno.
No toca init_boot: Magisk 31.1 sigue intacto.
EOF

(cd "$WORK" && zip -qr "../$NAME.zip" META-INF boot.img README.txt)
rm -rf "$WORK"

(cd "$OUT" && sha256sum "$NAME.zip" > SHA256SUMS)
echo "=== TWRP package ready in $OUT ==="
unzip -l "$OUT/$NAME.zip"
cat "$OUT/SHA256SUMS"
