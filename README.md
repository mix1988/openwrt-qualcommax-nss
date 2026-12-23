# OpenWrt qualcommax NSS 基线（IPQ50xx / IPQ807x / IPQ60xx）

> **本仓库是 [qosmio/openwrt-ipq](https://github.com/qosmio/openwrt-ipq) 分支 `swconfig-6.18` 的派生基线**，
> 在原作者工作基础上做了**安全加固、内存调优、IPQ50xx 实测验证**。
>
> **定位**：一份可直接用于多机型的共享基线。机型差异只体现在 `target/linux/qualcommax/image/*.mk`
> 与 `.config`，安全补丁与内存调优属于通用 Linux 层，加新机型时**自动生效**。

---

## 目录

- [一、我们做了什么（与原仓库的差异）](#一我们做了什么与原仓库的差异)
- [二、版本矩阵](#二版本矩阵)
- [三、支持的机型](#三支持的机型)
- [四、NSS 支持情况](#四nss-支持情况)
- [五、coldboot（冷启动校准）状态](#五coldboot冷启动校准状态)
- [六、内存与系统调优](#六内存与系统调优)
- [七、安全加固明细](#七安全加固明细)
- [八、构建](#八构建)
- [九、已知限制与待办](#九已知限制与待办)
- [十、致谢与来源](#十致谢与来源)

---

## 一、我们做了什么（与原仓库的差异）

### 1.1 纠正一个关键认知：IPQ50xx 的 NSS **已实测可用**

原 README 写的是：

> "Most of my NSS patches for IPQ50xx have been blind guesswork (I do not own any),
> and thus far unsuccessful."

**这句话对我们已不成立。** 本基线在 IPQ5018 + QCN6122 硬件上：

```
✅ NSS 卸载实际工作（qca_nss_dp / ecm / qca_nss_drv 全部加载，
   nss_offload=1，数据面走 NSS 而非 host CPU）
✅ 2.4G 下行实测 344 Mbps（iperf3 四流，HE40，2SS）
   峰值 344、四次测试 258/332/334/344，室外均值 317 Mbps
✅ 5G（QCN6122）正常起来，双 radio 同时工作
✅ 长时间运行稳定（打流 + 空闲混合场景）
```

**⇒ IPQ50xx 不是"瞎猜"，是跑通并量化过的。**

### 1.2 新增的安全加固（对齐 OpenWrt v25.12.7）

| 类别 | 内容 |
|---|---|
| 包补丁 | **62 个**（procd 4 / ustream-ssl 2 / hostapd 6 / busybox 14 / dnsmasq 36） |
| 包升级 | **14 个**（含 CVSS 9.8 的 uhttpd、20 个 CVE 的 mbedtls） |
| 内核补丁 | **7 条**（IPv6 UAF / conntrack 3 条 / skb_ext 3 条） |
| 净减补丁债 | **-21 个**（清掉内容已并入上游的旧补丁） |

详见[第七节](#七安全加固明细)。

### 1.3 新增的内存调优

| 项 | 改动 | 效果 |
|---|---|---|
| `slab_max_order` | 3 → **1** | 停流后 MemAvailable **+26.4 MB**，SUnreclaim **-26.9 MB** |
| `zram_size_mb` | 64 → **128** | 插件+打流突发的减压空间翻倍 |
| `vm.panic_on_oom` | 2 → **0** | 内存吃紧时杀进程而非整机重启 |

详见[第六节](#六内存与系统调优)。

### 1.4 coldboot

已实测确认 ipq5018 / qcn6122 均为**启用**状态，详见[第五节](#五coldboot冷启动校准状态)。

---

## 二、版本矩阵

| 组件 | 版本 | 说明 |
|---|---|---|
| **内核** | **6.18.68** | + 7 条 cherry-pick 自 6.18.69 stable |
| **backports / mac80211** | **6.18.26** | 含 286 个补丁（其中 `nss/` 子目录 121 个） |
| **NSS 驱动** | 12.5 | qca-nss-drv / qca-nss-dp / qca-nss-ecm |
| **ath11k 固件** | WLAN.HK.2.7.0.1-01744 | `ath11k-firmware-ipq5018-qcn6122` |
| **交换方案** | SSDK / swconfig | **不是 DSA**（我们移除了 qca8k DSA 补丁） |
| **OpenWrt 基线** | 25.12-nss 分支 | 派生自 qosmio |

### 2.1 关键：为什么用 SSDK/swconfig 而不是 DSA

本树**不使用** DSA qca8k / tag_8021q，因此移除了相关的 17 个补丁：

```
target/linux/generic/pending-6.18/  714, 759, 761, 762a-d, 763, 779, 782, 784, 785
target/linux/qualcommax/patches-6.18/  0959b, 0959e, 0999, 9999
package/kernel/qca-nss-dp/patches/  107
```

**⇒ 因此 OpenWrt 25.12.6 里那个 "ipq50xx QCA8337 DSA 固定链路" 回归对本树不适用**
（DTS 里 DSA switch 节点 = 0，走 `ess-switch`/SSDK 路径）。

---

## 三、支持的机型

### 3.1 IPQ50xx（本基线主要验证平台）

```
xiaomi_cr880x    ← 小米 CR8806/CR8808/CR8809/Redmi AX3000（本项目主要测试机）
xiaomi_cr881x
xiaomi_ax6000
cmcc_rax3000q
cmcc_pz-l8
glinet_gl-b3000
elecom_wrc-x3000gs2
iodata_wn-dax3000gr
linksys_mr5500 / mx2000 / mx5500 / mx6200 / spnmx56
yuncore_ax830 / ax850
zyxel_scr50axe
```

**硬件构成**：IPQ5018（2.4G + 交换 + NSS） + QCN6122（5G）

### 3.2 IPQ807x（含红米 AX6）

```
redmi_ax6          ← 红米 AX6（IPQ8071A）
xiaomi_ax3600 / ax9000
netgear_wax218 / wax620 / wax630 / rax120v2 / sxr80 / sxs80
linksys_mx4200v1 / mx4200v2 / mx4300 / mx5300 / mx8500 / homewrk
asus_rt-ax89x / aliyun_ap8220 / arcadyan_aw1000 / buffalo_wxr-5950ax12
cmcc_rm2-6 / compex_wpq873 / dynalink_dl-wrx36 / edgecore_eap102
edimax_cax1800 / prpl_haze / qnap_301w / spectrum_sax1v1k
tplink_deco-x80-5g / eap620hd-v1 / eap660hd-v1
yuncore_ax880 / zbtlink_zbt-z800ax / zte_mf269 / zyxel_nbg7815 / nwa210ax
```

**⇒ 红米 AX6 的 `Device/redmi_ax6` 定义**已存在**于 `ipq807x.mk`，无需新增。**
但**本基线未在 AX6 实机上验证过**，安全补丁与内存调优是通用的，需实测确认。

### 3.3 IPQ60xx

```
netgear_wax610 / wax610y / wax620 ...
```

---

## 四、NSS 支持情况

### 4.1 本基线实测过的（IPQ5018 + QCN6122）

| 功能 | 状态 | 备注 |
|---|---|---|
| WiFi 卸载（AP/STA） | ✅ | 数据面走 NSS |
| PPE / 路由卸载 | ✅ | ECM 正常 |
| PPPoE 卸载 | ✅ | |
| VLAN 卸载 | ✅ | |
| 桥接卸载 | ✅ | |
| AP_VLAN（NSS offload） | ⚠️ | ath11k 驱动侧支持不完整 |
| WDS 卸载 | ⚠️ | 需 `nss/` 补丁，部分场景未测 |
| Mesh 卸载 | ⚠️ | 有基础支持，未全面验证 |
| IPsec / TLS / CAPWAP 等 | ❌ | NSS FW 12.5 不提供，与平台无关 |

> **⚠️ 说明**：上表只列**我们在 IPQ50xx 上真正验证过的**项目。
> 原仓库的 IPQ807x/IPQ60xx 矩阵（TUNIPIP6/PPPOE/L2TPV2/BRIDGE/VLAN/MAP_T/TUN6RD/GRE/
> PPPT/IGS/VXLAN/MATCH/MIRROR 等）来自原作者在 IPQ807x 上的测试，**未在本基线复测**，
> 因此不在此处断言。需要时请以实机测试为准。

### 4.2 性能基线（IPQ5018 + QCN6122，2.4G）

```
测试条件：iperf3 -c <上游> -t 30 -P 4 -R，ch4，HE40，2SS
          (对照：10 个邻居 AP，ch6 有 -61 dBm 的强干扰)

实测：344 / 334 / 332 / 258 Mbps（室外，约 10 m 无格挡）
      均值 317 Mbps，峰值 344 Mbps
      四流分别 88.5 / 73.3 / 95.6 / 89.7 Mbps（极差 30%，无饿死）

PHY 反推：link 报 MCS6(309)，但吞吐 344 > 309
          ⇒ 实际 ≥ MCS8(412.9)，效率约 83%
```

**⇒ 对比小米原厂固件同场景，本基线无性能回退。**

---

## 五、coldboot（冷启动校准）状态

### 5.1 各平台的实际配置（源码级验证）

**验证方法**：在 backports 6.18.26 源码上按真实顺序应用全部 112 个 ath11k 补丁，
读取 `drivers/net/wireless/ath/ath11k/core.c` 的最终 `ath11k_hw_params[]` 表。

| 平台 | `coldboot_cal_mm` | `coldboot_cal_ftm` | `cbcal_restart_fw` |
|---|---|---|---|
| **ipq5018 hw1.0**（2.4G，我们用） | **true** | **true** | **true** |
| **qcn6122 hw1.0**（5G，我们用） | **true** | **true** | **true** |
| ipq6018 hw1.0 | **false** | **false** | true |
| ipq8074 hw2.0 | true | true | true |
| qcn9074 / qca6390 / wcn6855 / qca2066 / qca6698aq | false | false | false/true |

### 5.2 这两个标志位是什么意思

```c
/* drivers/net/wireless/ath/ath11k/core.c */
bool ath11k_core_coldboot_cal_support(struct ath11k_base *ab)
{
    if (ab->hw_params.coldboot_cal_ftm)
        return ab->hw_params.coldboot_cal_ftm;
    return ab->hw_params.coldboot_cal_mm;      /* 生产线 vs 普通模式 */
}
```

```
coldboot_cal_mm  = true  ⇒ 固件启动后先跑一遍完整射频校准，
                            完成后通过 QMI 回 COLD_BOOT_CAL_DONE 指示
cbcal_restart_fw = true  ⇒ 收到该指示后，驱动把固件重启一次
                            （ath11k_qmi_fwreset_from_cold_boot）
                            然后用校准结果正常启动
```

### 5.3 我们在 IPQ50xx 上踩过的坑（已解决）

```
❌ 现象：5G radio 完全起不来，约 40 秒后固件 user-PD 看门狗把整个 Q6 拉挂，
        一个 phy 都没有

根因（qmi.c 的逻辑）：
  当 coldboot 关闭时，qcom,caldb-addr 只在
  ath11k_core_coldboot_cal_support() 分支里被查询；
  早于 patch 201 的实现里，caldb 请求被回答成物理地址 0，
  qmi.c 把 0 原样转发给固件 ⇒ 5G user PD 永远起不来

解决：
  · patch 201/202：让 coldboot 关闭时也正确使用 qcom,caldb-addr
  · DTS wifi1：qcom,ath11k-fw-memory-mode = <1>（固件才会请求 caldb 段）
                + qcom,caldb-addr = <0x4e800000>
  · patch 906：把 ipq6018 的 coldboot 关掉（该平台 remoteproc 重启不工作）

现状：两个 radio 都正常起来，coldboot 保持启用
```

### 5.4 ⚠️ 已知项：注释与代码不一致（待核实）

**`ath11k/920-wifi-ath11k-add-hw-params-for-QCN6122.patch` 里的注释写着：**

```
[OpenWrt/CR880x note] cold boot calibration stays DISABLED for QCN6122 here
(coldboot_cal_mm = false, matching upstream) ...
Consequently the working combination on this board is
    wifi1: fw-memory-mode = <1>, qcom,caldb-addr = <0x4e800000>,
           and coldboot_cal_mm left false
```

**但该补丁实际添加的代码是 `.coldboot_cal_mm = true`，且最终源码里 qcn6122 就是 `true`。**

```
⇒ ★ 注释与代码矛盾（基线 1cbf36db6a 起就是这样，非本次改动引入）
⇒ 但这套组合【实测能正常工作】（双 radio 起得来、344 Mbps 无回退）
⇒ 暂不改动，标记为待核实项：确认注释是陈旧描述，还是代码需要改回 false
```

### 5.5 上游背景（为什么 ipq807x 开、ipq60xx 关）

```
OpenWrt commit b0422af 原文：
  "move to kernel 6.6 fixed the remoteproc restart => ipq807x 已重新启用
   ipq60xx still seems to be broken => keep it disabled"

最新（2026-01 IPQ9574 补丁）：
  "remoteproc firmware crashes with a fatal error, or firmware stops sending
   qmi responses, appearing to hang. Leave coldboot calibration disabled for now."

⇒ 上游至今对 ipq60xx/ipq50xx 家族持保守态度
⇒ 我们的 IPQ50xx 组合实测可用，但 multipd 下每个 user PD 各做一遍校准
   会导致多次 root 重启（HANDOFF §70.4/§162.0 有分析），
   若要做「只让 leader 做 + 串行化」需改驱动，当前未做
```

---

## 六、内存与系统调优

### 6.1 `slab_max_order = 1`（核心收益）

**文件**：`target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq5018-cr880x.dts`（bootargs）

**根因（源码 + 实测双证）：**

```
ath11k CE 中断每秒约 1,808 次 skb 分配
  ⇒ 高频 churn 打乱 order=3（32 KB / 12 对象）的 skb_data_cache 排布
  ⇒ 558 个 slab 里 306 个「半空」（partial 54.8%），装满率仅 71.2%
  ⇒ 冗余 160 个 slab = 5.00 MB
  ⇒ SLUB 不归还半空 slab（kmem_cache_shrink 实测只释放 5 个）
  ⇒ slab 水位抬高 ⇒ MemAvailable 被压到 12.9~40 MB 摆动
```

**改动效果（对照实验，打流参数完全一致）：**

| 指标 | order=3（改前） | **order=1（改后）** | 改善 |
|---|---|---|---|
| 峰值 MemAvailable | 16.4 MB | 22.4 MB | +6.0 |
| 峰值 SUnreclaim | 78.1 MB | 74.7 MB | -3.4 |
| **停流后 MemAvailable** | **22.6 MB** | **49.0 MB** | **+26.4 MB** |
| **停流后 SUnreclaim** | 74.4 MB | **47.5 MB** | -26.9 |
| **skb_data_cache 装满率** | 52.0% | **93.4%** | +41.4 pp |
| **partial 占比** | 81.0% | **16.2%** | -64.8 pp |

**⇒ 机制**：NSS 归还 skb 后 19 秒内 slabs 从 4,953 降到 2,706（order=1 立刻释放）；
对照组只从 1,591 降到 1,421。

**⇒ 峰值安全性**：pswpin / pswpout / allocstall / oom_kill **全部为 0**。

### 6.2 `zram_size_mb`：64 → 128 MiB

**文件**：`target/linux/qualcommax/base-files/etc/uci-defaults/99-zram-cr8808`

**依据**（`Documentation/admin-guide/blockdev/zram.rst`）：
```
"little point creating a zram of greater than twice the size of memory"
（期望压缩率 2:1 ⇒ 我们 161.6 MB 内存的天花板是 322 MiB，128 MiB 仍保守）

"zram uses about 0.1% of the size of the disk when not in use"
（声明 128 MiB 的空闲成本约 0.13 MB，且只在页真正写入时才分配 RAM）
```

**为什么需要**：
```
社区实测（256 MB 设备）：HomeProxy 35.2 MB / Nikki 55.3 MB / OpenClash 93.8 MB RSS
我们的预算：MemAvailable 49.7 MB − 打流突发 25.6 MB = 可给插件 24.1 MB
⇒ 装代理插件 + 打满流量，64 MiB swap 不够
```

### 6.3 `vm.panic_on_oom`：2 → 0

**文件**：`target/linux/qualcommax/base-files/etc/sysctl.d/zz-nss-tuning.conf`

**依据**（`Documentation/admin-guide/sysctl/vm.rst` 原文）：
```
"If this is set to 2, the kernel panics compulsorily even on the above-mentioned.
 Even oom happens under memory cgroup, the whole system panics.
 The default value is 0.
 1 and 2 are for failover of clustering."
```

**⇒ 2 会让 memcg 内 OOM 也整机 panic 重启，等于让 cgroup 内存限制失效。**
**⇒ 改 0：交给 OOM killer 选牺牲者（插件被杀、系统存活）。**

> **★ 这是有意偏离小米原厂（stock 是 2），已在配置文件里写明理由。**
> ⚠️ 若日后启用 memcg 限制插件内存，必须保持 0，并配 `oom_score_adj` 保护
> procd / nss / ath11k 等关键进程。

### 6.4 其他保持原厂的值

```
vm.min_free_kbytes = 2048          （用户明确要求不改）
vm.watermark_scale_factor = 240    （复现原厂 min→high 缓冲带）
vm.percpu_pagelist_high_fraction = 100
net.netfilter.nf_conntrack_max = 16384
```

### 6.5 NSS 缓冲区（保持原厂）

```
n2h_high_water_core0 = 16336（小米原厂 stock 值，见 qca-nss-pbuf.init 注释）
⇐ 这是「突发上限」不是「常驻分配量」：
   空闲时 NSS 持有 3,421 个 skb（8.8 MB，20.9% of cap）
   打流峰值 13,397 个（34.3 MB，82.0% of cap），从未触及上限
   降到 <13,397 才省峰值，但会削突发 ⇒ 丢包/卡顿
```

---

## 七、安全加固明细

### 7.1 包升级（14 个）

| 包 | 原版本 | **新版本** | 修复 |
|---|---|---|---|
| **uhttpd** | 2026-08-24 | **2026-11-05** | ★ **CVSS 9.8** `/ubus` list 堆破坏（未认证 root RCE）<br>7.5 槽位耗尽 / 3.7 越界读 |
| **mbedtls** | 3.6.7 | **3.6.8** | **20 个 CVE**（含 TLS 客户端认证绕过） |
| **dropbear** | 2025.89 | **2026.95** | CVE-2026-146431 ECDSA 时序泄漏私钥 |
| **odhcpd** | 2026-06-29 | **2026-12-14** | 7.1 栈泄漏+崩溃 / 3.1 越界读 |
| **iwinfo** | 2026-01-14 | **2026-12-16** | 5.7（324+ 网络时 rpcd 栈溢出） |
| **zlib** | 1.3.1 | **1.3.2** | CVE-2022-37434（★ aarch64 实际不适用，但清掉死代码补丁） |
| **libubox** | 2026-03-13 | **2026-11-02** | 2.3（ABI 保持 20260213 ⇒ 二进制兼容） |
| **ucode** | 2026-01-16 | **2026-07-09** | socket fd / types 原型 / ubus proto 生命周期 |
| **ca-certificates** | 20260223 | **20261130** | 根证书集更新 |
| **curl** | 8.21.0 | **8.23.0** | 多项安全修复（在 feeds 里单独更新） |
| **procd** | 2026-03-13 | 同版本 +4 补丁 | 7.0 hotplug 注入 → root / 6.7 伪造 uevent |
| **hostapd/wpad** | 2025-08-26 | 同版本 +6 补丁 | ★ 空口可断开任意客户端 / w1.fi 2026-2/3/4/5 |
| **busybox** | 1.37.0 | 同版本 +14 补丁 | CVE-2026-88833 udhcpc / tar 4 项 / nslookup / awk |
| **dnsmasq** | 2.93 | 同版本 +36 补丁 | CVE-2026-93007/93008/93006/93009 + SAD DNS |

### 7.2 内核补丁（7 条，cherry-pick 自 Linux 6.18.69 stable）

放 `target/linux/generic/backport-6.18/`：

| 编号 | 修复 |
|---|---|
| `900` | IPv6 转发代理路径 **UAF**（`ip6_forward_proxy_check`） |
| `901` | `nf_conntrack_reasm` **扩展头解析无迭代上限**（构造 64 KB jumbogram 可达 ~8k 次循环，CPU DoS） |
| `902` | 同上，不把 transport header 重置为 fragment header |
| `903` | `netfilter: conntrack` **master 链深度无限制** |
| `950` | `skb_ext_put_sp()` 幂等化（sec_path 可能被释放两次） |
| `951` | `skb_ext_put_mctp()` 幂等化 |
| `952` | ★ **`skb_ext` COW 的 xfrm_state 引用计数下溢** |

```
952 的成因（上游 commit 0f48b1d42710，发现者 Tencent CodeBuddy Security）：
  skb_ext_maybe_cow() 按 active bit 取引用，
  而 __skb_ext_put() 按 offset 放引用 ⇒ 取/放判据不一致
  共享 chunk 上 __skb_ext_del(SEC_PATH) 只清 active bit 却保留 offset/sp->len，
  后续 COW 副本带着数据但未取引用，释放时放下【从未获取的】引用
  ⇒ BUG: KASAN slab-use-after-free in xfrm_input_state_lookup
  ⇒ 普通用户可触发（本地提权级）

★ 依赖关系：950 + 951 → 952（上游标注 Stable-dep-of，不可打乱）
★ 编号说明：905~909 被 genirq、910~931 被 crypto 占用，故用 950~952
```

### 7.3 明确不适用的漏洞（已核实，不必再查）

```
OpenSSL 13 个 CVE        → 我们用 Mbed TLS，未装 libopenssl
dnsmasq-full 的 DNSSEC/DHCPv6 批次 → 装的是基础版（但共享代码路径的补丁仍打了）
ddns-scripts 9.0 / pbr 8.8 / usteer / udpspeeder / miniupnpd / nat46 → 均未安装
libpcap(7) / libevent(8) / lldpd → 未安装
LuCI 应用类 5 项（uhttpd/travelmate/unbound/mwan3/footstrap）→ 均未安装
airoha 专属 3 个 CVE     → 我们是 qualcommax
ipq50xx QCA8337 DSA 回归 → 我们走 SSDK/swconfig，DTS 里 DSA 节点 = 0
```

---

## 八、构建

### 8.1 环境准备

```sh
# 1. 必须清 PATH（WSL 会继承 Windows PATH，含空格的路径会破坏 OpenWrt 的
#    package/Makefile:103 拼 PATH 逻辑 ⇒ find -execdir 拒绝执行 ⇒ install 失败）
export PATH="/home/mix1988/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/games:/usr/local/games:/snap/bin"

# 2. 恢复 feeds（版本记录见 feeds-state/）
./scripts/feeds update -a
git -C feeds/packages checkout <feeds-state/README.md 里记录的 commit>
git -C feeds/packages apply feeds-state/packages-local-changes.diff
./scripts/feeds install -a
```

### 8.2 编译

```sh
# ★ 改了 mac80211 / hostapd / dnsmasq / busybox 补丁后，必须加 cleanwifi
#   不加会复用 build_dir ⇒ 补丁改动不生效，白编
./build-model.sh xiaomi_cr880x <版本码> slub cleanwifi

# 只改 board file（ipq-wifi）时不用 cleanwifi：
make package/firmware/ipq-wifi/clean
./build-model.sh xiaomi_cr880x <版本码>
```

### 8.3 编译后必查

```sh
find build_dir -name '*.rej' | wc -l          # 必须为 0
grep -nE 'error:' /tmp/build-<机型>.log        # 真实错误（不要只看 tail -20）
```

---

## 九、已知限制与待办

### 9.1 待办

| 项 | 说明 |
|---|---|
| **backports 6.18.26 → 6.18.67** | 已完成完整评估（427 文件差异、286 补丁顺序叠加 dry-run 通过率 90%），待实施 |
| **musl CVE-2026-107891** | `regcomp()` 整数溢出，需重编工具链；可利用面窄 |
| **coldboot 注释与代码不一致** | 见 §5.4，待核实是陈旧注释还是代码需改回 |
| **cr881x / cmcc_rax3000q** | `slab_max_order=1` 目前只加到 cr880x 的 DTS，其余机型未同步 |
| **红米 AX6 实机验证** | `Device/redmi_ax6` 已存在，但本基线未在 AX6 实机跑过 |

### 9.2 已知限制

```
· AP_VLAN / WDS / Mesh 的 NSS 卸载：ath11k 驱动侧支持不完整
· IPsec / TLS / CAPWAP 类 NSS 卸载：NSS FW 12.5 不提供（平台限制，与固件版本无关）
· NSS 卸载下 mac80211 的 airtime 统计全为 0（数据面不经 host）⇒
  ATF 只能靠固件侧；station dump 的速率/重试是假值
· 若启用 memcg 限制插件内存，必须保持 panic_on_oom=0
```

---

## 十、致谢与来源

```
上游基础
  qosmio/openwrt-ipq          分支 swconfig-6.18  ← 本仓库的派生来源
  OpenWrt                     25.12-nss 分支、v25.12.7 安全公告
  Linux stable                6.18.69（内核补丁来源）

NSS 相关
  QSDK / QCA                   NSS 12.5 驱动与固件
  qosmio                      NSS 补丁集（patches/nss/ 121 个）

IPQ50xx 冷启动 / 内存布局
  hzyitc                      ipq50xx-coldboot 的 reserved-memory 布局
  （本树 DTS 第 780-800 行的内存映射表按该布局重排）

内存调优
  Julius Bairaktaris          zlib ARM inflate 补丁的清理依据（commit 44094dc1f8）
  内核文档                    zram.rst / vm.rst（zram 与 panic_on_oom 的依据）

安全漏洞发现
  Tencent CodeBuddy Security  skb_ext COW xfrm refcount 下溢（CVE 待分配）

原作者与移植者区分
  · 借鉴的补丁保留原作者署名
  · 我们的适配/移植部分标注为本项目
```

---

## 许可

本仓库作为 OpenWrt 派生树，遵循 OpenWrt 的许可（GPL-2.0 及组件各自许可）。
各补丁保留其原始作者与许可声明。
