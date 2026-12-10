#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
KEY=$HOME/.ssh/cubietruck_key
SSHOPT="-i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10"
SRCDIR=$HOME/nand-port/sunxi-nand-6x

cd "$SRCDIR/nfc" || exit 1
python3 - <<'PY'
for f in ['nfc_r.c','nfc_w.c']:
    s = open(f).read()
    if 'sunxi_nand_dev' not in s:
        lines = s.split('\n')
        li = max(i for i,l in enumerate(lines) if l.strip().startswith('#include'))
        lines.insert(li+1, 'extern struct device *sunxi_nand_dev;')
        s = '\n'.join(lines)
    s = s.replace('dma_map_single(NULL,', 'dma_map_single(sunxi_nand_dev,')
    s = s.replace('dma_unmap_single(NULL,', 'dma_unmap_single(sunxi_nand_dev,')
    open(f,'w').write(s)
    print(f, '-> map calls now:', s.count('dma_map_single(sunxi_nand_dev'))
PY

tr -d '\r' < $WIN_XFER/port-src/nand_blk.c > "$SRCDIR/nfd/nand_blk.c"

for pair in nfc/nfc_r.c nfc/nfc_w.c nfd/nand_blk.c; do
  scp $SSHOPT "$SRCDIR/$pair" root@${BOARD_IP}:/var/lib/dkms/sunxi-nand-bsp/1.0/build/$pair >/dev/null
  scp $SSHOPT "$SRCDIR/$pair" root@${BOARD_IP}:/usr/src/sunxi-nand-bsp-1.0/$pair >/dev/null
done
echo "pushed nfc_r.c nfc_w.c nand_blk.c"

ssh $SSHOPT root@${BOARD_IP} 'bash -s' <<'REMOTE'
echo 'blacklist sunxi_nand' > /etc/modprobe.d/blacklist-sunxi-nand.conf
cd /var/lib/dkms/sunxi-nand-bsp/1.0/build
make -j2 -C /lib/modules/$(uname -r)/build M=$(pwd) modules > /tmp/dmabuild.log 2>&1
echo "build-rc=$?"
grep -E 'error:' /tmp/dmabuild.log | head -10
if [ -f sunxi_nand.ko ]; then
  cp -f sunxi_nand.ko /lib/modules/$(uname -r)/updates/
  depmod -a
  echo "MODULE-UPDATED + blacklisted (no auto-load at boot)"
  (sleep 3; systemctl reboot) >/dev/null 2>&1 &
  echo "REBOOT-SCHEDULED"
else echo "BUILD FAILED"; tail -15 /tmp/dmabuild.log; fi
REMOTE
echo "rc=$?"
