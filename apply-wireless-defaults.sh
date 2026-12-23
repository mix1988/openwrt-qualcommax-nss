#!/bin/sh
# ============================================================================
# apply-wireless-defaults.sh -- 2.4G HE40 + noscan, country US, in the generator
# ============================================================================
# 目标：改的是「生成 /etc/config/wireless 的那个脚本」，不是配置文件本身。
#   文件：package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc
#   改动 1) 2.4G 带宽 20 -> 40                （-> htmode HE40）
#   改动 2) 模板里输出 noscan（2.4G 且 40MHz 时 1）
#   改动 3) country 为空或 CN 时回落到 US
#
# 另外补一个 uci-defaults：sysupgrade 会保留旧 /etc/config/wireless（里面是 CN/HE20），
# 那种情况下生成脚本不会重跑，所以需要把已有配置就地改成 US/HE40/noscan。
# 该脚本只在「radio 已存在」时动手，因此全新安装（配置还没生成）时它什么都不做，
# 由生成脚本负责 —— 没有任何时序依赖。
#
# usage:  sh apply-wireless-defaults.sh           # 打出 diff 并落盘（默认）
#         sh apply-wireless-defaults.sh --check   # 只打 diff，不落盘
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

F=package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc
D=target/linux/qualcommax/base-files/etc/uci-defaults

n_ok=0; n_bad=0
ok()  { n_ok=$((n_ok+1));  printf '[OK]   %s\n' "$*"; }
bad() { n_bad=$((n_bad+1)); printf '[FAIL] %s\n' "$*"; }

[ -f "$F" ] || { echo "!! not found: $F"; exit 1; }

# ---------------------------------------------------------------- A) generate
printf '===== A. 生成脚本补丁（先在临时副本上做，再决定是否落盘）=====\n'
TMP=$(mktemp /tmp/mac80211.uc.XXXXXX)
cp -a "$F" "$TMP.orig"
python3 - "$TMP" "$F" <<'PY'
import io, re, sys
tmp, real = sys.argv[1], sys.argv[2]
s = io.open(real).read()
changes = []

# 1) 2.4G 宽度 20 -> 40
s2, n = re.subn(r'(if \(band_name == "2G"\)[ \t]*\n[ \t]*)width = \d+;', r'\g<1>width = 40;', s)
changes.append(("2.4G width -> 40", n)); s = s2

# 2) htmode 输出后补 noscan
if 'noscan' in s:
    changes.append(("noscan (already present)", 1))
else:
    s2, n = re.subn(r"(\nset \$\{s\}\.htmode='\$\{htmode\}')",
                    r"""\1\nset ${s}.noscan='${(band_name == "2g" && width > 20) ? "1" : "0"}'""",
                    s)
    changes.append(("noscan output", n)); s = s2

# 3) country：直接改输出，不依赖中间变量怎么算出来的
s, n = re.subn(r"set \$\{s\}\.country='\$\{country \|\| ''\}'",
               r"""set ${s}.country='${(!country || country == "CN") ? "US" : country}'""",
               s)
changes.append(("country -> US (output line)", n))

ok_all = all(n > 0 for _, n in changes)
for name, n in changes:
    print(f"  {'OK ' if n else '!! '} {name}: {n}")
io.open(tmp, "w").write(s)
sys.exit(0 if ok_all else 1)
PY
rc=$?

echo "----- diff（原文件 vs 打过补丁的副本）-----"
diff -u "$TMP.orig" "$TMP" | sed 's/^/  /'
echo "----- diff 结束 -----"

if [ "$rc" -ne 0 ]; then
	bad "有改动项未命中（上面标 !! 的行），未落盘"
	rm -f "$TMP" "$TMP.orig"
	exit 1
fi
ok "三处改动全部命中"

# ---------------------------------------------------------------- B) syntax
printf '===== B. 语法校验 =====\n'
UC=$(command -v ucode 2>/dev/null)
[ -z "$UC" ] && [ -x staging_dir/host/bin/ucode ] && UC=staging_dir/host/bin/ucode
if [ -n "${UC:-}" ]; then
	if "$UC" -c "$TMP" >/tmp/ucode-check.log 2>&1; then
		ok "ucode 编译校验通过 ($UC -c)"
	else
		bad "ucode 校验失败"; tail -5 /tmp/ucode-check.log | sed 's/^/       /'
	fi
else
	if python3 - "$TMP" <<'PY'
import io,sys
s=io.open(sys.argv[1]).read()
for a,b in (('{','}'),('(',')'),('[',']')):
    if s.count(a)!=s.count(b):
        print(f"unbalanced {a}{b}: {s.count(a)} vs {s.count(b)}"); sys.exit(1)
print("balance ok")
PY
	then ok "括号配平检查通过（本机无 ucode 编译器）"; else bad "括号不配平"; fi
fi

if [ "$MODE" = check ]; then
	echo "(--check: 未落盘)"
	rm -f "$TMP" "$TMP.orig"
	echo "  OK=$n_ok FAIL=$n_bad"
	exit $([ "$n_bad" -eq 0 ] && echo 0 || echo 1)
fi

cp -a "$F" "$F.orig"
mv "$TMP" "$F"
ok "已落盘: $F （原件备份 $F.orig）"
rm -f "$TMP.orig"

# ------------------------------------------------- C) uci-defaults（旧配置）
printf '===== C. 已有配置的迁移脚本 =====\n'
mkdir -p "$D"
cat > "$D/96-wireless-us.sh" <<'ZEOF'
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
ZEOF
chmod 0755 "$D/96-wireless-us.sh"
sh -n "$D/96-wireless-us.sh" && ok "uci-defaults 语法 OK: $D/96-wireless-us.sh"

printf '===== D. 收尾 =====\n'
printf '  OK=%d FAIL=%d\n' "$n_ok" "$n_bad"
printf '  下一步:\n'
printf '    make package/network/config/wifi-scripts/clean\n'
printf '    make package/base-files/clean\n'
printf '    sh apply-fullcone.sh --build      # 或直接 make -j$(nproc)\n'
[ "$n_bad" -eq 0 ]
