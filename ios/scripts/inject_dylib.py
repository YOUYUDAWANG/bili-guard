#!/usr/bin/env python3
"""
Minimal, safe Mach-O 64-bit LC_LOAD_DYLIB injector.
Verifies header padding before writing so it never corrupts __TEXT sections.
"""
import struct
import sys

MH_MAGIC_64 = 0xFEEDFACF
LC_SEGMENT_64 = 0x19
LC_LOAD_DYLIB = 0xC
LC_CODE_SIGNATURE = 0x1D


def inject_dylib(binary_path: str, dylib_install_name: str) -> None:
    data = bytearray(open(binary_path, "rb").read())
    magic, cputype, cpusub, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from(
        "<IIIIIIII", data, 0
    )
    if magic != MH_MAGIC_64:
        raise RuntimeError(f"Expected thin arm64 Mach-O (0xfeedfacf), got {hex(magic)}")

    off = 32
    earliest_sect_offset = len(data)
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == LC_LOAD_DYLIB:
            name_off = struct.unpack_from("<I", data, off + 8)[0]
            raw = data[off + name_off : off + cmdsize].split(b"\x00", 1)[0].decode("utf-8", "ignore")
            if raw == dylib_install_name:
                print(f"[inject_dylib] Already present: {dylib_install_name}")
                return
        elif cmd == LC_SEGMENT_64:
            nsects = struct.unpack_from("<I", data, off + 64)[0]
            so = off + 72
            for _ in range(nsects):
                sect_size, sect_offset = struct.unpack_from("<QI", data, so + 40)
                if sect_size > 0 and sect_offset > 0:
                    earliest_sect_offset = min(earliest_sect_offset, sect_offset)
                so += 80
        off += cmdsize

    name_bytes = dylib_install_name.encode("utf-8") + b"\x00"
    cmd_len = 24 + len(name_bytes)
    padded_len = (cmd_len + 7) & ~7
    pad_bytes = b"\x00" * (padded_len - cmd_len)

    insert_pos = 32 + sizeofcmds
    if insert_pos + padded_len > earliest_sect_offset:
        raise RuntimeError(
            f"Not enough header padding: need {padded_len} bytes at {insert_pos}, earliest section at {earliest_sect_offset}"
        )

    # Verify padding area is zeroed
    if any(b != 0 for b in data[insert_pos : insert_pos + padded_len]):
        raise RuntimeError("Header padding area is non-zero; refusing to overwrite.")

    lc = struct.pack("<IIIIII", LC_LOAD_DYLIB, padded_len, 24, 2, 0, 0) + name_bytes + pad_bytes
    data[insert_pos : insert_pos + padded_len] = lc
    struct.pack_into("<II", data, 16, ncmds + 1, sizeofcmds + padded_len)

    with open(binary_path, "wb") as f:
        f.write(data)
    print(f"[inject_dylib] Injected {dylib_install_name} (+{padded_len} bytes at {insert_pos}, padding left: {earliest_sect_offset - insert_pos - padded_len})")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(f"Usage: {sys.argv[0]} <macho-binary> <@executable_path/Frameworks/lib.dylib>")
        sys.exit(1)
    inject_dylib(sys.argv[1], sys.argv[2])
