# feeds 状态记录

> 最后更新：2026-12-29 09:40 CST（初版 2026-12-23 09:56:40 CST）
> 原因：feeds 是独立 git 仓库，被主仓库 .gitignore 排除，
>       记录 feeds/packages 的 curl 8.23.0 升级与 feeds/luci 的 getFeatures 修复等本地改动，以便还原。

## feeds/packages

```
remote = https://git.openwrt.org/feed/packages.git
branch = openwrt-25.12
HEAD   = 8db338fe2d731cd357c97de7b9857e2cb121103e
date   = 2026-09-09 17:09:31 +0000
subject= openwisp-config: fetch release tarball instead of git clone
```

### 本地改动（3 个文件）

```
M  net/curl/Config.in
M  net/curl/Makefile
M  net/curl/patches/200-no_docs_tests.patch
```

  ⇒ 完整 diff 已存：feeds-state/packages-local-changes.diff（0 B）

## feeds/luci

```
remote = https://git.openwrt.org/project/luci.git
branch = openwrt-25.12
HEAD   = 76f7b462d8d842cb392c2902d35af34ee4ae2130
date   = 2026-10-31 18:04:33 +0100
subject= luci-app-unbound: fix stored XSS in lease trigger notice
```

### 本地改动（4 个文件）

```
 M applications/luci-app-firewall/htdocs/luci-static/resources/view/firewall/zones.js
 M applications/luci-app-firewall/po/zh_Hans/firewall.po
 M modules/luci-mod-status/htdocs/luci-static/resources/view/status/include/10_system.js
 M modules/luci-base/root/usr/share/rpcd/ucode/luci
```

  ⇒ 完整 diff 已存：feeds-state/luci-local-changes.diff（7394 B）

> 2026-12-29 回移 upstream `openwrt/luci` 提交 `0529dca7a263a9ce713dd043d87467d16544e204`（luci-base: fix feature detection patterns）与 `95a84c0c4369cfaad6b67961b2c5e6be0870f528`（luci-base: fix ubus getFeatures() crash）；修复 ucode 2026.07.09 下 dnsmasq/odhcpd 特性识别失败导致 DHCP 服务器选项缺失。待编译/刷机验证。

## feeds/routing

```
remote = https://git.openwrt.org/feed/routing.git
branch = openwrt-25.12
HEAD   = cc66db23430a923df3fe7941a097c5fd4040087b
date   = 2026-08-06 14:31:29 +0200
subject= babeld: initialize metric in the ubus add_filter handler
```

（无本地改动）

## feeds/telephony

```
remote = https://git.openwrt.org/feed/telephony.git
branch = openwrt-25.12
HEAD   = 2618106d5846a4a542fdf5809f0d3ed228ce439b
date   = 2025-12-27 21:03:22 +0100
subject= asterisk: remove app-voicemail-imap module
```

（无本地改动）

## feeds/video

```
remote = https://github.com/openwrt/video.git
branch = openwrt-25.12
HEAD   = 094bf58da6682f895255a35a84349a79dab4bf95
date   = 2025-11-27 12:18:29 +0100
subject= mesa: bump host pip requirements tools verion for python 3.13 support
```

（无本地改动）

---

## 还原方法

```sh
# 1. 从 feeds.conf 拉取各 feed（版本见上）
./scripts/feeds update -a

# 2. 切到记录的 commit
git -C feeds/packages checkout <上表的 HEAD>
git -C feeds/luci     checkout <上表的 HEAD>

# 3. 应用本地改动（若有 diff 文件）
git -C feeds/packages apply feeds-state/packages-local-changes.diff
git -C feeds/luci     apply feeds-state/luci-local-changes.diff

# 4. 安装 feed 到 package/feeds/
./scripts/feeds install -a
```

★ 关键提醒：feeds/packages 里我们升级了 **curl 8.21.0 → 8.23.0**（安全修复），
  改动为 net/curl 的 3 个文件，见 packages-local-changes.diff。
  同时 feeds/packages 的 HEAD 比 25.12.7 时的远程落后（我们是 8db338f，
  远程是 a52a4a1f），**只单独取了 net/curl，没有整体 pull**，
  避免引入 507 个无关 commit。
