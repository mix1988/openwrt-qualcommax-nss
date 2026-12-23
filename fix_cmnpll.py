#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
CMN PLL 死机问题 — 检测与修复脚本

背景：PR openwrt/openwrt#24653
  IPQ5018 在 ipq-cmn-pll probe 后几毫秒内会因 pm_clk 异步关闭 CMN 块总线时钟
  而静默死机（boot loop 或卡在 Starting kernel）。修复只需在 probe 里
  持有一个 devres 管理的 runtime PM 引用，让总线时钟始终保持使能。

用法（在 OpenWrt 树根目录）：
    python3 fix_cmnpll.py            # 只检测，不修改
    python3 fix_cmnpll.py --apply    # 检测 + 落补丁
    python3 fix_cmnpll.py --revert   # 移除补丁
"""
import io, os, re, sys, glob, subprocess

PATCH_NAME = '0191-clk-qcom-ipq-cmn-pll-keep-the-CMN-block-bus-clocks-enabled.patch'
DRV_REL = 'drivers/clk/qcom/ipq-cmn-pll.c'

PATCH_BODY = r'''From: Stanislaw Pal <kuncy7@gmail.com>
Date: Thu, 13 Aug 2026 11:38:12 +0200
Subject: [PATCH] clk: qcom: ipq-cmn-pll: keep the CMN block bus clocks enabled

The probe function takes a runtime PM reference to enable the GCC AHB &
SYS clocks of the CMN PLL block, registers the clocks, and then drops
the reference, letting pm_clk gate both clocks asynchronously a few
milliseconds after probe has returned.

On IPQ5018 that gate races with early-boot activity on the bus and can
hang the SoC: boards die silently right after the CMN PLL probe, before
the next initcall gets to run, and the watchdog resets them. Whether a
given kernel binary survives depends on micro-timing, ranging from an
occasional hang to a 100% reproducible boot loop. The failure has been
reported independently on three boards from three vendors (TP-Link
Archer AX55 v1, GL.iNet GL-B3000, Cudy P5).

Take a devres-managed runtime PM reference in probe, so the bus clocks
stay enabled for as long as the driver is bound and the reference is
released again on unbind.

Upstream submission (v4):
https://lore.kernel.org/linux-clk/20260813093351.178419-1-kuncy7@gmail.com/

Fixes: f81715a4c87c ("clk: qcom: Add CMN PLL clock controller driver for IPQ SoC")
Signed-off-by: Stanislaw Pal <kuncy7@gmail.com>
Tested-by: Georg Seema <georgseema@gmail.com>
---
 drivers/clk/qcom/ipq-cmn-pll.c | 12 ++++++++++++
 1 file changed, 12 insertions(+)

--- a/drivers/clk/qcom/ipq-cmn-pll.c
+++ b/drivers/clk/qcom/ipq-cmn-pll.c
@@ -433,6 +433,18 @@ static int ipq_cmn_pll_clk_probe(struct
 	if (ret)
 		return dev_err_probe(dev, ret, "Failed to add SYS clock\n");

+	/*
+	 * Gating the CMN block AHB & SYS clocks is only safe on an idle
+	 * system: without this reference the gate lands asynchronously a
+	 * few milliseconds after probe, in the middle of the early-boot
+	 * probe activity, and on IPQ5018 that races with other bus
+	 * traffic and hangs the SoC. Hold the reference for as long as
+	 * the driver is bound so that the bus clocks stay enabled.
+	 */
+	ret = devm_pm_runtime_get_noresume(dev);
+	if (ret)
+		return ret;
+
 	ret = pm_runtime_resume_and_get(dev);
 	if (ret)
 		return ret;
'''


def find_kernel_dir():
    """找 build_dir 里的内核源码目录"""
    pats = [
        'build_dir/target-*/linux-qualcommax_ipq50xx/linux-6.12.*',
        'build_dir/target-*/linux-qualcommax_*/linux-6.12.*',
        'build_dir/target-*/linux-*/linux-6.12.*',
    ]
    for p in pats:
        hits = sorted(glob.glob(p))
        if hits:
            return hits[-1]
    return None


def main():
    if not os.path.isdir('target/linux/qualcommax'):
        raise SystemExit('!! 请在 OpenWrt 树根目录运行：cd ~/openwrt-qosmio/openwrt-ipq')

    pdir = 'target/linux/qualcommax/patches-6.12'
    if not os.path.isdir(pdir):
        # 兼容只有一个 patches-* 的情况
        cand = glob.glob('target/linux/qualcommax/patches-6.*')
        if not cand:
            raise SystemExit('!! 找不到 target/linux/qualcommax/patches-6.*')
        pdir = cand[0]
    ppath = os.path.join(pdir, PATCH_NAME)

    print('=' * 70)
    print('CMN PLL 死机问题检测')
    print('=' * 70)
    print(f'  补丁目录: {pdir}')

    # 1) 补丁文件是否存在
    exists = os.path.exists(ppath)
    print(f'  补丁文件存在: {exists}')

    # 2) 已解压内核源码里是否已有修复
    kdir = find_kernel_dir()
    applied = None
    if kdir:
        src = os.path.join(kdir, DRV_REL)
        if os.path.exists(src):
            txt = io.open(src, encoding='utf-8', errors='replace').read()
            applied = 'devm_pm_runtime_get_noresume' in txt
            print(f'  内核源码: {src}')
            print(f'  源码已含修复: {applied}')
            # 定位插入点
            lines = txt.splitlines()
            for i, l in enumerate(lines):
                if 'Failed to add SYS clock' in l:
                    print(f'\n  上下文锚点（第 {i+1} 行）:')
                    for j in range(i, min(i + 6, len(lines))):
                        print(f'    {j+1:5d}| {lines[j]}')
                    break
        else:
            print(f'  ⚠️  内核源码里找不到 {DRV_REL}')
            print(f'      （内核可能未解压，或该版本无此驱动）')
    else:
        print('  ⚠️  未找到内核 build_dir（内核未解压/已清理）')

    print()
    if applied:
        print('  ✅ 已修复，无需处理')
        return
    if exists:
        print('  ⚠️  补丁文件已存在，但源码未应用 → 需要重新 prepare 内核')
        print('      rm -rf build_dir/target-*/linux-qualcommax_ipq50xx/linux-6.12.*')
        return
    print('  ❌ 未修复')

    if '--apply' not in sys.argv:
        print('\n  （检测模式。加 --apply 落盘补丁）')
        return

    # 写补丁
    os.makedirs(pdir, exist_ok=True)
    io.open(ppath, 'w', encoding='utf-8', newline='\n').write(PATCH_BODY)
    print(f'\n  ✅ 已写入 {ppath}')

    # 尝试直接打到已解压源码（省一次全量 prepare）
    if kdir:
        src = os.path.join(kdir, DRV_REL)
        if os.path.exists(src):
            txt = io.open(src, encoding='utf-8', errors='replace').read()
            anchor = '\tret = pm_runtime_resume_and_get(dev);'
            ins = '''\t/*
\t * Gating the CMN block AHB & SYS clocks is only safe on an idle
\t * system: without this reference the gate lands asynchronously a
\t * few milliseconds after probe, in the middle of the early-boot
\t * probe activity, and on IPQ5018 that races with other bus
\t * traffic and hangs the SoC. Hold the reference for as long as
\t * the driver is bound so that the bus clocks stay enabled.
\t */
\tret = devm_pm_runtime_get_noresume(dev);
\tif (ret)
\t\treturn ret;

'''
            if anchor in txt and 'devm_pm_runtime_get_noresume' not in txt:
                txt2 = txt.replace(anchor, ins + anchor, 1)
                io.open(src, 'w', encoding='utf-8', newline='\n').write(txt2)
                print(f'  ✅ 已直接打入源码 {src}')
                print('      （下次 clean 时会由补丁文件重新应用）')
            elif 'devm_pm_runtime_get_noresume' in txt:
                print('  ℹ️  源码已含修复，跳过')
            else:
                print(f'  ⚠️  源码里找不到锚点 "{anchor.strip()}"，需人工确认')
                print('      → 先 rm -rf 内核 build_dir，让补丁在 prepare 时应用')


if __name__ == '__main__':
    main()