# 编辑器 — 迁移说明（L4）

> 来源：Dylix v1.1.1（a5564965，Build255）。编辑器在 Dylix 里**没有独立文件**：本体全部在 `App/Studio.m`（1680 行）内，3-Tab 外壳（`TFStudioTabs`）归 L6。

## 核对结果：编辑器实现的真实文件

| 构件 | 真实位置（Dylix 原树） | 新位置 |
|---|---|---|
| 编辑器本体 `StudioEditor`（@interface 795–857，@implementation 858–1241） | `App/Studio.m` | `DylixFeatures/Editor/StudioEditor.m`（切片，见下表） |
| 行号 gutter `StudioGutter`（702–733） | `App/Studio.m` | 同上 |
| 诊断高亮 `StudioDiagnosticLayoutManager`（736–745） | `App/Studio.m` | 同上 |
| 编辑视图 `StudioCodeTextView`（749–777，TextKit 1 + 粘贴锚点） | `App/Studio.m` | 同上 |
| 语法高亮 `SyntaxTokens`（119–124）+ `RenderBuildLog`（125–130） | `App/Studio.m` | 同上 |
| 日志面板转场 `TMCLogPresentation/Animator/Transition`（132–164） | `App/Studio.m` | 同上 |
| 文本查看 `StudioText`（166–191）、值编辑 `StudioValueEditor`（193–203） | `App/Studio.m` | 同上 |
| 文件浏览 `StudioFiles`（532–578） | `App/Studio.m` | 同上 |
| 诊断列表 `StudioDiagnostics`（632–654） | `App/Studio.m` | 同上 |
| 行索引 `TMCLineIndex` | `App/ProjectSafety.h/.m` | `DylixFeatures/Editor/ProjectSafety.h/.m`（全文照搬） |
| 高亮引擎资源 | `Resources/Editor/` | 新树 `DylixResources/Editor/`（已在，与原树 `diff -rq` 一致） |
| SwiftUI 包装 | 无（新写） | `DylixFeatures/Editor/DylixEditorView.swift` |
| 公开头 | 无（新写，转录） | `DylixFeatures/Editor/StudioEditor.h` |

`StudioEditor.m` 的切片对照（每段前有来源行号横幅，内容一字未改）：

| 切片 | Studio.m 行 | 内容 |
|---|---|---|
| 1 | 86–101 | `TMCBlankKeyboardDismiss`、`ApplyTheme`、`RecordRecent`、`MarkSaved` |
| 2 | 102–130 | `LastSaved`、`DiagnosticOffset`、`SavedTimeLabel`、`SyntaxTokens`、`RenderBuildLog` |
| 3 | 132–164 | `TMCLogPresentation` / `TMCLogAnimator` / `TMCLogTransition` |
| 4 | 166–203 | `StudioText`、`StudioValueEditor` |
| 5 | 532–578 | `StudioFiles`（文件浏览） |
| 6 | 632–654 | `StudioDiagnostics` |
| 7 | 702–792 | `StudioGutter`、`StudioDiagnosticLayoutManager`、`StudioCodeTextView`、`UIViewController (TFAIWorkspaceActions)` 声明、`OpenLinuxProjectTerminal` |
| 8 | 795–1241 | `StudioEditor` |

**不属于编辑器本体、留在 `Studio.m` 归 L6 的**：`TFStudioTabs`（1491–1517，3-Tab 外壳）、`StudioHome`（1261–1433）、`StudioCreate`（1243–1259）、`StudioSettings` / `StudioAbout` / `StudioCrashTools` / `StudioRepairPreview`（580–630，不在切片内——注意它与 `StudioDiagnostics` 的修复预览有关，集成时若诊断跳转要它，需 L6 提供）、`TMCStudioEditorRegression` / `TMCStudioDiagnosticJumpRegression`（1569–1590，模拟器回归入口）、`TFStudioOpenReceivedProject` 等接收函数。`StudioBuildPreferences` / `StudioProjectSettings` / `StudioBuildResults` / `StudioOptimizationPicker` 已由收尾修补（2026-11-11）verbatim 拷入本目录（见依赖清单）。

## 保留的编辑体验（实现点）

- **行号**：`StudioGutter` 直接画在 `StudioCodeTextView` 的 `drawRect:` 里，与正文共用同一滚动坐标系；44pt 宽，数字右对齐，错误/警告行号前画红/橙圆点（`issues` 字典按行号映射 severity）。
- **高亮**：`SyntaxTokens` 用 `JavaScriptCore` 的 `JSContext` 跑 `highlight-11.11.1.min.js` + `tokenize.js`（bundle 内 `Editor/` 目录）；结果缓存 `NSCache`（8 MB 上限），按 `[language, text]` 做 key；编辑后 0.15 秒 debounce 触发 `highlight`，`syntaxRevision` 防止过期回调覆盖新文本；注释写明“Clang 列数按 UTF-8 字节，UITextView 位置按 UTF-16 单位”。
- **TextKit 1**：`StudioCodeTextView` 显式用 TextKit 1（避免 UITextView 在绘制时懒切换到 TextKit 2 导致行号几何错位）；多行粘贴时锚定插入点、等布局完成再恢复滚动偏移。
- **诊断**：`StudioDiagnosticLayoutManager` 只画背景高亮（黄色 30%），不改 attributed text、不触发布局重排；`DiagnosticOffset` 把（行，列）换算成偏移；诊断跳转走 `jumpRange` / `jumpRevision`。
- **文件浏览与编辑的接线**：`StudioFiles`（搜索、排序、只读模式、`selection` / `changed` 回调）→ `StudioEditor.openFile:`；`ProjectWorkspace.inc` 的 `showEditor` 把 Tab 切到编辑器（该 `.inc` 已由收尾修补 2026-11-11 原样拷入本目录，`StudioEditor.m` 顶部 `#include "ProjectWorkspace.inc"`，与原版 `Studio.m:793` 的包含方式同款）；终端入口 `OpenLinuxProjectTerminal`（切片内）按项目会话打开 iSH 终端。
- **保存**：编辑后 `dirty=YES`，经 `TMCWriteDocument` 写盘（`ProjectSafety.m`，带 expected-data 校验）+ `MarkSaved`（记 `.studio-state.json` 的 `lastSaved` 并通知 `TMCGitAutomation saved:`）；切回前台时 `recheckDisk`，磁盘变了且本地未改就重载并提示“已载入磁盘最新版本”。
- **其它**：符号快捷栏（⇥ { } ( ) ; " # 一键插入）、构建日志面板（`RenderBuildLog`，BUILD SUCCEEDED/FAILED 着色）、SDK 标签（`TMCSDKBuildSettings`）、字体跟随 `StudioFont` 偏好、主题跟随 `StudioTheme`。

## 资源接线

`SyntaxTokens` 从 `NSBundle.mainBundle.resourcePath + "/Editor/"` 读 `highlight-11.11.1.min.js` 与 `tokenize.js`。新树 `DylixResources/Editor/` 已有这 5 个文件（`SOURCE.json`、`chat-code.html`、`highlight-11.11.1.min.js`、`highlight-LICENSE`、`tokenize.js`），与 Dylix 原树 `Resources/Editor/` 逐字节一致（`diff -rq` 验证）。`SOURCE.json` 记录：highlight.js 11.11.1，BSD-3-Clause，SHA-256 `c4a399dd6f488bc97a3546e3476747b3e714c99c57b9473154c6fb8d259b9381`，集成方式“Native UITextView / JavaScriptCore. No code execution of user source.”——集成时须保证 `Editor/` 目录进 bundle 资源（`DylixResources/Editor` 目前未被 `Dylix.xcodeproj` 引用，见未完成项）。

## SwiftUI 包装

`DylixEditorView.swift`：`UIViewControllerRepresentable`，`root`（项目目录）+ 可选 `filename`（初始打开文件）；`makeUIViewController` 建 `StudioEditor` 并设 `root`/`filename`，`updateUIViewController` 只在 `root` 变化时推入，`filename` 变化时调 `openFile:`。编辑器自己的状态（已开标签页、草稿、自动保存）不由 Swift 侧管理。`StudioEditor.h` 里额外声明的 `openFile:` / `closeFile:` 在原实现中存在、原先无头文件声明，声明它们只为给 Swift 包装用，不改行为。

## 依赖清单（切片引用的外部符号，定义文件 → 负责 lane）

| 符号 | 定义处 | 状态 |
|---|---|---|
| `TMCLineIndex`、`TMCReadDraft`、`TMCWriteDocument`、`TMCCopyProject`、`TMCPruneBuildCaches` | `App/ProjectSafety.h/.m` | ✅ 已随本 lane 搬入 `Editor/` |
| `TMCGitLease`、`TMCGitPreferences`、`TMCGitService`、`TMCGitAutomation`、`TMCGitController` | `App/GitService.m` / `App/GitPreferences.h` / `App/GitAutomation.h` / `App/GitUI.h` | ✅ 已随本 lane 搬入 `Git/` |
| `Config`、`Child`、`ProjectName`、`Message`、`Label`、`Gold`、`Docs`、`Projects`、`JSONWrite`、`NameOK`、`ValidateProject` / `ValidateProjectOptions`、`FileColor`、`FileSymbol`、`ChangeProjectFile`、`OpenAISession`、`AssociateAISession`、`AIWorkspaceTool` | `App/Studio.m` 静态区 | ✅ 已修（2026-11-11 hoisting）：18 个 helper verbatim 抽入 `DylixCore/StudioHelpers.inc`，`StudioEditor.m` 顶部 `#include` 它；`Label` 等切片内已有的不在 `.inc` 内 |
| `TMCEnableTextLinks`、`TMCButtonConfiguration`、`TMCGlassEffect`、`TMCNavigationController`、`TMCRecordRebuildDiagnostics`、`TMCParseFixIts` | `DylixCore/LinkSupport.m`、`GlassSupport.m`、`CompatibilityRepair.m`（全局定义） | ✅ 已在树内（非 static helper）；`StudioEditor.m` 缺的 `#import` 已由收尾修补 2026-11-11 补齐（13 个头文件，见 `StudioEditor.m` 顶部） |
| `StudioProjectSettings`、`StudioBuildPreferences`、`StudioOptimizationPicker`、`StudioBuildResults` | `App/Studio.m` | ✅ 已修（2026-11-11 收尾修补）：四对 `.h/.m` verbatim 拷入本目录并编入主 target；`StudioProjectSettings` / `StudioBuildPreferences` 的直接依赖（6 个 Optimization 静态 helper + `ApplyTheme` / `Label` / `MarkSaved` 文件局部 static）一并抽入；唯一残留调用是 `StudioBuildPreferences.m:86` 的 `TFAIISHToolsController`（原版 `TFAIISHHub.m:97`，未移植） |
| `StudioSettings`、`StudioHome`、`StudioCreate`、`StudioTrash`、`StudioTabs` | `App/Studio.m` | ⏳ L6 |
| `ProjectWorkspace.inc`（`showEditor`、`persistWorkspace` 等） | `App/ProjectWorkspace.inc` + `App/WorkspaceSplit.inc` | ✅ 已修（2026-11-11 收尾修补）：`ProjectWorkspace.inc` 原样拷入本目录，`StudioEditor.m` 顶部 `#include`；分屏（`WorkspaceSplit.inc`）仍在做，见 inventory §2.1 #1 |
| `TMCSDKBuildSettings` | `App/SDKResources.h/.m` | ⏳ SDK lane |
| `CompilerController` | `App/CompilerController.h` | ✅ 已修（2026-11-11 收尾修补）：类已改名 `DylixCompilerController`，`StudioEditor.h:15` / `:125`、`StudioEditor.m:392` / `:419` 4 处同步改名，`.m` 顶部补 `#import "DylixCompilerController.h"` |
| `TFAISessions`、`TFAIProjectID`、`TFAIProjectWorkspace`、`TFAIBuildQueue`、`TFAIRuntime`、`TFAICreateRuntime`、`TFAIConfigureChat`、`TFAIInternalProjects`、`TFAIInspectArtifact`、`TFAIResult`、`TFAISet*`、`TFAIISHTerminalControllerWithRoot` | `App/AI/…` | 部分已修（2026-11-11 收尾修补）：`TFAISessionHomeController`（`TFAISessionHome.m` 整文件拷入 `DylixAI/ObjC/UI/`）与 `TFAIProjectWorkspace` / `TFDetachWorkspaceEditor`（随 `ProjectWorkspace.inc`）已修；`TFAISetContextProvider` 与 `TFAIISHTerminalControllerWithRoot` 仅补了声明，实现仍缺；其余（`TFAIChat.m` 的 5 个函数 + `TFAIFlushOpenSession`、`TFAICreateRuntime`）无实现，见未完成第 1 条 |
| `TMCStudioEditorRegression` 等模拟器回归入口 | `App/Studio.m` 尾部 | ⏳ L6（`#if TARGET_OS_SIMULATOR`） |

## 未完成 / 需集成方做的事

1. **本文件仍不能单独编译**：static helper 缺口已由 hoisting 修补闭合（`DylixCore/StudioHelpers.inc`，18 个 helper，`StudioEditor.m` 顶部 `#include`；见 `~/workspace/research/rewrite-fix-hoisting-report.md`）；`CompilerController` 改名、`StudioEditor.m` 的 `#import` 缺口、`StudioBuildResults` / `StudioProjectSettings` / `StudioOptimizationPicker` / `StudioBuildPreferences`、`TFAISessionHomeController`、`TFAIProjectWorkspace` 已由收尾修补（2026-11-11，见 `~/workspace/research/rewrite-fix-closeout-report.md`）修掉。剩余缺口，集成时在 Mac 上处理：(a) AI lane 函数无实现——`TFAIChatController` / `TFAIConfigureChat` / `TFAISetContextProvider` / `TFAISetProjectContext` / `TFAISetSessionOpener` / `TFAIFlushOpenSession`（实现都在原版 `App/AI/UI/TFAIChat.m` 823 行内，依赖 `TFAIChat` 类 + `TFAIChatKey` / `TFAIActiveChats` / `TFAIOpenChats` / `AIPersistenceQueue`，均未移植，单抽函数编不过）、`TFAICreateRuntime`（直接依赖 `TFProjectAIRuntime` 类在 `App/AI/Core/AIRuntime.m:43-451`，约 400 行）、`TFAIISHTerminalControllerWithRoot`（`DylixTerminalPage` 在 `App/AI/Sandbox/TFAIISHTerminal.m` 155 行内，另需 `TFAIISHFilesController` / `TFAIISHEnvironmentController` / `TFAIISHToolsController` / `TFAIISHSettingsController`，分属 3 个未移植文件）；(b) `StudioBuildPreferences.m:86` 的 `TFAIISHToolsController` 1 处调用（原版 `TFAIISHHub.m:97`，依赖 `DXLinuxSettingsPage`，未移植；仅“前往安装工具”错误分支调用）。不要为求编译通过而改编辑逻辑。
2. **Xcode 工程未接线**：`Dylix.xcodeproj/project.pbxproj` 中 `DylixFeatures` / `DylixResources` 引用数为 0。`Editor/*.m` 需加入 app target，`DylixResources/Editor/` 需加入 Copy Bundle Resources，桥接头需加 `#import "StudioEditor.h"`（`DylixEditorView.swift` 才能看到 `StudioEditor`）。本机 Linux、无 Xcode，做不了也验证不了。
3. **没有编译验证**：本机无 Xcode，无法编译 iOS 应用。验收办法是文件清单核对 + 切片行号对照（上表），不是“编译通过”。
4. `StudioRepairPreview`（580–630）未搬入本 lane：它是诊断修复预览页，编辑器诊断跳转的 `selection` 回调指向它；若集成后诊断跳转缺页，找 L6 补。
