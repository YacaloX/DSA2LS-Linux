# 01 — Inventario del paquete `DSA2LS-20141210-image`

Inventario completo y verificado de los 36 ficheros que componen el paquete
original (sin contar el directorio de análisis `analysis/`, creado durante este
estudio). Los hashes permiten comprobar que trabajas sobre el mismo material.

## 1. Ficheros de nivel superior

| Fichero | Tamaño (bytes) | SHA-256 |
|---|---:|---|
| `cfg.ini` | 109 | `46f964c3fc9e2643c9b04740e5e72dc78d2eec1eac8e9784c36c5f3ce338512e` |
| `UICfg.ini` | 21 | `1f31f92cf24fc24a4c54ff6603eca7585c21a7e68c6fa831442e983c626f50a4` |
| `MfgTool2.exe` | 1 733 120 | `13d7e201ae08959c7c3eb72ea42ab612ae68438e23bb8e15fb1eebcc87120e7e` |
| `MfgToolLib.dll` | 582 144 | `b826053795b05926780f49e83d94c1799df204dbdb503a85fb9418f1014cdf33` |
| `MfgTool.log` | 28 938 | `10218b9afc21b61c673a9c0f1ed2171bd037a93790447c7110606d3a0d02bac3` |

### `cfg.ini`

```ini
[profiles]
chip = MX6DL Linux Update

[platform]
board = SabreSD

[LIST]
name = Android-SabreSD-eMMC
```

- `chip` selecciona el directorio `Profiles/MX6DL Linux Update`.
- `board = SabreSD` confirma que el firmware es el de la placa de referencia
  i.MX6 SABRE-SD (no un diseño propio de Shuttle).
- `name` selecciona la lista `<LIST>` dentro de `ucl2.xml`; aquí solo existe
  `Android-SabreSD-eMMC`.

### `UICfg.ini`

```ini
[UICfg]
PortMgrDlg=1
```

Muestra el diálogo de gestión de puertos USB al arrancar MfgTool.

### `MfgTool2.exe` / `MfgToolLib.dll`

Herramienta de flasheo de Freescale (MfgTool 2.x, DLL 2.2.3 según el log).
Habla el protocolo **UTP** con el Linux que se ejecuta en RAM en el dispositivo.
No es una herramienta genérica: depende de los XML y del `initramfs` del perfil.

### `MfgTool.log`

Sesión real de flasheo (17 de agosto de 2026, 14:42:03) que documenta el flujo
completo: carga del U-Boot temporal por HID, salto al kernel de RAM,
re-enumeración como dispositivo de almacenamiento `066F:37FF`, ejecución de los
comandos UTP y re-arranque final como Android (`18D1:4E41`). Es la mejor prueba
de que el procedimiento de `docs/03` funciona. Incluye un primer intento
fallido por errores de escritura HID al cargar el initramfs y un reintento
correcto: útil para interpretar fallos intermitentes.

Detalle de la secuencia observada:

1. `DEVICE_ARRIVAL_EVT (15A2:0061)` → HID de descarga serie.
2. `Boot` con `u-boot-mx6dl-sabresd.bin`.
3. `Load` de `uImage` en `0x10800000`.
4. `Load` de `initramfs.cpio.gz.uboot` en `0x10C00000`.
5. `Jump to Ramkernel successfully`.
6. `DEVICE_ARRIVAL_EVT (066F:37FF)` + volumen `F:` → Linux en RAM.
7. Comandos `dd`, `mkfs.ext4`, `tar`, `pipe dd`… (véase `docs/04`).
8. `DEVICE_REMOVAL_EVT (066F:37FF)` y aparición de `18D1:4E41` (Android).

## 2. `Profiles/MX6DL Linux Update/OS Firmware/`

| Fichero | Tamaño (bytes) | SHA-256 |
|---|---:|---|
| `u-boot-mx6dl-sabresd.bin` | 161 812 | `97fa984d50b4bdd7bd8e913509a6d82879e81e9012f2100a7a9e44be7f8687f8` |
| `uImage` | 3 763 784 | `c191654aec5b9e1ff30b1c893ba7b22bfcdaa8c525dafb4767017eecf7679e44` |
| `initramfs.cpio.gz.uboot` | 4 545 390 | `adf11370792d10c5b10ae16c4629b3b4ec709b215709a2a6de31a6a724f485b6` |
| `mksdcard-android.sh.tar` | 10 240 | `8b608a6c8993793d3e499e60a080c4595a4a11a9e2c4c8a1a83ffc4cde89bd18` |
| `mk-encryptable-data-android.sh.tar` | 514 | `5ac75fcf5e6ac3f90c41a437c81c1042861ba3659ee041a355448d187b3ccfc8` |
| `ucl2.xml` | 5 267 | `ccbc6a51d732b03b60c525eb401166637c3a2a6ffdeecc7c7120668bcae8aa0b` |
| `ucl2-all.xml` | 5 267 | `ccbc6a51d732b03b60c525eb401166637c3a2a6ffdeecc7c7120668bcae8aa0b` |
| `ucl2-kernel.xml` | 2 090 | `cf45fbe396fd8ca4fc39d1d5d4ab8e65e745d4a1328ef4c77ce3dde4ad74f4aa` |
| `ucl2-MP.xml` | 8 305 | `86750c9b77003a0b3cadf2ed10925f764bd246f7c6286f90b5578d717b6cdc49` |
| `ucl2-uboot.xml` | 5 373 | `a29fa3df2ffdc52e97e82760976c46e20c8c33d790fdf4b9642360232b0367a8` |
| `ucl2-uboot-kernel.xml` | 2 962 | `43229e166ad36f3b51e2f76c9394e1e7b1e61306f33a6e84fbda6e22b7928fd4` |
| `ucl2-uboot-kernel-recovery.xml` | 3 112 | `de171fb635f63f919f145aadfcf0a6718cda6f94d4d301c4227b424f31822447` |

### `u-boot-mx6dl-sabresd.bin`

U-Boot **temporal** de Freescale (versión 2009.08, la misma base que el
instalado) que MfgTool envía por USB al modo de descarga serie del i.MX6.
Contiene IVT/DCD en el offset `0x400` y un `bootcmd` que arranca el kernel de
RAM:

```
bootcmd=bootm 0x10800000 0x10c00000
bootargs=console=ttymxc0,115200 rdinit=/linuxrc enable_wait_mode=off
```

No es el cargador que queda instalado; solo sirve para ejecutar el Linux de
flasheo.

### `uImage`

Kernel Linux **3.0.35** (Freescale) empaquetado con cabecera U-Boot. Cargado en
`0x10800000`. Es el kernel del entorno de recuperación/flasheo. Detalle en
`docs/04`.

### `initramfs.cpio.gz.uboot`

Initramfs (cpio `070701` comprimido con gzip y envuelto en una cabecera U-Boot)
con un Linux completo en RAM: busybox, `uuc` (cliente UTP), `sfdisk`,
`mkfs.ext4`, `e2fsck`, `resize2fs`, `tar`, `wget`, `udev`, módulos del kernel
3.0.35. Es el entorno donde se ejecutan los comandos de `ucl2.xml`.

### `mksdcard-android.sh.tar`

Archivo tar con `mksdcard-android.sh`, el script que crea la tabla de
particiones Android en `/dev/mmcblk0`. Es la fuente de verdad para
`docs/05-particiones.md`. Contenido relevante:

```sh
BOOTLOAD_RESERVE=8
BOOT_ROM_SIZE=8
SYSTEM_ROM_SIZE=512
CACHE_SIZE=512
RECOVERY_ROM_SIZE=8
VENDER_SIZE=8
MISC_SIZE=8
...
sfdisk --force -uM ${node} << EOF
,${boot_rom_sizeb},83
,${RECOVERY_ROM_SIZE},83
,${extend_size},5
,${data_size},83
,${SYSTEM_ROM_SIZE},83
,${CACHE_SIZE},83
,${VENDER_SIZE},83
,${MISC_SIZE},83
EOF
sfdisk --force -uM ${node} -N1 << EOF
${BOOTLOAD_RESERVE},${BOOT_ROM_SIZE},83
EOF
```

### `mk-encryptable-data-android.sh.tar`

Script que **redimensiona** el sistema de ficheros de la partición `data` para
ocupar toda la partición (monta, mide, desmonta, `e2fsck` y `resize2fs`). No se
usa en la instalación de Linux, donde la partición se formatea ya al tamaño
final.

### `ucl2*.xml`

Recetas de flasheo. `ucl2.xml` es la que se ejecuta por defecto; las demás son
variantes que se usan renombrándolas:

| XML | Para qué sirve |
|---|---|
| `ucl2.xml` | Instalación completa de Android (bootloader + particiones + imágenes) |
| `ucl2-all.xml` | Idéntico a `ucl2.xml`, pero con reinicio final (`!3`) |
| `ucl2-kernel.xml` | Solo reescribe `boot.img` en la partición `boot` |
| `ucl2-uboot.xml` | Reescribe U-Boot y todo el sistema (sin reinicio final) |
| `ucl2-uboot-kernel.xml` | Solo U-Boot + `boot.img` |
| `ucl2-uboot-kernel-recovery.xml` | U-Boot + `boot.img` + `recovery.img` |
| `ucl2-MP.xml` | Pruebas de producción (Wi-Fi, audio, HDMI, Ethernet, serie) |

Los comandos y su significado están en `docs/04`.

## 3. `Profiles/MX6DL Linux Update/OS Firmware/files/android/`

| Fichero | Tamaño (bytes) | SHA-256 |
|---|---:|---|
| `u-boot-6dl.bin` | 468 680 | `e7b2634369e0332c4528b49d90341be2daf41c5565c2dfe0c722ae7482f64c8a` |
| `boot.img` | 4 878 336 | `a4386862f058d20f1e4c126319e0fd386930efc4be2c53f20a204fcc73842cd9` |
| `recovery.img` | 5 394 432 | `3664914b3e67b4603179129fbd27c24dd5b3a28085e40ca1e11a6f1c06f8d43b` |
| `system.img` | 524 288 000 | `eb23c4e720ec738a73d49c8a0ac2f72eba0b714909c5d2c9e4e665c12dc10ba7` |

### `u-boot-6dl.bin`

U-Boot **definitivo** que se escribe en la partición de arranque hardware de la
eMMC (`/dev/mmcblk0boot0`). Configuración de Android:

```
bootcmd_android_recovery=...  (ejecuta 'booti mmc2'/'booti mmc3' según dispositivo)
bootargs=console=ttymxc1,115200 androidboot.console=ttymxc1 vmalloc=400M \
         init=/init video=mxcfb0:dev=hdmi,1920x1080M@60,bpp=32 \
         video=mxcfb1:off video=mxcfb2:off fbmem=28M \
         androidboot.hardware=freescale
```

El comando `booti` entiende el formato Android `ANDROID!`, lee `boot.img` desde
la partición `boot` y arranca kernel + ramdisk. Es la clave de la ruta B.

### `boot.img`

Imagen de arranque Android: kernel en `0x10808000`, ramdisk en `0x11800000`,
tags en `0x10800100`, páginas de 2048 bytes. `cmdline`:

```
console=ttymxc0,115200 init=/init video=mxcfb0:dev=ldb,bpp=32 \
video=mxcfb1:off video=mxcfb2:off fbmem=10M fb0base=0x27b00000 \
vmalloc=400M androidboot.console=ttymxc0 androidboot.hardware=freescale
```

### `recovery.img`

Imagen Android de recuperación: kernel en `0x10808000`, ramdisk en
`0x11000000`. Se escribe en la partición `recovery` (p2).

### `system.img`

Sistema de ficheros **ext4 en bruto** de 500 MB (128 000 × 4096). No es una
imagen de partición con tabla: se copia tal cual a `/dev/mmcblk0p5`.

## 4. `Profiles/MX6DL Linux Update/OS Firmware/MP/`

Material de prueba de producción; no interviene en el arranque normal.

| Fichero | Tamaño | Función |
|---|---:|---|
| `8192cu.ko` | 673 149 | Driver Wi-Fi RTL8192CU (kernel 3.0.35) |
| `cfg80211.ko` | 223 007 | Pila cfg80211 para el driver anterior |
| `hdmi.bin` | 29 360 128 | Volcado/patrón de prueba HDMI |
| `kernel_test-cht.sh` | 23 826 | Script de pruebas de fábrica (Ethernet, audio, RTC, serie…) |
| `aplay` | 60 608 | Reproductor ALSA de prueba |
| `libasound.so.2` | 793 916 | Biblioteca ALSA |
| `alsa.conf` | 9 182 | Configuración ALSA |
| `test5.wav` | 93 796 | Audio de prueba |
| `test.1M` | 1 048 576 | Fichero de 1 MB para pruebas de escritura |
| `mii-tool` | 11 376 | Utilidad Ethernet |
| `serial-loopback-test` | 67 104 | Prueba de puerto serie con lazo |

## 5. `Utils/`

| Fichero | Tamaño | SHA-256 |
|---|---:|---|
| `cfimager/cfimager.exe` | 221 696 | `d559492803e1efa31fc488eea7cf959558360be81f841af149fc3d397f7e6f65` |
| `cfimager/Readme.txt` | 5 144 | `a755998625a6eb0365060af9b1a48837f7a7cf8eda366a67ecc7775819cf5c2a` |
| `sb_loader/sb_loader.exe` | 251 392 | `336123391004fb5a6368076d4ec3dbcbfc937176b4cbf698d8d13497ea82902a` |
| `sb_loader/UserGuide.txt` | 1 597 | `59cb66e3b82954d1fcf59abbfd12e25ee194eddfb3c044b7b6fe66f724b2b0f2` |

- **`cfimager.exe`** solo soporta i.MX233/28/50/51/53. **No** es compatible con
  i.MX6; no lo uses.
- **`sb_loader.exe`** solo soporta mx23/28/508. **No** sirve para i.MX6.
- Su presencia es residual: el paquete se reutilizó de utilidades de otras
  familias i.MX.

## 6. Ficheros creados durante el análisis

El directorio `analysis/` (no forma parte del paquete original) contiene:

| Ruta | Contenido |
|---|---|
| `analysis/probe*.py`, `analysis/probe*-output.txt` | Scripts y volcados del análisis de cabeceras y cadenas |
| `analysis/out/initramfs-root/`, `initramfs-full/` | Initramfs extraído |
| `analysis/out/mksdcard-android.sh.tar.mksdcard-android.sh` | Script de particionado legible |
| `analysis/out/boot-kernel.bin` | Kernel extraído de `boot.img` |
| `analysis/out/u-boot-imx.deb`, `linux-image-armmp.deb` | Paquetes Debian usados para verificar disponibilidad de U-Boot/kernel |

Puedes borrar `analysis/` sin afectar a la documentación ni a los scripts.

## 7. Verificación de integridad

```powershell
# Windows PowerShell, desde la raíz del paquete
Get-ChildItem -Recurse -File |
  Where-Object { $_.FullName -notmatch '\\analysis\\' } |
  Get-FileHash -Algorithm SHA256 |
  Format-Table Hash, Path -AutoSize
```

```bash
# Linux
find . -path ./analysis -prune -o -type f -print0 | xargs -0 sha256sum
```

Compara con las tablas anteriores antes de modificar nada.
