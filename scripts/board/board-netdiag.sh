#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
: "${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
: "${BOARD_USER:?set BOARD_USER (see secrets.example.sh)}"
KEY=~/.ssh/cubietruck_key
ssh -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
  -o ConnectTimeout=12 ${BOARD_USER}@${BOARD_IP} 'bash -s' <<'REMOTE'
echo "--- default route ---"; ip route | grep default || echo "NO DEFAULT ROUTE"
echo "--- resolv.conf ---"; grep -v '^#' /etc/resolv.conf 2>/dev/null
echo "--- ping gateway ---"; ping -c1 -W2 "$(ip route | awk '/^default/{print $3; exit}')" >/dev/null 2>&1 && echo gw-OK || echo gw-FAIL
echo "--- ping 8.8.8.8 (internet by IP) ---"; ping -c1 -W2 8.8.8.8 >/dev/null 2>&1 && echo inet-IP-OK || echo inet-IP-FAIL
echo "--- DNS resolve ---"; getent hosts deb.debian.org >/dev/null 2>&1 && echo dns-OK || echo dns-FAIL
echo "--- kernel build dir? ---"; ls -ld /lib/modules/$(uname -r)/build 2>/dev/null || echo "NO build dir (headers not installed)"
echo "--- gcc/make/dkms ---"; for t in gcc make dkms; do command -v $t >/dev/null && echo "$t: yes" || echo "$t: NO"; done
echo "--- ifaces ---"; ip -br addr | grep -vE 'lo '
REMOTE
echo "rc=$?"
