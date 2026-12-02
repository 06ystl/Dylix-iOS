//
//  DylixProjectImport.swift
//  DylixApp
//
//  Project snapshot import — Swift port of Dylix
//  `-[TFAIISHRuntime importProjectCopy:session:completion:]` and
//  `-[TFAIISHRuntime importFile:name:session:completion:]`
//  (`App/AI/Sandbox/TFAIISHRuntime.m`, Build255, a5564965).
//
//  Semantics preserved exactly:
//
//  - The project is a COPY, never a live mount. The guest directory
//    holds only explicitly imported files; the host original is never
//    modified (`originalModified == NO` in Dylix's result).
//  - Terminal / agent cwd for a bound project is
//    `/workspace/projects/<sha256-hex of the host project root>`
//    (Dylix `SessionKey(projectRoot)` = SHA-256 hex of the UTF-8 root
//    path); unbound it is `/workspace`.
//  - Enumeration limits: at most 1000 items, at most 24 levels deep.
//  - Only these extensions are copied:
//    m mm c cpp h hpp xm x xi xmi pch json plist md txt mk,
//    plus files literally named `Makefile` or `control`.
//  - Skipped (never copied, counted as skipped): dotfiles, anything
//    whose name starts with `build` (case-insensitive), `node_modules`,
//    `packages`, `vendor`, `deriveddata`, and symlinks.
//  - Copy limits: at most 24 files, at most 256 KiB per file, at most
//    1 MiB total. Exceeding any of them is an ERROR, never a silent
//    truncation.
//  - Only UTF-8 text without NUL bytes is copied; other files are
//    skipped. A suspected secret aborts the whole batch.
//  - Destination is `/workspace/projects/<hash>/source-<uuid>`; files
//    are 0600, directories 0700, created with O_EXCL semantics (no
//    overwriting); any error rolls back everything created.
//
//  Implementation note: Dylix writes into the guest through the iSH
//  kernel VFS (`generic_open`/`generic_mkdirat`). This port writes the
//  same bytes to the host-side fakefs tree
//  (`RootfsManager.dataPath` + guest path) and registers each entry in
//  `meta.db` with the same modes, which is what makes the files
//  visible to the guest. The visible guest state is identical.
//

import Foundation
import CryptoKit

enum DylixProjectImportError: Error, LocalizedError {
    case invalidProjectRoot
    case enumerationLimit
    case copyLimit
    case noEligibleFiles
    case suspectedSecret
    case readFailed(String)
    case createFailed(String)
    case writeFailed(String)
    case fileTooLarge

    var errorDescription: String? {
        switch self {
        case .invalidProjectRoot: return "项目目录无效或包含符号链接"
        case .enumerationLimit: return "项目副本枚举超过 1000 项或 24 层，请改用选定文件导入。"
        case .copyLimit: return "项目文本副本超过 24 文件、单文件 256 KiB 或总计 1 MiB，请改用选定文件导入。"
        case .noEligibleFiles: return "没有符合范围的 UTF-8 源码或配置文件。"
        case .suspectedSecret: return "项目文本含疑似密钥，已停止整批复制；请单独选择不含凭据的源码。"
        case .readFailed(let m): return m
        case .createFailed(let m): return m
        case .writeFailed(let m): return m
        case .fileTooLarge: return "只允许导入普通文件，单文件不超过 4 GiB"
        }
    }
}

struct DylixProjectCopyResult {
    /// Guest destination, e.g. /workspace/projects/<hash>/source-<uuid>
    let destination: String
    let files: Int
    let bytes: Int
    let skipped: Int
}

enum DylixProjectImport {
    static let maxEnumeratedItems = 1000
    static let maxDepth = 24
    static let maxFiles = 24
    static let maxFileBytes = 256 * 1024
    static let maxTotalBytes = 1024 * 1024

    static let allowedExtensions: Set<String> = [
        "m", "mm", "c", "cpp", "h", "hpp", "xm", "x", "xi", "xmi",
        "pch", "json", "plist", "md", "txt", "mk",
    ]
    static let allowedNames: Set<String> = ["Makefile", "control"]
    static let skippedDirectoryNames: Set<String> = [
        "node_modules", "packages", "vendor", "deriveddata",
    ]

    /// Dylix `SessionKey(projectRoot)`: SHA-256 hex of the UTF-8 root.
    static func sessionKey(forRoot root: String) -> String {
        SHA256.hash(data: Data(root.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Guest project directory for a bound project.
    static func guestProjectDir(forRoot root: String) -> String {
        "/workspace/projects/" + sessionKey(forRoot: root)
    }

    // MARK: - Secret scan

    /// Interim approximation of Dylix `TFAIContainsSecret(text)`
    /// (`App/AI/Permissions/`, not yet ported to this tree — see the
    /// lane-5 report §"unfinished"). High-precision patterns only
    /// (provider key prefixes, PEM headers, common token shapes);
    /// a match aborts the whole batch exactly like the original.
    /// Replace with the ported `TFAIContainsSecret` when the
    /// permissions lane lands it; do not silently drop this check.
    static func containsSuspectedSecret(_ text: String) -> Bool {
        let patterns = [
            "AKIA[0-9A-Z]{16}",
            "ghp_[A-Za-z0-9]{36}",
            "gho_[A-Za-z0-9]{36}",
            "github_pat_[A-Za-z0-9_]{22,}",
            "sk-[A-Za-z0-9]{20,}",
            "xox[baprs]-[A-Za-z0-9-]{10,}",
            "-----BEGIN (RSA |EC |OPENSSH |PGP )?PRIVATE KEY-----",
            "AIza[0-9A-Za-z_-]{35}",
            "-----BEGIN CERTIFICATE-----",
        ]
        for pattern in patterns {
            if text.range(of: pattern, options: .regularExpression) != nil {
                return true
            }
        }
        return false
    }

    // MARK: - Project copy

    /// Copy an eligible slice of a host project into the guest.
    /// Binds the session to the project root on success (see
    /// `DylixFsRouter.bindProject`), so the terminal and the agent
    /// coordinator resolve the project cwd from it.
    static func importProjectCopy(root: String, sessionId: String, sessionReference: Bool = false,
                                  terminalSnapshot: Bool = false) throws -> DylixProjectCopyResult {
        let fm = FileManager.default
        let standardized = (root as NSString).standardizingPath
        let resolved = (root as NSString).resolvingSymlinksInPath
        var isDir: ObjCBool = false
        guard !root.isEmpty, root == standardized, root == resolved,
              fm.fileExists(atPath: root, isDirectory: &isDir), isDir.boolValue
        else { throw DylixProjectImportError.invalidProjectRoot }

        struct PendingFile { let relative: String; let data: Data }
        var files: [PendingFile] = []
        var bytes = 0
        var scanned = 0
        var skipped = 0

        guard let walk = fm.enumerator(atPath: root) else {
            throw DylixProjectImportError.readFailed("读取项目副本清单失败")
        }
        for case let relative as String in walk {
            scanned += 1
            if scanned > maxEnumeratedItems || relative.split(separator: "/").count > maxDepth {
                throw DylixProjectImportError.enumerationLimit
            }
            let name = (relative as NSString).lastPathComponent
            let lower = name.lowercased()
            if name.hasPrefix(".") || lower.hasPrefix("build")
                || skippedDirectoryNames.contains(lower) {
                walk.skipDescendants()
                skipped += 1
                continue
            }
            let path = (root as NSString).appendingPathComponent(relative)
            let values = try? URL(fileURLWithPath: path).resourceValues(
                forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey, .fileSizeKey])
            if values?.isSymbolicLink == true {
                walk.skipDescendants()
                skipped += 1
                continue
            }
            if values?.isDirectory == true { continue }
            guard values?.isRegularFile == true else { skipped += 1; continue }
            let ext = (name as NSString).pathExtension.lowercased()
            guard allowedExtensions.contains(ext) || allowedNames.contains(name) else {
                skipped += 1
                continue
            }
            let size = values?.fileSize ?? 0
            if size > maxFileBytes || files.count >= maxFiles
                || bytes + size > maxTotalBytes {
                throw DylixProjectImportError.copyLimit
            }
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
                throw DylixProjectImportError.readFailed("读取项目副本清单失败")
            }
            guard let text = String(data: data, encoding: .utf8),
                  !text.contains("\0")
            else { skipped += 1; continue }
            if data.count > maxFileBytes || bytes + data.count > maxTotalBytes {
                throw DylixProjectImportError.copyLimit
            }
            if containsSuspectedSecret(text) {
                throw DylixProjectImportError.suspectedSecret
            }
            bytes += data.count
            files.append(PendingFile(relative: relative, data: data))
        }
        guard !files.isEmpty else { throw DylixProjectImportError.noEligibleFiles }

        // Write into the guest fakefs tree (host side) + meta.db.
        let hash = sessionKey(forRoot: root)
        let sourceName = "source-" + UUID().uuidString
        let terminalSnapshots = "\(AIChatViewModel.minisWorkspaceLinuxDir)/project-terminal"
        let destination: String
        if terminalSnapshot {
            destination = terminalSnapshots + "/" + sourceName
        } else if sessionReference {
            destination = "\(AIChatViewModel.minisWorkspaceLinuxDir)/project-references/\(hash)/\(sourceName)"
        } else {
            destination = "/workspace/projects/\(hash)/\(sourceName)"
        }
        let routed = sessionReference || terminalSnapshot
        let rootfs = RootfsManager.shared
        func hostURL(_ guest: String) -> URL {
            if routed, let routed = DylixFsRouter.shared.hostURL(forGuest: guest, sid: sessionId) { return routed }
            return rootfs.dataPath.appendingPathComponent(String(guest.dropFirst()))
        }
        let destHost = hostURL(destination)
        var created: [(host: URL, guest: String, isDir: Bool)] = []
        do {
            try fm.createDirectory(at: destHost, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            created.append((destHost, destination, true))
            if !routed {
                rootfs.ensureParentDirsInMetaDB(for: destination)
                rootfs.ensureFakefsMetadata(for: destination, isDirectory: true, mode: 0o040700)
            }
            var madeDirs: Set<String> = [destination]
            for file in files {
                let guestPath = destination + "/" + file.relative
                let hostPath = hostURL(guestPath)
                var parent = (guestPath as NSString).deletingLastPathComponent
                var missing: [String] = []
                while !madeDirs.contains(parent) {
                    missing.insert(parent, at: 0)
                    parent = (parent as NSString).deletingLastPathComponent
                }
                for dir in missing {
                    let hostDir = hostURL(dir)
                    try fm.createDirectory(at: hostDir, withIntermediateDirectories: false,
                                          attributes: [.posixPermissions: 0o700])
                    created.append((hostDir, dir, true))
                    if !routed { rootfs.ensureFakefsMetadata(for: dir, isDirectory: true, mode: 0o040700) }
                    madeDirs.insert(dir)
                }
                guard !fm.fileExists(atPath: hostPath.path) else {
                    throw DylixProjectImportError.createFailed("创建源码副本失败")
                }
                do {
                    try file.data.write(to: hostPath, options: [])
                } catch {
                    throw DylixProjectImportError.writeFailed("写入源码副本失败")
                }
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: hostPath.path)
                created.append((hostPath, guestPath, false))
                if !routed { rootfs.ensureFakefsMetadata(for: guestPath, isDirectory: false, mode: 0o100600) }
            }
        } catch {
            for row in created.reversed() {
                try? fm.removeItem(at: row.host)
                if !routed { rootfs.removeFakefsPath(row.guest) }
            }
            throw error
        }

        if !routed { DylixFsRouter.shared.bindProject(sessionId: sessionId, projectRoot: root) }
        return DylixProjectCopyResult(destination: destination, files: files.count,
                                      bytes: bytes, skipped: skipped)
    }

    // MARK: - Single-file import (Dylix `importFile`)

    /// Copy one explicitly selected host file into the guest at
    /// `/workspace/imports/<uuid>-<name>`. Regular file only, no
    /// symlinks, at most 4 GiB, 0600, never overwrites. Returns the
    /// guest path. Does not execute the file or change the original.
    static func importFileIntoGuest(hostURL: URL, name: String, sessionId: String) throws -> String {
        let safe = (name as NSString).lastPathComponent
        guard !safe.isEmpty, safe != ".", safe != "..",
              !safe.contains("/"), !safe.contains("\\")
        else { throw DylixProjectImportError.readFailed("文件名无效") }
        guard hostURL.isFileURL else {
            throw DylixProjectImportError.readFailed("只能导入本机文件副本")
        }
        let values = try? hostURL.resourceValues(
            forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
        guard values?.isSymbolicLink != true,
              values?.isRegularFile == true,
              let size = values?.fileSize, size <= 4 * 1024 * 1024 * 1024
        else { throw DylixProjectImportError.fileTooLarge }

        let rootfs = RootfsManager.shared
        let guestPath = "/workspace/imports/" + UUID().uuidString + "-" + safe
        let hostPath = rootfs.dataPath.appendingPathComponent(String(guestPath.dropFirst()))
        try FileManager.default.createDirectory(
            at: hostPath.deletingLastPathComponent(), withIntermediateDirectories: true)
        rootfs.ensureParentDirsInMetaDB(for: guestPath)
        guard !FileManager.default.fileExists(atPath: hostPath.path) else {
            throw DylixProjectImportError.createFailed("无法创建沙盒文件")
        }
        do {
            try FileManager.default.copyItem(at: hostURL, to: hostPath)
        } catch {
            throw DylixProjectImportError.writeFailed("无法创建沙盒文件")
        }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: hostPath.path)
        rootfs.ensureFakefsMetadata(for: guestPath, isDirectory: false, mode: 0o100600)
        return guestPath
    }
}
