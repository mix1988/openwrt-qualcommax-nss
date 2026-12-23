#!/bin/sh
# ============================================================================
# apply-luci.sh -- 状态->概览「系统」表里加两行 + argon 主题
# ============================================================================
# Assumes the payload has been unpacked at the tree root:
#   payload/10_system.js                 patched luci-mod-status view
#   payload/cr8808                       rpcd script object
#   payload/cr8808.json                  rpcd acl
#   payload/98-luci-theme-argon          uci-defaults selecting argon
#
# WHY NOT target/linux/*/base-files:
#   target base-files is folded INTO the base-files package, which installs
#   FIRST.  Putting 10_system.js there makes apk refuse luci-mod-status:
#       trying to overwrite .../include/10_system.js owned by base-files
#   so package/install aborts, root.orig-qualcommax is never created, and the
#   manifest step dies with "Unable to open root".  Hence the view is patched
#   in the luci feed instead: luci-mod-status keeps owning its own file.
#
# Idempotent: re-running converges, never duplicates.
#
# usage:  sh apply-luci.sh             # configure + verify
#         sh apply-luci.sh --build     # configure + verify + build
#         sh apply-luci.sh --check     # verify only, touch nothing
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

BF=target/linux/qualcommax/base-files
R=build_dir/target-aarch64_cortex-a53_musl/root-qualcommax
RO=build_dir/target-aarch64_cortex-a53_musl/root.orig-qualcommax
LUCIPKG=feeds/luci/modules/luci-mod-status
VIEW=$LUCIPKG/htdocs/luci-static/resources/view/status/include/10_system.js
VIEW_ORIG=$VIEW.orig

# ============================== A) drop the previous (conflicting) approach
if [ "$MODE" != check ]; then
	printf '===== A. cleanup =====\n'
	if [ -e "$BF/www/luci-static/resources/view/status/include/10_system.js" ]; then
		rm -rf "$BF/www"
		ok "removed the base-files copy of 10_system.js (it caused the apk clash)"
		make package/base-files/clean >/dev/null 2>&1 && ok "base-files cleaned"
	else
		ok "no base-files copy of 10_system.js"
	fi
fi

# ============================================ B) patch luci-mod-status's view
if [ "$MODE" != check ]; then
	printf '===== B. patch luci-mod-status =====\n'
	if [ ! -f payload/10_system.js ]; then
		bad "payload/10_system.js missing -- unpack the archive first"
	elif [ ! -d "$LUCIPKG" ]; then
		bad "$LUCIPKG not found"
	else
		if [ ! -f "$VIEW_ORIG" ]; then
			cp -a "$VIEW" "$VIEW_ORIG" && ok "backed up stock view -> $VIEW.orig"
		fi
		cp -f payload/10_system.js "$VIEW"
		ok "patched $VIEW"
		make package/luci-mod-status/clean >/dev/null 2>&1 && ok "luci-mod-status cleaned (forces rebuild)"
	fi
fi

# ============================================ C) base-files payload (rpcd only)
if [ "$MODE" != check ]; then
	printf '===== C. base-files payload =====\n'
	mkdir -p "$BF/usr/libexec/rpcd" "$BF/usr/share/rpcd/acl.d" "$BF/etc/uci-defaults"
	cp -f payload/cr8808 "$BF/usr/libexec/rpcd/cr8808"
	cp -f payload/cr8808.json "$BF/usr/share/rpcd/acl.d/cr8808.json"
	cp -f payload/98-luci-theme-argon "$BF/etc/uci-defaults/98-luci-theme-argon"
	chmod 0755 "$BF/usr/libexec/rpcd/cr8808" "$BF/etc/uci-defaults/98-luci-theme-argon"
	chmod 0644 "$BF/usr/share/rpcd/acl.d/cr8808.json"
	ok "installed cr8808 + acl + uci-defaults"
fi

# ================================================================= D) .config
if [ "$MODE" != check ]; then
	printf '===== D. .config =====\n'
	[ -f .config ] || { bad ".config not found in $TOP"; exit 1; }
	[ -f .config.bak-luci ] || cp -a .config .config.bak-luci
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
	unset_cfg() {
		if grep -q "^${1}=y" .config; then
			sed -i "s|^${1}=y|# ${1} is not set|" .config
		fi
	}
	set_cfg CONFIG_PACKAGE_luci-theme-argon y
	unset_cfg CONFIG_PACKAGE_luci-app-argon-config
	unset_cfg CONFIG_PACKAGE_luci-app-hwsensors
	ok ".config updated (.config backed up to .config.bak-luci)"

	printf '===== E. make defconfig =====\n'
	if make defconfig >/tmp/defconfig-luci.out 2>&1; then
		ok "make defconfig rc=0"
	else
		bad "make defconfig FAILED"
		tail -20 /tmp/defconfig-luci.out | sed 's/^/       /'
	fi
	grep -iE 'warning|error' /tmp/defconfig-luci.out 2>/dev/null | head -10 | sed 's/^/       /'

	# luci-i18n-argon-config-* depends on the package we refuse to install;
	# these symbols must go *after* defconfig or the image fails to assemble
	# with "luci-app-argon-config (no such package)".
	for k in $(grep -oE '^CONFIG_PACKAGE_luci-i18n-argon-config-[a-z-]+' .config); do
		sed -i "s|^${k}=y|# ${k} is not set|" .config
	done
fi

# ================================================================= F) verify
printf '===== F. verify =====\n'
if grep -q '^CONFIG_PACKAGE_luci-theme-argon=y' .config; then
	ok "CONFIG_PACKAGE_luci-theme-argon"
else
	bad "CONFIG_PACKAGE_luci-theme-argon NOT selected"
fi
for k in CONFIG_PACKAGE_luci-app-argon-config CONFIG_PACKAGE_luci-app-hwsensors; do
	if grep -q "^${k}=y" .config; then bad "$k must not be selected"; else ok "$k not selected"; fi
done
if [ ! -e "$BF/www/luci-static/resources/view/status/include/10_system.js" ]; then
	ok "no 10_system.js under target base-files (no apk ownership clash)"
else
	bad "10_system.js still under target base-files -- apk will clash again"
fi
if grep -q 'callCr8808Status' "$VIEW" 2>/dev/null; then
	ok "luci-mod-status view is patched"
else
	bad "luci-mod-status view is NOT patched"
fi
if [ -f "$VIEW_ORIG" ]; then ok "stock view backed up ($VIEW.orig)"; else warn "no .orig backup"; fi
for f in "$BF/usr/libexec/rpcd/cr8808" "$BF/usr/share/rpcd/acl.d/cr8808.json" \
         "$BF/etc/uci-defaults/98-luci-theme-argon"; do
	if [ -f "$f" ]; then ok "present: ${f#$BF/} [$(stat -c %a "$f")]"; else bad "missing: $f"; fi
done
if [ -x "$BF/usr/libexec/rpcd/cr8808" ]; then ok "rpcd script executable"; else bad "rpcd script NOT executable"; fi

# ================================================================== G) build
if [ "$MODE" = build ]; then
	printf '===== G. build =====\n'
	log="build-luci-$(date +%H%M).log"
	if make -j"$(nproc)" >"$log" 2>&1; then
		ok "make finished (log: $log)"
		tail -4 "$log" | sed 's/^/       /'
	else
		bad "make FAILED (log: $log), error lines:"
		grep -iE 'error|conflict|clash|overwrit|Collected|No such file|unable to select|unable to open' "$log" |
			tail -25 | sed 's/^/       /'
	fi
fi

# =============================================== H) proof it all landed right
if [ -d "$R" ]; then
	printf '===== H. image contents (proof) =====\n'
	INST=$R/www/luci-static/resources/view/status/include/10_system.js
	if [ -f "$INST" ]; then
		# luci.mk MINIFIES .js at build time, so the installed file is never
		# byte-identical to the source (3359 B source -> 2328 B in the image).
		# Compare semantics, never hashes.
		if grep -q 'callCr8808Status' "$INST" 2>/dev/null &&
		   grep -q "object:'cr8808'" "$INST" 2>/dev/null; then
			ok "10_system.js in image is the patched view ($(wc -c < "$INST") B, minified from $(wc -c < "$VIEW") B)"
		else
			bad "10_system.js in image lacks the cr8808 hook (stock view?)"
		fi
	else
		warn "10_system.js not in image yet (normal before a build)"
	fi
	if [ -d "$RO" ]; then
		ok "root.orig-qualcommax exists (package/install completed, no apk clash)"
	elif [ "$MODE" = build ]; then
		bad "root.orig-qualcommax missing -- package/install still aborts"
	else
		warn "root.orig-qualcommax missing (fine before a build)"
	fi
	for f in usr/libexec/rpcd/cr8808 usr/share/rpcd/acl.d/cr8808.json etc/uci-defaults/98-luci-theme-argon; do
		if [ -f "$R/$f" ]; then ok "$f [mode $(stat -c %a "$R/$f")]"; else warn "$f not in image yet"; fi
	done
	if [ -d "$R/www/luci-static/argon" ]; then
		ok "argon assets present ($(ls "$R/www/luci-static/argon" | wc -l) entries)"
	else
		warn "argon assets not in image yet"
	fi
	M=$(ls -t bin/targets/qualcommax/ipq50xx/*.manifest 2>/dev/null | head -1)
	if [ -n "$M" ]; then
		n=$(wc -l < "$M")
		if [ "$n" -gt 50 ]; then ok "manifest has $n packages"; else bad "manifest has only $n lines (truncated)"; fi
		if grep -q '^luci-theme-argon ' "$M"; then ok "manifest: luci-theme-argon"; else warn "manifest: luci-theme-argon missing"; fi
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
