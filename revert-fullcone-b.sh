#!/bin/sh
# ============================================================================
# revert-fullcone-b.sh -- 撤销 B 方案（fullcone-nat-nftables / nft-fullcone）
# ============================================================================
# B 方案一共动过 5 处，全部清掉：
#   1) package/libs/libnftnl/patches/001-libnftnl-add-fullcone-expression-support.patch
#   2) package/network/utils/nftables/patches/002-nftables-add-fullcone-expression-support.patch
#   3) package/network/config/firewall4/patches/001-firewall4-add-support-for-fullcone-nat.patch
#   4) package/network/utils/fullconenat-nft/            （整个包）
#   5) feeds/luci/.../firewall/zones.js 里我手工插的两行 Flag
#   6) target/.../uci-defaults/97-fullcone.sh
#
# 撤销后会把 4 个包 clean，并从 .config 去掉 kmod-nft-fullcone。
# usage: sh revert-fullcone-b.sh [--check]
# ============================================================================
set -u

MODE=apply
case "${1:-}" in
	--check) MODE=check ;;
	"") ;;
	*) echo "unknown arg: $1"; exit 2 ;;
esac

TOP="${TOP:-$HOME/openwrt-qosmio/openwrt-ipq}"
cd "$TOP" 2>/dev/null || { echo "!! cannot cd $TOP"; exit 1; }

n_ok=0; n_bad=0
ok()  { n_ok=$((n_ok+1));  printf '[OK]   %s\n' "$*"; }
bad() { n_bad=$((n_bad+1)); printf '[FAIL] %s\n' "$*"; }
gone(){ if [ -e "$1" ]; then printf '[--]   still there: %s\n' "$1"; else ok "removed: $1"; fi; }

P1=package/libs/libnftnl/patches/001-libnftnl-add-fullcone-expression-support.patch
P2=package/network/utils/nftables/patches/002-nftables-add-fullcone-expression-support.patch
P3=package/network/config/firewall4/patches/001-firewall4-add-support-for-fullcone-nat.patch
PKG=package/network/utils/fullconenat-nft
Z=feeds/luci/applications/luci-app-firewall/htdocs/luci-static/resources/view/firewall/zones.js
U=target/linux/qualcommax/base-files/etc/uci-defaults/97-fullcone.sh

printf '===== A. 现状 =====\n'
for f in "$P1" "$P2" "$P3" "$PKG" "$U"; do
	[ -e "$f" ] && printf '[..]   exists: %s\n' "$f" || printf '[..]   absent: %s\n' "$f"
done
[ -f "$Z" ] && printf '[..]   zones.js fullcone 行数: %s\n' "$(grep -c fullcone "$Z")" || bad "zones.js 不存在: $Z"

if [ "$MODE" = check ]; then
	printf '  (--check: 不删除任何东西)\n'
	exit 0
fi

printf '===== B. 删除文件 =====\n'
rm -f "$P1" "$P2" "$P3" "$U"
rm -rf "$PKG"
gone "$P1"; gone "$P2"; gone "$P3"; gone "$PKG"; gone "$U"

printf '===== C. 还原 zones.js =====\n'
if [ -f "$Z" ]; then
	python3 - "$Z" <<'PY'
import io, sys
p = sys.argv[1]
lines = io.open(p).read().splitlines(True)
out, i, removed = [], 0, 0
while i < len(lines):
    l = lines[i]
    if "form.Flag, 'fullcone'" in l or "form.Flag, 'fullcone6'" in l:
        # 跳过这一行 + 紧随的 o.default / 空行
        i += 1
        if i < len(lines) and "o.default = o.enabled;" in lines[i]:
            i += 1
        if i < len(lines) and lines[i].strip() == "":
            i += 1
        removed += 1
        continue
    out.append(l); i += 1
io.open(p, "w").write("".join(out))
print("REMOVED", removed)
PY
	if grep -q fullcone "$Z"; then
		bad "zones.js 仍含 fullcone，需手工检查"
	else
		ok "zones.js 已还原（不再含 fullcone）"
	fi
fi

printf '===== D. clean 四个包 =====\n'
for p in libs/libnftnl network/utils/nftables network/config/firewall4; do
	if make "package/$p/clean" >/tmp/rb-clean.log 2>&1; then ok "clean: $p"; else bad "clean 失败: $p"; fi
done
# fullconenat-nft 目录已删，clean 会报 "No rule"，直接跳过
if [ -d package/network/utils/fullconenat-nft ]; then
	make package/network/utils/fullconenat-nft/clean >/dev/null 2>&1 && ok "clean: fullconenat-nft"
else
	ok "clean: fullconenat-nft（目录已删，跳过）"
fi

printf '===== E. 去掉 .config 里的 kmod-nft-fullcone =====\n'
if [ -f .config ]; then
	sed -i 's|^CONFIG_PACKAGE_kmod-nft-fullcone=y|# CONFIG_PACKAGE_kmod-nft-fullcone is not set|' .config
	if grep -q '^CONFIG_PACKAGE_kmod-nft-fullcone=y' .config; then
		bad "未能取消 CONFIG_PACKAGE_kmod-nft-fullcone"
	else
		ok "CONFIG_PACKAGE_kmod-nft-fullcone 已取消"
	fi
	if make defconfig >/tmp/rb-defconfig.log 2>&1; then ok "make defconfig rc=0"; else bad "defconfig 失败"; fi
fi

printf '===== F. 最终核对 =====\n'
n=$(ls package/libs/libnftnl/patches/ 2>/dev/null | grep -c fullcone || true)
[ "$n" = 0 ] && ok "libnftnl 无 fullcone 补丁" || bad "libnftnl 仍有 $n 个 fullcone 补丁"
n=$(ls package/network/utils/nftables/patches/ 2>/dev/null | grep -c fullcone || true)
[ "$n" = 0 ] && ok "nftables 无 fullcone 补丁" || bad "nftables 仍有 $n 个"
n=$(ls package/network/config/firewall4/patches/ 2>/dev/null | grep -c fullcone || true)
[ "$n" = 0 ] && ok "firewall4 无 fullcone 补丁" || bad "firewall4 仍有 $n 个"
[ -d package/network/utils/fullconenat-nft ] && bad "fullconenat-nft 目录仍在" || ok "fullconenat-nft 已删除"
[ -f "$Z" ] && { [ "$(grep -c fullcone "$Z")" = 0 ] && ok "zones.js 干净" || bad "zones.js 仍含 fullcone"; }

printf '==================================================\n'
printf '  SUMMARY:  OK=%d  FAIL=%d\n' "$n_ok" "$n_bad"
[ "$n_bad" -eq 0 ] && printf '  == REVERT OK ==  B 方案已完全撤销，可开始 A 方案\n' \
                   || printf '  == REVERT FAILED ==  上面有 FAIL，先别继续\n'
printf '==================================================\n'
[ "$n_bad" -eq 0 ]
