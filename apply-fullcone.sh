#!/bin/sh
# ============================================================================
# apply-fullcone.sh -- add FullCone NAT (4 layers) to the CR8808 build tree
# ============================================================================
#   A) fetch the upstream pieces from ImmortalWrt (pinned commit + sha256)
#   B) pre-validate: clean + prepare each package so a bad patch fails loudly
#   C) LuCI: insert the two checkboxes into the firewall General Settings page
#   D) .config: kmod-nft-fullcone
#   E) --build
#   F) proof from the image
#
# usage:  sh apply-fullcone.sh            # fetch + validate + configure
#         sh apply-fullcone.sh --build    # ... and compile
#         sh apply-fullcone.sh --check    # verify only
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
ok()   { n_ok=$((n_ok+1));    printf '[OK]   %s\n' "$*"; }
bad()  { n_bad=$((n_bad+1));   printf '[FAIL] %s\n' "$*"; }
warn() { n_warn=$((n_warn+1)); printf '[WARN] %s\n' "$*"; }

# --- pinned upstream source -------------------------------------------------
COMMIT=e695009c15c623f4f6a83376b505faaf7a4ae5b5
RAW="https://raw.githubusercontent.com/immortalwrt/immortalwrt/$COMMIT"

# path, sha256
P_LIBNFTNL="package/libs/libnftnl/patches/001-libnftnl-add-fullcone-expression-support.patch 4c89a70d8cc1680cdc3b27a6468fc4cedf55f3cb399f29aade8f678d259e65ee"
P_NFTABLES="package/network/utils/nftables/patches/002-nftables-add-fullcone-expression-support.patch 8db07ef868785ae8ac228bb74654d4bab7fd7a84aa18a1bc7dc6f71a0f396708"
P_FW4="package/network/config/firewall4/patches/001-firewall4-add-support-for-fullcone-nat.patch e043a5f7d07d7569f32df8af4b70f11b809611dfa5bc8cf8c33f6ee4478fefd9"
P_KMOD_MK="package/network/utils/fullconenat-nft/Makefile a6a53ab39130be53b3492e85d87c6519dbe1467c4ce982d4abe893728ae13b37"
P_KMOD_PT="package/network/utils/fullconenat-nft/patches/010-fix-build-with-kernel-6.12.patch 6c9cf1a7dd95bae562e606263e9f45ca6a1177a41141e42d2844794ca20b7a85"

fetch() {
	_path=$1; _want=$2
	if [ -f "$_path" ] && [ "$(sha256sum "$_path" | cut -d' ' -f1)" = "$_want" ]; then
		ok "present: $_path"; return 0
	fi
	mkdir -p "$(dirname "$_path")"
	# 1) local copy from the payload, if present
	if [ -f "fullcone-upstream/$_path" ]; then
		cp -a "fullcone-upstream/$_path" "$_path.tmp"
	else
		# 2) otherwise try upstream (may be blocked in CN)
		if ! curl -fsSL --retry 2 --connect-timeout 15 -o "$_path.tmp" "$RAW/$_path"; then
			bad "no local copy and download failed: $_path"; rm -f "$_path.tmp"; return 1
		fi
	fi
	_got=$(sha256sum "$_path.tmp" | cut -d' ' -f1)
	if [ "$_got" != "$_want" ]; then
		bad "sha256 mismatch: $_path (got $_got)"; rm -f "$_path.tmp"; return 1
	fi
	mv "$_path.tmp" "$_path"; ok "installed: $_path"
}

if [ "$MODE" != check ]; then
	printf '===== A. fetch upstream pieces =====\n'
	fetch $P_LIBNFTNL
	fetch $P_NFTABLES
	fetch $P_FW4
	fetch $P_KMOD_MK
	fetch $P_KMOD_PT
fi

if [ "$MODE" = fetch ]; then
	printf '==================================================\n'
	printf '  SUMMARY:  OK=%d  WARN=%d  FAIL=%d\n' "$n_ok" "$n_warn" "$n_bad"
	[ "$n_bad" -eq 0 ] && printf '  == FETCH OK ==  5 个上游文件已就位\n'
	exit $([ "$n_bad" -eq 0 ] && echo 0 || echo 1)
fi

# ---------------------------------------------------------------- B) prepare
printf '===== B. pre-validate: clean + prepare =====\n'
prepare_one() {
	_pkg=$1; _log="/tmp/fc-prepare-$(basename "$_pkg").log"
	if make "package/$_pkg/clean" >"$_log" 2>&1 &&
	   make "package/$_pkg/prepare" V=s >>"$_log" 2>&1; then
		ok "prepare OK: $_pkg"
	else
		bad "prepare FAILED: $_pkg"
		grep -iE 'error|fuzz|hunk|fail|can.t find|does not apply|rej' "$_log" |
			tail -12 | sed 's/^/       /'
	fi
}
if [ "$MODE" != check ]; then
	prepare_one libs/libnftnl
	prepare_one network/utils/nftables
	prepare_one network/config/firewall4
	prepare_one network/utils/fullconenat-nft
fi

# ------------------------------------------------------------------- C) LuCI
printf '===== C. LuCI checkboxes =====\n'
Z=feeds/luci/applications/luci-app-firewall/htdocs/luci-static/resources/view/firewall/zones.js
if [ ! -f "$Z" ]; then
	bad "zones.js not found: $Z"
elif grep -q "fullcone" "$Z"; then
	ok "zones.js already has fullcone"
else
	python3 - "$Z" <<'PY'
import io, re, sys
p = sys.argv[1]
s = io.open(p).read()
m = re.search(r"^([ \t]*)o = s\.option\(form\.Flag, 'drop_invalid'[^\n]*\n", s, re.M)
if not m:
    print("NOANCHOR"); sys.exit(1)
ind = m.group(1)
ins = (ind + "o = s.option(form.Flag, 'fullcone', _('启用 FullCone NAT'));\n"
     + ind + "o.default = o.enabled;\n\n"
     + ind + "o = s.option(form.Flag, 'fullcone6', _('启用 FullCone NAT6'));\n\n")
s = s[:m.end()] + ins + s[m.end():]
io.open(p, "w").write(s)
print("PATCHED")
PY
	if grep -q "fullcone" "$Z"; then ok "zones.js patched"; else bad "zones.js NOT patched (anchor missing)"; fi
fi

# ------------------------------------------------- C2) firewall defaults
printf '===== C2. firewall 默认值（压掉补丁自带的 flow_offloading）=====\n'
D=target/linux/qualcommax/base-files/etc/uci-defaults
mkdir -p "$D"
cat > "$D/97-fullcone.sh" <<'ZEOF'
#!/bin/sh
# FullCone on, flow offloading off.
# The upstream firewall4 patch ships "flow_offloading 1 / flow_offloading_hw 1"
# in its default config; this board offloads through NSS/ECM instead, and
# fullcone replaces masq in the ruleset, so the nft flowtable must stay off.
uci -q batch <<'EOF'
set firewall.@defaults[0].fullcone='1'
set firewall.@defaults[0].fullcone6='0'
set firewall.@defaults[0].flow_offloading='0'
set firewall.@defaults[0].flow_offloading_hw='0'
commit firewall
EOF
exit 0
ZEOF
chmod 0755 "$D/97-fullcone.sh"
sh -n "$D/97-fullcone.sh" && ok "uci-defaults 语法 OK: $D/97-fullcone.sh"

# ------------------------------------------------------------------ D) config
if [ "$MODE" != check ]; then
	printf '===== D. .config =====\n'
	[ -f .config ] || { bad ".config missing"; exit 1; }
	[ -f .config.bak-fullcone ] || cp -a .config .config.bak-fullcone
	for k in CONFIG_PACKAGE_kmod-nft-fullcone; do
		if grep -q "^${k}=" .config; then
			sed -i "s|^${k}=.*|${k}=y|" .config
		elif grep -q "^# ${k} is not set" .config; then
			sed -i "s|^# ${k} is not set|${k}=y|" .config
		else
			printf '%s=y\n' "$k" >> .config
		fi
	done
	if make defconfig >/tmp/fc-defconfig.log 2>&1; then
		ok "make defconfig rc=0"
	else
		bad "make defconfig FAILED"; tail -10 /tmp/fc-defconfig.log | sed 's/^/       /'
	fi
	# flow offloading must stay off: fullcone and flowtable are mutually exclusive
	for k in CONFIG_PACKAGE_kmod-nf-flow; do
		grep -q "^${k}=y" .config && warn "$k is enabled - flowtable and fullcone should not both be on"
	done
fi

printf '===== D2. verify =====\n'
if grep -q '^CONFIG_PACKAGE_kmod-nft-fullcone=y' .config; then
	ok "CONFIG_PACKAGE_kmod-nft-fullcone"
else
	bad "CONFIG_PACKAGE_kmod-nft-fullcone NOT selected"
fi

# -------------------------------------------------------------------- E) build
if [ "$MODE" = build ]; then
	printf '===== E. build =====\n'
	log="build-fullcone-$(date +%H%M).log"
	if make -j"$(nproc)" >"$log" 2>&1; then
		ok "make finished (log: $log)"
		tail -4 "$log" | sed 's/^/       /'
	else
		bad "make FAILED (log: $log)"
		grep -iE 'error|does not apply|fuzz|conflict|unable|failed' "$log" | tail -20 | sed 's/^/       /'
	fi
fi

# -------------------------------------------------------------------- F) proof
R=build_dir/target-aarch64_cortex-a53_musl/root-qualcommax
if [ -d "$R" ]; then
	printf '===== F. image contents (proof) =====\n'
	[ -f "$R/usr/share/firewall4/templates/zone-fullcone.uc" ] &&
		ok "zone-fullcone.uc in image" || warn "zone-fullcone.uc not in image yet"
	[ -n "$(find "$R/lib/modules" -name 'nft_fullcone.ko*' 2>/dev/null | head -1)" ] &&
		ok "nft_fullcone.ko in image" || warn "nft_fullcone.ko not in image yet"
	grep -q fullcone "$R/www/luci-static/resources/view/network/firewall/zones.js" 2>/dev/null &&
		ok "zones.js (in image) mentions fullcone" || warn "zones.js in image not patched yet"
	M=$(ls -t bin/targets/qualcommax/ipq50xx/*.manifest 2>/dev/null | head -1)
	[ -n "$M" ] && { grep -q '^kmod-nft-fullcone ' "$M" && ok "manifest: kmod-nft-fullcone" || warn "manifest: kmod-nft-fullcone missing"; }
fi

printf '==================================================\n'
printf '  SUMMARY:  OK=%d  WARN=%d  FAIL=%d\n' "$n_ok" "$n_warn" "$n_bad"
if [ "$n_bad" -eq 0 ]; then
	[ "$MODE" = build ] && printf '  == BUILD OK ==   可以刷机\n' || printf '  == CONFIG OK ==  下一步: sh %s --build\n' "$0"
else
	printf '  == FAILED ==   有 %d 项失败，不要刷机\n' "$n_bad"
fi
printf '==================================================\n'
[ "$n_bad" -eq 0 ]
