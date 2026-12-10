# Research report: current Debian from raw NAND on the Cubietruck (A20, H27UCG8T2ATR-BC)

*Literature research: 21 sources consulted; 25 key claims cross-checked (24 confirmed, 1 refuted).*

## Bottom line

**Booting from NAND is solved. Putting the rootfs on this NAND is the part that's documented as unreliable.**

- ✅ **Boot chain (SPL + U-Boot + kernel) from raw NAND is achievable and BROM-compatible.** The A20 boot ROM natively supports an **8192-byte page / 40-bit-per-1024-byte ECC** profile that *exactly* matches the H27UCG8T2ATR-BC — which is why every stock Cubietruck already boots its Allwinner `boot0` from this chip.
- ❌ **The Debian *rootfs* on raw MLC NAND (UBIFS) is the weak link.** Mainline's `sunxi_nand` driver works in U-Boot's SPL but **fails under Linux on A20 MLC** with bad-block-table erase errors (`error 5`, `nand_scan_tail -28 / ENOSPC`). This is a structural **MLC paired-page / OOB-space** problem the upstream maintainer (Brezillon) calls "not reliable enough" — which is why **mainline ships NO NAND node in the Cubietruck DTS at all.**
- 🎯 **Recommended: HYBRID** — boot SPL+U-Boot+kernel from NAND, keep the **rootfs on SD/USB** (reliable). Full rootfs-on-NAND is only achievable with *accepted* unreliability.

### One key correction to our earlier work
The broken U-Boot **runtime** `nand` command (the `initr_dm`/`sunxi_nfc_rst` halt we hit) **does not block booting from NAND**. The boot path doesn't use the runtime driver — the U-Boot build produces a special **`sunxi-spl-with-ecc.bin`** (ECC'd + randomized + page-split by `tools/sunxi-spl-image-builder.c`) that the BROM reads directly. The *writing* of NAND, though, must be done **from a running Linux** (since the A20 runtime `nand` write is broken).

---

## The verified facts

### Boot stage (works)
- The BROM reads NAND in a "weird pattern, at most 4 kB per page," so the boot SPL must be the **specially generated `sunxi-spl-with-ecc.bin`** (HW-ECC + LFSR randomizer + page-split baked in) — *not* the plain `spl/sunxi-spl.bin` used for FEL/SD. `CONFIG_MTD_RAW_NAND=y` triggers its generation. *(README.nand, linux-sunxi/NAND — 3-0)*
- Documented on-NAND layout: **SPL at offset 0**, **backup at 0x400000 (4 MiB)**, **main U-Boot at 0x800000 (8 MiB)**. *(README.nand — 3-0)*
- The A20 BROM probes page 0, then retries at pages 0x40/0x80/0xC0…0x1C0, and its config set includes **8192 B / 40 b / 1024 B** — matching the chip's kernel `nand_ids` entry `NAND_ECC_INFO(40, SZ_1K)`, 8K page, 640 OOB. *(linux-sunxi/NAND, kernel nand_ids — 2-1)*
- A real modern-mainline SPL-NAND-on-A20 effort exists: **`mod-audio/u-boot-sunxi-mainline`** (v2020.01-rc4 branch, "Mainline + NAND Allwinner A20 u-boot"). *Caveat: it targets a Micron **SLC**, proving the path builds, not that it works on this MLC.* *(GitHub — 3-0)*
- **Refuted (0-3):** the claim that the randomizer uses irreconcilable BROM-vs-normal settings forming a hard barrier — the image builder handles it.

### Rootfs stage (the blocker)
- Mainline `sunxi_nand` **fails under Linux on A20 MLC**: `MEMERASE64 … error 5`, `nand_bbt: error while erasing BBT block -5`, `No space left to write bad block table`, `nand_scan_tail failed: -28`. Disabling on-flash-BBT lets partitions mount but write/erase still fail. *(bbrezillon/linux-sunxi issue #3, linux-mtd — 3-0)*
- **Mainline Cubietruck DTS has zero NAND** — `nfc@1c03000` exists only in `sun7i-a20.dtsi` as `status="disabled"`; the board never enables it. A deliberate maintainer decision because MLC NAND + UBI/UBIFS is "not reliable enough." *(bootlin elixir v4.19, linux-sunxi — 3-0)*
- The chip is confirmed **MLC** — 64 Gbit, 8192+640 page, 2 MiB+160 KiB block, 4180 blocks — and the MLC designation is the root cause. *(datasheet, linux-sunxi/NAND — 3-0)*

### Known-working NAND device-tree (if you enable it anyway)
Brezillon's 2014 patch + Armbian's `sun7i-a20-nand.dts` overlay:
- `status="okay"`, pins `nand_pins_a` (PC0–PC16 data), `nand_cs0_pins_a` (PC4), `nand_rb0_pins_a` (PC6).
- `nand@0`: `nand-ecc-mode="hw"`, `nand-ecc-strength=<40>`, `nand-ecc-step-size=<1024>`, `allwinner,rb=<0>`, `nand-on-flash-bbt`; partitions SPL / SPL.backup / U-Boot / U-Boot.backup / env / rootfs.
- *(This DT is correct — it just doesn't make the Linux driver reliable on MLC.)* *(patchwork Brezillon v3 9/9, Armbian overlay — 3-0)*

### UBIFS rootfs tooling (standard; medium is the problem, not the tooling)
- Two-step: `mkfs.ubifs` → `ubinize` (cfg: `mode=ubi, vol_type=dynamic, vol_flags=autoresize`) → `ubiformat -f rootfs.ubi /dev/mtdX`.
- Read the **5 geometry numbers from `mtdinfo -u`** on the running board; for this chip: `-m 8192`, `-p 2MiB`, compute `-e` (= PEB − UBI overhead), derive sub-page. **Don't use the 2048-page FAQ example numbers.**
- Kernel: UBIFS compiled **in** (not a module); cmdline `ubi.mtd=<N> root=ubi0:rootfs rootfstype=ubifs` (N is the rootfs MTD index, likely >0). *(linux-mtd FAQ, kernel docs, TI/AMD SDKs — 3-0)*

---

## Recommended end-to-end path

**The smart move: boot Debian 13 from SD first, then empirically settle the open question on *current* kernel 6.x.**

1. **Boot current Debian from SD** (Armbian Trixie, already downloaded) → gives a running system with the mature kernel `sunxi_nand` driver and `mtd-utils`.
2. **Enable NAND in the running kernel** (Armbian `sun7i-a20-nand` overlay) and **empirically test** whether MLC NAND survives on kernel 6.x — the strongest negative evidence is from **2017 / kernel 4.13** and was **never re-verified on 6.x** (the report's #1 open question). `ubiformat` + a UBIFS write/erase soak test answers it directly.
3. **If NAND rootfs survives the soak test** → build the full **SPL-NAND boot** (`sunxi-spl-with-ecc.bin`, `CONFIG_SPL_NAND_SUPPORT` + `CONFIG_NAND_SUNXI` + `CONFIG_SYS_NAND_U_BOOT_OFFS=0x800000`) and flash SPL@0 / backup@0x400000 / U-Boot@0x800000 **from the running Linux**, kernel + UBIFS rootfs in later MTD partitions → **everything on NAND** (the original goal).
4. **If it fails (BBT/ENOSPC)** → **hybrid**: SPL+U-Boot+kernel on NAND, **rootfs on SD/USB** — robust and still "boots from the board."

---

## Open questions the research couldn't close
1. Does `sunxi_nand` on **kernel 6.x** still fail the same way (BBT erase / ENOSPC) on **this exact 8 GB Hynix MLC**, or have MTD changes / RAM-BBT workarounds made a read-mostly Debian rootfs usable? ← **we can answer this empirically from the SD-booted system.**
2. The **exact** partition/offset layout + computed `mkfs.ubifs`/`ubinize` numbers (real `-e` from `mtdinfo -u`, sub-page, max-LEB) and the rootfs **MTD index** for `ubi.mtd=`.
3. A **reproduced** mainline-U-Boot SPL-NAND boot on a Cubietruck with **this Hynix MLC** specifically (vs. the SLC mod-audio result).
4. If MLC-NAND rootfs is unreliable: best fallback — kernel+initramfs from NAND then pivot root to USB/SD, or keep Allwinner `boot0` to chainload — and whether Armbian `nand-sata-install` still works against a trixie rootfs.

## Caveats
- **Version gap:** the negative MLC evidence is 2017-era (kernel 4.13). The structural limit persists in mainline MTD, but is **unverified on 6.x against this chip** — the single biggest uncertainty (and the reason step 2 is an actual test, not an assumption).
- **Chip specificity:** positive boot-stage results came from *different* A20 NAND chips (Micron SLC and a 4 GB Micron MLC), not the exact H27UCG8T2ATR-BC.

## Primary sources
- U-Boot `board/sunxi/README.nand` — https://github.com/u-boot/u-boot/blob/master/board/sunxi/README.nand
- linux-sunxi NAND — https://linux-sunxi.org/NAND · Mainline NAND Howto — https://linux-sunxi.org/Mainline_NAND_Howto
- Brezillon MLC failure tracker — https://github.com/bbrezillon/linux-sunxi/issues/3
- Brezillon "enable NAND on cubietruck" patch — https://patchwork.kernel.org/project/linux-arm-kernel/patch/1394647664-8258-10-git-send-email-b.brezillon.dev@gmail.com/
- Armbian `sun7i-a20-nand.dts` overlay — https://github.com/armbian/sunxi-DT-overlays/blob/master/sun7i-a20/sun7i-a20-nand.dts
- mod-audio mainline+NAND A20 U-Boot — https://github.com/mod-audio/u-boot-sunxi-mainline
- Cubietruck DTS (no NAND) — https://elixir.bootlin.com/linux/v4.19.121/source/arch/arm/boot/dts/sun7i-a20-cubietruck.dts
- linux-mtd UBIFS FAQ — http://www.linux-mtd.infradead.org/faq/ubifs.html · kernel UBIFS docs — https://docs.kernel.org/filesystems/ubifs.html
- Armbian "fix U-Boot sunxi NAND SPL" — https://forum.armbian.com/topic/24341-armbian-build-pr-fix-u-boot-sunxi-nand-spl/
