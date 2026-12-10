#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
ssh -i ~/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
  -o ConnectTimeout=12 root@${BOARD_IP} 'bash -s' <<'REMOTE'
echo "--- TCP reach deb.debian.org:80 ---"
timeout 8 bash -c 'exec 3<>/dev/tcp/deb.debian.org/80' 2>/dev/null && echo "tcp80-OK" || echo "tcp80-FAIL"
echo "--- TCP reach armbian mirror:443 ---"
timeout 8 bash -c 'exec 3<>/dev/tcp/github.com/443' 2>/dev/null && echo "tcp443-OK" || echo "tcp443-FAIL"
echo "--- apt-get update (force IPv4) ---"
apt-get update -o Acquire::ForceIPv4=true 2>&1 | tail -5
echo "update-rc=${PIPESTATUS[0]}"
echo "--- candidate packages ---"
for p in dkms build-essential bc linux-headers-current-sunxi; do
  echo -n "$p: "; apt-cache policy "$p" 2>/dev/null | awk '/Candidate:/{print $2}' | head -1
done
REMOTE
echo "rc=$?"
