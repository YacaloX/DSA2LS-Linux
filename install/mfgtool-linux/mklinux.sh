#!/bin/sh
#
# mklinux.sh — crea la tabla de particiones para Linux en la eMMC.
#
# Se ejecuta DENTRO del Linux en RAM de MfgTool (initramfs del fabricante),
# no en el host. No monta nada: las imágenes ext4 se escriben después con
# `pipe dd` desde ucl2.xml.
#
# Esquema (unidades MiB):
#   p1  offset 8,  tamaño 256, tipo 83  -> ext4 "boot"
#   p2  offset 264, resto,    tipo 83  -> ext4 "root"
#
# Uso:  sh mklinux.sh [/dev/mmcblk0]
#
set -e

DEV="${1:-/dev/mmcblk0}"

echo "== mklinux.sh =="
echo "Dispositivo: $DEV"

if [ ! -b "$DEV" ]; then
  echo "ERROR: $DEV no es un dispositivo de bloque." >&2
  exit 1
fi

# Tamaño total en MiB (solo informativo)
if command -v blockdev >/dev/null 2>&1; then
  BYTES=$(blockdev --getsize64 "$DEV" 2>/dev/null || echo 0)
  if [ "$BYTES" -gt 0 ] 2>/dev/null; then
    echo "Tamaño: $((BYTES / 1024 / 1024)) MiB"
  fi
fi

echo "Borrando tabla de particiones…"
dd if=/dev/zero of="$DEV" bs=1024 count=1 2>/dev/null || true
sync

echo "Creando p1 (boot, 256 MiB) y p2 (root, resto)…"
sfdisk --force -uM "$DEV" <<EOF
8,256,83
264,,83
EOF
sync

# Esperar a que el kernel cree los nodos de partición.
i=0
while [ "$i" -lt 20 ]; do
  if [ -b "${DEV}p1" ] && [ -b "${DEV}p2" ]; then
    break
  fi
  i=$((i + 1))
  sleep 1
done

echo "Tabla resultante:"
sfdisk -d "$DEV" 2>/dev/null || true
ls -l "${DEV}"* 2>/dev/null || true

if [ ! -b "${DEV}p1" ] || [ ! -b "${DEV}p2" ]; then
  echo "ERROR: no aparecen ${DEV}p1 / ${DEV}p2." >&2
  echo "Prueba a reiniciar el modo descarga y repetir el flasheo." >&2
  exit 1
fi

echo "Particiones listas."
