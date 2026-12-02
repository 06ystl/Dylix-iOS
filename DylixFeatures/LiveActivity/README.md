# Dylix LiveActivity 源码（待接入，尚未编入任何 target）

来源：Dylix v1.1.1（commit a5564965），原文原样复制，只读保存。

## 文件

- `TFActivityWidget.swift`（旧树 `LiveActivityExtension/`）— Dylix 的 LiveActivity widget：
  `@main WidgetBundle`，`ActivityConfiguration(for: TFTaskAttributes.self)`，
  锁屏 + Dynamic Island（展开/紧凑/最小三种形态），`widgetURL` 为 `tweakforge://ai`。
- `TFTaskActivity.swift`（旧树 `App/AI/LiveActivity/`）— 主 app 侧的 ActivityKit 桥：
  `TFTaskLiveActivity`（`@objc`，经 `dlopen` 私有 `TFTaskActivity.framework` 加载，
  `update(stage:count:steps:)` / `finish(_:)`）。
- `TFAILiveActivity.h/.m` — ObjC 侧对上述桥的调用封装（`TFAIBuildQueue`、
  `TFAIBackground` 引用它）。

## 决策（L1）

- Dylix 的 `AgentWidgetExtension` target 已按任务删除；它本身就是一个 LiveActivity
  widget bundle（`AgentWidgetBundle` → `AgentLiveActivityWidget`，`AgentActivityAttributes`），
  删掉它等于删掉了底座的 LiveActivity 界面。主 app 内的 `AgentLiveActivityManager`
  （`Agent/Background/`，ActivityKit 发起/清理）不受影响，仍在。
- Dylix 的 LiveActivity **不**直接用 Dylix 的 widget 顶替：两边的 Activity 属性类型
  不同（Dylix `TFTaskAttributes` vs Dylix `AgentActivityAttributes`），界面文案与
  `tweakforge://ai` 跳转也是 Dylix 的。
- 正确做法是新建一个 Widget 扩展 target（建议名 `DylixLiveActivity`，bundle id
  `com.dylix.app.LiveActivity`），成员为本目录的 `TFActivityWidget.swift` +
  由 `TFTaskActivity.swift` 编出的 `TFTaskActivity.framework`，并在主 target 的
  "Embed Foundation Extensions" phase 里加入该 appex。**本 lane 没有手工新建该 target**：
  在 pbxproj 里手写一个新 target（PBXNativeTarget + product + build phases +
  config list + TargetAttributes + embed + scheme）无法在 Linux 上验证，风险高于收益；
  由负责扩展的 lane 在 Mac/Xcode 里建 target 后把本目录文件拖进去。
- 旧的构建方式（Dylix `scripts/build_live_activity.py`，用 `swiftc` 直接编出
  `TFTaskActivity.framework` + `TweakForgeActivity.appex`，bundle id 默认为
  `com.xuegao.theosmobilecompiler.activity`）被新的 Xcode target 取代，该脚本不再使用，
  仅作参考留在 Dylix 旧树里，不复制到本工程。
- 新 target 的 entitlements：LiveActivity widget 不需要 App Group；若沿用 Dylix 旧做法，
  widget 与主 app 共享 `TFTaskAttributes` 类型定义即可，不共享数据。
