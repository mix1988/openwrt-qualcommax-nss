# OpenWrt qualcommax NSS 基线（IPQ50xx / IPQ807x / IPQ60xx）

> 本文是原首页的完整工程记录，保留版本矩阵、实测数据、安全审计、coldboot/内存调优、已知问题与待办。项目简介见 [项目首页 README](../README.md)。

**派生自** [qosmio/openwrt-ipq](https://github.com/qosmio/openwrt-ipq) 分支 `swconfig-6.18`，
在其基础上完成安全加固、内存调优、xiaomi_cr880x 实机验证与多个自研组件。

**定位**：一份可用于多机型的共享基线。机型差异只体现在
`target/linux/qualcommax/image/*.mk` 与 `.config`；安全补丁与内存调优属于通用 Linux 层，
新增机型自动生效。

> **验证状态（截至 2026-12-28）**：当前基线实机验证过的机型只有 **`xiaomi_cr880x`**（测试机 CR8808 M79/xpa；历史发布另有 Redmi AX3000 实机验证）。`xiaomi_cr881x` 已编译但未实机测试；`cmcc_rax3000q` 的历史版本已实机验证，但当前 6.18.68 基线未重新实测。其它 IPQ50xx 机型以及 **IPQ60xx、IPQ807x 全部未测试**。详见[第四节](#四机型范围与实测状态)。

> **补丁与定制改动清单**：见 [PATCHES.md](../PATCHES.md)。

> **本版已知问题与排查结论（20261227-backports67-musl）**：见 [§10.3](#103-本版已知问题)。LuCI DHCP 选项缺失已编入 `20261229-luci-dhcp-cr881x`（待刷机验证）；AX210 2.4G 社区根因已定位（本版已用 2.7.0.1 固件）；本机 Windows 2.4G 异常与客户端 USB 2.5GbE 网卡（Realtek 8156）高度相关，拔掉后恢复（冷启动是否必要、具体机理待 A/B 复测）；xiaomi_cr881x 现场反馈无线已正常但 WAN 口 DHCP 获取不到 IP，根因已定位为 `02_network` 的 CPU 口顺序写反、已编入 `20261229-luci-dhcp-cr881x`（待刷机验证）。

> **已知限制**：eDPD / DPD 双频（2.4 GHz、5 GHz）尚未解决；详见 [§10.2](#102-已知限制)。

> **当前源码分支状态（2026-12-31）**：测试分支 `kernel-6.18.71` 已完成 Linux 6.18.71 源码升级、扩展 CVE 复核，以及内核/mac80211 和包层补丁告警的根因清零：累计回移 50 条内核 CVE（53 个补丁）与 10 条无线 CVE（12 个补丁），3 条内核 CVE 经源码核实不适用；对 2026-12-16–12-30 的 1,174 条 linux-cve-announce 公告完成版本与 6.18.y 修复证据交叉检查。内核/mac80211 的 917 条 patch 告警已逐条清零：修复 4 处 hunk 错位，37 个 fuzz 补丁重生成上下文，163 个补丁的 603 条仅 offset hunk 按行号刷新；1,134 次应用 0 fuzz、0 offset、0 失败，完整补丁栈 `.rej=0`、`.orig=0`，最终源码树逐字节一致。2026-12-31 首次 `xiaomi_cr880x` / `20261231` / `cleanwifi` 验证编译暴露 5 个包 22 个补丁的 40 条诊断；这些诊断已根因修复（5 个包 117 个补丁完整重放 0 告警、源码一致），修复后清理受影响包并重编成功：117 个补丁重新应用 0 告警、`.orig/.rej=0`，产物 sha256 校验通过（当时的 181 条非补丁类 warning 已在 §8.10 完成根因清零；随后提交 `6963820697` 追加清理残余构建工具告警并完成 r4 clean 重编，见 §8.11）。**未刷机、未实机验证，main 未动**；已发布并实测的固件仍是 6.18.68 基线。详见 §8.5–§8.11。

---

## 目录

- [一、本仓库的原创工作](#一本仓库的原创工作)
- [二、归属说明](#二归属说明)
- [三、版本矩阵](#三版本矩阵)
- [四、机型范围与实测状态](#四机型范围与实测状态)
- [五、NSS 支持情况与性能基线](#五nss-支持情况与性能基线)
- [六、coldboot（冷启动校准）](#六coldboot冷启动校准)
- [七、内存与系统调优](#七内存与系统调优)
- [八、安全加固](#八安全加固)
- [九、构建](#九构建)
- [十、已知限制与待办](#十已知限制与待办)
- [十一、致谢](#十一致谢)

---

## 一、本仓库的原创工作

以下内容**不在**上游 OpenWrt 或 qosmio 分支中，为本仓库完成。

### 1.1 自研组件

| 组件 | 规模 | 作用 |
|---|---|---|
| **`package/gh-ipopt`** | 4 文件 / 60 KB | GitHub IP 优选守护：解析多个可信源的实测延迟，为 `github.com` / `api.github.com` / `codeload.github.com` / `objects.githubusercontent.com` 等域名维护 `/etc/hosts` 条目；支持 pinned 固定、TTL 刷新、失败回退 |
| **`package/luci-app-gh-ipopt`** | 5 文件 / 84 KB | 上述守护的 LuCI 界面（状态、pinned 管理、手动刷新） |
| **`q6dumpd`** | 6,610 B | Q6 固件崩溃转储守护进程 |
| **fullcone 支持** | `hack-6.18/984`（14,319 B）+ `hack-6.18/986`（5,735 B）+ `README-fullcone.md`（6,045 B） | Sonic 全锥型 NAT，nftables 侧接入；附两个上游参考代码目录（88 KB + 108 KB） |

### 1.2 内核 / 驱动层原创分析与修复

| 工作 | 结论与数据 |
|---|---|
| **`slab_max_order=1` 根因定位** | 完整因果链：ath11k CE 中断约 1,808 次/秒的 skb 分配 → 打乱 `order=3`（32 KB / 12 对象）的 `skb_data_cache` 排布 → 558 个 slab 中 306 个半空（partial 54.8%）、装满率 71.2% → 冗余 160 个 slab = 5.00 MB → SLUB 不归还半空 slab → `MemAvailable` 被压到 12.9~40 MB 摆动。对照实验显示停流后 `MemAvailable` **+26.4 MB**、`SUnreclaim` **-26.9 MB**、装满率 **52.0% → 93.4%** |
| **coldboot / caldb 诊断** | 定位「5G radio 完全起不来、约 40 秒后 Q6 被看门狗拉挂」的根因：`qcom,caldb-addr` 只在 `ath11k_core_coldboot_cal_support()` 分支内被查询，caldb 请求被回答成物理地址 0，`qmi.c` 将 0 原样转发给固件。修复方案见 `ath11k/201`、`ath11k/202` |
| **caldata 校验和定位** | 一字节改动导致 caldata XOR 校验失败（`!= 0xFFFF`）→ 固件拒绝 → 40 MHz 发射能力受损（`tx_bw` 恒 0）→ 吞吐受限。修正后 `tx_bw=1`(40 MHz) 与 `tx_nss=2SS` 均为 100% |
| **ath11k 补丁（4 个）** | `999-909-ring-depths-for-nss-wifili` / `999-994-do-not-report-fw-dropped-tx-as-failed` / `999-995-flush-reo-cache-list-without-racing` / `999-996-hint-ahb-irq-affinity` |
| **qca-nss-drv 补丁（2 个）** | `0136-nss_hal-park-the-core-before-copying-the-firmware-over-it` / `0139-nss_hal-ipq50xx-wait-for-the-reset-deassert-to-settle` |
| **DTS 板级描述** | `ipq5018-cr880x.dts` 832 行（含 232 行注释，记录每一项的调研依据与内存映射表）；`ipq5018-cr881x.dts` 10,483 B |

### 1.3 超出上游的 NSS 适配补丁

```
package/kernel/mac80211/patches/nss/
  上游 qosmio（main-nss / 25.12-nss）   98 个
  本仓库                                125 个
  ⇒ 净增 27 个（IPQ50xx 双 radio、AP_VLAN、WDS、mesh offload 等）
```

全部 mac80211 补丁现为 297 个（`patches/security/` 12 条无线 CVE 回移、`patches/build/006-fix-kconf-confdata-buffer-overflow.patch` 1 条 kconf warning 修复，`nss/` 仍为 125 个）。

### 1.4 安全加固（一次性完成，覆盖 25 个组件）

| 类别 | 数量 | 内容 |
|---|---|---|
| 包升级 | **14 个** | uhttpd（CVSS 9.8）、mbedtls（20 CVE）、dropbear、zlib、odhcpd、iwinfo、libubox、ucode、ca-certificates、curl；另 procd / hostapd / busybox / dnsmasq 以补丁形式跟进 |
| 包补丁 | **62 个** | procd 4 / ustream-ssl 2 / hostapd 6 / busybox 14 / dnsmasq 36 |
| 内核补丁（6.18.68 基线） | **7 条** | IPv6 转发代理 UAF、`nf_conntrack_reasm` 扩展头限制 ×2、conntrack master 链深度、`skb_ext` COW xfrm refcount 下溢（+2 条前置依赖）；已并入 6.18.71 |
| 补丁债清理 | **净减 21 个** | 清掉内容已并入上游的旧补丁（dropbear -10、zlib -4、mbedtls -1、ucode -3、hostapd -1，新增 +62） |
| 漏洞审计 | **~95 项全量定性** | 受影响的 28 项逐条修复；不适用 67 项逐类说明并归档，避免重复核查 |

### 1.5 架构决策

| 决策 | 内容 |
|---|---|
| **DSA → SSDK/swconfig** | 移除 DSA qca8k / tag_8021q 相关补丁 17 个（generic/pending 13 + qualcommax 4）+ qca-nss-dp 1 个。因此 OpenWrt 25.12.6 引入的「ipq50xx QCA8337 DSA 固定链路」回归对本树不适用（DTS 中 DSA switch 节点为 0） |
| **内存布局重排** | `reserved-memory` 按双 radio（IPQ5018 + QCN6122）重新划分，各自独立的 BDF / caldb / m3-dump / etr-dump 区段 |

### 1.6 实测基线与方法论（xiaomi_cr880x）

```
2.4G 下行（IPQ5018，HE40，2SS）
  条件：iperf3 -c <上游> -t 30 -P 4 -R，ch4
        周边 10 个邻居 AP，其中 ch6 有 -61 dBm 强干扰且完全重叠
  结果：344 / 334 / 332 / 258 Mbps（室外约 10 m 无格挡）
        均值 317，峰值 344 Mbps
        四流 88.5 / 73.3 / 95.6 / 89.7 Mbps（极差 30%，无饿死）
  PHY 反推：link 报 MCS6(309)，吞吐 344 > 309
            ⇒ 实际 ≥ MCS8(412.9)，效率约 83%

与小米原厂固件同场景对比无性能回退。
```

---

## 二、归属说明

本树是多方工作的集合，为避免混淆，按来源分类：

### 2.1 上游基础

| 来源 | 内容 |
|---|---|
| **qosmio/openwrt-ipq** | 分支骨架、NSS 补丁集（98 个 `patches/nss/`）、qca-nss-drv/ecm 移植补丁的主体 |
| **OpenWrt** | 25.12-nss 分支、v25.12.7 安全公告（62 个包补丁与多数包版本）、`build-model.sh` 思路 |
| **Linux stable** | 6.18.71（包含原 6.18.69 的 7 条内核修复）及扩展复核后的 50 条内核 CVE 回移 |
| **QSDK / QCA** | NSS 12.5 驱动与固件、ath11k 固件 |
| **hzyitc** | IPQ50xx coldboot 的 `reserved-memory` 布局参考（本树 DTS 内存映射表按其布局重排） |

### 2.2 第三方贡献者

| 贡献者 | 内容 |
|---|---|
| **Julius Bairaktaris** | `qca-nss-drv` 的 14 个加固补丁（0101~0116：N2H 描述符边界、netdev 生命周期竞态、coredump 日志环、模块卸载清理等）；zlib ARM inflate 补丁的清理依据（上游 commit `44094dc1f8`） |
| **Stanislaw Pal (kuncy7)** | `qca-nss-drv` 的 5 个补丁（0121 / 0137 / 0138 / 0141 / 0142：vlan 消息时序、meminfo 非缓存映射、IPQ50xx 时钟与复位时序、CPU 利用率、N2H sysctl 保护） |
| **Robert Marko / Ansuel Smith / Christian Marangi** | `qca-nss-drv` 早期内核移植补丁（0001~0005） |
| **Tencent CodeBuddy Security**（zeroday zhao） | `skb_ext` COW xfrm refcount 下溢漏洞的发现者（内核补丁 952） |
| **Felix Fietkau** | AQL broadcast 支持（该补丁已并入上游，本树随之移除） |

### 2.3 本仓库

见[第一节](#一本仓库的原创工作)。

> **署名原则**：借鉴的补丁保留原作者署名；本仓库的适配与移植部分单独标注。

---

## 三、版本矩阵

| 组件 | 版本 | 说明 |
|---|---|---|
| **内核** | **6.18.71** | 源码级升级完成；回移 50 条内核 CVE（另 3 条经源码核实不适用）；53 个内核 CVE 补丁文件；内核/mac80211 的 917 条补丁告警及包层 22 个补丁的 40 条诊断全部清零（0 fuzz、0 offset、0 失败）；2026-12-31 首次 xiaomi_cr880x 验证编译暴露包层诊断，修复后再次编译成功（117 个补丁 0 告警、产物校验通过）；最终 clean 重编与 181/577 warning 清零见 §8.10；追加工具告警清理与 r4 clean 重编见 §8.11 |
| **backports / mac80211** | **6.18.67** | 含 297 个补丁（含本轮 `build/006`；`nss/` 125 个；`security/` 12 个无线 CVE 回移） |
| **NSS 驱动** | 12.5 | qca-nss-drv（63 个补丁）/ qca-nss-dp / qca-nss-ecm |
| **ath11k 固件** | WLAN.HK.2.7.0.1-01744 | `ath11k-firmware-ipq5018-qcn6122` |
| **交换方案** | SSDK / swconfig | **非 DSA** |
| **OpenWrt 基线** | 25.12-nss 分支 | |

---

## 四、机型范围与实测状态

> **口径**：本仓库只把实际跑过硬件的机型标为“已实机验证”；未在本仓库 `build-model.sh` 编译/验证范围内的机型一律标“未测试”。`build-model.sh` 当前只提供 `xiaomi_cr880x`、`xiaomi_cr881x`、`cmcc_rax3000q` 三个目标；其它机型仅有上游 device 定义。

### 4.1 IPQ50xx

| 编译目标 | 实测状态 |
|---|---|
| `xiaomi_cr880x`（CR8806 / CR8808 / CR8809 / Redmi AX3000） | ✅ **已实机验证**：当前测试机 **CR8808 M79/xpa**；历史发布另有 **Redmi AX3000** 实机验证。**CR8806、CR8809 未实机测试。** |
| `xiaomi_cr881x` | ⚠️ **已编译（2026-12-29，含 WAN 修复），本项目未实机测试。** 2026-12-28 第三方现场反馈无线已正常但 WAN 口 DHCP 获取不到 IP；根因已定位为 `02_network` 的 CPU 口顺序写反，已编入 `20261229-luci-dhcp-cr881x`（见 §10.3.3；待刷机验证）。 |
| `cmcc_rax3000q`（RAX3000Q / RAX3000QY） | ✅ **历史版本已实机验证（RAX3000Q/QY）**；⚠️ **当前 6.18.68 基线未重新实机验证。** |

以下 IPQ50xx 机型**不在本仓库 `build-model.sh` 编译/验证范围**，仅有上游 device 定义，均 **未测试**：

```
xiaomi_ax6000
cmcc_pz-l8
glinet_gl-b3000
elecom_wrc-x3000gs2
iodata_wn-dax3000gr
linksys_mr5500 / mx2000 / mx5500 / mx6200 / spnmx56
yuncore_ax830 / ax850
zyxel_scr50axe
```

硬件构成：IPQ5018（2.4G + 交换 + NSS） + QCN6122（5G）

### 4.2 IPQ807x（未测试）

**❌ 未测试：本仓库未编译、未实机验证任何 IPQ807x 机型。** 以下仅是上游 `ipq807x.mk` 中的 device 定义：

```
redmi_ax6          ← IPQ8071A
xiaomi_ax3600 / ax9000
netgear_wax218 / wax620 / wax630 / rax120v2 / sxr80 / sxs80
linksys_mx4200v1 / mx4200v2 / mx4300 / mx5300 / mx8500 / homewrk
asus_rt-ax89x / aliyun_ap8220 / arcadyan_aw1000 / buffalo_wxr-5950ax12
cmcc_rm2-6 / compex_wpq873 / dynalink_dl-wrx36 / edgecore_eap102
edimax_cax1800 / prpl_haze / qnap_301w / spectrum_sax1v1k
tplink_deco-x80-5g / eap620hd-v1 / eap660hd-v1
yuncore_ax880 / zbtlink_zbt-z800ax / zte_mf269 / zyxel_nbg7815 / nwa210ax
```

> `Device/redmi_ax6` 定义虽然在上游 `ipq807x.mk` 中存在，但本基线**未在 AX6 或其它 IPQ807x 机型上实机验证**；安全补丁与内存调优属通用层，仍需实测确认。

### 4.3 IPQ60xx（未测试）

**❌ 未测试：本仓库未编译、未实机验证任何 IPQ60xx 机型。** 以下仅是上游 `ipq60xx.mk` 中的 device 定义：

```
netgear_wax610 / wax610y / wax620 ...
```

---

## 五、NSS 支持情况与性能基线

### 5.1 xiaomi_cr880x（IPQ5018 + QCN6122）实测结果

| 功能 | 状态 | 备注 |
|---|---|---|
| WiFi 卸载（AP / STA） | ✅ | 数据面走 NSS |
| PPE / 路由卸载 | ✅ | ECM 正常 |
| PPPoE 卸载 | ✅ | |
| VLAN 卸载 | ✅ | |
| 桥接卸载 | ✅ | |
| AP_VLAN（NSS offload） | ⚠️ | ath11k 驱动侧支持不完整 |
| WDS 卸载 | ⚠️ | 需 `nss/` 补丁，部分场景未测 |
| Mesh 卸载 | ⚠️ | 有基础补丁但当前构建未启用（`CONFIG_ATH11K_NSS_MESH_SUPPORT` 未设置；`ath.mk` 仍选择 11.4 固件）；已列入 §10.1 待办 |
| IPsec / TLS / CAPWAP | ❌ | NSS FW 12.5 不提供（平台限制，与固件版本无关） |

> 上表仅列**在本仓库测试机 xiaomi_cr880x 上实际验证过**的项目。
> 原仓库的 IPQ807x / IPQ60xx 矩阵（TUNIPIP6 / L2TPV2 / MAP_T / TUN6RD / GRE / PPTP /
> IGS / VXLAN / MATCH / MIRROR 等）来自原作者在 IPQ807x 上的测试，**未在本基线复测**，
> 因此不作断言。

### 5.2 性能数据

见[§1.6](#16-实测基线与方法论xiaomi_cr880x)。

### 5.3 NSS 缓冲水位

```
n2h_high_water_core0 = 16336（小米原厂 stock 值，见 qca-nss-pbuf.init 注释）

该值是「突发上限」而非「常驻分配量」：
  空闲   NSS 持有 3,421 个 skb（8.8 MB，占上限 20.9%）
  打流峰值       13,397 个（34.3 MB，占上限 82.0%），从未触及上限
  ⇒ 任何 ≥3,421 的取值都不影响稳态内存
  ⇒ 降到 <13,397 才能省峰值，但会削突发 ⇒ 丢包 / 卡顿
  ⇒ 保持原厂值
```

---

## 六、coldboot（冷启动校准）

> 本节运行态实测来自本仓库测试机 xiaomi_cr880x；其它平台未实机验证。

### 6.1 各平台实际配置（源码级验证）

**验证方法**：在 backports 6.18.67 源码上按真实顺序应用全部 ath11k 补丁，
读取 `drivers/net/wireless/ath/ath11k/core.c` 中 `ath11k_hw_params[]` 的最终值。

| 平台 | `coldboot_cal_mm` | `coldboot_cal_ftm` | `cbcal_restart_fw` |
|---|---|---|---|
| **ipq5018 hw1.0**（2.4G） | **true** | **true** | **true** |
| **qcn6122 hw1.0**（5G） | **true** | **true** | **true** |
| ipq6018 hw1.0 | **false** | **false** | true |
| ipq8074 hw2.0 | true | true | true |
| qcn9074 / qca6390 / wcn6855 / qca2066 / qca6698aq | false | false | false / true |

### 6.2 标志位含义

```c
/* drivers/net/wireless/ath/ath11k/core.c */
bool ath11k_core_coldboot_cal_support(struct ath11k_base *ab)
{
    if (ab->hw_params.coldboot_cal_ftm)
        return ab->hw_params.coldboot_cal_ftm;
    return ab->hw_params.coldboot_cal_mm;      /* 生产线模式 vs 普通模式 */
}
```

```
coldboot_cal_mm  = true  ⇒ 固件启动后先执行完整射频校准，
                            完成后通过 QMI 上报 COLD_BOOT_CAL_DONE
cbcal_restart_fw = true  ⇒ 收到该指示后驱动重启固件
                            （ath11k_qmi_fwreset_from_cold_boot），
                            之后以校准结果正常启动
```

### 6.3 已解决的问题

```
现象：5G radio 完全起不来，约 40 秒后固件 user-PD 看门狗将整个 Q6 拉挂，
      一个 phy 都不存在

根因：当 coldboot 关闭时，qcom,caldb-addr 只在
      ath11k_core_coldboot_cal_support() 分支内被查询。
      在 ath11k/201 之前，caldb 请求被回答成物理地址 0，
      qmi.c 将 0 原样转发给固件 ⇒ 5G user PD 无法启动

修复：
  · ath11k/201、ath11k/202：coldboot 关闭时也正确使用 qcom,caldb-addr
  · DTS wifi1：qcom,ath11k-fw-memory-mode = <1>（固件才会请求 caldb 段）
               + qcom,caldb-addr = <0x4e800000>
  · ath11k/906：关闭 ipq6018 的 coldboot（该平台 remoteproc 重启不可用）

现状（xiaomi_cr880x）：双 radio 正常启动，coldboot 保持启用
```

### 6.4 ⚠️ 已知项：注释与代码不一致（待核实）

`ath11k/920-wifi-ath11k-add-hw-params-for-QCN6122.patch` 内的注释为：

```
[OpenWrt/CR880x note] cold boot calibration stays DISABLED for QCN6122 here
(coldboot_cal_mm = false, matching upstream) ...
Consequently the working combination on this board is
    wifi1: fw-memory-mode = <1>, qcom,caldb-addr = <0x4e800000>,
           and coldboot_cal_mm left false
```

但该补丁实际添加的代码为 `.coldboot_cal_mm = true`，最终源码中 qcn6122 确为 `true`。

```
⇒ 注释与代码矛盾（自基线 1cbf36db6a 起即如此，非本次改动引入）
⇒ 该组合在 xiaomi_cr880x 上实测正常工作（双 radio 启动、344 Mbps 无回退）
⇒ 暂不改动，列为待核实项：确认注释为陈旧描述，或代码需改回 false
```

### 6.5 上游背景

```
OpenWrt commit b0422af：
  "move to kernel 6.6 fixed the remoteproc restart => ipq807x 已重新启用
   ipq60xx still seems to be broken => keep it disabled"

2026-01 IPQ9574 补丁：
  "remoteproc firmware crashes with a fatal error, or firmware stops sending
   qmi responses, appearing to hang. Leave coldboot calibration disabled for now."

⇒ 上游对 ipq60xx / ipq50xx 家族仍持保守态度
⇒ xiaomi_cr880x 上该组合实测可用，但 multipd 下每个 user PD 各执行一次校准
   会导致多次 root 重启；若要「仅 leader 执行 + 串行化」需修改驱动，当前未做
```

---

## 七、内存与系统调优

### 7.1 `slab_max_order = 1`

**位置**：`target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq5018-cr880x.dts`（bootargs）

完整根因与对照实验见[§1.2](#12-内核--驱动层原创分析与修复)。核心数据：

| 指标 | order=3 | **order=1** | 变化 |
|---|---|---|---|
| 峰值 `MemAvailable` | 16.4 MB | 22.4 MB | +6.0 |
| 峰值 `SUnreclaim` | 78.1 MB | 74.7 MB | -3.4 |
| **停流后 `MemAvailable`** | **22.6 MB** | **49.0 MB** | **+26.4 MB** |
| **停流后 `SUnreclaim`** | 74.4 MB | **47.5 MB** | -26.9 |
| **`skb_data_cache` 装满率** | 52.0% | **93.4%** | +41.4 pp |
| **partial 占比** | 81.0% | **16.2%** | -64.8 pp |

```
机制：NSS 归还 skb 后 19 秒内 slabs 由 4,953 降至 2,706（order=1 立即释放）；
      对照组仅由 1,591 降至 1,421
安全性：pswpin / pswpout / allocstall / oom_kill 全部为 0
```

### 7.2 `zram_size_mb`：64 → 128 MiB

**位置**：`target/linux/qualcommax/base-files/etc/uci-defaults/99-zram-cr8808`

**依据**（`Documentation/admin-guide/blockdev/zram.rst`）：
```
"little point creating a zram of greater than twice the size of memory"
（期望压缩比 2:1 ⇒ 161.6 MB 内存天花板 322 MiB，128 MiB 仍保守）

"zram uses about 0.1% of the size of the disk when not in use"
（声明 128 MiB 的空闲成本约 0.13 MB，仅在页真正写入时分配 RAM）
```

**理由**：代理类插件实测 RSS 为 HomeProxy 35.2 MB / Nikki 55.3 MB /
OpenClash 93.8 MB；可用预算 = `MemAvailable` 49.7 MB − 打流突发 25.6 MB = 24.1 MB，
64 MiB swap 不足以覆盖「插件 + 打满流量」。

### 7.3 `vm.panic_on_oom`：2 → 0

**位置**：`target/linux/qualcommax/base-files/etc/sysctl.d/zz-nss-tuning.conf`

**依据**（`Documentation/admin-guide/sysctl/vm.rst`）：
```
"If this is set to 2, the kernel panics compulsorily even on the above-mentioned.
 Even oom happens under memory cgroup, the whole system panics.
 The default value is 0.
 1 and 2 are for failover of clustering."
```

⇒ 设为 2 会使 memcg 内 OOM 也触发整机 panic，等同让 cgroup 内存限制失效。
⇒ 改为 0：由 OOM killer 选择牺牲者（插件被杀、系统存活）。

> **有意偏离小米原厂值（stock 为 2）**，理由已写入配置文件注释。
> ⚠️ 若日后启用 memcg 限制插件内存，须保持 0，并以 `oom_score_adj` 保护
> procd / NSS / ath11k 等关键进程。

### 7.4 保持原厂的值

```
vm.min_free_kbytes = 2048
vm.watermark_scale_factor = 240        （复现原厂 min→high 缓冲带）
vm.percpu_pagelist_high_fraction = 100
net.netfilter.nf_conntrack_max = 16384
```

---

## 八、安全加固

### 8.1 包升级（10 个版本升级 + 4 个补丁跟进）

| 包 | 原版本 | **新版本** | 修复内容 |
|---|---|---|---|
| **uhttpd** | 2026-08-24 | **2026-11-05** | ★ **CVSS 9.8** `/ubus` list 堆破坏（未认证 root RCE）；7.5 槽位耗尽；3.7 越界读 |
| **mbedtls** | 3.6.7 | **3.6.8** | **20 个 CVE**（含 TLS 客户端认证绕过） |
| **dropbear** | 2025.89 | **2026.95** | CVE-2026-146431 ECDSA 时序泄漏私钥；`authorized_keys` 权限检查 |
| **odhcpd** | 2026-06-29 | **2026-12-14** | 7.1 栈泄漏 + 崩溃；3.1 越界读 |
| **iwinfo** | 2026-01-14 | **2026-12-16** | 5.7（324+ 网络时 rpcd 栈溢出） |
| **zlib** | 1.3.1 | **1.3.2** | CVE-2022-37434（aarch64 实际不适用，但清掉死代码补丁） |
| **libubox** | 2026-03-13 | **2026-11-02** | 2.3（`ABI_VERSION` 保持 20260213 ⇒ 二进制兼容） |
| **ucode** | 2026-01-16 | **2026-07-09** | socket fd / types 原型 / ubus proto 生命周期 / 源文件句柄 |
| **ca-certificates** | 20260223 | **20261130** | 根证书集更新 |
| **curl** | 8.21.0 | **8.23.0** | 多项安全修复（feeds 内单独更新，未整体 pull） |
| procd | 2026-03-13 | +4 补丁 | 7.0 hotplug 注入 → root；6.7 伪造 uevent |
| hostapd / wpad | 2025-08-26 | +6 补丁 | ★ 空口可断开任意客户端；w1.fi 2026-2/3/4/5 |
| busybox | 1.37.0 | +14 补丁 | CVE-2026-88833 udhcpc；tar 4 项；nslookup；awk |
| dnsmasq | 2.93 | +36 补丁 | CVE-2026-93007/93008/93006/93009；SAD DNS |

### 8.2 上一基线的内核补丁（7 条，来自 Linux 6.18.69 stable；已并入 6.18.71 并移除）

位置：`target/linux/generic/backport-6.18/`；2026-12-30 升级到 6.18.71 时已删除（这些修复已包含在 6.18.69+ 中）

| 编号 | 修复 |
|---|---|
| `900` | IPv6 转发代理路径 **UAF**（`ip6_forward_proxy_check`） |
| `901` | `nf_conntrack_reasm` **扩展头解析无迭代上限**（构造 64 KB jumbogram 可达约 8k 次循环，CPU DoS） |
| `902` | 同上：不将 transport header 重置为 fragment header |
| `903` | `netfilter: conntrack` **master 链深度无限制** |
| `950` | `skb_ext_put_sp()` 幂等化（sec_path 可能被释放两次） |
| `951` | `skb_ext_put_mctp()` 幂等化 |
| `952` | **`skb_ext` COW 的 xfrm_state 引用计数下溢** |

```
952 成因（上游 commit 0f48b1d42710，发现者 Tencent CodeBuddy Security）：
  skb_ext_maybe_cow() 按 active bit 取引用，
  __skb_ext_put() 按 offset 放引用 ⇒ 取/放判据不一致。
  共享 chunk 上 __skb_ext_del(SEC_PATH) 只清 active bit 却保留 offset / sp->len，
  后续 COW 副本携带数据但未取引用，释放时放下从未获取的引用
  ⇒ KASAN slab-use-after-free in xfrm_input_state_lookup
  ⇒ 普通用户可触发（本地提权级）

依赖：950 + 951 → 952（上游标注 Stable-dep-of，顺序不可打乱）
编号：905~909 被 genirq、910~931 被 crypto 占用，故选用 950~952
```

### 8.3 明确不适用的漏洞（已核实，无需复查）

```
OpenSSL 13 个 CVE                 → 使用 Mbed TLS，未装 libopenssl
dnsmasq-full 的 DNSSEC/DHCPv6 批次 → 安装基础版（共享代码路径的补丁仍已打）
ddns-scripts / pbr / udpspeeder / miniupnpd / nat46 → 均未安装（usteer 原未安装；2027-01-02 测试镜像已安装官方 2026-12-16 修复版，见 §10.1）
libpcap(7) / libevent(8) / lldpd   → 未安装
LuCI 应用类 5 项                   → 均未安装
airoha 专属 3 个 CVE               → 目标为 qualcommax
ipq50xx QCA8337 DSA 回归           → 使用 SSDK/swconfig，DTS 中 DSA 节点为 0
```

### 8.4 内核 6.18.71 升级指引（2026-12-29 预检；2026-12-30 已执行，结果见 §8.5）

> **状态（2026-12-29 预检，2026-12-30 已完成源码级执行；结果见 §8.5）**：本节保留升级前的审计与计划。预检时未修改内核/backports/配置，未编译。目标为 Linux **6.18.71**（当时 6.18.y 最新，6.18.72 未发布）。
>
> **本轮边界**：升级 `6.18.68 + 7 cherry-pick → 6.18.71`，同时清零本轮审计的 **31 条内核残余 CVE + 10 条 mac80211 backports 残余 CVE = 41 条**；**mac80211 保持 6.18.67，不升 7.2**。逐条清单见 `E:\work\archive\preupgrade-20261229-6.18.71\data\full-stack-cve-residual-after-6.18.71.csv`；审计过程见 HANDOFF §386.0–§387.0。

#### 8.4.1 当前版本与上游状态

| 项目 | 本树升级前 | 上游（2026-12-29） |
|---|---|---|
| 内核 | 6.18.68 + 7 条 6.18.69 cherry-pick | OpenWrt main 已 6.18.71；6.18.72 未发布 |
| mac80211 | 6.18.67（`PKG_RELEASE:=1`） | OpenWrt main 7.2（`PKG_RELEASE:=25`）；openwrt-25.12 分支仍 6.18.67；backports 6.18 系最新 6.18.67，无 `backports-v6.18.71` |

- `target/linux/generic/kernel-6.18` 是内核版本/hash 的唯一来源；升级后的目标值（OpenWrt main）：
  ```
  LINUX_VERSION-6.18 = .71
  LINUX_KERNEL_HASH-6.18.71 = d11c81147c62c5e79497a5b21c53e157cc76ffca768b677f52d8433664896536
  ```
- 本树 7 条内核 cherry-pick 均来自 6.18.69，升到 6.18.71 后由主线包含；应从 `target/linux/generic/backport-6.18/` 移除 `900-…`、`901-…`、`902-…`、`903-…`、`950-…`、`951-…`、`952-…`。

#### 8.4.2 升级前必须做（前检清单）

1. **快照 `feeds/nss_packages` 本地改动**：当前 **48 行未提交状态（38 个未跟踪补丁，主要在 qca-nss-drv）**。`feeds-state/` 只有 luci/packages 的 diff，没有 NSS feed 的；快照已归档在 `preupgrade-20261229-6.18.71/nss-feed/`。没有这份快照不得开始升级。
2. **不要运行 `scripts/feeds update -a`**：`feeds/luci`（4 个本地修改）、`feeds/packages`（3 个）与 `feeds/nss_packages` 必须保持现状；内核升级不需要更新这些 feed。
3. **保留 20261229 固件与当前分支**：所有试验在新的测试分支上做；20261229 三机型产物继续保留。
4. **不要同时升级 mac80211 到 7.2**（见 §8.4.4）。
5. **准备清构建缓存**：`build-model.sh` 只清 rootfs/install stamp/镜像与 ipq-wifi，不会清 kernel 或 mac80211 的 build_dir；升级内核或增改 mac80211 补丁后，必须确保相应旧 build_dir 被清理并重新编译（mac80211 补丁改动使用 `cleanwifi`）。

#### 8.4.3 升级步骤

1. 建新分支；按 §8.4.2 完成 NSS feed 快照。
2. 将 `target/linux/generic/kernel-6.18` 更新为 `.71` 与上述 hash；核对/合入 OpenWrt main 的 6.18.69–71 补丁刷新（6.18.71 bump commit 改动 45 个文件，其中 `target/linux/generic` 约 21 个）。
3. 逐项核对本地补丁栈重新可应用：qualcommax 179、generic/backport 263、pending 276、hack 80、files 103。
4. 确认并删除 7 条 6.18.69 cherry-pick（§8.4.1 的 7 个文件）。
5. 回移 31 条内核残余 CVE 修复（优先 5 条已编译命中；全部 31 条作为全量清零）。其中 3 条与本地补丁存在文件重叠，需要手工解决：`CVE-2026-146381`、`CVE-2026-156728`、`CVE-2026-157628`。
6. 在 **mac80211 6.18.67** 上回移 10 条无线 CVE 修复：`CVE-2026-146311`–`146314`、`CVE-2026-157680`–`157685`。其中 7 条与本地 mac80211 补丁存在文件重叠：`146311`、`146312`、`146313`、`157680`、`157682`、`157683`、`157685`。
7. 更新/同步 `.config`（olddefconfig 并检查新增项/依赖项），重编所有内核模块；不得混用旧 6.18.68 的 kmod。
8. 先单机型编译，核对 `.rej` 与完整编译日志；通过后再三机型。

#### 8.4.4 本轮不升级 mac80211 7.2

- OpenWrt main 已使用 mac80211 **7.2**，但这是 2026-08-31 的大版本更新（`backports-v7.2` 发布于 2026-08-21），不是 6.18.71 的一部分；它带来 Wi-Fi 7/MLO 等栈变化与 API 改动。
- 升级前本树 mac80211 有 284 个补丁（nss 125、ath11k 27 等），升级后为 296 个（新增 `security/` 12 条 CVE 回移；本轮 warning 清理又新增 `build/006`，当前共 297 个）及本树自己的 NSS Kconfig 开关；若升 7.2 需要整体重基。且 7.2 的发布日期早于 6.18.69 安全批次，不能假定它包含那 10 条无线修复，仍需单独核对/回移。
- 结论：本轮保持 mac80211 6.18.67 + 10 条 CVE 补丁。7.2 作为后续独立项目，另行评估；详见归档 `mac80211-7.2-briefing.md` 与 HANDOFF §388.0。

#### 8.4.5 验收标准

- 三机型编译成功，`*.rej`=0，完整编译日志无 make/patch 错误。
- 重跑 CVE 审计：已审计残余项全部处置——50 条内核 + 10 条无线 CVE 回移，3 条内核经源码核实不适用；扩展复核覆盖 1,174 条公告且无“已判修但缺修复证据”项（口径为 2026-12-16–12-30 linux-cve-announce；此后新公告另计）。
- 实机回归：2.4G/5G 射频、NSS offload、ECM、LAN/WAN、IPv6/conntrack、BDF/caldata、`rc.local`、三机型启动。
- 现有 20261229 固件、LuCI 修复与 CR881x 修复基线不受影响。

**审计归档**：`E:\work\archive\preupgrade-20261229-6.18.71\`（CSV / 脚本 / NSS feed 快照 / 7.2 简报）。执行产物与验证日志归档在 `E:\work\archive\kernel-6.18.71-upgrade\`。

### 8.5 首轮执行结果（2026-12-30，源码/补丁级；尚未编译）

- **分支与提交**：`kernel-6.18.71` 基于 `archive-main` 的 `5fb3092ba0`；内核升级 `9df9d9ab32`，无线 CVE `2001791ade`，内核 CVE `b5da82155d`。分支已推送 `mybackup`，`main` 未动。
- **内核升级**：`target/linux/generic/kernel-6.18` 更新为 `.71`、hash `d11c81147c62c5e79497a5b21c53e157cc76ffca768b677f52d8433664896536`；按 OpenWrt main 的 6.18.69/70/71 bump 补丁刷新 generic、qualcommax、lib.mk 相关文件；7 条旧 6.18.69 cherry-pick 已删除。
- **残余 CVE 处置**（口径为 2026-12-29 审计的 41 条）：
  - **29 条内核 CVE**：补丁在 `target/linux/qualcommax/patches-6.18/9999-01..9999-29`。
  - **10 条无线 CVE**：12 个补丁在 `package/kernel/mac80211/patches/security/999-950..999-961`；`Makefile` 新增在 NSS 之后应用的 `security` 目录。
  - **2 条内核 CVE 不适用**：146287、146381（证据见 PATCHES.md §四.2 与归档报告）；未应用补丁。
  - 未处理项的 CVE 数为 0（在上述已审计清单口径内）。
- **依赖顺序**：SMB Direct `146259 → 146267 → 146257 → 146264`；AMT `157530 → 157529 → 157528 → 157527`；RDMA `157599` 依赖 `157600` 的宏，两者均包含。
- **验证**：6.18.71 全内核补丁栈应用通过（`.rej=0`，`.orig=80`）；mac80211 6.18.67 全补丁栈含 `security/` 应用通过（`.rej=0`，`.orig=68`）。源码包 SHA256 与目标一致。
- **未执行**：编译、镜像构建、刷机、实机回归；`.config` 未改动。
- **6.18.72**：截至 2026-12-30 kernel.org 仍只有 6.18.71（2026-12-23），没有 6.18.72 标签或 ChangeLog；官方无确定日期。
- **后续**：需经用户明确同意后再进行编译；编译前应对 6.18.71 的新增/变化配置项做核对（`olddefconfig`）并重编全部内核模块。

### 8.6 扩展复核与新增残余 CVE 处置（2026-12-30，源码级）

- **复核范围**：在首轮 552 条 linux-cve-announce 公告之外，补审 2026-12-16、12/21、12/29、12/30 四个批次共 622 条；合并去重后共 **1,174 条**。方法为 CVE.org semver 状态与 `ChangeLog-6.18.1`–`71` 的修复 SHA/标题双向核对；只有无法证明已修复的才视为残余。
- **结果**：首轮 552 条中 463 条有 6.18.y 修复证据，31 条内核残余（29 已修、2 N/A）和 10 条 wireless backports 缺口均已处置；未发现“CVE.org 判已修但缺证据”的漏网项。新增 622 条中，CVE.org 原标 6.18.71 affected 的 33 条有 11 条为版本范围重叠误报（实际已在 6.18.66–71 修复）；真实残余 **22 条内核 CVE**：21 条已回移（24 个补丁，`9999-30..53`），1 条 N/A（`CVE-2026-157779`，6.18.71 无 `kfd_profiler_pmc` / KVM profiler PMC UAPI）。此前未评估的 `CVE-2026-146180` 已核实由 6.18.68 修复。新增 WiFi CVEs 均不对应本树编译对象或使用中的驱动（nxpwifi/brcmfmac 等），未发现新的 backports 缺口。
- **依赖/前置**：`CVE-2026-157760` 的修复作为 `9999-36` 只应用一次，`CVE-2026-157754` 修复（`9999-37`）依赖它；`157817` 带 1 个 fuse 前置、`161623` 带 2 个 stmmac 前置。`157760/0001` 与 `157754/0001` 原为同一字节补丁，重复项未复制。
- **交叉复核发现与修复**：
  - 29 份首轮内核补丁与 12 份无线补丁独立复核通过；无缺失 hunk、错误修复或静态符号/macro/type 未定义。两个旧 N/A 再次确认（MPTCP memcg accept 路径不存在；PCI legacy I/O 已有 lockdown 检查）。`146249` 等 16 个适配补丁的 API/字段/类型检查见归档报告，均无编译期阻断标识符（未编译）。
  - `9999-16`（CVE-2026-157541）在原提交 `f0363e63` 上仅能以 fuzz 2 应用（`dwmac4_dma.h` 上下文因本地 `DMA_CHAN0` 宏改变）；`2301d5775c` 刷新 hunk 后 `fuzz=0`，应用结果逐字节一致。
  - RDMA `157599` 使用 `157600` 新增的 `IRDMA_HW_PAGES_PER_PAGE`，原顺序反了；`cf0ef0fe55` 重排为 `9999-22`（157600）→`9999-23`（157599）。
- **提交**：扩展补丁 `d61cee09a3`，上下文修复 `2301d5775c`，RDMA 排序 `cf0ef0fe55`。
- **验证**：全新 6.18.71 源码树应用完整本地内核栈（generic backport/pending/hack + qualcommax + 53 个内核 CVE 补丁）通过，`.rej=0`（`.orig=87`）；完整 mac80211 6.18.67 栈通过，`.rej=0`（`.orig=68`）。29+24 个内核和 12 个无线 CVE 补丁均 `fuzz=0`，0 次应用失败；其余 1,069 个补丁当时仍有 37 个 fuzz 告警、0 失败；后续告警复核见 §8.7（现已清零）。**未编译、未刷机、未实机验证，`.config` 未改，main 未动**。
- **6.18.72**：截至 2026-12-30 23:59 kernel.org 最新仍为 6.18.71；6.18.72 未发布。后续需用户明确同意后编译。
- 详细审计与最终处置：`E:\work\archive\kernel-cve-2026-12-30\`；最终 53 行补丁清单见 `E:\work\archive\kernel-6.18.71-upgrade\final-kernel-cve-order.tsv`。


### 8.7 补丁告警复核与 offset 清零（2026-12-31，源码级，未编译）

- **范围与构成**：全栈 1,134 个补丁中 200 个有应用告警，共 917 条 hunk：37 个 fuzz 补丁（47 条 fuzz hunk）与 163 个仅 offset 补丁（870 条 hunk）。按实际顺序在全新源码树重放并抓取 200 个补丁应用前后的 pre/post 快照；47 条 fuzz hunk 全部手工源码复核。870 条 offset hunk 中，852 条旧上下文唯一匹配，14 条上下文歧义与 4 条重复文件段映射歧义均已手工核对；本轮 CVE 补丁的 50 条 offset hunk 另由独立子任务逐条确认。
- **实际错位修复（4 hunk / 3 补丁）**：`999-906 #4` 本应把 `num_vdevs_peers` 加到 qcn6122，却落到 qca6698aq 并产生重复；`999-907 #2` 本应改 ipq5018，因 999-1003 插入的 `.ap_ul_mu_broken = true` 改变尾上下文而精确匹配到 qcn9074；`999-907 #3` 本应改 qcn6122，却落到 qca6698aq；`371 #2` 本应写入 `include/linux/ieee80211-eht.h`，却因 fuzz 落进 `include/linux/ieee80211.h`。已按上游历史版本和 pre/post 实际内容修复。
- **上下文/格式修复**：其余 34 个 fuzz 补丁按当前 pre/post 重新生成（含 `984 #16`、`0902 #1` 的 hunk 计数/上下文缺陷），`237-006` 末尾悬空的 mac.c 文件头也随刷新移除；该段对应的重复 dead branch 已由 `5fb4b3a8d1` 有意删除，未恢复。修复提交 `930e5ce48c`。
- **阶段一验证（fuzz 清零后）**：内核全栈 `.rej=0`（`.orig=51`），mac80211 全栈 `.rej=0`（`.orig=60`）；全栈 fuzz=0、0 失败；此时剩余 603 条仅 offset 告警来自 163 个未改补丁，hunk 集合与修改前完全一致，逐条核验为当前上下文的精确匹配。mac80211 最终源码相对复核前仅在 3 个文件发生预期变化，内核公共文件内容无差异。**未编译、未刷机**。
- **offset 机械清零（提交 `04faa33086`）**：对 163 个补丁、603 条仅 offset hunk（kernel 35 个补丁/111 hunk，mac80211 128 个补丁/492 hunk；CVE 18 个补丁/50 hunk，legacy 145 个补丁/553 hunk），只按 GNU patch 报告的偏移量更新 hunk 头 old/new 起始行号；改动严格为 +603/−603 行，hunk 正文、上下文、增删行及文件模式不变。163 个补丁均以 `-F0` 在 pre/post 快照逐补丁重放通过（0 告警、post 逐字节一致）。
- **最终验证**：重跑两条全栈 1,134 次应用全部通过，0 fuzz、0 offset、0 失败；内核/mac80211 均 `.rej=0`、`.orig=0`（此前 51/60）；刷新前后最终源码树逐字节一致。**未编译、未刷机，main 未动**。
- **附注（未改）**：`0600-6` 新增的 `NF_CT_EXT_DSCPREMARK` 若与全部可选 conntrack 扩展同时启用，`NF_CT_EXT_NUM` 可达 11，会触发现有 `BUILD_BUG_ON(NF_CT_EXT_NUM > 10)`；上一版 6.18.68 目标构建配置中 `CONFIG_NF_CONNTRACK_EVENTS`、`TIMESTAMP`、`LABELS` 未启用，当前配置未触发，建议全配置编译前留意。该补丁的 `nf_ct_ext_types[]` 使用裸 `sizeof`，在当前结构对齐下与 `NF_CT_EXT_TYPE_SIZE()` 数值相同。
- **存档**：阶段一 `E:\work\archive\kernel-patch-warning-review-20261231\`；offset 清零 `E:\work\archive\kernel-offset-cleanup-20261231\`。

### 8.8 包层补丁应用告警根因清零（2026-12-31，修复阶段，源码级）

- **触发与复现**：2026-12-31 首次 `xiaomi_cr880x` / `20261231` / `cleanwifi` 验证编译成功生成 3 个镜像（构建报告：`E:\work\archive\kernel-6.18.71-build-20261231\BUILD-RESULT-20261231-xiaomi_cr880x.md`），但日志中另有 5 个包 22 个补丁的 40 条诊断（内核/mac80211 为 0）。按 `dl/` 洁净源码及构建日志真实顺序重放，逐条复现 40 条诊断及 13 个 `.orig`：`qca-ssdk` 6 条（3 格式 + 3 fuzz；401 #2 同时 offset 1）、`qca-nss-dp` 2 条（1 fuzz + 1 offset）、`qca-nss-drv` 29 条 offset、`qca-nss-ecm` 1 条 fuzz、`iproute2` 2 条 offset。
- **根因与修复**（提交 `0cd08aa675`）：22 个补丁全部由实际应用前后的 pre/post 快照重生成（保留作者信头、标准路径、结尾换行），逐条核对落点：
  - `qca-ssdk 400/401/402`：缺 EOF 换行；400 还含不存在的尾上下文 `####`，401 #2 声明 7/7 行而正文 6/6 行且起点偏 1；402 仅缺 EOF 换行（fuzz 1）。
  - `qca-nss-dp 100`：3 行前缀/1 行后缀的非对称上下文，GNU patch 将“前缀多于后缀”的 hunk 视为必须落在文件末尾，在非 EOF 处只能 fuzz 2；重建为对称 3/3 行上下文。`999` 的 +4 offset 由 100 净增 4 行导致。
  - `qca-nss-drv` 14 个补丁：陈旧行号（-19 到 +13 不等）；`0114/0115` 源自 NSS 14.0 版本化路径，归一为当前路径。`0115` 的 6 行上下文在 interface 与 bridge 两个函数重复，本次重建以 4 行前导上下文唯一锚定 interface，未落到已含等待循环的 bridge。
  - `qca-nss-ecm 0027`：EOF 之后多出不存在的空行上下文，fuzz 1；重建后恢复。
- **验证**：5 个包 117 个补丁完整重放（qca-ssdk 7、qca-nss-dp 4、qca-nss-drv 63、qca-nss-ecm 22、iproute2 21）为 0 fuzz、0 offset、0 失败、0 格式告警，工作树无 `.orig/.rej`；22 个补丁均以 `-F0` 应用并逐字节复现旧栈 postimage；5 个包最终源码树（2,314 个文件）与修复前逐字节一致。修复后的 64 个 hunk 中，61 个现有文件 hunk 旧上下文均唯一，其余 3 个为新文件 hunk。
- **范围与边界**：本轮修复 22 个补丁文件；其中 13 个主仓库已跟踪（7 个包补丁 + 6 个 qca-nss-drv feed 补丁）随提交持久化。其余 9 个仅在本地、被 `.gitignore` 排除的 NSS feed 中（qca-nss-drv 0034/0036/0037/0106/0107/0115/0123/100、qca-nss-ecm 0027）已原位修复并归档，未扩大到主仓库跟踪。**未更新 feeds、未刷机、未动 main**；本修复阶段未重新编译，随后在用户授权下完成的重编验证见 §8.9。
- **存档**：`E:\work\archive\kernel-6.18.71-package-patch-fixes-20261231\`（报告、40 条诊断明细、pre/post 快照、22 个候选、完整重放日志、feeds 修复前后快照）。

### 8.9 修复后重编与编译 warning 审计（2026-12-31，已重编，未刷机）

- **构建**：先清理 `qca-ssdk`、`qca-nss-dp`、`qca-nss-drv`、`qca-nss-ecm`、`iproute2` 五个包，再执行 `./build-ver.sh xiaomi_cr880x 20261231 cleanwifi`（`cleanwifi` 只清 mac80211/ipq-wifi，不能替代这五个包的 clean）。包清理 15:30:41–15:31:40 CST；重编产物于 15:35:45 CST 写毕，退出码 0；正式 make 日志 10,282 行，无 `make: ***`、`undefined reference`、`No rule to make target` 等错误。
- **补丁**：日志中 117 个补丁全部重新应用（qca-ssdk 7、qca-nss-dp 4、qca-nss-drv 63、qca-nss-ecm 22、iproute2 21），补丁格式/hunk/fuzz/offset 告警为 0，失败 0；构建树 `.orig/.rej=0`；实际构建源码与上一轮 clean-source 重放 postimage 一致；`build-ver.sh` 自检通过（`reo_status_poll` 无、998 `0x5d8`=3、TID=1）；`sha256sum -c sha256sums` 全部 OK。
- **产物**：`factory.ubi` 18,087,936 B SHA256 `9ebde0e455b38107f0decec8943b7c1b085af5be1528b29ca86c6547557fa7ba`；`sysupgrade.bin` 17,131,861 B SHA256 `0f7a1cee41050fdcfcf3508f480c3ee8a6d82e8172ecb4c11007da97e163e702`；`initramfs-uImage.itb` 17,029,760 B SHA256 `1f0f428d270ed23dc0a6ecabe2ff5e86774cd9521f7b6c60a925fb0d4cc0a853`；manifest 中 kernel 6.18.71、kmod-ath11k/kmod-mac80211 6.18.71.6.18.67-r1。详细哈希与归档：`E:\work\archive\kernel-6.18.71-build-20261231-r2\BUILD-RESULT-20261231-r2-xiaomi_cr880x.md`。
- **warning 审计**：正式日志仍有 181 条 warning 类文本：90 条 modpost `missing MODULE_DESCRIPTION()`、47 条 OpenWrt Makefile 依赖告警、23 条 iproute2/musl UAPI 宏重定义、6 条 ninja jobserver、6 条 libtool、2 条 ld.bfd `-z retpolineplt`、2 条 kmod 空包、2 条 make jobserver、1 条 libnetlink `#warning`、2 条宿主 kconfig `confdata.c` format-overflow。上述类别都在上一轮全量日志中出现过（modpost 旧集合 93 个，本轮 90 个全部包含于旧集合；iproute2 宏重定义旧 29 条、本轮 23 条），没有新增告警类别；这些属于上游内核/工具链/构建元数据项，不是这 22 个补丁引入的告警。本轮是增量重建，未重编的其它软件包在上一轮全量日志中的既有编译器告警（如 403 条带 `-W` 的条目）不会在本轮重现，不能据此宣称全树所有 warning 为 0。
- **边界**：修复后已重新编译成功，未刷机、未实机验证；`.config` 已恢复为开工前的 `cmcc_rax3000q / 20261229 / CONFIG_KERNEL_SLUB_DEBUG=y`，`main` 未动。上述 181 条已在后续 §8.10 完成根因清理并通过 clean 重编验证。


### 8.10 既有非补丁类 warning 与旧全量编译器告警根因清零（181 + 577 目标口径，2026-12-31，clean 重编验证）

> 本节保留 r3 阶段的 181/577 目标清零记录。后续残余构建工具告警追加清理与 r4 clean 重编见 §8.11。

**范围与最终结果**

- 目标：上一轮 r2 正式日志的 **181 条非补丁类 warning**，以及旧全量日志 `build-xiaomi_cr880x-20261231.log` 中的 **577 条既有编译器 warning**。
- 先在 `kernel-6.18.71`（base `f926da2d87` + 工作树改动）执行 `make target/linux/clean` 清空 `build_dir/target-aarch64_cortex-a53_musl/linux-qualcommax_ipq50xx`，再 clean `ucode`/`uhttpd`/`msd_lite`/`miniupnpd`，然后执行 `./build-ver.sh xiaomi_cr880x 20261231 cleanwifi`（普通版，`SLUB_DEBUG` 关闭）。构建时间 18:37:53–18:48:47 CST，rc=0，654 秒；最终日志 20,597 行，SHA256 `bd6143864e4801126748f4550f79c1522aaa721552620e070dc471fe5a5a9e72`。
- 中间一次验证构建失败（18:22:32–18:28:35）：`linux-atm` 的 707 补丁同时修改生成的 `.c`，导致 flex 未重新生成、`qgen` 链接缺 `yywrap`。根因修复是 707 只改四个 `.l`（由 flex 生成 `.c`），随后 linux-atm 单项 clean+compile 通过，最终完整 clean 构建成功；失败日志与修复测试日志保留在 `r3-build/`。
- 最终 `build-r3-final.log` 审计：181 类逐项 **全部 0**（Makefile 依赖 47、modpost description 90、iproute2 UAPI 重定义 23、ninja 6、ppp libtool 6、ld.bfd 2、kmod 空包 2、make jobserver 2、libmnl #warning 1、kconf confdata 2）；编译器 `[-W]` 告警 0；patch 应用告警 0；fatal/error 0。
- 6 个旧告警包都在最终日志中实际重编：linux-atm、iptables、miniupnpd、mac80211、iproute2、ppp。93 个主 `.ko`（79 内核 + 4 QCA + 7 backports + gpio-button-hotplug/ovpn/qca-nss-pppoe）全部含 `description=`；`CONFIG_MODULE_STRIPPED=y` 保持，`module.h` 仍为 `MODULE_INFO(description, _description)`；构建树 `.orig/.rej=0`。
- 构建由未提交工作树完成，产物 base-files 为 `2~f926da2d87`；随后改动提交为 `af2121f084`（构建/kernel warning 根因）与 `fbf14031af`（包层编译器 warning）。

**181 类的根因与修复**

| 类别 | 条数 | 根因/修复 |
|---|---:|---|
| Makefile 依赖 | 47 | 未导入 upstream hardware-support、缺 panthor firmware/kmod-lib-crc32c/kmod-echo、废弃的 crc32c/conntrack6 依赖；导入 `package/system/hardware-support`（含 scanner-support）与 `linux-firmware/arm.mk`，恢复 kmod 定义并修正 nat46/firewall/x86/jool/openvswitch/batman-adv/dahdi feed 依赖 |
| modpost 描述 | 90 | `204-module_strip.patch` 把 `MODULE_DESCRIPTION()` 改成 `MODULE_INFO_STRIP`，在 `CONFIG_MODULE_STRIPPED=y` 下被裁掉；保留其 `MODULE_INFO`，其余 strip 行为不变，并给唯一真缺的 `swconfig.c` 加 `MODULE_DESCRIPTION("Switch configuration API")` |
| iproute2 UAPI 重定义 + libmnl | 23 + 1 | 501 给 bundled sockios.h/if.h 加 `#ifndef`；所有 iproute2 变体 `+libmnl`、`HAVE_MNL:=y` |
| ninja jobserver | 6 | `rules.mk` 不再把 GNU pipe jobserver 传给 ninja（`MAKEFLAGS=`） |
| ppp libtool | 6 | staging DESTDIR 下 libtool `--finish` 为误报；仅 install 阶段加 `LIBTOOLFLAGS=--no-warnings`，编译/链接告警保留 |
| ld.bfd retpoline | 2 | msd_lite 新增 001，只在 x86 探测 `-z retpolineplt` |
| kmod 空包 | 2 | crypto-kpp 的 KCONFIG 改为实际启用 kpp.ko 的 `CONFIG_CRYPTO_KPP2`；kernel.mk 的 `kconfig_filter` 过滤所有显式 `=` 的 KCONFIG 项 |
| make jobserver | 2 | subdir.mk 对 flags 含 `-j1` 的子 make 清 MAKEFLAGS；kernel-defaults.mk 的 Initramfs 递归配方加 `+` |
| 构建阻断（额外发现） | — | 25.12 feed 的 provider rank 被 re-emit 进 `depends on` 形成自环（weechat/mpd）；回移 OpenWrt `87215b42ce`，并应用 weechat 上游冲突修复 |

**旧全量 577 条目标编译器 warning**

- linux-atm 452：补丁 702–714（702/703/704 + 705–714）；clean 构建额外暴露 `arpd/arp.c` 2 条 SIOCGSTAMP 重定义（补入 702）和两条宿主编译器告警（新增 715）。707 只改 `.l` 让 flex 生成 `.c`，确保 `200-no_libfl` 的 `yywrap` 进入生成代码。
- iptables 96：810/820/830（inline、header/poll、NO_LEGACY guard）。
- iproute2 24：501 + libmnl/HAVE_MNL 覆盖。
- backports kconf 2：mac80211 006。miniupnpd 2：feed `net/miniupnpd/patches/001-miniupnpd-remove-unused-tmp_p.patch`。ppp 1：503。

**残留工具提示与口径外 warning（不在 181/577 口径内）**

- 按本轮审计脚本口径（匹配 `warning:` 或 `WARNING`），最终日志有 75 行 warning/WARNINGS 文本：其中 3 行是 `autoreconf: export WARNINGS=` 环境输出（不是告警）；其余 72 条为 35 条 libtool staging 通知（linux-atm 29、iptables 6）、20 条 linux-atm autoconf/automake 弃用提示、11 条 configure 提示、6 条 ppp 构建时宿主机时钟跳变产生的 Clock skew（`pptp.la`/`minconn_la-minconn.lo` 的 mtime 快 0.59/0.64 秒；构建仍完成且产物校验通过）。
- 上述口径之外，日志还有 1 条 msd_lite 的 CMake CMP0177 开发者策略提示（`CMakeLists.txt:84`，带 3 行提示文本；旧全量日志与 r2 日志同样存在）和 2 条 FIT 生成时的 dtc `unit_address_vs_reg` 提示（`/configurations/config@mp02.1`，普通/initramfs 两个 ITB 各 1 条；来自 qualcommax 既有的 `DEVICE_DTS_CONFIG := config@mp02.1`，旧全量日志与 r2 日志同样存在）。这两类也不在 181/577 的口径内，且不是编译器 `[-W]` 告警。
- 本轮没有为这些残留新增 `-Wno`、编译参数或日志过滤。CMake 项是上游 CMakeLists 对 4.2 新策略未作显式选择；dtc 项源于 FIT 配置节点命名约定，改节点名可能影响 U-Boot 按配置名选择启动项，在未刷机验证前不改。若要求日志全零，需要为旧 autotools/libtool staging/configure 以及 CMake/FIT 命名另立范围（FIT 配置名改动需实机启动验证）。

> 后续提交 `6963820697` 已追加清理 CMake 项与 libtool/autoconf/多数 configure/cross-tools 提示；最终残余与 r4 构建见 §8.11。

**r3 产物与归档**

- factory.ubi 18,087,936 B，SHA256 `8a55b08893c2827103294e0281be92a8359dd1866e152280e5cf7df5ccce8b66`。
- sysupgrade.bin 17,142,101 B，SHA256 `18ed58cb59ee6eb8f30020936c835b9df74cbcada79fde78d564fd43c6264d71`。
- initramfs-uImage.itb 17,038,144 B，SHA256 `78b818a30f32484a4d63c2bc03aa3229aec2632a35ed844ce8c45b77fb351ca7`。
- manifest 7,985 B，SHA256 `6658c5eab6e64855dc4a4c96ed8bafd72fd3b837c74d6988dcad0d915a2c0e70`；kernel 6.18.71、kmod-ath11k/kmod-mac80211 6.18.71.6.18.67-r1。`sha256sum -c sha256sums` 全部 OK（8 个条目）。
- `build-ver.sh` 自检：`reo_status_poll` 无、998 碎片修复 `0x000005d8`=3、TID 修复 `rx_tid[params->tid]`=1。日志、配置、分析、模块审计、产物在 `E:\work\archive\kernel-6.18.71-build-20261231-nonpatch-warn\r3-build\`；总报告为同目录的 `WARNINGS-CLEANUP-REPORT.md`。

**feeds、配置与边界**

- feeds 本地改动：packages 22 个文件（含原有 curl 3 文件）、routing 1、telephony 9，feed HEAD 均未变；完整 diff 在 `feeds-state/` 并随文档提交。NSS feed 的既有本地改动未动、未纳入本记录。
- `.config` 已恢复为 HEAD 的 `cmcc_rax3000q / 20261229 / CONFIG_KERNEL_SLUB_DEBUG=y`；本次只构建 `xiaomi_cr880x` 普通版。未刷机、未实机验证。
- 已知边界：hardware-support 导入只完成包/元数据闭环，旧 procd 仍不支持 `/etc/hotplug.json.d/*.json` glob，完整组归属迁移和 44 个 6.12 target 的同步未做；详见 `missing-deps-root-cause.md` §3.4。feeds 改动只在本地工作树，尚未提交到各自上游 feed。


### 8.11 残余构建工具告警追加清理与 r4 clean 重编（2026-12-31）

**背景与代码修复**

- r3 完成 181/577 两个目标口径清零后，r3 日志还留有 72 条非目标工具提示（35 libtool、20 autoconf/automake、11 configure、6 Clock skew）、1 条 msd_lite CMake CMP0177 提示和 2 条 FIT dtc 提示。提交 `6963820697`（`package: clear remaining build-tool warnings`，5 文件，+67/−3）追加清理可安全根因处理的项。
- `msd_lite`：新增 `002-cmake-policy-cmp0177.patch`，在 CMake 4.2 下显式设 `CMP0177 NEW` 归一化 install 路径；单包 clean 重编 warning=0，安装文件仍为 `/etc/msd_lite/msd_lite.conf.sample`、`/usr/bin/msd_lite`。
- `linux-atm`：现有 200/300 补丁已经同时更新 Makefile.am 与 Makefile.in，移除不必要的 `PKG_FIXUP:=autoreconf`；20 条 autoconf/automake 弃用提示及 export 行消失。过滤不支持的 `--disable-nls`；设置 `MANIFEST_TOOL=:` 避免把宿主 `mt` 当作 ELF manifest 工具；install 阶段对 libtool staging 误报使用 `LIBTOOLFLAGS=--no-warnings`，并新增 `716-linux-atm-libtool-no-warnings.patch` 给旧 ltmain 补上该标准选项（不传该选项时默认行为不变）。单包最终仅剩 atmoamd 1 条。
- `iptables`：`Build/Configure` 改为 `$(call Build/Configure/Default,)` 以清除泄漏的裸参数 `libxtables`；过滤不支持的 `--disable-nls`；将 `MANIFEST_TOOL=:` 同时加入 `CONFIGURE_VARS` 与 `MAKE_FLAGS`（覆盖 `config.status --recheck` 的第二次 configure）；install 阶段抑制 libtool staging finish 提示。共清除 6 条 libtool、2 条 configure 参数、1 条裸参数和 1 条 cross-tools。
- `ppp`：删除不支持的 `--with-static-pcap`，过滤 `--disable-nls`；`MANIFEST_TOOL=:` 同样覆盖主 configure 与子 make；保留既有 install 阶段 libtool 提示。Clock skew 在独立 clean 重编未复现；最终全量构建的 Clock skew 见下文宿主时钟。
- 中途测试暴露旧 libtool 不认识 `--no-warnings`，fix4 在 linux-atm install 阶段失败（`libtool: unrecognized option`）；增加 716 后 fix5 通过。单包迭代与日志索引见 `r4-build/package-test-summary.md`。
- 当前相关补丁数：linux-atm 25、msd_lite 2、iptables 11、iproute2 22、ppp 17、mac80211 297、miniupnpd（feed）1；新增补丁文件为 `package/msd_lite/patches/002-cmake-policy-cmp0177.patch`、`package/network/utils/linux-atm/patches/716-linux-atm-libtool-no-warnings.patch`。

**r4 clean 构建与审计**

- 从提交 `6963820697` 开始，先 clean `target/linux` 与 `ucode`、`uhttpd`、`msd_lite`、`miniupnpd`、`linux-atm`、`iptables`、`iproute2`、`ppp`，再执行 `./build-ver.sh xiaomi_cr880x 20261231 cleanwifi`（普通版，SLUB_DEBUG 关闭）。clean rc=0；构建 2026-12-31 19:41:27–19:49:36 CST，489 s，rc=0。
- 主 make 日志 20,186 行（`wc -l`），SHA256 `c2f9e984dd27c045095b96e862399e5dc7b08fbdb2d904183bc8e46b6361c83d`；`build-ver.sh` 标准输出另存，SHA256 `520c486ccd182577a9ca78d8df3d0939bf4f4cdbb033ba01e74512336c700a7f`；warning 审计文件 SHA256 `c62d184513e61e8d2a3cce138804abf7d53d00f22c026b1bdc2b6c19932d5d6e`。
- 181 类 11 个细分项全部 **0**；编译器 `[-W]` 0；patch 应用告警 0；fatal 0；`.orig/.rej=0`。9 个预期重编包（含 6 个旧告警包）均有实际 compile 记录：msd_lite、ucode、uhttpd、linux-atm、iptables、ppp、miniupnpd、mac80211、iproute2。93 个主 `.ko` 全部含 `description=`（`primary_ko_total=93`、`primary_ko_missing_description=0`）。`build-ver.sh` 自检：`reo_status_poll` 无、998 碎片修复（0x5d8）=3、TID 修复（rx_tid）=1；`sha256sum -c sha256sums` 8/8 OK。
- **当前残余 warning**：
  - 主日志中 warning 类文本 13 行 = 实际 warning 11 行 + 2 行 `autoreconf: export WARNINGS=` 非告警。11 行为 8 行宿主 Clock skew、2 行 FIT dtc、1 行 atmoamd。
  - `build-ver.sh` 标准输出另有 2 条宿主 Clock skew（`.files-packageinfo` 等），未进入 /tmp 主 make 日志。全构建输出合计实际 warning **13 条**：Clock skew 10、FIT dtc 2、atmoamd 1；另有 2 行非告警 export 文本。
  - atmoamd：kernel 6.18 源码没有 `linux/atmoam.h`，configure 可选工具检测始终失败；该工具不在本固件包内，保留上游配置提示。
  - FIT dtc：`bootipq` 按 U-Boot 控制 DTB 的 `config_name` 列表查找 FIT 配置（`board/qca/arm/common/cmd_bootqca.c:config_select()`）；`ipq5018-mp02.1.dts` 等列出 `config@mp02.1`/`config-mp02.1`。未在未刷机验证下改 FIT 配置名，故保留 `config@mp02.1` 的 2 条 dtc 提示。
  - Clock skew：构建目录在 WSL ext4，`timedatectl` 显示 NTP active；构建中偶发文件 mtime 比 make 时钟超前 0.12–1.1 s（`modules.order`、`Makefile`、`config.h`、`.files-packageinfo`）。构建完成且产物 sha256 校验通过；未用日志过滤或 `-Wno`。install 阶段 libtool 的 `LIBTOOLFLAGS=--no-warnings` 仅用于已确认的 staging finish 误报，编译/链接阶段仍正常报警。

**r4 产物与归档**

| 产物（`xiaomi_cr880x` / `20261231` 普通版） | 大小 | SHA256 |
|---|---:|---|
| `openwrt-25.12-snapshot-20261231-qualcommax-ipq50xx-xiaomi_cr880x-squashfs-factory.ubi` | 18,087,936 B | `ea9cd860a9141b5dd6aa2efa1ec2c1ec0b1c85ba7e681cfc53fae949d71b2191` |
| `openwrt-25.12-snapshot-20261231-qualcommax-ipq50xx-xiaomi_cr880x-squashfs-sysupgrade.bin` | 17,142,103 B | `c1b4ad2a5aa6dfe1c98c04917d0f0e771d57430b8c99b853f979782907cf82d5` |
| `openwrt-25.12-snapshot-20261231-qualcommax-ipq50xx-xiaomi_cr880x-initramfs-uImage.itb` | 17,038,676 B | `9c875f4c750389011eee33ed369a3e3c24df7847e8ce099654aa6f110ecc12fb` |
| `openwrt-25.12-snapshot-20261231-qualcommax-ipq50xx-xiaomi_cr880x.manifest` | 7,985 B | `be4a7f5d7eafef47631945a5b179e24d0a33e08496b38e2fa252afdde7fc8ea9` |

- 产物归档：`r4-build/artifacts/xiaomi_cr880x-20261231-r4/`（9 个文件）；`sha256sum -c sha256sums` 8/8 OK。manifest base-files 版本为 `2~1b1ecf238f`（base-files 包本轮未重编，图像元数据沿用前一提交号；镜像内容来自提交 `6963820697`）。
- 构建配置另存 `r4-build/config-after-r4-build.config`（SHA256 `692fb6f23828ff75b799ff0060e8031434389af738c74408a286cd4d237ec82f`）；`.config` 已恢复为 HEAD 的 `cmcc_rax3000q / 20261229 / CONFIG_KERNEL_SLUB_DEBUG=y`（sha `11bfc6e7e057e778f2f5cc114c3db8fe6048665608cf3094b6736d41f6d258a0`）。
- 更详细报告：`E:/work/archive/kernel-6.18.71-build-20261231-nonpatch-warn/WARNINGS-CLEANUP-ROUND2-REPORT.md`；构建结果：同归档 `r4-build/BUILD-RESULT-r4-xiaomi_cr880x.md`；`r4-build/package-test-summary.md` 记录单包迭代。

**边界与关联记录**

- 未刷机、未实机验证；只构建 `xiaomi_cr880x` 普通版，未构建 `xiaomi_cr881x`、`cmcc_rax3000q`，也未构建 SLUB_DEBUG 版。`main` 未动。
- 本次 clean 范围为 `target/linux` 构建目录和上述 8 个包，不是全树 `dirclean`；其他未重编包可能继续使用旧构建产物。
- hardware-support 运行时集成未完整：旧 procd 不支持 `/etc/hotplug.json.d/*.json` glob，组归属/目标 profile 迁移未完成；44 个其他 target 仍为 6.12，未全体同步。feeds 改动仍只在本地并已记录在 `feeds-state/`，未推上游。
- r3 报告 `WARNINGS-CLEANUP-REPORT.md` 保留为前一轮历史记录；最终 r4 结果以本小节和 `WARNINGS-CLEANUP-ROUND2-REPORT.md` 为准。

---

## 九、构建

### 9.1 环境

```sh
# 清理 PATH（WSL 会继承 Windows PATH，含空格的路径会破坏
# package/Makefile:103 的 PATH 拼接 ⇒ find -execdir 拒绝执行 ⇒ install 失败）
export PATH="/home/mix1988/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/games:/usr/local/games:/snap/bin"

# 恢复 feeds（版本记录见 feeds-state/）
./scripts/feeds update -a
git -C feeds/packages checkout <feeds-state/README.md 中记录的 commit>
git -C feeds/packages apply feeds-state/packages-local-changes.diff
./scripts/feeds install -a
```

### 9.2 编译

```sh
# 版本码必须为 8 位日期 YYYYMMDD（如 20261229）；LuCI「固件版本」只显示日期，
# 禁止追加 -luci-... 等描述后缀。build-ver.sh / build-model.sh 会校验。
# 修改 mac80211 / hostapd / dnsmasq / busybox 补丁后必须加 cleanwifi，
# 否则复用 build_dir，补丁改动不生效
./build-ver.sh xiaomi_cr880x <YYYYMMDD> cleanwifi

# SLUB_DEBUG 调试版：
./build-ver.sh xiaomi_cr880x <YYYYMMDD> slub cleanwifi

# 仅修改 board file（ipq-wifi）时无需 cleanwifi（版本码已在 .config 中）：
make package/firmware/ipq-wifi/clean
./build-model.sh xiaomi_cr880x
```

> **版本码与镜像文件名规则（2026-12-29 起）**：`CONFIG_VERSION_CODE` 只接受且只显示 8 位日期 `YYYYMMDD`。`build-ver.sh` 传入带后缀的版本码、或 `.config` 中的版本码不是纯日期，都会直接拒绝构建；`CONFIG_EXTRA_IMAGE_NAME` 必须为空，`build-model.sh` 会在构建前校验。镜像文件名使用同一个日期版本码，不再追加 `-luci-...` 等描述后缀。新构建示例：`openwrt-25.12-snapshot-20261229-qualcommax-ipq50xx-xiaomi_cr880x-squashfs-sysupgrade.bin`。
>
> 已构建的历史镜像（如 `20261229-luci-dhcp-cr881x`）未重编，保留原名与镜像内旧版本字符串；如需现有产物也完全统一，必须重新编译并重新刷机。

### 9.3 编译后检查

```sh
find build_dir -name '*.rej' | wc -l        # 必须为 0
grep -nE 'error:' /tmp/build-<机型>.log      # 真实错误（不要只看 tail -20）
```

---

## 十、已知限制与待办

### 10.1 待办

| 项 | 说明 |
|---|---|
| **backports 6.18.26 → 6.18.67** | ✅ 已完成：278/278 dry-run、mac80211 编译通过、代码审计通过；**待刷机验证** |
| **musl CVE-2026-107891** | ✅ 已加补丁（`toolchain/musl/patches/007-regex-avoid-int-overflow-in-regcomp.patch`，取自上游 7813e9119e）；待编译验证 |
| **coldboot 注释与代码不一致** | 见 [§6.4](#64-️-已知项注释与代码不一致待核实) |
| **cr881x / cmcc_rax3000q** | ✅ `slab_max_order=1` 已同步到两台机型的 DTS bootargs（三机型一致） |
| **IPQ807x / 红米 AX6 实机验证** | 全部 IPQ807x 机型（含 `Device/redmi_ax6`）均未编译、未实机测试 |
| **802.11k/v 双频切换与多 AP 漫游** | 🧪 **已编入测试镜像，待实机验证（2027-01-02）**：已改用 full `wpad-mbedtls`（含 `CONFIG_WNM=y`、`CONFIG_IEEE80211R=y`）、官方 `usteer` 2026-12-16 修复版及 `luci-app-usteer`，并新增首次启动脚本为 AP 接口补 `ieee80211k=1`、`bss_transition=1`；加入控制链根因修复（hostapd RRM 能力位集合判断、hostapd/usteer BTM 通知 u32/INT32 配对、usteer 从 hostapd 读取 SSID、connected_time 64 位、`seen_5ghz` 后再 steering、配置接线、`aggressiveness_mac_list` 越界、LuCI 选项名），并补齐 11r/BTM 的 PMKSA 保留、WNM/MBO 请求缓冲长度、RRM beacon-request 的 Dialog Token 回传与 usteer `update_config` 列表保留，并修复 usteer netifd 启动请求环（PR #37）；重编 `xiaomi_cr880x` 成功，未刷机。待做：所有 AP 统一主 SSID/加密并在 usteer 设置 `ssid_list`；`xiaomi_cr881x`、`cmcc_rax3000q` 未重编；实机验证 NSS offload 下的 RSSI/SNR、usteerd 内存、双频与多 AP steering；802.11r 与 `wnm_sleep_mode` 未默认启用。详见 HANDOFF §416.0（背景见 §393.0、§405.0、§408.0–§411.0）。 |
| **有线 Mesh（多 AP 有线回程）** | ⏳ **待办（先定范围）**：若指同 SSID/同加密的普通有线多 AP + 漫游，不需要 kuncy7 Mesh，只需 AP/桥接配置、k/v/r 与引导策略；若指厂商式 EasyMesh（有线 controller/agent、自动发现/统一管理），需另评估 prplMesh/EasyMesh，当前固件未包含。详见 HANDOFF §380.0、§381.0、§405.0。 |
| **无线 Mesh 回程（NSS 802.11s offload）** | ⏳ **待评估移植**：本树已有基础 `ath11k` mesh offload 补丁，但当前 `.config` 中 `CONFIG_ATH11K_NSS_MESH_SUPPORT` 未设置、`ath.mk` 仍绑 `NSS_FIRMWARE_VERSION_11_4`；kuncy7 当前 std（12.5）/256m（12.2）镜像均已启用 mesh offload，并已有崩溃恢复与多跳修复补丁。先评估/移植其 12.x 依赖修正、相关补丁及内存成本；full `wpad-mbedtls` 也是必要条件。详见 HANDOFF §375.0、§405.0。 |
| **内核安全基线（6.18.68+7 → 6.18.71）** | ✅ **源码/补丁级完成，已重编验证（2026-12-31）**：已升级至 6.18.71；累计回移 50 条内核 CVE + 10 条无线 CVE（12 个补丁），3 条内核 CVE 经源码核实不适用；扩展复核覆盖 1,174 条公告且无缺证据漏网；内核/mac80211 的 917 条补丁告警与包层 22 个补丁的 40 条诊断已全部清零（内核 0 fuzz/0 offset/0 失败，包层 117 个补丁 0 告警；完整补丁栈 `.rej=0`、`.orig=0`）；2026-12-31 首次验证编译暴露包层诊断，修复后再次编译成功（产物校验通过；当时的 181 条非补丁类 warning 已在 §8.10 完成根因清零并重编验证）。mac80211 保持 6.18.67。分支 `kernel-6.18.71` 已推送，未提交给 main。详见 §8.5–§8.11。 |

### 10.2 已知限制

```
· AP_VLAN / WDS / Mesh 的 NSS 卸载：ath11k 驱动侧支持不完整
· IPsec / TLS / CAPWAP 类 NSS 卸载：NSS FW 12.5 不提供（平台限制）
· NSS 卸载下 mac80211 的 airtime 统计全为 0（数据面不经 host）
  ⇒ ATF 只能依赖固件侧；station dump 的速率 / 重试为假值
· 无线 PPE / Direct Switch：新平台的 Wi-Fi↔PPE 直连需要对应 PPE 驱动与厂商 Wi-Fi 驱动；本树 IPQ5018 构建未启用 QCOM_PPE/QCOM_EDMA，Wi-Fi 数据面由 NSS Wi-Fi offload 承担，不需要另行实现
· eDPD / DPD 双频（2.4 GHz、5 GHz）尚未解决：2.4G eDPD 未启用；
  5G DPD 的使能仅按 BDF 默认值推断、未实测确认；双频 coldboot 已开不等于 DPD 已解决
· 启用 memcg 限制插件内存时须保持 panic_on_oom=0
```

### 10.3 本版已知问题

> 适用版本：`20261227-backports67-musl`（2026-12-28 重建）。
>
> **修复版本状态（2026-12-29）**：`20261229-luci-dhcp-cr881x` 已编入 §10.3.1 的 LuCI DHCP 选项修复与 §10.3.3 的 `xiaomi_cr881x` `02_network` 修复；三机型均已编译并完成 rootfs/镜像内静态验证，待刷机验证（详见 HANDOFF §378.0）。§10.3.2 AX210 项仍待 A/B 复测。

#### 10.3.1 LuCI DHCP 服务器选项缺失（确认；已编入 20261229，待刷机验证）

- **现象**：`网络 → 接口 → LAN → 编辑 → DHCP 服务器 → 常规设置` 缺少“忽略接口”，同时缺少“强制”“DHCP 选项”“DHCPv4 服务”等 dnsmasq 专属项，只剩“动态 DHCP”“租约时间”等基础项。三机型共用同一套 LuCI/ucode，均受影响。dnsmasq 实际已安装并运行，已有配置不受影响。
- **根因**：本版 ucode 为 `2026.07.09~b885dd0f-r5`，其 `/s` 正则语义已变化；LuCI `26.284.22350` 的 `getFeatures` 仍用 `^Compile time options:`、`^Features:` 旧写法，匹配失败后 `dnsmasq` 特性被误判为 false。上游已确认：[openwrt/luci#9250](https://github.com/openwrt/luci/issues/9250)。
- **临时绕过（仅 AP 模式）**：
  ```sh
  uci set dhcp.lan.ignore='1'
  uci commit dhcp
  /etc/init.d/dnsmasq restart
  ```
  不要用取消“动态 DHCP”代替：它只停动态租约，配置了静态租约的客户端仍会得到服务；IPv6 RA/DHCPv6 需另行检查关闭。路由模式不要设 `ignore=1`，否则 LAN 客户端拿不到地址。
- **20261229 版本（2026-12-29 已回移、已编译，待刷机验证）**：已在本仓库的本地 LuCI feed 回移上游 `openwrt/luci` 提交 `0529dca7`（luci-base: fix feature detection patterns）与 `95a84c0c`（luci-base: fix ubus getFeatures() crash）；改动记录在 `feeds-state/luci-local-changes.diff`，feed 固定 HEAD 仍为 `76f7b462d8d842cb392c2902d35af34ee4ae2130`。待刷机后验证“忽略接口 / 强制 / DHCP 选项”等是否恢复；不改 DHCP 出厂默认。

#### 10.3.2 Intel AX210 2.4 GHz 连接问题（OpenWrt 社区重连根因已定位；本机指向客户端 USB 2.5GbE 网卡干扰，拔掉后恢复、待 A/B 复测）

- **OpenWrt/6.18 社区 2.4G 重连问题——根因已定位（不是内核 6.18）**：[论坛帖 #601](https://forum.openwrt.org/t/ipq5018-nss-offload-on-kernel-6-18-with-the-upstream-ethernet-stack-gl-b3000/253014/601) 在 GL-B3000 上复现并定位：IPQ5018 2.4 GHz 射频固件 **2.6.0.1** + NSS offload 时，客户端离开 2.4 GHz 后无法重连，WPA 握手无法完成；帖子说明这与 5 GHz、QCN9074、客户端型号以及 NSS 12.5 固件版本无关，换用 2.7.0.1 射频固件后不再出现。[#628](https://forum.openwrt.org/t/ipq5018-nss-offload-on-kernel-6-18-with-the-upstream-ethernet-stack-gl-b3000/253014/628) 的 AX210 测试在 2.7.0.1 上运行 30 小时、多次重连成功，[#633](https://forum.openwrt.org/t/ipq5018-nss-offload-on-kernel-6-18-with-the-upstream-ethernet-stack-gl-b3000/253014/633) 显示该修复已并入社区树 2026.10.08 版本。
- **本版固件状态**：本发布（20261227）及 20261121 镜像的 IPQ5018 2.4 GHz 固件均为 `WLAN.HK.2.7.0.1-01744-QCAHKSWPL_SILICONZ-1`（包 `ath11k-firmware-ipq5018-qcn6122 2025.12.17-r1`）。因此上述社区重连根因在本版不适用；没有对应的 AP 内核补丁需要留到下一版。
- **LWN 6.18.42 线索**：[LWN 1087414](https://lwn.net/Articles/1087414/) 是一条 Framework 13 用户的 Linux 6.18.42 反馈，同时提到 AX210 和显示问题，但未说明 2.4G，也未给出 AP 信息或 dmesg。6.18.42 的 iwlwifi 改动是边界校验、TAS/WoWLAN 路径修复；后续 6.18.43–6.18.68 的变更日志中未发现针对 AX210 2.4G 的修复或回退。该反馈是客户端 Linux `iwlwifi`，而本版 AP 镜像没有 `iwlwifi`，不能作为本版 AP 根因。
- **本机 Windows 实测（2026-12-28，20261227 镜像）**：测试 PC 的 AX210（驱动 24.90.0.3）2.4 GHz 反复报“特定的网络不可用 / RSSI 255”，hostapd 无认证/关联记录。手机可连 `OpenWrt-2.4G`，同一 PC 的 5G 正常；PC 连手机 2.4 GHz 热点也失败。AP 2.4 GHz 因此可排除，问题在 AX210 客户端侧。（本次测试时 Realtek Gaming USB 2.5GbE / 以太网2 / 8156 在线。）
- **恢复验证与勘误（2026-12-29 更新）**：用户补充 2026-12-28 晚已拔掉 **Realtek Gaming USB 2.5GbE（以太网2，`USB\VID_0BDA&PID_8156`）**。日志核对：8156 最后到达 12-28 19:25:46；23:14 冷启动时只有以太网3（8153）在 23:14:31 重新到达，23:13—23:18 的 DHCP/网络配置日志中无 8156；而 23:00 的 2.4G-only 失败测试时 WLAN 已断开、SSH 仍可走以太网2，说明 8156 当时仍在 ⇒ **8156 在冷启动前已被拔掉**。此后 2.4G 成功连接 `OpenWrt-2.4G`（PHY 802.11ax、WPA、DHCP 192.168.20.244）；恢复双频后 5G→2.4G 切换成功，手机 2.4G 热点（`荣耀WIN RT`，ch4、802.11ax）也已验证可连接。**因此，之前把恢复归因于“完整冷启动”应勘误为：恢复与拔掉 8156 高度相关，首要怀疑该 USB 2.5GbE 网卡干扰 2.4 GHz；冷启动是否单独必要及具体机理待 A/B 插回验证。**
- **Intel 白皮书范围核对（2026-12-29）**：下载并检索 Intel《USB 3.0* Radio Frequency Interference Impact on 2.4 GHz Wireless Devices》白皮书（[Intel 页面 ID 841692](https://www.intel.com/content/www/us/en/content-details/841692/usb-3-0-radio-frequency-interference-impact-on-2-4-ghz-wireless-devices-white-paper.html)，2012-04，22 页；[USB.org 全文 PDF](https://www.usb.org/sites/default/files/327216.pdf)）全文：`2.5GbE` / `GbE` / `Ethernet` / `network adapter` / `AX210` / `AX200` / `Wi-Fi 6` / `802.11ax` 均为 0 次，`2.5` 仅出现在 `2.4–2.5 GHz` 频段。该文以 USB 3.0 外置硬盘和无线鼠标为例，说明 USB 3.0 连接器/线缆会在 2.4 GHz ISM 频段产生宽带噪声（接上外部 HDD 时噪声底提高约 20 dB），降低附近无线接收机的 SNR/灵敏度，并给出外设屏蔽、笔记本 USB 3.0 连接器屏蔽和天线远离等缓解建议；文中还提到蓝牙可能受类似影响，但没有 Wi-Fi 6/AX210 或任何 USB 2.5GbE 网卡的测试。**因此这份白皮书只能支持“USB 3.0 RFI 是 2.4 GHz 干扰的通用机制”，不能证明本机 8156 对 AX210 的具体影响；本机归因仍待插回 8156 的 A/B 复测。**本次检索也未找到 Intel 针对 AX210 + 2.5GbE 的专门文档。
- **建议**：先保持这块 8156 不插；如果确实需要 2.5GbE 有线，优先尝试更换 USB 端口、带屏蔽的延长线或更换网卡，并观察 2.4 GHz 是否稳定。严格确认因果需要做 A/B：在 2.4G 连接正常时插回 8156（先不接网线，再试接网线）→ 观察 2.4G 是否失效/断开 → 拔掉确认是否恢复。AP 2.4 GHz 与固件无异常，不建议继续改 AP 参数或等 AP 更新；普通冷启动不是已验证的修复方法。

#### 10.3.3 xiaomi_cr881x WAN 口 DHCP 获取不到 IP（根因已定位：CPU 口顺序写反；已编入 20261229，待刷机验证）

- **反馈**：2026-12-28 21:28 论坛反馈（用户转发截图）：CR881x 无线已正常，但“WAN口 DHCP不到IP地址”。同帖提到为 CR881x 补了脚本/构建分支；未提供 dmesg、日志、构建号或镜像文件名。
- **根因（2026-12-29 源码定位）**：当前 20261227 镜像包含 `02_network` 的 `xiaomi,cr881x` 分支（commit `3b402d19cc`），但分支内的 CPU 口顺序写反了：`ucidef_add_switch` 的两个 CPU 参数为 `"4u@eth0" "8u@eth1"`，而 helper `_ucidef_finish_switch_roles` 按角色出现顺序依次配对 CPU 口（`port=$cpu$(((index - 1) % n_cpu))`），首个角色 `lan` 拿到 `eth0`、第二个 `wan` 拿到 `eth1`。因此本分支实际仍生成 `lan=eth0`、`wan=eth1`，与注释/提交说明期望的 `WAN=eth0`、`LAN=eth1` 正好相反（与旧的 `99-default_network` 相比，CPU 口归属并未改过来）。**错的是 CPU 口分配顺序，不是外口 VLAN 成员**：LAN VLAN 仍含 port0–2，WAN VLAN 仍含 port3。
- **修复（2026-12-29）**：CPU 口顺序改为 `"8u@eth1" "4u@eth0"`，角色定义 `0:lan:1 1:lan:2 2:lan:3 3:wan` 不变。helper 模拟生成结果为 LAN 角色 ports `0 1 2 8`、device `eth1`；WAN 角色 ports `3 4`、device `eth0`；network `lan=eth1`、`wan=eth0`。此顺序与 hzyitc 仓库的 CR881x swconfig [02_network](https://github.com/hzyitc/openwrt-redmi-ax3000/blob/ipq50xx-mainline-kernel-5.15-openwrt-23.05/target/linux/ipq50xx/base-files/etc/board.d/02_network) 一致；OpenWrt 官方 CR8818 支持提交 [ff8d29d](https://github.com/openwrt/openwrt/commit/ff8d29d358a7d0d03c642314e9383a749a026c42) 也把 YT9215 port4 标为 `cpu`（接 IPQ5018 内部 GE PHY / dp1）、port8 的 SGMII 接 dp2，并把 WAN 设为 `eth0`。同时修正了 CR880x 分支上方两行写反的 VLAN 注释（实际为 vlan1 `1 2 3 + 6`→eth1、vlan2 `4 + 5`→eth0）。
- **状态**：源码已修正并提交，已编入 `20261229-luci-dhcp-cr881x`（2026-12-29 三机型编译与镜像内静态验证通过）；**20261227 镜像仍不包含此修复**，需刷机后验证。验证重点：`/etc/board.json` 中 `network.wan.device=eth0`、`network.lan.device=eth1`，以及 WAN 口能否获取 DHCP 地址。若修复后 WAN 正常而 LAN 异常，再单独检查 dp2/SGMII 链路，本次不盲改 DTS/驱动。

---

## 十一、致谢

```
上游基础
  qosmio/openwrt-ipq      分支 swconfig-6.18、NSS 补丁集
  OpenWrt                 25.12-nss 分支、v25.12.7 安全公告
  Linux stable            6.18.69
  QSDK / QCA              NSS 12.5 驱动与固件、ath11k 固件

第三方贡献
  Julius Bairaktaris      qca-nss-drv 14 个加固补丁；zlib 补丁清理依据
  Stanislaw Pal (kuncy7)  qca-nss-drv 5 个补丁（IPQ50xx 时钟/复位、N2H 保护等）
  Robert Marko / Ansuel Smith / Christian Marangi
                          qca-nss-drv 早期内核移植补丁
  hzyitc                  IPQ50xx coldboot 的 reserved-memory 布局参考
  Felix Fietkau           AQL broadcast 支持（已并入上游）
  Tencent CodeBuddy Security (zeroday zhao)
                          skb_ext COW xfrm refcount 下溢漏洞发现

本项目工作
  见第一节
```

---

## 许可

本仓库为 OpenWrt 派生树，遵循 OpenWrt 许可（GPL-2.0 及组件各自许可）。
各补丁保留其原始作者与许可声明。
