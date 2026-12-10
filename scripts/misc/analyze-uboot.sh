#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
STOCK=$WORKDIR/bsp-src/CT_NandBoot/boot_partition/linux/u-boot.bin.ORIG-CTNB
MINE=$WORKDIR/bsp-src/bootloader/u-boot-2011.09/u-boot.bin
echo "=== sizes ==="
ls -la "$STOCK" "$MINE" 2>/dev/null | awk '{print $5, $NF}'
echo
echo "=== STOCK version ==="; strings "$STOCK" | grep -E "U-Boot 2011|Allwinner Tech" | head -2
echo "=== MINE  version ==="; strings "$MINE"  | grep -E "U-Boot 2011|Allwinner Tech" | head -2
echo
echo "=== feature/marker presence (count of occurrences) ==="
for tag in "PMU: dcdc2" "dram_para_set" "no battery" "AXP20x found" "Board: SUN7I" "fastboot partitions" "DRV_DISP_Init" "Flattened Device Tree" "fail to find part named" "Hit any key" "sunxi_flash" "loadbootenv" "DISP" "hdmi" "lcd_panel" "yaffs" "jffs2" "ubifs" ; do
  s=$(strings "$STOCK" | grep -cF "$tag")
  m=$(strings "$MINE"  | grep -cF "$tag")
  printf "  %-26s stock=%-3s mine=%-3s\n" "$tag" "$s" "$m"
done
echo
echo "=== STOCK env/bootcmd ==="; strings "$STOCK" | grep -E "bootcmd=|loadbootenv=|loadkernel=|bootdelay=|setargs" | head
echo "=== MINE  env/bootcmd ==="; strings "$MINE"  | grep -E "bootcmd=|loadbootenv=|loadkernel=|bootdelay=|setargs" | head
echo
echo "=== STOCK DRAM hints ==="; strings "$STOCK" | grep -iE "[0-9] ?GiB|DRAM:|dram clock|dram_para" | head
echo "=== git: is stock commit f6a34d9 in my source history? ==="
cd $WORKDIR/bsp-src/bootloader/u-boot-2011.09 2>/dev/null && { git cat-file -t f6a34d9 2>&1 | head -1; git log --oneline --all 2>/dev/null | grep -i f6a34d9 | head; git log --oneline 2>/dev/null | head -3; }
