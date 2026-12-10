#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Rebuild the appended-DTB uImage with a fixed DTB (timer clock-frequency + /memory),
# set a uEnv whose vars feed the proven u-boot's setargs fallback, rebuild FAT, scp.
. "$(dirname "$0")/../env.sh"
: "${PI_IP:?set PI_IP (see secrets.example.sh)}"
: "${PI_PASS:?set PI_PASS (see secrets.example.sh)}"
export SSHPASS="$PI_PASS"   # read by sshpass -e (keeps the password off the command line)
set -e
K=$WORKDIR/kernel/linux-6.12
BP=$WORKDIR/bsp-src/CT_NandBoot/boot_partition
ZIMG=$K/arch/arm/boot/zImage
DTB0=$(find $K/arch/arm/boot/dts -name sun7i-a20-cubietruck.dtb | head -1)

cp "$DTB0" /tmp/ct-fixed.dtb
fdtput -t i /tmp/ct-fixed.dtb /timer clock-frequency 24000000
fdtput -c /tmp/ct-fixed.dtb /memory@40000000
fdtput -t s /tmp/ct-fixed.dtb /memory@40000000 device_type memory
fdtput -t x /tmp/ct-fixed.dtb /memory@40000000 reg 0x40000000 0x80000000
echo "fixed dtb = $(stat -c%s /tmp/ct-fixed.dtb) bytes"
echo "verify timer.clock-frequency=$(fdtget /tmp/ct-fixed.dtb /timer clock-frequency) memory.reg=$(fdtget /tmp/ct-fixed.dtb /memory@40000000 reg)"

cat "$ZIMG" /tmp/ct-fixed.dtb > /tmp/zImage-dtb
mkimage -A arm -O linux -T kernel -C none -a 0x40008000 -e 0x40008000 \
        -n "Linux 6.12 ct fixed-dtb" -d /tmp/zImage-dtb "$BP/uImage" >/dev/null
echo "uImage = $(stat -c%s $BP/uImage) bytes"

# uEnv vars consumed by the proven u-boot's setargs fallback
cat > "$BP/uEnv.txt" <<EOF
console=ttyS0,115200
loglevel=8
root=/dev/nand2
extraargs=earlycon=uart8250,mmio32,0x01c28000 ignore_loglevel keep_bootcon panic=10
EOF

IMG=$WORKDIR/bootpart.fat
dd if=/dev/zero of=$IMG bs=1M count=64 status=none
mkfs.vfat -F 16 -n CTBOOT $IMG >/dev/null
mmd -i $IMG ::/linux 2>/dev/null
for f in boot.axf boot.ini uEnv.txt script.bin uImage; do mcopy -i $IMG "$BP/$f" ::/ ; done
for f in linux.ini u-boot.bin; do mcopy -i $IMG "$BP/linux/$f" ::/linux/ ; done
echo "== FAT =="; mdir -i $IMG ::/ | tail -8
OPT="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"
sshpass -e scp $OPT $IMG pi@${PI_IP}:/home/pi/bootloader 2>&1 | tail -1
echo STAGED
