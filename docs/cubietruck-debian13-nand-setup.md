# Cubietruck → Debian 13 (trixie) booting fully from onboard NAND

A staged build-and-flash workflow, written for the reference setup below.

> **Reference setup**
> | Item | Choice |
> |------|--------|
> | Board | Cubietruck / Cubieboard 3 — Allwinner **A20** (2× Cortex‑A7), 2 GB DDR3 |
> | Onboard storage | **Raw NAND, SK Hynix 8 GB** (MLC) — *not* eMMC, *not* the managed TSD variant |
> | Goal | **Everything on onboard flash**: U‑Boot SPL **+** kernel **+** Debian rootfs all on NAND |
> | Build host | **WSL2 / Debian** on a Windows 11 PC (a user with sudo rights) |
> | Console | 3.3 V USB‑TTL serial adapter on hand ✔ |
> | Target OS | Debian **13 "trixie"** (current stable, kernel 6.12 LTS) |

---

## 0. Read this first — the honest reality

The Cubietruck has **no eMMC**. Cubietech's design supports NAND, microSD (TF) and the TSD variant only. Yours is the **raw NAND (SK Hynix)** part, which is **MLC**, and mainline Linux's sunxi NAND support has historically been weak for MLC ("never worked well with mainline, particularly on the Cubietruck"). Two consequences:

1. **A custom kernel is mandatory** — Debian's stock `linux-image-armmp` boots the A20 fine over SD/SATA/USB/Ethernet but does **not** enable a working NAND controller, and the mainline A20 device tree leaves the NAND node disabled. *That* is the "kernel mod": turn on the `MTD_NAND_SUNXI` driver **and** add/enable the `nfc` device‑tree node describing your chip's ECC geometry.
2. **There is brick risk.** Writing the NAND boot area replaces Allwinner's `boot0` and can make the existing NAND unreadable. This is why **the serial console + FEL recovery (Stage 2) is set up before we touch NAND** — FEL is your undo button.

This is an **iterate-until-it-works** procedure, not a clean one‑shot. Expect to repeat Stages 6–7 a few times while tuning ECC strength and partition offsets.

> **Fallback in your back pocket:** if the raw NAND keeps fighting the ECC, the community-standard A20 layout is *SPL+kernel on NAND, rootfs on a SATA SSD* — far more reliable. You chose full-onboard, so that's what this doc targets, but keep it in mind if Stage 6 stalls.

### The boot chain we're building

```
A20 BROM  →  SPL (sunxi-spl, NAND format)  →  U-Boot proper  →  kernel + DTB  →  Debian rootfs
   │              │ NAND @ 0x0                   │ NAND @ 0x802000   │ NAND "kernel" mtd   │ NAND "rootfs" mtd
   │              │                              │                   │                     │  → UBI → UBIFS
   └ if NAND boot fails, BROM falls through to FEL (USB-OTG) ← recovery
```

> **Why UBIFS, not ext4, for the rootfs?** Raw NAND needs a flash-aware filesystem (wear leveling, bad-block management). The rootfs lives in a **UBI** volume formatted **UBIFS** — you cannot just `dd` an ext4 image onto raw NAND.

---

## 1. WSL2 Debian + USB passthrough

### 1a. Install Debian under WSL2 (Windows PowerShell, as Admin)

```powershell
wsl --install -d Debian
wsl --set-default-version 2
# launch it and create your user (with sudo rights)
```

### 1b. Get the serial adapter and the FEL device into WSL with usbipd-win

WSL2 can't see USB directly — bridge it with [usbipd-win](https://github.com/dorssel/usbipd-win). Run in an **Admin PowerShell**:

```powershell
winget install --interactive --exact dorssel.usbipd-win   # one time
usbipd list                                                # find the BUSID of your CP2102/FT232/CH340 (and later the OTG device)
usbipd bind   --busid <BUSID>                              # one time per device
usbipd attach --wsl --busid <BUSID>                        # re-run after each replug
```

Inside WSL the adapter appears as `/dev/ttyUSB0`. Notes: keep WSL networking in **mirrored** mode, and allow **TCP 3240** through the Windows firewall if attach fails.

### 1c. Serial console

Wire the adapter to the Cubietruck **UART0** header (GND, TX→RX, RX→TX — **3.3 V, never 5 V**). Then:

```bash
sudo apt install -y picocom
picocom -b 115200 /dev/ttyUSB0          # 115200 8N1, the A20 console default
```

---

## 2. Toolchain, packages, and the FEL safety net

### 2a. Install everything in one shot (WSL Debian)

```bash
sudo apt update
sudo apt install -y \
  git build-essential bc bison flex libssl-dev kmod \
  gcc-arm-linux-gnueabihf \
  u-boot-tools device-tree-compiler \
  swig python3-dev python3-setuptools libgnutls28-dev \
  sunxi-tools \
  debootstrap qemu-user-static binfmt-support \
  parted dosfstools mtd-utils

export ARCH=arm
export CROSS_COMPILE=arm-linux-gnueabihf-
```

`sunxi-tools` gives you `sunxi-fel` (FEL/USB boot) and `sunxi-nand-part`. `mtd-utils` gives `mkfs.ubifs` / `ubinize` for the rootfs.

### 2b. Prove FEL works *before* you risk the NAND

Hold the **FEL button** while powering the board over the **USB‑OTG** port (and `usbipd attach` that OTG device into WSL). Then:

```bash
sunxi-fel ver                 # should print the SoC id (A20 = 0x1651)
sunxi-fel uart0-helloworld    # prints "hello" on your serial console — confirms console + FEL together
```

If `sunxi-fel ver` responds, you can always recover a bad NAND flash. Don't proceed past here until it does.

---

## 3. Build U-Boot (with NAND SPL)

```bash
git clone --depth 1 https://github.com/u-boot/u-boot
cd u-boot
make Cubietruck_defconfig
```

Enable the NAND SPL bits with `make menuconfig` (or `./scripts/config`). The essentials:

```
CONFIG_NAND_SUNXI=y
CONFIG_SPL_NAND_SUPPORT=y
CONFIG_CMD_NAND=y
CONFIG_CMD_UBI=y
CONFIG_CMD_UBIFS=y
CONFIG_SYS_NAND_U_BOOT_OFFS=0x802000     # where SPL looks for U-Boot proper in NAND
CONFIG_ENV_IS_IN_NAND=y
```

Then build:

```bash
make -j"$(nproc)"
```

Artifacts you need:
- `spl/sunxi-spl.bin` — the SPL
- `u-boot.bin` / `u-boot.img` — U‑Boot proper
- `u-boot-sunxi-with-spl.bin` — combined (used for FEL boot)

> **Read this before flashing NAND:** the exact NAND write commands and offsets are version-specific and documented in **`board/sunxi/README.nand`** in this same U-Boot tree. The BROM reads at most **4 kB per NAND page** for the boot area, so the SPL is written in a special layout — let the running U-Boot's `nand` commands handle it (Stage 6) rather than `dd`-ing raw. There is also a `Cubietruck_felconfig` target if you want a FEL-only U-Boot for testing.

---

## 4. The kernel mod — sunxi NAND driver + device-tree node

### 4a. Get the kernel and base config

```bash
git clone --depth 1 -b linux-6.12.y \
  https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git linux
cd linux
make sunxi_defconfig
```

### 4b. Turn on the NAND/MTD stack (the driver half of the mod)

```bash
./scripts/config -e MTD \
                 -e MTD_RAW_NAND \
                 -e MTD_NAND_SUNXI \
                 -e MTD_BLOCK \
                 -e MTD_UBI \
                 -e UBIFS_FS \
                 -e MTD_UBI_BLOCK
make olddefconfig
```

### 4c. Add the NAND controller node (the device-tree half of the mod)

In recent kernels the board DTS lives at:

```
arch/arm/boot/dts/allwinner/sun7i-a20-cubietruck.dts
```

The A20 `.dtsi` ships the `nfc` controller **disabled**. Append a board override that enables it and describes your SK Hynix chip. Use Armbian's known-good values as the starting point (copy from [`armbian/sunxi-DT-overlays/.../sun7i-a20-nand.dts`](https://github.com/armbian/sunxi-DT-overlays/blob/master/sun7i-a20/sun7i-a20-nand.dts)):

```dts
&nfc {
    pinctrl-names = "default";
    pinctrl-0 = <&nand_pins_a &nand_cs0_pins_a &nand_rb0_pins_a>;
    status = "okay";

    nand@0 {
        reg = <0>;
        allwinner,rb = <0>;
        nand-ecc-mode = "hw";
        nand-ecc-strength = <40>;     /* tune to your chip — see note */
        nand-ecc-step-size = <1024>;
        nand-on-flash-bbt;

        /* MTD partition map — must match U-Boot's mtdparts (Stage 6) */
        partitions {
            compatible = "fixed-partitions";
            #address-cells = <1>;
            #size-cells = <1>;

            partition@0       { label = "boot0";   reg = <0x00000000 0x00400000>; };  /* SPL (BROM) */
            partition@400000  { label = "uboot";   reg = <0x00400000 0x00400000>; };
            partition@800000  { label = "ubootenv";reg = <0x00800000 0x00200000>; };
            partition@a00000  { label = "kernel";  reg = <0x00a00000 0x01000000>; };  /* zImage + DTB */
            partition@1a00000 { label = "rootfs";  reg = <0x01a00000 0x00000000>; };  /* rest → UBI */
        };
    };
};
```

> **The single most important tuning knob is `nand-ecc-strength` / `nand-ecc-step-size`** — they must match the SK Hynix chip's ECC requirement, or you'll get uncorrectable‑ECC errors and a non‑booting rootfs. Read the chip ID first (Stage 6, `nand info` in U-Boot, or `dmesg | grep -i nand` once the driver loads) and cross-check against the [linux-sunxi Mainline NAND Howto](https://linux-sunxi.org/Mainline_NAND_Howto). `40 bits / 1024 bytes` is the common A20 value but verify.
>
> If `&nfc` doesn't resolve, the controller node isn't in your `sun7i-a20.dtsi` yet — add it (`nfc: nand-controller@1c03000 { ... }`, clocks/resets/pinctrl) per the upstream patch *"ARM: dts: sun7i: Add NFC node to Allwinner A20 SoC"*.

### 4d. Build

```bash
make -j"$(nproc)" zImage dtbs modules
```

Outputs: `arch/arm/boot/zImage`, `arch/arm/boot/dts/allwinner/sun7i-a20-cubietruck.dtb`, plus modules to install into the rootfs in Stage 5.

---

## 5. Build the Debian 13 (trixie) armhf rootfs

`qemu-user-static` + `binfmt-support` let you bootstrap and chroot into an ARM rootfs from x86 WSL.

```bash
mkdir -p ~/ct/rootfs && cd ~/ct
sudo debootstrap --arch=armhf --foreign trixie rootfs http://deb.debian.org/debian
sudo cp /usr/bin/qemu-arm-static rootfs/usr/bin/
sudo chroot rootfs /debootstrap/debootstrap --second-stage
```

Then configure the system inside the chroot:

```bash
sudo chroot rootfs /bin/bash
# --- inside the ARM chroot ---
echo cubietruck > /etc/hostname
passwd                                  # set a root password

# serial console login on the A20 UART
systemctl enable serial-getty@ttyS0.service

# apt sources for trixie
cat > /etc/apt/sources.list <<'EOF'
deb http://deb.debian.org/debian trixie main contrib non-free-firmware
deb http://deb.debian.org/debian trixie-updates main contrib non-free-firmware
deb http://security.debian.org/debian-security trixie-security main contrib non-free-firmware
EOF
apt update
apt install -y ifupdown udev openssh-server   # plus whatever you want

# root filesystem entry for UBIFS (rootfs comes from kernel cmdline ubi.mtd)
cat > /etc/fstab <<'EOF'
ubi0:rootfs   /   ubifs   defaults   0   1
EOF
exit
# --- back in WSL ---
```

Install the kernel modules you built in Stage 4 into the rootfs:

```bash
cd ~/linux
sudo make ARCH=arm INSTALL_MOD_PATH=~/ct/rootfs modules_install
sudo cp arch/arm/boot/zImage arch/arm/boot/dts/allwinner/sun7i-a20-cubietruck.dtb ~/ct/rootfs/boot/
```

### Pack the rootfs as UBIFS

Sizes depend on your NAND geometry (page/erase-block size — read it in Stage 6). Example for a typical A20 NAND (2 KB page, 128 KB erase block, ~8 KB sub-page… **confirm yours**):

```bash
# LEB size = block - 2*page; -c = max LEBs (size the rootfs volume to your "rootfs" mtd)
sudo mkfs.ubifs -q -m 2048 -e 126976 -c 2048 -d ~/ct/rootfs -o rootfs.ubifs

cat > ubinize.cfg <<'EOF'
[rootfs]
mode=ubi
image=rootfs.ubifs
vol_id=0
vol_type=dynamic
vol_name=rootfs
vol_flags=autoresize
EOF

sudo ubinize -o rootfs.ubi -m 2048 -p 128KiB -s 2048 ubinize.cfg
```

You now have `rootfs.ubi` to write to the NAND "rootfs" partition.

---

## 6. Flash the NAND from the PC over the USB cable (FEL → RAM U-Boot → `nand write`)

This whole stage runs over **one micro-USB cable on the OTG port** — no microSD, no Ethernet/TFTP. The principle:

> `sunxi-fel` (BROM USB protocol) can't program the A20's parallel NAND directly — it only does memory read/write/exec. So we use it as a **transport**: it runs the SPL (which initialises DRAM), comes *back* to FEL, drops all our images straight into DRAM, then launches U-Boot. The **on-target U-Boot's NAND driver** does the actual write, because only it knows the BROM ECC/randomizer layout for the boot area. (For why the other USB tools don't fit, see the appendix.)

### 6a. One command: boot RAM U-Boot **and** push every payload into DRAM

Board in FEL mode (hold **FEL button**, power on via **OTG USB**, then `usbipd attach --wsl` that device). Then, from `~/u-boot`:

```bash
cd ~/u-boot
sunxi-fel -v -p \
  uboot u-boot-sunxi-with-spl.bin \
  write 0x52000000 spl/sunxi-spl.bin \
  write 0x52100000 u-boot.bin \
  write 0x46000000 ~/linux/arch/arm/boot/zImage \
  write 0x49000000 ~/linux/arch/arm/boot/dts/allwinner/sun7i-a20-cubietruck.dtb \
  write 0x50000000 ~/ct/rootfs.ubi
```

How this works (and the gotchas):
- The `uboot` command is special — `sunxi-fel` defers launching U-Boot until *after* all the `write` commands run. Its SPL inits DRAM and returns to FEL first, so the `write`s land in real DRAM. That's why you can stage big blobs.
- **Avoid address 0x4A000000** — that's U-Boot's own load/text base on sunxi; don't park a payload there. The addresses above keep clear of it and of U-Boot's relocation region at the top of RAM.
- `rootfs.ubi` must fit in DRAM below the relocation zone (you have 2 GB). If it's too big, flash it in chunks (repeat `nand write` with an offset) or fall back to TFTP for that one file.
- Note each file's **byte size** (`ls -l spl/sunxi-spl.bin u-boot.bin ~/linux/arch/arm/boot/zImage ... ~/ct/rootfs.ubi`) — you'll pass them as `<size>` below, rounded **up** to a whole NAND page.

### 6b. At the `=>` prompt, read the chip, then commit

You should now be at the `=>` U-Boot prompt **on the serial console**. Confirm geometry and feed it back into Stages 4c/5 if it differs from your assumptions:

```
=> nand info        # page size, erase size, OOB layout
=> nand scrub       # CAUTION: full erase incl. bad-block table — only when committed
```

### 6c. Write each region from the DRAM copies

**Confirm the exact command names/offsets against `board/sunxi/README.nand` in your U-Boot tree** — the boot area uses a dedicated, ECC-special write path that differs across U-Boot versions:

```
# 1) SPL/boot0 into the BROM boot area  (from 0x52000000)
=> nand write.boot0 0x52000000 ...      # exact subcommand varies by version; see README.nand

# 2) U-Boot proper at 0x802000  (matches CONFIG_SYS_NAND_U_BOOT_OFFS, from 0x52100000)
=> nand erase 0x800000 0x200000
=> nand write 0x52100000 0x800000 <uboot_size>

# 3) kernel + dtb into the "kernel" mtd  (from 0x46000000 / 0x49000000)
=> nand erase 0xa00000 0x1000000
=> nand write 0x46000000 0xa00000 <zImage_size>
=> nand write 0x49000000 0x1a00000 <dtb_size>     # (or co-locate per your layout)

# 4) rootfs UBI image into the "rootfs" mtd  (from 0x50000000)
=> nand erase 0x1c00000 <rootfs_size>
=> nand write 0x50000000 0x1c00000 <rootfs_size>
```

(Offsets here are illustrative — keep them identical to the partition map in Stage 4c and the `mtdparts` below.)

### Set the U-Boot environment + boot command (stored in NAND)

```
=> setenv mtdparts 'mtdparts=sunxi-nand.0:4m(boot0),4m(uboot),2m(ubootenv),16m(kernel),-(rootfs)'
=> setenv bootargs 'console=ttyS0,115200 ubi.mtd=rootfs root=ubi0:rootfs rootfstype=ubifs rw'
=> setenv bootcmd 'nand read 0x46000000 0xa00000 0x800000; nand read 0x49000000 <dtb_off> <dtb_sz>; bootz 0x46000000 - 0x49000000'
=> saveenv
```

(Adjust load addresses/offsets to your layout. `mtdparts` here must mirror the DTS partition map from Stage 4c.)

---

## 7. First real boot & finalize

1. Power off, **release FEL**, boot normally. Watch the serial console: BROM → SPL → U‑Boot → kernel → `serial-getty` login.
2. Log in as `root`. Verify:
   ```bash
   cat /proc/mtd            # your partitions
   dmesg | grep -i -E 'nand|ubi|ecc'   # no uncorrectable-ECC spam = ECC tuned right
   ubinfo -a
   df -h /                  # rootfs autoresized to fill the UBI volume
   uname -a                 # 6.12.x, armv7l
   ```
3. If you see ECC errors → revisit `nand-ecc-strength`/`step-size` in Stage 4c, rebuild kernel, re-flash kernel + (regenerated) UBIFS.
4. Bring up networking, `apt full-upgrade`, install your services. Done — Debian 13 running entirely from onboard NAND.

---

## Recovery / unbrick

As long as the board enters FEL (FEL button + OTG power), nothing is permanent:

```bash
sunxi-fel ver                                   # confirm FEL
sunxi-fel -v uboot ~/u-boot/u-boot-sunxi-with-spl.bin   # RAM U-Boot
# then: nand scrub / re-flash from Stage 6
```

Keep a microSD with a working U-Boot + the Debian armhf installer as a second recovery route.

---

## Appendix — the three ways to flash NAND from the PC over USB

All three use the A20's **FEL** BootROM mode (hold FEL button + power via the OTG micro-USB). They differ in what they can write and what image format they need.

| Method | Host | What it writes | Fits mainline Debian on **raw** A20 NAND? |
|--------|------|----------------|-------------------------------------------|
| **`sunxi-fel` + RAM U-Boot** (Stage 6) | Linux/WSL | Transports images into DRAM; on-target U-Boot does the `nand write` | ✅ **Yes — this is your path.** Fully USB-cable driven, works with your custom kernel + UBIFS rootfs. |
| **PhoenixSuit** (Win) / **LiveSuit** (Linux/Mac) | GUI | Writes a complete `.img` to NAND automatically over USB | ⚠️ Only accepts an **Allwinner-format LiveSuit image** (BSP/Android stack). You'd have to repack your mainline kernel + rootfs with the Allwinner `dragon`/imgRePacker tools — extra format layer, not worth it here. Easiest button, wrong image. |
| **`xfel`** | Linux/Win/Mac | `spinand`/`spinor` direct flash | ❌ **No.** `xfel` programs **SPI** NAND/NOR (D1, F1C100s…). Your Cubietruck has **parallel** NAND on the A20 NFC — `xfel` can't touch it (it can still do FEL memory ops on A20, just not flash this NAND). |

**Bottom line:** for what you're building, `sunxi-fel` (Stage 6) is the correct and only clean USB-cable route. Reach for PhoenixSuit only if you ever decide to flash a stock Allwinner BSP/Android image instead.

> Windows-native note: PhoenixSuit runs directly on Windows (install the bundled `UsbDriver`/Zadig driver when prompted) — no WSL needed. `sunxi-fel`, by contrast, runs in your WSL Debian and reaches the OTG device via `usbipd attach --wsl` (Stage 1b).

---

## References

- USB/FEL flashing tools — [FEL/USBBoot](https://linux-sunxi.org/FEL/USBBoot), [FEL overview](https://linux-sunxi.org/FEL), [sunxi-fel manpage](https://manpages.ubuntu.com/manpages/noble/man1/sunxi-fel.1.html), [PhoenixSuit/LiveSuit images](https://linux-sunxi.org/LiveSuit_images), [xfel (xboot/xfel)](https://github.com/xboot/xfel), [Cubieboard NAND-flash-Android howto](http://docs.cubieboard.org/tutorials/ct1/installation/cb3_a20-install_nand_boot_android_for_cubietruck)

- Cubietech Cubietruck (specs, NAND/TSD, no eMMC) — [linux-sunxi.org/Cubietruck](https://linux-sunxi.org/Cubietruck), [CubieBoard3 product page](http://www.cubietech.com/product-detail/cubieboard3/)
- Mainline NAND status & ECC details — [Mainline NAND Howto](https://linux-sunxi.org/Mainline_NAND_Howto), [NAND](https://linux-sunxi.org/NAND), [MLC NAND problems](https://github.com/bbrezillon/linux-sunxi/issues/3)
- A20 NAND device-tree — [Armbian sun7i-a20-nand.dts](https://github.com/armbian/sunxi-DT-overlays/blob/master/sun7i-a20/sun7i-a20-nand.dts), upstream "Add NFC node to A20" ([patchwork](https://lore.kernel.org/patchwork/patch/688689/)), sunxi NAND driver ([LWN](https://lwn.net/Articles/590393/))
- FEL & NAND flashing — [FEL/USBBoot](https://linux-sunxi.org/FEL/USBBoot), [NAND flashing on Cubietruck via FEL](https://linux-sunxi.narkive.com/vq9bi2vg/nand-flashing-support-for-cubietruck-using-fel-and-u-boot), [sunxi-fel manpage](https://manpages.ubuntu.com/manpages/noble/man1/sunxi-fel.1.html), U-Boot `board/sunxi/README.nand`
- Mainline Debian / U-Boot on sunxi — [Mainline Debian HowTo](https://linux-sunxi.org/Mainline_Debian_HowTo), [Debian Wiki: InstallingDebianOn/Allwinner](https://wiki.debian.org/InstallingDebianOn/Allwinner), [U-Boot sunxi docs](https://docs.u-boot.org/en/stable/board/allwinner/sunxi.html)
- Debian 13 "trixie" (current stable, kernel 6.12) — [release info](https://www.debian.org/releases/stable/), [linux-image-armmp in trixie](https://packages.debian.org/trixie/kernel/linux-image-armmp)
- WSL2 USB passthrough — [usbipd-win](https://github.com/dorssel/usbipd-win), [Microsoft: Connect USB devices to WSL](https://learn.microsoft.com/en-us/windows/wsl/connect-usb)
