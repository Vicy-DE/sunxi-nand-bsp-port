#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
BOARD="${BOARD_IP:?set BOARD_IP (see secrets.example.sh)}"
PUB="${SSH_PUBKEY:?set SSH_PUBKEY to the public key to install}"
SUDO_PASS="${SUDO_PASS:?set SUDO_PASS (see secrets.example.sh)}"
SSHPASS="${SSH_PASS:?set SSH_PASS (see secrets.example.sh)}" sshpass -e ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
  -o ConnectTimeout=12 "${BOARD_USER:?set BOARD_USER (see secrets.example.sh)}@$BOARD" "bash -s" <<REMOTE
echo "CONNECTED as \$(whoami)@\$(hostname)"
install -d -m700 ~/.ssh
grep -qF '$PUB' ~/.ssh/authorized_keys 2>/dev/null || echo '$PUB' >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
echo "key installed for \$(whoami)"
echo '$SUDO_PASS' | sudo -S bash -c "install -d -m700 /root/.ssh; grep -qF '$PUB' /root/.ssh/authorized_keys 2>/dev/null || echo '$PUB' >> /root/.ssh/authorized_keys; chmod 600 /root/.ssh/authorized_keys" 2>/dev/null && echo "key installed for root" || echo "root key: skipped"
echo "==== SYSTEM ===="
uname -a
grep PRETTY /etc/os-release
echo "kernel: \$(uname -r)"
echo "--- mtd ---"; cat /proc/mtd 2>/dev/null || echo "(none)"
echo "--- nand mods ---"; lsmod | grep -i nand || echo none
echo "--- dkms + headers pkgs ---"; dpkg -l 2>/dev/null | awk '/ dkms|linux-headers/{print \$2}' | tr '\n' ' '; echo
echo "--- /dev/nand ---"; ls -l /dev/nand* 2>/dev/null || echo none
echo "--- internet (apt) ---"; (ping -c1 -W3 deb.debian.org >/dev/null 2>&1 && echo ok) || echo no
echo "--- ram/cpu ---"; free -h | awk '/Mem:/{print "RAM total",\$2,"avail",\$7}'; echo "cpus: \$(nproc)"
REMOTE
echo "== rc=$? =="
