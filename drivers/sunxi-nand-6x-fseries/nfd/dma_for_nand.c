// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * drivers/block/sunxi_nand/nfd/dma_for_nand.c
 *
 * Ported from the Allwinner 3.4 BSP (legacy sunxi_dma / plat/dma_compat.h)
 * to the mainline 6.x dmaengine API.  (C) 2007-2012 Allwinner, GPLv2.
 *
 * Contract (unchanged, called from nfc/nfc_r.c & nfc/nfc_w.c):
 *   - the NFC layer dma_map_single()'s the data buffer and passes the
 *     resulting dma_addr_t in here; we must NOT map it again.
 *   - rw == 0 : NAND -> memory (read),  rw == 1 : memory -> NAND (write)
 *   - peripheral side is the NFC data FIFO at phys 0x01c03030.
 */

#include "nand_private.h"
#include <linux/dmaengine.h>
#include <linux/dma-mapping.h>
#include <linux/completion.h>
#include <linux/device.h>
#include <linux/err.h>
#include <linux/jiffies.h>

#define NAND_DMA_TIMEOUT_MS	20000
#define NFC_FIFO_PHYS		0x01c03030	/* NFC_REG_IO_DATA */

/* set by the platform driver in nand_blk.c probe() */
extern struct device *sunxi_nand_dev;

static struct dma_chan	*nand_dma_chan;
static struct completion nand_dma_done;

static void nand_dma_callback(void *param)
{
	complete(&nand_dma_done);
}

__hdle NAND_RequestDMA(__u32 dmatype)
{
	if (!sunxi_nand_dev)
		return -1;

	init_completion(&nand_dma_done);

	nand_dma_chan = dma_request_chan(sunxi_nand_dev, "rxtx");
	if (IS_ERR(nand_dma_chan)) {
		pr_err("sunxi-nand: dma_request_chan(rxtx) failed: %ld\n",
		       PTR_ERR(nand_dma_chan));
		nand_dma_chan = NULL;
		return -1;
	}
	return 1;
}

__s32 NAND_ReleaseDMA(__hdle hDma)
{
	if (nand_dma_chan) {
		dma_release_channel(nand_dma_chan);
		nand_dma_chan = NULL;
	}
	return 0;
}

void NAND_Config_Start_DMA(__u8 rw, dma_addr_t buff_addr, __u32 len)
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

	if (rw == 0) {			/* NAND -> memory (read) */
		dir = DMA_DEV_TO_MEM;
		cfg.direction = DMA_DEV_TO_MEM;
		cfg.src_addr  = NFC_FIFO_PHYS;
	} else {			/* memory -> NAND (write) */
		dir = DMA_MEM_TO_DEV;
		cfg.direction = DMA_MEM_TO_DEV;
		cfg.dst_addr  = NFC_FIFO_PHYS;
	}

	if (dmaengine_slave_config(nand_dma_chan, &cfg)) {
		pr_err("sunxi-nand: dmaengine_slave_config failed\n");
		return;
	}

	desc = dmaengine_prep_slave_single(nand_dma_chan, buff_addr, len, dir,
					   DMA_PREP_INTERRUPT | DMA_CTRL_ACK);
	if (!desc) {
		pr_err("sunxi-nand: prep_slave_single failed\n");
		return;
	}

	reinit_completion(&nand_dma_done);
	desc->callback = nand_dma_callback;
	desc->callback_param = NULL;

	dmaengine_submit(desc);
	dma_async_issue_pending(nand_dma_chan);
}

__s32 NAND_WaitDmaFinish(void)
{
	unsigned long left;

	if (!nand_dma_chan)
		return 0;

	left = wait_for_completion_timeout(&nand_dma_done,
					   msecs_to_jiffies(NAND_DMA_TIMEOUT_MS));
	if (!left) {
		pr_err("sunxi-nand: DMA operation finish timeout\n");
		dmaengine_terminate_sync(nand_dma_chan);
		return -1;
	}
	return 1;
}
