import XCTest
@testable import Dylix

final class ProjectBuildLazyToolsTests: XCTestCase {
    func testBoundProjectGetsBuildToolsInLazyBaseSet() {
        var context = DylixToolContext()
        context.hasProject = true
        context.isGeneralProject = false

        let names = Set(DylixToolDefinitions.definitions(context: context, lazyEnabled: true).map(\.name))
        XCTAssertTrue(names.isSuperset(of: [
            "read_project_config", "propose_build_settings", "build_project",
            "list_builds", "read_diagnostics", "list_artifacts", "clean_builds",
        ]))
    }

    func testUnboundSessionDoesNotGetProjectBuildTools() {
        let names = Set(DylixToolDefinitions.definitions(context: DylixToolContext(), lazyEnabled: true).map(\.name))
        XCTAssertTrue(names.isDisjoint(with: [
            "read_project_config", "propose_build_settings", "build_project",
            "list_builds", "read_diagnostics", "list_artifacts", "clean_builds",
        ]))
    }

    func testAskModeOnlyGetsReadOnlyBuildInspectionTools() {
        var context = DylixToolContext()
        context.hasProject = true
        context.isGeneralProject = false
        context.requestModeAsk = true

        let names = Set(DylixToolDefinitions.definitions(context: context, lazyEnabled: true).map(\.name))
        XCTAssertTrue(names.contains("read_project_config"))
        XCTAssertTrue(names.contains("list_builds"))
        XCTAssertTrue(names.contains("read_diagnostics"))
        XCTAssertTrue(names.contains("list_artifacts"))
        XCTAssertFalse(names.contains("build_project"))
        XCTAssertFalse(names.contains("clean_builds"))
        XCTAssertFalse(names.contains("propose_build_settings"))
    }
}
