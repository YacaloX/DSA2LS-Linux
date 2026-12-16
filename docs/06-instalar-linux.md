# 06 — Instalar Linux en el DSA2LS (procedimiento completo)

Este es el documento principal. Describe la **ruta A**: reutilizar el flujo USB
de fábrica (MfgTool + Linux en RAM) para escribir un **U-Boot mainline** en la
partición de arranque de la eMMC y una **Debian armhf completa** en el área de
usuario. Al final el equipo arranca solo con U-Boot → `extlinux` → Linux.

> **Lee antes `docs/09-solucion-problemas.md`.** El procedimiento es recuperable
> (la ROM del i.MX6 no se puede borrar), pero un error puede dejarte sin sistema
> hasta que vuelvas a flashear. Ten el paquete original a mano.

---

## 0. Resumen visual

```
┌────────────── HOST LINUX ──────────────┐      ┌─────────── DSA2LS ───────────┐
│ 10-compilar-uboot.sh  → u-boot-flash.imx │      │                              │
│ 20-crear-rootfs.sh    → root/ (Debian) │      │  eMMC                        │
│ 30-preparar-arranque  → boot.ext4      │      │  ├─ boot0  ← U-Boot mainline │
│ 40-crear-imagen.sh    → root.ext4      │      │  └─ user                   │
│ 50-empaquetar-mfg     → flash dir/     │      │      ├─ p1 boot (ext4)       │
└───────────────────┬────────────────────┘      │      └─ p2 root (ext4)       │
                    │                           │                              │
                    ▼                           │                              │
        ┌───────────────────────┐               │                              │
        │ MfgTool2.exe (Windows)│── USB HID ───►│ ROM → U-Boot MFG → Linux RAM │
        │ perfil mfgtool-linux  │── UTP ───────►│ dd boot0 + dd p1 + dd p2     │
        └───────────────────────┘               └──────────────────────────────┘
```

La diferencia con el flasheo de Android es **solo el payload**:

| Paso | Android (original) | Linux (ruta A) |
|---|---|---|
| Bootloader en `boot0` | `u-boot-6dl.bin` (Android) | `u-boot-flash.imx` (mainline) |
| Particiones | 8 particiones Android | 2 particiones (`boot`, `root`) |
| Contenido de `p1` | `boot.img` crudo | imagen ext4 con kernel/DTB/initrd/extlinux |
| Contenido del resto | `system/cache/data` | imagen ext4 con Debian |

El entorno Linux en RAM del paquete (`initramfs.cpio.gz.uboot`) **no se
modifica**: sigue siendo el que ejecuta los comandos que le manda MfgTool.

---

## 1. Requisitos

### Hardware

- Un DSA2LS (obviamente) y su fuente.
- Cable **mini-USB de datos**.
- Pinzas de punta fina o un clip para el jumper de recuperación.
- Un PC **Windows** (para MfgTool) o un **Linux** (para UUU, ver `docs/07`).
- Opcional pero muy recomendable: adaptador **USB-TTL 3,3 V** para la consola
  serie (`ttymxc0`, 115200 8N1), ver `docs/02` §7.

### Software

- **Host Linux de construcción**: Debian 12/13 o Ubuntu 22.04/24.04, nativo,
  WSL2 o un contenedor Docker privilegiado. Necesita `sudo`, ~10 GB libres y
  conexión a Internet.
  - **WSL2** es la opción cómoda en Windows, pero necesita virtualización
    (VT-x/AMD-V, o virtualización anidada si Windows ya corre dentro de una VM).
    Si `wsl --install` falla con `CreateVm/HCS/ERROR_MOD_NOT_FOUND`, no hay
    virtualización disponible en ese equipo.
  - **WSL1 no sirve para este build**: su `binfmt_misc` rechaza el registro de
    `qemu-arm` (`EINVAL`) y no puede ejecutar binarios armhf; PRoot tampoco
    funciona porque `ptrace` provoca *segfault*.
  - Si no hay forma de ejecutar armhf en local, usa el workflow de GitHub
    Actions (`.github/workflows/build.yml`): compila en Ubuntu 22.04 y Debian 12
    (contenedores) y publica en *Releases* la imagen completa
    `dsa2ls-linux-<distro>-<gui>-sd.img.gz`, además de `u-boot-flash.imx`,
    `boot.ext4` y `root.ext4.gz`.
- **Windows para flashear**: el paquete original sin modificar (copia).
- `qemu-user-static` y `binfmt_misc` para construir el rootfs armhf en un host
  x86_64 (los instala `linux/00-instalar-dependencias.sh`).

### Tiempo estimado

| Fase | Tiempo |
|---|---|
| Dependencias | 5–10 min |
| Compilar U-Boot | 3–10 min |
| Crear rootfs Debian | 20–40 min (descarga + chroot) |
| Empaquetar imágenes | 5 min |
| Flashear por USB | 10–25 min (según tamaño del rootfs) |
| Primer arranque | 2–5 min |

---

## 2. Fase 1 — Compilar U-Boot mainline

```bash
cd <repo>
./linux/00-instalar-dependencias.sh      # una sola vez
./linux/10-compilar-uboot.sh
```

El script:

1. Clona U-Boot (rama estable) en `linux/src/u-boot`.
2. Aplica `mx6sabresd_defconfig` (no existe un `imx6dl-sabresd_defconfig`; la
   SABRE-SD usa la misma configuración para Quad y DualLite y selecciona el DTB
   `imx6dl-sabresd.dtb` en tiempo de arranque con `findfdt`).
3. Compila y deja en `linux/out/u-boot-flash.imx` una copia normalizada de la
   imagen flasheable generada, que puede venir de:
   - `u-boot-dtb.imx` — imagen completa con IVT/DCD (preferida), o
   - `u-boot-with-spl.imx` — imagen combinada SPL + U-Boot si la build usa SPL.
   `linux/out/u-boot-build.txt` indica cuál se usó, su tamaño y los offsets
   del IVT y del FIT de U-Boot.

U-Boot mainline suele generar la imagen SPL con el IVT en `0x0`. El script lo
detecta y le añade 1 KiB de relleno, de modo que `u-boot-flash.imx` siempre
tiene **1 KiB de relleno y el IVT en el offset `0x400`**. Se escribe en `boot0`
con el mismo `seek=2 skip=2` que usa el fabricante.

Para el DSA2LS nos interesa:

- Consola en **UART1** (`ttymxc0`, la del puerto de depuración).
- Arranque por **sysboot** (`extlinux.conf`): `10-compilar-uboot.sh` aplica
  siempre `linux/uboot-boot.fragment`, que activa `CONFIG_CMD_SYSBOOT`, fija
  las direcciones de carga (`kernel_addr_r`, `fdt_addr_r`, `ramdisk_addr_r`) y
  define un `CONFIG_BOOTCOMMAND` que ejecuta `sysboot` sobre `mmc 3:1`
  (eMMC; `mmc 1:1` y `mmc 4:1` como respaldo).
- Soporte **ext4** para leer `p1` (`CONFIG_FS_EXT4=y`, ya activo en
  `mx6sabresd_defconfig`; `linux/uboot-ext4.fragment` sigue disponible para
  añadirlo con `--fragment ext4`). El script falla si falta alguna opción de
  arranque necesaria.

> Si prefieres no compilar, puedes usar un U-Boot precompilado de una distro
> (por ejemplo el paquete `u-boot-imx` de Debian armhf), **pero** ese paquete
> no incluye el target `mx6sabresd`; compilar es la vía fiable.

### Riesgo del DCD/SPL (importante)

El DCD que inicializa la DDR viene de la placa **SABRE-SD**. El DSA2LS es una
derivación de esa placa, así que debería coincidir, pero si tu unidad usa una
configuración de memoria distinta el U-Boot mainline puede quedarse mudo al
arrancar (la DDR no se inicializa). Señales:

- No hay nada por consola serie ni por HDMI tras encender.
- El equipo se queda en la ROM (puedes volver a entrar en modo descarga).

En ese caso:

1. Vuelve a flashear el U-Boot de Android (`u-boot-6dl.bin`) para recuperar.
2. Prueba la variante **sin SPL** (`u-boot-dtb.imx`) si usaste la combinada, o
   al revés.
3. Compara el DCD con el de `u-boot-6dl.bin` (misma DDR) y ajusta
   `board/freescale/mx6sabresd/imximage.cfg` o el DTS de memoria.
4. Alternativa segura: **ruta C** (arrancar desde SD) o **ruta B** (conservar el
   U-Boot propietario).

---

## 3. Fase 2 — Crear el rootfs Debian

```bash
sudo ./linux/20-crear-rootfs.sh
```

El script hace, dentro de `linux/out/root/`:

1. `debootstrap --arch=armhf --foreign bookworm` (Debian 12).
2. Copia `qemu-arm-static` y completa el segundo stage con `chroot`.
3. Instala `linux-image-armmp` (kernel 6.1 LTS con
   `imx6dl-sabresd.dtb`), `initramfs-tools`, `systemd`, `openssh-server`,
   `sudo`, `nano`, `htop`, `iproute2`, `iw`, `wpasupplicant`, `firmware-realtek`
   (Wi-Fi RTL8192CU), `ca-certificates`, `curl`, `dosfstools`, `e2fsprogs`,
   `systemd-timesyncd`.
4. Configura:
   - `root` con contraseña `root` (cámbiala en el primer arranque).
   - `fstab` con `LABEL=root /` y `LABEL=boot /boot`.
   - `hostname dsa2ls`, `ttymxc0` como consola de `systemd`.
5. Genera el initramfs **dentro del chroot** (necesario porque ext4/MMC son
   módulos en `armmp`).

Ajusta usuarios, contraseñas y paquetes en la cabecera del script.

> Debian 12 (`bookworm`) es la opción conservadora. Debian 13 (`trixie`)
> también funciona cambiando `SUITE` en el script. Para Ubuntu hay que ajustar
> además `MIRROR` y los componentes de APT (no usa `non-free-firmware` igual).

### 3.1 Entorno gráfico (opcional)

Por defecto el rootfs es **solo consola**. Si quieres escritorio, ejecuta el
script con la variable `GUI`:

```bash
# Escritorio ligero (recomendado para 1 GB de RAM)
GUI=lxde sudo -E ./linux/20-crear-rootfs.sh

# Alternativas
GUI=lxqt sudo -E ./linux/20-crear-rootfs.sh
GUI=xfce sudo -E ./linux/20-crear-rootfs.sh

# Con inicio de sesión automático (útil en cartelería)
GUI=lxde GUI_AUTOLOGIN=1 sudo -E ./linux/20-crear-rootfs.sh
```

Qué añade `GUI=...`:

| Elemento | Detalle |
|---|---|
| Servidor gráfico | `xserver-xorg` (+ `xserver-xorg-video-fbdev`) |
| Gestor de sesión | `lightdm` + `lightdm-gtk-greeter` |
| Escritorio | `lxde` (`lxde-core`), `lxqt` o `xfce4` |
| GPU / GL | `libgl1-mesa-dri` (incluye **etnaviv** para el Vivante GC880) |
| Audio | `alsa-utils` |
| Usuario | **`dsa2ls` / `dsa2ls`**, en `sudo`, `audio`, `video`, `render`, `input`, `netdev`, `plugdev` |

Notas:

- Se enciende en el **primer arranque** con `lightdm`; puedes entrar como
  `dsa2ls` o como `root`.
- El **usuario `dsa2ls`** se crea solo con GUI; sin GUI únicamente existe `root`.
- **Rendimiento:** el escritorio se renderiza por software o con `etnaviv`;
  LXDE/LXQT van bien, XFCE aceptable, GNOME/KDE no son viables.
- **Salida de vídeo:** usa **HDMI** (es la salida con más probabilidad de
  funcionar). VGA pasa por un puente LVDS→VGA y puede necesitar ajustes de
  device tree. Ver `docs/02` §4 y `docs/09` §9.
- **Prueba primero sin GUI** si el equipo no tiene consola serie: así
  distingues un fallo de arranque de un problema de pantalla.

---

## 4. Fase 3 — Preparar el arranque y las imágenes ext4

```bash
sudo ./linux/30-preparar-arranque.sh
sudo ./linux/40-crear-imagen.sh
```

`30-preparar-arranque.sh`:

1. Copia a `linux/out/boot/`:
   - `zImage` (el `vmlinuz` de Debian renombrado),
   - `imx6dl-sabresd.dtb`,
   - `initrd.img` (el initramfs generado),
   - `extlinux/extlinux.conf`.
2. Construye `linux/out/boot.ext4` de **256 MiB** con etiqueta `boot` y ese
   contenido.
3. Añade a `extlinux.conf` la línea `APPEND` con `root=LABEL=root` y
   `console=ttymxc0,115200`.

`40-crear-imagen.sh`:

1. Calcula el tamaño del rootfs y crea `linux/out/root.ext4` (~3 GiB, etiqueta
   `root`) con `mkfs.ext4 -b 4096 -d root/`.
2. Deja ambas imágenes listas para el flasheo.

`50-empaquetar-para-mfgtool.sh` monta una carpeta completa lista para Windows
en `<repo>/DSA2LS-linux-flash/` (configurable con `OUT_DIR`), combinando:

| Fichero | Origen |
|---|---|
| `MfgTool2.exe`, `MfgToolLib.dll`, `UICfg.ini` | paquete original |
| `cfg.ini` | generado (lista `Linux-DSA2LS`) |
| `u-boot-mx6dl-sabresd.bin`, `uImage`, `initramfs.cpio.gz.uboot` | paquete original |
| `u-boot-flash.imx` | `linux/out/` |
| `boot.ext4` | `linux/out/` |
| `root.ext4` | `linux/out/` |
| `ucl2.xml`, `mklinux.sh` | `install/mfgtool-linux/` |

No se copian `system.img`, `recovery.img` ni el resto del perfil Android: no se
usan. La carpeta resultante ocupa ~3,5 GB (casi todo `root.ext4`).

> **¿Por qué imágenes ext4 completas y no `tar`?** Porque el Linux en RAM del
> paquete puede escribir ficheros en crudo con `dd` sin necesidad de montar
> nada ni cargar módulos. Es exactamente lo que ya hace con `boot.img` y
> `system.img`, así que es la vía con menos piezas móviles. `mklinux.sh` solo
> crea la tabla de particiones; el contenido se escribe con `pipe dd`.

---

## 5. Fase 4 — Flashear con MfgTool

### 5.1 Preparar el perfil

**Forma recomendada** — deja que el script monte todo:

```bash
./linux/50-empaquetar-para-mfgtool.sh
# OUT_DIR=/ruta/DSA2LS-linux-flash ./linux/50-empaquetar-para-mfgtool.sh
```

Resultado:

```text
DSA2LS-linux-flash\
├─ MfgTool2.exe
├─ MfgToolLib.dll
├─ cfg.ini                          ← lista Linux-DSA2LS
├─ UICfg.ini
└─ Profiles\
   └─ MX6DL Linux Update\
      └─ OS Firmware\
         ├─ u-boot-mx6dl-sabresd.bin     ← del original (NO cambiar)
         ├─ uImage                       ← del original (NO cambiar)
         ├─ initramfs.cpio.gz.uboot      ← del original (NO cambiar)
         ├─ ucl2.xml                     ← el nuestro
         ├─ mklinux.sh                   ← el nuestro
         ├─ u-boot-flash.imx             ← payload
         ├─ boot.ext4                    ← payload
         └─ root.ext4                    ← payload
```

El script verifica que todas las referencias `file="..."` de `ucl2.xml`
existen y avisa si `root.ext4` puede no caber.

**Forma manual** (si prefieres hacerlo a mano):

1. Copia el paquete original a `DSA2LS-linux-flash`.
2. Copia `install/mfgtool-linux/ucl2.xml` sobre
   `Profiles/MX6DL Linux Update/OS Firmware/ucl2.xml`.
3. Copia `u-boot-flash.imx`, `boot.ext4`, `root.ext4` y `mklinux.sh` dentro de
   `OS Firmware/`.
4. Edita `cfg.ini` para que `name = Linux-DSA2LS` (así coincide con la
   `<LIST name="Linux-DSA2LS">` de `ucl2.xml`).
   `chip` debe seguir siendo `MX6DL Linux Update` y `board = SabreSD`.

### 5.2 Entrar en modo descarga y flashear

1. Equipo apagado y **sin AC**.
2. Conecta el **mini-USB** al PC.
3. Abre `MfgTool2.exe` (como administrador si Windows lo pide).
4. Conecta la alimentación AC **mientras puenteas el agujero del jumper** con
   las pinzas. No sueltes hasta que MfgTool muestre el dispositivo (`HID`,
   `15A2:0061`).
5. Pulsa **Start**.
6. Cuando salga **“Jumping to OS image”**, pulsa **Cancel**.
7. Observa el log. Debe aparecer:
   - `Loading U-boot`
   - `Loading Kernel` / `Loading Initramfs`
   - `Jump to Ramkernel successfully`
   - aparición de `066F:37FF` (Linux en RAM)
   - `Partitioning...`, `Sending and writing boot.ext4`,
     `Sending and writing root.ext4`, `resize2fs`, `Update Complete!`
8. Cuando la barra esté **verde**, pulsa **Stop**, desconecta AC y USB, y
   pulsa **Exit**.
9. Vuelve a conectar AC. Debe arrancar U-Boot y luego Debian.

### 5.3 Qué hace exactamente nuestro `ucl2.xml`

```xml
<!-- Fase BootStrap: idéntica al fabricante -->
boot   u-boot-mx6dl-sabresd.bin
load   uImage            @ 0x10800000
load   initramfs...uboot @ 0x10C00000
jump

<!-- Fase Updater: solo cambia el payload -->
echo 0 > /sys/block/mmcblk0boot0/force_ro
send   u-boot-flash.imx
dd     if=$FILE of=/dev/mmcblk0boot0 bs=512 seek=2 skip=2
echo 1 > /sys/block/mmcblk0boot0/force_ro
echo 8 > .../boot_config                # habilitar arranque desde boot0
send   mklinux.sh
sh     mklinux.sh /dev/mmcblk0          # sfdisk: p1=boot 256M, p2=root resto
pipe dd of=/dev/mmcblk0p1 bs=512         # boot.ext4 completo (streaming)
pipe dd of=/dev/mmcblk0p2 bs=512         # root.ext4 completo (streaming)
resize2fs /dev/mmcblk0p2                # crece hasta llenar p2
echo Update Complete!
```

`send` deja la ruta del fichero en `$FILE`; `pipe dd` lo envía en streaming
(imprescindible para `root.ext4`, que no cabe en la RAM de forma holgada).

### 5.4 Tamaños y RAM

`pipe dd` no carga el fichero entero en memoria, pero el initramfs y el kernel
sí ocupan RAM. Con 1 GB hay margen de sobra para un `root.ext4` de 3 GiB porque
se escribe en streaming. Si ves errores de memoria, reduce el tamaño de
`root.ext4` en `40-crear-imagen.sh`.

---

## 6. Fase 5 — Primer arranque

Al conectar AC:

1. La ROM carga el U-Boot de `boot0`.
2. U-Boot inicializa DDR, MMC, USB y vídeo.
3. `sysboot` lee `extlinux/extlinux.conf` de `p1` y carga `zImage`, DTB e initrd.
4. El kernel monta `LABEL=root` y arranca systemd.

Comprobaciones:

```sh
# Consola serie (recomendado) o HDMI
uname -a                    # Linux ... armv7l GNU/Linux
findmnt /                   # /dev/mmcblk0p2  ext4  ...  /  (o LABEL=root)
lsblk -f                    # p1=ext4 boot, p2=ext4 root
ip a                        # eth0 con enlace
dmesg | grep -i -e mmc -e hdmi -e fec
```

Si no ves nada por HDMI pero la consola serie funciona, es un problema de
drivers de vídeo, no de arranque: mira `docs/09`.

### Contraseña y red

```sh
passwd                              # cambia root
systemctl enable --now ssh          # SSH (opcional)
nmcli device wifi list              # Wi-Fi RTL8192CU
```

### Ajustar el rootfs al tamaño real

El `ucl2.xml` ya ejecuta `resize2fs` sobre `p2` al terminar el flasheo. Si por
lo que sea no se hizo:

```sh
sudo resize2fs /dev/mmcblk0p2
```

---

## 7. Fase 6 — Volver a Android (rollback)

1. Prepara el paquete original tal cual (sin nuestros cambios).
2. Ejecuta MfgTool con el jumper como siempre.
3. El perfil original reescribe `boot0` con `u-boot-6dl.bin`, reparticiona y
   reinstala `boot/recovery/system`.

No hace falta borrar nada a mano. Si quieres conservar una copia del Linux
antes de volver atrás:

```sh
# desde el propio DSA2LS, a un USB o por SSH
# (mejor arrancando desde la SD, para que la raíz de la eMMC no esté montada)
sudo dd if=/dev/mmcblk0 of=/mnt/usb/dsa2ls-emmc.img bs=1M status=progress
```

---

## 8. Alternativas y cuándo usarlas

| Situación | Ruta | Documento |
|---|---|---|
| Quieres Linux “de verdad”, arranque limpio | **A** (esta) | este documento |
| No quieres tocar el cargador y tienes consola serie | B | §9 |
| Probar Linux sin modificar la eMMC | C (SD) | `docs/08` |
| Flashear desde Linux/macOS | UUU | `docs/07` |
| Recuperar un equipo a medias | MfgTool original | `docs/09` |

---

## 9. Ruta B — conservar el U-Boot de Android

Si no quieres escribir en `boot0`, el U-Boot propietario puede arrancar un
`boot.img` Android con **tu** kernel y DTB.

### Limitaciones

- `p1` mide **8 MB** y es cruda: todo (kernel + DTB + initramfs) debe caber.
- El `bootargs` del U-Boot instalado incluye `init=/init` y
  `video=mxcfb0:dev=hdmi,...`; hay que sustituirlo por `console=ttymxc0`,
  `root=/dev/mmcblk0p4` (o `LABEL=root`) y `init=/sbin/init`.
- Para cambiar `bootargs` necesitas **consola serie** (o un `boot.img` cuyo
  `cmdline` ya sea el correcto, que es lo que haremos).
- El kernel debe tener **ext4 y MMC integrados** (sin initramfs grande) o un
  initramfs que quepa en los 8 MB.
- El rootfs de la ruta A monta `LABEL=boot` en `/boot`, pero en la ruta B `p1`
  es un `boot.img` crudo (no ext4): elimina o comenta esa línea de
  `/etc/fstab` antes de generar `root.ext4`, o el arranque puede caer en
  emergencia al no poder montar `/boot`.

### Construir el `boot.img`

```bash
./linux/mk-bootimg.sh \
  --kernel linux/out/boot/zImage \
  --dtb    linux/out/boot/imx6dl-sabresd.dtb \
  --ramdisk linux/out/boot/initrd.img \
  --cmdline "console=ttymxc0,115200 root=/dev/mmcblk0p4 rootwait rw" \
  --out linux/out/boot-linux.img
```

Luego se escribe en `p1` con MfgTool (`dd if=$FILE of=/dev/mmcblk0p1`) y la
raíz Debian se prepara en `p4` (`/dev/mmcblk0p4`, ≈2,5 GiB), no en `p2`:
genera la imagen con `ROOT_SIZE_MB=2400 ./linux/40-crear-imagen.sh` y
escríbela en `p4`. El U-Boot propietario la arrancará con `booti mmc2`/`booti
mmc3`.

> En la práctica, la ruta B es más frágil que la A. Úsala solo si no puedes
> (o no quieres) reemplazar el cargador.

---

## 10. Lista de verificación final

- [ ] `linux/out/u-boot-flash.imx` existe, tiene 1 KiB de relleno al principio
      y `d1 00 20 40` en `0x400`.
- [ ] `boot.ext4` tiene etiqueta `boot` y contiene `extlinux/extlinux.conf`.
- [ ] `extlinux.conf` apunta a ficheros existentes (`zImage`,
      `imx6dl-sabresd.dtb`, `initrd.img`).
- [ ] `root.ext4` tiene etiqueta `root` y un `/sbin/init`.
- [ ] `ucl2.xml` solo referencia ficheros que existen en `OS Firmware/`.
- [ ] `cfg.ini` selecciona el perfil/lista correctos.
- [ ] Tienes el paquete original intacto para el rollback.
- [ ] (Opcional) consola serie conectada para ver el primer arranque.

Con todo marcado, el flasheo es el mismo gesto que una actualización oficial de
Shuttle: jumper + Start + esperar verde.
