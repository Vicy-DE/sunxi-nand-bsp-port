#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
DST=$WORKDIR/nand-port/sunxi-nand-6x
cd "$DST" || exit 1

cat > Kbuild <<'EOF'
obj-m += sunxi_nand.o
sunxi_nand-y := nfd/nand_blk.o nfd/dma_for_nand.o nfd/int_for_nand.o \
  src/format/nand_format.o \
  src/logic/bad_manage.o src/logic/logic_ctl.o src/logic/mapping.o src/logic/mapping_base.o \
  src/logic/merge.o src/logic/read_reclaim.o src/logic/wear_levelling.o src/logic/logic_cache.o \
  src/scan/nand_scan.o src/scan/nand_id.o \
  src/physic/nand_phy.o src/physic/nand_simple_r.o src/physic/nand_simple_w.o \
  nfc/nfc_r.o nfc/nfc_w.o
ccflags-y += -I$(src)/include -I$(src)/src/include -I$(src)/nfd -I$(src)/nfc
EOF

cat > Makefile <<'EOF'
KDIR ?= $(HOME)/kernel/linux-6.12
PWD := $(shell pwd)
all:
	$(MAKE) -C $(KDIR) M=$(PWD) ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- modules
clean:
	$(MAKE) -C $(KDIR) M=$(PWD) ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- clean
EOF

echo "== FIRST COMPILE ATTEMPT (capturing error surface) =="
make > build.log 2>&1
echo "make exit: $?"
echo
echo "---- missing headers (fatal) ----"
grep -hoE "fatal error: [^:]+: No such file" build.log | sort | uniq -c | sort -rn | head -30
echo
echo "---- first compile errors ----"
grep -E "error:" build.log | head -25
echo
echo "---- totals ----"
echo "fatal-missing-header lines: $(grep -c 'No such file' build.log)"
echo "error: lines: $(grep -c 'error:' build.log)"
echo "first file that failed: $(grep -m1 -E '\.c:[0-9]+:[0-9]+: (error|fatal)' build.log | cut -d: -f1)"
