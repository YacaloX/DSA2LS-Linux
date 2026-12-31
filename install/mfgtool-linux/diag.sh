#!/bin/sh
# diag.sh — recopila el estado de la eMMC desde el Linux en RAM de MfgTool.
# No escribe en la eMMC. Deja el informe en /tmp/diag.txt y una copia de
# boot0 en /tmp/boot0.bin para que el host los recupere con savedfile.

OUT=/tmp/diag.txt
exec > "$OUT" 2>&1

echo "=== date ==="
date 2>&1
echo "=== uname ==="
uname -a 2>&1
echo "=== cmdline ==="
cat /proc/cmdline 2>&1
echo "=== cpuinfo ==="
cat /proc/cpuinfo 2>&1
echo "=== cpu possible/present/online ==="
for f in /sys/devices/system/cpu/possible \
         /sys/devices/system/cpu/present \
         /sys/devices/system/cpu/online; do
  echo "-- $f"
  cat "$f" 2>&1
done
echo "=== dmesg cpu/soc ==="
dmesg 2>&1 | grep -iE 'cpu|soc|mx6|imx6|scu' | head -40
echo "=== filesystems ==="
cat /proc/filesystems 2>&1
echo "=== partitions ==="
cat /proc/partitions 2>&1
echo "=== /dev/mmc* ==="
ls -l /dev/mmc* 2>&1

echo "=== block sysfs ==="
for f in /sys/block/mmcblk0/size \
         /sys/block/mmcblk0boot0/size \
         /sys/block/mmcblk0boot0/force_ro \
         /sys/block/mmcblk0boot0/ro \
         /sys/block/mmcblk0boot0/alignment_offset; do
  echo "-- $f"
  cat "$f" 2>&1
done

echo "=== eMMC device sysfs ==="
DEV=/sys/block/mmcblk0/device
for f in name manfid oemid serial date fwrev hwrev cid csd scr; do
  echo "-- $DEV/$f"
  cat "$DEV/$f" 2>&1
done

echo "=== eMMC boot_info / boot_config ==="
MMC=/sys/devices/platform/sdhci-esdhc-imx.3/mmc_host/mmc0/mmc0:0001
for f in "$MMC/boot_info" "$MMC/boot_config" "$MMC/name" "$MMC/serial" \
         "$MMC/date" "$MMC/fwrev" "$MMC/hwrev"; do
  echo "-- $f"
  cat "$f" 2>&1
done

echo "=== blkid ==="
blkid 2>&1
echo "=== sfdisk -d ==="
sfdisk -d /dev/mmcblk0 2>&1
echo "=== fdisk -l ==="
fdisk -l /dev/mmcblk0 2>&1
echo "=== dmesg mmc/sdhci ==="
dmesg 2>&1 | grep -iE 'mmc|sdhci|esdhc|emmc' | tail -120
echo "=== dmesg tail ==="
dmesg 2>&1 | tail -40

echo "=== boot0 IVT @0x400 ==="
dd if=/dev/mmcblk0boot0 bs=1 skip=1024 count=64 2>/dev/null | hexdump -C
echo "=== boot0 FIT @0x11400 ==="
dd if=/dev/mmcblk0boot0 bs=1 skip=70656 count=64 2>/dev/null | hexdump -C
echo "=== boot0 md5 ==="
md5sum /dev/mmcblk0boot0 2>&1
echo "=== boot0 from sector 2 md5 ==="
dd if=/dev/mmcblk0boot0 bs=512 skip=2 2>/dev/null | md5sum
echo "=== boot0 last 4 sectors ==="
dd if=/dev/mmcblk0boot0 bs=512 skip=1020 count=4 2>/dev/null | hexdump -C
echo "=== env offset 0xC0000 (sectors 1536..1551) ==="
dd if=/dev/mmcblk0 bs=512 skip=1536 count=16 2>/dev/null | hexdump -C

echo "=== p1 mount ==="
mkdir -p /mnt/p1
if mount -t ext4 -o ro /dev/mmcblk0p1 /mnt/p1 2>&1; then
  echo "-- ls p1"
  ls -lR /mnt/p1 2>&1
  echo "-- extlinux.conf"
  cat /mnt/p1/extlinux/extlinux.conf 2>&1
  echo "-- md5 p1 files"
  md5sum /mnt/p1/zImage /mnt/p1/initrd.img \
         /mnt/p1/imx6dl-sabresd.dtb /mnt/p1/extlinux/extlinux.conf 2>&1
  umount /mnt/p1 2>&1
else
  echo "ERROR: no se pudo montar p1"
fi

echo "=== p2 mount ==="
mkdir -p /mnt/p2
if mount -t ext4 -o ro /dev/mmcblk0p2 /mnt/p2 2>&1; then
  echo "-- ls p2"
  ls -l /mnt/p2 2>&1
  echo "-- fstab"
  cat /mnt/p2/etc/fstab 2>&1
  echo "-- init"
  ls -l /mnt/p2/sbin/init /mnt/p2/lib/systemd/systemd 2>&1
  umount /mnt/p2 2>&1
else
  echo "ERROR: no se pudo montar p2"
fi

echo "=== copy boot0 (solo cabecera de 64 KiB) ==="
# MfgTool no soporta bien savedfile de 2 MiB (llega 0 B): copiamos solo la
# cabecera, que incluye IVT y el inicio del FIT. El md5 completo ya esta arriba.
dd if=/dev/mmcblk0boot0 of=/tmp/boot0.bin bs=512 count=128 2>&1
ls -l /tmp/boot0.bin 2>&1
md5sum /tmp/boot0.bin 2>&1

echo "=== done ==="
sync
