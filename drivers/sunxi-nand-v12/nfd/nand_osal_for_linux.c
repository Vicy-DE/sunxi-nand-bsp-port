// SPDX-License-Identifier: GPL-2.0-only
/*
 * nand_osal_for_linux.c  -  Allwinner BSP NAND OS-abstraction layer (v0x12)
 * Ported from the 3.4 BSP to mainline 6.x.  (C) 2013 Allwinner, GPLv2.
 *
 *   clk_get(NULL, CLK_*)        -> DT common clock framework (devm_clk_get on the probe dev)
 *   sw_dma_request/enqueue/...  -> dmaengine (dma_request_chan "rxtx" + prep_slave_single)
 *   dma_map_single(NULL,...)    -> dma_map_single(sunxi_nand_dev, ...)
 *   NAND_IORemap -> static 0xf1c03000 -> the devm_platform_ioremap_resource() base
 *   script.bin (PIO/storage)    -> DT pinctrl (auto) / return 0
 *
 * The RB-interrupt logic is unchanged (it only pokes the NFC via the core nfc layer).
 */

#include <linux/kernel.h>
#include <linux/slab.h>
#include <linux/module.h>
#include <linux/clk.h>
#include <linux/interrupt.h>
#include <linux/delay.h>
#include <linux/dma-mapping.h>
#include <linux/dmaengine.h>
#include <linux/completion.h>
#include <linux/wait.h>
#include <linux/sched.h>
#include <linux/io.h>
#include <linux/err.h>
#include "nand_lib.h"

/* set by the platform driver in nand_blk.c probe() */
extern struct device   *sunxi_nand_dev;
extern void __iomem    *sunxi_nand_io_base;

#define NFC_FIFO_PHYS   0x01c03030      /* NFC_REG_o_IO_DATA, peripheral side of DMA */
#define NAND_DMA_TIMEOUT_MS 20000

/* ----------------------------- clocks ----------------------------- */
static struct clk *ahb_nand_clk;
static struct clk *mod_nand_clk;

int NAND_ClkRequest(void)
{
	ahb_nand_clk = devm_clk_get(sunxi_nand_dev, "ahb");
	if (IS_ERR_OR_NULL(ahb_nand_clk))
		return -1;
	mod_nand_clk = devm_clk_get(sunxi_nand_dev, "mod");
	if (IS_ERR_OR_NULL(mod_nand_clk))
		return -1;
	clk_prepare_enable(ahb_nand_clk);
	clk_prepare_enable(mod_nand_clk);
	return 0;
}

void NAND_ClkRelease(void)
{
	if (mod_nand_clk) clk_disable_unprepare(mod_nand_clk);
	if (ahb_nand_clk) clk_disable_unprepare(ahb_nand_clk);
}

int  NAND_AHBEnable(void)  { return clk_prepare_enable(ahb_nand_clk); }
int  NAND_ClkEnable(void)  { return clk_prepare_enable(mod_nand_clk); }
void NAND_AHBDisable(void) { clk_disable_unprepare(ahb_nand_clk); }
void NAND_ClkDisable(void) { clk_disable_unprepare(mod_nand_clk); }

int NAND_SetClk(unsigned int nand_clk)
{
	return clk_set_rate(mod_nand_clk, (unsigned long)nand_clk * 2000000UL);
}

int NAND_GetClk(void)
{
	return clk_get_rate(mod_nand_clk) / 2000000;
}

/* ----------------------------- DMA (dmaengine) ----------------------------- */
static struct dma_chan   *nand_dma_chan;
static struct completion  nand_dma_done;
static dma_addr_t         nand_dma_map;
static unsigned int       nand_dma_len;
static int                nand_dma_rw;     /* 0 read, 1 write */

static void nand_dma_callback(void *param)
{
	complete(&nand_dma_done);
}

void *NAND_RequestDMA(void)
{
	if (!sunxi_nand_dev)
		return NULL;
	init_completion(&nand_dma_done);
	nand_dma_chan = dma_request_chan(sunxi_nand_dev, "rxtx");
	if (IS_ERR(nand_dma_chan)) {
		printk("[NAND DMA] dma_request_chan(rxtx) failed: %ld\n", PTR_ERR(nand_dma_chan));
		nand_dma_chan = NULL;
		return NULL;
	}
	return (void *)nand_dma_chan;
}

int NAND_ReleaseDMA(void)
{
	if (nand_dma_chan) {
		dma_release_channel(nand_dma_chan);
		nand_dma_chan = NULL;
	}
	return 0;
}

int NAND_QueryDmaStat(void) { return 0; }

/* rw==0: NAND->mem (read), rw==1: mem->NAND (write); buff_addr is a kernel virt addr */
void NAND_DMAConfigStart(int rw, unsigned int buff_addr, int len)
{
	struct dma_slave_config cfg;
	struct dma_async_tx_descriptor *desc;
	enum dma_transfer_direction dir;

	if (!nand_dma_chan)
		return;

	memset(&cfg, 0, sizeof(cfg));
	cfg.src_addr_width = DMA_SLAVE_BUSWIDTH_4_BYTES;
	cfg.dst_addr_width = DMA_SLAVE_BUSWIDTH_4_BYTES;
	cfg.src_maxburst   = 4;
	cfg.dst_maxburst   = 4;

	nand_dma_rw  = rw;
	nand_dma_len = len;

	if (rw == 0) {                          /* read: NAND -> memory */
		dir = DMA_DEV_TO_MEM;
		cfg.direction = DMA_DEV_TO_MEM;
		cfg.src_addr  = NFC_FIFO_PHYS;
		nand_dma_map = dma_map_single(sunxi_nand_dev, (void *)(uintptr_t)buff_addr,
					      len, DMA_FROM_DEVICE);
	} else {                                /* write: memory -> NAND */
		dir = DMA_MEM_TO_DEV;
		cfg.direction = DMA_MEM_TO_DEV;
		cfg.dst_addr  = NFC_FIFO_PHYS;
		nand_dma_map = dma_map_single(sunxi_nand_dev, (void *)(uintptr_t)buff_addr,
					      len, DMA_TO_DEVICE);
	}

	if (dmaengine_slave_config(nand_dma_chan, &cfg)) {
		printk("[NAND DMA] slave_config fail\n");
		return;
	}
	desc = dmaengine_prep_slave_single(nand_dma_chan, nand_dma_map, len, dir,
					   DMA_PREP_INTERRUPT | DMA_CTRL_ACK);
	if (!desc) {
		printk("[NAND DMA] prep_slave_single fail\n");
		return;
	}
	reinit_completion(&nand_dma_done);
	desc->callback = nand_dma_callback;
	desc->callback_param = NULL;
	dmaengine_submit(desc);
	dma_async_issue_pending(nand_dma_chan);
}

int NAND_WaitDmaFinish(void)
{
	unsigned long left;

	if (!nand_dma_chan)
		return 0;
	left = wait_for_completion_timeout(&nand_dma_done, msecs_to_jiffies(NAND_DMA_TIMEOUT_MS));
	if (!left) {
		printk("[NAND DMA] finish timeout\n");
		dmaengine_terminate_sync(nand_dma_chan);
	}
	dma_unmap_single(sunxi_nand_dev, nand_dma_map, nand_dma_len,
			 nand_dma_rw ? DMA_TO_DEVICE : DMA_FROM_DEVICE);
	return 0;
}

/* ----------------------------- RB interrupt (unchanged logic) ----------------------------- */
static int nandrb_ready_flag = 1;
static DECLARE_WAIT_QUEUE_HEAD(NAND_RB_WAIT);

void NAND_EnRbInt(void)
{
	NFC_RbIntClearStatus();
	nandrb_ready_flag = 0;
	NFC_RbIntEnable();
}

void NAND_ClearRbInt(void)
{
	NFC_RbIntDisable();
	NFC_RbIntClearStatus();
	nandrb_ready_flag = 0;
}

void NAND_RbInterrupt(void)
{
	NAND_ClearRbInt();
	nandrb_ready_flag = 1;
	wake_up(&NAND_RB_WAIT);
}

int NAND_WaitRbReady(void)
{
	__u32 rb;

	NAND_EnRbInt();
	if (nandrb_ready_flag) {
		NAND_ClearRbInt();
		return 0;
	}
	rb = NFC_GetRbSelect();
	if (NFC_GetRbStatus(rb)) {
		NAND_ClearRbInt();
		return 0;
	}
	if (wait_event_timeout(NAND_RB_WAIT, nandrb_ready_flag, 1 * HZ) == 0)
		NAND_ClearRbInt();
	return 0;
}

/* ----------------------------- PIO ----------------------------- */
/* Mux PC0..PC15 to the NAND controller (function 2). The BSP boot chain used
 * to do this in boot0/Boot1; with a mainline bootloader nobody does, and the
 * chip never answers (PHY_SynchBank timeout, probe -5). Direct PIO pokes keep
 * the module independent of DT pinctrl nodes / overlays. */
#define SUNXI_PIO_BASE	0x01c20800
#define PC_CFG0_OFF	0x48	/* PC0-7  */
#define PC_CFG1_OFF	0x4c	/* PC8-15 */

void NAND_PIORequest(void)
{
	void __iomem *pio = ioremap(SUNXI_PIO_BASE, 0x100);

	if (!pio)
		return;
	writel(0x22222222, pio + PC_CFG0_OFF);
	writel(0x22222222, pio + PC_CFG1_OFF);
	iounmap(pio);
}

void NAND_PIORelease(void) { }

/* ----------------------------- misc ----------------------------- */
void NAND_Memset(void *pAddr, unsigned char value, unsigned int len) { memset(pAddr, value, len); }
void NAND_Memcpy(void *dst, void *src, unsigned int len)             { memcpy(dst, src, len); }
void *NAND_Malloc(unsigned int Size)            { return kmalloc(Size, GFP_KERNEL); }
void NAND_Free(void *pAddr, unsigned int Size)  { kfree(pAddr); }

int NAND_Print(const char *fmt, ...)
{
	va_list args; int r;
	va_start(args, fmt);
	r = vprintk(fmt, args);
	va_end(args);
	return r;
}

void *NAND_IORemap(unsigned int base_addr, unsigned int size)
{
	return (void *)sunxi_nand_io_base;
}

__u32 NAND_GetIOBaseAddr(void)
{
	return (__u32)(uintptr_t)sunxi_nand_io_base;
}

/* No script.bin on mainline; 0 => "boot from nand" path in mbr2disks (we use whole disk anyway). */
int NAND_get_storagetype(void) { return 0; }
