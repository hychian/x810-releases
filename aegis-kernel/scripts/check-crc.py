#!/usr/bin/env python3
"""Compare a prebuilt vendor .ko's __versions CRCs with a built Module.symvers.

Usage: python3 -I check-crc.py Module.symvers vendor.ko [vendor.ko ...]
                                 [--vendor-exports FILE]

A vendor module may also version symbols exported by *other vendor modules*
(e.g. sec_input exports used by the touch driver).  Those cannot appear in the
GKI Module.symvers and are not an ABI problem.  Pass --vendor-exports with a
file of names exported by the vendor tree (one per line) so they are reported
as EXTERNAL instead of MISSING and do not fail the check.
"""
import struct
import sys


def parse_symvers(path):
    crcs = {}
    with open(path, "r", errors="replace") as f:
        for line in f:
            parts = line.split()
            if len(parts) >= 4 and parts[0].startswith("0x"):
                try:
                    crc = int(parts[0], 16) & 0xFFFFFFFF
                except ValueError:
                    continue
                crcs[parts[1]] = crc
    return crcs


def elf_sections(data):
    if data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        raise SystemExit("not a little-endian ELF64 file")
    (e_shoff,) = struct.unpack_from("<Q", data, 0x28)
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", data, 0x3A)
    raw = []
    for i in range(e_shnum):
        off = e_shoff + i * e_shentsize
        sh = struct.unpack_from("<IIQQQQIIQQ", data, off)
        raw.append(sh)
    strtab = raw[e_shstrndx]
    strdata = data[strtab[4]:strtab[4] + strtab[5]]
    out = {}
    for sh in raw:
        name_off = sh[0]
        end = strdata.find(b"\0", name_off)
        name = strdata[name_off:end].decode("ascii", "replace")
        out[name] = sh
    return out


def versions(path):
    data = open(path, "rb").read()
    secs = elf_sections(data)
    if "__versions" not in secs:
        return None, {}
    sh = secs["__versions"]
    off, size, entsize = sh[4], sh[5], sh[9]
    if entsize == 0:
        entsize = 64
    if size % entsize:
        raise SystemExit(f"{path}: odd __versions size {size}")
    result = {}
    for i in range(size // entsize):
        base = off + i * entsize
        crc = struct.unpack_from("<Q", data, base)[0] & 0xFFFFFFFF
        name = data[base + 8:base + entsize].split(b"\0")[0].decode("ascii", "replace")
        result[name] = crc
    return secs.get("__modinfo"), result


def vermagic(path):
    data = open(path, "rb").read()
    i = data.find(b"vermagic=")
    if i < 0:
        return None
    return data[i + 9:data.find(b"\0", i)].decode("ascii", "replace")


def main():
    args = sys.argv[1:]
    vendor_exports_path = None
    if "--vendor-exports" in args:
        i = args.index("--vendor-exports")
        try:
            vendor_exports_path = args[i + 1]
        except IndexError:
            raise SystemExit("--vendor-exports needs a file argument")
        del args[i:i + 2]
    if len(args) < 2:
        raise SystemExit(__doc__)

    vendor_exports = set()
    if vendor_exports_path:
        with open(vendor_exports_path, "r", errors="replace") as f:
            vendor_exports = {line.strip() for line in f if line.strip()}

    symvers_path = args[0]
    crcs = parse_symvers(symvers_path)
    print(f"{symvers_path}: {len(crcs)} exported symbols")
    if vendor_exports_path:
        print(f"vendor exports (external, not in GKI): {len(vendor_exports)} symbols")
    rc = 0
    for ko in args[1:]:
        print(f"\n== {ko}")
        print("vermagic:", vermagic(ko))
        _, vers = versions(ko)
        if not vers:
            print("no __versions section")
            continue
        missing, mismatch, ok, external = [], [], 0, []
        for name, crc in sorted(vers.items()):
            if name not in crcs:
                # A module may carry versions for symbols exported by other
                # vendor modules; those will not be in the vmlinux Module.symvers.
                if name in vendor_exports:
                    external.append((name, crc))
                else:
                    missing.append((name, crc))
                continue
            if crcs[name] == crc:
                ok += 1
            else:
                mismatch.append((name, crc, crcs[name]))
        print(f"versioned symbols: {len(vers)} | match: {ok} | "
              f"external vendor symbols: {len(external)} | "
              f"missing from Module.symvers: {len(missing)} | CRC mismatch: {len(mismatch)}")
        for name, crc in external[:5]:
            print(f"  EXTERNAL {name} (vendor export, {crc:#010x})")
        if len(external) > 5:
            print(f"  ... and {len(external) - 5} more vendor exports")
        for name, crc in missing[:20]:
            print(f"  MISSING {name} (module wants {crc:#010x})")
        for name, a, b in mismatch[:20]:
            print(f"  MISMATCH {name}: module {a:#010x} != built {b:#010x}")
        rc |= bool(missing or mismatch)
    return 1 if rc else 0


if __name__ == "__main__":
    sys.exit(main())
