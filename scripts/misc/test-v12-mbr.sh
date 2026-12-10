#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Verify the v0x12/13 FTL read/writes, then write a softw311 MBR through it.
set -e
DEV=/dev/nand
echo "=== /dev/nand: $(blockdev --getsize64 $DEV 2>/dev/null) bytes, $(blockdev --getsz $DEV 2>/dev/null) sectors ==="

echo "=== FTL write/read soak (4MB @ 1GiB offset, rootfs region) ==="
dd if=/dev/urandom of=/tmp/rnd bs=1M count=4 status=none
dd if=/tmp/rnd of=$DEV bs=1M seek=1024 count=4 conv=fsync status=none
echo 3 > /proc/sys/vm/drop_caches
dd if=$DEV of=/tmp/rnd2 bs=1M skip=1024 count=4 status=none
A=$(md5sum /tmp/rnd | cut -d" " -f1); B=$(md5sum /tmp/rnd2 | cut -d" " -f1)
echo "write-md5=$A read-md5=$B  $([ "$A" = "$B" ] && echo FTL-RW-OK || echo FTL-RW-FAIL)"

echo "=== write softw311 MBR (bootloader@32768 len64MiB, rootfs@163840 rest) ==="
SECTORS=$(blockdev --getsz $DEV)
ROOTLEN=$((SECTORS - 163840))
python3 /root/mkmbr.py $DEV bootloader:32768:131072:0 rootfs:163840:${ROOTLEN}:0
sync; echo 3 > /proc/sys/vm/drop_caches

echo "=== read back MBR (all 4 copies) ==="
python3 - <<'PY'
import zlib
d=open('/dev/nand','rb').read(4096)
for i in range(4):
    m=d[i*1024:(i+1)*1024]
    ok = (zlib.crc32(m[4:1024])&0xffffffff)==int.from_bytes(m[0:4],'little')
    print(f"copy{i}: magic={m[8:16]} crc_valid={ok}")
PY
echo "=== DONE - MBR written via v0x12/13 FTL ==="
