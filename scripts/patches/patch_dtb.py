#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# Patch the decompiled Cubietruck DTS: give the ARM generic timer a clock-frequency
# (BSP bootloader never sets CNTFRQ) and add a /memory node (mainline leaves it to the
# bootloader, which our non-FDT u-boot can't populate in an appended DTB).
s = open("/tmp/ct.dts").read()
assert 'arm,armv7-timer' in s, "no armv7-timer node"
assert 'memory@40000000' not in s, "memory already present"

s = s.replace('compatible = "arm,armv7-timer";',
              'compatible = "arm,armv7-timer";\n\t\tclock-frequency = <24000000>;', 1)

s = s.replace('/ {',
              '/ {\n\tmemory@40000000 {\n\t\tdevice_type = "memory";\n\t\treg = <0x40000000 0x80000000>;\n\t};', 1)

open("/tmp/ct-fixed.dts", "w").write(s)
print("DTS patched: +clock-frequency(24MHz), +memory(2GB)")
