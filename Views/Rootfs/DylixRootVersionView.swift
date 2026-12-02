//
//  DylixRootVersionView.swift
//  DylixApp
//
//  Official Linux version picker — SwiftUI port of Dylix's
//  `DylixRootCatalogPage` (`TFAIISHRootCatalogUI.m`, Build255).
//
//  Two fixed official versions only (SHA-256 pinned in
//  `DylixRootCatalog`); no custom rootfs is ever accepted. Switching
//  prepares the new version as a snapshot and schedules a restore at
//  the next boot, after a verified backup of the current environment
//  (`DylixRootCatalog.scheduleRootVersion`). The live rootfs must
//  already exist — open the terminal once first.
//
//  Session key: the standalone terminal's session, "local-terminal"
//  (Dylix's own fallback in `TFAIISHSettingsController`). The
//  selection is stored per that key as `DylixRootVersion-<key>`.
//

import SwiftUI

struct DylixRootVersionView: View {
    @StateObject private var viewModel = DylixRootVersionViewModel()

    var body: some View {
        List {
            ForEach(DylixRootCatalog.catalog, id: \.id) { entry in
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Alpine \(entry.version)")
                                .font(.headline)
                            Spacer()
                            if entry.bundled {
                                Text("内置").font(.caption2).foregroundStyle(.secondary)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.12)).clipShape(Capsule())
                            }
                        }
                        Text(viewModel.statusLine(for: entry))
                            .font(.caption).foregroundStyle(.secondary)
                        Text("SHA-256 \(entry.sha256)")
                            .font(.caption2).foregroundStyle(.tertiary)
                            .lineLimit(2)
                        if viewModel.downloadingId == entry.id {
                            ProgressView(value: viewModel.progress)
                        }
                        HStack {
                            if !(viewModel.cache[entry.id]?.cached ?? false), !entry.bundled {
                                Button("下载") { viewModel.download(entry) }
                                    .disabled(viewModel.downloadingId != nil)
                            }
                            if viewModel.isSelected(entry) {
                                Text("当前选择").font(.caption).foregroundStyle(.green)
                            } else {
                                Button("准备并预约切换") { viewModel.confirmSwitch = entry }
                                    .disabled(viewModel.downloadingId != nil)
                            }
                            if !entry.bundled,
                               (viewModel.cache[entry.id]?.cached ?? false) {
                                Button("删除归档", role: .destructive) {
                                    viewModel.deleteArchive(entry)
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            Section {
                Text("仅下载 Alpine 官方固定版本，逐字节 SHA-256 校验后暂存；不接受自定义 rootfs。选择版本会预约下次启动前切换，先备份当前环境，可从环境快照恢复。3.22 开发工具请从其官方签名 apk 源安装；内置开发离线包仅适配 3.21。逆向包使用独立根目录。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message = viewModel.resultMessage {
                Section {
                    Text(message).font(.callout)
                        .foregroundColor(viewModel.lastSuccess ? .green : .red)
                }
            }
        }
        .navigationTitle("官方 Linux 版本")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { viewModel.refresh() }
        .alert("准备并预约切换 Linux 版本？",
               isPresented: Binding(get: { viewModel.confirmSwitch != nil },
                                    set: { if !$0 { viewModel.confirmSwitch = nil } }),
               presenting: viewModel.confirmSwitch) { entry in
            Button("取消", role: .cancel) {}
            Button("准备版本") { viewModel.scheduleSwitch(entry) }
        } message: { entry in
            Text("先校验官方归档并导入独立 fakefs，再安排下次重启切换。当前环境保持运行；切换前完整备份，可恢复快照。请先打开一次本会话终端创建环境。")
        }
    }
}

@MainActor
final class DylixRootVersionViewModel: ObservableObject {
    struct CacheRow { var cached = false; var bytes: Int64 = 0 }
    @Published var cache: [String: CacheRow] = [:]
    @Published var downloadingId: String?
    @Published var progress = 0.0
    @Published var resultMessage: String?
    @Published var lastSuccess = false
    @Published var confirmSwitch: DylixRootEntry?

    /// Standalone terminal session (Dylix fallback).
    let sessionKey = DylixRootCatalog.sessionKey(for: "local-terminal")

    var selection: DylixRootEntry {
        DylixRootCatalog.shared.selection(sessionKey: sessionKey)
    }

    func isSelected(_ entry: DylixRootEntry) -> Bool { selection == entry }

    func statusLine(for entry: DylixRootEntry) -> String {
        let row = cache[entry.id] ?? CacheRow()
        let state = row.cached ? "已校验可用" : "待下载"
        let size = ByteCountFormatter.string(fromByteCount: row.bytes, countStyle: .file)
        return "\(state) · \(size)"
    }

    func refresh() {
        for entry in DylixRootCatalog.catalog {
            let info = DylixRootCatalog.shared.cacheInfo(for: entry.id)
            cache[entry.id] = CacheRow(
                cached: (info["cached"] as? Bool) ?? false,
                bytes: (info["bytes"] as? NSNumber)?.int64Value ?? 0)
        }
    }

    func download(_ entry: DylixRootEntry) {
        downloadingId = entry.id
        progress = 0
        DylixRootCatalog.shared.download(entry.id, progress: { [weak self] value in
            Task { @MainActor in self?.progress = value }
        }, completion: { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                self.downloadingId = nil
                self.refresh()
                if let error {
                    self.lastSuccess = false
                    self.resultMessage = "下载未完成：\(error.localizedDescription)"
                } else {
                    self.lastSuccess = true
                    self.resultMessage = "已下载并校验：Alpine \(entry.version)"
                }
            }
        })
    }

    func deleteArchive(_ entry: DylixRootEntry) {
        do {
            try DylixRootCatalog.shared.removeArchive(entry.id)
            lastSuccess = true
            resultMessage = "已删除已下载归档与续传数据（未删除任何已安装环境、快照或项目）。"
        } catch {
            lastSuccess = false
            resultMessage = "未删除：\(error.localizedDescription)"
        }
        refresh()
    }

    func scheduleSwitch(_ entry: DylixRootEntry) {
        DylixRootCatalog.shared.scheduleRootVersion(entry.id, sessionKey: sessionKey) { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.lastSuccess = false
                    self.resultMessage = "未安排切换：\(error.localizedDescription)"
                } else {
                    self.lastSuccess = true
                    self.resultMessage = "已安排版本切换：重新启动 App 后打开终端执行；在环境页可取消安排或恢复快照。"
                }
                self.refresh()
            }
        }
    }
}
