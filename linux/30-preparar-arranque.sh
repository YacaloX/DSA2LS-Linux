#!/usr/bin/env bash
#
# 30-preparar-arranque.sh
# Extrae kernel/DTB/initramfs del rootfs, genera extlinux.conf y crea la
# imagen ext4 de la partición de arranque (linux/out/boot.ext4).
#
# Uso:
#   ./linux/30-preparar-arranque.sh
#
# Variables:
#   BOOT_LABEL=boot   ROOT_LABEL=root   BOOT_SIZE_MB=256
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/lib.sh"
OUT="$HERE/out"
ROOTFS="${ROOTFS:-$OUT/root}"
BOOTDIR="$OUT/boot"
BOOT_LABEL="${BOOT_LABEL:-boot}"
ROOT_LABEL="${ROOT_LABEL:-root}"
BOOT_SIZE_MB="${BOOT_SIZE_MB:-256}"
DTB_NAME="imx6dl-sabresd.dtb"

log()  { printf '\033[1;34m[30]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[30] WARN:\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[30] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[ -d "$ROOTFS" ] || die "No existe el rootfs $ROOTFS (ejecuta 20-crear-rootfs.sh)."

first_glob() { for f in $1; do [ -e "$f" ] && { echo "$f"; return 0; }; done; return 1; }

# ---------------------------------------------------------------------------
# 1. Localizar kernel, DTB e initramfs
# ---------------------------------------------------------------------------
KERNEL="$(first_glob "$ROOTFS/boot/vmlinuz-*")" || die "No hay vmlinuz en $ROOTFS/boot."
INITRD="$(first_glob "$ROOTFS/boot/initrd.img-*")" || die "No hay initrd en $ROOTFS/boot."

DTB="$(find "$ROOTFS/usr/lib" "$ROOTFS/boot" -type f -name "$DTB_NAME" \
        -print -quit 2>/dev/null || true)"
[ -n "${DTB:-}" ] || die "No encuentro $DTB_NAME en el rootfs (¿linux-image-armmp instalado?)."

log "Kernel : $KERNEL"
log "DTB    : $DTB"
log "Initrd : $INITRD"

mkdir -p "$BOOTDIR/extlinux"
cp -f "$KERNEL" "$BOOTDIR/zImage"
cp -f "$DTB"    "$BOOTDIR/$DTB_NAME"
cp -f "$INITRD" "$BOOTDIR/initrd.img"

# ---------------------------------------------------------------------------
# 2. extlinux.conf
# ---------------------------------------------------------------------------
cat > "$BOOTDIR/extlinux/extlinux.conf" <<EOF
DEFAULT linux
TIMEOUT 30
PROMPT 0

LABEL linux
    MENU LABEL Debian GNU/Linux (i.MX6DL)
    LINUX /zImage
    FDT /$DTB_NAME
    INITRD /initrd.img
    APPEND console=tty0 console=ttymxc0,115200 ignore_loglevel root=LABEL=$ROOT_LABEL rootwait rw panic=10 video=HDMI-A-1:1920x1080@60
EOF

log "extlinux.conf: root=LABEL=$ROOT_LABEL"

# ---------------------------------------------------------------------------
# 3. Imagen ext4 de arranque
# ---------------------------------------------------------------------------
IMG="$OUT/boot.ext4"
log "Creando $IMG (${BOOT_SIZE_MB} MiB, etiqueta $BOOT_LABEL)…"
# Opciones conservadoras para que U-Boot pueda leerla sin sorpresas.
mkfs_ext4 "$IMG" "$BOOT_LABEL" "$BOOT_SIZE_MB" "$BOOTDIR"

log "Contenido de la partición de arranque:"
find "$BOOTDIR" -maxdepth 2 -type f -printf '  %P (%s bytes)\n' | sort

# Comprobación de que cabe
USED=$(du -sb "$BOOTDIR" | cut -f1)
LIMIT=$((BOOT_SIZE_MB * 1024 * 1024))
[ "$USED" -lt "$LIMIT" ] || die "El contenido no cabe en ${BOOT_SIZE_MB} MiB."

log "Listo: $IMG"
log "Siguiente paso: ./linux/40-crear-imagen.sh"
