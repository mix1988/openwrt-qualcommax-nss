#!/bin/sh
# ============================================================================
# apply.sh -- CR8808: zram(lzo-rle) + tun/zerotier, plus the on-router verifier
# ============================================================================
# Idempotent: re-running always converges, never duplicates.
#
#   A) target base-files: uci-defaults/99-zram-cr8808   -> zram 32 MiB, lzo-rle
#   B) target base-files: root/verify-zram-temp.sh      -> ships the checker IN
#                                                          the image, so after a
#                                                          flash it is just:
#                                                          sh /root/verify-zram-temp.sh
#   C) .config: kmod-zram, zram-swap, kmod-tun, zerotier (+ busybox deps)
#   D) make defconfig
#   E) verify -> one [OK]/[WARN]/[FAIL] table
#   F) --build: run the build and prove zram.ko / tun.ko actually landed
#
# usage:  sh apply.sh             # change + verify
#         sh apply.sh --build     # change + verify + build
#         sh apply.sh --check     # verify only, touch nothing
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
UCIDIR=$BF/etc/uci-defaults
UCIFILE=$UCIDIR/99-zram-cr8808
VERIFY=$BF/root/verify-zram-temp.sh
KERNEL_DIR=build_dir/target-aarch64_cortex-a53_musl/linux-qualcommax_ipq50xx/linux-6.12.91

# ============================================================ A) uci-defaults
if [ "$MODE" != check ]; then
printf '===== A. uci-defaults =====\n'
mkdir -p "$UCIDIR" || bad "mkdir -p $UCIDIR"
cat > "$UCIFILE" <<'ZEOF'
#!/bin/sh
# zram_size_mb defaults to half of RAM (~85 MiB on this 176 MB board); cap it.
# lzo-rle: same speed as lzo, better ratio on zero pages, and it matches the
# kernel default backend (KERNEL_ZRAM_DEF_COMP_LZORLE), so both layers agree.
uci -q set system.@system[0].zram_size_mb='32'
uci -q set system.@system[0].zram_comp_algo='lzo-rle'
uci -q commit system
exit 0
ZEOF
chmod 0755 "$UCIFILE"
ok "wrote $UCIFILE"
fi
if [ -f "$UCIFILE" ]; then
if [ -x "$UCIFILE" ]; then ok "99-zram-cr8808 present, executable"
else bad "99-zram-cr8808 present but NOT executable"; fi
else
bad "99-zram-cr8808 missing"
fi

# ==================================================== B) on-router verifier
if [ "$MODE" != check ]; then
printf '===== B. on-router verifier (shipped in image) =====\n'
mkdir -p "$BF/root" || bad "mkdir -p $BF/root"
cat > "$VERIFY" <<'VEOF'
#!/bin/sh
# verify-zram-temp.sh -- CR8808 acceptance check, run after a flash.
#   zram(lzo-rle) + tun/zerotier + every temperature source, one compact table.
# usage: sh /root/verify-zram-temp.sh [--zram|--temps]
# SYS/PROC/TUN exist only so this can be self-tested off-box.
set -u
SYS=${SYS:-/sys}; PROC=${PROC:-/proc}; TUN=${TUN:-/dev/net/tun}
WHAT=all
case "${1:-}" in
--temps) WHAT=temps ;; --zram) WHAT=zram ;; "") ;; *) echo "bad arg"; exit 2 ;;
esac
n_ok=0; n_bad=0; n_warn=0
ok()   { n_ok=$((n_ok+1));   printf '[OK]   %s\n' "$*"; }
bad()  { n_bad=$((n_bad+1));  printf '[FAIL] %s\n' "$*"; }
warn() { n_warn=$((n_warn+1)); printf '[WARN] %s\n' "$*"; }
inf()  { printf '       %s\n' "$*"; }
rd()   { cat "$1" 2>/dev/null; }
deg()  { printf '%s.%s C' "$(( $1 / 1000 ))" "$(( ($1 % 1000) / 100 ))"; }

if [ "$WHAT" = all ] || [ "$WHAT" = zram ]; then
printf '===== zram =====\n'
if [ -d "$SYS/block/zram0" ]; then
ok "zram0 device exists"
dz=$(rd "$SYS/block/zram0/disksize")
case "$dz" in
'')       bad "disksize unreadable" ;;
33554432) ok "disksize = 32 MiB" ;;
*)        warn "disksize = $dz (expected 33554432)" ;;
esac
ca=$(rd "$SYS/block/zram0/comp_algorithm")
case "$ca" in
*'[lzo-rle]'*) ok "active algorithm = [lzo-rle]" ;;
'')        bad "comp_algorithm unreadable" ;;
*)         bad "active algorithm NOT lzo-rle: $ca" ;;
esac
inf "comp_algorithm: $ca"
od=$(rd "$SYS/block/zram0/orig_data_size")
mu=$(rd "$SYS/block/zram0/mem_used_total")
inf "orig_data_size=$od mem_used_total=$mu"
if [ "${od:-0}" = 0 ]; then
inf "nothing swapped out yet -> ratio N/A (normal right after boot)"
elif [ "${mu:-0}" -gt 0 ] 2>/dev/null; then
r=$(( od * 10 / mu ))
inf "compress ratio = $((r/10)).$((r%10)) : 1"
fi
else
bad "no zram0 -- kmod-zram did not land in the image"
fi
if grep -q '/dev/zram0' "$PROC/swaps" 2>/dev/null; then
ok "/dev/zram0 is an active swap"
awk '/\/dev\/zram0/ {printf "       size=%s kB used=%s kB prio=%s\n", $3, $4, $5}' "$PROC/swaps"
else
bad "/dev/zram0 NOT in /proc/swaps"
fi
st=$(awk '/^SwapTotal:/ {print $2}' "$PROC/meminfo")
case "${st:-0}" in
0)            bad "SwapTotal = 0, zram is not swapping" ;;
32[0-9][0-9][0-9]|33[0-9][0-9][0-9]) ok "SwapTotal = $st kB (32 MiB)" ;;
*)            warn "SwapTotal = $st kB (expected ~32764)" ;;
esac
printf -- '----- memory -----\n'
awk '/^(MemTotal|MemFree|MemAvailable|SwapTotal|SwapFree|Slab):/ {printf "       %-14s %s kB\n", $1, $2}' "$PROC/meminfo"
awk '/^(pswpin|pswpout|oom_kill)/ {printf "       %-14s %s\n", $1, $2}' "$PROC/vmstat"
fi

if [ "$WHAT" = all ]; then
printf '===== tun / zerotier =====\n'
if [ -c "$TUN" ]; then ok "$TUN exists"; else bad "$TUN missing"; fi
if grep -q '^tun ' "$PROC/modules" 2>/dev/null; then
ok "tun module loaded"
else
warn "tun not loaded (loads on first use; normal before zerotier starts)"
fi
if command -v zerotier-one >/dev/null 2>&1; then
ok "zerotier-one installed: $(zerotier-one -v 2>&1 | head -1)"
else
bad "zerotier-one binary missing"
fi
if [ -f /etc/config/zerotier ]; then
ok "/etc/config/zerotier present"
uci -q show zerotier 2>/dev/null | head -8 | sed 's/^/       /'
else
bad "/etc/config/zerotier missing"
fi
fi

if [ "$WHAT" = all ] || [ "$WHAT" = temps ]; then
printf '===== temperatures =====\n'
for z in "$SYS"/class/thermal/thermal_zone*; do
[ -e "$z/temp" ] || continue
t=$(rd "$z/temp"); ty=$(rd "$z/type")
case "$t" in
''|*[!0-9]*) inf "$(basename "$z") $ty = (no value)" ;;
*)           inf "$(basename "$z") $ty = $(deg "$t")" ;;
esac
done
tcheck() {
v=$(rd "$2")
case "$v" in
''|*[!0-9]*) bad "$1 -> unreadable: '$v'"; return ;;
esac
if [ "$v" -ge 10000 ] && [ "$v" -le 120000 ]; then
ok "$1 = $(deg "$v")"
else
bad "$1 -> implausible: $v"
fi
}
for h in "$SYS"/class/hwmon/hwmon*; do
[ -e "$h/name" ] || continue
nm=$(rd "$h/name")
case "$nm" in
ath11k_hwmon)
d=$(readlink "$h/device" 2>/dev/null)
tcheck "radio ${d##*/}" "$h/temp1_input" ;;
cpu_thermal)
tcheck "CPU" "$h/temp1_input" ;;
*)
v=$(rd "$h/temp1_input")
case "$v" in
''|*[!0-9]*) : ;;
*) inf "$(basename "$h") $nm = $(deg "$v")" ;;
esac ;;
esac
done
fi

printf '==================================================\n'
printf '  SUMMARY:  OK=%d  WARN=%d  FAIL=%d\n' "$n_ok" "$n_warn" "$n_bad"
[ "$n_bad" -eq 0 ] && printf '  ALL GREEN\n' || printf '  HAS FAILURES -- paste this whole block back\n'
printf '==================================================\n'
[ "$n_bad" -eq 0 ]
VEOF
chmod 0755 "$VERIFY"
ok "wrote $VERIFY (lands as /root/verify-zram-temp.sh)"
fi
if [ -f "$VERIFY" ]; then ok "verifier present ($(wc -l <"$VERIFY") lines)"; else bad "verifier missing"; fi

# ================================================================= C) .config
if [ "$MODE" != check ]; then
printf '===== C. .config =====\n'
[ -f .config ] || { bad ".config not found in $TOP"; exit 1; }
[ -f .config.bak-zramzt ] || cp -a .config .config.bak-zramzt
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
for k in \
CONFIG_PACKAGE_kmod-zram \
CONFIG_PACKAGE_zram-swap \
CONFIG_BUSYBOX_CONFIG_MKSWAP \
CONFIG_BUSYBOX_CONFIG_SWAPON \
CONFIG_BUSYBOX_CONFIG_SWAPOFF \
CONFIG_BUSYBOX_CONFIG_FEATURE_SWAPON_DISCARD \
CONFIG_BUSYBOX_CONFIG_FEATURE_SWAPON_PRI \
CONFIG_ZRAM_DEF_COMP_LZO \
CONFIG_PACKAGE_kmod-tun \
CONFIG_PACKAGE_zerotier
do
set_cfg "$k" y
done
# DEF_COMP symbols are a kconfig choice; they must not both be on
sed -i 's|^CONFIG_ZRAM_DEF_COMP_LZORLE=y|# CONFIG_ZRAM_DEF_COMP_LZORLE is not set|' .config
ok "10 symbols written (.config backed up to .config.bak-zramzt)"

printf '===== D. make defconfig =====\n'
if make defconfig >/tmp/defconfig-zramzt.out 2>&1; then
ok "make defconfig rc=0"
else
bad "make defconfig FAILED"
tail -20 /tmp/defconfig-zramzt.out | sed 's/^/       /'
fi
grep -iE 'warning|error' /tmp/defconfig-zramzt.out 2>/dev/null | head -15 | sed 's/^/       /'
fi

# ================================================================= E) verify
printf '===== E. verify =====\n'
for k in CONFIG_PACKAGE_kmod-zram CONFIG_PACKAGE_zram-swap CONFIG_PACKAGE_kmod-tun CONFIG_PACKAGE_zerotier; do
if grep -q "^${k}=y" .config; then ok "$k"; else bad "$k NOT selected (dependency unmet?)"; fi
done
for k in libstdcpp libminiupnpc libnatpmp libatomic; do
if grep -q "^CONFIG_PACKAGE_${k}=y" .config; then ok "  dep $k"; else warn "  dep $k not enabled"; fi
done
if grep -qE '^CONFIG_PACKAGE_ip-(tiny|full)=y' .config; then
ok "  dep $(grep -oE '^CONFIG_PACKAGE_ip-(tiny|full)' .config | head -1 | sed 's/CONFIG_PACKAGE_//')"
else
warn "  dep ip (ip-tiny/ip-full) not found"
fi
for k in MKSWAP SWAPON SWAPOFF FEATURE_SWAPON_DISCARD FEATURE_SWAPON_PRI; do
if grep -q "^CONFIG_BUSYBOX_CONFIG_${k}=y" .config; then ok "busybox $k"; else bad "busybox $k NOT enabled"; fi
done

# ================================================================== F) build
if [ "$MODE" = build ]; then
printf '===== F. build =====\n'
log="build-zram-zt-$(date +%H%M).log"
if make -j"$(nproc)" >"$log" 2>&1; then
ok "make finished (log: $log)"
tail -4 "$log" | sed 's/^/       /'
else
bad "make FAILED (log: $log), last 30 lines:"
tail -30 "$log" | sed 's/^/       /'
fi
fi

# ======================================== G) kernel config, i.e. proof not hope
if [ -f "$KERNEL_DIR/.config" ]; then
printf '===== G. kernel config (proof) =====\n'
grep -E '^CONFIG_(ZRAM|ZSMALLOC|ZRAM_DEF_COMP|ZRAM_BACKEND_LZO|TUN)=' "$KERNEL_DIR/.config" 2>/dev/null | sed 's/^/       /'
for f in drivers/block/zram/zram.ko drivers/net/tun.ko; do
if [ -f "$KERNEL_DIR/$f" ]; then ok "$f built"; else warn "$f not built yet (expected before a build)"; fi
done
fi

printf '==================================================\n'
printf '  SUMMARY:  OK=%d  WARN=%d  FAIL=%d\n' "$n_ok" "$n_warn" "$n_bad"
if [ "$n_bad" -eq 0 ]; then
printf '  ALL GREEN\n'
[ "$MODE" = apply ] && printf '  next:  sh %s --build\n' "$0"
[ "$MODE" = build ] && printf '  after flashing:  sh /root/verify-zram-temp.sh\n'
else
printf '  HAS FAILURES -- paste this whole output back\n'
fi
printf '==================================================\n'
[ "$n_bad" -eq 0 ]
