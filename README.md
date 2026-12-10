# sunxi-nand-bsp-port (legacy)

> **Archived.** This repository is the first approach of the
> [cubietruck-nand](https://github.com/Vicy-DE/cubietruck-nand) project. It is no
> longer developed and is kept for reference. The project continues with Debian's
> unmodified kernel, mainline MTD and UBI/UBIFS plus small DKMS modules; see the
> umbrella repository.

The Allwinner A20 board support package (BSP) NAND driver, a vendor flash
translation layer (FTL) from Allwinner's Linux 3.4 kernel, ported to Linux 6.x as an
out-of-tree module. The goal was to run current Debian (13 "trixie") from the
Cubietruck's onboard 8 GB SK Hynix MLC raw NAND (H27UCG8T2ATR), in the on-flash
format that Allwinner's own boot0/boot1 and flashing tools (FED/bootfix) write.

## What it was

Allwinner never upstreamed a driver for its NAND FTL format. The boot ROM, boot0/boot1
and the BSP U-Boot read the chip through a proprietary logical-to-physical mapping
with its own bad-block management, log blocks and on-flash mapping tables. To mount a
root filesystem written by those tools, a kernel has to speak the same format, so the
vendor FTL was ported:

- legacy request thread and `alloc_disk` replaced by **blk-mq**;
- `mach/` clock, DMA, GPIO and fixed I/O-map calls replaced by **device-tree
  resources**, the common clock framework and **dmaengine**
  (`nfd/nand_osal_for_linux.c`, `compat-6x/`);
- FTL version forced from 0x13 to **0x12 / 0x20130627**, the family that the board's
  boot1 and FED use ([docs/FTL-PORT-NOTES.md](docs/FTL-PORT-NOTES.md));
- module bound through a DT overlay
  (`compatible = "allwinner,sun7i-a20-nand-bsp"`, [dts/](dts/)).

Boot chain of the 6.12 bring-up:

```
boot0 -> boot1 (BSP, FTL v0x12) -> BSP U-Boot 2011.09
      -> boot.scr -> uImage (zImage 6.12 + appended DTB) + uInitrd
         uInitrd: loads sunxi_nand.ko -> /dev/nand -> loop0 @ 71303168 -> ext4 root
      -> systemd
```

## What worked

| Milestone | Result |
|---|---|
| Debian 13 with kernel 6.12 boots from NAND (serial login) | done |
| Unattended boot via the FED-written `boot.scr` | done |
| 0x12 driver reads the FED-written rootfs (ext4 mounts) | done |
| Write persistence: flush writes the FTL mapping table back (`nand_persist_all`) | fixed |
| Partial read corruption from uninitialised FTL mapping tables (`memset(0xff)` after `kmalloc`) | fixed in `drivers/sunxi-nand-v12` |
| 6.18 build of the same driver as a DKMS package, with a raw-NAND boot chain that follows kernel upgrades ([packaging/](packaging/)) | ran on the bench boards |

## Why it was superseded

A source review of the deployed driver
([designs/01-driver-review.md](https://github.com/Vicy-DE/cubietruck-nand/blob/main/designs/01-driver-review.md)
in the umbrella repository) found defects that targeted fixes cannot remove:

- **ECC errors are masked.** An uncorrectable page is turned into "success" at four
  separate layers; the buffer handed up still holds raw, scrambled NAND bytes, so
  corrupt data reaches the filesystem without an I/O error (D1).
- **Read-retry is a stub.** The read-retry functions for this Hynix MLC chip are empty
  in the compiled code; the retry loop re-reads at the same threshold (D2). Read-reclaim
  and wear-levelling are inactive as well (D3, D4).
- Hangs and crashes on NFC timeouts (hard-coded 3.4 virtual addresses, unbounded loops
  under the FTL mutex; D9, D10), no atomic metadata commit and no paired-page
  protection, global single-instance state, 32-bit-only code and no upstream path.

The successor keeps Debian's kernel, `ubi.ko` and `ubifs.ko` unmodified and adds only
small DKMS modules (lower-page protection and read-retry); see the designs in the
umbrella repository.

## Repository layout

| Path | Content |
|---|---|
| [drivers/](drivers/) | NAND driver trees ([drivers/README.md](drivers/README.md)): `sunxi-nand-v12/` (the working 0x12 port), `sunxi-nand-v13-bsp/`, `sunxi-nand-6x-fseries/` (alternative BSP variant), `upstream-nand_sun7i-3.4/` (vendor reference) |
| [dts/](dts/) | DT overlay and node snippet that bind the ported driver |
| [packaging/](packaging/) | Debian packaging sources of the later raw-NAND boot chain (`ctnand-rawboot`, `ctnand-firstboot`) |
| [scripts/build/](scripts/build/) | driver, kernel, initramfs and image build pipeline (`rebuild-nand-v12.sh` is the main one) |
| [scripts/patches/](scripts/patches/) | Python patches (FTL flush fix, mapping-table fix, DTB, MBR generator, BSP U-Boot) |
| [scripts/board/](scripts/board/) | helpers run from the PC against the board over SSH |
| [scripts/sd-image/](scripts/sd-image/) | SD-card image preparation (bring-up system, Raspberry Pi flashing host) |
| [scripts/serial/](scripts/serial/), [cmds/](cmds/) | PowerShell serial-console helpers and the command files they send |
| [scripts/misc/](scripts/misc/) | analysis and probe scripts |
| [docs/](docs/) | port notes, hardware notes, setup guide, research reports |

## Building

Prerequisites (Debian or WSL Debian): `gcc-arm-linux-gnueabihf`, `u-boot-tools`,
`device-tree-compiler`, `mtools`, `rsync`, `qemu-user-static`.

- Kernel: Linux 6.12, `ARCH=arm`, `sunxi_defconfig` plus `CONFIG_ARM_APPENDED_DTB=y`,
  `CONFIG_ARM_ATAG_DTB_COMPAT=y`, `CONFIG_BLK_DEV_LOOP=y`.
- Driver (out of tree):

  ```sh
  make -C <kernel-dir> M="$PWD/drivers/sunxi-nand-v12" \
       ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- modules
  ```

- Full pipeline: [scripts/build/rebuild-nand-v12.sh](scripts/build/rebuild-nand-v12.sh)
  builds the driver, refreshes the initramfs, patches the DTB, builds `boot.scr`,
  assembles the boot FAT and the ext4 rootfs image and copies both to the flashing host.

Flashing used `bootfix -i` (FED over FEL) on a native armhf host, because the FEL to
FES re-enumeration in the middle of a flash is unreliable through WSL/usbipd.
`bootfix -i` writes the softw311 MBR and the partitions and **erases the whole chip**.
See [docs/HARDWARE.md](docs/HARDWARE.md) and the bench rig in
[cubietruck-esp32-rig](https://github.com/Vicy-DE/cubietruck-esp32-rig).

## Configuration and secrets

The scripts contain no addresses, credentials or personal paths. Site-specific values
come from the environment or from `secrets.sh` (gitignored), which
[scripts/env.sh](scripts/env.sh) loads:

```sh
cp secrets.example.sh secrets.sh   # then edit: BOARD_IP, LAN_PREFIX, PI_IP, WIFI_SSID, WIFI_PSK, passwords
```

Scripts that need a value stop with a clear message if it is missing. `WORKDIR`
(default: your home directory) is the base of the local build workspace.

## License

The project's own files are licensed under GPL-2.0-or-later ([LICENSE](LICENSE)).
The vendor driver code in `drivers/` keeps its original Allwinner GPL notices:
`upstream-nand_sun7i-3.4/`, `sunxi-nand-v13-bsp/` and `sunxi-nand-v12/` are
**GPL-2.0-only**, `sunxi-nand-6x-fseries/` is GPL-2.0-or-later. Details in
[NOTICE](NOTICE).
