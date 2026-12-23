#!/bin/sh
# ============================================================================
# apply-fullcone-a.sh -- 方案 A：SONiC 风格 fullcone（mufeng05/sonic-fullcone）
# ============================================================================
# 与 B 方案的根本差别（这就是你选 A 的原因）：
#   映射活在 conntrack 里（第二张 3-tuple 表挂在 nf_nat 上），不是 nft 旁路表
#   ⇒ 不需要新内核模块、全 L4 协议、随 conntrack 生命周期回收、读路径 RCU
#   ⇒ NSS/ECM 加速的快慢路径共用同一个 conntrack 对象
#
# 落点（与上游 add_sonic_fullcone.sh 一致）：
#   kernel/984,985,986            -> target/linux/generic/hack-<ver>/
#   patches/libnftnl/001-*        -> package/libs/libnftnl/patches/ (+PKG_FIXUP)
#   patches/nftables/002-*        -> package/network/utils/nftables/patches/
#   firewall/firewall4/001-*      -> package/network/config/firewall4/patches/
#   patches/luci-app-firewall/001 -> 直接就地打 feeds/luci/.../luci-app-firewall
#   translations/zh_Hans.po       -> 追加到 firewall.po
#
# usage: sh apply-fullcone-a.sh [--check|--fetch|--build]
# ============================================================================
set -u

MODE=apply
case "${1:-}" in
	--build) MODE=build ;;
	--check) MODE=check ;;
	--fetch) MODE=fetch ;;
	"") ;;
	*) echo "unknown arg: $1"; exit 2 ;;
esac

TOP="${TOP:-$HOME/openwrt-qosmio/openwrt-ipq}"
cd "$TOP" 2>/dev/null || { echo "!! cannot cd $TOP"; exit 1; }

n_ok=0; n_bad=0; n_warn=0
ok()   { n_ok=$((n_ok+1));   printf '[OK]   %s\n' "$*"; }
bad()  { n_bad=$((n_bad+1));  printf '[FAIL] %s\n' "$*"; }
warn() { n_warn=$((n_warn+1)); printf '[WARN] %s\n' "$*"; }

SRC=fullcone-a-upstream

# path -> sha256（与仓库 master 一致，2026-10-13 调研时的版本）
F_K984="kernel/984-add-sonic-fullcone-support.patch"
F_K985="kernel/985-add-sonic-fullcone-to-ipt.patch"
F_K986="kernel/986-add-sonic-fullcone-to-nft.patch"
F_NFTNL="patches/libnftnl/001-libnftnl-add-fullcone-expression-support.patch"
F_NFT="patches/nftables/002-nftables-add-fullcone-expression-support.patch"
F_FW4="firewall/firewall4/001-sonic-fullcone.patch"
F_LUCI="patches/luci-app-firewall/001-add-fullcone-options.patch"
F_PO="translations/zh_Hans.po"

have() { [ -f "$SRC/$1" ]; }

printf '===== A. 检查本地上游副本 =====\n'
miss=0
for f in "$F_K984" "$F_K985" "$F_K986" "$F_NFTNL" "$F_NFT" "$F_FW4" "$F_LUCI" "$F_PO"; do
	if have "$f"; then ok "present: $f"; else bad "missing: $SRC/$f"; miss=1; fi
done
[ "$miss" = 1 ] && { printf '  == 缺少上游文件，停止 ==\n'; exit 1; }

kd() { for d in target/linux/generic/hack-[0-9]*; do [ -d "$d" ] && echo "$d"; done | head -1; }
K=$(kd)
printf '===== A2. 内核 hack 目录 =====\n'
[ -n "$K" ] && ok "检测到 $K" || bad "找不到 target/linux/generic/hack-<ver>/"

if [ "$MODE" = check ]; then
	printf '  (--check: 不落盘)\n'; exit 0
fi

printf '===== B. 落盘 =====\n'
if [ -n "$K" ]; then
	for f in "$F_K984" "$F_K985" "$F_K986"; do
		cp -f "$SRC/$f" "$K/$(basename "$f")" && ok "kernel -> $K/$(basename "$f")"
	done
fi
mkdir -p package/libs/libnftnl/patches package/network/utils/nftables/patches \
         package/network/config/firewall4/patches
cp -f "$SRC/$F_NFTNL" package/libs/libnftnl/patches/ && ok "libnftnl patch"
cp -f "$SRC/$F_NFT"   package/network/utils/nftables/patches/ && ok "nftables patch"
cp -f "$SRC/$F_FW4"   package/network/config/firewall4/patches/ && ok "firewall4 patch"

printf '===== B2. libnftnl: PKG_FIXUP:=autoreconf =====\n'
M=package/libs/libnftnl/Makefile
if grep -q '^PKG_FIXUP:=.*autoreconf' "$M"; then
	ok "已存在"
else
	awk '!ins && /^include \$\(INCLUDE_DIR\)\/package\.mk/ { print "PKG_FIXUP:=autoreconf"; print ""; ins=1 } { print }' \
		"$M" > "$M.tmp" && mv "$M.tmp" "$M"
	grep -q '^PKG_FIXUP:=.*autoreconf' "$M" && ok "已插入 PKG_FIXUP:=autoreconf" || bad "插入失败"
fi

printf '===== C. LuCI 界面（就地打补丁）=====\n'
LF=feeds/luci/applications/luci-app-firewall
Z=$LF/htdocs/luci-static/resources/view/firewall/zones.js
if [ ! -f "$Z" ]; then
	bad "找不到 $Z"
else
	if grep -q "fullcone" "$Z"; then
		ok "zones.js 已含 fullcone（幂等跳过）"
	else
		if patch -p1 -d "$LF" --no-backup-if-mismatch -i "$TOP/$SRC/$F_LUCI" >/tmp/fa-luci.log 2>&1; then
			ok "zones.js 打补丁成功"
		else
			bad "zones.js 打补丁失败"; tail -8 /tmp/fa-luci.log | sed 's/^/       /'
		fi
	fi
	PO=$LF/po/zh_Hans/firewall.po
	if [ -f "$PO" ]; then
		if grep -q "Fullcone NAT" "$PO"; then ok "zh_Hans 已有翻译"
		else cat "$SRC/$F_PO" >> "$PO" && ok "zh_Hans 翻译已追加"; fi
	else
		warn "没有 $PO，跳过中文翻译"
	fi
fi

printf '===== D. clean + prepare =====\n'
prep() {
	_log=/tmp/fa-prep-$(echo "$1" | tr '/' '_').log
	if make "package/$1/clean" >"$_log" 2>&1 && make "package/$1/prepare" V=s >>"$_log" 2>&1; then
		ok "prepare OK: $1"
	else
		bad "prepare FAILED: $1"
		grep -iE 'error|fuzz|hunk|does not apply|FAILED|rej' "$_log" | tail -10 | sed 's/^/       /'
	fi
}
prep libs/libnftnl
prep network/utils/nftables
prep network/config/firewall4

printf '===== D2. 内核补丁 prepare =====\n'
if make target/linux/prepare V=s >/tmp/fa-kernel.log 2>&1; then
	ok "target/linux/prepare 完成"
else
	bad "target/linux/prepare 失败"; grep -iE 'error|hunk|does not apply|FAILED' /tmp/fa-kernel.log | tail -10 | sed 's/^/       /'
fi
KP=$(ls -d build_dir/target-*/linux-*/linux-[0-9]* 2>/dev/null | head -1)
if [ -n "$KP" ]; then
	if grep -rqs 'nat_by_manip_src' "$KP/net/netfilter/nf_nat_core.c"; then
		ok "内核已含 sonic fullcone（nf_nat_core.c: nat_by_manip_src）"
	else
		bad "内核里没找到 nat_by_manip_src —— 984 可能没打上"
	fi
	if grep -rqs 'sonic' "$KP/net/netfilter/nft_masq.c" || grep -rqs 'fullcone' "$KP/net/netfilter/nft_masq.c"; then
		ok "nft_masq 已含 fullcone 表达式"
	else
		warn "nft_masq.c 里没看到 fullcone（986 可能没打上）"
	fi
fi

printf '===== E. .config =====\n'
if grep -q '^CONFIG_PACKAGE_kmod-nft-fullcone=y' .config 2>/dev/null; then
	bad "B 方案的 kmod-nft-fullcone 还在，先跑 revert-fullcone-b.sh"
else
	ok "无遗留 kmod-nft-fullcone（A 不需要任何新模块/kmod 包）"
fi

printf '===== F. build =====\n'
if [ "$MODE" = build ]; then
	log="build-fullcone-a-$(date +%H%M).log"
	if make -j"$(nproc)" >"$log" 2>&1; then
		ok "make finished (log: $log)"; tail -4 "$log" | sed 's/^/       /'
	else
		bad "make FAILED (log: $log)"
		grep -iE 'error|does not apply|fuzz|conflict|FAILED' "$log" | tail -20 | sed 's/^/       /'
	fi
	R=build_dir/target-aarch64_cortex-a53_musl/root-qualcommax
	if [ -d "$R" ]; then
		printf '===== G. 镜像内证明 =====\n'
		grep -qs 'fullcone' "$R/www/luci-static/resources/view/firewall/zones.js" &&
			ok "镜像内 zones.js 含 fullcone" || warn "镜像内 zones.js 未见 fullcone"
		[ -f "$R/usr/share/firewall4/templates/zone-fullcone.uc" ] &&
			ok "zone-fullcone.uc 在镜像内" || warn "zone-fullcone.uc 不在镜像内"
		if [ -n "$(find "$R/lib/modules" -name 'nft_fullcone.ko*' 2>/dev/null | head -1)" ]; then
			warn "发现 nft_fullcone.ko —— B 方案残留，请重新 revert"
		else
			ok "无 nft_fullcone.ko（符合 A 方案）"
		fi
	fi
else
	printf '  (未加 --build，跳过编译)\n'
fi

printf '==================================================\n'
printf '  SUMMARY:  OK=%d  WARN=%d  FAIL=%d\n' "$n_ok" "$n_warn" "$n_bad"
if [ "$n_bad" -eq 0 ]; then
	[ "$MODE" = build ] && printf '  == BUILD OK ==   可以刷机\n' || printf '  == CONFIG OK ==  下一步: sh %s --build\n' "$0"
else
	printf '  == FAILED ==   有 %d 项失败\n' "$n_bad"
fi
printf '==================================================\n'
[ "$n_bad" -eq 0 ]
