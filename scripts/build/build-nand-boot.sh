#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Build NAND-boot kernel artifacts (uImage, merged.dtb, uInitrd) for the CURRENT kernel.
set -e
K=$(uname -r)
echo "=== kernel: $K ==="
command -v mkimage   >/dev/null || { echo "installing u-boot-tools..."; DEBIAN_FRONTEND=noninteractive apt-get install -y u-boot-tools >/dev/null 2>&1; }
command -v fdtoverlay>/dev/null || { echo "installing dtc...";          DEBIAN_FRONTEND=noninteractive apt-get install -y device-tree-compiler >/dev/null 2>&1; }
cd /root/bootpart

echo "=== 1. uImage from zImage (load/entry 0x40008000) ==="
mkimage -A arm -O linux -T kernel -C none -a 0x40008000 -e 0x40008000 -n "Linux-$K" -d /boot/vmlinuz-$K uImage | tail -6

echo "=== 2. merged.dtb = base cubietruck dtb + nand overlay ==="
BASE=$(ls /boot/dtb/allwinner/sun7i-a20-cubietruck.dtb /boot/dtb/sun7i-a20-cubietruck.dtb 2>/dev/null | head -1)
echo "base dtb: $BASE"
OVL=/boot/overlay-user/sun7i-a20-cubietruck-nand-bsp.dtbo
fdtoverlay -i "$BASE" -o merged.dtb "$OVL" && echo "merged ok ($(stat -c%s merged.dtb) bytes)"
echo "--- verify nand node compatible/status in merged.dtb ---"
NODE=$(fdtget -l merged.dtb /soc 2>/dev/null | grep -iE "nand|nfc" | head -1)
echo "node under /soc: $NODE"
fdtget merged.dtb /soc/$NODE compatible status 2>/dev/null || echo "  (path probe failed - will recheck)"

echo "=== 3. uInitrd (current, contains sunxi_nand) ==="
cp /boot/uInitrd uInitrd && echo "uInitrd: $(stat -c%s uInitrd) bytes"

echo "=== bootpart contents ==="
ls -la /root/bootpart/ /root/bootpart/linux/
