#!/bin/bash
# Host-side Aegis pipeline: ABI verification, boot repack, Odin/TWRP packages,
# SUSFS module zip and delivery folder. Run after the kernel build and after
# scripts/build-susfs-lkm.sh has produced out/aegis-gki/susfs_guard_lkm.ko.
#
# Nothing here touches the tablet.
set -euo pipefail

BASE=${BASE:-$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)}
SRC=${SRC:-$BASE/src/src-kernel-1/kernel_platform-ksunext}
OUT=${OUT:-$BASE/out/aegis-gki}
BOOT_OUT=${BOOT_OUT:-$BASE/out/boot-aegis}
ODIN_OUT=${ODIN_OUT:-$BASE/out/odin-aegis}
TWRP_OUT=${TWRP_OUT:-$BASE/out/twrp-aegis}
MODULE_OUT=${MODULE_OUT:-$BASE/out/ksu-module-aegis-susfs}
DEST=${DEST:-$BASE/entregas/X810-Aegis}
APK=${APK:-$BASE/src/upstream-ksunext-apk/KernelSU_Next_v3.4.2_33355-release.apk}
NAME=${NAME:-Aegis-KernelSU-Next-Droidspaces-SM-X810-EZI2}
MODULE_NAME=${MODULE_NAME:-Aegis-SUSFS-LKM-v2.3.0}
KERNEL_LABEL=${KERNEL_LABEL:-Aegis (KernelSU-Next + Droidspaces) kernel - SM-X810 (gts9pwifi)}
ROOT_LABEL=${ROOT_LABEL:-KernelSU-Next v3.4.2 + Aegis (CAKE/TCP/NFS/9p)}
README_TITLE=${README_TITLE:-Aegis (KernelSU-Next + Droidspaces) para Galaxy Tab S9+ SM-X810 (gts9pwifi)}

[ -f "$OUT/Image" ] || { echo "missing $OUT/Image" >&2; exit 1; }
[ -f "$OUT/Module.symvers" ] || { echo "missing $OUT/Module.symvers" >&2; exit 1; }
[ -f "$OUT/susfs_guard_lkm.ko" ] || { echo "missing $OUT/susfs_guard_lkm.ko (run build-susfs-lkm.sh)" >&2; exit 1; }

echo "=== 1/7 ABI verification ==="
OUT="$OUT" SRC="$SRC" "$BASE/scripts/verify-build.sh" | tee "$OUT/verify.log"

echo "=== 2/7 exported-symbol diff (base: out/gki) ==="
python3 -I "$BASE/scripts/diff-symvers.py" \
    "$BASE/out/gki/Module.symvers" "$OUT/Module.symvers" | tee "$OUT/symvers-diff.log"
grep -Eq 'changed CRC/export[[:space:]]*:[[:space:]]*0' "$OUT/symvers-diff.log"
grep -Eq 'removed[[:space:]]*:[[:space:]]*0' "$OUT/symvers-diff.log"

echo "=== 3/7 manager APK certificate ==="
python3 -I "$BASE/scripts/verify-manager-apk.py" "$APK" | tee "$OUT/manager-apk-verify.log"

echo "=== 4/7 boot repack + structural verification ==="
IMG="$OUT/Image" OUT="$BOOT_OUT" "$BASE/scripts/repack-boot.sh"
python3 -I "$BASE/scripts/verify-boot-image.py" \
    "$BOOT_OUT/new-boot-avb-none.img" "$OUT/Image" | tee "$OUT/boot-verify.log"

echo "=== 5/7 Odin package ==="
SRC="$BOOT_OUT/new-boot-avb-none.img" OUT="$ODIN_OUT" NAME="$NAME" \
    "$BASE/scripts/repack-ksunext-ds-odin.sh"

echo "=== 6/7 TWRP package ==="
BOOT="$BOOT_OUT/new-boot-avb-none.img" OUT="$TWRP_OUT" \
    NAME="$NAME-TWRP" \
    KERNEL_LABEL="$KERNEL_LABEL" \
    ROOT_LABEL="$ROOT_LABEL" \
    README_TITLE="$README_TITLE" \
    "$BASE/scripts/repack-ksunext-ds-twrp.sh"

echo "=== 7/7 SUSFS KernelSU module zip ==="
KO="$OUT/susfs_guard_lkm.ko" OUT="$MODULE_OUT" NAME="$MODULE_NAME" \
    "$BASE/scripts/make-susfs-module-zip.sh"

echo "=== delivery folder: $DEST ==="
mkdir -p "$DEST/docs/evidencia"
cp "$ODIN_OUT/$NAME-Odin.tar.md5" "$DEST/"
cp "$TWRP_OUT/$NAME-TWRP.zip" "$DEST/"
cp "$BOOT_OUT/new-boot-avb-none.img" "$DEST/boot-aegis-EZI2.img"
cp "$MODULE_OUT/$MODULE_NAME.zip" "$DEST/"
cp "$OUT/susfs_guard_lkm.ko" "$DEST/"
cp "$APK" "$DEST/KernelSU_Next_v3.4.2_33355-release.apk"

PREV=$BASE/entregas/X810-KernelSU-Next-Droidspaces
if [ -f "$PREV/Rollback-boot-stock-EZI2-Odin.tar.md5" ]; then
    cp "$PREV/Rollback-boot-stock-EZI2-Odin.tar.md5" "$DEST/"
    cp "$PREV/boot-stock-EZI2.img" "$DEST/"
fi

cp "$OUT/build.log" "$OUT/verify.log" "$OUT/symvers-diff.log" \
   "$OUT/config-diff.log" "$OUT/manager-apk-verify.log" "$OUT/boot-verify.log" \
   "$DEST/docs/evidencia/" 2>/dev/null || true
cp "$OUT/susfs-lkm-build.log" "$DEST/docs/evidencia/" 2>/dev/null || true

(cd "$DEST" && find . -maxdepth 1 -type f ! -name SHA256SUMS -printf '%f\n' \
    | sort | xargs -r sha256sum > SHA256SUMS)
echo "=== Aegis packages ready in $DEST ==="
ls -lh "$DEST"
