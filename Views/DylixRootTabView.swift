//  DylixRootTabView.swift
//  Dylix — app root: the 3-tab entry (TMCStudioRoot, Studio.m).
//
//  Original (Build255, verified in Studio.m:1518-1522):
//  - TFStudioTabs (UITabBarController, gold tint): Tab 0 "项目"
//    (square.stack.3d.up), Tab 1 "AI 会话" (bubble.left.and.bubble.right),
//    Tab 2 "设置" (slider.horizontal.3).
//  - Tabs 0 and 1 are TFAdaptiveWorkspace split views (list + detail columns,
//    280–360pt primary, 28% width); Tab 2 is a plain navigation controller.
//  - The tab bar hides when the selected tab's navigation goes deeper than
//    its root, unless "始终显示底部导航栏" (StudioAlwaysShowTabBar) is on
//    (TFStudioTabs.workspaceWantsHiddenTabBar / refreshWorkspaceTabBar).
//  - TMCOpenAIConversation: opening an AI conversation selects Tab 1.
//  - main.m: the root is TMCStudioRoot() except in test mode.
//
import SwiftUI

/// The Dylix app root. Replaces ContentView() as the WindowGroup content in
/// DylixApp.swift; all of DylixApp's lifecycle / notification / sheet wiring
/// stays wrapped around this view unchanged.
struct DylixRootTabView: View {
    enum Tab: Int {
        case projects = 0
        case ai = 1
        case settings = 2
    }

    @State private var selection: Tab = .projects
    @State private var projectPath = NavigationPath()

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack(path: $projectPath) {
                DylixProjectListView(path: $projectPath)
                    .navigationDestination(for: DylixProjectDestination.self) { destination in
                        Group {
                            switch destination {
                            case .workspace(let project):
                                DylixWorkspaceView(project: project)
                            case .allProjects:
                                DylixAllProjectsView(path: $projectPath)
                            case .trash:
                                DylixTrashView()
                            case .pickProjectTerminal:
                                DylixPickProjectTerminalView(path: $projectPath)
                            case .projectTerminal(let project):
                                DylixProjectTerminalView(project: project)
                            case .shareProject(let project):
                                DylixProjectShareView(project: project)
                            case .incoming:
                                DylixIncomingProjectsView { DylixProjectDestination.open($0, in: &projectPath) }
                            case .importFiles:
                                DylixProjectImportView { DylixProjectDestination.open($0, in: &projectPath) }
                            case .cloneGit:
                                DylixGitCloneView { DylixProjectDestination.open($0, in: &projectPath) }
                                    .navigationTitle("从 Git 仓库克隆")
                                    .navigationBarTitleDisplayMode(.inline)
                            }
                        }
                    }
            }
            .dylixTabBarVisibility(isDetail: !projectPath.isEmpty)
            .tabItem {
                Label("项目", systemImage: "square.stack.3d.up")
            }
            .tag(Tab.projects)

            ContentView()
                .tabItem {
                    Label("AI 会话", systemImage: "bubble.left.and.bubble.right")
                }
                .tag(Tab.ai)

            DylixSettingsView()
                .tabItem {
                    Label("设置", systemImage: "slider.horizontal.3")
                }
                .tag(Tab.settings)
        }
        .dylixThemed()
        .onReceive(NotificationCenter.default.publisher(for: .dylixProjectFileReceived)) { _ in
            selection = .projects
            if projectPath.isEmpty { projectPath.append(DylixProjectDestination.incoming) }
            else { ShareFeedbackToast.show("文件已接收，可在「打开项目」中查看。") }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("dylixSelectAITab"))) { _ in
            selection = .ai
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("dylixSelectProjectsTab"))) { _ in
            selection = .projects
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("dylixSelectSettingsTab"))) { _ in
            selection = .settings
        }
    }
}

// MARK: - Project terminal picking

/// "项目 Linux 终端": pick a project; the terminal reuses that project's AI
/// session filesystem (TFAIISHRuntime cwd /workspace/projects/<SessionKey>).
/// The cwd binding itself is owned by the sandbox lane (L5); this page routes
/// to the base terminal view for the chosen project.
struct DylixPickProjectTerminalView: View {
    @Binding var path: NavigationPath
    @State private var projects: [DylixProject] = []

    var body: some View {
        List {
            if projects.isEmpty {
                Text("请先打开项目")
                    .foregroundStyle(DylixTheme.secondaryText)
            } else {
                ForEach(projects) { project in
                    Button(project.name) {
                        path.append(DylixProjectDestination.projectTerminal(project))
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("项目 Linux 终端")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { projects = DylixProjectStore.loadProjects() }
    }
}

/// A standalone per-project terminal that creates no chat record.
struct DylixProjectTerminalView: View {
    let project: DylixProject
    @State private var terminalID: String?

    var body: some View {
        Group {
            if let terminalID {
                ISHTerminalView(sessionId: terminalID)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(project.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let id = "project-terminal-" + project.projectID
            DylixFsRouter.shared.bindProject(sessionId: id, projectRoot: project.root.path)
            terminalID = id
        }
    }
}

// MARK: - Project share

/// Share a temporary project snapshot using the same safety filter as Studio.
struct DylixProjectShareView: View {
    let project: DylixProject
    @State private var busy = false
    @State private var confirmFull = false
    @State private var export: DylixProjectExport?
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                Button { prepare(sourceOnly: true) } label: {
                    Label("分享源码 ZIP", systemImage: "doc.zipper")
                }
            } footer: {
                Text("排除 Git 历史、本机配置、常见密钥文件和构建缓存。分享前仍请检查源码是否含敏感信息。")
            }
            Section {
                Button { confirmFull = true } label: {
                    Label("完整归档 ZIP", systemImage: "archivebox")
                }
            } footer: {
                Text("包含 Git 历史和项目内的本机配置。")
            }
            if busy { ProgressView("正在压缩项目…") }
        }
        .disabled(busy)
        .navigationTitle("分享项目")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("确认分享完整归档？", isPresented: $confirmFull, titleVisibility: .visible) {
            Button("打包并分享") { prepare(sourceOnly: false) }
        } message: {
            Text("完整归档可能包含密钥、配置文件和 Git 历史。")
        }
        .sheet(item: $export, onDismiss: { export = nil }) { item in
            DylixProjectActivityView(export: item)
        }
        .alert("项目压缩失败", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func prepare(sourceOnly: Bool) {
        guard !busy else { return }
        busy = true
        let root = project.root
        let name = project.name
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, NSError> in
                var error: NSError?
                let fm = FileManager.default
                let scratch = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                defer { if sourceOnly { try? fm.removeItem(at: scratch) } }
                let archiveRoot: URL
                if sourceOnly {
                    archiveRoot = scratch.appendingPathComponent("Source", isDirectory: true)
                    guard TMCCopyProject(root.path, archiveRoot.path, true, Progress(totalUnitCount: 1), nil, &error) else {
                        return .failure(error ?? NSError(domain: "Dylix.ProjectShare", code: 1))
                    }
                } else {
                    archiveRoot = root
                }
                guard let url = TFShareFolderArchive(archiveRoot, name, &error) else {
                    return .failure(error ?? NSError(domain: "Dylix.ProjectShare", code: 2))
                }
                return .success(url)
            }.value
            busy = false
            switch result {
            case .success(let url): export = DylixProjectExport(url: url)
            case .failure(let error): errorMessage = error.localizedDescription
            }
        }
    }
}

private final class DylixProjectExport: Identifiable {
    let url: URL
    init(url: URL) { self.url = url }
    deinit { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
}

private struct DylixProjectActivityView: UIViewControllerRepresentable {
    let export: DylixProjectExport
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [export.url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
