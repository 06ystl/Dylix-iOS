import Foundation

private let importLog = AppLogger(category: "Share")

/// Ingests a `file://` URL that arrived via "Open in Dylix" / "Copy to Dylix"
/// from the Files app (or any document provider) into the SAME PendingShare
/// pipeline the Share Extension uses. The file is copied into the App Group
/// shared transfer directory and surfaced as a `.attachment` item, so it flows
/// through AIChatView.injectPendingShareIfNeeded — which already detects a
/// Provider-export JSON and prompts import-vs-attach (#678). No separate
/// detection path. [T-ios-json-open-provider-import-prompt]
enum ExternalFileImporter {

    /// True if `url` is a local file we should ingest (vs a `dylix://` deep link).
    static func canIngest(_ url: URL) -> Bool {
        url.isFileURL
    }

    /// Copy the incoming file into the shared transfer dir and raise a pending
    /// share so the normal consume → detect → prompt flow runs. Returns true if
    /// the file was staged. Files-app URLs are typically security-scoped, so we
    /// bracket the read with start/stopAccessingSecurityScopedResource and copy
    /// into our sandbox before the scope is released.
    @MainActor private static var recentURLs: [URL: TimeInterval] = [:]
    @MainActor private static var deferredURLs: [URL] = []

    @MainActor static func replayDeferred() {
        let urls = deferredURLs
        deferredURLs.removeAll()
        for url in urls { ingest(url, into: .shared) }
    }

    @MainActor
    @discardableResult
    static func ingest(_ url: URL, into coordinator: ShareCoordinator) -> Bool {
        guard url.isFileURL else { return false }
        if SessionLockStore.shared.appIsLocked {
            if !deferredURLs.contains(url) { deferredURLs.append(url) }
            return true
        }
        let now = ProcessInfo.processInfo.systemUptime
        recentURLs = recentURLs.filter { now - $0.value < 2 }
        let key = url.standardizedFileURL
        guard recentURLs[key] == nil else { return true }
        recentURLs[key] = now

        let directory = SharedContainerStore.sharedFileDirectory
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        if DylixProjectReceipts.isProjectFile(url) || isFolder || directory == nil {
            DylixProjectReceipts.stage(url)
            return true
        }
        guard let dir = directory else { return false }

        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        // Use a unique on-disk name to avoid colliding with a concurrent share,
        // but keep the original extension so downstream type checks (e.g. the
        // .json gate in providerExportJSON) still work.
        let ext = url.pathExtension
        let stagedName = "open-\(UUID().uuidString)" + (ext.isEmpty ? "" : ".\(ext)")
        let dest = dir.appendingPathComponent(stagedName)
        do {
            // NSFileCoordinator gives the document provider a chance to
            // materialize a not-yet-downloaded iCloud file before we copy.
            var coordErr: NSError?
            var copyErr: Error?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordErr) { readURL in
                do {
                    if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
                    try fm.copyItem(at: readURL, to: dest)
                } catch { copyErr = error }
            }
            if let coordErr { throw coordErr }
            if let copyErr { throw copyErr }
        } catch {
            importLog.error("[Share] ingest: failed to copy \(url.lastPathComponent): \(error.localizedDescription)")
            ShareFeedbackToast.show("接收失败：\(error.localizedDescription)", duration: 5)
            return false
        }

        let share = PendingShare(
            items: [PendingShare.Item(kind: .attachment, value: stagedName)],
            timestamp: Date()
        )
        SharedContainerStore.savePendingShare(share)
        importLog.info("[Share] ingest: staged \(url.lastPathComponent) as \(stagedName) and raising pending share")
        Task { @MainActor in coordinator.raisePendingShare() }
        return true
    }
}

extension Notification.Name {
    static let dylixProjectFileReceived = Notification.Name("dylixProjectFileReceived")
}

enum DylixProjectReceipts {
    private static let archiveSuffixes = [".zip", ".7z", ".rar", ".tar", ".tar.gz", ".tgz", ".tar.bz2", ".tbz2", ".tar.xz", ".txz"]
    private static let sourceExtensions: Set<String> = ["m", "mm", "h", "hpp", "c", "cc", "cpp", "swift", "x", "xm", "xi", "xmi"]
    private static let worker = DispatchQueue(label: "com.dylix.project-receive", qos: .utility)

    // Accessed only on worker. If a source cannot be deleted after a successful
    // copy, keep it from creating duplicate receipts for this process lifetime.
    private static var processedPending: Set<URL> = []
    private static var reportedFailures: Set<URL> = []

    @MainActor
    static func drainPending() {
        guard !SessionLockStore.shared.appIsLocked else { return }
        worker.async {
            var received = 0
            var failures: [String] = []
            for url in TFIncomingPendingURLs() where !processedPending.contains(url) {
                var error: NSError?
                if TFIncomingStage(url, &error) != nil {
                    processedPending.insert(url)
                    reportedFailures.remove(url)
                    if (try? FileManager.default.removeItem(at: url)) != nil {
                        processedPending.remove(url)
                    }
                    received += 1
                } else if reportedFailures.insert(url).inserted {
                    failures.append(error?.localizedDescription ?? "无法读取该文件。")
                }
            }
            DispatchQueue.main.async {
                if received > 0 {
                    NotificationCenter.default.post(name: .dylixProjectFileReceived, object: nil)
                }
                if let failure = failures.first {
                    let prefix = received > 0 ? "已接收 \(received) 个文件。部分文件接收失败" : "接收失败"
                    ShareFeedbackToast.show("\(prefix)：\(failure)", duration: 5)
                } else if received > 0 {
                    ShareFeedbackToast.show("已接收 \(received) 个文件。可在「项目 → 打开项目 → 接收的文件」查看。", duration: 5)
                }
            }
        }
    }

    static func isShareJob(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "tweakforge" && url.host?.lowercased() == "incoming"
    }

    static func isArchive(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        return archiveSuffixes.contains { name.hasSuffix($0) }
    }

    static func isProjectFile(_ url: URL) -> Bool {
        isArchive(url) || sourceExtensions.contains(url.pathExtension.lowercased()) ||
            ["makefile", "mobilecompiler.json", "control"].contains(url.lastPathComponent.lowercased())
    }

    @MainActor
    static func takeProjectItems(from pending: PendingShare) -> PendingShare {
        guard let directory = SharedContainerStore.sharedFileDirectory else { return pending }
        let fm = FileManager.default
        let chatItems = pending.items.filter { item in
            guard item.kind == .attachment, item.value == (item.value as NSString).lastPathComponent,
                  item.value.hasPrefix("shared-"), !item.value.contains("\\") else { return true }
            let name = item.value.split(separator: "_", maxSplits: 1).last.map(String.init) ?? item.value
            let relative = URL(fileURLWithPath: name)
            let source = directory.appendingPathComponent(item.value)
            let isFolder = (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            guard isProjectFile(relative) || isFolder else { return true }
            let scratch = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let received = scratch.appendingPathComponent(relative.lastPathComponent)
            do {
                try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
                try fm.moveItem(at: source, to: received)
                stage(received, cleanup: scratch)
                return false
            } catch {
                try? fm.removeItem(at: scratch)
                // If staging cannot take ownership, retain the original chat attachment.
                return true
            }
        }
        return PendingShare(items: chatItems, timestamp: pending.timestamp)
    }

    static func stage(_ url: URL, cleanup: URL? = nil) {
        let scoped = url.startAccessingSecurityScopedResource()
        worker.async {
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
                if let cleanup { try? FileManager.default.removeItem(at: cleanup) }
            }
            var error: NSError?
            let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            let result: [AnyHashable: Any]?
            if isFolder, let zip = TFShareFolderArchive(url, url.lastPathComponent, &error) {
                defer { try? FileManager.default.removeItem(at: zip.deletingLastPathComponent()) }
                result = TFIncomingStage(zip, &error)
            } else if !isFolder {
                result = TFIncomingStage(url, &error)
            } else {
                result = nil
            }
            let success = result != nil
            let message = error?.localizedDescription ?? "无法读取该文件。"
            DispatchQueue.main.async {
                if success {
                    NotificationCenter.default.post(name: .dylixProjectFileReceived, object: nil)
                } else {
                    ShareFeedbackToast.show("接收失败：\(message)", duration: 5)
                }
            }
        }
    }
}
