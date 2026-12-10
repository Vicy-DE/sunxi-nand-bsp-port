#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# Write a sunxi v3 "softw311" MBR (Allwinner BSP NAND partition table) to a block
# device, byte-compatible with CT_NandBoot nand_part.inc v3_writembrs / mbr.c _get_mbr.
#
# Layout (little-endian, A20):
#   v3_MBR (1024 bytes), 4 copies at offsets 0,1024,2048,3072:
#     [0:4]  crc32  = zlib.crc32(mbr[4:1024])   (== BSP calc_crc32: init/xor 0xffffffff, poly EDB88320)
#     [4:8]  version = 0x00000100
#     [8:16] magic   = "softw311"
#     [16]   copy=0   [17] index=copy#   [18:20] PartCount(u16)
#     array[15] @20, each 64 bytes:
#       addrhi(0) addrlo(start_sec) lenhi(0) lenlo(len_sec)
#       classname[12]="DISK" name[12] user_type ro(0) res[16]
#
# Partitions are LBA-sector (512B) based, matching LML logical sectors == /dev/nand LBA.
import sys, struct, zlib

MBR_SIZE = 1024
MBR_COPIES = 4
MAX_PARTS = 15

def build_partition(name, start_sec, len_sec, user_type=0):
    name_b = name.encode()[:12].ljust(12, b'\0')
    cls_b  = b'DISK'.ljust(12, b'\0')
    return struct.pack('<IIII12s12sII16s',
        0,            # addrhi
        start_sec,    # addrlo
        0,            # lenhi
        len_sec,      # lenlo
        cls_b,        # classname[12]
        name_b,       # name[12]
        user_type,    # user_type
        0,            # ro
        b'\0'*16)     # res[16]

def build_mbr(parts, copy_index):
    # parts: list of (name, start_sec, len_sec, user_type)
    body = bytearray(MBR_SIZE)
    struct.pack_into('<I', body, 4, 0x00000100)          # version
    body[8:16] = b'softw311'
    body[16] = 0                                          # copy
    body[17] = copy_index & 0xff                          # index
    struct.pack_into('<H', body, 18, len(parts))         # PartCount
    off = 20
    for p in parts:
        pe = build_partition(*p)
        body[off:off+64] = pe
        off += 64
    crc = zlib.crc32(bytes(body[4:MBR_SIZE])) & 0xffffffff
    struct.pack_into('<I', body, 0, crc)
    return bytes(body)

def main():
    if len(sys.argv) < 3:
        sys.stderr.write(
            "usage: mkmbr.py <device> <name:start_sec:len_sec[:user_type]> ...\n"
            "  start_sec/len_sec are 512-byte LBA sectors.\n"
            "  e.g. mkmbr.py /dev/nand bootloader:32768:65536:0 rootfs:98304:0:0\n"
            "  (last partition len is recorded as-is; driver extends last to end-of-disk)\n")
        sys.exit(2)
    dev = sys.argv[1]
    parts = []
    for spec in sys.argv[2:]:
        f = spec.split(':')
        name = f[0]; start = int(f[1], 0); length = int(f[2], 0)
        ut = int(f[3], 0) if len(f) > 3 else 0
        parts.append((name, start, length, ut))
    if len(parts) > MAX_PARTS:
        sys.stderr.write("too many partitions (max 15)\n"); sys.exit(2)
    print("MBR plan (softw311 v3):")
    for n, s, l, u in parts:
        print(f"  {n:12s} start={s:>10} sec ({s*512/1048576:8.2f} MiB)  "
              f"len={l:>10} sec ({l*512/1048576:8.2f} MiB)  user_type={u}")
    blob = bytearray()
    for i in range(MBR_COPIES):
        blob += build_mbr(parts, i)
    with open(dev, 'r+b') as fh:
        fh.seek(0)
        fh.write(blob)
        fh.flush()
        import os
        os.fsync(fh.fileno())
    print(f"wrote {len(blob)} bytes ({MBR_COPIES} MBR copies) to {dev} at offset 0")

if __name__ == '__main__':
    main()
