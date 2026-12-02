#!/bin/bash
# 生成物 4：iSH 静态库 -> build/ish/{device,simulator}/
# 依据：scripts/build_ish.py 用法（--platform device|simulator；用 xcrun 取
#       Apple clang/SDK，meson+ninja 构建，DYLIX_LLD 须指向 LLVM ld.lld）。
# 产物：libish.a / libish_emu.a / libfakefs.a / libish_rootfs.a / manifest.json。
# 注意：pbxproj 两处配置仍以 ISH_LIBS_DIR=$(SRCROOT)/../../deps/libs 引用
#       libish_aot.a，与本脚本产物名/落位对不上——待 Mac 侧确认，见
#       MAC-GENERATED.md 第 4 项。本脚本只负责把脚本口径的库编出来。
# 见 MAC-GENERATED.md 第 4 项。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

if [ -z "${DYLIX_LLD:-}" ]; then
    echo "警告：未设置 DYLIX_LLD（LLVM ld.lld 路径），build_ish.py 会报错退出。" >&2
fi

python3 scripts/build_ish.py --platform device
python3 scripts/build_ish.py --platform simulator

for p in device simulator; do
    for lib in libish.a libish_emu.a libfakefs.a libish_rootfs.a; do
        test -f "build/ish/$p/$lib" && echo "OK   build/ish/$p/$lib" || { echo "MISS build/ish/$p/$lib"; exit 1; }
    done
done
