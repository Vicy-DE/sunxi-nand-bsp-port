#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
ssh -i ~/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
  -o ConnectTimeout=10 root@${BOARD_IP} 'bash -s' <<'REMOTE'
echo "=== active network stack ==="
for s in NetworkManager systemd-networkd wpa_supplicant; do printf "%s: " "$s"; systemctl is-active "$s" 2>/dev/null; done
echo "=== wlan0 link/addr ==="; ip -br link show wlan0 2>/dev/null || echo "NO wlan0"; ip -br addr show wlan0 2>/dev/null
echo "=== rfkill ==="; rfkill list 2>/dev/null || echo "(no rfkill)"
echo "=== brcmfmac dmesg ==="; dmesg | grep -i brcmfmac | tail -10
echo "=== 43362 firmware/nvram present ==="; ls -l /lib/firmware/brcm/ 2>/dev/null | grep -iE '43362'
echo "=== wpa_supplicant config + service ==="; ls -l /etc/wpa_supplicant/ 2>/dev/null; printf "wpa@wlan0 enabled: "; systemctl is-enabled wpa_supplicant@wlan0 2>/dev/null || echo no
echo "=== networkd / NM configs ==="; echo "[networkd]"; ls /etc/systemd/network/ 2>/dev/null; echo "[NM]"; ls /etc/NetworkManager/system-connections/ 2>/dev/null
echo "=== scan test ==="; ip link set wlan0 up 2>&1; sleep 1; iw dev wlan0 scan 2>&1 | grep -iE 'SSID:|command failed|Operation' | head -10
REMOTE
echo "rc=$?"
