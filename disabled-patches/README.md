
## 934-ath11k-set-max-tx-aggregation-subframes.patch

禁用日期：2026-11-19
内容：`ar->hw->max_tx_aggregation_subframes = IEEE80211_MAX_AMPDU_BUF_HE;`（256）

目的：mac80211 文档说明「对 HE 对端，TX BA 窗口用 max_tx_aggregation_subframes」，
而 ath11k 只设置了 max_rx，推测 TX 窗口≈0 导致下行每 PPDU 只有 1 个 MPDU。

实测结果（CR880x，fw 2.7.0.1）：
- 单流下行 91.7 Mbps（RX 恒 275 = HE40 MCS5）→ 聚合度仍 N≈1.5
- 4 流下行 71.1 Mbps（2 条流饿死到 4 Mbps）
- 与打补丁前无差异

判定：该字段只影响主机通告的 BA 窗口；NSS offload 下 TX 聚合由固件决定，
设置窗口不改变固件行为。

若后续做 max_tx_ring / 多 TCL 环改动，可与此补丁一起重新评估。
