#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${LAN_PREFIX:?set LAN_PREFIX (see secrets.example.sh)}"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"
echo "scanning for cubietruck (give it a moment if just rebooted)..."
B=""
for attempt in 1 2 3 4 5 6 7 8; do
  for ip in $(for i in $(seq 2 254); do ( timeout 1 bash -c "exec 3<>/dev/tcp/${LAN_PREFIX}.$i/22" 2>/dev/null && echo ${LAN_PREFIX}.$i ) & done; wait); do
    h=$($SSH -o ConnectTimeout=4 -o BatchMode=yes root@$ip hostname 2>/dev/null)
    [ "$h" = cubietruck ] && B=$ip
  done
  [ -n "$B" ] && break
  echo "  ...not up yet (try $attempt)"; sleep 8
done
[ -z "$B" ] && { echo "### cubietruck NOT reachable — may be at initramfs shell (root-on-NAND failed). Recover: restore /boot/armbianEnv.txt.sdorig on the SD. ###"; exit 1; }
echo "=== board at $B ==="
$SSH -o ConnectTimeout=8 root@$B 'bash -s' <<'REMOTE'
RS=$(findmnt -no SOURCE /)
echo "ROOT SOURCE: $RS   ($(findmnt -no FSTYPE,LABEL / 2>/dev/null))"
case "$RS" in *nand*) echo "*** SUCCESS: DEBIAN ROOTFS IS ON /dev/nand — RUNNING FROM NAND ***";; *) echo ">>> root is on $RS (NOT nand)";; esac
echo "kernel: $(uname -r)   uptime: $(uptime -p)"
echo "--- nand + module ---"; ls -l /dev/nand* 2>/dev/null; lsmod | grep sunxi_nand
echo "--- df / ---"; df -h / | tail -1
echo "--- boot evidence ---"; dmesg | grep -iE 'VFS: Mounted root|EXT4-fs .*mounted filesystem|sunxi.nand.*ready' | tail -6
REMOTE
