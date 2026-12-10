#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -e
cd ~/u-boot
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf-

echo "== 1) make NAND chip-init failure non-fatal (reach prompt, report reason) =="
python3 - <<'PY'
f="drivers/mtd/nand/raw/sunxi_nand.c"
s=open(f).read()
old='\tret = sunxi_nand_chips_init(dev, nfc);\n\tif (ret) {\n\t\tdev_err(dev, "failed to init nand chips\\n");\n\t\treturn ret;\n\t}'
new='\tret = sunxi_nand_chips_init(dev, nfc);\n\tif (ret) {\n\t\tdev_err(dev, "failed to init nand chips (non-fatal): %d\\n", ret);\n\t\treturn 0; /* keep U-Boot booting to prompt */\n\t}'
if old in s:
    open(f,"w").write(s.replace(old,new)); print("  patched: chips_init non-fatal")
elif "non-fatal): %d" in s:
    print("  already patched")
else:
    print("  WARN: target not found")
PY
grep -n "non-fatal" drivers/mtd/nand/raw/sunxi_nand.c || true

echo "== 2) disable video so serial stays the sole console =="
./scripts/config -d VIDEO -d DM_VIDEO
make olddefconfig </dev/null >/dev/null 2>&1
echo "  CONFIG_VIDEO -> $(grep -E '^CONFIG_VIDEO=' .config || echo '(disabled)')"

echo "== 3) build =="
make -j"$(nproc)" </dev/null > ~/uboot-build.log 2>&1
echo "MAKE_RC=$?"
tail -n 6 ~/uboot-build.log
ls -la u-boot-sunxi-with-spl.bin
