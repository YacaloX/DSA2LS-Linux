#!/usr/bin/env bash
#
# 20-crear-rootfs.sh
# Crea un rootfs Debian armhf para el Shuttle DSA2LS (i.MX6DL) usando
# debootstrap + qemu-user-static, e instala el kernel armmp.
#
# Uso:
#   sudo ./linux/20-crear-rootfs.sh
#
# Variables:
#   SUITE=bookworm        suite de Debian
#   MIRROR=http://deb.debian.org/debian
#   ROOTFS=<ruta>         destino (por defecto linux/out/root)
#   GUI=none              entorno gráfico: none | lxde | lxqt | xfce
#   GUI_AUTOLOGIN=0       1 = inicio de sesión automático del usuario dsa2ls
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="$HERE/out"
SUITE="${SUITE:-bookworm}"
MIRROR="${MIRROR:-http://deb.debian.org/debian}"
ROOTFS="${ROOTFS:-$OUT/root}"
ARCH=armhf
GUI="${GUI:-none}"                 # none | lxde | lxqt | xfce
GUI_AUTOLOGIN="${GUI_AUTOLOGIN:-0}"

log()  { printf '\033[1;34m[20]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[20] WARN:\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[20] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "Ejecuta con sudo."
command -v debootstrap >/dev/null 2>&1 || die "Falta debootstrap (00-instalar-dependencias.sh)."
[ -n "${SUITE}" ] || die "SUITE vacío."
case "$GUI" in
  none|lxde|lxqt|xfce) ;;
  *) die "GUI='$GUI' no válido (none|lxde|lxqt|xfce)." ;;
esac

QEMU="$(command -v qemu-arm-static || true)"
[ -n "$QEMU" ] || die "Falta qemu-arm-static."

mkdir -p "$OUT"
if [ -e "$ROOTFS" ]; then
  die "$ROOTFS ya existe. Bórralo o usa ROOTFS=... para otra ruta."
fi

log "Creando rootfs en $ROOTFS ($SUITE/$ARCH)…"
debootstrap --arch="$ARCH" --foreign --variant=minbase \
  --components=main "$SUITE" "$ROOTFS" "$MIRROR"

cp -f "$QEMU" "$ROOTFS/usr/bin/qemu-arm-static"
cp -f /etc/resolv.conf "$ROOTFS/etc/resolv.conf"

# ---------------------------------------------------------------------------
# chroot con /dev, /proc y /sys montados
# ---------------------------------------------------------------------------
cleanup() {
  for m in dev/pts dev proc sys; do
    mountpoint -q "$ROOTFS/$m" 2>/dev/null && umount -l "$ROOTFS/$m" || true
  done
}
trap cleanup EXIT

mkdir -p "$ROOTFS/dev/pts" "$ROOTFS/proc" "$ROOTFS/sys"
mount --bind /dev     "$ROOTFS/dev"
mount -t devpts devpts "$ROOTFS/dev/pts"
mount -t proc  proc   "$ROOTFS/proc"
mount -t sysfs sysfs  "$ROOTFS/sys"

run() { chroot "$ROOTFS" env DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 \
        APT_LISTCHANGES_FRONTEND=none "$@"; }

log "Segunda fase de debootstrap…"
run /debootstrap/debootstrap --second-stage

# ---------------------------------------------------------------------------
# APT
# ---------------------------------------------------------------------------
log "Configurando APT…"
cat > "$ROOTFS/etc/apt/sources.list" <<EOF
deb $MIRROR $SUITE main contrib non-free non-free-firmware
deb $MIRROR $SUITE-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security $SUITE-security main contrib non-free non-free-firmware
EOF

cat > "$ROOTFS/etc/apt/apt.conf.d/99dsa2ls" <<'EOF'
APT::Install-Recommends "false";
APT::Install-Suggests "false";
APT::Get::Assume-Yes "true";
Dpkg::Options { "--force-confold"; "--force-confdef"; };
EOF

# Dentro del chroot no hay systemd en ejecución: evita que los postinst
# intenten arrancar servicios (dbus, lightdm, NetworkManager…).
cat > "$ROOTFS/usr/sbin/policy-rc.d" <<'EOF'
#!/bin/sh
exit 101
EOF
chmod +x "$ROOTFS/usr/sbin/policy-rc.d"

run apt-get update

PKGS_BASE="
systemd-sysv udev kmod initramfs-tools tzdata
locales console-setup keyboard-configuration
openssh-server sudo nano htop less procps
iproute2 iw wpasupplicant rfkill network-manager
ca-certificates curl wget
e2fsprogs dosfstools mmc-utils util-linux
systemd-timesyncd rsync bash-completion
usbutils pciutils file dialog
"

log "Instalando paquetes base…"
run apt-get install -y --no-install-recommends $PKGS_BASE

# ---------------------------------------------------------------------------
# Entorno gráfico opcional (GUI=none|lxde|lxqt|xfce)
# ---------------------------------------------------------------------------
if [ "$GUI" != "none" ]; then
  case "$GUI" in
    lxde) GUI_DE="lxde-core lxterminal pcmanfm lxpolkit" ;;
    lxqt) GUI_DE="lxqt" ;;
    xfce) GUI_DE="xfce4" ;;
  esac
  GUI_PKGS="xserver-xorg xinit x11-xserver-utils xserver-xorg-video-fbdev \
xserver-xorg-input-libinput lightdm lightdm-gtk-greeter accountsservice \
libgl1-mesa-dri mesa-utils alsa-utils $GUI_DE"

  log "Instalando entorno gráfico ($GUI)…"
  run apt-get install -y --no-install-recommends $GUI_PKGS

  # Usuario de escritorio (no root). Contraseña inicial: dsa2ls.
  run useradd -m -s /bin/bash dsa2ls
  echo 'dsa2ls:dsa2ls' | run chpasswd
  for g in sudo audio video render input netdev plugdev; do
    run groupadd -f "$g"
    run usermod -aG "$g" dsa2ls
  done

  if [ "$GUI_AUTOLOGIN" = "1" ]; then
    case "$GUI" in
      lxde) SESSION="LXDE" ;;
      lxqt) SESSION="lxqt" ;;
      xfce) SESSION="xfce" ;;
    esac
    mkdir -p "$ROOTFS/etc/lightdm/lightdm.conf.d"
    cat > "$ROOTFS/etc/lightdm/lightdm.conf.d/50-dsa2ls-autologin.conf" <<EOF
[Seat:*]
autologin-user=dsa2ls
autologin-user-timeout=0
autologin-session=$SESSION
user-session=$SESSION
EOF
  fi
fi

# ---------------------------------------------------------------------------
# Configuración del sistema
# ---------------------------------------------------------------------------
log "Configurando sistema…"

echo dsa2ls > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/hosts" <<'EOF'
127.0.0.1   localhost
127.0.1.1   dsa2ls
::1         localhost ip6-localhost ip6-loopback
EOF

echo "C.UTF-8 UTF-8" > "$ROOTFS/etc/locale.gen"
run locale-gen
run update-locale LANG=C.UTF-8

ln -sf /usr/share/zoneinfo/UTC "$ROOTFS/etc/localtime"

# Contraseña inicial: root/root (cámbiala en el primer arranque).
echo 'root:root' | run chpasswd

# Consola serie UART1
for tty in ttymxc0 ttymxc1; do
  grep -qx "$tty" "$ROOTFS/etc/securetty" 2>/dev/null || echo "$tty" >> "$ROOTFS/etc/securetty"
done
run systemctl enable serial-getty@ttymxc0.service
run systemctl enable ssh.service
run systemctl enable NetworkManager.service
if [ "$GUI" != "none" ]; then
  run systemctl enable lightdm.service
fi
# Ethernet (DHCP) y Wi-Fi RTL8192CU se gestionan con NetworkManager:
#   nmcli device status
#   nmcli device wifi connect "SSID" password "..."
# La consola serie no depende de la red.

# fstab por etiquetas (sobrevive a cambios de mmcblkX)
cat > "$ROOTFS/etc/fstab" <<'EOF'
# <file system>  <mount point>  <type>  <options>          <dump> <pass>
LABEL=root       /              ext4    defaults,noatime   0      1
LABEL=boot       /boot          ext4    defaults           0      2
EOF

# ---------------------------------------------------------------------------
# Initramfs: módulos críticos para i.MX6
# ---------------------------------------------------------------------------
log "Preparando initramfs…"
cat > "$ROOTFS/etc/initramfs-tools/conf.d/imx6.conf" <<'EOF'
MODULES=most
COMPRESS=gzip
EOF

cat >> "$ROOTFS/etc/initramfs-tools/modules" <<'EOF'
# i.MX6DL SABRE-SD (Shuttle DSA2LS)
ext4
sdhci_esdhc_imx
dw_hdmi_imx
imx_ldb
fec
rtc_snvs
EOF

# ---------------------------------------------------------------------------
# Kernel y firmware
# ---------------------------------------------------------------------------
log "Instalando kernel armmp y firmware…"
run apt-get install -y --no-install-recommends linux-image-armmp firmware-realtek

# Aseguramos que el initramfs se regenera con nuestra configuración.
run update-initramfs -u -k all

# ---------------------------------------------------------------------------
# Limpieza
# ---------------------------------------------------------------------------
log "Limpiando…"
run apt-get clean
rm -rf "$ROOTFS/var/lib/apt/lists"/*
rm -f "$ROOTFS/usr/bin/qemu-arm-static"
rm -f "$ROOTFS/usr/sbin/policy-rc.d"

cat > "$ROOTFS/etc/motd" <<'EOF'

 Shuttle DSA2LS — Debian (i.MX6DL)
 ---------------------------------
 Cambia la contraseña de root:  passwd
 Consola serie: ttymxc0 @ 115200 8N1
 Documentación: docs/06-instalar-linux.md

EOF

if [ "$GUI" != "none" ]; then
  printf ' Entorno gráfico: %s — usuario dsa2ls / dsa2ls\n' "$GUI" >> "$ROOTFS/etc/motd"
fi

SIZE=$(du -sh "$ROOTFS" | cut -f1)
log "Rootfs listo: $ROOTFS ($SIZE)"
log "Siguiente paso: sudo ./linux/30-preparar-arranque.sh"
