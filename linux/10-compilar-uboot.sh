#!/usr/bin/env bash
#
# 10-compilar-uboot.sh
# Compila U-Boot mainline para la placa i.MX6 SABRE-SD (base del Shuttle
# DSA2LS) y deja una imagen flasheable en linux/out/u-boot-flash.imx.
#
# Uso:
#   ./linux/10-compilar-uboot.sh                 # rama estable por defecto
#   UBOOT_REF=v2024.10 ./linux/10-compilar-uboot.sh
#   ./linux/10-compilar-uboot.sh --fragment fastboot
#
# Salida:
#   linux/out/u-boot-flash.imx    imagen i.MX (IVT en 0x400) para boot0/SD
#   linux/out/u-boot-build.txt    variante y tamaño
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$HERE/.." && pwd)"
SRC="$HERE/src/u-boot"
OUT="$HERE/out"
UBOOT_REF="${UBOOT_REF:-v2024.10}"
UBOOT_URL="${UBOOT_URL:-https://source.denx.de/u-boot/u-boot.git}"
CROSS="${CROSS_COMPILE:-arm-linux-gnueabihf-}"
DEFCONFIG="${UBOOT_DEFCONFIG:-mx6sabresd_defconfig}"
FRAGMENT=""
BOOT_FRAGMENT="$HERE/uboot-boot.fragment"
PATCH_DIR="$HERE/patches"

log()  { printf '\033[1;34m[10]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[10] WARN:\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[10] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --fragment) FRAGMENT="${2:-}"; shift 2 ;;
    -h|--help)  sed -n '2,20p' "$0"; exit 0 ;;
    *) die "Argumento desconocido: $1" ;;
  esac
done

mkdir -p "$OUT" "$HERE/src"

command -v "${CROSS}gcc" >/dev/null 2>&1 || \
  die "No encuentro ${CROSS}gcc. Ejecuta antes 00-instalar-dependencias.sh"

# ---------------------------------------------------------------------------
# 1. Código fuente
# ---------------------------------------------------------------------------
if [ -d "$SRC/.git" ]; then
  log "Actualizando U-Boot en $SRC…"
  git -C "$SRC" fetch --depth 1 origin "$UBOOT_REF" || true
  git -C "$SRC" checkout -q FETCH_HEAD 2>/dev/null || true
else
  log "Clonando U-Boot ($UBOOT_REF)…"
  rm -rf "$SRC"
  git clone --depth 1 --branch "$UBOOT_REF" "$UBOOT_URL" "$SRC" || {
    warn "El tag/rama $UBOOT_REF no existe; clono la rama master."
    rm -rf "$SRC"
    git clone --depth 1 "$UBOOT_URL" "$SRC"
  }
fi

# Partimos siempre de un arbol limpio y aplicamos los parches del proyecto:
# calibracion DDR del DSA2LS y seleccion del DTB imx6dl tambien en MX6Solo.
git -C "$SRC" checkout -q -- . 2>/dev/null || true
PATCH_NAMES=""
PATCH_SHA256="none"
for P in "$PATCH_DIR"/*.patch; do
  [ -f "$P" ] || continue
  log "Aplicando parche $(basename "$P")..."
  git -C "$SRC" apply "$P" || die "No se pudo aplicar $(basename "$P")"
  PATCH_NAMES="${PATCH_NAMES:+$PATCH_NAMES,}$(basename "$P")"
done
if [ -n "$PATCH_NAMES" ]; then
  PATCH_SHA256="$(cat "$PATCH_DIR"/*.patch | sha256sum | awk '{print $1}')"
fi

# ---------------------------------------------------------------------------
# 2. Configuración
# ---------------------------------------------------------------------------
log "Aplicando $DEFCONFIG…"
make -C "$SRC" O="$SRC/build" "$DEFCONFIG"

# Fragmento de arranque (sysboot + initrd) y, opcionalmente, otro extra
# (p. ej. fastboot para UUU).
[ -f "$BOOT_FRAGMENT" ] || die "No existe el fragmento $BOOT_FRAGMENT"
FRAGS=("$BOOT_FRAGMENT")
if [ -n "$FRAGMENT" ]; then
  FRAG="$HERE/uboot-${FRAGMENT}.fragment"
  [ -f "$FRAG" ] || die "No existe el fragmento $FRAG"
  FRAGS+=("$FRAG")
fi
log "Aplicando fragmento(s): $(for f in "${FRAGS[@]}"; do basename "$f"; done | paste -sd' ' -)…"
# merge_config.sh toma el PRIMER argumento como configuración base y el resto
# como fragmentos; hay que pasarle el .config del defconfig como base.
BASE_CFG="$SRC/build/.config"
KCONFIG_CONFIG="$BASE_CFG" \
  "$SRC/scripts/kconfig/merge_config.sh" -m -O "$SRC/build" "$BASE_CFG" "${FRAGS[@]}"
make -C "$SRC" O="$SRC/build" olddefconfig

# El arranque Linux (sysboot + extlinux.conf + zImage + initrd) necesita estas
# opciones; si el fragmento o el defconfig dejan de aplicarlas, fallamos aquí.
MISSING_CFG=""
for opt in CMD_SYSBOOT FS_EXT4 CMD_EXT4 CMD_BOOTZ SUPPORT_RAW_INITRD USE_BOOTCOMMAND \
           DM_MMC BLK FSL_USDHC SPL_MMC SPL_LOAD_FIT SPL_LEGACY_BLOCK \
           SYS_MMCSD_RAW_MODE_U_BOOT_USE_SECTOR SUPPORT_EMMC_BOOT \
           SPL_SYS_MALLOC SPL_FIT_IMAGE_TINY; do
  grep -q "^CONFIG_${opt}=y" "$SRC/build/.config" || MISSING_CFG="$MISSING_CFG $opt"
done
[ -z "$MISSING_CFG" ] || die "Faltan opciones de arranque en .config:$MISSING_CFG"
if grep -q '^CONFIG_SPL_MMC_TINY=y' "$SRC/build/.config"; then
  die "CONFIG_SPL_MMC_TINY no debe estar activo: rompe el cambio de particion en SPL"
fi
grep -q '^CONFIG_SYS_MMCSD_RAW_MODE_U_BOOT_SECTOR=0x8a$' "$SRC/build/.config" \
  || die "CONFIG_SYS_MMCSD_RAW_MODE_U_BOOT_SECTOR debe ser 0x8a (FIT en 0x11400)"
grep -q '^CONFIG_BOOTCOMMAND=.*sysboot mmc 3:1' "$SRC/build/.config" \
  || die "CONFIG_BOOTCOMMAND no contiene 'sysboot mmc 3:1' (revisa $BOOT_FRAGMENT)"
log "Opciones de arranque verificadas (sysboot, ext4, bootz, initrd raw, MMC SPL)."

# ---------------------------------------------------------------------------
# 3. Compilación
# ---------------------------------------------------------------------------
JOBS="$(nproc 2>/dev/null || echo 4)"
log "Compilando con $JOBS hilos…"
make -C "$SRC" O="$SRC/build" -j"$JOBS" CROSS_COMPILE="$CROSS" \
  || die "La compilación de U-Boot falló."

# ---------------------------------------------------------------------------
# 4. Elegir la imagen flasheable
# ---------------------------------------------------------------------------
B="$SRC/build"
IMG=""
KIND=""

# Preferimos la imagen completa con DCD (sin SPL); si no existe, la combinada.
for cand in u-boot-dtb.imx u-boot.imx u-boot-with-spl.imx; do
  if [ -f "$B/$cand" ]; then
    IMG="$B/$cand"; KIND="$cand"; break
  fi
done
[ -n "$IMG" ] || die "No se generó ninguna imagen .imx en $B"

cp -f "$IMG" "$OUT/u-boot-flash.imx"

# La ROM del i.MX6 lee el IVT en el byte 1024 del dispositivo. U-Boot mainline
# genera la imagen SPL "raw" con el IVT en 0x0 (se escribiría con seek=2 sin
# skip); aquí la normalizamos al formato del fabricante (1 KiB de relleno + IVT
# en 0x400) para que valga el mismo `seek=2 skip=2` en MfgTool, UUU y en el
# script de SD.
IVT_400="$(xxd -s 0x400 -l 4 -p "$OUT/u-boot-flash.imx" 2>/dev/null || true)"
IVT_0="$(xxd -s 0 -l 4 -p "$OUT/u-boot-flash.imx" 2>/dev/null || true)"
IVT_OFF="0x400"

if [ "$IVT_400" = "d1002040" ]; then
  log "IVT detectado en 0x400 (imagen i.MX válida)."
elif [ "$IVT_0" = "d1002040" ]; then
  log "Imagen raw (IVT en 0x0); añado 1 KiB de relleno para moverlo a 0x400…"
  { dd if=/dev/zero bs=1024 count=1 status=none; cat "$OUT/u-boot-flash.imx"; } \
    > "$OUT/u-boot-flash.imx.tmp"
  mv -f "$OUT/u-boot-flash.imx.tmp" "$OUT/u-boot-flash.imx"
  log "IVT movido a 0x400; se escribe con seek=2 skip=2."
else
  IVT_OFF="desconocido"
  warn "No veo el IVT ni en 0x0 ni en 0x400; revisa la imagen antes de flashear."
fi

# En una build con SPL, el SPL carga el FIT de U-Boot del sector indicado por
# CONFIG_SYS_MMCSD_RAW_MODE_U_BOOT_SECTOR. Tras el relleno, el FIT debe seguir
# estando justo ahí; si no, la placa se queda muda tras el SPL.
UBOOT_OFF=""
case "$KIND" in
  *with-spl*)
    SECTOR="$(sed -n 's/^CONFIG_SYS_MMCSD_RAW_MODE_U_BOOT_SECTOR=//p' \
      "$B/.config" | head -n1)"
    if [ -n "$SECTOR" ]; then
      UBOOT_OFF=$((SECTOR * 512))
      if [ "$(xxd -s "$UBOOT_OFF" -l 4 -p "$OUT/u-boot-flash.imx" 2>/dev/null || true)" = "d00dfeed" ]; then
        log "FIT de U-Boot en 0x$(printf '%x' "$UBOOT_OFF") (sector $SECTOR): OK."
      else
        warn "El SPL espera U-Boot en 0x$(printf '%x' "$UBOOT_OFF") (sector $SECTOR), pero no hay FIT allí."
      fi
    else
      warn "No pude leer CONFIG_SYS_MMCSD_RAW_MODE_U_BOOT_SECTOR de .config."
    fi
    ;;
esac

SIZE=$(stat -c%s "$OUT/u-boot-flash.imx")
{
  echo "source=$KIND"
  echo "size=$SIZE"
  echo "size_kb=$((SIZE/1024))"
  echo "ivt_offset=$IVT_OFF"
  if [ -n "$UBOOT_OFF" ]; then
    echo "uboot_offset=0x$(printf '%x' "$UBOOT_OFF")"
  fi
  echo "flash=dd bs=512 seek=2 skip=2"
  echo "ref=$UBOOT_REF"
  if [ -n "$PATCH_NAMES" ]; then
    echo "patches=$PATCH_NAMES"
    echo "patches_sha256=$PATCH_SHA256"
  fi
  echo "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "$OUT/u-boot-build.txt"

log "Imagen: $OUT/u-boot-flash.imx ($KIND, $((SIZE/1024)) KiB)"
[ "$SIZE" -le 1048576 ] || \
  warn "Ocupa más de 1 MiB: algunas eMMC tienen boot0 de 1 MiB. Revisa docs/09 §5.2."
log "Siguiente paso: sudo ./linux/20-crear-rootfs.sh"
