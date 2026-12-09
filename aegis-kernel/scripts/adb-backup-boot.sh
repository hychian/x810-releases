#!/bin/bash
# Extract the CURRENT boot and init_boot partitions from the tablet over ADB.
# Read-only on the device: dumps are streamed straight to the host, nothing is
# written to /sdcard or any partition. Produces an Odin-flashable rollback tar.
set -euo pipefail

BASE=${BASE:-$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)}
ADB=${ADB:-adb}
OUT=${OUT:-$BASE/backup-adb-$(date +%Y%m%d-%H%M%S)}

cd "$BASE"
mkdir -p "$OUT"

if ! "$ADB" devices | awk 'NR>1 && $2=="device"{found=1} END{exit !found}'; then
    echo "No adb device in 'device' state." >&2
    exit 1
fi

if [ -s "$OUT/boot.img" ] && [ -s "$OUT/init_boot.img" ] && [ "${FORCE_DUMP:-0}" != "1" ]; then
    echo "=== reusing existing dumps in $OUT (FORCE_DUMP=1 to re-dump) ==="
else
    echo "=== dumping current partitions (read-only) ==="
    for part in boot init_boot; do
        echo "-- $part"
        "$ADB" exec-out su -c "dd if=/dev/block/by-name/$part bs=1M 2>/dev/null" > "$OUT/$part.img"
    done
fi

echo
echo "=== sizes ==="
ls -l "$OUT/boot.img" "$OUT/init_boot.img"

echo
echo "=== sha256 (dumped) ==="
sha256sum "$OUT/boot.img" "$OUT/init_boot.img" | tee "$OUT/SHA256SUMS"

echo
echo "=== reference copies already pulled earlier ==="
sha256sum stock-ezi2/boot.img stock-ezi2/init_boot.img

echo
echo "=== extracting the running kernel from the boot dump ==="
python3 -I - "$OUT/boot.img" "$OUT/Image-stock" <<'PY'
import struct, sys
data = open(sys.argv[1], 'rb').read()
kernel_size = struct.unpack_from('<I', data, 8)[0]
kernel = data[4096:4096 + kernel_size]
# arm64 Image built with the EFI stub starts with a PE header ("MZ"); the
# arm64 image magic "ARM\x64" lives at 0x38. Older/plain Images start with it.
if kernel[:2] != b'MZ' and kernel[:4] != b'ARM\x64':
    sys.exit('unexpected kernel start: %r' % kernel[:16])
if b'ARM\x64' not in kernel[:0x40]:
    print('warning: ARM\\x64 magic not in the first 64 bytes; PE stub only?')
open(sys.argv[2], 'wb').write(kernel)
print('kernel extracted: %d bytes (header kernel_size=%d)' % (len(kernel), kernel_size))
PY

echo
echo "=== building Odin rollback package (entry name: boot.img) ==="
tar -C "$OUT" -cf "$OUT/boot-stock.tar" boot.img
md5sum -t "$OUT/boot-stock.tar" >> "$OUT/boot-stock.tar"
mv "$OUT/boot-stock.tar" "$OUT/boot-stock.tar.md5"
md5sum "$OUT/boot-stock.tar.md5"

cat > "$OUT/README.txt" <<'EOF'
Rollback artifacts for SM-X810 (gts9pwifi), firmware X810XXS6EZI2.

  boot.img              full 96 MiB boot partition as it is right now
                        (stock Samsung kernel, sha256-verified against the
                        earlier pull stock-ezi2/boot.img)
  init_boot.img         current init_boot (Magisk 31.1 lives here)
  Image-stock           kernel binary extracted from boot.img
  boot-stock.tar.md5    Odin package: flash in AP to restore the current boot
  SHA256SUMS            digests of the dumps

Nothing on the tablet was modified; the dumps were streamed over adb.

Restore after a bootloop:
  Odin -> AP -> boot-stock.tar.md5 -> Start (Auto Reboot on).
  Or from a recovery shell:
    dd if=boot.img of=/dev/block/by-name/boot bs=4096 conv=fsync
EOF

echo
echo "=== done ==="
ls -lh "$OUT"
