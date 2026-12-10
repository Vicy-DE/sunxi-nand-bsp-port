#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
BOARD="${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
USER="${BOARD_USER:?set BOARD_USER (see secrets.example.sh)}"
echo "${SUDO_PASS}" | sudo -S apt-get install -y -qq sshpass >/dev/null 2>&1
echo "== connectivity from WSL =="
ping -c1 -W3 "$BOARD" >/dev/null 2>&1 && echo "ping OK" || echo "ping FAIL (will still try ssh)"
echo "== ssh probe (empty password) =="
SSHPASS="${SSH_PASS:-}" sshpass -e ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
  -o ConnectTimeout=12 -o PreferredAuthentications=password -o PubkeyAuthentication=no \
  "$USER@$BOARD" 'bash -s' <<'REMOTE'
echo "CONNECTED as $(whoami)@$(hostname)"
uname -a
grep PRETTY /etc/os-release
echo "--- kernel release: $(uname -r)"
echo "--- mtd ---"; cat /proc/mtd 2>/dev/null || echo "(no /proc/mtd)"
echo "--- nand modules ---"; lsmod | grep -i nand || echo none
echo "--- dkms + headers installed ---"; dpkg -l 2>/dev/null | awk '/ dkms|linux-headers/{print $2}'
echo "--- /dev/nand ---"; ls -l /dev/nand* 2>/dev/null || echo none
echo "--- internet (apt) ---"; (ping -c1 -W3 deb.debian.org >/dev/null 2>&1 && echo ok) || echo no
echo "--- existing nfc/nand dmesg ---"; dmesg 2>/dev/null | grep -iE 'nand|nfc|sunxi.*mtd' | tail -6
echo "--- sudo passwordless? ---"; sudo -n true 2>/dev/null && echo "sudo NOPASSWD ok" || echo "sudo needs pw"
REMOTE
echo "== probe rc=$? =="
