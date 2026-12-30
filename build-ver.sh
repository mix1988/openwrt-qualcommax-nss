#!/bin/sh
# build-ver.sh —— 带日期版本码的构建脚本（可切换 SLUB_DEBUG 调试版）
#
# 用法：
#   ./build-ver.sh <DEV> <YYYYMMDD> [slub] [nobuild] [cleanwifi]
#
#   DEV      xiaomi_cr880x | xiaomi_cr881x | cmcc_rax3000q
#   版本码   必须为 8 位日期 YYYYMMDD（如 20261229），不允许任何描述后缀。
#            同时决定两处：
#             ① LuCI 首页「固件版本」显示的日期段（DISTRIB_DESCRIPTION 的 %C 段）
#             ② 镜像文件名（CONFIG_VERSION_CODE_FILENAMES 默认 y）
#            镜像文件名同样只使用该日期，不再追加额外名称；
#            修复说明/构建差异写入 README 或 HANDOFF，不写入版本栏或文件名。
#
# 选项：
#   slub      开 CONFIG_KERNEL_SLUB_DEBUG（可读 /proc/slabinfo，用于内存调试）
#             不开 SLUB_DEBUG_ON ⇒ 运行时 redzone/poisoning 仍关闭 ⇒ 开销最小
#   nobuild   只改配置不编译
#   cleanwifi 透传给 build-model.sh
#
# ★ 必须同时开 CONFIG_IMAGEOPT 与 CONFIG_VERSIONOPT，
#   否则 make defconfig 会把 VERSION_CODE 丢掉（已实测：缺任一个都丢）
#
# 例：
#   ./build-ver.sh xiaomi_cr880x 20261217                       # 常版
#   ./build-ver.sh xiaomi_cr880x 20261217 slub                  # SLUB 调试版
#
# 产物：
#   openwrt-<ver>-<YYYYMMDD>-qualcommax-ipq50xx-xiaomi_cr880x-squashfs-sysupgrade.bin

set -e

DEV=""
VERCODE=""
SLUB=0
DOBUILD=build
CLEANWIFI=""

for a in "$@"; do
	case "$a" in
		slub)      SLUB=1 ;;
		nobuild)   DOBUILD=nobuild ;;
		cleanwifi) CLEANWIFI=cleanwifi ;;
		xiaomi_cr880x|xiaomi_cr881x|cmcc_rax3000q) DEV=$a ;;
		*)
			if [ -z "$VERCODE" ]; then VERCODE=$a; fi
			;;
	esac
done

if [ -z "$DEV" ] || [ -z "$VERCODE" ]; then
	echo "用法: $0 <DEV> <YYYYMMDD> [slub] [nobuild] [cleanwifi]" >&2
	exit 1
fi

# 版本码只允许 8 位日期 YYYYMMDD；LuCI「固件版本」只显示日期，禁止描述后缀
case "$VERCODE" in
	[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]) ;;
	*)
		echo "错误：版本码必须为 8 位日期 YYYYMMDD（例如 20261229），不能带描述后缀：$VERCODE" >&2
		exit 1
		;;
esac
if [ "$(date -d "$VERCODE" +%Y%m%d 2>/dev/null)" != "$VERCODE" ]; then
	echo "错误：版本码不是有效日期：$VERCODE" >&2
	exit 1
fi

cd "$(dirname "$0")"
[ -f .config ] || { echo "错误：找不到 .config" >&2; exit 1; }
cp -f .config .config.bak.ver

set_bool_y() {
	k="$1"
	if grep -qE "^${k}=" .config; then
		sed -i -E "s|^${k}=.*|${k}=y|" .config
	else
		sed -i -E "/^# ${k} is not set/d" .config
		echo "${k}=y" >> .config
	fi
}

set_str() {
	k="$1"; v="$2"
	sed -i -E "/^${k}=/d; /^# ${k} is not set/d" .config
	printf '%s="%s"\n' "$k" "$v" >> .config
}

echo "=== 设置版本标识 ==="
echo "  版本码(VERSION_CODE) : $VERCODE"
echo "  SLUB_DEBUG           : $([ "$SLUB" = "1" ] && echo 开 || echo 关)"

# ① 两个必需的 Kconfig 门禁（缺一个，defconfig 就会丢弃 VERSION_CODE）
set_bool_y CONFIG_IMAGEOPT
set_bool_y CONFIG_VERSIONOPT

# ② 版本码 —— LuCI「固件版本」的 %C 段 + 镜像文件名
set_str CONFIG_VERSION_CODE "$VERCODE"

# ③ EXTRA_IMAGE_NAME 保持空：文件名只使用日期版本码，不追加描述后缀
set_str CONFIG_EXTRA_IMAGE_NAME ""

# ④ SLUB_DEBUG
sed -i -E "/^CONFIG_KERNEL_SLUB_DEBUG=/d; /^# CONFIG_KERNEL_SLUB_DEBUG is not set/d" .config
sed -i -E "/^CONFIG_KERNEL_SLUB_DEBUG_ON=/d; /^# CONFIG_KERNEL_SLUB_DEBUG_ON is not set/d" .config
if [ "$SLUB" = "1" ]; then
	echo "CONFIG_KERNEL_SLUB_DEBUG=y" >> .config
else
	echo "# CONFIG_KERNEL_SLUB_DEBUG is not set" >> .config
fi
# 始终显式关闭 SLUB_DEBUG_ON（保证运行时调试不启用）
echo "# CONFIG_KERNEL_SLUB_DEBUG_ON is not set" >> .config

echo ""
echo "=== .config 相关项 ==="
grep -nE "^CONFIG_IMAGEOPT=|^CONFIG_VERSIONOPT=|^CONFIG_VERSION_CODE=|^CONFIG_EXTRA_IMAGE_NAME=|^CONFIG_KERNEL_SLUB_DEBUG|^# CONFIG_KERNEL_SLUB_DEBUG" .config | sed 's/^/  /'

echo ""
echo "=== 调用 build-model.sh ==="
if [ -n "$CLEANWIFI" ]; then
	./build-model.sh "$DEV" "$CLEANWIFI" "$DOBUILD"
else
	./build-model.sh "$DEV" "$DOBUILD"
fi