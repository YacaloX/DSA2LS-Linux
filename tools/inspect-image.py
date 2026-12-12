#!/usr/bin/env python3
"""
inspect-image.py — inspecciona imágenes del firmware del Shuttle DSA2LS.

Detecta y describe:
  * uImage legacy de U-Boot (kernel / ramdisk)
  * Android boot image ("ANDROID!")
  * imágenes de arranque i.MX6 (IVT en 0x400)
  * sistemas de ficheros ext2/3/4 (superbloque en 1024)
  * tablas de particiones MBR
  * gzip y archivos cpio "newc"

Uso:
  python3 tools/inspect-image.py <fichero> [<fichero> ...]
  python3 tools/inspect-image.py --ext4 system.img
  python3 tools/inspect-image.py --mbr disco.img
"""

import argparse
import gzip
import io
import struct
import sys
import zlib

UIMAGE_MAGIC = 0x27051956
EXT4_MAGIC = 0xEF53


def u32le(b, off):
    return struct.unpack_from("<I", b, off)[0]


def describe_uimage(data):
    (magic, hcrc, timestamp, size, load, entry, dcrc,
     os_, arch, typ, comp, name) = struct.unpack(">IIIIIIIBBBB32s", data[:64])
    os_names = {5: "Linux"}
    arch_names = {2: "ARM"}
    type_names = {2: "kernel", 3: "ramdisk", 5: "firmware", 7: "flat dtb"}
    comp_names = {0: "none", 1: "gzip", 2: "bzip2", 3: "lzma", 5: "lzo"}
    print("  Formato      : uImage legacy de U-Boot")
    print(f"  Nombre       : {name.rstrip(chr(0).encode()).decode(errors='replace')}")
    print(f"  Tamaño datos : {size} bytes")
    print(f"  Carga/Entrada: 0x{load:08x} / 0x{entry:08x}")
    print(f"  OS/Arch/Tipo : {os_names.get(os_, os_)} / {arch_names.get(arch, arch)} / {type_names.get(typ, typ)}")
    print(f"  Compresión   : {comp_names.get(comp, comp)}")
    print(f"  Timestamp    : {timestamp}")
    if size and size <= len(data) - 64:
        payload = data[64:64 + size]
        if payload[:2] == b"\x1f\x8b":
            print("  Payload      : gzip")
            try:
                raw = gzip.decompress(payload)
                print(f"  Descomprimido: {len(raw)} bytes")
                if raw[:6] in (b"070701", b"070702"):
                    print("  Contenido    : cpio newc")
                    print(f"  Entradas     : {raw.count(b'070701') + raw.count(b'070702')}")
            except Exception as exc:  # noqa: BLE001
                print(f"  (no se pudo descomprimir: {exc})")


def describe_android(data):
    (magic, ksize, kaddr, rsize, raddr, ssize, saddr,
     tags, page, dt_size, unused, name, cmdline, img_id) = struct.unpack(
        "<8s10I16s512s32s", data[:608])
    print("  Formato      : Android boot image")
    print(f"  kernel       : {ksize} bytes @ 0x{kaddr:08x}")
    print(f"  ramdisk      : {rsize} bytes @ 0x{raddr:08x}")
    print(f"  second       : {ssize} bytes @ 0x{saddr:08x}")
    print(f"  tags         : 0x{tags:08x}")
    print(f"  page_size    : {page}")
    print(f"  dt_size      : {dt_size}")
    print(f"  name         : {name.rstrip(chr(0).encode()).decode(errors='replace')!r}")
    print(f"  cmdline      : {cmdline.split(chr(0).encode())[0].decode(errors='replace')}")
    pages = 1
    for sz in (ksize, rsize, ssize, dt_size):
        if sz:
            pages += (sz + page - 1) // page
    print(f"  tamaño calc. : {pages * page} bytes ({pages} páginas)")


def describe_imx(data):
    print("  Formato      : imagen de arranque i.MX (IVT)")
    print(f"  Primer word  : {data[:4].hex()}  (branch/relleno)")
    print(f"  IVT en 0x400 : {data[0x400:0x404].hex()}  "
          f"{'OK (d1 00 20 40)' if data[0x400:0x404] == bytes.fromhex('d1002040') else 'INESPERADO'}")
    if len(data) > 0x418:
        # IVT en 0x400. boot_data_ptr (0x410) y self_ptr (0x414) son
        # direcciones de carga, no offsets de fichero: se normalizan con
        # self_ptr - 0x400 (la IVT siempre está en el offset 0x400).
        self_ptr = u32le(data, 0x414)
        ptr = u32le(data, 0x410)
        off = ptr - (self_ptr - 0x400) if self_ptr >= 0x400 else ptr
        if 0 <= off <= len(data) - 8:
            start = u32le(data, off)
            length = u32le(data, off + 4)
            print(f"  Boot data    : start=0x{start:x} length={length} bytes"
                  f" (offset 0x{off:x})")
        else:
            print(f"  Boot data    : puntero 0x{ptr:x} no resoluble")


def describe_ext4(data):
    sb = 1024
    if len(data) < sb + 136:
        print("  (demasiado corto para superbloque ext4)")
        return False
    magic = struct.unpack_from("<H", data, sb + 56)[0]
    if magic != EXT4_MAGIC:
        return False
    inodes = u32le(data, sb + 0)
    blocks = u32le(data, sb + 4)
    log_bs = u32le(data, sb + 24)
    bpg = u32le(data, sb + 32)
    compat = u32le(data, sb + 92)
    incompat = u32le(data, sb + 96)
    ro = u32le(data, sb + 100)
    uuid = data[sb + 104:sb + 120].hex()
    label = data[sb + 120:sb + 136].rstrip(b"\x00").decode(errors="replace")
    print("  Formato      : ext2/3/4")
    print(f"  Etiqueta     : {label!r}")
    print(f"  UUID         : {uuid}")
    print(f"  Bloques      : {blocks} × {1 << (10 + log_bs)} B = "
          f"{blocks * (1 << (10 + log_bs)) / 2**20:.1f} MiB")
    print(f"  Inodos       : {inodes}, bloques/grupo: {bpg}")
    print(f"  Features     : compat=0x{compat:03x} incompat=0x{incompat:03x} ro=0x{ro:03x}")
    return True


def describe_mbr(data):
    if len(data) < 512 or data[510:512] != b"\x55\xaa":
        return False
    print("  Formato      : tabla de particiones MBR")
    types = {0x83: "Linux", 0x05: "Extendida", 0x0B: "FAT32", 0x0C: "FAT32 LBA",
             0x07: "NTFS/exFAT", 0xEE: "GPT protector"}
    for i in range(4):
        e = data[446 + i * 16:446 + (i + 1) * 16]
        status, ptype = e[0], e[4]
        lba, count = struct.unpack_from("<II", e, 8)
        if ptype == 0:
            continue
        print(f"    p{i+1}: tipo=0x{ptype:02x} ({types.get(ptype, '?')}) "
              f"inicio={lba * 512 // 2**20} MiB tam={count * 512 // 2**20} MiB")
    return True


def describe_gzip_cpio(data):
    if data[:2] == b"\x1f\x8b":
        print("  Formato      : gzip")
        try:
            raw = zlib.decompress(data, 16 + zlib.MAX_WBITS)
            print(f"  Descomprimido: {len(raw)} bytes")
            if raw[:6] in (b"070701", b"070702"):
                print("  Contenido    : cpio newc")
        except Exception:  # noqa: BLE001
            pass
    elif data[:6] in (b"070701", b"070702"):
        print("  Formato      : cpio newc")
        print(f"  Entradas     : {data.count(b'070701') + data.count(b'070702')}")


def inspect(path, force_ext4=False, force_mbr=False):
    print(f"\n=== {path} ===")
    try:
        with open(path, "rb") as f:
            data = f.read()
    except OSError as exc:
        print(f"  ERROR: {exc}")
        return
    print(f"  Tamaño       : {len(data)} bytes")

    if force_mbr:
        if not describe_mbr(data):
            print("  (no es una MBR válida)")
        return
    if force_ext4:
        if not describe_ext4(data):
            print("  (no es ext2/3/4)")
        return

    if data[:8] == b"ANDROID!":
        describe_android(data)
        return
    if len(data) >= 64 and struct.unpack(">I", data[:4])[0] == UIMAGE_MAGIC:
        describe_uimage(data)
        return
    if len(data) > 0x404 and data[0x400:0x404] == bytes.fromhex("d1002040"):
        describe_imx(data)
        return
    if describe_ext4(data):
        return
    if describe_mbr(data):
        return
    if len(data) > 1080:
        describe_gzip_cpio(data)
        return
    print("  Formato no reconocido.")


def main():
    ap = argparse.ArgumentParser(description="Inspeccionar imágenes del DSA2LS")
    ap.add_argument("files", nargs="+")
    ap.add_argument("--ext4", action="store_true", help="forzar lectura de ext4")
    ap.add_argument("--mbr", action="store_true", help="forzar lectura de MBR")
    args = ap.parse_args()
    for f in args.files:
        inspect(f, args.ext4, args.mbr)


if __name__ == "__main__":
    main()
