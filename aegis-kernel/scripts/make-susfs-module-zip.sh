#!/bin/bash
# Package the SUSFS guard LKM as a KernelSU-Next module zip.
# The module loads the .ko at post-fs-data through ksud (which resolves the
# unexported kallsyms symbols the LKM needs). Host-side only; no device access.
set -euo pipefail

BASE=${BASE:-$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)}
KO=${KO:-$BASE/out/aegis-gki/susfs_guard_lkm.ko}
OUT=${OUT:-$BASE/out/ksu-module-aegis-susfs}
NAME=${NAME:-Aegis-SUSFS-LKM-v2.3.0}

[ -f "$KO" ] || { echo "missing $KO" >&2; exit 1; }

mkdir -p "$OUT"
WORK=$OUT/work
rm -rf "$WORK"
mkdir -p "$WORK"

cp "$KO" "$WORK/susfs_guard_lkm.ko"

cat > "$WORK/module.prop" <<'EOF'
id=aegis_susfs_lkm
name=Aegis SUSFS LKM
version=v2.3.0-gki
versionCode=20300
author=Aegis kernel project
description=Loads susfs_guard_lkm.ko (SUSFS v2.3.0) at boot via ksud insmod. Kernel-level root hiding for KernelSU-Next; requires the Aegis kernel.
EOF

cat > "$WORK/post-fs-data.sh" <<'EOF'
#!/system/bin/sh
# Load the SUSFS guard LKM through ksud so it can relocate the symbols that
# the kernel does not export (kallsyms_lookup_name and friends).
MODDIR=${0%/*}
LOG=/data/local/tmp/aegis-susfs-lkm.log

{
    echo "=== $(date) ==="
    if [ -d /sys/module/susfs_guard_lkm ]; then
        echo "already loaded; nothing to do"
        exit 0
    fi
    KSUD=$(command -v ksud 2>/dev/null || true)
    [ -n "$KSUD" ] || KSUD=/data/adb/ksu/bin/ksud
    if [ ! -x "$KSUD" ]; then
        echo "ksud not found; cannot load susfs_guard_lkm.ko"
        exit 1
    fi
    "$KSUD" insmod "$MODDIR/susfs_guard_lkm.ko"
    echo "ksud insmod rc=$?"
} >> "$LOG" 2>&1
EOF
chmod 0755 "$WORK/post-fs-data.sh"

cat > "$WORK/README.txt" <<'EOF'
Aegis SUSFS LKM (susfs_guard_lkm.ko)
====================================
Modulo KernelSU-Next. En el arranque ejecuta:

    ksud insmod /data/adb/modules/aegis_susfs_lkm/susfs_guard_lkm.ko

El .ko esta compilado contra el kernel Aegis exacto (mismo vermagic y
Module.symvers). Comprobar tras reiniciar:

    test -d /sys/module/susfs_guard_lkm && echo cargado

El registro del intento de carga queda en:
    /data/local/tmp/aegis-susfs-lkm.log

Alternativa sin modulo: en el manager de KernelSU-Next, activar la carga
automatica de SUSFS para la KMI android13-5.15. No usar ambas vias a la vez.
EOF

(cd "$WORK" && zip -qr "../$NAME.zip" .)
rm -rf "$WORK"

(cd "$OUT" && sha256sum "$NAME.zip" > SHA256SUMS)
echo "=== KernelSU module zip ready ==="
unzip -l "$OUT/$NAME.zip"
cat "$OUT/SHA256SUMS"
