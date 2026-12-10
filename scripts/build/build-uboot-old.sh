#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Rebuild the FDT-enabled BSP u-boot with the old (gcc 4.9.4 / binutils 2.29) toolchain
. "$(dirname "$0")/../env.sh"
set -e
UB=$WORKDIR/bsp-src/bootloader/u-boot-2011.09
CROSS=$WORKDIR/toolchains/gcc-4.9.4-nolibc/arm-linux-gnueabi/bin/arm-linux-gnueabi-
export LD_LIBRARY_PATH=$WORKDIR/toolchains/hostlibs:$LD_LIBRARY_PATH
cd "$UB"

# strip gcc7/8/9-only -Wno-error=<name> flags; keep bare -Wno-error / -fcommon / -fgnu89-inline
sed -i 's/ -Wno-error=[a-z0-9-]*//g' config.mk
echo "== compat flags now =="
grep -nE "COMPAT" config.mk || true

# full clean (no escaped-paren find)
find . -name '*.o' -delete 2>/dev/null || true
find . -name '*.a' -delete 2>/dev/null || true
find . -name '*.depend' -delete 2>/dev/null || true
rm -f u-boot u-boot.bin u-boot.srec u-boot.map System.map include/autoconf.mk include/autoconf.mk.dep

echo "== reconfigure (old toolchain) =="
make sun7i_config CROSS_COMPILE="$CROSS" >/tmp/ub_cfg.log 2>&1
echo "cfg exit=$?"

echo "== build (old toolchain) =="
set +e
make CROSS_COMPILE="$CROSS" >/tmp/ub_build.log 2>&1
echo "build exit=$?"
echo "== tail =="
tail -8 /tmp/ub_build.log
echo "== u-boot.bin? =="
ls -la u-boot.bin 2>/dev/null || echo NO
echo "== errors =="
grep -nE "error:|undefined reference|unrecognized|No such file" /tmp/ub_build.log | head -15
echo "== FDT + bootcmd in binary =="
strings u-boot.bin 2>/dev/null | grep -iE "Flattened Device Tree blob|libfdt fdt_add|bootcmd=setenv fdt_high" | head
