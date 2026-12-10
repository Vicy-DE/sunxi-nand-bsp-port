// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * drivers/block/sunxi_nand/nfd/nand_blk.c
 *
 * Ported from the Allwinner 3.4 BSP to mainline 6.x.  (C) 2007-2012 Allwinner, GPLv2.
 *
 *   legacy request-thread + blk_init_queue   -> blk-mq
 *   mach/ CCM register pokes / clk_get(NULL)  -> DT common clock framework
 *   gpio_request_ex() via sys_config.fex      -> DT pinctrl (auto-applied by driver core)
 *   hardcoded IRQ no. / static iomap          -> platform_get_irq / devm_platform_ioremap_resource
 *   module_init "does everything"             -> platform_driver probe on a DT node
 *
 * The entire PHY/FTL/ECC/randomizer algorithm core under ../src + ../nfc is UNMODIFIED;
 * this file only re-implements the kernel-facing glue it calls.
 */

#include <linux/kernel.h>
#include <linux/module.h>
#include <linux/slab.h>
#include <linux/fs.h>
#include <linux/blkdev.h>
#include <linux/blk-mq.h>
#include <linux/hdreg.h>
#include <linux/mutex.h>
#include <linux/clk.h>
#include <linux/interrupt.h>
#include <linux/io.h>
#include <linux/highmem.h>
#include <linux/dma-mapping.h>
#include <linux/platform_device.h>
#include <linux/of.h>
#include <linux/uaccess.h>

#include "../src/include/nand_type.h"
#include "../src/include/nand_drv_cfg.h"
#include "../nfc/nfc_i.h"
#include "nand_private.h"

/* ---------- globals consumed by the other files in this module ---------- */
void __iomem *sunxi_nand_io_base;	/* NFC register base; used by nfc.h via the compat shim */
struct device *sunxi_nand_dev;		/* used by dma_for_nand.c for dma_request_chan() */

/* ---------- declarations for core entry points (mirror the BSP) ---------- */
extern void  clear_NAND_ZI(void);

struct sunxi_nand_bsp {
	struct device		*dev;
	void __iomem		*regs;
	struct clk		*clk_ahb;
	struct clk		*clk_mod;
	int			 irq;
	struct gendisk		*disk;
	struct blk_mq_tag_set	 tag_set;
	struct mutex		 lock;		/* serialize all FTL access */
};

static struct sunxi_nand_bsp *g_nand;
static int nand_major;
static spinlock_t nand_rb_lock;

static irqreturn_t nand_rb_interrupt(int irq, void *dev_id)
{
	unsigned long flags;

	spin_lock_irqsave(&nand_rb_lock, flags);
	NAND_RbInterrupt();
	spin_unlock_irqrestore(&nand_rb_lock, flags);
	return IRQ_HANDLED;
}

/* ---------------- block I/O: translate a request into FTL calls --------------- */

static int nand_do_rw(unsigned long sector, unsigned long nsect, void *buf, bool write)
{
	__s32 ret;

	if (write) {
		ret = NAND_CacheWrite(sector, nsect, buf);
	} else {
		LML_FlushPageCache();
		ret = NAND_CacheRead(sector, nsect, buf);
	}
	return ret ? -EIO : 0;
}

static blk_status_t nand_queue_rq(struct blk_mq_hw_ctx *hctx,
				  const struct blk_mq_queue_data *bd)
{
	struct request *req = bd->rq;
	struct sunxi_nand_bsp *nd = req->q->queuedata;
	struct req_iterator iter;
	struct bio_vec bvec;
	sector_t sector = blk_rq_pos(req);
	blk_status_t st = BLK_STS_OK;
	bool write;

	blk_mq_start_request(req);

	switch (req_op(req)) {
	case REQ_OP_READ:
	case REQ_OP_WRITE:
		write = (req_op(req) == REQ_OP_WRITE);
		mutex_lock(&nd->lock);
		rq_for_each_segment(bvec, req, iter) {
			unsigned long nsect = bvec.bv_len >> 9;
			void *kaddr = kmap_local_page(bvec.bv_page);
			int r = nand_do_rw(sector, nsect, kaddr + bvec.bv_offset, write);

			kunmap_local(kaddr);
			if (r) { st = BLK_STS_IOERR; break; }
			sector += nsect;
		}
		mutex_unlock(&nd->lock);
		break;
	case REQ_OP_FLUSH:
		mutex_lock(&nd->lock);
		NAND_CacheFlush();
		mutex_unlock(&nd->lock);
		break;
	default:
		st = BLK_STS_NOTSUPP;
		break;
	}

	blk_mq_end_request(req, st);
	return BLK_STS_OK;
}

static const struct blk_mq_ops nand_mq_ops = {
	.queue_rq = nand_queue_rq,
};

static int nand_getgeo(struct gendisk *disk, struct hd_geometry *geo)
{
	sector_t cap = get_capacity(disk);

	geo->heads = 16;
	geo->sectors = 32;
	geo->cylinders = div_u64(cap, 16 * 32);
	return 0;
}

static const struct block_device_operations nand_fops = {
	.owner	= THIS_MODULE,
	.getgeo	= nand_getgeo,
};

/* --------------------------- probe / remove ------------------------------- */

static int sunxi_nand_bring_up(struct sunxi_nand_bsp *nd)
{
	int ret;

	clear_NAND_ZI();
	NAND_ClearRbInt();

	ret = PHY_Init();
	if (ret) { dev_err(nd->dev, "PHY_Init failed\n"); return -EIO; }

	ret = SCN_AnalyzeNandSystem();
	if (ret < 0) { dev_err(nd->dev, "SCN_AnalyzeNandSystem failed: %d\n", ret); goto err_phy; }

	/* now that the chip frequency is known, set the module clock */
	clk_set_rate(nd->clk_mod,
		     (unsigned long)NandStorageInfo.FrequencePar * 2 * 1000000UL);

	ret = PHY_ChangeMode(1);
	if (ret < 0) goto err_phy;
	ret = PHY_ScanDDRParam();
	if (ret < 0) goto err_phy;

	ret = FMT_Init();
	if (ret < 0) goto err_phy;
	ret = FMT_FormatNand();
	if (ret < 0) { FMT_Exit(); goto err_phy; }
	FMT_Exit();

	ret = LML_Init();
	if (ret < 0) goto err_phy;

	NAND_CacheOpen();
	return 0;

err_phy:
	PHY_Exit();
	return -EIO;
}

static int sunxi_nand_bsp_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct sunxi_nand_bsp *nd;
	int ret;

	nd = devm_kzalloc(dev, sizeof(*nd), GFP_KERNEL);
	if (!nd)
		return -ENOMEM;
	g_nand = nd;
	nd->dev = dev;
	sunxi_nand_dev = dev;
	/* the BSP nfc layer dma_map_single()'s through this device */
	dma_coerce_mask_and_coherent(dev, DMA_BIT_MASK(32));
	mutex_init(&nd->lock);
	spin_lock_init(&nand_rb_lock);

	nd->regs = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(nd->regs))
		return PTR_ERR(nd->regs);
	sunxi_nand_io_base = nd->regs;

	nd->clk_ahb = devm_clk_get_enabled(dev, "ahb");
	if (IS_ERR(nd->clk_ahb))
		return dev_err_probe(dev, PTR_ERR(nd->clk_ahb), "ahb clk\n");
	nd->clk_mod = devm_clk_get_enabled(dev, "mod");
	if (IS_ERR(nd->clk_mod))
		return dev_err_probe(dev, PTR_ERR(nd->clk_mod), "mod clk\n");
	clk_set_rate(nd->clk_mod, 40000000);	/* 20 MHz interface * 2, initial */

	nd->irq = platform_get_irq(pdev, 0);
	if (nd->irq < 0)
		return nd->irq;
	ret = devm_request_irq(dev, nd->irq, nand_rb_interrupt, 0, "sunxi-nand", nd);
	if (ret)
		return ret;

	ret = sunxi_nand_bring_up(nd);
	if (ret)
		return ret;

	ret = register_blkdev(93, "nand");
	if (ret < 0)
		goto err_cache;
	nand_major = 93;

	nd->tag_set.ops = &nand_mq_ops;
	nd->tag_set.nr_hw_queues = 1;
	nd->tag_set.queue_depth = 16;
	nd->tag_set.numa_node = NUMA_NO_NODE;
	nd->tag_set.flags = BLK_MQ_F_BLOCKING;
	nd->tag_set.driver_data = nd;
	ret = blk_mq_alloc_tag_set(&nd->tag_set);
	if (ret)
		goto err_blkdev;

	nd->disk = blk_mq_alloc_disk(&nd->tag_set, NULL, nd);
	if (IS_ERR(nd->disk)) {
		ret = PTR_ERR(nd->disk);
		goto err_tagset;
	}
	nd->disk->major = nand_major;
	nd->disk->first_minor = 0;
	nd->disk->minors = 16;
	nd->disk->fops = &nand_fops;
	nd->disk->private_data = nd;
	snprintf(nd->disk->disk_name, DISK_NAME_LEN, "nand");
	set_capacity(nd->disk, DiskSize);

	ret = add_disk(nd->disk);
	if (ret)
		goto err_disk;

	platform_set_drvdata(pdev, nd);
	dev_info(dev, "sunxi BSP NAND ready: /dev/nand, %llu sectors\n", (u64)DiskSize);
	return 0;

err_disk:
	put_disk(nd->disk);
err_tagset:
	blk_mq_free_tag_set(&nd->tag_set);
err_blkdev:
	unregister_blkdev(93, "nand");
err_cache:
	NAND_CacheClose();
	LML_Exit();
	PHY_Exit();
	return ret;
}

static void sunxi_nand_bsp_remove(struct platform_device *pdev)
{
	struct sunxi_nand_bsp *nd = platform_get_drvdata(pdev);

	mutex_lock(&nd->lock);
	NAND_CacheFlush();
	mutex_unlock(&nd->lock);

	del_gendisk(nd->disk);
	put_disk(nd->disk);
	blk_mq_free_tag_set(&nd->tag_set);
	unregister_blkdev(93, "nand");

	NAND_CacheClose();
	LML_Exit();
	PHY_Exit();

	g_nand = NULL;
	sunxi_nand_dev = NULL;
	sunxi_nand_io_base = NULL;
}

static void sunxi_nand_bsp_shutdown(struct platform_device *pdev)
{
	struct sunxi_nand_bsp *nd = platform_get_drvdata(pdev);

	if (!nd)
		return;
	mutex_lock(&nd->lock);
	NAND_CacheFlush();
	mutex_unlock(&nd->lock);
}

static const struct of_device_id sunxi_nand_bsp_of_match[] = {
	{ .compatible = "allwinner,sun7i-a20-nand-bsp" },
	{ }
};
MODULE_DEVICE_TABLE(of, sunxi_nand_bsp_of_match);

static struct platform_driver sunxi_nand_bsp_driver = {
	.probe		= sunxi_nand_bsp_probe,
	.remove		= sunxi_nand_bsp_remove,
	.shutdown	= sunxi_nand_bsp_shutdown,
	.driver = {
		.name		= "sunxi-nand-bsp",
		.of_match_table	= sunxi_nand_bsp_of_match,
	},
};
module_platform_driver(sunxi_nand_bsp_driver);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Allwinner; 6.x port");
MODULE_DESCRIPTION("Allwinner sunxi BSP NAND (FTL block device) ported to 6.x");
