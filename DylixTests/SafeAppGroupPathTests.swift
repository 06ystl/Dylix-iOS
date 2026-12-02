import XCTest
@testable import Dylix

final class SafeAppGroupPathTests: XCTestCase {
    func testUsesAppGroupContainerWhenAvailable() {
        let container = URL(fileURLWithPath: "/private/group.container", isDirectory: true)
        let fallback = URL(fileURLWithPath: "/app/Library", isDirectory: true)

        XCTAssertEqual(SafeAppGroupPath.baseURL(containerURL: container, libraryURL: fallback), container)
    }

    func testFallsBackToAppLocalLibraryWhenContainerIsMissing() {
        let fallback = URL(fileURLWithPath: "/app/Library", isDirectory: true)

        XCTAssertEqual(
            SafeAppGroupPath.baseURL(containerURL: nil, libraryURL: fallback),
            fallback.appendingPathComponent("DylixChat/AppGroupFallback", isDirectory: true)
        )
    }
}
