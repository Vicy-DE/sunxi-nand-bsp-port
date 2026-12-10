#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
ssh -i ~/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
  -o ConnectTimeout=12 root@${BOARD_IP} 'bash -s' <<'REMOTE'
export DEBIAN_FRONTEND=noninteractive
echo "=== installing dkms build-essential bc + headers ==="
apt-get install -y -o Acquire::ForceIPv4=true dkms build-essential bc linux-headers-current-sunxi 2>&1 | tail -12
echo "install-rc=${PIPESTATUS[0]}"
echo "--- running kernel: $(uname -r)"
echo "--- installed linux-headers pkgs ---"; dpkg -l 2>/dev/null | awk '/linux-headers/{print $2, $3}'
echo "--- build dir for RUNNING kernel? ---"
if [ -e /lib/modules/$(uname -r)/build ]; then echo "OK: /lib/modules/$(uname -r)/build -> $(readlink -f /lib/modules/$(uname -r)/build)"; else echo "MISSING for $(uname -r)"; fi
echo "--- all module build dirs present ---"; ls -ld /lib/modules/*/build 2>/dev/null
echo "--- tools ---"; for t in gcc make dkms; do printf "%s: " "$t"; command -v "$t" || echo NO; done
REMOTE
echo "rc=$?"
