# `tools/` — utilidades Python

Dos scripts independientes (solo requieren Python 3.8+, sin dependencias) para
trabajar con las imágenes del DSA2LS.

---

## `inspect-image.py`

Identifica y describe imágenes:

- `uImage` legacy de U-Boot (kernel y ramdisk),
- `boot.img` / `recovery.img` de Android (`ANDROID!`),
- imágenes de arranque i.MX6 (IVT en `0x400`),
- sistemas de ficheros ext2/3/4,
- tablas MBR,
- gzip y archivos cpio `newc`.

```bash
# Detección automática
python3 tools/inspect-image.py \
  "Profiles/MX6DL Linux Update/OS Firmware/uImage" \
  "Profiles/MX6DL Linux Update/OS Firmware/files/android/boot.img"

# Forzar un tipo concreto
python3 tools/inspect-image.py --ext4 system.img
python3 tools/inspect-image.py --mbr disco.img
```

Ejemplo de salida para el `boot.img` original:

```
Formato      : Android boot image
kernel       : 4691472 bytes @ 0x10808000
ramdisk      : 184031 bytes @ 0x11800000
tags         : 0x10800100
page_size    : 2048
cmdline      : console=ttymxc0,115200 init=/init video=mxcfb0:dev=ldb,bpp=32 ...
```

---

## `mkbootimg.py`

Crea una imagen de arranque Android **sin SDK**: implementa el formato
`ANDROID!` en Python puro. Se usa para la **ruta B** (conservar el U-Boot
propietario de Android y arrancar Linux desde `boot.img`).

```bash
python3 tools/mkbootimg.py \
  --kernel  linux/out/boot/zImage \
  --dtb     linux/out/boot/imx6dl-sabresd.dtb \
  --ramdisk linux/out/boot/initrd.img \
  --cmdline "console=ttymxc0,115200 root=/dev/mmcblk0p4 rootwait rw" \
  --out     linux/out/boot-linux.img
```

Notas:

- Por defecto el DTB se **concatena al kernel** (`CONFIG_ARM_APPENDED_DTB=y`,
  activo en el kernel Debian `armmp`). Usa `--dtb-separate` para ponerlo en el
  campo `dt` de la cabecera.
- Direcciones por defecto, copiadas del `boot.img` original:
  kernel `0x10808000`, ramdisk `0x11800000`, tags `0x10800100`, página 2048.
- Avisa si la imagen supera 8 MiB (la partición `boot` de Android mide 8 MiB).
- `linux/mk-bootimg.sh` es un atajo que usa los ficheros de `linux/out/boot/`.

---

## Requisitos

```bash
python3 --version     # 3.8 o superior
```

No hace falta `pip install` ni el Android SDK.

---

## Probarlo con el firmware original

```bash
# Inspeccionar todo el paquete
find . -path ./analysis -prune -o -type f \( -name '*.img' -o -name '*.bin' -o -name 'uImage' -o -name '*.uboot' \) -print0 |
  xargs -0 -n1 python3 tools/inspect-image.py

# Verificar que un U-Boot generado es una imagen i.MX válida
python3 tools/inspect-image.py linux/out/u-boot-flash.imx
```
