#!/usr/bin/env bash
#
# 60-crear-imagen-sd.sh
# Crea una SD arrancable con Linux para el DSA2LS (ruta C, sin tocar la eMMC)
# o una imagen de disco equivalente (fichero .img) para grabarla después.
#
# Uso:
#   sudo ./linux/60-crear-imagen-sd.sh /dev/sdX
#   sudo ./linux/60-crear-imagen-sd.sh --img linux/out/dsa2ls-linux-sd.img
#
# Requiere haber ejecutado antes 10/20/30 (u-boot, rootfs, boot.ext4).
# Usa etiquetas propias (bootsd/rootsd) para no chocar con la eMMC.
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/lib.sh"
OUT="$HERE/out"
ROOTFS="${ROOTFS:-$OUT/root}"
BOOTDIR="$OUT/boot"
BOOT_SIZE_MB="${BOOT_SIZE_MB:-256}"
ROOT_SD_SIZE_MB="${ROOT_SD_SIZE_MB:-3072}"

log()  { printf '\033[1;34m[60]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[60] WARN:\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[60] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "Ejecuta con sudo."

# ---------------------------------------------------------------------------
# Argumentos: dispositivo (/dev/sdX) o fichero de imagen (--img salida.img)
# ---------------------------------------------------------------------------
MODE="device"
DEV=""
IMG=""
case "${1:-}" in
  --img|--imagen)
    MODE="image"
    IMG="${2:-}"
    [ -n "$IMG" ] || die "Uso: $0 --img salida.img"
    ;;
  "")
    die "Uso: $0 /dev/sdX | --img salida.img"
    ;;
  *)
    DEV="$1"
    ;;
esac

if [ "$MODE" = "device" ]; then
  [ -b "$DEV" ] || die "$DEV no es un dispositivo de bloque."

  # --- Seguridad: no permitir el disco del sistema ni dispositivos montados --
  ROOT_DISK="$(lsblk -no PKNAME "$(findmnt -no SOURCE /)" 2>/dev/null || true)"
  if [ -n "$ROOT_DISK" ] && [ "/dev/$ROOT_DISK" = "$DEV" ]; then
    die "$DEV contiene el sistema de ficheros raíz. Abortando."
  fi
  if lsblk -no MOUNTPOINT "$DEV" 2>/dev/null | grep -q .; then
    die "$DEV tiene particiones montadas. Desmonta antes de continuar."
  fi
else
  # --- Seguridad y normalización de la ruta de la imagen ---------------------
  case "$IMG" in
    ""|"/"|"."|"..") die "Ruta de imagen no válida: '$IMG'." ;;
  esac
  IMG_DIR="$(dirname "$IMG")"
  mkdir -p "$IMG_DIR"
  IMG="$(cd "$IMG_DIR" && pwd)/$(basename "$IMG")"
  [ -d "$IMG" ] && die "$IMG es un directorio."
  IMG_DIR="$(dirname "$IMG")"
fi

# -e no sirve para enlaces absolutos del rootfs (p. ej. /sbin/init ->
# /lib/systemd/systemd): al comprobarlos desde el host se resuelven contra el
# host, no contra el rootfs. -L acepta el enlace aunque el destino no exista.
for f in "$OUT/u-boot-flash.imx" "$ROOTFS/sbin/init" "$BOOTDIR/extlinux/extlinux.conf"; do
  [ -e "$f" ] || [ -L "$f" ] || die "Falta $f (ejecuta 10/20/30 antes)."
done

# ---------------------------------------------------------------------------
# Ajustar el tamaño de la raíz al contenido real del rootfs
# ---------------------------------------------------------------------------
USED_KB=$(du -sk "$ROOTFS" | cut -f1)
NEEDED_MB=$(( (USED_KB * 12 / 10) / 1024 + 256 ))
[ "$ROOT_SD_SIZE_MB" -ge "$NEEDED_MB" ] || {
  warn "ROOT_SD_SIZE_MB=$ROOT_SD_SIZE_MB < $NEEDED_MB; uso $NEEDED_MB."
  ROOT_SD_SIZE_MB="$NEEDED_MB"
}

if [ "$MODE" = "image" ]; then
  TOTAL_MB=$(( 8 + BOOT_SIZE_MB + ROOT_SD_SIZE_MB ))
  FREE_KB=$(df -Pk "$IMG_DIR" | awk 'NR==2 {print $4}')
  NEEDED_KB=$(( TOTAL_MB * 1024 ))
  if [ "$FREE_KB" -lt "$NEEDED_KB" ]; then
    die "Espacio insuficiente en $IMG_DIR: hacen falta ${TOTAL_MB} MiB y hay $((FREE_KB / 1024)) MiB."
  fi
else
  warn "Se va a BORRAR todo el contenido de $DEV"
  lsblk "$DEV" || true
  printf "¿Continuar? [escribe SI]: "
  read -r ans
  [ "$ans" = "SI" ] || die "Cancelado."
fi

# ---------------------------------------------------------------------------
# 1. Imagen de arranque con etiquetas de SD
# ---------------------------------------------------------------------------
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"; [ -n "${FSTAB_BAK:-}" ] && mv -f "$FSTAB_BAK" "$ROOTFS/etc/fstab" 2>/dev/null || true' EXIT

mkdir -p "$TMP/boot/extlinux"
cp -a "$BOOTDIR/." "$TMP/boot/"
sed -i 's/root=LABEL=[^ ]*/root=LABEL=rootsd/' "$TMP/boot/extlinux/extlinux.conf"

log "Creando imagen de arranque (etiqueta bootsd)…"
mkfs_ext4 "$TMP/bootsd.ext4" bootsd "$BOOT_SIZE_MB" "$TMP/boot"

# ---------------------------------------------------------------------------
# 2. Imagen raíz con fstab adaptado a las etiquetas de SD
# ---------------------------------------------------------------------------
FSTAB_BAK="$TMP/fstab.bak"
cp -a "$ROOTFS/etc/fstab" "$FSTAB_BAK"
sed -i 's/LABEL=root/LABEL=rootsd/; s/LABEL=boot/LABEL=bootsd/' "$ROOTFS/etc/fstab"

log "Creando imagen raíz (${ROOT_SD_SIZE_MB} MiB, etiqueta rootsd)…"
mkfs_ext4 "$TMP/rootsd.ext4" rootsd "$ROOT_SD_SIZE_MB" "$ROOTFS"

mv -f "$FSTAB_BAK" "$ROOTFS/etc/fstab"
FSTAB_BAK=""

# ---------------------------------------------------------------------------
# 3. Escribir la SD o generar la imagen de disco
# ---------------------------------------------------------------------------
BOOT_OFFSET_MB=8
ROOT_OFFSET_MB=$(( 8 + BOOT_SIZE_MB ))

if [ "$MODE" = "device" ]; then
  log "Escribiendo U-Boot en el offset 1024…"
  dd if=/dev/zero of="$DEV" bs=1M count=1 conv=fsync status=none
  # La imagen lleva 1 KiB de relleno; skip=2 + seek=2 deja el IVT en el byte 1024.
  dd if="$OUT/u-boot-flash.imx" of="$DEV" bs=512 seek=2 skip=2 conv=fsync status=none

  log "Creando particiones (p1=boot ${BOOT_SIZE_MB}M, p2=rootsd)…"
  # Los tamaños con sufijo funcionan en util-linux antiguo y nuevo
  # (la opción -uM se eliminó en util-linux 2.41).
  sfdisk --force "$DEV" <<EOF
${BOOT_OFFSET_MB}MiB,${BOOT_SIZE_MB}MiB,83
${ROOT_OFFSET_MB}MiB,,83
EOF
  sync
  partprobe "$DEV" 2>/dev/null || true
  sleep 1

  P1="${DEV}1"
  P2="${DEV}2"
  # En algunos lectores USB los nodos se llaman sdX1/sdX2; en NVMe/mmc, pN.
  [ -b "$P1" ] || P1="${DEV}p1"
  [ -b "$P2" ] || P2="${DEV}p2"

  log "Escribiendo boot.ext4 en $P1…"
  dd if="$TMP/bootsd.ext4" of="$P1" bs=1M conv=fsync status=none

  log "Escribiendo root.ext4 en $P2 (puede tardar)…"
  dd if="$TMP/rootsd.ext4" of="$P2" bs=1M conv=fsync status=progress

  sync
  log "SD lista: $DEV"
  log "Insértala en el DSA2LS y arranca (ver docs/08 para forzar el arranque)."
else
  log "Creando imagen de disco (${TOTAL_MB} MiB): $IMG…"
  rm -f "$IMG"
  truncate -s "${TOTAL_MB}M" "$IMG"

  # U-Boot en el offset 1024 (el fichero lleva 1 KiB de relleno: skip=2).
  dd if="$OUT/u-boot-flash.imx" of="$IMG" bs=512 seek=2 skip=2 \
     conv=notrunc,fsync status=none

  # Tabla de particiones sobre el propio fichero (sfdisk acepta ficheros).
  sfdisk --force "$IMG" <<EOF
${BOOT_OFFSET_MB}MiB,${BOOT_SIZE_MB}MiB,83
${ROOT_OFFSET_MB}MiB,,83
EOF

  log "Escribiendo partición de arranque en el offset ${BOOT_OFFSET_MB} MiB…"
  dd if="$TMP/bootsd.ext4" of="$IMG" bs=1M seek="$BOOT_OFFSET_MB" \
     conv=notrunc,fsync status=none

  log "Escribiendo raíz en el offset ${ROOT_OFFSET_MB} MiB (puede tardar)…"
  dd if="$TMP/rootsd.ext4" of="$IMG" bs=1M seek="$ROOT_OFFSET_MB" \
     conv=notrunc,fsync status=progress
  sync

  # --- Verificación rápida -------------------------------------------------
  log "Comprobando tabla de particiones…"
  sfdisk -d "$IMG"
  if xxd -s 0x400 -l 4 -p "$IMG" | grep -qi d1002040; then
    log "IVT de U-Boot en 0x400 OK."
  else
    warn "No encuentro el IVT d1002040 en 0x400; revisa u-boot-flash.imx."
  fi

  log "Imagen lista: $IMG ($(du -h "$IMG" | cut -f1))"
  log "Grábala con: sudo dd if=$IMG of=/dev/sdX bs=4M conv=fsync status=progress"
fi
