#!/bin/bash
# 生成物 7：libgit2 静态库 -> build/git-{device,simulator}/libgit2.a
# 依据：原版 Dylix scripts/build_git.py（CMake 交叉编译 Vendor/libgit2，
#       与原版 build.py 的链接口径一致：build/git-<platform>/libgit2.a）。
# 工程侧已登记 GIT2_LIB 设置并加入主 target 的 OTHER_LDFLAGS
# （与 CLASSDUMP_LIB 同一模式），本脚本只负责把库编出来。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

python3 scripts/build_git.py --platform device
python3 scripts/build_git.py --platform simulator

for p in device simulator; do
    test -f "build/git-$p/libgit2.a" && echo "OK   build/git-$p/libgit2.a" || { echo "MISS build/git-$p/libgit2.a"; exit 1; }
done
