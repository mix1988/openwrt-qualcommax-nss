# 补丁与定制改动说明（PATCHES）

本文件对应的最近一次已发布固件为 **2026-12-28 重建** 的三机型固件，版本码 **`20261227-backports67-musl`**，源码构建提交为 `a88cd15e80`，内核为 6.18.68 + 7 条 6.18.69 稳定补丁。当前源码测试分支 `kernel-6.18.71` 已升级到 Linux 6.18.71、回移残余 CVE，并完成内核/mac80211 与包层补丁告警清零；2026-12-31 首次验证编译暴露包层诊断，修复后已重新编译成功（补丁告警 0；随后完成上一轮 181 条非补丁 warning 与旧全量 577 条编译器 warning 的根因清零，并做最终 clean 重编验证；提交 `6963820697` 追加清理残余构建工具告警并完成 r4 clean 重编（见工程记录 §8.10、§8.11）），**未刷机、未发布**。固件文件在 [GitHub Releases](https://github.com/mix1988/openwrt-qualcommax-nss/releases) 发布，本仓库保存源码、补丁和本说明。

- 目标机型：`xiaomi_cr880x`、`xiaomi_cr881x`、`cmcc_rax3000q`
- 上游基础：[qosmio/openwrt-ipq](https://github.com/qosmio/openwrt-ipq) 的 `swconfig-6.18` 分支，以及 OpenWrt `25.12-nss`
- 内核：6.18.71（当前源码分支，源码级；回移 50 条内核 CVE，另 3 条经源码核实不适用）；上一已发布版本为 6.18.68 + 7 条 Linux 6.18.69 稳定补丁
- backports / mac80211：6.18.67（297 个补丁；含 12 个无线 CVE 回移补丁，覆盖 10 条 CVE）
- NSS 驱动：12.5（`qca-nss-drv` / `qca-nss-dp` / `qca-nss-ecm`）
- ath11k 固件：WLAN.HK.2.7.0.1-01744

**实机验证状态（截至 2026-12-28，上一已发布 6.18.68 基线）**：只有 `xiaomi_cr880x` 已实机验证；`xiaomi_cr881x` 未实机测试；`cmcc_rax3000q` 的当前 6.18.68 基线未重新实机验证。更详细的状态、原理分析和已知限制见 [工程记录](docs/ENGINEERING.md) 第四节、第六节和第十节。本次 2026-12-28 的 rebuild 没有刷机。当前 `kernel-6.18.71` 源码分支首次验证编译暴露包层诊断，修复后已重新编译成功并生成镜像；**尚未实机验证**。

> 范围说明：本文件整理的是本仓库实际包含的定制/新增/关键补丁，以及本地构建所用外部 NSS feed 的增量。上游 OpenWrt / qosmio 自带的通用补丁系列仍保留在各包的 `patches/` 目录，不在这里逐条重复。
> 历史文档：`PATCHES-APPLIED-2026-11-06.md` 与 `RELEASE-2026-11-06.md` 对应 2026-11-06 的旧构建，仅作历史参考；当前版本以本文件为准。

## 一、三机型适配、BDF / caldata 与 coldboot

三台机型共用同一套源码和 `build-model.sh` 流程，差异集中在 DTS、设备镜像定义、BDF、board_id/caldata、网络与升级脚本。

- 设备树：
  - [ipq5018-cr880x.dts](target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq5018-cr880x.dts)
  - [ipq5018-cr881x.dts](target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq5018-cr881x.dts)
  - [ipq5018-rax3000q.dts](target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq5018-rax3000q.dts)
- 镜像与设备定义：[target/linux/qualcommax/image/ipq50xx.mk](target/linux/qualcommax/image/ipq50xx.mk)
- BDF 与 board_id/caldata：
  - [10-ath11k-board_id](target/linux/qualcommax/ipq50xx/base-files/etc/hotplug.d/firmware/10-ath11k-board_id)
  - [11-ath11k-caldata](target/linux/qualcommax/ipq50xx/base-files/etc/hotplug.d/firmware/11-ath11k-caldata)
  - [platform.sh](target/linux/qualcommax/ipq50xx/base-files/lib/upgrade/platform.sh)
  - [02_network](target/linux/qualcommax/ipq50xx/base-files/etc/board.d/02_network)
- BDF 源文件：
  - `xiaomi_cr880x`：[board-redmi_ax3000.ipq5018](package/firmware/ipq-wifi/src/board-redmi_ax3000.ipq5018)、`board-redmi_ax3000.qcn6122`
  - `xiaomi_cr881x`：[board-xiaomi_cr881x.ipq5018](package/firmware/ipq-wifi/src/board-xiaomi_cr881x.ipq5018)、`board-xiaomi_cr881x.qcn6122`
  - `cmcc_rax3000q`：[board-cmcc_rax3000q.ipq5018](package/firmware/ipq-wifi-cmcc_rax3000q/src/board-cmcc_rax3000q.ipq5018)、`board-cmcc_rax3000q.qcn6122`

### 1. 2.4G BDF 的板号与 PA 类型

| 目标机型 | 2.4G BDF | 板号与 PA 类型 |
|---|---|---|
| `xiaomi_cr880x` | `board-redmi_ax3000.ipq5018` | 板 16：M79，片内 PA（`0x11FD2 = 00`）；板 36：M81，片外 PA（`01`） |
| `xiaomi_cr881x` | `board-xiaomi_cr881x.ipq5018` | 板 35：M79，片内 PA（`00`）；板 36：M81，片外 PA（`01`） |
| `cmcc_rax3000q` | `board-cmcc_rax3000q.ipq5018` | 板 36：片外 PA（`01`） |

- **PA 类型没有因本次适配被改写**：M79 仍为片内 PA，M81 和 RAX3000Q 仍为片外 PA；`0x11FD2` 未改动，不存在把片外 PA 改成片内 PA 的情况。
- 2.4G BDF 的代数/生成标志已对齐：M79 使用 `0x212 = 01`，M81 / RAX3000Q 保持 `0x212 = 00`；`0x45C` 按对应世代设置为 `00`。RAX3000Q BDF 的本次修改只有校验字和 `0x45C`，`0x212` 与 PA 字段均未动。
- 5G 使用对应的 QCN6122 BDF，三机型各自独立，未与 2.4G BDF 混用。
- board_id 运行链路：CR880x 由 bdata 的 `wl_pa_type` 选择板 16/36，CR881x 由 U-Boot `cnss2.bdf_integrated` 选择板 35/36，RAX3000Q 在 DTS 固定 `qcom,board_id = 0x24`（板 36）。M81 的实际运行时取值依赖各自 bootloader/bdata，本轮未做硬件复测。

### 2. coldboot 与 Q6 内存布局

- IPQ5018（2.4G）与 QCN6122（5G）的 `coldboot_cal_mm`、`coldboot_cal_ftm`、`cbcal_restart_fw` 均为 `true`，构建后模块参数为：

  ```text
  ath11k nss_offload=1 frame_mode=2 cold_boot_cal=1
  ```

- 相关 ath11k 补丁见 `package/kernel/mac80211/patches/ath11k/`：201、202、203、213 等；其中 201/202/203 与 caldb 地址/大小处理有关，213 为 `board_id` 的 DT/fs/qmi 支持。
- 原先用于关闭 IPQ5018 coldboot 的 `907-wifi-ath11k-disable-coldboot-calibration-for-ipq5018.patch` **未包含在本树中**（相对 qosmio `25.12-nss` 比较时少这一条）。
- 之前的源码审计已核对双 radio 的 reserved-memory / BDF / caldb / m3-dump 内存区间；相关说明、注释与代码不一致项见 README §6.4。

## 二、mac80211 / ath11k / NSS 补丁栈

当前源码树包含 **297 个 mac80211 补丁**，其中 `nss/` 子目录 **125 个**、`nss/ath11k/` 子目录 97 个、`ath11k/` 子目录 27 个，以及 `security/` 子目录 12 个（无线 CVE 回移，见第四节）。上一版 2026-12-28 重建日志中的应用数量与当时的 284 个仓库文件一致；当前 297 个补丁已通过补丁栈应用验证，并在 2026-12-31 的 `xiaomi_cr880x` `cleanwifi` 重编中编译通过；尚未实机验证。

以 qosmio/openwrt-ipq 的 `25.12-nss` 分支为参考，按补丁文件名比较（只反映文件集合差异，不表示逐文件内容相同）：

| 目录 | 参考分支文件数 | 本树多出 | 本树未包含 | 本树当前 |
|---|---:|---:|---:|---:|
| `package/kernel/mac80211/patches/nss/` | 98 | 28 | 1（`342-mac80211-fix-unconditional-sta-usage.patch`） | 125 |
| `package/kernel/mac80211/patches/ath11k/` | 19 | 9 | 1（`907-wifi-ath11k-disable-coldboot-calibration-for-ipq5018.patch`） | 27 |

完整的新增文件清单见附录 A（`nss/`）和附录 B（`ath11k/`）。测试状态仍按 README 第四节的真实口径：只有 `xiaomi_cr880x` 当前基线做过实机验证。

- **无线 CVE 回移**：10 条 CVE 的 12 个补丁位于 `package/kernel/mac80211/patches/security/`；`Makefile` 会将其排在所有 NSS 补丁之后应用，因此不增加 `nss/` 的补丁数量。

重点方向：

- **coldboot / caldb**：`ath11k/` 中的 201、202、203、213；不再包含 907。
- **NSS 数据面与卸载**：`nss/ath11k/` 中的 999-909（NSS wifili ring depths）、999-994（不再把固件丢弃的 TX 报为失败）、999-995（REO cache flush 竞态）、999-996（AHB IRQ affinity）、999-997（firmware airtime fairness）、999-999（channel switch 前停止 vdev）、999-9999（pairwise key 原位替换）等。
- **稳定性 / 内存 / 固件交互**：999-942、999-952、999-957、999-960、999-985、999-986、999-987、999-9970、999-1000、999-1003，以及 999-99990~999-99993 的 RX 缓冲/REO 异常修复。
- **统计、监控与调试**：999-952（噪声底上报）、999-966（host peer RX 统计）、999-967（host monitor 元数据）、999-974/999-977、999-998、999-1000 等。
- 以上名称均来自实际补丁文件；完整路径与列表见附录和仓库目录。

## 三、NSS 驱动 / ECM / 数据面补丁

NSS 驱动源码和大部分补丁来自外部 feed `qosmio/nss-packages`（`feeds.conf` 使用 `NSS-12.5-K6.x` 分支；本次本地基线 HEAD 为 `0d970dbf0185e3f53709bd803e8a466598023c57`）。主仓库 `.gitignore` 排除了 `feeds/`，只单独跟踪了部分本地补丁，因此这里分两类列出：

### 1. 主仓库单独跟踪的 NSS 驱动补丁

- `feeds/nss_packages/qca-nss-drv/patches/`：10 个（0103、0105、0109、0110、0111、0113、0114、0116、0122、0150）。
- `feeds/nss_packages/qca-nss-ecm/patches/`：`0025-ecm-ppp-lockless-all.patch`。
- `package/kernel/qca-nss-dp/patches/`：4 个（`090-nss-dp-makefile-extra-cflags.patch`、`100-nss-dp-6.18-compat.patch`、`100-nss-dp-skip-gmac-start-on-override.patch`、`999-nss-dp-reassert-gmac-start-on-link-up.patch`）。

这些文件的完整名单见附录 F。

### 2. 本地 NSS feed 工作区增量（构建时实际使用）

本次构建使用的 `feeds/nss_packages` 还包含以下本地增量（其中一部分也由主仓库单独跟踪，见附录 F）：

- `qca-nss-drv/patches/`：32 个本地新增补丁（见附录 C；其中 10 个同时由主仓库跟踪）。
- `qca-nss-ecm/patches/`：4 个本地新增补丁（见附录 D；其中 `0025-ecm-ppp-lockless-all.patch` 同时由主仓库跟踪），并删除了旧的 `0025-ecm_interface-fix-ppp-deadlock-use-lockless-functions.patch`。
- `qca-nss-clients/patches/`：1 个本地新增补丁（见附录 E）。
- 此外还有 feed 内若干 `Makefile` 修改以及 `qca-nss-drv/scripts/` 等本地改动，不在此列为补丁文件。

> **可复现性提示**：附录 C/D/E 的补丁文件和上面的 feed 修改在本次构建中确实被使用，但当前 GitHub 主仓库并不包含全部这些文件；主仓库只跟踪了本节第 1 点列出的子集。若要从 GitHub 单独完整复现本版本，还需要补齐 NSS feed 本地状态。

NSS 驱动侧的重点本地修复（位于附录 C 和 F 中）包括：

- 0136 / 0139：复制固件前先 park core，以及 IPQ50xx 复位释放后的等待时序；
- 0138：先配置 core 时钟再 `set_rate`，并先使能再设置；
- 0150：TX skb 复用为 RX 缓冲时重置 truesize；
- 0103 / 0105 / 0109 / 0110 / 0111 / 0113 / 0114 / 0115 / 0116 / 0121 / 0122：N2H 几何边界、固件空 buffer、同步消息串行化、netdev 生命周期、命令缓冲大小、coredump 触发等加固；
- 0194 / 0195 / 0196 等：coredump、额外编译 flags、dummy netdev 等适配。

### 3. 包层补丁应用告警根因清零（2026-12-31，源码级，已重编验证）

- 2026-12-31 的 `xiaomi_cr880x` / `20261231` / `cleanwifi` 验证编译成功生成镜像，但暴露 5 个包 22 个补丁的 **40 条诊断**（3 条格式告警；37 条 hunk 告警：32 条纯 offset、5 条含 fuzz 且其中 `qca-ssdk 401 #2` 同时 offset 1 行）及 13 个 `.orig`。按 `dl/` 洁净源码与真实应用顺序重放后逐条复现。
- 根因修复（提交 `0cd08aa675`）：全部 22 个补丁按 pre/post 快照重新生成并保留作者信头。刷新陈旧行号；`qca-nss-drv 0114/0115` 从 NSS 14.0 版本化路径归一为当前路径，`0115` 的重复上下文增加前导锚点以唯一落到 interface 函数；`qca-ssdk 400/401/402` 恢复 EOF 换行并修正 400/401 的畸形 hunk；`qca-nss-dp 100` 补齐被截断的尾上下文（3 前缀/1 后缀的非对称 hunk 会被 GNU patch 要求位于文件末尾，导致非 EOF 处 fuzz 2）；`qca-nss-ecm 0027` 删除 EOF 不存在的空行上下文。
- 验证：5 个包 117 个补丁（qca-ssdk 7、qca-nss-dp 4、qca-nss-drv 63、qca-nss-ecm 22、iproute2 21）完整重放 0 fuzz、0 offset、0 失败、0 格式告警、`.orig=0`、`.rej=0`；5 个包最终源码树（2,314 个文件）与修复前逐字节一致。修复后清理 5 个包并执行 `./build-ver.sh xiaomi_cr880x 20261231 cleanwifi`，重编成功：实际日志 117 个补丁全部重新应用，补丁告警 0、`.orig/.rej=0`，实际构建源码与重放 postimage 一致，产物 sha256 校验通过；**未刷机**。构建报告：`E:\work\archive\kernel-6.18.71-build-20261231-r2\BUILD-RESULT-20261231-r2-xiaomi_cr880x.md`。
- 编译 warning 边界（后续已处理）：上一轮 r2 日志的 181 条非补丁类 warning 与旧全量 577 条目标编译器 warning 已在 2026-12-31 后续根因清理中全部清零；最终 clean 重编日志中 181 类、编译器 `[-W]`、patch 告警与 fatal 均为 0。完整分类、构建证据、72 条非本轮口径工具提示及 CMake/FIT dtc 提示见工程记录 §8.10；后续追加清理见 §8.11。
- 持久化边界：22 个修复文件中，13 个主仓库已跟踪（7 个包补丁 + 6 个 qca-nss-drv feed 补丁）随 `0cd08aa675` 持久化；其余 9 个本地 feed-only 补丁（qca-nss-drv 0034/0036/0037/0106/0107/0115/0123/100 与 qca-nss-ecm 0027）已原位修复并归档，未扩大主仓库跟踪范围。完整证据与根因表见 `E:\work\archive\kernel-6.18.71-package-patch-fixes-20261231\`。

## 四、内核与安全补丁

### 1. 上一基线的内核安全补丁（7 条，已并入 6.18.71 并移除）

以下文件位于 `target/linux/generic/backport-6.18/`，来自 Linux 6.18.69 stable。升级到 6.18.71 时这 7 个文件已删除；这些修复已包含在主线中，不再需要单独回移。

| 编号 | 文件 | 修复 |
|---|---|---|
| 900 | `900-net-ipv6-fix-potential-UAF-caused-by-ip6_forward_proxy_check.patch` | IPv6 转发代理路径 UAF |
| 901 | `901-netfilter-nf_conntrack_reasm-limit-extension-header-parsing.patch` | `nf_conntrack_reasm` 扩展头解析无迭代上限 |
| 902 | `902-netfilter-nf_conntrack_reasm-dont-set-transport-header-to-frag.patch` | 不把 transport header 重置为 fragment header |
| 903 | `903-netfilter-conntrack-limit-master-chain-depth.patch` | conntrack master 链深度无限制 |
| 950 | `950-net-make-skb_ext_put_sp-idempotent.patch` | `skb_ext_put_sp()` 幂等化 |
| 951 | `951-net-make-skb_ext_put_mctp-idempotent.patch` | `skb_ext_put_mctp()` 幂等化 |
| 952 | `952-net-fix-xfrm_state-refcount-underflow-and-leak-in-skb_ext-COW.patch` | `skb_ext` COW 的 `xfrm_state` 引用计数下溢 |

### 2. 当前源码分支：Linux 6.18.71 CVE 回移与补丁告警清零（2026-12-30/31，源码级；重编验证见 §三.3）

- 分支：`kernel-6.18.71`；内核升级提交 `9df9d9ab32`，无线 CVE 提交 `2001791ade`，首轮内核 CVE 提交 `b5da82155d`，扩展复核补丁提交 `d61cee09a3`；fuzz 上下文修复 `2301d5775c`，IRDMA 依赖顺序修正 `cf0ef0fe55`；全量补丁告警修复提交 `930e5ce48c`，offset 机械清零提交 `04faa33086`。
- 内核：`target/linux/generic/kernel-6.18` 已更新为 `.71`，源码包 SHA256 与 OpenWrt 6.18.71 一致（`d11c81147c62c5e79497a5b21c53e157cc76ffca768b677f52d8433664896536`）。7 条旧 6.18.69 cherry-pick 已移除。
- 最终统计：共回移 **50 条内核 CVE**（53 个 `9999-*` 补丁文件）和 **10 条无线 CVE**（12 个补丁）；另 **3 条内核 CVE 经源码核实不适用**。本轮复核覆盖 2026-12-16–12-30 的 **1,174 条 linux-cve-announce 公告**。
- 首轮（2026-12-29，552 条口径）：31 条内核残余 + 10 条无线 CVE；处置为 29 条内核回移 + 10 条无线回移 + 2 条内核 N/A（146287、146381）。
- 扩展复核（2026-12-30，补审 12/16、12/21、12/29、12/30 共 622 条，合并去重后 1,174 条）：新增 22 条内核残余——21 条回移（24 个补丁）+ 1 条 N/A（157779）。新增批次中另有 11 条 CVE.org 原始“6.18.71 affected”是版本范围重叠误报，修复 SHA/标题均已在 6.18.66–71 ChangeLog 中出现。旧 552 条的 463 条 6.18.y 修复项均有 SHA 或标题证据，未发现“判已修但缺证据”的漏网项；此前未评估的 CVE-2026-146180 已核实由 6.18.68 修复，无需补丁。

**首轮 29 条内核 CVE 补丁**（`target/linux/qualcommax/patches-6.18/9999-01..29`）：

`CVE-2026-146249`、`CVE-2026-146257`、`CVE-2026-146259`、`CVE-2026-146264`、`CVE-2026-146267`、`CVE-2026-146367`、`CVE-2026-156728`、`CVE-2026-157452`、`CVE-2026-157483`、`CVE-2026-157496`、`CVE-2026-157509`、`CVE-2026-157527`、`CVE-2026-157528`、`CVE-2026-157529`、`CVE-2026-157530`、`CVE-2026-157541`、`CVE-2026-157577`、`CVE-2026-157580`、`CVE-2026-157582`、`CVE-2026-157587`、`CVE-2026-157596`、`CVE-2026-157599`、`CVE-2026-157600`、`CVE-2026-157601`、`CVE-2026-157628`、`CVE-2026-157649`、`CVE-2026-157651`、`CVE-2026-157667`、`CVE-2026-157671`

依赖顺序：SMB Direct `146259 → 146267 → 146257 → 146264`；AMT `157530 → 157529 → 157528 → 157527`；RDMA 按 **`157600 → 157599`**（`9999-22`/`9999-23`，157599 使用 157600 新增的 `IRDMA_HW_PAGES_PER_PAGE`）；其余从 `9999-10` 起按 CVE 编号升序（不含上述依赖对）。`CVE-2026-157541` 的 `dwmac4_dma.h` hunk 已按 6.18.71 本地宏布局刷新上下文，`fuzz=0` 可应用且结果逐字节一致。

**扩展复核新增 21 条内核 CVE 补丁**（`target/linux/qualcommax/patches-6.18/9999-30..53`，24 个补丁）：

`CVE-2026-145929`、`CVE-2026-145952`、`CVE-2026-157704`、`CVE-2026-157707`、`CVE-2026-157734`、`CVE-2026-157751`、`CVE-2026-157760`、`CVE-2026-157754`、`CVE-2026-157765`、`CVE-2026-157777`、`CVE-2026-157817`、`CVE-2026-157821`、`CVE-2026-157839`、`CVE-2026-157846`、`CVE-2026-161600`、`CVE-2026-161608`、`CVE-2026-161622`、`CVE-2026-161623`、`CVE-2026-161662`、`CVE-2026-161700`、`CVE-2026-161733`

- `CVE-2026-157817` 含 2 个补丁（fuse root lookup count 前置 + virtiofs 修复）；`CVE-2026-161623` 含 3 个补丁（stmmac EST/TAPRIO 前置 ×2 + 修复本体）。
- `CVE-2026-157754` 依赖 `CVE-2026-157760`；157760 修复以 `9999-36` 只应用一次，157754 的重复前置补丁未复制，最终修复为 `9999-37`。

**3 条经源码核实不适用的内核 CVE**：

| CVE | 结论与证据 |
|---|---|
| `CVE-2026-146287` | 修复所针对的 MPTCP accept 时 memcg 重复计费路径（`mptcp_graft_subflows` / `__mptcp_inherit_memcg` / `mptcp_charge_subflow`）在 6.18.71 中不存在；未应用原补丁。 |
| `CVE-2026-146381` | 6.18.71 的 `pci_write_legacy_io()` 已有 `security_locked_down(LOCKDOWN_PCI_ACCESS)` 检查，legacy mmap 路径也已有检查；不存在被修复的缺失 lockdown 状态；未应用原补丁。 |
| `CVE-2026-157779` | 6.18.71 中不存在 `kfd_profiler_pmc()`、KFD profiler/PMC ioctl 或相关 UAPI；`grep` 仅命中不相关的 PM4 perfcounter 枚举和版本注释；未应用补丁。 |

**10 条无线 CVE 回移**（`package/kernel/mac80211/patches/security/999-950..999-961`，12 个补丁）：

`CVE-2026-146311`、`CVE-2026-146312`、`CVE-2026-146313`、`CVE-2026-146314`、`CVE-2026-157680`、`CVE-2026-157681`、`CVE-2026-157682`、`CVE-2026-157683`、`CVE-2026-157684`、`CVE-2026-157685`。其中 `CVE-2026-157684` 由 2 个前置补丁 + 1 个修复本体组成（`999-958..999-960`）。

**补丁告警复核与清零（2026-12-31）**：

- 复核范围：完整补丁栈 1,134 个补丁中 **200 个补丁、917 条告警 hunk**（37 个 fuzz 补丁/47 条 fuzz hunk；163 个仅 offset 补丁/870 条 hunk），0 应用失败。
- 修复 4 处实际错位：`999-906 #4`（应写 qcn6122 的 `num_vdevs_peers` 落入 qca6698aq）、`999-907 #2`（qcn9074 → ipq5018，纳入 999-1003 的 `.ap_ul_mu_broken` 上下文）、`999-907 #3`（qca6698aq → qcn6122）、`371 #2`（`include/linux/ieee80211.h` → `include/linux/ieee80211-eht.h`）。均以 pre/post 快照和上游历史版本核对。
- 其余 34 个 fuzz 补丁刷新上下文/行号；修正 `984 #16`、`0902 #1` 的 hunk 计数/上下文缺陷；`237-006` 末尾悬空 mac.c 文件头随刷新移除（其重复 dead branch 已由 `5fb4b3a8d1` 有意删除，未恢复）。修复提交 `930e5ce48c`。
- 阶段一复核后全栈 fuzz=0、0 失败；剩余 **603 条仅 offset 告警**来自 **163 个未改补丁**，hunk 集合与修改前完全一致（其中 18 个本轮 CVE 补丁 50 条），逐条核验为当前上下文的精确匹配。mac80211 最终源码相对复核前仅 3 个文件发生预期变化，内核公共文件内容无差异；内核与 mac80211 补丁栈均验证通过。**未编译、未刷机**。
- 后续机械清零（提交 `04faa33086`）：对 163 个补丁、603 条 hunk，仅按 GNU patch 报告的行偏移更新 hunk 头 old/new 起始行号（+603/−603；hunk 正文、上下文、增删行与文件模式不变）。163 个补丁均以 `-F0` 在 pre/post 快照逐补丁重放通过；重跑两条全栈共 1,134 次应用，0 fuzz、0 offset、0 失败，内核与 mac80211 均 `.rej=0`、`.orig=0`（此前 51/60），最终源码树与刷新前逐字节一致。**未编译、未刷机**。

**验证与边界**：

- 6.18.71 完整内核补丁栈（generic backport/pending/hack + qualcommax + 53 个内核 CVE 补丁）在全新解压树中应用通过，`.rej=0`、`.orig=0`（最终）。29+24 个内核 CVE 补丁均 `fuzz=0`，日志无失败。
- 完整 backports 6.18.67 mac80211 补丁栈（含新增 `security/` 12 个补丁）在全新解压树中应用通过，`.rej=0`、`.orig=0`（最终）；12 个无线 CVE 补丁均 `fuzz=0`。
- 最终全栈：1,134 次补丁应用全部通过，0 fuzz、0 offset、0 失败；刷新前后最终源码树逐字节一致。
- **上述内核/无线 CVE 与内核告警修复在完成时尚未编译、未刷机、未实机验证**，`main` 未动；2026-12-31 后续验证编译与包层补丁诊断清零见 §三.3。
- 截至 2026-12-31 10:34，6.18.y 最新仍为 **6.18.71**（2026-12-23 发布）；6.18.72 未发布，未给出确定日期。

### 3. 包安全补丁与版本升级

- OpenWrt v25.12.7 的 **62 个包补丁**：procd 4、ustream-ssl 2、hostapd 6、busybox 14、dnsmasq 36；文件位于各自包的 `patches/` 目录。
- 安全版本升级包括：uhttpd、mbedtls、dropbear、odhcpd、iwinfo、zlib、libubox、ucode、ca-certificates、curl；另有 procd、hostapd/wpad、busybox、dnsmasq 以补丁形式跟进。具体版本、CVE 与判定见 README §8.1 和 §8.3。
- musl CVE 补丁：[`007-regex-avoid-int-overflow-in-regcomp.patch`](toolchain/musl/patches/007-regex-avoid-int-overflow-in-regcomp.patch)。

### 4. 全锥形 NAT（fullcone）

- [`984-add-sonic-fullcone-support.patch`](target/linux/generic/hack-6.18/984-add-sonic-fullcone-support.patch)
- [`986-add-sonic-fullcone-to-nft.patch`](target/linux/generic/hack-6.18/986-add-sonic-fullcone-to-nft.patch)
- 配套说明与上游参考代码见 README §1.1。

## 五、其他定制组件与构建脚本

这些项目不是单纯的 `.patch` 文件，但属于本仓库相对上游的定制，随源码一同维护：

- `package/gh-ipopt` 与 `package/luci-app-gh-ipopt`：GitHub IP 优选守护及 LuCI 界面。
- `q6dumpd`：Q6 固件崩溃转储守护（`target/linux/qualcommax/base-files/usr/sbin/q6dumpd`）。
- `build-model.sh`：按机型切换配置和编译；每次会清 `ipq-wifi` / `ipq-wifi-cmcc_rax3000q` 缓存、清旧的 `openwrt-*.bin/.ubi/.itb/.manifest` 产物，`cleanwifi` 还会强制重建 mac80211/backports。
- 内存/系统调优：`slab_max_order=1`、`zram_size_mb=128`、`vm.panic_on_oom=0` 等，见 README §7。

## 六、上一版（2026-12-28）构建与镜像核对

> 本节记录已发布的 6.18.68 基线；当前 `kernel-6.18.71` 分支已完成最终重编验证（补丁告警 0、非补丁 warning 目标清零），但尚未实机验证，以下结果仍仅对应旧 6.18.68 基线。

2026-12-28 对三台机型的源码提交 `a88cd15e80` 使用 `./build-model.sh <机型> cleanwifi` 重新构建（每次都会清 mac80211 和 BDF 缓存），三份产物均 `build_rc=0`。

- 三份 manifest 均显示 `base-files - 2~a88cd15e80`、`kernel - 6.18.68~...-r1`、`kmod-ath11k - 6.18.68.6.18.67-r1`、`uhttpd - 2026.11.05~93b05e0b-r3`。
- 从三份最终 sysupgrade 镜像中解出 rootfs 后逐项比较：
  - IPQ5018 与 QCN6122 的 `board-2.bin` 与对应源码 BDF **逐字节一致**；
  - 从镜像 BDF 提取的 2.4G 板号/PA 字段与上表一致，且 M79/M81/RAX 的 PA 类型未被改写；
  - `11-ath11k-caldata`、`10-ath11k-board_id`、`platform.sh`、`02_network` 均与源码一致；
  - 三个镜像的 `/etc/modules.d/ath11k` 均为 `ath11k nss_offload=1 frame_mode=2 cold_boot_cal=1`；
  - 三份镜像内 `/etc/openwrt_version` 均为 `20261227-backports67-musl`；
  - 最终编译源码中 IPQ5018 与 QCN6122 的 `coldboot_cal_mm`、`coldboot_cal_ftm`、`cbcal_restart_fw` 均为 `true`。
- 所有固件及 manifest 的 SHA256 见发布资产中的 `SHA256SUMS.txt`。本说明所在的文档提交只增加说明，不改变固件代码。

**未进行**：本轮没有刷机，也没有新增三机型的实机无线测试记录；不能把这次 rebuild 记成三机型均已实机验证。

## 七、既有非补丁类 warning 根因清零（181 条目标口径，2026-12-31，clean 重编验证）

2026-12-31 对上一轮 r2 日志的 181 条非补丁类 warning 与旧全量日志的 577 条既有编译器 warning 完成根因修复，并以清空整个 `KERNEL_BUILD_DIR` 后的 `./build-ver.sh xiaomi_cr880x 20261231 cleanwifi` 重编验证。最终日志中 181 类逐项为 0、编译器 `[-W]` 为 0、patch 应用告警与 fatal 均为 0；93 个主 `.ko` 全部保留 `description=`。完整记录见工程记录 §8.10 与归档 `E:\work\archive\kernel-6.18.71-build-20261231-nonpatch-warn\WARNINGS-CLEANUP-REPORT.md`。

- 181 类修复落点：Makefile 依赖 47（导入 hardware-support、补 panthor firmware、恢复 kmod-lib-crc32c/kmod-echo、修正 feed 依赖）、modpost 描述 90（204-module_strip 保留描述 + swconfig）、iproute2 UAPI 重定义 23 + libmnl #warning 1（501、libmnl/HAVE_MNL）、ninja jobserver 6（rules.mk）、ppp libtool 6（install-only flags）、ld.bfd retpoline 2（msd_lite 001）、kmod 空包 2（crypto.mk、kernel.mk）、make jobserver 2（subdir.mk、kernel-defaults.mk）、confdata format-overflow 2（mac80211 006）。
- 旧全量 577 条编译器 warning：linux-atm 452（702–714；clean 构建补充的 arp.c 已加入 702、宿主工具告警在 715，707 改为只改 .l 由 flex 生成 .c 并保留 yywrap）、iptables 96（810/820/830）、iproute2 24（501/libmnl）、backports kconf 2（006）、miniupnpd 2（feed 001）、ppp 1（503）。
- 同时回移 OpenWrt `87215b42ce`（package-metadata: drop self-referencing rank from depends-on gates），消除 weechat/mpd 的 Kconfig 自引用自环。
- 当前相关补丁数：mac80211 297、iproute2 22、iptables 11、linux-atm 25、ppp 17、msd_lite 2、miniupnpd 1（feed）。
- 残留（不在 181/577 口径内，未新增抑制手段）：按本轮审计脚本口径最终日志有 72 条工具提示（libtool staging 35、autoconf/automake 20、configure 11、Clock skew 6），另有 3 行 `autoreconf: export WARNINGS=` 非告警文本；口径外还有 1 条 msd_lite CMake CMP0177 开发者策略提示和 2 条 FIT `config@mp02.1` 的 dtc `unit_address_vs_reg` 提示（r3 阶段，均非本轮引入，详见工程记录 §8.10；后续追加清理与 r4 残余见 §8.11 与第八节）。
- 代码提交 `af2121f084` 与 `fbf14031af`；feeds 本地改动与文档记录一并提交（feeds-state）。未刷机；hardware-support 的完整 procd 集成、组归属迁移与 44 个 6.12 target 的同步仍是后续边界。

## 八、残余构建工具告警追加清理（2026-12-31，commit 6963820697，r4 clean 重编）

在 181/577 目标清零后，r3 日志还保留 72 条非目标工具提示、1 条 msd_lite CMake CMP0177 提示和 2 条 FIT dtc 提示。提交 `6963820697`（`package: clear remaining build-tool warnings`，5 files，+67/−3）追加处理可安全根因处理的项：

- **msd_lite**：新增 `package/msd_lite/patches/002-cmake-policy-cmp0177.patch`，在 CMake 4.2 下显式将 CMP0177 设为 NEW，消除开发者策略提示；单包 clean 重编 warning=0，安装文件仍为 `/etc/msd_lite/msd_lite.conf.sample` 与 `/usr/bin/msd_lite`。
- **linux-atm**：现有 200/300 补丁已同时修改 Makefile.am 与 Makefile.in，移除不必要的 `PKG_FIXUP:=autoreconf`，20 条 autoconf/automake 弃用提示及 export 行消失；去掉不支持的 `--disable-nls`；设置 `MANIFEST_TOOL=:` 避免宿主 `mt` 探测；install 阶段使用 `LIBTOOLFLAGS=--no-warnings`，并新增 `package/network/utils/linux-atm/patches/716-linux-atm-libtool-no-warnings.patch` 给旧 ltmain 补上该标准选项（不传时默认仍警告）。单包最终只余 atmoamd 1 条。
- **iptables**：`Build/Configure` 改为 `$(call Build/Configure/Default,)`，不再把 `libxtables` 作为裸参数传入；去掉不支持的 `--disable-nls`；`MANIFEST_TOOL=:` 同时放入 `CONFIGURE_VARS` 与 `MAKE_FLAGS`，覆盖 `config.status --recheck` 的第二次 configure；install 阶段抑制 libtool staging finish 提示。共清除 6 条 libtool、2 条 configure 参数、1 条裸参数与 1 条 cross-tools。
- **ppp**：删除不支持的 `--with-static-pcap`、去掉 `--disable-nls`；`MANIFEST_TOOL=:` 同样覆盖主 configure 与子 make；保留既有 install 阶段 libtool 提示。
- 单包迭代、失败修复和日志索引见 `r4-build/package-test-summary.md`；旧 libtool 不接受 `--no-warnings` 的失败在 `r4-build/after-fix4-linux-atm-compile.log`，由 716 修复后 fix5 通过。
- 当前相关补丁数：mac80211 297、iproute2 22、iptables 11、linux-atm **25**、ppp 17、msd_lite **2**、miniupnpd 1（feed）。
- r4 clean 构建（从 `6963820697` 开始）：2026-12-31 19:41:27–19:49:36 CST，rc=0，489 s；先 clean `target/linux` 及 `ucode`、`uhttpd`、`msd_lite`、`miniupnpd`、`linux-atm`、`iptables`、`iproute2`、`ppp`。主 make 日志 20,186 行（SHA256 `c2f9e984dd27c045095b96e862399e5dc7b08fbdb2d904183bc8e46b6361c83d`），`build-ver.sh` 标准输出 SHA256 `520c486ccd182577a9ca78d8df3d0939bf4f4cdbb033ba01e74512336c700a7f`。
- 181/577、编译器 `[-W]`、patch 应用告警与 fatal 仍均为 0；93 个主 `.ko` 的 `description=` 全部保留、`.orig/.rej=0`，9 个包（含 6 个旧告警包）有实际 compile 记录，`sha256sum -c sha256sums` 8/8 OK。
- 最终残余：atmoamd 配置提示 1 条、FIT dtc `config@mp02.1` 命名提示 2 条、宿主 Clock skew 相关提示 10 行（主日志 8 + build-ver 标准输出 2）；主日志另有 2 行 `autoreconf: export WARNINGS=` 非告警文本。未用 `-Wno`/日志过滤掩盖；install 阶段 libtool 抑制仅用于已确认的 staging 误报。完整结果见工程记录 §8.11 与 `E:/work/archive/kernel-6.18.71-build-20261231-nonpatch-warn/WARNINGS-CLEANUP-ROUND2-REPORT.md`。

## 附录 A：相对于 `qosmio/openwrt-ipq` `25.12-nss` 多出的 `nss/` 补丁（28 个）

以下为 `package/kernel/mac80211/patches/nss/` 中按文件名比较多出的文件（未包含上游的 `342-mac80211-fix-unconditional-sta-usage.patch`）：

- 999-1000-ath11k-add-wmi-param-debugfs.patch
- 999-1003-ath11k-disable-ul-ofdma-on-ipq5018-ap.patch
- 999-803-ath11k-dev-set-threaded-enum.patch
- 999-804-ath11k-iommu-api-and-errcheck.patch
- 999-909-ath11k-ring-depths-for-nss-wifili.patch
- 999-942-ath11k-complete-256M-memory-profile.patch
- 999-952-wifi-ath11k-report-the-calibrated-noise-floor-on-IPQ5018-QCN6122.patch
- 999-957-ath11k-nss-give-the-hybrid-bus-radio-its-BAR.patch
- 999-960-ath11k-halve-link-desc-pool-on-256M.patch
- 999-964-wifi-ath11k-add-the-UK-5.8-GHz-band-missing-from-the-fw-regdb.patch
- 999-966-wifi-ath11k-request-host-peer-rx-statistics.patch
- 999-967-wifi-ath11k-complete-host-monitor-metadata.patch
- 999-974-wifi-ath11k-report-in-flight-tx-frames-when-the-datapath-is-freed.patch
- 999-977-wifi-ath11k-log-a-recovered-radio-without-the-warning-rate-limit.patch
- 999-985-wifi-ath11k-move-rx_channel-with-a-channel-switch.patch
- 999-986-wifi-ath11k-refuse-a-mesh-vif-under-nss-offload.patch
- 999-987-wifi-ath11k-fill-the-802.11-header-rx-descriptor-ops-for-IPQ5018.patch
- 999-994-ath11k-do-not-report-fw-dropped-tx-as-failed.patch
- 999-996-ath11k-hint-ahb-irq-affinity.patch
- 999-997-ath11k-support-firmware-airtime-fairness.patch
- 999-9970-ath11k-report-the-tx-rate-that-rate-control-chose.patch
- 999-998-ath11k-add-wmi-services-debugfs.patch
- 999-999-wifi-ath11k-stop-every-vdev-before-channel-switch.patch
- 999-9999-wifi-ath11k-replace-a-pairwise-key-in-place.patch
- 999-99990-wifi-ath11k-refill-the-rx-buffers-of-a-reap-that-completed-no-msdu.patch
- 999-99991-wifi-ath11k-decide-for-each-reo-exception-entry-whether-it-is-dropped.patch
- 999-99992-wifi-ath11k-return-the-link-descriptor-of-a-dropped-rx-fragment.patch
- 999-99993-wifi-ath11k-free-the-rest-of-an-msdu-whose-length-ends-early.patch

## 附录 B：相对于 `qosmio/openwrt-ipq` `25.12-nss` 多出的 `ath11k/` 补丁（9 个）

- 202-wifi-ath11k-honour-caldb-addr-when-coldboot-disabled.patch
- 203-wifi-ath11k-clamp-caldb-size-from-dt.patch
- 213-ath11k-board_id-from-fs.dt.qmi.patch
- 991-ath11k-stop-CE-RX-replenish-timer.patch
- 993-ath11k-reg-tolerates-a-radioless-pdev.patch
- 995-ath11k-copy-first-frag-desc-before-queuing.patch
- 998-ath11k-program-REO-MISC_CTL-on-IPQ5018.patch
- 999-ath11k-add-unit-test-cmd-debugfs.patch
- 999-ath11k-amsdu.patch

> 参考分支包含 `907-wifi-ath11k-disable-coldboot-calibration-for-ipq5018.patch`，本树则不包含它（见上表）；因此 IPQ5018 的 coldboot 保持启用。

## 附录 C：本地 NSS feed 的 `qca-nss-drv` 新增补丁（32 个，未全部进入主仓库）

以下路径相对于 `feeds/nss_packages/`：

- qca-nss-drv/patches/0034-nss_init-terminate-nss_dt_ids.patch
- qca-nss-drv/patches/0036-nss-drv-bound-the-conn-sync-many-count-by-the-message-length.patch
- qca-nss-drv/patches/0037-nss-drv-bound-conn-sync-many-by-the-validated-receive-buffer.patch
- qca-nss-drv/patches/0101-nss_data_plane-fix-rmmod-panic-on-double-unregister.patch
- qca-nss-drv/patches/0103-nss_core-fix-fraglist-skb-truesize-underaccounting.patch
- qca-nss-drv/patches/0104-nss_shaper-add-the-11.4-per-node-stats-wire-format.patch
- qca-nss-drv/patches/0105-nss_core-back-fw-empty-buffer-payloads-with-kmalloc.patch
- qca-nss-drv/patches/0106-nss_init-tear-down-module-global-registrations-on-exit.patch
- qca-nss-drv/patches/0107-nss_hal-hold-the-core-in-reset-on-device-remove.patch
- qca-nss-drv/patches/0108-nss_coredump-dump-the-whole-firmware-log-ring.patch
- qca-nss-drv/patches/0109-nss_phys_if-serialise-sync-message-responses.patch
- qca-nss-drv/patches/0110-nss_data_plane-do-not-skip-open-after-a-failed-close.patch
- qca-nss-drv/patches/0111-nss_core-bound-the-N2H-descriptor-geometry.patch
- qca-nss-drv/patches/0113-nss-drv-bound-firmware-supplied-indices-in-two-stats-paths.patch
- qca-nss-drv/patches/0114-nss_core-close-the-N2H-netdev-lifetime-race.patch
- qca-nss-drv/patches/0115-nss_shaper-drain-the-interface-bounce-callback-on-unregister.patch
- qca-nss-drv/patches/0116-nss_core-size-the-command-buffer-to-the-message.patch
- qca-nss-drv/patches/0120-nss_hal-ipq50xx-deassert-all-ubi0-reset-lines.patch
- qca-nss-drv/patches/0121-nss_vlan-refuse-messages-until-the-handler-is-registered.patch
- qca-nss-drv/patches/0122-nss_init-allow-triggering-the-coredump-without-the-debug-sysctl.patch
- qca-nss-drv/patches/0123-nss_coredump-allow-dumping-the-firmware-log-ring-on-demand.patch
- qca-nss-drv/patches/0136-nss_hal-park-the-core-before-copying-the-firmware-over-it.patch
- qca-nss-drv/patches/0137-nss_meminfo-map-the-block-table-non-cacheable.patch
- qca-nss-drv/patches/0138-nss_hal-ipq50xx-configure-the-core-clock-first-and-enable-before-set_rate.patch
- qca-nss-drv/patches/0139-nss_hal-ipq50xx-wait-for-the-reset-deassert-to-settle.patch
- qca-nss-drv/patches/0141-nss_freq-count-idle-samples-in-the-cpu-utilization-average.patch
- qca-nss-drv/patches/0142-nss_n2h-refuse-the-pbuf-sysctls-before-the-core-is-up.patch
- qca-nss-drv/patches/0150-nss_core-reset-truesize-when-reusing-a-tx-skb-as-a-receive-buffer.patch
- qca-nss-drv/patches/0194-nss_coredump-do-not-panic-on-firmware-coredump-by-default.patch
- qca-nss-drv/patches/0195-nss-drv-append-extra-cflags.patch
- qca-nss-drv/patches/0196-nss-drv-init-dummy-netdev-static.patch
- qca-nss-drv/patches/100-nss-data-plane-no-override.patch

## 附录 D：本地 NSS feed 的 `qca-nss-ecm` 新增补丁（4 个）

以下路径相对于 `feeds/nss_packages/`：

- qca-nss-ecm/patches/0025-ecm-ppp-lockless-all.patch
- qca-nss-ecm/patches/0026-ecm-append-extra-cflags.patch
- qca-nss-ecm/patches/0027-ecm-timer-delete-sync.patch
- qca-nss-ecm/patches/0028-ecm-age-idle-udp-at-the-conntrack-rate.patch

## 附录 E：本地 NSS feed 的 `qca-nss-clients` 新增补丁（1 个）

以下路径相对于 `feeds/nss_packages/`：

- qca-nss-clients/patches/0034-nss-clients-no-bonding-on-6.18.patch

## 附录 F：主仓库单独跟踪的 NSS 驱动补丁

`qca-nss-drv`（`feeds/nss_packages/qca-nss-drv/patches/`）：

- 0103-nss_core-fix-fraglist-skb-truesize-underaccounting.patch
- 0105-nss_core-back-fw-empty-buffer-payloads-with-kmalloc.patch
- 0109-nss_phys_if-serialise-sync-message-responses.patch
- 0110-nss_data_plane-do-not-skip-open-after-a-failed-close.patch
- 0111-nss_core-bound-the-N2H-descriptor-geometry.patch
- 0113-nss-drv-bound-firmware-supplied-indices-in-two-stats-paths.patch
- 0114-nss_core-close-the-N2H-netdev-lifetime-race.patch
- 0116-nss_core-size-the-command-buffer-to-the-message.patch
- 0122-nss_init-allow-triggering-the-coredump-without-the-debug-sysctl.patch
- 0150-nss_core-reset-truesize-when-reusing-a-tx-skb-as-a-receive-buffer.patch

`qca-nss-ecm`（`feeds/nss_packages/qca-nss-ecm/patches/`）：

- 0025-ecm-ppp-lockless-all.patch

`qca-nss-dp`（`package/kernel/qca-nss-dp/patches/`）：

- 090-nss-dp-makefile-extra-cflags.patch
- 100-nss-dp-6.18-compat.patch
- 100-nss-dp-skip-gmac-start-on-override.patch
- 999-nss-dp-reassert-gmac-start-on-link-up.patch

---

各补丁的原始作者、上游来源、测试记录和许可信息见 [工程记录](docs/ENGINEERING.md) 及对应补丁文件头；本文件只按当前树整理应用清单。
