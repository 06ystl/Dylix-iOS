//
//  DylixISHEnvironment.swift
//  DylixApp
//
//  Offline rootfs maintenance — Swift port of Dylix
//  `App/AI/Sandbox/TFAIISHEnvironment.h/.m` (Build255, a5564965),
//  adapted to this tree's single-rootfs model.
//
//  Dylix keeps one rootfs per session under
//  `ApplicationSupport/Dylix/iSH-v1/<64-hex session key>/`. This tree
//  keeps ONE rootfs (`Documents/alpine-rootfs`, see `RootfsManager`)
//  shared by all sessions, so the environment API drops the
//  per-session key: `schedule` / `applyPending` / `inventory` operate
//  on the live rootfs, and snapshots live under
//  `ApplicationSupport/Dylix/iSH-v1/snapshots/<uuid>/`.
//
//  Rules preserved verbatim from the original:
//  - Pending operations are recorded in `pending-maintenance.plist`
//    (binary plist, 0600) and applied ONLY before iSH boots
//    (`RootfsManager.installIfNeeded()` calls `applyPending()` first).
//  - [merge-v2 U1 / H1] This type is the ONLY executor of
//    `pending-maintenance.plist` in the app build. The ObjC namesake
//    (DylixAI/ObjC/Sandbox/TFAIISHEnvironment) shares the base
//    directory and filename, but its applyPending is reachable only
//    from the compiled-out ObjC runtime, and its extra operations
//    (delete / activate of per-session-key rootfs copies) have no
//    executor here — the ObjC environment page that scheduled them
//    is retired. New pending writers must come through this type.
//  - Every reset/restore first takes a verified backup snapshot.
//  - A snapshot copy preserves host hardlinks and skips the live DNS
//    mount (rebuilt at kernel boot). It rejects other host symlinks
//    and special files, and is validated after copying (`data/` dir +
//    `meta.db` regular + `.dylix-rootfs-v1` regular +
//    `PRAGMA quick_check` == "ok"); a failed copy is removed and the
//    original is untouched.
//  - An interrupted cutover is recovered from `<root>.previous`
//    before anything else runs; if both the live root and the
//    rollback exist, apply refuses and keeps both for inspection.
//  - All paths are canonicalised (absolute, standardized,
//    symlink-free) before use; nothing follows a symlink.
//

import Foundation
import SQLite3

enum DylixISHEnvironmentError: Error, LocalizedError {
    case invalidEnvironment
    case invalidOperation
    case invalidSnapshot
    case pendingAlreadyExists
    case incompleteRoot
    case interruptedCutover
    case ioFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidEnvironment: return "环境目录无效。"
        case .invalidOperation: return "环境或操作无效，请刷新后重试。"
        case .invalidSnapshot: return "快照不属于该环境或已损坏。"
        case .pendingAlreadyExists: return "已有待执行维护，请先完成或取消。"
        case .incompleteRoot: return "当前环境不完整；原数据保留，不执行重建。"
        case .interruptedCutover: return "检测到未完成的环境切换，两个副本均已保留；请先导出检查。"
        case .ioFailed(let m): return m
        }
    }
}

enum DylixISHEnvironment {
    enum Operation: String {
        case backup, reset, restore
    }

    struct SnapshotInfo {
        let id: String
        let createdAt: Date
        let reason: String
        let bytes: UInt64
        let files: Int
    }

    struct Inventory {
        /// "Alpine 3.22.0" when the live marker is the 3.22 SHA, else "Alpine 3.21.0".
        let version: String
        let bytes: UInt64
        let liveValid: Bool
        let snapshots: [SnapshotInfo]
        let pending: [String: Any]
    }

    static let rootfsSHA322 = "74eaa1f80aceb35a69f26a7772cd22848a51921323a32b2ae057b2a4c8188fd5"

    static func basePath() -> String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Dylix/iSH-v1").path
    }

    // MARK: - Safety predicates (Dylix originals, Swift spelling)

    private static func isPlainDirectory(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0
            && (st.st_mode & S_IFMT) == S_IFDIR
            && (st.st_mode & S_IFMT) != S_IFLNK
    }

    private static func isRegularFile(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0
            && (st.st_mode & S_IFMT) == S_IFREG
            && st.st_nlink == 1
    }

    private static func isSafeBase(_ base: String) -> Bool {
        (base as NSString).isAbsolutePath
            && base == (base as NSString).standardizingPath
            && base == (base as NSString).resolvingSymlinksInPath
            && isPlainDirectory(base)
    }

    private static func isCanonicalDirectory(_ path: String) -> Bool {
        isPlainDirectory(path) && path == (path as NSString).resolvingSymlinksInPath
    }

    private static func isValidRoot(_ path: String) -> Bool {
        isCanonicalDirectory(path)
            && isPlainDirectory((path as NSString).appendingPathComponent("data"))
            && isRegularFile((path as NSString).appendingPathComponent("meta.db"))
            && isRegularFile((path as NSString).appendingPathComponent(".dylix-rootfs-v1"))
    }

    private static func databaseValid(root: String) -> Bool {
        let dbPath = (root as NSString).appendingPathComponent("meta.db")
        var db: OpaquePointer?
        var stmt: OpaquePointer?
        var ok = false
        if sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
           sqlite3_prepare_v2(db, "PRAGMA quick_check", -1, &stmt, nil) == SQLITE_OK,
           sqlite3_step(stmt) == SQLITE_ROW,
           let value = sqlite3_column_text(stmt, 0) {
            ok = String(cString: value) == "ok"
        }
        sqlite3_finalize(stmt)
        if let db { sqlite3_close(db) }
        return ok
    }

    private static func measureTree(_ path: String) -> (bytes: UInt64, files: Int) {
        var bytes: UInt64 = 0
        var files = 0
        var inodes: Set<String> = []
        func visit(_ item: String) {
            var st = stat()
            guard lstat(item, &st) == 0 else { return }
            let key = "\(st.st_dev):\(st.st_ino)"
            if (st.st_mode & S_IFMT) != S_IFREG || !inodes.contains(key) {
                bytes += UInt64(st.st_blocks) * 512
            }
            if (st.st_mode & S_IFMT) == S_IFREG {
                files += 1
                inodes.insert(key)
            }
        }
        visit(path)
        let walk = FileManager.default.enumerator(atPath: path)
        while let name = walk?.nextObject() as? String {
            let item = (path as NSString).appendingPathComponent(name)
            var st = stat()
            if lstat(item, &st) == 0, (st.st_mode & S_IFMT) == S_IFLNK {
                walk?.skipDescendants()
            }
            visit(item)
        }
        return (bytes, files)
    }

    private static func writeRecord(_ record: [String: Any], path: String) throws {
        let data = try PropertyListSerialization.data(
            fromPropertyList: record, format: .binary, options: 0)
        try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
    }

    private static func isLiveDNSMount(root: String, entry: String, path: String) -> Bool {
        let fm = FileManager.default
        guard root == RootfsManager.shared.rootfsPath.path,
              entry == "data/etc/resolv.conf",
              let library = fm.urls(for: .libraryDirectory, in: .userDomainMask).first,
              let target = try? fm.destinationOfSymbolicLink(atPath: path)
        else { return false }

        // Match the exact host file created by ISHKernel.mountDnsConfig.
        // fakefs normally uses a relative link, with an absolute fallback.
        let absoluteTarget = (target as NSString).isAbsolutePath
            ? target
            : ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(target)
        let dnsPath = library.appendingPathComponent("DylixChat/dns/resolv.conf").path
        return (absoluteTarget as NSString).standardizingPath == (dnsPath as NSString).standardizingPath
    }

    /// Hardlink-preserving copy of a validated root. Returns false (and
    /// removes the partial target) on any anomaly.
    private static func copyRoot(from: String, to: String) -> Bool {
        let fm = FileManager.default
        guard isValidRoot(from), databaseValid(root: from),
              isCanonicalDirectory((to as NSString).deletingLastPathComponent),
              !fm.fileExists(atPath: to)
        else { return false }
        do {
            try fm.createDirectory(atPath: to, withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: 0o700])
        } catch { return false }
        var ok = true
        var links: [String: String] = [:]
        guard let walk = fm.enumerator(atPath: from) else { return false }
        for case let name as String in walk {
            let source = (from as NSString).appendingPathComponent(name)
            let target = (to as NSString).appendingPathComponent(name)
            var st = stat()
            guard lstat(source, &st) == 0 else { ok = false; break }
            let mode = st.st_mode & S_IFMT
            if mode == S_IFLNK, isLiveDNSMount(root: from, entry: name, path: source) {
                walk.skipDescendants()
                continue
            }
            if mode != S_IFREG && mode != S_IFDIR { ok = false; break }
            let inode = "\(st.st_dev):\(st.st_ino)"
            do {
                if mode == S_IFDIR {
                    try fm.createDirectory(atPath: target, withIntermediateDirectories: false,
                                           attributes: [.posixPermissions: 0o700])
                } else if let first = links[inode] {
                    guard link(first, target) == 0 else { ok = false; break }
                } else {
                    try fm.copyItem(atPath: source, toPath: target)
                    if st.st_nlink > 1 { links[inode] = target }
                }
            } catch { ok = false; break }
        }
        ok = ok && isValidRoot(to) && databaseValid(root: to)
        if !ok { try? fm.removeItem(atPath: to) }
        return ok
    }

    // MARK: - Inventory

    static func inventory() -> Inventory {
        let base = basePath()
        let live = RootfsManager.shared.rootfsPath.path
        let marker = (try? String(contentsOfFile: (live as NSString).appendingPathComponent(".dylix-rootfs-v1"),
                                  encoding: .utf8)) ?? ""
        let version = marker.trimmingCharacters(in: .whitespacesAndNewlines) == rootfsSHA322
            ? "Alpine 3.22.0" : "Alpine 3.21.0"
        var snapshots: [SnapshotInfo] = []
        let backupBase = (base as NSString).appendingPathComponent("snapshots")
        if isCanonicalDirectory(backupBase),
           let names = try? FileManager.default.contentsOfDirectory(atPath: backupBase) {
            for name in names where UUID(uuidString: name) != nil {
                let path = (backupBase as NSString).appendingPathComponent(name)
                let plist = (path as NSString).appendingPathComponent("snapshot.plist")
                guard isCanonicalDirectory(path), isRegularFile(plist),
                      let meta = NSDictionary(contentsOfFile: plist) as? [String: Any],
                      isValidRoot((path as NSString).appendingPathComponent("rootfs"))
                else { continue }
                let measured = measureTree(path)
                snapshots.append(SnapshotInfo(
                    id: name,
                    createdAt: (meta["createdAt"] as? Date) ?? Date.distantPast,
                    reason: (meta["reason"] as? String) ?? "",
                    bytes: measured.bytes, files: measured.files))
            }
        }
        snapshots.sort { $0.createdAt > $1.createdAt }
        let pendingPath = (base as NSString).appendingPathComponent("pending-maintenance.plist")
        let pending: [String: Any]
        if isRegularFile(pendingPath),
           let dict = NSDictionary(contentsOfFile: pendingPath) as? [String: Any] {
            pending = dict
        } else {
            pending = [:]
        }
        return Inventory(version: version,
                         bytes: measureTree(base).bytes,
                         liveValid: isValidRoot(live) && databaseValid(root: live),
                         snapshots: snapshots, pending: pending)
    }

    // MARK: - Schedule / cancel / delete

    /// Record a maintenance operation to run before the next boot.
    /// Only one pending operation may exist at a time.
    static func schedule(_ operation: Operation, snapshot: String? = nil) throws {
        let base = basePath()
        let live = RootfsManager.shared.rootfsPath.path
        try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        guard isSafeBase(base), isValidRoot(live) else {
            throw DylixISHEnvironmentError.invalidOperation
        }
        let pending = (base as NSString).appendingPathComponent("pending-maintenance.plist")
        guard !FileManager.default.fileExists(atPath: pending) else {
            throw DylixISHEnvironmentError.pendingAlreadyExists
        }
        if operation == .restore {
            guard let snapshot, UUID(uuidString: snapshot) != nil else {
                throw DylixISHEnvironmentError.invalidSnapshot
            }
            let path = ((base as NSString).appendingPathComponent("snapshots") as NSString)
                .appendingPathComponent(snapshot)
            let meta = NSDictionary(contentsOfFile:
                (path as NSString).appendingPathComponent("snapshot.plist")) as? [String: Any]
            guard isCanonicalDirectory(path),
                  isRegularFile((path as NSString).appendingPathComponent("snapshot.plist")),
                  isValidRoot((path as NSString).appendingPathComponent("rootfs")),
                  meta != nil
            else { throw DylixISHEnvironmentError.invalidSnapshot }
        }
        try writeRecord(["operation": operation.rawValue,
                         "snapshot": snapshot ?? "",
                         "requestedAt": Date()], path: pending)
    }

    static func deleteSnapshot(_ identifier: String) throws {
        let base = basePath()
        guard isSafeBase(base), UUID(uuidString: identifier) != nil else {
            throw DylixISHEnvironmentError.invalidSnapshot
        }
        let pending = (base as NSString).appendingPathComponent("pending-maintenance.plist")
        guard !FileManager.default.fileExists(atPath: pending) else {
            throw DylixISHEnvironmentError.pendingAlreadyExists
        }
        let path = ((base as NSString).appendingPathComponent("snapshots") as NSString)
            .appendingPathComponent(identifier)
        let meta = NSDictionary(contentsOfFile:
            (path as NSString).appendingPathComponent("snapshot.plist")) as? [String: Any]
        guard isCanonicalDirectory(path),
              isRegularFile((path as NSString).appendingPathComponent("snapshot.plist")),
              isValidRoot((path as NSString).appendingPathComponent("rootfs")),
              meta != nil
        else { throw DylixISHEnvironmentError.invalidSnapshot }
        try FileManager.default.removeItem(atPath: path)
    }

    static func cancelPending() throws {
        let base = basePath()
        guard isSafeBase(base) else { throw DylixISHEnvironmentError.invalidEnvironment }
        let path = (base as NSString).appendingPathComponent("pending-maintenance.plist")
        if FileManager.default.fileExists(atPath: path) {
            try FileManager.default.removeItem(atPath: path)
        }
    }

    // MARK: - Apply (before boot only)

    /// Apply the pending operation. MUST run before iSH boots: the
    /// kernel cannot be re-mounted in-process, so a reset/restore
    /// after boot would strand the running fakefs.
    /// - Returns: true when there was nothing pending or the operation
    ///   completed. Throws, keeping the original data, on any failure.
    @discardableResult
    static func applyPending() throws -> Bool {
        let base = basePath()
        let fm = FileManager.default
        let pending = (base as NSString).appendingPathComponent("pending-maintenance.plist")
        // Nothing pending (including a fresh install where the base
        // directory does not exist yet) is a fast no-op, not an error.
        guard fm.fileExists(atPath: pending) else { return true }
        guard isSafeBase(base) else { throw DylixISHEnvironmentError.invalidEnvironment }
        guard isRegularFile(pending),
              let plan = NSDictionary(contentsOfFile: pending) as? [String: Any],
              let operationRaw = plan["operation"] as? String,
              let operation = Operation(rawValue: operationRaw)
        else { throw DylixISHEnvironmentError.invalidOperation }

        let live = RootfsManager.shared.rootfsPath.path
        let backupBase = (base as NSString).appendingPathComponent("snapshots")
        let rollback = live + ".previous"

        // Recover an interrupted cutover before processing anything else.
        if isPlainDirectory(rollback) {
            if isPlainDirectory(live) { throw DylixISHEnvironmentError.interruptedCutover }
            try fm.moveItem(atPath: rollback, toPath: live)
        }
        guard isValidRoot(live) else { throw DylixISHEnvironmentError.incompleteRoot }
        if !fm.fileExists(atPath: backupBase) {
            do {
                try fm.createDirectory(atPath: backupBase, withIntermediateDirectories: false,
                                       attributes: [.posixPermissions: 0o700])
            } catch { throw DylixISHEnvironmentError.invalidEnvironment }
        }
        guard isPlainDirectory(backupBase),
              backupBase == (backupBase as NSString).resolvingSymlinksInPath
        else { throw DylixISHEnvironmentError.invalidEnvironment }

        let backup = (backupBase as NSString).appendingPathComponent(UUID().uuidString)
        let stage = (base as NSString).appendingPathComponent(".restore-" + UUID().uuidString)
        do {
            try fm.createDirectory(atPath: backup, withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: 0o700])
        } catch { throw DylixISHEnvironmentError.ioFailed(error.localizedDescription) }
        guard copyRoot(from: live, to: (backup as NSString).appendingPathComponent("rootfs")) else {
            try? fm.removeItem(atPath: backup)
            throw DylixISHEnvironmentError.ioFailed("快照包含异常文件或复制校验失败，原环境已保留。")
        }
        do {
            try writeRecord(["createdAt": Date(), "reason": operation.rawValue],
                            path: (backup as NSString).appendingPathComponent("snapshot.plist"))
        } catch {
            try? fm.removeItem(atPath: backup)
            throw error
        }
        if operation == .backup {
            try fm.removeItem(atPath: pending)
            return true
        }
        if operation == .restore {
            guard let identifier = plan["snapshot"] as? String,
                  UUID(uuidString: identifier) != nil
            else {
                throw DylixISHEnvironmentError.invalidSnapshot
            }
            let source = ((backupBase as NSString).appendingPathComponent(identifier) as NSString)
                .appendingPathComponent("rootfs")
            let meta = NSDictionary(contentsOfFile:
                ((source as NSString).deletingLastPathComponent as NSString)
                .appendingPathComponent("snapshot.plist")) as? [String: Any]
            guard isCanonicalDirectory((source as NSString).deletingLastPathComponent),
                  isRegularFile(((source as NSString).deletingLastPathComponent as NSString)
                    .appendingPathComponent("snapshot.plist")),
                  meta != nil,
                  copyRoot(from: source, to: stage)
            else { throw DylixISHEnvironmentError.invalidSnapshot }
        }
        do {
            try fm.moveItem(atPath: live, toPath: rollback)
        } catch {
            try? fm.removeItem(atPath: stage)
            throw error
        }
        if operation == .restore {
            do {
                try fm.moveItem(atPath: stage, toPath: live)
            } catch {
                try? fm.moveItem(atPath: rollback, toPath: live)
                throw error
            }
        }
        do {
            try fm.removeItem(atPath: pending)
        } catch {
            if fm.fileExists(atPath: live) { try? fm.moveItem(atPath: live, toPath: stage) }
            try? fm.moveItem(atPath: rollback, toPath: live)
            try? fm.removeItem(atPath: stage)
            throw error
        }
        // Verified backup is retained for every reset/restore.
        // Root recreation is handled by RootfsManager.installIfNeeded.
        try? fm.removeItem(atPath: rollback)
        return true
    }
}
