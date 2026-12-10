#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Rebuild for the 0x12-driver attempt: build the version-matched (0x12) v0x13->v0x12 driver,
# refresh the initramfs with it, enable the nand-controller node as the bsp compatible in the
# DTB, reassemble boot FAT + rootfs image, scp to Pi. Run as root.
. "$(dirname "$0")/../env.sh"
: "${PI_IP:?set PI_IP (see secrets.example.sh)}"
: "${PI_PASS:?set PI_PASS (see secrets.example.sh)}"
export SSHPASS="$PI_PASS"   # read by sshpass -e (keeps the password off the command line)
set -e
DRVDIR=$WORKDIR/nand-port/sunxi-nand-v12
ROOT=$WORKDIR/nandroot
KDIR=$WORKDIR/kernel/linux-6.12
BP=$WORKDIR/bsp-src/CT_NandBoot/boot_partition
KREL=6.12.0

echo "== [1] build 0x12 driver =="
make -C $KDIR M=$DRVDIR ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- clean >/dev/null 2>&1
make -C $KDIR M=$DRVDIR ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- modules >/dev/null 2>&1
strings $DRVDIR/sunxi_nand.ko | grep -iE "0x20130627|0x20140509" | head -1 || true
ls -la $DRVDIR/sunxi_nand.ko

echo "== [2] refresh initramfs with new driver =="
cp $DRVDIR/sunxi_nand.ko $ROOT/lib/modules/$KREL/kernel/drivers/block/
mount -t proc none $ROOT/proc; mount -t sysfs none $ROOT/sys; mount -o bind /dev $ROOT/dev
chroot $ROOT /bin/bash -c "depmod $KREL 2>/dev/null; update-initramfs -u -k $KREL 2>&1 | tail -3"
umount $ROOT/proc $ROOT/sys $ROOT/dev 2>/dev/null || true
mkimage -A arm -O linux -T ramdisk -C gzip -a 0 -e 0 -n nandloop-initrd -d $ROOT/boot/initrd.img-$KREL $BP/uInitrd >/dev/null
echo "uInitrd=$(stat -c%s $BP/uInitrd)"

echo "== [3] DTB: timer + memory + enable nfc as bsp =="
DTB0=$(find $KDIR/arch/arm/boot/dts -name sun7i-a20-cubietruck.dtb | head -1)
cp $DTB0 /tmp/ct-fixed.dtb
fdtput -t i /tmp/ct-fixed.dtb /timer clock-frequency 24000000
fdtput -c /tmp/ct-fixed.dtb /memory@40000000
fdtput -t s /tmp/ct-fixed.dtb /memory@40000000 device_type memory
fdtput -t x /tmp/ct-fixed.dtb /memory@40000000 reg 0x40000000 0x80000000
fdtput -t s /tmp/ct-fixed.dtb /soc/nand-controller@1c03000 compatible "allwinner,sun7i-a20-nand-bsp"
fdtput -t s /tmp/ct-fixed.dtb /soc/nand-controller@1c03000 status "okay"
echo "nfc: $(fdtget /tmp/ct-fixed.dtb /soc/nand-controller@1c03000 compatible) / $(fdtget /tmp/ct-fixed.dtb /soc/nand-controller@1c03000 status)"
cat $KDIR/arch/arm/boot/zImage /tmp/ct-fixed.dtb > /tmp/zImage-dtb
mkimage -A arm -O linux -T kernel -C none -a 0x40008000 -e 0x40008000 -n "Linux 6.12 ct nand" -d /tmp/zImage-dtb $BP/uImage >/dev/null
echo "uImage=$(stat -c%s $BP/uImage)"

echo "== [4] uEnv =="
cat > $BP/uEnv.txt <<EOF
console=ttyS0,115200
loglevel=8
root=/dev/loop0
extraargs=earlycon=uart8250,mmio32,0x01c28000 rootwait
EOF

echo "== [5] boot.scr + boot FAT =="
printf 'setenv fdt_high 0xffffffff\nsetenv initrd_high 0xffffffff\nfatload nand 0 0x46000000 uImage\nfatload nand 0 0x4b000000 uInitrd\nsetenv bootargs console=ttyS0,115200 root=/dev/loop0 rootwait panic=10\nbootm 0x46000000 0x4b000000\n' > /tmp/boot.cmd
mkimage -A arm -O linux -T script -C none -n boot -d /tmp/boot.cmd $BP/boot.scr >/dev/null
IMG=$WORKDIR/bootloader
dd if=/dev/zero of=$IMG bs=1M count=64 status=none
mkfs.vfat -F 16 -n CTBOOT $IMG >/dev/null
mmd -i $IMG ::/linux 2>/dev/null
for f in boot.axf boot.ini uEnv.txt script.bin uImage uInitrd boot.scr; do mcopy -i $IMG $BP/$f ::/ ; done
for f in linux.ini u-boot.bin; do mcopy -i $IMG $BP/linux/$f ::/linux/ ; done

echo "== [6] rootfs ext4 image =="
RIMG=$WORKDIR/rootfs
SZ=$(( $(du -sm $ROOT | cut -f1) + 150 ))
rm -f $RIMG; dd if=/dev/zero of=$RIMG bs=1M count=$SZ status=none
mkfs.ext4 -F -L NANDROOT -m1 -O ^has_journal $RIMG >/dev/null 2>&1
mkdir -p /mnt/ri; mount -o loop $RIMG /mnt/ri; rsync -aHAXx --numeric-ids $ROOT/ /mnt/ri/; sync; umount /mnt/ri
echo "rootfs=$(stat -c%s $RIMG)"

echo "== [7] scp to Pi =="
OPT="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8 -T"
sshpass -e scp $OPT $IMG  pi@${PI_IP}:/home/pi/bootloader 2>&1 | tail -1
sshpass -e scp $OPT $RIMG pi@${PI_IP}:/home/pi/rootfs 2>&1 | tail -1
echo DONE
