#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
import re, sys

import os
WORKDIR = os.environ.get("WORKDIR", os.path.expanduser("~"))
f = os.path.join(WORKDIR, "bsp-src/bootloader/u-boot-2011.09/include/configs/sun7i.h")
s = open(f).read()
orig = s

# 1) drop the android bootcmd line inside EXTRA_ENV_SETTINGS (avoid a duplicate bootcmd)
s = re.sub(r".*bootcmd=run setargs_nand boot_normal.*\n", "", s)

# 2) replace CONFIG_BOOTCOMMAND with a self-contained FAT + FDT boot
new_lines = [
    r'#define CONFIG_BOOTCOMMAND \\',
    '\t"setenv fdt_high 0xffffffff; setenv initrd_high 0xffffffff; " \\\\',
    '\t"fatload nand 0 0x46000000 uImage; " \\\\',
    '\t"fatload nand 0 0x49000000 merged.dtb; " \\\\',
    '\t"fatload nand 0 0x4b000000 uInitrd; " \\\\',
    '\t"setenv bootargs console=ttyS0,115200 root=/dev/nand2 rootfstype=ext4 rootwait panic=10 loglevel=8; " \\\\',
    '\t"bootm 0x46000000 0x4b000000 0x49000000"',
]
# build the literal C text (one backslash at each continued EOL)
new = "\n".join(l.replace("\\\\", "\\") for l in new_lines)

pat = r'#define CONFIG_BOOTCOMMAND\s+"nand read 50000000 boot;boota 50000000"'
s2 = re.sub(pat, lambda m: new, s)
if s2 == s:
    print("ERROR: CONFIG_BOOTCOMMAND pattern not found", file=sys.stderr); sys.exit(1)
s = s2

# 3) add FDT defines just before the final #endif
fdt = (
    "\n/* --- mainline-NAND: device tree (FDT) support for bootm --- */\n"
    "#define CONFIG_OF_LIBFDT\n"
    "#define CONFIG_CMD_FDT\n"
    "#ifndef CONFIG_LMB\n#define CONFIG_LMB\n#endif\n"
    "#ifndef CONFIG_SYS_BOOTMAPSZ\n#define CONFIG_SYS_BOOTMAPSZ (256 << 20)\n#endif\n\n"
)
if "#endif /* __CONFIG_H */" not in s:
    print("ERROR: final #endif not found", file=sys.stderr); sys.exit(1)
s = s.replace("#endif /* __CONFIG_H */", fdt + "#endif /* __CONFIG_H */")

open(f, "w").write(s)
print("edits applied OK; file now %d bytes (was %d)" % (len(s), len(orig)))
