#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
KEY=$HOME/.ssh/cubietruck_key
SSHOPT="-i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10"
SRC=$WIN_XFER/port-src/nand_blk.c
tr -d '\r' < "$SRC" > /tmp/nand_blk.c

scp $SSHOPT /tmp/nand_blk.c root@${BOARD_IP}:/var/lib/dkms/sunxi-nand-bsp/1.0/build/nfd/nand_blk.c >/dev/null
scp $SSHOPT /tmp/nand_blk.c root@${BOARD_IP}:/usr/src/sunxi-nand-bsp-1.0/nfd/nand_blk.c >/dev/null
echo "pushed nand_blk.c"

ssh $SSHOPT root@${BOARD_IP} 'bash -s' <<'REMOTE'
cd /var/lib/dkms/sunxi-nand-bsp/1.0/build
make -C /lib/modules/$(uname -r)/build M=$(pwd) modules > /tmp/ibuild.log 2>&1
echo "make-rc=$?"
echo "== errors =="; grep -E "error:" /tmp/ibuild.log | sed -E 's#.*/build/##' | head -25
echo "== warnings (incompatible ptr only) =="; grep -E "incompatible pointer" /tmp/ibuild.log | sed -E 's#.*/build/##' | head -10
echo "== linked? =="; ls -la sunxi_nand.ko 2>/dev/null && echo "*** sunxi_nand.ko BUILT ***" || echo "(no .ko yet)"
REMOTE
