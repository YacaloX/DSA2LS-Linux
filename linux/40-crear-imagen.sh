#!/usr/bin/env bash
#
# 40-crear-imagen.sh
# Crea la imagen ext4 de la raíz (linux/out/root.ext4) a partir del rootfs.
#
# Uso:
#   ./linux/40-crear-imagen.sh
#
# Variables:
#   ROOT_SIZE_MB=3072   tamaño de la imagen (debe caber en la partición p2)
#   ROOT_LABEL=root
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/lib.sh"
OUT="$HERE/out"
ROOTFS="${ROOTFS:-$OUT/root}"
ROOT_LABEL="${ROOT_LABEL:-root}"
ROOT_SIZE_MB="${ROOT_SIZE_MB:-3072}"

log()  { printf '\033[1;34m[40]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[40] WARN:\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[40] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[ -d "$ROOTFS" ] || die "No existe el rootfs $ROOTFS."
# /sbin/init suele ser un enlace absoluto (/lib/systemd/systemd): desde el
# host puede no resolverse aunque exista dentro del rootfs.
[ -x "$ROOTFS/sbin/init" ] || [ -L "$ROOTFS/sbin/init" ] || \
  warn "No veo /sbin/init en el rootfs."

# ---------------------------------------------------------------------------
# Calcular tamaño
# ---------------------------------------------------------------------------
USED_KB=$(du -sk "$ROOTFS" | cut -f1)
NEEDED_MB=$(( (USED_KB * 12 / 10) / 1024 + 256 ))   # +20 % +256 MiB de margen

if [ "$ROOT_SIZE_MB" -lt "$NEEDED_MB" ]; then
  warn "ROOT_SIZE_MB=$ROOT_SIZE_MB es pequeño; uso $NEEDED_MB MiB."
  ROOT_SIZE_MB="$NEEDED_MB"
fi
if [ "$ROOT_SIZE_MB" -gt 3200 ]; then
  warn "ROOT_SIZE_MB=$ROOT_SIZE_MB puede no caber en la eMMC de 4 GB (~3,3 GiB útiles)."
fi

log "Rootfs ocupa $((USED_KB/1024)) MiB; imagen de $ROOT_SIZE_MB MiB."

IMG="$OUT/root.ext4"

log "Creando $IMG (etiqueta $ROOT_LABEL)…"
mkfs_ext4 "$IMG" "$ROOT_LABEL" "$ROOT_SIZE_MB" "$ROOTFS"

# ---------------------------------------------------------------------------
# Verificación rápida
# ---------------------------------------------------------------------------
log "Comprobando estructura…"
if command -v debugfs >/dev/null 2>&1; then
  debugfs -R 'stat /sbin/init' "$IMG" 2>/dev/null | grep -q 'Inode:' \
    && log "/sbin/init presente."
  debugfs -R 'cat /etc/fstab' "$IMG" 2>/dev/null | grep -q 'LABEL=root' \
    && log "fstab usa LABEL=root."
fi

log "Listo: $IMG ($(du -h "$IMG" | cut -f1))"
log "Siguiente paso: ./linux/50-empaquetar-para-mfgtool.sh"
