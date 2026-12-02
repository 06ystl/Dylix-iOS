//
//  DylixEnvironmentView.swift
//  DylixApp
//
//  Linux environment & snapshots page — SwiftUI port of Dylix's
//  environment page (`DXLinuxEnvironmentPage` in `TFAIISHHub.m`,
//  Build255), adapted to this tree's single-rootfs model.
//
//  The model in `DylixISHEnvironment` is: one live rootfs, an
//  inventory of snapshots under it, one pending operation at a time,
//  applied only before the next boot (`RootfsManager.applyPending`),
//  with a verified backup kept as `<root>.previous` for reset/restore.
//
//  Where the original shows per-session snapshots, this tree shows
//  the shared rootfs's snapshots; the pending row and the
//  backup/reset/restore confirmations are Dylix's.
//

import SwiftUI

struct DylixEnvironmentView: View {
    @StateObject private var viewModel = DylixEnvironmentViewModel()
    @State private var showReset = false
    @State private var showRestore = false
    @State private var showBackup = false

    var body: some View {
        List {
            Section("当前环境") {
                LabeledContent("Linux 版本") {
                    Text(viewModel.inventory.version)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("校验状态") {
                    Text(viewModel.inventory.liveValid ? "已校验" : "需要校验")
                        .foregroundStyle(viewModel.inventory.liveValid ? .green : .orange)
                }
                if let pendingText = viewModel.pendingText {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("待处理操作").font(.headline)
                        Text(pendingText)
                        Text("下次启动前执行")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("取消待处理操作", role: .destructive) {
                            viewModel.cancelPending()
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                    }
                }
            }

            Section("环境快照") {
                if viewModel.inventory.snapshots.isEmpty {
                    Text("没有可用快照").foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.inventory.snapshots, id: \.id) { snapshot in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(viewModel.snapshotTitle(snapshot)).font(.body)
                                Text("创建时间 \(snapshot.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("删除", role: .destructive) {
                                viewModel.deleteSnapshot(snapshot)
                            }
                            .buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                }
            }

            Section("环境操作") {
                Button("备份当前环境") { showBackup = true }
                Button("恢复备份") { showRestore = true }
                    .disabled(viewModel.inventory.snapshots.isEmpty)
                Button("重置当前环境", role: .destructive) { showReset = true }
                    .disabled(!viewModel.inventory.liveValid)
            }

            Section {
                Text("备份、重置与恢复都通过快照：执行前先完整备份当前环境，快照完整性在操作前校验；恢复将用上次备份替换当前环境，并保留失败快照的元数据以供排查。取消待处理操作会删除排队文件，不动当前环境。")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if let message = viewModel.resultMessage {
                Section {
                    Text(message).font(.callout)
                        .foregroundColor(viewModel.lastSuccess ? .green : .red)
                }
            }
        }
        .navigationTitle("Linux 环境")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { viewModel.refresh() }
        .alert("备份当前环境", isPresented: $showBackup) {
            Button("取消", role: .cancel) {}
            Button("备份") { viewModel.scheduleBackup() }
        } message: {
            Text("将备份当前 Linux 环境和已安装的工具。DNS 配置会在终端启动时重新挂载。")
        }
        .alert("恢复备份", isPresented: $showRestore) {
            Button("取消", role: .cancel) {}
            Button("恢复", role: .destructive) { viewModel.scheduleRestore() }
        } message: {
            Text("将用上次备份替换当前环境；当前环境先完整备份，可再恢复。")
        }
        .alert("重置当前环境", isPresented: $showReset) {
            Button("取消", role: .cancel) {}
            Button("重置", role: .destructive) { viewModel.scheduleReset() }
        } message: {
            Text("将清空当前环境为全新官方 rootfs：先备份当前环境，重置后环境清空为原始状态，不再有应用和工具，需要重新安装工具。")
        }
    }
}

@MainActor
final class DylixEnvironmentViewModel: ObservableObject {
    @Published var inventory = DylixISHEnvironment.inventory()
    @Published var resultMessage: String?
    @Published var lastSuccess = true

    /// 待处理操作的显示名（inventory.pending 是 schedule 写入的记录
    /// 字典：operation / snapshot / requestedAt；空字典 = 无待处理）。
    var pendingText: String? {
        guard !inventory.pending.isEmpty else { return nil }
        switch inventory.pending["operation"] as? String {
        case DylixISHEnvironment.Operation.backup.rawValue: return "备份当前环境"
        case DylixISHEnvironment.Operation.reset.rawValue: return "重置当前环境"
        case DylixISHEnvironment.Operation.restore.rawValue: return "恢复备份"
        default: return "环境操作"
        }
    }

    /// 快照标题：reason 是快照产生时那次操作的 rawValue
    /// （applyPending 以触发备份的操作命名），映射回操作名。
    func snapshotTitle(_ snapshot: DylixISHEnvironment.SnapshotInfo) -> String {
        switch snapshot.reason {
        case DylixISHEnvironment.Operation.backup.rawValue: return "手动备份"
        case DylixISHEnvironment.Operation.reset.rawValue: return "重置前备份"
        case DylixISHEnvironment.Operation.restore.rawValue: return "恢复前备份"
        default: return snapshot.reason.isEmpty ? snapshot.id : snapshot.reason
        }
    }

    func refresh() {
        inventory = DylixISHEnvironment.inventory()
    }

    func cancelPending() {
        do {
            try DylixISHEnvironment.cancelPending()
            lastSuccess = true
            resultMessage = "已取消待处理操作。"
        } catch {
            lastSuccess = false
            resultMessage = "取消未完成：\(error.localizedDescription)"
        }
        refresh()
    }

    func scheduleBackup() {
        schedule({ try DylixISHEnvironment.schedule(.backup) },
                 successMessage: "已安排备份，重启后执行（备份前仍可正常使用）。")
    }

    func scheduleRestore() {
        // inventory.snapshots 按 createdAt 倒序：第一项即“上次备份”。
        guard let latest = inventory.snapshots.first else { return }
        schedule({ try DylixISHEnvironment.schedule(.restore, snapshot: latest.id) },
                 successMessage: "已安排恢复备份，重启后执行（恢复前自动备份当前环境）。")
    }

    func scheduleReset() {
        schedule({ try DylixISHEnvironment.schedule(.reset) },
                 successMessage: "已安排重置，重启后执行（重置前先备份当前环境）。")
    }

    private func schedule(_ operation: () throws -> Void, successMessage: String) {
        do {
            try operation()
            lastSuccess = true
            resultMessage = successMessage
        } catch {
            lastSuccess = false
            resultMessage = "操作未安排：\(error.localizedDescription)"
        }
        refresh()
    }

    func deleteSnapshot(_ snapshot: DylixISHEnvironment.SnapshotInfo) {
        do {
            try DylixISHEnvironment.deleteSnapshot(snapshot.id)
            lastSuccess = true
            resultMessage = "已删除快照。"
        } catch {
            lastSuccess = false
            resultMessage = "删除未完成：\(error.localizedDescription)"
        }
        refresh()
    }
}
