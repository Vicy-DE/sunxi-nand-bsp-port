#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
cd ~/u-boot || exit 1
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf-

echo "== revert dts, re-append updated NAND node (ecc 40/1024) =="
git checkout -- arch/arm/dts/sun7i-a20-cubietruck.dts
cat $WIN_XFER/nand-node.dtsi >> arch/arm/dts/sun7i-a20-cubietruck.dts
echo "appended; ecc lines:"
grep -nE 'nand-ecc-(strength|step-size)' arch/arm/dts/sun7i-a20-cubietruck.dts

echo "== set true H27UCG8T2ATR geometry in config =="
./scripts/config --set-val SYS_NAND_PAGE_SIZE 0x2000 \
                 --set-val SYS_NAND_BLOCK_SIZE 0x200000 \
                 --set-val SYS_NAND_OOBSIZE 0x280
make olddefconfig </dev/null >/dev/null 2>&1
grep -E '^CONFIG_SYS_NAND_(PAGE|BLOCK|OOB)' .config

echo "== build =="
make -j"$(nproc)" </dev/null > ~/uboot-build.log 2>&1
echo "MAKE_RC=$?"
tail -n 6 ~/uboot-build.log
ls -la u-boot-sunxi-with-spl.bin
