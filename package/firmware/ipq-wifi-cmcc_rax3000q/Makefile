# SPDX-License-Identifier: GPL-2.0-only
#
# CMCC RAX3000Q dedicated ath11k board files (board-2.bin)
#
# 为什么单独建包：
#   1) ipq-wifi 的 generate-ipq-wifi-package 宏在本树注册不出 Kconfig 符号；
#   2) ipq-wifi 一个 SoC 只装一份 board-2.bin（整文件覆盖，不合并），
#      与 ipq-wifi-redmi_ax3000 互相冲突。
#
# 数据来源：QSDK 11.5 官方工程 package/firmware/ipq-wifi/board-cmcc_rax3000q.*
# 原始文件（QSDK）：
#   board-cmcc_rax3000q.ipq5018  2.4G  board_id=36  md5 14171266eb42f9e6b765b0e2eefbe36e
#   board-cmcc_rax3000q.qcn6122  5G    board_id=96  md5 9722ec830818059909c8e40a917995e9
# 当前文件（2026-12-28 V-FIX：2.4G BDF 的 0x45C 03→00，对齐 cr880x 的 b36 世代位）：
#   board-cmcc_rax3000q.ipq5018  2.4G  board_id=36  md5 31ce2bcfbbdf0b019cbebc48f2c17dd2
#   board-cmcc_rax3000q.qcn6122  5G    board_id=96  md5 9722ec830818059909c8e40a917995e9（未改）

include $(TOPDIR)/rules.mk

PKG_NAME:=ipq-wifi-cmcc_rax3000q
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0-only
PKG_MAINTAINER:=mix1988

include $(INCLUDE_DIR)/package.mk

define Package/ipq-wifi-cmcc_rax3000q
  SECTION:=firmware
  CATEGORY:=Firmware
  TITLE:=CMCC RAX3000Q board files (ath11k)
  DEPENDS:=@TARGET_qualcommax
endef

# 纯数据包：只把 src/ 拷进 build dir，不编译
define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
	$(CP) ./src/* $(PKG_BUILD_DIR)/
endef

define Build/Compile
	true
endef

define Package/ipq-wifi-cmcc_rax3000q/install
	$(INSTALL_DIR) $(1)/lib/firmware/ath11k/IPQ5018/hw1.0
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/board-cmcc_rax3000q.ipq5018 $(1)/lib/firmware/ath11k/IPQ5018/hw1.0/board-2.bin
	$(INSTALL_DIR) $(1)/lib/firmware/ath11k/QCN6122/hw1.0
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/board-cmcc_rax3000q.qcn6122 $(1)/lib/firmware/ath11k/QCN6122/hw1.0/board-2.bin
endef

$(eval $(call BuildPackage,ipq-wifi-cmcc_rax3000q))
