#!/bin/bash
# 生成物 1：编译工具链 xcframework ×5 -> Vendor/
# 依据：scripts/fetch_toolchain.py 自身用法（--archive 可离线安装）；
#       URL/SHA-256 锁定在 scripts/dependencies.lock.json，脚本逐文件校验。
# 见 MAC-GENERATED.md 第 1 项。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

python3 scripts/fetch_toolchain.py "$@"

echo "--- Vendor/ 工具链核对 ---"
for fw in clang ios_system libLLVM lld perl; do
    if [ -d "Vendor/$fw.xcframework" ]; then
        echo "OK   Vendor/$fw.xcframework"
    else
        echo "MISS Vendor/$fw.xcframework"
        exit 1
    fi
done
