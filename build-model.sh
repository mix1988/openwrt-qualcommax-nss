#!/bin/sh
# build-model.sh —— 切机型 + 清产物 + 编译
#
# 前置条件：
#   .config 的 CONFIG_VERSION_CODE 必须为 8 位日期 YYYYMMDD（由 build-ver.sh 写入）。
#   LuCI 首页「固件版本」只显示该日期，禁止描述后缀（构建前会校验）。
#   CONFIG_EXTRA_IMAGE_NAME 必须为空，镜像文件名不追加额外名称（构建前会校验）。
#
# 用法：
#   ./build-model.sh                              默认 cmcc_rax3000q，切完并编译
#   ./build-model.sh xiaomi_cr881x                切到 CR881x 并编译
#   ./build-model.sh xiaomi_cr881x nobuild        只切+清，不编译
#   ./build-model.sh xiaomi_cr881x cleanwifi      切+清 + 强制重建 mac80211（改 ath11k 补丁后用）
#   ./build-model.sh xiaomi_cr881x cleanwifi nobuild
#
# cleanwifi 说明（仅 mac80211 / backports）：
#   mac80211 的 build_dir 会被复用。补丁增删改（如 932 改名 .disabled）后，
#   不加 cleanwifi 则 backports 不会重新解压，补丁改动不生效！
#
# BDF / ipq-wifi 缓存说明（每次必经，无需额外参数）：
#   本脚本每次都会在编译前清 ipq-wifi 及本地 BDF 包的缓存，
#   确保 package/firmware/.../src/ 里的 board-2.bin 重新进入 Build/Prepare。

set -e

DEV=cmcc_rax3000q
DOBUILD=build
CLEANWIFI=0

for a in "$@"; do
        case "$a" in
                nobuild)   DOBUILD=nobuild ;;
                cleanwifi) CLEANWIFI=1 ;;
                xiaomi_cr880x|xiaomi_cr881x|cmcc_rax3000q) DEV=$a ;;
                *) ;;
        esac
done

case "$DEV" in
        xiaomi_cr880x) BOARD=ipq-wifi-redmi_ax3000 ;;
        xiaomi_cr881x) BOARD=ipq-wifi-xiaomi_cr881x ;;
        cmcc_rax3000q) BOARD=ipq-wifi-cmcc_rax3000q ;;
        *) echo "用法: $0 {xiaomi_cr880x|xiaomi_cr881x|cmcc_rax3000q} [nobuild] [cleanwifi]"; exit 1 ;;
esac

cd "$(dirname "$0")"
[ -f .config ] || cd "$HOME/openwrt-qosmio/openwrt-ipq" 2>/dev/null || true
[ -f .config ] || { echo "错误：找不到 .config" >&2; exit 1; }

# 版本码只允许 8 位日期；版本栏只显示纯日期，不再接受描述后缀
VERCODE=$(sed -n 's/^CONFIG_VERSION_CODE="\([^"]*\)".*/\1/p' .config | head -n 1)
case "$VERCODE" in
	[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]) ;;
	*)
		echo "错误：.config 的 CONFIG_VERSION_CODE 必须为 8 位日期 YYYYMMDD（例如 20261229），不能带描述后缀；当前：${VERCODE:-未设置}" >&2
		exit 1
		;;
esac
if [ "$(date -d "$VERCODE" +%Y%m%d 2>/dev/null)" != "$VERCODE" ]; then
	echo "错误：.config 的 CONFIG_VERSION_CODE 不是有效日期：$VERCODE" >&2
	exit 1
fi

# 镜像文件名不得追加额外名称；避免描述后缀绕过版本码规则出现在文件名中
EXTRA_IMAGE_NAME=$(sed -n 's/^CONFIG_EXTRA_IMAGE_NAME="\([^"]*\)".*/\1/p' .config | head -n 1)
if [ -n "$EXTRA_IMAGE_NAME" ]; then
	echo "错误：.config 的 CONFIG_EXTRA_IMAGE_NAME 必须为空；固件文件名只使用日期版本码，不能追加描述后缀：$EXTRA_IMAGE_NAME" >&2
	exit 1
fi

cp -f .config .config.bak

# ① 关掉所有 DEVICE
sed -i -E 's/^(CONFIG_TARGET_[A-Za-z0-9_]*_DEVICE_[A-Za-z0-9_]+)=y/# \1 is not set/' .config

# ② 打开目标 DEVICE + profile
sed -i -E "s/^# (CONFIG_TARGET_[A-Za-z0-9_]*_DEVICE_${DEV}) is not set/\1=y/" .config
grep -q "^CONFIG_TARGET_qualcommax_ipq50xx_DEVICE_${DEV}=y" .config || \
        echo "CONFIG_TARGET_qualcommax_ipq50xx_DEVICE_${DEV}=y" >> .config
sed -i -E "s|^CONFIG_TARGET_PROFILE=.*|CONFIG_TARGET_PROFILE=\"DEVICE_${DEV}\"|" .config

# ③ 只留一个 ipq-wifi 包
sed -i -E 's/^(CONFIG_PACKAGE_ipq-wifi-[A-Za-z0-9_]+)=y/# \1 is not set/' .config
sed -i -E "s/^# (CONFIG_PACKAGE_${BOARD}) is not set/\1=y/" .config
grep -q "^CONFIG_PACKAGE_${BOARD}=y" .config || echo "CONFIG_PACKAGE_${BOARD}=y" >> .config

# ④ 校验
echo "=== 当前配置 ==="
grep -E "^CONFIG_TARGET_PROFILE=|^CONFIG_TARGET_[A-Za-z0-9_]*_DEVICE_[A-Za-z0-9_]+=y|^CONFIG_PACKAGE_ipq-wifi-.*=y" .config

# ⑤ 清共用 rootfs
rm -rf build_dir/target-aarch64_cortex-a53_musl/root-qualcommax
rm -rf staging_dir/target-aarch64_cortex-a53_musl/root-qualcommax

# ⑥ 清安装 stamp + 旧 image stamp
rm -f  staging_dir/target-aarch64_cortex-a53_musl/stamp/.package_install
rm -rf build_dir/target-aarch64_cortex-a53_musl/linux-qualcommax_ipq50xx/root.*
rm -f  build_dir/target-aarch64_cortex-a53_musl/linux-qualcommax_ipq50xx/image-*.stamp


# ⑥b 清旧镜像产物：输出文件名带版本码（VERSION_CODE），每次 build 不会覆盖旧文件
#     → 必须手动清，否则 bin/targets/... 里会积十几版（曾积到 623MB / 10 版）
rm -f bin/targets/qualcommax/ipq50xx/openwrt-*.bin
rm -f bin/targets/qualcommax/ipq50xx/openwrt-*.ubi
rm -f bin/targets/qualcommax/ipq50xx/openwrt-*.itb
rm -f bin/targets/qualcommax/ipq50xx/openwrt-*.manifest

# ⑥c 清 ipq-wifi / BDF 包缓存（每次必经）
#     board-2.bin 在 package/.../src 修改后，Build/Prepare 不会自动重跑；
#     必须清包缓存，否则镜像会使用旧的 BDF。
echo "=== 清理 ipq-wifi / BDF 包缓存 ==="
for pkg in ipq-wifi ipq-wifi-cmcc_rax3000q; do
        [ -d "package/firmware/$pkg" ] || continue
        echo "  clean package/firmware/$pkg"
        make "package/firmware/$pkg/clean" >/dev/null
done

# ⑦ 可选：强制重建 mac80211
if [ "$CLEANWIFI" = "1" ]; then
        echo "=== 强制清理 mac80211 / backports ==="
        MACDIR=build_dir/target-aarch64_cortex-a53_musl/linux-qualcommax_ipq50xx
        ls -d $MACDIR/mac80211-* 2>/dev/null || true
        rm -rf $MACDIR/mac80211-*
        rm -rf staging_dir/target-aarch64_cortex-a53_musl/usr/lib/opkg/info/kmod-ath11k*
        rm -f  staging_dir/target-aarch64_cortex-a53_musl/stamp/.mac80211*_installed
        rm -f  staging_dir/target-aarch64_cortex-a53_musl/stamp/.mac80211*_built
        rm -f  staging_dir/target-aarch64_cortex-a53_musl/stamp/.kmod-ath11k*_installed
        make package/kernel/mac80211/clean >/dev/null 2>&1 || true
        echo "=== mac80211 已清空 ==="
fi

echo "=== 已切到 $DEV（ipq-wifi: $BOARD）==="
[ "$DOBUILD" = "nobuild" ] && exit 0

# ⑧ 编译
make -j$(nproc) V=s 2>&1 | tee "/tmp/build-${DEV}.log" | tail -20

# ⑨ 编译后自检（禁用 set -e，避免 grep 未命中中断）
set +e
SRC=$(ls -d build_dir/target-aarch64_cortex-a53_musl/linux-qualcommax_ipq50xx/mac80211-*/backports-*/drivers/net/wireless/ath/ath11k 2>/dev/null | head -1)
if [ -n "$SRC" ]; then
        echo ""
        echo "=== ath11k 自检 ==="
        if grep -rq "reo_status_poll" "$SRC"/*.c "$SRC"/*.h 2>/dev/null; then
                echo "  ⚠️  reo_status_poll 仍存在（932 未清除，加 cleanwifi 重建）"
        else
                echo "  ✅ reo_status_poll 无（932 已除净）"
        fi
        printf "  998 碎片修复(0x5d8): %s\n" "$(grep -c '0x000005d8' "$SRC/hw.c" 2>/dev/null)"
        printf "  TID 修复(rx_tid):    %s\n" "$(grep -c 'rx_tid\[params->tid\]' "$SRC/dp_rx.c" 2>/dev/null)"
fi

echo ""
echo "=== 产物 ==="
ls -l --time-style=+%m-%d\ %H:%M bin/targets/qualcommax/ipq50xx/*${DEV}*squashfs-factory.ubi 2>/dev/null
