//  DylixTheme.swift
//  Dylix — visual theme tokens, ported from the Dylix v1.1.1 (Build255) UIKit source.
//
//  Sources (all re-verified in ~/workspace/research/dylix-v1.1.1, commit a5564965):
//  - PersonaAccent(): App/AI/UI/TFAIPersonaUI.m — dark RGB .93/.77/.52,
//    light RGB .43/.31/.13. Also Studio.m Gold() — identical values.
//  - Grouped list: TFAIPersonaList uses systemGroupedBackgroundColor with
//    secondarySystemGroupedBackgroundColor card surfaces, 20pt side insets,
//    TFPersonaCardCell corner radius 18, chosen border 1.2pt gold @ 55%,
//    unchosen border 0.5pt separator @ 24%.
//  - StudioValueEditor input: corner radius 12, 1pt separator border.
//  - Tab bar tint: TFStudioTabs sets tabBar.tintColor = Gold().
//  - Dark surfaces named in the migration notes: background #1C1C1E, card #2C2C2E
//    (the UIKit code itself uses system colours; the hex values are the
//    resolved dark-mode values of systemBackground / secondarySystemGroupedBackground
//    on iOS and are kept here as explicit fallbacks for custom surfaces).
//  - Font ladder used across Studio.m / TFAIPersonaUI.m: 17pt semibold titles,
//    15pt body, 13pt secondary, 12/11pt captions and footnotes.
//
//  This file is the single place Dylix colours, radii and type live. Every
//  Dylix-owned screen (Projects, Workspace, Settings, Persona, About, Build)
//  reads from here; Dylix-owned screens (Chat, Providers, MCP, Skills)
//  pick the gold accent up through the environment tint set in
//  DylixRootTabView, so the whole app reads as Dylix without rewriting
//  those screens.

import SwiftUI

/// Dylix visual tokens. All colours resolve per colour scheme exactly like
/// the UIKit `colorWithDynamicProvider` originals.
public enum DylixTheme {

    // MARK: - Accent (PersonaAccent / Gold)

    /// Gold accent. Dark: #EDC485 (0.93/0.77/0.52). Light: #6E4F21 (0.43/0.31/0.13).
    /// Also published as the asset-catalog colour `DylixGold` / `AccentColor`
    /// so storyboards and UIKit bridges can use the same value.
    public static var accent: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.93, green: 0.77, blue: 0.52, alpha: 1)
                : UIColor(red: 0.43, green: 0.31, blue: 0.13, alpha: 1)
        })
    }

    /// Accent at 55% — the "chosen" persona-card border colour.
    public static var accentBorder: Color { accent.opacity(0.55) }
    /// Accent at 10% — the "chosen" mode-pill fill.
    public static var accentFill: Color { accent.opacity(0.10) }

    // MARK: - Surfaces

    /// Grouped-list background. Mirrors `systemGroupedBackgroundColor`.
    public static var groupedBackground: Color { Color(.systemGroupedBackground) }
    /// Card surface. Mirrors `secondarySystemGroupedBackgroundColor`.
    /// Dark-mode resolved value: #2C2C2E.
    public static var cardBackground: Color { Color(.secondarySystemGroupedBackground) }
    /// Plain page background. Mirrors `systemBackgroundColor`.
    /// Dark-mode resolved value: #1C1C1E.
    public static var pageBackground: Color { Color(.systemBackground) }
    /// Tertiary fill for utility buttons (PersonaUtilityButton background).
    public static var utilityBackground: Color { Color(.tertiarySystemGroupedBackground) }

    // MARK: - Text

    public static var primaryText: Color { Color(.label) }
    public static var secondaryText: Color { Color(.secondaryLabel) }
    public static var tertiaryText: Color { Color(.tertiaryLabel) }

    // MARK: - Radii & spacing

    /// Standard card / input radius (StudioValueEditor input, persona preview text view).
    public static let cardRadius: CGFloat = 12
    /// Persona card radius (TFPersonaCardCell surface).
    public static let personaCardRadius: CGFloat = 18
    /// Utility-button radius (PersonaUtilityButton).
    public static let utilityRadius: CGFloat = 10
    /// Grouped-list side inset (persona card surface: 20pt each side).
    public static let listInset: CGFloat = 20
    /// Standard screen side margin (Studio.m Stack / editor margins).
    public static let screenMargin: CGFloat = 20
    /// Vertical stack spacing used by Studio.m `Stack()` helper.
    public static let stackSpacing: CGFloat = 16

    // MARK: - Type (Dylix ladder: 17 / 15 / 13, captions 12 / 11)

    public static let titleFont: Font = .system(size: 17, weight: .semibold)
    public static let headlineFont: Font = .system(size: 17, weight: .semibold)
    public static let bodyFont: Font = .system(size: 15)
    public static let secondaryFont: Font = .system(size: 13)
    public static let captionFont: Font = .system(size: 12)
    public static let footnoteFont: Font = .system(size: 11)
    /// Editor / log face. Studio.m uses monospaced 13pt for text, 12pt for logs.
    public static let codeFont: Font = .system(size: 13, weight: .regular, design: .monospaced)
    public static let logFont: Font = .system(size: 12, weight: .regular, design: .monospaced)
    /// Brand face. StudioHome brand line is monospaced 13pt semibold, gold.
    public static let brandFont: Font = .system(size: 13, weight: .semibold, design: .monospaced)
    /// Home hero title: 27pt bold ("下一个想法，从这里开始。").
    public static let heroFont: Font = .system(size: 27, weight: .bold)

    // MARK: - File colours (Studio.m FileColor / FileSymbol)

    /// Per-extension tint for file rows, exactly as Studio.m `FileColor()`.
    public static func fileColor(for path: String) -> Color {
        let ext = (path as NSString).pathExtension.lowercased()
        let name = (path as NSString).lastPathComponent
        switch ext {
        case "m", "mm": return .blue
        case "h", "hpp": return .teal
        case "xm", "x": return .purple
        case "c", "cpp", "cc": return .indigo
        case "json", "plist", "xml": return .orange
        default:
            if name == "control" || name == "Makefile" { return .green }
            return .primary
        }
    }

    /// Per-extension SF Symbol for file rows, exactly as Studio.m `FileSymbol()`.
    public static func fileSymbol(for path: String) -> String {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "m", "mm", "c", "cpp", "xm", "h", "hpp": return "chevron.left.forwardslash.chevron.right"
        case "json", "plist", "xml": return "slider.horizontal.3"
        default: return "doc.text"
        }
    }
}

// MARK: - Shared modifiers

public extension View {
    /// Applies the Dylix look to a whole subtree: gold tint for controls and
    /// navigation items, grouped background where the screen is list-based.
    /// Set once per tab root in DylixRootTabView; descendants inherit it,
    /// including the Dylix Chat / Providers / MCP / Skills screens.
    func dylixThemed() -> some View {
        self
            .tint(DylixTheme.accent)
            .accentColor(DylixTheme.accent)
    }

    /// Apply once at the tab’s navigation stack so a covered root cannot
    /// override the selected tab’s current navigation depth.
    func dylixTabBarVisibility(isDetail: Bool) -> some View {
        modifier(DylixTabBarVisibility(isDetail: isDetail))
    }
}

private struct DylixTabBarVisibility: ViewModifier {
    let isDetail: Bool
    @AppStorage("StudioAlwaysShowTabBar") private var alwaysShowTabBar = false

    func body(content: Content) -> some View {
        content.toolbar(isDetail && !alwaysShowTabBar ? .hidden : .visible, for: .tabBar)
    }
}

/// A Dylix grouped-list card: secondary grouped background, 12pt radius,
/// 1pt separator border — the StudioValueEditor / persona-preview treatment.
/// Persona list cards use ``DylixPersonaCard`` (18pt radius, gold chosen border).
public struct DylixCard<Content: View>: View {
    private let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    public var body: some View {
        content
            .padding(16)
            .background(DylixTheme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: DylixTheme.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DylixTheme.cardRadius, style: .continuous)
                    .strokeBorder(Color(.separator).opacity(0.24), lineWidth: 0.5)
            )
    }
}

/// A Dylix primary button: gold fill, dark-on-dark / white-on-light label,
/// large corner style — Studio.m `Button(..., primary: YES)`.
public struct DylixPrimaryButtonStyle: ButtonStyle {
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DylixTheme.bodyFont.weight(.semibold))
            .padding(.vertical, 17)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(DylixTheme.accent)
            .foregroundStyle(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// A Dylix secondary button: secondary system fill, label colour —
/// Studio.m `Button(..., primary: NO)`.
public struct DylixSecondaryButtonStyle: ButtonStyle {
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DylixTheme.bodyFont.weight(.semibold))
            .padding(.vertical, 17)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemBackground))
            .foregroundStyle(DylixTheme.primaryText)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
