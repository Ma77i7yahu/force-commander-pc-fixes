"""Append a code section to focom.exe and hook sites into it.

Usage: python addsec.py SRC DST OBJ.o NAME VA site=label[:origlen] ...
Each site gets "jmp label" (padded with nops to origlen, default 5).
"""
import os
import struct
import subprocess
import sys

BASE = 0x400000
BIN = r"G:\msys64\mingw64\bin"


def build(obj):
    syms = subprocess.run([BIN + r"\nm.exe", obj], capture_output=True, text=True, check=True).stdout
    lab = {ln.split()[2]: int(ln.split()[0], 16) for ln in syms.splitlines() if len(ln.split()) == 3}
    raw = obj[:-2] + ".bin"
    subprocess.run([BIN + r"\objcopy.exe", "-O", "binary", "-j", ".text", obj, raw], check=True)
    return open(raw, "rb").read(), lab


def main():
    src, dst, obj, name, va = sys.argv[1:6]
    va = int(va, 16)
    data = bytearray(open(src, "rb").read())
    code, lab = build(obj)
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    nsec = struct.unpack_from("<H", data, pe + 6)[0]
    opt = struct.unpack_from("<H", data, pe + 20)[0]
    st = pe + 24 + opt
    soi = pe + 24 + 56
    rva = struct.unpack_from("<I", data, soi)[0]
    assert rva + BASE == va, "image ends at 0x%X" % (rva + BASE)
    size = int(os.environ.get("SEC_SIZE", "1000"), 16)
    assert len(code) <= size
    hdr = st + 40 * nsec
    assert data[hdr:hdr + 40] == bytes(40)
    raw_ptr = len(data)
    assert raw_ptr % 0x200 == 0
    struct.pack_into("<8sIIIIIIHHI", data, hdr, name.encode().ljust(8, b"\0"), size, rva, size, raw_ptr,
                     0, 0, 0, 0, 0xE0000060)
    struct.pack_into("<H", data, pe + 6, nsec + 1)
    struct.pack_into("<I", data, soi, rva + size)
    data += code + bytes(size - len(code))

    secs = []
    for i in range(nsec):
        n, vsz, r, rsz, rp = struct.unpack_from("<8sIIII", data, st + 40 * i)
        secs.append((r, rsz, rp))

    def off(a):
        for r, rsz, rp in secs:
            if r <= a - BASE < r + rsz:
                return a - BASE - r + rp
        raise ValueError(hex(a))

    for spec in sys.argv[6:]:
        site, rest = spec.split("=")
        label, _, n = rest.partition(":")
        site = int(site, 16)
        n = int(n) if n else 5
        target = va + lab[label]
        o = off(site)
        patch = b"\xE9" + struct.pack("<i", target - (site + 5)) + b"\x90" * (n - 5)
        print("hook 0x%X -> 0x%X (%s) old %s" % (site, target, label, data[o:o + n].hex()))
        data[o:o + n] = patch
    open(dst, "wb").write(data)


if __name__ == "__main__":
    main()
