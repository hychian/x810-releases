# Kernel One UI 8.5 — Galaxy Tab S9+ (SM-X810 / gts9pwifi)

Compilación del **kernel GKI de Samsung** (Linux 5.15.189) correspondiente al
firmware **X810XXS6EZI2** (Android 16, One UI 8.5) a partir del código OSRC de
Samsung, usando el `.config` exacto leído de la tablet.

> **No se ha flasheado nada.** La tablet se usó sólo para leer
> `boot.img`, `init_boot.img`, `/proc/config.gz`, la lista de módulos y un
> módulo vendor de muestra (`stm_ts_fts1b90a.ko`). Todos los artefactos son
> locales.

---

## 1. Estado

| Paso | Estado |
|---|---|
| Identificar firmware y kernel exactos | ✅ |
| Descargar `boot.img` / `init_boot.img` / `config.gz` de la tablet | ✅ |
| Descargar código OSRC (X710 EZE3) + delta X710 EZI2 | ✅ |
| Extraer y aplicar el delta EZI2 | ✅ |
| Comprobar que la base es 5.15.189 | ✅ (`common/Makefile`) |
| Preparar `.config` exacto + ajustes mínimos | ✅ (`out/gki/.config`) |
| Verificar estabilidad del hash de CFI (clang 14 vs 17) | ✅ (6/6 tipos idénticos) |
| Validar el repack con el kernel stock | ✅ (reproduce el `boot.img` stock byte a byte, ver `analysis/repack-validation.md`) |
| **Compilar `Image` + módulos** | ✅ `out/gki/Image` 47.385.088 B (2026-11-26) |
| Verificar ABI (`vermagic`, CRC, CFI) | ✅ **PASS** — ver §6: kernelrelease/vermagic OK, 84/84 CRC (0 mismatch), `module_layout=0x0222dd63`, 5/5 type IDs CFI |
| Repack de `boot.img` | ✅ script validado (`scripts/repack-boot.sh`) |
| Variante con KernelSU v3.3.1 | ✅ compilada (`out/ksu-gki/Image` 47.516.160 B), ABI **PASS** y empaquetada en `out/boot-ksu/` — ver §8 |
| Variante KernelSU-Next + Droidspaces | ✅ compilada (`out/ksunext-ds-gki/Image` 47.987.200 B), ABI **PASS**, empaquetada — ver §9 |
| Variante Aegis v2 (KSU-Next + Droidspaces + CAKE/TCP/NFS/9P + SUSFS LKM + fix KDP_NS) | ✅ compilada (`out/aegis-gki/Image` 50.891.264 B), ABI **PASS**, empaquetada — ver §10 |

---

## 2. Datos del dispositivo

- Modelo: **SM-X810** (Wi-Fi), codename **gts9pwifi**, SoC kalama (SD 8 Gen 2)
- Firmware: **X810XXS6EZI2**, CSC XID, parche 2026-09-05
- One UI: `ro.build.version.oneui=80500` (One UI 8.5)
- Kernel: `5.15.189-android13-8-33413632-abX810XXS6EZI2`
- Compilador del kernel stock:
  `Android (8508608, based on r450784e) clang version 14.0.7`
  (commit LLVM `4c603efb0cca074e9238af8b4106c30add4418f6`)
- GKI 2.0 (`android13-5.15`) con `CONFIG_MODVERSIONS=y`,
  `CONFIG_MODULE_SIG*`, `CONFIG_MODULE_SIG_PROTECT=y`,
  `CONFIG_CFI_CLANG=y` (CFI cross-DSO, no kCFI) y `CONFIG_LTO_CLANG_FULL=y`.

Vermagic exacto que deben llevar los módulos:

```
5.15.189-android13-8-33413632-abX810XXS6EZI2 SMP preempt mod_unload modversions aarch64
```

---

## 3. Procedencia de cada pieza

```
stock-ezi2/                 copias leídas de la tablet (sólo lectura)
  boot.img                  kernel stock (Image arm64 sin comprimir)
  init_boot.img             ramdisk con Magisk
  vbmeta.img                flags = 3 (verificación AVB desactivada)
  config.txt                /proc/config.gz descomprimido (7112 líneas)
  modules.load              módulos que carga el vendor_dlkm
  stm_ts_fts1b90a.ko        módulo táctil de muestra para verificar la ABI

osrc/
  SM-X710_16_Opensource.zip OSRC X710 (base X710XXU6EZE3), 614 MB
  x710-ezi2-specific/       delta X710XXS6EZI2 (68 entradas)

src/
  src-kernel-1/kernel_platform/   árbol OSRC ya con el delta EZI2 aplicado
  delta-1/                        delta extraído (referencia)

toolchains-official/
  clang-r450784e/           AOSP clang exacto del kernel stock (build 8508608)
  arm-gnu-toolchain-14.2…/  GCC ARM 14.2 (sólo para artefactos auxiliares)

out/gki/                    directorio de compilación (O=)
scripts/                    build / verify / repack
analysis/                   comparación de type IDs CFI y conjunto del kernel stock
```

> El código de X810 EZI2 no está publicado en OSRC. Samsung publica X710 EZI2
> y las instrucciones del delta dicen explícitamente que se parte de
> `X710XXU6EZE3`. Se usó ese árbol + el delta EZI2 + el `.config` exacto de la
> X810, forzando el `LOCALVERSION` de la X810. La base ya es 5.15.189, así que
> la versión del kernel coincide.

### Ajustes al `.config` (mínimos y documentados)

En el host de Samsung había dependencias que no forman parte del release:

| Opción | Cambio | Motivo |
|---|---|---|
| `CONFIG_WERROR` | `n` | clang 17 emite warnings nuevos; no afecta a la ABI |
| `CONFIG_TRIM_UNUSED_KSYMS` | `n` | apuntaba a `abi_symbollist.raw` inexistente; mantener todos los símbolos no cambia ningún CRC |
| `CONFIG_UNUSED_KSYMS_WHITELIST` | eliminado | ídem |
| `CONFIG_LOCALVERSION` | `"-android13-8-33413632-abX810XXS6EZI2"` | reproduce el vermagic stock |
| `CONFIG_LOCALVERSION_AUTO` | `n` | evita que se añada `-dirty`/git hash |

`CONFIG_MODULE_SIG_PROTECT` **no** se toca: cambiarlo podría alterar
`struct module` y con ello el CRC de `module_layout`.

---

## 4. Compilar

Hay dos modos. El contenedor `x810-builder-2` ya tiene todas las dependencias
(pahole, libelf, openssl-devel-engine, bc, flex, bison, dtc, python, clang 17,
lld 22). El resultado de la compilación de referencia está en §6.

Variables opcionales: `JOBS=N` (por defecto `nproc`; usar 16 con LTO full
para evitar OOM), `STAGE=prepare` (sólo prepara y compila helpers), `OUT=`,
`SRC=`, `BASE=`.

### Modo A — toolchain exacto (recomendado)

Usa el clang `r450784e` de AOSP, el mismo con el que Samsung compiló el kernel.

```bash
podman start x810-builder-2          # si no está arrancado

podman exec -it -e BASE=/work -e MODE=exact x810-builder-2 \
    /work/scripts/build-kernel.sh
```

Si al arrancar el contenedor no existiera, se recrea desde la imagen ya
preparada:

```bash
podman run -d --name x810-builder-2 --security-opt label=disable \
    -v ~/x810-oneui-kernel:/work -w /work \
    x810-builder:snap1 sleep infinity
```

### Modo B — clang 17 de Fedora (alternativa)

```bash
podman exec -it -e BASE=/work -e MODE=clang17 x810-builder-2 \
    /work/scripts/build-kernel.sh
```

Por qué debería funcionar: el type ID de CFI cross-DSO es un hash estable del
nombre manglado del tipo. Se comprobó con el módulo vendor real que clang 14 y
clang 17 producen **el mismo valor para los 6 tipos con nombre manglado
idéntico** (ver `analysis/cfi-typeid-comparison.md`). Los CRC de `__versions`
los genera `genksyms` a partir de los headers y no dependen del compilador.

Riesgo residual: lld 22 enlaza bitcode de clang 17; si el LTO diera problemas,
usar el modo A.

### Salida esperada

```
out/gki/arch/arm64/boot/Image     ~46 MB
out/gki/vmlinux
out/gki/Module.symvers
out/gki/kernelrelease.txt
```

---

## 5. Verificar y empaquetar

```bash
# 1) ABI: kernelrelease, vermagic, CRC de los 118 símbolos y CFI
podman exec -e BASE=/work x810-builder-2 /work/scripts/verify-build.sh

# 2) Repack del boot.img (no toca la tablet)
podman exec -e BASE=/work x810-builder-2 /work/scripts/repack-boot.sh
```

`repack-boot.sh` genera en `out/boot/`:

- `new-boot.img` — boot v4 con el kernel nuevo, `SEANDROIDENFORCE`, relleno a
  96 MiB (tamaño de la partición).
- `new-boot-avb-none.img` — variante con footer AVB algoritmo NONE.
- `new-boot.tar.md5` — paquete para Odin (AP) con el md5 añadido.
- `SHA256SUMS`

---

## 6. Cómo se resolvió el build y resultado

El entorno de Claude tiene un clasificador automático que deniega
`podman exec` (*Containment Escape*) y la ejecución de `openssl` generando
claves (*Irreversible Local Destruction*), así que los comandos dentro del
contenedor los ejecutó el usuario. Nada de eso afectó al árbol ni al
`.config`.

Dos bloqueos reales del entorno, ambos ajenos a la ABI:

1. **`openssl/engine.h` no encontrado.** En Fedora 40+ el header se separó de
   `openssl-devel` al subpaquete `openssl-devel-engine`. Sin él no se
   construía `scripts/sign-file` y `prepare` abortaba. Solución:
   `dnf install -y openssl-devel-engine` en el contenedor.
2. **OpenSSL moderno (3.5/4.x) ya no firma con SHA-1** y el `.config` del
   tablet usa `CONFIG_MODULE_SIG_HASH="sha1"`: la regla de
   `certs/Makefile` llamaba a `openssl req -sha1` y fallaba con
   `do_sigver_init: invalid digest`. `scripts/sign-file` (el que sí usa sha1)
   sólo se invoca desde `Makefile.modinst`, y este proyecto compila
   `Image modules` (nunca `modules_install`). Por eso `build-kernel.sh`
   pre-genera `out/gki/certs/signing_key.pem` con **SHA-256** y `make` ya no
   ejecuta la regla sha1. El `.config` queda intacto; el algoritmo de la
   firma del certificado no afecta a vermagic, CRC ni CFI.

Build final (MODE=exact, clang r450784e, JOBS=16):

```
out/gki/arch/arm64/boot/Image   47.385.088 B
out/gki/vmlinux                 522.821.224 B
out/gki/Module.symvers          15.506 símbolos exportados
módulos: zram.ko, zsmalloc.ko
```

Verificación ABI (`scripts/verify-build.sh`, 2026-11-26): **PASS**

| Comprobación | Resultado |
|---|---|
| `kernelrelease` | `5.15.189-android13-8-33413632-abX810XXS6EZI2` ✅ |
| vermagic de un `.ko` construido | idéntico al stock ✅ |
| CRC de los 118 símbolos de `__versions` | 84 coinciden, **0 mismatch**; 34 son exports vendor (`msm-kernel`: `sec_input`, `sec_tclm`, `vbus_notifier`) y no viven en GKI ✅ |
| `module_layout` | `0x0222dd63` idéntico ✅ |
| type IDs CFI | 5 en stock, 5 en el nuevo, todos presentes ✅ |

Nota sobre el verificador: `extract-cfi-typeids.py` se endureció para aceptar
sólo cadenas MOVZ/MOVK completas (base MOVZ + las cuatro mitades de 16 bits);
antes producía valores parciales falsos (`0x0000c9ef00000000`, etc.) y daba
un FAIL espurio. `check-crc.py` ahora distingue exports externos del árbol
vendor (`--vendor-exports`) de símbolos realmente ausentes.

---

## 7. Flasheo (NO ejecutado)

Requisitos: bootloader desbloqueado, Odin en Windows o Heimdall, y **backup**
del `boot.img` stock (ya está en `stock-ezi2/boot.img`).

> Estado real verificado por ADB (2026-11-26, `/proc/bootconfig`): el BL **ya
> está desbloqueado** (`verifiedbootstate = orange`, `warranty_bit = 1`). Los
> props `flash.locked=1` / `verifiedbootstate=green` que se ven en userspace
> son falsificaciones de módulos Magisk (AlwaysStrong/tricky_store); no
> reflejan el estado del bootloader. Magisk vive en `init_boot`, que este
> procedimiento no toca, así que ambos roots coexisten.

1. Apagar la tablet; entrar en Download mode (Vol+ & Vol- & USB).
2. En Odin, cargar `out/boot/new-boot.tar.md5` en **AP**.
3. **Desmarcar** "Auto Reboot" y flashear.
4. Reiniciar. El `vbmeta` tiene `flags=3` (verificación y hashtree
   desactivados), por lo que AVB no rechazará el boot modificado.

### Rollback

Si no arranca: mismo procedimiento con un `boot.img` stock empaquetado en
tar.md5 (o `fastboot flash boot stock-ezi2/boot.img` si usas fastboot).

### Limitaciones

- El kernel nuevo **no está firmado** con la clave de Samsung; con
  `CONFIG_MODULE_SIG_PROTECT` los módulos GKI propios se firman con la clave
  generada en el build, pero los módulos vendor stock son los que ya trae el
  firmware y se cargan por CRC/vermagic.
- Si el kernel compilado no coincide en CFI o CRC con los módulos vendor,
  fallará al cargar Wi-Fi/táctil/etc.; por eso existe `verify-build.sh`.
- Knative/One UI puede requerir que `init_boot.img` siga siendo el de Magisk
  para tener root; este proyecto sólo reemplaza `boot.img`.

---

## 8. Variante con KernelSU

Segundo `Image`, igual al verificado, con **KernelSU oficial v3.3.1**
(`tiann/KernelSU`) compilado dentro del kernel (built-in, hook por kprobe). Es
la versión elegida frente a KernelSU-Next y SukiSU-Nova por su soporte de GKI
5.15 con CFI cross-DSO + LTO full.

- Árbol aislado: `src/src-kernel-1/kernel_platform-ksu/` (copia; el árbol
  original y `out/gki` no se tocan).
- Código vendorizado en `common/drivers/kernelsu-src/` (sin `.git`).
- Enganche: `drivers/Makefile` (`obj-$(CONFIG_KSU) += kernelsu-src/`) y
  `drivers/Kconfig` (`source "drivers/kernelsu-src/Kconfig"`).
- `KSU_VERSION=32680` (30000 + 2680 commits de v3.3.1). El manager exige
  ≥ 32513; el `Kbuild` copiado acepta `KSU_VERSION_OVERRIDE` porque un árbol
  sin git daría 16.
- El único cambio de config es `CONFIG_KSU=y`; `KPROBES` y `EXT4_FS` ya están
  en `=y`.

```bash
podman exec -d -e BASE=/work -e MODE=exact -e JOBS=16 -e KSU=1 \
  -e SRC=/work/src/src-kernel-1/kernel_platform-ksu -e OUT=/work/out/ksu-gki \
  x810-builder-2 /work/scripts/build-kernel.sh

podman exec -e BASE=/work -e OUT=/work/out/ksu-gki \
  -e SRC=/work/src/src-kernel-1/kernel_platform-ksu \
  x810-builder-2 /work/scripts/verify-build.sh

podman exec -e BASE=/work -e IMG=/work/out/ksu-gki/Image -e OUT=/work/out/boot-ksu \
  x810-builder-2 /work/scripts/repack-boot.sh
```

KernelSU sólo añade símbolos: la verificación ABI debe seguir en **PASS** y, si
no, no se empaqueta. Resultado real (2026-11-26): PASS y boot empaquetado en
`out/boot-ksu/` (`new-boot.img`, `new-boot-avb-none.img`, `new-boot.tar.md5`,
`SHA256SUMS`); el kernel embebido coincide byte a byte con `out/ksu-gki/Image`.
Instalar el APK del manager en la tablet es un paso posterior y **no** se ha
hecho.

También hay un paquete flashable por recovery:
`out/twrp-pkg/KernelSU-SM-X810-EZI2-v3.3.1-TWRP.zip` (sha256 `14d65a88…`). Hace
backup del `boot` actual a `/sdcard`, escribe el payload, relee y verifica el
sha256; no toca `init_boot` ni datos. Requiere un TWRP que arranque en One UI
8.5; si no lo hay, usar `out/odin-ksu/boot-ksu.tar.md5` en Odin (AP), generado
con `scripts/repack-ksu-odin.sh` (entrada `boot.img`, la que Odin mapea a la
partición). Rollback listo en `backup-adb-20261126-120855/boot-stock.tar.md5`
(ver `scripts/adb-backup-boot.sh`).

---

## 9. Variante KernelSU-Next + Droidspaces (anterior, 2026-11-26)

Sustituye la variante de §8: fuera KernelSU oficial, dentro **KernelSU-Next
v3.4.2** (KSU 33355) y soporte **Droidspaces** (SYSVIPC + namespaces +
netfilter xt), con **BBR** y **FQ** por defecto y sin power-efficient
workqueues. **Compilado, ABI verificada, empaquetado; no flasheado.**

- Árbol aislado: `src/src-kernel-1/kernel_platform-ksunext/`.
- Código en `common/drivers/kernelsu/` (v3.4.2, tag `4c706b5…`, 3355 commits);
  versión pasada como `KSU_GIT_VERSION=3355 KSU_GIT_TAG=v3.4.2
  KSU_GIT_VERSION_VALID=1` — **cero parches a las fuentes de KSU-Next**.
- Parche kABI `fix_sysvipc_kabi_6_7_8.patch` en `sched.h` (reservados 6–8;
  `task_struct` sigue en 4608 B).
- Flags del script: `KSU_NEXT=1 DROIDSPACES=1`; `KSU` y `KSU_NEXT` son
  mutuamente excluyentes.

```bash
podman exec -d -e BASE=/work -e MODE=exact -e JOBS=16 \
  -e KSU_NEXT=1 -e DROIDSPACES=1 \
  -e SRC=/work/src/src-kernel-1/kernel_platform-ksunext \
  -e OUT=/work/out/ksunext-ds-gki \
  x810-builder-2 /work/scripts/build-kernel.sh

OUT=/work/out/ksunext-ds-gki SRC=/work/src/src-kernel-1/kernel_platform-ksunext \
  scripts/verify-build.sh            # PASS

scripts/diff-symvers.py <base.symvers> out/ksunext-ds-gki/Module.symvers
scripts/verify-manager-apk.py KernelSU_Next_v3.4.2_33355-release.apk
scripts/repack-ksunext-ds-odin.sh
scripts/repack-ksunext-ds-twrp.sh
```

Resultado: `Image` 47.987.200 B (sha256 `9ee8c03a…`), 37 objetos KSU-Next,
`-- KernelSU version: 33355`; ABI **PASS** (84/84 CRC, 5/5 CFI) y diff de
`Module.symvers` con **0 CRCs cambiados, 0 eliminados, 42 añadidos**.

Paquetes: `out/odin-ksunext-ds/…-Odin.tar.md5` (entrada `boot.img`) y
`out/twrp-ksunext-ds/…-v3.4.2-TWRP.zip`. Entregables y documentación completa
en `~/Desktop/X810-KernelSU-Next-Droidspaces/` (`README.txt`,
`DOCUMENTACION.md`, `SHA256SUMS`).

Manager requerido: APK oficial de KernelSU-Next (`com.rifsxd.ksunext`; el
certificado v2 coincide con el hash que compila el kernel). El manager oficial
`me.weishu.kernelsu` ya no es compatible. Magisk 31.1 sigue en `init_boot`
(este paquete sólo escribe `boot`). Riesgo principal: el RKP de Samsung puede
bloquear el parcheo de la tabla de syscalls → el sistema arranca pero el root
no se activa; probabilidad de bootloop estimada ~2–4 %. Rollback:
`Rollback-boot-stock-EZI2-Odin.tar.md5` (AP) o `dd` del boot stock.

---

## 10. Variante Aegis v2 (2026-11-26)

Evolución de §9. Nombre propio: **Aegis** (égida/escudo), por SUSFS. Mantiene
KernelSU-Next v3.4.2 (33355), Droidspaces, BBR/FQ por defecto y la ABI GKI;
añade CAKE, TCP Vegas/Illinois/Veno/Hybla/CDG, cliente NFS, 9P y **SUSFS
v2.3.0-gki como LKM separado**. **v2 compilada, ABI verificada, empaquetada;
no flasheada.**

**v2 corrige el panic KDP_NS de la v1** al arrancar un contenedor Droidspaces
con systemd: `fsmount()` escribía directamente `vfsmount->mnt_flags`, campo
protegido por KDP, y el kernel abortaba en `__arm64_sys_fsmount+0x248`. La v1
(`Image` `530aa21b…`) queda obsoleta; no flashear.

- Flags: `AEGIS=1 KSU_NEXT=1 DROIDSPACES=1 MODE=exact JOBS=16`; `AEGIS=1`
  exige las otras dos.
- Config: CAKE; 5 congestion controls; `NFS_FS` + v3/v4/v4.1/v4.2 (Kconfig
  añade NFSv2, PNFS, SUNRPC/GSS, LOCKD); `9P_FS` + `NET_9P_VIRTIO`.
  `CFS_BANDWIDTH`, `CGROUP_PIDS` y `WQ_POWER_EFFICIENT_DEFAULT` siguen off;
  SCHED_BORE no se incluye.
- Resultado: `Image` 50.891.264 B (sha256 `9adde648…`), 16.122 símbolos
  exportados; ABI **PASS** (84/84 CRC, 34 externos, 5/5 CFI) y diff de
  `Module.symvers` con **0 cambiados, 0 eliminados, 616 añadidos**.
- Fix KDP_NS (v2): en `common/fs/namespace.c`, `fsmount` usa
  `kdp_assign_mnt_flags` y `vfs_create_mount` usa `kdp_set_mnt_userns`; sin
  cambios de `.config`. Evidencia y desensamblado:
  `~/Desktop/X810-Aegis/docs/KDP-FIX.md`.
- SUSFS: fuente `kernel/susfs` del upstream v3.4.2, idéntica a la vendorizada;
  `susfs_guard_lkm.ko` 4.868.392 B, vermagic exacto, 100 símbolos indefinidos
  (100/100 en `System.map`). Se carga con `ksud insmod` desde el módulo
  `Aegis-SUSFS-LKM-v2.3.0.zip`; alternativa oficial
  `ksud susfs load --kmi android13-5.15`.

```bash
podman exec -d -e BASE=/work -e MODE=exact -e JOBS=16 \
  -e AEGIS=1 -e KSU_NEXT=1 -e DROIDSPACES=1 \
  -e SRC=/work/src/src-kernel-1/kernel_platform-ksunext \
  -e OUT=/work/out/aegis-gki \
  x810-builder-2 /work/scripts/build-kernel.sh

podman exec -e BASE=/work -e MODE=exact -e JOBS=16 \
  -e SRC=/work/src/src-kernel-1/kernel_platform-ksunext \
  -e OUT=/work/out/aegis-gki \
  x810-builder-2 /work/scripts/build-susfs-lkm.sh

scripts/package-aegis.sh     # ABI + symvers + APK + boot + Odin + TWRP + módulo + entrega
```

Paquetes: `out/odin-aegis/…-Odin.tar.md5`, `out/twrp-aegis/…-TWRP.zip`,
`out/ksu-module-aegis-susfs/Aegis-SUSFS-LKM-v2.3.0.zip`. Hashes v2: boot
`dd4d4804…`, Odin `219d6569…` (MD5 `57cc2dab…`), TWRP `317b11cd…`, módulo
`fcc366d1…`; el LKM `d3a5a22f…` no cambia. Entregables y documentación
completa en `~/Desktop/X810-Aegis/` (`README.txt`, `DOCUMENTACION.md`,
`docs/PROCESO-Y-VERIFICACION.md`, `docs/KDP-FIX.md`, `SHA256SUMS`).

El boot de Aegis usa AVB **NONE** (el stock usa SHA256_RSA4096); se acepta
porque el dispositivo está desbloqueado y `vbmeta.img` tiene `Flags: 3`
(verificación desactivada). v2 no se ha probado en hardware; el panic de
Droidspaces de v1 está corregido. Riesgos: bootloop ~2–4 %; RKP puede impedir
que se active el root; si el LKM SUSFS no carga, el sistema sigue arrancando.
NFS/9P/CAKE no se han probado. Rollback:
`Rollback-boot-stock-EZI2-Odin.tar.md5` (AP) o `dd` del boot stock.
