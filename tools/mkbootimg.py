#!/usr/bin/env python3
"""
mkbootimg.py — crea una imagen de arranque Android ("ANDROID!") para el
U-Boot propietario del DSA2LS (ruta B, docs/06 §9).

No necesita Android SDK: implementa el formato directamente.

Formato v0 (cabecera de 608 bytes, little-endian):
  magic[8], kernel_size, kernel_addr, ramdisk_size, ramdisk_addr,
  second_size, second_addr, tags_addr, page_size, dt_size, unused,
  name[16], cmdline[512], id[32]

Por defecto el DTB se CONCATENA al kernel (CONFIG_ARM_APPENDED_DTB=y en el
kernel Debian armmp), que es lo que mejor funciona con el `booti` de Freescale.

Ejemplo:
  tools/mkbootimg.py \
    --kernel  linux/out/boot/zImage \
    --dtb     linux/out/boot/imx6dl-sabresd.dtb \
    --ramdisk linux/out/boot/initrd.img \
    --cmdline "console=ttymxc0,115200 root=/dev/mmcblk0p4 rootwait rw" \
    --out     linux/out/boot-linux.img
"""

import argparse
import hashlib
import os
import struct
import sys

PAGE = 2048


def align(n, page):
    return (n + page - 1) // page * page


def read(path):
    with open(path, "rb") as f:
        return f.read()


def build(kernel, ramdisk, second, dtb, cmdline, page, name,
          kernel_addr, ramdisk_addr, second_addr, tags_addr, append_dtb):
    dt_size = 0
    if dtb and append_dtb:
        kernel = kernel + dtb
    elif dtb:
        dt_size = len(dtb)

    # id = SHA1 de las secciones (sin relleno), convención de Android.
    h = hashlib.sha1()
    for blob in (kernel, ramdisk, second):
        h.update(blob)
    img_id = h.digest()[:20].ljust(32, b"\x00")

    header = struct.pack(
        "<8s10I16s512s32s",
        b"ANDROID!",
        len(kernel), kernel_addr,
        len(ramdisk), ramdisk_addr,
        len(second), second_addr,
        tags_addr, page,
        dt_size, 0,
        name.encode()[:16],
        cmdline.encode()[:511],
        img_id,
    )
    assert len(header) == 608, len(header)

    out = bytearray()
    out += header + b"\x00" * (page - len(header))
    for blob in (kernel, ramdisk, second):
        if not blob:
            continue
        out += blob
        out += b"\x00" * (align(len(blob), page) - len(blob))
    if dt_size:
        out += dtb
        out += b"\x00" * (align(len(dtb), page) - len(dtb))
    return bytes(out)


def main():
    ap = argparse.ArgumentParser(description="Crear boot.img Android")
    ap.add_argument("--kernel", required=True)
    ap.add_argument("--ramdisk", default=None)
    ap.add_argument("--second", default=None)
    ap.add_argument("--dtb", default=None)
    ap.add_argument("--dtb-separate", action="store_true",
                    help="poner el DTB en el campo dt en vez de concatenarlo")
    ap.add_argument("--cmdline", default="console=ttymxc0,115200 root=/dev/mmcblk0p4 rootwait rw")
    ap.add_argument("--pagesize", type=int, default=PAGE)
    ap.add_argument("--name", default="")
    ap.add_argument("--kernel-addr", type=lambda x: int(x, 0), default=0x10808000)
    ap.add_argument("--ramdisk-addr", type=lambda x: int(x, 0), default=0x11800000)
    ap.add_argument("--second-addr", type=lambda x: int(x, 0), default=0x11700000)
    ap.add_argument("--tags-addr", type=lambda x: int(x, 0), default=0x10800100)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    for p in (args.kernel, args.ramdisk, args.second, args.dtb):
        if p and not os.path.isfile(p):
            sys.exit(f"No existe: {p}")

    kernel = read(args.kernel)
    ramdisk = read(args.ramdisk) if args.ramdisk else b""
    second = read(args.second) if args.second else b""
    dtb = read(args.dtb) if args.dtb else b""

    img = build(kernel, ramdisk, second, dtb, args.cmdline, args.pagesize,
                args.name, args.kernel_addr, args.ramdisk_addr,
                args.second_addr, args.tags_addr, not args.dtb_separate)

    with open(args.out, "wb") as f:
        f.write(img)

    print(f"Escrito {args.out}")
    print(f"  kernel  {len(kernel):>10} bytes  @ 0x{args.kernel_addr:08x}"
          + ("  (+DTB concatenado)" if dtb and not args.dtb_separate else ""))
    print(f"  ramdisk {len(ramdisk):>10} bytes  @ 0x{args.ramdisk_addr:08x}")
    if second:
        print(f"  second  {len(second):>10} bytes  @ 0x{args.second_addr:08x}")
    if dtb and args.dtb_separate:
        print(f"  dtb     {len(dtb):>10} bytes  (campo dt)")
    print(f"  page    {args.pagesize}")
    print(f"  total   {len(img):>10} bytes")
    if len(img) > 8 * 1024 * 1024:
        print("  AVISO: > 8 MiB; no cabe en la partición boot de Android (ruta B).",
              file=sys.stderr)


if __name__ == "__main__":
    main()
