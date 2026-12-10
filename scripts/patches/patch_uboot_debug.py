#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# (1) Hardcode 2GB DRAM (spare_head dram_para misread as 512MB due to boot1<->uboot
#     struct mismatch).  (2) Add bisect prints in board_init_r to locate the post-env hang.
# Binary-safe (files contain GBK comment bytes).
import os
WORKDIR = os.environ.get("WORKDIR", os.path.expanduser("~"))
UB = os.path.join(WORKDIR, "bsp-src/bootloader/u-boot-2011.09/")

def patch(path, repls):
    data = open(path, "rb").read()
    for old, new in repls:
        if old not in data:
            print("WARN not found:", path, repr(old[:50]))
        else:
            data = data.replace(old, new, 1)
    open(path, "wb").write(data)

# DRAM: force 2GB
patch(UB + "board/sunxi/sun7i/sun7iw1.c", [
    (b"gd->ram_size = (addr[10] & 0xffff) * 1024 * 1024;",
     b"gd->ram_size = 0x80000000; /* trimmed: hardcode 2GB Cubietruck */"),
])

# board_init_r bisect prints
patch(UB + "arch/arm/lib/board.c", [
    (b"env_relocate();",      b"env_relocate(); puts(\"DBG1-postenv\\n\");"),
    (b"stdio_init();",        b"stdio_init(); puts(\"DBG2-poststdio\\n\");"),
    (b"console_init_r();",    b"console_init_r(); puts(\"DBG3-postconsole\\n\");"),
])
print("patched (dram 2GB + bisect prints)")
