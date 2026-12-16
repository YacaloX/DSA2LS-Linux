# 07 — Flasheo alternativo con UUU (`uuu`)

[UUU (Universal Update Utility)](https://github.com/nxp-imx/mfgtools) es la
herramienta oficial de NXP que sustituye a MfgTool en Linux, macOS y Windows.
Habla el **protocolo SDP** de la ROM del i.MX y, opcionalmente, **fastboot**.

> **Aviso**: en este equipo la ruta recomendada es **MfgTool** (`docs/06`).
> UUU no puede reproducir el flujo UTP/Linux-en-RAM propietario de Shuttle:
> para usar UUU hay que arrancar por SDP un U-Boot **con fastboot** y escribir
> desde ahí. Es más frágil y requiere un U-Boot con opciones extra. Esta página
> documenta cómo hacerlo si no tienes Windows.

---

## 1. Instalación

### Linux

```bash
# Binario oficial (x86_64)
wget https://github.com/nxp-imx/mfgtools/releases/latest/download/uuu
chmod +x uuu
sudo mv uuu /usr/local/bin/

# Dependencias
sudo apt install libusb-1.0-0 libzip4
```

### Windows

Descarga `uuu.exe` del mismo repositorio y ejecútalo desde PowerShell. Para el
modo SDP necesitas el driver WinUSB sobre `15A2:0061` (con **Zadig**). Para
fastboot, Windows 10/11 lo reconoce como dispositivo Android.

### Comprobar que ve el equipo

Con el DSA2LS en modo descarga (jumper + AC):

```bash
sudo uuu -lsusb
```

Debe listar `15a2:0061` (o el nombre `MX6SDL`). En Linux, si no aparece, añade
una regla udev:

```bash
echo 'SUBSYSTEM=="usb", ATTR{idVendor}=="15a2", MODE="0666"' | \
  sudo tee /etc/udev/rules.d/60-imx.rules
sudo udevadm control --reload-rules
```

---

## 2. Qué sabe hacer UUU (y qué no)

| Comando | Función | ¿Nos sirve? |
|---|---|---|
| `SDP: boot -f <file>` | Descarga y ejecuta una imagen i.MX por USB | Sí: arrancar U-Boot |
| `SDPU: write -f <file> -offset <n>` | Escribe un fichero en RAM/almacenamiento | Solo con U-Boot SPL |
| `SDPU: jump` | Salta al segundo stage | Solo con U-Boot SPL |
| `FB: flash ...` | Fastboot flash | Sí, si U-Boot tiene fastboot |
| `FB: ucmd ...` | Ejecuta un comando de U-Boot por fastboot `oem` | **Solo U-Boot de NXP** |
| `uuu -b emmc_all flash.bin image` | Plantilla “todo en uno” de NXP | **No**: espera un `flash.bin` combinado de NXP |

La plantilla `emmc_all` de NXP asume un `flash.bin` que contiene SPL + U-Boot +
ATF y una `image` con el resto. Nuestro reparto (U-Boot en `boot0`, ext4 en
`p1`/`p2`) no encaja en esa plantilla.

---

## 3. Requisitos del U-Boot para la ruta UUU

Además de lo de `docs/06`, el U-Boot debe incluir **fastboot por USB gadget**.
Añade este fragmento con `linux/10-compilar-uboot.sh --fragment fastboot`
(o usa `make menuconfig`):

```
CONFIG_USB=y
CONFIG_USB_GADGET=y
CONFIG_USB_CI_UDC=y
CONFIG_USB_GADGET_DOWNLOAD=y
CONFIG_CMD_FASTBOOT=y
CONFIG_FASTBOOT=y
CONFIG_FASTBOOT_FLASH=y
CONFIG_FASTBOOT_FLASH_MMC_DEV=3
CONFIG_FASTBOOT_BUF_ADDR=0x12000000
CONFIG_FASTBOOT_BUF_SIZE=0x10000000
```

- `FASTBOOT_FLASH_MMC_DEV=3` debe ser la eMMC en U-Boot mainline (USDHC4;
  compruébalo con `mmc list`).
- `FASTBOOT_BUF_SIZE` debe caber la imagen más grande que envíes por fastboot.
  Si envías `root.ext4` de 3 GiB, necesitas ≥3 GiB de buffer **y** que la RAM
  lo soporte; con 1 GB **no** puedes enviar la raíz entera de una vez.

### Estrategia práctica con 1 GB de RAM

El DSA2LS tiene 1 GB, así que no puedes hacer `fastboot flash root` con una
imagen de 3 GiB. Opciones:

1. **Flashear por trozos** con `fastboot flash` a particiones raw de menor
   tamaño (kernel/DTB/initrd), y preparar la raíz desde un initramfs con
   `wget`/`tar` (el propio Linux).
2. **Usar una SD** (ruta C) y evitar UUU para la raíz.
3. **Usar MfgTool** (streaming, sin límite de RAM). ← recomendado

Por eso UUU aquí sirve sobre todo para **arrancar un U-Boot de prueba** o para
escribir el bootloader y particiones pequeñas.

---

## 4. Plantilla `.lst`

`linux/uuu-emmc.lst` (incluido en el repo) queda así:

```text
uuu_version 1.4.72

# 1) Arrancar U-Boot mainline por SDP (modo descarga serie)
SDP: boot -f u-boot-flash.imx

# 2) Esperar a que U-Boot levante el gadget fastboot.
#    En mainline hay que arrancarlo a mano; ver §5.
FB: wait 5000

# 3) Escribir particiones pequeñas por fastboot.
#    Los nombres dependen de fastboot_raw_partition_* (ver §5).
FB: flash boot  boot.ext4
FB: flash root  root.ext4

# 4) Reiniciar
FB: reboot
```

> `boot.ext4` es una imagen ext4 completa de 256 MiB, válida para fastboot
> porque fastboot escribe el fichero tal cual en la partición. `root.ext4`
> solo se puede enviar si el buffer/RAM lo permite (ver §3).

---

## 5. Arrancar fastboot en U-Boot mainline

Tras `SDP: boot -f u-boot-flash.imx`, UUU no tiene consola. Para que U-Boot
entre en fastboot automáticamente, define en el entorno por defecto del build
(`include/configs/mx6sabre_common.h` o un fragmento de entorno):

```text
bootcmd=fastboot usb 0
```

Y mapea las particiones MBR a nombres de fastboot con variables raw:

```text
# fastboot_raw_partition_<nombre>=<offset_bytes> <tamaño_bytes>
fastboot_raw_partition_boot=0x00800000 0x10000000
fastboot_raw_partition_root=0x10800000 0x40000000
```

- `0x00800000` = 8 MiB (inicio de `p1`).
- `0x10800000` = 264 MiB (inicio de `p2`).
- El tamaño puede ser mayor que la partición real; fastboot solo escribirá lo
  que le envíes. Para `root` es preferible poner el tamaño real o dejar que se
  corte solo.

Si prefieres GPT, U-Boot puede buscar particiones **por nombre** y no necesitas
las variables raw, pero el U-Boot propietario de Android no entiende GPT.

> **Consejo**: prueba primero `SDP: boot` + `fastboot devices` con una imagen
> de prueba pequeña (kernel/DTB) antes de tocar la raíz.

---

## 6. Flujo manual recomendado (sin plantilla)

Si UUU no te encaja, puedes usar el propio U-Boot por consola serie para
escribir todo, arrancándolo por SDP:

```text
# 1. Con el equipo en modo descarga y la consola serie conectada:
sudo uuu SDP: boot -f u-boot-flash.imx

# 2. En la consola de U-Boot:
=> mmc list
=> mmc dev 3            # eMMC (USDHC4)
=> mmc partconf 3 0 1 0 # habilitar boot0 (equivale a boot_config=8)
=> mmc dev 3 1          # boot0
=> mmc write 0x12000000 2 <bloques>   # tras cargar la imagen
```

Cargar la imagen en RAM desde USB/TFTP es el paso que UUU automatiza. Para un
flujo 100 % UUU sin consola, quédate con la plantilla del §4.

---

## 7. Diagnóstico

| Síntoma | Causa / solución |
|---|---|
| `uuu -lsusb` no ve nada | Cable de datos, jumper mal puenteado, driver WinUSB ausente |
| `SDP: boot` falla con `HAB` | Arranque seguro cerrado (raro en este equipo) |
| `FB: flash` da `partition not found` | Nombres/`fastboot_raw_partition_*` mal definidos |
| Fastboot se queda colgado | U-Boot no arrancó fastboot (`bootcmd` incorrecto) |
| `No space left` al flashear root | Buffer/RAM insuficiente: usa MfgTool o SD |
| Se reinicia en bucle | U-Boot no encuentra `extlinux.conf` en `p1` |

---

## 8. Cuándo usar UUU y cuándo MfgTool

| Criterio | UUU | MfgTool |
|---|---|---|
| Host Linux/macOS | ✅ | ❌ (Windows o VM) |
| Flujo UTP de Shuttle | ❌ | ✅ |
| Raíz grande (GB) con 1 GB RAM | ❌ (fastboot buffer) | ✅ (streaming) |
| Script reproducible/CI | ✅ | ⚠️ GUI |
| Cambiar solo el bootloader | ✅ | ✅ |

**Resumen:** UUU es excelente para desarrollo de U-Boot y pruebas, pero para
instalar una Debian completa en el DSA2LS, MfgTool es la herramienta adecuada.
