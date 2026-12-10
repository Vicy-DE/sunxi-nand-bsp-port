# FTL port notes — A20 BSP NAND on kernel 6.12

The Allwinner A20 stores NAND through a vendor **FTL** (flash translation layer):
the boot ROM, boot0/boot1, and the BSP U-Boot all read/write the chip in a
proprietary logical→physical mapping with its own bad-block management, log
blocks, and on-NAND mapping tables. Mainline Linux has no driver for this format,
so the only way to mount the rootfs the way the board's own bootloader wrote it is
to port the BSP FTL into a modern kernel module.

## The version wall

The BSP FTL is versioned, and the version stamped into the on-NAND metadata must
match what the driver expects, or the driver reads garbage / refuses the chip.

| Component | NAND_VERSION_1 | NAND_DRV_DATE | Notes |
|---|---|---|---|
| boot1 (on this board) | 0x12 | 0x20130627 | what actually wrote the chip |
| FED / bootfix | — | 0x20130325 | the flashing tool |
| BSP U-Boot NAND | — | 0x20130526 | |
| `nand_sun7i` 3.4 source | 0x13 | 0x20140509 | the version-mismatch wall |

The **0x12 (2013) family is cross-readable**; **0x13 (2014) is not** compatible
with the FED-written layout on this board. The breakthrough was setting
`NAND_VERSION_1 0x13 → 0x12` and `NAND_DRV_DATE 0x20140509 → 0x20130627` in
`lib/src/include/nand_drv_cfg.h` (and `nfd/nand_lib.h`). With that, the ported
driver reads the FED-written rootfs and Debian mounts.

## Chip geometry (SK Hynix H27UCG8T2ATR, 8 GB MLC)

```
16   sectors / page
256  pages   / block
4096 blocks  / die
2    planes  / die
→ super-block = 16 * 256 * 2 = 8192 sectors = 4 MiB  (the partition alignment unit)
```

Partitions (softw311 v3 MBR, magic "softw311", 4 copies, CRC32):

```
bootloader  @ sector 8192   (0x2000)  size 131072 (0x20000)
rootfs      @ sector 139264 (0x22000) ...
UDISK       @ ...
```

The driver computes its own logical capacity (13762560 sectors here) which is
*not* the FED's 14942208 — the two FTL geometries almost-but-not-exactly align,
which is why most blocks read correctly but some don't (see the open bug below).

## Fix 1 (done): write-persistence

The block driver's `sync`/FLUSH and remove paths called `NAND_CacheFlush()`, which
only runs `_flush_w_cache()` — it pushes cached pages to log blocks but **never
writes back the FTL mapping table**. So after a write, the logical→physical map
lived only in RAM; on reboot the scan rebuilt a stale map and the write was lost
(e.g. ext4 resize re-ran every boot).

The full persist sequence already existed in `LML_Exit`
(`LML_FlushPageCache()` + `BMM_WriteBackAllMapTbl()`), just not on the runtime
flush path. Fix: `nfd/nand_blk.c` now routes all three flush sites through

```c
static void nand_persist_all(void){
    NAND_CacheFlush();        // cached pages → log blocks
    LML_FlushPageCache();     // LML page cache → NAND
    BMM_WriteBackAllMapTbl(); // mapping table → NAND   (the missing piece)
}
```

Applied by [scripts/patches/patch_nand_flush.py](../scripts/patches/patch_nand_flush.py).

## Fix 2 (pending): uninitialized mapping tables → partial read corruption

**Symptom:** the rootfs mounts (ext4 superblock + most data read fine) but a
specific file reads corrupt — `run-init: /sbin/init: Exec format error` → kernel
panic loop — and *which* file varies across flashes. It booted all the way to a
login shell once, proving the read path works when the map happens to come out
right.

**Root cause:** `NAND_Malloc` is `kmalloc(Size, GFP_KERNEL)` — non-zeroing — and
in `BMM_InitMapTblCache` (`lib/src/logic/mapping.c`) the per-zone `DataBlkTbl`
(`__SuperPhyBlkType_t[BLOCK_CNT_OF_ZONE]`) and `LogBlkTbl`
(`__LogBlkType_t[LOG_BLK_CNT_OF_ZONE]`) are allocated but **never memset**. Every
other table in this FTL is initialized to `0xff` (e.g. `PAGE_MAP_TBL`), because
`PhyBlkNum == 0xffff` is the "free/empty" marker. Left as raw `kmalloc` memory,
empty slots contain stale heap values — observed `0x5ffee8f0`, a leftover
DMA/physical address — which get used as physical block numbers (and fed into the
erase list, triggering `PHY_BlockErase` "beyond block of per chip count").

**Fix:** memset both tables to `0xff` immediately after allocation:

```c
DataBlkTbl = MALLOC(sizeof(struct __SuperPhyBlkType_t)*BLOCK_CNT_OF_ZONE);
MEMSET(DataBlkTbl, 0xff, sizeof(struct __SuperPhyBlkType_t)*BLOCK_CNT_OF_ZONE);
...
LogBlkTbl   = MALLOC(sizeof(struct __LogBlkType_t)*LOG_BLK_CNT_OF_ZONE);
MEMSET(LogBlkTbl, 0xff, sizeof(struct __LogBlkType_t)*LOG_BLK_CNT_OF_ZONE);
```

`0xff` (not `0x00`) is required: `0x0000` would mean "block 0", a valid block.
Filling `0xff` makes `PhyBlkNum`/`LogicBlkNum`/etc. all read `0xffff` = empty,
matching the FTL's convention. (Making `NAND_Malloc` zeroing would be wrong here —
it would set empties to block 0.)

## Other port caveats already handled

- `dma_map_single` uses `sunxi_nand_dev` (a real device), not NULL.
- DT binding: `compatible = "allwinner,sun7i-a20-nand-bsp"` on
  `/soc/nand-controller@1c03000`, `status = "okay"`; no pinctrl needed (boot1
  already muxed the pins).
- `nandloop` initramfs hook force-loads `sunxi_nand`, waits for `/dev/nand`, then
  `losetup -o 71303168 /dev/loop0 /dev/nand` for the rootfs.

## Abandoned path: self-built FDT U-Boot

Rebuilding the BSP U-Boot 2011.09 with FDT support (to avoid the appended-DTB
hack) hit a deep relocation/BSS bug in the `allwinner-zh` master fork that an
old toolchain (gcc 4.9.4) did not fix. The stock board u-boot is a binary-only
fork (`gf6a34d9`) with no matching source. Parked in favor of the appended-DTB
kernel, which works.
