# 02 — Hardware del Shuttle DSA2LS

## 1. Identificación

El DSA2LS es un equipo de cartelería digital de 1 litro, sin ventilador,
basado en la **placa de referencia Freescale i.MX6DL SABRE-SD**. No es un
diseño 100 % propio: el firmware incluido en este paquete está compilado para
`SabreSD` (`cfg.ini`) y usa los binarios `u-boot-mx6dl-sabresd.bin` e
`imx6dl-sabresd.dtb`. Por eso las instrucciones de esta documentación se apoyan
en el soporte mainline de `imx6dl-sabresd`.

| Característica | Especificación |
|---|---|
| SoC | Freescale i.MX6 **DualLite** (`MCIMX6U…`), 2× ARM Cortex-A9 a 1 GHz |
| Caché L2 | 512 KB |
| GPU | Vivante GC880 (2D/3D), OpenGL ES 2.0 |
| VPU | Decodificador de vídeo (H.264, MPEG-2/4, etc.) |
| RAM | 1 GB DDR3 (32 bits) |
| Almacenamiento | 4 GB eMMC 4.5 (área de usuario ≈3,6 GiB) |
| Lector SD | SD/SDHC hasta 64 GB, protegido por tapa atornillada |
| Ethernet | 10/100/1000 Mbps, PHY Atheros **AR8033**, Wake-on-LAN |
| Wi-Fi | RTL8192CU (USB interno), 802.11 b/g/n 1T1R |
| Vídeo | HDMI 1.4 + VGA (D-Sub) |
| Audio | Line-out 3,5 mm y audio por HDMI |
| USB | 3× USB 2.0 host + 1× mini-USB 2.0 OTG (dispositivo) |
| Serie | 1× RS-232 (DB9) |
| Alimentación | Fuente interna 100–240 V AC, salida 5 V / 2 A |
| Consumo | ≈4 W en reposo |
| Dimensiones | 142 × 190 × 35 mm, 0,94 L |
| Temperatura | 0–45 °C, 24/7 |
| SO original | Android 4.2.2 (Jelly Bean), sin Google Play |

## 2. Mapa de memoria relevante (i.MX6DL)

| Región | Dirección | Notas |
|---|---|---|
| Boot ROM (IROM) | `0x00000000` | ROM interna de arranque; no reescribible |
| OCRAM | `0x00900000`–`0x0091FFFF` | 128 KB; aquí carga la ROM el primer stage |
| AIPS-1 / AIPS-2 | `0x02000000` / `0x02100000` | Periféricos |
| **DDR3** | `0x10000000`–`0x4FFFFFFF` | 1 GB; el kernel se carga aquí |
| Periféricos PCIe/otros | `0x80000000`+ | No usado en esta instalación |

Direcciones que aparecen en el firmware y conviene reconocer:

| Uso | Dirección | Dónde aparece |
|---|---|---|
| `loadaddr` del U-Boot de fabrica | `0x10800000` | `u-boot-mx6dl-sabresd.bin` |
| Kernel del entorno de flasheo | `0x10800000` | `ucl2.xml` |
| Initramfs del entorno de flasheo | `0x10C00000` | `ucl2.xml` |
| Kernel dentro de `boot.img` | `0x10808000` | cabecera Android |
| Ramdisk de `boot.img` | `0x11800000` | cabecera Android |
| Ramdisk de `recovery.img` | `0x11000000` | cabecera Android |
| Tags ATAGS | `0x10800100` | cabecera Android |
| `fdt_addr` del U-Boot mainline | `0x18000000` | entorno `mx6sabre_common.h` |

> El kernel Linux mainline se puede cargar en `0x12000000` o `0x10800000` sin
> problema; lo importante es que kernel, DTB e initramfs no se solapen y que la
> RAM esté inicializada (lo hace el DCD del U-Boot).

## 3. Almacenamiento: eMMC y SD

### eMMC

La eMMC tiene **dos particiones de arranque hardware** (`boot0` y `boot1`,
típicamente 1–4 MB cada una) y una **área de usuario** con la tabla de
particiones normal.

- El i.MX6 arranca de `boot0` si el campo `PARTITION_CONFIG` (EXT_CSD byte 179)
  tiene habilitada la partición de arranque.
- El firmware de Shuttle habilita `boot0` con:

  ```sh
  echo 8 > /sys/devices/platform/sdhci-esdhc-imx.3/mmc_host/mmc0/mmc0:0001/boot_config
  ```

  El valor `8` = `0b01000`: `BOOT_PARTITION_ENABLE = 1` (boot0), acceso a
  usuario. El U-Boot se escribe en `boot0` en el **offset 1024 bytes**
  (`dd … bs=512 seek=2 skip=2`).
- El área de usuario es donde vive la tabla de particiones Android/Linux y se
  ve como `/dev/mmcblk0` en Linux.

### Lector SD

- Conectado a otro controlador USDHC. En el kernel de fabrica la SD aparece
  como `/dev/mmcblk1`; en mainline el orden puede variar.
- El i.MX6 puede arrancar de SD si no hay un bootloader válido en la eMMC o si
  se altera el orden de arranque por eFUSE/GPIO. Es la base de la ruta C.

### Numeración en U-Boot y Linux

No asumas la numeración: compruébala.

```
=> mmc list
=> mmc dev 0 ; mmc info
=> mmc part
```

En U-Boot mainline v2024.10 con el DTB `imx6dl-sabresd` la numeración es:

- `mmc 1` = USDHC3 (tarjeta SD).
- `mmc 3` = USDHC4 (eMMC, `non-removable`).
- `mmc 4` = USDHC2.
- `mmc 0` (USDHC1 deshabilitado) y `mmc 2` (alias duplicado de USDHC3) no
  existen como dispositivo.

Por eso el `bootcmd` del build prueba primero `mmc 3:1` (eMMC) y luego
`mmc 1:1` y `mmc 4:1` como respaldo.

En Linux:

```sh
lsblk -o NAME,SIZE,MODEL,TRAN
cat /proc/partitions
```

La eMMC de 4 GB suele ser `mmcblk0` y la SD `mmcblk1`, pero el orden depende de
qué controlador probe primero. Por eso los scripts usan **etiquetas**
(`root=LABEL=root`) en lugar de números fijos.

## 4. Periféricos y drivers mainline

| Periférico | Driver Linux | Estado en mainline |
|---|---|---|
| eMMC (USDHC4) | `sdhci-esdhc-imx` | Sí (`CONFIG_MMC_SDHCI_ESDHC_IMX`) |
| SD (USDHC3 y USDHC2) | `sdhci-esdhc-imx` | Sí |
| Ethernet AR8033 | `fec` + `at803x` PHY | Sí (`CONFIG_FEC`, `CONFIG_AT803X_PHY`) |
| Wi-Fi RTL8192CU | `rtl8192cu` / `rtl8xxxu` | Sí (necesita firmware `rtlwifi/rtl8192cufw.bin`) |
| HDMI | `dw-hdmi` + `imx-hdmi` | Sí (`CONFIG_DRM_IMX_HDMI`) |
| LVDS | `imx-ldb` | Sí (`CONFIG_DRM_IMX_LDB`) |
| GPU | `etnaviv` | Sí (`CONFIG_DRM_ETNAVIV`) |
| VPU | `coda` | Sí (`CONFIG_VIDEO_CODA`) |
| USB host | `ehci-mxc` / `ci_hdrc` | Sí |
| USB OTG | `ci_hdrc` (gadget) | Sí |
| UART | `imx-uart` | Sí (`ttymxc0`…`ttymxc4`) |
| RTC | `rtc-snvs` | Sí (sin batería, la hora se pierde al cortar) |
| Watchdog | `imx2-wdt` | Sí |
| Sensor térmico | `imx-thermal` | Sí |
| Audio | `fsl-asoc-card` + `wm8962` (SABRE-SD) | Parcial: el DSA2LS puede no llevar el códec WM8962 |

### Advertencia sobre la pantalla

El firmware Android usa `video=mxcfb0:dev=ldb,…` en la cabecera de `boot.img`,
mientras que el U-Boot instalado usa `dev=hdmi`. La placa SABRE-SD tiene a la
vez HDMI y LVDS, y el DTS mainline `imx6dl-sabresd.dtb` habilita **ambos**
(panel LVDS HannStar + HDMI). En el DSA2LS:

- **HDMI** es la salida que con mayor probabilidad funciona sin cambios.
- **VGA** no sale directamente del i.MX6; en el DSA2LS debe haber un puente
  LVDS→VGA (o similar). Puede requerir ajustes de device tree, y no está
  garantizado con mainline.
- Si la consola no aparece por HDMI, prueba `video=HDMI-A-1:1920x1080@60` en la
  línea `append` de `extlinux.conf` y revisa `dmesg | grep -i hdmi`.

Para un **entorno gráfico** (`docs/06` §3.1) usa también HDMI: con el driver DRM
de imx (`dw-hdmi` + `etnaviv`) puedes comprobar la salida con `xrandr` y el
renderizado con `glxinfo -B`. El diagnóstico completo está en `docs/09` §9.

## 5. Particularidades del DSA2LS frente a SABRE-SD

| Elemento | SABRE-SD | DSA2LS |
|---|---|---|
| Alimentación | Fuente de banco | Fuente interna 5 V/2 A |
| Botón de encendido | GPIO `KEY_POWER` | Botón físico + auto power-on |
| Recuperación Android | Botón volumen | **Orificio trasero** (hace de “Volume Down”) |
| Modo descarga serie | Jumper | **Orificio de jumper** (puentear con pinzas al conectar AC) |
| Pantalla | LVDS + HDMI | HDMI + VGA |
| eMMC | Sí | Sí, 4 GB |
| Wi-Fi | No | RTL8192CU USB |

## 6. Cómo entrar en modo de descarga serie (recuperación)

Procedimiento oficial de Shuttle (ver `docs/10-referencias.md`):

1. Con el equipo apagado, conecta el cable **mini-USB al PC** (puerto marcado
   como dispositivo).
2. Prepara unas **pinzas de punta fina** o un clip.
3. Conecta la alimentación AC y, en ese momento, **puentea el agujero del
   jumper** que hay en la placa. No sueltes hasta que el PC detecte el
   dispositivo.
4. El i.MX6 debe enumerarse como **HID `15A2:0061`** (modo serial download).
5. Abre MfgTool y pulsa **Start**.
6. Cuando aparezca el diálogo “Jumping to OS image”, pulsa **Cancel** (es un
   aviso de MfgTool, no un error).
7. Espera a que la barra de progreso se ponga **verde** y el log diga
   `Update Complete!`.
8. Pulsa **Stop**, apaga el equipo, desconecta USB y vuelve a encender.

> El agujero del jumper y el botón de recuperación Android **no son lo mismo**.
> El botón trasero (clip en el orificio pequeño) entra en el *recovery* de
> Android si el sistema está instalado; el jumper fuerza el modo de descarga
> serie del SoC y es el que se usa para flashear.

## 7. Consola serie (opcional pero muy recomendable)

El i.MX6 expone **UART1** como consola de depuración (`ttymxc0`) a
**115200 8N1**, sin flow control. En la SABRE-SD son los pads `UART1_TXD`,
`UART1_RXD` y `GND`. En el DSA2LS no hay conector externo: hay que abrir la
caja y localizar los pads/prueba en la placa (o soldar un conector de 3 pines).

- Adaptador recomendado: USB-TTL **3,3 V** (nunca 5 V).
- Conexión: TX del adaptador → RX de la placa, RX del adaptador → TX de la
  placa, GND ↔ GND. No conectes VCC.
- Ajustes: `115200 8N1`, sin flow control.
- Si no ves nada, prueba también UART2 (`ttymxc1`): el Android de fábrica usa
  `console=ttymxc1`, y el puerto RS-232 podría estar mapeado ahí.

Con consola serie puedes:

- Ver el arranque de U-Boot y detenerlo con una tecla.
- Entrar al *prompt* `=>` y ejecutar `mmc list`, `mmc part`, `printenv`,
  `setenv`, `saveenv`, `boot`, etc.
- Recuperar el equipo aunque el kernel no arranque.

## 8. Alimentación y recuperación ante cortes

- La fuente es interna; el equipo se enciende al conectar AC (auto power-on).
- La función “Power Failure Recovery” rearma el sistema tras un corte.
- No hay interruptor general: para apagarlo del todo hay que desconectar AC.
- Un corte durante el flasheo deja la eMMC a medias, pero el modo de descarga
  serie siempre está disponible (la ROM no se puede borrar), así que el equipo
  es recuperable con MfgTool.
