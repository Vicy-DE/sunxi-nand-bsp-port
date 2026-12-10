#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
SRC=$WORKDIR/bsp-src/linux-3.4-sunxi/modules/nand/nand_sun7i
DST=$WORKDIR/nand-port/sunxi-nand-bsp-6x
rm -rf "$DST"; mkdir -p "$DST"
cp -r "$SRC"/. "$DST"/
echo "================ ORIGINAL Makefile (to derive Kbuild) ================"
sed -n '1,80p' "$DST/Makefile" 2>/dev/null
echo
echo "================ LEGACY 3.4 DEPS that won't exist in 6.x ================"
echo "-- files using mach/ headers:"; grep -rln 'mach/' "$DST" --include=*.c --include=*.h
echo "-- files using old sunxi DMA (sw_dma_*):"; grep -rln 'sw_dma_' "$DST" --include=*.c --include=*.h
echo "-- files using sys_config script_* :"; grep -rln 'script_get\|script_item' "$DST" --include=*.c --include=*.h
echo "-- files using <asm/uaccess.h>:"; grep -rln '<asm/uaccess.h>' "$DST" --include=*.c --include=*.h
echo "-- files using gpio_request/sw_gpio:"; grep -rln 'gpio_request\|sw_gpio' "$DST" --include=*.c --include=*.h
echo
echo "================ SCOPE: legacy deps are isolated to the OSAL/glue ================"
echo "total .c: $(find "$DST" -name '*.c' | wc -l)"
echo "files touching ANY legacy dep: $(grep -rlE 'mach/|sw_dma_|script_get|script_item|<asm/uaccess.h>' "$DST" --include=*.c --include=*.h | sort -u | wc -l)"
echo "scaffold at: $DST"
