#!/bin/bash
# Build a corrected Odin (AP) package for the KernelSU kernel.
# The original new-boot.tar.md5 contains an entry named "new-boot.img"; Odin
# maps tar entry names to partitions, so it must be named "boot.img".
# Host-side only: reads out/boot-ksu/, writes out/odin-ksu/. No device access.
set -euo pipefail

BASE=${BASE:-$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)}
SRC="$BASE/out/boot-ksu/new-boot-avb-none.img"
OUT=${OUT:-$BASE/out/odin-ksu}

EXPECT_SIZE=100663296
EXPECT_SHA=df6158c80827fb670017ce828f1ff9638752d27e80e039ebbf61d78bc8f905d5

[ -f "$SRC" ] || { echo "missing $SRC" >&2; exit 1; }

SZ=$(stat -c %s "$SRC")
[ "$SZ" -eq "$EXPECT_SIZE" ] || { echo "size $SZ != $EXPECT_SIZE" >&2; exit 1; }
SHA=$(sha256sum "$SRC" | cut -d' ' -f1)
[ "$SHA" = "$EXPECT_SHA" ] || { echo "sha256 mismatch: $SHA" >&2; exit 1; }

mkdir -p "$OUT"
cp "$SRC" "$OUT/boot.img"
tar -C "$OUT" -cf "$OUT/boot-ksu.tar" boot.img
md5sum -t "$OUT/boot-ksu.tar" >> "$OUT/boot-ksu.tar"
mv "$OUT/boot-ksu.tar" "$OUT/boot-ksu.tar.md5"

(cd "$OUT" && sha256sum boot.img boot-ksu.tar.md5 > SHA256SUMS)

echo "=== Odin package ready ==="
tar -tvf "$OUT/boot-ksu.tar.md5" 2>/dev/null
ls -lh "$OUT"
