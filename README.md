# x810-releases
Builds for the Samsung Galaxy Tab S9+ Wi-Fi (SM-X810): LineageOS and recovery

## Aegis kernel (One UI 8.5)

[`aegis-kernel/`](aegis-kernel/) holds the source for the Aegis kernel for
stock One UI 8.5 (X810XXS6EZI2): Samsung GKI 5.15.189 with KernelSU-Next
v3.4.2, Droidspaces and SUSFS v2.3.0 (LKM). It is the GPL source for any Aegis
binary published in this repository. See [`aegis-kernel/README.md`](aegis-kernel/README.md).
Not tested on hardware. It does not work on LineageOS.

## OTA (Updater de LineageOS)

Las builds de LineageOS 24.0 llevan `lineage.updater.uri` apuntando a
[`updater/gts9pwifi.json`](updater/gts9pwifi.json) en la rama `main`. Para publicar
una build (zip como Release + entrada en el JSON):

```bash
cd x810-releases && git checkout main
tools/publish-lineage.sh ~/lineage-24/out/target/product/gts9pwifi
```

`DRY_RUN=1` solo genera el JSON. Hace falta `gh` con permiso de escritura en este repo.
