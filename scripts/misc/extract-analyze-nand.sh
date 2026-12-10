#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Option 1: extract the A20 BSP NAND driver core + map the 3.4 -> 6.x port surface.
. "$(dirname "$0")/../env.sh"
SRC=$WORKDIR/bsp-src/linux-3.4-sunxi/modules/nand/nand_sun7i
DST=$WORKDIR/nand-port
mkdir -p "$DST"
[ -d "$DST/nand_sun7i-3.4-orig" ] || cp -r "$SRC" "$DST/nand_sun7i-3.4-orig"
cd "$DST/nand_sun7i-3.4-orig" || exit 1

echo "================ SIZE ================"
echo "files: $(find . -name '*.c' -o -name '*.h' | wc -l)"
echo "total LOC: $(cat $(find . -name '*.c' -o -name '*.h') | wc -l)"
echo
echo "================ PORT SURFACE: 3.4 kernel APIs changed/removed in 6.x ================"
for pat in blk_init_queue blk_queue_ alloc_disk add_disk blk_fetch_request blk_end_request \
           "elv_" "struct request_queue" "->queuedata" init_timer setup_timer \
           create_proc_entry proc_create class_create register_blkdev kthread_run \
           "init_MUTEX" "DECLARE_MUTEX" "down_interruptible" "module_init" \
           copy_to_user get_user_pages "<asm/uaccess.h>" "<linux/smp_lock.h>" ; do
  c=$(grep -rIn --include=*.c --include=*.h -- "$pat" . 2>/dev/null | wc -l)
  f=$(grep -rIl --include=*.c --include=*.h -- "$pat" . 2>/dev/null | wc -l)
  [ "$c" -gt 0 ] && printf "  %-26s %4s hits / %s files\n" "$pat" "$c" "$f"
done
echo
echo "================ HEAVY PORT (block-layer glue: blk-mq rewrite) ================"
wc -l nfd/nand_blk.c nfd/nand_osal_for_linux.c 2>/dev/null
echo
echo "================ LIGHT PORT (self-contained algorithm C via OSAL) ================"
echo "physic: $(cat lib/src/physic/*.c 2>/dev/null | wc -l) LOC | logic/FTL: $(cat lib/src/logic/*.c 2>/dev/null | wc -l) LOC | nfc: $(cat lib/src/nfc/*.c 2>/dev/null | wc -l) | scan: $(cat lib/src/scan/*.c 2>/dev/null | wc -l) | format: $(cat lib/src/format/*.c 2>/dev/null | wc -l)"
echo
echo "================ OSAL surface (the abstraction we re-implement for 6.x) ================"
grep -rhoE 'OSAL_[A-Za-z_]+|NAND_[A-Za-z_]+\(' nfd/nand_osal_for_linux.c 2>/dev/null | sort -u | head -40
echo
echo "extracted to: $DST/nand_sun7i-3.4-orig"
