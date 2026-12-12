# 04 — Análisis de las imágenes del firmware

Todos los datos de esta sección están extraídos directamente de los ficheros
del paquete. Puedes reproducirlos con `tools/inspect-image.py`.

## 1. Resumen

| Imagen | Formato | Tamaño | Punto de carga | Entrada |
|---|---|---:|---|---|
| `u-boot-mx6dl-sabresd.bin` | i.MX boot image (IVT+DCD+U-Boot) | 161 812 | — | — |
| `u-boot-6dl.bin` | i.MX boot image (IVT+DCD+U-Boot) | 468 680 | — | — |
| `uImage` | U-Boot legacy uImage (kernel) | 3 763 784 | `0x10008000` | `0x10008000` |
| `initramfs.cpio.gz.uboot` | U-Boot legacy uImage (ramdisk gzip) | 4 545 390 | `0x00000000` | `0x00000000` |
| `boot.img` | Android boot image | 4 878 336 | kernel `0x10808000` | — |
| `recovery.img` | Android boot image | 5 394 432 | kernel `0x10808000` | — |
| `system.img` | ext4 en bruto | 524 288 000 | — | — |

## 2. U-Boot

### Versiones y fechas

| Binario | Cadena de versión |
|---|---|
| `u-boot-mx6dl-sabresd.bin` | `U-Boot 2009.08 (Aug 16 2013 - 14:48:21)` / `MX6SDL SABRESD-MFG U-Boot >` |
| `u-boot-6dl.bin` | `U-Boot 2009.08 (Dec 10 2014 - 17:26:18)` / `MX6SDL SABRESD U-Boot >` |

Ambos son U-Boot **2009.08** de Freescale (la versión que NXP usaba en sus
BSP de i.MX6), no mainline. El primero es la variante “MFG” que solo sirve para
arrancar por USB; el segundo es el que queda instalado en la eMMC.

### Formato i.MX

Los dos ficheros tienen la misma estructura:

| Offset | Contenido |
|---|---|
| `0x000` | 1 KB de relleno, con una instrucción `b` en el primer word (`b6 01 00 ea`) |
| `0x400` | **IVT** (`d1 00 20 40`) + Boot Data + DCD |
| `0x800`+ | DCD (inicialización DDR/PMIC) |
| … | U-Boot |

Ese relleno de 1 KB es la razón del `seek=2`/`skip=2` al escribir en la eMMC:

```sh
dd if=u-boot-6dl.bin of=/dev/mmcblk0boot0 bs=512 seek=2 skip=2
```

- `skip=2` descarta el relleno de 1 KB del fichero.
- `seek=2` coloca el IVT en el byte 1024 del dispositivo.

> La imagen de U-Boot mainline puede venir con el IVT en `0x0` (SPL). Para que
> se comporte como estas, `10-compilar-uboot.sh` le añade 1 KiB de relleno.

### Entorno del U-Boot temporal (`u-boot-mx6dl-sabresd.bin`)

```
bootcmd=bootm 0x10800000 0x10c00000
bootargs=console=ttymxc0,115200 rdinit=/linuxrc enable_wait_mode=off
loadaddr=0x10800000
rd_loadaddr=(0x10800000 + 0x300000)
```

### Entorno del U-Boot instalado (`u-boot-6dl.bin`)

```
bootcmd=run bootcmd_android_recovery
bootargs=console=ttymxc1,115200 androidboot.console=ttymxc1 vmalloc=400M \
         init=/init video=mxcfb0:dev=hdmi,1920x1080M@60,bpp=32 \
         video=mxcfb1:off video=mxcfb2:off fbmem=28M \
         androidboot.hardware=freescale
loadaddr=0x10800000
rd_loadaddr=0x11000000
```

Y los comandos de arranque:

```
booti mmc3 recovery
booti mmc2 recovery
```

`booti` es un comando propio de Freescale (no el `booti` de mainline). Entiende
el formato `ANDROID!`, localiza la partición `boot`/`recovery` y arranca kernel
y ramdisk. El texto de ayuda del propio binario lo confirma:

```
'mmcX' is the mmc device you store your boot.img, which will read the boot.img
from 1M offset ('/boot' partition)
```

### Cadenas de interés

- `ANDROID!`, `booti: bad boot image magic`
- `booti: cannot find '%s' partition`
- `download_mode` (comando para volver a modo descarga)
- `resetting ...`

## 3. `uImage` (kernel de recuperación)

Cabecera U-Boot de 64 bytes:

| Campo | Valor |
|---|---|
| `magic` | `0x27051956` |
| `hcrc` | `0xbd0b92e7` |
| `time` | `1394537596` (2014-03-11 12:53:16 UTC) |
| `size` | `3 763 720` |
| `load` | `0x10008000` |
| `entry` | `0x10008000` |
| `dcrc` | `0xc0f69093` |
| `os` | `5` (Linux) |
| `arch` | `2` (ARM) |
| `type` | `2` (kernel) |
| `comp` | `0` (sin comprimir) |
| `name` | `Linux-3.0.35-06181-g9dcbe34-dirt` |

El payload es un `zImage` de Linux **3.0.35** compilado por Freescale para
SABRE-SD. No es reutilizable como kernel principal de un Linux moderno (carece
de drivers/DT actuales), pero sirve como referencia y para rescate.

## 4. `initramfs.cpio.gz.uboot`

Cabecera U-Boot:

| Campo | Valor |
|---|---|
| `magic` | `0x27051956` |
| `size` | `4 545 326` |
| `load` / `entry` | `0x00000000` |
| `type` | `3` (ramdisk) |
| `comp` | `1` (gzip) |
| `name` | `uboot initramfs rootfs` |

El payload es `1f 8b 08 00…` (gzip), que al descomprimir da un cpio **newc**
(`070701`) de **11 137 024 bytes** y **902 entradas**.

Contenido destacado:

| Elemento | Función |
|---|---|
| `/linuxrc` | Punto de entrada: monta sysfs/proc, arranca udev, ejecuta `/usr/bin/uuc` |
| `/init` | Redirige a `/sbin/init` |
| `/bin/busybox` | Shell y utilidades |
| `/usr/bin/uuc` | Cliente del protocolo UTP de MfgTool |
| `/sbin/sfdisk`, `/sbin/mkfs.ext4`, `/sbin/e2fsck`, `/sbin/resize2fs` | Particionado y sistemas de ficheros |
| `/bin/dd`, `/bin/tar`, `/bin/gzip`, `/bin/wget`, `/bin/udhcpc` | Utilidades de instalación |
| `/usr/sbin/udevd`, `/sbin/udevadm` | Gestión de dispositivos |
| `/lib/modules/3.0.35-2666-gbdde708/` | Módulos del kernel 3.0.35 |

Módulos incluidos (selección):

```
ext4.ko, fat.ko, vfat.ko, msdos.ko
mmc_core.ko, mmc_block.ko, sdhci.ko, sdhci-platform.ko
usb-storage.ko, scsi_mod.ko, sd_mod.ko
libata.ko, libahci.ko, ahci_platform.ko
```

Los drivers de red, USB host, watchdog y RTC están compilados dentro del kernel
(`modules.builtin`), no como módulos.

### `uuc`: el cliente UTP

`uuc` es un binario propio de Freescale que implementa el otro extremo del
protocolo de MfgTool. Acepta órdenes con el formato:

```
$ <comando de shell>
send            # el host enviará un fichero; su ruta queda en $FILE
pipe <comando>  # el host envía datos por streaming al stdin de <comando>
frf             # flush/reloj de almacenamiento
```

En el XML se ve el uso:

```xml
<CMD state="Updater" type="push" body="send" file="files/android/boot.img"/>
<CMD state="Updater" type="push" body="$ dd if=$FILE of=/dev/mmcblk0p1"/>
<CMD state="Updater" type="push" body="pipe dd of=/dev/mmcblk0p5 bs=512"
     file="files/android/system.img"/>
```

Es la pieza que permite reutilizar MfgTool para instalar un payload Linux sin
tocar los binarios de Freescale.

## 5. `boot.img`

Cabecera Android (little-endian):

| Campo | Valor |
|---|---|
| `magic` | `ANDROID!` |
| `kernel_size` | `4 691 472` |
| `kernel_addr` | `0x10808000` |
| `ramdisk_size` | `184 031` |
| `ramdisk_addr` | `0x11800000` |
| `second_size` | `0` |
| `second_addr` | `0x11700000` |
| `tags_addr` | `0x10800100` |
| `page_size` | `2048` |
| `dt_size` | `0` |
| `name` | *(vacío)* |
| `cmdline` | ver abajo |

```
console=ttymxc0,115200 init=/init video=mxcfb0:dev=ldb,bpp=32 \
video=mxcfb1:off video=mxcfb2:off fbmem=10M fb0base=0x27b00000 vmalloc=400M \
androidboot.console=ttymxc0 androidboot.hardware=freescale
```

Distribución en páginas de 2048 bytes:

| Bloque | Páginas | Bytes |
|---|---:|---:|
| Cabecera | 1 | 2 048 |
| Kernel | 2 291 | 4 691 968 |
| Ramdisk | 90 | 184 320 |
| **Total** | **2 382** | **4 878 336** |

El kernel embebido es el mismo Linux 3.0.35 (tamaño idéntico al de `uImage`,
4 691 472 bytes). El ramdisk de 184 KB es el `init` de Android, no un
initramfs de Debian.

## 6. `recovery.img`

Misma cabecera y mismo kernel, pero ramdisk de **699 126 bytes**:

| Campo | Valor |
|---|---|
| `kernel_size` | `4 691 472` |
| `kernel_addr` | `0x10808000` |
| `ramdisk_size` | `699 126` |
| `ramdisk_addr` | `0x11800000` |
| `tags_addr` | `0x10800100` |
| `page_size` | `2048` |
| `cmdline` | idéntica a `boot.img` |

Páginas: 1 + 2 291 + 342 = 2 634 → 5 394 432 bytes.

## 7. `system.img`

| Propiedad | Valor |
|---|---|
| Tamaño | 524 288 000 bytes (500 MiB) |
| Tipo | imagen ext4 “en bruto” (sin tabla de particiones) |
| Superbloque | offset `1024`, magic `53 ef` |
| Número de bloques | 128 000 |
| Tamaño de bloque | 4096 (`log_block_size = 2`) |
| Bloques por grupo | 32 768 |
| Inodos | 32 000 |
| `compat` | `0x014` (`resize_inode` + `has_journal`) |
| `incompat` | `0x042` (`extents` + `filetype`) |
| `ro_compat` | `0x003` (`sparse_super` + `large_file`) |
| Etiqueta | *(vacía)* |

Que empiece con ceros es normal: el superbloque ext4 está en el offset 1024,
no en el 0. Se escribe tal cual en `/dev/mmcblk0p5` (512 MB exactos).

## 8. Scripts de instalación

### `mksdcard-android.sh`

Calcula el tamaño de `data` a partir del tamaño real del dispositivo:

```sh
extend_size = 512 + 512 + 8 + 8 + 40 = 1080 MiB
data_size   = total_MiB - (8+8) - 8 - 1080 + 40 = total_MiB - 1064
```

Con una eMMC de ≈3688 MiB útiles, el script pide `data ≈ 2624 MiB`
nominales; como `p4` empieza en el MiB 1104, `sfdisk` la recorta a
≈2584 MiB reales.

Particionado (unidades MiB):

```
p1  boot       offset 8,   tamaño 8     (tipo 83, crudo: boot.img)
p2  recovery   tamaño 8                  (tipo 83)
p3  extendida  tamaño 1080               (tipo 5)
p4  data       resto                    (tipo 83)
p5  system     512                      (lógica)
p6  cache      512                      (lógica)
p7  vendor     8                        (lógica)
p8  misc       8                        (lógica)
```

Los 40 MiB de “slack” absorben el redondeo de cilindros de distintas eMMC.

### `mk-encryptable-data-android.sh`

No crea ningún árbol de directorios: **ajusta el tamaño del sistema de ficheros
ext4 de `data` para que ocupe toda la partición**. El nombre es engañoso.

```sh
mkdir -p /tmp/data
mount $2 /tmp/data
amount=$(df -k | grep $2 | awk '{print $2}')   # KB del sistema montado
umount $2
stag=$((amount-32))                            # deja 32 KB de margen
e2fsck -f $2
resize2fs $2 ${stag}K
```

Es la operación que hace que los ≈2,6 GB de `data` estén realmente disponibles
en Android. Para Linux es irrelevante: nuestra partición se formatea con
`mkfs.ext4` al tamaño final y no necesita `resize2fs`.

## 9. Reproducir el análisis

```bash
python3 tools/inspect-image.py "Profiles/MX6DL Linux Update/OS Firmware/uImage"
python3 tools/inspect-image.py "Profiles/MX6DL Linux Update/OS Firmware/files/android/boot.img"
python3 tools/inspect-image.py --ext4 "Profiles/MX6DL Linux Update/OS Firmware/files/android/system.img"
python3 tools/inspect-image.py --uboot "Profiles/MX6DL Linux Update/OS Firmware/u-boot-6dl.bin"
```

El script imprime cabeceras, offsets, cadenas de versión y, con `--ext4`,
los campos principales del superbloque.
