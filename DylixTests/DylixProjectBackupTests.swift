import XCTest
@testable import Dylix

final class DylixProjectBackupTests: XCTestCase {
    @MainActor
    func testSeparateProjectArchivesAndAttachmentFirstRestore() async throws {
        let fm = FileManager.default
        let name = "BackupQA-\(UUID().uuidString)"
        let root = try DylixProjectStore.createProject(name: name, package: "com.dylix.backupqa",
                                                       author: "QA", version: "1.0",
                                                       target: "com.dylix.fixture", kind: .objc).get()
        let container = try XCTUnwrap(DylixProjectStore.container(for: root))
        let source = root.appendingPathComponent("Tweak.m")
        let head = root.appendingPathComponent(".git/HEAD")
        let attachment = container.appendingPathComponent("Attachments/Notes/note.txt")
        let secondAttachment = container.appendingPathComponent("Attachments/Notes/second.txt")
        let artifact = container.appendingPathComponent("Builds/example.deb")
        defer { try? fm.removeItem(at: container) }
        try fm.createDirectory(at: head.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: attachment.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = try Data(contentsOf: source)
        let git = Data("ref: refs/heads/main\n".utf8)
        try git.write(to: head)
        try Data("snapshot".utf8).write(to: attachment)
        try Data("another attachment".utf8).write(to: secondAttachment)
        try Data("not included in project backups".utf8).write(to: artifact)

        let exporter = BackupExporter()
        let sources = try await exporter.export(options: .init(categories: [.projects], includeCredentials: false))
        let attachments = try await exporter.export(options: .init(categories: [.projectAttachments], includeCredentials: false))
        defer {
            try? fm.removeItem(at: sources.packageURL)
            try? fm.removeItem(at: attachments.packageURL)
        }
        XCTAssertGreaterThanOrEqual(sources.categories[BackupCategory.projects.rawValue]?.entries ?? 0, 2)
        XCTAssertNil(sources.categories[BackupCategory.projectAttachments.rawValue])
        XCTAssertGreaterThanOrEqual(attachments.categories[BackupCategory.projectAttachments.rawValue]?.entries ?? 0, 2)
        XCTAssertNil(attachments.categories[BackupCategory.projects.rawValue])
        try fm.removeItem(at: container)

        let importer = BackupImporter()
        let first = try await importer.import(from: attachments.packageURL)
        XCTAssertTrue(first.integrityFailed.isEmpty)
        XCTAssertGreaterThanOrEqual(first.categories.first?.filesWritten ?? 0, 2)
        XCTAssertEqual(try Data(contentsOf: attachment), Data("snapshot".utf8))
        XCTAssertFalse(fm.fileExists(atPath: source.path))
        XCTAssertFalse(fm.fileExists(atPath: artifact.path))
        let local = Data("keep local edit".utf8)
        try local.write(to: attachment)
        try fm.removeItem(at: secondAttachment)
        _ = try await importer.import(from: attachments.packageURL)
        XCTAssertEqual(try Data(contentsOf: attachment), local)
        XCTAssertEqual(try Data(contentsOf: secondAttachment), Data("another attachment".utf8))

        let second = try await importer.import(from: sources.packageURL)
        XCTAssertTrue(second.integrityFailed.isEmpty)
        XCTAssertGreaterThanOrEqual(second.categories.first?.filesWritten ?? 0, 2)
        XCTAssertEqual(try Data(contentsOf: source), original)
        XCTAssertEqual(try Data(contentsOf: head), git)
        XCTAssertEqual(try Data(contentsOf: attachment), local)
        XCTAssertFalse(fm.fileExists(atPath: artifact.path))
        XCTAssertTrue(fm.fileExists(atPath: artifact.deletingLastPathComponent().path))
    }
}

extension DylixProjectBackupTests {
    func testStorageCleanupPreservesSourceAndPendingBuildPublication() throws {
        let files = FileManager.default
        let fixture = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: fixture) }
        let documents = fixture.appendingPathComponent("Documents")
        let project = documents.appendingPathComponent("Projects/CleanupQA")
        let source = project.appendingPathComponent("CleanupQA/Tweak.m")
        let git = project.appendingPathComponent("CleanupQA/.git/HEAD")
        let attachment = project.appendingPathComponent("Attachments/note.txt")
        let build = project.appendingPathComponent("Builds/result.deb")
        let stage = project.appendingPathComponent("Builds/.export-\(UUID().uuidString)/result.deb")
        let marker = project.appendingPathComponent(".dylix-project-layout")
        for file in [source, git, attachment, build, stage, marker] {
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("CleanupQA".utf8).write(to: file)
        }
        func snapshot() throws -> [AnyHashable: Any] {
            try XCTUnwrap(TMCStorageScan(documents.path, fixture.appendingPathComponent("Library").path,
                                        fixture.appendingPathComponent("tmp").path, ""))
        }
        func clean(_ category: String) throws -> Int {
            let current = try snapshot()
            var failure: NSError?
            let selected = try XCTUnwrap(TMCStorageChildren(current, category, nil, &failure))
            XCTAssertNil(failure)
            let result = try XCTUnwrap(TMCStorageCleanItems(current, selected, &failure))
            XCTAssertNil(failure)
            return try XCTUnwrap(result["items"] as? Int)
        }
        XCTAssertEqual(try clean("projectAttachments"), 1)
        XCTAssertFalse(files.fileExists(atPath: attachment.path))
        XCTAssertTrue(files.fileExists(atPath: build.path))
        XCTAssertEqual(try clean("projectBuilds"), 1)
        XCTAssertFalse(files.fileExists(atPath: build.path))
        for path in [source, git, stage, marker, attachment.deletingLastPathComponent(), build.deletingLastPathComponent()] {
            XCTAssertTrue(files.fileExists(atPath: path.path), path.path)
        }
    }
}
