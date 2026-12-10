#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${LAN_PREFIX:?set LAN_PREFIX (see secrets.example.sh)}"
echo "=== compile bootfix in WSL ==="
cd ~/CT_NandBoot || exit 1
command -v g++ >/dev/null || { echo ${SUDO_PASS} | sudo -S apt-get install -y g++ >/dev/null 2>&1; }
make 2>&1 | tail -8
[ -x ./bootfix ] && echo "bootfix compiled OK" || echo "bootfix NOT built (check libusb-dev?)"
echo
echo "=== build merged DTB on board ==="
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"
B=""; for ip in $(for i in $(seq 2 254); do ( timeout 1 bash -c "exec 3<>/dev/tcp/${LAN_PREFIX}.$i/22" 2>/dev/null && echo ${LAN_PREFIX}.$i ) & done; wait); do [ "$($SSH -o ConnectTimeout=4 -o BatchMode=yes root@$ip hostname 2>/dev/null)" = cubietruck ] && B=$ip; done
echo "board: ${B:-NONE}"
[ -n "$B" ] && $SSH root@$B 'bash -s' <<'REMOTE'
cd /root/nandboot
DTB=$(ls /boot/dtb/sun7i-a20-cubietruck.dtb /boot/dtb*/sun7i-a20-cubietruck.dtb /boot/dtb*/allwinner/sun7i-a20-cubietruck.dtb 2>/dev/null | head -1)
echo "base dtb: ${DTB:-NONE}"
OVL=/boot/overlay-user/sun7i-a20-cubietruck-nand-bsp.dtbo
fdtoverlay -i "$DTB" -o merged.dtb "$OVL" 2>&1 && echo "merged.dtb OK ($(stat -c%s merged.dtb) bytes)" || echo "MERGE FAILED"
echo "nfc compatible: $(fdtget merged.dtb /soc/nand-controller@1c03000 compatible 2>/dev/null)"
echo "nfc status:     $(fdtget merged.dtb /soc/nand-controller@1c03000 status 2>/dev/null)"
ls -la /root/nandboot/
REMOTE
