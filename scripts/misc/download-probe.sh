#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
mkdir -p ~/images
cd ~/images

# Start the Armbian Trixie (Debian 13) minimal download in the background
nohup wget -q --content-disposition -L "https://dl.armbian.com/cubietruck/Trixie_current_minimal" \
      -O armbian-ct-trixie-minimal.img.xz > ~/dl-armbian.log 2>&1 &
disown
echo "armbian wget started PID=$!"
sleep 6
echo "== size so far =="
ls -la armbian-ct-trixie-minimal.img.xz 2>/dev/null
echo "== file type (real xz, or HTML error page?) =="
file armbian-ct-trixie-minimal.img.xz 2>/dev/null

echo "== johang pure-Debian SD links (live curl) =="
curl -s -L --max-time 25 https://sd-card-images.johang.se/boards/cubietruck.html > /tmp/johang.html 2>/dev/null
grep -oiE 'https?://[^ "]*(bin\.gz|img\.xz|img\.gz)' /tmp/johang.html | sort -u | head -n 20
echo "(johang candidate links: $(grep -ciE 'bin\.gz|img\.xz|img\.gz' /tmp/johang.html))"
