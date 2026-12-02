//  DylixProjectStore.swift
//  Dylix — project discovery, naming, trash and creation.
//
//  Behaviour ported from Studio.m (Dylix v1.1.1 Build255, a5564965):
//  - StudioHome.reloadProjects: StudioRecent (UserDefaults "StudioRecent", max 20)
//    first, then a scan of Documents/Projects and Documents/Imported-*; sorted by
//    last-saved date (".studio-state.json" lastSaved, else newest mtime), name
//    tiebreak. Trash: Documents/.StudioTrash, pruned after 7 days
//    (TMCPruneProjectTrash), restore returns the folder to its recorded parent.
//  - ProjectName(): control file "Name:" wins, else MobileCompiler.json "name",
//    else folder name ("导入工程" for Imported-* folders).
//  - NameOK(): 1–99 chars, no / or \, not "." / "..", no control characters.
//  - StudioCreate.createProject: temp ".creating-<UUID>" dir, Tweak.xm (Logos)
//    or Tweak.m (ObjC), MobileCompiler.json, "<name>.plist" Filter, "control"
//    file; moved into place atomically. Package id must match
//    ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ; version/author non-empty, no whitespace.
//  - MarkSaved(): writes .studio-state.json {"lastSaved": <epoch>} on save/rename.
//  - LastSaved(): counts files (skips dot-files and symlinks) and newest mtime.
//
//  "打开项目" in the original offers three entries (StudioHome.openProject):
//  接收的文件 (TFIncomingHistory), 从文件或压缩包导入 (CompilerController
//  importArchiveURL — ArchiveImport), 从 Git 仓库克隆 (TMCGitCloneController).
//  Those three importers live in other lanes; this store exposes the project
//  list and creation, and the list view routes the three import entries to
//  DylixBridgePendingView with the exact ObjC entry points named.

import Foundation

// MARK: - Model

/// One Dylix project directory (Documents/Projects/<name> or Documents/Imported-*).
public struct DylixProject: Identifiable, Hashable {
    public let root: URL
    public var id: String { root.path }
    /// Display name: control "Name:" > MobileCompiler.json "name" > folder name.
    public let name: String
    /// True for Documents/Imported-* folders.
    public let isImported: Bool
    /// Newest modification date in the tree (or .studio-state.json lastSaved).
    public let lastSaved: Date?
    /// File count (dot-files and symlinks excluded), as StudioHome shows it.
    public let fileCount: Int

    public var folderName: String { root.lastPathComponent }
    var projectID: String { TFAIProjectID(root.path) ?? root.path }
    var container: URL? { DylixProjectStore.container(for: root) }
}

// MARK: - Store

/// Reads the on-disk project set. No caching: the list view reloads on appear
/// and on foreground, exactly like StudioHome (reloadProjects + willEnterForeground).
public enum DylixProjectStore {

    public static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }
    public static var projectsURL: URL {
        let url = documentsURL.appendingPathComponent("Projects", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    public static var trashURL: URL { documentsURL.appendingPathComponent(".StudioTrash", isDirectory: true) }

    /// UserDefaults key holding the recent-project folder names (max 20).
    public static let recentKey = "StudioRecent"

    public static func isValidName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count < 100,
              !name.contains("/"), !name.contains("\\"),
              name != ".", name != ".." else { return false }
        return !name.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    /// control "Name:" line, if present.
    public static func controlName(at root: URL) -> String? {
        guard let text = try? String(contentsOf: root.appendingPathComponent("control"), encoding: .utf8) else { return nil }
        for line in text.components(separatedBy: "\n") where line.hasPrefix("Name:") {
            let name = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { return name }
        }
        return nil
    }

    /// Parsed MobileCompiler.json, or [:] when missing/invalid.
    public static func manifest(at root: URL) -> [String: Any] {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("MobileCompiler.json")),
              let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return value
    }

    public static func displayName(at root: URL) -> String {
        if let control = controlName(at: root) { return control }
        if let name = manifest(at: root)["name"] as? String, !name.isEmpty { return name }
        if root.lastPathComponent.hasPrefix("Imported-") { return "导入工程" }
        return root.lastPathComponent
    }

    /// Last-saved date + file count, mirroring Studio.m `LastSaved()`.
    public static func lastSavedAndCount(at root: URL) -> (Date?, Int) {
        var latest: Date?
        if let data = try? Data(contentsOf: root.appendingPathComponent(".studio-state.json")),
           let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let stamp = state["lastSaved"] as? Double {
            latest = Date(timeIntervalSince1970: stamp)
        }
        var count = 0
        let fm = FileManager.default
        if let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey, .isSymbolicLinkKey]) {
            for case let url as URL in enumerator {
                let name = url.lastPathComponent
                if name.hasPrefix(".") { enumerator.skipDescendants(); continue }
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey, .isSymbolicLinkKey])
                if values?.isSymbolicLink == true { enumerator.skipDescendants(); continue }
                if values?.isDirectory == true { continue }
                count += 1
                if let date = values?.contentModificationDate, latest == nil || date > latest! { latest = date }
            }
        }
        return (latest, count)
    }

    static let buildsDirectory = "Builds"
    static let attachmentsDirectory = "Attachments"
    private static let layoutMarker = ".dylix-project-layout"
    private static let migrationPrefix = ".dylix-project-migrate-"
    private static let layoutLock = NSRecursiveLock()

    private static func realDirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
        return values.isDirectory == true && values.isSymbolicLink != true
    }

    static func container(for root: URL) -> URL? {
        let parent = root.deletingLastPathComponent()
        guard DylixProjectSourceRoot(parent.path) == root.path else { return nil }
        return parent
    }

    private static func folderStem(_ name: String, fallback: String) -> String {
        let reserved = [buildsDirectory.lowercased(), attachmentsDirectory.lowercased()]
        guard isValidName(name), !name.hasPrefix("."), !reserved.contains(name.lowercased()) else {
            return isValidName(fallback) && !fallback.hasPrefix(".") && !reserved.contains(fallback.lowercased())
                ? fallback : "项目"
        }
        return name
    }

    static func validLayoutName(_ name: String) -> Bool {
        folderStem(name, fallback: "") == name
    }

    private static let attachmentOnlyMarker = ".dylix-project-attachment-owner"
    private static let identityFile = ".studio-ai-identity.json"

    struct BackupInstallReport {
        var files = 0
        var bytes: Int64 = 0
        var failures = 0

        mutating func addFile(bytes: Int) {
            files += 1
            self.bytes += Int64(bytes)
        }
    }

    /// Install staged files without replacing any existing local project data.
    static func installBackupTree(_ staged: URL, name: String, id: String, attachments: Bool) throws -> BackupInstallReport? {
        layoutLock.lock(); defer { layoutLock.unlock() }
        guard validLayoutName(name), UUID(uuidString: id) != nil, realDirectory(staged) else {
            throw layoutError("项目备份目录无效")
        }
        let fm = FileManager.default
        _ = projectRoots() // Normalize legacy projects before UUID collision checks.
        let candidates = try fm.contentsOfDirectory(at: projectsURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        let existing = candidates.first { candidate in
            guard realDirectory(candidate), let source = DylixProjectSourceRoot(candidate.path) else { return false }
            let placeholder = try? String(contentsOf: candidate.appendingPathComponent(attachmentOnlyMarker), encoding: .utf8)
            return placeholder == id || readProjectID(URL(fileURLWithPath: source)) == id
        }
        if let existing {
            let placeholder = existing.appendingPathComponent(attachmentOnlyMarker)
            if attachments {
                let target = existing.appendingPathComponent(attachmentsDirectory)
                try ensureLayoutDirectory(target)
                var result = BackupInstallReport()
                try mergeBackupAttachments(from: staged, into: target, report: &result)
                return result
            }
            guard fm.fileExists(atPath: placeholder.path), let relativeSource = DylixProjectSourceRoot(existing.path) else { return nil }
            let source = URL(fileURLWithPath: relativeSource)
            guard try fm.contentsOfDirectory(atPath: source.path).isEmpty else { return nil }
            let report = backupFiles(at: staged)
            try saveBackupProjectID(id, to: staged)
            try fm.removeItem(at: source)
            do {
                try fm.moveItem(at: staged, to: source)
            } catch {
                try? fm.createDirectory(at: source, withIntermediateDirectories: false)
                throw error
            }
            try fm.removeItem(at: placeholder)
            return report
        }
        var finalName = name
        var suffix = 2
        while fm.fileExists(atPath: projectsURL.appendingPathComponent(finalName).path) {
            finalName = "\(name.prefix(80)) (\(suffix))"
            suffix += 1
        }
        let report = backupFiles(at: staged)
        let stage = projectsURL.appendingPathComponent(".restore-layout-" + UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: stage) }
        try finalName.write(to: stage.appendingPathComponent(layoutMarker), atomically: true, encoding: .utf8)
        try ensureLayoutDirectory(stage.appendingPathComponent(buildsDirectory))
        let source = stage.appendingPathComponent(finalName)
        let attachmentFolder = stage.appendingPathComponent(attachmentsDirectory)
        if attachments {
            try ensureLayoutDirectory(source)
            try fm.moveItem(at: staged, to: attachmentFolder)
            try id.write(to: stage.appendingPathComponent(attachmentOnlyMarker), atomically: true, encoding: .utf8)
        } else {
            try ensureLayoutDirectory(attachmentFolder)
            try saveBackupProjectID(id, to: staged)
            try fm.moveItem(at: staged, to: source)
        }
        try fm.moveItem(at: stage, to: projectsURL.appendingPathComponent(finalName))
        return report
    }

    private static func backupFiles(at root: URL) -> BackupInstallReport {
        var report = BackupInstallReport()
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        if let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys)) {
            for case let file as URL in walker {
                guard let values = try? file.resourceValues(forKeys: keys) else { continue }
                if values.isSymbolicLink == true { walker.skipDescendants(); continue }
                if values.isRegularFile == true { report.addFile(bytes: values.fileSize ?? 0) }
            }
        }
        return report
    }

    private static func mergeBackupAttachments(from source: URL, into target: URL,
                                               report: inout BackupInstallReport) throws {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        for file in try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: Array(keys)) {
            let dest = target.appendingPathComponent(file.lastPathComponent)
            do {
                let values = try file.resourceValues(forKeys: keys)
                guard values.isSymbolicLink != true else { continue }
                if values.isDirectory == true {
                    if !fm.fileExists(atPath: dest.path) { try fm.createDirectory(at: dest, withIntermediateDirectories: false) }
                    if realDirectory(dest) { try mergeBackupAttachments(from: file, into: dest, report: &report) }
                } else if values.isRegularFile == true, !fm.fileExists(atPath: dest.path) {
                    try fm.moveItem(at: file, to: dest)
                    report.addFile(bytes: values.fileSize ?? 0)
                }
            } catch {
                report.failures += 1
                NSLog("Dylix project attachment restore %@: %@", file.lastPathComponent, error.localizedDescription)
            }
        }
    }

    static func attachmentOnlyBackupFolders() -> [(folder: URL, name: String, id: String)] {
        layoutLock.lock(); defer { layoutLock.unlock() }
        let candidates = (try? FileManager.default.contentsOfDirectory(at: projectsURL,
            includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return candidates.compactMap { container in
            guard realDirectory(container), DylixProjectSourceRoot(container.path) != nil,
                  let id = try? String(contentsOf: container.appendingPathComponent(attachmentOnlyMarker), encoding: .utf8),
                  UUID(uuidString: id) != nil else { return nil }
            let attachments = container.appendingPathComponent(attachmentsDirectory)
            guard realDirectory(attachments) else { return nil }
            return (attachments, container.lastPathComponent, id)
        }
    }

    static func ensureLayoutDirectory(_ url: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) { try fm.createDirectory(at: url, withIntermediateDirectories: false) }
        guard realDirectory(url) else { throw layoutError("项目目录无效：\(url.lastPathComponent)") }
    }

    private static func readProjectID(_ source: URL) -> String? {
        guard let data = try? Data(contentsOf: source.appendingPathComponent(identityFile)),
              let record = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return record["id"] as? String
    }

    private static func saveBackupProjectID(_ id: String, to source: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: ["schema": 1, "id": id])
        try data.write(to: source.appendingPathComponent(identityFile), options: .atomic)
    }

    /// Resume a transaction only when its source was moved into staging. A
    /// staging directory without a source never owns any project data.
    private static func finishMigration(_ stage: URL) throws -> URL? {
        let fm = FileManager.default
        let marker = stage.appendingPathComponent(layoutMarker)
        guard let name = try? String(contentsOf: marker, encoding: .utf8),
              folderStem(name, fallback: "") == name else { return nil }
        let stagedSource = stage.appendingPathComponent(name, isDirectory: true)
        guard realDirectory(stagedSource) else { return nil }
        let destination = projectsURL.appendingPathComponent(name, isDirectory: true)
        try fm.moveItem(at: stage, to: destination)
        return destination.appendingPathComponent(name, isDirectory: true)
    }

    /// Upgrade flat projects with directory renames on the same volume. The
    /// marker records the destination before the source is moved, including
    /// its hidden files and Git metadata. A subsequent scan can resume a move.
    @discardableResult
    static func prepareProjectRoot(_ input: URL) -> URL {
        layoutLock.lock(); defer { layoutLock.unlock() }
        let fm = FileManager.default
        let input = input.standardizedFileURL
        if let source = DylixProjectSourceRoot(input.path) {
            return URL(fileURLWithPath: source, isDirectory: true)
        }
        if container(for: input) != nil { return input }
        let parent = input.deletingLastPathComponent().path
        let managed = parent == projectsURL.path
            || (parent == documentsURL.path && input.lastPathComponent.hasPrefix("Imported-"))
        guard managed, realDirectory(input), !input.lastPathComponent.hasPrefix(".") else { return input }
        // A damaged or partially restored layout is never wrapped as source.
        if fm.fileExists(atPath: input.appendingPathComponent(layoutMarker).path) { return input }
        let stem = folderStem(displayName(at: input), fallback: input.lastPathComponent)
        var name = stem
        var suffix = 2
        while true {
            let destination = projectsURL.appendingPathComponent(name, isDirectory: true)
            let sameItem = parent == projectsURL.path && (try? fm.attributesOfItem(atPath: input.path)[.systemFileNumber] as? NSNumber).flatMap { inode in
                (try? fm.attributesOfItem(atPath: destination.path)[.systemFileNumber] as? NSNumber) == inode
            } == true
            if sameItem || !fm.fileExists(atPath: destination.path) { break }
            name = "\(String(stem.prefix(80))) (\(suffix))"
            suffix += 1
        }
        // Prepare the UUID while the legacy location still exists.
        _ = TFAIProjectID(input.path)
        let stage = projectsURL.appendingPathComponent(migrationPrefix + UUID().uuidString, isDirectory: true)
        var moved = false
        do {
            try fm.createDirectory(at: stage.appendingPathComponent(buildsDirectory), withIntermediateDirectories: true)
            try fm.createDirectory(at: stage.appendingPathComponent(attachmentsDirectory), withIntermediateDirectories: false)
            try name.write(to: stage.appendingPathComponent(layoutMarker), atomically: true, encoding: .utf8)
            try fm.moveItem(at: input, to: stage.appendingPathComponent(name, isDirectory: true))
            moved = true
            if let root = try finishMigration(stage) { return root }
        } catch {
            NSLog("Dylix project layout migration %@: %@", input.lastPathComponent, error.localizedDescription)
        }
        if moved {
            let stagedSource = stage.appendingPathComponent(name, isDirectory: true)
            if (try? fm.moveItem(at: stagedSource, to: input)) == nil { return stagedSource }
        }
        try? fm.removeItem(at: stage)
        return input
    }

    static func projectRoots() -> [URL] {
        layoutLock.lock(); defer { layoutLock.unlock() }
        let fm = FileManager.default
        let stages = (try? fm.contentsOfDirectory(at: projectsURL, includingPropertiesForKeys: nil)) ?? []
        var roots: [URL] = []
        for stage in stages where stage.lastPathComponent.hasPrefix(migrationPrefix) && realDirectory(stage) {
            do { _ = try finishMigration(stage) }
            catch {
                if let name = try? String(contentsOf: stage.appendingPathComponent(layoutMarker), encoding: .utf8),
                   folderStem(name, fallback: "") == name {
                    let source = stage.appendingPathComponent(name, isDirectory: true)
                    if realDirectory(source) { roots.append(source) }
                }
                NSLog("Dylix could not resume project migration: %@", error.localizedDescription)
            }
        }
        for parent in [projectsURL, documentsURL] {
            let candidates = (try? fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])) ?? []
            for candidate in candidates.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where realDirectory(candidate) {
                if parent.path == documentsURL.path && !candidate.lastPathComponent.hasPrefix("Imported-") { continue }
                if fm.fileExists(atPath: candidate.appendingPathComponent(attachmentOnlyMarker).path) { continue }
                let root = prepareProjectRoot(candidate)
                if root != candidate || !fm.fileExists(atPath: candidate.appendingPathComponent(layoutMarker).path) {
                    roots.append(root)
                }
            }
        }
        var seen: Set<String> = []
        return roots.filter { seen.insert($0.path).inserted }
    }

    static func resolveProjectRoot(id: String, preferredPath: String) -> URL? {
        let preferred = URL(fileURLWithPath: preferredPath, isDirectory: true)
        func matches(_ url: URL) -> Bool {
            guard realDirectory(url),
                  let data = try? Data(contentsOf: url.appendingPathComponent(".studio-ai-identity.json")),
                  let record = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
            return (record["id"] as? String) == id
        }
        if matches(preferred) { return preferred }
        return projectRoots().first(where: matches)
    }

    /// All projects sorted by last-saved date, including legacy imports.
    public static func loadProjects() -> [DylixProject] {
        let roots = projectRoots()
        var projects = roots.map { root -> DylixProject in
            let (date, count) = lastSavedAndCount(at: root)
            return DylixProject(root: root, name: displayName(at: root),
                                isImported: root.lastPathComponent.hasPrefix("Imported-"),
                                lastSaved: date, fileCount: count)
        }
        projects.sort {
            switch ($0.lastSaved, $1.lastSaved) {
            case let (a?, b?): return a != b ? a > b : $0.name.localizedStandardCompare($1.name) == .orderedAscending
            case (_?, nil): return true
            case (nil, _?): return false
            default: return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        }
        return projects
    }

    /// Trashed projects (Documents/.StudioTrash), with the recorded original
    /// name / parent / deletion date from .studio-trash.json.
    public static func loadTrash() -> [(project: DylixProject, deletedAt: Date?, originalName: String, parent: String)] {
        let fm = FileManager.default
        pruneTrash()
        guard let names = try? fm.contentsOfDirectory(atPath: trashURL.path) else { return [] }
        var out: [(DylixProject, Date?, String, String)] = []
        for name in names {
            let root = trashURL.appendingPathComponent(name)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else { continue }
            var deletedAt: Date?; var originalName = name; var parent = "Projects"
            if let data = try? Data(contentsOf: root.appendingPathComponent(".studio-trash.json")),
               let entry = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let stamp = entry["deletedAt"] as? Double { deletedAt = Date(timeIntervalSince1970: stamp) }
                if let n = entry["originalName"] as? String { originalName = n }
                if let p = entry["parent"] as? String { parent = p }
            }
            let (date, count) = lastSavedAndCount(at: root)
            out.append((DylixProject(root: root, name: originalName, isImported: false,
                                     lastSaved: date, fileCount: count), deletedAt, originalName, parent))
        }
        return out.sorted { ($0.1 ?? .distantPast) > ($1.1 ?? .distantPast) }
    }

    /// Deletes trash entries older than 7 days (TMCPruneProjectTrash).
    public static func pruneTrash() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: trashURL.path) else { return }
        let cutoff = Date().addingTimeInterval(-7 * 24 * 3600)
        for name in names {
            let root = trashURL.appendingPathComponent(name)
            if let data = try? Data(contentsOf: root.appendingPathComponent(".studio-trash.json")),
               let entry = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let stamp = entry["deletedAt"] as? Double,
               Date(timeIntervalSince1970: stamp) < cutoff {
                try? fm.removeItem(at: root)
            }
        }
    }

    // MARK: - Recent

    public static func recordRecent(_ root: URL) {
        var recent = UserDefaults.standard.stringArray(forKey: recentKey) ?? []
        recent.removeAll { $0 == root.lastPathComponent }
        recent.insert(root.lastPathComponent, at: 0)
        if recent.count > 20 { recent.removeLast(recent.count - 20) }
        UserDefaults.standard.set(recent, forKey: recentKey)
    }

    // MARK: - Delete / restore

    /// Moves a project to .StudioTrash (7-day retention), mirroring
    /// StudioHome.deleteProjectConfirmed.
    @discardableResult
    public static func moveToTrash(_ project: DylixProject) -> Error? {
        layoutLock.lock(); defer { layoutLock.unlock() }
        let fm = FileManager.default
        let root = project.container ?? project.root
        do {
            try fm.createDirectory(at: trashURL, withIntermediateDirectories: true)
            let parent = root.deletingLastPathComponent()
            let parentName = parent == projectsURL ? "Projects" : "Documents"
            let entry: [String: Any] = ["originalName": root.lastPathComponent, "parent": parentName,
                                        "deletedAt": Date().timeIntervalSince1970]
            let data = try JSONSerialization.data(withJSONObject: entry)
            try data.write(to: root.appendingPathComponent(".studio-trash.json"), options: .atomic)
            let dest = trashURL.appendingPathComponent(UUID().uuidString)
            try fm.moveItem(at: root, to: dest)
            var recent = UserDefaults.standard.stringArray(forKey: recentKey) ?? []
            recent.removeAll { $0 == project.folderName }
            UserDefaults.standard.set(recent, forKey: recentKey)
            return nil
        } catch { return error }
    }

    /// Restores a trashed project to its recorded parent folder.
    @discardableResult
    public static func restoreFromTrash(root: URL, originalName: String, parent: String) -> Error? {
        layoutLock.lock(); defer { layoutLock.unlock() }
        let fm = FileManager.default
        guard root.deletingLastPathComponent().path == trashURL.path, realDirectory(root),
              isValidName(originalName), !originalName.hasPrefix(".") else { return layoutError("无法恢复此项目") }
        let source = trashSource(in: root)
        let parentURL = source != nil || parent == "Projects" ? projectsURL : documentsURL
        var dest = parentURL.appendingPathComponent(originalName)
        var suffix = 2
        while fm.fileExists(atPath: dest.path) {
            dest = parentURL.appendingPathComponent("\(originalName.prefix(80)) (\(suffix))")
            suffix += 1
        }
        do {
            if let source {
                try relocateContainer(root, source: source, destination: dest)
            } else {
                try fm.moveItem(at: root, to: dest)
            }
            try? fm.removeItem(at: dest.appendingPathComponent(".studio-trash.json"))
            recordRecent(prepareProjectRoot(dest))
            return nil
        } catch { return error }
    }

    private static func trashSource(in root: URL) -> URL? {
        guard let name = try? String(contentsOf: root.appendingPathComponent(layoutMarker), encoding: .utf8),
              folderStem(name, fallback: "") == name else { return nil }
        let source = root.appendingPathComponent(name, isDirectory: true)
        return realDirectory(source) ? source : nil
    }

    private static func layoutError(_ message: String) -> NSError {
        NSError(domain: "DylixProject", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private static func relocateContainer(_ container: URL, source: URL, destination: URL) throws {
        let fm = FileManager.default
        let name = destination.lastPathComponent
        let oldName = source.lastPathComponent
        let stagedSource = container.appendingPathComponent(name)
        let marker = container.appendingPathComponent(layoutMarker)
        let nameChanged = name != oldName
        if nameChanged { try fm.moveItem(at: source, to: stagedSource) }
        do {
            if nameChanged { try name.write(to: marker, atomically: true, encoding: .utf8) }
            try fm.moveItem(at: container, to: destination)
        } catch {
            if nameChanged {
                try? fm.moveItem(at: stagedSource, to: source)
                try? oldName.write(to: marker, atomically: true, encoding: .utf8)
            }
            throw error
        }
    }

    // MARK: - Rename (StudioHome.renameProject)

    /// Renames the project display name: writes MobileCompiler.json "name" and
    /// rewrites the control file "Name:" line, rolling the manifest back if
    /// the control write fails.
    @discardableResult
    public static func rename(_ project: DylixProject, to name: String) -> Error? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        layoutLock.lock(); defer { layoutLock.unlock() }
        guard folderStem(trimmed, fallback: "") == trimmed else {
            return NSError(domain: "DylixProject", code: 1,
                           userInfo: [NSLocalizedDescriptionKey: "项目名称不应包含路径字符"])
        }
        let fm = FileManager.default
        let container = project.container
        let destination = projectsURL.appendingPathComponent(trimmed, isDirectory: true)
        let move = container.map { $0.lastPathComponent != trimmed } ?? false
        if move, fm.fileExists(atPath: destination.path) { return layoutError("同名项目已存在") }
        let manifestURL = project.root.appendingPathComponent("MobileCompiler.json")
        let controlURL = project.root.appendingPathComponent("control")
        let oldManifest = try? Data(contentsOf: manifestURL)
        let oldControl = try? String(contentsOf: controlURL, encoding: .utf8)
        do {
            var config = manifest(at: project.root)
            config["name"] = trimmed
            let data = try JSONSerialization.data(withJSONObject: config, options: .prettyPrinted)
            try data.write(to: manifestURL, options: .atomic)
            if let control = oldControl {
                var lines = control.components(separatedBy: "\n")
                var found = false
                for i in lines.indices where lines[i].hasPrefix("Name:") {
                    lines[i] = "Name: \(trimmed)"; found = true
                }
                if !found { lines.insert("Name: \(trimmed)", at: 0) }
                do {
                    try lines.joined(separator: "\n").write(to: controlURL, atomically: true, encoding: .utf8)
                } catch {
                    if let old = oldManifest { try? old.write(to: manifestURL) }
                    else { try? FileManager.default.removeItem(at: manifestURL) }
                    return error
                }
            }
            if let container, move {
                try relocateContainer(container, source: project.root, destination: destination)
                let source = destination.appendingPathComponent(trimmed, isDirectory: true)
                markSaved(source)
                recordRecent(source)
            } else {
                markSaved(project.root)
            }
            return nil
        } catch {
            if let oldManifest { try? oldManifest.write(to: manifestURL, options: .atomic) }
            else { try? fm.removeItem(at: manifestURL) }
            if let oldControl { try? oldControl.write(to: controlURL, atomically: true, encoding: .utf8) }
            return error
        }
    }

    // MARK: - Save stamp

    public static func markSaved(_ root: URL) {
        let data = try? JSONSerialization.data(withJSONObject: ["lastSaved": Date().timeIntervalSince1970])
        try? data?.write(to: root.appendingPathComponent(".studio-state.json"), options: .atomic)
    }

    // MARK: - Create (StudioCreate.createProject)

    public enum ProjectKind: String, CaseIterable {
        case objc = "Objective-C"
        case logos = "Logos"
        case pureDylib = "纯动态库"
    }

    /// Creates a project exactly like StudioCreate.createProject: temp
    /// ".creating-<UUID>" dir, Tweak.xm / Tweak.m template, MobileCompiler.json,
    /// "<name>.plist" Filter (unless 纯动态库) and "control" file, then moved
    /// into Documents/Projects/<name>. Returns the new project root or an error.
    public static func createProject(name: String, package: String, author: String,
                                     version: String, target: String,
                                     kind: ProjectKind) -> Result<URL, Error> {
        func fail(_ message: String) -> Result<URL, Error> {
            .failure(NSError(domain: "DylixProject", code: 2,
                             userInfo: [NSLocalizedDescriptionKey: message]))
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard folderStem(trimmedName, fallback: "") == trimmedName else { return fail("请输入有效项目名称。") }
        let idPattern = "^[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)+$"
        let idRegex = try? NSRegularExpression(pattern: idPattern)
        func idOK(_ s: String) -> Bool {
            guard let r = idRegex else { return false }
            return r.numberOfMatches(in: s, range: NSRange(s.startIndex..., in: s)) > 0
        }
        guard idOK(package), !author.isEmpty, !version.isEmpty,
              !version.contains(where: { $0.isWhitespace }),
              !author.contains("\n"), idOK(target) else {
            return fail("请填写有效包标识、目标 ID、作者及无空白字符的版本号。")
        }
        let fm = FileManager.default
        let root = projectsURL.appendingPathComponent(trimmedName)
        guard !fm.fileExists(atPath: root.path) else { return fail("同名项目已存在，请使用其他名称，已有文件会保留。") }
        let temp = projectsURL.appendingPathComponent(".creating-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: temp, withIntermediateDirectories: true)
            let isLogos = kind == .logos
            let isLib = kind == .pureDylib
            let source = isLogos ? "Tweak.xm" : "Tweak.m"
            let code = isLogos
                ? "#import <UIKit/UIKit.h>\n\n%hook UIViewController\n- (void)viewDidAppear:(BOOL)animated {\n    %orig;\n    NSLog(@\"Built on iPhone\");\n}\n%end\n"
                : "#import <Foundation/Foundation.h>\n\n@interface PocketGreeting : NSObject\n+ (NSString *)message;\n@end\n\n@implementation PocketGreeting\n+ (NSString *)message {\n    return @\"Hello from iPhone\";\n}\n@end\n"
            try code.write(to: temp.appendingPathComponent(source), atomically: true, encoding: .utf8)
            let product = package.components(separatedBy: ".").last ?? package
            var config: [String: Any] = [
                "name": trimmedName,
                "productName": String(product.prefix(24)),
                "sources": [source],
                "frameworks": isLogos ? ["Foundation", "UIKit", "CydiaSubstrate"] : ["Foundation", "UIKit"],
                "package": !isLib,
                "optimization": UserDefaults.standard.string(forKey: "StudioOptimization") ?? "release-speed",
            ]
            if isLib { config.removeValue(forKey: "package") }
            let configData = try JSONSerialization.data(withJSONObject: config, options: .prettyPrinted)
            try configData.write(to: temp.appendingPathComponent("MobileCompiler.json"), options: .atomic)
            if !isLib {
                let filter: [String: Any] = ["Filter": ["Bundles": [target]]]
                let filterData = try PropertyListSerialization.data(fromPropertyList: filter, format: .xml, options: 0)
                try filterData.write(to: temp.appendingPathComponent("\(trimmedName).plist"), options: .atomic)
                let control = "Package: \(package)\nName: \(trimmedName)\nVersion: \(version)\nArchitecture: iphoneos-arm64\nDescription: Built with Pocket Studio\nMaintainer: \(author)\nAuthor: \(author)\nSection: Tweaks\n"
                try control.write(to: temp.appendingPathComponent("control"), atomically: true, encoding: .utf8)
            }
            try fm.moveItem(at: temp, to: root)
            let projectRoot = prepareProjectRoot(root)
            markSaved(projectRoot)
            recordRecent(projectRoot)
            return .success(projectRoot)
        } catch {
            try? fm.removeItem(at: temp)
            return .failure(error)
        }
    }

    // MARK: - Share

    /// Files shared by "分享源码 ZIP" (excludes Git history, local state, common
    /// secrets and build caches) vs "完整归档 ZIP" (everything under the root).
    /// Mirrors StudioHome.shareProject's two options; the actual ZIP is produced
    /// by the archive lane — see DylixBridgePendingView for the entry point.
    public static func shareableFiles(at root: URL, sourceOnly: Bool) -> [URL] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else { return [] }
        var files: [URL] = []
        let excluded: Set<String> = [".git", ".studio-state.json", ".studio-trash.json", "build", "DerivedData", ".DS_Store"]
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            if sourceOnly && excluded.contains(name) { enumerator.skipDescendants(); continue }
            if name.hasPrefix(".") && sourceOnly { enumerator.skipDescendants(); continue }
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true { continue }
            files.append(url)
        }
        return files
    }
}
