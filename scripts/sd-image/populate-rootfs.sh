#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Clone the running Debian rootfs onto the NAND rootfs partition (sector 139264,
# offset 71303168) via a loop device on whole-disk /dev/nand. mkfs ext4 + rsync.
set -e
ROFF=$((139264*512))      # 71303168
RLEN=$((14901248*512))    # 7629438976
echo "=== $(date +%T) losetup rootfs region ==="
LR=$(losetup -f --show -o $ROFF --sizelimit $RLEN /dev/nand)
echo "loop: $LR  (size $(blockdev --getsize64 $LR) bytes)"
echo "=== mkfs.ext4 NANDROOT ==="
mkfs.ext4 -F -L NANDROOT -m 1 -O ^has_journal "$LR" >/dev/null 2>&1 && echo "mkfs ok (no journal = faster writes on NAND)"
mkdir -p /mnt/nandroot
mount "$LR" /mnt/nandroot
echo "=== $(date +%T) rsync rootfs (slow on NAND, be patient) ==="
rsync -aHAXx --numeric-ids / /mnt/nandroot/
echo "=== $(date +%T) rsync done; fixups ==="
mkdir -p /mnt/nandroot/{proc,sys,dev,run,tmp,mnt,media,boot}
chmod 1777 /mnt/nandroot/tmp
cat > /mnt/nandroot/etc/fstab <<'EOF'
LABEL=NANDROOT / ext4 defaults,noatime,errors=remount-ro,commit=120 0 1
tmpfs /tmp tmpfs defaults,nosuid 0 0
EOF
sync
echo "--- fstab ---"; cat /mnt/nandroot/etc/fstab
echo "--- du ---"; du -sh /mnt/nandroot 2>/dev/null
umount /mnt/nandroot
losetup -d "$LR"
echo "=== $(date +%T) ROOTFS PARTITION DONE ==="
