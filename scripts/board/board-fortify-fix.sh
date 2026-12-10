#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
KEY=$HOME/.ssh/cubietruck_key
SSHOPT="-i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10"
KB=$HOME/nand-port/sunxi-nand-6x/Kbuild

grep -q '__NO_FORTIFY' "$KB" || echo 'ccflags-y += -D__NO_FORTIFY' >> "$KB"
echo "== WSL Kbuild tail =="; tail -3 "$KB"
scp $SSHOPT "$KB" root@${BOARD_IP}:/var/lib/dkms/sunxi-nand-bsp/1.0/build/Kbuild >/dev/null
scp $SSHOPT "$KB" root@${BOARD_IP}:/usr/src/sunxi-nand-bsp-1.0/Kbuild >/dev/null
echo "pushed Kbuild"

ssh $SSHOPT root@${BOARD_IP} 'bash -s' <<'REMOTE'
cd /var/lib/dkms/sunxi-nand-bsp/1.0/build
echo "=== full rebuild with -D__NO_FORTIFY (clean) ==="
make -C /lib/modules/$(uname -r)/build M=$(pwd) clean >/dev/null 2>&1
make -j2 -C /lib/modules/$(uname -r)/build M=$(pwd) modules > /tmp/fbuild.log 2>&1
echo "build-rc=$?"
grep -E 'error:' /tmp/fbuild.log | head -10
if [ -f sunxi_nand.ko ]; then
  cp -f sunxi_nand.ko /lib/modules/$(uname -r)/updates/
  depmod -a
  echo "MODULE-UPDATED; scheduling reboot to re-probe cleanly"
  (sleep 3; systemctl reboot) >/dev/null 2>&1 &
  echo "REBOOT-SCHEDULED"
else
  echo "BUILD FAILED - not rebooting"; tail -15 /tmp/fbuild.log
fi
REMOTE
echo "rc=$?"
