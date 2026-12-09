#!/usr/bin/env python3
"""Verify a repacked SM-X810 boot image against the kernel Image it carries.

Checks (all must pass):
  - size == the boot partition size (100,663,296 bytes)
  - Android boot magic + v4 header (header_size 1584, page size 4096)
  - kernel_size matches the Image, and the embedded kernel is byte-identical
  - ramdisk_size == 0
  - os_version == 0x1a0001a9 (Android 13, 2026-09)
  - SEANDROIDENFORCE marker at the page-aligned end of the kernel
  - AVB footer present and its vbmeta Algorithm is NONE (unsigned footer;
    accepted because this unlocked device's vbmeta has verification disabled)

Usage: python3 -I scripts/verify-boot-image.py <boot.img> <Image>
Host-side only; never touches the device.
"""
import struct
import subprocess
import sys
from pathlib import Path

EXPECTED_SIZE = 100663296
EXPECTED_OS_VERSION = 0x1A0001A9
PAGE = 4096


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    boot_path, image_path = Path(sys.argv[1]), Path(sys.argv[2])
    avbtool = Path(__file__).with_name("avbtool")

    fail = 0

    def check(ok: bool, label: str, detail: str = "") -> None:
        nonlocal fail
        print(f"{'OK  ' if ok else 'FAIL'} {label}" + (f"  [{detail}]" if detail else ""))
        if not ok:
            fail = 1

    data = boot_path.read_bytes()
    image = image_path.read_bytes()

    check(len(data) == EXPECTED_SIZE, "partition size",
          f"{len(data)} == {EXPECTED_SIZE}" if len(data) == EXPECTED_SIZE
          else f"{len(data)} != {EXPECTED_SIZE}")
    check(data[:8] == b"ANDROID!", "boot magic")

    kernel_size, ramdisk_size, os_version, header_size = struct.unpack_from("<IIII", data, 8)
    header_version = struct.unpack_from("<I", data, 0x28)[0]
    signature_size = struct.unpack_from("<I", data, 0x62C)[0]

    check(header_version == 4, "header version", str(header_version))
    check(header_size == 1584, "header size", str(header_size))
    check(kernel_size == len(image), "kernel_size == Image size",
          f"{kernel_size} == {len(image)}" if kernel_size == len(image)
          else f"{kernel_size} != {len(image)}")
    check(ramdisk_size == 0, "ramdisk_size == 0", str(ramdisk_size))
    check(signature_size == 0, "boot signature_size == 0", str(signature_size))
    check(os_version == EXPECTED_OS_VERSION, "os_version",
          f"0x{os_version:08x}")

    check(data[PAGE:PAGE + kernel_size] == image, "embedded kernel == Image")

    marker_off = PAGE + ((kernel_size + PAGE - 1) // PAGE) * PAGE
    marker = data[marker_off:marker_off + 16]
    check(marker == b"SEANDROIDENFORCE", "SEANDROIDENFORCE marker",
          f"@ {marker_off}, got {marker!r}")

    # AVB footer (last 64 bytes) and its vbmeta header.
    footer = data[-64:]
    check(footer[:4] == b"AVBf", "AVB footer magic")
    if footer[:4] == b"AVBf":
        # AvbFooter is packed: magic[4], version major/minor (u32 each),
        # original_image_size, vbmeta_offset, vbmeta_size (u64 each).
        orig_size, vb_off, vb_size = struct.unpack_from(">QQQ", footer, 12)
        check(vb_off + vb_size <= len(data), "AVB vbmeta inside image",
              f"offset {vb_off}, size {vb_size}, original {orig_size}")
        check(data[vb_off:vb_off + 4] == b"AVB0", "AVB vbmeta magic")

    # avbtool is the authoritative parser. The stock boot uses SHA256_RSA4096;
    # this image uses NONE, which the unlocked device accepts because its
    # vbmeta has verification disabled (Flags: 3).
    proc = subprocess.run([sys.executable, "-I", str(avbtool), "info_image",
                           "--image", str(boot_path)],
                          capture_output=True, text=True)
    alg = ""
    for line in proc.stdout.splitlines():
        if line.startswith("Algorithm:"):
            alg = line.split(":", 1)[1].strip()
    check(proc.returncode == 0 and alg == "NONE", "AVB algorithm NONE",
          alg or proc.stderr.strip())

    print("=== BOOT VERIFY: PASS ===" if not fail else "=== BOOT VERIFY: FAIL ===")
    return fail


if __name__ == "__main__":
    sys.exit(main())
