# Shuttle DSA2LS — análisis del firmware e instalación de Linux

Este repositorio documenta **qué contiene exactamente** el paquete oficial de
actualización `DSA2LS-20141210-image` de Shuttle y proporciona un procedimiento
completo para **sustituir Android 4.2.2 por un Linux moderno** en el reproductor
de cartelería digital Shuttle DSA2LS (Freescale/NXP i.MX6 DualLite).

> **Aviso importante**
> El material se ha elaborado analizando los ficheros del paquete y la
> documentación pública del fabricante. **No se ha podido validar sobre
> hardware real** durante la elaboración (no había unidad DSA2LS ni host Linux
> disponibles). Por tanto, los scripts son plantillas razonadas, no una receta
> probada al 100 %. Lee cada paso, haz copia de seguridad y asume el riesgo de
> dejar el equipo inservible (es recuperable, ver `docs/03`).

---

## 1. Qué es el DSA2LS

| Dato | Valor |
|---|---|
| Producto | Shuttle DSA2LS (digital signage player) |
| SoC | Freescale i.MX6 **DualLite** (2× Cortex-A9, 1 GHz, Vivante GC880) |
| RAM | 1 GB DDR3 |
| Almacenamiento | 4 GB eMMC 4.5 (área de usuario ≈3,6 GiB) + lector SD |
| Vídeo | HDMI + VGA (D-Sub) |
| Red | Gigabit Ethernet (PHY Atheros AR8033) + Wi-Fi RTL8192CU (USB) |
| Otros | 3× USB 2.0 host, 1× mini-USB OTG, RS-232, line-out |
| SO original | Android 4.2.2 (Jelly Bean), sin Google Play |
| Diseño de referencia | Freescale **i.MX6DL SABRE-SD** (`imx6dl-sabresd`) |

El firmware del paquete está construido para la placa de referencia
SABRE-SD: el U-Boot instalado contiene las cadenas `MX6SDL SABRESD` y
`imx6dl-sabresd`, y el cargador que usa MfgTool se llama
`u-boot-mx6dl-sabresd.bin`. Esto es lo que hace posible instalar Linux
mainline: el DSA2LS es, a efectos de software, una SABRE-SD con eMMC.

## 2. Qué contiene el paquete original

```
DSA2LS-20141210-image/
├─ cfg.ini                     Configuración de MfgTool (perfil y placa)
├─ UICfg.ini                   Preferencias de la interfaz
├─ MfgTool2.exe                Herramienta de flasheo (Windows)
├─ MfgToolLib.dll
├─ MfgTool.log                 Log de una sesión de flasheo real
├─ Profiles/
│  └─ MX6DL Linux Update/
│     └─ OS Firmware/
│        ├─ u-boot-mx6dl-sabresd.bin   Cargador temporal (serial download)
│        ├─ uImage                      Kernel Linux 3.0.35 de recuperación
│        ├─ initramfs.cpio.gz.uboot     Linux en RAM (entorno de flasheo)
│        ├─ ucl2*.xml                   Recetas de flasheo (UTP)
│        ├─ mksdcard-android.sh.tar     Script de particionado
│        ├─ mk-encryptable-data-android.sh.tar
│        ├─ MP/                         Pruebas de producción (audio, HDMI, Wi-Fi…)
│        └─ files/android/
│           ├─ u-boot-6dl.bin           U-Boot definitivo (el que queda en eMMC)
│           ├─ boot.img                 Imagen Android de arranque
│           ├─ recovery.img             Imagen Android de recuperación
│           └─ system.img               Sistema Android (ext4, 500 MB)
└─ Utils/
   ├─ cfimager/                Solo i.MX233/28/50/51/53 — NO sirve aquí
   └─ sb_loader/               Solo i.MX23/28/508 — NO sirve aquí
```

El inventario completo, con tamaños, hashes SHA-256 y la función de cada
fichero, está en [`docs/01-inventario.md`](docs/01-inventario.md).

## 3. Rutas de instalación de Linux

Hay tres caminos, de más recomendado a más conservador:

| Ruta | Bootloader final | Cómo se instala | Cuándo usarla |
|---|---|---|---|
| **A. MfgTool + payload Linux** (recomendada) | U-Boot mainline en `boot0` | Se reutiliza el flujo USB probado de Shuttle, pero se envían un U-Boot mainline y una raíz Linux | Quieres un Linux normal, arranque por `extlinux`, sin tocar la consola serie |
| **B. Conservar U-Boot de Android** | U-Boot propietario 2009.08 | Se genera un `boot.img` con kernel + DTB + initramfs y se escribe en la partición `boot` | No quieres tocar el cargador; aceptas limitaciones (8 MB de partición boot, consola serie para cambiar el entorno) |
| **C. Arrancar desde SD** | U-Boot en la propia SD | Se escribe una imagen completa en una tarjeta SD y se arranca desde ella | Probar Linux sin modificar la eMMC; rescate |

La guía principal es [`docs/06-instalar-linux.md`](docs/06-instalar-linux.md).
La ruta con UUU (alternativa a MfgTool en Linux/macOS) está en
[`docs/07-uuu.md`](docs/07-uuu.md) y la de SD en
[`docs/08-sd-card.md`](docs/08-sd-card.md).

## 4. Inicio rápido (ruta A)

Requisitos: PC Windows para MfgTool (o Linux con UUU), host Linux/WSL2 para
construir, cable mini-USB, pinzas o clip, y una copia del paquete original.

```bash
# 1) En un host Linux (Debian/Ubuntu, o WSL2), dentro de este repositorio:
./linux/00-instalar-dependencias.sh
./linux/10-compilar-uboot.sh                 # -> linux/out/u-boot-flash.imx
sudo ./linux/20-crear-rootfs.sh              # Debian armhf + kernel + initramfs
sudo ./linux/30-preparar-arranque.sh         # zImage, DTB, extlinux.conf, boot.ext4
./linux/40-crear-imagen.sh                   # -> linux/out/root.ext4
./linux/50-empaquetar-para-mfgtool.sh        # -> DSA2LS-linux-flash/
```

> **¿Quieres escritorio?** Antepón `GUI=lxde` (o `lxqt`/`xfce`) al paso del
> rootfs, p. ej. `GUI=lxde sudo -E ./linux/20-crear-rootfs.sh`. Añade Xorg +
> LightDM + el escritorio y crea el usuario `dsa2ls`. Es opcional y
> **experimental** (ver [`docs/06`](docs/06-instalar-linux.md) §3.1).

Después, en Windows:

1. Abre `DSA2LS-linux-flash/MfgTool2.exe` (el script ya dejó el `ucl2.xml`
   nuestro, el `cfg.ini` con la lista `Linux-DSA2LS` y todo el payload).
2. Conecta el mini-USB, puentea con unas pinzas el agujero de recuperación
   mientras conectas la alimentación y pulsa **Start**.
3. En el aviso “Jumping to OS image”, pulsa **Cancel** y espera a que la barra
   se ponga verde (`Update Complete!`).
4. **Stop**, desconecta AC y USB, y enciende: debe aparecer U-Boot y luego Linux
   (modo texto o escritorio, por HDMI; la consola serie es UART1 a 115200 8N1).

Los detalles, comprobaciones y la vuelta atrás están en
[`docs/06-instalar-linux.md`](docs/06-instalar-linux.md).

### Compilación automática en GitHub Actions

Si no tienes un host Linux capaz de ejecutar binarios armhf (por ejemplo, WSL1
no puede y WSL2 necesita virtualización anidada), el workflow
[`.github/workflows/build.yml`](.github/workflows/build.yml) compila todo en
**dos entornos alternativos**, cada uno con consola (`GUI=none`) y escritorio
LXDE (`GUI=lxde`):

| Entorno | Imagen base | Variantes |
|---|---|---|
| Ubuntu 22.04 | `ubuntu:22.04` | `none`, `lxde` |
| Debian 12 | `debian:12` | `none`, `lxde` |

`<distro>` en los nombres de fichero indica el **entorno de compilación**, no el
sistema de la imagen: en los dos casos el rootfs es Debian armhf (debootstrap),
igual que con los scripts locales. Si un entorno falla puntualmente, el otro
genera exactamente las mismas imágenes.

Los builds se publican automáticamente en
[**Releases**](../../releases): un push a `main` o un *Run workflow* actualiza
el release `latest`, y un push de un tag `v*` crea el release de esa versión.
El campo opcional *release_tag* de *Run workflow* permite publicar en otro tag.
Los artefactos de cada ejecución también quedan en *Actions* durante 30 días.

Cada variante publica:

- `dsa2ls-linux-<distro>-<gui>-sd.img.gz` — **imagen de disco completa** para
  tarjeta SD (U-Boot en el offset 1 KiB + partición `bootsd` + partición `rootsd`).
- `dsa2ls-linux-<distro>-<gui>-root.ext4.gz` — rootfs Debian armhf.
- `dsa2ls-linux-<distro>-<gui>-boot.ext4` — partición `/boot`.
- `dsa2ls-linux-<distro>-<gui>-u-boot-flash.imx` — U-Boot para `boot0`/SD.
- `dsa2ls-linux-<distro>-<gui>-SHA256SUMS` y `...-u-boot-build.txt`.

El paso 50 (MfgTool) no se ejecuta porque necesita los binarios propietarios de
`Profiles/`, que no están en el repositorio.

La imagen completa se graba tal cual en una tarjeta SD; no hace falta montar
las particiones a mano:

```bash
gunzip dsa2ls-linux-ubuntu-22.04-none-sd.img.gz
sudo dd if=dsa2ls-linux-ubuntu-22.04-none-sd.img of=/dev/sdX bs=4M conv=fsync status=progress
```

También puedes generarla en local con
`sudo ./linux/60-crear-imagen-sd.sh --img linux/out/dsa2ls-linux-sd.img`
(ver [`linux/README.md`](linux/README.md) y [`docs/08`](docs/08-sd-card.md)).

## 5. Estructura de este repositorio

| Ruta | Contenido |
|---|---|
| `docs/01-inventario.md` | Inventario y hashes de todos los ficheros |
| `docs/02-hardware.md` | SoC, mapa de memoria, periféricos y particularidades del DSA2LS |
| `docs/03-arranque-y-recuperacion.md` | Cadena de arranque, modo descarga, MfgTool, consola serie |
| `docs/04-analisis-imagenes.md` | Cabeceras y contenido de `uImage`, `boot.img`, `system.img`, U-Boot, initramfs |
| `docs/05-particiones.md` | Tabla de particiones original y propuesta |
| `docs/06-instalar-linux.md` | Procedimiento completo de instalación |
| `docs/07-uuu.md` | Flasheo alternativo con UUU (`uuu`) |
| `docs/08-sd-card.md` | Imagen y arranque desde SD |
| `docs/09-solucion-problemas.md` | Diagnóstico y recuperación |
| `docs/10-referencias.md` | Enlaces y bibliografía |
| `linux/` | Scripts de compilación/empaquetado para el host |
| `install/mfgtool-linux/` | Perfil MfgTool modificado y script de instalación en RAM |
| `tools/` | Utilidades Python (crear `boot.img`, inspeccionar imágenes) |
| `analysis/` | Extracciones y salidas usadas durante el análisis; no es necesario para instalar |

## 6. Estado de validación

| Elemento | Estado |
|---|---|
| Inventario, hashes, cabeceras | Verificado sobre los ficheros del paquete |
| Tabla de particiones original | Verificada contra `mksdcard-android.sh` y `ucl2.xml` |
| Compatibilidad DTB/kernel mainline | Verificada en fuentes (Linux 6.x `imx6dl-sabresd`) |
| Scripts de compilación | Escritos, **no ejecutados** en este entorno |
| Instalación completa | **No probada en hardware** |

## 7. Licencia y responsabilidad

El análisis y los scripts de este repositorio se ofrecen sin garantía alguna.
Los ficheros originales de Shuttle/Freescale conservan sus licencias. No se
distribuye ningún binario propietario modificado: los scripts trabajan sobre
copias locales del paquete que ya posees.
