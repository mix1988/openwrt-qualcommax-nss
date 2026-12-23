# SPDX-License-Identifier: MIT
#
# gh-ipopt — GitHub 主站 IP 优选（写入 dnsmasq，解决网页打不开）
#
include $(TOPDIR)/rules.mk

PKG_NAME:=gh-ipopt
PKG_VERSION:=1.0.8
PKG_RELEASE:=1

PKG_LICENSE:=MIT
PKG_MAINTAINER:=localfirmware

include $(INCLUDE_DIR)/package.mk

define Package/gh-ipopt
	SECTION:=net
	CATEGORY:=Network
	TITLE:=GitHub frontend IP optimizer for dnsmasq
	URL:=https://github.com
	# curl 是硬依赖：探测用 --resolve 精确指定 IP，uclient-fetch 无此功能
	# 2026-12-17 核实：固件已内置 curl 8.21.0（196 KB）+ libcurl，
	#  CONFIG_PACKAGE_curl=y / CONFIG_PACKAGE_libcurl=y
	#  ⇒ 不会额外增大镜像
	DEPENDS:=+curl +dnsmasq
	PKGARCH:=all
endef

define Package/gh-ipopt/description
	探测 GitHub 各前端的可用 IP，把最快的写入 dnsmasq，
	解决「github.com 网页打不开 / Release 下载失败」这类
	「DNS 给了不可达 IP」的问题。

	· 不改 hosts 文件，只通过 dnsmasq 的 address 选项生效
	· 关闭时把自己写入的条目全部删除，回到完全跟随上级 DNS
	· 定时重新探测，IP 变化后自动更新
endef

define Package/gh-ipopt/conffiles
/etc/config/gh-ipopt
endef

define Build/Compile
endef

define Package/gh-ipopt/install
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./files/gh-ipopt $(1)/usr/sbin/gh-ipopt

	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/gh-ipopt.config $(1)/etc/config/gh-ipopt

	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/gh-ipopt.init $(1)/etc/init.d/gh-ipopt
endef

define Package/gh-ipopt/postinst
#!/bin/sh
# ★ 2026-12-21 修复：只 enable 不会执行 start_service，而 write_cron() 在
#   start_service 里 —— 所以 apk 热替换后 crontab 是空的，cron-tick 永不触发
#   （实测：热替换后 /etc/crontabs/root 为 0 字节，5 小时没有任何定时动作）。
#   加 restart：既保持开机自启，又真正跑一遍 start_service 把 cron 写进去。
[ -n "$${IPKG_INSTROOT}" ] || {
	/etc/init.d/gh-ipopt enable 2>/dev/null
	/etc/init.d/gh-ipopt restart 2>/dev/null
	/etc/init.d/gh-ipopt enable 2>/dev/null
}
exit 0
endef

define Package/gh-ipopt/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || /etc/init.d/gh-ipopt stop 2>/dev/null
exit 0
endef

$(eval $(call BuildPackage,gh-ipopt))
