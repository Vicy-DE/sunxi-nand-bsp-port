#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${LAN_PREFIX:?set LAN_PREFIX (see secrets.example.sh)}"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"
B=""
for ip in $(for i in $(seq 2 254); do ( timeout 1 bash -c "exec 3<>/dev/tcp/${LAN_PREFIX}.$i/22" 2>/dev/null && echo ${LAN_PREFIX}.$i ) & done; wait); do
  [ "$($SSH -o ConnectTimeout=4 -o BatchMode=yes root@$ip hostname 2>/dev/null)" = cubietruck ] && B=$ip
done
echo "board at ${B:-NONE}"; [ -z "$B" ] && exit 1
$SSH -o ConnectTimeout=8 root@$B 'bash -s' <<'REMOTE'
export DEBIAN_FRONTEND=noninteractive
command -v mkimage >/dev/null || apt-get install -y -o Acquire::ForceIPv4=true u-boot-tools >/dev/null 2>&1
command -v fdtoverlay >/dev/null || apt-get install -y -o Acquire::ForceIPv4=true device-tree-compiler >/dev/null 2>&1
mkdir -p /root/nandboot && cd /root/nandboot
KREL=$(uname -r); echo "kernel: $KREL"
DTB=""; for c in /usr/lib/linux-image-$KREL/allwinner/sun7i-a20-cubietruck.dtb /boot/dtb/allwinner/sun7i-a20-cubietruck.dtb; do [ -f "$c" ] && DTB="$c" && break; done
echo "base dtb: ${DTB:-NONE}"
OVL=/boot/overlay-user/sun7i-a20-cubietruck-nand-bsp.dtbo
if [ -n "$DTB" ] && [ -f "$OVL" ]; then
  fdtoverlay -i "$DTB" -o merged.dtb "$OVL" 2>&1 && echo "merged.dtb built" || echo "fdtoverlay FAILED"
  echo "  nfc status: $(fdtget merged.dtb /soc/nand-controller@1c03000 status 2>/dev/null || echo '?')"
fi
mkimage -A arm -O linux -T kernel -C none -a 0x40008000 -e 0x40008000 -n "Linux $KREL" -d /boot/vmlinuz-$KREL uImage >/dev/null 2>&1 && echo "uImage: $(stat -c%s uImage 2>/dev/null) bytes" || echo "uImage FAILED"
if [ -f /boot/uInitrd ]; then cp /boot/uInitrd uInitrd; echo "uInitrd: copied from /boot ($(stat -c%s uInitrd) bytes)";
else mkimage -A arm -O linux -T ramdisk -C none -a 0 -e 0 -n "initrd" -d /boot/initrd.img-$KREL uInitrd >/dev/null 2>&1 && echo "uInitrd built ($(stat -c%s uInitrd) bytes)"; fi
echo "== /root/nandboot =="; ls -la /root/nandboot/
REMOTE
