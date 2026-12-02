# FLEX — 接线说明（Dylix 侧，1.0.4）

> 来源：Dylix v1.1.1（a5564965，Build255）。只搬 Dylix 侧接线；FLEX 本体（`Plugins/FLEX/` 674 文件、~480,247 行，Capstone 生成 `.inc` 为主）**不搬**。

## 二进制产物位置（1.0.4）

新树 `DylixResources/FLEXPlugin/`（已在，Build255 后唯一版本；旧 1.0.1 dylib、1.0.1/1.0.2 deb 已删）：

| 文件 | SHA-256（`manifest.json`） |
|---|---|
| `FLEX++-1.0.4-arm64-rootless.dylib` | `54be3409a129b8d1d5d2b8930fcb946502ceb4378780d9c24ac7e9323757fba2` |
| `com.pxx917144686.flex_1.0.4_iphoneos-arm64.deb` | `0c7634e351c764a6e51e9013b3f730fec72cfdac2ab8f3bca0937960ffc0a839` |
| `manifest.json` | `{"version": "1.0.4", "build": 255, ...}` |

## 注入方式（未改，原样保留）

- deb：rootless，Theos 打包（`THEOS_PACKAGE_SCHEME = rootless`，安装前缀 `/var/jb`），安装路径 `/Library/MobileSubstrate/DynamicLibraries`，包名 `com.pxx917144686.flex`，依赖 `firmware (>= 9.0), mobilesubstrate`，`iphoneos-arm64`。
- dylib：独立插件文件，供需要单独插件文件的工作流使用。
- Dylix 不自动注入目标 App：`DXFlexPluginInfo` 的分享页只分享 deb/dylib，文案明确“Dylix 不会因分享安装包而自动注入目标 App”。
- 连接：仅 LAN / 私有 IPv4 与本机 HTTP（Build220 起移除互联网中继与 VPN overlay）；`FLEXDylixConnection` 做 HTTP 往返，诊断信息不含授权码、token、Cookie、会话正文。

## 搬入本目录的文件（Dylix 侧接线，全部 verbatim）

| 新位置 | 原位置 | 内容 |
|---|---|---|
| `FLEX/DXFlexBridge.h/.m` | `App/Remote/DXFlexBridge.*` | Dylix 主 app 内 FLEX 现场报告桥：`publish/bindSession/contextForSession/hasLiveAgentForSession/nextForDevice/reply/enqueueForSession/revokeDevice`。报告 64 KB 上限、快照 900 秒过期、心跳 5 秒、命令队列 ≤ 8、超时 gesture 类 120 秒 / 其它 20 秒、参数 ≤ 16 KB、返回 ≤ 256 KB（`sandbox_read` 例外 4 MiB） |
| `FLEX/DXFlexPluginInfo.h/.m` | `App/Remote/DXFlexPluginInfo.*` | “FLEX 插件”页：读 `FLEXPlugin/manifest.json` 显示版本、能力、分享 deb/dylib（`UIActivityViewController`） |
| `FLEX/FLEXManager+ThreeFingerTap.h/.m` | `Plugins/FLEX/FLEXManager+ThreeFingerTap.*` | 唤出手势（见下） |
| `FLEX/FLEXDylixChatViewController.h/.m` | `Plugins/FLEX/FLEXDylixChatViewController.*` | 注入目标 App 内的 Dylix AI 聊天页（见“thinking level”） |
| `FLEX/FLEXDylixConnection.h/.m` | `Plugins/FLEX/FLEXDylixConnection.*` | 目标 App → Dylix 的 HTTP 连接 + 诊断 |
| `FLEX/FLEXDylixAddress.h/.m`、`FLEXDylixMarkdown.h/.m`、`FLEXDylixPreferences.h/.m`、`FLEXDylixRuntime.h/.m`、`FLEXDylixStatusWindow.h/.m`、`FLEXDylixTouchDriver.h/.m` | `Plugins/FLEX/FLEXDylix*` | 聊天页的支撑文件：地址选择、Markdown 渲染、偏好存储（Keychain 在 Preferences 里）、运行时工具执行、状态悬浮球、触摸投递驱动 |
| `FLEX/BUILD-DYLIX.md`、`FLEX/Makefile`、`FLEX/control` | `Plugins/FLEX/…` | 构建说明 + Theos 打包定义（版本 1.0.4，`PACKAGE_IDENTIFIER = com.pxx917144686.flex`） |

## 三指手势（Build255 新行为，已搬）

`FLEXManager+ThreeFingerTap.m`（Build255 相对 Build225 改 75 行，`git diff 3ce60422 a5564965` 已核）：

- **三指与四指长按 0.5 秒都能唤出 FLEX**（原来只有三指）。两个独立的 `UILongPressGestureRecognizer`（`numberOfTouchesRequired` 3 / 4，`minimumPressDuration = 0.5`，`cancelsTouchesInView = NO`，`delaysTouchesBegan/Ended = NO`）。
- `FLEXActivationGestureDelegate`：两个 FLEX 手势之间互斥（一次按压只触发一次 toggle），但与宿主/第三方手势共存（`shouldRecognizeSimultaneously…` 除对方外一律 YES）。
- 触发：`[[FLEXManager sharedManager] toggleExplorer]`（`UIGestureRecognizerStateBegan` 时）。
- 文案同步：`DXFlexPluginInfo.m` Build255 把简介改为“三指或四指长按 0.5 秒唤出 FLEX”。
- 测试：Dylix 原树 `tests/FlexActivationGesturesRun.py`（测试用注入器支持四指，不改生产 AI 手势上限）。

## Thinking level 遵守（Build255 新行为，已搬）

问题背景：FLEX 原来不遵守会话 thinking level。Build255 的修复分两端，**Dylix 主 app 端在 `App/AI/Providers/TFAIProtocol.m`（AI lane，不在本目录）**，FLEX 插件端在本目录：

- `TFAIProtocol.m`：推理线协议扩展，新增 wire kind `reasoning`、`thinking_budget`、`chat_template_kwargs`、`anthropic_budget`、`anthropic_adaptive`、`gemini_budget`、`gemini_level`；level 增加 `none`；`TFApplyThinking` 按 wire 把档位写进请求体；`TFAIThinkingConfiguration` 给出每模型的可用档位（`efforts`）。
- `FLEXDylixChatViewController.m`（Build255 改 23 行）：
  - 新增属性 `reasoningEffort` / `reasoningOptions`。
  - 选模型后：`reasoningOptions = connection[@"efforts"]`；换模型时 `reasoningEffort` 重置为 `@"auto"`（`applyModelSelection:` 里 `changed` 才重置）；切项目 / 重新打开会话时两者都清 nil。
  - 选完模型立即弹“深度思考”菜单（`chooseReasoningForConnection:`）：只列当前模型支持的档位；少于 2 个档位时提示“此模型未提供可调思考档位，将使用模型默认设置”；选择后下次发送生效。
  - 发送时：若 `reasoningEffort` 非空，`ai_send` 参数里带 `reasoningEffort`；**未在 FLEX 选择时不带该参数，沿用 Dylix 会话设置**（`BUILD-DYLIX.md` 原文：“按服务器支持档位选择深度思考，发送 reasoningEffort；未选择时沿用同模型会话的实际设置。需要 Dylix Build255 或更新版本。”）。
- 档位来源：`ai_connections` 接口返回的每连接 `efforts` 列表（Dylix 主 app 提供，FLEX 只消费）。

## 构建 FLEX 插件本体（Theos，不在本机验证）

按 `BUILD-DYLIX.md`：Xcode 命令行工具 + Theos，`THEOS` 指向本地 Theos 安装：

```sh
LC_ALL=C LANG=C make package FINALPACKAGE=1 DEBUG=0 -j1
```

- 发布的 1.0.4 用 SDK 18.2 构建；Dylix 主 app 用 SDK 26.0（两者 SDK 不同是原文记录的事实）。
- `Makefile` 关键点：`LIBRARY_NAME = FLEX++`，`LIBRARY_TYPE = dynamic`，`THEOS_PACKAGE_SCHEME = rootless`，`$(LIBRARY_NAME)_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries`；源文件取插件根目录的 `.m/.mm/.c`（排除 `FLEX/` 原版目录与 Capstone 等），Capstone 只编 AArch64；`after-stage` 用 `codesign --force --sign -` 签 dylib 并拷许可文件；`after-package` 把产物拷为 `FLEX++-<version>-arm64-rootless.dylib`。

## 未完成 / 诚实说明

1. **本目录的 FLEXDylix* 文件不能单独编译**：`FLEXDylixChatViewController.m` 与 `FLEXDylixRuntime.m` 引用 FLEX 本体的头文件（`FLEXManager+Private.h`、`FLEXUtility.h`、`FLEXNetworkRecorder.h`、`FLEXNetworkObserver.h`、`FLEXKeychain.h`、`FLEXGlobalsEntry.h`、`FLEXGlobalsViewController.h`、`x/ClassDump/…`）。它们只有在完整的 `Plugins/FLEX/` Theos 构建里才存在。本 lane 按任务只搬 Dylix 侧接线；FLEX 本体 674 文件是否进新树、放哪里，由集成方决定——不要把本目录当成可独立编译的 target。
2. **上游文案不一致（原文照搬，未擅自改）**：`FLEXDylixConnection.m` 的连接诊断字符串仍写 `FLEX Dylix 连接诊断 · 1.0.3 / Build236`，而插件版本已是 1.0.4 / Build255。Build255 的 diff 只改了这一处版本号之外的 1 行（1.0.2→1.0.3 的旧残留）。建议集成方在 FLEX 下次发版时顺手改成 1.0.4 / Build255；本 lane 不改源码。
3. 本机 Linux、无 Xcode、无 Theos：**没有构建过 FLEX 插件，也没有验证过注入与手势**。验收办法是文件清单核对 + 上述逐项对照。
4. FLEX 的 AI 工具侧（`flex_control` / `flex_live_read` / `flex_sensitive_read` 等）执行体在 AI lane（`TFAIToolbox.m` 等），`DXFlexBridge` 的 `enqueueForSession:` 操作白名单（42 个操作）与之一一对应，改一端要对另一端。
