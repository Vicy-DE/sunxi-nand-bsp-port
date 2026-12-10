#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Rewrite uEnv.txt in the NAND bootloader FAT partition with the CORRECT load
# command for BSP u-boot 2011.09: "fatload nand 0 <addr> <file>" (confirmed from
# the u-boot default env: loadkernel=fatload nand 0 $kerneladdr $kernel).
set -e
BOFF=$((8192*512)); BLEN=$((131072*512))
LB=$(losetup -f --show -o $BOFF --sizelimit $BLEN /dev/nand)
mkdir -p /mnt/ctboot; mount "$LB" /mnt/ctboot
cat > /mnt/ctboot/uEnv.txt <<'EOF'
bootargs=console=ttyS0,115200 console=tty0 root=/dev/loop0 rootfstype=ext4 rootwait panic=10 loglevel=7
machid=0x10bb
fdt_high=0xffffffff
initrd_high=0xffffffff
uenvcmd=fatload nand 0 0x46000000 uImage; fatload nand 0 0x49000000 merged.dtb; fatload nand 0 0x4b000000 uInitrd; bootm 0x46000000 0x4b000000 0x49000000
EOF
sync
echo "=== uEnv.txt now: ==="; cat /mnt/ctboot/uEnv.txt
echo "=== boot partition files ==="; ls -la /mnt/ctboot/
umount /mnt/ctboot; losetup -d "$LB"
echo "=== uEnv fixed ==="
