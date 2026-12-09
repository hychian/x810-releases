#!/usr/bin/env python3
"""Verify the KernelSU-Next manager APK against the certificate the kernel
expects (EXPECTED_MANAGER_SIZE / EXPECTED_MANAGER_HASH compiled by its Kbuild).

The kernel (drivers/kernelsu/manager/apk_sign.c) parses the APK Signing Block,
takes the first certificate of the v2 signer and compares sha256(cert DER) and
the DER length.  This script does the same from userspace.

Usage: python3 -I verify-manager-apk.py <apk> [expected_size] [expected_hash]
Defaults match KernelSU-Next v3.4.2 (Kbuild: 0x3e6, 79e59011...21bf7).
"""
import hashlib
import struct
import sys

EOCD_MAGIC = b"PK\x05\x06"
SIG_BLOCK_MAGIC = b"APK Sig Block 42"
V2_ID = 0x7109871A


def u32(data, off):
    return struct.unpack_from("<I", data, off)[0]


def u64(data, off):
    return struct.unpack_from("<Q", data, off)[0]


def find_eocd(data):
    limit = min(len(data), 0xFFFF + 22)
    for i in range(limit):
        off = len(data) - 22 - i
        if off < 0:
            break
        if data[off:off + 4] == EOCD_MAGIC:
            comment_len = struct.unpack_from("<H", data, off + 20)[0]
            if off + 22 + comment_len == len(data):
                return off
    raise SystemExit("EOCD not found")


def main():
    apk = sys.argv[1]
    exp_size = int(sys.argv[2], 0) if len(sys.argv) > 2 else 0x3E6
    exp_hash = (sys.argv[3] if len(sys.argv) > 3 else
                "79e590113c4c4c0c222978e413a5faa801666957b1212a328e46c00c69821bf7")

    data = open(apk, "rb").read()
    eocd = find_eocd(data)
    cd_size = u32(data, eocd + 12)
    cd_off = u32(data, eocd + 16)
    if cd_off + cd_size != eocd:
        raise SystemExit("central directory does not end at EOCD")

    pairs_end = cd_off - 0x18
    if pairs_end < 0x20:
        raise SystemExit("no APK Signing Block")
    block_size = u64(data, pairs_end)
    if data[cd_off - 16:cd_off] != SIG_BLOCK_MAGIC:
        raise SystemExit("APK Sig Block 42 magic missing")
    if u64(data, cd_off - block_size - 8) != block_size:
        raise SystemExit("signing block size mismatch")

    pos = cd_off - block_size
    cert = None
    while pos < pairs_end:
        pair_len = u64(data, pos)
        pos += 8
        if pair_len < 4 or pos + pair_len > pairs_end:
            raise SystemExit("malformed signing block pair")
        pair_id = u32(data, pos)
        value = data[pos + 4:pos + pair_len]
        if pair_id == V2_ID:
            # signers: u32 len, then signer: u32 len, signed_data: u32 len ...
            signers_len = u32(value, 0)
            if signers_len > len(value) - 4:
                raise SystemExit("bad signers length")
            so = 4
            signer_len = u32(value, so)
            so += 4
            if signer_len > len(value) - so:
                raise SystemExit("bad signer length")
            sd_len = u32(value, so)
            so += 4
            sd = value[so:so + sd_len]
            # signed data: digests, certificates, additional attributes
            p = 0
            digests_len = u32(sd, p)
            p += 4 + digests_len
            certs_len = u32(sd, p)
            p += 4
            if certs_len == 0:
                raise SystemExit("no certificates in v2 signer")
            cert_len = u32(sd, p)
            p += 4
            cert = sd[p:p + cert_len]
        pos += pair_len

    if cert is None:
        raise SystemExit("no v2 signature block (0x7109871a) found")

    got_size = len(cert)
    got_hash = hashlib.sha256(cert).hexdigest()
    print(f"cert size : {got_size} (expected {exp_size})")
    print(f"cert hash : {got_hash}")
    print(f"expected  : {exp_hash}")
    ok = got_size == exp_size and got_hash == exp_hash
    print("OK: kernel will recognize this manager" if ok else "MISMATCH")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
