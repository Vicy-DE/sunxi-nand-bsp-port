# Packaging (legacy raw-NAND boot chain)

Debian package trees of the later stage of the BSP port, when the driver ran on
Armbian's 6.18 `current-sunxi` kernel and the board booted from a raw boot chain in
NAND blocks 0-13 (SPL, U-Boot, DTB, kernel, initrd), with the root filesystem in the
BSP FTL area behind it.

| Package | Purpose |
|---|---|
| [ctnand-rawboot/](ctnand-rawboot/) | Kernel `postinst.d` hook (`zz-ctnand-rawboot`) and `ctnand-write-boot`: after every kernel install or upgrade, rebuild the slim initrd with the DKMS-built `sunxi_nand.ko`, merge the NAND overlay into the kernel's Cubietruck DTB and write DTB, kernel and initrd to their raw blocks through the driver's read-back-verified writer. SPL and U-Boot are never rewritten. |
| [ctnand-firstboot/](ctnand-firstboot/) | One-shot first-boot service for freshly flashed boards: installs the standalone boot chain and reboots into it; plus a unit that generates SSH host keys on first boot, because the image ships without them. |

Build a package from its tree:

```sh
dpkg-deb --build --root-owner-group packaging/ctnand-rawboot ctnand-rawboot_1.0.1_all.deb
```

`ctnand-rawboot` also needs two build-time payloads in `usr/share/ctnand/`, which are
not kept in the repository:

- `nand-bsp.dtbo`, compiled from [../dts/sun7i-a20-cubietruck-nand-bsp.dtso](../dts/sun7i-a20-cubietruck-nand-bsp.dtso)
  (`dtc -@ -I dts -O dtb`);
- `slim-initrd-skel.tar.gz`, the klibc initrd skeleton the boot chain uses.

The packages depend on `u-boot-cubietruck-nand` and on the `ct-install-bootchain`
tool from the same bring-up; neither is part of this repository.
