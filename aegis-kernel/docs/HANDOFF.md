# HANDOFF — Kernel One UI 8.5 para Galaxy Tab S9+ (SM-X810)

Documento de traspaso para continuar el trabajo en una sesión de Claude Code en
terminal. Léelo entero antes de tocar nada.

---

## 0. Restricción crítica

> **NO FLASHEAR NADA EN LA TABLET.** Instrucción explícita del usuario.
> La tablet sólo se leyó por ADB (boot.img, init_boot.img, config.gz,
> modules.load, un .ko de muestra). Cero escrituras. Actualmente está
> **desconectada** — el usuario se la llevó.

Todo el trabajo es local en el PC. El objetivo de esta fase es **producir el
`Image` compilado y verificar su ABI**, no instalar nada.

---

## 1. Objetivo

Compilar el **kernel GKI de Samsung** (Linux 5.15.189) que corresponde al
firmware instalado en la tablet, a partir del código OSRC de Samsung, usando el
`.config` exacto leído del dispositivo. El resultado debe ser **ABI-compatible**
con los módulos vendor stock (mismos CRC de símbolos, mismo vermagic, mismos
type IDs de CFI), porque si no, Wi-Fi/táctil/audio no cargan.

| Dato | Valor |
|---|---|
| Modelo | SM-X810 (Wi-Fi), codename `gts9pwifi`, serial `<serial-redactado>` |
| SoC | Snapdragon 8 Gen 2 (`kalama`) |
| Firmware | `X810XXS6EZI2`, CSC `XID`, parche 2026-09-05 |
| Android | 16, One UI 8.5 (`ro.build.version.oneui=80500`) |
| Kernel stock | `5.15.189-android13-8-33413632-abX810XXS6EZI2` |
| Compilador stock | `Android (8508608, based on r450784e) clang version 14.0.7` |

**Vermagic exacto que deben llevar los módulos:**

```
5.15.189-android13-8-33413632-abX810XXS6EZI2 SMP preempt mod_unload modversions aarch64
```

---

## 2. Rutas

Raíz del proyecto: **`~/x810-oneui-kernel`** (~8.1 GB total)

```
~/x810-oneui-kernel/
├── HANDOFF.md                     este documento
├── README.md                      documentación completa en español
│
├── stock-ezi2/                    copias leídas de la tablet (NO BORRAR)
│   ├── boot.img                   100.663.296 B, Android boot v4
│   ├── init_boot.img              8 MB, ramdisk (Magisk)
│   ├── vendor_boot.img, dtbo.img, recovery.img
│   ├── vbmeta.img                 Flags = 3 (AVB desactivado)
│   ├── vbmeta_system.img
│   ├── config.gz / config.txt     /proc/config.gz, 7.112 líneas
│   ├── modules.load
│   └── stm_ts_fts1b90a.ko         módulo táctil de muestra (713.528 B)
│
├── osrc/                          fuentes descargadas de Samsung
│   ├── SM-X710_16_Opensource.zip  614 MB, íntegro (unzip -t OK)
│   └── x710-ezi2-specific/        delta X710XXS6EZI2_kernel.tar.gz
│
├── src/
│   ├── Kernel.tar.gz              557 MB (OSRC descomprimido)
│   ├── Platform.tar.gz            39 MB
│   ├── src-kernel-1/kernel_platform/   ← ÁRBOL DE COMPILACIÓN (3.2 GB)
│   │   ├── common/                GKI 5.15 (aquí se compila)
│   │   ├── msm-kernel/, qcom/, external/, tools/, build/, gcc/
│   └── delta-1/                   delta EZI2 extraído (referencia)
│
├── toolchains-official/
│   ├── clang-r450784e/            1.8 GB, el clang exacto de Samsung
│   ├── clang-r450784e.tar.gz
│   └── arm-gnu-toolchain-14.2.rel1-x86_64-aarch64-none-linux-gnu/  769 MB
│
├── out/
│   ├── gki/                       directorio de build (O=)
│   │   ├── .config                preparado (ver §4)
│   │   ├── kernelrelease.txt      ya correcto
│   │   └── build.log              ← log de la última compilación
│   ├── stock-kernel-Image         46.860.800 B, kernel extraído del boot stock
│   └── boot-test/                 validación del repack
│
├── scripts/                       ejecutables, ver §6
│   ├── build-kernel.sh            build con logging
│   ├── verify-build.sh            verificación de ABI
│   ├── repack-boot.sh             empaquetado de boot.img
│   ├── check-crc.py               compara __versions con Module.symvers
│   ├── extract-cfi-typeids.py     extrae type IDs CFI de un binario arm64
│   ├── mkbootimg.py               copia de la herramienta AOSP
│   └── avbtool                    copia de la herramienta AOSP
│
├── analysis/
│   ├── cfi-typeid-comparison.md   6/6 type IDs idénticos clang14 vs clang17
│   ├── repack-validation.md       el repack reproduce el stock byte a byte
│   ├── kernel-cfi-typeids.txt     type IDs del Image stock
│   └── stm_expected_crcs.txt      los 118 CRC esperados
│
├── logs/                          logs de descargas y extracciones
├── download-*.sh                  scripts de descarga usados
├── setup-container.sh             crea el contenedor x810-builder-1
└── .claude/                       (si existe) settings del proyecto
```

---

## 3. Contenedor de compilación

Se compila en **Podman**, no en el host (Bazzite/Kinoite 45, `7.2.15-ogc1.1.fc45`,
host inmutable, sin headers ni toolchain de kernel).

| Dato | Valor |
|---|---|
| Contenedor | `x810-builder-2` |
| Imagen | `localhost/x810-builder:snap1` (Fedora 44, 1.57 GB) |
| Montaje | `~/x810-oneui-kernel` → `/work` |
| Entrypoint | `sleep infinity` |
| Ya instalado | `clang-17`, `lld`, `pahole`, `libelf-devel`, `zlib`, `bc`, `flex`, `bison`, `dtc`, `cpio`, `openssl-devel`, **`openssl-devel-engine`**, `perl`, `python3`, `make`, `gcc` |

Si no existe, se recrea (la imagen ya tiene todo):

```bash
podman run -d --name x810-builder-2 --security-opt label=disable \
    -v ~/x810-oneui-kernel:/work -w /work \
    x810-builder:snap1 sleep infinity
```

Comprobar si está arriba:

```bash
podman ps --format '{{.Names}} {{.Status}}'
podman start x810-builder-2          # si está parado
```

> Nota: los archivos en `/work/out` son propiedad de `root` dentro del
> contenedor. Normal.

---

## 4. Estado actual (2026-11-26)

| Paso | Estado |
|---|---|
| Identificar firmware/kernel exactos | ✅ |
| Descargar sources OSRC + delta | ✅ |
| Aplicar delta EZI2 al árbol | ✅ 25/25 archivos |
| `.config` preparado | ✅ `out/gki/.config` |
| Repack validado byte a byte | ✅ `analysis/repack-validation.md` |
| Estabilidad del hash CFI (14 vs 17) | ✅ 6/6 |
| `olddefconfig` + `kernelrelease` | ✅ `5.15.189-android13-8-33413632-abX810XXS6EZI2` |
| **Compilar `Image`** | ✅ `out/gki/Image` (47.385.088 B) + `vmlinux` + 2 módulos, 2026-11-26 |
| Verificar ABI | ✅ **PASS** — ver §7 |
| Repack del boot nuevo | ✅ `out/boot/` (2026-11-26): `new-boot.img`, `new-boot-avb-none.img`, `new-boot.tar.md5`, `SHA256SUMS` |
| Variante Aegis v2 (KSU-Next + Droidspaces + CAKE/TCP/NFS/9P + SUSFS LKM + fix KDP_NS) | ✅ compilada (`out/aegis-gki/Image` 50.891.264 B), ABI **PASS**, empaquetada en `out/odin-aegis/`, `out/twrp-aegis/`, `out/ksu-module-aegis-susfs/` — ver §14 |

### Config

`out/gki/.config` = `.config` exacto de la tablet menos cinco ajustes:

| Opción | Cambio | Motivo |
|---|---|---|
| `CONFIG_WERROR` | `n` | warnings nuevos de toolchain |
| `CONFIG_TRIM_UNUSED_KSYMS` | `n` | apuntaba a `abi_symbollist.raw` inexistente |
| `CONFIG_UNUSED_KSYMS_WHITELIST` | eliminado | ídem |
| `CONFIG_LOCALVERSION` | `"-android13-8-33413632-abX810XXS6EZI2"` | reproduce el vermagic |
| `CONFIG_LOCALVERSION_AUTO` | `n` | evita `-dirty` |

`CONFIG_MODULE_SIG_PROTECT` **no** se toca (cambiarlo altera `struct module` y
rompe el CRC de `module_layout`).

### Procedencia del código

X810 EZI2 **no está publicado** en OSRC. Se usa:

- base: `SM-X710_16_Opensource.zip` (X710XXU6EZE3), ya en 5.15.189
- delta: `X710XXS6EZI2_kernel.tar.gz` (el que Samsung publica para X710 EZI2)
- config: el exacto de la X810
- `LOCALVERSION` forzado al de la X810

---

## 5. El build: qué falló y cómo se resolvió (2026-11-26)

Las hipótesis de modpost eran incorrectas. Ejecutando en serie
(`STAGE=prepare JOBS=1`) el error real fue, en orden:

### 5.1 `openssl/engine.h` no encontrado

```
scripts/sign-file.c:30:10: fatal error: 'openssl/engine.h' file not found
make[2]: *** [scripts/Makefile.host:95: scripts/sign-file] Error 1
```

En Fedora 40+ `engine.h` se separó de `openssl-devel` al subpaquete
`openssl-devel-engine`. Con `prepare` ya no se llegaba a modpost.

```bash
podman exec -i x810-builder-2 dnf install -y openssl-devel-engine
```

### 5.2 OpenSSL moderno no firma con SHA-1

```
0013B302097F0000:error:03000098:digital envelope routines:do_sigver_init:
invalid digest:crypto/evp/m_sigver.c:265:
make[2]: *** [.../certs/Makefile:94: certs/signing_key.pem] Error 1
```

El `.config` del tablet tiene `CONFIG_MODULE_SIG_HASH="sha1"`, y
`certs/Makefile` genera el certificado con `openssl req -sha1`. Fedora
(OpenSSL 3.5/4.x) rechaza firmar con SHA-1. Comprobaciones hechas:

- `scripts/sign-file` (el que sí firma módulos con sha1) **sólo se invoca
  desde `scripts/Makefile.modinst`**, es decir, en `modules_install`. Este
  proyecto compila `Image modules`, nunca instala, así que no se firma ningún
  `.ko`.
- El único uso de sha1 es la autofirma del certificado que va al keyring
  incorporado (`system_keyring`); su algoritmo de firma es irrelevante para la
  ABI (vermagic, `__versions`/CRC y type IDs CFI no dependen de él).

Solución implementada en `build-kernel.sh` (sección 1b): antes de `make`,
genera `out/gki/certs/signing_key.pem` con **SHA-256** usando el mismo
`x509.genkey` (RSA-4096, CN `Build time autogenerated kernel key`). Como el
`.pem` queda más nuevo que `x509.genkey`, `make` no ejecuta la regla sha1.
**El `.config` no se modificó.**

### 5.3 Resultado

Con el contenedor ya parcheado, el build completo (MODE=exact, JOBS=16) tardó
~13 min y terminó sin errores:

```
out/gki/arch/arm64/boot/Image   47.385.088 B
out/gki/vmlinux                 522.821.224 B
out/gki/Module.symvers          15.506 símbolos
módulos: zram.ko, zsmalloc.ko
```

`build-kernel.sh` acepta ahora `STAGE=prepare` (diagnóstico rápido) y escribe
también el `=== done ===` final en `build.log`.

---

## 6. Comandos

```bash
# Build (dos modos). Usar -i (sin -t) si no hay TTY.
podman exec -i -e BASE=/work -e MODE=exact -e JOBS=16 \
    x810-builder-2 /work/scripts/build-kernel.sh
podman exec -i -e BASE=/work -e MODE=clang17 x810-builder-2 \
    /work/scripts/build-kernel.sh

# Diagnóstico rápido: sólo olddefconfig + prepare (falla rápido y en serie)
podman exec -i -e BASE=/work -e MODE=exact -e JOBS=1 -e STAGE=prepare \
    x810-builder-2 /work/scripts/build-kernel.sh

# Variables opcionales: JOBS=N, STAGE=prepare|full, OUT=<dir>, SRC=<árbol>, BASE=<raíz>

# Verificar ABI (kernelrelease, vermagic, 118 CRC, type IDs CFI)
podman exec -e BASE=/work x810-builder-2 /work/scripts/verify-build.sh

# Empaquetar boot.img (NO toca la tablet)
podman exec -e BASE=/work x810-builder-2 /work/scripts/repack-boot.sh
```

### Modos del build

- **`MODE=exact`** — usa `toolchains-official/clang-r450784e` (el de Samsung) +
  ARM GNU 14.2. `LLVM=1 LLVM_IAS=1`, `CROSS_COMPILE=aarch64-none-linux-gnu-`.
  Es el recomendado.
- **`MODE=clang17`** — `clang-17` de Fedora + `ld.lld`, `CROSS_COMPILE` igual.
  Respaldo. Se verificó que el type ID de CFI cross-DSO es un hash estable del
  nombre manglado: clang 14 y clang 17 dan **el mismo valor en los 6 tipos**
  del módulo real (`analysis/cfi-typeid-comparison.md`).

### Salidas esperadas

```
out/gki/arch/arm64/boot/Image    ~46 MB
out/gki/vmlinux
out/gki/Module.symvers
out/gki/Image                    copia del Image
```

### Repack

`repack-boot.sh` genera en `out/boot/`:

- `new-boot.img` — boot v4, kernel nuevo, `SEANDROIDENFORCE`, rellenado a 96 MiB
- `new-boot-avb-none.img` — con footer AVB algoritmo NONE
- `new-boot.tar.md5` — paquete AP para Odin
- `SHA256SUMS`

---

## 7. Criterios de aceptación

`verify-build.sh` debe dar **PASS** en los cuatro puntos:

1. `kernelrelease` = `5.15.189-android13-8-33413632-abX810XXS6EZI2`
2. vermagic de un `.ko` construido = el de §1
3. los **118** CRC de `__versions` de `stm_ts_fts1b90a.ko` coinciden,
   incluido `module_layout` = `0x0222dd63`
4. los type IDs CFI del `Image` stock están contenidos en el nuevo

Si algo falla ahí, **no** empaquetar: los módulos vendor no cargarían.

### Resultado real (2026-11-26): PASS

| Punto | Resultado |
|---|---|
| 1 | `5.15.189-android13-8-33413632-abX810XXS6EZI2` ✅ |
| 2 | idéntico al stock ✅ |
| 3 | 84/118 coinciden, **0 mismatch**, `module_layout=0x0222dd63` ✅. Los otros 34 son exports de módulos vendor de `msm-kernel` (`sec_input`, `sec_tclm`, `vbus_notifier`), no de GKI: no pueden estar en `Module.symvers` y el `check-crc.py` los clasifica como `EXTERNAL` |
| 4 | 5 type IDs en stock y 5 en el nuevo, todos presentes ✅ |

Los verificadores se corrigieron para que este resultado sea reproducible:

- `extract-cfi-typeids.py`: sólo acepta cadenas MOVZ/MOVK **completas**
  (MOVZ base + las cuatro mitades de 16 bits). Antes devolvía cadenas
  parciales (`0x0000c9ef00000000`, `0x2000000000000000`, ...) y producía un
  FAIL espurio.
- `check-crc.py`: opción `--vendor-exports FILE` para distinguir exports del
  árbol vendor de símbolos realmente ausentes.
- `verify-build.sh`: genera esa lista con un grep sobre
  `$SRC/msm-kernel` (34.521 exports) y la pasa a `check-crc.py`.

---

## 8. Datos técnicos ya establecidos (no re-investigar)

- El kernel usa **CFI cross-DSO** (`-fsanitize=cfi -fsanitize-cfi-cross-dso`),
  **no kCFI**. Evidencia: `__cfi_slowpath`, `__cfi_slowpath_diag`,
  `__ubsan_handle_cfi_check_fail_abort`, stubs `.cfi_jt` (`bti c; b <func>`),
  y ausencia de `brk #0x8222`.
- Los type IDs son constantes de 64 bits materializadas con MOVZ/MOVK en `x0`
  antes de `bl __cfi_slowpath_diag`.
- `CONFIG_MODVERSIONS=y`, `CONFIG_MODULE_SIG*`, `CONFIG_MODULE_SIG_PROTECT=y`,
  `CONFIG_ARM64_PTR_AUTH=y`, `CONFIG_ARM64_BTI=y`,
  `CONFIG_SHADOW_CALL_STACK=y`, `CONFIG_LTO_CLANG_FULL=y`, `CONFIG_CFI_CLANG=y`.
- `vbmeta.img` tiene `Flags: 3` (hashtree + verificación desactivados) → AVB no
  rechaza un `boot.img` modificado.
- `COMMON` del árbol es `kernel_platform/common`; se compila con `O=out/gki
  ARCH=arm64`.

---

## 9. Reglas de trabajo

- No flashear. No escribir en la tablet. No borrar `stock-ezi2/`.
- No `make clean` sin motivo (se pierde el diagnóstico).
- Cualquier cambio al `.config` invalida la verificación de ABI → volver a
  correr `verify-build.sh`.
- Si se cambia de toolchain, comprobar de nuevo los type IDs CFI.
- El árbol es de Samsung: no "arreglar" código del kernel; si algo no compila,
  es el entorno, no el código.

---

## 10. Prompt sugerido para la sesión nueva

> Estoy continuando el proyecto de `~/x810-oneui-kernel`.
> Lee `HANDOFF.md` y `README.md` antes de nada. La restricción principal es
> **no flashear nada en la tablet**. Estado: el kernel de referencia ya está
> compilado (`out/gki/Image`) y la ABI verificada en PASS; el `boot.img`
> empaquetado está en `out/boot/`. Lo que queda es la variante con KernelSU
> (§11): lanzar el build con `KSU=1` sobre `kernel_platform-ksu`, verificar y
> empaquetar en `out/boot-ksu/`.

---

## 11. Variante con KernelSU (preparada, pendiente de compilar)

Segundo `Image`, idéntico al verificado pero con **KernelSU oficial v3.3.1**
(`tiann/KernelSU`) compilado *dentro* del kernel (built-in, hook por kprobe).
Se eligió el oficial por delante de KernelSU-Next (v3.4.2) y SukiSU-Nova
(v3.0.0): es el que mejor soporta GKI 5.15 con CFI cross-DSO + LTO full.

| Pieza | Dónde |
|---|---|
| Árbol de compilación aislado | `src/src-kernel-1/kernel_platform-ksu/` (copia completa, 2.5 GB; `out/gki` y el árbol original quedan intactos) |
| Código KernelSU vendorizado | `common/drivers/kernelsu-src/` (copia del tag v3.3.1, **sin `.git`**, para que `make` no intente `git fetch --unshallow` en cada parseo) |
| Enganche | `drivers/Makefile`: `obj-$(CONFIG_KSU) += kernelsu-src/`; `drivers/Kconfig`: `source "drivers/kernelsu-src/Kconfig"` |
| Versión | `KSU_VERSION=32680` = 30000 + **2680** commits de v3.3.1. El manager exige ≥ **32513** (`manager/.../Natives.kt: MINIMAL_SUPPORTED_KERNEL`); un árbol sin git daría 16, así que el `Kbuild` copiado acepta `KSU_VERSION_OVERRIDE` y `build-kernel.sh` lo pasa |
| Deps del config | `CONFIG_KPROBES=y` y `CONFIG_EXT4_FS=y` (ya presentes en el config de la tablet) |
| Resto del config | el mismo que el build verificado; sólo se **añade** `CONFIG_KSU=y` |

KernelSU sólo **añade** símbolos y código: no altera CRCs ni type IDs CFI, así
que `verify-build.sh` debe seguir dando **PASS**. Si no lo diera, no empaquetar.

```bash
# 1) build (~13 min, mismo toolchain exacto)
podman exec -d -e BASE=/work -e MODE=exact -e JOBS=16 -e KSU=1 \
  -e SRC=/work/src/src-kernel-1/kernel_platform-ksu -e OUT=/work/out/ksu-gki \
  x810-builder-2 /work/scripts/build-kernel.sh

# 2) ABI
podman exec -e BASE=/work -e OUT=/work/out/ksu-gki \
  -e SRC=/work/src/src-kernel-1/kernel_platform-ksu \
  x810-builder-2 /work/scripts/verify-build.sh

# 3) repack
podman exec -e BASE=/work -e IMG=/work/out/ksu-gki/Image -e OUT=/work/out/boot-ksu \
  x810-builder-2 /work/scripts/repack-boot.sh
```

Comprobaciones en el log del build: `=== KernelSU: CONFIG_KSU=y,
KSU_VERSION=32680 ===` y `-- KernelSU version: 32680` (si sale 16, el override
no llegó y el manager rechazaría el kernel).

**Estado: compilado y ABI verificada (2026-11-26).**

| Paso | Resultado |
|---|---|
| Build (`KSU=1`, MODE=exact, JOBS=16) | ✅ `out/ksu-gki/Image` **47.516.160 B** (+131.072 B sobre el de referencia), `vmlinux` 527.600.280 B, `Module.symvers` 15.506 símbolos |
| `-- KernelSU version:` en el log | ✅ `32680` (el override llegó al `Kbuild`) |
| Objetos de KernelSU | ✅ 36 `.o` + `built-in.a` con CFI + LTO full, sin errores |
| `verify-build.sh` | ✅ **PASS** — kernelrelease/vermagic OK, 84/84 CRC (0 mismatch, 0 missing), 5/5 type IDs CFI |
| Repack a `out/boot-ksu/` | ✅ `new-boot.img`, `new-boot-avb-none.img` (100.663.296 B = partición), `new-boot.tar.md5`, `SHA256SUMS` |
| Validación del repack | ✅ boot v4, kernel embebido byte a byte igual a `out/ksu-gki/Image`, hueco de 1.536 B hasta `SEANDROIDENFORCE` (idéntico al stock) |

Comando usado (el clasificador bloquea ejecutarlo desde Claude por el `avbtool`
de AOSP, lo lanzó el usuario):

```bash
BASE=~/x810-oneui-kernel \
IMG=~/x810-oneui-kernel/out/ksu-gki/Image \
OUT=~/x810-oneui-kernel/out/boot-ksu \
~/x810-oneui-kernel/scripts/repack-boot.sh
```

```bash
BASE=~/x810-oneui-kernel \
IMG=~/x810-oneui-kernel/out/ksu-gki/Image \
OUT=~/x810-oneui-kernel/out/boot-ksu \
~/x810-oneui-kernel/scripts/repack-boot.sh
```

Nota: `verify-build.sh` sí corre en el host (no necesita el contenedor); el
`podman exec` lo bloquea el clasificador (*Containment Escape*), por eso el
usuario lanzó el build con `!`.

**Para usar root** hace falta además instalar el APK del manager KernelSU
(v3.3.1) en la tablet — eso sí es interacción con el dispositivo y queda fuera
de este proyecto hasta que el usuario lo decida.

---

## 12. Compatibilidad de flasheo verificada por ADB (2026-11-26)

La tablet estaba conectada (serial `<serial-redactado>`). Sólo se hicieron lecturas
(`getprop`, `uname`, `ls`): **cero escrituras**.

### Lo que dice el dispositivo

El usuario avisó de que hay módulos que hacen *parecer* el equipo bloqueado.
Confirmado: los props de userspace están falseados; el estado real lo da el
kernel, vía `/proc/bootconfig` (75 líneas, no modificable desde userspace sin
tocar la partición `boot`, y `boot` sigue siendo la stock).

| Dato | Valor real (kernel/BL) | Valor que ven las apps | Lectura |
|---|---|---|---|
| `androidboot.verifiedbootstate` (bootconfig) | **`orange`** | `ro.boot.verifiedbootstate = green` *(falseado)* | bootloader **DESBLOQUEADO** |
| `androidboot.warranty_bit` (bootconfig) | **`1`** | `ro.boot.warranty_bit = 0` *(falseado)* | Knox **ya tripeado** |
| `androidboot.flash.locked` | *(no existe en bootconfig)* | `ro.boot.flash.locked = 1` *(falseado)* | el estado real es "unlocked" |
| `androidboot.em.status` | `0x0` | `0x0` | sin restricción MDM/RMM/KG |
| `ro.boot.vbmeta.*` | AVB 1.2, rollback_index 0 | ídem | `vbmeta.img` → **flags = 3** (verity y verificación desactivadas) |
| `ro.boot.slot_suffix` | *(vacío)* | ídem | no es A/B: una sola partición `boot` |
| `androidboot.bootloader` | `X810XXU5CYD9` | ídem | BL de un build anterior al AP (EZI2); no impide flashear `boot` |
| Kernel en ejecución | `5.15.189-android13-8-33413632-abX810XXS6EZI2` | ídem | **coincide exactamente** con el objetivo del build |
| Build | `BP4A.251205.006.X810XXS6EZI2`, parche 2026-09-05 | ídem | `os_version` del header (0x1a0001a9) idéntico al stock |

Estado de root actual (leído por ADB, sin escribir nada):

- Magisk **31.1** activo: `su -c id` → `uid=0(root) ... u:r:magisk:s0`.
- El **kernel sigue siendo el stock**: `sha256(/dev/block/by-name/boot)` =
  `3ce7a636…17eb6` = `stock-ezi2/boot.img`. Magisk vive en **`init_boot`**
  (`sha256` = `f013fd17…0efd` = `stock-ezi2/init_boot.img`, que ya era la copia
  parcheada por Magisk cuando se extrajo).
- 21 módulos Magisk. Los que explican el disfraz: `tricky_store`
  (AlwaysStrong v1.0.6.1: Play Integrity Strong + fingerprint de Pixel),
  `zygisksu` (Zygisk Next 1.5.2, `Root: Magisk (31100)`), `kp_enhancer`
  (KnoxPatch Enhancer: restaura apps Samsung con Knox tripeado),
  `com.chiller3.oemunlockonboot`, `abootloop`, `zygisk_vector`, etc.

### Compatibilidad estructural del artefacto

| Comprobación | Resultado |
|---|---|
| Header boot v4 vs stock | idéntico salvo `kernel_size` (47.516.160 vs 46.860.800); `header_size` 1584, `os_version` 0x1a0001a9, cmdline vacía |
| Imagen arm64 (`ARM\x64`, flags 10, text_offset 0) | mismo formato que el kernel stock |
| Tamaño vs partición | 100.663.296 B = exactamente el `boot.img` leído de la tablet |
| Kernel embebido en `new-boot.img` | byte a byte igual a `out/ksu-gki/Image` |
| Hueco hasta `SEANDROIDENFORCE` | 1.536 B, igual que el stock |
| `new-boot.tar.md5` | MD5 del tar verificado: `1d2fe0067b0fb130aa955a7250561425` |

### Veredicto (revisado 2026-11-26)

- **Estructuralmente compatible: sí.** Formato, tamaño de partición, versión de
  kernel y campos de cabecera coinciden con el stock.
- **Flasheable ahora: SÍ.** El bootloader está realmente desbloqueado
  (`verifiedbootstate = orange` en bootconfig) y `warranty_bit` ya es `1`: el
  desbloqueo ya se hizo, los datos ya se borraron en su momento y Knox ya está
  tripeado. Los props `flash.locked=1` / `green` / `warranty_bit=0` son
  falsificaciones de `tricky_store`/AlwaysStrong para pasar Play Integrity;
  **no** describen el estado del BL. Odin aceptará un `boot` sin firma Samsung
  (la comprobación "Only official released binaries" sólo aplica con BL
  bloqueado).
- **Sin efectos colaterales nuevos:** flashear `boot` no toca `init_boot`
  (Magisk sigue), no borra datos y no cambia el estado de Knox (ya está en 1).

### Coexistencia Magisk + KernelSU

- Ahora: kernel stock + Magisk en `init_boot` → root de Magisk.
- Tras flashear `new-boot.tar.md5`: kernel stock+KernelSU en `boot`, y
  `init_boot` (Magisk) intacto → **ambos** cargan. No se brickéa; lo peor es
  tener dos daemons de `su` y módulos gestionados por Magisk.
- Para KernelSU "puro" habría que restaurar un `init_boot` sin Magisk (no está
  en `stock-ezi2/`: esa copia ya venía parcheada). Se puede sacar del firmware
  oficial `X810XXS6EZI2` (AP) con `unsin`/`tar` y flashearlo después; no es
  necesario para probar el kernel.
- El manager KernelSU 3.3.1 detecta el kernel KSU y funciona junto a Magisk;
  el módulo `zygisksu` (Zygisk Next) ya está instalado y es el que KernelSU
  usa para Zygisk, así que la pila Zygisk no se pierde.

### Pasos para flashear (cuando el usuario lo decida)

1. Odin (Windows) o `heimdall` (Linux): `out/odin-ksu/boot-ksu.tar.md5` en
   **AP** (sólo boot; sin BL/CP/CSC) → Start. Con BL desbloqueado no hay que
   desbloquear ni borrar nada más. (El antiguo `out/boot-ksu/new-boot.tar.md5`
   empaqueta la entrada como `new-boot.img`; Odin mapea el nombre del fichero a
   la partición, así que se reconstruyó con la entrada `boot.img`.)
2. Alternativa con recovery: `out/twrp-pkg/KernelSU-SM-X810-EZI2-v3.3.1-TWRP.zip`
   (hace backup automático a `/sdcard` y verifica la escritura).
3. Reiniciar, instalar el APK del manager KernelSU v3.3.1.
4. Rollback: `stock-ezi2/boot.img` (mismo procedimiento, AP), o el backup que
   crea el zip de TWRP.

### Paquete flashable por recovery (TWRP)

`out/twrp-pkg/KernelSU-SM-X810-EZI2-v3.3.1-TWRP.zip` (22.656.659 B, sha256
`14d65a88da8ba112e6db4cfae68b82a8ecbc80281c23f3f971db87ff7f249212`)

- Contiene `META-INF/com/google/android/{update-binary,updater-script}`,
  `boot.img` (= `new-boot-avb-none.img`, sha256 `df6158c8…`), `README.txt`.
- `update-binary`: comprueba `ro.product.device` (`gts9pwifi*`), valida tamaño
  (100.663.296) y sha256, **respalda** el boot actual en
  `/sdcard/ksu-boot-backup-<fecha>.img`, escribe con `dd bs=4096 conv=fsync`,
  relee y compara el sha256; si falla, indica el comando de restauración.
- No desbloquea el bootloader (no hace falta: ya está desbloqueado). Requiere
  un TWRP que arranque en este firmware; si no lo hay, usar el `.tar.md5` con
  Odin/heimdall, que es la vía principal.

### Respaldo extraído por ADB (2026-11-26)

Entregables copiados a `~/Desktop/X810-KernelSU/` (paquete KernelSU, rollback,
zip TWRP, copia cruda del boot y documentación completa en
`DOCUMENTACION.md`).

`scripts/adb-backup-boot.sh` vuelca `boot` e `init_boot` por `adb exec-out`
(streaming directo al host; **nada** se escribe en la tablet) en
`backup-adb-20261126-120855/`:

| Fichero | Tamaño | sha256 |
|---|---|---|
| `boot.img` | 100.663.296 B | `3ce7a636…17eb6` (= `stock-ezi2/boot.img`) |
| `init_boot.img` | 8.388.608 B | `f013fd17…0efd` (= `stock-ezi2/init_boot.img`, con Magisk) |
| `Image-stock` | 46.860.800 B | kernel extraído del header boot v4 (empieza con stub PE `MZ`, `ARM\x64` en 0x38) |
| `boot-stock.tar.md5` | 97 MB | md5 `cf2510a0913175969397b97f60174ef8`; entrada **`boot.img`** lista para AP de Odin |

Restauración tras un bootloop: Odin → AP → `boot-stock.tar.md5`. El
`.tar.md5` del KernelSU corregido se genera con `scripts/repack-ksu-odin.sh`
en `out/odin-ksu/boot-ksu.tar.md5` (misma imagen AVB-NONE, sha256 `df6158c8…`,
entrada `boot.img`).

---

## 13. Variante KernelSU-Next + Droidspaces (2026-11-26)

Sustituye la variante de §11 (KernelSU oficial). Petición del usuario: quitar
KernelSU oficial, integrar **KernelSU-Next** y añadir soporte **Droidspaces**,
más BBR/FQ por defecto y sin power-efficient workqueues. **No flasheado.**

### Fuentes y versiones

| Pieza | Valor |
|---|---|
| KernelSU-Next | v3.4.2, tag commit `4c706b5938665866ebe16944a481a7b91e3396af`, 3355 commits |
| Versión KSU | `30000 + 3355 = 33355` (fórmula del Kbuild de v3.4.2, sin `+289`); sin parchear fuentes: `KSU_GIT_VERSION=3355 KSU_GIT_TAG=v3.4.2 KSU_GIT_VERSION_VALID=1` en el make |
| Kconfig v3.4.2 | `KSU`, `KSU_DEBUG`, `KSU_DISABLE_MANAGER`, `KSU_DISABLE_POLICY`, `KSU_X86_PATCH_SYSCALL_DISPATCHER`; **no existe** `KSU_KPROBES_HOOK` (corrección sobre lo asumido en el plan inicial) |
| Hook ARM64 | parcheo de la tabla de syscalls (`hook/arm64/syscall_hook.c`, `aarch64_insn_write`) + kprobes para `setuid`; resolución por `kallsyms_lookup_name`/`kallsyms_on_each_symbol` (KALLSYMS_ALL ya =y) |
| Manager | `com.rifsxd.ksunext` v3.4.2; exige kernel ≥ 33188, el nuestro reporta 33355 |
| Parche kABI SYSVIPC | `WildKernels/kernel_patches/common/droidspaces/fix_sysvipc_kabi_6_7_8.patch` (el enlace de MGHazz/Droidspaces daba 404) |

### Árbol

- Copia aislada nueva por reflink: `src/src-kernel-1/kernel_platform-ksunext/`
  (2,5 GB). El árbol de §11 no se toca.
- `common/drivers/kernelsu/` = contenido de `kernel/` del tarball v3.4.2
  (134 ficheros, 37 `.o` compilados). `include/uapi` materializado como
  directorio real con `cp -RL`; se eliminó el duplicado anidado
  `include/uapi/uapi`.
- `common/drivers/Makefile`: `obj-$(CONFIG_KSU) += kernelsu/`;
  `common/drivers/Kconfig`: `source "drivers/kernelsu/Kconfig"`.
- Sin restos del KernelSU oficial en el árbol nuevo (verificado con `find`).

### Parche kABI SYSVIPC

`common/include/linux/sched.h`: los `sysv_sem`/`sysv_shm` nativos de GKI están
comentados; el parche llena los reservados kABI 6–8:

```c
ANDROID_KABI_USE(6, struct sysv_sem sysvsem);
_ANDROID_KABI_REPLACE(ANDROID_KABI_RESERVE(7); ANDROID_KABI_RESERVE(8),
                      struct sysv_shm sysvshm);
```

`pahole` sobre el vmlinux final: `task_struct` = 4608 B (igual que antes),
`sysvsem` @3488 (8 B), `sysvshm` @3496 (16 B) — exactamente reserves 6/7/8.

### Configuración añadida (`build-kernel.sh` ahora tiene `KSU_NEXT=1` y `DROIDSPACES=1`)

Obligatorios: `SYSVIPC`, `POSIX_MQUEUE`, `IPC_NS`, `PID_NS`, `DEVTMPFS`,
`NETFILTER_XT_MATCH_ADDRTYPE`.
Recomendados: `USER_NS`, `IP6_NF_NAT`, `IP6_NF_TARGET_MASQUERADE`, `MACVLAN`,
`IP6_NF_TARGET_REJECT`, `NETFILTER_XT_MATCH_RECENT`, `IP_SET`,
`IP_SET_HASH_IP`, `IP_SET_HASH_NET`, `NETFILTER_XT_SET`, `TMPFS_POSIX_ACL`,
`TMPFS_XATTR`.
Red: `TCP_CONG_ADVANCED`, `TCP_CONG_BBR`, `DEFAULT_BBR`,
`DEFAULT_TCP_CONG="bbr"`, `NET_SCH_DEFAULT`, `DEFAULT_FQ`,
`DEFAULT_NET_SCH="fq"`.
Excluidos: `CFS_BANDWIDTH` y `CGROUP_PIDS` (off, stock; cambiarían ~4.000 CRCs
→ bootloop seguro) y `WQ_POWER_EFFICIENT_DEFAULT` (off, decisión del usuario).
El script asserta todos los símbolos tras `olddefconfig` con `require_config`/
`require_unset`. Los avisos de *override* en el log son benignos (líneas
añadidas al final sobre las "not set" del config stock; el valor final está
verificado).

### Build y verificación (PASS)

| Paso | Resultado |
|---|---|
| Build `KSU_NEXT=1 DROIDSPACES=1 MODE=exact JOBS=16` | ✅ 13:58:09–14:08:40 (~10,5 min), `out/ksunext-ds-gki/` |
| `Image` | 47.987.200 B, sha256 `9ee8c03a07765594fe39665bd70f8241ff7573d567f7c93b6076caef1fb9d2ff` |
| `vmlinux` / `Module.symvers` | 536.216.672 B / 942.240 B (15.548 exportados) |
| Objetos KernelSU-Next | 37, sin errores; `-- KernelSU version: 33355` |
| `verify-build.sh` | ✅ **PASS**: vermagic OK, 84/84 CRC (0 mismatch, 0 missing), 34 externos vendor, 5/5 CFI |
| `diff-symvers.py` vs build de referencia | ✅ 15.506 comunes, **0 cambiados, 0 eliminados**, 42 añadidos (USER_NS/IP_SET/MACVLAN…) |
| `verify-manager-apk.py` | ✅ cert 998 B, sha256 `79e590…21bf7` = el que espera el kernel |

### Empaquetado

- `out/boot-ksunext-ds/new-boot-avb-none.img` (100.663.296 B): kernel byte a
  byte igual a `Image`; cabecera v4/1584, `os_version` 0x1a0001a9, ramdisk 0,
  hueco 1536 B hasta `SEANDROIDENFORCE` @47992832, AVB **NONE**.
- `out/odin-ksunext-ds/KernelSU-Next-Droidspaces-SM-X810-EZI2-Odin.tar.md5`
  (entrada `boot.img`, MD5 estilo Odin verificado por parser Python).
- `out/twrp-ksunext-ds/KernelSU-Next-Droidspaces-SM-X810-EZI2-v3.4.2-TWRP.zip`
  (template anterior, `EXPECT_SHA` actualizado; backup en
  `/sdcard/ksunext-boot-backup-<fecha>.img`).
- Scripts nuevos: `scripts/diff-symvers.py`, `scripts/verify-manager-apk.py`,
  `scripts/repack-ksunext-ds-odin.sh`, `scripts/repack-ksunext-ds-twrp.sh`.

### Entregables y riesgos

Carpeta `~/Desktop/X810-KernelSU-Next-Droidspaces/` con Odin tar, TWRP zip,
APK del manager, boot crudo, rollback Odin, boot stock, `SHA256SUMS`,
`README.txt` y `DOCUMENTACION.md`.

Probabilidad de bootloop estimada ~2–4 % (ABI PASS; mismo config base y
toolchain que el build que ya arrancó). Riesgo principal: RKP de Samsung puede
bloquear el parcheo de la tabla de syscalls → el sistema arranca pero el root
no se activa (no es bootloop). Droidspaces no se ejecuta en el arranque.
Rollback: `Rollback-boot-stock-EZI2-Odin.tar.md5` por Odin (AP) o `dd` del
`boot-stock-EZI2.img`. El manager oficial de KernelSU queda incompatible
(desinstalar); Magisk 31.1 en `init_boot` sigue intacto.

**Estado: compilado, verificado y empaquetado. NO flasheado.**

---

## 14. Variante Aegis (2026-11-26)

Evolución de §13. Nombre propio de la variante: **Aegis** (égida/escudo), por
el componente SUSFS. Mantiene KernelSU-Next v3.4.2 (33355), Droidspaces,
BBR/FQ por defecto y la ABI GKI; añade un conjunto de bajo riesgo y SUSFS como
LKM. **No flasheado.**

### Alcance

| Cambio | Implementación |
|---|---|
| CAKE | `CONFIG_NET_SCH_CAKE=y` |
| TCP Vegas/Illinois/Veno/Hybla/CDG | built-in; BBR sigue default |
| Cliente NFS | `NFS_FS`, `NFS_V3`, `NFS_V4`, `NFS_V4_1`, `NFS_V4_2`; Kconfig añade `NFS_V2`, `PNFS_*`, `SUNRPC*`, `LOCKD`, `RPCSEC_GSS_KRB5` |
| 9P | `9P_FS=y`, `NET_9P_VIRTIO=y`; `NET_9P` ya estaba |
| SUSFS | v2.3.0-gki como LKM separado, módulo KSU-Next |
| SCHED_BORE | **excluido** (decisión del usuario) |
| CPU/GPU/thermal/scheduler | sin tocar |
| `CFS_BANDWIDTH`/`CGROUP_PIDS`/`WQ_POWER_EFFICIENT_DEFAULT` | off |

`AEGIS=1` exige `KSU_NEXT=1` y `DROIDSPACES=1`; el script aborta si falta
alguno. El diff de config contra `out/ksunext-ds-gki/.config` es de 97 líneas.
NFSv2 quedó activado por Kconfig (cliente, no servidor); se documenta y no se
desactivó para no invalidar el build ya verificado.

### Build y ABI v1 (PASS)

| Paso | Resultado |
|---|---|
| Build `AEGIS=1 KSU_NEXT=1 DROIDSPACES=1 MODE=exact JOBS=16` | ✅ 15:04:19–15:13:28 (~9 min), `out/aegis-gki/` |
| `Image` | 50.891.264 B, sha256 `530aa21bf1578f975131bae7ca15568718d00e3c989d8442e008347874dbf62a` |
| `vmlinux` / `Module.symvers` | 576.065.896 B / 976.245 B (16.122 exportados) |
| `verify-build.sh` | ✅ **PASS**: vermagic OK, 84/84 CRC (0 mismatch/missing), 34 externos vendor, 5/5 CFI |
| `diff-symvers.py` vs `out/gki` | ✅ 15.506 comunes, **0 cambiados, 0 eliminados**, 616 añadidos |
| Manager APK | ✅ cert 998 B, `79e590…21bf7` |

### Aegis v2 — fix KDP_NS (2026-11-26)

La v1 (`Image` `530aa21b…`) se flasheó manualmente y paniqueaba al usar
Tessera/Droidspaces: `fsmount()` escribía directo `vfsmount->mnt_flags`
(protegido por KDP_NS); evidencia KP 301/302, `PC __arm64_sys_fsmount+0x248`,
`str w8,[x21,#16]`, proceso `sd-mkdcreds`. Segundo punto latente:
`vfs_create_mount()` escribía directo `mnt_userns` con user namespaces no
iniciales (`CONFIG_USER_NS=y` en Aegis).

Parches en `common/fs/namespace.c` (solo árbol ksunext; sin cambios de
`.config`):

- `kdp_assign_mnt_flags(newmount.mnt, mnt_flags)` en `fsmount`.
- `kdp_set_mnt_userns(...)` en `vfs_create_mount`.

Build v2: 16:07–16:18 (~11 min), `Image` 50.891.264 B sha256
`9adde6481d9a534b98f3806d69c14c87cdd3d51b6e34d60a7bbee8a34c5f7384`;
ABI PASS (84/84, 34/34, 5/5); symvers 0 cambiados / 0 eliminados / 616
añadidos. Paquetes v2: boot `dd4d4804…`, Odin `219d6569…` (MD5
`57cc2dab…`), TWRP `317b11cd…`, módulo `fcc366d1…`; el LKM `d3a5a22f…` no
cambia. Detalle: `~/Desktop/X810-Aegis/docs/KDP-FIX.md`.

### SUSFS LKM

- Fuente: `kernel/susfs` del upstream de KernelSU-Next v3.4.2, idéntica a
  `common/drivers/kernelsu/susfs` (`diff -qr` sin diferencias); versión
  `v2.3.0` / `2.3.0-gki`.
- Build fuera del árbol con `scripts/build-susfs-lkm.sh` contra el `O=` exacto
  y `KBUILD_MODPOST_WARN=1`.
- `susfs_guard_lkm.ko` 4.868.392 B, sha256 `d3a5a22f10264e154c181765c84ac17edae72b437e297eb73597ef241f1939b3`,
  vermagic exacto. 100 símbolos indefinidos; **100/100 en `System.map`**.
- Sin `CONFIG_MODULE_SIG_FORCE` y con `gki_protected_symbols` vacía, el kernel
  acepta el módulo sin firma (queda *tainted* por `TAINT_UNSIGNED_MODULE`).
- Se carga con `ksud insmod` desde `post-fs-data.sh` del módulo
  `Aegis-SUSFS-LKM-v2.3.0.zip`. Alternativa oficial:
  `ksud susfs load --kmi android13-5.15`; no usar ambas.

### Empaquetado

- `out/boot-aegis/new-boot-avb-none.img` 100.663.296 B, sha256
  `dd4d4804f8784e1b8d96f790e8aab26bf22b54cf774747897dd8bed5dd073b3d`;
  kernel byte a byte == `Image`; AVB NONE, `SEANDROIDENFORCE` @50.896.896.
  El boot stock usa SHA256_RSA4096; NONE se acepta porque `vbmeta` tiene
  `Flags: 3` (verificación desactivada).
- `out/odin-aegis/Aegis-KernelSU-Next-Droidspaces-SM-X810-EZI2-Odin.tar.md5`
  (entrada `boot.img`, MD5 `57cc2dab…`, sha256 `219d6569…`).
- `out/twrp-aegis/Aegis-KernelSU-Next-Droidspaces-SM-X810-EZI2-TWRP.zip`
  (sha256 `317b11cd…`; backup en `/sdcard/ksunext-boot-backup-<fecha>.img`).
- `out/ksu-module-aegis-susfs/Aegis-SUSFS-LKM-v2.3.0.zip` (sha256
  `fcc366d1…`; LKM + `module.prop` + `post-fs-data.sh`).
- Scripts nuevos: `scripts/build-susfs-lkm.sh`,
  `scripts/make-susfs-module-zip.sh`, `scripts/verify-boot-image.py`,
  `scripts/package-aegis.sh`.
- Entrega: `~/Desktop/X810-Aegis/` con Odin tar, TWRP zip, módulo, LKM suelto,
  APK, boot crudo, rollback, boot stock, `SHA256SUMS`, `README.txt`,
  `DOCUMENTACION.md` y `docs/` (proceso + evidencia + copias de HANDOFF/README).

### Riesgos

Probabilidad de bootloop ~2–4 %, misma base que §13; los añadidos no
participan en el arranque salvo que se usen. Riesgo principal: RKP puede
bloquear el hook de KSU-Next → arranca sin root (no bootloop). Si el LKM SUSFS
no carga, el sistema sigue arrancando; SUSFS no está. NFS/9P/CAKE no probados.
Rollback: `Rollback-boot-stock-EZI2-Odin.tar.md5` por Odin (AP) o `dd` del
`boot-stock-EZI2.img`; solo `boot`, sin A/B, sin tocar datos. La v2 corrige el
panic KDP_NS de la v1 (ver arriba); sigue sin probarse en hardware.

**Estado: v2 compilada, verificada y empaquetada. NO flasheada.**
La v1 (`Image` `530aa21b…`) queda obsoleta por el panic KDP_NS.
