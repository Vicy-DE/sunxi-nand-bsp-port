#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${LAN_PREFIX:?set LAN_PREFIX (see secrets.example.sh)}"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=6"
BOARD=${BOARD_IP_WIFI:-}
$SSH root@$BOARD 'true' 2>/dev/null || BOARD=$(for i in $(seq 2 254); do ( timeout 1 bash -c "exec 3<>/dev/tcp/${LAN_PREFIX}.$i/22" 2>/dev/null && echo ${LAN_PREFIX}.$i ) & done; wait | while read ip; do [ "$($SSH -o BatchMode=yes root@$ip hostname 2>/dev/null)" = cubietruck ] && { echo $ip; break; }; done)
echo "board at $BOARD"

$SSH root@$BOARD 'bash -s' <<'REMOTE'
for i in $(seq 1 36); do
  pgrep -f 'rsync.*/mnt/nand' >/dev/null || { echo "rsync FINISHED (~$((i*15))s polled)"; break; }
  sleep 15
done
if pgrep -f 'rsync.*/mnt/nand' >/dev/null; then echo "still running; du=$(du -sh /mnt/nand 2>/dev/null | cut -f1)"; exit 0; fi
echo "=== clone result ==="
tail -4 /var/log/nand-clone.log
echo "nand used: $(du -sh /mnt/nand 2>/dev/null | cut -f1)"
echo "file counts: root(/)=$(find / -xdev 2>/dev/null | wc -l)  nand=$(find /mnt/nand -xdev 2>/dev/null | wc -l)"
df -h /mnt/nand | tail -1
REMOTE
