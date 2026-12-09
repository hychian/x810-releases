#!/usr/bin/env python3
"""Extract the 64-bit CFI type IDs that the kernel materialises in x0 before a
`bl __cfi_slowpath_diag` (cross-DSO CFI).

The type ID is loaded with a MOVZ/MOVK chain into x0; this script scans a raw
arm64 Image (or a .ko / vmlinux) for such chains immediately followed by a BL.

Only chains that are *complete* are accepted: the last MOVZ in program order
sets the register (MOVZ zeroes everything else), and the instructions after it
must cover all four 16-bit lanes (0..3). Partial chains -- which happen when a
nearby, unrelated MOVK to x0 is picked up -- are rejected; they were the source
of bogus values such as 0x0000c9ef00000000.

Usage:
    python3 -I extract-cfi-typeids.py <file> [offset] [size]

Prints one value per line in hex.  Used to compare the stock kernel Image with
a freshly built one: identical sets mean the CFI type-ID set is unchanged.
"""
import struct
import sys

# How many instructions to look back from the BL.  The chain instructions can
# be interleaved with movk instructions that build other registers (x1/x2), so
# a handful of slots is not enough.
WINDOW = 24


def movz_movk(insn):
    if (insn >> 31) & 1 == 0:
        return None
    if (insn & 0x7F800000) == 0x52800000:
        return ("movz", (insn >> 21) & 3, (insn >> 5) & 0xFFFF, insn & 0x1F)
    if (insn & 0x7F800000) == 0x72800000:
        return ("movk", (insn >> 21) & 3, (insn >> 5) & 0xFFFF, insn & 0x1F)
    return None


def writes_x0(insn):
    # Heuristic: if the destination/transfer register field is 0 and the
    # instruction is not a compare/branch, treat it as writing x0.
    op = insn & 0xFC000000
    if op in (0x94000000, 0x14000000, 0x54000000, 0x34000000, 0x36000000):
        return False  # BL / B / B.cond / CBZ / TBZ
    if (insn & 0x7F000000) in (0x6B000000, 0x71000000):  # SUBS / CMP imm
        return False
    return (insn & 0x1F) == 0


def extract(data):
    vals = set()
    n = len(data)
    for off in range(4, n - 3, 4):
        insn = struct.unpack_from("<I", data, off)[0]
        if (insn & 0xFC000000) != 0x94000000:
            continue
        # Walk back collecting MOVZ/MOVK into x0 (program order afterwards).
        seq = []
        j = off - 4
        steps = 0
        while j >= 0 and steps < WINDOW:
            prev = struct.unpack_from("<I", data, j)[0]
            m = movz_movk(prev)
            if m and m[3] == 0:
                seq.append(m)
            elif writes_x0(prev):
                break
            j -= 4
            steps += 1
        seq.reverse()

        # The last MOVZ in program order is the base of the value.
        base = max((i for i, m in enumerate(seq) if m[0] == "movz"), default=None)
        if base is None:
            continue
        tail = seq[base:]
        # A complete chain covers every 16-bit lane.
        if {m[1] for m in tail} != {0, 1, 2, 3}:
            continue

        val = 0
        for kind, hw, imm, _ in tail:
            if kind == "movz":
                val = imm << (16 * hw)
            else:
                val = (val & ~(0xFFFF << (16 * hw))) | (imm << (16 * hw))
        vals.add(val)
    return vals


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    path = sys.argv[1]
    off = int(sys.argv[2], 0) if len(sys.argv) > 2 else 0
    size = int(sys.argv[3], 0) if len(sys.argv) > 3 else -1
    data = open(path, "rb").read()
    data = data[off:] if size < 0 else data[off:off + size]
    for v in sorted(extract(data)):
        print(f"{v:#018x}")


if __name__ == "__main__":
    main()
