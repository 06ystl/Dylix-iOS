#!/bin/bash
# 生成物 5（人工步，本脚本只检查不构建）：FFmpeg/Rclone xcframework ×8
#       -> Vendor/FFmpeg/
# 依据：树内 README.md §4「B 路方案」原文命令：
#         ./deps/build_lame.sh
#         ./deps/build_ffmpeg.sh        （真机 + --simulator 各跑一次）
#         ./deps/build_rclone_ios.sh    （需 Go 工具链）
#       产物放 Vendor/FFmpeg/；FFmpeg 源码 6.1.2 须另行获取。
# 待 Mac 侧确认：本树没有 deps/ 目录，上述脚本在上游 OpenMinis 仓库 deps/
#       下（同目录有 lame-3.100/ 与 ffmpeg-patch/），未 vendored 进本树，
#       在本树内无法直接执行。见 MAC-GENERATED.md 第 5 项。
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

missing=0
for fw in FFmpeg libavcodec libavformat libavutil libavfilter libswresample libswscale Rclone; do
    if [ -d "Vendor/FFmpeg/$fw.xcframework" ]; then
        echo "OK   Vendor/FFmpeg/$fw.xcframework"
    else
        echo "MISS Vendor/FFmpeg/$fw.xcframework"
        missing=$((missing + 1))
    fi
done

if [ "$missing" -gt 0 ]; then
    cat <<'EOF'

FFmpeg/Rclone 尚缺（人工步）：
  在上游 OpenMinis 仓库检出里跑 deps/build_lame.sh、deps/build_ffmpeg.sh
  （真机与 --simulator 各一次）、deps/build_rclone_ios.sh（需 Go），
  FFmpeg 源码 6.1.2 另行获取，产物拷入本树 Vendor/FFmpeg/。
  细节（是否把 deps/ 整目录拷入本树再跑）待 Mac 侧确认。
EOF
    exit 1
fi
