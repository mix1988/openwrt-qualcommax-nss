#!/bin/sh
# ============================================================================
# apply-upnp-zerotier.sh -- add UPnP (miniupnpd + LuCI) and a ZeroTier LuCI app
# ============================================================================
# Assumes the payload was unpacked at the tree root, i.e. these exist:
#   package/luci-app-zerotier/{Makefile,htdocs,root,po}
#
#   A) sanity-check the vendored ZeroTier app
#   B) .config: miniupnpd + luci-app-upnp + luci-app-zerotier (+ zh-cn i18n)
#   C) make defconfig
#   D) verify
#   E) --build
#   F) proof from the image
#
# Idempotent: re-running converges.
#
# usage:  sh apply-upnp-zerotier.sh
#         sh apply-upnp-zerotier.sh --build
#         sh apply-upnp-zerotier.sh --check
# ============================================================================
set -u

MODE=apply
case "${1:-}" in
	--build) MODE=build ;;
	--check) MODE=check ;;
	"") ;;
	*) echo "unknown arg: $1"; exit 2 ;;
esac

TOP="${TOP:-$HOME/openwrt-qosmio/openwrt-ipq}"
cd "$TOP" 2>/dev/null || { echo "!! cannot cd $TOP"; exit 1; }

n_ok=0; n_bad=0; n_warn=0
ok()   { n_ok=$((n_ok+1));   printf '[OK]   %s\n' "$*"; }
bad()  { n_bad=$((n_bad+1));  printf '[FAIL] %s\n' "$*"; }
warn() { n_warn=$((n_warn+1)); printf '[WARN] %s\n' "$*"; }

PKG=package/luci-app-zerotier
R=build_dir/target-aarch64_cortex-a53_musl/root-qualcommax

# ============================================================== A) sanity check
printf '===== A. vendored ZeroTier app =====\n'
for f in "$PKG/Makefile" \
         "$PKG/htdocs/luci-static/resources/view/zerotier/config.js" \
         "$PKG/htdocs/luci-static/resources/view/zerotier/interface.js" \
         "$PKG/root/usr/share/luci/menu.d/luci-app-zerotier.json" \
         "$PKG/root/usr/share/rpcd/acl.d/luci-app-zerotier.json" \
         "$PKG/root/etc/uci-defaults/40_luci-zerotier"; do
	if [ -f "$f" ]; then ok "present: ${f#$PKG/}"; else bad "missing: $f"; fi
done
if grep -q 'feeds/luci/luci.mk' "$PKG/Makefile" 2>/dev/null; then
	ok "Makefile includes \$(TOPDIR)/feeds/luci/luci.mk"
else
	bad "Makefile does not include the luci.mk by absolute path"
fi
if [ -x "$PKG/root/etc/uci-defaults/40_luci-zerotier" ]; then
	ok "uci-defaults is executable"
else
	bad "uci-defaults is NOT executable"
fi

# ==================================================================== B) .config
if [ "$MODE" != check ]; then
	printf '===== B. .config =====\n'
	[ -f .config ] || { bad ".config not found in $TOP"; exit 1; }
	[ -f .config.bak-upnp ] || cp -a .config .config.bak-upnp
	set_cfg() {
		k=$1; v=$2
		if grep -q "^${k}=" .config; then
			sed -i "s|^${k}=.*|${k}=${v}|" .config
		elif grep -q "^# ${k} is not set" .config; then
			sed -i "s|^# ${k} is not set|${k}=${v}|" .config
		else
			printf '%s=%s\n' "$k" "$v" >> .config
		fi
	}
	set_cfg CONFIG_PACKAGE_miniupnpd y
	set_cfg CONFIG_PACKAGE_luci-app-upnp y
	set_cfg CONFIG_PACKAGE_luci-app-zerotier y
	set_cfg CONFIG_PACKAGE_luci-i18n-upnp-zh-cn y
	set_cfg CONFIG_PACKAGE_luci-i18n-zerotier-zh-cn y
	ok ".config updated (.config backed up to .config.bak-upnp)"

	printf '===== C. make defconfig =====\n'
	if make defconfig >/tmp/defconfig-upnp.out 2>&1; then
		ok "make defconfig rc=0"
	else
		bad "make defconfig FAILED"
		tail -20 /tmp/defconfig-upnp.out | sed 's/^/       /'
	fi
	grep -iE 'warning|error' /tmp/defconfig-upnp.out 2>/dev/null | head -10 | sed 's/^/       /'
fi

# ==================================================================== D) verify
printf '===== D. verify =====\n'
for k in CONFIG_PACKAGE_miniupnpd-nftables CONFIG_PACKAGE_luci-app-upnp CONFIG_PACKAGE_luci-app-zerotier; do
	if grep -q "^${k}=y" .config; then ok "$k"; else bad "$k NOT selected"; fi
done
for k in CONFIG_PACKAGE_luci-i18n-upnp-zh-cn CONFIG_PACKAGE_luci-i18n-zerotier-zh-cn; do
	if grep -q "^${k}=y" .config; then ok "$k"; else warn "$k not selected (translation only)"; fi
done
if [ -d feeds/luci/applications/luci-app-upnp ]; then
	ok "feeds/luci/applications/luci-app-upnp present"
else
	bad "luci-app-upnp missing from the luci feed"
fi
if [ -d feeds/packages/net/miniupnpd ]; then
	ok "feeds/packages/net/miniupnpd present"
else
	bad "miniupnpd missing from the packages feed"
fi

# ===================================================================== E) build
if [ "$MODE" = build ]; then
	printf '===== E. build =====\n'
	log="build-upnp-$(date +%H%M).log"
	if make -j"$(nproc)" >"$log" 2>&1; then
		ok "make finished (log: $log)"
		tail -4 "$log" | sed 's/^/       /'
	else
		bad "make FAILED (log: $log), error lines:"
		grep -iE 'error|conflict|clash|overwrit|Collected|No such file|unable to select|unable to open' "$log" |
			tail -25 | sed 's/^/       /'
	fi
fi

# ============================================================ F) proof, image
if [ -d "$R" ]; then
	printf '===== F. image contents (proof) =====\n'
	for f in www/luci-static/resources/view/zerotier/config.js \
	         www/luci-static/resources/view/zerotier/interface.js \
	         usr/share/luci/menu.d/luci-app-zerotier.json \
	         usr/share/rpcd/acl.d/luci-app-zerotier.json \
	         usr/share/luci/menu.d/luci-app-upnp.json; do
		if [ -f "$R/$f" ]; then
			ok "$f"
		else
			warn "$f not in image yet"
		fi
	done
	[ -d "$R/usr/share/luci/menu.d" ] && ls "$R/usr/share/luci/menu.d" | grep -q upnp &&
		ok "luci-app-upnp menu installed" || warn "luci-app-upnp menu not found yet"
	M=$(ls -t bin/targets/qualcommax/ipq50xx/*.manifest 2>/dev/null | head -1)
	if [ -n "$M" ]; then
		for p in miniupnpd-nftables luci-app-upnp luci-app-zerotier zerotier; do
			if grep -q "^$p " "$M"; then ok "manifest: $p"; else warn "manifest: $p not listed yet"; fi
		done
	fi
fi

printf '==================================================\n'
printf '  SUMMARY:  OK=%d  WARN=%d  FAIL=%d\n' "$n_ok" "$n_warn" "$n_bad"
if [ "$n_bad" -eq 0 ]; then
	if [ "$MODE" = build ]; then
		printf '  == BUILD OK ==   可以刷机\n'
		printf '  bin/targets/qualcommax/ipq50xx/openwrt-qualcommax-ipq50xx-xiaomi_cr8808-m79-squashfs-sysupgrade.bin\n'
	elif [ "$MODE" = check ]; then
		printf '  == CHECK OK ==   校验通过（本次未编译）\n'
	else
		printf '  == CONFIG OK ==  下一步:  sh %s --build\n' "$0"
	fi
else
	printf '  == BUILD FAILED ==   有 %d 项失败，不要刷机\n' "$n_bad"
	printf '  把上面所有 [FAIL] 行连同这个摘要贴回来\n'
fi
printf '==================================================\n'
[ "$n_bad" -eq 0 ]
