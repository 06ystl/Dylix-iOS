源码发布版本：**Dylix iOS 1.0.0**。此源码树已在 macOS/Xcode 环境完成 Archive 验证；新环境构建前仍须按下文生成并检查本机依赖。

# Dylix（重写版）

## 这是什么

在 **Dylix iOS 底座**上重建的 **Dylix v1.1.1（commit a5564965，Build255）**：原生 iOS 插件开发工作台——进程内 Clang/LLD 编译 dylib/deb、Logos/Theos、双 SDK（16.4/26.0）、三种打包形态、REipa + radare2 逆向、libgit2 Git、iSH 终端、73 工具 AI 运行时、人设（Persona）。

- 源码树：27,422 个文件，683 MB（实测，2026-11-11 接线后；验收时 35,438 文件 / 714 MB 为含目录与软链接的口径，B 路删重后 683 MB）。
- 原版对照：`~/workspace/research/dylix-v1.1.1`（a5564965，38,322 个文件，770 MB）；Dylix 对照：`~/workspace/research/openminis`（1a71df0f）。
- 许可证：GPL-3.0。`LICENSE.Dylix` 与 `LICENSE.OpenMinis` 目前是同一份 GPL-3.0 文本（md5 相同），未区分各自版权声明。

## 发布源码说明

- 主 App 的 Marketing Version 为 **1.0.0**。
- Xcode 编译产物、缓存和本机生成文件已由 `.gitignore` 排除。
- `DylixResources/SDK/` 中的 iOS SDK 不随公开源码仓库分发；本地构建时需从已授权的 Xcode 安装中准备 iOS 16.4 SDK 到该目录，再运行 `scripts/mac/generate-all.sh`。脚本会校验 SDK 版本并生成 app 所需资源。

## 工程

`Dylix.xcodeproj`（原 `Minis.xcodeproj` 改名）。7 个 target，签名已关：

| Target | Bundle ID | 部署目标 | 说明 |
|---|---|---|---|
| Dylix | com.dylix.app | iOS 16.0 / Swift 5.0 | 主 App，入口 `DylixApp.swift`（`@main`，:231 进 `DylixRootTabView`） |
| DylixShare | com.dylix.app.ShareExtension | iOS 16.0 | 分享扩展（Dylix Swift 版） |
| DylixFileProvider | com.dylix.app.FileProvider | iOS 16.0 | File Provider 扩展 |
| DylixTests | com.dylix.DylixTests | iOS 16.0 / Swift 5.0 | 427 个测试文件（322 个 Standalone）；部署目标已由接线统一为 16.0（G-14） |
| DylixTestHost | com.dylix.DylixTestHost | iOS 16.0 | 测试宿主 |
| TFTaskActivity | com.dylix.app.TFTaskActivity | iOS 16.2 / Swift 5.0 | LiveActivity 共享 framework（仅 `TFTaskActivity.swift`；2026-11-11 接线新建，G-7） |
| DylixLiveActivity | com.dylix.app.LiveActivity | iOS 16.2 / Swift 5.0 | LiveActivity Widget 扩展（仅 `TFActivityWidget.swift`；2026-11-11 接线新建，G-7） |

- 全部 16 个 build configuration 均为 `CODE_SIGNING_ALLOWED = NO`，可直接编出未签名 IPA（或在 Xcode 里改回签名）。
- Bridging header：`DylixApp-Bridging-Header.h`（116 行，2026-11-11 接线后含 `DylixCore.h`、`Studio.h`、`StorageSpace.h`、`CompatibilityRepair.h`、18 个 AI 头、`TFAISubtasks.h`、`TFAIToolAvailability.h`、`TFAIBuildCheckpoint.h`、`TFScreenAwake.h`、`DXResourceStore.h`、`TFAILiveActivity.h`）。
- Schemes：`Dylix.xcscheme`、`DylixUnitTests.xcscheme`（xcshareddata）。
- 主 `Info.plist` 在 `$(SRCROOT)/Info.plist`（存在）；其余配置用 `GENERATE_INFOPLIST_FILE = YES`（DylixLiveActivity 例外，用手写 `DylixFeatures/LiveActivity/DylixLiveActivity-Info.plist`）。
- 工程完整性（实测，2026-11-11 接线后）：965 个 PBXFileReference，全部可解析，876 个解析后存在、7 个为 SDK 系统库、82 个悬空（见 MIGRATION.md §四 G-8：55 个 iSH framework 组引用 + 8 个待生成的 xcframework + 17 个构建产物 + 2 个生成文件 + rootfs zip 1 个）。7 个 PBXFileSystemSynchronizedRootGroup（`Agent/MessageList/CollectionViewMessageListV3`、`Views/ContentView`、`Views/Chat/AIChatView`、`Views/Chat/Markdown`、`iSH/Terminal`、`DylixTests`、`DylixTestHost`）均存在。磁盘源码未覆盖：除 `DylixResources/`、`Vendor/`、`Plugins/`（SDK/第三方/插件本体，本就不编译）外为 0。

## 仓库结构

| 目录 | 内容（实测） |
|---|---|
| `DylixApp.swift`、`AppDelegate.swift`、`Info.plist`、`Assets.xcassets` | 主 App 入口与资源（顶层） |
| `Agent/` | Dylix AI 运行时；`Agent/Dylix/` 为新增的 73 工具定义与路由（7 个 Swift 文件） |
| `DylixAI/Persona/` | 人设 ObjC（`TFAIPersona.h/.m`，与原版字节相同）+ `PersonaBridge.swift` |
| `DylixCore/` | 编译引擎拆分（28 个文件：`DylixCompilerEngine.h/.m`、`DylixCompilerController.h/.m`、`DylibSignature.h`（仅头文件）、`TheosMakefile.h/.m` 等） |
| `DylixFeatures/` | Editor / Git / Reverse / FLEX / ShareExtension / LiveActivity / Data（76 个源码文件） |
| `DylixResources/` | 打包进 App 的资源：SDK（16.4 唯一随包拷贝，8,795 文件，222 MB）、ClangInclude、Perl（45 MB，1,410 文件）、logos（含 `logos/bin/logos.pl`）、iSH（含 rootfs tarball）、FLEXPlugin（1.0.4 dylib + deb）、RemoteWeb（112 文件）、DownloadResources.json |
| `Vendor/` | iSH（1,861 文件，25 MB，含 Dylix 内核补丁，见 `Vendor/iSH/DYLIX-PATCHES.md`）、REipa（51 文件）、ReverseTools（18 MB，r2ghidra/radare2）、libgit2（61 MB）、cppjieba、MBProgressHUD 等 |
| `iSH/` | 终端与 rootfs 的新 Swift 层（RootCatalog、ToolTiers、ToolBatch、ProjectImport、SkillView、ISHEnvironment、ISHRemote 等） |
| `Views/` | 全部 SwiftUI 界面；`Views/DylixRootTabView.swift` 等 16 个 Dylix 新视图 |
| `DylixTests/`、`DylixTestHost/` | 测试 |
| `scripts/` | 构建/校验脚本（14 个文件，见下） |
| `AOJITRestore/`、`default_mount` | AOJIT 恢复包 |

## 构建步骤（Mac，首次构建按顺序做）

前置：macOS + Xcode（全部 target 部署目标 iOS 16.0，两个 LiveActivity target 例外为 16.2；见 MIGRATION.md §四 G-14）、Python 3、Homebrew（`meson ninja libarchive zip`，rootfs 步骤需要）。

### 1. 拉取工具链（仓库里没有，必须先跑）

```sh
cd ~/workspace/dylix-new
python3 scripts/fetch_toolchain.py
ls Vendor/   # 应出现 clang.xcframework lld.xcframework libLLVM.xcframework
```

工具链不在仓库内（`dependencies.lock.json` 在 `scripts/`，指向外部 82,238,091 字节 tarball）。不跑这一步，编译链根本起不来。

### 2. 生成 rootfs 包（仓库里没有，必须先跑）

```sh
./scripts/prepare_dylix_rootfs.sh
ls Resources/alpine-rootfs-3.21.0.zip   # 工程引用的文件，由此生成
```

输入是已随包的 `DylixResources/iSH/alpine-minirootfs-3.21.0-aarch64.tar.gz`（SHA-256 已 pin：`f31202c4…efac1`）。3.22 不需要预生成 zip，由设备端下载导入。

### 3. 先修两个已知的脚本路径问题（否则第 4 步直接失败）

`scripts/build.py` 的 `Resources/` 路径问题已于 2026-11-11 由 B 路修完（`RESOURCES = ROOT / 'DylixResources'`，干跑验证见 `~/workspace/research/lane-fix-b-report.md` §G-9）：

- `build.py:74-78`：16.4 SDK 改为 `DylixResources/SDK`（重复拷贝 `DylixSDKs/iPhoneOS16.4.sdk` 已删）。
- `build.py:108` 附近：`Resources/iSH` 改为 `DylixResources/iSH`。

修法二选一：改 `build.py` 里的 `ROOT / 'Resources' / ...` 为 `ROOT / 'DylixResources' / ...`，或在顶层建 `Resources/SDK`、`Resources/iSH` 软链接指向 `DylixResources/` 下的对应目录。`build_ish.py`、`build_sdk.py` 同样 0 处提到 `DylixResources`，一并核对。

### 4. 准备外部框架（工程引用、树里没有）

- iSH 构建产物 `../../build/frameworks/*.framework`（57 个引用，2026-11-11 接线复核为 55 个 fileRef，实际解析缺失数 55）：**组内引用、0 个在任何 build phase，不阻塞构建**；生产脚本未核实（最可能来自空的 `deps/ish` 子模块构建），引用已保留，删前须先核实。
- FFmpeg / Rclone：`Vendor/FFmpeg/*.xcframework`（8 个引用，已由接线改到树内路径；**文件尚未生成**，`Vendor/FFmpeg/` 为空目录）。准备命令（B 路方案，未在 Linux 上验证）：
  - `./deps/build_lame.sh` 与 `./deps/build_ffmpeg.sh`（真机 + `--simulator` 各跑一次），产物放 `Vendor/FFmpeg/`；
  - `./deps/build_rclone_ios.sh`（需 Go 工具链），产物同样放 `Vendor/FFmpeg/`；
  - FFmpeg 源码 6.1.2 须另行获取。未跑完这一步之前，主 target 链接 FFmpeg 时会失败。
- `shared/bashism/*.json`（2 个引用）：已于 2026-11-11 由接线改到树内路径（文件在 `shared/bashism/`，存在）。

### 5. 打开工程，处理已知缺口（见 MIGRATION.md）

```sh
open Dylix.xcodeproj
```

选 **Dylix** scheme 构建。接线四路（A/B/C/接线，2026-11-11）已修完：

1. **113 个新文件已编入工程**（DylixCore 28、DylixFeatures 77、DylixAI Persona 3 + ObjC 124、Agent/Dylix 8、iSH/DylixSDK26Installer.swift；另 3 个零散文件），bridging header 已含 `DylixCore.h` 等；HEADER_SEARCH_PATHS 已配（每 target 36 条）。
2. **18 个 AI ObjC 头文件已补齐**（A 路从原版原样拷入 `DylixAI/ObjC/`，124 文件）+ `DXResourceStore.h/.m` 已补（G-4）。
3. **SDK 26.0 安装已接线**：`DylixSDK26Installer.swift` 已编入主 target；26.0 的 43 MB 裁剪 zip（`DownloadResources.json`，`sdk26-3671d08c…def7.zip`，43,195,711 字节）由 `DylixPinnedResourceStore`（`iSH/DylixToolTiers.swift:288`）下载校验。`isSDKInstalled("16.4")` 已按捆绑形态修正（查 `SDK.zip`，不再查已删的 `DylixSDKs/`）。
4. ~~**`TFAIBuildCheckpoint` / `TFScreenAwake` 仍无实现**（见 MIGRATION.md §四 G-3，链接风险未消除）；`TMCStudioResumeBuild` 与 `TFAIInternalProjects` 只有声明（见 G-2 备注）。~~已处理（2026-11-11 最后一轮清理）：G-3 是接线报告写错——四文件与原版 `cmp` 相同，实现早已在树内；`TMCStudioResumeBuild` 与 `TFAIInternalProjects` 已修——新建 `DylixCore/StudioProjects.m`，verbatim 抽取并编入主 target（另见 G-2 备注；`StudioEditor.m` 自身 static helper 缺口已由 2026-11-11 hoisting 修补闭合，见 MIGRATION.md §四；收尾修补同日又修掉 `CompilerController` 改名、`StudioEditor.m` 的 `#import` 缺口、`StudioBuildResults` / `StudioProjectSettings` 及 AI lane 2 个函数，见收尾报告 `~/workspace/research/rewrite-fix-closeout-report.md`）。
5. **Dylix.debug.dylib 已有生产步骤**：主 target 新增 Run Script phase "Build Dylix.debug.dylib"（Sources 之后），构建时把刚编出的 `.o` 重链接为 `Dylix.app/Dylix.debug.dylib`（G-10，Mac 上未验证）。
6. **LiveActivity 双 target 已建**：`TFTaskActivity`（framework）+ `DylixLiveActivity`（Widget 扩展），主 target 已 Embed 两者（G-7）。

首次构建前仍须先跑：`scripts/fetch_toolchain.py`（工具链）、`scripts/prepare_dylix_rootfs.sh`（rootfs zip）、FFmpeg/Rclone xcframework 生成（第 4 步），以及 `python3 scripts/build_ish.py --headers-only`（生成 `build/ish/include/ish/ish.h`，bridging header 靠它解析；无编译器也能跑，完整 `build_ish.py` 构建也会顺带生成）。其余缺口见 `MIGRATION.md` §四（G-1…G-16 修补状态）。**不要先改业务代码，先把上述前置生成跑完再构建。**

### 6. 构建与验证

```sh
# Xcode 里选 Dylix scheme，设备选真机或模拟器，Product > Build。
# 编译链冒烟验证（Mac 上逐项执行，标准见 DylixCore/VERIFICATION.md）：
python3 scripts/verify_dylixcore.py   # 静态核对，Linux 上已通过 14/14
```

`DylixCore/VERIFICATION.md` 列出了危险 1（进程内 Clang/LLD）与危险 5（签名 + 页哈希 + 三形态）的逐项验收步骤：三种形态各打一包、坏签名产物须被删、工具链下载校验等。**在 Mac 上执行前，不要把任何一项标为通过。**

## SDK 26.0（可选下载）说明

- 16.4 随包内置（`DylixResources/SDK`，构建时由 `build.py` 打包为 `SDK.zip`），离线可用；26.0 不再随包。
- 26.0 裁剪版 zip：43,195,711 字节，SHA-256 `3671d08c6cc54298517126494b38dab4829fd8235ba240ba913d74a17f71def7`，清单在 `DylixResources/DownloadResources.json`（`sdk26`，另有 `developer-tools` 142,069,760 字节、`reverse-tools` 30,576,640 字节）。
- 完整宿主版 26.0（275 MB / 11,815 文件）仍在 Dylix 原仓库 `LocalSDKs/iPhoneOS26.0.sdk`，不进 app 包；如需离线使用完整版，按 `build.py` 默认路径放到树外 `SDKDownloads/iOS-SDKs-26/iPhoneOS26.0.sdk`（或设 `DYLIX_SDK_26_0` 环境变量）。
- **裁剪清单未核实**：首次用裁剪版 26.0 构建前，须按迁移清单 §3 危险 3 的方法做文件级 diff。

## iSH 子模块状态

本树**没有** `deps/` 目录，也没有 `deps/ish` 空子模块问题。iSH 是完整 vendored 拷贝（`Vendor/iSH`，1,861 文件，25 MB），含 Dylix 内核补丁（`fs/mount.c`、`kernel/fs.c` 等，见 `Vendor/iSH/DYLIX-PATCHES.md`）。rootfs 双版本：3.21 内置（SHA `f31202c4…efac1`）、3.22 下载（SHA `74eaa1f8…fd5`），见 `iSH/DylixRootCatalog.swift`。

## 已知限制（摘要，完整版见 MIGRATION.md §四）

1. **未在 Xcode 验证**：本机 Linux 无 Xcode/macOS；所有结论均为文件级核对。首次 Mac 构建前须先跑前置生成（工具链、rootfs zip、FFmpeg/Rclone xcframework），再按 `DylixCore/VERIFICATION.md` 做编译链冒烟验证。
2. ~~113 个新文件未编入工程，18 个 AI 头文件缺失，SDK 26.0 安装未接线~~（已于 2026-11-11 由 A/B/C/接线四路修完，见 MIGRATION.md §四；仍无 Xcode 验证）。
3. **品牌残留（深层）**：pbxproj 内已 0 处 `Minis`；全树（除 `DylixResources/`、`Vendor/`、`default_mount/`）仍有 2,819 处 `minis`（374 文件），主要是 `minisXxx` 标识符（`minisAppGroupRoot` 等目录键）、`OpenMinis#NNN` / `Minis#NNN` 上游 issue 引用注释、`/var/minis` guest 路径、壳内 CLI 名、CloudKit zone——须 guest+host 联合改名，不要机械替换。
4. ~~**SDK 16.4 在树里有两份完整拷贝**（`DylixSDKs/` 与 `DylixResources/SDK/`，各约 222 MB），需确认哪份被构建使用、删掉另一份。~~已处理（2026-11-11，B 路，G-11 选 (b)）：两份字节相同，`DylixSDKs/iPhoneOS16.4.sdk` 已删，仅保留构建用的 `DylixResources/SDK`；详见 `~/workspace/research/lane-fix-b-report.md` §G-11。
5. ~~**部署目标不一致**：主 target iOS 16.0 / Swift 5.0，DylixTests 为 iOS 26.2。是否统一升到 26.2 / Swift 6.0 尚未决定。~~已处理（2026-11-11，接线，G-14）：DylixTests 两处 26.2 → 16.0，全树统一 iOS 16.0 / Swift 5.0，仅两个 LiveActivity target 例外用 16.2 / 5.0。是否升级到 26.2 / Swift 6.0 仍由用户决定。
6. 凭据无法迁移：Keychain 键名与原版不同，首次使用须重新输入 API Key / 重新登录。
7. ~~`Dylix.debug.dylib` 生成机制未核实。~~已处理（2026-11-11，接线，G-10）：主 target 新增 Run Script phase "Build Dylix.debug.dylib"，构建时重链接 `.o` 生成；Mac 上未验证。测试 runner `scripts/ios-unit-tests.sh` 已于最后一轮清理原样搬入（含 `scripts/ios-unit-tests/` 下 `static_check.py` / `data_guard.py` / allowlist），但仍带 OpenMinis 常量，须在 Mac 上按 Dylix 适配后才能跑。
8. **待生成产物**：8 个 FFmpeg/Rclone xcframework（`Vendor/FFmpeg/` 为空，准备命令见上 §4）、rootfs zip（跑 `scripts/prepare_dylix_rootfs.sh`）、工具链（跑 `scripts/fetch_toolchain.py`）。
9. ~~**仍缺实现（链接风险）**：`TFAIBuildCheckpoint` / `TFScreenAwake`（G-3）、`TMCStudioResumeBuild` 与 `TFAIInternalProjects`（定义只在原版 `Studio.m` 内，G-2 备注）；`DylixEditorView` 与 `DylixPersona` 各有两个同名 Swift 类型，`DylixFeatures/Editor/DylixEditorView.swift` 与 `DylixAI/Persona/PersonaBridge.swift` 已暂缓编译、待改名决定（G-1 备注）。~~已处理（2026-11-11 最后一轮清理）：G-3 是接线报告写错（实现早已在树内）；`TMCStudioResumeBuild` / `TFAIInternalProjects` / `TFAIProjectID` 已 verbatim 抽入 `DylixCore/StudioProjects.m` 并编入主 target；`DylixEditorView` / `DylixPersona` 已改名（`StudioEditorRepresentable` / `DylixPersonaRecord`）并重新编入，主 target 顶层类型重复扫描 0。残留链接风险（hoisting 修补后）：AI lane 9 个函数无实现（`TFAIChatController` / `TFAIConfigureChat` / `TFAISetContextProvider` / `TFAISetProjectContext` / `TFAISetSessionOpener` / `TFAISessionHomeController` / `TFAICreateRuntime` / `TFAIISHTerminalControllerWithRoot` / `TFAIFlushOpenSession`）、`CompilerController` 改名遗留、`StudioEditor.m` 缺一批 `#import`；`StudioEditor.m` 自身 static helper 缺口已闭合（`DylixCore/StudioHelpers.inc`，18 个 helper，见 MIGRATION.md §四）。**收尾修补（2026-11-11）已修大半**：`CompilerController` 改名 4 处同步、`StudioEditor.m` 的 `#import` 缺口补齐、`StudioBuildResults` / `StudioProjectSettings` 及依赖的 `StudioOptimizationPicker` / `StudioBuildPreferences` 四对新文件拷入并编入主 target、AI lane 9 个函数修掉 2 个（`TFAISessionHomeController`、`TFDetachWorkspaceEditor` / `TFAIProjectWorkspace`）、旁支 3 项（`HelpArticle`、Git 测试 `.inc` ×3、`TFAI*Directory*` 5 个函数）全部修掉；余 7 个 AI lane 函数无实现（原因见收尾报告 `~/workspace/research/rewrite-fix-closeout-report.md` §六）。
10. ~~`ish/ish.h` 缺失：bridging header 早已 `#include "ish/ish.h"`，但新树与 OpenMinis 检出里都没有该文件（仅 `Vendor/iSH/fs/proc/ish.h`），须在 Mac 上核实。~~已处理（2026-11-11 最后一轮清理）：`scripts/build_ish.py` 新增 `install_headers()`（与 OpenMinis `deps/build_ish.sh` 同款生成，umbrella 头与原文 `diff` 相同），已生成到 `build/ish/include/ish/ish.h`（64 个头文件 + umbrella 头），HEADER_SEARCH_PATHS 主 target 已加 `$(SRCROOT)/build/ish/include`。`build/ish/include/` 是生成物，首次构建前跑 `python3 scripts/build_ish.py --headers-only` 即可（重）生成；Mac 上仍须验证 bridging header 实际能编过。

详见 `MIGRATION.md`（迁移对照 + 已知问题 G-1…G-16 修补状态 §四）与 `PROGRESS.md`（各 lane 完成情况与本次修补记录）。
