# SPDX-License-Identifier: GPL-2.0-or-later
# shellcheck shell=bash
#
# Common settings for the helper scripts. Sourced, not executed.
#
# Site-specific values (board and LAN addresses, WiFi credentials, passwords)
# are never stored in this repository. They are read from the environment or
# from ../secrets.sh, which is gitignored; start from ../secrets.example.sh.
# Values already set in the environment take precedence over secrets.sh.

_ct_repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "$_ct_repo/secrets.sh" ]; then
	# shellcheck source=/dev/null
	. "$_ct_repo/secrets.sh"
fi

# Base directory of the local build workspace (kernel/, bsp-src/, nand-port/,
# images/ ...). Under sudo it defaults to the invoking user's home directory.
if [ -z "${WORKDIR:-}" ]; then
	if [ -n "${SUDO_USER:-}" ]; then
		WORKDIR="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
	fi
	WORKDIR="${WORKDIR:-$HOME}"
fi
export WORKDIR

# Exchange directory shared with the Windows host when working under WSL.
: "${WIN_XFER:=/mnt/c/Users/${SUDO_USER:-$USER}/Documents/Cubietruck}"
export WIN_XFER
