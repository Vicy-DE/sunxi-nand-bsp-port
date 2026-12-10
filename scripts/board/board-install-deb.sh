#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
KEY=$HOME/.ssh/cubietruck_key
DEB=$WIN_XFER/port-src/sunxi-nand-bsp-dkms_1.0_all.deb
SSH="ssh -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10"

echo "== scp deb to board =="
scp -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "$DEB" root@${BOARD_IP}:/root/ && echo "scp OK"

echo "== dpkg -i (runs DKMS build) =="
$SSH root@${BOARD_IP} 'bash -s' <<'REMOTE'
export DEBIAN_FRONTEND=noninteractive
dpkg -i /root/sunxi-nand-bsp-dkms_1.0_all.deb 2>&1 | tail -30
echo "dpkg-rc=${PIPESTATUS[0]}"
echo "== dkms status =="; dkms status
echo "== module installed? =="; find /lib/modules/$(uname -r) -name 'sunxi_nand.ko*' 2>/dev/null || echo "(no .ko installed)"
echo "== build make.log tail (only matters if build failed) =="
LOG=$(ls -t /var/lib/dkms/sunxi-nand-bsp/1.0/*/*/log/make.log /var/lib/dkms/sunxi-nand-bsp/1.0/build/make.log 2>/dev/null | head -1)
[ -n "$LOG" ] && { echo "log: $LOG"; grep -E "error:|Error|undefined" "$LOG" | head -25; } || echo "(no make.log)"
REMOTE
echo "rc=$?"
