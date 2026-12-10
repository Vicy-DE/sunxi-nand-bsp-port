# Connecting the Cubietruck

Short hardware-hookup guide: a serial console (to watch/control boot) and the USB-OTG cable (to flash over FEL). Do **Part A** while your WSL/build is still running, then wire it up.

---

## Part A — Prep while the setup builds

Gather and get ready (no board contact yet):

- [ ] **3.3 V USB-TTL serial adapter** (CP2102 / CH340 / FT232). Make sure it's switched to **3.3 V**, not 5 V.
- [ ] **Jumper wires** — note the Cubietruck console header is **2.0 mm pitch** (not the usual 2.54 mm). You may need a 2.0 mm cable or fine Dupont leads that fit.
- [ ] **Micro-USB cable** for the board's OTG port (PC → board).
- [ ] **5 V / ≥2 A barrel-jack power supply** — recommended for stable power (the OTG port can power the board for FEL, but a real PSU is safer).
- [ ] **Windows drivers:** plug the USB-TTL adapter into the PC once and confirm a `COMx` appears (install CP210x/CH340 driver if not). Install `usbipd-win` for the OTG device (see main guide, Stage 1b).
- [ ] **Pick your terminal:** simplest split is **PuTTY/serial on Windows** for the console (always on, no `usbipd` juggling) **+** `sunxi-fel` in **WSL** for the OTG device. 115200 8N1.

> ⚠️ **Two rules that save hardware:** adapter at **3.3 V**, and **never connect the adapter's VCC/3.3 V wire** to the board. Only GND/TX/RX.

---

## Part B — Wire the serial console (UART0)

The **UART0** header is behind the **full-size USB sockets**, a 4-pin 2.0 mm header marked: `TX · RX · NC · GND`.

Cross over TX↔RX:

| USB-TTL adapter | wire to | Cubietruck UART0 |
|-----------------|:-------:|------------------|
| **GND**         |   →     | **GND**          |
| **RXD**         |   →     | **TX**           |
| **TXD**         |   →     | **RX**           |
| VCC / 3.3 V     |   ✗     | *leave unconnected* |

Open the terminal at **115200 8N1**:

```text
Windows (this board = COM21):  PuTTY → Serial, COM21, 115200, flow control None
                               or:  plink -serial COM21 -sercfg 115200,8,n,1,N
WSL (after usbipd attach):     picocom -b 115200 /dev/ttyUSB0
```

---

## Part C — Connect for FEL flashing (USB-OTG)

1. **Power off** the board.
2. Plug the **micro-USB** from the PC into the board's **OTG port**.
3. **Press and hold the `FEL` button** (next to the full-size USB ports, right side).
4. Apply power (barrel jack, or the OTG cable) while holding FEL; release after ~2 s.
5. Hand the device to WSL and check (Admin PowerShell + WSL):

```powershell
usbipd list                       # find the new BUSID
usbipd bind   --busid <BUSID>
usbipd attach --wsl --busid <BUSID>
```
```bash
sunxi-fel ver                     # success = prints SoC id 0x1651 (A20)
```

---

## Quick check

- **FEL works:** `sunxi-fel ver` → `... soc=00001651(A20) ...`
- **Console works:** when the board boots *normally* (FEL not held), the serial terminal shows BROM → U-Boot → kernel messages.

If both respond, you're wired correctly — continue with flashing (main guide, Stage 6).

---

### Sources
- [Debian Wiki: InstallingDebianOn/Cubietruck](https://wiki.debian.org/InstallingDebianOn/Cubietruck) (UART0 = TX·RX·NC·GND, behind USB, 3.3 V)
- [linux-sunxi: Cubietruck](https://linux-sunxi.org/Cubietech_Cubietruck) and [FEL](https://linux-sunxi.org/FEL) (FEL button by the USB ports)
- [CubieBoard Docs: boot from USB-OTG](http://docs.cubieboard.org/tutorials/ct1/development/booting_from_usb_otg_port)
