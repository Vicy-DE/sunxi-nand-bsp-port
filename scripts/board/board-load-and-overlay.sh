#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
KEY=$HOME/.ssh/cubietruck_key
SSHOPT="-i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10"

# compile the DT overlay in WSL
tr -d '\r' < $WIN_XFER/port-src/sun7i-a20-cubietruck-nand-bsp.dtso > /tmp/nandbsp.dtso
dtc -@ -I dts -O dtb -o /tmp/sun7i-a20-cubietruck-nand-bsp.dtbo /tmp/nandbsp.dtso 2>&1 | head
echo "dtbo: $(ls -la /tmp/sun7i-a20-cubietruck-nand-bsp.dtbo 2>/dev/null | awk '{print $5}') bytes"
scp $SSHOPT /tmp/sun7i-a20-cubietruck-nand-bsp.dtbo root@${BOARD_IP}:/tmp/ >/dev/null

ssh $SSHOPT root@${BOARD_IP} 'bash -s' <<'REMOTE'
echo "=== install built module + load-test (no DT node yet) ==="
mkdir -p /lib/modules/$(uname -r)/updates
cp /var/lib/dkms/sunxi-nand-bsp/1.0/build/sunxi_nand.ko /lib/modules/$(uname -r)/updates/
depmod -a
modinfo sunxi_nand | grep -E 'filename|vermagic'
modprobe sunxi_nand 2>&1 && echo "modprobe-OK (loads cleanly)" || echo "modprobe-FAIL"
lsmod | grep sunxi_nand || echo "(not loaded)"
modprobe -r sunxi_nand 2>/dev/null
echo "=== install DT overlay ==="
mkdir -p /boot/overlay-user
cp /tmp/sun7i-a20-cubietruck-nand-bsp.dtbo /boot/overlay-user/
ENV=/boot/armbianEnv.txt
if grep -q '^user_overlays=' "$ENV"; then
  grep -q 'sun7i-a20-cubietruck-nand-bsp' "$ENV" || sed -i 's/^user_overlays=.*/& sun7i-a20-cubietruck-nand-bsp/' "$ENV"
else
  echo 'user_overlays=sun7i-a20-cubietruck-nand-bsp' >> "$ENV"
fi
echo "--- armbianEnv overlay lines ---"; grep -iE 'overlay' "$ENV"
echo "=== reboot to apply overlay ==="
(sleep 3; systemctl reboot) >/dev/null 2>&1 &
echo "REBOOT-SCHEDULED"
REMOTE
echo "rc=$?"
