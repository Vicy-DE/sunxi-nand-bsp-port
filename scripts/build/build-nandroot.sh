#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Offline-build a Debian 13 (Armbian-derived) rootfs for NAND boot:
#  reuse Armbian userland, strip its kernel, install our 6.12 v0x13 NAND driver,
#  add the nandloop initramfs (losetup /dev/nand @ 71303168 -> root), configure
#  serial login. Run as root (sudo bash). Produces $WORKDIR/nandroot + uInitrd.
. "$(dirname "$0")/../env.sh"
: "${ROOT_PASS:?set ROOT_PASS (see secrets.example.sh)}"
set -e
ARMIMG="${SD_IMG:-$WORKDIR/images/armbian-cubietruck-wifi.img}"
ROOT=$WORKDIR/nandroot
KDIR=$WORKDIR/kernel/linux-6.12
DRV=$WORKDIR/nand-port/sunxi-nand-v12/sunxi_nand.ko
BP=$WORKDIR/bsp-src/CT_NandBoot/boot_partition
KREL=6.12.0
OFF=71303168

echo "=== [1] mount Armbian + rsync -> $ROOT ==="
LOOP=$(losetup -fP --show $ARMIMG)
mkdir -p /mnt/arm; mount ${LOOP}p1 /mnt/arm
rm -rf $ROOT; mkdir -p $ROOT
rsync -aHAXx --numeric-ids /mnt/arm/ $ROOT/
umount /mnt/arm; losetup -d $LOOP
echo "rsynced: $(du -sh $ROOT | cut -f1)"

echo "=== [2] trim (old kernel, caches, docs, locales) ==="
rm -rf $ROOT/lib/modules/* $ROOT/boot/* 2>/dev/null || true
rm -rf $ROOT/var/cache/apt/archives/*.deb $ROOT/var/lib/apt/lists/* 2>/dev/null || true
rm -rf $ROOT/usr/share/doc/* $ROOT/usr/share/man/* $ROOT/var/log/* 2>/dev/null || true
find $ROOT/usr/share/locale -maxdepth 1 -mindepth 1 -type d ! -name 'en*' ! -name 'C*' -exec rm -rf {} + 2>/dev/null || true

echo "=== [3] install v0x13 driver + module metadata ==="
mkdir -p $ROOT/lib/modules/$KREL/kernel/drivers/block
cp $DRV $ROOT/lib/modules/$KREL/kernel/drivers/block/
for f in modules.builtin modules.order modules.builtin.modinfo; do cp $KDIR/$f $ROOT/lib/modules/$KREL/ 2>/dev/null || true; done
cp $KDIR/System.map $ROOT/boot/System.map-$KREL 2>/dev/null || true
cp $KDIR/.config $ROOT/boot/config-$KREL 2>/dev/null || true

echo "=== [4] nandloop initramfs hook + local-top ==="
mkdir -p $ROOT/etc/initramfs-tools/hooks $ROOT/etc/initramfs-tools/scripts/local-top
cat > $ROOT/etc/initramfs-tools/hooks/nandloop <<'HOOK'
#!/bin/sh
PREREQ=""; prereqs(){ echo "$PREREQ"; }
case $1 in prereqs) prereqs; exit 0;; esac
. /usr/share/initramfs-tools/hook-functions
copy_exec /sbin/losetup /sbin 2>/dev/null || copy_exec /usr/sbin/losetup /sbin
force_load sunxi_nand
HOOK
chmod +x $ROOT/etc/initramfs-tools/hooks/nandloop
cat > $ROOT/etc/initramfs-tools/scripts/local-top/nandloop <<TOP
#!/bin/sh
PREREQ=""; prereqs(){ echo "\$PREREQ"; }
case \$1 in prereqs) prereqs; exit 0;; esac
. /scripts/functions
log_begin_msg "nandloop: bring up /dev/nand + loop0 @ $OFF"
modprobe sunxi_nand 2>/dev/null || true
i=0; while [ ! -b /dev/nand ] && [ \$i -lt 30 ]; do sleep 1; i=\$((i+1)); done
if [ -b /dev/nand ]; then
  losetup -o $OFF /dev/loop0 /dev/nand && log_success_msg "nandloop: /dev/loop0 ready"
else
  log_failure_msg "nandloop: /dev/nand never appeared"; fi
log_end_msg
TOP
chmod +x $ROOT/etc/initramfs-tools/scripts/local-top/nandloop
grep -qx sunxi_nand $ROOT/etc/initramfs-tools/modules 2>/dev/null || echo sunxi_nand >> $ROOT/etc/initramfs-tools/modules
# force gzip-compressed initramfs (u-boot/kernel decompress gzip reliably)
sed -i 's/^COMPRESS=.*/COMPRESS=gzip/' $ROOT/etc/initramfs-tools/initramfs.conf 2>/dev/null || echo "COMPRESS=gzip" >> $ROOT/etc/initramfs-tools/initramfs.conf

echo "=== [5] fstab + serial login + root pw + disable firstrun ==="
cat > $ROOT/etc/fstab <<'EOF'
LABEL=NANDROOT / ext4 defaults,noatime,errors=remount-ro,commit=120 0 1
tmpfs /tmp tmpfs defaults,nosuid 0 0
EOF
cp /usr/bin/qemu-arm-static $ROOT/usr/bin/ 2>/dev/null || true
mount -t proc none $ROOT/proc; mount -t sysfs none $ROOT/sys; mount -o bind /dev $ROOT/dev
ROOT_PASS="$ROOT_PASS" chroot $ROOT /bin/bash -c '
  set -e
  depmod 6.12.0 2>/dev/null || true
  echo "root:${ROOT_PASS}" | chpasswd
  systemctl enable serial-getty@ttyS0.service 2>/dev/null || true
  systemctl disable armbian-firstlogin.service 2>/dev/null || true
  systemctl disable armbian-zram-config.service 2>/dev/null || true
  rm -f /root/.not_logged_in_yet
  update-initramfs -c -k 6.12.0 2>&1 | tail -6
'
umount $ROOT/proc $ROOT/sys $ROOT/dev 2>/dev/null || true

echo "=== [6] uInitrd from initrd.img-6.12.0 ==="
ls -la $ROOT/boot/initrd.img-$KREL
mkimage -A arm -O linux -T ramdisk -C gzip -a 0 -e 0 -n "nandloop-initrd" -d $ROOT/boot/initrd.img-$KREL $BP/uInitrd >/dev/null
echo "uInitrd = $(stat -c%s $BP/uInitrd) bytes"
echo "=== rootfs size ==="; du -sh $ROOT
echo "=== DONE rootfs prep ==="
