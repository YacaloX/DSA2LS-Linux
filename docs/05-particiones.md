# 05 — Particiones y distribución del almacenamiento

## 1. Cómo entender la eMMC

La eMMC del DSA2LS no es un disco plano: tiene **tres áreas**:

| Área | Nombre en Linux | Contenido en el firmware original |
|---|---|---|
| Boot partition 0 | `/dev/mmcblk0boot0` | U-Boot (`u-boot-6dl.bin`) en el byte 1024 |
| Boot partition 1 | `/dev/mmcblk0boot1` | Sin uso (normalmente vacía) |
| User area | `/dev/mmcblk0` | Tabla de particiones + Android |

La ROM del i.MX6 arranca de `boot0` porque `PARTITION_CONFIG` está configurado
con el valor `8`. El U-Boot de fábrica usa el **user area** como `mmc 2`
(numeración del U-Boot original) o `mmcblk0` (numeración de Linux). En el
U-Boot mainline del repo la eMMC es `mmc 3` (USDHC4; ver `docs/02`).

### Escritura del bootloader

```
offset 0      ┌──────────────────────────┐
              │ relleno 1 KB (branch)    │
offset 0x400  ├──────────────────────────┤
              │ IVT + Boot Data + DCD    │
offset 0x800  ├──────────────────────────┤
              │ U-Boot                   │
              └──────────────────────────┘
```

El comando de fábrica:

```sh
echo 0 > /sys/block/mmcblk0boot0/force_ro
dd if=u-boot.bin of=/dev/mmcblk0boot0 bs=512 seek=2 skip=2
echo 1 > /sys/block/mmcblk0boot0/force_ro
```

equivale a escribir el fichero completo en el byte 0 del dispositivo (el
`skip`/`seek` solo compensan el relleno de 1 KB del fichero).

`u-boot-flash.imx` siempre lleva ese relleno: si mainline genera la imagen SPL
con el IVT en `0x0`, `10-compilar-uboot.sh` le añade 1 KiB antes de publicarla.

> **Tamaño de `boot0`**: muchas eMMC de 4 GB tienen particiones de arranque de
> solo **1 MiB**. Un U-Boot mainline con SPL (`u-boot-flash.imx`, ≈764 KB) cabe,
> pero deja poco margen. Comprueba el tamaño antes de escribir:
> `cat /sys/block/mmcblk0boot0/size` (en bloques de 512 B).

## 2. Tabla de particiones original (Android)

Generada por `mksdcard-android.sh` con `sfdisk -uM` (MBR/DOS). Sea `T` el
tamaño total del user area en MiB (≈3688 en una eMMC de 4 GB).

| Part. | Tipo | Inicio (MiB) | Tamaño (MiB) | Uso original |
|---|---|---:|---:|---|
| `p1` | primaria, 0x83 | 8 | 8 | `boot` — `boot.img` **en crudo** |
| `p2` | primaria, 0x83 | 16 | 8 | `recovery` — `recovery.img` en crudo |
| `p3` | **extendida**, 0x05 | 24 | 1080 | Contenedor de p5–p8 |
| `p4` | primaria, 0x83 | 1104 | `T − 1064` | `data` (ext4) |
| `p5` | lógica, 0x83 | 24 | 512 | `system` (ext4, `system.img`) |
| `p6` | lógica, 0x83 | 536 | 512 | `cache` (ext4) |
| `p7` | lógica, 0x83 | 1048 | 8 | `vendor` (ext4) |
| `p8` | lógica, 0x83 | 1056 | 8 | `misc` (ext4) |

Notas:

- Los 8 MiB iniciales (offset 0–8 MiB) son la **reserva del bootloader**. En la
  eMMC están vacíos porque el U-Boot va en `boot0`; en una SD sí se usan.
- `p3` ocupa 1080 MiB pero las lógicas suman 1040 MiB: los **40 MiB** de
  diferencia son el margen (`seprate=40`) para el redondeo de cilindros.
- La fórmula del script añade esos 40 MiB también a `data`, por lo que el
  tamaño nominal de `p4` se pasa ~40 MiB del final del disco. `sfdisk`/el
  kernel lo recortan al tamaño real; en la práctica `data` acaba en torno a
  `T − 1104` MiB (≈2,5 GiB con `T = 3688`).
- `p1` y `p2` **no tienen sistema de ficheros**: son imágenes Android escritas
  en crudo. No intentes montarlas; `file` dirá “data” o similar.

### Comprobar la tabla real

En el Linux del dispositivo:

```sh
sudo sfdisk -d /dev/mmcblk0
lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTUUID
sudo blkid
```

En el Linux de flasheo (initramfs), `sfdisk -d` y `cat /proc/partitions`
también están disponibles.

### Copia de seguridad antes de cambiar nada

Desde un Linux que arranque en el DSA2LS (o desde el initramfs de flasheo):

```sh
# Tabla de particiones
sfdisk -d /dev/mmcblk0 > mmc0-table.txt

# Bootloader de la eMMC (por si quieres volver a Android)
dd if=/dev/mmcblk0boot0 of=/tmp/boot0-backup.bin bs=512

# Primeros MiB del user area (tabla + arranque)
dd if=/dev/mmcblk0 of=/tmp/mmc0-head.bin bs=1M count=16
```

Guarda esos ficheros fuera del equipo. Con el paquete original y MfgTool
siempre puedes volver a Android, pero una copia acelera la vuelta atrás.

## 3. Tabla propuesta para Linux (ruta A)

Se descarta el esquema Android y se crea uno mínimo y legible por U-Boot
mainline:

| Part. | Tipo | Inicio | Tamaño | FS | Etiqueta | Contenido |
|---|---|---:|---:|---|---|---|
| — | reservado | 0 | 8 MiB | — | — | U-Boot (solo en SD; en eMMC va en `boot0`) |
| `p1` | primaria 0x83 | 8 MiB | 256 MiB | ext4 | `boot` | `zImage`, `imx6dl-sabresd.dtb`, `initrd.img`, `extlinux/` |
| `p2` | primaria 0x83 | 264 MiB | resto | ext4 | `root` | Raíz Debian |

Ventajas:

- U-Boot mainline lee ext4 sin problemas (`ext4load`), así que **no hace falta
  FAT** ni herramientas `mkfs.vfat` en el entorno de flasheo.
- `extlinux.conf` en `p1` permite arranque por *distro boot* sin tocar el
  entorno de U-Boot.
- `root=LABEL=root` evita depender de `mmcblk0p2` vs `mmcblk1p2`.
- Solo dos particiones primarias: menos quebraderos con MBR y con las
  utilidades de recuperación.

### `extlinux.conf` de referencia

```ini
DEFAULT linux
TIMEOUT 30
PROMPT 0

LABEL linux
    MENU LABEL Debian GNU/Linux (i.MX6DL)
    LINUX /zImage
    FDT /imx6dl-sabresd.dtb
    INITRD /initrd.img
    APPEND console=ttymxc0,115200 root=LABEL=root rootwait rw quiet loglevel=4 video=HDMI-A-1:1920x1080@60
```

- `LINUX`/`FDT`/`INITRD` son rutas relativas a la raíz de `p1`
  (`/extlinux/extlinux.conf` → ficheros en `/`).
- Si el kernel no necesita initramfs (ext4 y MMC compilados dentro), elimina
  la línea `INITRD`.
- `root=LABEL=root` es válido tanto en la eMMC como en una SD si usas la
  misma etiqueta (`docs/08` usa `rootsd` para evitar ambigüedades).

### Variante “una sola partición”

También funciona:

| Part. | Inicio | Tamaño | FS | Etiqueta |
|---|---:|---:|---|---|
| `p1` | 8 MiB | resto | ext4 | `root` |

con `extlinux/extlinux.conf` dentro de la raíz y el kernel en `/boot`. Es útil
para una SD de pruebas. U-Boot busca `extlinux/extlinux.conf` y
`boot/extlinux/extlinux.conf` automáticamente.

## 4. Mapeo para la ruta B (conservar Android U-Boot)

Si no se reparticiona, el U-Boot propietario espera su esquema:

| Imagen | Destino | Comando del XML |
|---|---|---|
| `boot.img` | `p1` (crudo) | `dd if=$FILE of=/dev/mmcblk0p1` |
| `recovery.img` | `p2` (crudo) | `pipe dd of=/dev/mmcblk0p2 bs=512` |
| `system.img` | `p5` | `pipe dd of=/dev/mmcblk0p5 bs=512` |
| `data` | `p4` (ext4) | `mkfs.ext4 -b 4096 -m 0 /dev/mmcblk0p4` |

Para Linux en la ruta B:

- La raíz puede ir en `p4` (`/dev/mmcblk0p4`, ≈2,5 GiB).
- `p1` sigue siendo la partición `boot` **cruda** de 8 MB: el `boot.img` debe
  caber ahí (kernel + DTB + initramfs ≤ 8 MB). Por eso la ruta B exige un
  kernel con ext4/MMC integrados y **sin** initramfs grande, o un initramfs muy
  reducido.
- `p2`, `p5`–`p8` quedan sin uso y pueden borrarse si se reparticiona.

## 5. Alineación y tamaño de sector

- La eMMC expone sectores lógicos de **512 bytes**; el user area se direcciona
  en bloques de 512 B.
- Mantén las particiones alineadas a **1 MiB** (los offsets propuestos, 8 MiB y
  264 MiB, lo están).
- Usa `mkfs.ext4 -b 4096` para la raíz (coincide con la página de la eMMC y
  reduce la sobrecarga).
- No uses GPT si vas a arrancar con el U-Boot propietario de 2009.08: su
  soporte de GPT es limitado. MBR/DOS es la opción segura. Mainline soporta
  ambos, pero MBR simplifica.

## 6. Cálculo rápido de tamaños

Con `T` = MiB del user area (obtenido de `blockdev --getsize64 /dev/mmcblk0`):

```
T_MiB        = tamaño_bytes / 1048576
raíz_MiB     = T_MiB - 264          # ruta A
data_android = T_MiB - 1104         # esquema original (aprox.)
```

Ejemplo para una eMMC de 3 688 MiB:

| Ruta | Partición | Tamaño |
|---|---|---:|
| A | `boot` | 256 MiB |
| A | `root` | ≈3 424 MiB |
| Original | `data` | ≈2 584 MiB |

## 7. Verificación después de instalar

```sh
# En Linux
lsblk -f
findmnt /
sudo sfdisk -d /dev/mmcblk0
sudo dumpe2fs -h /dev/mmcblk0p2 | head -30
```

Debe aparecer:

```
NAME        FSTYPE LABEL  SIZE
mmcblk0
├─mmcblk0p1 ext4   boot   256M
└─mmcblk0p2 ext4   root   3.3G
```

Y `findmnt /` debe mostrar `LABEL=root` o el UUID equivalente.
