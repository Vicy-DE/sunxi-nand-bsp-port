# Research report: the original out-of-box NAND image & its BSP source

*Literature research: 28 sources consulted; 25 key claims cross-checked (24 confirmed, 1 refuted).*

## The one insight that changes everything

**The legacy Allwinner BSP doesn't expose NAND as raw MTD — it presents a normal block device `/dev/nandb` via its own in-kernel Flash Translation Layer (FTL).** That FTL implements HW-ECC, the randomizer, wear-leveling, bad-block management and read-reclaim *inside the kernel driver*, so userspace just sees an ordinary block device you put **ext4** on.

This is exactly why the BSP stack drives this **MLC** chip reliably while mainline doesn't: mainline gives you raw MTD and asks UBI/UBIFS to cope with MLC paired-page/OOB problems (which it can't, per the first report). The BSP hides all of that behind the FTL.

**The catch:** that FTL only exists in the **Linux 3.4 BSP kernel**. So the trade is stark:

| Path | NAND reliability on this MLC | Kernel | Current Debian userland? |
|------|------------------------------|--------|--------------------------|
| **BSP 3.4 + FTL** (`/dev/nandb` ext4) | ✅ works (vendor FTL) | ❌ ancient (3.4, 2012) | ⚠️ hard — trixie systemd/glibc want a modern kernel |
| **Mainline + raw MTD + UBIFS** | ❌ flaky on MLC | ✅ current (6.x) | ✅ yes |
| **Hybrid: boot from NAND, rootfs on SD/USB** | ✅ (rootfs off NAND) | ✅ current | ✅ yes |

You essentially cannot have *both* "current Debian userland" *and* "reliable rootfs on this MLC NAND" at once — the reliable-NAND driver is welded to a 2012 kernel.

---

## 1. What actually shipped

- **Factory out-of-box NAND = Android 4.2** — `ct-nand-v1.01-20140109.img` (recommended `…20140214`), flashed via **LiveSuit/PhoenixSuit** in FEL mode. *(cubieboard docs — 3-0)*
- **Official stock *Linux* NAND image = Cubieboard Lubuntu 12.10 desktop** `lubuntu-desktop-nand.img` (v1.00 build 20131026, later v1.02), on the **linux-sunxi 3.4** BSP kernel. **Note: it was Lubuntu (Ubuntu-derived), not a Debian-7 image.** *(cubieboard docs, linux-sunxi wiki — 3-0)*
- **Closest Debian-7 "wheezy" NAND option = Cubian** (community), installed via **SD-then-nand-install** (`sudo cubian-nandinstall`), not a prebuilt LiveSuit `.img`. *(Cubian wiki — 3-0)*
- NAND layout as seen by the OS: emulated block device **major 93 `/dev/nand`** → **`/dev/nanda`** (boot: `script.bin`, `uEnv.txt`, `uImage`) + **`/dev/nandb`** (rootfs). *(cubieboard docs, linux-sunxi — 3-0)*
- ⚠️ **Downloads are likely dead:** `cubieboard.org` / `dl.cubieboard.org` now serve self-signed/invalid TLS; treat the `.img` URLs as documentary, not live. The **source repos on GitHub are alive.**

## 2. The NAND driver source (open!)
- **`linux-sunxi/linux-sunxi` branch `sunxi-3.4`, `drivers/block/sunxi_nand/`** — open GPLv2 C, no blobs in that dir. Layered under `src/`:
  - `physic/` — `nand_phy.c`, `nand_simple_r.c`, `nand_simple_w.c`: NFC registers, **HW ECC**, **randomizer seed** (`_cal_random_seed`), read-retry.
  - `logic/` — `mapping.c`, `wear_levelling.c`, `bad_manage.c`, `read_reclaim.c`, `merge.c`, `mbr.c`: the **FTL** + bad-block mgmt + the sunxi "MBR" partition table.
  - `scan/nand_id.c` — NAND ID tables (Hynix/Samsung/Toshiba/Micron).
  - `nfd/` — the block-device glue (what creates `/dev/nand*`).
- **`allwinner-zh/linux-3.4-sunxi`, `modules/nand/nand_sun7i/`** — the per-SoC A20 mirror (open-sourced 2015-04-10). *(GitHub trees, verified live — 3-0)*
- ⚠️ Caveats: a closed `libnand-sun7i` blob historically shipped in the **bootloader** (`u-boot-2011.09/nand_sunxi/sun7i/`), and `nand_sun7i/lib` bundles some prebuilt `.a` archives — so "fully open" holds for the PHY+FTL C trees, not unconditionally for the whole historical stack.

## 3. The bootloader source
- **`allwinner-zh/bootloader`**: `basic_loader/` (boot0 / eGON first stage; `make_a20` builds A20 boot0+fes1) + `u-boot-2011.09/` (boot1).
- **boot0 loads boot1 from NAND raw**, outside the FTL: `basic_loader/boot0/load_Boot1_from_nand/load_Boot1_from_nand.c` scans a fixed reserved low-block range `BOOT1_START_BLK_NUM..BOOT1_LAST_BLK_NUM`, skips bad blocks, validates the **eGON.BT0** magic, reads single- or multi-block images + checksum.
- **DRAM training params live in the eGON.BT0 header** (`boot0_file_head_t.prvt_head.dram_para[32]` → `init_DRAM()`). *(allwinner-zh/bootloader source — 3-0)*

## 4. Partition format & tooling
- The **sunxi "MBR"** is written/read by **`sunxi-tools nand-part`** (`nand-part.c`, `nand-part-a20.h`; Debian packages it as `sunxi-nand-part`). Partitions originate from **`sys_config.fex`** (`cubietruck.fex`) `[nand_para]` / partition entries.

## 5. Unpacking an out-of-box `.img`
Tools to crack a LiveSuit/PhoenixSuit image and extract `boot0`, `boot1`/u-boot, `uImage`, `sys_config.fex`, rootfs:
- **`apritzel/sunxi-fw`**, **`Ithamar/awutils`** (`awimage`), and **imgRePacker** (XDA).
- ⚠️ The exact unpack workflow + `.img` container layout were **not fully evidenced** in this pass (flagged open question) — verify against those tools' READMEs when we actually do it.

## 6. Practical reuse — repos to clone today
```
git clone -b sunxi-3.4 https://github.com/linux-sunxi/linux-sunxi      # BSP kernel + drivers/block/sunxi_nand
git clone https://github.com/allwinner-zh/linux-3.4-sunxi              # modules/nand/nand_sun7i (A20)
git clone https://github.com/allwinner-zh/bootloader                   # boot0 (basic_loader) + u-boot-2011.09 (boot1)
git clone https://github.com/linux-sunxi/sunxi-tools                   # nand-part, sunxi-fel
```
All three Allwinner/sunxi GitHub repos were verified **live** mid-2026.

**Reuse verdict:** putting a *modern Debian rootfs* (ext4) on `/dev/nandb` under the **BSP 3.4 kernel** is technically plausible (it's just a block device) and **no source documents anyone having done it** — because the wall is **kernel age**: Debian 13's systemd/glibc expect a far newer kernel than 3.4. Realistic shapes:
- **(a)** BSP 3.4 kernel + an **older/sysvinit-or-elogind** Debian userland that tolerates 3.4 (closest to "works", least "current").
- **(b)** Port the BSP NAND FTL to a modern kernel — large, bespoke effort.
- **(c)** Accept the first report's **hybrid**: current Debian + mainline 6.x kernel, **boot from NAND, rootfs on SD/USB**.

## Open questions
1. Exact `BOOT1_START_BLK_NUM`/`LAST` values and the reserved boot region on *this* 8 GB Hynix MLC part.
2. The precise `.img` unpack workflow (`sunxi-fw`/`awimage`/imgRePacker) and on-disk container layout.
3. Has anyone run a modern Debian userland on the BSP 3.4 kernel via `/dev/nandb`, and what breaks (systemd vs 3.4, glibc, module ABI)?
4. The exact `sys_config.fex [nand_para]` / sunxi-MBR format, and whether `nand-part` can re-lay-out the partitions this image writes.

## Key sources
- BSP NAND driver: https://github.com/linux-sunxi/linux-sunxi/tree/sunxi-3.4/drivers/block/sunxi_nand · https://github.com/allwinner-zh/linux-3.4-sunxi/tree/master/modules/nand
- Open-source release announce (2015-04-10): https://groups.google.com/g/linux-sunxi/c/n9tUU286oPU
- Bootloader: https://github.com/allwinner-zh/bootloader · boot0 NAND load: …/blob/master/basic_loader/boot0/load_Boot1_from_nand/load_Boot1_from_nand.c · eGON header: …/Boot0_C_part.c, …/u-boot-2011.09/include/private_boot0.h
- Stock images (documentary): http://docs.cubieboard.org/tutorials/ct1/installation/cb3_lubuntu-12.10-desktop_nand_installation_v1.00 · https://linux-sunxi.org/A20-Cubieboard/Nand_Images_(Lubuntu) · Android: …/cb3_a20-install_nand_boot_android_for_cubietruck
- Cubian SD-then-NAND: https://github.com/cubieplayer/Cubian/wiki/Install-Cubian
- Partition tooling: https://github.com/linux-sunxi/sunxi-tools/blob/master/nand-part.c · https://manpages.debian.org/bookworm/sunxi-tools/sunxi-nand-part.1
- Unpack tools: https://github.com/apritzel/sunxi-fw · https://github.com/Ithamar/awutils
- eGON / boot process: https://linux-sunxi.org/EGON · https://linux-sunxi.org/Boot_Process
