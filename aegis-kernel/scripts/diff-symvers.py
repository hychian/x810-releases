#!/usr/bin/env python3
"""Compare two kernel Module.symvers files exported-symbol by exported-symbol.

Reports symbols whose CRC or export type changed, symbols that disappeared, and
counts symbols that are new.  A config change that preserves the GKI ABI must
show zero CRC/export changes and zero removals.

Usage: python3 -I diff-symvers.py <base.symvers> <new.symvers>
Exit: 0 if no CRC/export changes and no removals, 1 otherwise.
"""
import sys


def load(path):
    out = {}
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line or line.startswith("#"):
                continue
            parts = line.split("\t")
            if len(parts) < 2:
                continue
            crc, sym = parts[0], parts[1]
            export = parts[3] if len(parts) > 3 else ""
            module = parts[2] if len(parts) > 2 else ""
            out[sym] = (crc.lower(), export, module)
    return out


def main():
    base = load(sys.argv[1])
    new = load(sys.argv[2])

    changed = sorted(
        s for s in base.keys() & new.keys()
        if base[s][0] != new[s][0] or base[s][1] != new[s][1]
    )
    removed = sorted(base.keys() - new.keys())
    added = sorted(new.keys() - base.keys())

    print(f"base exports: {len(base)}")
    print(f"new exports : {len(new)}")
    print(f"common      : {len(base.keys() & new.keys())}")
    print(f"added       : {len(added)}")
    print(f"removed     : {len(removed)}")
    print(f"changed CRC/export: {len(changed)}")

    if changed:
        print("\nCHANGED:")
        for s in changed:
            b, n = base[s], new[s]
            print(f"  {s}: {b[0]} {b[1]} -> {n[0]} {n[1]}")
    if removed:
        print("\nREMOVED:")
        for s in removed:
            print(f"  {s} ({base[s][0]} {base[s][1]})")
    if added:
        print("\nadded symbols (first 40):")
        for s in added[:40]:
            print(f"  {s}")
        if len(added) > 40:
            print(f"  ... and {len(added) - 40} more")

    ok = not changed and not removed
    print("\nOK: no existing exported-symbol CRC changed" if ok else "\nFAIL: ABI drift detected")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
