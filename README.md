# OpenWrt qualcommax NSS 基线

面向 Qualcomm **IPQ50xx（IPQ5018 + QCN6122）** 的 OpenWrt NSS 基线，派生自 [qosmio/openwrt-ipq](https://github.com/qosmio/openwrt-ipq) 的 `swconfig-6.18` 分支。当前编译目标为 `xiaomi_cr880x`、`xiaomi_cr881x`、`cmcc_rax3000q`，同时保留 qualcommax 其他设备的上游定义。

上游 qosmio 当前 [README](https://github.com/qosmio/openwrt-ipq/blob/main-nss/README.md) 仍把 IPQ50xx NSS 视为实验性支持；本仓库聚焦这一平台三机型的可用性、安全加固与内存调优。完整调查、实测数据和历史记录见[工程记录](docs/ENGINEERING.md)。

## 亮点

- **xiaomi_cr880x 已实测通过**：NSS WiFi（AP / STA）、PPE / 路由、PPPoE、VLAN 与桥接卸载均已验证。
- **NSS 补丁栈**：`package/kernel/mac80211/patches/nss/` 共 125 个补丁，比上游 qosmio 的 98 个净增 27 个，相关适配包括 IPQ50xx 双 radio、AP_VLAN、WDS 等。
- **安全与稳定**：软件包安全升级、Linux 6.18.71 内核基线并回移 50 条内核 CVE，mac80211 6.18.67 并回移 10 条无线 CVE（另 3 条内核 CVE 经源码核实不适用），以及内存调优和 coldboot 根因分析。
- **内核/mac80211 补丁告警清零**：全栈 1,134 次应用中的 917 条 patch 告警逐条复核并全部清零；修复 999-906/999-907/371 的 4 处 hunk 错位与 984/0902 的格式缺陷，37 个 fuzz 补丁重生成上下文，163 个补丁的 603 条仅 offset hunk 做了机械行号刷新，最终 0 fuzz、0 offset、0 失败，补丁栈 `.rej=0`、`.orig=0`。
- **包层补丁告警清零（已重编验证）**：2026-12-31 验证编译暴露 5 个包 / 22 个包补丁的 40 条诊断（3 条格式告警，37 条 hunk 告警：32 条纯 offset、5 条含 fuzz 且其中 1 条同时 offset），已全部根因修复；修复后清理 5 个受影响包并重编 `xiaomi_cr880x`，117 个补丁全部重新应用、0 补丁告警、`.orig/.rej=0`，产物 sha256 校验通过。当时日志仍有非补丁类上游/工具链 warning，随后已在独立一轮中根因清零并重编验证（见下条与工程记录 §8.10）。
- **既有非补丁类 warning 根因清零（181 条目标口径，clean 重编验证）**：对上一轮 r2 日志的 181 条非补丁类 warning（Makefile 依赖 47、modpost 描述 90、iproute2 UAPI 宏重定义 23、ninja 6、ppp libtool 6、ld.bfd 2、kmod 空包 2、make jobserver 2、libmnl #warning 1、kconf format-overflow 2）和旧全量 577 条既有编译器 warning 逐类根因修复；回移 OpenWrt package-metadata 自引用 rank 修复，并清空整个 KERNEL_BUILD_DIR 后执行 `./build-ver.sh xiaomi_cr880x 20261231 cleanwifi` 完整重编。最终 clean 日志中 181 类、编译器 `[-W]`、patch 应用告警与 fatal 均为 0；93 个主 `.ko` 的 `description=` 全部保留。r3 阶段该日志当时另有 72 条非本轮口径的 autotools/libtool/configure/时钟工具提示，以及 1 条 msd_lite CMake CMP0177 开发提示和 2 条 FIT dtc 配置命名提示；后续提交 `6963820697` 已清理可根因处理的工具/CMake 项，当前残余见下条与工程记录 §8.11；r3 阶段详情见 §8.10。未刷机。
- **残余构建工具告警追加清理（commit `6963820697`，r4 clean 重编）**：清除 msd_lite 的 CMake CMP0177 开发者策略提示；linux-atm 移除不必要的 autoreconf（20 条 autoconf/automake 弃用提示与 export 行消失），去掉不支持的 `--disable-nls`，以 `MANIFEST_TOOL=:` 避免宿主 `mt` 探测，install 阶段对 libtool staging 误报启用 `--no-warnings` 并为旧 ltmain 补上该标准选项；iptables 清除裸参数 `libxtables`、不支持的 configure 选项、cross-tools 与 6 条 libtool 提示；ppp 清除废弃的 `--with-static-pcap`、不支持的 `--disable-nls` 与 cross-tools 提示。最终 r4 clean 构建（`./build-ver.sh xiaomi_cr880x 20261231 cleanwifi`，2026-12-31 19:41:27–19:49:36 CST，489 s，rc=0）中 181/577、编译器 `[-W]`、patch 应用告警与 fatal 仍均为 0，93 个主 `.ko` 描述齐全。最终仍有 atmoamd 配置提示 1 条、FIT dtc `config@mp02.1` 提示 2 条、宿主时钟跳变相关提示 10 行（主日志 8 + build-ver 标准输出 2），另有 2 行 `autoreconf: export WARNINGS=` 非告警文本；剩余提示未用 `-Wno`/日志过滤掩盖，install 阶段 libtool 抑制仅针对已确认的 staging 误报。未刷机。详见工程记录 §8.11 与 `E:/work/archive/kernel-6.18.71-build-20261231-nonpatch-warn/WARNINGS-CLEANUP-ROUND2-REPORT.md`。
- **附加组件**：`gh-ipopt`（GitHub IP 优选）、`q6dumpd`（Q6 固件崩溃转储守护）与 fullcone 支持。

## 支持与实测状态

| 编译目标 | 设备 | 状态 |
|---|---|---|
| `xiaomi_cr880x` | 小米 CR8806 / CR8808 / CR8809、Redmi AX3000 | ✅ 已实机验证（测试机 CR8808；历史 Redmi AX3000） |
| `xiaomi_cr881x` | 小米 CR881x | ⚠️ 已编译（2026-12-29，含 WAN 修复），待实机验证 |
| `cmcc_rax3000q` | CMCC RAX3000Q / RAX3000QY | ⚠️ 历史版本已实机验证；当前基线待复测 |
| 其他 qualcommax 机型 | IPQ50xx / IPQ807x / IPQ60xx（上游定义） | ❌ 本仓库未测试 |

> `build-model.sh` 只提供上述三个编译目标；`CR8806` / `CR8809` 未单独实机验证，其他 IPQ50xx 与 IPQ807x / IPQ60xx 均未在本基线测试。

## 当前版本栈

| 组件 | 版本 |
|---|---|
| Linux | 6.18.71（50 条内核 CVE 回移；3 条经源码核实不适用） |
| mac80211 / backports | 6.18.67（297 个补丁，含 10 条无线 CVE 回移） |
| NSS | 12.5（qca-nss-drv / qca-nss-dp / qca-nss-ecm） |
| OpenWrt | 25.12 系列（qosmio `swconfig-6.18` 分支） |
| 交换 | SSDK / swconfig（非 DSA） |

> **验证范围**：已复核 2026-12-16–12-30 的 1,174 条 linux-cve-announce 公告；Linux 6.18.71 与上述 CVE 回移、内核/mac80211 的 917 条补丁告警以及包层 22 个补丁的 40 条诊断均已完成源码/补丁级复核并清零（补丁栈 `.rej=0`、`.orig=0`，1,134 次内核/mac80211 应用及 117 次包补丁应用均 0 失败）。2026-12-31 首次 `xiaomi_cr880x` / `20261231` / `cleanwifi` 验证编译暴露了上述包层诊断；修复后清理 5 个受影响包并再次执行 `./build-ver.sh xiaomi_cr880x 20261231 cleanwifi`，编译成功：117 个补丁全部重新应用，补丁告警 0、`.orig/.rej=0`，`sha256sum -c` 通过。**未刷机、未实机验证**；上一轮正式日志中的 181 条非补丁类 warning 与旧全量 577 条既有编译器 warning 已随后完成根因清零，并做了最终 clean 重编验证（181 类 0、编译器 `[-W]` 0）；提交 `6963820697` 追加清理残余构建工具告警并完成 r4 clean 重编（最终 181/577、编译器 `[-W]`、patch 告警、fatal 均 0；残余 atmoamd 1、FIT dtc 2、宿主时钟跳变 10 行、非告警 export 文本 2 行，见 §8.11）。支持与实测状态表仍对应 6.18.68 已发布基线。

## 文档

- [工程记录](docs/ENGINEERING.md)：原创分析、版本矩阵、性能数据、安全审计、coldboot、内存调优、已知问题与待办。
- [补丁清单](PATCHES.md)：当前树的应用清单、上游来源和作者信息。
- [构建说明](docs/ENGINEERING.md#九构建)：环境、feeds、日期版本码与三机型编译/检查步骤。
- [已知限制与待办](docs/ENGINEERING.md#十已知限制与待办)。

## 已知限制（摘要）

- 802.11k/v 双频切换与多 AP 漫游：已编入 2027-01-02 的 `xiaomi_cr880x` 测试镜像（full `wpad-mbedtls` + 官方 `usteer` 2026-12-16 + AP 端 k/v 默认设置），并合入控制链修复（hostapd RRM 能力位集合判断、BTM 事件 u32 与 usteer INT32 成对修改、从 hostapd 读取 SSID、connected_time 64 位、`seen_5ghz` 后再 steering、配置接线、`aggressiveness_mac_list` 越界及 LuCI 选项名），并补齐 11r/BTM 的 PMKSA 保留、WNM/MBO 请求缓冲长度、RRM beacon-request 的 Dialog Token 回传与 usteer `update_config` 列表保留，并修复 usteer netifd 启动请求环（PR #37）；修复后已重编，**尚未刷机/实机验证**。上机前需统一 2.4G/5G 主 SSID、设置 usteer 的 `ssid_list`；多 AP 还需所有 AP 刷同版并在同一 L2 网段。802.11r 与 `wnm_sleep_mode` 未默认启用。
- 有线 Mesh（多 AP 有线回程）与无线 Mesh 回程尚未形成可用方案：有线回程需先明确普通多 AP 还是 EasyMesh；无线 802.11s Mesh 回程的 NSS offload 需要额外移植与启用（待办）。
- AP_VLAN / WDS / Mesh 的 NSS 支持尚不完整；Mesh offload 需要额外移植与启用。
- eDPD / DPD 双频问题尚未解决。
- 其他限制、风险与详细说明见[工程记录 §十、已知限制与待办](docs/ENGINEERING.md#十已知限制与待办)。

## 致谢与许可

上游基础：[qosmio/openwrt-ipq](https://github.com/qosmio/openwrt-ipq)（`swconfig-6.18` 分支与 NSS 补丁集）、[OpenWrt](https://openwrt.org/)、QSDK / QCA NSS 与 ath11k 固件。第三方贡献者与完整来源见[工程记录 §十一、致谢](docs/ENGINEERING.md#十一致谢)与 [PATCHES.md](PATCHES.md)。

本仓库为 OpenWrt 派生树，遵循 [GPL-2.0](COPYING) 及各组件自身许可。
