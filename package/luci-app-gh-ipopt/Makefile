# SPDX-License-Identifier: MIT

include $(TOPDIR)/rules.mk

LUCI_TITLE:=LuCI support for gh-ipopt (GitHub IP optimizer)
LUCI_DEPENDS:=+gh-ipopt
LUCI_PKGARCH:=all

define Package/luci-app-gh-ipopt/conffiles
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
