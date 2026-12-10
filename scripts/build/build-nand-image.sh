#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Assemble the NAND flash artifacts: appended-DTB uImage (loop kernel), nandloop uInitrd,
# boot FAT (nand1), and the Debian rootfs ext4 image (nand2). scp both to the Pi.
# Run as root.
. "$(dirname "$0")/../env.sh"
: "${PI_IP:?set PI_IP (see secrets.example.sh)}"
: "${PI_PASS:?set PI_PASS (see secrets.example.sh)}"
export SSHPASS="$PI_PASS"   # read by sshpass -e (keeps the password off the command line)
set -e
ROOT=$WORKDIR/nandroot
KDIR=$WORKDIR/kernel/linux-6.12
BP=$WORKDIR/bsp-src/CT_NandBoot/boot_partition

echo "=== [1] uImage from loop-enabled zImage + fixed DTB ==="
DTB0=$(find $KDIR/arch/arm/boot/dts -name sun7i-a20-cubietruck.dtb | head -1)
cp $DTB0 /tmp/ct-fixed.dtb
fdtput -t i /tmp/ct-fixed.dtb /timer clock-frequency 24000000
fdtput -c /tmp/ct-fixed.dtb /memory@40000000
fdtput -t s /tmp/ct-fixed.dtb /memory@40000000 device_type memory
fdtput -t x /tmp/ct-fixed.dtb /memory@40000000 reg 0x40000000 0x80000000
cat $KDIR/arch/arm/boot/zImage /tmp/ct-fixed.dtb > /tmp/zImage-dtb
mkimage -A arm -O linux -T kernel -C none -a 0x40008000 -e 0x40008000 -n "Linux 6.12 ct" -d /tmp/zImage-dtb $BP/uImage >/dev/null
echo "uImage=$(stat -c%s $BP/uImage)  uInitrd=$(stat -c%s $BP/uInitrd)"

echo "=== [2] uEnv (root=/dev/loop0 via nandloop) ==="
cat > $BP/uEnv.txt <<EOF
console=ttyS0,115200
loglevel=8
root=/dev/loop0
extraargs=earlycon=uart8250,mmio32,0x01c28000 rootwait
EOF

echo "=== [3] boot FAT (64MB) ==="
IMG=$WORKDIR/bootloader
dd if=/dev/zero of=$IMG bs=1M count=64 status=none
mkfs.vfat -F 16 -n CTBOOT $IMG >/dev/null
mmd -i $IMG ::/linux 2>/dev/null
for f in boot.axf boot.ini uEnv.txt script.bin uImage uInitrd; do mcopy -i $IMG $BP/$f ::/ ; done
for f in linux.ini u-boot.bin; do mcopy -i $IMG $BP/linux/$f ::/linux/ ; done
echo "boot FAT:"; mdir -i $IMG ::/ | tail -9

echo "=== [4] rootfs ext4 image ==="
RIMG=$WORKDIR/rootfs
SZ=$(( $(du -sm $ROOT | cut -f1) + 150 ))
echo "size=${SZ}MB"
rm -f $RIMG
dd if=/dev/zero of=$RIMG bs=1M count=$SZ status=none
mkfs.ext4 -F -L NANDROOT -m1 -O ^has_journal $RIMG >/dev/null 2>&1
mkdir -p /mnt/ri; mount -o loop $RIMG /mnt/ri
rsync -aHAXx --numeric-ids $ROOT/ /mnt/ri/
sync; umount /mnt/ri
echo "rootfs image=$(stat -c%s $RIMG) bytes"

echo "=== [5] scp to Pi ==="
OPT="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"
sshpass -e scp $OPT $IMG  pi@${PI_IP}:/home/pi/bootloader 2>&1 | tail -1
sshpass -e scp $OPT $RIMG pi@${PI_IP}:/home/pi/rootfs 2>&1 | tail -1
sshpass -e ssh $OPT pi@${PI_IP} "ls -la /home/pi/bootloader /home/pi/rootfs" 2>&1 | grep -v "Permanently added"
echo DONE
