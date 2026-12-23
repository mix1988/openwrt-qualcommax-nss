#!/bin/sh
# 2.4G (IPQ5018) 射频参数 —— 运行时下发，不编译进内核
#
# 为什么放这里：每个参数可独立开关/改值，不用重编 mac80211
# 依赖：999-1000-ath11k-add-wmi-param-debugfs.patch 提供的 wmi_param 节点
#
# 用法：
#   wifi-tune.sh                 应用默认参数
#   CCA=0 wifi-tune.sh           只改 CCA
#   FORCE_CCA=1 CCA=0 wifi-tune.sh  写完不重开 EDCCA（便于读 cca_thresh 验证）
#
# 枚举（源码核实）：
#   WMI_PDEV_PARAM_CCA_THRESHOLD = 115
#   WMI_PDEV_PARAM_DYNAMIC_BW    =  10
#   send_unit_test module 0x47 arg13 = 2G MU 调度
#   send_unit_test module 67  arg16  = 动态 EDCCA（arg[1]=0 → 2GHz）

D=/sys/kernel/debug/ath11k/ahb-c000000.wifi/mac0
LOCK=/var/lock/wifi-tune.lock

# ---------------- 默认值 ----------------
CCA="${CCA:-62}"
DYNBW="${DYNBW:-0}"
# MU 默认 3000：注意，使用它的 0x47 命令已因 999-1003 补丁而注释（见 ②）
MU="${MU:-3000}"
EDCCA="${EDCCA:-1}"
FORCE_CCA="${FORCE_CCA:-0}"

log() { logger -t wifi-tune "$*"; }

# ---- 互斥锁：防止 rc.local / hotplug / 手工并发 ----
exec 9>"$LOCK"
if ! flock -w 25 9; then
	log "another instance holds the lock, skip"
	exit 0
fi

# ---- 等 debugfs 就绪 ----
n=0
while [ ! -e "$D/wmi_param" ] && [ $n -lt 30 ]; do
	sleep 1; n=$((n+1))
done
if [ ! -e "$D/wmi_param" ]; then
	log "wmi_param missing after ${n}s, skip"
	exit 1
fi

# ---- ① 动态带宽 ----
echo "pdev 0 10 $DYNBW" > "$D/wmi_param" 2>/dev/null \
	&& log "dynbw=$DYNBW" || log "dynbw FAILED"

# ---- ② 2G MU 调度（2026-12-04 **已注释**）----
# 原因：内核补丁 999-1003 已对 IPQ5018 AP 关闭 UL OFDMA/UL MU-MIMO
#       （固件在 UL trigger 无人应答时会停发 0.6~0.9 秒，见 HANDOFF §157/§158）
#       而本条命令会在**固件侧重新开启 2G MU 调度**，与补丁冲突，故停用。
#       原值保留：要恢复只需取消下面两行的注释。
#echo "0x47 2 13 $MU" > "$D/send_unit_test" 2>/dev/null \
#	&& log "mu=$MU" || log "mu FAILED"
# --- 原命令（未注释，供参考）---
#   echo "0x47 2 13 $MU" > "$D/send_unit_test" 2>/dev/null && log "mu=$MU" || log "mu FAILED"
#   MU="$MU" 默认 3000

# ---- ③ CCA 门限（顺序关键：先关 EDCCA，写完读回验证，再按需开）----
echo "67 3 16 0 0" > "$D/send_unit_test" 2>/dev/null
sleep 2
echo "pdev 0 115 $CCA" > "$D/wmi_param" 2>/dev/null \
	&& log "cca=$CCA" || log "cca FAILED"
sleep 2
echo 37 > "$D/htt_stats_type" 2>/dev/null
sleep 1
cur=$(grep -o 'cca_thresh = 0x[0-9a-f]*' "$D/htt_stats" 2>/dev/null | head -1)
log "cca set=$CCA  readback: $cur"

# ---- ④ 动态 EDCCA ----
if [ "$FORCE_CCA" != "1" ]; then
	echo "67 3 16 0 $EDCCA" > "$D/send_unit_test" 2>/dev/null \
		&& log "edcca=$EDCCA" || log "edcca FAILED"
fi

log "done"
exit 0
