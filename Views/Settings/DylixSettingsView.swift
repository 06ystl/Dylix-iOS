//  DylixSettingsView.swift
//  Dylix — 设置 (StudioSettings, Studio.m).
//
//  Unified settings hierarchy: Minis Agent configuration and Dylix developer
//  tools coexist here; legacy Dylix Agent controls are intentionally hidden.

import SwiftUI

struct DylixSettingsView: View {
    var showCloseButton = false
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var deepLink = DeepLinkCoordinator.shared
    @AppStorage("StudioTheme") private var studioTheme = 0
    @AppStorage("appearanceMode") private var appearanceMode = 0

    @State private var path = NavigationPath()
    @State private var showThemeSheet = false

    private var themeName: String {
        ["跟随系统", "石墨深色", "纸感浅色"][studioTheme >= 0 && studioTheme < 3 ? studioTheme : 0]
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section("AI 对话") {
                    settingsRow(key: "ai", title: "模型与连接", detail: "服务商、模型与能力测试", symbol: "sparkles") {
                        path.append(SettingsDestination.providers)
                    }
                    settingsRow(key: "models", title: "模型组", detail: "组合模型、故障切换与负载均衡", symbol: "square.stack.3d.up") { path.append(SettingsDestination.modelGroups) }
                    settingsRow(key: "usage", title: "用量统计", detail: "按时间、会话与模型查看", symbol: "chart.bar") {
                        path.append(SettingsDestination.usage)
                    }
                }
                Section("AI 会话与助手") {
                    settingsRow(key: "skills", title: "技能管理", detail: "安装与维护助手技能", symbol: "sparkles.rectangle.stack") { path.append(SettingsDestination.skills) }
                    settingsRow(key: "soul", title: "人设与提示词", detail: "名称、头像、回复风格与人设提示词", symbol: "person.crop.circle") { path.append(SettingsDestination.soul) }
                    settingsRow(key: "agentTools", title: "Agent 工具", detail: "控制 Minis 助手可调用的工具", symbol: "wrench.and.screwdriver") { path.append(SettingsDestination.agentTools) }
                    settingsRow(key: "subAgents", title: "子 Agent", detail: "委派任务与并行助手", symbol: HelperAccent.glyph) { path.append(SettingsDestination.subAgents) }
                    settingsRow(key: "memory", title: "记忆与知识", detail: "管理记忆、共享文件与上下文", symbol: "brain.head.profile") { path.append(SettingsDestination.memory) }
                    settingsRow(key: "sharedFolders", title: "共享文件夹", detail: "会话可访问的本地目录", symbol: "folder.badge.person.crop") { path.append(SettingsDestination.sharedFolders) }
                    settingsRow(key: "mcp", title: "MCP 集成", detail: "管理外部工具与服务器连接", symbol: "point.3.connected.trianglepath.dotted") { path.append(SettingsDestination.mcp) }
                    settingsRow(key: "permissions", title: "权限", detail: "文件访问与生物识别保护", symbol: "lock.shield") { path.append(SettingsDestination.permissions) }
                    settingsRow(key: "environments", title: "环境变量", detail: "供服务商、MCP 与 Agent 子进程复用；不修改 iOS 系统环境", symbol: "terminal") { path.append(SettingsDestination.environments) }
                }
                Section("插件开发") {
                    settingsRow(key: "build", title: "默认构建设置", detail: "SDK、最低系统与产物", symbol: "hammer") {
                        path.append(SettingsDestination.buildPreferences)
                    }
                    settingsRow(key: "optimization", title: "优化方案", detail: DylixOptimizationPickerView.globalName(), symbol: "speedometer") {
                        path.append(SettingsDestination.optimization)
                    }
                    settingsRow(key: "git", title: "Git 与源代码管理", detail: "本地版本、远程仓库、账号与自动存档", symbol: "point.3.connected.trianglepath.dotted") {
                        path.append(SettingsDestination.git)
                    }
                    settingsRow(key: "remote", title: "局域网远程", detail: "浏览器工作台与本机连接", symbol: "network") {
                        path.append(SettingsDestination.remote)
                    }
                }
                Section("终端与逆向") {
                    settingsRow(key: "terminal", title: "终端", detail: "打开独立 Linux 沙盒", symbol: "terminal") {
                        path.append(SettingsDestination.terminal)
                    }
                    settingsRow(key: "rootfs", title: "终端环境与工具", detail: "RootFS、Linux 软件包、离线套件与 iOS SDK", symbol: "shippingbox") {
                        path.append(SettingsDestination.rootfsManagement)
                    }
                    settingsRow(key: "headers", title: "IPA 头文件导出", detail: "本机分析与 ZIP 分享", symbol: "doc.text.magnifyingglass") {
                        path.append(SettingsDestination.classDump)
                    }

                }
                Section("数据与工具") {
                    settingsRow(key: "mounts", title: "挂载文件夹", detail: "管理外部文件夹授权", symbol: "externaldrive") {
                        path.append(SettingsDestination.mountedFolders)
                    }
                    settingsRow(key: "backup", title: "备份与恢复", detail: "项目、会话、附件与软件配置", symbol: "archivebox") {
                        path.append(SettingsDestination.backup)
                    }
                    settingsRow(key: "storage", title: "存储空间", detail: "项目附件、构建结果与缓存清理", symbol: "internaldrive") {
                        path.append(SettingsDestination.storage)
                    }
                }
                Section {
                    settingsRow(key: "theme", title: "界面外观", detail: themeName, symbol: "circle.lefthalf.filled") { path.append(SettingsDestination.appearance) }
                } header: {
                    Text("外观与编辑器")
                } footer: {
                    Text("自动保存始终开启。")
                }
                Section("关于与支持") {
                    settingsRow(key: "about", title: "关于 Dylix", detail: "版本更新、项目地址与工具链", symbol: "info.circle") {
                        path.append(SettingsDestination.about)
                    }
                    settingsRow(key: "logs", title: "运行日志", detail: "运行日志、配置变更与诊断", symbol: "doc.text.magnifyingglass") { path.append(SettingsDestination.logs) }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showCloseButton {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") { dismiss() }
                    }
                }
            }
            .navigationDestination(for: SettingsDestination.self) { destination in
                Group {
                    switch destination {
                    case .remote: DylixRemoteSettingsView()
                    case .git: DylixGitSettingsView()
                    case .classDump: DylixClassDumpView()
                    case .providers: ProviderInstancesView()
                    case .providerDetail(let id): ProviderInstanceDetailView(instanceId: id)
                    case .modelGroups: ModelGroupsView()
                    case .modelGroupDetail(let id): ModelGroupDetailView(groupId: id)
                    case .mcpServerDetail(let id): MCPIntegrationsView(initialEditServerId: id)
                    case .skills: SkillsManagementView()
                    case .soul: SoulSettingsView()
                    case .agentTools: ToolsSettingsView()
                    case .subAgents: HelperSettingsView()
                    case .memory: MemoryManagementView()
                    case .sharedFolders: SharedFoldersSettingsView()
                    case .logs: LogManagementView()
                    case .permissions: OffloadPermissionSettingsView()
                    case .environments: EnvironmentVariablesView()
                    case .mcp: MCPIntegrationsView()
                    case .appearance: AppearanceSettingsView()
                    case .background: EnhancedBackgroundSettingsView()
                    case .usage: UsageStatsView()
                    case .buildPreferences: DylixBuildPreferencesView(project: nil)
                    case .optimization: DylixOptimizationPickerView()
                    case .terminal: ISHTerminalView()
                    case .rootfsManagement: RootfsManagementView()
                    case .mountedFolders: MountedFoldersSettingsView()
                    case .backup: BackupAndRestoreView()
                    case .storage: NativeStorageSettingsView()
                    case .about: DylixAboutView()
                    }
                }
            }
            .confirmationDialog("选择偏好", isPresented: $showThemeSheet, titleVisibility: .visible) {
                Button("跟随系统") { setTheme(0) }
                Button("石墨深色") { setTheme(1) }
                Button("纸感浅色") { setTheme(2) }
                Button("取消", role: .cancel) {}
            }

            .onAppear { restoreSettingsNavigation() }
            .onChange(of: deepLink.pendingSettingsTarget) { _ in applyPendingDeepLink() }
        }
        .dylixTabBarVisibility(isDetail: !path.isEmpty)
        .dylixThemed()
    }

    private enum SettingsDestination: Hashable {
        case providers, modelGroups, usage, skills, soul, agentTools, subAgents, memory, sharedFolders, logs, permissions, environments, mcp, appearance, background, buildPreferences, optimization
        case providerDetail(String), modelGroupDetail(String), mcpServerDetail(String)
        case terminal, rootfsManagement, mountedFolders, backup, storage, about
        case remote, git
        case classDump
    }

    private func restoreSettingsNavigation() {
        if let destination = UserDefaults.standard.string(forKey: "pendingSettingsReopen") {
            UserDefaults.standard.removeObject(forKey: "pendingSettingsReopen")
            if destination == "appearance" { path.append(SettingsDestination.appearance) }
        }
        applyPendingDeepLink()
    }

    private func applyPendingDeepLink() {
        guard let target = deepLink.pendingSettingsTarget else { return }
        path = NavigationPath()
        switch target {
        case .home: break
        case .providers: path.append(SettingsDestination.providers)
        case .providerDetail(let id): path.append(SettingsDestination.providerDetail(id))
        case .modelGroups: path.append(SettingsDestination.modelGroups)
        case .modelGroupDetail(let id): path.append(SettingsDestination.modelGroupDetail(id))
        case .usage: path.append(SettingsDestination.usage)
        case .skills: path.append(SettingsDestination.skills)
        case .soul: path.append(SettingsDestination.soul)
        case .tools: path.append(SettingsDestination.agentTools)
        case .memory: path.append(SettingsDestination.memory)
        case .storage: path.append(SettingsDestination.storage)
        case .mountedFolders: path.append(SettingsDestination.mountedFolders)
        case .sharedFolders: path.append(SettingsDestination.sharedFolders)
        case .logs: path.append(SettingsDestination.logs)
        case .appearance: path.append(SettingsDestination.appearance)
        case .background: path.append(SettingsDestination.background)
        case .about: path.append(SettingsDestination.about)
        case .permissions: path.append(SettingsDestination.permissions)
        case .environments: path.append(SettingsDestination.environments)
        case .mcpIntegrations: path.append(SettingsDestination.mcp)
        case .mcpServerDetail(let id): path.append(SettingsDestination.mcpServerDetail(id))
        }
        deepLink.pendingSettingsTarget = nil
    }

    private func settingsRow(key: String, title: String, detail: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(DylixTheme.accent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(DylixTheme.bodyFont)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(DylixTheme.captionFont)
                            .foregroundStyle(DylixTheme.secondaryText)
                    }
                }
                Spacer(minLength: 12)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(.tertiaryLabel))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .accessibilityIdentifier("settings.\(key)")
    }

    /// StudioTheme (0/1/2) + appearanceMode (0 系统 / 1 浅色 / 2 深色) stay
    /// in sync so DylixApp's preferredColorScheme follows the same choice.
    private func setTheme(_ value: Int) {
        studioTheme = value
        appearanceMode = value == 0 ? 0 : value == 1 ? 2 : 1
    }
}

/// [merge-v2 stage2b] 局域网远程设置页：直接包装原版的
/// DXRemoteSettingsController()（DylixAI/ObjC/Remote/DXRemoteSettings.m，
/// 入口声明在 DXRemoteService.h，经 bridging header 可见）。页面本体
/// 自带服务开关、配对码（随机/固定）、权限档、连接方式（Wi-Fi 局域网 /
/// 仅本机）、HTTP 与 WebDAV 端口和已授权设备撤销——与原版同一页。
/// 服务单例由 AppDelegate 在启动时触碰（[DXRemoteService shared]），
/// 开关在这里调 start/stop。
private struct DylixRemoteSettingsView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        DXRemoteSettingsController()
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}

/// [merge-v2 stage3c] IPA 头文件导出：直接包装原版的
/// TFAIClassDumpController()（DylixFeatures/Reverse/TFAIClassDump.m，
/// 入口声明在 TFAIClassDump.h，经 bridging header 可见）。页面本体选
/// IPA/Mach-O 后本机导出每类一个 .h + index.json 并打包 ZIP 分享——
/// 与原版设置页 headers 入口同一页，此前这里是 bridge(.classDump)
/// 占位页。导出后的文档发布（TMCDocumentPublishHeaders）仍待
/// DocumentPresentation 小整块落地，见 stage3c 变更日志。
private struct DylixClassDumpView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        TFAIClassDumpController()
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}


private struct NativeStorageSettingsView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController { TMCStorageController() }
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}

/// Native Dylix Git account/preferences screen. Git operations remain local or
/// use the explicitly configured HTTPS remote; this page does not require an
/// App Group entitlement.
private struct DylixGitSettingsView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        TMCGitSettingsController(nil)
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}
