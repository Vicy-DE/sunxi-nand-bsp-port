#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Pull ONLY the NAND driver source trees (sparse/partial clone — no full kernels)
mkdir -p ~/bsp-src && cd ~/bsp-src || exit 1

echo "== 1) allwinner-zh/linux-3.4-sunxi : modules/nand (per-SoC, incl. nand_sun7i = A20) =="
if [ ! -d linux-3.4-sunxi ]; then
  git clone --depth 1 --filter=blob:none --sparse https://github.com/allwinner-zh/linux-3.4-sunxi 2>&1 | tail -3
  ( cd linux-3.4-sunxi && git sparse-checkout set modules/nand 2>&1 | tail -2 )
else echo "(exists)"; fi

echo "== 2) linux-sunxi/linux-sunxi @ sunxi-3.4 : drivers/block/sunxi_nand =="
if [ ! -d linux-sunxi ]; then
  git clone --depth 1 --branch sunxi-3.4 --filter=blob:none --sparse https://github.com/linux-sunxi/linux-sunxi 2>&1 | tail -3
  ( cd linux-sunxi && git sparse-checkout set drivers/block/sunxi_nand 2>&1 | tail -2 )
else echo "(exists)"; fi

echo "== 3) allwinner-zh/bootloader : boot0/boot1 (NAND boot + libnand) =="
if [ ! -d bootloader ]; then
  git clone --depth 1 https://github.com/allwinner-zh/bootloader 2>&1 | tail -3
else echo "(exists)"; fi

echo "== RESULT =="
echo "-- A20 nand driver (nand_sun7i):"
ls ~/bsp-src/linux-3.4-sunxi/modules/nand/nand_sun7i 2>/dev/null
echo "-- BSP block driver (sunxi_nand src layers):"
ls ~/bsp-src/linux-sunxi/drivers/block/sunxi_nand/src 2>/dev/null
echo "-- sizes:"
du -sh ~/bsp-src/* 2>/dev/null
