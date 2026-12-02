//  DylixEditorView.swift
//  Dylix — project editor: file list, open-file tabs, code editing, find &
//  replace, diagnostics, build log, and the 工程操作 menu.
//
//  Ported from Studio.m (Dylix v1.1.1 Build255, a5564965):
//  - StudioFiles: file list with sort segmented control ["最近修改", "名称 A–Z"],
//    search, file rows coloured by extension (FileColor / FileSymbol).
//  - StudioEditor: open-file tabs (tabRow), UITextView editor, save on
//    leaving (MarkSaved → .studio-state.json), gutter + line numbers, build
//    log button, diagnostics jump (jumpToDiagnostic; Clang columns are UTF-8
//    bytes — DiagnosticOffset converts to UTF-16 positions).
//  - 工程操作 menu (StudioEditor.menu): 新建文件 / 重命名当前文件 / 项目设置 /
//    构建诊断 / 查找与替换 / 分享当前源码 / 分享构建结果 / AI 开发助手 /
//    源代码管理 Git.
//  - Build results (StudioBuildResults): summary rows + product files,
//    text preview ≤ 2 MB, share; report.json drives the summary.
//  - ValidateProjectOptions: manifest arrays must be string arrays, string
//    keys must be strings, packageSchemes non-empty and each one of
//    rootless/rootful/roothide.
//
//  Deliberate gaps (see lane-6 report): syntax highlighting used highlight.js
//  through a JSContext (Studio.m SyntaxTokens, Resources/Editor/highlight-*);
//  this editor is plain monospaced text until the highlight bridge lands.

import SwiftUI
import UIKit

// MARK: - Controller (shared with the workspace switcher)

/// Owns the dirty state so DylixWorkspaceView can save-before-switch:
/// leaving the editor saves; a failed save refuses the switch.
final class DylixEditorController: ObservableObject {
    /// Set by the editor view; returns false when the save fails.
    var saveIfDirty: () -> Bool = { true }
    /// Asks the editor to jump to a diagnostic (file/line/column).
    var jumpToDiagnostic: (DylixDiagnostic) -> Void = { _ in }
}

// MARK: - Editor view

struct DylixEditorView: View {
    @AppStorage("StudioFont") private var studioFont = 14
    let project: DylixProject
    @ObservedObject var controller: DylixEditorController
    @Binding var diagnosticJump: DylixDiagnostic?

    @State private var files: [URL] = []
    @State private var sortNewestFirst = true
    @State private var fileSearch = ""
    @State private var opened: [URL] = []
    @State private var currentFile: URL?
    @State private var text = ""
    @State private var isDirty = false
    @State private var showFindReplace = false
    @State private var showLog = false
    @State private var showBuildResults = false
    @State private var showProjectSettings = false
    @State private var showNewFile = false
    @State private var newFileName = ""
    @State private var showRename = false
    @State private var renameText = ""
    @State private var showDiagnostics = false
    @State private var showBuild = false
    @State private var errorMessage: String?
    @State private var shareItems: DylixShareItems?
    @State private var showGit = false
    @State private var pendingJump: DylixDiagnostic?

    private var visibleFiles: [URL] {
        var list = files
        if !fileSearch.isEmpty {
            list = list.filter { $0.lastPathComponent.localizedCaseInsensitiveContains(fileSearch) }
        }
        if sortNewestFirst {
            list.sort { modificationDate(of: $0) > modificationDate(of: $1) }
        } else {
            list.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        }
        return list
    }

    var body: some View {
        VStack(spacing: 0) {
            // Open-file tabs (StudioEditor tabRow).
            if !opened.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(opened, id: \.self) { file in
                            DylixEditorTab(file: file, isCurrent: file == currentFile,
                                           isDirty: isDirty && file == currentFile) {
                                open(file)
                            } onClose: {
                                close(file)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .frame(height: 36)
                .background(Color(.secondarySystemBackground))
            }
            if let current = currentFile {
                DylixCodeTextView(text: $text, onChange: { isDirty = true },
                                  fontSize: codeFontSize, pendingJump: pendingJump)
                statusBar(for: current)
            } else {
                // File list doubles as the empty state (StudioFiles).
                fileList
            }
        }
        .onChange(of: diagnosticJump) { jump in
            guard let jump else { return }
            jumpToDiagnostic(jump)
            diagnosticJump = nil
        }
        .navigationTitle(currentFile?.lastPathComponent ?? project.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showLog = true } label: { Image(systemName: "scroll") }
                    .accessibilityLabel("构建日志")
                Button {
                    if save() { showBuild = true }
                } label: { Image(systemName: "hammer") }
                    .accessibilityLabel("构建")
                Menu {
                    Button("新建文件") { newFileName = ""; showNewFile = true }
                    Button("重命名当前文件") {
                        renameText = currentFile?.lastPathComponent ?? ""
                        showRename = true
                    }.disabled(currentFile == nil)
                    Button("项目设置") { showProjectSettings = true }
                    Button("构建诊断") { showDiagnostics = true }
                    Button("查找与替换") { showFindReplace = true }.disabled(currentFile == nil)
                    Button("分享当前源码") { shareCurrentSource() }.disabled(currentFile == nil)
                    Button("分享构建结果") { showBuildResults = true }
                    Button("AI 开发助手") {
                        NotificationCenter.default.post(name: Notification.Name("dylixShowChat"), object: nil)
                    }
                    Button("源代码管理 Git") { showGit = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("工程操作")
            }
        }
        .sheet(isPresented: $showFindReplace) {
            NavigationStack {
                DylixFindReplaceView(text: $text, onReplaceAll: { isDirty = true })
            }
        }
        .sheet(isPresented: $showLog) {
            NavigationStack { DylixLogView(project: project) }
        }
        .sheet(isPresented: $showBuildResults) {
            NavigationStack { DylixBuildResultsView(project: project) }
        }
        .sheet(isPresented: $showProjectSettings) {
            NavigationStack { DylixProjectSettingsView(project: project) }
        }
        .sheet(isPresented: $showDiagnostics) {
            NavigationStack { DylixDiagnosticsView(project: project) { jumpToDiagnostic($0) } }
        }
        .sheet(isPresented: $showBuild) {
            NavigationStack { DylixProjectBuildSheet(project: project) }
        }
        .sheet(isPresented: $showGit) {
            DylixGitView(makeController: { TMCGitController(project.root.path) { reloadFiles() } },
                         close: { showGit = false })
        }
        .alert("新建文件", isPresented: $showNewFile) {
            TextField("文件名，如 Tweak.m", text: $newFileName)
            Button("取消", role: .cancel) {}
            Button("创建") { createFile() }
        }
        .alert("重命名当前文件", isPresented: $showRename) {
            TextField("新文件名", text: $renameText)
            Button("取消", role: .cancel) {}
            Button("保存") { renameCurrentFile() }
        }
        .alert("操作未完成", isPresented: .constant(errorMessage != nil), presenting: errorMessage) { _ in
            Button("好", role: .cancel) { errorMessage = nil }
        } message: { message in Text(message) }
        .sheet(item: $shareItems) { items in
            DylixMultiItemShareSheet(items: items.items)
        }
        .onAppear {
            controller.saveIfDirty = { save() }
            controller.jumpToDiagnostic = { jumpToDiagnostic($0) }
            reloadFiles()
        }
        .onDisappear { _ = save() }
    }

    // MARK: - File list

    private var fileList: some View {
        VStack(spacing: 0) {
            Picker("排序", selection: $sortNewestFirst) {
                Text("最近修改").tag(true)
                Text("名称 A–Z").tag(false)
            }
            .pickerStyle(.segmented)
            .padding(12)
            List {
                ForEach(visibleFiles, id: \.self) { file in
                    HStack(spacing: 12) {
                        Image(systemName: DylixTheme.fileSymbol(for: file.path))
                            .foregroundStyle(DylixTheme.fileColor(for: file.path))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.lastPathComponent).font(DylixTheme.bodyFont)
                            Text(Self.fileDetail(file))
                                .font(DylixTheme.secondaryFont)
                                .foregroundStyle(DylixTheme.secondaryText)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { open(file) }
                }
            }
            .listStyle(.plain)
            .searchable(text: $fileSearch, prompt: "搜索文件")
        }
    }

    private var codeFontSize: CGFloat {
        CGFloat(studioFont == 0 ? 14 : studioFont)
    }

    private func statusBar(for file: URL) -> some View {
        HStack {
            Text(file.lastPathComponent)
                .font(DylixTheme.secondaryFont)
            Spacer()
            Text(isDirty ? "未保存" : DylixProjectRow.savedLabel(modificationDate(of: file)))
                .font(DylixTheme.secondaryFont)
                .foregroundStyle(DylixTheme.secondaryText)
            Button(isDirty ? "保存" : "已保存") { _ = save() }
                .disabled(!isDirty)
                .font(DylixTheme.secondaryFont)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemBackground))
    }

    // MARK: - File operations

    private func reloadFiles() {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: project.root, includingPropertiesForKeys: [.isDirectoryKey]) else { return }
        var found: [URL] = []
        for case let url as URL in enumerator {
            if url.lastPathComponent.hasPrefix(".") { enumerator.skipDescendants(); continue }
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true { continue }
            found.append(url)
        }
        files = found
    }

    private func modificationDate(of url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    static func fileDetail(_ file: URL) -> String {
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
        return "\(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)) · \(DylixProjectRow.savedLabel(date))"
    }

    private func open(_ file: URL) {
        if !save() { return }
        if let data = try? Data(contentsOf: file),
           let content = String(data: data, encoding: .utf8) {
            currentFile = file
            text = content
            isDirty = false
            if !opened.contains(file) { opened.append(file) }
            DylixProjectStore.recordRecent(project.root)
        } else {
            errorMessage = "无法以文本打开“\(file.lastPathComponent)”。"
        }
    }

    private func close(_ file: URL) {
        if file == currentFile, !save() { return }
        opened.removeAll { $0 == file }
        if currentFile == file {
            currentFile = opened.last
            if let next = currentFile, let data = try? Data(contentsOf: next) {
                text = String(data: data, encoding: .utf8) ?? ""
                isDirty = false
            } else {
                text = ""
            }
        }
    }

    /// Saves the current file; returns false on failure (workspace then refuses
    /// to switch away — ProjectWorkspace.inc changePage).
    @discardableResult
    private func save() -> Bool {
        guard let file = currentFile, isDirty else { return true }
        do {
            try text.write(to: file, atomically: true, encoding: .utf8)
            isDirty = false
            DylixProjectStore.markSaved(project.root)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func createFile() {
        let name = newFileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains("\\") else {
            errorMessage = "请输入有效文件名。"
            return
        }
        let url = project.root.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: url.path) else {
            errorMessage = "同名文件已存在，请使用其他名称。"
            return
        }
        do {
            try "".write(to: url, atomically: true, encoding: .utf8)
            DylixProjectStore.markSaved(project.root)
            reloadFiles()
            open(url)
        } catch { errorMessage = error.localizedDescription }
    }

    private func renameCurrentFile() {
        guard let file = currentFile else { return }
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains("\\"),
              name != "MobileCompiler.json", name != "control" else {
            errorMessage = "此配置使用固定文件名，请保留名称并编辑内容。"
            return
        }
        let dest = file.deletingLastPathComponent().appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: dest.path) else {
            errorMessage = "同名文件已存在，请使用其他名称。"
            return
        }
        do {
            // Manifest references (sources / forcedIncludes / prefixHeader) move
            // with the file, with rollback on failure (Studio.m ChangeProjectFile).
            let oldRelative = file.path.replacingOccurrences(of: project.root.path + "/", with: "")
            let manifestURL = project.root.appendingPathComponent("MobileCompiler.json")
            var config = DylixProjectStore.manifest(at: project.root)
            var changed = false
            for key in ["sources", "forcedIncludes"] {
                if var paths = config[key] as? [String] {
                    var updated: [String] = []
                    for path in paths {
                        if path == oldRelative { changed = true; updated.append(name) }
                        else { updated.append(path) }
                    }
                    config[key] = updated
                }
            }
            if (config["prefixHeader"] as? String) == oldRelative {
                changed = true
                config["prefixHeader"] = name
            }
            let oldManifest = try? Data(contentsOf: manifestURL)
            try FileManager.default.moveItem(at: file, to: dest)
            if changed {
                do {
                    let data = try JSONSerialization.data(withJSONObject: config, options: .prettyPrinted)
                    try data.write(to: manifestURL, options: .atomic)
                } catch {
                    try? FileManager.default.moveItem(at: dest, to: file)
                    if let old = oldManifest { try? old.write(to: manifestURL) }
                    throw error
                }
            }
            DylixProjectStore.markSaved(project.root)
            opened = opened.map { $0 == file ? dest : $0 }
            currentFile = dest
            text = (try? String(contentsOf: dest, encoding: .utf8)) ?? text
            reloadFiles()
        } catch { errorMessage = error.localizedDescription }
    }

    private func shareCurrentSource() {
        guard let file = currentFile else { return }
        _ = save()
        shareItems = DylixShareItems(items: [file])
    }

    /// Jump to a diagnostic: open the file (if inside the project) and place
    /// the cursor at the Clang line/column (UTF-8 bytes → UTF-16 offset).
    private func jumpToDiagnostic(_ diagnostic: DylixDiagnostic) {
        guard !diagnostic.file.isEmpty else { return }
        let url = project.root.appendingPathComponent(diagnostic.file)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        open(url)
        // Offset conversion lives in DylixCodeTextView via the pending jump.
        pendingJump = diagnostic
    }
}

// MARK: - Share sheet helper

/// Identifiable wrapper so a share sheet can be driven by `.sheet(item:)`.
struct DylixShareItems: Identifiable {
    let id = UUID()
    let items: [Any]
}

// MARK: - Editor tab chip

struct DylixEditorTab: View {
    let file: URL
    let isCurrent: Bool
    let isDirty: Bool
    var onSelect: () -> Void
    var onClose: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: DylixTheme.fileSymbol(for: file.path))
                .font(.system(size: 11))
                .foregroundStyle(DylixTheme.fileColor(for: file.path))
            Text(file.lastPathComponent)
                .font(DylixTheme.secondaryFont)
                .lineLimit(1)
            if isDirty {
                Circle().fill(DylixTheme.accent).frame(width: 6, height: 6)
            }
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isCurrent ? DylixTheme.cardBackground : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onTapGesture(perform: onSelect)
    }
}

// MARK: - Code text view (UITextView + line-number gutter)

/// UITextView wrapped for SwiftUI, with a line-number gutter that follows
/// scrolling. Deliberate scope: plain monospaced text. The original's
/// highlight.js token colours (Studio.m SyntaxTokens) are a later bridge step.
struct DylixCodeTextView: UIViewRepresentable {
    @Binding var text: String
    var onChange: () -> Void
    var fontSize: CGFloat
    /// A diagnostic to jump to after the next layout (set by the editor).
    var pendingJump: DylixDiagnostic? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.showsVerticalScrollIndicator = true
        let gutter = UILabel()
        gutter.numberOfLines = 0
        gutter.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        gutter.textColor = .secondaryLabel
        gutter.textAlignment = .right
        gutter.translatesAutoresizingMaskIntoConstraints = false
        let textView = UITextView()
        textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.autocapitalizationType = .none
        textView.autocorrectionType = .no
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        // The outer UIScrollView does the scrolling; the text view sizes to
        // its content so the stack (and the gutter) grow with the text.
        textView.isScrollEnabled = false
        textView.delegate = context.coordinator
        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 8, bottom: 12, right: 12)
        textView.textContainer.lineFragmentPadding = 0
        let stack = UIStackView(arrangedSubviews: [gutter, textView])
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .top
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.widthAnchor),
            gutter.widthAnchor.constraint(equalToConstant: 44),
        ])
        context.coordinator.gutter = gutter
        context.coordinator.textView = textView
        context.coordinator.scrollView = scroll
        scroll.delegate = context.coordinator
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        let coordinator = context.coordinator
        if let textView = coordinator.textView {
            if textView.font?.pointSize != fontSize {
                let font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
                textView.font = font
                coordinator.gutter?.font = font
            }
            if textView.text != text {
                textView.text = text
                coordinator.updateGutter()
            }
        }
        // Jump once per distinct diagnostic (updateUIView re-runs often).
        if let jump = pendingJump, coordinator.lastJumped != jump {
            coordinator.lastJumped = jump
            coordinator.jump(to: jump)
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate, UIScrollViewDelegate {
        var parent: DylixCodeTextView
        var lastJumped: DylixDiagnostic?
        weak var gutter: UILabel?
        weak var textView: UITextView?
        weak var scrollView: UIScrollView?

        init(_ parent: DylixCodeTextView) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            updateGutter()
            parent.onChange()
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            // Gutter is inside the same stack; numbers scroll with the text.
        }

        func updateGutter() {
            guard let textView else { return }
            let lines = max(1, textView.text.components(separatedBy: "\n").count)
            gutter?.text = (1...lines).map(String.init).joined(separator: "\n")
        }

        /// Clang columns count UTF-8 bytes; UITextView counts UTF-16 units.
        func jump(to diagnostic: DylixDiagnostic) {
            guard let textView else { return }
            let text = textView.text ?? ""
            let offset = DylixEditorView.utf16Offset(in: text, line: diagnostic.line, column: diagnostic.column)
            let range = NSRange(location: min(offset, (text as NSString).length), length: 0)
            textView.selectedRange = range
            textView.scrollRangeToVisible(range)
        }
    }
}

extension DylixEditorView {
    /// Studio.m DiagnosticOffset: walk lines, then consume UTF-8 bytes per column.
    static func utf16Offset(in text: String, line: Int, column: Int) -> Int {
        let ns = text as NSString
        var row = 1
        var at = 0
        while at < ns.length && row < line {
            if ns.character(at: at) == 10 { row += 1 }  // "\n"
            at += 1
        }
        var remaining = column > 0 ? column - 1 : 0
        while at < ns.length && remaining > 0 && ns.character(at: at) != 10 {
            let c = ns.character(at: at)
            var width = 1
            var bytes = c < 0x80 ? 1 : c < 0x800 ? 2 : 3
            if CFStringIsSurrogateHighCharacter(c), at + 1 < ns.length,
               CFStringIsSurrogateLowCharacter(ns.character(at: at + 1)) {
                width = 2; bytes = 4
            }
            if remaining < bytes { break }
            remaining -= bytes
            at += width
        }
        return at
    }
}

// MARK: - Find & replace (StudioEditor.search)

/// 查找下一个 / 替换并查找下一个 / 全部替换 — StudioEditor.search's 3 modes.
struct DylixFindReplaceView: View {
    @Binding var text: String
    var onReplaceAll: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var replacement = ""
    @State private var message: String?
    @State private var searchOffset = 0

    var body: some View {
        Form {
            Section {
                TextField("查找", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("替换为", text: $replacement)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section {
                Button("查找下一个") { findNext() }
                Button("替换并查找下一个") { replaceAndFindNext() }
                Button("全部替换") { replaceAll() }
            }
            if let message {
                Section { Text(message).font(DylixTheme.secondaryFont).foregroundStyle(DylixTheme.secondaryText) }
            }
        }
        .navigationTitle("查找与替换")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("完成") { dismiss() }
            }
        }
    }

    private func findNext() {
        guard !query.isEmpty else { return }
        let ns = text as NSString
        let range = ns.range(of: query, options: [], range: NSRange(location: min(searchOffset, ns.length), length: ns.length - min(searchOffset, ns.length)))
        if range.location != NSNotFound {
            searchOffset = range.location + range.length
            message = "找到第 \(range.location + 1) 个字符处。"
        } else {
            searchOffset = 0
            message = "没有匹配内容。"
        }
    }

    private func replaceAndFindNext() {
        guard !query.isEmpty else { return }
        let ns = text as NSString
        let range = ns.range(of: query, options: [], range: NSRange(location: min(searchOffset, ns.length), length: ns.length - min(searchOffset, ns.length)))
        if range.location != NSNotFound {
            text = ns.replacingCharacters(in: range, with: replacement)
            searchOffset = range.location + (replacement as NSString).length
            message = "已替换 1 处。"
        } else {
            searchOffset = 0
            message = "没有匹配内容。"
        }
    }

    private func replaceAll() {
        guard !query.isEmpty else { return }
        let count = text.components(separatedBy: query).count - 1
        guard count > 0 else { message = "没有匹配内容。"; return }
        text = text.replacingOccurrences(of: query, with: replacement)
        onReplaceAll()
        message = "已替换 \(count) 处，可在编辑工具中撤销。"
    }
}

// MARK: - Share sheet helper

/// Multi-item share sheet (takes [Any]); distinct from
/// Views/Chat/DylixShareSheet.swift, which is the single-URL variant with
/// the ShareKit UTI sanitizer. Renamed 2026-11-11: both were top-level
/// `struct DylixShareSheet` in the main target (duplicate type).
struct DylixMultiItemShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}


private struct DylixProjectBuildSheet: View {
    let project: DylixProject
    @Environment(\.dismiss) private var dismiss
    @State private var compiler = DylixCompiler()
    @State private var started = false
    @State private var building = true
    @State private var status = "准备构建…"
    @State private var progress = 0.0
    @State private var hasOutput = false
    @State private var cancelling = false

    var body: some View {
        List {
            Section(project.name) {
                if building { ProgressView(value: progress) }
                Text(status).accessibilityIdentifier("project.build.status")
                if building {
                    Button("取消构建", role: .destructive) {
                        cancelling = true
                        compiler.cancel()
                    }
                    .disabled(cancelling)
                }
            }
            if hasOutput {
                Section {
                    NavigationLink("构建日志") { DylixLogView(project: project) }
                    NavigationLink("查看构建结果") { DylixBuildResultsView(project: project) }
                }
            }
        }
        .navigationTitle("构建项目")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !building {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .interactiveDismissDisabled(building)
        .task { await build() }
    }

    @MainActor private func build() async {
        guard !started else { return }
        started = true
        defer { building = false }
        #if targetEnvironment(simulator) && arch(arm64)
        status = "内嵌编译链目前仅支持真机和 x86_64 模拟器，请在 iPhone 或 iPad 上构建此项目。"
        #else
        guard !TMCBuildIsRunning() else {
            status = "已有构建正在执行，请等待当前任务完成。"
            return
        }
        let result = await compiler.build(project: project.root, options: .init(onProgress: { label, fraction in
            status = cancelling ? "正在停止构建…" : label
            progress = min(max(fraction, 0), 1)
        }))
        if let directory = result.buildDirectory,
           FileManager.default.fileExists(atPath: directory.appendingPathComponent("build.log").path) {
            UserDefaults.standard.set(directory.lastPathComponent, forKey: "StudioBuild-\(project.folderName)")
            hasOutput = true
        }
        if result.success {
            status = "构建成功"
        } else if cancelling {
            status = "构建已取消"
        } else {
            status = result.report?["packageError"] as? String ?? "构建失败，请查看构建日志。"
        }
        #endif
    }
}
