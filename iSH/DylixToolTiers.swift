//
//  DylixToolTiers.swift
//  DylixApp
//
//  Dylix APK tool tiers — Swift port of Dylix
//  `App/AI/Sandbox/TFAIISHPackageCatalog.h` (22 fixed packages) and the
//  developer/reverse archive manifests
//  (`DylixResources/iSH/developer-tools.json`,
//  `DylixResources/iSH/reverse-tools.json`,
//  `DylixResources/DownloadResources.json`).
//
//  Fixed IDs only. No arbitrary command or user-supplied package name is
//  ever interpolated into a guest command: every command below is built
//  from an allowlisted package name. `apk` signature verification is
//  always on — never `--allow-untrusted`.
//
//  Guest `ldid` here is the *guest-side* standalone executable
//  (2.1.5-procursus7, built by Dylix `scripts/build_guest_ldid.py`,
//  pin in `DylixResources/iSH/GuestTools/ldid.json`). It is NOT the
//  iOS-side dylib signing done by LLD in the compiler lane.
//

import Foundation
import CryptoKit

/// One installable Linux package (Dylix `DXLinuxPackages()` row).
struct DylixLinuxPackage: Equatable {
    /// "apk:<name>" — the ID the batch queue and the UI use.
    let id: String
    let package: String
    let title: String
    let detail: String
    /// Guest binary path used for the installed check.
    let path: String
}

enum DylixToolTiers {
    /// The 22 fixed packages, verbatim from `TFAIISHPackageCatalog.h`.
    static let packages: [DylixLinuxPackage] = [
        .init(id: "apk:python3", package: "python3", title: "Python 3", detail: "脚本与自动化", path: "/usr/bin/python3"),
        .init(id: "apk:py3-pip", package: "py3-pip", title: "pip", detail: "Python 包管理", path: "/usr/bin/pip3"),
        .init(id: "apk:nodejs", package: "nodejs", title: "Node.js", detail: "JavaScript 运行时", path: "/usr/bin/node"),
        .init(id: "apk:npm", package: "npm", title: "npm", detail: "Node.js 包管理", path: "/usr/bin/npm"),
        .init(id: "apk:git", package: "git", title: "Git", detail: "版本管理", path: "/usr/bin/git"),
        .init(id: "apk:curl", package: "curl", title: "curl", detail: "HTTP 请求与下载", path: "/usr/bin/curl"),
        .init(id: "apk:wget", package: "wget", title: "wget", detail: "下载工具（完整 GNU 版）", path: "/usr/bin/wget"),
        .init(id: "apk:bash", package: "bash", title: "Bash", detail: "Shell 脚本", path: "/bin/bash"),
        .init(id: "apk:make", package: "make", title: "Make", detail: "构建任务", path: "/usr/bin/make"),
        .init(id: "apk:patch", package: "patch", title: "Patch", detail: "源码补丁", path: "/usr/bin/patch"),
        .init(id: "apk:file", package: "file", title: "File", detail: "识别二进制文件类型", path: "/usr/bin/file"),
        .init(id: "apk:binutils", package: "binutils", title: "Binutils", detail: "readelf · objdump · nm", path: "/usr/bin/readelf"),
        .init(id: "apk:llvm19", package: "llvm19", title: "LLVM 19", detail: "反汇编与对象文件分析", path: "/usr/bin/llvm-objdump"),
        .init(id: "apk:dpkg", package: "dpkg", title: "dpkg", detail: "DEB 包管理与提取", path: "/usr/bin/dpkg"),
        .init(id: "apk:libplist-util", package: "libplist-util", title: "Plist 工具", detail: "plistutil 格式转换", path: "/usr/bin/plistutil"),
        .init(id: "apk:zip", package: "zip", title: "ZIP", detail: "创建 ZIP 压缩包", path: "/usr/bin/zip"),
        .init(id: "apk:unzip", package: "unzip", title: "Unzip", detail: "解压 ZIP（完整工具）", path: "/usr/bin/unzip"),
        .init(id: "apk:xz", package: "xz", title: "XZ", detail: "XZ / LZMA 压缩", path: "/usr/bin/xz"),
        .init(id: "apk:tar", package: "tar", title: "GNU Tar", detail: "归档与提取", path: "/bin/tar"),
        .init(id: "apk:jq", package: "jq", title: "jq", detail: "JSON 查询与处理", path: "/usr/bin/jq"),
        .init(id: "apk:ripgrep", package: "ripgrep", title: "Ripgrep", detail: "快速文本检索 rg", path: "/usr/bin/rg"),
        .init(id: "apk:openssl", package: "openssl", title: "OpenSSL", detail: "证书、摘要与编码分析", path: "/usr/bin/openssl"),
    ]

    static func package(for identifier: String) -> DylixLinuxPackage? {
        packages.first { $0.id == identifier }
    }

    /// Fixed install command (`DXLinuxPackageCommand`, installing).
    /// The package name comes from the allowlist above, never from input.
    static func installCommand(for identifier: String) -> String? {
        guard let row = package(for: identifier) else { return nil }
        let owner = ".dylix-item-" + row.package
        return "set -e; apk --no-progress add --virtual '\(owner)' '\(row.package)'; apk info -e '\(row.package)' >/dev/null"
    }

    // (Uninstall commands live with the inventory section below:
    // `uninstallCommand(for:)` covers packages and both tiers.)

    // MARK: - Archive tiers (dylib.cn pinned downloads)

    struct ArchiveTier {
        let id: String
        let title: String
        let detail: String
        /// Top-level tools the kit provides (from the manifest `tools` list).
        let tools: [String]
        let file: String
        let bytes: UInt64
        let sha256: String
        let url: String
        /// Guest marker printed on successful install, watched for 600 s.
        let installedMarker: String
    }

    /// developer-tools: 142,069,760 bytes; 18 top-level tools; 63 pinned
    /// APKs inside (see `DylixResources/iSH/developer-tools.json`).
    /// The kit is only valid on Alpine 3.21 — enforced by
    /// `installDeveloperToolsArchive` via the `.dylix-rootfs-v1` marker.
    static let developerTools = ArchiveTier(
        id: "developer-tools", title: "开发工具",
        detail: "Python · Node/npm · Git · curl · dpkg · LLVM · ldid",
        tools: ["python3", "py3-pip", "nodejs", "npm", "git", "curl", "binutils", "file",
                "make", "patch", "tar", "xz", "zip", "unzip", "dpkg", "llvm19", "libplist", "bash"],
        file: "developer-tools-8cd9837844908fea.tar",
        bytes: 142_069_760,
        sha256: "8cd9837844908fea8e8fa29d3850c20951be61847604b816af99056bac844870",
        url: "https://dylib.cn/downloads/dylix/v1/developer-tools-8cd9837844908fea.tar",
        installedMarker: "DYLIX_DEVELOPER_TOOLS_INSTALLED"
    )

    /// reverse-tools: 30,576,640 bytes; radare2 6.2.6 + r2ghidra 6.2.6,
    /// installed into the isolated prefix `/opt/dylix-reverse` (never
    /// into the base rootfs). See `DylixResources/iSH/reverse-tools.json`.
    static let reverseTools = ArchiveTier(
        id: "reverse-tools", title: "逆向分析工具",
        detail: "radare2 · Ghidra 反编译引擎",
        tools: ["radare2", "r2ghidra"],
        file: "reverse-tools-8b4a5013ac2196c0.tar",
        bytes: 30_576_640,
        sha256: "8b4a5013ac2196c064c2648d4259e821d0ad8e15d06386e6217b163820f6bae6",
        url: "https://dylib.cn/downloads/dylix/v1/reverse-tools-8b4a5013ac2196c0.tar",
        installedMarker: "DYLIX_REVERSE_TOOLS_INSTALLED"
    )

    static let archiveTiers = [developerTools, reverseTools]

    static func archiveTier(for identifier: String) -> ArchiveTier? {
        archiveTiers.first { $0.id == identifier }
    }

    /// Guest-side ldid pin (`DylixResources/iSH/GuestTools/ldid.json`).
    static let guestLdidVersion = "2.1.5-procursus7"
    static let guestLdidRevision = "af86971ae72ec3ed3d0a699107c4e882324c941b"
    static let guestLdidSHA256 = "98c15d54fbd87789d4be4f1ac25631860bd22830442b5adea225fc3de38d8909"
    static let guestLdidSourceArchiveSHA256 = "26be4e97a9c0bf608e1b7b301bf1e51cdb77e6069bf20981f615923cc080b1b1"
    static let guestLdidLicense = "AGPL-3.0-or-later"

    // MARK: - Tool inventory state (Dylix `toolOperations` states)

    /// One row of `toolInventory`: mirrors the ObjC dictionary shape
    /// (`installed` / `managed` / `state` / `error` / `process_id` /
    /// `cached`) so the batch queue and the tools page can share it.
    struct InventoryRow {
        var installed = false
        var managed = false
        /// A completed inventory probe is idle. Active operations use their own state.
        var state = "idle"
        var error: String?
        var processID: String?
        var cached = false
    }

    /// Guest shell probe for the whole inventory in one round trip.
    /// Mirrors `toolInstalledOnQueue` / `packageOwnedOnQueue`
    /// (`TFAIISHToolResources.inc`): a package counts as installed
    /// only when the apk database `/lib/apk/db/installed` contains its
    /// `P:<name>` record AND its binary exists, is a regular file and
    /// is executable. `managed` means the apk db contains the
    /// `.dylix-item-<name>` virtual package this installer created.
    /// The developer tier counts as installed only when all five of
    /// python3 / node / npm / git / ldid are present and executable;
    /// the reverse tier when radare2 and its musl loader are.
    /// No user input reaches this script.
    static func inventoryProbeCommand() -> String {
        var lines = ["set -e"]
        for row in packages {
            lines.append(
                "if grep -q '^P:\(row.package)$' /lib/apk/db/installed 2>/dev/null && test -f '\(row.path)' && test -x '\(row.path)'; then echo '\(row.id)=1'; else echo '\(row.id)=0'; fi")
            lines.append(
                "if grep -q '^P:.dylix-item-\(row.package)$' /lib/apk/db/installed 2>/dev/null; then echo '\(row.id):managed=1'; else echo '\(row.id):managed=0'; fi")
        }
        lines.append("if test -f /usr/bin/python3 && test -x /usr/bin/python3 && test -f /usr/bin/node && test -x /usr/bin/node && test -f /usr/bin/npm && test -x /usr/bin/npm && test -f /usr/bin/git && test -x /usr/bin/git && test -f /usr/local/bin/ldid && test -x /usr/local/bin/ldid; then echo 'developer-tools=1'; else echo 'developer-tools=0'; fi")
        lines.append("if test -f /opt/dylix-reverse/usr/bin/radare2 && test -x /opt/dylix-reverse/usr/bin/radare2 && test -f /opt/dylix-reverse/lib/ld-musl-aarch64.so.1 && test -x /opt/dylix-reverse/lib/ld-musl-aarch64.so.1; then echo 'reverse-tools=1'; else echo 'reverse-tools=0'; fi")
        return lines.joined(separator: "; ")
    }

    static func parseInventoryProbe(_ output: String) -> [String: Bool] {
        var result: [String: Bool] = [:]
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2, !parts[0].hasSuffix(":managed") else { continue }
            result[String(parts[0])] = parts[1] == "1"
        }
        return result
    }

    static func parseInventoryManaged(_ output: String) -> [String: Bool] {
        var result: [String: Bool] = [:]
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2, parts[0].hasSuffix(":managed") else { continue }
            result[String(parts[0].dropLast(":managed".count))] = parts[1] == "1"
        }
        return result
    }

    /// Fixed uninstall commands (`uninstallTool`, verbatim).
    /// Developer: only removes the kit when the `.dylix-developer-tools`
    /// virtual package owns it; a legacy install without that record is
    /// refused ("Legacy tool installation has no ownership record…").
    /// Reverse: removes the whole isolated prefix.
    static func uninstallCommand(for identifier: String) -> String? {
        if package(for: identifier) != nil {
            // Single-package uninstall is DXLinuxPackageCommand(removing:).
            return uninstallCommandForPackage(identifier)
        }
        switch identifier {
        case "developer-tools":
            return "set -e; if apk info -e .dylix-developer-tools >/dev/null 2>&1; then apk del .dylix-developer-tools; else printf 'Legacy tool installation has no ownership record; refusing to remove user packages. Rebuild this Linux environment to reclaim it.\\n'; exit 2; fi; rm -f /usr/local/bin/ldid /usr/local/bin/lipo /usr/local/bin/otool /usr/local/bin/nm; rm -rf /opt/dylix-tools"
        case "reverse-tools":
            return "set -e; rm -rf /opt/dylix-reverse /opt/dylix-reverse-packages"
        default:
            return nil
        }
    }

    private static func uninstallCommandForPackage(_ identifier: String) -> String? {
        guard let row = package(for: identifier) else { return nil }
        let owner = ".dylix-item-" + row.package
        return "set -e; if apk info -e '\(owner)' >/dev/null 2>&1; then apk del '\(owner)'; else printf 'Not managed by this installer; no user packages removed.\\n'; exit 3; fi"
    }

    /// Autoload preference keys (`DylixISHDeveloperToolsAutoload` /
    /// `DylixISHReverseToolsAutoload`). Uninstall turns the matching
    /// one off; a failed tier uninstall leaves it on when the tier is
    /// still installed.
    static func autoloadPreference(for tierId: String) -> String? {
        switch tierId {
        case "developer-tools": return "DylixISHDeveloperToolsAutoload"
        case "reverse-tools": return "DylixISHReverseToolsAutoload"
        default: return nil
        }
    }

    /// Packages the user chose to keep installed across sessions
    /// (`DylixISHSelectedPackages`). Auto-install installs them one
    /// at a time after the tiers.
    static let selectedPackagesKey = "DylixISHSelectedPackages"

    // MARK: - Archive install guest commands (TFAIISHRuntime, verbatim logic)

    /// Developer kit install. `archiveGuestPath` is the guest path the
    /// verified tar was imported to (`/workspace/imports/<uuid>-...`).
    /// apk verifies every official APK signature; `--no-network`
    /// forces offline install from the verified tar. Success is
    /// signalled by printing `DYLIX_DEVELOPER_TOOLS_INSTALLED`.
    static func developerInstallCommand(archiveGuestPath: String) -> String {
        let quoted = archiveGuestPath.replacingOccurrences(of: "'", with: "'\"'\"'")
        return "set -e; mkdir -p /opt/dylix-tools; tar -xf '\(quoted)' -C /opt/dylix-tools; " +
            "apk --no-progress add --no-network --virtual .dylix-developer-tools /opt/dylix-tools/packages/*.apk; " +
            "mkdir -p /usr/local/bin; cp /opt/dylix-tools/bin/ldid /usr/local/bin/ldid; chmod 755 /usr/local/bin/ldid; " +
            "ln -sf /usr/bin/llvm-lipo /usr/local/bin/lipo; ln -sf /usr/bin/llvm-otool /usr/local/bin/otool; " +
            "ln -sf /usr/bin/llvm-nm /usr/local/bin/nm; rm -f '\(quoted)'; " +
            "python3 --version; node --version; npm --version; git --version; " +
            "rm -rf /opt/dylix-tools/packages; printf '\\nDYLIX_DEVELOPER_TOOLS_INSTALLED\\n'"
    }

    /// Reverse kit install into the isolated `/opt/dylix-reverse`
    /// prefix (`--root`, `--initdb`, no scripts). Success is signalled
    /// by printing `DYLIX_REVERSE_TOOLS_INSTALLED`.
    static func reverseInstallCommand(archiveGuestPath: String) -> String {
        let quoted = archiveGuestPath.replacingOccurrences(of: "'", with: "'\"'\"'")
        return "set -e; mkdir -p /opt/dylix-reverse-packages /opt/dylix-reverse; " +
            "tar -xf '\(quoted)' -C /opt/dylix-reverse-packages; " +
            "apk --no-progress --root /opt/dylix-reverse --initdb --keys-dir /etc/apk/keys --no-scripts add --no-network /opt/dylix-reverse-packages/packages/*.apk; " +
            "rm -f '\(quoted)'; rm -rf /opt/dylix-reverse-packages; " +
            "R2_PREFIX=/opt/dylix-reverse/usr /opt/dylix-reverse/lib/ld-musl-aarch64.so.1 " +
            "--library-path /opt/dylix-reverse/lib:/opt/dylix-reverse/usr/lib /opt/dylix-reverse/usr/bin/radare2 -v; " +
            "printf '\\nDYLIX_REVERSE_TOOLS_INSTALLED\\n'"
    }
}

// MARK: - Pinned resource store (DXResourceStore port)

/// Downloads and verifies the pinned archives in
/// `DylixResources/DownloadResources.json` (developer-tools,
/// reverse-tools, sdk26). Port of Dylix
/// `App/AI/Resources/DXResourceStore.h/.m`.
///
/// - Catalog is read from the bundle `DownloadResources.json`.
/// - Cache dir is `ApplicationSupport/Dylix/DownloadedResources`
///   (0700, symlink-free; free-space check is 2× bytes + 32 MiB).
/// - An entry is valid only when file == lastPathComponent, sha256 is
///   64 hex chars, bytes > 0, the file is a regular non-symlink file
///   of exactly `bytes`, and its SHA-256 matches.
/// - Fetch requires https with no user/password, and refuses a
///   download whose size exceeds the pinned `bytes`.
final class DylixPinnedResourceStore {
    static let shared = DylixPinnedResourceStore()

    struct Entry: Equatable {
        let id: String
        let title: String
        let file: String
        let bytes: UInt64
        let sha256: String
        let url: String
    }

    enum StoreError: Error, LocalizedError {
        case invalidEntry
        case notDownloaded
        case hashMismatch
        case downloadDirectoryUnusable
        case insufficientSpace
        case downloadTooLarge
        case invalidURL

        var errorDescription: String? {
            switch self {
            case .invalidEntry: return "下载清单无效；没有发起请求。"
            case .notDownloaded: return "资源尚未下载或文件不完整，请在“安装工具”中下载后重试。"
            case .hashMismatch: return "资源 SHA-256 校验失败，请删除下载并重试。"
            case .downloadDirectoryUnusable: return "下载目录不允许符号链接。"
            case .insufficientSpace: return "可用空间不足，请先清理存储后重试。"
            case .downloadTooLarge: return "下载大小超过固定清单，已拒绝安装。"
            case .invalidURL: return "下载清单无效；没有发起请求。"
            }
        }
    }

    static func catalog() -> [Entry] {
        guard let url = Bundle.main.url(forResource: "DownloadResources", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return [] }
        return raw.compactMap { row in
            guard let id = row["id"] as? String,
                  let file = row["file"] as? String,
                  file == (file as NSString).lastPathComponent,
                  let sha256 = row["sha256"] as? String, sha256.count == 64,
                  let bytes = (row["bytes"] as? NSNumber)?.uint64Value, bytes > 0,
                  let urlString = row["url"] as? String
            else { return nil }
            return Entry(id: id, title: (row["title"] as? String) ?? id,
                         file: file, bytes: bytes, sha256: sha256, url: urlString)
        }
    }

    static func entry(for identifier: String) -> Entry? {
        catalog().first { $0.id == identifier }
    }

    static func directory() -> String? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base.appendingPathComponent("Dylix/DownloadedResources").path
    }

    /// Verified local path, or nil. Hash is re-checked whenever the
    /// inode/size/mtime stamp changed within this process.
    private var verifiedStamps: [String: [AnyHashable]] = [:]
    private let stampLock = NSLock()

    func verifiedPath(for identifier: String) -> String? {
        guard let entry = Self.entry(for: identifier),
              let dir = Self.directory()
        else { return nil }
        let path = (dir as NSString).appendingPathComponent(entry.file)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let type = attrs[.type] as? FileAttributeType, type == .typeRegular,
              let size = attrs[.size] as? NSNumber, size.uint64Value == entry.bytes,
              path == (path as NSString).resolvingSymlinksInPath
        else { return nil }
        let stamp: [AnyHashable] = [
            attrs[.systemFileNumber] as? NSNumber ?? 0,
            attrs[.size] as? NSNumber ?? 0,
            attrs[.modificationDate] as? Date ?? Date.distantPast,
            entry.sha256,
        ]
        stampLock.lock()
        let known = verifiedStamps[path] == stamp
        stampLock.unlock()
        if !known {
            guard DylixRootCatalog.sha256Hex(ofFileAtPath: path) == entry.sha256 else { return nil }
            stampLock.lock()
            verifiedStamps[path] = stamp
            stampLock.unlock()
        }
        return path
    }

    /// Fetch (download if absent) and return the verified path.
    /// Progress is 0...1. Throws on any validation failure.
    func fetch(_ identifier: String, progress: @escaping (Double) -> Void) async throws -> String {
        if let cached = verifiedPath(for: identifier) { return cached }
        guard let entry = Self.entry(for: identifier),
              let dir = Self.directory(),
              let url = URL(string: entry.url),
              url.scheme == "https", url.user == nil, url.password == nil
        else { throw StoreError.invalidEntry }
        try FileManager.default.createDirectory(
            atPath: dir, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        guard dir == (dir as NSString).resolvingSymlinksInPath else {
            throw StoreError.downloadDirectoryUnusable
        }
        if let space = try? FileManager.default.attributesOfFileSystem(forPath: dir),
           let free = space[.systemFreeSize] as? NSNumber,
           free.uint64Value < entry.bytes * 2 + 32 * 1024 * 1024 {
            throw StoreError.insufficientSpace
        }
        let target = (dir as NSString).appendingPathComponent(entry.file)
        let (tempURL, response) = try await URLSession.shared.download(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw StoreError.invalidEntry
        }
        let downloaded = try Data(contentsOf: tempURL)
        guard downloaded.count <= entry.bytes else { throw StoreError.downloadTooLarge }
        progress(1.0)
        let staging = target + ".partial-" + UUID().uuidString
        try downloaded.write(to: URL(fileURLWithPath: staging), options: .atomic)
        guard DylixRootCatalog.sha256Hex(ofFileAtPath: staging) == entry.sha256 else {
            try? FileManager.default.removeItem(atPath: staging)
            throw StoreError.hashMismatch
        }
        if FileManager.default.fileExists(atPath: target) {
            try FileManager.default.removeItem(atPath: target)
        }
        try FileManager.default.moveItem(atPath: staging, toPath: target)
        return target
    }

    /// Remove a cached download (keeps already-installed tools).
    func remove(_ identifier: String) throws {
        guard let entry = Self.entry(for: identifier),
              let dir = Self.directory()
        else { throw StoreError.invalidEntry }
        let path = (dir as NSString).appendingPathComponent(entry.file)
        if FileManager.default.fileExists(atPath: path) {
            try FileManager.default.removeItem(atPath: path)
        }
    }
}
