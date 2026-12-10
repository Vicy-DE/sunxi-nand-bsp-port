#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
echo "==================== MIRROR ROOT STATUS ===================="
for u in "http://cubie.nobrainz.de/downloads/" \
         "https://debianer.puppis.uberspace.de/files/Cubieboard3-Cubietruck/" \
         "http://cubieboard.org/download/" ; do
  echo "--- $u"
  curl -sIL --max-time 20 "$u" 2>/dev/null | grep -iE '^HTTP/|content-type|location|content-length' | head -5
done
echo
echo "==================== RAW BODY (first hrefs) ===================="
echo "--- nobrainz body head:"
curl -s -L --max-time 25 "http://cubie.nobrainz.de/downloads/" 2>/dev/null | head -c 600
echo; echo "--- nobrainz hrefs:"
curl -s -L --max-time 25 "http://cubie.nobrainz.de/downloads/" 2>/dev/null | grep -oiE 'href="[^"?]+"' | sort -u | head -40
echo "--- uberspace hrefs:"
curl -s -L --max-time 25 "https://debianer.puppis.uberspace.de/files/Cubieboard3-Cubietruck/" 2>/dev/null | grep -oiE 'href="[^"?]+"' | sort -u | head -40
echo
echo "==================== WAYBACK AVAILABILITY ===================="
for f in \
 "http://dl.cubieboard.org/software/a20-cubietruck/android/ct-nand-v1.01-20140214.img.gz" \
 "http://dl.cubieboard.org/software/a20-cubietruck/lubuntu/ct-lubuntu-nand-v1.02/lubuntu-desktop-nand.img.gz" \
 "http://dl.cubieboard.org/software/a20-cubietruck/debian/" ; do
  echo "--- $f"
  curl -s --max-time 20 "http://archive.org/wayback/available?url=$f" 2>/dev/null; echo
done
echo
echo "==================== BOARD NAND CONFIG SOURCE ===================="
cd ~/bsp-src
[ -d sunxi-boards ] || git clone --depth 1 https://github.com/linux-sunxi/sunxi-boards 2>&1 | tail -2
echo "--- cubietruck.fex nand section:"
grep -niA10 'nand_para\|\[nand' sunxi-boards/sys_config/a20/cubietruck.fex 2>/dev/null | head -30
echo "--- 3.4 cubietruck kernel defconfig (NAND options):"
( cd ~/bsp-src/linux-3.4-sunxi && git sparse-checkout add arch/arm/configs >/dev/null 2>&1 )
ls ~/bsp-src/linux-3.4-sunxi/arch/arm/configs/ 2>/dev/null | grep -i 'cubie\|sun7i' | head
