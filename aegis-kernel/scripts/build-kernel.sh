#!/bin/bash
# Build the GKI Image for the SM-X810 (X810XXS6EZI2, One UI 8.5) from the
# Samsung OSRC tree (X710 EZE3 base + X710 EZI2 delta) using the exact .config
# read from the tablet.
#
# Two toolchain modes:
#   MODE=exact    -> AOSP clang r450784e (build 8508608) + ARM GNU 14.2
#                    This is the toolchain the stock kernel was built with.
#   MODE=clang17  -> Fedora clang 17.0.6 + lld 22 (fallback; CFI type-ID hash
#                    was verified to be identical to clang 14 for the same
#                    mangled types, see analysis/cfi-typeid-comparison.md)
#
# Nothing in this script touches the tablet.
#
# Usage:
#   MODE=exact   ./scripts/build-kernel.sh
#   MODE=clang17 ./scripts/build-kernel.sh
#
set -euo pipefail

BASE=${BASE:-$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)}
SRC=${SRC:-$BASE/src/src-kernel-1/kernel_platform}
COMMON=$SRC/common
OUT=${OUT:-$BASE/out/gki}
MODE=${MODE:-exact}
JOBS=${JOBS:-$(nproc)}
# STAGE=prepare -> stop after the prepare stage (fast; used to diagnose
#                  host-tool failures such as modpost)
# STAGE=full    -> build Image + modules (default)
STAGE=${STAGE:-full}
# KSU=1 builds the same image plus KernelSU (upstream tiann/KernelSU v3.3.1)
# compiled into the kernel (built-in, kprobe hook). Use together with
# SRC=<tree>/kernel_platform-ksu, which is the copy wired for it.
KSU=${KSU:-0}
# 30000 + 2680 commits at upstream tag v3.3.1 (manager requires >= 32513).
KSU_VERSION=${KSU_VERSION:-32680}
# KSU_NEXT=1 builds KernelSU-Next (KernelSU-Next/KernelSU-Next v3.4.2,
# commit 4c706b5) built-in instead. Use with
# SRC=<tree>/kernel_platform-ksunext, which has drivers/kernelsu wired in.
# Its manager (com.rifsxd.ksunext v3.4.2) requires KSU_VERSION >= 33188;
# the tag has 3355 commits, so 30000 + 3355 = 33355.
KSU_NEXT=${KSU_NEXT:-0}
KSU_NEXT_COMMITS=${KSU_NEXT_COMMITS:-3355}
KSU_NEXT_TAG=${KSU_NEXT_TAG:-v3.4.2}
# DROIDSPACES=1 enables the config Droidspaces needs (SYSVIPC + namespaces +
# netfilter bits). The GKI kABI fix for CONFIG_SYSVIPC must already be applied
# to include/linux/sched.h in the source tree (see
# src/upstream-droidspaces/patch-wildkernels.patch).
DROIDSPACES=${DROIDSPACES:-0}
# AEGIS=1 adds the low-risk Aegis set on top of the verified KernelSU-Next +
# Droidspaces base: CAKE qdisc, extra TCP congestion controls and NFS/9p.
# It requires KSU_NEXT=1 and DROIDSPACES=1 so the resulting kernel is always
# the same known-good base plus additions (no untested combinations).
AEGIS=${AEGIS:-0}
# AEGIS_NS=1 is the minimal no-Samsung-security variant on top of AEGIS:
# CONFIG_UH=n cascades RKP/KDP/KDP_CRED/KDP_NS off, and the displayed kernel
# banner is tagged "-Aegis-NS". UTS_RELEASE and vermagic stay stock, so the
# stock vendor modules keep loading.
AEGIS_NS=${AEGIS_NS:-0}

if [ "$KSU" = 1 ] && [ "$KSU_NEXT" = 1 ]; then
    echo "KSU and KSU_NEXT are mutually exclusive" >&2
    exit 1
fi
if [ "$AEGIS" = 1 ] && { [ "$KSU_NEXT" != 1 ] || [ "$DROIDSPACES" != 1 ]; }; then
    echo "AEGIS=1 requires KSU_NEXT=1 and DROIDSPACES=1" >&2
    exit 1
fi
if [ "$AEGIS_NS" = 1 ] && [ "$AEGIS" != 1 ]; then
    echo "AEGIS_NS=1 requires AEGIS=1" >&2
    exit 1
fi

[ -d "$COMMON" ] || { echo "missing source tree: $COMMON" >&2; exit 1; }
mkdir -p "$OUT"

# ---------------------------------------------------------------------------
# 1. Config: start from the tablet's own config, then make the minimum
#    adjustments needed on a non-Samsung build host.
# ---------------------------------------------------------------------------
python3 -I - "$BASE/stock-ezi2/config.txt" "$OUT/.config" <<'PY'
import sys
src, dst = sys.argv[1], sys.argv[2]
drop = (
    "CONFIG_WERROR=",
    "CONFIG_TRIM_UNUSED_KSYMS=",
    "CONFIG_UNUSED_KSYMS_WHITELIST=",
    "CONFIG_LOCALVERSION=",
    "CONFIG_LOCALVERSION_AUTO=",
)
out = [l for l in open(src).read().splitlines() if not l.startswith(drop)]
out += [
    'CONFIG_LOCALVERSION="-android13-8-33413632-abX810XXS6EZI2"',
    "# CONFIG_LOCALVERSION_AUTO is not set",
    "# CONFIG_WERROR is not set",
    "# CONFIG_TRIM_UNUSED_KSYMS is not set",
    "# CONFIG_UNUSED_KSYMS_WHITELIST is not set",
]
open(dst, "w").write("\n".join(out) + "\n")
PY

if [ "$KSU" = 1 ]; then
    # CONFIG_KSU needs CONFIG_KPROBES && CONFIG_EXT4_FS; the tablet config has
    # both (=y). KernelSU only adds symbols/functions, so no existing symbol
    # CRC or CFI type ID changes (verify-build.sh must still PASS).
    grep -q '^CONFIG_KSU=' "$OUT/.config" || echo 'CONFIG_KSU=y' >> "$OUT/.config"
    echo "=== KernelSU: CONFIG_KSU=y, KSU_VERSION=$KSU_VERSION ==="
fi

if [ "$KSU_NEXT" = 1 ]; then
    # KernelSU-Next Kconfig: depends on KPROBES && EXT4_FS (both =y in the
    # tablet config). Built-in driver, no modules.
    grep -q '^CONFIG_KSU=' "$OUT/.config" || echo 'CONFIG_KSU=y' >> "$OUT/.config"
    echo "=== KernelSU-Next: CONFIG_KSU=y, KSU_VERSION=$((30000 + KSU_NEXT_COMMITS)) ($KSU_NEXT_TAG) ==="
fi

if [ "$DROIDSPACES" = 1 ]; then
    # Required by Droidspaces plus the recommended set the user approved.
    # CFS_BANDWIDTH and CGROUP_PIDS stay explicitly off: enabling them changes
    # ~4000 exported-symbol CRCs in the GKI kernel and bootloops the tablet.
    cat >> "$OUT/.config" <<'EOF'
CONFIG_SYSVIPC=y
CONFIG_POSIX_MQUEUE=y
CONFIG_IPC_NS=y
CONFIG_PID_NS=y
CONFIG_USER_NS=y
CONFIG_DEVTMPFS=y
CONFIG_MACVLAN=y
CONFIG_NETFILTER_XT_MATCH_ADDRTYPE=y
CONFIG_NETFILTER_XT_MATCH_RECENT=y
CONFIG_IP6_NF_NAT=y
CONFIG_IP6_NF_TARGET_MASQUERADE=y
CONFIG_IP6_NF_TARGET_REJECT=y
CONFIG_IP_SET=y
CONFIG_IP_SET_HASH_IP=y
CONFIG_IP_SET_HASH_NET=y
CONFIG_NETFILTER_XT_SET=y
CONFIG_TMPFS_POSIX_ACL=y
CONFIG_TMPFS_XATTR=y
CONFIG_TCP_CONG_ADVANCED=y
CONFIG_TCP_CONG_BBR=y
CONFIG_DEFAULT_BBR=y
CONFIG_DEFAULT_TCP_CONG="bbr"
CONFIG_NET_SCH_DEFAULT=y
CONFIG_DEFAULT_FQ=y
CONFIG_DEFAULT_NET_SCH="fq"
# CONFIG_CFS_BANDWIDTH is not set
# CONFIG_CGROUP_PIDS is not set
EOF
    echo "=== Droidspaces: SYSVIPC/namespaces/netfilter configs appended ==="
    echo "=== BBR default congestion + FQ default qdisc appended ==="
fi

if [ "$AEGIS" = 1 ]; then
    # Low-risk additions approved for the Aegis variant. All of them add
    # symbols or select subsystems; none changes an existing exported symbol
    # CRC or a struct layout, so the GKI ABI gate must still PASS.
    cat >> "$OUT/.config" <<'EOF'
CONFIG_NET_SCH_CAKE=y
CONFIG_TCP_CONG_VEGAS=y
CONFIG_TCP_CONG_ILLINOIS=y
CONFIG_TCP_CONG_VENO=y
CONFIG_TCP_CONG_HYBLA=y
CONFIG_TCP_CONG_CDG=y
CONFIG_NFS_FS=y
CONFIG_NFS_V3=y
CONFIG_NFS_V4=y
CONFIG_NFS_V4_1=y
CONFIG_NFS_V4_2=y
CONFIG_NET_9P_VIRTIO=y
CONFIG_9P_FS=y
EOF
    echo "=== Aegis: CAKE, extra TCP CCs, NFS/9p appended ==="
fi

if [ "$AEGIS_NS" = 1 ]; then
    # Minimal no-Samsung-security variant: UH off cascades RKP/KDP/KDP_CRED/
    # KDP_NS off. AEGIS_NS only tags the displayed banner; UTS_RELEASE and
    # vermagic remain stock so the stock vendor modules keep loading.
    cat >> "$OUT/.config" <<'EOF'
# CONFIG_UH is not set
CONFIG_AEGIS_NS=y
EOF
    echo "=== Aegis-NS: UH/RKP/KDP disabled, banner tagged ==="
fi

# ---------------------------------------------------------------------------
# 1b. Module signing certificate.
#     The tablet's config sets CONFIG_MODULE_SIG_HASH="sha1", and
#     certs/Makefile would run `openssl req -sha1`. Modern OpenSSL
#     (3.5+/4.x, Fedora) refuses SHA-1 signatures ("do_sigver_init: invalid
#     digest"). Module signing itself (scripts/sign-file) only runs at
#     modules_install, which we never do, so SHA-1 is not needed: the kernel
#     only needs a valid RSA cert in its built-in keyring. Pre-generate it
#     with SHA-256 and make(1) will not regenerate it.
# ---------------------------------------------------------------------------
GENKEY=$OUT/certs/x509.genkey
SIGNKEY=$OUT/certs/signing_key.pem
mkdir -p "$OUT/certs"
if [ ! -f "$GENKEY" ]; then
    cat > "$GENKEY" <<'EOF'
[ req ]
default_bits = 4096
distinguished_name = req_distinguished_name
prompt = no
string_mask = utf8only
x509_extensions = myexts

[ req_distinguished_name ]
CN = Build time autogenerated kernel key

[ myexts ]
basicConstraints=critical,CA:FALSE
keyUsage=digitalSignature
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid
EOF
fi
if [ ! -s "$SIGNKEY" ] || [ "$GENKEY" -nt "$SIGNKEY" ]; then
    echo "=== generating module signing cert (SHA-256) ==="
    if ! openssl req -new -nodes -utf8 -sha256 -days 36500 -batch -x509 \
            -config "$GENKEY" -outform PEM -out "$SIGNKEY" -keyout "$SIGNKEY" \
            >"$OUT/certs/openssl.log" 2>&1; then
        echo "failed to generate $SIGNKEY; see $OUT/certs/openssl.log" >&2
        tail -5 "$OUT/certs/openssl.log" >&2
        exit 1
    fi
fi

# ---------------------------------------------------------------------------
# 2. Toolchain selection
# ---------------------------------------------------------------------------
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
    # Fedora's clang17 package ships no cfi_ignorelist.txt. The kernel
    # Makefile passes -fno-sanitize-blacklist, which avoids the lookup.
else
    echo "MODE must be 'exact' or 'clang17'" >&2
    exit 1
fi

if [ "$KSU" = 1 ]; then
    # The vendored KernelSU tree has no .git (no network at build time), so its
    # Kbuild would fall back to version 16; pass the real version explicitly.
    TOOLVARS+=(KSU_VERSION_OVERRIDE="$KSU_VERSION")
fi

if [ "$KSU_NEXT" = 1 ]; then
    # KernelSU-Next's Kbuild computes KSU_VERSION = 30000 + git rev-list count
    # and falls back to 1 when the vendored copy has no .git. Rather than
    # patching its Kbuild, feed it the tag's real commit count and tag on the
    # make command line (its ifdef sees command-line variables).
    TOOLVARS+=(KSU_GIT_VERSION="$KSU_NEXT_COMMITS" KSU_GIT_TAG="$KSU_NEXT_TAG"
               KSU_GIT_VERSION_VALID=1)
fi

export LC_ALL=C
cd "$COMMON"

LOG=$OUT/build.log
: > "$LOG"

# Run a make invocation, showing output on the console and keeping a full log.
run_make() {
    local rc
    set +e
    make O="$OUT" ARCH=arm64 "${TOOLVARS[@]}" "$@" 2>&1 | tee -a "$LOG"
    rc=${PIPESTATUS[0]}
    set -e
    return $rc
}

echo "=== olddefconfig (MODE=$MODE) ==="
run_make olddefconfig

# Assert the options we appended survived olddefconfig (an unmet dependency
# would silently drop them, producing a kernel without the requested feature).
require_config() {
    if ! grep -qxF "CONFIG_$1=$2" "$OUT/.config"; then
        echo "config assertion FAILED: CONFIG_$1=$2 missing" >&2
        grep -n "CONFIG_$1" "$OUT/.config" >&2 || true
        exit 1
    fi
}
require_unset() {
    if ! grep -qxF "# CONFIG_$1 is not set" "$OUT/.config"; then
        echo "config assertion FAILED: CONFIG_$1 must be off" >&2
        grep -n "CONFIG_$1" "$OUT/.config" >&2 || true
        exit 1
    fi
}
if [ "$KSU" = 1 ] || [ "$KSU_NEXT" = 1 ]; then
    require_config KSU y
fi
if [ "$DROIDSPACES" = 1 ]; then
    for sym in SYSVIPC POSIX_MQUEUE IPC_NS PID_NS USER_NS DEVTMPFS MACVLAN \
               NETFILTER_XT_MATCH_ADDRTYPE NETFILTER_XT_MATCH_RECENT \
               IP6_NF_NAT IP6_NF_TARGET_MASQUERADE IP6_NF_TARGET_REJECT \
               IP_SET IP_SET_HASH_IP IP_SET_HASH_NET NETFILTER_XT_SET \
               TMPFS_POSIX_ACL TMPFS_XATTR TCP_CONG_BBR DEFAULT_BBR \
               NET_SCH_DEFAULT DEFAULT_FQ; do
        require_config "$sym" y
    done
    require_config TCP_CONG_ADVANCED y
    require_config DEFAULT_TCP_CONG '"bbr"'
    require_config DEFAULT_NET_SCH '"fq"'
    require_unset CFS_BANDWIDTH
    require_unset CGROUP_PIDS
    echo "=== Droidspaces/BBR config assertions OK ==="
fi
if [ "$AEGIS" = 1 ]; then
    for sym in NET_SCH_CAKE TCP_CONG_VEGAS TCP_CONG_ILLINOIS TCP_CONG_VENO \
               TCP_CONG_HYBLA TCP_CONG_CDG NFS_FS NFS_V3 NFS_V4 NFS_V4_1 \
               NFS_V4_2 NET_9P_VIRTIO 9P_FS; do
        require_config "$sym" y
    done
    echo "=== Aegis config assertions OK ==="
fi
if [ "$AEGIS_NS" = 1 ]; then
    require_unset UH
    for sym in RKP KDP KDP_CRED KDP_NS; do
        if grep -q "^CONFIG_${sym}=" "$OUT/.config"; then
            echo "config assertion FAILED: CONFIG_$sym must be off" >&2
            grep -n "CONFIG_$sym" "$OUT/.config" >&2 || true
            exit 1
        fi
    done
    require_config AEGIS_NS y
    echo "=== Aegis-NS config assertions OK ==="
fi

echo "=== kernelrelease ==="
run_make kernelrelease | tee "$OUT/kernelrelease.txt"

case "$STAGE" in
    prepare) TARGETS=(prepare) ;;
    full)    TARGETS=(Image modules) ;;
    *) echo "STAGE must be 'prepare' or 'full'" >&2; exit 1 ;;
esac

echo "=== build ${TARGETS[*]} (STAGE=$STAGE, -j$JOBS) ==="
if ! run_make -j"$JOBS" "${TARGETS[@]}"; then
    echo
    echo "=== BUILD FAILED — first error above, full log in $LOG ==="
    echo "=== ERROR lines: ==="
    grep -nE 'error:|Error [0-9]|No such file|command not found|undefined reference|cannot find' "$LOG" | tail -40
    echo "=== tail of log: ==="
    tail -40 "$LOG"
    exit 1
fi

if [ "$STAGE" = prepare ]; then
    echo "=== prepare OK (STAGE=prepare) ==="
    exit 0
fi

cp "$OUT/arch/arm64/boot/Image" "$OUT/Image"
{
    echo "=== done ==="
    ls -lh "$OUT/Image" "$OUT/vmlinux" "$OUT/Module.symvers"
} 2>&1 | tee -a "$LOG"
