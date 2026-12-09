# Aegis kernel — Galaxy Tab S9+ (SM-X810), One UI 8.5

Kernel GKI Samsung `5.15.189-android13-8` (firmware `X810XXS6EZI2`) con
KernelSU-Next v3.4.2, soporte Droidspaces y SUSFS v2.3.0 como LKM.

| Variante | Qué es | Release |
|---|---|---|
| **Aegis v2** | KSU-Next + Droidspaces + CAKE/TCP extra/NFS/9P + fix KDP_NS (`fsmount`/`vfs_create_mount`) | `aegis-v2` |
| **Aegis-NS** | Aegis v2 + `# CONFIG_UH is not set` (sin RKP/KDP/KDP_CRED/KDP_NS); banner `-Aegis-NS` | `aegis-ns` |

Ambas: ABI PASS (84/84 CRC, 34/34 externos, 5/5 CFI), symvers 0 cambiados / 0 eliminados.
**Ninguna probada en hardware.** Uso bajo tu responsabilidad; rollback con
`Rollback-boot-stock-EZI2-Odin.tar.md5` (Odin, AP).

## Contenido

- `patches/aegis-common.patch` — diff contra `kernel_platform/common` stock
  (Kconfig, drivers/Kconfig+Makefile para KSU, `fs/namespace.c` KDP fix,
  kABI SYSVIPC en `sched.h`, banner en `init/version.c`).
- `drivers/kernelsu/` — KernelSU-Next v3.4.2 vendorizado (GPL-2.0) → `common/drivers/kernelsu/`.
- `configs/` — `.config` final de cada variante.
- `scripts/` — build (`build-kernel.sh` con `KSU_NEXT=1 DROIDSPACES=1 AEGIS=1 [AEGIS_NS=1]`),
  verificación ABI/CFI/symvers, SUSFS LKM, repack boot/Odin/TWRP.
- `docs/` — proceso, fix KDP, Aegis-NS, handoff y logs de evidencia.

## Compilar

1. Fuente Samsung (opensource.samsung.com): base `SM-X710_16_Opensource.zip` +
   delta `X710XXS6EZI2_kernel.tar.gz` → `kernel_platform/` (es la fuente que usa
   `build-kernel.sh`; ver `docs/HANDOFF.md`).
2. `cd kernel_platform/common && patch -p1 < patches/aegis-common.patch`
3. Copiar `drivers/kernelsu` a `common/drivers/kernelsu`.
4. `MODE=exact KSU_NEXT=1 DROIDSPACES=1 AEGIS=1 [AEGIS_NS=1] scripts/build-kernel.sh`
   (clang r450784e), luego `scripts/verify-build.sh`.

## Flasheo (resumen)

Odin → AP: `*-Odin.tar.md5`, o TWRP zip. Después instalar el APK de KernelSU-Next
y el módulo SUSFS **de la misma variante** (el LKM de Aegis no sirve en Aegis-NS).
`init_boot` (Magisk) no se toca.

Licencia: GPL-2.0 (código del kernel y KernelSU-Next).
