# 10 — Referencias

## 1. Documentación del producto

| Recurso | URL |
|---|---|
| Shuttle DSA2LS (página de producto) | <https://global.shuttle.com/products/productsDetail?productId=1891> |
| Shuttle — soporte / descargas | <https://global.shuttle.com/support/download> |
| Shuttle — FAQ de recuperación del DSA2LS | <https://global.shuttle.com/support/faq> |
| Ficha del i.MX6 DualLite (NXP) | <https://www.nxp.com/products/processors-and-microcontrollers/arm-processors/i-mx-applications-processors/i-mx-6-processors/i-mx-6-dual-i-mx-6-quad-i-mx-6-duallite-i-mx-6solo:i.MX6DQ> |

> Las URLs de Shuttle cambian con frecuencia; si un enlace falla, busca
> “Shuttle DSA2LS” o “DSA2LS recovery” en su web o en el Internet Archive.

## 2. Hardware de referencia

| Recurso | URL |
|---|---|
| i.MX6 SABRE-SD (placa de referencia) | <https://www.nxp.com/design/development-boards/i-mx-evaluation-and-development-boards/i-mx-6sabre-sd-board:i.MX6SABRESD> |
| i.MX 6DualLite/6Solo Applications Processor Reference Manual (IMX6SDLRM) | <https://www.nxp.com/docs/en/reference-manual/IMX6SDLRM.pdf> |
| i.MX 6 series — fusión y arranque (AN4581) | <https://www.nxp.com/docs/en/application-note/AN4581.pdf> |
| Guía de arranque del i.MX6 (boot ROM) | <https://community.nxp.com/t5/i-MX-Processors-Knowledge-Base/i-MX6-Boot-Process/ta-p/1116819> |

## 3. U-Boot

| Recurso | URL |
|---|---|
| U-Boot (código fuente) | <https://source.denx.de/u-boot/u-boot> |
| U-Boot — documentación | <https://docs.u-boot.org/> |
| `mx6sabresd` (configuración de la SABRE-SD) | <https://docs.u-boot.org/en/latest/board/freescale/mx6sabresd.html> |
| U-Boot — `distro` boot / `extlinux.conf` | <https://docs.u-boot.org/en/latest/develop/distro.html> |
| U-Boot — fastboot | <https://docs.u-boot.org/en/latest/android/fastboot.html> |
| U-Boot — comandos `mmc` | <https://docs.u-boot.org/en/latest/usage/cmd/mmc.html> |

## 4. Linux mainline

| Recurso | URL |
|---|---|
| Device Tree `imx6dl-sabresd.dts` | <https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/arch/arm/boot/dts/nxp/imx/imx6dl-sabresd.dts> |
| Device Tree `imx6qdl-sabresd.dtsi` | <https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/arch/arm/boot/dts/nxp/imx/imx6qdl-sabresd.dtsi> |
| Compatibles i.MX6DL | <https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/Documentation/devicetree/bindings/arm/fsl.yaml> |
| `sdhci-esdhc-imx` (MMC) | <https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/drivers/mmc/host/sdhci-esdhc-imx.c> |
| `fec` (Ethernet) | <https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/drivers/net/ethernet/freescale/fec_main.c> |
| `dw-hdmi` / `imx-hdmi` | <https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/drivers/gpu/drm/imx> |

## 5. Distribuciones y kernels

| Recurso | URL |
|---|---|
| Debian — `debootstrap` | <https://wiki.debian.org/Debootstrap> |
| Debian — ARM hard float (armhf) | <https://wiki.debian.org/ArmHardFloatPort> |
| Debian — paquete `linux-image-armmp` | <https://packages.debian.org/bookworm/linux-image-armmp> |
| Debian — `qemu-user-static` | <https://packages.debian.org/bookworm/qemu-user-static> |
| Debian — firmware no libre (`firmware-realtek`) | <https://packages.debian.org/bookworm/firmware-realtek> |
| Debian — `initramfs-tools` | <https://packages.debian.org/bookworm/initramfs-tools> |
| Arch Linux ARM — i.MX6 | <https://archlinuxarm.org/platforms/armv7/freescale/i-mx6> |
| Buildroot — i.MX6 | <https://buildroot.org/> |
| Yocto — meta-freescale | <https://github.com/Freescale/meta-freescale> |

## 6. Herramientas de flasheo

| Recurso | URL |
|---|---|
| mfgtools / UUU (NXP) | <https://github.com/nxp-imx/mfgtools> |
| UUU — documentación y `.lst` | <https://github.com/nxp-imx/mfgtools/wiki> |
| `imx_usb_loader` (alternativa libre) | <https://github.com/boundarydevices/imx_usb_loader> |
| `uuu` — releases | <https://github.com/nxp-imx/mfgtools/releases> |
| Zadig (driver WinUSB en Windows) | <https://zadig.akeo.ie/> |

## 7. Referencias internas del paquete

| Fichero | Para qué |
|---|---|
| `Profiles/MX6DL Linux Update/OS Firmware/ucl2.xml` | Receta original de flasheo (base de `install/mfgtool-linux/ucl2.xml`) |
| `Profiles/MX6DL Linux Update/OS Firmware/mksdcard-android.sh.tar` | Esquema de particiones original |
| `Profiles/MX6DL Linux Update/OS Firmware/u-boot-mx6dl-sabresd.bin` | U-Boot temporal de descarga serie |
| `Profiles/MX6DL Linux Update/OS Firmware/uImage` | Kernel de recuperación 3.0.35 |
| `Profiles/MX6DL Linux Update/OS Firmware/initramfs.cpio.gz.uboot` | Linux en RAM con `uuc` |
| `Profiles/MX6DL Linux Update/OS Firmware/files/android/u-boot-6dl.bin` | U-Boot Android instalado |
| `Profiles/MX6DL Linux Update/OS Firmware/files/android/boot.img` | Imagen de arranque Android |
| `MfgTool.log` | Sesión real de flasheo (referencia de comportamiento) |
| `cfg.ini` / `UICfg.ini` | Configuración de MfgTool |

## 8. Documentos de este repositorio

| Documento | Contenido |
|---|---|
| [`01-inventario.md`](01-inventario.md) | Inventario y hashes |
| [`02-hardware.md`](02-hardware.md) | SoC, memoria, periféricos |
| [`03-arranque-y-recuperacion.md`](03-arranque-y-recuperacion.md) | Cadena de arranque y modo descarga |
| [`04-analisis-imagenes.md`](04-analisis-imagenes.md) | Cabeceras y contenido de las imágenes |
| [`05-particiones.md`](05-particiones.md) | Particiones originales y propuestas |
| [`06-instalar-linux.md`](06-instalar-linux.md) | Procedimiento completo (ruta A) |
| [`07-uuu.md`](07-uuu.md) | Flasheo con UUU |
| [`08-sd-card.md`](08-sd-card.md) | Arranque desde SD |
| [`09-solucion-problemas.md`](09-solucion-problemas.md) | Diagnóstico y recuperación |

## 9. Cómo citar este trabajo

```text
Análisis del firmware DSA2LS-20141210-image e instalación de Linux en el
Shuttle DSA2LS (i.MX6DL). Documentación generada a partir del paquete oficial
de Shuttle y de las fuentes mainline de U-Boot y Linux.
```

## 10. Aviso legal

- Los binarios originales son propiedad de Shuttle/Freescale/NXP y se rigen por
  sus licencias. Este repositorio **no** los redistribuye: los scripts trabajan
  sobre la copia local que ya posees.
- U-Boot es GPL-2.0; el kernel Linux es GPL-2.0; Debian tiene sus propias
  licencias.
- El procedimiento se ofrece **sin garantía**. Modificar el bootloader puede
  dejar el equipo inservible hasta recuperarlo por USB. Asumes el riesgo.
