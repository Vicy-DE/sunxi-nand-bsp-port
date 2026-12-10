#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${LAN_PREFIX:?set LAN_PREFIX (see secrets.example.sh)}"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=6"
BOARD=${BOARD_IP_WIFI:-}
$SSH root@$BOARD 'true' 2>/dev/null || BOARD=$(for i in $(seq 2 254); do ( timeout 1 bash -c "exec 3<>/dev/tcp/${LAN_PREFIX}.$i/22" 2>/dev/null && echo ${LAN_PREFIX}.$i ) & done; wait | while read ip; do [ "$($SSH -o BatchMode=yes root@$ip hostname 2>/dev/null)" = cubietruck ] && { echo $ip; break; }; done)
echo "board at $BOARD"

$SSH root@$BOARD 'bash -s' <<'REMOTE'
set -e
mountpoint -q /mnt/nand || { modprobe sunxi_nand; sleep 2; mount /dev/nand /mnt/nand; }

echo "=== 1) NAND rootfs fstab -> LABEL=NANDROOT ==="
NF=/mnt/nand/etc/fstab; cp -n "$NF" "$NF.sdorig"
awk '$2=="/" && $1!~/^#/{print "LABEL=NANDROOT\t/\text4\tdefaults,noatime,errors=remount-ro\t0 1"; next} {print}' "$NF.sdorig" > "$NF"
grep -vE '^#|^$' "$NF"
for d in dev proc sys run tmp mnt media; do mkdir -p /mnt/nand/$d; done; chmod 1777 /mnt/nand/tmp

echo "=== 2) drop blacklist (driver validated) on SD + NAND ==="
rm -f /etc/modprobe.d/blacklist-sunxi-nand.conf /mnt/nand/etc/modprobe.d/blacklist-sunxi-nand.conf

echo "=== 3) add sunxi_nand to initramfs + rebuild SD initrd ==="
grep -qx sunxi_nand /etc/initramfs-tools/modules || echo sunxi_nand >> /etc/initramfs-tools/modules
grep -qx sunxi_nand /mnt/nand/etc/initramfs-tools/modules 2>/dev/null || echo sunxi_nand >> /mnt/nand/etc/initramfs-tools/modules
update-initramfs -u 2>&1 | tail -3
echo "--- sunxi_nand in initramfs? ---"
lsinitramfs /boot/initrd.img-$(uname -r) 2>/dev/null | grep -i sunxi_nand && echo "IN-INITRAMFS-OK" || echo "MISSING-FROM-INITRAMFS"

echo "=== 4) armbianEnv.txt rootdev -> /dev/nand ==="
ENV=/boot/armbianEnv.txt; cp -n "$ENV" "$ENV.sdorig"
if grep -q '^rootdev=' "$ENV"; then sed -i 's#^rootdev=.*#rootdev=/dev/nand#' "$ENV"; else echo 'rootdev=/dev/nand' >> "$ENV"; fi
grep -q '^rootfstype=' "$ENV" || echo 'rootfstype=ext4' >> "$ENV"
grep -E 'rootdev|rootfstype|overlay' "$ENV"
sync
echo "=== DONE (NOT rebooted). Backups: $NF.sdorig , $ENV.sdorig ==="
REMOTE
