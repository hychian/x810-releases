# Proceso y verificación — Aegis (SM-X810 / EZI2)

Bitácora de la variante **Aegis**: KernelSU-Next v3.4.2 + Droidspaces +
CAKE/TCP/NFS/9P + SUSFS v2.3.0-gki como LKM. Fecha: **2026-11-26**.
Resultado: **compilado, ABI verificada, empaquetado. Nada flasheado.**

Complementa `DOCUMENTACION.md` (uso y detalles técnicos) y
`docs/HANDOFF.md` / `docs/README.md` (estado del proyecto).

---

## 0. Objetivo y restricciones

- Partir de la variante ya verificada **KernelSU-Next v3.4.2 + Droidspaces**
  (BBR/FQ por defecto, `CFS_BANDWIDTH`/`CGROUP_PIDS` off).
- Añadir, solo si es de bajo riesgo:
  - CAKE;
  - TCP Vegas, Illinois, Veno, Hybla, CDG;
  - cliente NFS v3/v4/v4.1/v4.2;
  - 9P FS + virtio.
- Añadir **SUSFS v2.3.0-gki como LKM**, no integrado en `Image`.
- **No** incluir SCHED_BORE (decisión del usuario).
- No tocar CPU/GPU/thermal ni el scheduler.
- Preservar la ABI GKI: si falla la verificación, no se empaqueta.
- **«NO FLASHEES NADA»**: cero escrituras al dispositivo en todo el proceso.

Nombre elegido para la variante: **Aegis** (égida/escudo), por el componente
SUSFS. Es un nombre propio, no una marca ni una versión de Samsung.

---

## 1. Fase 0 — Punto de partida

| Elemento | Valor |
|---|---|
| Árbol | `src/src-kernel-1/kernel_platform-ksunext/` (copia aislada por reflink) |
| Build base | `out/ksunext-ds-gki/` (KernelSU-Next + Droidspaces, ABI PASS) |
| KernelSU-Next | v3.4.2, tag `4c706b5938665866ebe16944a481a7b91e3396af`, KSU 33355 |
| Manager | APK oficial v3.4.2, cert `79e59011…21bf7` |
| Toolchain | clang r450784e + ARM GNU 14.2, `MODE=exact` |
| Contenedor | `x810-builder-2` |

El árbol no se volvió a copiar: se reutiliza el mismo árbol de la variante
anterior. El código de KernelSU-Next y de SUSFS no se modifica.

---

## 2. Fase 1 — Configuración

`scripts/build-kernel.sh` ya tenía `KSU_NEXT=1` y `DROIDSPACES=1`. Se añadió
`AEGIS=1`, con guardas:

```
AEGIS=1 requiere KSU_NEXT=1 y DROIDSPACES=1
```

y las líneas de config (más aserciones `require_config`):

```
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
```

`olddefconfig` resolvió las dependencias. El diff final contra
`out/ksunext-ds-gki/.config` es de **97 líneas** e incluye:

- los 5 congestion controls y CAKE;
- `NFS_FS`, `NFS_V2` (automático), `NFS_V3`, `NFS_V4`, `NFS_V4_1`, `NFS_V4_2`;
- `PNFS_*`, `SUNRPC*`, `LOCKD`, `RPCSEC_GSS_KRB5`;
- `9P_FS`, `NET_9P_VIRTIO`;
- ningún cambio en CPU/GPU/thermal/scheduler/ABI.

`CFS_BANDWIDTH`, `CGROUP_PIDS` y `WQ_POWER_EFFICIENT_DEFAULT` siguen off.
La presencia de NFSv2 es un efecto de Kconfig, no una petición; se documenta
como tal y no se desactivó para no invalidar este build ya verificado.

---

## 3. Fase 2 — Compilación

Comando (dentro de `x810-builder-2`):

```bash
BASE=/work MODE=exact JOBS=16 AEGIS=1 KSU_NEXT=1 DROIDSPACES=1 \
SRC=/work/src/src-kernel-1/kernel_platform-ksunext \
OUT=/work/out/aegis-gki \
/work/scripts/build-kernel.sh
```

Resultado:

| Métrica | Valor |
|---|---|
| Inicio (creación del log) | 2026-11-26 15:04:19 (local) |
| `Image` | 2026-11-26 15:13:28 |
| Duración | ~9 minutos |
| `Image` | 50.891.264 B, sha256 `530aa21b…bf62a` |
| `vmlinux` | 576.065.896 B |
| `Module.symvers` | 976.245 B, 16.122 exportados |
| Errores bloqueantes | ninguno |

El log muestra `-- KernelSU version: 33355` y los módulos sueltos esperados
(`zram.ko`, `zsmalloc.ko`, `tcp_bic.ko`, `tcp_htcp.ko`, `tcp_westwood.ko`);
no se empaquetan.

---

## 4. Fase 3 — Verificación ABI

### 4.1 `verify-build.sh`

```
kernelrelease : 5.15.189-android13-8-33413632-abX810XXS6EZI2  OK
vermagic      : ... SMP preempt mod_unload modversions aarch64  OK
vendor module : stock-ezi2/stm_ts_fts1b90a.ko
                118 versioned symbols | 84 match | 34 external vendor
                missing: 0 | CRC mismatch: 0
CFI           : stock 5 | built 5 → todos encontrados
VERIFY: PASS
```

### 4.2 `diff-symvers.py` contra `out/gki/Module.symvers`

```
base exports: 15506
new exports : 16122
common      : 15506
added       : 616
removed     : 0
changed CRC/export: 0
OK: no existing exported-symbol CRC changed
```

Los 616 añadidos son símbolos nuevos (NFS/SUNRPC/9P/tracepoints y los
subsistemas que ya estaban en la variante anterior). Ningún CRC existente
cambió; ningún símbolo existente desapareció.

### 4.3 Criterio

ABI PASS → se puede empaquetar. No se empaquetó nada antes de esta
verificación.

---

## 5. Fase 4 — SUSFS LKM

### 5.1 Fuente

`kernel/susfs` del árbol upstream de KernelSU-Next v3.4.2, copiada a
`common/drivers/kernelsu/susfs`. `diff -qr` contra el upstream no muestra
diferencias. Versión declarada: `SUSFS_VERSION_STR "v2.3.0"`,
`SUSFS_LKM_VERSION "2.3.0-gki"`.

### 5.2 Build

```bash
BASE=/work MODE=exact JOBS=16 \
SRC=/work/src/src-kernel-1/kernel_platform-ksunext \
OUT=/work/out/aegis-gki \
/work/scripts/build-susfs-lkm.sh
```

El script copia la fuente a `out/aegis-gki/susfs-lkm-src` (para no dejar
`.o`/`.ko` en el árbol) y compila contra el `O=` exacto con
`KBUILD_MODPOST_WARN=1`.

Resultado:

```
susfs_guard_lkm.ko  4.868.392 B
sha256              d3a5a22f10264e154c181765c84ac17edae72b437e297eb73597ef241f1939b3
vermagic            5.15.189-android13-8-33413632-abX810XXS6EZI2 SMP preempt
                    mod_unload modversions aarch64
```

`modpost` avisa de símbolos indefinidos intencionadamente
(`task_work_add`, `init_mm`, `__set_fixmap`, `copy_to_kernel_nofault`,
`dcache_clean_inval_poc`, `saved_boot_config`, `kdp_*`, etc.). No es un
fallo: `ksud` los reescribe a direcciones de `kallsyms` antes de
`init_module`.

### 5.3 Verificación estática

- 100 símbolos indefinidos; **100/100 presentes en `System.map`**.
- ELF64 AArch64 `ET_REL`, `vermagic` exacto, `description` v2.3.0-gki.
- `CONFIG_MODULE_SIG_FORCE` no está definido; `MODULE_SIG_PROTECT` permite
  módulos sin firma si no tocan símbolos GKI protegidos. La lista
  `gki_protected_symbols` generada está vacía. Cargar el LKM deja el kernel
  *tainted* (`TAINT_UNSIGNED_MODULE`), pero no lo rechaza.
- No se ha cargado en la tablet; la verificación es estática.

### 5.4 Empaquetado como módulo

`Aegis-SUSFS-LKM-v2.3.0.zip`:

```
module.prop
post-fs-data.sh
susfs_guard_lkm.ko
README.txt
```

`post-fs-data.sh` usa `ksud insmod`, comando público de KernelSU-Next v3.4.2
(`userspace/ksud/src/cli.rs`). Si el LKM ya está cargado
(`/sys/module/susfs_guard_lkm`), no hace nada. Log:
`/data/local/tmp/aegis-susfs-lkm.log`.

Alternativa oficial: `ksud susfs load --kmi android13-5.15` o la carga
automática del manager. No usar ambas vías.

---

## 6. Fase 5 — Boot y paquetes

### 6.1 Boot

`scripts/repack-boot.sh` + `scripts/verify-boot-image.py`:

```
partition size       100663296 == 100663296
magic                ANDROID!
header               v4, 1584
kernel_size          50891264 == Image
ramdisk_size         0
os_version           0x1a0001a9
embedded kernel      byte a byte == Image
SEANDROIDENFORCE     @ 50896896
AVB footer           AVBf, vbmeta @50900992 size 512
AVB algorithm        NONE
BOOT VERIFY: PASS
```

El boot stock usa **SHA256_RSA4096**; Aegis usa **NONE**. Se acepta porque el
dispositivo está desbloqueado y `vbmeta.img` tiene `Flags: 3` (verificación
AVB desactivada). No es que el stock use NONE.

### 6.2 Paquetes

| Paquete | Verificación |
|---|---|
| Odin `Aegis-…-Odin.tar.md5` | entrada única `boot.img` 100.663.296 B; MD5 del tar == trailer `11a9e2ce…`; sha256 `a204d36c…` |
| TWRP `Aegis-…-TWRP.zip` | `boot.img` == boot de entrega; `EXPECT_SHA` == sha256 `24a7f165…`; backup + relectura; no toca `init_boot`; sha256 `31bd350b…` |
| Módulo `Aegis-SUSFS-LKM-v2.3.0.zip` | 4 ficheros; `module.prop` id `aegis_susfs_lkm`; sha256 `3e6d9fa7…` |
| APK manager | cert 998 B, hash `79e59011…21bf7` |
| Rollback | entrada `boot.img`; MD5 `43387939…`; sha256 `0d0a5cc9…` |
| Boot stock | sha256 `3ce7a636…` |

`sha256sum -c SHA256SUMS` → todos OK.

---

## 7. Fase 6 — Entrega

Carpeta `~/Desktop/X810-Aegis/`:

```
Aegis-KernelSU-Next-Droidspaces-SM-X810-EZI2-Odin.tar.md5
Aegis-KernelSU-Next-Droidspaces-SM-X810-EZI2-TWRP.zip
Aegis-SUSFS-LKM-v2.3.0.zip
susfs_guard_lkm.ko
KernelSU_Next_v3.4.2_33355-release.apk
boot-aegis-EZI2.img
Rollback-boot-stock-EZI2-Odin.tar.md5
boot-stock-EZI2.img
README.txt
DOCUMENTACION.md
SHA256SUMS
docs/
  PROCESO-Y-VERIFICACION.md
  HANDOFF.md
  README.md
  evidencia/
    build.log
    verify.log
    symvers-diff.log
    config-diff.log
    manager-apk-verify.log
    boot-verify.log
    susfs-lkm-build.log
    susfs-lkm-symbols.log
    boot-avb-compare.log
    package-verify.log
```

---

## 8. Fase 7 — Aegis v2: fix KDP_NS (2026-11-26)

La v1 se flasheó **manualmente por el usuario**, no por este proceso. Al usar
Tessera/Droidspaces, el kernel paniqueaba:

- `power_off_reset_reason.txt`: KP 301 y 302, `PC __arm64_sys_fsmount+0x248`.
- `full_lastkmsg_302.txt`: `synchronous external abort` en
  `str w8,[x21,#16]`; proceso `sd-mkdcreds` (systemd del contenedor).
- Secuencia: `loop53` ext4 montado → AVC de `droidspacesd` → `fsmount` →
  panic a los 305,197 s.

Causa: KDP_NS protege `vfsmount->mnt_flags`; `fsmount()` escribía directo.
Segundo punto: `vfs_create_mount()` escribía directo `mnt_userns`, alcanzable
con `CONFIG_USER_NS=y` (Aegis) y user namespaces no iniciales.

Parches (solo `kernel_platform-ksunext/common/fs/namespace.c`; árbol stock
intacto; sin cambios de `.config`):

- `kdp_assign_mnt_flags(newmount.mnt, mnt_flags)` en `fsmount`.
- `kdp_set_mnt_userns(...)` en `vfs_create_mount`.

Build v2: 16:07–16:18 (~11 min), `Image` 50.891.264 B sha256
`9adde648…`. ABI PASS (84/84, 34/34, 5/5); symvers 0 cambiados / 0 eliminados
/ 616 añadidos. Boot `dd4d4804…`, Odin `219d6569…` (MD5 `57cc2dab…`), TWRP
`317b11cd…`, módulo `fcc366d1…`; el LKM `susfs_guard_lkm.ko` no cambia
(`d3a5a22f…`).

Evidencia, desensamblado y detalle: `docs/KDP-FIX.md`.

---

## 9. Estado y riesgos

- **La v2 no se ha flasheado.** La v1 sí fue flasheada manualmente por el
  usuario y provocó el panic; no se ha vuelto a escribir en la tablet desde
  este proceso.
- v2 no probada en hardware: ni arranque, ni root, ni SUSFS, ni Droidspaces,
  ni CAKE/NFS/9P.
- Probabilidad estimada de bootloop: **~2–4 %** (ABI PASS, mismo toolchain y
  base que el build que ya arrancó; los añadidos no participan en el arranque
  salvo que se usen).
- Riesgo principal: RKP de Samsung puede bloquear el hook de KernelSU-Next →
  el sistema arranca pero el root no se activa (no bootloop).
- SUSFS LKM: si falla la carga, el sistema sigue arrancando; SUSFS no está.
- Rollback: `Rollback-boot-stock-EZI2-Odin.tar.md5` por Odin (AP) o `dd` del
  `boot-stock-EZI2.img`; solo partición `boot`, sin A/B, sin tocar datos.

**Estado final: v2 compilada, verificada y empaquetada. NO flasheada.**
La v1 (`Image` `530aa21b…`) queda obsoleta por el panic KDP_NS.
