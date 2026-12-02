//  DylixProjectListView.swift
//  Dylix — Tab 0 "项目" root (StudioHome, Studio.m).
//
//  Original layout (StudioHome.viewDidLoad, Build255):
//  - Title "Dylix", back button title "项目", right bar button: terminal icon
//    ("选择项目打开 Linux 终端", accessibility id home-linux-terminal).
//  - Header: gold monospaced "[·]  LOCAL STUDIO" (13pt semibold), hero
//    "下一个想法，\n从这里开始。" (27pt bold), sub "代码、工具链和你的项目，
//    都在手边。" (12pt secondary), gold "创建项目" primary button, "打开项目"
//    secondary button. No large titles.
//  - Section header "最近项目" (12pt semibold secondary) + gold "全部项目 ›".
//  - Rows 76pt, no separators, system background. Home shows at most the 3
//    most recent; "全部项目" pushes the full list (search "搜索项目名称",
//    多选 + 全选 + 删除（n）, toolbar) and "项目回收站" (trash, 左滑恢复).
//  - Row swipe actions (trailing, no full-swipe): 删除 (destructive),
//    编辑 (yellow, pencil), 分享 (green). Trash rows: 恢复 (green).
//  - Delete moves to trash with 7-day retention + confirm alert
//    "项目“%@”将移入回收站保留 7 天，过期后永久删除。"
//  - Tapping a row opens the project workspace (DylixWorkspaceView:
//    会话/编辑器 segmented page, ProjectWorkspace.inc).
//  - "打开项目" sheet (StudioHome.openProject): 接收的文件 / 从文件或压缩包
//    导入 / 从 Git 仓库克隆.

import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UniformTypeIdentifiers

/// Tab 0 root. Owned by DylixRootTabView; the navigation path lives there so
/// the tab bar can hide on pushed pages (TFStudioTabs behaviour).
struct DylixProjectListView: View {
    @Binding var path: NavigationPath
    @State private var projects: [DylixProject] = []
    @State private var searchText = ""
    @State private var showCreate = false
    @State private var showOpenSheet = false
    @State private var projectToDelete: DylixProject?
    @State private var projectToRename: DylixProject?
    @State private var renameText = ""
    @State private var errorMessage: String?

    private var visibleProjects: [DylixProject] {
        let base = Array(projects.prefix(3))
        guard !searchText.isEmpty else { return base }
        return base.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("[·]  LOCAL STUDIO")
                        .font(DylixTheme.brandFont)
                        .foregroundStyle(DylixTheme.accent)
                    Text("下一个想法，\n从这里开始。")
                        .font(DylixTheme.heroFont)
                    Text("代码、工具链和你的项目，都在手边。")
                        .font(DylixTheme.secondaryFont)
                        .foregroundStyle(DylixTheme.secondaryText)
                    Button { showCreate = true } label: {
                        Label("创建项目", systemImage: "plus")
                    }
                    .buttonStyle(DylixPrimaryButtonStyle())
                    Button { showOpenSheet = true } label: {
                        Label("打开项目", systemImage: "folder")
                    }
                    .buttonStyle(DylixSecondaryButtonStyle())
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 8, leading: 22, bottom: 4, trailing: 22))
            }

            Section {
                if projects.isEmpty {
                    Text("还没有项目\n点击「创建项目」开始第一个插件。")
                        .font(DylixTheme.bodyFont)
                        .foregroundStyle(DylixTheme.secondaryText)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else {
                    ForEach(visibleProjects) { project in
                        DylixProjectRow(project: project)
                            .contentShape(Rectangle())
                            .onTapGesture { path.append(DylixProjectDestination.workspace(project)) }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) { projectToDelete = project } label: {
                                    Label("删除", systemImage: "trash")
                                }
                                Button { renameText = project.name; projectToRename = project } label: {
                                    Label("编辑", systemImage: "pencil")
                                }
                                .tint(.yellow)
                                Button { shareProject(project) } label: {
                                    Label("分享", systemImage: "square.and.arrow.up")
                                }
                                .tint(.green)
                            }
                    }
                }
            } header: {
                HStack {
                    Text("最近项目")
                        .font(DylixTheme.captionFont.weight(.semibold))
                        .foregroundStyle(DylixTheme.secondaryText)
                    Spacer()
                    if projects.count > 3 {
                        Button("全部项目 ›") { path.append(DylixProjectDestination.allProjects) }
                            .font(DylixTheme.captionFont.weight(.medium))
                            .foregroundStyle(DylixTheme.accent)
                    }
                }
            }
        }
        .listStyle(.plain)
        .background(DylixTheme.pageBackground)
        .scrollContentBackground(.hidden)
        .navigationTitle("Dylix")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "搜索项目名称")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { openProjectTerminal() } label: {
                    Image(systemName: "terminal")
                }
                .accessibilityLabel("选择项目打开 Linux 终端")
                .accessibilityIdentifier("home-linux-terminal")
            }
        }
        .sheet(isPresented: $showCreate) {
            NavigationStack { DylixCreateProjectView { root in
                reload()
                DylixProjectDestination.open(root, in: &path)
            } }
        }
        .sheet(isPresented: $showOpenSheet) {
            DylixOpenProjectSheet(path: $path)
                .presentationDetents([.medium])
        }
        .alert("确认删除项目？", isPresented: .constant(projectToDelete != nil), presenting: projectToDelete) { project in
            Button("取消", role: .cancel) { projectToDelete = nil }
            Button("删除", role: .destructive) {
                if let error = DylixProjectStore.moveToTrash(project) {
                    errorMessage = error.localizedDescription
                }
                projectToDelete = nil
                reload()
            }
        } message: { project in
            Text("项目“\(project.name)”将移入回收站保留 7 天，过期后永久删除。")
        }
        .alert("重命名项目", isPresented: .constant(projectToRename != nil), presenting: projectToRename) { project in
            TextField("新项目名称", text: $renameText)
            Button("取消", role: .cancel) { projectToRename = nil }
            Button("保存") {
                if let error = DylixProjectStore.rename(project, to: renameText) {
                    errorMessage = error.localizedDescription
                }
                projectToRename = nil
                reload()
            }
        } message: { _ in
            Text("修改项目显示名，源文件与产物名称保持原值。")
        }
        .alert("操作未完成", isPresented: .constant(errorMessage != nil), presenting: errorMessage) { _ in
            Button("好", role: .cancel) { errorMessage = nil }
        } message: { message in Text(message) }
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in reload() }
    }

    private func reload() {
        projects = DylixProjectStore.loadProjects()
    }

    /// "选择项目打开 Linux 终端": no project → "请先打开项目"; otherwise the
    /// project terminal reuses the project's AI session filesystem
    /// (TFAIISHRuntime cwd /workspace/projects/<SessionKey(root)>).
    private func openProjectTerminal() {
        guard !projects.isEmpty else {
            errorMessage = "请先打开项目：创建或打开项目后即可使用该项目的 Linux 终端。"
            return
        }
        if projects.count == 1 {
            path.append(DylixProjectDestination.projectTerminal(projects[0]))
        } else {
            path.append(DylixProjectDestination.pickProjectTerminal)
        }
    }

    /// Share sheet for the project (源码 ZIP vs 完整归档 ZIP choice lives in
    /// the share destination; the ZIP itself is produced by the archive lane).
    private func shareProject(_ project: DylixProject) {
        path.append(DylixProjectDestination.shareProject(project))
    }
}

// MARK: - Destinations

/// Navigation destinations for the Projects tab. The root view owns the path
/// so the tab bar can hide while a workspace is open.
enum DylixProjectDestination: Hashable {
    case workspace(DylixProject)
    case allProjects
    case trash
    case pickProjectTerminal
    case projectTerminal(DylixProject)
    case shareProject(DylixProject)
    case incoming
    case importFiles
    case cloneGit

    @MainActor
    static func open(_ root: String, in path: inout NavigationPath) {
        let url = DylixProjectStore.prepareProjectRoot(URL(fileURLWithPath: root))
        DylixProjectStore.recordRecent(url)
        guard let project = DylixProjectStore.loadProjects().first(where: { $0.root.standardizedFileURL.path == url.path }) else {
            ShareFeedbackToast.show("项目已保存，请返回项目列表查看。")
            return
        }
        path.append(DylixProjectDestination.workspace(project))
    }
}

// MARK: - Row (76pt, no separator — StudioHome)

struct DylixProjectRow: View {
    let project: DylixProject

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .font(.system(size: 17))
                .foregroundStyle(DylixTheme.accent)
                .frame(width: 36, height: 36)
                .background(DylixTheme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(project.name)
                    .font(DylixTheme.titleFont)
                    .lineLimit(1)
                Text(Self.subtitle(for: project))
                    .font(DylixTheme.secondaryFont)
                    .foregroundStyle(DylixTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(.tertiaryLabel))
        }
        .frame(minHeight: 76)
        .listRowSeparator(.hidden)
    }

    static func subtitle(for project: DylixProject) -> String {
        var parts: [String] = []
        if project.isImported { parts.append("导入工程") }
        parts.append("\(project.fileCount) 个文件")
        if let date = project.lastSaved {
            parts.append(Self.savedLabel(date))
        } else {
            parts.append("暂无记录")
        }
        return parts.joined(separator: " · ")
    }

    /// Studio.m SavedTimeLabel: 刚刚 / n 分钟前 / n 小时前 / MM-dd HH:mm.
    static func savedLabel(_ date: Date) -> String {
        let age = Date().timeIntervalSince(date)
        if age < 0 { return Self.dateString(date, withYear: false) }
        if age < 60 { return "刚刚" }
        if age < 3600 { return "\(Int(age / 60))分钟前" }
        if age < 86400 { return "\(Int(age / 3600))小时前" }
        return Self.dateString(date, withYear: !Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year))
    }

    private static func dateString(_ date: Date, withYear: Bool) -> String {
        let f = DateFormatter()
        f.dateFormat = withYear ? "yyyy-MM-dd HH:mm" : "MM-dd HH:mm"
        return f.string(from: date)
    }
}

// MARK: - All projects + trash

/// "全部项目": full list with search, multi-select delete and a toolbar —
/// StudioHome allProjects mode.
struct DylixAllProjectsView: View {
    @State private var projects: [DylixProject] = []
    @State private var searchText = ""
    @State private var selection = Set<String>()
    @State private var selectionMode = false
    @State private var showDeleteConfirm = false
    @State private var projectToDelete: DylixProject?
    @State private var errorMessage: String?
    @Binding var path: NavigationPath

    private var visible: [DylixProject] {
        searchText.isEmpty ? projects : projects.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        List(selection: selectionMode ? $selection : .constant(Set<String>())) {
            if visible.isEmpty {
                Text(searchText.isEmpty ? "还没有项目" : "没有匹配的项目")
                    .foregroundStyle(DylixTheme.secondaryText)
            } else {
                ForEach(visible) { project in
                    DylixProjectRow(project: project)
                        .tag(project.id)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if selectionMode {
                                if selection.contains(project.id) { selection.remove(project.id) }
                                else { selection.insert(project.id) }
                            } else {
                                path.append(DylixProjectDestination.workspace(project))
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) { projectToDelete = project } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("全部项目（\(projects.count)）")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "搜索项目名称")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack {
                    Button(selectionMode ? "取消" : "多选") {
                        selectionMode.toggle()
                        selection.removeAll()
                    }
                    if !selectionMode {
                        Button("回收站") { path.append(DylixProjectDestination.trash) }
                    }
                }
            }
            if selectionMode {
                ToolbarItem(placement: .bottomBar) {
                    HStack {
                        Button("全选") { selection = Set(visible.map(\.id)) }
                            .disabled(visible.isEmpty)
                        Spacer()
                        Button("删除（\(selection.count)）", role: .destructive) { showDeleteConfirm = true }
                            .disabled(selection.isEmpty)
                    }
                }
            }
        }
        .alert("确认删除所选项目？", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                for id in selection {
                    if let p = projects.first(where: { $0.id == id }) { _ = DylixProjectStore.moveToTrash(p) }
                }
                selection.removeAll()
                selectionMode = false
                reload()
            }
        } message: {
            Text("将删除所选的 \(selection.count) 个项目。")
        }
        .alert("确认删除项目？", isPresented: .constant(projectToDelete != nil), presenting: projectToDelete) { project in
            Button("取消", role: .cancel) { projectToDelete = nil }
            Button("删除", role: .destructive) {
                _ = DylixProjectStore.moveToTrash(project)
                projectToDelete = nil
                reload()
            }
        } message: { project in
            Text("项目“\(project.name)”将移入回收站保留 7 天，过期后永久删除。")
        }
        .onAppear(perform: reload)
    }

    private func reload() { projects = DylixProjectStore.loadProjects() }
}

/// "项目回收站": 7-day retention, 左滑恢复 (StudioHome trashMode).
struct DylixTrashView: View {
    @State private var entries: [(project: DylixProject, deletedAt: Date?, originalName: String, parent: String)] = []
    @State private var errorMessage: String?

    var body: some View {
        List {
            if entries.isEmpty {
                Text("回收站是空的。")
                    .foregroundStyle(DylixTheme.secondaryText)
            } else {
                ForEach(entries, id: \.project.id) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.originalName).font(DylixTheme.titleFont)
                            Text("删除于 \(entry.deletedAt.map { DylixProjectRow.savedLabel($0) } ?? "未知时间") · 保留 7 天")
                                .font(DylixTheme.secondaryFont)
                                .foregroundStyle(DylixTheme.secondaryText)
                        }
                        Spacer()
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button { restore(entry) } label: { Label("恢复", systemImage: "arrow.counterclockwise") }
                            .tint(.green)
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("项目回收站")
        .navigationBarTitleDisplayMode(.inline)
        .alert("恢复未完成", isPresented: .constant(errorMessage != nil), presenting: errorMessage) { _ in
            Button("好", role: .cancel) { errorMessage = nil }
        } message: { message in Text(message) }
        .onAppear { entries = DylixProjectStore.loadTrash() }
    }

    private func restore(_ entry: (project: DylixProject, deletedAt: Date?, originalName: String, parent: String)) {
        if let error = DylixProjectStore.restoreFromTrash(root: entry.project.root, originalName: entry.originalName, parent: entry.parent) {
            errorMessage = error.localizedDescription
        }
        entries = DylixProjectStore.loadTrash()
    }
}

// MARK: - Create project (StudioCreate)

/// Create-project form. Fields and validation mirror StudioCreate exactly:
/// 项目名称 / 包标识 / 作者 / 版本 / 目标 Bundle ID, kind
/// Objective-C / Logos / 纯动态库 (defaults match the original placeholders).
struct DylixCreateProjectView: View {
    var onCreated: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = "HelloPocket"
    @State private var package = "com.example.hellopocket"
    @State private var author = "Developer"
    @State private var version = "1.0.0"
    @State private var target = "com.example.target"
    @State private var kind: DylixProjectStore.ProjectKind = .objc
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section("项目信息") {
                field("项目名称", text: $name)
                field("包标识", text: $package)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                field("作者", text: $author)
                field("版本", text: $version)
                field("目标 Bundle ID", text: $target)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section("类型") {
                Picker("类型", selection: $kind) {
                    ForEach(DylixProjectStore.ProjectKind.allCases, id: \.self) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
        .navigationTitle("创建项目")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("创建") {
                    switch DylixProjectStore.createProject(name: name, package: package, author: author, version: version, target: target, kind: kind) {
                    case .success(let root):
                        dismiss()
                        onCreated(root.path)
                    case .failure(let error):
                        errorMessage = error.localizedDescription
                    }
                }
            }
        }
        .alert("创建失败", isPresented: .constant(errorMessage != nil), presenting: errorMessage) { _ in
            Button("好", role: .cancel) { errorMessage = nil }
        } message: { message in Text(message) }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(title, text: text)
                .accessibilityLabel(title)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Open project sheet

struct DylixOpenProjectSheet: View {
    @Binding var path: NavigationPath
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                entry("接收的文件", icon: "tray", destination: .incoming)
                entry("从文件或压缩包导入", icon: "folder", destination: .importFiles)
                entry("从 Git 仓库克隆", icon: "arrow.down.to.line", destination: .cloneGit)
            }
            .navigationTitle("打开项目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func entry(_ title: String, icon: String, destination: DylixProjectDestination) -> some View {
        Button {
            dismiss()
            path.append(destination)
        } label: {
            Label(title, systemImage: icon).frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
    }
}

// MARK: - Project import and receive

struct DylixProjectImportView: View {
    let open: (String) -> Void
    @State private var importer = DylixCompilerController()
    @State private var showArchivePicker = false
    @State private var showSourcePicker = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            Button { showArchivePicker = true } label: {
                Label("选择压缩包", systemImage: "archivebox")
            }
            Button { showSourcePicker = true } label: {
                Label("选择源码及配置文件", systemImage: "doc.on.doc")
            }
            Button { importer.loadDocumentsProject() } label: {
                Label("从 App 内工程目录载入", systemImage: "folder")
            }
        }
        .navigationTitle("导入项目")
        .navigationBarTitleDisplayMode(.inline)
        .background(DylixImporterHost(importer: importer, open: open).allowsHitTesting(false))
        // Separate modifiers on separate views so SwiftUI presents the right
        // picker and selection mode even when switching immediately after cancel.
        .sheet(isPresented: $showArchivePicker) {
            DylixDocumentImportPicker(contentTypes: [.item]) { urls in
                showArchivePicker = false
                guard let url = urls.first else { return }
                importer.importArchiveURL(url)
            } onCancel: {
                showArchivePicker = false
            }
        }
        .sheet(isPresented: $showSourcePicker) {
            DylixDocumentImportPicker(contentTypes: [.item], allowsMultipleSelection: true) { urls in
                showSourcePicker = false
                importer.import(urls)
            } onCancel: {
                showSourcePicker = false
            }
        }
        .alert("无法读取所选文件", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }
}

struct DylixIncomingProjectsView: View {
    let open: (String) -> Void
    @State private var importer = DylixCompilerController()
    @State private var records: [DylixIncomingRecord] = []
    @State private var loaded = false
    @State private var selected: DylixIncomingRecord?
    @State private var showSavedFiles = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        List {
            if !loaded {
                ProgressView()
            } else if records.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("暂未收到文件", systemImage: "tray")
                        .font(.headline)
                    Text("在文件 App 或其他应用中分享文件，并选择 Dylix。")
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            } else {
                ForEach(records) { record in
                    Button {
                        selected = record
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(record.name).foregroundStyle(.primary)
                            Text(record.detail).font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Section {
                Button { showSavedFiles = true } label: {
                    Label("从文件 App 添加", systemImage: "folder.badge.plus")
                }
            } footer: {
                if TFShareContainer() == nil {
                    Text("如果分享时提示共享容器不可用，先用「选择保存位置」保存文件，再从这里添加。")
                }
            }
        }
        .navigationTitle("接收的文件")
        .navigationBarTitleDisplayMode(.inline)
        .background(DylixImporterHost(importer: importer, open: open).allowsHitTesting(false))
        .task {
            DylixProjectReceipts.drainPending()
            await reload()
        }
        .refreshable {
            DylixProjectReceipts.drainPending()
            await reload()
        }
        .sheet(isPresented: $showSavedFiles) {
            DylixDocumentImportPicker(contentTypes: [.item], allowsMultipleSelection: true) { urls in
                showSavedFiles = false
                for url in urls { DylixProjectReceipts.stage(url) }
            } onCancel: {
                showSavedFiles = false
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active { Task { await reload() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .dylixProjectFileReceived)) { _ in
            Task { await reload() }
        }
        .confirmationDialog("处理接收的文件", isPresented: Binding(
            get: { selected != nil }, set: { if !$0 { selected = nil } }
        ), titleVisibility: .visible, presenting: selected) { record in
            if DylixProjectReceipts.isProjectFile(record.url) || ["archive", "project", "headers"].contains(record.kind) {
                Button("导入为新项目") { importRecord(record) }
            } else {
                Button("打开文件详情") { showDetails(record) }
            }
            Button("分享文件") { shareRecord(record) }
        } message: { record in
            Text(record.name)
        }
    }

    private func importRecord(_ record: DylixIncomingRecord) {
        guard !importer.importInProgress else { return }
        DispatchQueue.main.async {
            if DylixProjectReceipts.isArchive(record.url) || ["archive", "project", "headers"].contains(record.kind) {
                importer.importArchiveURL(record.url)
            } else {
                importer.import([record.url])
            }
        }
    }

    private func showDetails(_ record: DylixIncomingRecord) {
        DispatchQueue.main.async {
            guard let host = DylixApp.topHostViewController() else { return }
            TFIncomingPresent(host, ["id": record.id, "name": record.name, "path": record.url.path,
                                     "detail": record.detail, "kind": record.kind, "bytes": record.bytes])
        }
    }

    private func shareRecord(_ record: DylixIncomingRecord) {
        DispatchQueue.main.async {
            guard let host = importer.presentationHost else { return }
            let activity = UIActivityViewController(activityItems: [record.url], applicationActivities: nil)
            activity.popoverPresentationController?.sourceView = host.view
            activity.popoverPresentationController?.sourceRect = host.view.bounds
            host.present(activity, animated: true)
        }
    }

    private func reload() async {
        records = await Task.detached(priority: .utility) {
            TFIncomingRecords().compactMap { row in
                guard let id = row["id"] as? String, let name = row["name"] as? String,
                      let path = row["path"] as? String, let detail = row["detail"] as? String,
                      let kind = row["kind"] as? String, let bytes = row["bytes"] as? Int64 else { return nil }
                return DylixIncomingRecord(id: id, name: name, url: URL(fileURLWithPath: path),
                                           detail: detail, kind: kind, bytes: bytes)
            }
        }.value
        loaded = true
    }
}

private struct DylixIncomingRecord: Identifiable, Sendable {
    let id: String
    let name: String
    let url: URL
    let detail: String
    let kind: String
    let bytes: Int64
}

private struct DylixImporterHost: UIViewControllerRepresentable {
    let importer: DylixCompilerController
    let open: (String) -> Void

    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        controller.view.backgroundColor = .clear
        importer.presentationHost = controller
        importer.importCompletion = { root in
            if let root { open(root) }
        }
    }
}

struct DylixGitView: UIViewControllerRepresentable {
    let makeController: () -> UIViewController
    var close: (() -> Void)? = nil

    func makeUIViewController(context: Context) -> UINavigationController {
        let root = makeController()
        if let close {
            root.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { _ in close() })
        }
        return UINavigationController(rootViewController: root)
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}
}

struct DylixGitCloneView: UIViewControllerRepresentable {
    let open: (String) -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        TMCGitCloneController(DylixProjectStore.projectsURL.path, open)
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}


/// UIKit document picker bridge used instead of SwiftUI's fileImporter for imports.
/// The picker returns app-local copies, avoiding security-scope lifetime bugs in
/// callers that hand URLs to asynchronous import pipelines.
struct DylixDocumentImportPicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    var allowsMultipleSelection = false
    let onPick: ([URL]) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
        picker.allowsMultipleSelection = allowsMultipleSelection
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onCancel: onCancel) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        let onCancel: () -> Void
        init(onPick: @escaping ([URL]) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}
