#!/usr/bin/env bash
#
# 00-instalar-dependencias.sh
# Instala en el host Linux (Debian/Ubuntu/WSL2) todo lo necesario para
# compilar U-Boot, crear un rootfs armhf y empaquetar las imágenes.
#
# Uso:  ./linux/00-instalar-dependencias.sh
#
# Nota: requiere sudo. En WSL2 funciona igual (apt de la distro instalada).
#
set -euo pipefail

log()  { printf '\033[1;34m[00]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[00] WARN:\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[00] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] && SUDO="" || SUDO="sudo"

if [ -r /etc/os-release ]; then
  . /etc/os-release
  log "Distribución detectada: ${PRETTY_NAME:-desconocida}"
else
  warn "No puedo leer /etc/os-release; asumo Debian/Ubuntu."
fi

command -v apt-get >/dev/null 2>&1 || \
  die "Este script usa apt. En otra distro instala manualmente los paquetes del README."

PKGS=(
  # compilación
  build-essential git bison flex bc
  libssl-dev libncurses-dev libgnutls28-dev uuid-dev swig python3 python3-setuptools
  device-tree-compiler
  # toolchain ARM (los headers no vienen con --no-install-recommends)
  gcc-arm-linux-gnueabihf binutils-arm-linux-gnueabihf libc6-dev-armhf-cross
  # rootfs y emulación
  debootstrap qemu-user-static binfmt-support rsync debian-archive-keyring
  # imágenes y utilidades
  dosfstools e2fsprogs parted fdisk mtd-utils
  wget curl xz-utils zstd file vim-common xxd
)

# Opcionales (pueden no existir o llamarse distinto en cada suite).
OPT_PKGS=(adb fastboot android-tools-adb android-tools-fastboot xxd)

log "Actualizando índices de APT…"
# Un repositorio de terceros caído (p. ej. packages.microsoft.com en los
# runners de GitHub) no debe impedir el build: los paquetes vienen de Ubuntu.
$SUDO apt-get update -y || \
  warn "apt-get update devolvió error en algún repositorio; sigo con las listas disponibles."

log "Instalando paquetes…"
$SUDO apt-get install -y --no-install-recommends "${PKGS[@]}"

# Uno a uno: si un nombre no existe en esta distro, no bloquea a los demás.
for p in "${OPT_PKGS[@]}"; do
  $SUDO apt-get install -y --no-install-recommends "$p" >/dev/null 2>&1 || \
    warn "No se pudo instalar '$p' (opcional; se ignora)."
done

# binfmt_misc: necesario para ejecutar binarios armhf vía qemu durante el chroot.
if [ -d /proc/sys/fs/binfmt_misc ] && [ -w /proc/sys/fs/binfmt_misc/register ]; then
  log "binfmt_misc disponible."
else
  warn "binfmt_misc no está montado. En WSL2 puede requerir reiniciar la distro."
fi

log "Comprobando toolchain ARM…"
arm-linux-gnueabihf-gcc --version | head -n1 || \
  die "Falta arm-linux-gnueabihf-gcc. Instálalo con: sudo apt install gcc-arm-linux-gnueabihf"

log "Comprobando qemu-arm-static…"
if command -v qemu-arm-static >/dev/null 2>&1; then
  log "qemu-arm-static OK."
else
  warn "No encuentro qemu-arm-static. Instala qemu-user-static."
fi

# Comprobación real (no por versión): crear una imagen pequeña con -d.
# Evita falsos negativos por pipefail/grep -q y por formatos de versión.
log "Comprobando mkfs.ext4 con -d…"
_MKFS_TMP="$(mktemp -d)"
mkdir -p "$_MKFS_TMP/src" && : > "$_MKFS_TMP/src/x"
if truncate -s 4M "$_MKFS_TMP/t.ext4" 2>/dev/null && \
   mkfs.ext4 -q -F -d "$_MKFS_TMP/src" "$_MKFS_TMP/t.ext4" >/dev/null 2>&1; then
  log "e2fsprogs soporta 'mkfs.ext4 -d'."
else
  warn "e2fsprogs antiguo: 'mkfs.ext4 -d' no funciona. Actualiza e2fsprogs."
fi
rm -rf "$_MKFS_TMP"

log "Listo. Siguiente paso: ./linux/10-compilar-uboot.sh"
