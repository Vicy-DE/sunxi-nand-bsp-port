#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${LAN_PREFIX:?set LAN_PREFIX (see secrets.example.sh)}"
SSH="ssh -i $HOME/.ssh/cubietruck_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=4 -o BatchMode=yes"
echo "=== scanning ${LAN_PREFIX}.0/24 for open ssh ==="
OPEN=$(for i in $(seq 2 254); do ( timeout 1 bash -c "exec 3<>/dev/tcp/${LAN_PREFIX}.$i/22" 2>/dev/null && echo "${LAN_PREFIX}.$i" ) & done; wait)
echo "ssh-open: $(echo $OPEN | tr '\n' ' ')"
echo "=== hostname resolution ==="
for h in cubietruck cubietruck.fritz.box cubietruck.lan; do r=$(getent hosts $h 2>/dev/null); [ -n "$r" ] && echo "  $r"; done
echo "=== identifying the board via our key ==="
FOUND=""
for ip in $OPEN; do
  H=$($SSH root@$ip 'echo $(hostname)/$(uname -r)' 2>/dev/null)
  if echo "$H" | grep -qi cubie; then echo "  *** BOARD at $ip -> $H ***"; FOUND=$ip; fi
done
[ -z "$FOUND" ] && echo "board not identified among open-ssh hosts" || echo "BOARD_IP=$FOUND"
