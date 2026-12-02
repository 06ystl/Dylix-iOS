#!/bin/bash
# 生成物 6：REipa 静态库 -> build/classdump-<platform>/libtweakforge_classdump.a
# 依据：scripts/build_classdump.py 用法（--platform device|simulator|macos，
#       默认 device）；前置 rustup + Apple target std，见
#       DylixFeatures/Reverse/REIPA_BUILD.md。
# 登记待办：pbxproj 目前没有这个 .a 的引用，生成后须登记进主 target 的
#       Link Binary With Libraries（留待汇总），见 MAC-GENERATED.md 第 6 项。
# 用法：./scripts/mac/05-classdump.sh [device|simulator|macos]（默认两个都编：
#       device + simulator，传参则只编指定平台）
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

if [ $# -gt 0 ]; then
    python3 scripts/build_classdump.py --platform "$1"
    test -f "build/classdump-$1/libtweakforge_classdump.a"
    echo "OK   build/classdump-$1/libtweakforge_classdump.a"
else
    python3 scripts/build_classdump.py --platform device
    python3 scripts/build_classdump.py --platform simulator
    test -f build/classdump-device/libtweakforge_classdump.a
    test -f build/classdump-simulator/libtweakforge_classdump.a
    echo "OK   build/classdump-device/libtweakforge_classdump.a"
    echo "OK   build/classdump-simulator/libtweakforge_classdump.a"
fi
