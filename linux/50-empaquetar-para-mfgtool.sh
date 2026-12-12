#!/usr/bin/env bash
#
# 50-empaquetar-para-mfgtool.sh
# Monta una carpeta lista para flashear con MfgTool2.exe en Windows:
#   - copia MfgTool2.exe, DLL y cfg.ini del paquete original
#   - copia los binarios del Linux en RAM (sin modificarlos)
#   - añade u-boot-flash.imx, boot.ext4, root.ext4, ucl2.xml y mklinux.sh
#
# Uso:
#   ./linux/50-empaquetar-para-mfgtool.sh
#   OUT_DIR=/ruta/DSA2LS-linux-flash ./linux/50-empaquetar-para-mfgtool.sh
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$HERE/.." && pwd)"
OUT="$HERE/out"
PROFILE="$ROOT_DIR/Profiles/MX6DL Linux Update/OS Firmware"
INSTALL="$ROOT_DIR/install/mfgtool-linux"
OUT_DIR="${OUT_DIR:-$ROOT_DIR/DSA2LS-linux-flash}"

log()  { printf '\033[1;34m[50]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[50] WARN:\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[50] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }

req_file() { [ -f "$1" ] || die "Falta $1"; }

req_file "$OUT/u-boot-flash.imx"
req_file "$OUT/boot.ext4"
req_file "$OUT/root.ext4"
req_file "$INSTALL/ucl2.xml"
req_file "$INSTALL/mklinux.sh"
req_file "$PROFILE/u-boot-mx6dl-sabresd.bin"
req_file "$PROFILE/uImage"
req_file "$PROFILE/initramfs.cpio.gz.uboot"
req_file "$ROOT_DIR/MfgTool2.exe"
req_file "$ROOT_DIR/MfgToolLib.dll"

case "$OUT_DIR" in
  ""|"/"|"."|"./"|".."|"../"|"$ROOT_DIR"|"$ROOT_DIR/")
    die "OUT_DIR no puede ser '$OUT_DIR' (se borraría el repo o el sistema)." ;;
esac

log "Preparando $OUT_DIR…"
rm -rf "$OUT_DIR"
DEST="$OUT_DIR/Profiles/MX6DL Linux Update/OS Firmware"
mkdir -p "$DEST"

# --- Herramienta y configuración (copia del paquete original) --------------
cp -f "$ROOT_DIR/MfgTool2.exe" "$ROOT_DIR/MfgToolLib.dll" "$OUT_DIR/"
cp -f "$ROOT_DIR/UICfg.ini" "$OUT_DIR/"

# cfg.ini propio: mismo chip/placa, lista Linux.
cat > "$OUT_DIR/cfg.ini" <<'EOF'
[profiles]
chip = MX6DL Linux Update

[platform]
board = SabreSD

[LIST]
name = Linux-DSA2LS
EOF

# --- Entorno de flasheo original (no se modifica) --------------------------
cp -f "$PROFILE/u-boot-mx6dl-sabresd.bin" "$DEST/"
cp -f "$PROFILE/uImage"                   "$DEST/"
cp -f "$PROFILE/initramfs.cpio.gz.uboot"  "$DEST/"

# --- Payload Linux ---------------------------------------------------------
cp -f "$OUT/u-boot-flash.imx" "$DEST/u-boot-flash.imx"
cp -f "$OUT/boot.ext4"        "$DEST/boot.ext4"
cp -f "$OUT/root.ext4"        "$DEST/root.ext4"
cp -f "$INSTALL/ucl2.xml"     "$DEST/ucl2.xml"
cp -f "$INSTALL/mklinux.sh"   "$DEST/mklinux.sh"
chmod +x "$DEST/mklinux.sh" 2>/dev/null || true

# --- Verificar que ucl2.xml solo referencia ficheros existentes ------------
log "Verificando referencias de ucl2.xml…"
MISSING=0
while IFS= read -r f; do
  [ -z "$f" ] && continue
  case "$f" in
    '$FILE') continue ;;
  esac
  if [ ! -e "$DEST/$f" ]; then
    warn "ucl2.xml referencia '$f' y no existe en OS Firmware/"
    MISSING=1
  fi
done < <(grep -oE 'file="[^"]+"' "$DEST/ucl2.xml" | sed 's/^file="//; s/"$//')
[ "$MISSING" -eq 0 ] || die "Faltan ficheros referenciados por ucl2.xml."

# --- Aviso de tamaño -------------------------------------------------------
ROOT_MB=$(( $(stat -c%s "$DEST/root.ext4") / 1048576 ))
log "root.ext4: ${ROOT_MB} MiB"
if [ "$ROOT_MB" -gt 3300 ]; then
  warn "La raíz puede no caber en una eMMC de 4 GB (p2 ≈ 3,3 GiB)."
fi

log "Carpeta MfgTool lista en:"
log "  $OUT_DIR"
log ""
log "En Windows:"
log "  1. Abre $OUT_DIR/MfgTool2.exe"
log "  2. Conecta AC puenteando el jumper de recuperación"
log "  3. Start → Cancel en 'Jumping to OS image' → espera verde"
log ""
log "Contenido de OS Firmware/:"
find "$DEST" -maxdepth 1 -type f -printf '  %f (%s bytes)\n' | sort
