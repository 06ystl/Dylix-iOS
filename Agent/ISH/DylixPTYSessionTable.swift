//
//  DylixPTYSessionTable.swift
//  DylixApp
//
//  v2.1 unified terminal — THE per-session PTY session table.
//
//  One table, in the ONE iSH guest, serving both programmatic consumers of
//  long-lived interactive processes:
//   - the sandbox_process_* tools (ObjC chat via the TFAIISHRuntime façade,
//     Swift chat via DylixObjCToolBackend), and
//   - the LAN Remote web terminal (DXRemoteWorkspace → DylixISHRemote's
//     auth/lease layer → this table as its DylixRemoteTerminalExecutor).
//
//  It replaces the retired DYLIX_HAS_ISH runtime's process table
//  (TFAIISHRuntime DylixISHJob) with the same observable semantics —
//  processInfo / read / history / spool shapes are the original's — but
//  every process is an ISHInteractiveProcess on the live base kernel:
//  a real kernel tty (PTY mode) stamped with a per-process DylixFsRouter
//  sub-context token, cwd = the session's project directory (the U1
//  binding fallback), in the single shared rootfs.
//
//  Coexistence with the base terminal view (red line: base terminal
//  behavior unchanged): the table never touches ISHKernel.outputCallback,
//  executeCommand: or sendInput: — the console tty's single-slot channel.
//  Table processes own separate tty numbers from the kernel pty pool and
//  separate fs_context tokens; teardown is per-pgid. The only shared
//  kernel state is the one booted kernel and its task table.
//

import Foundation

/// Error type for the whole v2.1 sandbox core (table + DylixSandboxCore).
/// Messages mirror the retired runtime's user-facing Chinese texts.
enum DylixSandboxError: Error, LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): return text }
    }
    static func fail<T>(_ text: String) -> Result<T, DylixSandboxError> { .failure(.message(text)) }
}

final class DylixPTYSessionTable: @unchecked Sendable {

    static let shared = DylixPTYSessionTable()

    // MARK: - Records

    final class ProcessRecord {
        let id: String
        let sessionId: String
        let command: String
        let startedAt = ProcessInfo.processInfo.systemUptime
        var finishedAt: TimeInterval = 0
        var process: ISHInteractiveProcess?
        var fsContext: UInt64 = 0
        var ring = Data()
        var totalBytes: UInt64 = 0
        var spoolURL: URL?
        var spoolBytes: UInt64 = 0
        var spoolAvailable = false
        var exitCode: Int?
        var cancelled = false
        var timedOut = false
        var stopRequested = false
        var toolInstall = false
        var toolIdentifier: String?
        var spawnCwd = "/workspace"
        var remoteStarted = false
        var listeners: [Int: UInt16] = [:] // guest socket fd -> port
        var timeoutWork: DispatchWorkItem?
        var onExit: ((ProcessRecord) -> Void)?

        init(id: String, sessionId: String, command: String) {
            self.id = id
            self.sessionId = sessionId
            self.command = command
        }
        var running: Bool { exitCode == nil }
        var state: String {
            if running { return "running" }
            if cancelled { return "cancelled" }
            if timedOut { return "timed_out" }
            return "exited"
        }
    }

    final class RawRecord {
        let id: String
        let sessionId: String
        var process: ISHInteractiveProcess?
        var stdout = Data()
        var stderrBytes: UInt64 = 0
        var overflow = false
        var exited = false
        init(id: String, sessionId: String) {
            self.id = id
            self.sessionId = sessionId
        }
    }

    private let lock = NSLock()
    private var processes: [String: ProcessRecord] = [:]
    private var processOrder: [String] = []
    private var contextToProcess: [UInt64: String] = [:]
    private var rawJobs: [String: RawRecord] = [:]
    private let queue = DispatchQueue(label: "com.dylix.pty-session-table")

    private init() {
        // Port attribution: the kernel hook reports the listening task's
        // fs_context; table processes carry unique sub-context tokens.
        ISHInteractiveProcess.setListenerHandler { [weak self] context, fd, port, active in
            self?.noteListener(context: context, fd: Int(fd), port: port, active: active)
        }
    }

    /// One-shot commands in flight elsewhere (DylixSandboxCore's runner).
    /// The retired runtime counted one-shots and processes against one
    /// concurrency limit; DylixSandboxCore installs this hook so the
    /// table's start check stays faithful.
    static var externalRunningCount: () -> Int = { 0 }

    /// Wire this table as DylixISHRemote's terminal executor. Idempotent;
    /// called by DylixSandboxBridge before any remote perform and safe to
    /// call at app start.
    static func wireRemoteExecutor() {
        if DylixISHRemote.executor == nil {
            DylixISHRemote.executor = shared
        }
    }

    // MARK: - Limits (same UserDefaults keys as the retired runtime)

    static var ringLimit: Int {
        let stored = UserDefaults.standard.integer(forKey: "DylixISHProcessOutputLimit")
        let value = stored == 0 ? 1_048_576 : stored
        return min(max(value, 256 * 1024), 8 * 1024 * 1024)
    }
    static var concurrencyLimit: Int {
        let stored = UserDefaults.standard.integer(forKey: "DylixISHProcessConcurrencyLimit")
        let value = stored == 0 ? 8 : stored
        return min(max(value, 4), 8)
    }
    private static let spoolLimit: UInt64 = 64 * 1024 * 1024

    static func sessionKey(_ sessionId: String) -> String {
        DylixRootCatalog.sessionKey(for: sessionId)
    }

    // MARK: - Listener attribution

    private func noteListener(context: UInt64, fd: Int, port: UInt32, active: Bool) {
        lock.lock()
        defer { lock.unlock() }
        guard let processId = contextToProcess[context],
              let record = processes[processId] else { return }
        if active {
            record.listeners[fd] = UInt16(truncatingIfNeeded: port)
        } else {
            record.listeners[fd] = nil
        }
    }

    // MARK: - processInfo (the retired runtime's shape, verbatim keys)

    func processInfo(_ record: ProcessRecord) -> [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        return infoLocked(record)
    }

    private func infoLocked(_ record: ProcessRecord) -> [String: Any] {
        let now = ProcessInfo.processInfo.systemUptime
        let duration = record.running ? now - record.startedAt
                                      : record.finishedAt - record.startedAt
        var info: [String: Any] = [
            "process_id": record.id,
            "running": record.running,
            "state": record.state,
            "bytes_produced": NSNumber(value: record.totalBytes),
            "earliest_offset": NSNumber(value: record.totalBytes - UInt64(record.ring.count)),
            "output_ring_bytes": NSNumber(value: Self.ringLimit),
            "spool_bytes": NSNumber(value: record.spoolBytes),
            "spool_available": record.spoolAvailable,
            "ports": Array(Set(record.listeners.values.map { Int($0) })).sorted(),
            "duration": duration,
            "manual_terminal": false,
            "restored_history": false,
        ]
        if let exitCode = record.exitCode {
            info["exit_code"] = exitCode
        } else {
            info["exit_code"] = NSNull()
        }
        return info
    }

    // MARK: - Output sink

    private func appendOutput(_ record: ProcessRecord, chunk: Data) {
        lock.lock()
        record.totalBytes += UInt64(chunk.count)
        record.ring.append(chunk)
        if record.ring.count > Self.ringLimit {
            record.ring.removeFirst(record.ring.count - Self.ringLimit)
        }
        if let spoolURL = record.spoolURL, record.spoolBytes < Self.spoolLimit {
            let room = Self.spoolLimit - record.spoolBytes
            let piece = chunk.prefix(Int(min(UInt64(chunk.count), room)))
            if let handle = try? FileHandle(forWritingTo: spoolURL) {
                handle.seekToEndOfFile()
                handle.write(Data(piece))
                try? handle.close()
                record.spoolBytes += UInt64(piece.count)
                record.spoolAvailable = true
            }
        }
        lock.unlock()
    }

    // MARK: - Start

    /// sandbox_process_start semantics (retired runtime's performProcess):
    /// validation, result and error texts mirror the original.
    func startProcess(sessionId: String, command: String,
                      columns: Int = 100, rows: Int = 30,
                      timeout: TimeInterval = 0,
                      toolInstall: Bool = false) throws -> [String: Any] {
        guard !sessionId.isEmpty else {
            throw DylixSandboxError.message("进程必须属于有效会话")
        }
        guard !command.isEmpty, command.utf8.count <= 64 * 1024, !command.contains("\0") else {
            throw DylixSandboxError.message("命令为空、含空字符或超过 64 KiB")
        }
        guard timeout.isFinite, timeout >= 0, timeout <= 86400 else {
            throw DylixSandboxError.message("进程超时应为 0–86400 秒，0 表示不设置超时")
        }
        lock.lock()
        let runningCount = processes.values.filter { $0.running }.count
        lock.unlock()
        guard runningCount + Self.externalRunningCount() < Self.concurrencyLimit else {
            throw DylixSandboxError.message(
                "已有 \(Self.concurrencyLimit) 个 Linux 任务运行，请先停止或等待")
        }
        pruneFinished()

        let record = ProcessRecord(id: UUID().uuidString,
                                   sessionId: sessionId, command: command)
        record.toolInstall = toolInstall
        record.fsContext = DylixFsRouter.shared.subContext(for: sessionId)
        let cwd = DylixFsRouter.shared.projectCwd(forSession: sessionId)
        record.spawnCwd = cwd
        // Spool: ApplicationSupport/Dylix/TerminalOutput/<SessionKey>/<id>.log
        let spoolDir = Self.spoolDirectory(sessionId: sessionId)
        try? FileManager.default.createDirectory(at: spoolDir,
                                                 withIntermediateDirectories: true)
        let spoolURL = spoolDir.appendingPathComponent(record.id + ".log")
        FileManager.default.createFile(atPath: spoolURL.path, contents: nil)
        record.spoolURL = spoolURL

        lock.lock()
        processes[record.id] = record
        processOrder.append(record.id)
        contextToProcess[record.fsContext] = record.id
        lock.unlock()

        let cols = UInt16(clamping: min(max(columns, 20), 500))
        let rws = UInt16(clamping: min(max(rows, 1), 300))
        // startPTYWithExecutable:…:error: is an ObjC method whose
        // NSError ** follows the NSError convention: Swift imports it
        // as throws (no error: argument, non-optional return).
        var spawnError: NSError?
        let process: ISHInteractiveProcess?
        do {
            process = try ISHInteractiveProcess.startPTY(
                withExecutable: "/bin/sh",
                arguments: ["sh", "-c", command],
                environment: ["DYLIX_ENVIRONMENT": "shared",
                              "PS1": "\\u@\\h:\\w \\$ "],
                cwd: cwd,
                fsContext: record.fsContext,
                columns: cols, rows: rws,
                output: { [weak self, weak record] chunk, _ in
                    guard let self, let record else { return }
                    self.appendOutput(record, chunk: chunk)
                },
                exit: { [weak self, weak record] code in
                    guard let self, let record else { return }
                    self.finishRecord(record, rawCode: Int(code))
                })
        } catch let error as NSError {
            spawnError = error
            process = nil
        }
        guard let process else {
            lock.lock()
            processes[record.id] = nil
            processOrder.removeAll { $0 == record.id }
            contextToProcess[record.fsContext] = nil
            lock.unlock()
            DylixFsRouter.shared.releaseSubContext(record.fsContext)
            throw DylixSandboxError.message(
                spawnError?.localizedDescription ?? "无法启动 Linux 进程")
        }
        record.process = process

        if timeout > 0 {
            let work = DispatchWorkItem { [weak self, weak record] in
                guard let self, let record, record.running else { return }
                record.timedOut = true
                record.stopRequested = true
                record.process?.terminateAll()
            }
            record.timeoutWork = work
            queue.asyncAfter(deadline: .now() + timeout, execute: work)
        }
        saveHistory(sessionId: sessionId)
        return processInfo(record)
    }

    private func finishRecord(_ record: ProcessRecord, rawCode: Int) {
        lock.lock()
        if record.exitCode == nil {
            // The retired runtime reported 137 for anything it stopped
            // itself (cancel/timeout both completed with status 9).
            record.exitCode = (record.cancelled || record.timedOut) ? 137 : rawCode
            record.finishedAt = ProcessInfo.processInfo.systemUptime
        }
        record.timeoutWork?.cancel()
        let onExit = record.onExit
        lock.unlock()
        DylixFsRouter.shared.releaseSubContext(record.fsContext)
        saveHistory(sessionId: record.sessionId)
        pruneFinished()
        onExit?(record)
    }

    // MARK: - Read / write / resize / stop / list

    private func record(sessionId: String, processId: String) throws -> ProcessRecord {
        lock.lock()
        defer { lock.unlock() }
        guard let record = processes[processId], record.sessionId == sessionId else {
            throw DylixSandboxError.message(
                "此进程不存在、已被回收或不属于当前会话；请重新列出进程")
        }
        return record
    }

    /// sandbox_process_read semantics: ring first, spool for older
    /// offsets, 100 ms polling while `waitSeconds` lasts.
    func readProcess(sessionId: String, processId: String, offset: UInt64,
                     maxBytes: Int, waitSeconds: TimeInterval) async throws -> [String: Any] {
        let record = try record(sessionId: sessionId, processId: processId)
        let clampedMax = min(max(maxBytes, 1), 16384)
        let deadline = Date().addingTimeInterval(min(max(waitSeconds, 0), 10))
        while true {
            lock.lock()
            let total = record.totalBytes
            let done = !record.running
            lock.unlock()
            if total > offset || done || Date() >= deadline { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        lock.lock()
        let total = record.totalBytes
        let ring = record.ring
        let earliest = total - UInt64(ring.count)
        let spoolURL = record.spoolURL
        let spoolAvailable = record.spoolAvailable
        var info = infoLocked(record)
        lock.unlock()

        var begin = offset
        var missed: UInt64 = 0
        var data = Data()
        if offset < earliest, spoolAvailable, let spoolURL,
           let spool = try? Data(contentsOf: spoolURL),
           offset < UInt64(spool.count) {
            // Older than the ring: serve from the spool (readJob semantics).
            let start = Int(offset)
            let end = min(spool.count, start + clampedMax)
            if start < end { data = spool.subdata(in: start..<end) }
        }
        if data.isEmpty {
            if offset < earliest { missed = earliest - offset }
            begin = max(earliest, min(offset, total))
            if begin < total {
                let start = Int(begin - earliest)
                let end = min(ring.count, start + clampedMax)
                data = ring.subdata(in: start..<end)
            } else {
                begin = total
            }
        }
        let nextOffset = begin + UInt64(data.count)
        info["offset"] = NSNumber(value: begin)
        info["next_offset"] = NSNumber(value: nextOffset)
        info["missed_bytes"] = NSNumber(value: missed)
        info["has_more"] = nextOffset < total
        if let text = String(data: data, encoding: .utf8) {
            info["encoding"] = "utf8"
            info["output"] = text
        } else {
            info["encoding"] = "base64"
            info["output"] = data.base64EncodedString()
        }
        return info
    }

    func writeProcess(sessionId: String, processId: String, input: String) throws -> [String: Any] {
        let record = try record(sessionId: sessionId, processId: processId)
        guard record.running else {
            throw DylixSandboxError.message("进程已结束，不能继续写入或调整窗口")
        }
        guard let data = input.data(using: .utf8), data.count <= 64 * 1024 else {
            throw DylixSandboxError.message("输入必须是最多 64 KiB 的 UTF-8 文本")
        }
        _ = record.process?.write(data)
        return ["process_id": record.id, "accepted_bytes": data.count, "queuedToPTY": true]
    }

    func resizeProcess(sessionId: String, processId: String,
                       columns: Int, rows: Int) throws -> [String: Any] {
        let record = try record(sessionId: sessionId, processId: processId)
        guard record.running else {
            throw DylixSandboxError.message("进程已结束，不能继续写入或调整窗口")
        }
        record.process?.resizeColumns(UInt16(clamping: min(max(columns, 20), 500)),
                                      rows: UInt16(clamping: min(max(rows, 1), 300)))
        return ["process_id": record.id, "resized": true]
    }

    func stopProcess(sessionId: String, processId: String) throws -> [String: Any] {
        let record = try record(sessionId: sessionId, processId: processId)
        if record.running {
            record.cancelled = true
            record.stopRequested = true
            record.process?.terminateAll()
            // The retired runtime completed a stop synchronously; give
            // the exit notification a bounded window to land so the
            // returned row already reads cancelled/137.
            let deadline = Date().addingTimeInterval(0.6)
            while record.running && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.01)
            }
        }
        return processInfo(record)
    }

    /// Live records for the session, oldest first, with restored history
    /// rows merged in (the retired runtime's `processes`).
    func listProcesses(sessionId: String) -> [[String: Any]] {
        lock.lock()
        let live = processOrder.compactMap { processes[$0] }
            .filter { $0.sessionId == sessionId }
            .map { infoLocked($0) }
        let liveIds = Set(processOrder.compactMap { processes[$0] }
            .filter { $0.sessionId == sessionId }.map { $0.id })
        lock.unlock()
        var rows = live
        for var row in loadHistory(sessionId: sessionId) {
            guard let pid = row["process_id"] as? String, !liveIds.contains(pid) else { continue }
            row["ports"] = [Int]()
            rows.append(row)
        }
        return rows.count > 32 ? Array(rows.prefix(32)) : rows
    }

    func hasRunningProcesses(sessionId: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return processes.values.contains { $0.sessionId == sessionId && $0.running }
    }

    /// cancelCommands semantics: stop the session's table processes except
    /// tool-install jobs (the retired runtime retained those the same way).
    func stopAll(sessionId: String, exceptToolInstall: Bool = true) {
        lock.lock()
        let targets = processes.values.filter {
            $0.sessionId == sessionId && $0.running &&
            !(exceptToolInstall && $0.toolInstall)
        }
        lock.unlock()
        for record in targets {
            record.cancelled = true
            record.stopRequested = true
            record.process?.terminateAll()
        }
    }

    /// Listener ports + liveness for one record (preview/ownsPreviewURL).
    func listenerState(sessionId: String, processId: String)
        -> (exists: Bool, running: Bool, ports: [Int], cwd: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let record = processes[processId], record.sessionId == sessionId else {
            return (false, false, [], "/workspace")
        }
        return (true, record.running,
                Array(Set(record.listeners.values.map { Int($0) })).sorted(),
                record.spawnCwd)
    }

    /// Decoded tail output (tool-install marker watching).
    func outputTail(processId: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        guard let record = processes[processId] else { return "" }
        return String(decoding: record.ring, as: UTF8.self)
    }

    func runningCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return processes.values.filter { $0.running }.count
    }

    func setToolIdentifier(_ identifier: String, processId: String) {
        lock.lock()
        defer { lock.unlock() }
        processes[processId]?.toolIdentifier = identifier
    }

    /// Most recent install record for a tool in this session, if any.
    func activeToolRecord(sessionId: String, identifier: String) -> ProcessRecord? {
        lock.lock()
        defer { lock.unlock() }
        return processOrder.compactMap { processes[$0] }
            .filter { $0.sessionId == sessionId && $0.toolIdentifier == identifier }
            .last
    }

    func setExitObserver(processId: String, _ observer: @escaping (ProcessRecord) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        processes[processId]?.onExit = observer
    }

    // MARK: - History persistence (same paths/format as the retired runtime)

    private static func spoolDirectory(sessionId: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
        return base.appendingPathComponent("Dylix/TerminalOutput", isDirectory: true)
            .appendingPathComponent(sessionKey(sessionId), isDirectory: true)
    }

    private static func historyURL(sessionId: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
        return base.appendingPathComponent("Dylix/iSH-process-history", isDirectory: true)
            .appendingPathComponent(sessionKey(sessionId) + ".plist")
    }

    private func saveHistory(sessionId: String) {
        let url = Self.historyURL(sessionId: sessionId)
        var byId: [String: [String: Any]] = [:]
        if let data = try? Data(contentsOf: url),
           let plist = try? PropertyListSerialization.propertyList(
             from: data, options: [], format: nil),
           let old = plist as? [[String: Any]] {
            for row in old {
                if let pid = row["process_id"] as? String { byId[pid] = row }
            }
        }
        lock.lock()
        for record in processes.values where record.sessionId == sessionId {
            var info = infoLocked(record)
            if record.running { info.removeValue(forKey: "exit_code") }
            info["recordedAt"] = NSNumber(value: Date().timeIntervalSince1970)
            byId[record.id] = info
        }
        lock.unlock()
        var rows = byId.values.sorted {
            (($0["recordedAt"] as? NSNumber)?.doubleValue ?? 0) >
            (($1["recordedAt"] as? NSNumber)?.doubleValue ?? 0)
        }
        if rows.count > 32 { rows = Array(rows.prefix(32)) }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? PropertyListSerialization.data(
            fromPropertyList: rows, format: .xml, options: 0) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// pruneProcessJobsOnQueue: keep at most 32 process records per app
    /// run; active records are never evicted, evicted ones lose spools.
    private func pruneFinished() {
        lock.lock()
        let finished = processes.values
            .filter { !$0.running }
            .sorted { $0.finishedAt < $1.finishedAt }
        var excess = processes.count - 32
        var drop: [ProcessRecord] = []
        for record in finished {
            if excess <= 0 { break }
            drop.append(record)
            excess -= 1
        }
        for record in drop {
            processes[record.id] = nil
            processOrder.removeAll { $0 == record.id }
            contextToProcess[record.fsContext] = nil
            if let spoolURL = record.spoolURL {
                try? FileManager.default.removeItem(at: spoolURL)
            }
        }
        lock.unlock()
    }

    private func loadHistory(sessionId: String) -> [[String: Any]] {
        let url = Self.historyURL(sessionId: sessionId)
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(
                from: data, options: [], format: nil),
              let rows = plist as? [[String: Any]] else { return [] }
        return rows.map { row in
            var row = row
            row["restored_history"] = true
            if (row["running"] as? Bool) == true {
                row["running"] = false
                row["state"] = "interrupted_by_app_restart"
            }
            return row
        }
    }

    // MARK: - Raw stdio jobs (MCP local transport)

    func openStdio(sessionId: String, executable: String,
                   arguments: [String], environment: [String: String]) throws -> String {
        // The retired runtime's openStdio validation, verbatim rules.
        var valid = executable.hasPrefix("/") && executable.count <= 4096
            && !executable.split(separator: "/").contains("..")
            && !executable.unicodeScalars.contains(where: { $0.value < 32 })
            && arguments.count <= 64 && environment.count <= 64
        var bytes = 0
        for arg in arguments {
            if arg.contains("\0") { valid = false }
            bytes += arg.utf8.count
        }
        let envName = try? NSRegularExpression(pattern: "^[A-Z_][A-Z0-9_]{0,63}$")
        let forbidden: Set<String> = ["PATH", "HOME", "ENV", "BASH_ENV", "IFS", "PWD"]
        for (key, value) in environment {
            let range = NSRange(key.startIndex..<key.endIndex, in: key)
            if envName?.firstMatch(in: key, range: range) == nil
                || value.unicodeScalars.contains(where: { $0.value < 32 })
                || forbidden.contains(key)
                || key.hasPrefix("LD_") || key.hasPrefix("DYLD_") {
                valid = false
            }
            bytes += value.utf8.count
        }
        guard valid, bytes <= 32768 else {
            throw DylixSandboxError.message(
                "本地 MCP 需要 Linux 内绝对可执行路径和最多 64 个纯文本参数")
        }
        lock.lock()
        let liveCount = processes.values.filter { $0.running }.count
            + rawJobs.values.filter { !$0.exited }.count
        lock.unlock()
        guard liveCount + Self.externalRunningCount() < Self.concurrencyLimit else {
            throw DylixSandboxError.message(
                "Linux 后台进程已达 \(Self.concurrencyLimit) 个上限")
        }
        let record = RawRecord(id: UUID().uuidString, sessionId: sessionId)
        let fsContext = DylixFsRouter.shared.context(for: sessionId)
        let cwd = DylixFsRouter.shared.projectCwd(forSession: sessionId)
        // Same NSError-convention import as startPTY: throws.
        var spawnError: NSError?
        let process: ISHInteractiveProcess?
        do {
            process = try ISHInteractiveProcess.startRaw(
                withExecutable: executable,
                arguments: [executable] + arguments,
                environment: environment,
                cwd: cwd,
                fsContext: fsContext,
            output: { [weak self, weak record] chunk, isStderr in
                guard let self, let record else { return }
                self.lock.lock()
                if isStderr {
                    record.stderrBytes += UInt64(chunk.count)
                } else {
                    record.stdout.append(chunk)
                    if record.stdout.count > 8 * 1024 * 1024 && !record.overflow {
                        record.overflow = true
                        self.lock.unlock()
                        record.process?.terminate()
                        return
                    }
                }
                self.lock.unlock()
            },
                exit: { [weak record] _ in record?.exited = true })
        } catch let error as NSError {
            spawnError = error
            process = nil
        }
        guard let process else {
            throw DylixSandboxError.message(
                spawnError?.localizedDescription ?? "无法启动 stdio 进程")
        }
        record.process = process
        lock.lock()
        rawJobs[record.id] = record
        lock.unlock()
        return record.id
    }

    private func rawRecord(sessionId: String, handle: String) -> RawRecord? {
        lock.lock()
        defer { lock.unlock() }
        guard let record = rawJobs[handle], record.sessionId == sessionId else { return nil }
        return record
    }

    /// Drain semantics of the retired runtime's `stdio:` — returns and
    /// clears the accumulated stdout.
    func stdio(sessionId: String, handle: String, input: Data?) throws -> [String: Any] {
        guard let record = rawRecord(sessionId: sessionId, handle: handle) else {
            throw DylixSandboxError.message("本地 MCP 管道不存在或不属于当前会话")
        }
        if let input, !input.isEmpty {
            guard !record.exited, input.count <= 256 * 1024 else {
                throw DylixSandboxError.message("MCP 管道已关闭或输入积压")
            }
            _ = record.process?.write(input)
        }
        lock.lock()
        let drained = record.stdout
        record.stdout = Data()
        let result: [String: Any] = [
            "stdout": drained,
            "stderr_bytes": NSNumber(value: record.stderrBytes),
            "running": !record.exited,
            "overflow": record.overflow,
        ]
        lock.unlock()
        return result
    }

    func isStdioRunning(sessionId: String, handle: String) -> Bool {
        guard let record = rawRecord(sessionId: sessionId, handle: handle) else { return false }
        return !record.exited
    }

    func closeStdio(sessionId: String, handle: String) {
        guard let record = rawRecord(sessionId: sessionId, handle: handle) else { return }
        record.process?.closeInput()
        record.process?.terminate()
        lock.lock()
        rawJobs[handle] = nil
        lock.unlock()
    }

    /// Session teardown: stop raw jobs (the retired runtime closed stdio
    /// jobs with their session too).
    func closeStdioJobs(sessionId: String) {
        lock.lock()
        let handles = rawJobs.values.filter { $0.sessionId == sessionId }.map { $0.id }
        lock.unlock()
        for handle in handles { closeStdio(sessionId: sessionId, handle: handle) }
    }
}

// MARK: - DylixRemoteTerminalExecutor (R group)

extension DylixPTYSessionTable: DylixRemoteTerminalExecutor {

    func remoteProcesses(sessionId: String, device: String) -> [[String: Any]] {
        // The executor cannot see DylixISHRemote's per-device owners map
        // (remoteStart receives no device), so rows are the session's
        // remote-started processes; read/write/stop ownership is still
        // enforced per device by DylixISHRemote itself.
        lock.lock()
        let rows = processOrder.compactMap { processes[$0] }
            .filter { $0.sessionId == sessionId && $0.remoteStarted }
            .map { infoLocked($0) }
        lock.unlock()
        return rows
    }

    func remoteStart(command: String, columns: Int, rows: Int,
                     sessionId: String) async throws -> [String: Any] {
        let info = try startProcess(sessionId: sessionId, command: command,
                                    columns: columns, rows: rows)
        if let pid = info["process_id"] as? String {
            lock.lock()
            processes[pid]?.remoteStarted = true
            lock.unlock()
        }
        return info
    }

    func remoteRead(processId: String, offset: UInt64) async throws -> [String: Any] {
        // The protocol carries no session; recover it from the record.
        lock.lock()
        let sessionId = processes[processId]?.sessionId
        lock.unlock()
        guard let sessionId else {
            throw DylixSandboxError.message(
                "此进程不存在、已被回收或不属于当前会话；请重新列出进程")
        }
        // Executor-side cap from the DylixISHRemote contract: 16384 bytes,
        // zero wait.
        return try await readProcess(sessionId: sessionId, processId: processId,
                                     offset: offset, maxBytes: 16384, waitSeconds: 0)
    }

    func remoteWrite(processId: String, input: String) async throws -> [String: Any] {
        lock.lock()
        let sessionId = processes[processId]?.sessionId
        lock.unlock()
        guard let sessionId else {
            throw DylixSandboxError.message(
                "此进程不存在、已被回收或不属于当前会话；请重新列出进程")
        }
        return try writeProcess(sessionId: sessionId, processId: processId, input: input)
    }

    func remoteStop(processId: String, sessionId: String) async throws -> [String: Any] {
        try stopProcess(sessionId: sessionId, processId: processId)
    }

    func remoteResize(processId: String, columns: Int, rows: Int,
                      sessionId: String) async throws -> [String: Any] {
        try resizeProcess(sessionId: sessionId, processId: processId,
                          columns: columns, rows: rows)
    }
}
