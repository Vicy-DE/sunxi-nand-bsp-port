#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
. "$(dirname "$0")/../env.sh"
DST=$WORKDIR/nand-port/sunxi-nand-6x
cd "$DST" || exit 1

mkdir -p compat-6x/mach compat-6x/plat
cat > compat-6x/mach/platform.h <<'EOF'
#ifndef __COMPAT_MACH_PLATFORM_H__
#define __COMPAT_MACH_PLATFORM_H__
#include <linux/types.h>
/* NFC register block base; set at driver probe via devm_platform_ioremap_resource() */
extern void __iomem *sunxi_nand_io_base;
#define SW_VA_NANDFLASHC_IO_BASE   ((unsigned long)(uintptr_t)sunxi_nand_io_base)
#endif
EOF

# ensure compat dir is on the include path
grep -q 'compat-6x' Kbuild || echo 'ccflags-y += -I$(src)/compat-6x' >> Kbuild

echo "== keep-going compile =="
make clean >/dev/null 2>&1
make -k > build.log 2>&1
echo "make exit: $?"

echo
echo "== per-file compile result =="
ok=0; fail=0
for f in $(grep -oE '(nfd|nfc|src/[a-z]+)/[a-z_0-9]+\.o' Kbuild | sort -u); do
  if [ -f "${f%.o}.o" ]; then echo "  OK    $f"; ok=$((ok+1)); else echo "  FAIL  $f"; fail=$((fail+1)); fi
done
echo "  --> $ok ok / $fail fail"

echo
echo "== unique missing headers =="
grep -hoE 'fatal error: [^:]+: No such file' build.log | sort -u
echo
echo "== top error symbols =="
grep -E ': error:' build.log | sed -E 's/.*error: //' | sort | uniq -c | sort -rn | head -25
