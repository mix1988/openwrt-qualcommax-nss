# fullcone NAT（SONiC 风格）—— 补丁说明

> 本目录的 `984-` / `986-` 两个补丁实现 **全锥形 NAT（fullcone）**。
> 用户态部分（libnftnl / nftables / firewall4 / luci）早已在树里，
> 唯独**内核侧从未加入**，导致 fw4 启动时探测失败并**全局静默禁用**。

---

## 1. 为什么加这两个补丁（问题现象）

设备 `logread` 每次启动都有：

```
/etc/rc.d/S19firewall: nft_try_fullcone: fullcone expression not available in kernel
/etc/rc.d/S19firewall: fullcone expression not available, disabling fullcone globally
```

`nft list ruleset` 里 **`fullcone` 出现 0 次**，只有普通
`meta nfproto ipv4 masquerade comment "!fw4: Masquerade IPv4 wan traffic"`。

⇒ LuCI 里"全锥形 NAT"勾选了也**不生效**，实际一直是对称 NAT。

## 2. 三个补丁的分工

| 层 | 文件 | 状态 |
|---|---|---|
| 用户态 libnftnl | `package/libs/libnftnl/patches/001-libnftnl-add-fullcone-expression-support.patch` | 树内已有 |
| 用户态 nftables | `package/network/utils/nftables/patches/002-nftables-add-fullcone-expression-support.patch` | 树内已有 |
| 用户态 firewall4 | `package/network/config/firewall4/patches/001-sonic-fullcone.patch` | 树内已有 |
| **内核核心** | **本目录 `984-add-sonic-fullcone-support.patch`** | **本次新增** |
| **内核 nft 绑定** | **本目录 `986-add-sonic-fullcone-to-nft.patch`** | **本次新增** |

`984` 提供内核侧的 `NF_NAT_RANGE_FULLCONE` 标志 + 3 元组（src/proto/zone）哈希表，
`986` 把 `fullcone` 表达式编译进已有的 `nft_masq.ko`（**不新增 kmod、不加 Kconfig**）。

来源：`fullcone-a-upstream/kernel/`（树内参考目录，原封不动复制，未做任何修改）

```
984-add-sonic-fullcone-support.patch  14,319 B  md5 9b1e83e753204a416879416027b00baa
986-add-sonic-fullcone-to-nft.patch    5,735 B  md5 ebce19c7d45cbe174555743d08968c14
```

## 3. 为什么选这套（而不是常见的 kmod-nft-fullcone）

用户明确说明：**当时就是给 UDP 用的**（TCP 全锥内存占用大，且不做 TCP 加速），
而且这套 SONiC 实现的**老化与 NSS 完全一致**，在 NSS 加速架构下是正确选择：

```
fullcone 的 3 元组映射挂在 struct nf_conn 上（ct->nat_by_manip_src 链表节点）
⇒ conntrack 销毁时，同一把锁、同一时刻一起删除（nf_nat_cleanup_conntrack）
⇒ 老化周期 = conntrack timeout
⇒ NSS ECM 也以 conntrack 为锚同步（同一个 ct）
⇒ 天然同生命周期，不会出现"conntrack 没了 NAT 映射还留着"的泄漏
```

**因此 `fullcone_proto` 保持 `udp` 是刻意设计，不要改成 tcp。**

## 4. 兼容性验证（针对 6.18.68，全部实测）

| 项 | 结果 |
|---|---|
| 目标文件存在 | ✅ nf_nat_core.c(1407行) / nft_masq.c(285行) / nf_conntrack.h / nf_nat.h |
| 是否有别的 OpenWrt 补丁触及这 4 个文件 | ✅ **无**（排除语义冲突） |
| `.rej` | ✅ 0 |
| **实际编译** | ✅ `nf_nat_core.o` (117,592 B) + `nft_masq.o` (42,688 B)，rc=0 |
| 产物符号 | ✅ `nft_fullcone_eval/validate/destroy/type/ops/policy` + 字符串 `"fullcone"` |
| 括号平衡 | ✅ nf_nat_core.c 134/134，nft_masq.c 51/51 |
| 新增行数 | ✅ 986 = 122 行，与补丁头声明一致 |

### ⚠️ 已知：补丁应用时有 offset 和 fuzz

```
984: 16 个 hunk，offset 最大 222 行；Hunk#2/#15 fuzz 1，Hunk#16 fuzz 2
986: 5 个 hunk，offset 最大 16 行；Hunk#5 fuzz 1
```

**原因**：补丁是按较早的内核基线生成的，我们 6.18.68 的 `nf_nat_core.c`
比其基线多约 185 行（上游改动），`patch` 靠上下文偏移匹配，属正常。

**逐处已人工核验落点正确：**

```
984 Hunk#2  → same_reply_dst() / nf_nat_used_3_tuple() 紧随 hash_by_src() 之后 ✅
984 Hunk#15 → nf_nat_init() 里分配 nf_nat_by_manip_src，3 条错误路径都正确回滚 ✅
984 Hunk#16 → nf_nat_cleanup() 函数体完整，kvfree(nf_nat_by_manip_src) 位置正确 ✅
986 Hunk#5  → nft_masq_module_init/exit 注册与注销对称 ✅
```

**⇒ 选择保留原补丁（不重新生成零 fuzz 版本）**，理由：
- 已逐行验证贴对位置
- 保留跨内核版本可移植性
- 换内核时本来就必须重新验证

## 5. 关键实现点（便于日后排查）

```c
/* 984: struct nf_conn 新增成员（nf_conntrack.h:106）*/
struct hlist_node  nat_by_manip_src;

/* 984: UAPI 标志（nf_nat.h:15），且已加入 NF_NAT_RANGE_MASK —— 否则 validate 会拒 */
#define NF_NAT_RANGE_FULLCONE   (1 << 10)

/* 984: 插入点（nf_nat_setup_info），两条链表同一把锁内完成，原子 */
lock = &nf_nat_locks[srchash % CONNTRACK_LOCKS];
spin_lock_bh(lock);
hlist_add_head_rcu(&ct->nat_by_manip_src, &nf_nat_by_manip_src[manip_src_hash]);
hlist_add_head_rcu(&ct->nat_bysource,     &nf_nat_bysource[srchash]);
spin_unlock_bh(lock);

/* 986: 表达式注册（nft_masq.c），.name = "fullcone" 是用户态匹配的名字 */
static const struct nft_expr_ops nft_fullcone_ops = {
    .eval = nft_fullcone_eval, .init = nft_masq_init, .dump = nft_masq_dump,
    .validate = nft_fullcone_validate, .destroy = nft_fullcone_destroy,
#ifdef NFT_REDUCE_READONLY      /* 6.18 无此宏 ⇒ 正确排除 .reduce */
    .reduce = NFT_REDUCE_READONLY,
#endif
};
```

## 6. 验证方法（补齐后上机）

```sh
# ① 启动日志不再报错
logread | grep -i "fullcone"        # 应无 "not available"

# ② nft 规则里出现 fullcone
nft list ruleset | grep -c fullcone # 应 > 0

# ③ 实际全锥行为：内网主机用 UDP 主动外连后，
#    外部主机用【同一外网端口】反向打进来应能通
```

## 7. 遗留

```
target/linux/generic/hack-6.12/985-add-sonic-fullcone-to-ipt.patch
```
该文件是 **6.12 时代**留下的 iptables 版（fw4 用 nftables，用不到它），
且与上游 `fullcone-a-upstream/kernel/985-...` 不一致（5041 vs 5038 B）。
`KERNEL_PATCHVER:=6.18` ⇒ **该目录不被应用**，留着无害，本次未动。