//
//  DylixTerminalPresenter.swift
//  DylixApp
//
//  [merge-v2 U1 / J1] The single bridge from ObjC surfaces to the base
//  terminal and the Swift Linux management pages.
//
//  As of U1 the app has exactly ONE terminal: the base `ISHTerminalView`
//  over the single shared iSH guest (see `RootfsManager`). The Dylix
//  WKWebView terminal page (`DylixTerminalPage`, ex-TFAIISHTerminal.m)
//  is retired — in the app build it could only ever show "no embedded
//  Linux environment", because the ObjC runtime it drove is compiled
//  out (DYLIX_HAS_ISH is never defined for the app target). ObjC entry
//  points that used to push that page now come through here:
//
//  - terminal: `ISHTerminalView(sessionId:initCommand:)` in a hosting
//    controller, ready to push. When a project root is supplied, the
//    (session, root) pair is first registered with `DylixFsRouter`, so
//    the terminal lands in the session's project guest directory.
//    This registration is the J6 bridge: ObjC `TFAISessions` ids and
//    base `ChatSession` ids are different namespaces (see
//    research/merge-v2/changes/stage-u1.md), and FsRouter's project
//    table is the one place both namespaces can be made to resolve to
//    the same `/workspace/projects/<SHA-256(root)>` directory.
//  - environment / root-version: the Swift single-rootfs pages
//    (`DylixEnvironmentView` / `DylixRootVersionView`), replacing the
//    retired ObjC pages (H2/H3).
//

import SwiftUI
import UIKit

@objc(DylixTerminalPresenter)
final class DylixTerminalPresenter: NSObject {

    /// Base terminal for a session, ready to push onto a navigation
    /// stack. `projectRoot` may be nil for unbound sessions (the
    /// terminal then lands in /var/minis, the base behaviour).
    @objc static func terminalController(withSessionID sessionID: String?,
                                         projectRoot: String?,
                                         initCommand: String?) -> UIViewController {
        if let sessionID, !sessionID.isEmpty,
           let projectRoot, !projectRoot.isEmpty {
            DylixFsRouter.shared.bindProject(sessionId: sessionID,
                                             projectRoot: projectRoot)
        }
        let host = UIHostingController(
            rootView: ISHTerminalView(sessionId: sessionID,
                                      showCloseButton: false,
                                      initCommand: initCommand))
        host.title = "Linux 终端"
        installRemoteGrantMenu(on: host, sessionID: sessionID)
        return host
    }

    /// [merge-v2 U2 / R2] The phone-side LAN terminal grant for this
    /// session. DylixISHRemote.setAllowed had NO caller left in the
    /// merged tree (its switch used to live in the retired terminal
    /// page's menu), which would have made the Remote web terminal
    /// permanently un-grantable; the switch now lives in the one
    /// terminal's navigation bar menu. The menu is rebuilt on every
    /// presentation, so the toggle always shows the current state.
    private static func installRemoteGrantMenu(on host: UIViewController,
                                               sessionID: String?) {
        guard let sessionID, !sessionID.isEmpty else { return }
        let button = UIBarButtonItem(
            image: UIImage(systemName: "ellipsis.circle"),
            menu: UIMenu(children: []))
        button.menu = UIMenu(children: [])
        // Deferred menu: rebuild children each time it is shown.
        let provider = UIDeferredMenuElement.uncached { completion in
            let allowed = DylixISHRemote.allowed(sessionId: sessionID)
            let toggle = UIAction(
                title: allowed ? "关闭局域网终端授权" : "开启局域网终端授权",
                image: UIImage(systemName: allowed ? "lock.open" : "lock"),
                attributes: allowed ? [.destructive] : []) { _ in
                    DylixISHRemote.setAllowed(!allowed, sessionId: sessionID)
                }
            let revoke = UIAction(
                title: "撤销全部远程授权",
                image: UIImage(systemName: "xmark.shield"),
                attributes: [.destructive]) { _ in
                    DylixISHRemote.revokeDevice(nil)
                }
            completion([toggle, revoke])
        }
        button.menu = UIMenu(title: "局域网终端授权", children: [provider])
        host.navigationItem.rightBarButtonItem = button
    }

    /// [merge-v2 U2 / E4] The live Swift tool-install page, replacing
    /// the retired ObjC TFAIISHToolsController (Hub) for the remaining
    /// presenter (StudioBuildPreferences' missing-SDK route).
    @objc static func toolInstallController() -> UIViewController {
        TerminalToolsHostingController()
    }

    /// [merge-v2 FIX9] The Swift persona list, exposed for the ported
    /// ObjC StudioSettings page: its persona row called the original's
    /// TFAIPersonaController(), which has no ObjC form in the merged
    /// tree (the persona UI is Swift-only, DylixPersonaListView).
    @objc static func personaListController() -> UIViewController {
        let host = UIHostingController(rootView: DylixPersonaListView())
        host.title = "人设与思维"
        return host
    }

    /// Swift single-rootfs environment page (snapshots / reset),
    /// replacing the retired ObjC TFAIISHEnvironmentController (H2).
    @objc static func environmentController() -> UIViewController {
        UIHostingController(rootView: DylixEnvironmentView())
    }

    /// Swift rootfs version page (Alpine 3.21 / 3.22 selection),
    /// replacing the retired ObjC TFAIISHRootCatalogController (H3).
    @objc static func rootVersionController() -> UIViewController {
        UIHostingController(rootView: DylixRootVersionView())
    }
}

/// The project editor pushes this controller from UIKit. Hand the bar to
/// SwiftUI for this screen and its destinations, then restore UIKit's bar.
private final class TerminalToolsHostingController: UIHostingController<AnyView> {
    private var previousBarHidden: Bool?

    init() {
        super.init(rootView: AnyView(EmptyView()))
        rootView = AnyView(NavigationStack {
            RootfsManagementView(initialPage: .tools)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button { [weak self] in
                            self?.navigationController?.popViewController(animated: true)
                        } label: {
                            Label("返回", systemImage: "chevron.backward")
                        }
                    }
                }
        })
    }

    @MainActor required dynamic init?(coder: NSCoder) {
        fatalError("Use init()")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let nav = navigationController {
            previousBarHidden = nav.isNavigationBarHidden
            nav.setNavigationBarHidden(true, animated: animated)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if let previousBarHidden {
            navigationController?.setNavigationBarHidden(previousBarHidden, animated: animated)
        }
    }
}
