#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Replace the v0x09 NAND driver with the version-matched v0x12 (boot1-compatible).
set -e
echo "=== kernel: $(uname -r) ==="
echo "=== install v0x12 DKMS (upgrades v0x09 1.0 -> 1.1) ==="
dpkg -i /root/sunxi-nand-bsp-dkms_1.1_all.deb 2>&1 | tail -25
echo "--- dkms status ---"; dkms status
echo "--- module ---"; ls -la /lib/modules/$(uname -r)/updates/dkms/sunxi_nand.ko 2>/dev/null
echo "=== rebuild initramfs (new module + keeps nandloop hook) ==="
update-initramfs -u 2>&1 | tail -2
echo "=== DONE - reboot to bind the v0x12 driver ==="
