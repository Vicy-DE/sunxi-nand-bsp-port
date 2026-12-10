#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copy to secrets.sh (gitignored) and fill in. scripts/env.sh sources it;
# values already set in the environment take precedence over this file.
# The example addresses are from the RFC 5737 documentation range.

# --- network ---
export BOARD_IP="${BOARD_IP:-192.0.2.10}"            # Cubietruck, wired (eth0)
export BOARD_IP_WIFI="${BOARD_IP_WIFI:-192.0.2.11}"  # Cubietruck, WiFi (wlan0)
export LAN_PREFIX="${LAN_PREFIX:-192.0.2}"           # first three octets of the LAN (SSH scan for the board)
export PI_IP="${PI_IP:-192.0.2.20}"                  # Raspberry Pi used as flashing host (user: pi)
export BOARD_USER="${BOARD_USER:-debian}"            # non-root login on the board

# --- WiFi client baked into SD images / configured on the board ---
export WIFI_SSID="${WIFI_SSID:-your-ssid}"
export WIFI_PSK="${WIFI_PSK:-your-wifi-passphrase}"

# --- passwords ---
export SUDO_PASS="${SUDO_PASS:-your-wsl-sudo-password}"      # sudo on the WSL/Debian build host
export PI_PASS="${PI_PASS:-your-pi-ssh-password}"            # ssh to the Raspberry Pi flashing host
export ROOT_PASS="${ROOT_PASS:-nand-debian-root-password}"   # root on the Debian images built here
export PI_DEFAULT_PASS="${PI_DEFAULT_PASS:-raspberry}"       # pi user baked into the Raspberry Pi OS image
export SSH_PASS="${SSH_PASS:-}"                              # board login used by the ssh-probe scripts

# --- keys ---
export SSH_PUBKEY="${SSH_PUBKEY:-ssh-ed25519 AAAA... you@example.com}"

# --- paths (optional; defaults are set in scripts/env.sh) ---
# export WORKDIR="$HOME"                                     # build workspace: kernel/, bsp-src/, nand-port/, images/
# export WIN_XFER="/mnt/c/Users/you/Documents/Cubietruck"    # WSL exchange directory on the Windows side
# export SD_IMG="$WORKDIR/images/armbian-cubietruck-wifi.img"
# export PI_IMG="$WORKDIR/raspios.img"
