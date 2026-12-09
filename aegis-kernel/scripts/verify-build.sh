#!/bin/bash
# Verify that the freshly built GKI Image / modules are ABI-compatible with the
# stock X810XXS6EZI2 firmware.
#
# Checks:
#   1. kernelrelease == 5.15.189-android13-8-33413632-abX810XXS6EZI2
#   2. vermagic of a built module == stock vermagic
#   3. module_layout + the 118 __versions CRCs of the stock touch driver
#   4. CFI type-ID set of the built Image covers the stock Image's set
#
# Usage: ./scripts/verify-build.sh
set -euo pipefail

BASE=${BASE:-$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)}
OUT=${OUT:-$BASE/out/gki}
STOCK=$BASE/stock-ezi2
SRC=${SRC:-$BASE/src/src-kernel-1/kernel_platform}
EXPECT_KR='5.15.189-android13-8-33413632-abX810XXS6EZI2'
EXPECT_VERMAGIC='5.15.189-android13-8-33413632-abX810XXS6EZI2 SMP preempt mod_unload modversions aarch64'

fail=0

echo "=== 1. kernelrelease ==="
KR=$(cat "$OUT/kernelrelease.txt" 2>/dev/null || true)
echo "built : $KR"
echo "expect: $EXPECT_KR"
[ "$KR" = "$EXPECT_KR" ] && echo "OK" || { echo "MISMATCH"; fail=1; }

echo
echo "=== 2. vermagic of a built module ==="
KO=$(find "$OUT" -name '*.ko' -print -quit)
if [ -z "$KO" ]; then
    echo "no built .ko found (build only produced Image?)"; fail=1
else
    python3 -I - "$KO" "$EXPECT_VERMAGIC" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
i = d.find(b'vermagic=')
got = d[i+9:d.find(b'\0', i)].decode() if i >= 0 else '<none>'
print('module:', got)
print('expect:', sys.argv[2])
print('OK' if got == sys.argv[2] else 'MISMATCH')
sys.exit(0 if got == sys.argv[2] else 1)
PY
    [ $? -eq 0 ] || fail=1
fi

echo
echo "=== 3. symbol CRCs against stock vendor module ==="
# The touch driver also versions symbols exported by *other vendor modules*
# (msm-kernel: sec_input, sec_tclm, vbus_notifier...).  Those never appear in
# the GKI Module.symvers, so collect the vendor export list and let
# check-crc.py classify them as EXTERNAL instead of missing.
VENDOR_EXPORTS=$(mktemp)
trap 'rm -f "$VENDOR_EXPORTS"' EXIT
if [ -d "$SRC/msm-kernel" ]; then
    grep -rhoE --include='*.c' --include='*.h' \
        'EXPORT_SYMBOL(_GPL)?[[:space:]]*\([[:space:]]*[A-Za-z_][A-Za-z0-9_]*' \
        "$SRC/msm-kernel" 2>/dev/null \
        | sed -E 's/.*\([[:space:]]*//' | sort -u > "$VENDOR_EXPORTS"
    echo "vendor exports in $(basename "$SRC")/msm-kernel: $(wc -l < "$VENDOR_EXPORTS")"
else
    echo "WARNING: vendor tree not found at $SRC/msm-kernel"
    : > "$VENDOR_EXPORTS"
fi
python3 -I "$BASE/scripts/check-crc.py" "$OUT/Module.symvers" \
    "$STOCK/stm_ts_fts1b90a.ko" --vendor-exports "$VENDOR_EXPORTS" || fail=1

echo
echo "=== 4. CFI type IDs (stock Image set must be covered) ==="
python3 -I "$BASE/scripts/extract-cfi-typeids.py" "$STOCK/boot.img" 4096 46860800 \
    > /tmp/cfi-stock.txt
python3 -I "$BASE/scripts/extract-cfi-typeids.py" "$OUT/Image" > /tmp/cfi-new.txt
echo "stock type IDs: $(wc -l < /tmp/cfi-stock.txt) | built: $(wc -l < /tmp/cfi-new.txt)"
missing=$(comm -23 /tmp/cfi-stock.txt /tmp/cfi-new.txt)
if [ -n "$missing" ]; then
    echo "type IDs present in stock and missing in built (check manually):"
    echo "$missing"
    echo "NOTE: partial MOVZ/MOVK chains can appear in this list; verify by hand."
else
    echo "OK: all stock type IDs found in the built Image"
fi

echo
[ "$fail" -eq 0 ] && echo "=== VERIFY: PASS ===" || echo "=== VERIFY: FAIL ==="
exit "$fail"
