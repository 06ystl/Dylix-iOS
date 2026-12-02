#!/bin/bash
# 生成物 2：Resources/alpine-rootfs-3.21.0.zip
# 依据：scripts/prepare_dylix_rootfs.sh 头注释（前置 brew install meson ninja
#       libarchive zip；用法 ./scripts/prepare_dylix_rootfs.sh [clean]；
#       输入是树内已 pin SHA 的 DylixResources/iSH/alpine-minirootfs-3.21.0-aarch64.tar.gz）。
# 见 MAC-GENERATED.md 第 2 项。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

./scripts/prepare_dylix_rootfs.sh "$@"

ls -la Resources/alpine-rootfs-3.21.0.zip
echo "OK   Resources/alpine-rootfs-3.21.0.zip"
