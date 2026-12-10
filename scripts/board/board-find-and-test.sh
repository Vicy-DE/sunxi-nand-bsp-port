#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=6"
BOARD=""
echo "locating board ($BOARD_IP wired / ${BOARD_IP_WIFI:-none} wifi)..."
for round in 1 2 3 4 5 6 7 8; do
  for ip in $BOARD_IP ${BOARD_IP_WIFI:-}; do
    if $SSH root@$ip 'true' 2>/dev/null; then BOARD=$ip; break; fi
  done
  [ -n "$BOARD" ] && break
  sleep 8
done
[ -z "$BOARD" ] && { echo "NOT REACHABLE at $BOARD_IP ${BOARD_IP_WIFI:-} after retries"; exit 1; }
echo "board reachable at $BOARD"

$SSH root@$BOARD 'bash -s' <<'REMOTE'
echo "kernel: $(uname -r)  uptime: $(uptime -p)"
echo "=== auto-loaded? (expect NO - blacklisted) ==="; lsmod | grep sunxi_nand || echo "not loaded (good)"
echo "=== manual modprobe (probe runs now) ==="
dmesg -C 2>/dev/null
timeout 60 modprobe sunxi_nand 2>&1; echo "modprobe-rc=$?"
sleep 3
echo "=== probe / bring-up messages ==="
dmesg | grep -iE '\[NAND\]|sunxi.nand|SCN|PHY|FMT|LML|Oops|panic|NULL|nand driver|FrequencePar|good blk|ready|DiskSize|sector|nand@|nfc' | tail -45
echo "=== /dev/nand* ==="; ls -l /dev/nand* 2>/dev/null || echo "(none)"
echo "=== lsblk ==="; lsblk -o NAME,SIZE,TYPE 2>/dev/null | grep -iE 'nand|NAME'
echo "=== module loaded/bound ==="; lsmod | grep sunxi_nand
REMOTE
echo "rc=$?"
