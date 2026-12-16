# 09 — Solución de problemas y recuperación

Casi todo lo que puede salir mal aquí es recuperable: la **Boot ROM del i.MX6
no se puede borrar** y siempre ofrece el modo de descarga serie. La regla de oro
es: *si algo falla, vuelve a flashear con MfgTool y el perfil original*.

---

## 1. El equipo no arranca nada

| Comprobación | Cómo |
|---|---|
| ¿Hay alimentación? | LED de la placa / ventilador / 5 V en el conector |
| ¿La fuente interna da 5 V? | Medir en la placa; una fuente agotada impide arrancar |
| ¿Arranca Android original? | Si tampoco, el problema es hardware, no el flasheo |
| ¿Consola serie muda? | Sin actividad en `ttymxc0` ni al puentear el jumper → SoC/fuente |

Si no arranca ni el firmware original, no sigas con la instalación de Linux:
primero hay que recuperar el hardware.

---

## 2. MfgTool no detecta el dispositivo

Síntomas: no aparece `15A2:0061`, el log no avanza, o el PC no ve ningún USB
nuevo.

1. **Cable**: debe ser de **datos**. Muchos cables mini-USB solo cargan.
2. **Jumper**: hay que puentearlo **en el momento de conectar AC** y mantenerlo
   hasta que MfgTool detecte el HID. Si lo sueltas antes, la ROM arranca la eMMC.
3. **Puerto USB**: usa uno directo del PC, no un hub. Prueba otro puerto (mejor
   USB 2.0).
4. **Administrador de dispositivos**:
   - Windows 10/11: busca `HID-compliant device` con VID `15A2`.
   - Si aparece con `!`, instala **WinUSB** con Zadig sobre `15A2:0061`.
5. **Otra instancia**: cierra MfgTool, espera 5 s, vuelve a abrirlo.
6. **Otro PC**: descarta un problema de driver/OS.

En Linux, UUU no necesita driver, pero sí regla udev (`docs/07` §1).

---

## 3. Errores de escritura HID durante la carga

Ejemplo real del log incluido:

```
MxHidDevice::Write() Error writing to device 0x1f.
Download(): TransData(...) failed.
Command Load execute failed, retry count: 3
```

Es un fallo de transmisión (cable/hub/driver), no del firmware. En el log del
paquete ocurrió en el primer intento y desapareció al reintentar.

- Pulsa **Stop**, desconecta AC y USB, y repite desde el jumper.
- Cambia cable/puerto; evita hubs y alargadores.
- Desactiva la **suspensión selectiva de USB** en Windows.
- Cierra VPN/antivirus que intercepten USB.
- Si persiste, prueba otro PC.

Si el fallo ocurre al cargar el **initramfs** (el fichero grande), suele ser el
cable: es la transferencia más larga del proceso.

---

## 4. El flasheo llega a verde pero no arranca

### 4.1 No aparece nada por HDMI

- Conecta la **consola serie** (`ttymxc0`, 115200 8N1). Si ahí hay mensajes, el
  arranque funciona y el problema es solo el vídeo.
- Prueba otro cable/puerto HDMI y otro monitor.
- Añade a `extlinux.conf`:
  ```
  video=HDMI-A-1:1920x1080@60
  ```
- El DTB `imx6dl-sabresd.dtb` habilita HDMI **y** LVDS. En el DSA2LS la salida
  VGA puede ir por LVDS con un puente; si usas VGA y no hay imagen, es normal en
  mainline (ver `docs/02` §4).

### 4.2 La consola serie muestra `Starting kernel ...` y se queda ahí

Causas típicas:

| Causa | Solución |
|---|---|
| DTB equivocado o ausente | `FDT /imx6dl-sabresd.dtb` y comprobar que existe |
| `zImage` corrupto | Regenerar `boot.ext4` |
| Initramfs incompatible | Regenerar el initramfs dentro del chroot armhf |
| `console=` mal | `console=ttymxc0,115200` (UART1) |
| Direcciones de carga solapadas | Deja que `extlinux` las gestione |

### 4.3 `Kernel panic - not syncing: VFS: Unable to mount root fs`

El kernel arranca pero no encuentra/monta la raíz.

| Causa | Solución |
|---|---|
| Etiqueta incorrecta | `root=LABEL=root` debe coincidir con `e2label /dev/mmcblk0p2` |
| La partición no existe | Comprobar tabla (`sfdisk -d /dev/mmcblk0`) |
| Falta driver ext4/MMC en el initramfs | Regenerar initramfs; `MODULES=most` |
| Numeración distinta | Usar `root=LABEL=root rootwait` (no `mmcblk0p2` fijo) |
| Rootfs no escrito | Repetir flasheo de `root.ext4` |
| Etiqueta duplicada (eMMC + SD) | Renombrar una (`rootsd`) y ajustar `root=` |

Desde el propio kernel puedes comprobar con un initramfs de rescate:

```sh
blkid
cat /proc/partitions
```

### 4.4 U-Boot no encuentra `extlinux.conf`

En el U-Boot mainline del proyecto la eMMC es `mmc 3` (USDHC4). Síntomas en
consola:

```
Scanning mmc 3:1...
** No partition table - mmc 3 **
```
o
```
Found /extlinux/extlinux.conf ... (no)
```

Comprobaciones en el prompt de U-Boot:

```text
=> mmc list
=> mmc dev 3
=> mmc part
=> ext4ls mmc 3:1 /
=> ext4ls mmc 3:1 /extlinux
```

- Si `ext4ls` falla con `** Unrecognized filesystem type **`, tu U-Boot no
  tiene ext4: recompílalo con `CONFIG_FS_EXT4` o usa una partición FAT y
  `fatls`.
- Si `mmc part` no muestra `p1`, la tabla no se creó: repite `mklinux.sh`.
- Revisa que `extlinux.conf` esté en `/extlinux/extlinux.conf` dentro de `p1`
  (no en `/boot/extlinux/...`, salvo que también exista ahí).
- Si U-Boot no arranca solo (no ejecuta *sysboot*), lánzalo a mano:
  ```text
  => sysboot mmc 3:1 any 0x11000000 /extlinux/extlinux.conf
  ```
  (`sysboot` toma `kernel_addr_r`, `fdt_addr_r` y `ramdisk_addr_r` del entorno;
  si faltan, defínelas como en `linux/uboot-boot.fragment`).

### 4.5 Bucle de reinicio

- U-Boot arranca, falla, reinicia. Suele ser raíz no montada + `panic=` corto.
- Añade `panic=10` al `APPEND` para poder leer el error, y `loglevel=7`.
- Detén el arranque por consola y prueba a mano:
  ```text
  => ext4load mmc 3:1 0x12000000 /zImage
  => ext4load mmc 3:1 0x18000000 /imx6dl-sabresd.dtb
  => ext4load mmc 3:1 0x13000000 /initrd.img
  => bootz 0x12000000 0x13000000:${filesize} 0x18000000
  ```

---

## 5. Problemas con el bootloader en `boot0`

### 5.1 El U-Boot nuevo no arranca (pantalla y serie mudas)

- El fichero escrito no es una imagen i.MX válida, o se escribió en el offset
  equivocado. La imagen generada por `10-compilar-uboot.sh` debe tener
  `d1 00 20 40` en `0x400` y 1 KiB de relleno al principio. No hace falta que
  empiece por `b6 01 00 ea`: ese *branch* es del cargador del fabricante; la
  imagen mainline normalizada empieza por ceros.
- Verifica en el host:
  ```bash
  xxd -l 16 linux/out/u-boot-flash.imx
  xxd -s 0x400 -l 8 linux/out/u-boot-flash.imx
  ```
- Vuelve a flashear por MfgTool. La ROM siempre puede recibir una imagen buena.
- `linux/out/u-boot-build.txt` registra `ivt_offset` y, en builds con SPL,
  `uboot_offset`. Este último debe coincidir con el sector que usa el SPL
  (`CONFIG_SYS_MMCSD_RAW_MODE_U_BOOT_SECTOR`); si no, el SPL arranca pero no
  encuentra U-Boot.

### 5.2 `boot0` es demasiado pequeño

- Consulta el tamaño: `cat /sys/block/mmcblk0boot0/size` (bloques de 512 B).
  Muchas eMMC de 4 GB tienen `boot0` de **1 MiB**.
- Un U-Boot mainline con SPL (`u-boot-flash.imx`, ≈764 KB) cabe en 1 MiB, pero
  deja poco margen; comprueba el tamaño antes de escribir.
- Si no cabe:
  - compila sin SPL (imagen menor), o
  - instala el U-Boot en la **SD** y arranca desde ella (ruta C).

### 5.3 El U-Boot arranca pero no ve la eMMC

```text
=> mmc list
=> mmc dev 3
=> mmc info
```

- Si `mmc list` no muestra la eMMC, el DTB/clock del controlador no coincide.
  Prueba `mmc dev 0`, `1`, `2`, `3`, `4` para localizarla.
- `mmc part` debe listar `p1`/`p2`.

### 5.4 `boot_config` no existe en esa ruta

La ruta sysfs depende de la versión del kernel:

```sh
# Kernels antiguos (3.x, el del initramfs)
/sys/devices/platform/sdhci-esdhc-imx.3/mmc_host/mmc0/mmc0:0001/boot_config

# Kernels modernos (5.x/6.x)
/sys/block/mmcblk0boot0/force_ro
/sys/block/mmcblk0boot0/device/boot_config   # o similar
```

Busca con:

```sh
find /sys -name boot_config 2>/dev/null
find /sys -name force_ro 2>/dev/null
```

Y en U-Boot siempre puedes usar `mmc partconf 3 0 1 0`.

### 5.5 El U-Boot arranca pero se reinicia al leer `p1`

- La imagen ext4 de `p1` está corrupta o incompleta (flasheo interrumpido).
- Vuelve a escribir `boot.ext4` y comprueba el tamaño exacto (256 MiB).
- Prueba `ext4ls mmc 3:1 /` antes de arrancar.

---

## 6. La consola serie no funciona

| Síntoma | Causa |
|---|---|
| Basura/ruido | Baudios incorrectos (debe ser 115200 8N1) o GND mal |
| Nada | TX/RX cruzados mal, adaptador a 5 V, pads equivocados |
| Solo letras sueltas | Masa flotante o cable largo |
| Funciona al principio y se corta | Alimentación del adaptador |

- Usa adaptador **3,3 V** (nunca 5 V en los pads del SoC).
- TX adaptador → RX placa, RX adaptador → TX placa, GND ↔ GND. No conectes VCC.
- Prueba **UART1** (`ttymxc0`) y, si no hay nada, **UART2** (`ttymxc1`, la que
  usa Android).
- El DSA2LS no trae conector: hay que localizar los pads en la placa.

---

## 7. Red y Wi-Fi

### Ethernet no aparece

```sh
ip a
dmesg | grep -i fec
ethtool eth0
```

- El PHY es **AR8033**; mainline lo soporta con `at803x`.
- Si no hay `eth0`, falta el driver `fec` o el DTB no describe el PHY.
- Prueba `ip link set eth0 up` y mira el LED del conector.

### Wi-Fi RTL8192CU no funciona

```sh
dmesg | grep -i -e rtl -e 8192
iw dev
rfkill list
```

- Instala `firmware-realtek` (incluido por `20-crear-rootfs.sh`).
- El firmware debe estar en `/lib/firmware/rtlwifi/rtl8192cufw.bin`.
- Si usas `rtl8xxxu` (mainline) en lugar de `rtl8192cu`, el firmware es el mismo.
- `nmcli device wifi list` para escanear.

---

## 8. Hora y RTC

El i.MX6 tiene **SNVS RTC sin batería** en el DSA2LS: al cortar AC se pierde la
hora. Soluciones:

```sh
# Sincronizar por red al arrancar
sudo systemctl enable --now systemd-timesyncd
timedatectl
```

Si necesitas hora exacta sin red, hay que añadir una batería al pin de RTC (si
la placa lo expone) o usar un RTC I²C externo.

---

## 9. Entorno gráfico (GUI)

Solo aplica si creaste el rootfs con `GUI=lxde|lxqt|xfce` (`docs/06` §3.1).

### 9.1 La pantalla queda negra o en modo texto

1. Comprueba que el kernel ve la salida de vídeo:
   ```sh
   dmesg | grep -i -e drm -e hdmi -e imx-drm -e etnaviv
   ls /dev/dri
   ```
2. Si no existe `/dev/dri/card0`, el driver DRM no cargó: revisa que el DTB sea
   `imx6dl-sabresd.dtb` y que el monitor esté conectado **al encender**.
3. Fuerza la resolución en el arranque (línea `APPEND` de `extlinux.conf`):
   ```
   video=HDMI-A-1:1920x1080@60
   ```
4. Arranca Xorg a mano para ver el error real:
   ```sh
   sudo systemctl stop lightdm
   sudo Xorg -configure          # genera /root/xorg.conf.new
   sudo startx -- -logverbose 6
   ```
5. Prueba el driver `fbdev` si `modesetting` falla:
   ```sh
   sudo Xorg :0 -configure
   # en xorg.conf, Section "Device": Driver "fbdev"
   ```

### 9.2 El escritorio va muy lento

- Es normal con renderizado por software: el i.MX6DL es un Cortex-A9 dual a
  1 GHz.
- Usa **LXDE** o **LXQT** en lugar de XFCE; evita GNOME/KDE.
- Desactiva composición/efectos (en LXDE: `lxappearance` → sin compositor).
- Comprueba que `etnaviv` está activo:
  ```sh
  glxinfo -B | grep -i -e renderer -e "OpenGL"
  ```
  Si el *renderer* es `llvmpipe`, el GPU no se está usando.

### 9.3 No aparece el login gráfico

```sh
systemctl status lightdm
journalctl -u lightdm -b
ls /usr/share/xsessions/          # debe existir la sesión del escritorio
```

- Si `lightdm` no arranca, mira si `graphical.target` está activo:
  ```sh
  systemctl get-default
  sudo systemctl set-default graphical.target
  ```
- Sin teclado/ratón USB conectados no podrás iniciar sesión en el *greeter*.

### 9.4 VGA no da imagen

El DSA2LS parece usar un puente **LVDS→VGA**. Mainline habilita LVDS y HDMI en
`imx6dl-sabresd.dtb`, pero el puente puede requerir cambios de device tree. Usa
**HDMI** mientras depuras; VGA no está garantizado.

---

## 10. Recuperación de emergencia desde U-Boot

Con consola serie, detén el arranque y usa:

```text
=> help
=> mmc list
=> mmc dev 3
=> mmc part
=> printenv
=> setenv bootargs 'console=ttymxc0,115200 root=LABEL=root rootwait rw'
=> saveenv
=> boot
```

Cargar una imagen nueva desde un USB (si U-Boot tiene USB storage):

```text
=> usb start
=> usb storage
=> ext4ls usb 0:1 /
=> ext4load usb 0:1 0x12000000 /zImage
=> ext4load usb 0:1 0x18000000 /imx6dl-sabresd.dtb
=> ext4load usb 0:1 0x13000000 /initrd.img
=> bootz 0x12000000 0x13000000:${filesize} 0x18000000
```

Por red (si U-Boot tiene TFTP):

```text
=> setenv serverip 192.168.1.10
=> setenv ipaddr  192.168.1.50
=> tftp 0x12000000 zImage
=> tftp 0x18000000 imx6dl-sabresd.dtb
=> tftp 0x13000000 initrd.img
=> bootz 0x12000000 0x13000000:${filesize} 0x18000000
```

---

## 11. Recuperación total (brick)

1. Desconecta AC.
2. Conecta mini-USB al PC y abre MfgTool **con el paquete original**.
3. Conecta AC puenteando el jumper.
4. **Start** → **Cancel** en “Jumping to OS image” → esperar verde.
5. El equipo vuelve a Android de fábrica.

Si ni así aparece `15A2:0061`:

- Prueba otro PC/cable.
- Comprueba el jumper y la alimentación.
- Como último recurso, busca actividad en los pads de UART1 al arrancar. Sin
  actividad ni en modo descarga, el SoC o la alimentación están dañados.

---

## 12. Tabla rápida de síntomas

| Síntoma | Sección |
|---|---|
| No arranca nada | §1 |
| MfgTool no detecta | §2 |
| Error HID al cargar | §3 |
| Verde pero pantalla negra | §4.1 |
| `Starting kernel...` y nada | §4.2 |
| `VFS: Unable to mount root fs` | §4.3 |
| U-Boot no ve `extlinux` | §4.4 |
| Bucle de reinicio | §4.5 |
| U-Boot nuevo no arranca | §5.1 |
| `boot0` pequeño | §5.2 |
| U-Boot no ve eMMC | §5.3 |
| Consola serie muda | §6 |
| Sin Ethernet / Wi-Fi | §7 |
| Hora incorrecta | §8 |
| GUI: pantalla negra o sin login | §9 |
| Equipo “bricked” | §11 |
| El build falla en WSL | §13 |

---

## 13. El build falla en WSL (o no hay host Linux)

Síntomas típicos:

- `wsl --install -d Debian` termina con
  `Wsl/InstallDistro/Service/RegisterDistro/CreateVm/HCS/ERROR_MOD_NOT_FOUND`.
- En WSL1, `debootstrap` falla con `Exec format error` al ejecutar `/bin/sh`
  armhf, o `qemu-arm-static` no arranca.

| Situación | Qué hacer |
|---|---|
| WSL2 no crea la VM | Activa VT-x/AMD-V en la BIOS/UEFI, o la virtualización anidada si Windows ya es una VM. `systeminfo` debe indicar que la virtualización está habilitada. |
| Solo hay WSL1 | No sirve para el rootfs armhf: `binfmt_misc` rechaza el registro de qemu (`EINVAL`) y PRoot falla por `ptrace`. Usa un Linux nativo, un contenedor privilegiado o GitHub Actions. |
| Sin host Linux | Haz push a `main` y descarga la imagen desde *Releases* (o los artefactos en *Actions → build*); ver `README.md` §4. |

El workflow `.github/workflows/build.yml` compila en Ubuntu 22.04 y Debian 12
las variantes `GUI=none` y `GUI=lxde`, y publica automáticamente en *Releases*
la imagen de disco completa `dsa2ls-linux-<distro>-<gui>-sd.img.gz` junto con
`u-boot-flash.imx`, `boot.ext4`, `root.ext4.gz` y `SHA256SUMS`.

### Errores del build en contenedor

| Síntoma | Causa y solución |
|---|---|
| `E: Release signed by unknown key (key id F8D2585B8783D481)` al crear el rootfs | El host tiene un `debian-archive-keyring` anterior a bookworm (Ubuntu 22.04 trae 2021.x). `20-crear-rootfs.sh` comprueba la firma de `InRelease` y, si falla, descarga el keyring de la propia suite desde el mirror. |
| `Falta .../linux/out/root/sbin/init (ejecuta 10/20/30 antes)` | `/sbin/init` es un enlace absoluto a `/lib/systemd/systemd`: desde el host no resuelve aunque exista en el rootfs. Los scripts comprueban también con `-L`; si usas una copia antigua, actualízala. |
