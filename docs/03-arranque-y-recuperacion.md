# 03 — Arranque, modo de descarga y recuperación

## 1. Cadena de arranque del i.MX6

```
┌─────────────────────────────────────────────────────────────┐
│ 1. Boot ROM (IROM, 0x00000000)                              │
│    - Lee los eFUSE/GPIO de selección de dispositivo         │
│    - Prueba: eMMC boot0 → SD → … → descarga serie (USB)     │
│    - Busca la cabecera IVT en el offset 0x400               │
└──────────────────────────┬──────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────┐
│ 2. IVT + DCD + U-Boot (en eMMC boot0, SD o RAM por USB)      │
│    - El DCD inicializa DDR3, PMIC, relojes…                 │
│    - U-Boot configura MMC, USB, vídeo, red                   │
└──────────────────────────┬──────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────┐
│ 3. Carga del sistema                                         │
│    - Android: `booti` lee boot.img de la partición `boot`    │
│    - Linux:   distro boot lee extlinux.conf del área usuario │
└──────────────────────────┬──────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────┐
│ 4. Kernel + initramfs + rootfs                               │
└─────────────────────────────────────────────────────────────┘
```

Puntos clave:

- **La ROM no se puede borrar**: aunque la eMMC quede corrupta, el modo de
  descarga serie siempre está disponible. El equipo no es “brickeable” de forma
  permanente.
- El **IVT** debe estar en el offset **1024 bytes** del dispositivo de arranque.
  Los ficheros `.bin`/`.imx` de Freescale ya incluyen 1 KB de relleno y el IVT
  en `0x400`; por eso se escriben con `dd … seek=2 skip=2` (512 B × 2) o se
  envían tal cual por USB. `10-compilar-uboot.sh` añade ese relleno si la imagen
  de mainline viene con el IVT en `0x0`.
- La eMMC tiene una **partición de arranque hardware** (`boot0`) separada del
  área de usuario. El U-Boot vive ahí; las particiones normales (boot, system,
  data…) están en el área de usuario.

## 2. Modos de arranque

| Modo | Cómo se selecciona | Qué ejecuta |
|---|---|---|
| **eMMC boot0** | `PARTITION_CONFIG` con boot0 habilitado (valor `8`) | U-Boot instalado |
| **SD** | Sin bootloader válido en eMMC, o eFUSE/GPIO que prioriza SD | U-Boot de la SD |
| **Descarga serie (USB)** | Puentear el jumper al conectar AC | Nada: la ROM espera a MfgTool/UUU |
| **Recovery Android** | Botón trasero (clip) al encender | `recovery.img` (solo si hay Android) |

### Cómo se habilita boot0

Desde el Linux de flasheo (lo hace `ucl2.xml`):

```sh
echo 0 > /sys/block/mmcblk0boot0/force_ro     # permitir escritura
dd if=$FILE of=/dev/mmcblk0boot0 bs=512 seek=2 skip=2
echo 1 > /sys/block/mmcblk0boot0/force_ro     # volver a solo lectura
echo 8 > /sys/devices/platform/sdhci-esdhc-imx.3/mmc_host/mmc0/mmc0:0001/boot_config
```

Desde U-Boot:

```
mmc dev 3
mmc partconf 3 0 1 0
```

`mmc partconf <dev> <boot_ack> <boot_partition> <partition_access>`:

- `boot_ack = 0` → sin confirmación de arranque (igual que el valor `8` del
  fabricante).
- `boot_partition = 1` → `BOOT_PARTITION_ENABLE = 1` (boot0).
- `partition_access = 0` → el área de usuario sigue siendo la partición de
  datos.

Para habilitar boot0 con confirmación (`boot_ack = 1`, EXT_CSD = `0x48`) usa
`mmc partconf 2 1 1 0`. Para deshabilitar el arranque desde boot0 usa
`mmc partconf 2 0 0 0`.

## 3. Modo de descarga serie (USB)

### Identificadores USB

| Fase | VID:PID | Clase | Qué es |
|---|---|---|---|
| BootStrap | `15A2:0061` | HID | ROM del i.MX6 en serial download |
| Updater | `066F:37FF` | Mass Storage | Linux en RAM (UTP) |
| Android ADB | `18D1:4E41` / `18D1:4E42` | ADB/MTP | Android ya instalado |

El log del paquete muestra exactamente esta secuencia.

### Procedimiento oficial (Shuttle)

1. PC con Windows XP SP3 o superior (Windows 10/11 también funciona, ver
   “Drivers” más abajo).
2. Cable USB a mini-USB.
3. Pinzas de punta fina o clip.
4. `MfgTool2.exe` y el paquete descomprimido.

Pasos:

1. Ejecuta `MfgTool2.exe` y espera a que aparezca la ventana.
2. Conecta la alimentación AC **mientras** puenteas el agujero del jumper con
   las pinzas. **No sueltes** hasta que MfgTool detecte el dispositivo.
3. MfgTool mostrará un dispositivo HID (`15A2:0061`).
4. Pulsa **Start**.
5. Cuando aparezca el diálogo **“Jumping to OS image”**, pulsa **Cancel**.
   Es un aviso de la herramienta, no un fallo.
6. Espera a que la barra de progreso se ponga **verde** y el log muestre
   `Update Complete!`.
7. Pulsa **Stop**, apaga el equipo (desconecta AC), desconecta el USB y pulsa
   **Exit**.
8. Vuelve a encender: debe arrancar el sistema recién instalado.

> **No sueltes el jumper antes de que MfgTool detecte el HID.** Si lo sueltas
> demasiado pronto, la ROM puede arrancar la eMMC y el PC no verá nada.

### Drivers en Windows 10/11

MfgTool usa HID para el modo de descarga (no necesita driver especial) y
Mass Storage para el Linux en RAM. Si el dispositivo aparece con signo de
exclamación:

1. Abre el Administrador de dispositivos.
2. Busca `USB Input Device` / `HID-compliant device` con VID `15A2`.
3. Si MfgTool no lo detecta, instala el driver WinUSB con **Zadig**
   (opción *WinUSB*) sobre `15A2:0061`.
4. Para el modo Updater (`066F:37FF`) Windows lo trata como disco USB; no hace
   falta driver.

En Linux, MfgTool no existe; usa **UUU** (ver `docs/07-uuu.md`) o ejecuta
MfgTool en una máquina virtual Windows con passthrough USB.

## 4. Qué hace exactamente `ucl2.xml`

La receta completa se ejecuta en dos estados:

### Estado `BootStrap` (HID `15A2:0061`)

```xml
<CMD state="BootStrap" type="boot"  body="BootStrap" file="u-boot-mx6dl-sabresd.bin"/>
<CMD state="BootStrap" type="load"  file="uImage"                  address="0x10800000"/>
<CMD state="BootStrap" type="load"  file="initramfs.cpio.gz.uboot" address="0x10C00000"/>
<CMD state="BootStrap" type="jump"/>
```

1. Envía el U-Boot temporal a la ROM y lo ejecuta.
2. Carga el kernel de recuperación en `0x10800000`.
3. Carga el initramfs en `0x10C00000`.
4. Salta al kernel.

### Estado `Updater` (Mass Storage `066F:37FF`)

El Linux en RAM ejecuta los comandos que MfgTool le envía por UTP:

```sh
# 1. Bootloader definitivo en la partición de arranque de la eMMC
echo 0 > /sys/block/mmcblk0boot0/force_ro
dd if=$FILE of=/dev/mmcblk0boot0 bs=512 seek=2 skip=2
echo 1 > /sys/block/mmcblk0boot0/force_ro
echo 8 > /sys/.../boot_config

# 2. Tabla de particiones
tar xf $FILE
sh mksdcard-android.sh /dev/mmcblk0

# 3. Imágenes
dd if=$FILE of=/dev/mmcblk0p1          # boot.img (crudo)
mkfs.ext4 -b 4096 -m 0 /dev/mmcblk0p4  # data
mkfs.ext4 /dev/mmcblk0p5               # system
mkfs.ext4 /dev/mmcblk0p6               # cache
mkfs.ext4 /dev/mmcblk0p7               # vendor
pipe dd of=/dev/mmcblk0p5 bs=512       # system.img
pipe dd of=/dev/mmcblk0p2 bs=512       # recovery.img
```

`send` transfiere un fichero y deja su ruta en `$FILE`; `pipe dd` envía el
fichero por *streaming* directo a `dd`; `frf` fuerza el vaciado de cachés.

## 5. Interpretar `MfgTool.log`

El log incluido es una sesión real y sirve de referencia. Líneas clave:

```
ExecuteCommand--Boot, File is ...\u-boot-mx6dl-sabresd.bin
ExecuteCommand--Load, File is ...\uImage, address is 0x10800000
ExecuteCommand--Load, File is ...\initramfs.cpio.gz.uboot, address is 0x10C00000
*********MxHidDevice[...] Jump to Ramkernel successfully!**********
DEVICE_ARRIVAL_EVT(USB#VID_066F&PID_37FF...)
Device::hubIndex::getmsc ... VOLUME_ARRIVAL_EVT(F)
ExecuteCommand--Push, Body is $ dd if=$FILE of=/dev/mmcblk0boot0 bs=512 seek=2 skip=2
...
ExecuteCommand--Push, Body is $ echo Update Complete!
DEVICE_REMOVAL_EVT(VID_066F&PID_37FF)
DEVICE_ARRIVAL_EVT(VID_18D1&PID_4E41)     # Android arrancado
```

Un fallo típico del log:

```
MxHidDevice::Write() Error writing to device 0x1f.
Download(): TransData(0x10E00000, 0x200000, 0x0, 0x32F0000) failed.
...
Command Load execute failed, retry count: 3
```

Es un fallo de transmisión HID (cable, hub, puerto USB o driver). En el log
incluido ocurrió en el primer intento y desapareció al reintentar. Recomendaciones:

- Usa un puerto USB **directo** del PC, no un hub.
- Prueba otro cable mini-USB corto y de calidad.
- Cierra programas que puedan abrir el dispositivo HID.
- Reinicia MfgTool y vuelve a entrar en modo descarga.
- En Windows, desactiva la suspensión selectiva de USB.

## 6. Recuperación de un equipo “bricked”

Si un flasheo se interrumpe o el U-Boot nuevo no arranca:

1. Desconecta AC.
2. Conecta el mini-USB al PC.
3. Abre MfgTool con el perfil original (Android) o con tu perfil Linux.
4. Conecta AC puenteando el jumper.
5. Pulsa **Start** y espera a verde.
6. El equipo queda con un sistema funcional.

Si ni siquiera aparece `15A2:0061`:

- Comprueba que el cable es de **datos** (no solo carga).
- Prueba otro PC/puerto.
- Verifica que puenteas el agujero correcto (jumper, no el botón de recovery).
- Mide 5 V en la placa; una fuente interna defectuosa impide el arranque.
- Como último recurso, localiza los pads de UART1 y mira si la ROM imprime algo
  (`Serial Download` / `HAB`). Si no hay actividad, el SoC o la alimentación
  pueden estar dañados.

## 7. Botón de recuperación Android

El orificio pequeño de la parte trasera hace de **“Volume Down”**:

- Pulsado al encender → menú de *recovery* de Android (si Android sigue
  instalado).
- Permite *factory reset* o aplicar una actualización desde SD.
- **No** sirve para entrar en modo descarga serie; para eso está el jumper.

## 8. Arranque seguro (HAB)

El i.MX6 tiene arranque seguro por eFUSE (HAB). Los binarios de Shuttle
**no están firmados** (no hay CSF/IMG en los `.bin`), lo que indica que el
dispositivo no tiene HAB cerrado. Si lo estuviera, la ROM rechazaría cualquier
U-Boot mainline y el flasheo fallaría al arrancar. Antes de invertir tiempo en
la ruta A, puedes comprobarlo indirectamente: si el U-Boot de Shuttle arranca
por USB, HAB está abierto (o en modo *open*), y mainline también arrancará.

## 9. Resumen de comprobaciones tras el flasheo

En el U-Boot mainline del proyecto la eMMC es `mmc 3` (USDHC4) y la SD es
`mmc 1` (USDHC3); compruébalo siempre con `mmc list`.

| Comprobación | Cómo |
|---|---|
| U-Boot mainline arranca | Consola serie: mensaje `U-Boot 20xx.xx` |
| Detecta la eMMC | `mmc list`, `mmc info` |
| Detecta la SD | `mmc list` con tarjeta insertada |
| Encuentra el kernel | `ext4ls mmc 3:1 /` o `ls mmc 3:1 /` |
| Arranca Linux | Consola HDMI/serie con `Booting Linux…` |
| Root correcto | `mount | grep ' / '` muestra `LABEL=root` |
| Red | `ip a`, `ethtool eth0` |
| Wi-Fi | `dmesg | grep rtl`, `iw dev` |
| Pantalla | `dmesg | grep -i hdmi`, `modetest` (si está instalado) |
