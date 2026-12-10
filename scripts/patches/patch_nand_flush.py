#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# Fix write-persistence: the driver's flush/remove call NAND_CacheFlush() which only
# flushes the write cache to log blocks but never writes back the FTL mapping table,
# so writes are lost on reboot. Make flush also LML_FlushPageCache() +
# BMM_WriteBackAllMapTbl() (the persist sequence LML_Exit uses).
import os
WORKDIR = os.environ.get("WORKDIR", os.path.expanduser("~"))
f = os.path.join(WORKDIR, "nand-port/sunxi-nand-v12/nfd/nand_blk.c")
data = open(f, "rb").read()

if b"nand_persist_all" in data:
    print("already patched"); raise SystemExit(0)

# 1) point the 3 call sites (FLUSH + remove paths) at the new helper
n = data.count(b"NAND_CacheFlush();")
data = data.replace(b"NAND_CacheFlush();", b"nand_persist_all();")
print("call sites redirected:", n)

# 2) add the extern + helper right after the NAND_CacheFlush extern (defined before use)
old = b"extern __s32 NAND_CacheFlush(void);"
assert old in data, "NAND_CacheFlush extern not found"
new = (b"extern __s32 NAND_CacheFlush(void);\n"
       b"extern __s32 BMM_WriteBackAllMapTbl(void);\n"
       b"static void nand_persist_all(void){ NAND_CacheFlush(); LML_FlushPageCache(); BMM_WriteBackAllMapTbl(); }")
data = data.replace(old, new, 1)

open(f, "wb").write(data)
print("flush-persist patch applied")
