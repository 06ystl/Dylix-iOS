//
// SettingsSheet.swift
//
// The chat toolbar and the Settings tab intentionally present the same
// settings hierarchy. This wrapper remains as the sheet entry point so deep
// links and existing presentation state keep working.

import SwiftUI

struct SettingsSheet: View {
    @Binding var showTerminal: Bool

    var body: some View {
        DylixSettingsView(showCloseButton: true)
    }
}
