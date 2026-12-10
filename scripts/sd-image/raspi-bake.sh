#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Bake into the Raspberry Pi OS trixie image: WiFi client (NetworkManager) + SSH +
# a usable pi user (so the interactive first-run wizard never appears). Keeps the
# filesystem-resize firstboot intact (cmdline.txt untouched).
. "$(dirname "$0")/../env.sh"
: "${PI_DEFAULT_PASS:?set PI_DEFAULT_PASS (see secrets.example.sh)}"
: "${WIFI_SSID:?set WIFI_SSID (see secrets.example.sh)}"
: "${WIFI_PSK:?set WIFI_PSK (see secrets.example.sh)}"
set -u
IMG="${PI_IMG:-$WORKDIR/raspios.img}"
R=/mnt/piroot; B=/mnt/piboot

LD=$(losetup -fP --show "$IMG"); echo "loop=$LD"
mkdir -p "$R" "$B"
mount ${LD}p2 "$R"
mount ${LD}p1 "$B"

echo "=== resize mechanism that MUST stay ==="
grep -o 'resize' "$B/cmdline.txt" && echo "  -> cmdline 'resize' present (untouched)"
ls "$R"/etc/rcS.d/*resize2fs_once* "$R"/etc/init.d/resize2fs_once "$R"/usr/lib/raspberrypi-sys-mods/firstboot 2>/dev/null

echo "=== qemu-arm chroot prep ==="
cp /usr/bin/qemu-arm-static "$R/usr/bin/"
mount --bind /dev "$R/dev"; mount --bind /proc "$R/proc"; mount --bind /sys "$R/sys"

cat > "$R/root/bake-inner.sh" <<'INNER'
#!/bin/bash
set -x
usermod -s /bin/bash pi
{ set +x; } 2>/dev/null
echo "pi:${PI_DEFAULT_PASS}" | chpasswd
set -x
for g in sudo netdev adm dialout audio video plugdev games users input gpio i2c spi render; do
  getent group "$g" >/dev/null && usermod -aG "$g" pi
done
[ -d /home/pi ] || { mkdir -p /home/pi; cp -a /etc/skel/. /home/pi/ 2>/dev/null; chown -R pi:pi /home/pi; }
systemctl enable ssh
systemctl disable userconfig.service 2>/dev/null || true
systemctl mask userconfig.service 2>/dev/null || true
# wifi regulatory country
raspi-config nonint do_wifi_country DE 2>/dev/null || true
echo "REGDOMAIN=DE" > /etc/default/crda 2>/dev/null || true
id pi
INNER
chmod +x "$R/root/bake-inner.sh"
PI_DEFAULT_PASS="$PI_DEFAULT_PASS" chroot "$R" /usr/bin/qemu-arm-static /bin/bash /root/bake-inner.sh
rm -f "$R/root/bake-inner.sh"

echo "=== WiFi: NetworkManager client connection ==="
NMFILE="$R/etc/NetworkManager/system-connections/wifi-client.nmconnection"
UUID=$(cat /proc/sys/kernel/random/uuid)
cat > "$NMFILE" <<EOF
[connection]
id=${WIFI_SSID}
uuid=$UUID
type=wifi
autoconnect=true
autoconnect-priority=100

[wifi]
mode=infrastructure
ssid=${WIFI_SSID}

[wifi-security]
key-mgmt=wpa-psk
psk=${WIFI_PSK}

[ipv4]
method=auto

[ipv6]
method=auto
EOF
chmod 600 "$NMFILE"
chown 0:0 "$NMFILE"

echo "=== VERIFY ==="
echo "-- pi passwd:"; grep '^pi:' "$R/etc/passwd"
echo "-- pi shadow (has hash):"; grep '^pi:' "$R/etc/shadow" | cut -c1-14
echo "-- ssh enabled:"; ls "$R/etc/systemd/system/multi-user.target.wants/" | grep -i ssh || echo "ssh NOT enabled"
echo "-- userconfig masked:"; readlink "$R/etc/systemd/system/userconfig.service" 2>/dev/null || echo "(not masked symlink - check disable)"
echo "-- NM connection:"; ls -la "$R/etc/NetworkManager/system-connections/"
echo "-- wifi creds in conn:"; grep -E 'ssid|psk' "$NMFILE"
echo "-- cmdline (resize intact):"; cat "$B/cmdline.txt"

echo "=== cleanup ==="
umount "$R/dev" "$R/proc" "$R/sys"
rm -f "$R/usr/bin/qemu-arm-static"
sync; umount "$R" "$B"; losetup -d "$LD"
echo "=== BAKE DONE ==="
