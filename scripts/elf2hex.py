#!/usr/bin/env python3
# Copyright 2026 Maktab-e-Digital Systems Lahore.
# SPDX-License-Identifier: Apache-2.0
"""Turn a RISC-V ELF into a $readmemh image, and look up symbols in it.

No toolchain needed: an ELF64 little-endian file is read directly.  That is
what lets CI run cached test ELFs without installing a cross-compiler.

The image is one 64-bit word per line, addressed in words from --base, which
is how the ACT4 harness's RAM is declared (verif/ACT4/tb/tb_meds_s1_act.sv):

    python3 scripts/elf2hex.py test.elf -o test.hex --base 0x80000000
    python3 scripts/elf2hex.py test.elf --symbol tohost      # prints its address
"""
from __future__ import annotations

import argparse
import struct
import sys

PT_LOAD = 1
SHT_SYMTAB = 2
WORD = 8


class Elf:
    """Just enough of ELF64 little-endian: loadable segments and the symbol table."""

    def __init__(self, path: str) -> None:
        self.data = open(path, "rb").read()
        d = self.data
        if d[:4] != b"\x7fELF":
            raise ValueError(f"{path}: not an ELF file")
        if d[4] != 2 or d[5] != 1:
            raise ValueError(f"{path}: only ELF64 little-endian is supported")
        (self.entry, self.phoff, self.shoff, _flags, _ehsize, self.phentsize, self.phnum,
         self.shentsize, self.shnum, _shstrndx) = struct.unpack_from("<QQQIHHHHHH", d, 24)

    def segments(self):
        """Yield (physical address, bytes) for every loadable segment, zero-filled to memsz."""
        for i in range(self.phnum):
            off = self.phoff + i * self.phentsize
            p_type, _flags, p_offset, _vaddr, p_paddr, p_filesz, p_memsz, _align = \
                struct.unpack_from("<IIQQQQQQ", self.data, off)
            if p_type != PT_LOAD or p_memsz == 0:
                continue
            body = self.data[p_offset:p_offset + p_filesz]
            yield p_paddr, body + bytes(p_memsz - p_filesz)

    def symbols(self) -> dict[str, int]:
        out: dict[str, int] = {}
        for i in range(self.shnum):
            off = self.shoff + i * self.shentsize
            (_name, sh_type, _flags, _addr, sh_offset, sh_size, sh_link, _info, _align,
             sh_entsize) = struct.unpack_from("<IIQQQQIIQQ", self.data, off)
            if sh_type != SHT_SYMTAB or sh_entsize == 0:
                continue
            stroff = struct.unpack_from("<Q", self.data, self.shoff + sh_link * self.shentsize + 24)[0]
            for j in range(sh_size // sh_entsize):
                st_name, _info, _other, _shndx, st_value, _size = \
                    struct.unpack_from("<IBBHQQ", self.data, sh_offset + j * sh_entsize)
                end = self.data.index(b"\0", stroff + st_name)
                name = self.data[stroff + st_name:end].decode("ascii", "replace")
                if name:
                    out[name] = st_value
        return out


def to_hex(elf: Elf, base: int, size: int) -> str:
    """A $readmemh image of 64-bit words; only words inside [base, base+size) are kept."""
    words: dict[int, bytearray] = {}
    for addr, body in elf.segments():
        for k, byte in enumerate(body):
            a = addr + k
            if not base <= a < base + size:
                raise ValueError(f"segment byte at {a:#x} is outside RAM "
                                 f"[{base:#x}, {base + size:#x})")
            words.setdefault((a - base) // WORD, bytearray(WORD))[(a - base) % WORD] = byte
    lines, expect = [], None
    for idx in sorted(words):
        if idx != expect:
            lines.append(f"@{idx:x}")
        lines.append(f"{int.from_bytes(words[idx], 'little'):016x}")
        expect = idx + 1
    return "\n".join(lines) + "\n"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("elf")
    ap.add_argument("-o", "--output", help="write the $readmemh image here")
    ap.add_argument("--base", type=lambda s: int(s, 0), default=0x8000_0000,
                    help="address of RAM word 0 (default 0x80000000)")
    ap.add_argument("--size", type=lambda s: int(s, 0), default=0x0080_0000,
                    help="RAM size in bytes (default 8 MiB)")
    ap.add_argument("--symbol", action="append", default=[],
                    help="print the address of this symbol (repeatable)")
    args = ap.parse_args()

    try:
        elf = Elf(args.elf)
        if args.output:
            with open(args.output, "w") as f:
                f.write(to_hex(elf, args.base, args.size))
        if args.symbol:
            syms = elf.symbols()
            for name in args.symbol:
                if name not in syms:
                    print(f"error: {args.elf}: no symbol '{name}'", file=sys.stderr)
                    return 1
                print(f"{syms[name]:x}")
    except (ValueError, OSError, struct.error) as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
