import SwiftUI

struct DylixWorkspaceView: View {
    let project: DylixProject
    var boundSessionID: String? = nil
    var onReturnToChat: (() -> Void)? = nil
    @AppStorage("StudioAlwaysShowTabBar") private var alwaysShowTabBar = false
    @StateObject private var editorHost = StudioEditorHost()
    @State private var showSessions = false
    @State private var showStorage = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        StudioEditorRepresentable(
            host: editorHost, root: project.root.path, sessionID: boundSessionID,
            showsTabBar: alwaysShowTabBar, showsEditor: true, showChatButton: true, jump: nil,
            onChat: {
                if let onReturnToChat { onReturnToChat() }
                else { showSessions = true }
            }, onStorage: { showStorage = true }, onBack: { dismiss() }, onJumpHandled: { _ in }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground))
        .toolbar(alwaysShowTabBar ? .visible : .hidden, for: .tabBar)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showSessions) {
            ProjectSessionsSheet(project: project) { sessionID in
                showSessions = false
                NotificationCenter.default.post(name: Notification.Name("dylixSelectAITab"), object: nil)
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .openSessionFromIntent, object: nil,
                                                    userInfo: ["sessionId": sessionID])
                }
            }
        }
        .sheet(isPresented: $showStorage) { DylixProjectStorageSheet(project: project) }
        .onDisappear { _ = editorHost.prepareToLeave() }
    }
}

private struct DylixProjectStorageSheet: View {
    let project: DylixProject
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let container = project.container {
                    bucket("项目附件", icon: "paperclip", url: container.appendingPathComponent(DylixProjectStore.attachmentsDirectory))
                    bucket("构建结果", icon: "shippingbox", url: container.appendingPathComponent(DylixProjectStore.buildsDirectory))
                } else {
                    Text("无法打开项目存储目录。")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(project.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }
    }

    private func bucket(_ title: String, icon: String, url: URL) -> some View {
        NavigationLink {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])).map({
                $0.isDirectory == true && $0.isSymbolicLink != true
            }) == true {
                FileBrowserView(rootPath: url, rootLabel: title, pageTitle: title, showsClose: false)
            } else {
                Text("目录不可用，请从项目列表重新打开项目。")
                    .foregroundStyle(.secondary)
                    .navigationTitle(title)
            }
        } label: {
            Label(title, systemImage: icon)
        }
    }
}

private struct ProjectSessionsSheet: View {
    let project: DylixProject
    let onOpen: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var sessions: [ChatSession] = []
    @State private var isCreating = false

    var body: some View {
        NavigationStack {
            List {
                if sessions.isEmpty {
                    Text("暂无绑定会话。在会话的「⋯」菜单中选择「绑定项目」。")
                        .foregroundStyle(.secondary)
                }
                ForEach(sessions, id: \.id) { session in
                    Button(session.title ?? "新会话") { onOpen(session.id) }
                }
            }
            .navigationTitle("项目会话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        createProjectSession()
                    } label: {
                        if isCreating { ProgressView() }
                        else { Image(systemName: "plus") }
                    }
                    .disabled(isCreating)
                    .accessibilityLabel("新建项目会话")
                }
            }
            .task { await reloadSessions() }
        }
    }

    @MainActor
    private func reloadSessions() async {
        let ids = DylixSessionBindingStore.sessionIDs(for: project.projectID)
        sessions = await ChatStore.shared.listSessions().filter { ids.contains($0.id) }
    }

    private func createProjectSession() {
        guard !isCreating else { return }
        isCreating = true
        Task { @MainActor in
            let existing = await ChatStore.shared.listSessions()
            // Match the user's most recently used model; fall back to the app's
            // established new-chat default only when no session exists yet.
            let modelID = existing.first?.modelId ?? LLMModel.claudeHaiku45.id
            let session = await ChatStore.shared.createSession(modelId: modelID, source: "project")
            let binding = DylixSessionBinding(projectRoot: project.root.path, projectID: project.projectID)
            DylixSessionBindingStore.setBinding(binding, for: session.id)
            await reloadSessions()
            isCreating = false
            dismiss()
            onOpen(session.id)
        }
    }
}

struct DylixSessionProjectPicker: View {
    let currentID: String?
    let onSelect: (DylixProject?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var projects: [DylixProject] = []
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                if currentID != nil {
                    Button("解除项目绑定", role: .destructive) { onSelect(nil); dismiss() }
                }
                if projects.isEmpty { Text("暂无项目。请先在「项目」中创建或导入。").foregroundStyle(.secondary) }
                ForEach(projects.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { project in
                    Button {
                        onSelect(project)
                        dismiss()
                    } label: {
                        HStack {
                            Label(project.name, systemImage: "folder")
                            Spacer()
                            if currentID == project.projectID { Image(systemName: "checkmark") }
                        }
                    }
                    .accessibilityIdentifier("project.bind.\(project.name)")
                }
            }
            .searchable(text: $query, prompt: "搜索项目")
            .navigationTitle("绑定项目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            .onAppear { projects = DylixProjectStore.loadProjects() }
        }
    }
}

/// One diagnostic location from a build log or an AI file reference.
/// Clang columns count UTF-8 bytes; UITextView positions count UTF-16 units
/// (Studio.m DiagnosticOffset) — the editor converts on jump.
struct DylixDiagnostic: Hashable {
    let file: String
    let line: Int
    let column: Int
    let message: String
    let severity: String  // "error" | "warning" | "note"
}
