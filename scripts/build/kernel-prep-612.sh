#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Fetch + configure a mainline 6.12 ARM (sunxi) kernel build tree for out-of-tree module builds.
. "$(dirname "$0")/../env.sh"
set -e
mkdir -p $WORKDIR/kernel && cd $WORKDIR/kernel
if [ ! -f linux-6.12.tar.xz ]; then
  echo "[*] downloading linux-6.12.tar.xz"
  wget -q https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.12.tar.xz
fi
if [ ! -d linux-6.12 ]; then echo "[*] extracting"; tar xf linux-6.12.tar.xz; fi
cd linux-6.12
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf-
echo "[*] sunxi_defconfig"; make sunxi_defconfig >/dev/null 2>&1
echo "[*] modules_prepare (build scripts + headers)"; make -j"$(nproc)" modules_prepare >/dev/null 2>&1
echo "KERNEL-READY: $(pwd)  ($(make kernelversion 2>/dev/null))"
