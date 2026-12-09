# Aegis-NS — variante mínima sin la pila de seguridad Samsung

Estado: **compilada y ABI PASS; NO empaquetada y NO flasheada** (2026-11-27).

## Qué es

Variante de Aegis v2 que apaga la pila de seguridad de Samsung en el kernel:

| Config | Estado | Efecto |
|---|---|---|
| `CONFIG_UH` | `n` | no se compila el micro-hypervisor Samsung (`drivers/uh/`, `uh_entry.o`) |
| `CONFIG_RKP` | `n` (cascada) | sin Real-time Kernel Protection |
| `CONFIG_KDP` | `n` (cascada) | sin Kernel Data Protection |
| `CONFIG_KDP_CRED` | `n` (cascada) | sin protección KDP de credenciales |
| `CONFIG_KDP_NS` | `n` (cascada) | sin protección KDP de namespaces/vfsmount |

Se mantienen compilados FIVE, PROCA, NGKSM/NGKPAD, KNOX_NCM, BBR/FQ, CAKE,
TCP CCs extra, NFS, 9P, KernelSU-Next y Droidspaces. NGKPAD pierde su detector
de hypervisor (su `uh_call` local pasa a ser un stub que devuelve 0), pero el
resto de Knox sigue igual.

La causa raíz del panic de la v1 (`CONFIG_KDP_NS` + `fsmount()`) desaparece al
apagar KDP. RKP tampoco puede interferir con los hooks de KernelSU.

## Cambio visible en "Kernel version"

`/proc/version` y el banner de `dmesg` muestran:

```
Linux version 5.15.189-android13-8-33413632-abX810XXS6EZI2-Aegis-NS (...)
```

**Importante:** solo cambia el texto mostrado. `uname -r`, `UTS_RELEASE`, el
`vermagic` y la ABI GKI siguen siendo los stock:

```
5.15.189-android13-8-33413632-abX810XXS6EZI2
```

Esto es deliberado: si se cambiara `CONFIG_LOCALVERSION`, el `vermagic` dejaría
de coincidir y los módulos vendor prebuilt no cargarían (sin pantalla/táctil).
El prefijo se define en `init/version.c` (`AEGIS_BANNER_SUFFIX`), activado por
el símbolo Kconfig `CONFIG_AEGIS_NS` (solo visible con `CONFIG_UH=n`).

## Cómo se construye

El flag nuevo es `AEGIS_NS=1` y exige `AEGIS=1` (que a su vez exige
`KSU_NEXT=1` y `DROIDSPACES=1`):

```bash
podman exec -i -e BASE=/work -e MODE=exact -e JOBS=16 \
  -e AEGIS=1 -e AEGIS_NS=1 -e KSU_NEXT=1 -e DROIDSPACES=1 \
  -e SRC=/work/src/src-kernel-1/kernel_platform-ksunext \
  -e OUT=/work/out/aegis-ns-gki \
  x810-builder-2 /work/scripts/build-kernel.sh
```

El script:

1. copia el `.config` stock y aplica el set Aegis;
2. añade `# CONFIG_UH is not set` y `CONFIG_AEGIS_NS=y`;
3. ejecuta `olddefconfig` y verifica que UH/RKP/KDP/KDP_CRED/KDP_NS quedaron
   fuera y que `CONFIG_AEGIS_NS=y` sobrevivió;
4. compila `Image` + módulos en `out/aegis-ns-gki/`.

## Verificación obligatoria tras compilar

```bash
cd ~/x810-oneui-kernel
OUT=$PWD/out/aegis-ns-gki \
SRC=$PWD/src/src-kernel-1/kernel_platform-ksunext \
bash scripts/verify-build.sh
```

Debe dar PASS:

- `kernelrelease` = `5.15.189-android13-8-33413632-abX810XXS6EZI2`
- vermagic de los `.ko` = el stock
- 84/84 CRCs GKI + 34/34 exports externos + 5/5 CFI

Además:

```bash
python3 -I scripts/diff-symvers.py \
  out/gki/Module.symvers out/aegis-ns-gki/Module.symvers
```

Esperado: `changed CRC/export: 0`, `removed: 0`. No debería perderse ningún
export porque `uh_call`, `kdp_*` y `rkp_*` no están exportados.

Si la ABI falla, **no se empaqueta**.

## Comprobaciones de configuración (antes de compilar)

- `bash -n scripts/build-kernel.sh` → OK.
- Dry-run de Kconfig (`conf --olddefconfig` sobre una copia del `.config` de
  Aegis v2 con las dos líneas nuevas): `CONFIG_UH` queda fuera, `RKP`, `KDP`,
  `KDP_CRED` y `KDP_NS` desaparecen, y `CONFIG_AEGIS_NS=y` se conserva.

Los builds `SEC_FACTORY` de Samsung ya usan `UH=n` (la opción depende de
`!SEC_FACTORY`), así que las rutas de compilación sin UH/RKP/KDP ya existen en
el árbol; no es una combinación inventada.

## Resultado de la compilación (2026-11-27)

- `out/aegis-ns-gki/Image`: **50.895.360 B**, sha256
  `304a22d5fd2e27128017dd60e57b32cef4c6cdb2ccfde91d9b145b1e5168709a`.
- `vmlinux`: 576.303.024 B; `Module.symvers`: 976.245 B, 16.122 exports.
- Módulos: `zram.ko`, `zsmalloc.ko`, `tcp_bic.ko`, `tcp_htcp.ko`,
  `tcp_westwood.ko`.
- `kernelrelease`: `5.15.189-android13-8-33413632-abX810XXS6EZI2` (stock).
- Banner embebido: `Linux version 5.15.189-...-Aegis-NS (...) #1 SMP PREEMPT
  Fri Nov 27 06:17:55 UTC 2026`.
- `verify-build.sh`: **PASS** — 84/84 CRC, 34/34 externos, 5/5 CFI.
- `diff-symvers.py`: **0 cambiados, 0 eliminados, 616 añadidos**.
- `.config`: `# CONFIG_UH is not set`, `CONFIG_AEGIS_NS=y`; `RKP`, `KDP`,
  `KDP_CRED` y `KDP_NS` ausentes.

No empaquetada y no flasheada.

## Riesgos

- **Arranque:** al desactivar UH/RKP/KDP se elimina código que el bootloader
  podría esperar. Con bootloader desbloqueado y AVB NONE no hay evidencia de
  que lo exija, pero no está probado en hardware. Estimación: ~5 % de
  bootloop; rollback disponible con `Rollback-boot-stock-EZI2-Odin.tar.md5`.
- **Seguridad:** se pierden las protecciones KDP/RKP. Knox ya está tripped;
  para GSI/LineageOS es irrelevante y para One UI puede afectar a apps Knox.
- **No es un GKI AOSP puro:** los módulos vendor de Samsung/QCOM siguen siendo
  necesarios; un `Image` AOSP no los cargaría.

## Qué no cambia

- FIVE, PROCA, NGKSM/NGKPAD y KNOX_NCM siguen activos (variante mínima).
- No se toca `CONFIG_LOCALVERSION` ni el `vermagic`.
- No se toca la tablet: sin flasheo, sin reboot, sin escrituras.
