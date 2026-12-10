# Drivers

Four source trees, in order of relevance to the working boot.

## `sunxi-nand-v12/` — the 12 driver (working)

The Allwinner A20 BSP NAND FTL ported to **kernel 6.12**, with the FTL version
forced to the **0x12 / 0x20130627** family so it matches what boot1 wrote to this
board's chip. This is the driver that actually reads the FED-written rootfs and
boots Debian.

- `NAND_VERSION_1 = 0x12`, `NAND_DRV_DATE = 0x20130627`
  (`lib/src/include/nand_drv_cfg.h`)
- blk-mq block driver in `nfd/nand_blk.c`, binds DT
  `compatible = "allwinner,sun7i-a20-nand-bsp"`
- Linux OSAL shim in `nfd/nand_osal_for_linux.c`
- 6.x build compat shims in `compat-6x/`
- **Includes the write-persist fix** (`nand_persist_all` in `nand_blk.c`)
- Same sources as the 6.18 build (`sunxi-nand-6188`) reviewed in the umbrella
  repository's `designs/01-driver-review.md`; its `file:line` references apply here.
- Prebuilt modules are not kept in the tree; binaries belong in release assets.

> Open bug (see [../docs/FTL-PORT-NOTES.md](../docs/FTL-PORT-NOTES.md)): the
> per-zone `DataBlkTbl`/`LogBlkTbl` in `lib/src/logic/mapping.c`
> `BMM_InitMapTblCache` were not `memset(0xff)` after `kmalloc`, causing partial
> read corruption. The fix (`scripts/patches/patch_mapping_memset.py`) is applied
> in this tree.

## `sunxi-nand-v13-bsp/` — the 13 driver (the port it came from)

The same A20 BSP FTL ported to 6.x but at the **stock 0x13 / 0x20140509** version.
This is the lineage `sunxi-nand-v12` was derived from (identical `lib/` + `nfd/`
structure). It builds, but **cannot read this board's 0x12-formatted NAND** — kept
as the clean port baseline and for boards/chips written with the 0x13 format.

- `NAND_VERSION_1 = 0x13`, `NAND_DRV_DATE = 0x20140509`

Note: in this snapshot the files in this directory are identical to
`upstream-nand_sun7i-3.4/`; the 6.x adaptation of the 0x13 port is not part of it.

## `sunxi-nand-6x-fseries/` — alternative BSP variant

A different, newer BSP NAND tree (the "F-series" layout: `src/` + `nfc/` instead of
`lib/` + `nfd/`, see `f20_nand_readme.txt`) ported to 6.x and separately built.
Explored as an alternative source base; not the one driving the working boot.

## `upstream-nand_sun7i-3.4/` — reference

The original `nand_sun7i` driver from the Allwinner 3.4 vendor kernel (0x13).
Unmodified upstream source kept for provenance and diffing.

---

### Building any of them (out-of-tree)

```sh
make -C <linux-6.12-dir> \
     M=$PWD/drivers/sunxi-nand-v12 \
     ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- modules
```

Produces `sunxi_nand.ko`. The kernel must be built with `CONFIG_BLK_DEV_LOOP=y`
(rootfs is a loop over `/dev/nand`) and the appended-DTB options — see the root
[README](../README.md).

Licensing of the vendor code: see [../NOTICE](../NOTICE).
