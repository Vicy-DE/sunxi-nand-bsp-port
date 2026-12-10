#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${WIFI_SSID:?set WIFI_SSID (see secrets.example.sh)}"
: "${WIFI_PSK:?set WIFI_PSK (see secrets.example.sh)}"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
ssh -i ~/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
  -o ConnectTimeout=10 root@${BOARD_IP} 'bash -s' <<REMOTE
# 1) wpa_supplicant config for wlan0 - rewrite to be sure
cat > /etc/wpa_supplicant/wpa_supplicant-wlan0.conf <<'EOF'
ctrl_interface=DIR=/run/wpa_supplicant GROUP=netdev
update_config=1
country=DE
network={
    ssid="${WIFI_SSID}"
    psk="${WIFI_PSK}"
    key_mgmt=WPA-PSK
}
EOF
chmod 600 /etc/wpa_supplicant/wpa_supplicant-wlan0.conf

# 2) systemd-networkd DHCP config for wlan0
cat > /etc/systemd/network/25-wlan0.network <<'EOF'
[Match]
Name=wlan0
[Network]
DHCP=yes
EOF

# 3) avoid the generic dbus wpa_supplicant grabbing the iface; use per-interface unit
systemctl disable --now wpa_supplicant 2>/dev/null
systemctl enable wpa_supplicant@wlan0 2>&1 | tail -1
systemctl restart systemd-networkd
systemctl restart wpa_supplicant@wlan0
sleep 9

echo "=== RESULT ==="
ip -br addr show wlan0
echo "--- wpa status ---"; wpa_cli -i wlan0 status 2>/dev/null | grep -E 'wpa_state|^ssid|ip_address|freq'
echo "--- routes ---"; ip route | grep -E 'wlan0|default'
echo "--- internet via wlan0 (tcp) ---"; timeout 6 bash -c 'exec 3<>/dev/tcp/deb.debian.org/80' 2>/dev/null && echo tcp-OK || echo tcp-FAIL
REMOTE
echo "rc=$?"
