#!/bin/bash
# Repack a boot image for the SM-X810 from the freshly built GKI Image.
# Does NOT touch any device.
set -euo pipefail

BASE=${BASE:-$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)}
IMG=${IMG:-$BASE/out/gki/Image}
OUT=${OUT:-$BASE/out/boot}
BOOT_PART_SIZE=100663296   # 96 MiB, matches the stock boot partition
PAGESIZE=4096

[ -f "$IMG" ] || { echo "missing kernel Image: $IMG" >&2; exit 1; }
mkdir -p "$OUT"

# Android boot image v4: kernel only, no ramdisk, no cmdline (same as stock).
python3 -I "$BASE/scripts/mkbootimg.py" \
  --kernel "$IMG" \
  --header_version 4 \
  --os_version 13.0.0 \
  --os_patch_level 2026-09 \
  -o "$OUT/new-boot.img"

# Samsung ABL images carry this 16-byte marker right after the kernel.
printf 'SEANDROIDENFORCE' >> "$OUT/new-boot.img"

# Align the end to a page.
SIZE=$(stat -c %s "$OUT/new-boot.img")
PAD=$(( (PAGESIZE - SIZE % PAGESIZE) % PAGESIZE ))
[ "$PAD" -eq 0 ] || truncate -s $((SIZE + PAD)) "$OUT/new-boot.img"

# Variant with an AVB footer (algorithm NONE). The device's vbmeta has
# verification disabled (flags=3), so this footer is informational; it makes
# the image structurally closer to stock. avbtool pads it to partition size.
cp "$OUT/new-boot.img" "$OUT/new-boot-avb-none.img"
SALT=$(sha256sum "$OUT/new-boot.img" | cut -d' ' -f1)
python3 -I "$BASE/scripts/avbtool" add_hash_footer \
  --image "$OUT/new-boot-avb-none.img" \
  --partition_name boot \
  --partition_size "$BOOT_PART_SIZE" \
  --salt "$SALT"

# Pad the plain image to the full partition size.
truncate -s "$BOOT_PART_SIZE" "$OUT/new-boot.img"

# Odin package (AP) built from the padded image.
TAR="$OUT/new-boot.tar"
tar -C "$OUT" -cf "$TAR" new-boot.img
md5sum -t "$TAR" >> "$TAR"
mv "$TAR" "$OUT/new-boot.tar.md5"

(cd "$OUT" && sha256sum new-boot.img new-boot-avb-none.img new-boot.tar.md5 > SHA256SUMS)
echo "=== boot images ready in $OUT ==="
ls -lh "$OUT"
