#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
CR881X 小分区固件 DTS 一键修改（qcom,smem-part 方案）

做什么：
  1. partitions: fixed-partitions(19项) -> qcom,smem-part
  2. bootargs-append -> " ubi.mtd=rootfs root=/dev/ubiblock0_1 coherent_pool=2M"
  3. &dp1 / &dp2 的 nvmem-cells 引用改成 mac_addr_dp1 / mac_addr_dp2
  4. 更新过时注释
  5. 自动做 DTS 语法预检（调 dtc，30 秒内出结果，不用完整编译）

用法（在 OpenWrt 树根目录 ~/openwrt-qosmio/openwrt-ipq 下）：
    python3 dts_smallpart.py            # 预览 diff + 语法预检
    python3 dts_smallpart.py --apply    # 实际写入（自动 .bak 备份）
    python3 dts_smallpart.py --revert   # 回滚
"""
import io, os, re, sys, shutil, subprocess, difflib

DTS_REL = 'target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq5018-cr881x.dts'
DTS = DTS_REL          # 由 main 里 chdir 到树根后使用

NEW_PARTITIONS = '''\t\tpartitions {
\t\t\tcompatible = "qcom,smem-part";

\t\t\tpartition-0-art {
\t\t\t\tlabel = "0:art";
\t\t\t\tread-only;

\t\t\t\tnvmem-layout {
\t\t\t\t\tcompatible = "fixed-layout";
\t\t\t\t\t#address-cells = <1>;
\t\t\t\t\t#size-cells = <1>;

\t\t\t\t\tmac_addr_dp1: macaddr@0 {
\t\t\t\t\t\tcompatible = "mac-base";
\t\t\t\t\t\t#nvmem-cell-cells = <1>;
\t\t\t\t\t\treg = <0x0 0x6>;
\t\t\t\t\t};

\t\t\t\t\tmac_addr_dp2: macaddr@6 {
\t\t\t\t\t\tcompatible = "mac-base";
\t\t\t\t\t\t#nvmem-cell-cells = <1>;
\t\t\t\t\t\treg = <0x6 0x6>;
\t\t\t\t\t};
\t\t\t\t};
\t\t\t};
\t\t};'''

NEW_BOOTARGS = '\t\tbootargs-append = " ubi.mtd=rootfs root=/dev/ubiblock0_1 coherent_pool=2M";'


def find_block_end(s, start_brace):
    """从 start_brace（'{' 的下标）开始做花括号配平，返回 '}' 下标"""
    depth = 0
    for i in range(start_brace, len(s)):
        c = s[i]
        if c == '{':
            depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0:
                return i
    return -1


def transform(src):
    notes = []
    out = src

    # ---------- 1) partitions 块整体替换 ----------
    m = re.search(r'&qpic_nand\s*\{', out)
    if not m:
        raise SystemExit('!! 未找到 &qpic_nand 节点')
    nand_m = re.search(r'\n([ \t]*)nand@0\s*\{', out[m.start():])
    if not nand_m:
        raise SystemExit('!! 未找到 nand@0 节点')
    indent = nand_m.group(1)

    p_idx = out.find('partitions {', m.start())
    if p_idx < 0:
        raise SystemExit('!! 未找到 partitions 节点')
    p_start = out.rfind('\n', 0, p_idx) + 1
    brace = out.find('{', p_idx)
    close = find_block_end(out, brace)
    if close < 0:
        raise SystemExit('!! partitions 花括号不配平')
    p_end = close + 1
    if out[p_end:p_end+1] == ';':
        p_end += 1

    old_block = out[p_start:p_end]
    n_old = old_block.count('partition@')
    if 'qcom,smem-part' in old_block:
        notes.append('partitions 已是 qcom,smem-part，跳过')
    else:
        out = out[:p_start] + NEW_PARTITIONS + out[p_end:]
        notes.append(f'partitions: fixed-partitions({n_old} 项) -> qcom,smem-part')

    # ---------- 2) bootargs ----------
    mb = re.search(r'[ \t]*bootargs-append\s*=\s*"[^"]*";', out)
    if mb:
        out = out[:mb.start()] + NEW_BOOTARGS + out[mb.end():]
        notes.append('bootargs-append -> ubi.mtd=rootfs root=/dev/ubiblock0_1 coherent_pool=2M')
    else:
        notes.append('!! 未找到 bootargs-append')

    # ---------- 3) &dp1 / &dp2 的 nvmem-cells ----------
    sub1 = re.sub(r'(nvmem-cells\s*=\s*<&)hw_mac_addr(\s+0\s*>\s*;)',
                  r'\1mac_addr_dp1\2', out, count=1)
    if sub1 != out:
        out = sub1
        notes.append('&dp1: nvmem-cells <&hw_mac_addr 0> -> <&mac_addr_dp1 0>')

    sub2 = re.sub(r'(nvmem-cells\s*=\s*<&)hw_mac_addr\s+1(\s*>\s*;)',
                  r'\1mac_addr_dp2 0\2', out, count=1)
    if sub2 != out:
        out = sub2
        notes.append('&dp2: nvmem-cells <&hw_mac_addr 1> -> <&mac_addr_dp2 0>')

    # 残留检查
    left = [ln for ln in out.splitlines() if 'hw_mac_addr' in ln]
    if left:
        notes.append(f'!! 仍有 {len(left)} 处 hw_mac_addr 残留，需人工处理')
        for ln in left:
            notes.append('     ' + ln.strip())

    # ---------- 4) 注释 ----------
    out2 = out.replace(
        '/* 19 个分区，后 4 个合并为 116.5MB rootfs（与 A 版一致） */',
        '/* 分区表由 SMEM(MIBIB) 提供，DTS 不再写死；由 qcomsmem 解析器读取 */')
    if out2 != out:
        out = out2
        notes.append('更新分区注释')

    return out, notes


def syntax_check(dts_abs):
    """用 dtc 做语法预检（不需要完整编译）"""
    print('\n=== DTS 语法预检 ===')
    dtc = shutil.which('dtc')
    if not dtc:
        print('  (未找到 dtc，跳过；可 apt install device-tree-compiler)')
        return None
    qcom_dir = os.path.dirname(dts_abs)
    base_dir = os.path.dirname(qcom_dir)
    cmd = [dtc, '-I', 'dts', '-O', 'dtb', '-o', '/dev/null', '-q',
           '-i', qcom_dir, '-i', base_dir, dts_abs]
    print('  $ ' + ' '.join(cmd))
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode == 0:
        print('  ✅ 语法 OK，无 undefined label / 括号错误')
        return True
    print('  ❌ 语法错误：')
    print((r.stderr or '').strip()[:3000])
    return False


def main():
    if not os.path.exists(DTS_REL):
        raise SystemExit(f'!! 找不到 {DTS_REL}\n   请在 OpenWrt 树根目录运行：cd ~/openwrt-qosmio/openwrt-ipq')

    dts_abs = os.path.abspath(DTS_REL)
    src = io.open(DTS_REL, encoding='utf-8').read()

    if '--revert' in sys.argv:
        bak = DTS_REL + '.bak'
        if not os.path.exists(bak):
            raise SystemExit('!! 没有 .bak 备份')
        shutil.copy2(bak, DTS_REL)
        print(f'已回滚: {DTS_REL}')
        syntax_check(dts_abs)
        return

    new, notes = transform(src)

    print('=== 变更说明 ===')
    for n in notes:
        print('  -', n)

    print('\n=== diff ===')
    sys.stdout.write(''.join(difflib.unified_diff(
        src.splitlines(True), new.splitlines(True),
        fromfile=DTS_REL + ' (原)', tofile=DTS_REL + ' (小分区)', n=3)))

    apply = '--apply' in sys.argv
    if apply:
        if not os.path.exists(DTS_REL + '.bak'):
            shutil.copy2(DTS_REL, DTS_REL + '.bak')
            print(f'\n已备份 -> {DTS_REL}.bak')
        io.open(DTS_REL, 'w', encoding='utf-8', newline='\n').write(new)
        print(f'已写入: {DTS_REL}')

    # 语法预检用最终内容
    if apply:
        syntax_check(dts_abs)
    else:
        print('\n(预览模式，未修改。加 --apply 实际写入并做语法预检)')


if __name__ == '__main__':
    main()