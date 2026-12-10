#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Decompress the Armbian Trixie image and inject headless WiFi (joins $WIFI_SSID).
. "$(dirname "$0")/../env.sh"
: "${WIFI_SSID:?set WIFI_SSID (see secrets.example.sh)}"
: "${WIFI_PSK:?set WIFI_PSK (see secrets.example.sh)}"
set -e
cd "$WORKDIR/images"
SRC=armbian-ct-trixie-minimal.img.xz
WORK=armbian-cubietruck-wifi.img
MNT=/mnt/ctroot

if [ ! -f "$WORK" ]; then echo "[*] decompressing $SRC -> $WORK"; xz -dkc "$SRC" > "$WORK"; fi
ls -la "$WORK"

# clean stale loops/mounts
for l in $(losetup -j "$WORK" 2>/dev/null | cut -d: -f1); do losetup -d "$l" 2>/dev/null || true; done
umount "$MNT" 2>/dev/null || true
mkdir -p "$MNT"

LOOP=$(losetup -fP --show "$WORK"); echo "[*] loop=$LOOP"; sleep 1
if [ -e "${LOOP}p1" ]; then
  mount "${LOOP}p1" "$MNT"
else
  START=$(sfdisk -d "$WORK" | awk -F'start=' '/start=/{split($2,a,","); gsub(/ /,"",a[1]); print a[1]; exit}')
  OFF=$((START*512)); echo "[*] offset mount @ $OFF"
  losetup -d "$LOOP" 2>/dev/null || true
  mount -o loop,offset="$OFF" "$WORK" "$MNT"
fi

echo "[*] rootfs:"; grep PRETTY "$MNT/etc/os-release" 2>/dev/null
echo "[*] NetworkManager present:"; ls -d "$MNT/etc/NetworkManager" 2>/dev/null || echo "  NO"
echo "[*] brcm wifi firmware (AP6210=BCM43362):"; ls "$MNT/lib/firmware/brcm/" 2>/dev/null | grep -iE '43362|4329|brcmfmac' | head || echo "  (none found - wifi may need firmware)"

# --- WiFi client config: NetworkManager keyfile (primary) ---
NMDIR="$MNT/etc/NetworkManager/system-connections"
NMFILE="$NMDIR/wifi-client.nmconnection"
mkdir -p "$NMDIR"
cat > "$NMFILE" <<EOF
[connection]
id=${WIFI_SSID}
uuid=8f1a2c30-1111-4a22-9b33-aabbccddeeff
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
chmod 600 "$NMFILE"; chown 0:0 "$NMFILE"
echo "[*] wrote: $NMFILE"

# --- passive fallback for wpa_supplicant-based setups ---
mkdir -p "$MNT/etc/wpa_supplicant"
cat > "$MNT/etc/wpa_supplicant/wpa_supplicant-wlan0.conf" <<EOF
ctrl_interface=DIR=/run/wpa_supplicant GROUP=netdev
update_config=1
country=DE
network={
    ssid="${WIFI_SSID}"
    psk="${WIFI_PSK}"
    key_mgmt=WPA-PSK
}
EOF
chmod 600 "$MNT/etc/wpa_supplicant/wpa_supplicant-wlan0.conf"

sync; umount "$MNT"; losetup -d "$LOOP" 2>/dev/null || true
echo "[*] DONE -> $WORK"; ls -la "$WORK"
