#!/usr/bin/env python3
"""What every ELF file in an image links to and imports.

    docker create --name x <image>; docker export x | elf-facts.py - > facts.json

Reads a filesystem tar (`docker export`) and prints, for each ELF file: the
shared libraries it needs (DT_NEEDED), the symbols it imports (undefined
dynamic symbols) and the symbols it defines. 64-bit little-endian ELF only,
which is every file in the amd64 and arm64 images; anything else is listed
under "unparsed" so a claim never rests on a file this did not read.

It exists so a VEX statement that says "the vulnerable code is not in the
execute path" is a check that runs on every image, not a sentence. See
scripts/check-vex-claims.py. Standard library only; run it as `python3 -I`.
"""
import json
import struct
import sys
import tarfile

SHT_DYNSYM = 11
SHT_DYNAMIC = 6
DT_NEEDED = 1


def cstr(buf, off):
    end = buf.find(b"\0", off)
    return buf[off:end].decode("ascii", "replace")


def parse(data):
    if data[:4] != b"\x7fELF":
        return None
    if data[4] != 2 or data[5] != 1:  # 64-bit, little endian
        raise ValueError("not 64-bit little-endian ELF")
    (e_shoff,) = struct.unpack_from("<Q", data, 0x28)
    e_shentsize, e_shnum = struct.unpack_from("<HH", data, 0x3A)
    sections = []
    for i in range(e_shnum):
        off = e_shoff + i * e_shentsize
        name, typ, flags, addr, offset, size, link, info, align, entsize = struct.unpack_from("<IIQQQQIIQQ", data, off)
        sections.append({"type": typ, "offset": offset, "size": size, "link": link, "entsize": entsize})
    needed, undefined, defined = [], [], []
    for s in sections:
        if s["type"] == SHT_DYNAMIC:
            strtab = sections[s["link"]]
            strdata = data[strtab["offset"]: strtab["offset"] + strtab["size"]]
            for off in range(s["offset"], s["offset"] + s["size"], 16):
                tag, val = struct.unpack_from("<qQ", data, off)
                if tag == 0:
                    break
                if tag == DT_NEEDED:
                    needed.append(cstr(strdata, val))
        elif s["type"] == SHT_DYNSYM:
            strtab = sections[s["link"]]
            strdata = data[strtab["offset"]: strtab["offset"] + strtab["size"]]
            for off in range(s["offset"] + 24, s["offset"] + s["size"], 24):
                st_name, st_info, st_other, st_shndx, st_value, st_size = struct.unpack_from("<IBBHQQ", data, off)
                name = cstr(strdata, st_name)
                if not name:
                    continue
                (defined if st_shndx else undefined).append(name.split("@")[0])
    return {
        "needed": sorted(set(needed)),
        "undefined": sorted(set(undefined)),
        "defined": sorted(set(defined)),
    }


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else "-"
    tar = tarfile.open(fileobj=sys.stdin.buffer, mode="r|*") if src == "-" else tarfile.open(src)
    files, unparsed = {}, []
    for member in tar:
        if not member.isreg():
            continue
        fh = tar.extractfile(member)
        data = fh.read()
        if data[:4] != b"\x7fELF":
            continue
        path = "/" + member.name.lstrip("./")
        try:
            facts = parse(data)
        except (ValueError, struct.error):
            unparsed.append(path)
            continue
        facts["mentions"] = sorted({
            lib for lib in (b"libssl", b"libcrypto", b"libcurl", b"libgnutls")
            if lib in data
        } and [lib.decode() for lib in (b"libssl", b"libcrypto", b"libcurl", b"libgnutls") if lib in data])
        files[path] = facts
    json.dump({"files": files, "unparsed": sorted(unparsed)}, sys.stdout, indent=1, sort_keys=True)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
