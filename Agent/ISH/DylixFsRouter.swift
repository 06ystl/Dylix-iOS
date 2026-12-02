//
//  DylixFsRouter.swift
//  DylixApp
//
//  Routes guest paths under /var/minis/{offloads,attachments,workspace,browser}
//  to per-session host directories via the iSH fakefs path-translate hook.
//
//  Each session gets a unique fs_context token (u64) that is stamped on the
//  task group spawned for that session. When the task (or any of its forked
//  children) touches a path under one of the per-session buckets, the C-level
//  hook looks up the token here and rewrites to ~/Library/.../dylix/<sid>/<bucket>/...
//

import Foundation

final class DylixFsRouter: @unchecked Sendable {
    static let shared = DylixFsRouter()

    /// Guest path prefixes that route per-session. Anything under one of these
    /// becomes ~/Library/.../dylix/<sid>/<bucket>/<tail>. Paths under
    /// /var/minis/{memory,skills,shared} stay global and are NOT listed here —
    /// they fall through to the legacy g_bind_mounts[] table.
    private let perSessionBuckets: [(linuxPrefix: String, hostSubdir: String)] = [
        (AIChatViewModel.minisOffloadsLinuxDir,    "offloads"),
        (AIChatViewModel.minisAttachmentsLinuxDir, "attachments"),
        (AIChatViewModel.minisWorkspaceLinuxDir,   "workspace"),
        (AIChatViewModel.minisBrowserLinuxDir,     "browser"),
    ]

    private let lock = NSLock()
    private var nextContext: UInt64 = 1
    private var contextToSid: [UInt64: String] = [:]
    private var sidToContext: [String: UInt64] = [:]

    // MARK: - Dylix "current project directory" (lane 5)

    /// Bound project per session: session id → host project root.
    /// Set by `DylixProjectImport.importProjectCopy` on success.
    /// The guest directory is a COPY, never a live mount — see
    /// `DylixProjectImport` and the `sandbox_execute` schema text in
    /// Dylix ("The project directory contains only explicitly imported
    /// copies, never an automatic/live project mount").
    private var projectRoots: [String: String] = [:]

    /// Bind a session to a host project root (snapshot import).
    func bindProject(sessionId: String, projectRoot: String) {
        lock.lock(); defer { lock.unlock() }
        projectRoots[sessionId] = projectRoot
    }

    func unbindProject(sessionId: String) {
        lock.lock(); defer { lock.unlock() }
        projectRoots.removeValue(forKey: sessionId)
    }

    func projectRoot(forSession sessionId: String) -> String? {
        lock.lock()
        let bound = projectRoots[sessionId]
        lock.unlock()
        if let bound { return bound }
        // [merge-v2 U1 / J6 bridge] The import table above is populated
        // only by `DylixProjectImport.importProjectCopy`, but sessions
        // are normally bound through `DylixSessionBindingStore`
        // (DylixWorkspaceView.bindSession, persisted across relaunches).
        // Fall back to that binding so a workspace-bound session lands
        // in its project guest directory without requiring an import
        // first. The binding store is keyed by base ChatSession ids;
        // ObjC TFAISessions ids are a different namespace and reach
        // this table through `DylixTerminalPresenter`'s explicit
        // bindProject registration instead.
        if let root = DylixSessionBindingStore.binding(for: sessionId)?.projectRoot,
           !root.isEmpty {
            return root
        }
        return nil
    }

    /// Guest project directory for a bound session:
    /// `/workspace/projects/<sha256-hex of the host project root>`
    /// (Dylix `SessionKey(projectRoot)`). Nil when unbound.
    func projectGuestDir(forSession sessionId: String) -> String? {
        guard let root = projectRoot(forSession: sessionId) else { return nil }
        return DylixProjectImport.guestProjectDir(forRoot: root)
    }

    /// Working directory for a session's shell/commands (Dylix
    /// `TFAIISHRuntime`): the bound project's guest directory, or
    /// `/workspace` when unbound. This is what the terminal and the
    /// execution coordinator `cd` to — never `/root`, never
    /// `/var/minis` (that is the shared directory, not the project).
    func projectCwd(forSession sessionId: String) -> String {
        projectGuestDir(forSession: sessionId) ?? "/workspace"
    }

    /// Host base URL (~/Library/DylixChat/dylix). Captured once at install time.
    private let minisBaseURL: URL

    private init() {
        self.minisBaseURL = AIChatViewModel.minisPersistentBase
    }

    /// Allocate a stable fs_context token for `sid`. Repeated calls with the
    /// same sid return the same token, so workers can be respawned without
    /// invalidating prior routing.
    func context(for sid: String) -> UInt64 {
        lock.lock(); defer { lock.unlock() }
        if let existing = sidToContext[sid] { return existing }
        let ctx = nextContext
        nextContext &+= 1
        if nextContext == 0 { nextContext = 1 }   // never hand out 0 (= "no override")
        contextToSid[ctx] = sid
        sidToContext[sid] = ctx
        return ctx
    }

    /// Reverse lookup. Returns nil if the token was never issued or has been
    /// freed. Hot-path: keep this branchless.
    func sid(for context: UInt64) -> String? {
        if context == 0 { return nil }
        lock.lock(); defer { lock.unlock() }
        return contextToSid[context]
    }

    // MARK: - v2.1 per-process sub-contexts
    //
    // The PTY session table stamps every long-lived process with its OWN
    // token so the kernel's dylix_listener_hook (which reports the
    // listening task's fs_context) attributes ports to the exact process.
    // A sub-context token resolves to the same sid in `sid(for:)`, so
    // guest-path routing is unchanged — the translate hook only ever asks
    // for the sid.

    /// Allocate a fresh token that routes exactly like `sid`'s context but
    /// is distinct from it and from every other token.
    func subContext(for sid: String) -> UInt64 {
        _ = context(for: sid) // make sure the session itself exists
        lock.lock(); defer { lock.unlock() }
        let ctx = nextContext
        nextContext &+= 1
        if nextContext == 0 { nextContext = 1 }
        contextToSid[ctx] = sid
        return ctx
    }

    /// Release a sub-context token. A session's primary token is never
    /// released through this path; token values are monotonic and are not
    /// reused within the process lifetime.
    func releaseSubContext(_ token: UInt64) {
        if token == 0 { return }
        lock.lock(); defer { lock.unlock() }
        if sidToContext.values.contains(token) { return }
        contextToSid[token] = nil
    }

    /// Install the path-translate hook on ISHKernel. Idempotent; call once
    /// at boot before any session task is spawned. Installs both the
    /// forward hook (guest→host) and the reverse hook (host→guest) — the
    /// reverse hook is needed by readdir/getpath when fakefs has resolved
    /// a hook-routed path through F_GETPATH and needs to map it back so
    /// meta.db inode lookup works.
    func installHook() {
        _ = Self.installedHooks
    }

    private static let installedHooks: Void = {
        ISHKernel.shared.installPathTranslateHandler { guestPath, fsContext in
            shared.translate(guestPath: guestPath, fsContext: fsContext)
        }
        ISHKernel.shared.installPathReverseHandler { hostPath in
            shared.reverse(hostPath: hostPath)
        }
    }()

    // MARK: - Translation

    /// The hook itself. Called on iSH worker threads, on the fakefs hot path.
    /// MUST stay non-blocking — only a hash lookup + a few string ops.
    private func translate(guestPath: String, fsContext: UInt64) -> String? {
        guard fsContext != 0, let sid = sid(for: fsContext) else { return nil }
        return hostPath(forGuest: guestPath, sid: sid)
    }

    /// Resolve a guest path under one of the per-session buckets to its host
    /// URL for the given sid. Returns nil if the path is not under any
    /// per-session bucket (caller should fall back to the static mount table).
    /// Used by Swift call sites that need the host path without going through
    /// iSH (e.g. NSFileCoordinator on attachments).
    func hostURL(forGuest guestPath: String, sid: String) -> URL? {
        guard let path = hostPath(forGuest: guestPath, sid: sid) else { return nil }
        return URL(fileURLWithPath: path)
    }

    private func hostPath(forGuest guestPath: String, sid: String) -> String? {
        for bucket in perSessionBuckets {
            let prefix = bucket.linuxPrefix
            guard guestPath.hasPrefix(prefix) else { continue }
            let prefixEnd = guestPath.index(guestPath.startIndex, offsetBy: prefix.count)
            if prefixEnd != guestPath.endIndex && guestPath[prefixEnd] != "/" {
                continue
            }
            let tail = String(guestPath[prefixEnd...])
            return minisBaseURL
                .appendingPathComponent(sid, isDirectory: true)
                .appendingPathComponent(bucket.hostSubdir, isDirectory: true)
                .path + tail
        }
        return nil
    }

    /// Reverse hook: given a host APFS path under <minisBaseURL>/<sid>/<bucket>,
    /// return the canonical guest path /var/minis/<bucket>/<tail>.
    /// Returns nil if the path doesn't live under any per-session bucket
    /// (caller falls back to the static bind_mount_resolve table).
    private func reverse(hostPath: String) -> String? {
        let basePath = minisBaseURL.path
        // F_GETPATH on iOS may resolve /var → /private/var; normalize that
        // so a single prefix compare suffices.
        var stripped = hostPath
        if hostPath.hasPrefix("/private/var/") && basePath.hasPrefix("/var/") {
            stripped = String(hostPath.dropFirst("/private".count))
        }
        guard stripped.hasPrefix(basePath + "/") else { return nil }
        let rest = stripped.dropFirst(basePath.count + 1)  // "<sid>/<bucket>[/tail]"
        // Split into sid / bucket / tail
        let parts = rest.split(separator: "/", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return nil }
        let sidPart = String(parts[0])
        let bucketName = String(parts[1])
        // Only translate sids we've actually issued a context for. Without this
        // guard, any path that happens to live under <basePath>/<X>/<known-bucket>/
        // would be reverse-translated even when <X> is a stale or unrelated
        // directory — harmless today but masks the cause of bugs.
        lock.lock()
        let known = sidToContext[sidPart] != nil
        lock.unlock()
        guard known else { return nil }
        guard let bucket = perSessionBuckets.first(where: { $0.hostSubdir == bucketName })
        else { return nil }
        let tail = parts.count == 3 ? "/" + parts[2] : ""
        return bucket.linuxPrefix + tail
    }
}
