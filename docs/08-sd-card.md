# 08 — Arrancar Linux desde una tarjeta SD (ruta C)

La ruta C sirve para **probar Linux sin tocar la eMMC**. Es también la forma
más segura de validar que el kernel, el DTB y los drivers funcionan en tu
DSA2LS antes de reemplazar Android.

Ventajas:

- No se escribe nada en la eMMC (Android sigue intacto).
- Si algo falla, quitas la SD y el equipo vuelve a arrancar como siempre.
- Sirve de “disco de rescate” con herramientas Linux.

Inconvenientes:

- El i.MX6 arranca primero de la eMMC si su `boot0` es válido; hay que forzar
  el arranque desde SD (ver §4).
- La SD es más lenta que la eMMC.
- Hay que tener cuidado con las **etiquetas**: si la eMMC y la SD tienen ambas
  `LABEL=root`, el arranque puede montar la equivocada. Por eso la SD usa
  `bootsd` y `rootsd`.

---

## 1. Esquema de la SD

| Región | Offset | Tamaño | FS | Etiqueta | Contenido |
|---|---:|---:|---|---|---|
| Bootloader | 1 KiB | — | — | — | `u-boot-flash.imx` (IVT en `0x400`) |
| `p1` | 8 MiB | 256 MiB | ext4 | `bootsd` | `zImage`, `imx6dl-sabresd.dtb`, `initrd.img`, `extlinux/` |
| `p2` | 264 MiB | resto | ext4 | `rootsd` | Debian armhf |

El hueco de 8 MiB antes de `p1` es el mismo que usa el fabricante: deja sitio
al bootloader y mantiene la alineación a 1 MiB.

`extlinux/extlinux.conf`:

```ini
DEFAULT linux
TIMEOUT 30
PROMPT 0

LABEL linux
    MENU LABEL Debian GNU/Linux (SD, i.MX6DL)
    LINUX /zImage
    FDT /imx6dl-sabresd.dtb
    INITRD /initrd.img
    APPEND console=ttymxc0,115200 root=LABEL=rootsd rootwait rw quiet loglevel=4 video=HDMI-A-1:1920x1080@60
```

---

## 2. Crear la imagen de SD en el host

```bash
# Requiere las fases 1 y 2 de docs/06 (U-Boot y rootfs ya construidos)
sudo ./linux/60-crear-imagen-sd.sh /dev/sdX
```

> **Sustituye `/dev/sdX` por el dispositivo real de la tarjeta.** El script
> pide confirmación y verifica que no sea el disco del sistema. En WSL2 no hay
> acceso directo a la SD; usa un Linux nativo o `dd` desde Windows con
> `\\.\PhysicalDriveN` (bajo tu responsabilidad).

Qué hace:

1. `dd` de `u-boot-flash.imx` (con `skip=2`) para que el IVT quede en el offset
   **1024 bytes** (sector 2).
2. `sfdisk`: `p1` ext4 256 MiB desde 8 MiB, `p2` ext4 el resto.
3. Escribe una imagen `bootsd` en `p1` (contenido de `boot.ext4` pero con
   `root=LABEL=rootsd` en `extlinux.conf`) y una imagen `rootsd` en `p2`
   (rootfs con `/etc/fstab` adaptado).
4. Ajusta las etiquetas a `bootsd`/`rootsd`, el `extlinux.conf` y el
   `/etc/fstab`; el script lo hace al generar las imágenes.

### 2.1 Generar un fichero `.img` (sin tarjeta conectada)

Si no tienes la SD a mano (o estás en WSL2 / GitHub Actions, donde no hay
acceso al dispositivo), el mismo script puede crear una **imagen de disco
completa** que después grabas con `dd`, Etcher o Rufus:

```bash
sudo ./linux/60-crear-imagen-sd.sh --img linux/out/dsa2ls-linux-sd.img

# Ver la tabla de particiones resultante
sudo sfdisk -d linux/out/dsa2ls-linux-sd.img

# Grabar en la SD
sudo dd if=linux/out/dsa2ls-linux-sd.img of=/dev/sdX bs=4M conv=fsync status=progress
```

La imagen incluye U-Boot en el offset 1 KiB, la partición `bootsd` en el offset
8 MiB y la partición `rootsd` a continuación; es equivalente a lo que hace el
script cuando recibe un dispositivo. El workflow de GitHub Actions publica esta
imagen en *Releases* como `dsa2ls-linux-<distro>-<gui>-sd.img.gz` (ver
`README.md` §4).

Alternativa manual (sin script), con las imágenes de `docs/06`:

```bash
DEV=/dev/sdX

# 1. Borrar tabla y escribir U-Boot en el offset 1024
sudo dd if=/dev/zero of=$DEV bs=1M count=1 conv=fsync
sudo dd if=linux/out/u-boot-flash.imx of=$DEV bs=512 seek=2 skip=2 conv=fsync

# 2. Particiones
sudo sfdisk --force -uM $DEV <<EOF
8,256,83
264,,83
EOF
sudo partprobe $DEV

# 3. Contenido
sudo dd if=linux/out/boot.ext4 of=${DEV}1 bs=1M conv=fsync
sudo dd if=linux/out/root.ext4 of=${DEV}2 bs=1M conv=fsync
sudo e2label ${DEV}1 bootsd
sudo e2label ${DEV}2 rootsd

# 4. Ajustar cmdline y fstab a las etiquetas de SD
sudo mkdir -p /mnt/dsa2ls-boot /mnt/dsa2ls-root
sudo mount ${DEV}1 /mnt/dsa2ls-boot
sudo sed -i 's/root=LABEL=root/root=LABEL=rootsd/' \
  /mnt/dsa2ls-boot/extlinux/extlinux.conf
sudo umount /mnt/dsa2ls-boot
sudo mount ${DEV}2 /mnt/dsa2ls-root
sudo sed -i 's/LABEL=root/LABEL=rootsd/; s/LABEL=boot/LABEL=bootsd/' \
  /mnt/dsa2ls-root/etc/fstab
sudo umount /mnt/dsa2ls-root
```

> `seek=2 skip=2` con `bs=512` descarta el 1 KiB de relleno del fichero y
> coloca el IVT en el byte 1024, que es donde la ROM lo busca. No uses `seek=1M`
> (mal) ni escribas el fichero en el offset 0 sin compensar el relleno.

U-Boot mainline suele generar la variante **SPL** (`u-boot-with-spl.imx`) con el
IVT en `0x0`. `linux/10-compilar-uboot.sh` la normaliza: si detecta el IVT en
`0x0` le añade 1 KiB de relleno, de modo que `u-boot-flash.imx` siempre se
escribe con el mismo `seek=2 skip=2` y el U-Boot queda detrás del SPL.

---

## 3. Probar la SD sin forzar nada

1. Apaga el DSA2LS y desconecta AC.
2. Inserta la SD.
3. Conecta AC.

Si la eMMC tiene un U-Boot válido, es probable que arranque Android/Linux de la
eMMC, **no** de la SD. En ese caso pasa al §4.

---

## 4. Forzar el arranque desde la SD

El i.MX6 elige el dispositivo de arranque por eFUSE/GPIO, pero también cae al
siguiente dispositivo si el elegido no contiene una imagen válida. Tres formas,
de menos a más invasiva:

### 4.1 Deshabilitar temporalmente `boot0` desde Linux

Si ya tienes Linux en la eMMC:

```sh
# Deshabilitar la partición de arranque de la eMMC
echo 0 | sudo tee /sys/devices/platform/sdhci-esdhc-imx.3/mmc_host/mmc0/mmc0:0001/boot_config
sync
sudo reboot
```

Al no haber `boot0` habilitado, la ROM debería probar la SD. Para restaurar:

```sh
echo 8 | sudo tee /sys/devices/platform/sdhci-esdhc-imx.3/mmc_host/mmc0/mmc0:0001/boot_config
```

### 4.2 Desde el U-Boot de la eMMC

Detén el arranque con la consola serie y:

```text
=> mmc partconf 2 0 0 0     # boot0 deshabilitado (arranca del user area)
=> reset
```

Restaurar:

```text
=> mmc partconf 2 0 1 0     # boot0 habilitado (equivale a boot_config=8)
```

### 4.3 Arrancar el U-Boot de la SD por SDP (sin tocar la eMMC)

Con el equipo en modo descarga y UUU:

```bash
sudo uuu SDP: boot -f linux/out/u-boot-flash.imx
```

Ese U-Boot arranca en RAM y su *distro boot* buscará la SD. Puedes forzarlo por
consola serie:

```text
=> mmc list
=> mmc dev 1          # la SD suele ser 1
=> ls mmc 1:1 /
=> sysboot mmc 1:1 any 0x11000000 /extlinux/extlinux.conf
```

> La numeración puede cambiar: compruébala siempre con `mmc list`.
> `sysboot` usa `pxefile_addr_r`, `kernel_addr_r`, `fdt_addr_r` y
> `ramdisk_addr_r` del entorno; si faltan, defínelas como en
> `linux/uboot-boot.fragment`.

---

## 5. Instalar Linux en la SD desde el propio DSA2LS

Si el equipo ya arranca un Linux (por ejemplo desde la eMMC), puedes preparar
la SD desde ahí sin desmontarla del PC:

```sh
# Suponiendo /dev/mmcblk1 = SD
sudo dd if=linux/out/u-boot-flash.imx of=/dev/mmcblk1 bs=512 seek=2 skip=2 conv=fsync
sudo sfdisk --force -uM /dev/mmcblk1 <<EOF
8,256,83
264,,83
EOF
sudo partprobe /dev/mmcblk1
sudo dd if=linux/out/boot.ext4 of=/dev/mmcblk1p1 bs=1M conv=fsync
sudo dd if=linux/out/root.ext4 of=/dev/mmcblk1p2 bs=1M conv=fsync
sudo e2label /dev/mmcblk1p1 bootsd
sudo e2label /dev/mmcblk1p2 rootsd

# Ajustar cmdline y fstab a las etiquetas de SD
sudo mkdir -p /mnt/dsa2ls-boot /mnt/dsa2ls-root
sudo mount /dev/mmcblk1p1 /mnt/dsa2ls-boot
sudo sed -i 's/root=LABEL=root/root=LABEL=rootsd/' \
  /mnt/dsa2ls-boot/extlinux/extlinux.conf
sudo umount /mnt/dsa2ls-boot
sudo mount /dev/mmcblk1p2 /mnt/dsa2ls-root
sudo sed -i 's/LABEL=root/LABEL=rootsd/; s/LABEL=boot/LABEL=bootsd/' \
  /mnt/dsa2ls-root/etc/fstab
sudo umount /mnt/dsa2ls-root
sync
```

Y arrancar por `sysboot` desde el U-Boot de la eMMC (sin cambiar `boot0`):

```text
=> mmc list
=> sysboot mmc 1:1 any 0x11000000 /extlinux/extlinux.conf
```

Esto es la forma más limpia de probar: no modifica nada permanente.

---

## 6. Cuándo tiene sentido la ruta C

| Caso | Ruta C |
|---|---|
| Probar drivers (HDMI, Wi-Fi, Ethernet) antes de flashear | ✅ Ideal |
| Tener un sistema de rescate independiente | ✅ |
| Instalación definitiva (rendimiento, fiabilidad) | ❌ Mejor ruta A |
| Equipo con eMMC dañada | ✅ Única opción |
| Producción en lote | ⚠️ SD es un punto de fallo físico |

---

## 7. Notas sobre rendimiento y durabilidad

- Usa SD **clase 10 / A1** o mejor; el arranque y `apt` son mucho más lentos en
  tarjetas baratas.
- Añade `rootflags=noatime` al `APPEND` para reducir escrituras.
- Considera `tmpfs` para `/var/log` y `/tmp` si vas a usar la SD 24/7.
- Haz copia de la SD con `dd` una vez configurada.

---

## 8. Volver a arrancar de la eMMC

1. Apaga y retira la SD.
2. Si deshabilitaste `boot0`, vuelve a habilitarlo (`mmc partconf 2 0 1 0` o
   `boot_config=8`).
3. Conecta AC. Arrancará la eMMC.

La SD no modifica la eMMC: Android o el Linux instalado siguen ahí.
