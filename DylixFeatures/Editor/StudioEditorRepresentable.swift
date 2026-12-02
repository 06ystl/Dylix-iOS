import SwiftUI
import UIKit

/// Keeps the original editor and its file tabs alive when switching to the project chat.
final class StudioEditorHost: ObservableObject {
    let editor = StudioEditor()

    func prepareToLeave() -> Bool {
        editor.prepareToLeaveEditor()
    }
}

/// The native navigation stack keeps Studio's bar items, menus, and pushed pages together.
struct StudioEditorRepresentable: UIViewControllerRepresentable {
    let host: StudioEditorHost
    let root: String
    let sessionID: String?
    let showsTabBar: Bool
    let showsEditor: Bool
    let showChatButton: Bool
    let jump: DylixDiagnostic?
    let onChat: () -> Void
    let onStorage: () -> Void
    let onBack: () -> Void
    let onJumpHandled: (DylixDiagnostic) -> Void

    final class Coordinator {
        var onChat: (() -> Void)?
        var onBack: (() -> Void)?
        var handledJump: DylixDiagnostic?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UINavigationController {
        let editor = host.editor
        editor.root = root
        editor.loadViewIfNeeded()
        let coordinator = context.coordinator
        let back = UIBarButtonItem(image: UIImage(systemName: "chevron.left"), primaryAction: UIAction { [weak coordinator] _ in
            coordinator?.onBack?()
        })
        back.accessibilityLabel = "返回上一级"
        back.accessibilityIdentifier = "studio.back"
        if showChatButton {
            let chat = UIBarButtonItem(image: UIImage(systemName: "bubble.left.and.text.bubble.right"), primaryAction: UIAction { [weak coordinator] _ in
                coordinator?.onChat?()
            })
            chat.accessibilityLabel = "项目会话"
            editor.navigationItem.leftBarButtonItems = [back, chat]
        } else {
            editor.navigationItem.leftBarButtonItem = back
        }
        return UINavigationController(rootViewController: editor)
    }

    func updateUIViewController(_ navigation: UINavigationController, context: Context) {
        let editor = host.editor
        let coordinator = context.coordinator
        // The enclosing SwiftUI NavigationStack owns tab-bar visibility.
        // Mutating UITabBarController.tabBar.isHidden here races with SwiftUI
        // when returning from another tab and leaves a stale bottom safe area.
        coordinator.onChat = { [weak editor] in
            guard editor?.prepareToLeaveEditor() == true else { return }
            onChat()
        }
        coordinator.onBack = { [weak editor] in
            guard let editor, editor.prepareToLeaveEditor(), !editor.busy else { return }
            onBack()
        }
        editor.openWorkspaceChat = { [weak coordinator] in coordinator?.onChat?() }
        editor.openWorkspaceStorage = onStorage
        editor.workspaceSessionID = sessionID

        if let jump, coordinator.handledJump != jump, showsEditor {
            coordinator.handledJump = jump
            editor.jump(toDiagnostic: ["file": jump.file, "line": jump.line, "column": jump.column,
                                       "message": jump.message, "severity": jump.severity])
            DispatchQueue.main.async { onJumpHandled(jump) }
        } else if jump == nil {
            coordinator.handledJump = nil
        }
    }

    static func dismantleUIViewController(_ navigation: UINavigationController, coordinator: Coordinator) {
        if let editor = navigation.viewControllers.first as? StudioEditor {
            editor.openWorkspaceChat = nil
            editor.openWorkspaceStorage = nil
        }
        navigation.setViewControllers([], animated: false)
    }
}
