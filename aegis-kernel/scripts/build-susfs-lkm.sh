#!/bin/bash
# Build the SUSFS guard LKM (susfs_guard_lkm.ko) out-of-tree against the
# Aegis kernel build. Run inside the x810-builder container, after the Aegis
# Image/modules build has produced $OUT/Module.symvers:
#
#   podman exec -e BASE=/work -e MODE=exact \
#     -e SRC=/work/src/src-kernel-1/kernel_platform-ksunext \
#     -e OUT=/work/out/aegis-gki \
#     x810-builder-2 /work/scripts/build-susfs-lkm.sh
#
# Host-side only for the source/output paths; the module is built for arm64.
# Nothing here touches the tablet.
set -euo pipefail

BASE=${BASE:-$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)}
SRC=${SRC:-$BASE/src/src-kernel-1/kernel_platform-ksunext}
COMMON=$SRC/common
OUT=${OUT:-$BASE/out/aegis-gki}
SUSFS_DIR=${SUSFS_DIR:-$COMMON/drivers/kernelsu/susfs}
MODE=${MODE:-exact}
JOBS=${JOBS:-16}

[ -d "$SUSFS_DIR" ] || { echo "missing SUSFS sources: $SUSFS_DIR" >&2; exit 1; }
[ -f "$OUT/.config" ] || { echo "missing $OUT/.config (run the kernel build first)" >&2; exit 1; }
[ -f "$OUT/Module.symvers" ] || { echo "missing $OUT/Module.symvers (run the kernel build first)" >&2; exit 1; }

if [ "$MODE" = exact ]; then
    TOOLS=$BASE/toolchains-official
    CLANGDIR=$TOOLS/clang-r450784e
    GCCDIR=$TOOLS/arm-gnu-toolchain-14.2.rel1-x86_64-aarch64-none-linux-gnu
    export PATH="$CLANGDIR/bin:$GCCDIR/bin:$PATH"
    TOOLVARS=(LLVM=1 LLVM_IAS=1
              CC=clang LD=ld.lld AR=llvm-ar NM=llvm-nm
              OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump
              READELF=llvm-readelf STRIP=llvm-strip
              HOSTCC=clang HOSTCXX=clang++
              CROSS_COMPILE=aarch64-none-linux-gnu-
              CLANG_TRIPLE=aarch64-linux-gnu-)
elif [ "$MODE" = clang17 ]; then
    TOOLVARS=(LLVM_IAS=1
              CC=clang-17 HOSTCC=clang-17 HOSTCXX=clang++-17
              LD=ld.lld
              AR=llvm-ar-15 NM=llvm-nm-15
              OBJCOPY=llvm-objcopy-15 OBJDUMP=llvm-objdump-15
              READELF=llvm-readelf-15 STRIP=llvm-strip-15
              CROSS_COMPILE=aarch64-none-linux-gnu-
              CLANG_TRIPLE=aarch64-linux-gnu-)
else
    echo "MODE must be 'exact' or 'clang17'" >&2
    exit 1
fi

export LC_ALL=C
# Build from a copy so the kernel source tree stays free of .o/.ko artifacts.
WORK_SUSFS=${WORK_SUSFS:-$OUT/susfs-lkm-src}
rm -rf "$WORK_SUSFS"
mkdir -p "$WORK_SUSFS"
cp -a "$SUSFS_DIR"/. "$WORK_SUSFS"/
cd "$WORK_SUSFS"
LOG=$OUT/susfs-lkm-build.log
: > "$LOG"

echo "=== building susfs_guard_lkm.ko against $OUT ==="
# The LKM intentionally leaves a handful of unexported symbols undefined
# (kallsyms_lookup_name, task_work_add, init_mm, ...); ksud rewrites them to
# absolute addresses at load time. Allow modpost to warn instead of failing.
if ! make -C "$COMMON" O="$OUT" M="$WORK_SUSFS" ARCH=arm64 \
        KBUILD_MODPOST_WARN=1 \
        "${TOOLVARS[@]}" -j"$JOBS" modules 2>&1 | tee -a "$LOG"; then
    echo "=== SUSFS LKM BUILD FAILED — see $LOG ===" >&2
    exit 1
fi

KO=$WORK_SUSFS/susfs_guard_lkm.ko
[ -f "$KO" ] || { echo "make returned success but $KO is missing" >&2; exit 1; }
cp "$KO" "$OUT/susfs_guard_lkm.ko"

# Record the version and provide a quick sanity dump.
{
    echo "=== susfs_guard_lkm.ko ==="
    ls -l "$OUT/susfs_guard_lkm.ko"
    sha256sum "$OUT/susfs_guard_lkm.ko"
    "$BASE/toolchains-official/clang-r450784e/bin/llvm-readelf" -p .modinfo \
        "$OUT/susfs_guard_lkm.ko" 2>/dev/null || true
} | tee -a "$LOG"

echo "=== SUSFS LKM OK: $OUT/susfs_guard_lkm.ko ==="
