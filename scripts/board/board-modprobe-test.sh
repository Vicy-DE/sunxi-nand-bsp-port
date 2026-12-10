#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5"
echo "waiting for board..."
for i in $(seq 1 45); do $SSH root@${BOARD_IP} 'true' 2>/dev/null && { echo "up ~$((i*5))s"; break; }; sleep 5; done

$SSH root@${BOARD_IP} 'bash -s' <<'REMOTE'
echo "kernel: $(uname -r)  uptime: $(uptime -p)"
echo "=== auto-loaded? (expect NO - blacklisted) ==="; lsmod | grep sunxi_nand || echo "not loaded (good)"
echo "=== manual modprobe (probe runs) ==="
dmesg -C 2>/dev/null
timeout 60 modprobe sunxi_nand 2>&1; echo "modprobe-rc=$?"
sleep 3
echo "=== kernel messages from probe ==="
dmesg | grep -iE '\[NAND\]|sunxi.nand|SCN|PHY|FMT|LML|Oops|panic|NULL|nand driver version|FrequencePar|good blk|/dev/nand|ready|DiskSize|sectors' | tail -45
echo "=== /dev/nand* ==="; ls -l /dev/nand* 2>/dev/null || echo "(none)"
echo "=== block devices ==="; lsblk -o NAME,SIZE,TYPE 2>/dev/null | grep -iE 'nand|NAME'
echo "=== module bound? ==="; lsmod | grep sunxi_nand
REMOTE
echo "rc=$?"
