#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5"
echo "waiting for board..."
for i in $(seq 1 45); do $SSH root@${BOARD_IP} 'true' 2>/dev/null && { echo "up ~$((i*5))s"; break; }; sleep 5; done

$SSH root@${BOARD_IP} 'bash -s' <<'REMOTE'
echo "kernel: $(uname -r)"
echo "=== overlay applied? NAND node in live device-tree ==="
NODE=$(find /proc/device-tree -iname '*nand*' -maxdepth 3 2>/dev/null | head -1)
if [ -n "$NODE" ]; then
  echo "node: $NODE"
  echo "  compatible: $(tr -d '\0' < "$NODE/compatible" 2>/dev/null)"
  echo "  status    : $(tr -d '\0' < "$NODE/status" 2>/dev/null)"
else echo "NO nand node in device-tree (overlay not applied)"; fi
echo "=== module loaded / bound? ==="
lsmod | grep sunxi_nand || { echo "not auto-loaded; modprobe:"; modprobe sunxi_nand 2>&1; sleep 2; lsmod | grep sunxi_nand; }
echo "=== dmesg: NAND bring-up ==="
dmesg | grep -iE 'sunxi.nand|\[NAND\]|nand|nfc|scan|phy_|ftl|sunxi_nand' | tail -35
echo "=== /dev/nand* ==="; ls -l /dev/nand* 2>/dev/null || echo "(none)"
echo "=== block devices ==="; lsblk -o NAME,SIZE,TYPE 2>/dev/null | grep -iE 'nand|NAME' || true
echo "=== /proc/mtd ==="; cat /proc/mtd 2>/dev/null
REMOTE
echo "rc=$?"
