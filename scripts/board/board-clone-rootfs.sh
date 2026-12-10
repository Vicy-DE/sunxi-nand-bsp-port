#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${LAN_PREFIX:?set LAN_PREFIX (see secrets.example.sh)}"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=6"
BOARD=${BOARD_IP_WIFI:-}
$SSH root@$BOARD 'true' 2>/dev/null || BOARD=$(for i in $(seq 2 254); do ( timeout 1 bash -c "exec 3<>/dev/tcp/${LAN_PREFIX}.$i/22" 2>/dev/null && echo ${LAN_PREFIX}.$i ) & done; wait | while read ip; do [ "$($SSH -o BatchMode=yes root@$ip hostname 2>/dev/null)" = cubietruck ] && { echo $ip; break; }; done)
echo "board at $BOARD"

$SSH root@$BOARD 'bash -s' <<'REMOTE'
command -v rsync >/dev/null || { export DEBIAN_FRONTEND=noninteractive; apt-get install -y -o Acquire::ForceIPv4=true rsync >/dev/null 2>&1; }
mountpoint -q /mnt/nand || { lsmod | grep -q sunxi_nand || modprobe sunxi_nand; sleep 2; mkdir -p /mnt/nand; mount /dev/nand /mnt/nand; }
echo "target mounted:"; df -h /mnt/nand | tail -1
# fresh start
rm -rf /mnt/nand/* 2>/dev/null
nohup rsync -aHAXx --numeric-ids \
  --exclude='/dev/*' --exclude='/proc/*' --exclude='/sys/*' --exclude='/run/*' \
  --exclude='/tmp/*' --exclude='/mnt/*' --exclude='/media/*' --exclude='/lost+found' \
  --exclude='/var/log/*' --exclude='/var/cache/apt/archives/*' --exclude='/var/tmp/*' \
  --exclude='/swapfile' \
  / /mnt/nand/ > /var/log/nand-clone.log 2>&1 &
echo "RSYNC-PID=$!"
sleep 6
echo "early du:"; du -sh /mnt/nand 2>/dev/null
REMOTE
