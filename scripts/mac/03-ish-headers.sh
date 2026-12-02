#!/bin/bash
# 生成物 3：iSH 头文件 -> build/ish/include/（已在树内，此为重生成）
# 依据：scripts/build_ish.py 的 --headers-only 模式（脚本 docstring 明示
#       不需要编译器）；产物 ish/ish.h + 64 个头文件，bridging header 靠它解析。
# 见 MAC-GENERATED.md 第 3 项。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

python3 scripts/build_ish.py --headers-only

test -f build/ish/include/ish/ish.h
echo "OK   build/ish/include/ish/ish.h"
