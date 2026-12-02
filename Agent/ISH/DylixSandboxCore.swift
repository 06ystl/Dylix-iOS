//
//  DylixSandboxCore.swift
//  DylixApp
//
//  v2.1 unified terminal — the single live-chain sandbox core.
//
//  Everything the retired DYLIX_HAS_ISH runtime (TFAIISHRuntime) used to
//  serve, re-implemented on the ONE live execution chain:
//   - one-shot commands: ISHShellExecutor directly (the same spawn the
//     base chain's ISHExecutionCoordinator uses, with the same script
//     wrap and the session's DylixFsRouter fs_context), NOT via
//     Coordinator.execute — that API munges output for the model
//     ("\n(exit code: N)" suffixes), while Dylix tool results have their
//     own exact shape, preserved here.
//   - long-lived processes: DylixPTYSessionTable.
//   - guest file operations: shell scripts through the one-shot runner
//     (the kernel resolves symlinks/modes natively; result shapes and
//     error texts mirror the retired runtime's GuestPath layer).
//   - imports/exports/project copies: DylixProjectImport + the original
//     Documents/DylixLinuxExports layout (TFAIISHExportURL validates it).
//   - tool installs: DylixToolTiers commands started as PTY-table
//     processes (the original's async processInfo shape), with
//     DylixPinnedResourceStore fetch/verify for the archive tiers.
//   - binary analysis: the retired runtime's radare2 command lines,
//     verbatim, started as PTY-table processes.
//
//  Both chat surfaces land here: the ObjC runtime through the
//  TFAIISHRuntime façade (DylixSandboxBridge) and the Swift tools through
//  DylixObjCToolBackend directly — one core, one guest, one cwd rule
//  (DylixFsRouter.projectCwd, with the U1 binding fallback).
//

import Foundation
import CryptoKit

enum DylixSandboxCore {

    // MARK: - Availability / boot

    /// Live-chain availability: the single rootfs is installed or the
    /// kernel is already booted. (The retired runtime's `available` was a
    /// compile-time gate that was never true in this app.)
    static var available: Bool {
        RootfsManager.shared.isInstalled || ISHKernel.shared.isBooted
    }

    private static let bootLock = NSLock()

    /// Boot the one guest if needed — the same sequence the base terminal
    /// uses (installIfNeeded → boot → default mount overlay), plus the
    /// FsRouter hook install (idempotent) so Dylix-first surfaces route
    /// per-session buckets correctly too.
    static func ensureGuestReady() throws {
        if ISHKernel.shared.isBooted { return }
        bootLock.lock()
        defer { bootLock.unlock() }
        if ISHKernel.shared.isBooted { return }
        DylixFsRouter.shared.installHook()
        do {
            try RootfsManager.shared.installIfNeeded()
        } catch {
            throw DylixSandboxError.message(
                "Linux 环境安装失败：\(error.localizedDescription)")
        }
        let err = ISHKernel.shared.boot(withRootPath: RootfsManager.shared.rootfsPath.path)
        if err < 0 {
            throw DylixSandboxError.message("Linux 内核启动失败（错误 \(err)）")
        }
        RootfsManager.shared.applyDefaultMountOverlay()
    }

    static func boxError(_ error: Error) -> DylixSandboxError {
        if let sandbox = error as? DylixSandboxError { return sandbox }
        return .message(error.localizedDescription)
    }

    // MARK: - One-shot runner (raw, Dylix-shaped)

    struct RunnerOutcome {
        var output: String = ""
        var errorOutput: String = ""
        var exitCode: Int = 0
        var timedOut = false
        var cancelled = false
        var duration: TimeInterval = 0
    }

    private static let inflightLock = NSLock()
    private static var inflightPids: [String: Set<Int32>] = [:]
    private static var cancelledPids: Set<Int32> = []

    /// Run a command as a stdin script in the session's context — the
    /// ISHExecutionCoordinator wrap, without its model-facing munging.
    static func runCommand(sessionId: String, command: String,
                           timeout: TimeInterval,
                           outputData: ((Data) -> Void)? = nil) async -> RunnerOutcome {
        let cwd = DylixFsRouter.shared.projectCwd(forSession: sessionId)
        // projectCwd is a router-computed guest path ("/workspace" or
        // "/workspace/projects/<sha256 hex>") — metachar-free by
        // construction, the same invariant the Coordinator asserts.
        let script = "cd \(cwd)\n({ exec 0</dev/null; } 2>/dev/null || true; \(command)\n)\n"
        return await runScript(sessionId: sessionId, script: script,
                               timeout: timeout, outputData: outputData)
    }

    static var inflightTotal: Int {
        inflightLock.lock()
        defer { inflightLock.unlock() }
        return inflightPids.values.reduce(0) { $0 + $1.count }
    }

    /// Install the table's external running-count hook (one-shots count
    /// against the same limit as processes, as in the retired runtime).
    static func installTableHook() {
        DylixPTYSessionTable.externalRunningCount = { inflightTotal }
    }

    static func runScript(sessionId: String, script: String,
                          timeout: TimeInterval,
                          outputData: ((Data) -> Void)? = nil) async -> RunnerOutcome {
        let fsContext = DylixFsRouter.shared.context(for: sessionId)
        return await withCheckedContinuation { continuation in
            let guardBox = ResumeGuard(continuation)
            // The executor's real API (ISHShellExecutor.h) has no
            // timeout parameter and no raw-Data output callback;
            // ISHExecutionCoordinator — the base's own caller —
            // composes both itself: spawn /bin/sh with the script as
            // stdinData, mirror the line callback for streamed output,
            // and enforce the deadline with a work item that kills the
            // process group. This runner mirrors that composition,
            // keeping Dylix's own outcome shape. The line mirror also
            // feeds the timeout outcome: a process killed by the work
            // item never delivers its completion, so the partial
            // output is what the line callback already handed us.
            let mirrorLock = NSLock()
            var mirror: [String] = []
            var timeoutWork: DispatchWorkItem?
            let pid = ISHShellExecutor.executeExecutable(
                "/bin/sh",
                arguments: nil,
                environment: nil,
                stdinData: Data(script.utf8),
                fsContext: fsContext,
                lineCallback: { line, _ in
                    mirrorLock.lock()
                    mirror.append(line)
                    mirrorLock.unlock()
                    // Lines arrive without their newline; streamed
                    // chunks re-add it (the completion's output /
                    // errorOutput stay the authoritative text).
                    outputData?(Data((line + "\n").utf8))
                },
                completion: { result in
                    timeoutWork?.cancel()
                    guard guardBox.claim() else { return }
                    var outcome = RunnerOutcome()
                    outcome.output = result.output
                    outcome.errorOutput = result.errorOutput
                    outcome.duration = result.duration
                    outcome.timedOut = result.error == .timeout
                    inflightLock.lock()
                    outcome.cancelled = cancelledPids.contains(result.pid)
                    if outcome.cancelled { cancelledPids.remove(result.pid) }
                    inflightPids[sessionId]?.remove(result.pid)
                    inflightLock.unlock()
                    if outcome.timedOut {
                        ISHShellExecutor.finalizeTimedOutPid(result.pid)
                        outcome.exitCode = 137
                    } else if outcome.cancelled {
                        outcome.exitCode = 137
                    } else {
                        outcome.exitCode = Int(result.exitCode)
                    }
                    guardBox.resume(outcome)
                })
            if pid >= 0 {
                inflightLock.lock()
                inflightPids[sessionId, default: []].insert(pid)
                inflightLock.unlock()
                if timeout > 0 {
                    let work = DispatchWorkItem {
                        guard guardBox.claim() else { return }
                        var outcome = RunnerOutcome()
                        mirrorLock.lock()
                        outcome.output = mirror.joined(separator: "\n")
                        mirrorLock.unlock()
                        outcome.timedOut = true
                        outcome.exitCode = 137
                        inflightLock.lock()
                        outcome.cancelled = cancelledPids.contains(pid)
                        if outcome.cancelled { cancelledPids.remove(pid) }
                        inflightPids[sessionId]?.remove(pid)
                        inflightLock.unlock()
                        guardBox.resume(outcome)
                        ISHShellExecutor.killProcessGroup(pid)
                        ISHShellExecutor.finalizeTimedOutPid(pid)
                    }
                    timeoutWork = work
                    DispatchQueue.global(qos: .utility).asyncAfter(
                        deadline: .now() + timeout, execute: work)
                }
            } else if guardBox.claim() {
                // Spawn failure: the executor does not call completion.
                var outcome = RunnerOutcome()
                outcome.exitCode = Int(pid)
                outcome.errorOutput = "无法创建 Linux 进程"
                guardBox.resume(outcome)
            }
        }
    }

    /// Exactly-once resume for executor completions (the executor may
    /// race a spawn failure against a completion on some paths).
    private final class ResumeGuard: @unchecked Sendable {
        private let lock = NSLock()
        private var claimed = false
        private let continuation: CheckedContinuation<RunnerOutcome, Never>
        init(_ continuation: CheckedContinuation<RunnerOutcome, Never>) {
            self.continuation = continuation
        }
        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if claimed { return false }
            claimed = true
            return true
        }
        func resume(_ outcome: RunnerOutcome) { continuation.resume(returning: outcome) }
    }

    static func cancelInflight(sessionId: String) {
        inflightLock.lock()
        let pids = inflightPids[sessionId] ?? []
        for pid in pids { cancelledPids.insert(pid) }
        inflightLock.unlock()
        for pid in pids { ISHShellExecutor.killProcessGroup(pid) }
    }

    // MARK: - sandbox_execute (the retired runtime's result shape)

    static func execute(sessionId: String, command: String,
                        timeout: TimeInterval,
                        output: ((Data) -> Void)? = nil) async -> Result<[String: Any], DylixSandboxError> {
        guard !command.isEmpty, command.utf8.count <= 64 * 1024, !command.contains("\0") else {
            return .failure(.message("命令为空、包含空字符或超过 64 KiB"))
        }
        do { try ensureGuestReady() } catch { return .failure(boxError(error)) }
        installTableHook()
        let live = DylixPTYSessionTable.shared.runningCount() + inflightTotal
        guard live < DylixPTYSessionTable.concurrencyLimit else {
            return .failure(.message(
                "已有 \(DylixPTYSessionTable.concurrencyLimit) 个 Linux 任务运行，请等待或取消后再试。"))
        }
        let clamped = timeout.isFinite ? min(max(timeout, 1), 600) : 120
        let outcome = await runCommand(sessionId: sessionId, command: command,
                                       timeout: clamped, outputData: output)
        var text = outcome.output
        if !outcome.errorOutput.isEmpty {
            if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
            text += outcome.errorOutput
        }
        // One-shot tail: the retired runtime kept the last 64 KiB.
        var truncated = false
        if text.utf8.count > 64 * 1024 {
            truncated = true
            let tail = text.utf8.suffix(64 * 1024)
            text = String(decoding: tail, as: UTF8.self)
        }
        return .success([
            "exit_code": outcome.exitCode,
            "output": text,
            "truncated": truncated,
            "cancelled": outcome.cancelled,
            "timed_out": outcome.timedOut,
            "duration": outcome.duration,
            "environment": "isolated_alpine_linux",
            "project_modified": false,
        ])
    }

    /// cancelCommands: the session's Coordinator commands, one-shot
    /// runner commands and PTY-table processes (tool installs retained).
    static func cancelCommands(sessionId: String) {
        Task { await ISHExecutionCoordinator.shared.stopCurrentCommand(sessionId: sessionId) }
        cancelInflight(sessionId: sessionId)
        DylixPTYSessionTable.shared.stopAll(sessionId: sessionId)
    }

    // MARK: - Session bookkeeping

    static func configureProject(sessionId: String, projectRoot: String?) {
        if let projectRoot, !projectRoot.isEmpty {
            DylixFsRouter.shared.bindProject(sessionId: sessionId, projectRoot: projectRoot)
        } else {
            DylixFsRouter.shared.unbindProject(sessionId: sessionId)
        }
    }

    private static var sessionTitles: [String: String] = [:]
    private static let titlesLock = NSLock()

    static func configureSessionTitle(sessionId: String, title: String?) {
        guard !sessionId.isEmpty else { return }
        let clean = (title ?? "")
            .components(separatedBy: .newlines).joined(separator: " ")
        titlesLock.lock()
        defer { titlesLock.unlock() }
        sessionTitles[sessionId] = String(clean.prefix(120))
    }

    static func terminalContext(sessionId: String, processId: String?) -> [String: Any] {
        titlesLock.lock()
        let title = sessionTitles[sessionId] ?? ""
        titlesLock.unlock()
        let root = DylixFsRouter.shared.projectRoot(forSession: sessionId)
        let defaultDir = root != nil
            ? (DylixFsRouter.shared.projectGuestDir(forSession: sessionId) ?? "/workspace")
            : "/workspace/sessions/\(DylixPTYSessionTable.sessionKey(sessionId))"
        // With no terminal job in the unified model, a process id either
        // names a live table record (its spawn cwd stands in for the
        // retired runtime's workingFS pwd, which the pipe/PTY table does
        // not track live) or nothing.
        var exists = false
        var running = false
        var currentDir = ""
        if let processId, !processId.isEmpty {
            let state = DylixPTYSessionTable.shared
                .listenerState(sessionId: sessionId, processId: processId)
            exists = state.exists
            running = state.running
            if running { currentDir = state.cwd }
        }
        return [
            "session_id": sessionId,
            "session_title": title,
            "local_terminal": sessionId == "local-terminal",
            "project_name": root.map { ($0 as NSString).lastPathComponent } ?? "",
            "shared_environment": true,
            "default_directory": defaultDir,
            "current_directory": currentDir,
            "running": running,
            "process_id": exists ? (processId ?? "") : "",
            "manual_terminal": false,
            "accessible": (processId ?? "").isEmpty || exists,
        ]
    }

    static func status(sessionId: String) -> [String: Any] {
        let booted = ISHKernel.shared.isBooted
        return [
            "available": available,
            "booted": booted,
            "sessionReady": booted,
            "terminalRunning": DylixPTYSessionTable.shared.hasRunningProcesses(sessionId: sessionId),
            "state": booted ? "就绪" : "尚未启动",
            "hostShellFallback": false,
            "liveProjectMount": false,
        ]
    }

    // MARK: - Import / export / project copy

    static func importFile(sessionId: String, fileURL: URL,
                           name: String? = nil) -> Result<[String: Any], DylixSandboxError> {
        let safe = (name ?? fileURL.lastPathComponent)
        guard !safe.isEmpty, safe != ".", safe != "..",
              !safe.contains("/"), !safe.contains("\\"),
              safe == (safe as NSString).lastPathComponent else {
            return .failure(.message("文件名无效"))
        }
        guard fileURL.isFileURL else {
            return .failure(.message("只能导入本机文件副本"))
        }
        do { try ensureGuestReady() } catch { return .failure(boxError(error)) }
        let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        guard let attrs, (attrs[.type] as? FileAttributeType) == .typeRegular else {
            return .failure(.message("只允许导入普通文件，单文件不超过 4 GiB"))
        }
        let bytes = (attrs[.size] as? NSNumber)?.intValue ?? 0
        do {
            let guestPath = try DylixProjectImport.importFileIntoGuest(
                hostURL: fileURL, name: safe, sessionId: sessionId)
            return .success(["path": guestPath, "bytes": bytes,
                             "copied": true, "originalModified": false])
        } catch {
            return .failure(.message(error.localizedDescription))
        }
    }

    static func importProjectCopy(sessionId: String, projectRoot: String) -> Result<[String: Any], DylixSandboxError> {
        do { try ensureGuestReady() } catch { return .failure(boxError(error)) }
        do {
            let result = try DylixProjectImport.importProjectCopy(
                root: projectRoot, sessionId: sessionId)
            return .success(["path": result.destination, "files": result.files,
                             "bytes": result.bytes, "skipped": result.skipped,
                             "originalModified": false])
        } catch {
            return .failure(.message(error.localizedDescription))
        }
    }

    /// Host URL for a guest path: per-session /var/minis buckets resolve
    /// through the FsRouter; everything else is fakefs-native under
    /// RootfsManager.dataPath (project copies included).
    static func hostURL(forGuestPath path: String, sessionId: String) -> URL {
        if let routed = DylixFsRouter.shared.hostURL(forGuest: path, sid: sessionId) {
            return routed
        }
        return RootfsManager.shared.dataPath
            .appendingPathComponent(String(path.drop(while: { $0 == "/" })))
    }

    static func exportFile(sessionId: String, path: String) async -> Result<[String: Any], DylixSandboxError> {
        guard path.hasPrefix("/"), path.utf8.count <= 4096,
              !(path as NSString).pathComponents.contains(".."),
              !path.unicodeScalars.contains(where: { $0.value < 32 }),
              !(path as NSString).lastPathComponent.isEmpty,
              (path as NSString).lastPathComponent != ".dylix-export.plist" else {
            return .failure(.message("请输入沙盒内普通文件的绝对路径，不支持目录或越界路径"))
        }
        do { try ensureGuestReady() } catch { return .failure(boxError(error)) }
        // Guest-side truth for type/link/size (fakefs metadata lives in
        // the guest's meta.db; the shell sees the real file).
        let probe = await runCommand(sessionId: sessionId,
            command: "if [ -f \(shellQuote(path)) ] && [ ! -L \(shellQuote(path)) ]; then stat -c %s -- \(shellQuote(path)); else echo -1; fi",
            timeout: 30)
        let size = Int(probe.output.trimmingCharacters(in: .whitespacesAndNewlines)) ?? -1
        guard probe.exitCode == 0, size >= 0, size <= 1_073_741_824 else {
            return .failure(.message("只能导出沙盒内不超过 1 GiB 的普通文件，符号链接不会跟随"))
        }
        let source = hostURL(forGuestPath: path, sessionId: sessionId)
        let name = (path as NSString).lastPathComponent
        let exportId = UUID().uuidString
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = documents.appendingPathComponent("DylixLinuxExports", isDirectory: true)
            .appendingPathComponent(exportId, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let destination = dir.appendingPathComponent(name)
            try FileManager.default.copyItem(at: source, to: destination)
            try FileManager.default.setAttributes([.posixPermissions: 0o600],
                                                  ofItemAtPath: destination.path)
            let metadata: [String: Any] = ["session": sessionId, "name": name, "bytes": size]
            let metadataURL = dir.appendingPathComponent(".dylix-export.plist")
            try PropertyListSerialization.data(fromPropertyList: metadata, format: .xml, options: 0)
                .write(to: metadataURL, options: .atomic)
        } catch {
            return .failure(.message("导出失败：\(error.localizedDescription)"))
        }
        return .success(["export_id": exportId, "name": name, "bytes": size,
                         "copied": true, "originalModified": false])
    }

    // MARK: - Shell quoting

    static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }
}
