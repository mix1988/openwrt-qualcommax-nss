#!/bin/sh
# 只在「radio 已经存在」时动手：sysupgrade 会保留旧的 /etc/config/wireless，
# 生成脚本不会重跑，这时把 2.4G 改成 HE40+noscan、国别改成 US。
# 全新安装时配置还没生成，这里直接退出，交给 mac80211.uc 的默认值。
uci -q get wireless.radio0 >/dev/null 2>&1 || exit 0

for s in $(uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.]*\)=wifi-device$/\1/p'); do
	band=$(uci -q get "wireless.$s.band")
	uci -q set "wireless.$s.country=US"
	case "$band" in
	2g)
		uci -q set "wireless.$s.htmode=HE40"
		uci -q set "wireless.$s.noscan=1"
		;;
	esac
done
uci -q commit wireless
exit 0
