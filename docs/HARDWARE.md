# Hardware & flashing setup

## The target

- **Board:** Cubietruck (CubieTech), Allwinner **A20** (sun7i), dual-core Cortex-A7.
- **NAND:** SK Hynix **H27UCG8T2ATR**, 8 GB MLC, raw (no on-board FTL controller —
  the SoC does the FTL in software via the BSP). No eMMC on this board.
- **RAM:** 2 GB DDR3.
- **Storage goal:** root filesystem on the raw NAND, fully SD-free.

## The flashing host (why a Raspberry Pi)

Allwinner FEL flashing goes FEL → FES → FED, and the USB device **re-enumerates**
mid-sequence. Through WSL2 + usbipd that re-attach is flaky and the flash aborts.
So flashing is driven from a **native-armhf Linux host**: here a Raspberry Pi
(an FLSUN 3D-printer Pi, Debian 13 trixie, kernel 6.1 armv7l) running the BSP
`bootfix`/`livesuit`-style tool natively.

```
Cubietruck FEL (micro-USB OTG) ───USB──→ Raspberry Pi (runs bootfix)
Cubietruck UART0 ──3.3V USB-serial──→ PC COM21 (console @ 115200)
PC ──ssh──→ Pi   (orchestration)
```

Check the board is in FEL from the Pi:

```
lsusb | grep 1f3a      # → 1f3a:efe8  Allwinner sunxi SoC OTG in FEL/flashing mode
```

Flash (chip-erasing, writes MBR + all partitions via FED):

```
./bootfix -i "bootloader 2048 0" "rootfs 0 0"
```

## Serial console

3.3 V USB-serial on UART0, **115200 8N1**, exposed as **COM21** on the PC. The
`scripts/serial/*.ps1` helpers capture the log, spam SPACE to break into U-Boot
(`bootdelay=1`), feed command files, or drive a logged-in shell.

> ⚠️ Use a **3.3 V** adapter. The A20 UART is not 5 V tolerant.

## Planned: GPIO-driven FEL/reset automation

To kill the ~40-min manual power-cycle-into-FEL loop, drive the Cubietruck's
**FEL** and **RESET** lines from Pi GPIOs.

**The concern is voltage, not current.** Both are high-impedance logic lines (a
button against a pull-up); "pressing" sinks only the pull-up current
(`3.3V / 10kΩ ≈ 0.3 mA`), far under the Pi's ~16 mA/pin. **No microcontroller is
needed for current.**

The real risk: the Pi GPIO is 3.3 V and **not 5 V tolerant**. So:

1. **Measure idle voltage** of each line to GND, board powered.
2. **If ≤ 3.3 V:** connect directly via a 330 Ω–1 kΩ series resistor and drive as
   **open-drain / button emulation** — GPIO = output-LOW to assert, GPIO = input
   (hi-Z) to release. **Never drive HIGH** (avoids back-powering / contention).
3. **If 5 V (or for safety):** use a low-side switch per line — **2N7000** MOSFET
   (or 2N3904 NPN + base resistor): Pi GPIO → gate/base, line → drain/collector,
   source/emitter → GND. The Pi never sees the line voltage. A **PC817
   optocoupler** also works (adds isolation) but is unnecessary since grounds are
   already shared.
4. **Common ground** between Pi and Cubietruck (the FEL USB cable already ties
   them; add a dedicated GND jumper for the GPIO signals too).
5. **FEL sequence:** assert FEL → pulse RESET low ~100 ms and release → wait
   ~300–500 ms → release FEL (FEL must be held across the reset edge).

## NAND partition map (softw311 v3 MBR)

```
sector 0       : MBR (magic "softw311", 4 copies, CRC32)
sector 8192    : bootloader  (size 131072)   ← boot FAT: uImage, uInitrd, boot.scr, ...
sector 139264  : rootfs      (ext4)          ← losetup loop0 @ 139264*512 = 71303168
sector ...     : UDISK
```
