# Aegis v2 — fix del panic KDP_NS en `fsmount`

**Galaxy Tab S9+ SM-X810 (gts9pwifi) — X810XXS6EZI2**
**Kernel 5.15.189-android13-8-33413632-abX810XXS6EZI2**

Fecha: 2026-11-26. Estado: **v2 compilada, ABI PASS, empaquetada. NO flasheada.**
La v1 fue flasheada manualmente por el usuario y provocó el panic; v2 no se
ha probado en hardware. El diagnóstico se hizo leyendo logs por ADB, sin
escrituras.

---

## 1. Síntoma

Al usar **Tessera con Droidspaces**, la tablet se congela y reinicia. No es un
cuelgue de la app: es un **kernel panic**.

Evidencia leída de `/data/log` (solo lectura por ADB):

`power_off_reset_reason.txt`:

```
2026-11-26 15:45:54-0400 | ON | KP | X810XXS6EZI2 / "RWC":"301",
  PANIC:synchronous external abort PC:__arm64_sys_fsmount+0x248/0x450
  LR:__arm64_sys_fsmount+0x23c/0x450
2026-11-26 15:46:53-0400 | ON | KP | X810XXS6EZI2 / "RWC":"302",
  PANIC:... mismo PC/LR
```

`full_lastkmsg_302.txt` (dos instancias, 39,5 s y 305,2 s):

```
Internal error: synchronous external abort: ffffffff96000010 [#1] PREEMPT SMP
pc : __arm64_sys_fsmount+0x248/0x450
lr : __arm64_sys_fsmount+0x23c/0x450
Code: 9418fa98 b94017e8 aa1603e0 f90013f7 (b90012a8)
x21: ffffff8032ddc800
Kernel panic - not syncing: synchronous external abort: Fatal exception
```

`b90012a8` es `str w8, [x21, #16]`; `x21` es el `struct vfsmount *` y el offset
16 es `mnt_flags`. El proceso que ejecuta la llamada es `sd-mkdcreds`, el
systemd del contenedor Droidspaces, no Tessera.

Secuencia en `prev_dump.log` (segundo KP):

```
304.608  loop53: detected capacity change from 0 to 16777216
304.676  EXT4-fs (loop53): mounted filesystem
304.744  avc: denied { find } ... scontext=u:r:droidspacesd:s0 ... permissive=1
305.173  audit: audit_lost=1455 audit_rate_limit=5 audit_backlog_limit=64
305.197  panic: __arm64_sys_fsmount, proceso sd-mkdcreds
```

Tessera solo lanza/abre el contenedor; el que llama a `fsmount` es systemd
dentro de Droidspaces.

---

## 2. Causa: KDP_NS protege `struct vfsmount`

Samsung KDP (Kernel Data Protection) con `CONFIG_KDP_NS=y` no usa el
`vfsmount` embebido en `struct mount`: asigna un `struct kdp_vfsmount`
separado desde `vfsmnt_cache` y protege sus campos en stage 2. Los offsets
protegidos son:

| Campo | Offset |
|---|---:|
| `mnt_root` | 0 |
| `mnt_sb` | 8 |
| `mnt_flags` | 16 |
| `mnt_userns` | 24 |

Las escrituras deben pasar por los accessors de Samsung, que llaman al
firmware con `uh_call()`: `kdp_assign_mnt_flags()`, `kdp_set_mnt_flags()`,
`kdp_clear_mnt_flags()`, `kdp_set_mnt_root_sb()`, `kdp_set_mnt_userns()`.

`SYSCALL_DEFINE3(fsmount)` tenía una escritura directa:

```c
newmount.dentry = dget(fc->root);
newmount.mnt->mnt_flags = mnt_flags;   /* str w8,[x21,#16] → abort */
```

La misma línea existe en el árbol stock de Samsung
(`kernel_platform/common/fs/namespace.c`). No la introdujo Aegis: Aegis solo
hizo alcanzable el path al habilitar Droidspaces (systemd usa `fsmount`).
Android normal no llama a `fsmount`, por eso el bug no se veía.

---

## 3. Segundo punto latente: `vfs_create_mount()` y `mnt_userns`

Mismo patrón, en `vfs_create_mount()`:

```c
if (!initial_idmapping(fs_userns))
#ifdef CONFIG_KDP_NS
    ((struct kdp_mount *)mnt)->mnt->mnt_userns = get_user_ns(fs_userns);
#else
    mnt->mnt.mnt_userns = get_user_ns(fs_userns);
#endif
```

Solo se ejecuta si el mount se crea en un **user namespace no inicial**. La
config base con la que se construyó el kernel que funcionaba tenía
`# CONFIG_USER_NS is not set`; Aegis activa `CONFIG_USER_NS=y` (recomendado por
Droidspaces). En el KP observado no se ejecutó —el fallo fue después, en el
store de `mnt_flags`— pero es el siguiente candidato al mismo abort. Se corrige
también.

---

## 4. Parches aplicados (solo árbol de build)

Fichero: `src/src-kernel-1/kernel_platform-ksunext/common/fs/namespace.c`.
El árbol stock no se toca. No hay cambios de `.config`.

### 4.1 `fsmount` (líneas 4127–4132)

```c
newmount.dentry = dget(fc->root);
#ifdef CONFIG_KDP_NS
    kdp_assign_mnt_flags(newmount.mnt, mnt_flags);
#else
    newmount.mnt->mnt_flags = mnt_flags;
#endif
```

### 4.2 `vfs_create_mount` (líneas 1123–1129)

```c
if (!initial_idmapping(fs_userns))
#ifdef CONFIG_KDP_NS
    kdp_set_mnt_userns(((struct kdp_mount *)mnt)->mnt,
               get_user_ns(fs_userns));
#else
    mnt->mnt.mnt_userns = get_user_ns(fs_userns);
#endif
```

---

## 5. Verificación en el binario v2

En el `vmlinux` de Aegis v2, `__arm64_sys_fsmount` ya no contiene el store
directo al `vfsmount`; tras `dget()` aparece la llamada inlined del accessor:

```
ffffffc00850dfe8  bl  lockref_get          ; newmount.dentry = dget(fc->root)
ffffffc00850dff8  mov w1, #21              ; NS_SET_FLAGS
ffffffc00850dffc  mov x2, x21              ; newmount.mnt
ffffffc00850e00c  bl  uh_call              ; kdp_assign_mnt_flags inlined
ffffffc00850e014  bl  vfs_clean_context
```

`fs/namespace.o` compilado después del parche referencia
`kdp_assign_mnt_flags` y `kdp_set_mnt_userns`; el build log muestra
`CC fs/namespace.o` en la compilación v2.

---

## 6. ABI

El parche es solo de código y no cambia `.config`:

| Verificación | Resultado |
|---|---|
| `verify-build.sh` | **PASS** |
| CRCs GKI | 84/84, 0 mismatch, 0 missing |
| Símbolos externos del módulo vendor | 34/34 |
| CFI type IDs | 5/5 |
| `diff-symvers.py` vs `out/gki` | 0 cambiados, 0 eliminados, 616 añadidos |

No se empaquetó nada si la ABI fallaba; pasó.

---

## 7. Artefactos v2

| Fichero | Tamaño | SHA256 |
|---|---:|---|
| `Image` | 50.891.264 B | `9adde6481d9a534b98f3806d69c14c87cdd3d51b6e34d60a7bbee8a34c5f7384` |
| `boot-aegis-EZI2.img` | 100.663.296 B | `dd4d4804f8784e1b8d96f790e8aab26bf22b54cf774747897dd8bed5dd073b3d` |
| Odin tar.md5 | 100.669.574 B | `219d6569c8be5585913fce1cd559d482d251c746971299de97db2330bc313b38` |
| TWRP zip | 22.994.600 B | `317b11cd44c85948b310900887d8baf48fe3d9791c3c0915a4e2b498748ea4e7` |
| Módulo SUSFS | 1.113.776 B | `fcc366d15722a885136de1e61766421fed06cdf5d3f0cb33e460655fbdd2075b` |
| `susfs_guard_lkm.ko` | 4.868.392 B | `d3a5a22f10264e154c181765c84ac17edae72b437e297eb73597ef241f1939b3` |

MD5 Odin: `57cc2dabfa19dcf91366b9b73d03c32b`.

El `susfs_guard_lkm.ko` es el mismo de v1 (no depende del parche); el zip del
módulo cambia de hash solo por el reempaquetado.

La v1 (`Image` sha256 `530aa21b…`) queda **obsoleta**: es la que provoca el
panic. No flashear v1.

---

## 8. Lo que NO se ha hecho

- **La v2 no se ha flasheado.** La v1 fue flasheada manualmente por el
  usuario y provocó el panic; no se ha vuelto a escribir en la tablet.
- No se ha probado v2 en hardware: ni arranque, ni Droidspaces, ni Tessera.
- No se ha reproducido el contenedor con systemd después del fix.
- No se ha tocado `stock-ezi2/`, `init_boot`, `vbmeta` ni datos.
- No se ha modificado el árbol OSRC original; el parche vive solo en
  `kernel_platform-ksunext`.

El rollback sigue siendo `Rollback-boot-stock-EZI2-Odin.tar.md5` (AP) o
`dd` del `boot-stock-EZI2.img`.
