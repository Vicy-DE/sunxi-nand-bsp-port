#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Add an initramfs hook so the NAND-boot kernel can mount the rootfs which lives
# at a byte offset inside the whole-disk /dev/nand (simple BSP driver = no partitions).
# rootfs partition starts at sector 139264 => offset 139264*512 = 71303168 bytes.
set -e
ROOTFS_OFFSET=71303168

echo "=== hook: copy losetup + loop module into initramfs ==="
cat > /etc/initramfs-tools/hooks/nandloop <<'HOOK'
#!/bin/sh
PREREQ=""
prereqs() { echo "$PREREQ"; }
case $1 in prereqs) prereqs; exit 0;; esac
. /usr/share/initramfs-tools/hook-functions
copy_exec /sbin/losetup /sbin 2>/dev/null || copy_exec /usr/sbin/losetup /sbin
manual_add_modules loop
force_load sunxi_nand
HOOK
chmod +x /etc/initramfs-tools/hooks/nandloop

echo "=== local-top: bring up /dev/nand, attach loop0 at rootfs offset ==="
cat > /etc/initramfs-tools/scripts/local-top/nandloop <<TOP
#!/bin/sh
PREREQ=""
prereqs() { echo "\$PREREQ"; }
case \$1 in prereqs) prereqs; exit 0;; esac
. /scripts/functions
log_begin_msg "nandloop: bringing up /dev/nand + loop0 @ ${ROOTFS_OFFSET}"
modprobe sunxi_nand 2>/dev/null || true
i=0
while [ ! -b /dev/nand ] && [ \$i -lt 30 ]; do sleep 1; i=\$((i+1)); done
if [ -b /dev/nand ]; then
    modprobe loop 2>/dev/null || true
    losetup -o ${ROOTFS_OFFSET} /dev/loop0 /dev/nand && log_success_msg "nandloop: /dev/loop0 ready"
else
    log_failure_msg "nandloop: /dev/nand never appeared"
fi
log_end_msg
TOP
chmod +x /etc/initramfs-tools/scripts/local-top/nandloop

echo "=== ensure sunxi_nand + loop in initramfs modules ==="
grep -qx sunxi_nand /etc/initramfs-tools/modules || echo sunxi_nand >> /etc/initramfs-tools/modules
grep -qx loop       /etc/initramfs-tools/modules || echo loop       >> /etc/initramfs-tools/modules

echo "=== rebuild initramfs ==="
update-initramfs -u 2>&1 | tail -3

echo "=== verify losetup + nandloop inside the new initramfs ==="
K=$(uname -r)
lsinitramfs /boot/initrd.img-$K | grep -E "losetup|local-top/nandloop|sunxi_nand|loop.ko" | head

echo "=== rebuild uImage-side uInitrd from the updated /boot/uInitrd ==="
cp /boot/uInitrd /root/bootpart/uInitrd
echo "uInitrd updated: $(stat -c%s /root/bootpart/uInitrd) bytes"
echo "=== DONE ==="
