//
//  DylixSkillView.swift
//  DylixApp
//
//  Skills read-only view — Swift port of the host side of Dylix
//  `App/AI/Sandbox/TFAIISHSkillView.h/.m` (Build255, a5564965).
//
//  Host side (this file): refresh the per-session skill snapshot at
//  `ApplicationSupport/Dylix/SkillViews/<session key>/<skill id>/SKILL.md`
//  from `SkillStore` — one directory per skill, file mode 0444,
//  stale skill directories pruned. Content is
//  `# <name>\n\n<description>\n\n<body>` (Dylix's exact format).
//
//  Guest side (NOT this file): the snapshot is exposed to the guest as
//  the read-only `/skills` mount. That needs the kernel-level
//  read-only filesystem (`DylixSkillFS` in Dylix's `TFAIISHRuntime`)
//  plus the `mount_find` longest-match fix in `Vendor/iSH/fs/mount.c`
//  (already copied — see `Vendor/iSH/DYLIX-PATCHES.md` §4.1). Until
//  the runtime lane registers that mount, `/skills` in the guest is
//  the writable bind mount at `/var/minis/skills` and this snapshot
//  is host-side only. Do not present the snapshot as read-only to the
//  guest until the mount lands.
//

import Foundation

enum DylixSkillViewError: Error, LocalizedError {
    case invalidSessionKey
    case invalidSkillId
    case typeMismatch(String)
    case ioFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidSessionKey: return "会话标识无效"
        case .invalidSkillId: return "技能标识无效"
        case .typeMismatch(let p): return "技能视图类型异常：\(p)"
        case .ioFailed(let m): return m
        }
    }
}

enum DylixSkillView {
    /// Guest mount point the runtime lane must expose read-only.
    static let guestMountPoint = "/skills"

    /// Host snapshot base: `ApplicationSupport/Dylix/SkillViews`.
    static func baseDirectory() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Dylix/SkillViews")
    }

    /// Refresh the snapshot for a session. `skills` is the caller's
    /// `SkillStore.shared.skills` (MainActor). Returns the host path
    /// of the snapshot directory. Throws on any validation or I/O
    /// failure; a failure leaves the previous snapshot untouched
    /// except for files already rewritten in this pass (same
    /// fail-fast behaviour as the ObjC original).
    static func refresh(sessionKey key: String, skills: [Skill]) throws -> String {
        guard DylixRootCatalog.isValidSessionKey(key) else {
            throw DylixSkillViewError.invalidSessionKey
        }
        guard let base = baseDirectory() else {
            throw DylixSkillViewError.ioFailed("技能视图目录不可用")
        }
        let fm = FileManager.default
        let path = base.appendingPathComponent(key)
        do {
            try fm.createDirectory(at: path, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        } catch {
            throw DylixSkillViewError.ioFailed(error.localizedDescription)
        }
        guard path.path == path.resolvingSymlinksInPath().path else {
            throw DylixSkillViewError.ioFailed("技能视图目录不允许符号链接。")
        }

        var keep: Set<String> = []
        for skill in skills {
            let name = skill.id
            guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else {
                throw DylixSkillViewError.invalidSkillId
            }
            let directory = path.appendingPathComponent(name)
            let file = directory.appendingPathComponent("SKILL.md")
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: directory.path, isDirectory: &isDir), !isDir.boolValue {
                throw DylixSkillViewError.typeMismatch(directory.path)
            }
            if fm.fileExists(atPath: file.path, isDirectory: &isDir), isDir.boolValue {
                throw DylixSkillViewError.typeMismatch(file.path)
            }
            if !fm.fileExists(atPath: directory.path) {
                do {
                    try fm.createDirectory(at: directory, withIntermediateDirectories: false,
                                           attributes: [.posixPermissions: 0o755])
                } catch {
                    throw DylixSkillViewError.ioFailed(error.localizedDescription)
                }
            }
            let body = "# \(skill.name)\n\n\(skill.description)\n\n\(skill.body)"
            let old = try? String(contentsOf: file, encoding: .utf8)
            if old != body {
                do {
                    try body.write(to: file, atomically: true, encoding: .utf8)
                } catch {
                    throw DylixSkillViewError.ioFailed(error.localizedDescription)
                }
            }
            try? fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
            keep.insert(name)
        }
        if let names = try? fm.contentsOfDirectory(atPath: path.path) {
            for name in names where !keep.contains(name) {
                do {
                    try fm.removeItem(at: path.appendingPathComponent(name))
                } catch {
                    throw DylixSkillViewError.ioFailed(error.localizedDescription)
                }
            }
        }
        return path.path
    }
}
