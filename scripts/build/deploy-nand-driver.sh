#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Deploy the ported BSP NAND driver on the board (run AFTER reboot to 6.18.35).
# Installs DKMS .ko, compiles+enables the DT overlay, adds module to initramfs.
set -e
echo "=== running kernel: $(uname -r) ==="
echo "=== headers present: $(ls -d /lib/modules/$(uname -r)/build 2>/dev/null || echo NO) ==="

echo "=== 1. install DKMS NAND driver ==="
dpkg -i /root/sunxi-nand-bsp-dkms_1.0_all.deb 2>&1 | tail -20 || apt-get install -f -y
echo "--- dkms status ---"; dkms status
echo "--- module file ---"; ls -la /lib/modules/$(uname -r)/updates/dkms/sunxi_nand.ko 2>/dev/null || find /lib/modules/$(uname -r) -name 'sunxi_nand.ko'

echo "=== 2. compile + install DT overlay ==="
command -v dtc >/dev/null || { DEBIAN_FRONTEND=noninteractive apt-get install -y device-tree-compiler >/dev/null 2>&1; }
mkdir -p /boot/overlay-user
dtc -@ -I dts -O dtb -o /boot/overlay-user/sun7i-a20-cubietruck-nand-bsp.dtbo /root/sun7i-a20-cubietruck-nand-bsp.dtso 2>&1 | grep -v '^$' || true
ls -la /boot/overlay-user/

echo "=== 3. enable overlay in armbianEnv.txt ==="
ENV=/boot/armbianEnv.txt
if grep -q '^user_overlays=' "$ENV"; then
  grep -q 'sun7i-a20-cubietruck-nand-bsp' "$ENV" || sed -i 's/^user_overlays=.*/& sun7i-a20-cubietruck-nand-bsp/' "$ENV"
else
  echo 'user_overlays=sun7i-a20-cubietruck-nand-bsp' >> "$ENV"
fi
grep -E 'user_overlays|overlay_prefix' "$ENV"

echo "=== 4. add sunxi_nand to initramfs ==="
grep -qx sunxi_nand /etc/initramfs-tools/modules || echo sunxi_nand >> /etc/initramfs-tools/modules
update-initramfs -u 2>&1 | tail -3

echo "=== DEPLOY DONE — reboot to bind /dev/nand ==="
