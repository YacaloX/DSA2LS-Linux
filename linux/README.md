# `linux/` — construcción y empaquetado

Scripts para preparar, en un host Linux (nativo, WSL2 o contenedor Debian), todo
lo necesario para instalar Debian en el DSA2LS.

> **Estado**: los scripts están escritos y revisados, pero **no se han podido
> ejecutar en este entorno** (Windows sin WSL ni hardware). Léelos antes de
> usarlos y revisa cada salida.

---

## Orden de ejecución

> Al copiar el repositorio desde Windows o un ZIP se pierde el bit de
> ejecución. Si `./linux/...` da «Permiso denegado», ejecuta antes:
> `chmod +x linux/*.sh install/mfgtool-linux/*.sh`

```bash
./linux/00-instalar-dependencias.sh      # una sola vez
./linux/10-compilar-uboot.sh             # -> out/u-boot-flash.imx
sudo ./linux/20-crear-rootfs.sh          # -> out/root/  (Debian armhf)
sudo ./linux/30-preparar-arranque.sh     # -> out/boot.ext4
./linux/40-crear-imagen.sh               # -> out/root.ext4
./linux/50-empaquetar-para-mfgtool.sh    # -> ../DSA2LS-linux-flash/
```

Opcionales:

```bash
sudo ./linux/60-crear-imagen-sd.sh /dev/sdX        # ruta C: grabar una SD
sudo ./linux/60-crear-imagen-sd.sh --img linux/out/dsa2ls-linux-sd.img
                                                   # ruta C: imagen .img
./linux/mk-bootimg.sh                             # ruta B: boot.img Android
uuu -v linux/uuu-emmc.lst                         # ruta UUU (docs/07)
```

### Build automático en GitHub Actions

El workflow [`.github/workflows/build.yml`](../.github/workflows/build.yml)
compila estas mismas fases en dos entornos alternativos, **Ubuntu 22.04** y
**Debian 12**, con `GUI=none` y `GUI=lxde`. Al terminar, publica
automáticamente en *Releases* las cuatro imágenes
`dsa2ls-linux-<distro>-<gui>-sd.img.gz` (más las piezas sueltas y sus sumas).
Un push a `main` o *Run workflow* actualiza el release `latest`; un tag `v*`
crea el release de esa versión.

---

## Scripts

| Script | Qué hace | Salida |
|---|---|---|
| `00-instalar-dependencias.sh` | Instala toolchain, `debootstrap`, `qemu-user-static`, `e2fsprogs`… | — |
| `10-compilar-uboot.sh` | Clona y compila U-Boot `mx6sabresd_defconfig` | `out/u-boot-flash.imx`, `out/u-boot-build.txt` |
| `20-crear-rootfs.sh` | `debootstrap` armhf + kernel `linux-image-armmp` + initramfs (+ GUI opcional) | `out/root/` |
| `30-preparar-arranque.sh` | Copia kernel/DTB/initrd, escribe `extlinux.conf`, crea ext4 | `out/boot/`, `out/boot.ext4` |
| `40-crear-imagen.sh` | Crea la imagen ext4 de la raíz | `out/root.ext4` |
| `50-empaquetar-para-mfgtool.sh` | Monta una carpeta MfgTool completa | `DSA2LS-linux-flash/` |
| `60-crear-imagen-sd.sh` | Escribe U-Boot + particiones + imágenes en una SD, o genera un `.img` con `--img` | SD arrancable / imagen de disco |
| `mk-bootimg.sh` | Crea un `boot.img` Android (ruta B) | `out/boot-linux.img` |
| `uuu-emmc.lst` | Plantilla de flasheo con UUU | — |

Fragmentos de configuración de U-Boot:

- `uboot-boot.fragment` — se aplica siempre desde `10-compilar-uboot.sh`:
  activa `CONFIG_CMD_SYSBOOT`, fija las direcciones de carga y define
  `CONFIG_BOOTCOMMAND` con `sysboot` sobre `mmc 3:1` (eMMC; respaldos
  `mmc 1:1` y `mmc 4:1`).
- `uboot-ext4.fragment` — `CONFIG_FS_EXT4` si tu build no lo trae.
- `uboot-fastboot.fragment` — fastboot por USB gadget para UUU.

---

## Variables de entorno útiles

| Variable | Script | Por defecto |
|---|---|---|
| `SUITE` | 20 | `bookworm` |
| `MIRROR` | 20 | `http://deb.debian.org/debian` |
| `ROOTFS` | 20/30/40 | `linux/out/root` |
| `GUI` | 20 | `none` (`none`/`lxde`/`lxqt`/`xfce`) |
| `GUI_AUTOLOGIN` | 20 | `0` (1 = auto-login de `dsa2ls`) |
| `BOOT_SIZE_MB` | 30/60 | `256` |
| `BOOT_LABEL` / `ROOT_LABEL` | 30/40 | `boot` / `root` |
| `ROOT_SIZE_MB` | 40 | `3072` |
| `ROOT_SD_SIZE_MB` | 60 | `3072` |
| `OUT_DIR` | 50 | `<repo>/DSA2LS-linux-flash` |
| `UBOOT_REF` | 10 | `v2024.10` |
| `UBOOT_DEFCONFIG` | 10 | `mx6sabresd_defconfig` |
| `CROSS_COMPILE` | 10 | `arm-linux-gnueabihf-` |

Ejemplos:

```bash
# Debian 13 y espejo local
SUITE=trixie MIRROR=http://debian.midominio.local/debian sudo -E ./linux/20-crear-rootfs.sh

# Raíz más pequeña (¡debe caber el rootfs!)
ROOT_SIZE_MB=2600 sudo -E ./linux/40-crear-imagen.sh

# U-Boot con fastboot para UUU
./linux/10-compilar-uboot.sh --fragment fastboot

# Debian con escritorio ligero (LXDE) y auto-login
GUI=lxde GUI_AUTOLOGIN=1 sudo -E ./linux/20-crear-rootfs.sh
```

---

## Qué genera exactamente

```
linux/
├── src/u-boot/              código de U-Boot (git)
└── out/
    ├── u-boot-flash.imx     imagen i.MX (IVT en 0x400) para boot0
    ├── u-boot-build.txt     variante y tamaño
    ├── root/                rootfs Debian armhf
    ├── boot/
    │   ├── zImage
    │   ├── imx6dl-sabresd.dtb
    │   ├── initrd.img
    │   └── extlinux/extlinux.conf
    ├── boot.ext4            partición de arranque (256 MiB, etiqueta boot)
    ├── root.ext4            raíz Debian (~3 GiB, etiqueta root)
    └── dsa2ls-linux-sd.img  imagen completa para SD (si se usa 60 --img)
```

---

## Notas y limitaciones

- **`u-boot-flash.imx`** es una copia normalizada de `u-boot-dtb.imx` (build sin
  SPL, preferida) o de `u-boot-with-spl.imx`. Mainline suele generar la imagen
  SPL con el IVT en `0x0`; el script detecta ese caso y le añade 1 KiB de
  relleno, de modo que el resultado siempre lleva el IVT en `0x400` y se escribe
  con `dd bs=512 seek=2 skip=2`.
- **ext4 en U-Boot**: si tu versión no incluye `CONFIG_FS_EXT4`, U-Boot no
  podrá leer `p1`. El script comprueba `CONFIG_FS_EXT4`, `CONFIG_CMD_SYSBOOT`,
  `CONFIG_CMD_BOOTZ` y `CONFIG_SUPPORT_RAW_INITRD`, y falla si falta alguna;
  aplica `--fragment ext4` u otro fragmento según el caso.
- **`boot0` de 1 MiB**: algunas eMMC no aceptan imágenes mayores. El script
  avisa; consulta `docs/09 §5.2`.
- **Rootfs de 3 GiB**: se envía a la eMMC en *streaming* con `pipe dd`, así que
  no consume 3 GiB de RAM. Si tu eMMC es más pequeña, ajusta `ROOT_SIZE_MB`.
- **Initramfs**: se genera **dentro** del chroot armhf porque ext4/MMC son
  módulos en `linux-image-armmp`.
- **WSL2**: 20/30/40 funcionan; 60 (SD) necesita acceso al dispositivo, que WSL2
  no ofrece. Para SD usa Linux nativo.
- **Contraseña inicial** del rootfs: `root`/`root`. Cámbiala en el primer
  arranque.
- **GUI** (`GUI=lxde|lxqt|xfce`): instala Xorg + LightDM + el escritorio y crea
  el usuario **`dsa2ls`/`dsa2ls`** (con `sudo`). Es *experimental*: la salida
  gráfica depende de la pantalla (HDMI es lo más probable) y el GPU se usa por
  software/etnaviv. Ver `docs/09 §9`.
- **Etiquetas**: la eMMC usa `boot`/`root`; la SD usa `bootsd`/`rootsd` para no
  colisionar si conviven.

---

## Solución rápida de fallos de los scripts

| Error | Causa |
|---|---|
| `arm-linux-gnueabihf-gcc: not found` | Falta toolchain (`00`) |
| `qemu-arm-static: not found` | Falta `qemu-user-static` |
| `debootstrap: command not found` | Falta `debootstrap` |
| `mkfs.ext4: invalid option -- 'd'` | e2fsprogs < 1.43 |
| `No hay vmlinuz en .../boot` | `20` no instaló el kernel |
| `No encuentro imx6dl-sabresd.dtb` | Falta `linux-image-armmp` |
| `Faltan opciones de arranque en .config` | Aplica `--fragment ext4` o revisa `linux/uboot-boot.fragment` |
| `binfmt_misc no está montado` | WSL2: reinicia la distro |
