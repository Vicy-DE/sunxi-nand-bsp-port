#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
cd ~/u-boot || exit 1
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf-

echo "== 1) NAND mod-clock-rate fix in sunxi_nand probe =="
python3 - <<'PY'
f='drivers/mtd/nand/raw/sunxi_nand.c'
s=open(f).read()
if 'nand_bsp_modclk_fix' in s:
    print('already patched')
else:
    anchor='\t\tclk_enable_bulk(&clk_bulk);'
    if anchor in s:
        add=anchor+'\n\t{ /* nand_bsp_modclk_fix */\n\t\tstruct clk _mc;\n\t\tif (!clk_get_by_name(dev, "mod", &_mc))\n\t\t\tclk_set_rate(&_mc, 20000000);\n\t}'
        s=s.replace(anchor, add, 1); open(f,'w').write(s); print('patched')
    else: print('ANCHOR NOT FOUND')
PY

echo "== 2) config: Cubietruck + NAND node + runtime nand + SPL-NAND + geometry =="
git checkout -- arch/arm/dts/sun7i-a20-cubietruck.dts 2>/dev/null
make Cubietruck_defconfig >/dev/null 2>&1
cat $WIN_XFER/nand-node.dtsi >> arch/arm/dts/sun7i-a20-cubietruck.dts
./scripts/config -e CMD_NAND -e MTD -e MTD_RAW_NAND -e NAND_SUNXI -e CMD_MTD -e SPL_NAND_SUPPORT
./scripts/config --set-val SYS_MAX_NAND_DEVICE 1 --set-val SYS_NAND_PAGE_SIZE 0x2000 \
                 --set-val SYS_NAND_BLOCK_SIZE 0x200000 --set-val SYS_NAND_OOBSIZE 0x280 \
                 --set-val SYS_NAND_U_BOOT_OFFS 0x800000
make olddefconfig </dev/null >/dev/null 2>&1
echo "cfg: $(grep -E '^CONFIG_(SPL_NAND_SUPPORT|NAND_SUNXI|CMD_NAND|SYS_NAND_U_BOOT_OFFS)=' .config | tr '\n' ' ')"

echo "== 3) build =="
make -j"$(nproc)" </dev/null > /tmp/ub.log 2>&1
echo "MAKE_RC=$?"
grep -E 'error:|Error ' /tmp/ub.log | head -8
tail -4 /tmp/ub.log
echo "== artifacts =="
ls -la sunxi-spl-with-ecc.bin u-boot-sunxi-with-spl.bin u-boot.bin spl/sunxi-spl.bin 2>/dev/null
