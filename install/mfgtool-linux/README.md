# `install/mfgtool-linux` — perfil MfgTool para Debian

Esta carpeta contiene las **dos piezas** que convierten el flasheo oficial de
Shuttle en una instalación de Linux:

| Fichero | Función |
|---|---|
| `ucl2.xml` | Receta de flasheo (UTP) que ejecuta MfgTool |
| `mklinux.sh` | Crea la tabla de particiones (`p1` boot, `p2` root) |

Los binarios **no** se guardan aquí (son grandes y algunos propietarios). El
script `linux/50-empaquetar-para-mfgtool.sh` monta una carpeta completa lista
para Windows combinando:

- del paquete original: `MfgTool2.exe`, `MfgToolLib.dll`, `UICfg.ini`,
  `u-boot-mx6dl-sabresd.bin`, `uImage`, `initramfs.cpio.gz.uboot`;
- generados: `u-boot-flash.imx`, `boot.ext4`, `root.ext4`;
- de esta carpeta: `ucl2.xml`, `mklinux.sh`.

```bash
./linux/50-empaquetar-para-mfgtool.sh
# -> <repo>/DSA2LS-linux-flash/
```

## Contenido del flujo

### Fase `BootStrap` (HID `15A2:0061`)

Idéntica al fabricante: la ROM del i.MX6 recibe un U-Boot temporal, se cargan
`uImage` (Linux 3.0.35) e `initramfs.cpio.gz.uboot` en RAM y se salta al kernel.

> Estos tres ficheros **no se modifican**. Son el entorno probado de Shuttle y
> lo único que sabe hablar UTP con MfgTool.

### Fase `Updater` (Mass Storage `066F:37FF`)

El Linux en RAM ejecuta:

1. `echo 0 > .../force_ro` y escribe `u-boot-flash.imx` en `boot0` con
   `dd ... bs=512 seek=2 skip=2` (IVT en el byte 1024).
2. Habilita el arranque desde `boot0` (`boot_config = 8`).
3. `mklinux.sh`: `sfdisk` con `p1` = 256 MiB desde el MiB 8, `p2` = resto.
4. `pipe dd` de `boot.ext4` a `/dev/mmcblk0p1` (streaming).
5. `pipe dd` de `root.ext4` a `/dev/mmcblk0p2` (streaming, sin cargar en RAM).
6. `resize2fs /dev/mmcblk0p2` para aprovechar toda la partición.
7. `sync` + `Update Complete!`.

## Por qué no se montan las particiones

El initramfs de Shuttle tiene `mount`, `mkfs.ext4`, `tar`… pero cargar el
módulo `ext4` del kernel 3.0.35 no es necesario si escribimos **imágenes ext4
completas** con `dd`. Es exactamente lo que ya hace el perfil original con
`boot.img` y `system.img`, así que eliminamos una fuente de fallos (módulos,
`tar`, permisos, enlaces simbólicos).

## Comprobaciones antes de flashear

En `OS Firmware/` deben estar:

```
u-boot-mx6dl-sabresd.bin   (original)
uImage                     (original)
initramfs.cpio.gz.uboot    (original)
u-boot-flash.imx           (mainline, IVT en 0x400)
boot.ext4                  (etiqueta ext4 "boot")
root.ext4                  (etiqueta ext4 "root")
mklinux.sh
ucl2.xml
```

Y `cfg.ini` debe tener:

```ini
[profiles]
chip = MX6DL Linux Update

[platform]
board = SabreSD

[LIST]
name = Linux-DSA2LS
```

`50-empaquetar-para-mfgtool.sh` genera ese `cfg.ini` automáticamente y verifica
que todas las referencias `file="..."` de `ucl2.xml` existen.

## Flasheo

1. Windows, `MfgTool2.exe` como administrador.
2. DSA2LS apagado, mini-USB conectado.
3. Conectar AC **puenteando el jumper** de recuperación.
4. **Start** → **Cancel** en “Jumping to OS image”.
5. Esperar barra **verde** y `Update Complete!`.
6. **Stop**, desconectar AC y USB, encender.

## Volver atrás

Usa el paquete original sin modificar con MfgTool. No hay que borrar nada:
el perfil de Android reescribe `boot0`, reparticiona y reinstala todo.

## Limitaciones conocidas

- `root.ext4` se envía en *streaming*; no hay límite de RAM, pero sí de tiempo
  (USB 2.0, varios minutos para 3 GiB).
- Si `p1`/`p2` no aparecen tras `sfdisk`, el flasheo se detiene; vuelve a
  entrar en modo descarga y repite.
- El `boot_config` sysfs puede cambiar de ruta en otros kernels; se ejecuta con
  `onError="ignore"` porque la eMMC ya viene con `boot0` habilitado.
- El perfil **no** conserva Android: lo reemplaza por completo. Haz copia si te
  importa el sistema original.
