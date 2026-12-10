#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# Fix partial read-corruption: NAND_Malloc is plain kmalloc (non-zeroing), and
# BMM_InitMapTblCache allocates the per-zone DataBlkTbl/LogBlkTbl but never
# memsets them. Empty entries must read as the 0xffff "free" marker; left as raw
# kmalloc heap garbage they get used as physical block numbers -> wrong block ->
# corruption that varies per boot. Fill both tables with 0xff after allocation.
# (0xff, NOT 0x00: 0x0000 would mean "block 0", a valid block.)
import os
WORKDIR = os.environ.get("WORKDIR", os.path.expanduser("~"))
f = os.path.join(WORKDIR, "nand-port/sunxi-nand-v12/lib/src/logic/mapping.c")
data = open(f, encoding="utf-8", errors="surrogateescape").read()

if "memset uninitialized FTL tables" in data:
    print("already patched"); raise SystemExit(0)

anchor = (
    "            FREE(BLK_MAP_CACHE_POOL->BlkMapTblCachePool[i].DataBlkTbl,sizeof(struct __SuperPhyBlkType_t)*BLOCK_CNT_OF_ZONE);\n"
    "            return -ERR_MALLOC;\n"
    "        }\n")
assert anchor in data, "anchor (LogBlkTbl error path) not found"

ins = anchor + (
    "\n        /* memset uninitialized FTL tables: kmalloc does not zero, and empty\n"
    "         * entries must read as the 0xffff free-marker (not stale heap garbage,\n"
    "         * which would be used as a physical block number). 0xff, not 0x00. */\n"
    "        MEMSET((void *)BLK_MAP_CACHE_POOL->BlkMapTblCachePool[i].DataBlkTbl, 0xff, sizeof(struct __SuperPhyBlkType_t)*BLOCK_CNT_OF_ZONE);\n"
    "        MEMSET((void *)BLK_MAP_CACHE_POOL->BlkMapTblCachePool[i].LogBlkTbl,  0xff, sizeof(struct __LogBlkType_t)*LOG_BLK_CNT_OF_ZONE);\n")

data = data.replace(anchor, ins, 1)
open(f, "w", encoding="utf-8", errors="surrogateescape").write(data)
print("memset patch applied")
