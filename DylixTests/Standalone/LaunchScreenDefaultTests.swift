#!/usr/bin/env swift
// Regression test: first-launch UI and runtime/config fallbacks must agree on Home.
import Foundation

let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
func source(_ relative: String) -> String {
    (try? String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)) ?? ""
}
func check(_ label: String, _ condition: Bool) {
    print(condition ? "✅ \(label)" : "❌ \(label)")
    if !condition { exit(1) }
}
let appearance = source("Views/Settings/AppearanceSettingsView.swift")
let content = source("Views/ContentView/ContentView.swift")
let config = source("Shared/Config/ConfigRegistry+Builtins.swift")
check("settings picker defaults to Home", appearance.contains("@AppStorage(\"launchScreen\") private var launchScreen: Int = 3"))
check("launch behavior defaults to Home", content.contains("@AppStorage(\"launchScreen\") private var launchScreen: Int = 3"))
check("config schema defaults to Home", config.contains("path: \"appearance.launchScreen\"") && config.contains("defaultIndex: 3"))
check("Home launch value lands on the session list", content.contains("case 3:\n                    break"))
check("skills browser points to upstream MinisSkills", source("Views/Skills/SkillsManagementView.swift").contains("https://github.com/OpenMinis/MinisSkills"))
