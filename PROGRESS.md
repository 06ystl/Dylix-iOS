# 进度（Dylix 重写工程）

## 总览

- 任务：以 Dylix（commit 1a71df0f）为底座，重写 Dylix v1.1.1（commit a5564965，Build255），功能与 UI 不低于原版；交付完整源码 + 构建说明，用户拿到 Mac 上构建未签名 IPA。本机 Linux 无 Xcode/macOS，**不能产出 IPA，也不能验证编译通过**。
- 执行方式：2026-11-11 凌晨，1 名总协调 + 6 个并行 lane；约 7–8 小时工作量。
- 当前状态：6 个 lane 全部提交报告；总协调结束但**没有留下最终报告**；本次验收（2026-11-11）补写三份顶层文档（README.md、MIGRATION.md、本文件）与验收报告（`~/workspace/research/rewrite-acceptance.md`）。
- 交付物：`~/workspace/dylix-new/`（35,438 文件，714 MB，实测）。

## 各 lane 完成情况

### Lane 1 — 工程 / 底座（报告：`~/workspace/research/lane-1-report.md`，422 行）

- `Minis.xcodeproj` → `Dylix.xcodeproj`；5 个 target（Dylix / DylixShare / DylixFileProvider / DylixTests / DylixTestHost）；签名已关（全部配置 `CODE_SIGNING_ALLOWED = NO`）；部署目标主 target 16.0 / Swift 5.0（不是简报假设的 26.2 / Swift 6.0——升级决策待定，见 MIGRATION.md G-14）；DylixTests 为 26.2。
- 删除 AgentWidget / WebApp / Intents / UITests target 与引用；7 个 PBXFileSystemSynchronizedRootGroup。
- 指出：`DylixCore/`、`DylixFeatures/`、`DylixAI/`、`DylixResources/`、`DylixSDKs/`、`Vendor/`、`scripts/` 不在 pbxproj 里；Dylix ObjC ShareExtension（11 文件）与 LiveActivity（4 文件）只读保存、未编入任何 target；LiveActivity 新 target 未建（须在 Mac 上 Xcode 里建）；`Dylix.debug.dylib` 生成机制未核实；`DylixShareSheet.swift` 悬空引用（后由 lane 5 修掉）。
- 验收复核：5 target、bundle id、签名关、bridging header、Info.plist、entitlements 全部属实；pbxproj 解析 698 引用、609 存在（见验收报告）。“DylixCore 等目录不在 pbxproj”属实（grep 0 命中）。

### Lane 2 — AI 层 + 工具重组（报告：`~/workspace/research/lane-2-report.md`，437 行）

- 73 工具定义表 `Agent/Dylix/DylixToolDefinitions.swift`（1,337 行）+ 路由 `DylixToolRouter.swift` + 懒加载 `DylixLazyTools.swift` + `DylixObjCToolBackend.swift` + `DylixSubtasks.swift` + `DylixUsageMapping.swift` + `DylixSessionBinding.swift` + `VendorMapping.md`（11 厂商；kimi ≠ kimiCode，Moonshot `api.moonshot.cn`）。
- Persona：`TFAIPersona.h/.m` 原样复制 + 新 `PersonaBridge.swift`（约 200 行）。已接线进 `makeAgentTools()` 与 `executeSingleToolUse`（dispatch hook + user_ask 确认审批）。
- 自报缺口：18 个 ObjC 头文件缺失（后端编不过）；`DylixSubtaskChildExecutor` 缺失；app 层未设置 session binding / context factory；审批粒度丢失（confirm = 执行整个计划）；reasoning / providerTotal / 请求级用量聚合未映射；`TFAIContainsSecret` 无调用点；停滞熔断（`stagnantCalls >= 6/12`）未移植；凭据无法迁移（须重输 Key / 重登录）。
- 验收复核：73 个工具名属实（`name: "` 计数 73，含 `search_tools` / `agent_memory_append` / `subtask_task`）；`TFAIPersona.h/.m` 与原版字节相同（`cmp` 通过）；18 个头文件缺失属实（各 0 命中，仅 `TFAIClassDumpExecution.h` 与 `DXFlexBridge.h` 在树里）；7 个 `Agent/Dylix` 文件均未编入 pbxproj（属实）。

### Lane 3 — 编译核心拆分（报告：`~/workspace/research/lane-3-report.md`，225 行）

- `DylixCore/`（28 文件）：`DylixCompilerEngine.h/.m`（由 `scripts/extract_compiler_from_main.py` 从 main.m 机械抽取）、`DylixCompilerController.h/.m`（薄 UI 壳）、`DylixCompiler.swift` 包装、`DylixCore.h` umbrella，另有 TheosMakefile / DebPackage / SDKResources / DylibSignature（仅头文件，70 行）/ PackageLinking / OutputNaming / ArchiveImport / RuntimeDiagnostics / SymbolProcessing.inc / LinkSupport / GlassSupport（多为原样复制）。
- 自报缺口：`DXResourceStore.h` 缺失（SDK 26.0 可选下载路径无法链接；16.4 不受影响）；`TFAIBuildCheckpoint` / `TFScreenAwake` 缺失（声明在 `DylixCore/DylixCompilerDependencies.h`，无实现）；DylixCore 未接入 Xcode 工程与 bridging header；sdk26 裁剪清单未核实；`Studio.m` 3 处旧 `CompilerController` 调用点未改名。
- 验收复核：28 文件属实；`scripts/verify_dylixcore.py` 复跑 **14/14 PASS**（文件齐全、18 个原样复制字节相同、签名检查 2 处、坏签名删产物、无 TODO/stub、引擎不 import UIKit）；`DXResourceStore.h` 缺失属实（`SDKResources.m` 仍 `#import "DXResourceStore.h"`）；`TFAIBuildCheckpoint` / `TFScreenAwake` 只有声明属实（`DylixCompilerDependencies.h` 自述）；DylibSignature 仅头文件属实。

### Lane 4 — Editor / Git / Reverse / FLEX / Data（报告：`~/workspace/research/lane-4-report.md`，127 行）

- `DylixFeatures/Editor/`（`StudioEditor.m` 799 行，verbatim 切片 + 新头文件；ProjectSafety 复制；`DylixEditorView.swift` 包装）、`Git/`（GitService/GitAutomation/GitUI/GitDiffView/GitHubRepositories/GitPATGuide/GitPreferences/TFAIGitConflicts 复制；libgit2 1.9.7 在 `Vendor/libgit2/`，61 MB）、`Reverse/`（REipa 51 文件复制——与 `Vendor/REipa/` 重复，须删其一；TFAIClassDump 文件；新 `tweakforge_classdump.h`）、`FLEX/`（DXFlexBridge 等复制；FLEX 本体 `Plugins/FLEX/` 674 文件未搬；1.0.4 二进制在 `DylixResources/FLEXPlugin/`）、`Data/`（DXBackup/DXAppUpdate/TFAISessionArchive/TFAIDirectoryRegistry 复制）。
- 自报缺口：完全无 Xcode 接线；编辑器不能独立编译（~20 个 `Studio.m` 静态辅助缺失）；FLEX 聊天文件无 FLEX 本体头文件不能编译；`TFAIDirectoryPickerDiagnostics.h/.m` 未搬；Data 启动接线（`DXBackupApplyPending` main.m:883、`DXAppUpdateOnLaunch` main.m:975）未做；`StudioRepairPreview` 未搬；60 个原样复制文件 SHA-256 校验 0 不匹配。
- 验收复核：各目录文件数属实（Editor 6、Git 17、Reverse 58、FLEX 26、Data 19）；`Plugins/FLEX/` 不存在属实；`TFAIDirectoryPickerDiagnostics.*` 与 `StudioRepairPreview*` 全树无此文件属实；REipa 两份 51 文件 `diff -rq` 无差异属实；libgit2 61 MB 属实；76 个 DylixFeatures 源码文件均未编入 pbxproj 属实。

### Lane 5 — iSH 终端合并（报告：`~/workspace/research/lane-5-report.md`，167 行）

- 决策：用 Dylix 已打补丁的 `Vendor/iSH` 全树（1,861 文件，25 MB，`Vendor/iSH/DYLIX-PATCHES.md`）；Build255 内核 delta（`fs/mount.c` 线程本地缓存移除、`fchmodat2` 系统调用 452）。新 Swift 文件 7 个（RootCatalog、ToolTiers、ToolBatch、ProjectImport、SkillView、ISHEnvironment、ISHRemote）+ 3 个新 Rootfs 视图；改了 RootfsManager / DylixFsRouter / ISHExecutionCoordinator / 终端 / 镜像视图。
- 自报缺口：sdk26 安装未接线（明确报错，待 SDK lane）；远程执行 executor 为 nil；`/skills` guest 挂载未接线（须运行时注册）；`scripts/build.py:108` 要求 `ROOT/Resources/iSH`，实际在 `DylixResources/iSH`；`Resources/alpine-rootfs-3.21.0.zip` 不存在（须先跑 `scripts/prepare_dylix_rootfs.sh`）；116 个磁盘文件未编入 pbxproj；用户可见 "Dylix" 字样未动（587 处）。
- 另做：pbxproj 对齐（主 target Sources 加 26 文件、修 `DylixShareSheet.swift`→`MinisShareSheet.swift` 命名、alpine-rootfs.zip 路径、删悬空 `RootfsPatch.bundle` 引用；悬空引用 70→68、未引用磁盘文件 143→116）；约 200 文件改名修复；Linux Swift 6.1.2 独立测试。
- 验收复核：`Vendor/iSH` 1,861 文件 / 25 MB 属实（lane 报告 1,860，差 1）；rootfs 双版本 SHA 属实（3.21 `f31202c4…efac1`、3.22 `74eaa1f8…fd5`，见 `iSH/DylixRootCatalog.swift`）；`DylixShareSheet.swift` 悬空已修掉属实（现为 `MinisShareSheet.swift`，存在）；未引用磁盘文件 116 属实（复算：113 个 Dylix 新文件 + 3 个零散文件）；`scripts/build.py` 的 `Resources/iSH` 路径问题属实；`alpine-rootfs-3.21.0.zip` 不存在属实（但 `DylixResources/iSH/alpine-minirootfs-3.21.0-aarch64.tar.gz` 在，prepare 脚本存在）；"Dylix" 复算为 568 个文件、1,785 处（与 lane 5 的 587 处口径不同，以本次实测为准）。

### Lane 6 — UI 重做（报告：`~/workspace/research/lane-6-report.md`，147 行）

- 16 个新 Swift 文件，5,205 行：`DylixTheme.swift`（金色 dark `#EDC485` / light `#6E4F21`）、`DylixRootTabView.swift`（3 tab：项目 / AI 会话 / 设置）、`Views/Projects/`（ProjectStore、ProjectList、Workspace、Editor、BuildLog、BuildPreferences、ProjectSettings）、`Views/Settings/`（Settings、PersonaStore/List、AnswerSettings、OptimizationPicker、About、BridgePendingView 含 13 个待办项）。入口已切（`DylixApp.swift:231` 进 `DylixRootTabView`，`:762` displayName "Dylix"）；逐页对照 `Studio.m`（1,680 行）与 `TFAIPersonaUI.m`（170 行）：标题/文案/左滑操作/回收站 7 天清理/建项目校验/人设卡片/置顶排序/设置 6 组 19 行均已复现；AppIcon 换成 Dylix 黑金 `[·]`（18 张图）；仅保留 en / zh-Hans / zh-Hant 三种 locale。
- 自报缺口：未编译；语法高亮（highlight.js 桥）未做；构建执行走桥页面（待编译 lane）；chat→editor 诊断跳转入口存在但 AIChatView 无文件引用回调；AI Tab 的 tab bar 始终可见；`TFWorkspaceSplit` 未复现为 NavigationSplitView；项目终端 cwd 绑定归 L5；导入/分享 ZIP 归归档 lane；Git/远程/ClassDump/崩溃/更新为桥接入口；人设预览开发者层为空（需 `TFAIPersonaRecordRequest`）；DylixResources bundle 归属未确认；本地化缺口见 `~/workspace/research/lane-6-localization-gaps.md`（Dylix 术语缺失于 xcstrings；104 条 "Dylix" 英文串须按含义改写）。
- 验收复核：`DylixApp.swift:79 @main`、`:231 DylixRootTabView()`、`:762 displayName "Dylix"` 属实；`Views/DylixRootTabView.swift` 等新视图文件在 pbxproj 里有引用属实（但 DylixCore/DylixFeatures/DylixAI/Agent/Dylix 不在工程内，见 G-1）。

## 总协调收尾状态

- 总协调已结束，**没有留下最终报告**；6 份 lane 报告在 `~/workspace/research/lane-{1..6}-report.md`。
- 本次验收补齐：`~/workspace/dylix-new/README.md`、`MIGRATION.md`、本文件，以及验收报告 `~/workspace/research/rewrite-acceptance.md`。
- 未做的事：没有在 Mac/Xcode 上构建验证；没有修改任何源码/工程文件（验收只写文档）。

## 本次验收结论（2026-11-11，文件级核对）

**通过的项：**

- 树完整：35,438 文件 / 714 MB；5 target、bundle id、签名关、bridging header 路径、Info.plist、entitlements 均符合预期。
- Android 残留：0（无 `.kt`、无 `src/android`、无 AgentWidget/WebApp/Intents）。
- 入口：`DylixApp.swift`（`@main`，进 `DylixRootTabView`）、`AppDelegate.swift` 均在；Persona 与原版字节相同；73 个工具名已数过；DylixCore 静态校验 14/14 PASS（复跑）。
- 关键资源都在：SDK 16.4 两份、Perl 1,410 文件、logos.pl、rootfs tarball（SHA 已 pin）、FLEX 1.0.4 二进制、libgit2、ReverseTools、REipa、DownloadResources.json（三项 SHA 均在）。
- 悬空引用从 lane 5 的 70 降到本次实测的 82——口径不同：本次 82 含 14 个构建产物与 2 个生成文件（构建后才有），真正缺内容的是 bashism 2 个文件与 rootfs zip 1 个，其余为须由脚本生成/获取的产物。

**缺口（16 项，详见 MIGRATION.md G-1…G-16）：** 最严重的四项是 G-1（113 个新文件未编入工程）、G-2（AI 后端缺 18 个 ObjC 头）、G-4（`DXResourceStore.h` 缺失）、G-9（`build.py` 两处路径未适配新布局）。其余为 sdk26 安装未接线、LiveActivity 无 target、REipa 与 SDK 16.4 重复拷贝、部署目标不一致、品牌残留等。

**未核实（须在 Mac 上验证）：** 能否编译通过、能否链接、三种形态打包、签名与页哈希、rootfs 安装、iSH 内核补丁行为、AI 工具逐个执行、懒加载与审批行为、FLEX 注入、子任务委派。`DylixCore/VERIFICATION.md` 列出了逐项验收步骤与通过标准。

## 剩余工作（按顺序）

1. **接线（Mac，Xcode）**：把 DylixCore / DylixFeatures / DylixAI / Agent/Dylix 的 113 个文件加入 Dylix target；bridging header 加入 `DylixCore.h` 等；补 18 个 AI 头文件及其实现（或改写后端）；补 `DXResourceStore`（或改用 `DylixPinnedResourceStore`）；补 `TFAIBuildCheckpoint` / `TFScreenAwake` 实现；接 `installSDK26`。
2. **修脚本**：`build.py` 的 `Resources/SDK` 与 `Resources/iSH` 路径改到 `DylixResources/`（或建软链接）；核实 `build_ish.py` / `build_sdk.py`。
3. **跑前置生成**：`scripts/fetch_toolchain.py`（工具链）、`scripts/prepare_dylix_rootfs.sh`（rootfs zip）、iSH 框架与 FFmpeg/Rclone xcframework 准备。
4. **首次构建**：选 Dylix scheme 构建；按 `DylixCore/VERIFICATION.md` 做编译链冒烟验证；三种形态各打一包。
5. **清理**：删 REipa 与 SDK 16.4 的重复拷贝其一；决定 LiveActivity target 是否新建、分享扩展留 Swift 还是 ObjC 版；决定部署目标是否统一升 26.2 / Swift 6.0；按含义改写 "Dylix" 品牌残留。
6. **行为验证**：73 工具逐个执行、懒加载、审批、子任务、FLEX、rootfs 双版本切换、远程工作台（P2）。

## 修补记录（2026-11-11，A/B/C/接线四路）

验收后四路修补并行/接力，全部针对 G-1…G-16。完整报告：`~/workspace/research/rewrite-fix-report.md`；各路报告：`~/workspace/research/lane-fix-{a,b,c}-report.md`。

### A 路 — AI ObjC 后端补齐（报告：`~/workspace/research/lane-fix-a-report.md`）

- 从原版原样拷入 18 个 AI ObjC 头及全部实现到 `DylixAI/ObjC/`（124 文件，17 个子目录）；`DXResourceStore.h/.m` 补入 `DylixAI/ObjC/Resources/`（G-4）。
- 给出 bridging header 清单（18 AI 头 + `TFAISubtasks.h`、`TFAIToolAvailability.h` 等）与 HEADER_SEARCH_PATHS 清单；G-16 接线点：`AIChatViewModel.init()` 末尾调 `installDefaultExecutor()`。

### B 路 — 构建脚本与重复拷贝（报告：`~/workspace/research/lane-fix-b-report.md`）

- `scripts/build.py` 路径适配新布局（G-9：`RESOURCES = ROOT / 'DylixResources'`，干跑验证通过）。
- bashism 定位到 `shared/bashism/`；xcframework 方案定为产物放 `Vendor/FFmpeg/`（G-8，未生成）。
- G-10 结论：两树里没有任何机制产出 `Dylix.debug.dylib`（未解决，留给接线）。
- G-11 方案 (b)：`DylixSDKs/iPhoneOS16.4.sdk` 已删，仅保留 `DylixResources/SDK`。
- G-12：`DylixFeatures/Reverse/REipa/` 重复拷贝已删；`Plugins/FLEX/` 已拷入。

### C 路 — LiveActivity、G-14、G-15（报告：`~/workspace/research/lane-fix-c-report.md`）

- LiveActivity 双 target 规格（G-7：framework `TFTaskActivity` + Widget `DylixLiveActivity`，部署目标 16.2 / Swift 5.0）与 G-14 改动表（DylixTests 26.2 → 16.0）。
- G-5 新文件 `iSH/DylixSDK26Installer.swift`；G-15 清单：12 个文件待改名 + 11 处临时回滚 + 深层残留分类（`/var/minis` guest 路径、壳内 CLI 名、CloudKit zone、OpenMinis# issue 引用等）。

### 接线（最后一路）— 工程编入与复验（报告：`~/workspace/research/rewrite-fix-report.md`）

- pbxproj 全部由脚本改（`/tmp/fix_pbx.py`、`/tmp/fix_sdk26.py`，改前备份 `/tmp/pbxproj.bak`）：30 个新组、264 个新 fileRef、113 个主 target 新 build file；新建 TFTaskActivity 与 DylixLiveActivity 两个 target（主 target 已 Embed 两者）；bridging header 116 行；HEADER_SEARCH_PATHS 每 target 36 条。
- 跨界依赖：原版 `DylixCore/Studio.h`、`StorageSpace.h/.m`、`CompatibilityRepair.h/.m` 原样拷入（`cmp` 通过）；`TMCStudioResumeBuild` 与 `TFAIInternalProjects` 只有声明（定义嵌在原版 `Studio.m` 内），未伪造实现。
- G-10 方案 (b)：主 target 新增 Run Script phase "Build Dylix.debug.dylib"（Sources 之后），构建时重链接 `.o` 生成；DylixTests 已加对 Dylix target 的依赖。Mac 上未验证。
- G-15：12 个文件改名完成、11 处回滚反向改回、pbxproj 内 `Minis` 0 处；全树仍有 2,819 处 `minis`（374 文件，深层残留，未强行改）。
- 复验：pbxproj 全量解析 965 filerefs（876 存在、82 悬空，构成：55 iSH 组引用 + 8 xcframework + 17 构建产物 + 2 生成文件 + rootfs zip 1 个）；磁盘源码未覆盖（除 `DylixResources/`、`Vendor/`、`Plugins/` 外）为 0；`scripts/verify_dylixcore.py` 14/14 PASS；15 处抽查通过；7 个 target 配置核对通过。
- 仍未修：G-3（`TFAIBuildCheckpoint` / `TFScreenAwake` 无实现）、G-6（`DylibSignature` 无 `.m`）、G-13（`TFAIDirectoryPickerDiagnostics` / `StudioRepairPreview` 缺失）、G-16 凭据迁移；`DylixEditorView` / `DylixPersona` 同名冲突待改名决定；8 个 xcframework、rootfs zip、工具链待在 Mac 上生成；无 Xcode 编译验证。

## 最后一轮清理（2026-11-11，复核纠正 + (a)–(e)）

完整报告：`~/workspace/research/rewrite-fix-final-report.md`；接线报告勘误同步写进 `~/workspace/research/rewrite-fix-report.md` 与 `MIGRATION.md` §四。

- **接线报告三处写错，已纠正**：G-3（`TFAIBuildCheckpoint` / `TFScreenAwake` 四文件与原版 `cmp` 相同，pbxproj 12 处引用）、G-6（`DylibSignature` 实现即头文件内 static 函数，无需 `.m`）、G-13（`TFAIDirectoryPickerDiagnostics.h/.m` 与原版 `cmp` 相同；`StudioRepairPreview` 在 `StudioEditor.m:813（hoisting 前 :810）`）；G-16 执行器实现存在（`DylixDefaultSubtaskExecutor.swift` 309 行，接线已在 `AIChatViewModel.init()` 末尾调 `installDefaultExecutor()`），只剩凭据迁移与行为未验证。
- **(a) 同名冲突**：`DylixFeatures/Editor/DylixEditorView.swift` 的 `struct DylixEditorView` → `StudioEditorRepresentable`；`DylixAI/Persona/PersonaBridge.swift` 的 `struct DylixPersona` → `DylixPersonaRecord`（只改文件内 3 处引用）；另发现接线漏掉的第三处 `DylixShareSheet` 重复（`Views/Chat/DylixShareSheet.swift:15` vs `Views/Projects/DylixEditorView.swift:661`），后者 → `DylixMultiItemShareSheet`，两处调用点同步改名。三文件均已编入主 target Sources；主 target 顶层类型重复扫描（506 文件）0。
- **(b) 链接缺口**：新建 `DylixCore/StudioProjects.m`（已编入主 target），verbatim 抽取 `TFAIInternalProjects`（`Studio.m:1435-1446`）、`TMCStudioResumeBuild`（`Studio.m:1680`）、`TFAIProjectID`（`AIRuntime.m:453-461`，新树此前只有声明）及 7 行 static helper，逐行 diff 校验通过；`[editor build]` 核实已在 `StudioEditor.m:761（hoisting 前 :758）`（与原版 `Studio.m:1201` 字节相同）。残留的 `StudioEditor.m` 自身 static helper 缺口已由 hoisting 修补修掉（见下“hoisting 修补”一节）。
- **(c) `ish/ish.h`**：`scripts/build_ish.py` 新增 `install_headers()`（与 OpenMinis `deps/build_ish.sh` 同款生成），已生成 `build/ish/include/ish/ish.h`（umbrella 头与 heredoc 原文 `diff` 相同，64 个头文件；除 `GUEST_X86` 保护的 `emu/float80.h` 外全部 `#include` 可解析）；HEADER_SEARCH_PATHS 主 target Debug/Release 各加 `$(SRCROOT)/build/ish/include`。首次构建前跑 `python3 scripts/build_ish.py --headers-only`。
- **(d) `CompatibilityRules` 资源**：`DylixResources/CompatibilityRules` 已作为 folder 引用进主 target Resources phase（`CompatibilityRepair.m` 按 `inDirectory:@"CompatibilityRules"` 找它）。
- **(e) `scripts/ios-unit-tests.sh`**：原样搬入（含 `scripts/ios-unit-tests/` 下 `static_check.py` / `data_guard.py` / allowlist）；仍带 OpenMinis 常量，须在 Mac 上按 Dylix 适配。
- **复验**：pbxproj 全量解析 966 filerefs / 877 存在 / 82 悬空（构成不变，+2 fileRef）；`scripts/verify_dylixcore.py` 14/14 PASS；括号平衡 0/0/0；1,874 个对象 ID 唯一。改前备份 `/tmp/pbxproj.before-final-cleanup`，脚本 `/tmp/fix_final.py`。
- **仍未修**（收尾修补 2026-11-11 后更新）：`DylixFeatures/ShareExtension/` ObjC `.m` 不编译；AI lane 余 7 个函数无实现（`TFAIChat.m` 的 `TFAIChatController` / `TFAIConfigureChat` / `TFAISetContextProvider` / `TFAISetProjectContext` / `TFAISetSessionOpener` / `TFAIFlushOpenSession`、`TFAICreateRuntime`、`TFAIISHTerminalControllerWithRoot`；`TFAISessionHomeController` 与 `TFDetachWorkspaceEditor` / `TFAIProjectWorkspace` 已修）与 `StudioBuildPreferences.m:86` 的 `TFAIISHToolsController` 1 处调用；G-16 凭据迁移与子任务行为未验证；G-15 深层 `minis` 残留；8 个 xcframework、rootfs zip、工具链待生成；`ios-unit-tests.sh` 待 Dylix 适配；无 Xcode 编译验证。`CompilerController` 改名遗留、`StudioEditor.m` 的 `#import` 缺口、`StudioBuildResults` / `StudioProjectSettings` 已由收尾修补修掉。

## hoisting 修补（2026-11-11，`StudioEditor.m` static helper 缺口）

完整报告：`~/workspace/research/rewrite-fix-hoisting-report.md`。

- 新建 `DylixCore/StudioHelpers.inc`（101 行从原版 `App/Studio.m` verbatim 抽取，18 个 helper：`Gold` :51、`Docs` :52、`Projects` :53、`Config` :54、`NameOK` :55/:81、`Child` :56/:82、`ValidateProjectOptions` :57-78、`ValidateProject` :79、`JSONWrite` :80、`ControlName` :83、`ProjectName` :84、`Message` :85、`FileColor` :456-465、`FileSymbol` :466-471、`ChangeProjectFile` :514-530、`AIWorkspaceTool` :1448-1463、`OpenAISession` :1474-1483、`AssociateAISession` :1484-1489；唯一新增行是 `MarkSaved` 前向声明），`StudioEditor.m` 顶部加 `#include "StudioHelpers.inc"`（849 → 852 行，切片原文未动）；18/18 逐项复核有定义且与切片零重复定义；`StudioProjects.m` 未改。`StudioHelpers.inc` 已加 fileRef（`3F25175542394EDFD9C6A68C`，DylixCore 组内 `SymbolProcessing.inc` 之后，无 build file）。
- 同类扫描：`DylixFeatures/` + `DylixCore/` 其余 51 个 `.m` 无同类 static helper 缺口；旁支发现 3 处（`HelpArticle.h/.m` 未移植；`GitUI.m` 的两个测试 `.inc` 未拷入；`TFAI*Directory*` 5 个函数声明在、无实现）已由收尾修补全部修掉（见下“收尾修补”一节）。
- 复验：`scripts/verify_dylixcore.py` 14/14 PASS；pbxproj 967 filerefs / 878 存在 / 82 悬空（+1 fileRef，悬空不变）。

## 收尾修补（2026-11-11，hoisting 报告 §五第 1–4 项，最后一轮）

完整报告：`~/workspace/research/rewrite-fix-closeout-report.md`。

- **改名同步**：`StudioEditor.h:15`（`@class`）、`:125`（属性类型）、`StudioEditor.m:392`（属性）、`:419`（`[CompilerController new]`）4 处改为 `DylixCompilerController`；另 `.m:10` 注释与新增 `#import "DylixCompilerController.h"`（原先 `.m` 无此 import）。
- **`StudioEditor.m` 补 import**：13 个头文件（`AIContracts.h`、`AIV2Contracts.h`、`TFAIBuildCache.h`、`TFAIArtifactInspection.h`、`GlassSupport.h`、`LinkSupport.h`、`SDKResources.h`、`CompatibilityRepair.h`、`RuntimeDiagnostics.h`、`GitPreferences.h`、`GitAutomation.h`、`GitUI.h`、`GitService.h`）逐个核实存在后补齐；另补 `StudioBuildResults.h` / `StudioProjectSettings.h`。
- **旁支 3 项全修**：`HelpArticle.h/.m` 原样拷入 `DylixFeatures/Git/`（`cmp` 通过）；Git 测试 `.inc` ×3 拷入新建的 `DylixFeatures/tests/`（另含 `GitLiveRegression.inc`，原版靠 `GitUI.m:296` 的 `#include` 链接）；`TFAI*Directory*` 5 个函数——原版 `TFAIDirectoryAccess.m` 97 行整文件拷入 `DylixAI/ObjC/Attachments/`。
- **AI lane 9 个函数修掉 2 个**：`TFAISessionHomeController`（`TFAISessionHome.m` 61 行整文件拷入，仅第 1 行 import 改为 bare；另修 `TFAISessionArchiveUI.m:1` 同款失效 import）与 `TFDetachWorkspaceEditor` / `TFAIProjectWorkspace`（`ProjectWorkspace.inc` 拷入并由 `StudioEditor.m` `#include`）；另补声明 `TFAISetContextProvider`、`TFAIISHTerminal.h`（仅声明）。修不了的 7 个函数（`TFAIChat.m` 5 个 + `TFAIFlushOpenSession`、`TFAICreateRuntime`、`TFAIISHTerminalControllerWithRoot`）已写清原因——依赖的类/文件均未移植，单抽函数编不过。
- **Studio 类 4 对新文件**：`StudioBuildResults`（`Studio.m:473-478` / `:479-511` + `BuildDate` :472）、`StudioProjectSettings`（`:656-665` / `:666-698`）、`StudioOptimizationPicker`（`:345-352` / `:353-381`）、`StudioBuildPreferences`（`:207-220` / `:221-301`），verbatim 拷入 `DylixFeatures/Editor/` 并编入主 target；另抽 6 个 Optimization 静态 helper（`:339-344`），`ApplyTheme` / `Label` / `MarkSaved` 按文件局部 static 各抄一份（`TMCBlankKeyboardDismiss` 只声明、不重复实现）。唯一残留调用：`StudioBuildPreferences.m:86` 的 `TFAIISHToolsController`（原版 `TFAIISHHub.m:97`，未移植）。
- **复验**：`scripts/verify_dylixcore.py` 14/14 PASS；pbxproj 全量解析 984 filerefs / 895 存在 / 82 悬空（+17 fileRef，悬空不变）；声明—定义—调用点三方核对 97/97（脚本 `/tmp/verify_closeout.py`）；新文件括号平衡 0/0/0。改前备份 `/tmp/pbxproj.before-closeout`，脚本 `/tmp/closeout_build.py` + `/tmp/fix_closeout_pbx.py`。
