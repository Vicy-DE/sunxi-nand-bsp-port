#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Populate the NAND bootloader partition (FAT16) at sector 8192 (offset 4194304),
# size 131072 sectors (64MiB), via a loop device on the whole-disk /dev/nand.
set -e
BP=/root/bootpart
BOFF=$((8192*512))      # 4194304
BLEN=$((131072*512))    # 67108864  (64 MiB)

echo "=== write uEnv.txt (root=/dev/loop0 set up by initramfs nandloop) ==="
cat > "$BP/uEnv.txt" <<'EOF'
bootargs=console=ttyS0,115200 console=tty0 root=/dev/loop0 rootfstype=ext4 rootwait panic=10 loglevel=7
machid=0x10bb
fdt_high=0xffffffff
initrd_high=0xffffffff
uenvcmd=sunxi_flash read 0x46000000 uImage; sunxi_flash read 0x49000000 merged.dtb; sunxi_flash read 0x4b000000 uInitrd; bootm 0x46000000 0x4b000000 0x49000000
EOF
cat "$BP/uEnv.txt"

echo "=== losetup bootloader region + mkfs.vfat FAT16 ==="
LB=$(losetup -f --show -o $BOFF --sizelimit $BLEN /dev/nand)
echo "loop: $LB"
mkfs.vfat -F 16 -n CTBOOT "$LB" >/dev/null
mkdir -p /mnt/ctboot
mount "$LB" /mnt/ctboot

echo "=== copy boot chain + kernel artifacts ==="
cp "$BP"/boot.axf "$BP"/boot.ini "$BP"/script.bin "$BP"/uEnv.txt "$BP"/uImage "$BP"/merged.dtb "$BP"/uInitrd /mnt/ctboot/
mkdir -p /mnt/ctboot/linux
cp "$BP"/linux/u-boot.bin "$BP"/linux/linux.ini /mnt/ctboot/linux/
sync

echo "=== contents ==="
ls -la /mnt/ctboot/ /mnt/ctboot/linux/
df -h /mnt/ctboot | tail -1

umount /mnt/ctboot
losetup -d "$LB"
echo "=== BOOTLOADER PARTITION DONE ==="
