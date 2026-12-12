#!/usr/bin/env bash
#
# mk-bootimg.sh — atajo para crear un boot.img Android con el kernel Debian
# (ruta B: conservar el U-Boot propietario de Android).
#
# Uso sin argumentos (usa linux/out/boot/):
#   ./linux/mk-bootimg.sh
#
# Uso avanzado (pasa las opciones a tools/mkbootimg.py):
#   ./linux/mk-bootimg.sh --kernel ... --dtb ... --ramdisk ... \
#       --cmdline "..." --out linux/out/boot-linux.img
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$HERE/.." && pwd)"
OUT="$HERE/out"
BOOT="$OUT/boot"
TOOL="$ROOT_DIR/tools/mkbootimg.py"

die() { printf '\033[1;31m[mk-bootimg] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[ -f "$TOOL" ] || die "Falta $TOOL"
command -v python3 >/dev/null 2>&1 || die "Falta python3"

DEFAULT_CMDLINE="console=ttymxc0,115200 root=/dev/mmcblk0p4 rootwait rw"
DEFAULT_OUT="$OUT/boot-linux.img"

# Si no se pasa nada, construimos con los ficheros de out/boot.
if [ $# -eq 0 ]; then
  [ -f "$BOOT/zImage" ] || die "No existe $BOOT/zImage (ejecuta 30-preparar-arranque.sh)"
  [ -f "$BOOT/imx6dl-sabresd.dtb" ] || die "No existe el DTB en $BOOT"
  set -- \
    --kernel  "$BOOT/zImage" \
    --dtb     "$BOOT/imx6dl-sabresd.dtb" \
    --ramdisk "$BOOT/initrd.img" \
    --cmdline "$DEFAULT_CMDLINE" \
    --out     "$DEFAULT_OUT"
fi

# Si el usuario no indica --out, añadimos uno por defecto.
if ! printf '%s\n' "$@" | grep -q '^--out$'; then
  set -- "$@" --out "$DEFAULT_OUT"
fi

python3 "$TOOL" "$@"
