#!/bin/bash
# Mac 生成物总入口：按 MAC-GENERATED.md 的清单逐项生成并核对。
#   ./scripts/mac/generate-all.sh
# 顺序：1 工具链 -> 2 rootfs -> 3 iSH 头文件 -> 4 iSH 静态库 -> 6 classdump
#        -> 5 FFmpeg/Rclone 检查（人工步，只报告不算脚本失败） -> 8 内置 SDK。
# 任一脚本步失败会记录并继续跑完，最后汇总；退出码非 0 表示有脚本步失败
# 或 FFmpeg/Rclone 仍缺。Dylix.debug.dylib 由 Xcode 构建期 Run Script 生成，
# 不在此列（MAC-GENERATED.md 第 7 项）。
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

declare -a RESULTS
run_step() {
    local name="$1"; shift
    echo ""
    echo "===== $name ====="
    if "$@"; then
        RESULTS+=("OK   $name")
    else
        RESULTS+=("FAIL $name")
    fi
}

run_step "1 工具链 xcframework (Vendor/)"        scripts/mac/01-toolchain.sh
run_step "2 rootfs zip (Resources/)"              scripts/mac/02-rootfs.sh
run_step "3 iSH 头文件 (build/ish/include/)"      scripts/mac/03-ish-headers.sh
run_step "4 iSH 静态库 (build/ish/<platform>/)"  scripts/mac/04-ish-libs.sh
run_step "6 REipa 静态库 (build/classdump-*/)"   scripts/mac/05-classdump.sh
run_step "7 libgit2 静态库 (build/git-*/)"        scripts/mac/07-git2.sh
run_step "8 内置 SDK bundle (build/sdk-bundle/)"     scripts/mac/08-sdk.sh

echo ""
echo "===== 5 FFmpeg/Rclone 检查（人工步）====="
if scripts/mac/06-ffmpeg-rclone-check.sh; then
    RESULTS+=("OK   5 FFmpeg/Rclone xcframework (Vendor/FFmpeg/)")
else
    RESULTS+=("MISS 5 FFmpeg/Rclone xcframework (Vendor/FFmpeg/) — 人工步未完成")
fi

echo ""
echo "===== 汇总 ====="
fail=0
for r in "${RESULTS[@]}"; do
    echo "$r"
    case "$r" in FAIL*|MISS*) fail=1 ;; esac
done
echo ""
echo "提醒：pbxproj 引用 libish_aot.a 的 ISH_LIBS_DIR 仍指树外 ../../deps/libs，"
echo "      与第 4 项产物对不上，待 Mac 侧确认（MAC-GENERATED.md 第 4 项）；"
echo "      libtweakforge_classdump.a 生成后还须登记进主 target 的"
echo "      Link Binary With Libraries（MAC-GENERATED.md 第 6 项登记待办）。"
exit $fail
