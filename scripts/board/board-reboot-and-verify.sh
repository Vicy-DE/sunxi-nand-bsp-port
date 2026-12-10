#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${LAN_PREFIX:?set LAN_PREFIX (see secrets.example.sh)}"
: "${BOARD_IP_WIFI:?set BOARD_IP_WIFI (see secrets.example.sh)}"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"
echo "=== rebooting board at ${BOARD_IP_WIFI} ==="
$SSH -o ConnectTimeout=8 root@${BOARD_IP_WIFI} '(sleep 2; systemctl reboot) >/dev/null 2>&1 & echo reboot-sent'
sleep 30
echo "=== scanning for cubietruck after reboot ==="
B=""
for attempt in $(seq 1 14); do
  for ip in $(for i in $(seq 2 254); do ( timeout 1 bash -c "exec 3<>/dev/tcp/${LAN_PREFIX}.$i/22" 2>/dev/null && echo ${LAN_PREFIX}.$i ) & done; wait); do
    h=$($SSH -o ConnectTimeout=4 -o BatchMode=yes root@$ip hostname 2>/dev/null)
    [ "$h" = cubietruck ] && B=$ip
  done
  [ -n "$B" ] && break
  echo "  ...booting ($((attempt*8))s)"; sleep 8
done
[ -z "$B" ] && { echo "### NOT BACK over SSH — likely dropped to initramfs (root-on-NAND failed). Recover by restoring /boot/armbianEnv.txt.sdorig on the SD. ###"; exit 1; }
echo "=== board at $B ==="
$SSH -o ConnectTimeout=8 root@$B 'bash -s' <<'REMOTE'
RS=$(findmnt -no SOURCE /)
echo "ROOT SOURCE: $RS   ($(findmnt -no FSTYPE,LABEL / 2>/dev/null))   uptime: $(uptime -p)"
case "$RS" in *nand*) echo "*** SUCCESS: DEBIAN IS RUNNING WITH ROOTFS ON /dev/nand ***";; *) echo ">>> root is on $RS (NOT nand)";; esac
echo "kernel $(uname -r)"; df -h / | tail -1
echo "--- evidence ---"; dmesg | grep -iE 'VFS: Mounted root|EXT4-fs .*mounted filesystem|sunxi.nand.*ready' | tail -6
echo "--- the SD card now (should be just boot media) ---"; lsblk -o NAME,SIZE,MOUNTPOINTS 2>/dev/null | grep -iE 'mmcblk0|nand|NAME'
REMOTE
