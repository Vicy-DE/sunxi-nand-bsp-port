#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Build an appended-DTB uImage from the freshly-built 6.12 zImage, set a bootm-without-FDT
# uEnv, and rebuild the boot FAT with the PROVEN CT_NandBoot u-boot. Prestep: kernel-only
# boot (no initrd/rootfs yet) to confirm the appended-DTB kernel boots via the proven u-boot.
. "$(dirname "$0")/../env.sh"
: "${PI_IP:?set PI_IP (see secrets.example.sh)}"
: "${PI_PASS:?set PI_PASS (see secrets.example.sh)}"
export SSHPASS="$PI_PASS"   # read by sshpass -e (keeps the password off the command line)
set -e
K=$WORKDIR/kernel/linux-6.12
BP=$WORKDIR/bsp-src/CT_NandBoot/boot_partition
ZIMG=$K/arch/arm/boot/zImage
DTB=$(find $K/arch/arm/boot/dts -name sun7i-a20-cubietruck.dtb 2>/dev/null | head -1)
[ -f "$ZIMG" ] || { echo "NO zImage"; exit 1; }
[ -f "$DTB" ]  || { echo "NO cubietruck dtb"; exit 1; }
echo "zImage=$(stat -c%s $ZIMG)  dtb=$DTB ($(stat -c%s $DTB))"

# appended DTB: zImage immediately followed by the DTB
cat "$ZIMG" "$DTB" > /tmp/zImage-dtb
mkimage -A arm -O linux -T kernel -C none -a 0x40008000 -e 0x40008000 \
        -n "Linux 6.12 ct appended-dtb" -d /tmp/zImage-dtb "$BP/uImage" >/dev/null
echo "uImage(appended)=$(stat -c%s $BP/uImage)"

# uEnv: proven u-boot imports this and runs uenvcmd; bootm with NO fdt arg
cat > "$BP/uEnv.txt" <<EOF
console=ttyS0,115200
bootdelay=1
uenvcmd=fatload nand 0 0x46000000 uImage; setenv bootargs console=ttyS0,115200 earlyprintk ignore_loglevel panic=15; echo BOOTING-APPENDED-DTB; bootm 0x46000000
EOF

# proven u-boot is 302KB; restore img_size 0x80000
sed -i 's/img_size *= *0x100000/img_size = 0x80000/' "$BP/linux/linux.ini"

# build 64MB FAT (kernel-only: no uInitrd for the prestep)
IMG=$WORKDIR/bootpart.fat
dd if=/dev/zero of=$IMG bs=1M count=64 status=none
mkfs.vfat -F 16 -n CTBOOT $IMG >/dev/null
mmd -i $IMG ::/linux 2>/dev/null
for f in boot.axf boot.ini uEnv.txt script.bin uImage; do mcopy -i $IMG "$BP/$f" ::/ ; done
for f in linux.ini u-boot.bin; do mcopy -i $IMG "$BP/linux/$f" ::/linux/ ; done
echo "== FAT =="; mdir -i $IMG ::/ | tail -10

OPT="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"
sshpass -e scp $OPT $IMG pi@${PI_IP}:/home/pi/bootloader 2>&1 | tail -1
echo "STAGED on Pi"
