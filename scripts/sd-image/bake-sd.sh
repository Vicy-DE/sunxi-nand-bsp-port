#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Bake into the WiFi-prepared Armbian image (prep-sd-wifi.sh): WiFi fix (systemd-networkd + wpa_supplicant@wlan0),
# suppress Armbian first-login wizard, headless root access (known pw + ssh key).
# Run as root (sudo bash bake-sd.sh).
. "$(dirname "$0")/../env.sh"
set -u
IMG="${SD_IMG:-$WORKDIR/images/armbian-cubietruck-wifi.img}"
PUBKEY="${SSH_PUBKEY:?set SSH_PUBKEY to the public key to bake in}"
ROOTPW="${ROOT_PASS:?set ROOT_PASS (see secrets.example.sh)}"
R=/tmp/sdroot

echo "=== loop-mount $IMG ==="
LD=$(losetup -fP --show "$IMG"); echo "loop=$LD"
mkdir -p "$R"; mount "${LD}p1" "$R"

echo "=== prep chroot (qemu + binds) ==="
cp /usr/bin/qemu-arm-static "$R/usr/bin/"
mount --bind /dev "$R/dev"; mount --bind /proc "$R/proc"; mount --bind /sys "$R/sys"

echo "=== investigate first-login triggers (read-only) ==="
find "$R/usr" "$R/etc" -name '*firstlogin*' 2>/dev/null
grep -rl 'not_logged_in_yet' "$R/etc" "$R/usr/lib/armbian" "$R/root/.bashrc" 2>/dev/null | head
echo "serial-getty autologin overrides:"; ls "$R/etc/systemd/system/"*getty@*.service.d/ 2>/dev/null

echo "=== WiFi fix: 25-wlan0.network (networkd DHCP) ==="
mkdir -p "$R/etc/systemd/network"
cat > "$R/etc/systemd/network/25-wlan0.network" <<EOF
[Match]
Name=wlan0

[Network]
DHCP=yes
IgnoreCarrierLoss=3s
EOF
cat "$R/etc/systemd/network/25-wlan0.network"
chmod 600 "$R/etc/wpa_supplicant/wpa_supplicant-wlan0.conf" 2>/dev/null

echo "=== enable services (chroot) ==="
chroot "$R" systemctl enable wpa_supplicant@wlan0 2>&1 | tail -2
chroot "$R" systemctl enable systemd-networkd 2>&1 | tail -1
chroot "$R" systemctl enable ssh 2>&1 | tail -1
# the generic dbus wpa_supplicant.service (for NetworkManager) can fight networkd; disable it
chroot "$R" systemctl disable wpa_supplicant.service 2>&1 | tail -1

echo "=== root password + kill wizard ==="
echo "root:${ROOTPW}" | chroot "$R" chpasswd && echo "root pw set"
rm -f "$R/root/.not_logged_in_yet" && echo ".not_logged_in_yet removed"
# belt-and-suspenders: neutralize the firstlogin script if present so it can never prompt
for f in "$R/usr/lib/armbian/armbian-firstlogin" "$R/usr/sbin/armbian-firstlogin"; do
  [ -f "$f" ] && { printf '#!/bin/bash\nexit 0\n' > "$f"; chmod +x "$f"; echo "neutralized $f"; }
done

echo "=== headless root ssh key ==="
mkdir -p "$R/root/.ssh"
echo "$PUBKEY" > "$R/root/.ssh/authorized_keys"
chmod 700 "$R/root/.ssh"; chmod 600 "$R/root/.ssh/authorized_keys"; chown -R 0:0 "$R/root/.ssh"

echo "=== VERIFY ==="
echo "-- enabled wants --"; ls "$R/etc/systemd/system/multi-user.target.wants/" | grep -E 'wpa_supplicant@|networkd|^ssh'
echo "-- wpa conf --"; grep -E 'ssid|psk' "$R/etc/wpa_supplicant/wpa_supplicant-wlan0.conf"
echo "-- root shadow --"; grep '^root:' "$R/etc/shadow" | cut -c1-12
echo "-- wizard flag --"; ls "$R/root/.not_logged_in_yet" 2>/dev/null || echo "absent (good)"
echo "-- authorized_keys --"; cat "$R/root/.ssh/authorized_keys"
echo "-- armbianEnv rootdev --"; grep rootdev "$R/boot/armbianEnv.txt"

echo "=== cleanup ==="
umount "$R/dev" "$R/proc" "$R/sys"
rm -f "$R/usr/bin/qemu-arm-static"
sync; umount "$R"; losetup -d "$LD"
echo "=== BAKE DONE ==="
