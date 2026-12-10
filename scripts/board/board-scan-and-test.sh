#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${LAN_PREFIX:?set LAN_PREFIX (see secrets.example.sh)}"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o BatchMode=yes"
echo "=== scanning ${LAN_PREFIX}.0/24 for ssh ==="
OPEN=$(for i in $(seq 2 254); do ( timeout 1 bash -c "exec 3<>/dev/tcp/${LAN_PREFIX}.$i/22" 2>/dev/null && echo "${LAN_PREFIX}.$i" ) & done; wait)
echo "open: $(echo $OPEN | tr '\n' ' ')"
BOARD=""
for ip in $OPEN; do
  H=$($SSH root@$ip 'hostname' 2>/dev/null)
  [ -n "$H" ] && echo "  $ip -> $H"
  echo "$H" | grep -qi cubie && BOARD=$ip
done
if [ -z "$BOARD" ]; then echo "BOARD-NOT-FOUND-VIA-SSH"; exit 1; fi

echo "=== BOARD at $BOARD -> manual modprobe ==="
$SSH root@$BOARD 'bash -s' <<'REMOTE'
echo "kernel: $(uname -r) uptime: $(uptime -p) ip: $(hostname -I)"
lsmod | grep sunxi_nand || echo "(not loaded - blacklisted, expected)"
dmesg -C 2>/dev/null
echo "--- modprobe sunxi_nand ---"; timeout 60 modprobe sunxi_nand 2>&1; echo "modprobe-rc=$?"
sleep 3
echo "--- bring-up dmesg ---"
dmesg | grep -iE '\[NAND\]|sunxi.nand|SCN|PHY|FMT|LML|Oops|panic|NULL|nand driver|FrequencePar|good blk|ready|DiskSize|sector|nfc|chip' | tail -45
echo "--- /dev/nand ---"; ls -l /dev/nand* 2>/dev/null || echo "(none)"
echo "--- lsblk ---"; lsblk -o NAME,SIZE,TYPE 2>/dev/null | grep -iE 'nand|NAME'
echo "--- module ---"; lsmod | grep sunxi_nand
REMOTE
