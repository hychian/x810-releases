#!/bin/bash
# Build an Odin (AP) package from the KernelSU-Next + Droidspaces boot image.
# Odin maps the tar entry name to the partition, so the entry must be
# "boot.img" (not the source file name). Host-side only; no device access.
set -euo pipefail

BASE=${BASE:-$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)}
SRC=${SRC:-$BASE/out/boot-ksunext-ds/new-boot-avb-none.img}
OUT=${OUT:-$BASE/out/odin-ksunext-ds}
NAME=${NAME:-KernelSU-Next-Droidspaces-SM-X810-EZI2}

EXPECT_SIZE=100663296

[ -f "$SRC" ] || { echo "missing $SRC" >&2; exit 1; }

SZ=$(stat -c %s "$SRC")
[ "$SZ" -eq "$EXPECT_SIZE" ] || { echo "size $SZ != $EXPECT_SIZE" >&2; exit 1; }

mkdir -p "$OUT"
cp "$SRC" "$OUT/boot.img"

tar -C "$OUT" -cf "$OUT/$NAME.tar" boot.img
md5sum -t "$OUT/$NAME.tar" >> "$OUT/$NAME.tar"
mv "$OUT/$NAME.tar" "$OUT/$NAME-Odin.tar.md5"

(cd "$OUT" && sha256sum boot.img "$NAME-Odin.tar.md5" > SHA256SUMS)

echo "=== Odin package ready ==="
tar -tvf "$OUT/$NAME-Odin.tar.md5" 2>/dev/null
ls -lh "$OUT"
