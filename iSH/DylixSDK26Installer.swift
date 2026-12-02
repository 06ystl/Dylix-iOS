import Foundation

/// SDK 26.0 installer (G-5 wiring).
///
/// Connects `DylixToolBatch.installSDK26` to `DylixPinnedResourceStore`:
/// download the pinned `sdk26` zip from `DylixResources/DownloadResources.json`
/// (43,195,711 bytes, SHA-256 `3671d08c…def7`), verify it, extract it to the
/// SDK location, and mark it complete — mirroring the ObjC original
/// `TMCPrepareSelectedSDK` (`DylixCore/SDKResources.m`, 26.0 branch) without
/// depending on the still-missing `DXResourceStore` (G-4).
///
/// Destination (same as the ObjC original):
/// `<ApplicationSupport>/Dylix/DownloadedResources/SDK26Installed/<sha256>/`,
/// with a `.complete` marker file whose contents equal the SHA-256 and a
/// `usr/include/stdio.h` sanity check. A valid extraction left by the old
/// code path at `<Caches>/TweakForgeSDK/<sha256>/` is migrated instead of
/// re-downloaded, again mirroring `TMCPrepareSelectedSDK`.
///
/// Extraction uses the tree's own pure-Swift `BackupZipExtractor`
/// (`Agent/Backup/BackupZipExtractor.swift`, path-traversal guarded), so
/// this installer does not need the DylixCore bridging header (G-1) or
/// `TMCExtractArchive`.
///
/// Wiring: `DylixToolBatch.installSDK26Step` falls back to this installer
/// when no closure was injected, so the batch works from any entry point;
/// `configure()` also lets an explicit caller (the tool-install page's view
/// model) install the closure the way the SDK lane originally intended.
/// The closure is still honoured first when set — this file is the default,
/// not a replacement for injection.
enum DylixSDK26Installer {
    static let didInstallNotification = Notification.Name("DylixSDK26DidInstall")

    private static func notifyInstalled() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: didInstallNotification, object: nil) }
    }

    /// Pinned digest from `DownloadResources.json`; the literal is only a
    /// fallback if the catalog entry is unreadable.
    static let pinnedSHA256 = "3671d08c6cc54298517126494b38dab4829fd8235ba240ba913d74a17f71def7"

    static var digest: String {
        DylixPinnedResourceStore.entry(for: "sdk26")?.sha256 ?? pinnedSHA256
    }

    /// `<ApplicationSupport>/Dylix/DownloadedResources/SDK26Installed/<digest>`
    static var installedRoot: String? {
        guard let dir = DylixPinnedResourceStore.directory() else { return nil }
        return ((dir as NSString)
            .appendingPathComponent("SDK26Installed") as NSString)
            .appendingPathComponent(digest)
    }

    /// Old extraction location the ObjC code migrates from.
    static var legacyRoot: String? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        return caches.appendingPathComponent("TweakForgeSDK").appendingPathComponent(digest).path
    }

    /// True when the marker file equals the digest and the SDK's
    /// `usr/include/stdio.h` exists (either location).
    static var isInstalled: Bool {
        for root in [installedRoot, legacyRoot].compactMap({ $0 }) {
            let marker = (root as NSString).appendingPathComponent(".complete")
            let header = (root as NSString).appendingPathComponent("usr/include/stdio.h")
            let settingsPath = (root as NSString).appendingPathComponent("SDKSettings.plist")
            let version = (NSDictionary(contentsOfFile: settingsPath)?["Version"] as? String)
            if (try? String(contentsOfFile: marker, encoding: .utf8)) == digest,
               version == "26.0",
               FileManager.default.fileExists(atPath: header) {
                return true
            }
        }
        return false
    }

    /// Install the closure into the batch queue (idempotent).
    static func configure() {
        DylixToolBatch.shared.installSDK26 = { completion in
            install(completion: completion)
        }
    }

    /// Closure-shaped entry point: calls `completion` exactly once.
    static func install(completion: @escaping (Result<Void, Error>) -> Void) {
        Task.detached(priority: .userInitiated) {
            do {
                try await install()
                completion(.success(()))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// Download (if needed) → verify → extract → mark complete.
    static func install() async throws {
        if isInstalled {
            NSLog("[SDK26] 已安装，跳过下载")
            notifyInstalled()
            return
        }
        guard let destination = installedRoot else {
            throw NSError(domain: "Dylix.SDK26", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "SDK 26.0 安装目录不可用，请检查存储权限后在“安装工具”页重试。"])
        }

        // 1. Download via the pinned store (size + SHA-256 verified there).
        //    The store only reports progress at completion, so log the phases.
        NSLog("[SDK26] 开始下载 iOS 26.0 SDK（43,195,711 字节）")
        let zipPath: String
        do {
            zipPath = try await DylixPinnedResourceStore.shared.fetch("sdk26") { progress in
                NSLog("[SDK26] 下载进度 %.0f%%", progress * 100)
            }
        } catch {
            throw NSError(domain: "Dylix.SDK26", code: 2, userInfo: [NSLocalizedDescriptionKey:
                "SDK 26.0 下载失败：\(error.localizedDescription)。请在“安装工具”页重试（需要联网），或删除下载缓存后重新下载。"])
        }
        NSLog("[SDK26] 下载完成，正在校验")
        guard DylixRootCatalog.sha256Hex(ofFileAtPath: zipPath) == digest else {
            throw NSError(domain: "Dylix.SDK26", code: 3, userInfo: [NSLocalizedDescriptionKey:
                "SDK 26.0 SHA-256 校验失败，请删除下载缓存后在“安装工具”页重新下载。"])
        }

        // 2. Migrate a valid old-location extraction instead of re-extracting.
        if let legacy = legacyRoot,
           (try? String(contentsOfFile: (legacy as NSString).appendingPathComponent(".complete"),
                         encoding: .utf8)) == digest,
           FileManager.default.fileExists(atPath: (legacy as NSString).appendingPathComponent("usr/include/stdio.h")),
           !FileManager.default.fileExists(atPath: destination) {
            do {
                try FileManager.default.createDirectory(
                    atPath: (destination as NSString).deletingLastPathComponent,
                    withIntermediateDirectories: true)
                try FileManager.default.moveItem(atPath: legacy, toPath: destination)
                NSLog("[SDK26] 已迁移旧位置的安装")
                notifyInstalled()
                return
            } catch {
                NSLog("[SDK26] 旧位置迁移失败，改为重新解压：%@", error.localizedDescription)
            }
        }

        // 3. Extract to staging, verify, mark complete, move into place.
        let fm = FileManager.default
        let parent = (destination as NSString).deletingLastPathComponent
        let staging = (parent as NSString).appendingPathComponent("preparing-" + UUID().uuidString)
        do {
            try fm.createDirectory(atPath: parent, withIntermediateDirectories: true)
            NSLog("[SDK26] 开始解压")
            try BackupZipExtractor.extract(URL(fileURLWithPath: zipPath), to: URL(fileURLWithPath: staging))
            let settings = NSDictionary(contentsOfFile:
                (staging as NSString).appendingPathComponent("SDKSettings.plist"))
            let versionOK = (settings?["Version"] as? String) == "26.0"
            let headerOK = fm.fileExists(atPath: (staging as NSString).appendingPathComponent("usr/include/stdio.h"))
            guard versionOK, headerOK else {
                throw NSError(domain: "Dylix.SDK26", code: 4, userInfo: [NSLocalizedDescriptionKey:
                    "SDK 26.0 解压后缺少必要头文件（SDKSettings.plist 版本不是 26.0 或无 usr/include/stdio.h），安装已中止。"])
            }
            try digest.write(toFile: (staging as NSString).appendingPathComponent(".complete"),
                             atomically: true, encoding: .utf8)
            if fm.fileExists(atPath: destination) {
                try fm.removeItem(atPath: destination)
            }
            try fm.moveItem(atPath: staging, toPath: destination)
            NSLog("[SDK26] 安装完成：%@", destination)
            notifyInstalled()
        } catch {
            try? fm.removeItem(atPath: staging)
            throw error
        }
    }
}
