//  DylixBuildLogView.swift
//  Dylix — build log viewer, diagnostics list, and build results.
//
//  Ported from Studio.m (Dylix v1.1.1 Build255, a5564965):
//  - StudioText (logMode): monospaced 13pt log, filter segmented control
//    ["全部", "错误", "警告"] (error matches "error:" / "构建失败" /
//    "BUILD FAILED" / "package error", 3 lines of context after a match;
//    warning matches "warning:"), "回到底部" button when scrolled up > 80pt,
//    long-press → 复制全部日志, "完成" dismisses.
//  - RenderBuildLog colours: green for "BUILD SUCCEEDED" / "构建成功" /
//    "生成文件：", red for "BUILD FAILED" / "构建失败" / "error:", orange for
//    "warning:", secondary for "[...]" lines; 13pt semibold for the
//    success/failure/product/signature lines.
//  - Log source: UserDefaults "StudioBuild-<lastPathComponent>" → build dir,
//    build.log inside; empty state: "准备就绪。构建后可在这里查看和分享日志。
//    产物请从“查看构建结果”导出。"
//  - StudioBuildResults: 2 sections ("本次构建" summary + "产物与构建记录"
//    files). Summary rows: 项目 / 状态 ("构建通过 · 运行待验证" / "构建失败，
//    请查看日志和报告" / "构建报告缺失" / "暂无构建结果") / 方案·优化 /
//    编译器·SDK / 开始时间 / 完成时间 / 构建耗时 / 文件合计 (or 报告修改时间).
//    Files sorted dylib first, then deb, then name; text files ≤ 2 MB open in
//    the text viewer, others share. report.json carries provenance.
//  - Diagnostics (StudioEditor diagnostics): lines with error:/warning: in
//    build.log, parsed as file:line:column, tap jumps into the editor.

import SwiftUI
import UIKit

// MARK: - Shared log loading

enum DylixBuildLog {
    /// Last build directory for a project (UserDefaults "StudioBuild-<folder>").
    static func buildDirectory(for project: DylixProject) -> URL? {
        guard let saved = UserDefaults.standard.string(forKey: "StudioBuild-\(project.folderName)") else { return nil }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent(saved)
        return FileManager.default.fileExists(atPath: dir.path) ? dir : nil
    }

    static func logText(for project: DylixProject) -> String {
        guard let dir = buildDirectory(for: project),
              let text = try? String(contentsOf: dir.appendingPathComponent("build.log"), encoding: .utf8)
        else {
            return "准备就绪。构建后可在这里查看和分享日志。产物请从“查看构建结果”导出。"
        }
        return text
    }

    static func report(for project: DylixProject) -> [String: Any]? {
        guard let dir = buildDirectory(for: project),
              let data = try? Data(contentsOf: dir.appendingPathComponent("report.json")),
              let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return value
    }

    /// Diagnostics parsed from the log: "file:line:col: error:/warning: message".
    static func diagnostics(for project: DylixProject) -> [DylixDiagnostic] {
        var out: [DylixDiagnostic] = []
        for line in logText(for: project).components(separatedBy: "\n") {
            let severity: String
            if line.contains("error:") || line.contains("构建失败") || line.contains("BUILD FAILED") { severity = "error" }
            else if line.contains("warning:") { severity = "warning" }
            else { continue }
            // file:line:col: message — file part may contain ":" on Windows paths;
            // Dylix logs are iOS paths, so split from the right on digit groups.
            let parts = line.components(separatedBy: ":")
            guard parts.count >= 4,
                  let lineNo = Int(parts[parts.count - 3].trimmingCharacters(in: .whitespaces)),
                  let colNo = Int(parts[parts.count - 2].trimmingCharacters(in: .whitespaces)) else {
                out.append(DylixDiagnostic(file: "", line: 0, column: 0, message: line, severity: severity))
                continue
            }
            let file = parts.dropLast(3).joined(separator: ":")
            let message = parts.last ?? ""
            out.append(DylixDiagnostic(file: file, line: max(1, lineNo), column: max(1, colNo),
                                       message: message.trimmingCharacters(in: .whitespaces), severity: severity))
        }
        return out
    }
}

// MARK: - Log viewer (StudioText logMode)

struct DylixLogView: View {
    let project: DylixProject
    @Environment(\.dismiss) private var dismiss
    @State private var filter: LogFilter = .all
    @State private var logText: String = ""
    @State private var showCopied = false

    enum LogFilter: Int, CaseIterable {
        case all = 0, errors = 1, warnings = 2
        var label: String {
            switch self { case .all: return "全部"; case .errors: return "错误"; case .warnings: return "警告" }
        }
    }

    private var displayedText: String {
        switch filter {
        case .all: return logText
        case .errors, .warnings:
            var lines: [String] = []
            var context = 0
            for line in logText.components(separatedBy: "\n") {
                let match = filter == .errors
                    ? (line.contains("error:") || line.contains("构建失败") || line.contains("BUILD FAILED") || line.contains("package error"))
                    : line.contains("warning:")
                if match { context = 3 }
                if context > 0 { lines.append(line); context -= 1 }
            }
            return lines.isEmpty ? "当前没有匹配的诊断" : lines.joined(separator: "\n")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("过滤", selection: $filter) {
                ForEach(LogFilter.allCases, id: \.self) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            DylixColoredLogText(text: displayedText)
        }
        .navigationTitle("构建日志")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("完成") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("复制全部日志") {
                        UIPasteboard.general.string = displayedText
                        showCopied = true
                    }
                } label: { Image(systemName: "square.and.arrow.up") }
            }
        }
        .alert("已复制", isPresented: $showCopied) {
            Button("好", role: .cancel) {}
        }
        .onAppear { logText = DylixBuildLog.logText(for: project) }
    }
}

/// Log text with Studio.m RenderBuildLog colours, in a scrolling view.
struct DylixColoredLogText: View {
    let text: String

    var body: some View {
        ScrollView {
            Text(attributed)
                .font(DylixTheme.logFont)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .textSelection(.enabled)
        }
    }

    private var attributed: AttributedString {
        var result = AttributedString()
        for line in text.components(separatedBy: "\n") {
            var part = AttributedString(line + "\n")
            let color: Color
            if line.contains("BUILD SUCCEEDED") || line.contains("构建成功") || line.contains("生成文件：") {
                color = .green
            } else if line.contains("BUILD FAILED") || line.contains("构建失败") || line.contains("error:") {
                color = .red
            } else if line.contains("warning:") {
                color = .orange
            } else if line.hasPrefix("[") {
                color = .secondary
            } else {
                color = .primary
            }
            part.foregroundColor = color
            if line.contains("构建成功") || line.contains("构建失败") || line.contains("生成文件：") || line.contains("签名状态：") {
                part.font = .system(size: 13, weight: .semibold, design: .monospaced)
            }
            result += part
        }
        return result
    }
}

// MARK: - Diagnostics list

struct DylixDiagnosticsView: View {
    let project: DylixProject
    var onJump: (DylixDiagnostic) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var diagnostics: [DylixDiagnostic] = []

    var body: some View {
        List {
            if diagnostics.isEmpty {
                Text("当前没有诊断。构建后，错误与警告会列在这里。")
                    .foregroundStyle(DylixTheme.secondaryText)
            } else {
                ForEach(diagnostics, id: \.self) { diagnostic in
                    Button {
                        dismiss()
                        onJump(diagnostic)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(diagnostic.message.isEmpty ? diagnostic.severity : diagnostic.message)
                                .font(DylixTheme.bodyFont)
                                .foregroundStyle(diagnostic.severity == "error" ? Color.red : Color.orange)
                            if !diagnostic.file.isEmpty {
                                Text("\(diagnostic.file):\(diagnostic.line):\(diagnostic.column)")
                                    .font(DylixTheme.logFont)
                                    .foregroundStyle(DylixTheme.secondaryText)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("构建诊断")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("完成") { dismiss() }
            }
        }
        .onAppear { diagnostics = DylixBuildLog.diagnostics(for: project) }
    }
}

// MARK: - Build results (StudioBuildResults)

struct DylixBuildResultsView: View {
    let project: DylixProject
    @Environment(\.dismiss) private var dismiss
    @State private var summary: [(String, String)] = []
    @State private var files: [(name: String, url: URL, bytes: Int64, date: Date)] = []
    @State private var preview: DylixTextPreview?
    @State private var shareItems: DylixShareItems?

    var body: some View {
        List {
            Section("本次构建") {
                ForEach(summary, id: \.0) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.0).font(DylixTheme.secondaryFont).foregroundStyle(DylixTheme.secondaryText)
                        Text(row.1).font(DylixTheme.bodyFont)
                    }
                }
            }
            Section {
                if files.isEmpty {
                    Text("完成构建后，这里会列出产物、日志和报告。")
                        .foregroundStyle(DylixTheme.secondaryText)
                } else {
                    ForEach(files, id: \.url) { file in
                        Button { openFile(file) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: DylixTheme.fileSymbol(for: file.name))
                                    .foregroundStyle(DylixTheme.fileColor(for: file.name))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(file.name).font(DylixTheme.bodyFont).lineLimit(2)
                                    Text("\(file.name.pathExtension.uppercased()) · \(ByteCountFormatter.string(fromByteCount: file.bytes, countStyle: .file))\n修改于 \(Self.dateString(file.date))")
                                        .font(DylixTheme.secondaryFont)
                                        .foregroundStyle(DylixTheme.secondaryText)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color(.tertiaryLabel))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                Text("产物与构建记录")
            } footer: {
                if !files.isEmpty {
                    Text("显示产物、日志、报告及修改时间。文本可打开阅读，长按文件可分享；清理构建缓存会同时移除这些结果。")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("构建结果")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("完成") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { shareItems = DylixShareItems(items: files.map(\.url)) } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(files.isEmpty)
            }
        }
        .sheet(item: $shareItems) { items in DylixMultiItemShareSheet(items: items.items) }
        .sheet(item: $preview) { preview in
            NavigationStack {
                ScrollView {
                    Text(preview.content)
                        .font(DylixTheme.codeFont)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .textSelection(.enabled)
                }
                .navigationTitle(preview.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("完成") { self.preview = nil }
                    }
                }
            }
        }
        .onAppear(perform: reload)
    }

    private struct DylixTextPreview: Identifiable {
        let id = UUID()
        let title: String
        let content: String
    }

    private static func dateString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: date)
    }

    private func reload() {
        summary = []
        files = []
        guard let dir = DylixBuildLog.buildDirectory(for: project) else {
            summary = [("项目", project.name), ("状态", "暂无构建结果")]
            return
        }
        let fm = FileManager.default
        let report = DylixBuildLog.report(for: project)
        var rows: [(String, String)] = [("项目", project.name)]
        if let report {
            let success = report["success"] as? Bool ?? false
            rows.append(("状态", success ? "构建通过 · 运行待验证" : "构建失败，请查看日志和报告"))
            if let provenance = report["provenance"] as? [String: Any], !provenance.isEmpty {
                rows.append(("方案 / 优化", "\(provenance["profile"] as? String ?? "") · \(provenance["optimization"] as? String ?? "")"))
                rows.append(("编译器 / SDK", "\(provenance["compiler"] as? String ?? "") · \(provenance["sdk"] as? String ?? "")"))
            }
            if let stamp = report["startedAt"] as? Double {
                rows.append(("开始时间", Self.dateString(Date(timeIntervalSince1970: stamp))))
            }
            if let stamp = report["finishedAt"] as? Double {
                rows.append(("完成时间", Self.dateString(Date(timeIntervalSince1970: stamp))))
            }
            if let seconds = report["durationSeconds"] as? Double {
                rows.append(("构建耗时", String(format: "%.2f 秒", seconds)))
            } else {
                let reportDate = (try? dir.appendingPathComponent("report.json").resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                rows.append(("报告修改时间", Self.dateString(reportDate)))
            }
        } else {
            rows.append(("状态", "构建报告缺失"))
        }
        var found: [(name: String, url: URL, bytes: Int64, date: Date)] = []
        if let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]) {
            for case let url as URL in enumerator {
                if url.lastPathComponent.hasPrefix(".") { enumerator.skipDescendants(); continue }
                if url.pathExtension.lowercased() == "o" { continue }
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
                if values?.isDirectory == true { continue }
                if values?.isDirectory == nil { continue }
                let relative = url.path.replacingOccurrences(of: dir.path + "/", with: "")
                found.append((name: relative, url: url,
                              bytes: Int64(values?.fileSize ?? 0),
                              date: values?.contentModificationDate ?? .distantPast))
            }
        }
        found.sort {
            let order = ["dylib", "deb"]
            let l = order.firstIndex(of: $0.name.pathExtension.lowercased()) ?? 2
            let r = order.firstIndex(of: $1.name.pathExtension.lowercased()) ?? 2
            if l != r { return l < r }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        let totalBytes = found.reduce(0) { $0 + $1.bytes }
        rows.append(("文件合计", "\(found.count) 个 · \(ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file))"))
        summary = rows
        files = found
    }

    private func openFile(_ file: (name: String, url: URL, bytes: Int64, date: Date)) {
        let textTypes: Set<String> = ["log", "json", "m", "mm", "xm", "h", "c", "cpp", "plist", "txt"]
        let isText = textTypes.contains(file.name.pathExtension.lowercased())
            || (file.name as NSString).lastPathComponent == "control"
        if isText, file.bytes <= 2 * 1024 * 1024,
           let content = try? String(contentsOf: file.url, encoding: .utf8) {
            preview = DylixTextPreview(title: file.name, content: content)
        } else {
            shareItems = DylixShareItems(items: [file.url])
        }
    }
}

private extension String {
    var pathExtension: String { (self as NSString).pathExtension }
}
