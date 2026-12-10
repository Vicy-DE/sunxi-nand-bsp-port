#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# Display driver disabled (trimmed); standby.c references drv_disp_standby for its
# module table. Provide a no-op stub so it links (standby/suspend unused headless).
# Read/write in binary because the file has GBK (non-UTF-8) comment bytes.
import os
WORKDIR = os.environ.get("WORKDIR", os.path.expanduser("~"))
f = os.path.join(WORKDIR, "bsp-src/bootloader/u-boot-2011.09/board/sunxi/sun7i/standby/standby.c")
data = open(f, "rb").read()
stub = (b"\n/* trimmed: display disabled; stub so standby module links (headless) */\n"
        b"int drv_disp_standby(unsigned int cmd, void *pArg) { (void)cmd; (void)pArg; return 0; }\n")
if b"trimmed: display disabled; stub" not in data:
    open(f, "ab").write(stub)
    print("stub appended to standby.c")
else:
    print("stub already present")
