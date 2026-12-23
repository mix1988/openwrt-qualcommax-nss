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
