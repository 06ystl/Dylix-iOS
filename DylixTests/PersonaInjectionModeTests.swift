import XCTest
@testable import Dylix

final class PersonaInjectionModeTests: XCTestCase {
    func testSOULFrontmatterPersistsInjectionMode() {
        var file = SoulFile(metadata: .default, body: "Be concise.")
        file.metadata.injectionMode = "append"
        let roundTrip = SoulMDParser.parse(SoulMDParser.serialize(file))
        XCTAssertEqual(roundTrip.metadata.injectionMode, "append")
        XCTAssertEqual(roundTrip.body.trimmingCharacters(in: .newlines), file.body)
    }

    func testSDK26VerifiedDownloadRemainsSelectableAcrossScreenReentry() {
        XCTAssertTrue(DylixBuildPreferencesView.sdk26IsAvailable(installed: false, verifiedArchive: true))
        XCTAssertTrue(DylixBuildPreferencesView.sdk26IsAvailable(installed: true, verifiedArchive: false))
        XCTAssertFalse(DylixBuildPreferencesView.sdk26IsAvailable(installed: false, verifiedArchive: false))
    }

    func testDylixPlacementModesRetainMinisAgentContract() {
        let contract = "MINIS_TOOL_CONTRACT shell_execute file_write"
        let persona = "USER_PERSONA direct and concise"
        let replacement = "REPLACEMENT_PERSONA concise"
        let prepend = SystemPromptBuilder.compose(corePrompt: contract, personaSection: persona,
                                                   replacementSection: replacement, mode: "prepend")
        let append = SystemPromptBuilder.compose(corePrompt: contract, personaSection: persona,
                                                  replacementSection: replacement, mode: "append")
        let replace = SystemPromptBuilder.compose(corePrompt: contract, personaSection: persona,
                                                   replacementSection: replacement, mode: "replace")
        XCTAssertTrue(prepend.hasPrefix(persona))
        XCTAssertTrue(append.hasPrefix(contract))
        XCTAssertTrue(replace.hasPrefix(replacement))
        for prompt in [prepend, append, replace] { XCTAssertTrue(prompt.contains(contract)) }
        XCTAssertFalse(replace.contains(persona))
    }
}
