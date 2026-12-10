#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
set -e
SRC=$WORKDIR/nand-port/sunxi-nand-6x
VER=1.0
NAME=sunxi-nand-bsp
ROOT=$WORKDIR/nand-port/deb
PKG="$ROOT/${NAME}-dkms"
WINDOC=$WIN_XFER/port-src

rm -rf "$PKG"
mkdir -p "$PKG/DEBIAN" "$PKG/usr/src/${NAME}-${VER}" "$PKG/usr/share/doc/${NAME}-dkms"

# --- module source (strip build artifacts) ---
cp -r "$SRC"/. "$PKG/usr/src/${NAME}-${VER}/"
find "$PKG/usr/src/${NAME}-${VER}" \
     \( -name '*.o' -o -name '*.ko' -o -name '*.cmd' -o -name '*.mod' \
        -o -name '*.mod.c' -o -name 'modules.order' -o -name 'Module.symvers' \
        -o -name 'build.log' -o -name '.*.cmd' \) -delete 2>/dev/null || true
rm -rf "$PKG/usr/src/${NAME}-${VER}/.tmp_versions"

# --- dkms.conf ---
cat > "$PKG/usr/src/${NAME}-${VER}/dkms.conf" <<EOF
PACKAGE_NAME="${NAME}"
PACKAGE_VERSION="${VER}"
BUILT_MODULE_NAME[0]="sunxi_nand"
DEST_MODULE_LOCATION[0]="/updates"
MAKE[0]="make -C \${kernel_source_dir} M=\${dkms_tree}/\${PACKAGE_NAME}/\${PACKAGE_VERSION}/build modules"
CLEAN="make -C \${kernel_source_dir} M=\${dkms_tree}/\${PACKAGE_NAME}/\${PACKAGE_VERSION}/build clean"
AUTOINSTALL="yes"
EOF

# --- docs: DT overlay + note ---
cp "$WINDOC/sun7i-a20-cubietruck-nand-bsp.dtso" "$PKG/usr/share/doc/${NAME}-dkms/" 2>/dev/null || true
cat > "$PKG/usr/share/doc/${NAME}-dkms/README.Debian" <<'EOF'
sunxi-nand-bsp-dkms
===================
Out-of-tree port of the Allwinner 3.4 BSP NAND FTL block driver to mainline 6.x.
DKMS rebuilds it against the running kernel on install/upgrade.

Requires on the target: dkms, make, gcc, and the matching kernel headers
  Armbian: apt install linux-headers-$(uname -r | sed 's/.*-//')   (e.g. linux-headers-current-sunxi)
  Debian : apt install linux-headers-armmp

After install, enable the device-tree node so the driver binds:
  dtc -@ -I dts -O dtb -o sun7i-a20-cubietruck-nand-bsp.dtbo sun7i-a20-cubietruck-nand-bsp.dtso
  (Armbian) copy the .dtbo to /boot/overlay-user/ and set user_overlays=sun7i-a20-cubietruck-nand-bsp in /boot/armbianEnv.txt
Then reboot and:  modprobe sunxi_nand ; dmesg | grep -i nand ; ls -l /dev/nand*
EOF

# --- control ---
cat > "$PKG/DEBIAN/control" <<EOF
Package: ${NAME}-dkms
Version: ${VER}
Section: kernel
Priority: optional
Architecture: all
Depends: dkms (>= 2.1.0.0), make, gcc | c-compiler
Recommends: linux-headers-generic | linux-headers-armmp | linux-headers-current-sunxi
Maintainer: Cubietruck NAND port <root@localhost>
Description: Allwinner sunxi BSP NAND driver (A20) - DKMS source
 Out-of-tree port of the Allwinner 3.4 BSP NAND FTL block driver to mainline
 Linux 6.x. DKMS compiles it against the installed kernel and provides the
 emulated block device /dev/nand on the Cubietruck (A20). Needs the matching
 device-tree overlay (shipped in /usr/share/doc/${NAME}-dkms).
EOF

# --- maintainer scripts ---
cat > "$PKG/DEBIAN/postinst" <<EOF
#!/bin/sh
set -e
NAME=${NAME}; VER=${VER}
if [ "\$1" = configure ]; then
    dkms add     -m "\$NAME" -v "\$VER" || true
    dkms build   -m "\$NAME" -v "\$VER" || true
    dkms install -m "\$NAME" -v "\$VER" || true
fi
exit 0
EOF
cat > "$PKG/DEBIAN/prerm" <<EOF
#!/bin/sh
set -e
NAME=${NAME}; VER=${VER}
dkms remove -m "\$NAME" -v "\$VER" --all || true
exit 0
EOF
chmod 0755 "$PKG/DEBIAN/postinst" "$PKG/DEBIAN/prerm"

# --- build ---
dpkg-deb --build --root-owner-group "$PKG" "$ROOT/${NAME}-dkms_${VER}_all.deb"
echo "== built =="
ls -la "$ROOT/${NAME}-dkms_${VER}_all.deb"
echo "== contents =="
dpkg-deb -c "$ROOT/${NAME}-dkms_${VER}_all.deb" | awk '{print $6}' | grep -vE '/$' | head -40
echo "== lintian-ish control =="
dpkg-deb -I "$ROOT/${NAME}-dkms_${VER}_all.deb" | sed -n '1,20p'
cp "$ROOT/${NAME}-dkms_${VER}_all.deb" "$WINDOC/"
echo "== copied to Windows: $WINDOC/${NAME}-dkms_${VER}_all.deb =="
