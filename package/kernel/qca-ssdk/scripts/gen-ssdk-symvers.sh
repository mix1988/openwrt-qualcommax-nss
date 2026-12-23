#!/bin/sh
# 从 qca-ssdk.ko 的 __ksymtab 提取导出符号，生成 OpenWrt 用的 .symvers
#
# 两个约束必须同时满足：
#  ① OpenWrt 的 collect_module_symvers 用
#       grep -F $(PKG_BUILD_DIR) Module.symvers
#     过滤，只保留含构建目录的行；
#  ② kbuild 用第三列推断模块依赖名（modinfo -F depends），
#     若第三列写成 .../qca-ssdk.ko，依赖名就成了 qca-ssdk.ko，
#     打包时再补 .ko 变成 qca-ssdk.ko.ko。
#
# 所以这里按 kbuild 原生格式写第三列（模块名，无路径无后缀），
# 并直接产出到 $(PKG_SYMVERS_DIR)/$(PKG_NAME).symvers，绕过 collect 的过滤。
#
# 用法: gen-ssdk-symvers.sh <qca-ssdk.ko> <输出 .symvers> [模块名]
set -e

KO="$1"
OUT="$2"
MOD="${3:-qca-ssdk}"

if [ ! -f "$KO" ]; then
	echo "gen-ssdk-symvers: $KO not found" >&2
	exit 1
fi

mkdir -p "$(dirname "$OUT")"

nm "$KO" | awk '{print $3}' \
	| sed -n 's/^__ksymtab_//p' \
	| grep -v '^ns_' \
	| sort -u \
	| awk -v mod="$MOD" '{printf "0x00000000\t%s\t%s\tEXPORT_SYMBOL\t\n", $0, mod}' \
	> "$OUT"

echo "gen-ssdk-symvers: $(wc -l < "$OUT") symbols (module=$MOD) -> $OUT" >&2