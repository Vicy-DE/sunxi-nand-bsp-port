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
echo "=== load driver if needed ==="; lsmod | grep -q sunxi_nand || modprobe sunxi_nand; sleep 2; ls -l /dev/nand
echo "=== mkfs.ext4 on whole /dev/nand ==="
umount /mnt/nand 2>/dev/null || true
mkfs.ext4 -F -L NANDROOT -m1 /dev/nand 2>&1 | tail -4
mkdir -p /mnt/nand; mount /dev/nand /mnt/nand
echo "mounted:"; df -h /mnt/nand | tail -1
echo "=== 128 MB write + cold-read verify ==="
dd if=/dev/urandom of=/tmp/ref bs=1M count=128 2>/dev/null
SRC=$(sha256sum /tmp/ref | awk '{print $1}'); echo "src  sha: $SRC"
cp /tmp/ref /mnt/nand/data; sync; echo 3 > /proc/sys/vm/drop_caches
DST=$(sha256sum /mnt/nand/data | awk '{print $1}'); echo "nand sha: $DST"
[ "$SRC" = "$DST" ] && echo "*** FS WRITE/READ: PASS ***" || echo "*** FS WRITE/READ: FAIL ***"
echo "=== unmount/remount persistence ==="
umount /mnt/nand; mount /dev/nand /mnt/nand
DST2=$(sha256sum /mnt/nand/data | awk '{print $1}')
[ "$SRC" = "$DST2" ] && echo "*** PERSIST AFTER REMOUNT: PASS ***" || echo "*** PERSIST: FAIL ***"
rm -f /tmp/ref /mnt/nand/data
echo "=== final ==="; df -h /mnt/nand | tail -1
dmesg | grep -iE 'ecc err|EXT4-fs error|I/O error' | tail -6 || echo "(no fs/ecc errors)"
REMOTE
