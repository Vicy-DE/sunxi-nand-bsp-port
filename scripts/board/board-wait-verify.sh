#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5"
echo "waiting for board to reboot + come back..."
up=0
for i in $(seq 1 45); do
  if $SSH root@${BOARD_IP} 'true' 2>/dev/null; then echo "board UP after ~$((i*5))s"; up=1; break; fi
  sleep 5
done
[ "$up" = 0 ] && { echo "board did not come back in ~225s"; exit 1; }
$SSH root@${BOARD_IP} 'bash -s' <<'REMOTE'
echo "running kernel : $(uname -r)"
if [ -e /lib/modules/$(uname -r)/build ]; then
  echo "build dir      : OK -> $(readlink -f /lib/modules/$(uname -r)/build)"
  echo "MATCH=YES (headers match running kernel)"
else
  echo "build dir      : MISSING for $(uname -r)"
  echo "MATCH=NO"
fi
echo "uptime         : $(uptime -p)"
REMOTE
