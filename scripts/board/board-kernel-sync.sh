#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
ssh -i ~/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
  -o ConnectTimeout=12 root@${BOARD_IP} 'bash -s' <<'REMOTE'
export DEBIAN_FRONTEND=noninteractive
echo "=== upgrading linux-image-current-sunxi to match headers (6.18.35) ==="
apt-get install -y -o Acquire::ForceIPv4=true linux-image-current-sunxi 2>&1 | tail -8
echo "installed image: $(dpkg -l | awk '/^ii  linux-image-current-sunxi/{print $3}')"
echo "running now    : $(uname -r)"
echo "headers build dirs:"; ls -d /lib/modules/*/build 2>/dev/null
echo "=== scheduling reboot to load newest kernel ==="
(sleep 3; systemctl reboot) >/dev/null 2>&1 &
echo "REBOOT-SCHEDULED"
REMOTE
echo "rc=$?"
