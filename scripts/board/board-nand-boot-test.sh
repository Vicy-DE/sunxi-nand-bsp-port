#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${LAN_PREFIX:?set LAN_PREFIX (see secrets.example.sh)}"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"
findboard(){
  for i in $(seq 2 254); do ( timeout 1 bash -c "exec 3<>/dev/tcp/${LAN_PREFIX}.$i/22" 2>/dev/null && echo ${LAN_PREFIX}.$i ) & done; wait \
  | while read ip; do [ "$($SSH -o ConnectTimeout=4 -o BatchMode=yes root@$ip hostname 2>/dev/null)" = cubietruck ] && { echo $ip; return; }; done
}
B=$(findboard); echo "current board: ${B:-none}"
[ -z "$B" ] && { echo "cannot locate board"; exit 1; }
$SSH -o ConnectTimeout=6 root@$B '(sleep 2; systemctl reboot) >/dev/null 2>&1 & echo reboot-scheduled'
echo "waiting for reboot..."; sleep 25
NEW=""
for r in $(seq 1 30); do NEW=$(findboard); [ -n "$NEW" ] && break; echo "  ...still booting ($((r*8))s)"; sleep 8; done
[ -z "$NEW" ] && { echo "### BOARD DID NOT RETURN over SSH — likely dropped to initramfs (root-on-NAND failed). Check serial; revert armbianEnv.txt.sdorig on SD if needed. ###"; exit 1; }
echo "board back at $NEW"
$SSH -o ConnectTimeout=8 root@$NEW 'bash -s' <<'REMOTE'
RS=$(findmnt -no SOURCE /)
echo "ROOT SOURCE: $RS   ($(findmnt -no FSTYPE,LABEL / 2>/dev/null))"
case "$RS" in *nand*) echo "*** SUCCESS: DEBIAN IS RUNNING WITH ITS ROOTFS ON /dev/nand ***";; *) echo ">>> root is on $RS (NOT nand)";; esac
echo "kernel: $(uname -r)   uptime: $(uptime -p)"
echo "--- nand dev + module ---"; ls -l /dev/nand* 2>/dev/null; lsmod | grep sunxi_nand
echo "--- df / ---"; df -h / | tail -1
echo "--- boot evidence ---"; dmesg | grep -iE 'sunxi.nand.*ready|EXT4-fs .*nand.*mounted|VFS: Mounted root' | tail -6
REMOTE
