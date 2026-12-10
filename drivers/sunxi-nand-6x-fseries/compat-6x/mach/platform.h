/* SPDX-License-Identifier: GPL-2.0-or-later */
#ifndef __COMPAT_MACH_PLATFORM_H__
#define __COMPAT_MACH_PLATFORM_H__
#include <linux/types.h>
/* NFC register block base; set at driver probe via devm_platform_ioremap_resource() */
extern void __iomem *sunxi_nand_io_base;
#define SW_VA_NANDFLASHC_IO_BASE   ((unsigned long)(uintptr_t)sunxi_nand_io_base)
#endif
