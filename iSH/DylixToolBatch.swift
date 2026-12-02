//
//  DylixToolBatch.swift
//  DylixApp
//
//  Serial per-session Linux tool install queue — Swift port of Dylix
//  `App/AI/Sandbox/DXLinuxToolBatch.h/.m` (Build255, a5564965).
//
//  - One serial queue per session; leaving the page does NOT stop it
//    (this actor is a singleton, not view-owned).
//  - Items run in order; a failed item records its error and the queue
//    continues with the next item.
//  - Per-item deadline is 1900 s. On timeout the queue stops starting
//    further items ("安装等待超时；当前任务仍可在工具页面查看，
//    未启动后续安装。"); the running install is left alone.
//  - `sdk26` is installed through `DylixSDK26Installer` (G-5 wiring,
//    `iSH/DylixSDK26Installer.swift`): `DylixPinnedResourceStore` download
//    + SHA-256 verify + extract to `SDK26Installed/<sha256>/`. The
//    `installSDK26` closure below remains as an injectable override; when
//    it is nil, `installSDK26Step` falls back to that installer instead of
//    failing with "安装器未接入".
//  - Auto-install (`autoInstallForSession`) mirrors
//    `TFAIISHRuntime.autoInstallForSession`: when the user preference
//    `DylixISHDeveloperToolsAutoload` / `DylixISHReverseToolsAutoload`
//    is on, a missing tier is installed once per session; a failure
//    clears the "seen" mark so the next terminal open retries.
//

import Foundation

actor DylixToolBatch {
    static let shared = DylixToolBatch()

    /// Per-item deadline: 1900 s (Dylix original).
    static let itemDeadline: TimeInterval = 1900
    /// Watch window for the install-complete marker: 600 s.
    static let installWatchTimeout: TimeInterval = 600

    struct JobStatus {
        var running = false
        var items: [String] = []
        var index = 0
        var failed = 0
        var cancelled = false
        var current: String?
        var started = false
        var deadline: Date?
        var error: String?
        var errors: [String] = []
    }

    private struct Job {
        var items: [String]
        var index = 0
        var failed = 0
        var cancelled = false
        var current: String?
        var started = false
        var deadline: Date?
        var error: String?
        var errors: [String] = []
        var task: Task<Void, Never>?
    }

    private var jobs: [String: Job] = [:]
    private var lastResults: [String: JobStatus] = [:]

    /// SDK-26 install step. Injectable override for the SDK lane
    /// (`TMCPrepareSelectedSDK` equivalent); nil means "use the built-in
    /// `DylixSDK26Installer`" — see `installSDK26Step`. Signature: the
    /// closure receives a completion it must call exactly once.
    nonisolated(unsafe) var installSDK26: ((@escaping (Result<Void, Error>) -> Void) -> Void)?

    private init() {}

    // MARK: - Status / pending

    func status(sessionId: String) -> JobStatus {
        guard let job = jobs[sessionId] else { return lastResults[sessionId] ?? JobStatus() }
        return JobStatus(running: true, items: job.items, index: job.index,
                         failed: job.failed, cancelled: job.cancelled,
                         current: job.current, started: job.started,
                         deadline: job.deadline, error: job.error, errors: job.errors)
    }

    /// Try the offline developer kit before its overlapping standalone APKs.
    /// The serial queue refreshes inventory between jobs: successful kit
    /// installs cause supplied packages to be skipped; if the kit fails,
    /// individual APK installs remain as a fallback.
    static func pending(inventory: [String: DylixToolTiers.InventoryRow],
                        sdkInstalled: Bool) -> [String] {
        var ids: [String] = []
        if inventory[DylixToolTiers.developerTools.id]?.installed != true {
            ids.append(DylixToolTiers.developerTools.id)
        }
        for row in DylixToolTiers.packages where inventory[row.id]?.installed != true {
            ids.append(row.id)
        }
        if inventory[DylixToolTiers.reverseTools.id]?.installed != true {
            ids.append(DylixToolTiers.reverseTools.id)
        }
        if !sdkInstalled { ids.append("sdk26") }
        return ids
    }

    /// Mirrors `-[DXLinuxToolBatch start:session:]`. Returns false when
    /// the session id is empty, a batch is already running, the list is
    /// empty, or an identifier is unknown.
    @discardableResult
    func start(_ identifiers: [String], sessionId: String) -> Bool {
        guard !sessionId.isEmpty, jobs[sessionId] == nil, !identifiers.isEmpty else {
            return false
        }
        for key in identifiers {
            guard DylixToolTiers.package(for: key) != nil
                    || DylixToolTiers.archiveTier(for: key) != nil
                    || key == "sdk26"
            else { return false }
        }
        // Deduplicate, order-preserved (NSOrderedSet in the original).
        var seen: [String] = []
        for key in identifiers where !seen.contains(key) { seen.append(key) }
        lastResults.removeValue(forKey: sessionId)
        jobs[sessionId] = Job(items: seen)
        let task = Task { [weak self] in guard let self else { return }; await self.run(sessionId: sessionId) }
        jobs[sessionId]?.task = task
        return true
    }

    /// Mirrors `-[DXLinuxToolBatch cancelPending:]`: stops *later*
    /// items after the current one finishes; never kills a running install.
    func cancelPending(sessionId: String) {
        jobs[sessionId]?.cancelled = true
    }

    // MARK: - Queue machine

    private func run(sessionId: String) async {
        while true {
            guard var job = jobs[sessionId] else { return }
            if job.index >= job.items.count || (job.cancelled && !job.started) {
                finish(sessionId: sessionId)
                return
            }
            let key = job.items[job.index]
            job.current = key
            jobs[sessionId] = job

            if key == "sdk26" {
                if job.started {
                    // sdk26 runs on a background queue in the original;
                    // here the injected installer owns its own threading.
                    // Poll once a second until the job record is cleared
                    // by `advance` — the installer calls back on completion.
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    continue
                }
                job.started = true
                jobs[sessionId] = job
                installSDK26Step(sessionId: sessionId)
                // The callback advances the queue; loop to the poll branch.
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                continue
            }

            // Refresh inventory; wait while another tool operation is active.
            let inventory: [String: DylixToolTiers.InventoryRow]
            do {
                inventory = try await toolInventory(sessionId: sessionId)
            } catch {
                advance(sessionId: sessionId, error: error)
                continue
            }
            let active = inventory.values.contains {
                ["checking", "downloading", "installing", "uninstalling"].contains($0.state)
            }
            if job.started {
                if active {
                    if let deadline = job.deadline, Date() > deadline {
                        jobs[sessionId]?.failed += 1
                        jobs[sessionId]?.error = "安装等待超时；当前任务仍可在工具页面查看，未启动后续安装。"
                        finish(sessionId: sessionId)
                        return
                    }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    continue
                }
                if inventory[key]?.installed == true {
                    advance(sessionId: sessionId, error: nil)
                } else {
                    let message = inventory[key]?.error ?? "工具安装未成功"
                    advance(sessionId: sessionId,
                            error: NSError(domain: "DXLinuxBatch", code: 2,
                                           userInfo: [NSLocalizedDescriptionKey: message]))
                }
                continue
            }
            if job.cancelled {
                finish(sessionId: sessionId)
                return
            }
            if active {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                continue
            }
            if inventory[key]?.installed == true {
                advance(sessionId: sessionId, error: nil)
                continue
            }
            job.started = true
            job.deadline = Date().addingTimeInterval(Self.itemDeadline)
            jobs[sessionId] = job
            do {
                try await install(key, sessionId: sessionId)
                // Install call returned; re-enter the loop so the
                // `started` branch above re-checks inventory (and the
                // deadline) instead of assuming success.
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            } catch {
                advance(sessionId: sessionId, error: error)
            }
        }
    }

    private func finish(sessionId: String) {
        guard let job = jobs.removeValue(forKey: sessionId) else { return }
        lastResults[sessionId] = JobStatus(items: job.items, index: job.index,
                                           failed: job.failed, cancelled: job.cancelled,
                                           error: job.error, errors: job.errors)
    }

    private func advance(sessionId: String, error: Error?) {
        guard var job = jobs[sessionId] else { return }
        if let error {
            job.failed += 1
            let identifier = job.items.indices.contains(job.index) ? job.items[job.index] : "工具"
            let title = DylixToolTiers.package(for: identifier)?.title
                ?? DylixToolTiers.archiveTier(for: identifier)?.title
                ?? (identifier == "sdk26" ? "iOS 26.0 SDK" : identifier)
            let detail = "\(title)（\(identifier)）：\(error.localizedDescription)"
            job.errors.append(detail)
            job.error = job.errors.joined(separator: "\n\n")
        }
        job.index += 1
        job.current = nil
        job.started = false
        job.deadline = nil
        jobs[sessionId] = job
    }

    private func installSDK26Step(sessionId: String) {
        // G-5: injected installer wins; otherwise fall back to the built-in
        // DylixSDK26Installer (pinned-store download + SHA-256 + extract).
        // The step only fails with an explicit error when the installer
        // itself fails — never with "未接入".
        guard let installer = installSDK26 else {
            DylixSDK26Installer.install { [weak self] result in
                Task { [weak self] in
                    guard let self else { return }
                    switch result {
                    case .success: await self.advance(sessionId: sessionId, error: nil)
                    case .failure(let error): await self.advance(sessionId: sessionId, error: error)
                    }
                }
            }
            return
        }
        installer { [weak self] result in
            Task { [weak self] in
                guard let self else { return }
                switch result {
                case .success: await self.advance(sessionId: sessionId, error: nil)
                case .failure(let error): await self.advance(sessionId: sessionId, error: error)
                }
            }
        }
    }

    // MARK: - Inventory (guest probe)

    /// Runs the fixed inventory probe in the guest and maps it onto
    /// `InventoryRow`s. `state` is "installed" bookkeeping only: the
    /// batch itself is the single writer of install operations, so no
    /// row ever reports another writer's active state here.
    func toolInventory(sessionId: String) async throws -> [String: DylixToolTiers.InventoryRow] {
        let result = try await ISHExecutionCoordinator.shared.execute(
            sessionId: sessionId,
            command: DylixToolTiers.inventoryProbeCommand(),
            timeout: 60,
            lineCallback: { _ in }, pidCallback: { _ in })
        let found = DylixToolTiers.parseInventoryProbe(result.output)
        let managed = DylixToolTiers.parseInventoryManaged(result.output)
        var inventory: [String: DylixToolTiers.InventoryRow] = [:]
        for row in DylixToolTiers.packages {
            inventory[row.id] = DylixToolTiers.InventoryRow(
                installed: found[row.id] ?? false,
                managed: managed[row.id] ?? false)
        }
        for tier in DylixToolTiers.archiveTiers {
            inventory[tier.id] = DylixToolTiers.InventoryRow(
                installed: found[tier.id] ?? false)
        }
        return inventory
    }

    /// Uninstall one package or archive tier with Dylix's exact
    /// command (`uninstallTool`). Updates the selection record and
    /// the tier autoload preference on success; a failed tier
    /// uninstall leaves autoload on when the tier is still installed.
    func uninstall(_ identifier: String, sessionId: String) async throws {
        guard let command = DylixToolTiers.uninstallCommand(for: identifier) else {
            throw NSError(domain: "Dylix.ISH", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "工具标识无效"])
        }
        let isPackage = DylixToolTiers.package(for: identifier) != nil
        let result = try await runGuestCommand(command, sessionId: sessionId,
                                               timeout: 300)
        guard result.exitCode == 0 else {
            throw NSError(domain: "DXLinuxBatch", code: 2,
                          userInfo: [NSLocalizedDescriptionKey:
                            "卸载未完成（exit \(result.exitCode)）"])
        }
        if isPackage {
            var selected = UserDefaults.standard.stringArray(
                forKey: DylixToolTiers.selectedPackagesKey) ?? []
            selected.removeAll { $0 == identifier }
            UserDefaults.standard.set(selected, forKey: DylixToolTiers.selectedPackagesKey)
        } else if let preference = DylixToolTiers.autoloadPreference(for: identifier) {
            UserDefaults.standard.set(false, forKey: preference)
            // A failed uninstall that leaves the tier installed must
            // keep autoload on; re-check before leaving it off.
            let inventory = try? await toolInventory(sessionId: sessionId)
            if inventory?[identifier]?.installed == true {
                UserDefaults.standard.set(true, forKey: preference)
            }
        }
    }

    // MARK: - Install steps

    private func runGuestCommand(_ command: String, sessionId: String,
                                 timeout: TimeInterval) async throws -> ISHCommandResult {
        try await ISHExecutionCoordinator.shared.execute(
            sessionId: sessionId, command: command, timeout: timeout,
            lineCallback: { _ in }, pidCallback: { _ in })
    }

    private func install(_ key: String, sessionId: String) async throws {
        if DylixToolTiers.package(for: key) != nil {
            guard let command = DylixToolTiers.installCommand(for: key) else {
                throw NSError(domain: "DXLinuxBatch", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "工具标识无效"])
            }
            let result = try await runGuestCommand(command, sessionId: sessionId,
                                                   timeout: Self.installWatchTimeout)
            guard result.exitCode == 0 else {
                let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                let detail = output.isEmpty ? "" : "：" + String(output.suffix(600))
                throw NSError(domain: "DXLinuxBatch", code: 2,
                              userInfo: [NSLocalizedDescriptionKey:
                                "工具安装未成功（exit \(result.exitCode)）\(detail)"])
            }
            // Record the selection (DylixISHSelectedPackages) so a
            // later session auto-installs it again.
            var selected = UserDefaults.standard.stringArray(
                forKey: DylixToolTiers.selectedPackagesKey) ?? []
            if !selected.contains(key) {
                selected.append(key)
                UserDefaults.standard.set(selected, forKey: DylixToolTiers.selectedPackagesKey)
            }
            return
        }
        if key == "developer-tools" {
            try await installArchiveTier(DylixToolTiers.developerTools, sessionId: sessionId)
            return
        }
        if key == "reverse-tools" {
            try await installArchiveTier(DylixToolTiers.reverseTools, sessionId: sessionId)
            return
        }
        throw NSError(domain: "DXLinuxBatch", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "工具标识无效"])
    }

    /// Mirrors `installDeveloperToolsArchive:` /
    /// `installReverseToolsArchive:`: verify the pinned tar (SHA-256
    /// against the bundle manifest), refuse the developer kit unless
    /// the rootfs marker is the 3.21 SHA, import the tar into the
    /// guest, run the fixed install command, and require exit 0 plus
    /// the installed marker in the output.
    private func installArchiveTier(_ tier: DylixToolTiers.ArchiveTier,
                                    sessionId: String) async throws {
        let archivePath = try await DylixPinnedResourceStore.shared.fetch(tier.id) { _ in }
        guard DylixRootCatalog.sha256Hex(ofFileAtPath: archivePath) == tier.sha256 else {
            throw NSError(domain: "Dylix.ISH", code: 1,
                          userInfo: [NSLocalizedDescriptionKey:
                            tier.id == "developer-tools"
                            ? "离线开发工具包缺失或校验失败，请重新安装完整版本"
                            : "离线逆向工具包缺失或哈希不符"])
        }
        if tier.id == "developer-tools" {
            let marker = RootfsManager.shared.rootfsMarkerSHA()
            if let marker, marker != DylixRootCatalog.rootfsSHA321 {
                throw NSError(domain: "Dylix.ISH", code: 1,
                              userInfo: [NSLocalizedDescriptionKey:
                                "离线开发包仅适配 Alpine 3.21；当前版本请在终端通过官方签名 apk 源安装 python3 py3-pip nodejs npm git 等工具，或恢复 3.21 快照。"])
            }
        }
        let guestPath = try DylixProjectImport.importFileIntoGuest(
            hostURL: URL(fileURLWithPath: archivePath),
            name: tier.id + ".tar",
            sessionId: sessionId)
        let command = tier.id == "developer-tools"
            ? DylixToolTiers.developerInstallCommand(archiveGuestPath: guestPath)
            : DylixToolTiers.reverseInstallCommand(archiveGuestPath: guestPath)
        let result = try await runGuestCommand(command, sessionId: sessionId,
                                               timeout: Self.installWatchTimeout)
        guard result.exitCode == 0 else {
            let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = output.isEmpty ? "（命令没有输出）" : "\n\(String(output.suffix(2400)))"
            throw NSError(domain: "DXLinuxBatch", code: 2,
                          userInfo: [NSLocalizedDescriptionKey:
                            "\(tier.title)安装命令失败（exit \(result.exitCode)）。\(detail)"])
        }

        // Do not use a streamed terminal marker as the source of truth: the
        // execution bridge may trim/capture output differently from the guest.
        // Probe the same inventory shown in the tools UI after a successful
        // exit, so a completed install is not reported as failed just because
        // its final printf was not included in the captured output.
        do {
            let inventory = try await toolInventory(sessionId: sessionId)
            guard inventory[tier.id]?.installed == true else {
                let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                let detail = output.isEmpty ? "（安装命令退出码为 0，但没有可用的安装输出）" : String(output.suffix(1800))
                throw NSError(domain: "DXLinuxBatch", code: 3,
                              userInfo: [NSLocalizedDescriptionKey:
                                "\(tier.title)安装命令已结束，但安装完整性检查未通过；请查看套件中的具体工具状态。\n\(detail)"])
            }
        } catch let error as NSError where error.domain == "DXLinuxBatch" {
            throw error
        } catch {
            let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            throw NSError(domain: "DXLinuxBatch", code: 4,
                          userInfo: [NSLocalizedDescriptionKey:
                            "\(tier.title)安装命令已结束，但无法读取安装状态：\(error.localizedDescription)。命令输出：\(String(output.suffix(1600)))"])
        }
    }

    // MARK: - Auto-install (TFAIISHRuntime.autoInstallForSession)

    private var autoInstalledSessions: Set<String> = []

    /// Called when a terminal opens. Installs at most one missing tier
    /// per call (Dylix returns after starting the first); preferences
    /// are `DylixISHDeveloperToolsAutoload` /
    /// `DylixISHReverseToolsAutoload`. A failed auto-install clears the
    /// seen mark so the next terminal open retries. When no tier is
    /// missing, selected packages (`DylixISHSelectedPackages`) are
    /// installed one at a time (`autoInstallPackages`).
    func autoInstallForSession(_ sessionId: String) async {
        let key = DylixRootCatalog.sessionKey(for: sessionId)
        guard !autoInstalledSessions.contains(key) else { return }
        let inventory: [String: DylixToolTiers.InventoryRow]
        do {
            inventory = try await toolInventory(sessionId: sessionId)
        } catch {
            return
        }
        for tier in DylixToolTiers.archiveTiers {
            let preference = tier.id == "developer-tools"
                ? "DylixISHDeveloperToolsAutoload" : "DylixISHReverseToolsAutoload"
            guard UserDefaults.standard.bool(forKey: preference),
                  inventory[tier.id]?.installed != true
            else { continue }
            autoInstalledSessions.insert(key)
            do {
                try await install(tier.id, sessionId: sessionId)
            } catch {
                autoInstalledSessions.remove(key)
            }
            return
        }
        await autoInstallPackages(sessionId: sessionId, inventory: inventory)
    }

    /// One APK transaction at a time; never install all selected
    /// packages together. Starts at most one install; the batch queue
    /// serialises the rest on the next terminal open.
    private func autoInstallPackages(sessionId: String,
                                     inventory: [String: DylixToolTiers.InventoryRow]) async {
        let selected = UserDefaults.standard.stringArray(
            forKey: DylixToolTiers.selectedPackagesKey) ?? []
        for identifier in selected {
            guard DylixToolTiers.package(for: identifier) != nil,
                  inventory[identifier]?.installed != true
            else { continue }
            guard jobs[sessionId] == nil else { return }
            _ = start([identifier], sessionId: sessionId)
            return
        }
    }
}
