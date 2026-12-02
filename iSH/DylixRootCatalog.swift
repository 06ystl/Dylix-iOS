//
//  DylixRootCatalog.swift
//  DylixApp
//
//  Dylix rootfs dual-version catalog — Swift port of Dylix
//  `App/AI/Sandbox/TFAIISHRootCatalog.h/.m` (Build255, a5564965).
//
//  Fixed catalog only: two official Alpine minirootfs archives, SHA-256
//  pinned. No custom rootfs is ever accepted. The bundled 3.21 archive is
//  the one shipped in `DylixResources/iSH/`; 3.22 is downloaded from the
//  official Alpine CDN into `ApplicationSupport/Dylix/RootArchives`
//  (0700). Selection is per session, stored in UserDefaults as
//  `DylixRootVersion-<sha256-hex session key>`.
//
//  This catalog governs SOURCE archives (tar.gz). The fakefs tree the
//  kernel boots is the *prepared* zip (`alpine-rootfs-<version>.zip`,
//  produced by `scripts/prepare_dylix_rootfs.sh` from the verified
//  archive); see `RootfsManager` for that mapping and for the
//  `.dylix-rootfs-v1` marker check.
//

import Foundation
import CryptoKit

/// One entry of the fixed rootfs catalog.
struct DylixRootEntry: Equatable {
    /// e.g. "alpine-3.21.0"
    let id: String
    /// e.g. "3.21.0"
    let version: String
    /// Lowercase hex SHA-256 of the source tar.gz.
    let sha256: String
    let url: String
    /// True only for the archive shipped inside the app bundle.
    let bundled: Bool

    /// Name of the prepared fakefs zip `scripts/prepare_dylix_rootfs.sh`
    /// produces from this entry's archive.
    var preparedZipName: String { "alpine-rootfs-\(version).zip" }
}

/// Errors use Dylix's exact user-facing strings so the UI text stays identical.
enum DylixRootCatalogError: Error, LocalizedError {
    case invalidSessionKey
    case unknownVersion
    case missingOrHashMismatch
    case bundledOrDownloading
    case notDownloadable
    case alreadyDownloading
    case downloadTooLarge
    case downloadFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .invalidSessionKey: return "会话标识无效"
        case .unknownVersion: return "版本不在内置官方目录中"
        case .missingOrHashMismatch: return "rootfs 缺失或官方固定哈希不符；未切换环境。"
        case .bundledOrDownloading: return "内置资源或正在下载的归档不可删除"
        case .notDownloadable: return "请选择可下载的官方版本"
        case .alreadyDownloading: return "已有版本下载，请先等待或取消"
        case .downloadTooLarge: return "rootfs 下载超过32 MiB，已停止"
        case .downloadFailed(let m): return m
        case .cancelled: return "下载已取消，可再次选择继续下载"
        }
    }
}

final class DylixRootCatalog: NSObject {
    static let shared = DylixRootCatalog()

    // MARK: - Fixed catalog (TFAIISHRootCatalog.catalog, verbatim)

    static let catalog: [DylixRootEntry] = [
        DylixRootEntry(
            id: "alpine-3.21.0", version: "3.21.0",
            sha256: "f31202c4070c4ef7de9e157e1bd01cb4da3a2150035d74ea5372c5e86f1efac1",
            url: "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/aarch64/alpine-minirootfs-3.21.0-aarch64.tar.gz",
            bundled: true
        ),
        DylixRootEntry(
            id: "alpine-3.22.0", version: "3.22.0",
            sha256: "74eaa1f80aceb35a69f26a7772cd22848a51921323a32b2ae057b2a4c8188fd5",
            url: "https://dl-cdn.alpinelinux.org/alpine/v3.22/releases/aarch64/alpine-minirootfs-3.22.0-aarch64.tar.gz",
            bundled: false
        ),
    ]

    /// SHA-256 of the archive the bundled 3.21 rootfs was built from.
    /// `TFAIISHRuntime` writes this into `.dylix-rootfs-v1` and refuses
    /// the offline developer-tools kit on any other rootfs.
    static let rootfsSHA321 = "f31202c4070c4ef7de9e157e1bd01cb4da3a2150035d74ea5372c5e86f1efac1"

    /// Dylix `SessionKey`: SHA-256 hex of the UTF-8 session string
    /// (`TFAIDigest`, `App/AI/Permissions/TFAIPolicy.m`).
    static func sessionKey(for sessionId: String) -> String {
        sha256Hex(of: Data(sessionId.utf8))
    }

    static func isValidSessionKey(_ key: String) -> Bool {
        key.count == 64 && key.unicodeScalars.allSatisfy {
            ("0"..."9").contains($0) || ("a"..."f").contains($0)
        }
    }

    static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Streaming SHA-256 of a file; nil when the file cannot be read fully.
    static func sha256Hex(ofFileAtPath path: String) -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = handle.readData(ofLength: 65536)
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Paths

    /// `ApplicationSupport/Dylix/RootArchives`, created 0700.
    /// Returns nil when the directory cannot be created or is not
    /// symlink-free (same guard as the ObjC original).
    static func archivesDirectory() -> String? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = base.appendingPathComponent("Dylix/RootArchives").path
        let resolved = (dir as NSString).resolvingSymlinksInPath
        guard dir == resolved else { return nil }
        do {
            try FileManager.default.createDirectory(
                atPath: dir, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
        } catch {
            return nil
        }
        return dir
    }

    private func bundledArchivePath() -> String? {
        Bundle.main.path(forResource: "alpine-minirootfs-3.21.0-aarch64", ofType: "tar.gz", inDirectory: "iSH")
    }

    private func archivePath(for entry: DylixRootEntry) -> String? {
        if entry.bundled { return bundledArchivePath() }
        guard let dir = Self.archivesDirectory() else { return nil }
        return (dir as NSString).appendingPathComponent(entry.id + ".tar.gz")
    }

    private static func isRegularNonSymlinkFile(_ path: String) -> Bool {
        var st = stat()
        guard lstat(path, &st) == 0 else { return false }
        guard (st.st_mode & S_IFMT) == S_IFREG else { return false }
        return path == (path as NSString).resolvingSymlinksInPath
    }

    // MARK: - Cache info / selection

    /// Mirrors `+[TFAIISHRootCatalog cacheInfo:]`: cached (verified),
    /// bytes on disk, bundled flag.
    func cacheInfo(for identifier: String) -> [String: Any] {
        guard let entry = Self.catalog.first(where: { $0.id == identifier }) else { return [:] }
        let path = archivePath(for: entry)
        let attrs = path.flatMap { try? FileManager.default.attributesOfItem(atPath: $0) }
        let valid: Bool
        if let path, let size = attrs?[.size] as? NSNumber, size.uint64Value >= 0 {
            valid = Self.isRegularNonSymlinkFile(path)
                && Self.sha256Hex(ofFileAtPath: path) == entry.sha256
        } else {
            valid = false
        }
        return [
            "cached": valid,
            "bytes": attrs?[.size] as? NSNumber ?? 0,
            "bundled": entry.bundled,
        ]
    }

    /// Mirrors `+[TFAIISHRootCatalog selection:]`: the session's stored
    /// choice, or the first catalog entry (3.21) when unset/invalid.
    func selection(sessionKey key: String) -> DylixRootEntry {
        if Self.isValidSessionKey(key),
           let stored = UserDefaults.standard.string(forKey: "DylixRootVersion-" + key),
           let entry = Self.catalog.first(where: { $0.id == stored }) {
            return entry
        }
        return Self.catalog[0]
    }

    /// Mirrors `+[TFAIISHRootCatalog archive:]`: the verified source
    /// archive for the session's selection, or an error.
    func archive(sessionKey key: String) throws -> String {
        let entry = selection(sessionKey: key)
        guard let path = archivePath(for: entry),
              Self.isRegularNonSymlinkFile(path),
              Self.sha256Hex(ofFileAtPath: path) == entry.sha256
        else { throw DylixRootCatalogError.missingOrHashMismatch }
        return path
    }

    /// Mirrors `+[TFAIISHRootCatalog select:sessionKey:]`: store the
    /// choice only when the archive verifies; roll back on failure.
    @discardableResult
    func select(_ identifier: String, sessionKey key: String) throws -> Bool {
        guard Self.isValidSessionKey(key) else { throw DylixRootCatalogError.invalidSessionKey }
        guard Self.catalog.contains(where: { $0.id == identifier }) else {
            throw DylixRootCatalogError.unknownVersion
        }
        let setting = "DylixRootVersion-" + key
        let old = UserDefaults.standard.string(forKey: setting)
        UserDefaults.standard.set(identifier, forKey: setting)
        do {
            _ = try archive(sessionKey: key)
        } catch {
            if let old { UserDefaults.standard.set(old, forKey: setting) }
            else { UserDefaults.standard.removeObject(forKey: setting) }
            throw error
        }
        return true
    }

    /// Mirrors `+[TFAIISHRootCatalog removeArchive:error:]`.
    func removeArchive(_ identifier: String) throws {
        guard let entry = Self.catalog.first(where: { $0.id == identifier }),
              !entry.bundled,
              !(currentDownload?.entry.id == identifier)
        else { throw DylixRootCatalogError.bundledOrDownloading }
        guard let dir = Self.archivesDirectory() else { return }
        for suffix in [".tar.gz", ".resume", ".tar.gz.staging"] {
            let path = (dir as NSString).appendingPathComponent(identifier + suffix)
            if FileManager.default.fileExists(atPath: path) {
                try FileManager.default.removeItem(atPath: path)
            }
        }
    }

    // MARK: - On-device import & version switch

    /// Import a verified Alpine tar.gz into a fresh fakefs tree with
    /// `fakefs_import` (tools/fakefs.c, `libish_rootfs.a`). Blocking —
    /// call off the main thread. Throws with the fakefs error message
    /// on failure ("版本导入失败：…", Dylix's wording).
    static func importArchive(_ archivePath: String, to destination: String) throws {
        var err = fakefsify_error()
        var prog = progress()
        prog.cookie = nil
        prog.callback = nil
        let ok = archivePath.withCString { archive in
            destination.withCString { dest in
                fakefs_import(archive, dest, &err, prog)
            }
        }
        guard ok else {
            let message: String
            if let cMessage = err.message {
                message = String(cString: cMessage)
                free(cMessage)
            } else {
                message = "unknown"
            }
            throw DylixRootCatalogError.downloadFailed("版本导入失败：\(message)")
        }
    }

    /// Port of `-[TFAIISHRuntime scheduleRootVersion:session:completion:]`:
    /// prepare the requested version as a snapshot, then schedule an
    /// environment `restore` of it. The switch itself happens at the
    /// next boot (`DylixISHEnvironment.applyPending`), after a verified
    /// backup of the current rootfs is taken — the live rootfs is
    /// never discarded without a backup.
    ///
    /// Requires a live rootfs already (open the terminal once first);
    /// `DylixISHEnvironment.schedule` throws otherwise. Runs the
    /// blocking import on a utility queue; `completion` is called on
    /// the main thread.
    ///
    /// Deviation from Dylix, deliberate: Dylix selects the new version,
    /// verifies the archive, then restores the OLD selection (its
    /// per-session restore model tracks the switch in the snapshot,
    /// not in the selection). In this tree's single-rootfs model the
    /// stored selection must reflect the version being switched to,
    /// so the new selection is kept.
    func scheduleRootVersion(_ identifier: String, sessionKey key: String,
                             completion: @escaping (Error?) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            do {
                try self.scheduleRootVersionSync(identifier, sessionKey: key)
                DispatchQueue.main.async { completion(nil) }
            } catch {
                DispatchQueue.main.async { completion(error) }
            }
        }
    }

    private func scheduleRootVersionSync(_ identifier: String, sessionKey key: String) throws {
        guard let entry = Self.catalog.first(where: { $0.id == identifier }) else {
            throw DylixRootCatalogError.unknownVersion
        }
        guard Self.isValidSessionKey(key) else {
            throw DylixRootCatalogError.invalidSessionKey
        }
        try select(identifier, sessionKey: key)
        let archivePath = try archive(sessionKey: key)

        let base = DylixISHEnvironment.basePath()
        let backupBase = (base as NSString).appendingPathComponent("snapshots")
        guard backupBase == (backupBase as NSString).resolvingSymlinksInPath else {
            throw DylixRootCatalogError.downloadFailed("版本暂存目录不安全")
        }
        let snapshotId = UUID().uuidString
        let folder = (backupBase as NSString).appendingPathComponent(snapshotId)
        let destination = (folder as NSString).appendingPathComponent("rootfs")
        do {
            try FileManager.default.createDirectory(
                atPath: folder, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            try Self.importArchive(archivePath, to: destination)
            try entry.sha256.write(
                to: URL(fileURLWithPath: (destination as NSString).appendingPathComponent(".dylix-rootfs-v1")),
                atomically: true, encoding: .utf8)
            let plistPath = (folder as NSString).appendingPathComponent("snapshot.plist")
            let plist: [String: Any] = ["createdAt": Date(),
                                        "reason": "official-version",
                                        "version": identifier]
            let data = try PropertyListSerialization.data(
                fromPropertyList: plist, format: .binary, options: 0)
            try data.write(to: URL(fileURLWithPath: plistPath), options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: plistPath)
            try DylixISHEnvironment.schedule(.restore, snapshot: snapshotId)
        } catch {
            try? FileManager.default.removeItem(atPath: folder)
            throw error
        }
    }

    // MARK: - Download (3.22 only)

    /// 32 MiB hard cap (Dylix original; the 3.22 archive is ~4 MB).
    private static let maxDownloadBytes: Int64 = 32 * 1024 * 1024
    /// Resume data is capped at 1 MiB, stored 0600.
    private static let maxResumeBytes: UInt64 = 1024 * 1024

    private struct DownloadState {
        let entry: DylixRootEntry
        let task: URLSessionDownloadTask
        var progress: (Double) -> Void
        var completion: (Error?) -> Void
        var finished = false
    }

    private var session: URLSession?
    private var currentDownload: DownloadState?

    /// Mirrors `-[TFAIISHRootCatalog download:progress:completion:]`.
    /// One download at a time; no redirects; ephemeral session (no
    /// cache, no cookies); 180 s resource timeout; resume data only
    /// when it is a regular non-symlink file of ≤1 MiB.
    func download(_ identifier: String,
                  progress: @escaping (Double) -> Void,
                  completion: @escaping (Error?) -> Void) {
        if currentDownload != nil {
            completion(DylixRootCatalogError.alreadyDownloading)
            return
        }
        guard let entry = Self.catalog.first(where: { $0.id == identifier }),
              !entry.bundled
        else {
            completion(DylixRootCatalogError.notDownloadable)
            return
        }
        if (cacheInfo(for: identifier)["cached"] as? Bool) == true {
            completion(nil)
            return
        }
        guard let dir = Self.archivesDirectory(),
              let url = URL(string: entry.url)
        else {
            completion(DylixRootCatalogError.downloadFailed("rootfs 下载目录不可用"))
            return
        }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForResource = 180
        let session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        self.session = session
        let resumePath = (dir as NSString).appendingPathComponent(identifier + ".resume")
        var resumeData: Data?
        if Self.isRegularNonSymlinkFile(resumePath),
           let attrs = try? FileManager.default.attributesOfItem(atPath: resumePath),
           let size = attrs[.size] as? NSNumber,
           size.uint64Value <= Self.maxResumeBytes {
            resumeData = try? Data(contentsOf: URL(fileURLWithPath: resumePath))
        }
        let task: URLSessionDownloadTask
        if let resumeData {
            task = session.downloadTask(withResumeData: resumeData)
        } else {
            task = session.downloadTask(with: url)
        }
        currentDownload = DownloadState(entry: entry, task: task, progress: progress, completion: completion)
        task.resume()
    }

    func cancelDownload() {
        guard let state = currentDownload else { return }
        let entryId = state.entry.id
        state.task.cancel { [weak self] resumeData in
            guard let self, let dir = Self.archivesDirectory() else { return }
            if let resumeData {
                let path = (dir as NSString).appendingPathComponent(entryId + ".resume")
                try? resumeData.write(to: URL(fileURLWithPath: path), options: .atomic)
                try? FileManager.default.setAttributes(
                    [.posixPermissions: 0o600], ofItemAtPath: path)
            }
        }
    }

    private func finishDownload(_ error: Error?) {
        guard var state = currentDownload, !state.finished else { return }
        state.finished = true
        currentDownload = nil
        let done = state.completion
        state.completion = { _ in }
        session?.finishTasksAndInvalidate()
        session = nil
        done(error)
    }
}

// MARK: - URLSessionDownloadDelegate

extension DylixRootCatalog: URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        // Dylix original: redirects are refused outright.
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard let state = currentDownload, downloadTask == state.task, !state.finished else { return }
        if totalBytesWritten > Self.maxDownloadBytes || totalBytesExpectedToWrite > Self.maxDownloadBytes {
            downloadTask.cancel()
            finishDownload(DylixRootCatalogError.downloadTooLarge)
            return
        }
        state.progress(totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : 0)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let state = currentDownload, downloadTask == state.task, !state.finished else { return }
        let entry = state.entry
        let response = downloadTask.response as? HTTPURLResponse
        var error: Error?
        if (response?.statusCode != 200 && response?.statusCode != 206)
            || DylixRootCatalog.sha256Hex(ofFileAtPath: location.path) != entry.sha256 {
            error = DylixRootCatalogError.downloadFailed("HTTP 状态或官方 SHA-256 校验失败，未安装下载内容。")
        }
        guard let dir = Self.archivesDirectory() else {
            finishDownload(DylixRootCatalogError.downloadFailed("rootfs 下载目录不可用"))
            return
        }
        let target = (dir as NSString).appendingPathComponent(entry.id + ".tar.gz")
        if error == nil {
            let stage = target + ".staging"
            try? FileManager.default.removeItem(atPath: stage)
            do {
                try FileManager.default.copyItem(atPath: location.path, toPath: stage)
                if FileManager.default.fileExists(atPath: target) {
                    _ = try FileManager.default.replaceItemAt(
                        URL(fileURLWithPath: target),
                        withItemAt: URL(fileURLWithPath: stage),
                        backupItemName: nil, options: [])
                } else {
                    try FileManager.default.moveItem(atPath: stage, toPath: target)
                }
                try? FileManager.default.removeItem(
                    atPath: (dir as NSString).appendingPathComponent(entry.id + ".resume"))
            } catch let e {
                error = e
                try? FileManager.default.removeItem(atPath: stage)
            }
        }
        if error != nil {
            try? FileManager.default.removeItem(atPath: target + ".staging")
        }
        try? FileManager.default.removeItem(
            atPath: (dir as NSString).appendingPathComponent(entry.id + ".resume"))
        finishDownload(error)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let state = currentDownload, task == state.task, !state.finished else { return }
        guard let error else { return }
        let entryId = state.entry.id
        let nsError = error as NSError
        if nsError.code != NSURLErrorCancelled,
           nsError.userInfo[NSURLSessionDownloadTaskResumeData] == nil,
           let dir = Self.archivesDirectory() {
            try? FileManager.default.removeItem(
                atPath: (dir as NSString).appendingPathComponent(entryId + ".resume"))
        }
        if let dir = Self.archivesDirectory() {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: (dir as NSString).appendingPathComponent(entryId + ".tar.gz"))
        }
        if let resumeData = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data,
           let dir = Self.archivesDirectory() {
            let path = (dir as NSString).appendingPathComponent(entryId + ".resume")
            try? resumeData.write(to: URL(fileURLWithPath: path), options: .atomic)
        }
        let message = nsError.code == NSURLErrorCancelled
            ? "下载已取消，可再次选择继续下载"
            : "下载中断；可再次选择继续，若续传数据失效请重新下载"
        finishDownload(DylixRootCatalogError.downloadFailed(message))
    }
}
