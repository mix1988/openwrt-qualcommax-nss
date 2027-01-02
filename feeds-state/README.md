# feeds 状态记录

> 最后更新：2027-01-02 CST（初版 2026-12-23 09:56:40 CST；本次追加 usteer 控制链修复补丁）
> 原因：feeds 是独立 git 仓库，被主仓库 .gitignore 排除，
>       记录本地改动与固定 HEAD，便于在干净 feed 上还原。
>       2026-12-31 增补：非补丁 warning 根因清理所需的 packages/routing/telephony 本地改动
>       （新增 weechat / librespeed-common / oslec、miniupnpd 补丁及依赖调整）。

## feeds/packages

```
remote = https://git.openwrt.org/feed/packages.git
branch = openwrt-25.12
HEAD   = 8db338fe2d731cd357c97de7b9857e2cb121103e
date   = 2026-09-09 17:09:31 +0000
subject= openwisp-config: fetch release tarball instead of git clone
```

> 2026-12-31 只执行 `git fetch origin openwrt-25.12` 拉取对象（origin 已到
> `4b5fdf5`），没有 checkout/pull，本地 HEAD 仍是 `8db338f`。本轮新增的
> weechat / librespeed-common 内容取自该分支中的对应提交；librespeed 的
> Kconfig 递归修复按本地 `librespeed-cli-rust` 0.1.1 上下文做了适配。

### 本地改动（31 个文件，含原有 curl 3 个文件；另含 usteer 升级与修复补丁）

```
M  net/curl/Config.in
M  net/curl/Makefile
M  net/curl/patches/200-no_docs_tests.patch
 M multimedia/tvheadend/Makefile
 M net/jool/Makefile
 M net/openvswitch/Makefile
 M utils/librespeed-cli-rust/Makefile
 M utils/sane-backends/Makefile
?? net/miniupnpd/patches/
?? net/weechat/
?? utils/librespeed-common/
?? net/usteer/patches/
 M net/usteer/Makefile
```

- curl 3 个文件为**原有暂存改动**（安全升级 8.21.0 → 8.23.0），本轮未动。
- 2026-12-31 新增：weechat（含上游 Kconfig 递归修复）、librespeed-common
  （含公共包递归修复）、miniupnpd 告警补丁，以及 tvheadend/sane-backends
  组 ID 对齐、jool/openvswitch 去掉已废弃 `kmod-nf-conntrack6` 并把
  `kmod-lib-crc32c` 限定到 `LINUX_6_12`、openvswitch 旧 crc32c 依赖对齐。
- 2027-01-02：`net/usteer/Makefile` 从 2025-10-04（`1d6524c6e6`）升级到官方 `openwrt-25.12` 的 2026-12-16 安全修复版（`e6549816573e`）；只改该包的版本/源校验，不整体更新 feed。
- 2027-01-02：为 usteer 增加 8 个本地补丁：BTM 通知字段按 INT32 解析（与 hostapd 的 u32 序列化配对）、connected_time 64 位换算、SSID 从 hostapd get_status 读取、仅在 `seen_5ghz` 后做 band steering、UCI 配置接线（`probe_steering`/`band_steering_signal_threshold`/`reassociation_delay`）、`aggressiveness_mac_list` 越界修复、`update_config` 保留未提交的列表字段、netifd 启动请求环修复（usteer PR #37）。配套 hostapd 改动直接落在主仓库受控文件 `package/network/services/hostapd/src/src/ap/ubus.c` 及 hostapd 补丁。
- 完整 diff 已存：`feeds-state/packages-local-changes.diff`（134,289 B，
  31 个文件，含上述原有 curl 改动、usteer 升级与 8 个补丁）。
- 2027-01-02：含上述 8 个 usteer 补丁的镜像已重编（构建 rc=0，未刷机）；干净 feed checkout 用上述 diff 重建通过。

## feeds/luci

```
remote = https://git.openwrt.org/project/luci.git
branch = openwrt-25.12
HEAD   = 76f7b462d8d842cb392c2902d35af34ee4ae2130
date   = 2026-10-31 18:04:33 +0100
subject= luci-app-unbound: fix stored XSS in lease trigger notice
```

### 本地改动（5 个文件）

```
 M applications/luci-app-firewall/htdocs/luci-static/resources/view/firewall/zones.js
 M applications/luci-app-firewall/po/zh_Hans/firewall.po
 M applications/luci-app-usteer/htdocs/luci-static/resources/view/usteer/usteer.js
 M modules/luci-mod-status/htdocs/luci-static/resources/view/status/include/10_system.js
 M modules/luci-base/root/usr/share/rpcd/ucode/luci
```

  ⇒ 完整 diff 已存：`feeds-state/luci-local-changes.diff`（8,343 B，5 个文件）

> 2027-01-02 增补：`luci-app-usteer` 的 `band_steering_signal_threshold` 选项名去掉尾随空格，避免页面保存的 UCI 名称带空格而无法命中 usteer 的配置白名单；这项修改与 usteer 配置接线补丁一起生效。
>
> 2026-12-29 回移 upstream `openwrt/luci` 提交 `0529dca7a263a9ce713dd043d87467d16544e204`（luci-base: fix feature detection patterns）与 `95a84c0c4369cfaad6b67961b2c5e6be0870f528`（luci-base: fix ubus getFeatures() crash）；修复 ucode 2026.07.09 下 dnsmasq/odhcpd 特性识别失败导致 DHCP 服务器选项缺失。待编译/刷机验证。

## feeds/routing

```
remote = https://git.openwrt.org/feed/routing.git
branch = openwrt-25.12
HEAD   = cc66db23430a923df3fe7941a097c5fd4040087b
date   = 2026-08-06 14:31:29 +0200
subject= babeld: initialize metric in the ubus add_filter handler
```

### 本地改动（1 个文件）

```
 M batman-adv/Makefile
```

- 2026-12-31：`kmod-lib-crc32c` 改为 `+LINUX_6_12:kmod-lib-crc32c`，
  与当前内核版本下的包可用性对齐。
- 完整 diff 已存：`feeds-state/routing-local-changes.diff`（577 B）。

## feeds/telephony

```
remote = https://git.openwrt.org/feed/telephony.git
branch = openwrt-25.12
HEAD   = 2618106d5846a4a542fdf5809f0d3ed228ce439b
date   = 2025-12-27 21:03:22 +0100
subject= asterisk: remove app-voicemail-imap module
```

### 本地改动（9 个文件）

```
 M libs/dahdi-linux/Makefile
?? libs/dahdi-linux/patches/210-kernel-h-Add-wrappers-for.patch
?? libs/dahdi-linux/patches/211-Kbuild-Use-ccflag-y.patch
?? libs/oslec/
```

- 2026-12-31：dahdi-linux 6.18 forward-port，并新增提供 `kmod-oslec` 的
  oslec 包，以补齐 dahdi-linux 对回声消除模块的依赖；
  `libs/oslec/` 含 Makefile 与 5 个源码文件。
- 完整 diff 已存：`feeds-state/telephony-local-changes.diff`（44,166 B）。

## feeds/video

```
remote = https://github.com/openwrt/video.git
branch = openwrt-25.12
HEAD   = 094bf58da6682f895255a35a84349a79dab4bf95
date   = 2025-11-27 12:18:29 +0100
subject= mesa: bump host pip requirements tools verion for python 3.13 support
```

（无本地改动；本轮未改动）

> `feeds/nss_packages` 与 `feeds/sqm_scripts_nss` 的既有本地状态不属于本轮
> warning 清理范围，本轮未改动，也未在本记录中新增其 diff。

---

## 还原方法

```sh
# 1. 从 feeds.conf 拉取各 feed（版本见上）
./scripts/feeds update -a

# 2. 切到记录的 commit
git -C feeds/packages  checkout 8db338fe2d731cd357c97de7b9857e2cb121103e
git -C feeds/luci      checkout 76f7b462d8d842cb392c2902d35af34ee4ae2130
git -C feeds/routing   checkout cc66db23430a923df3fe7941a097c5fd4040087b
git -C feeds/telephony checkout 2618106d5846a4a542fdf5809f0d3ed228ce439b

# 3. 应用本地改动（在仓库根目录执行，使用绝对 diff 路径）
git -C feeds/packages  apply "$PWD/feeds-state/packages-local-changes.diff"
git -C feeds/luci      apply "$PWD/feeds-state/luci-local-changes.diff"
git -C feeds/routing   apply "$PWD/feeds-state/routing-local-changes.diff"
git -C feeds/telephony apply "$PWD/feeds-state/telephony-local-changes.diff"

# 4. 安装 feed 到 package/feeds/
./scripts/feeds install -a
# 本轮新增包（如尚未被 -a 自动安装时）：
./scripts/feeds install librespeed-common weechat oslec
```

★ 关键提醒：feeds/packages 的 curl 8.21.0 → 8.23.0 安全升级（3 个文件）
   仍保留在 `packages-local-changes.diff` 中；2026-12-31 的 warning 清理改动
   也合并到同一 diff。本地 packages HEAD 仍为 `8db338f`，远程 25.12 分支本轮
   fetch 到 `4b5fdf5`，**只选择性导入对象/改动，没有整体 pull**。
