// SPDX-License-Identifier: GPL-2.0-only
/*
 * nand_blk.c - Allwinner BSP NAND (v0x12) block device, ported to mainline 6.x.
 *
 * Whole-disk /dev/nand (major 93) backed by the v0x12 BSP FTL.  The FTL on-flash
 * format is version (0x02,0x12) == the board's boot1, so a softw311 MBR written
 * through this device is readable by boot0/boot1.
 *
 * Legacy request-thread/alloc_disk -> blk-mq; mach/clk/sw_dma/gpio -> DT
 * (clocks/dma/irq/pinctrl) via nand_osal_for_linux.c + platform_driver probe.
 */
#include <linux/kernel.h>
#include <linux/module.h>
#include <linux/slab.h>
#include <linux/fs.h>
#include <linux/blkdev.h>
#include <linux/blk-mq.h>
#include <linux/hdreg.h>
#include <linux/mutex.h>
#include <linux/interrupt.h>
#include <linux/io.h>
#include <linux/highmem.h>
#include <linux/dma-mapping.h>
#include <linux/platform_device.h>
#include <linux/of.h>
#include <linux/version.h>

#include "nand_type.h"
#include "nand_physic.h"
#include "nand_scan.h"
#include "nand_format.h"
#include "nand_logic.h"
#include "mbr.h"
#include "nand_osal.h"

/* ---- globals consumed by nfc/osal layers ---- */
void __iomem *sunxi_nand_io_base;
struct device *sunxi_nand_dev;
extern __u32 nand_io_base;	/* defined in lib/src/nfc/nfc_r.c; the FTL reads NFC regs through it */

/* OAL (nand_osal_for_linux.c) */
extern int   NAND_ClkRequest(void);
extern void  NAND_ClkRelease(void);
extern int   NAND_SetClk(unsigned int nand_clk);
extern void *NAND_RequestDMA(void);
extern int   NAND_ReleaseDMA(void);
extern void  NAND_PIORequest(void);
extern void  NAND_PIORelease(void);
extern void  NAND_ClearRbInt(void);
extern void  NAND_RbInterrupt(void);

/* FTL core entry points */
extern __s32 PHY_Init(void);
extern __s32 PHY_Exit(void);
extern __s32 PHY_ChangeMode(__u8 serial_mode);
extern __s32 PHY_ScanDDRParam(void);
extern __s32 SCN_AnalyzeNandSystem(void);
extern __s32 FMT_Init(void);
extern __s32 FMT_FormatNand(void);
extern __s32 FMT_Exit(void);
extern __s32 LML_Init(void);
extern __s32 LML_Exit(void);
extern __s32 LML_FlushPageCache(void);
extern __s32 NAND_CacheOpen(void);
extern __s32 NAND_CacheClose(void);
extern __s32 NAND_CacheRead(__u32 blk, __u32 nblk, void *buf);
extern __s32 NAND_CacheWrite(__u32 blk, __u32 nblk, void *buf);
extern __s32 NAND_CacheFlush(void);
extern __s32 BMM_WriteBackAllMapTbl(void);
static void nand_persist_all(void){ NAND_CacheFlush(); LML_FlushPageCache(); BMM_WriteBackAllMapTbl(); }

/* --- Boot-page raw access (blocks 0-6, outside FTL) for writing boot0/boot1.
 * PHY_SimpleWrite_1K applies the BROM boot0 scramble (seed 0x4a80) + 1K ECC in
 * hardware, so we feed RAW unscrambled data. See debugfs ct_bootpoke below. */
struct boot_physical_param { __u32 chip; __u32 block; __u32 page;
	__u64 sectorbitmap; void *mainbuf; void *oobbuf; };
extern __s32 PHY_SimpleErase(struct boot_physical_param *op);
extern __s32 PHY_SimpleWrite_1K(struct boot_physical_param *op);
extern __s32 PHY_SimpleRead_1K(struct boot_physical_param *op);
extern __s32 PHY_SimpleWrite(struct boot_physical_param *op);
extern __s32 PHY_SimpleRead(struct boot_physical_param *op);
#include <linux/debugfs.h>
#include <linux/fs.h>
#include <linux/vmalloc.h>

/* v7: highest block ct_bootpoke may touch. Boot area = blocks 0-6 on this
 * chip (boot0: 0-3, boot1: 4-6; FTL owns block 7+ — DIE0_FIRST_BLK_NUM in
 * nand_format.c). Raise via ct_maxblk=N only for deliberate experiments. */
static unsigned int ct_maxblk = 6;
module_param(ct_maxblk, uint, 0644);
MODULE_PARM_DESC(ct_maxblk, "highest NAND block bootpoke may write (default 6)");
static struct dentry *ct_dbg_dir;

struct sunxi_nand_bsp {
	struct device		*dev;
	void __iomem		*regs;
	int			 irq;
	struct gendisk		*disk;
	struct blk_mq_tag_set	 tag_set;
	struct mutex		 lock;
	struct delayed_work	 persist_work;
};

/* The rootfs sits on no-journal ext4 behind a loop device, so REQ_OP_FLUSH
 * essentially never arrives and the blkdev is never released while mounted —
 * without a fallback the FTL mapping tables only live in RAM and every hard
 * reset forgets all writes. Persist them after a short write-idle window. */
#define NAND_PERSIST_IDLE_MS	2000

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

static void nand_persist_work_fn(struct work_struct *work)
{
	struct sunxi_nand_bsp *nd =
		container_of(work, struct sunxi_nand_bsp, persist_work.work);

	mutex_lock(&nd->lock);
	nand_persist_all();
	mutex_unlock(&nd->lock);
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
		if (write && st == BLK_STS_OK)
			mod_delayed_work(system_wq, &nd->persist_work,
					 msecs_to_jiffies(NAND_PERSIST_IDLE_MS));
		break;
	case REQ_OP_FLUSH:
		mutex_lock(&nd->lock);
		nand_persist_all();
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

#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 16, 0)
static int nand_getgeo(struct gendisk *disk, struct hd_geometry *geo)
{
	sector_t cap = get_capacity(disk);
#else
static int nand_getgeo(struct block_device *bdev, struct hd_geometry *geo)
{
	sector_t cap = get_capacity(bdev->bd_disk);
#endif
	geo->heads = 16;
	geo->sectors = 32;
	geo->cylinders = div_u64(cap, 16 * 32);
	return 0;
}

static const struct block_device_operations nand_fops = {
	.owner	= THIS_MODULE,
	.getgeo	= nand_getgeo,
};

static int sunxi_nand_bring_up(struct sunxi_nand_bsp *nd)
{
	int ret;

	NAND_ClearRbInt();

	ret = PHY_Init();
	if (ret) { dev_err(nd->dev, "PHY_Init failed\n"); return -EIO; }

	ret = SCN_AnalyzeNandSystem();
	if (ret < 0) { dev_err(nd->dev, "SCN_AnalyzeNandSystem failed: %d\n", ret); goto err_phy; }

	NAND_SetClk(NandStorageInfo.FrequencePar);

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

/* Round-trip self-test: erase block, write a pattern to page 0 via the 1K
 * boot path, read it back, compare. Trigger: echo "test <block>" > the file.
 * Proves the boot0-write mechanism works from Linux before writing real boot0.
 */
/* deterministic pattern for page p (block-independent so it survives across
 * blocks/power cycles): byte i = (i*3 + p*7) ^ 0x5A */
static void ct_fill(u8 *b, unsigned int p)
{
	int i; for (i = 0; i < 1024; i++) b[i] = (u8)((i * 3 + p * 7) ^ 0x5A);
}

static ssize_t ct_wfile(unsigned int blk, const char *path, bool boot0_mode);

static ssize_t ct_bootpoke_write(struct file *f, const char __user *ub,
				 size_t n, loff_t *off)
{
	char cmd[300] = {0}; char path[256]; unsigned int blk = 0, npg = 1, p; int ret, i;
	long mism = 0; bool wr_mode;
	struct boot_physical_param op;
	u8 *wr, *rd;

	if (n >= sizeof(cmd)) return -EINVAL;
	if (copy_from_user(cmd, ub, n)) return -EFAULT;
	if (sscanf(cmd, "wfile0 %u %255s", &blk, path) == 2) {
		if (blk > ct_maxblk) { pr_err("ct: refusing blk %u (> ct_maxblk %u)\n", blk, ct_maxblk); return -EINVAL; }
		ret = ct_wfile(blk, path, true);
		return ret ? ret : n;
	}
	if (sscanf(cmd, "wfilen %u %255s", &blk, path) == 2) {
		if (blk > ct_maxblk) { pr_err("ct: refusing blk %u (> ct_maxblk %u)\n", blk, ct_maxblk); return -EINVAL; }
		ret = ct_wfile(blk, path, false);
		return ret ? ret : n;
	}
	if (sscanf(cmd, "test %u %u", &blk, &npg) >= 1) wr_mode = true;
	else if (sscanf(cmd, "verify %u %u", &blk, &npg) >= 1) wr_mode = false;
	else { pr_err("ct: usage: {test|verify} <blk> [npages] | {wfile0|wfilen} <blk> <path>\n"); return -EINVAL; }
	if (blk > ct_maxblk) { pr_err("ct: refusing blk %u (> ct_maxblk %u)\n", blk, ct_maxblk); return -EINVAL; }
	if (npg == 0 || npg > 256) npg = 1;

	wr = kmalloc(1024, GFP_KERNEL); rd = kmalloc(1024, GFP_KERNEL);
	if (!wr || !rd) { kfree(wr); kfree(rd); return -ENOMEM; }

	mutex_lock(&g_nand->lock);
	if (wr_mode) {
		memset(&op, 0, sizeof(op)); op.chip = 0; op.block = blk;
		ret = PHY_SimpleErase(&op);
		pr_info("ct: erase blk %u -> %d\n", blk, ret);
	}
	for (p = 0; p < npg; p++) {
		ct_fill(wr, p);
		memset(&op, 0, sizeof(op)); op.chip = 0; op.block = blk; op.page = p;
		if (wr_mode) { op.mainbuf = wr; ret = PHY_SimpleWrite_1K(&op);
			if (ret) pr_info("ct: write1k blk %u pg %u -> %d\n", blk, p, ret); }
		memset(rd, 0, 1024); op.mainbuf = rd; ret = PHY_SimpleRead_1K(&op);
		if (ret) { pr_info("ct: read1k blk %u pg %u -> %d\n", blk, p, ret); mism += 1024; continue; }
		for (i = 0; i < 1024; i++) if (rd[i] != wr[i]) mism++;
	}
	mutex_unlock(&g_nand->lock);

	pr_info("ct: BOOTPOKE_RESULT %s blk=%u npages=%u mismatches=%ld %s\n",
		wr_mode ? "WRITE" : "VERIFY", blk, npg, mism, mism ? "FAIL" : "PASS");
	kfree(wr); kfree(rd);
	return n;
}
/* v7: write a raw image file into the boot area, page by page, with
 * erase + hardware scramble/ECC + full readback verify.
 *   boot0 mode (1K/page, seed 0x4a80)  — what the BROM reads: SPL copies.
 *   normal mode (full page, seed table) — what mainline U-Boot SPL reads
 *   (same random_seed[128] table both sides, verified 2026-07-10).
 * File spans blocks upward from <blk>; every touched block is erased first. */
static ssize_t ct_wfile(unsigned int blk, const char *path, bool boot0_mode)
{
	const unsigned int psz = boot0_mode ? 1024 : 8192;
	const unsigned int pages_per_blk = 256;
	struct boot_physical_param op;
	struct file *fp;
	loff_t fsize, pos = 0;
	u8 *buf, *rd, *wb = NULL;
	unsigned int npages, p, cblk, lastblk = 0;
	long mism = 0;
	int ret;
	ssize_t err = 0;

	fp = filp_open(path, O_RDONLY, 0);
	if (IS_ERR(fp)) { pr_err("ct: wfile: open %s -> %ld\n", path, PTR_ERR(fp)); return PTR_ERR(fp); }
	fsize = i_size_read(file_inode(fp));
	if (fsize <= 0 || fsize > 16*1024*1024) { filp_close(fp, NULL); pr_err("ct: wfile: bad size %lld\n", fsize); return -EINVAL; }

	npages = DIV_ROUND_UP((unsigned int)fsize, psz);
	lastblk = blk + (npages - 1) / pages_per_blk;
	if (lastblk > ct_maxblk) {
		pr_err("ct: wfile: %s needs blocks %u-%u but ct_maxblk=%u\n", path, blk, lastblk, ct_maxblk);
		filp_close(fp, NULL); return -ERANGE;
	}

	buf = vmalloc((size_t)npages * psz);
	rd = kmalloc(psz, GFP_KERNEL);
	wb = kmalloc(psz, GFP_KERNEL);   /* DMA bounce: NFC DMA can't take vmalloc */
	if (!buf || !rd || !wb) { vfree(buf); kfree(rd); kfree(wb); filp_close(fp, NULL); return -ENOMEM; }
	memset(buf, 0xff, (size_t)npages * psz);           /* pad tail pages */
	if (kernel_read(fp, buf, fsize, &pos) != fsize) {
		pr_err("ct: wfile: short read of %s\n", path);
		err = -EIO; goto out;
	}

	mutex_lock(&g_nand->lock);
	for (cblk = blk; cblk <= lastblk; cblk++) {
		memset(&op, 0, sizeof(op)); op.chip = 0; op.block = cblk;
		ret = PHY_SimpleErase(&op);
		pr_info("ct: wfile: erase blk %u -> %d\n", cblk, ret);
	}
	for (p = 0; p < npages; p++) {
		memset(&op, 0, sizeof(op)); op.chip = 0;
		op.block = blk + p / pages_per_blk; op.page = p % pages_per_blk;
		memcpy(wb, buf + (size_t)p * psz, psz);
		op.mainbuf = wb;
		ret = boot0_mode ? PHY_SimpleWrite_1K(&op) : PHY_SimpleWrite(&op);
		if (ret) { pr_info("ct: wfile: write blk %u pg %u -> %d\n", op.block, op.page, ret); mism += psz; continue; }
		memset(rd, 0, psz); op.mainbuf = rd;
		ret = boot0_mode ? PHY_SimpleRead_1K(&op) : PHY_SimpleRead(&op);
		if (ret) { pr_info("ct: wfile: readback blk %u pg %u -> %d\n", op.block, op.page, ret); mism += psz; continue; }
		if (memcmp(rd, buf + (size_t)p * psz, psz)) {
			unsigned int i, d = 0;
			for (i = 0; i < psz; i++) if (rd[i] != buf[(size_t)p * psz + i]) d++;
			mism += d;
		}
	}
	mutex_unlock(&g_nand->lock);

	pr_info("ct: WFILE_RESULT %s fmt=%s blk=%u-%u bytes=%lld pages=%u mismatches=%ld %s\n",
		path, boot0_mode ? "boot0-1K" : "normal", blk, lastblk,
		fsize, npages, mism, mism ? "FAIL" : "PASS");
	err = mism ? -EIO : 0;
out:
	vfree(buf); kfree(rd); kfree(wb); filp_close(fp, NULL);
	return err;
}

static const struct file_operations ct_bootpoke_fops = {
	.owner = THIS_MODULE, .write = ct_bootpoke_write,
};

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
	dma_coerce_mask_and_coherent(dev, DMA_BIT_MASK(32));
	mutex_init(&nd->lock);
	spin_lock_init(&nand_rb_lock);

	nd->regs = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(nd->regs))
		return PTR_ERR(nd->regs);
	sunxi_nand_io_base = nd->regs;
	/* The FTL nfc layer reads registers through the __u32 nand_io_base global.
	 * It is normally set lazily inside PHY_Init via NAND_IORemap(), but probe
	 * touches NFC regs earlier (NAND_ClearRbInt), so set it up-front here. */
	nand_io_base = (__u32)(uintptr_t)nd->regs;

	if (NAND_ClkRequest())
		return dev_err_probe(dev, -ENODEV, "nand clk request failed\n");
	if (!NAND_RequestDMA())
		return dev_err_probe(dev, -ENODEV, "nand dma request failed\n");
	NAND_PIORequest();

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

	/* Advertise a volatile write cache so the block layer actually
	 * delivers REQ_OP_FLUSH to nand_queue_rq instead of eliding it. */
	{
		struct queue_limits lim = { .features = BLK_FEAT_WRITE_CACHE };

		nd->disk = blk_mq_alloc_disk(&nd->tag_set, &lim, nd);
	}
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

	INIT_DELAYED_WORK(&nd->persist_work, nand_persist_work_fn);
	ct_dbg_dir = debugfs_create_dir("ct_nand", NULL);
	debugfs_create_file("ct_bootpoke", 0200, ct_dbg_dir, NULL, &ct_bootpoke_fops);
	platform_set_drvdata(pdev, nd);
	dev_info(dev, "sunxi BSP NAND (v0x12) ready: /dev/nand, %llu sectors (v7: bootpoke file writer)\n", (u64)DiskSize);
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

	cancel_delayed_work_sync(&nd->persist_work);
	mutex_lock(&nd->lock);
	nand_persist_all();
	mutex_unlock(&nd->lock);

	del_gendisk(nd->disk);
	put_disk(nd->disk);
	blk_mq_free_tag_set(&nd->tag_set);
	unregister_blkdev(93, "nand");

	NAND_CacheClose();
	LML_Exit();
	PHY_Exit();
	NAND_ReleaseDMA();
	NAND_PIORelease();
	NAND_ClkRelease();

	g_nand = NULL;
	sunxi_nand_dev = NULL;
	sunxi_nand_io_base = NULL;
}

static void sunxi_nand_bsp_shutdown(struct platform_device *pdev)
{
	struct sunxi_nand_bsp *nd = platform_get_drvdata(pdev);

	if (!nd)
		return;
	cancel_delayed_work_sync(&nd->persist_work);
	mutex_lock(&nd->lock);
	nand_persist_all();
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
MODULE_AUTHOR("Allwinner; 6.x v0x12 port");
MODULE_DESCRIPTION("Allwinner sunxi BSP NAND v0x12 (boot1-compatible FTL) ported to 6.x");
