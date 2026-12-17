# x810-releases

Builds for the Samsung Galaxy Tab S9+ Wi-Fi (SM-X810): LineageOS, the Aegis kernel and recovery.

## LineageOS OTA

LineageOS 24.0 builds set `lineage.updater.uri` to [`updater/gts9pwifi.json`](updater/gts9pwifi.json) on `main`, so the built-in Updater finds new releases. To publish a build (zip as a GitHub Release plus a JSON entry):

```bash
git checkout main
tools/publish-lineage.sh ~/lineage-24/out/target/product/gts9pwifi
```

`DRY_RUN=1` only writes the JSON. Needs `gh` with write access to this repository.

## Aegis kernel

- **For LineageOS 24**: `aegis-vX.Y.Z-lineage24` pre-releases. Install with [Aegis Flasher](https://github.com/hychian/aegis-flasher-rs) or from fastbootd. Source: `patches-aegis/` in the LineageOS repository.
- **For stock One UI 8.5** (X810XXS6EZI2): source in [`aegis-kernel/`](aegis-kernel/). Samsung GKI 5.15.189 with KernelSU-Next v3.4.2, Droidspaces and SUSFS v2.3.0. Not tested on hardware, and it does not work on LineageOS.

GPL-2.0 source for every kernel binary published here is linked above.
