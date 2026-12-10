# Porting the Allwinner BSP NAND driver (A20) from Linux 3.4 → 6.x

Source extracted to `~/nand-port/nand_sun7i-3.4-orig/` (from `allwinner-zh/linux-3.4-sunxi/modules/nand/nand_sun7i`).
**36 files, 22,585 LOC.**

## The key finding: the kernel-API surface is tiny and concentrated

The driver is cleanly split into a huge **OSAL-isolated algorithm core** and a thin **kernel-facing glue**. Almost nothing in the 22k LOC touches kernel APIs directly:

| Layer | LOC | Kernel-API exposure | Port effort |
|------|-----|---------------------|-------------|
| `lib/src/physic` (PHY: NFC regs, **HW ECC + randomizer**) | 3,473 | only via OSAL `NAND_*` | ~none |
| `lib/src/logic` (the **FTL**: mapping, wear-level, bad-block, read-reclaim) | 5,746 | only via OSAL | ~none |
| `lib/src/format` | 3,693 | only via OSAL | ~none |
| `lib/src/nfc` | 1,918 | only via OSAL | ~none |
| `lib/src/scan` (`nand_id.c` Hynix tables) | 1,052 | only via OSAL | ~none |
| **`nfd/nand_osal_for_linux.c`** (HW abstraction) | **628** | clk/DMA/IRQ/iomem | **rewrite** |
| **`nfd/nand_blk.c`** (block device glue) | **1,475** | block layer | **rewrite (blk-mq)** |

**~15,900 LOC (70%) is pure algorithm that ports as-is.** Only **~2,100 LOC (9%), in two files,** carries the entire kernel-version burden. The deprecated-API scan confirms it — every legacy block call (`blk_init_queue`, `alloc_disk`, `add_disk`, `blk_fetch_request`, `blk_end_request`×4, `register_blkdev`×4, `->queuedata`) lives **only in `nand_blk.c`**.

## Port plan

### 1. `nand_osal_for_linux.c` — reimplement ~29 `NAND_*` primitives for 6.x
This is also where we *fix the very bug that killed mainline U-Boot* (NAND clock never set up).
- **Clock** (`NAND_ClkRequest/ClkEnable/SetClk/GetClk`) → common clock framework: `devm_clk_get`, `clk_prepare_enable`, `clk_set_rate` on the `ahb`+`mod` clocks from DT.
- **MMIO** (`NAND_IORemap/GetIOBaseAddr`) → `devm_platform_ioremap_resource`.
- **DMA** (`NAND_RequestDMA/DMAConfigStart/WaitDmaFinish/DMASingleMap`) → `dmaengine` (`dma_request_chan`, `dmaengine_prep_slave_single`) + `dma_map_single`.
- **IRQ / Ready-Busy** (`NAND_*RbInt/WaitRbReady`) → `devm_request_irq` + `wait_event_timeout`.
- **Mem** (`NAND_Malloc/Free/Memcpy/Memset/Print`) → `kmalloc/kfree/memcpy/memset/dev_*`. (trivial)

### 2. `nand_blk.c` — rewrite block registration to **blk-mq**
- `register_blkdev` (keep) + `blk_mq_alloc_disk` (replaces `alloc_disk`+`blk_init_queue`), a `blk_mq_ops.queue_rq` that translates each request into the existing FTL `LML_Read/LML_Write` calls, `blk_mq_end_request` (replaces `blk_end_request`). A kthread/workqueue drains the queue (the FTL is synchronous).

### 3. Trivial mechanical fixes
`<asm/uaccess.h>` → `<linux/uaccess.h>` (×2); `init_MUTEX` → `sema_init`; modern `module_init`/`platform_driver` registration; `class_create` owner-arg drop.

### 4. Make it a DT platform driver
Bind to `nfc@1c03000`; pull `reg`, `clocks`, `interrupts`, pinctrl, and `nand-ecc-strength=<40>/step=<1024>` from the device tree (params already known). Partition map → the FTL `mbr.c` / a DT `partitions` node.

### 5. Build
Out-of-tree module (`Kbuild`) against the target ARM kernel headers. **Recommended target: mainline 6.12 LTS** (matches Debian trixie's kernel line and is a stable long-lived base).

## Reality check
This is a real multi-session engineering effort — but a *tractable* one: 91% of the code is untouched, the hard part is two files (~2.1k LOC) plus a DT binding and a compile-fix loop. The payoff is the **only** driver that reliably tames this MLC chip, running on a current kernel → current Debian **and** reliable rootfs-on-NAND, the goal both prior reports said you couldn't otherwise have at once.

## Risks / unknowns
- The OSAL DMA/IRQ glue assumes A20 NFC specifics that the BSP hid; mapping to dmaengine may need the A20 DMA (`sun4i-dma`) driver semantics.
- `nand_blk.c`'s ioctl/partition handling (`copy_to_user`, sunxi-MBR) needs care under blk-mq.
- Licensing: GPLv2 (Allwinner headers) → fine for a GPL module.
- The FTL on-NAND format is the BSP's own; a driver port preserves read/write compatibility with BSP-written NAND, but a *fresh* format is cleaner.

## Next concrete milestone
Fetch + configure a **mainline 6.12 ARM** kernel build tree, scaffold the out-of-tree module (Kbuild + compat header + trivial fixes), then start the `nand_osal_for_linux.c` rewrite and drive the compile-fix loop.
