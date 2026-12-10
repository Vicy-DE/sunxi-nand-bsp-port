#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Probe candidate mirrors for the Debian-7 / Linaro / Android Cubietruck NAND images.
probe_dir () {
  local url="$1"
  echo "### LISTING: $url"
  curl -s -L --max-time 25 "$url" 2>/dev/null \
    | grep -oiE 'href="[^"]+\.(img|img\.gz|img\.xz|7z|gz|xz|tar\.gz|tar\.xz|zip)"' \
    | sed -E 's/^href="//; s/"$//' | sort -u | head -n 40
  echo
}
head_url () {
  echo "### HEAD: $1"
  curl -sIL --max-time 25 "$1" 2>/dev/null | grep -iE '^HTTP/|content-length|content-type|location' | head -n 8
  echo
}

echo "==================== DIRECTORY LISTINGS ===================="
probe_dir "http://dl.cubieboard.org/software/a20-cubietruck/android/"
probe_dir "http://dl.cubieboard.org/software/a20-cubietruck/lubuntu/"
probe_dir "http://dl.cubieboard.org/software/a20-cubietruck/linaro/"
probe_dir "http://dl.cubieboard.org/software/a20-cubietruck/debian/"
probe_dir "http://cubie.nobrainz.de/downloads/"
probe_dir "https://debianer.puppis.uberspace.de/files/Cubieboard3-Cubietruck/"

echo "==================== HEAD CHECKS ===================="
head_url "http://dl.cubieboard.org/software/a20-cubietruck/android/ct-nand-v1.01-20140214.img.gz"
head_url "http://dl.cubieboard.org/software/a20-cubietruck/android/ct-nand-v1.01-20140109.img.gz"
head_url "https://releases.linaro.org/latest/ubuntu/quantal-images/"
