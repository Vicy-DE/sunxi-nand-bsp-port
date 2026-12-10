#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${LAN_PREFIX:?set LAN_PREFIX (see secrets.example.sh)}"
CTDIR=$(find ~ -maxdepth 3 -type d -name CT_NandBoot 2>/dev/null | head -1); BP="$CTDIR/boot_partition"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"
B=""; for ip in $(for i in $(seq 2 254); do ( timeout 1 bash -c "exec 3<>/dev/tcp/${LAN_PREFIX}.$i/22" 2>/dev/null && echo ${LAN_PREFIX}.$i ) & done; wait); do [ "$($SSH -o ConnectTimeout=4 -o BatchMode=yes root@$ip hostname 2>/dev/null)" = cubietruck ] && B=$ip; done
echo "board: ${B:-NONE}"; [ -z "$B" ] && exit 1

echo "== pull mainline kernel artifacts =="
for f in uImage merged.dtb uInitrd; do scp $SSH root@$B:/root/nandboot/$f "$BP/$f" >/dev/null && echo "  got $f"; done

echo "== write mainline uEnv.txt (draft; uenvcmd loads kernel+dtb+initrd then bootm) =="
cat > "$BP/uEnv.txt" <<'EOF'
console=tty0
machid=0x10bb
fdt_high=0xffffffff
initrd_high=0xffffffff
bootargs=console=ttyS0,115200 root=/dev/nand2 rootfstype=ext4 rootwait panic=10 init=/sbin/init
uenvcmd=echo [MAINLINE-NAND] loading kernel/dtb/initrd; sunxi_flash read 0x46000000 uImage; sunxi_flash read 0x49000000 merged.dtb; sunxi_flash read 0x4b000000 uInitrd; echo booting; bootm 0x46000000 0x4b000000 0x49000000
EOF

echo "== build FAT bootloader image (64MB) =="
command -v mcopy >/dev/null || { echo ${SUDO_PASS} | sudo -S apt-get install -y -qq mtools >/dev/null 2>&1; }
IMG="$CTDIR/bootloader.img"
dd if=/dev/zero of="$IMG" bs=1M count=64 status=none
mkfs.vfat -F 16 -n CTBOOT "$IMG" >/dev/null
mmd   -i "$IMG" ::/linux 2>/dev/null
for f in boot.axf boot.ini uEnv.txt script.bin uImage merged.dtb uInitrd; do [ -f "$BP/$f" ] && mcopy -i "$IMG" "$BP/$f" ::/ ; done
for f in linux.ini u-boot.bin; do [ -f "$BP/linux/$f" ] && mcopy -i "$IMG" "$BP/linux/$f" ::/linux/ ; done
echo "== bootloader.img contents =="; mdir -i "$IMG" ::/ ; mdir -i "$IMG" ::/linux
echo "img: $(ls -la "$IMG" | awk "{print \$5}") bytes at $IMG"
