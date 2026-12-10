#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${LAN_PREFIX:?set LAN_PREFIX (see secrets.example.sh)}"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=6"
# find the board (try .193 then scan)
BOARD=${BOARD_IP_WIFI:-}
$SSH root@$BOARD 'true' 2>/dev/null || BOARD=$(for i in $(seq 2 254); do ( timeout 1 bash -c "exec 3<>/dev/tcp/${LAN_PREFIX}.$i/22" 2>/dev/null && echo ${LAN_PREFIX}.$i ) & done; wait | while read ip; do [ "$($SSH -o BatchMode=yes root@$ip hostname 2>/dev/null)" = cubietruck ] && { echo $ip; break; }; done)
echo "board at $BOARD"

$SSH root@$BOARD 'bash -s' <<'REMOTE'
set -e
echo "=== read test: first 16 MB of /dev/nand ==="
dd if=/dev/nand of=/dev/null bs=1M count=16 2>&1 | tail -1
echo "=== write/verify: 8 MB random @ 64 MB ==="
dd if=/dev/urandom of=/tmp/pat bs=1M count=8 2>/dev/null
W=$(md5sum /tmp/pat | awk '{print $1}'); echo "pattern md5  : $W"
dd if=/tmp/pat of=/dev/nand bs=1M seek=64 count=8 conv=fsync 2>&1 | tail -1
sync; echo 3 > /proc/sys/vm/drop_caches
dd if=/dev/nand of=/tmp/rb bs=1M skip=64 count=8 2>&1 | tail -1
R=$(md5sum /tmp/rb | awk '{print $1}'); echo "readback md5 : $R"
[ "$W" = "$R" ] && echo "*** READ/WRITE VERIFY: PASS ***" || echo "*** VERIFY: FAIL ***"
rm -f /tmp/pat /tmp/rb
echo "--- ecc/err in dmesg ---"; dmesg | grep -iE 'ecc err|nand.*err|I/O error' | tail -6 || echo "(none)"
REMOTE
