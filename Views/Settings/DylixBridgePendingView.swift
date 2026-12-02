//  DylixBridgePendingView.swift
//  Dylix — honest "not yet wired" pages.
//
//  Rule for this lane (L6): no placeholder stubs and no TODO standing in for
//  a feature. Where a screen's backend lives in another lane, the screen still
//  exists, shows what the original does, and names — precisely — what is
//  missing, where it lives in the Dylix source, and the concrete next step.
//  Nothing here pretends to work.

import SwiftUI

/// One unwired capability: what the user asked for, what the Dylix original
/// does, which ObjC entry point owns it, and the exact next step.
public struct DylixBridgePending: Hashable {
    public let title: String
    public let originalBehaviour: String
    public let entryPoint: String
    public let sourceLocation: String
    public let nextStep: String
    public let owningLane: String

    public init(title: String, originalBehaviour: String, entryPoint: String,
                sourceLocation: String, nextStep: String, owningLane: String) {
        self.title = title
        self.originalBehaviour = originalBehaviour
        self.entryPoint = entryPoint
        self.sourceLocation = sourceLocation
        self.nextStep = nextStep
        self.owningLane = owningLane
    }
}

public extension DylixBridgePending {
    /// 接收的文件 — StudioHome.openProject → TFIncomingHistory().
    static let incomingHistory = DylixBridgePending(
        title: "接收的文件",
        originalBehaviour: "列出经分享扩展 / 文件 App / 隔空投送收到的项目压缩包与源码文件，点按导入为项目（Imported- 开头）。",
        entryPoint: "TFIncomingHistory()",
        sourceLocation: "App/Incoming/ (TFIncoming.h/.m), Studio.m openProject / TFStudioImportReceived",
        nextStep: "把 App/Incoming 的接收历史页接到 SwiftUI：读取接收目录列表，点按走 CompilerController.importArchiveURL / importURLs。",
        owningLane: "导入 / ShareExtension lane"
    )
    /// 从文件或压缩包导入 — CompilerController importArchiveURL.
    static let archiveImport = DylixBridgePending(
        title: "从文件或压缩包导入",
        originalBehaviour: "用文件选择器挑 .zip / 源码目录，解包校验后导入为项目；同名、非法路径、超限文件会报错而非静默截断。",
        entryPoint: "CompilerController.importArchiveURL: / importURLs:",
        sourceLocation: "App/ArchiveImport.h/.m, App/CompilerController, Studio.m TFStudioImportReceived",
        nextStep: "接 UIDocumentPicker（.zip 与文件夹）+ 解包校验（ArchiveImport），导入成功后调 DylixProjectStore.recordRecent 并打开工作台。",
        owningLane: "导入 / 编译 lane"
    )
    /// 从 Git 仓库克隆 — TMCGitCloneController.
    static let gitClone = DylixBridgePending(
        title: "从 Git 仓库克隆",
        originalBehaviour: "输入 HTTPS 仓库地址克隆为本地项目；认证令牌存钥匙串，不写入源码或仓库地址；不支持 SSH、Git LFS 与子模块递归克隆。",
        entryPoint: "TMCGitCloneController(Projects(), completion)",
        sourceLocation: "App/GitUI.h/.m (TMCGitCloneController), Vendor/libgit2 1.9.7, Studio.m openProject",
        nextStep: "接 libgit2 克隆桥（HTTPS + Keychain PAT），克隆成功后打开工作台；SSH / LFS / 子模块保持不支持，与原版一致。",
        owningLane: "Git lane"
    )
    /// 项目内 Git（源代码管理）— TMCGitSettingsController / GitAutomation.
    static let gitProject = DylixBridgePending(
        title: "源代码管理 Git",
        originalBehaviour: "本地暂存、提交、差异、历史、分支合并、版本恢复与撤回；HTTPS 克隆/获取/拉取/推送；冲突逐文件处理；令牌存钥匙串。",
        entryPoint: "TMCGitSettingsController(nil) / TMCGitAutomation",
        sourceLocation: "App/GitUI.h/.m, App/GitAutomation.h/.m, App/GitService.h/.m, Vendor/libgit2",
        nextStep: "接 libgit2 Swift 桥：先做状态/差异/提交/历史四项，再做拉取/推送/冲突处理。",
        owningLane: "Git lane"
    )
    /// 局域网远程 — 已接线（merge-v2 stage2b）：设置页直接包装
    /// DXRemoteSettingsController()，见 DylixSettingsView 的
    /// DylixRemoteSettingsView；服务单例由 AppDelegate 启动时触碰。
    /// IPA 头文件导出 — 已接线（merge-v2 stage3c）：设置页「IPA 头文件
    /// 导出」直接包装 TFAIClassDumpController()，见 DylixSettingsView 的
    /// DylixClassDumpView；声明经 bridging header 的 TFAIClassDump.h 可见。
    /// 导出后的文档发布（TMCDocumentPublishHeaders）仍待
    /// DocumentPresentation 小整块落地。
    /// 离线崩溃分析 — StudioCrashTools.
    static let crashTools = DylixBridgePending(
        title: "离线崩溃分析",
        originalBehaviour: "导入 .ips（≤20MB）分析故障线程；可先导入 symbols.json，按相同 UUID 匹配；全部本机处理。",
        entryPoint: "StudioCrashTools (Studio.m) / TFCrashAnalysis",
        sourceLocation: "App/Studio.m StudioCrashTools, App/AI/ClassDump/TFAIClassDumpExecution (TFCrashAnalysis)",
        nextStep: "接 .ips / symbols.json 文件选择器 + TFCrashAnalysis 本机分析，复用 DylixLogView 的 全部/错误/警告过滤。",
        owningLane: "逆向 lane"
    )
    /// 构建 — 进程内 Clang/LLD 编译链（L2）。
    static func build(project: DylixProject) -> DylixBridgePending {
        DylixBridgePending(
            title: "构建 \(project.name)",
            originalBehaviour: "进程内 dlopen cc1/lld 编译（Logos / ObjC / C++），三种打包形态 rootless / rootful / roothide，LLD adhoc 签名 + 页哈希验证（失败即删产物），实时构建日志。",
            entryPoint: "TMCStudioResumeBuild / CompilerController build; TMCValidateDylibSignature (main.m:773/:804)",
            sourceLocation: "App/main.m (983 行), App/SDKResources.h/.m, dependencies.lock.json (LLVM-Clang-LLD 14.0.0)",
            nextStep: "等编译 lane（L2）把 main.m 编译入口 + SDKResources + 工具链下载接进新底座；本页的构建日志查看器（DylixLogView）已可读现有 build.log。",
            owningLane: "编译 lane（L2）"
        )
    }
    /// 构建队列 — TFAIBuildQueueController.
    static let buildQueue = DylixBridgePending(
        title: "构建队列",
        originalBehaviour: "查看进行中与已完成的构建任务（TFAIBuildQueueCore.inc，Build255 新增子任务机制的宿主）。",
        entryPoint: "TFAIBuildQueueController()",
        sourceLocation: "App/AI/Agent/TFAIBuildQueue.m + TFAIBuildQueueCore.inc",
        nextStep: "等编译 lane 的构建任务模型；队列 UI 直接复用本页列表样式。",
        owningLane: "编译 lane（L2）"
    )
    /// AI 模型与连接的 Dylix 侧补充 — TFAISettingsController.
    static let aiSettings = DylixBridgePending(
        title: "模型与连接（Dylix 侧）",
        originalBehaviour: "Dylix 的 AI 设置页（TFAISettingsController）：服务商、模型与能力测试。底座的厂商页（ProviderInstancesView）已覆盖服务商与模型管理。",
        entryPoint: "TFAISettingsController(nil)",
        sourceLocation: "App/AI/UI/AIUI.h/.m (TFAISettingsController)",
        nextStep: "核对 TFAISettingsController 与底座 ProviderInstancesView 的能力差，只补缺口（能力测试），不重做厂商管理。",
        owningLane: "AI 运行时 lane"
    )
    /// 用量统计 Dylix 侧 — TFAIUsageController.
    static let usageDylix = DylixBridgePending(
        title: "用量统计（Dylix 侧）",
        originalBehaviour: "按时间、会话与模型查看用量（TFAIUsageController）。底座 UsageStatsView 已覆盖用量统计；以底座页为准。",
        entryPoint: "TFAIUsageController(nil, nil)",
        sourceLocation: "App/AI/UI/TFAIUsageUI.h/.m",
        nextStep: "核对两版用量口径是否一致；一致则本行直接指向底座 UsageStatsView。",
        owningLane: "AI 运行时 lane"
    )
    /// 挂载文件夹之外的目录授权注册表 — TFAIDirectoryRegistryController.
    static let directoryRegistry = DylixBridgePending(
        title: "挂载文件夹（Dylix 注册表）",
        originalBehaviour: "多目录授权注册表（TFAIDirectoryRegistry）：持久化目录授权 entries / add / remove。底座 MountedFoldersSettingsView 已覆盖外部文件夹挂载。",
        entryPoint: "TFAIDirectoryRegistryController(nil)",
        sourceLocation: "App/AI/Attachments/TFAIDirectoryRegistry.h/.m",
        nextStep: "核对注册表与底座 MountedFoldersManager 的授权模型是否同一份；同一份则本行指向底座页。",
        owningLane: "沙箱 / 挂载 lane（L5）"
    )
}

/// The page itself: what the original does, what is missing, and the next step.
/// Rendered in Dylix grouped-list styling, not as a bare "TODO".
struct DylixBridgePendingView: View {
    let pending: DylixBridgePending

    var body: some View {
        List {
            Section {
                DylixCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(pending.title, systemImage: "wrench.and.screwdriver")
                            .font(DylixTheme.titleFont)
                        Text("此功能尚未接入新底座。")
                            .font(DylixTheme.bodyFont)
                            .foregroundStyle(DylixTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            Section("原版行为") {
                Text(pending.originalBehaviour)
                    .font(DylixTheme.bodyFont)
            }
            Section("缺什么") {
                LabeledContent("入口", value: pending.entryPoint)
                    .font(DylixTheme.bodyFont)
                LabeledContent("源码位置", value: pending.sourceLocation)
                    .font(DylixTheme.bodyFont)
                LabeledContent("负责", value: pending.owningLane)
                    .font(DylixTheme.bodyFont)
            }
            Section("下一步") {
                Text(pending.nextStep)
                    .font(DylixTheme.bodyFont)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(pending.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
