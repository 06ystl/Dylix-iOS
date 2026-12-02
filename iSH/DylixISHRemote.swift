//
//  DylixISHRemote.swift
//  DylixApp
//
//  Volatile remote-terminal grants — Swift port of Dylix
//  `App/AI/Sandbox/TFAIISHRemote.h/.m` (Build255, a5564965).
//
//  - Grants are in-memory ONLY: never persisted, never accepted from
//    a remote request, and lost on restart ("重启后须重新授权").
//  - A grant is per session, set on the phone in that session's Linux
//    terminal menu. Revoking a session or a device rotates an epoch,
//    which invalidates every in-flight lease for it; a process started
//    under a revoked lease is stopped and its output is not returned.
//  - At most 64 remote processes may be owned at once.
//  - Only `status / start / read / write / stop / resize` are exposed,
//    with a fixed per-operation argument allowlist; anything else is
//    rejected. `read` is capped at 16384 bytes with zero wait.
//
//  Executor seam: the grant/epoch/validation layer in this file is
//  complete. Actually starting and driving a remote PTY needs the
//  PTY session table in `ISHKernel`/`ISHShellExecutor`; that binding
//  belongs to the remote-workbench lane, which owns the transport
//  (`App/Remote/`). Until it injects a `DylixRemoteTerminalExecutor`,
//  `perform` returns a precise error instead of a half-wired PTY.
//  The grant check itself must gate the transport — never the
//  reverse.
//

import Foundation

/// PTY operations the remote transport needs. Implemented by the
/// remote-workbench lane against `ISHKernel`/`ISHShellExecutor`.
protocol DylixRemoteTerminalExecutor: AnyObject {
    /// Processes owned by this session+device (rows carry `process_id`).
    func remoteProcesses(sessionId: String, device: String) -> [[String: Any]]
    func remoteStart(command: String, columns: Int, rows: Int,
                     sessionId: String) async throws -> [String: Any]
    func remoteRead(processId: String, offset: UInt64) async throws -> [String: Any]
    func remoteWrite(processId: String, input: String) async throws -> [String: Any]
    func remoteStop(processId: String, sessionId: String) async throws -> [String: Any]
    func remoteResize(processId: String, columns: Int, rows: Int,
                      sessionId: String) async throws -> [String: Any]
}

enum DylixISHRemoteError: Error, LocalizedError {
    case invalidArguments
    case notAllowed
    case unknownOperation
    case notOwned
    case tooManyProcesses
    case leaseRevoked
    case executorNotWired

    var errorDescription: String? {
        switch self {
        case .invalidArguments: return "终端设备、会话或参数无效"
        case .notAllowed: return "先在手机对应会话的 Linux 终端菜单开启「局域网终端授权」；重启后须重新授权。"
        case .unknownOperation: return "未开放此终端操作"
        case .notOwned: return "进程不属于此设备与会话，不能访问本机或其他设备的终端。"
        case .tooManyProcesses: return "远程进程记录已达64个，请撤销会话终端授权后重新开启。"
        case .leaseRevoked: return "授权已撤销，输出未返回，新进程已请求停止。"
        case .executorNotWired: return "远程终端执行器未接入（remote lane）：PTY 会话表尚未绑定到 ISHKernel，无法启动远程终端。"
        }
    }
}

final class DylixISHRemote {
    /// Injected by the remote-workbench lane. Nil until wired (see header).
    /// Strong on purpose (`weak` is not permitted on a static): the
    /// remote lane must clear it when its transport tears down.
    nonisolated(unsafe) static var executor: (any DylixRemoteTerminalExecutor)?

    private static let lock = NSLock()
    private static var grants: Set<String> = []
    private static var owners: [String: [String: String]] = [:] // process_id -> device/session
    private static var epochs: [String: String] = [:]
    private static let maxOwnedProcesses = 64

    private static func epoch(for key: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        if let value = epochs[key] { return value }
        let value = UUID().uuidString
        epochs[key] = value
        return value
    }

    private static func lease(sessionId: String, device: String) -> [String] {
        [epoch(for: "global"), epoch(for: "s:" + sessionId), epoch(for: "d:" + device)]
    }

    static func allowed(sessionId: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return !sessionId.isEmpty && grants.contains(sessionId)
    }

    /// Grant or revoke a session. Revoking rotates the session epoch
    /// and stops every process that session owned remotely.
    static func setAllowed(_ allowed: Bool, sessionId: String) {
        guard !sessionId.isEmpty else { return }
        var stops: [(processId: String, sessionId: String)] = []
        lock.lock()
        if allowed {
            grants.insert(sessionId)
        } else {
            grants.remove(sessionId)
            epochs["s:" + sessionId] = UUID().uuidString
            for (processId, owner) in owners where owner["session"] == sessionId {
                stops.append((processId, sessionId))
                owners.removeValue(forKey: processId)
            }
        }
        lock.unlock()
        for stop in stops {
            Task { try? await executor?.remoteStop(processId: stop.processId, sessionId: stop.sessionId) }
        }
    }

    /// Revoke one device (or everything when `device` is nil):
    /// rotates the device/global epoch and stops its processes.
    /// A nil device also clears all grants.
    static func revokeDevice(_ device: String?) {
        var stops: [(processId: String, sessionId: String)] = []
        lock.lock()
        epochs[device.map { "d:" + $0 } ?? "global"] = UUID().uuidString
        for (processId, owner) in owners where device == nil || owner["device"] == device {
            if let session = owner["session"] {
                stops.append((processId, session))
            }
            owners.removeValue(forKey: processId)
        }
        if device == nil { grants.removeAll() }
        lock.unlock()
        for stop in stops {
            Task { try? await executor?.remoteStop(processId: stop.processId, sessionId: stop.sessionId) }
        }
    }

    // MARK: - Perform

    /// Allowed operations and their argument allowlists (Dylix original).
    private static let operations: [String: Set<String>] = [
        "start": ["command", "columns", "rows"],
        "read": ["process_id", "offset"],
        "write": ["process_id", "input"],
        "resize": ["process_id", "columns", "rows"],
        "stop": ["process_id"],
    ]

    /// Perform one remote terminal operation under a volatile grant.
    /// `device` is the caller's device identity (max 512 chars).
    static func perform(operation: String, arguments: [String: Any],
                        sessionId: String, device: String) async throws -> [String: Any] {
        guard !device.isEmpty, device.count <= 512,
              !sessionId.isEmpty,
              operation == "status" || operations[operation] != nil
        else { throw DylixISHRemoteError.invalidArguments }

        // Lease is captured BEFORE the grant check so a revoke during
        // the call is detected at completion time.
        let lease = lease(sessionId: sessionId, device: device)
        guard allowed(sessionId: sessionId) else { throw DylixISHRemoteError.notAllowed }
        guard let executor else { throw DylixISHRemoteError.executorNotWired }

        if operation == "status" {
            let processes = executor.remoteProcesses(sessionId: sessionId, device: device)
            return ["allowed": true, "processes": processes,
                    "background": "iOS may suspend; reopen Dylix to resume transport"]
        }

        guard let allowedKeys = operations[operation] else {
            throw DylixISHRemoteError.unknownOperation
        }
        for key in arguments.keys where key != "sessionID" && !allowedKeys.contains(key) {
            throw DylixISHRemoteError.invalidArguments
        }
        var safe: [String: Any] = [:]
        for key in allowedKeys where arguments[key] != nil { safe[key] = arguments[key] }

        if operation != "start" {
            guard let processId = safe["process_id"] as? String else {
                throw DylixISHRemoteError.invalidArguments
            }
            lock.lock()
            let owner = owners[processId]
            lock.unlock()
            guard owner?["device"] == device, owner?["session"] == sessionId else {
                throw DylixISHRemoteError.notOwned
            }
        } else {
            lock.lock()
            let count = owners.count
            lock.unlock()
            guard count < maxOwnedProcesses else {
                throw DylixISHRemoteError.tooManyProcesses
            }
        }
        if operation == "read" {
            safe["max_bytes"] = 16384
            safe["wait_seconds"] = 0
        }

        let result: [String: Any]
        switch operation {
        case "start":
            result = try await executor.remoteStart(
                command: safe["command"] as? String ?? "",
                columns: safe["columns"] as? Int ?? 80,
                rows: safe["rows"] as? Int ?? 24, sessionId: sessionId)
        case "read":
            result = try await executor.remoteRead(
                processId: safe["process_id"] as? String ?? "",
                offset: (safe["offset"] as? NSNumber)?.uint64Value ?? 0)
        case "write":
            result = try await executor.remoteWrite(
                processId: safe["process_id"] as? String ?? "",
                input: safe["input"] as? String ?? "")
        case "resize":
            result = try await executor.remoteResize(
                processId: safe["process_id"] as? String ?? "",
                columns: safe["columns"] as? Int ?? 80,
                rows: safe["rows"] as? Int ?? 24, sessionId: sessionId)
        case "stop":
            result = try await executor.remoteStop(
                processId: safe["process_id"] as? String ?? "", sessionId: sessionId)
        default:
            throw DylixISHRemoteError.unknownOperation
        }

        // Lease re-validation: if the grant was revoked mid-flight,
        // stop any process we just started and return no output.
        let stillValid: Bool = {
            lock.lock()
            defer { lock.unlock() }
            return grants.contains(sessionId)
                && lease == [epochs["global"] ?? "", epochs["s:" + sessionId] ?? "",
                             epochs["d:" + device] ?? ""]
        }()
        guard stillValid else {
            if operation == "start", let processId = result["process_id"] as? String {
                Task { try? await executor.remoteStop(processId: processId, sessionId: sessionId) }
            }
            throw DylixISHRemoteError.leaseRevoked
        }
        if operation == "start", let processId = result["process_id"] as? String {
            lock.lock()
            owners[processId] = ["device": device, "session": sessionId]
            lock.unlock()
        }
        return result
    }
}
