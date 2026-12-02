# Mac 生成物清单（首次构建前置）

本树在 Linux 上组装，下列产物是 macOS 二进制/归档，源码树里没有实体，**首次在 Mac 上构建前必须按本清单补齐**。命令只录源码实证（树内 `README.md` 构建步骤、`scripts/` 里脚本自身的 docstring/参数、脚本头注释）；查不到生成方式的如实标「待 Mac 侧确认」，不编造。

一键入口：`./scripts/mac/generate-all.sh`（逐项调用 `scripts/mac/` 下的分项脚本，最后打印核对表）。FFmpeg/Rclone 一项是人工步，总入口只做检查与提示。

---

## 1. 编译工具链 xcframework ×5 → `Vendor/`

| 产物 | 落位 |
|---|---|
| clang.xcframework / ios_system.xcframework / libLLVM.xcframework / lld.xcframework / perl.xcframework | `Vendor/` 根下 |

- 来源：Dylix GitHub Release 资产 `Dylix-toolchain-v1.tar.gz`（82,238,091 字节），URL 与 SHA-256 锁定在 `scripts/dependencies.lock.json`（asset.url = `https://github.com/yangokok886/dylix/releases/download/v1.0.3-open-source-build134/Dylix-toolchain-v1.tar.gz`，sha256 = `8fd21764e9988d54bb24e356cfbd3093bac6c66825fd073ee9d38360bec9d6b4`）。这是下载校验安装，不是本地编译，脚本自己校验每个文件的 SHA-256。
- 命令：`python3 scripts/fetch_toolchain.py`（已下载过可用 `--archive <路径>` 离线安装）。分项脚本：`scripts/mac/01-toolchain.sh`。
- 完成判据：脚本打印 `Done.`，且 `Vendor/` 下 5 个 xcframework 齐全。

## 2. Alpine rootfs 包 → `Resources/alpine-rootfs-3.21.0.zip`

- 来源：树内已随包的输入 `DylixResources/iSH/alpine-minirootfs-3.21.0-aarch64.tar.gz`（SHA-256 pin `f31202c4070c4ef7de9e157e1bd01cb4da3a2150035d74ea5372c5e86f1efac1`，脚本内置校验，缺失时只打印官方下载地址、不会自行抓未校验的包）；打包用的 fakefsify 由脚本从 `Vendor/iSH` 现场构建。
- 前置（脚本头注释原文）：`brew install meson ninja libarchive zip`。
- 命令：`./scripts/prepare_dylix_rootfs.sh`（可带 `clean`）。分项脚本：`scripts/mac/02-rootfs.sh`。
- 完成判据：`Resources/alpine-rootfs-3.21.0.zip` 存在；zip 内为 `alpine-rootfs/` 前缀且含 `.dylix-rootfs-v1` 标记（内容 = 输入 tarball 的 SHA，RootfsManager 安装时回读校验）。Alpine 3.22 不需要预生成 zip（设备端下载导入），不在此列。

## 3. iSH 头文件 → `build/ish/include/`（已生成，重生成一条命令）

- 产物：`build/ish/include/ish/ish.h`（umbrella 头）+ 64 个头文件。**当前已生成在树内**，bridging header 靠它解析；`build/` 被清掉后重跑即可恢复。
- 命令：`python3 scripts/build_ish.py --headers-only`（脚本 docstring 明示此模式不需要编译器）。分项脚本：`scripts/mac/03-ish-headers.sh`。

## 4. iSH 静态库 → `build/ish/<platform>/`

- 产物：`libish.a`、`libish_emu.a`、`libfakefs.a`、`libish_rootfs.a`、`manifest.json`，device 与 simulator 各一份（`build/ish/device/`、`build/ish/simulator/`）。
- 命令：`python3 scripts/build_ish.py --platform device` 与 `python3 scripts/build_ish.py --platform simulator`（用法见脚本 argparse）。分项脚本：`scripts/mac/04-ish-libs.sh`。
- 前置（脚本实现实证）：macOS + Xcode（脚本用 `xcrun` 取 SDK 与 clang）、meson 与 ninja 在 PATH、环境变量 `DYLIX_LLD` 指向 LLVM 的 ld.lld（缺了脚本会直接报错退出）。
- **待 Mac 侧确认**：pbxproj 有两处配置仍按上游 OpenMinis 口径以 `ISH_LIBS_DIR = $(SRCROOT)/../../deps/libs` 链接 `libish_aot.a`（树外路径、且产物名与本脚本的输出对不上）。哪个 target 实际取用这条、AOT 变体从何而来，本清单不猜，Mac 上首次构建时按报错定位确认。

## 5. FFmpeg / Rclone xcframework ×8 → `Vendor/FFmpeg/`（人工步，待 Mac 侧确认细节）

pbxproj 具名引用的就是这 8 个，全部落 `Vendor/FFmpeg/`（该目录现在是空目录，产物落位后自然填充）：

`FFmpeg.xcframework`、`libavcodec.xcframework`、`libavformat.xcframework`、`libavutil.xcframework`、`libavfilter.xcframework`、`libswresample.xcframework`、`libswscale.xcframework`、`Rclone.xcframework`

- 生成命令（树内 `README.md` §4「B 路方案」原文，未在 Linux 验证）：`./deps/build_lame.sh` 与 `./deps/build_ffmpeg.sh`（真机 + `--simulator` 各跑一次），产物放 `Vendor/FFmpeg/`；`./deps/build_rclone_ios.sh`（需 Go 工具链），产物同样放 `Vendor/FFmpeg/`；FFmpeg 源码 6.1.2 须另行获取。
- **待 Mac 侧确认**：本树**没有 `deps/` 目录**——上述三个脚本在上游 OpenMinis 仓库的 `deps/` 下（同目录还有 `lame-3.100/` 源码与 `ffmpeg-patch/`），未 vendored 进本树，在本树内无法直接执行。是整目录拷入 `deps/` 再跑、还是在上游检出里构建后拷产物，Mac 上定。
- 完成判据：8 个目录齐全，且各含 `ios-arm64` 切片（pbxproj 的头搜索路径按 `ios-arm64` 写死）。缺这一步主 target 链接 FFmpeg 时会失败。
- 计数说明：外界有「9 个 xcframework」的说法，实测 pbxproj 的 PBXFileReference 具名引用只有这 8 个；多出的一个是把文件类型串 `lastKnownFileType = wrapper.xcframework` 误计成产物名，树内无此引用。

## 6. REipa 静态库 → `build/classdump-<platform>/libtweakforge_classdump.a`

- 来源：树内 `Vendor/REipa/` 的 Rust crate `tweakforge-classdump`（crate-type = staticlib），源码齐全，缺的只是编译产物（头文件导出的进程内引擎靠它链接）。
- 前置（`DylixFeatures/Reverse/REIPA_BUILD.md` 原文）：rustup + stable 工具链，并装 Apple target std：`rustup target add aarch64-apple-ios x86_64-apple-ios aarch64-apple-darwin`。
- 命令：`python3 scripts/build_classdump.py`（默认 `--platform device`；模拟器用 `--platform simulator`）。脚本自带增量判断（产物比全部 .rs/Cargo 输入新就直接复用）。分项脚本：`scripts/mac/05-classdump.sh`。
- 完成判据：`build/classdump-device/libtweakforge_classdump.a` 存在（模拟器构建另需 `build/classdump-simulator/` 一份）。
- **登记待办（留待汇总处理，本清单未动 pbxproj）**：pbxproj 目前只有桥接头 `tweakforge_classdump.h` 的文件引用，没有这个 .a 的引用。生成后须按 `DylixFeatures/Reverse/REIPA_BUILD.md` 的接线口径，把 `build/classdump-device/libtweakforge_classdump.a` 登记进主 target 的 Link Binary With Libraries（模拟器配置对应 simulator 版），否则头文件导出在链接期缺符号。

## 7. Dylix.debug.dylib（构建期生成，无需预跑）

- 产物：`Dylix.app/Dylix.debug.dylib`（DylixTests 的 `@testable import Dylix` 靠它取符号）。
- 生成方式：主 target 已有 Run Script phase `Build Dylix.debug.dylib`（Sources 之后，把刚编出的 .o 重链接为该 dylib，G-10 接线），Xcode 构建时自动产出，**不需要预跑任何脚本**。
- 注意：该 phase 从未在 Mac 上验证过，首次构建后确认 .app 内确有此文件、DylixTests 能链接，再算闭环。

---

## 附 A：已在树内、可重生成（非首次构建前置）

| 产物 | 现状 | 重生成 |
|---|---|---|
| guest 用 ldid | `DylixResources/iSH/GuestTools/ldid`（276,608 字节，含源码包与 ldid.json pin）在树 | `python3 scripts/build_guest_ldid.py`（需 macOS clang++ 与 `DYLIX_LLD`；重建后跑 `fetch_ish_packages.py` 刷新离线包） |
| developer-tools.tar / reverse-tools.tar | `DylixResources/iSH/` 在树 | `python3 scripts/fetch_ish_packages.py` / `python3 scripts/fetch_reverse_tools.py` |
| 工具分层清单 tiers.json | `default_mount/usr/local/lib/dylix/tiers.json` 在树 | `python3 scripts/prepare_dylix_tiers.py`（读 DylixResources 的 pin 重生成） |
| DownloadResources.json 的 pin | `DylixResources/DownloadResources.json` 在树 | `python3 scripts/prepare_download_resources.py` |

## 附 B：不在本清单范围

- FLEXPlugin 1.0.4 成品（`DylixResources/FLEXPlugin/` 的 dylib + deb）已在树内，本清单不动它。
- iOS 16.4 SDK 在 `DylixResources/` 已随包；iOS 26 SDK 是设备端按需下载项（DownloadResources.json），不是 Mac 生成物。
- Xcode 构建本身的中间产物（.app/.o/DerivedData 等）不算生成物缺口，不列。

## 附 C：FIX9（2026-12-01，Archive 19 链接阶段后补）

- **第 7 项 libgit2**：`scripts/mac/07-git2.sh` → `build/git-{device,simulator}/libgit2.a`
  （原版 `scripts/build_git.py` 已原样移入本树）。工程已按 CLASSDUMP_LIB 同一模式登记
  `GIT2_LIB` 设置并加入主 target 的 OTHER_LDFLAGS。此前清单漏列此项，Archive 19 的
  全部 git_* 未定义符号源于此。
- **第 4 项 iSH 库口径修正**：Mac 工程的 ISH_LIBS_DIR 已由构建侧改为
  `$(SRCROOT)/build/ish/<platform>`（与本清单产物落位一致），OTHER_LDFLAGS 取
  `-lish_emu -lish -lfakefs -lish_rootfs`。另：`scripts/build_ish.py` 的 meson 参数
  已由 `-Djit=false` 改为 `-Djit=true`——基底 ISHKernel 的 applyAOJIT 需要
  jit_control/jit_crash_sync/jit_describe，关 jit 的库链不上（Archive 19 的
  3 个 jit_* 符号）。改后须重跑第 4 项再生四库。


## 8. 内置 iOS 16.4 SDK bundle → `build/sdk-bundle/`

| 产物 | 落位 |
|---|---|
| SDK.zip | `build/sdk-bundle/SDK.zip`（缓存源：`build/embedded-SDK.zip`） |
| SDKResource.plist | `build/sdk-bundle/SDKResource.plist` |
| SDK26Resource.plist | `build/sdk-bundle/SDK26Resource.plist` |

- 来源：`DylixResources/SDK/`。打包前检查 `SDKSettings.plist` 的 `Version` 必须为 `16.4`；ZIP 使用 DEFLATE，归档根直接对应 SDK 源目录，跳过 `.DS_Store`、`__MACOSX/` 和 `._*` 文件。缓存缺失或旧于源目录最新文件时重建。
- `SDKResource.plist` 记录版本 `16.4` 和实际 `SDK.zip` 字节的 SHA-256；`SDK26Resource.plist` 记录 `DownloadResources.json` 中锁定的 26.0 版本哈希。
- 命令：`scripts/mac/08-sdk.sh`；总入口：`scripts/mac/generate-all.sh` 第 8 步。
- 工程资源登记：主 App target 的 Resources 阶段，归档时落在 `Dylix.app` 根目录。
