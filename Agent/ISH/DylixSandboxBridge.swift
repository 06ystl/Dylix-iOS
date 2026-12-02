//
//  DylixSandboxBridge.swift
//  DylixApp
//
//  v2.1 unified terminal — the @objc bridge between the ObjC surfaces
//  (the TFAIISHRuntime façade, DXRemoteWorkspace) and the Swift sandbox
//  core (DylixSandboxCore / DylixSandboxOps / DylixPTYSessionTable).
//  Errors cross as NSError domain "Dylix.ISH" code 1 — the retired
//  runtime's ISHError shape — with the core's Chinese message verbatim.
//  Completions are delivered on the main queue, like the retired
//  runtime's Main() completions.
//

import Foundation

@objc(DylixSandboxBridge)
final class DylixSandboxBridge: NSObject {

    private static func ishError(_ error: Error) -> NSError {
        let message = (error as? DylixSandboxError)?.errorDescription
            ?? error.localizedDescription
        return NSError(domain: "Dylix.ISH", code: 1,
                       userInfo: [NSLocalizedDescriptionKey: message])
    }

    private static func finish(_ completion: @escaping (NSDictionary?, NSError?) -> Void,
                               _ result: Result<[String: Any], DylixSandboxError>) {
        DispatchQueue.main.async {
            switch result {
            case .success(let value): completion(value as NSDictionary, nil)
            case .failure(let error): completion(nil, ishError(error))
            }
        }
    }

    /// One-time wiring: PTY table as the Remote terminal executor + the
    /// table's external running-count hook. Idempotent.
    @objc static func wireUp() {
        DylixPTYSessionTable.wireRemoteExecutor()
        DylixSandboxCore.installTableHook()
    }

    // MARK: - Availability / session bookkeeping

    @objc static func available() -> Bool { DylixSandboxCore.available }

    @objc static func prepareSession(_ session: String,
                                     completion: @escaping (NSError?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try DylixSandboxCore.ensureGuestReady()
                DispatchQueue.main.async { completion(nil) }
            } catch {
                DispatchQueue.main.async { completion(ishError(error)) }
            }
        }
    }

    @objc static func configureProject(_ root: String?, session: String) {
        DylixSandboxCore.configureProject(sessionId: session, projectRoot: root)
    }

    @objc static func configureSessionTitle(_ title: String?, session: String) {
        DylixSandboxCore.configureSessionTitle(sessionId: session, title: title)
    }

    @objc static func terminalContext(_ session: String, process: String?,
                                      completion: @escaping (NSDictionary) -> Void) {
        let context = DylixSandboxCore.terminalContext(sessionId: session, processId: process)
        DispatchQueue.main.async { completion(context as NSDictionary) }
    }

    @objc static func status(_ session: String) -> NSDictionary {
        DylixSandboxCore.status(sessionId: session) as NSDictionary
    }

    @objc static func cancelCommands(_ session: String) {
        DylixSandboxCore.cancelCommands(sessionId: session)
    }

    // MARK: - Execute / processes

    @objc static func execute(_ command: String, session: String,
                              timeout: TimeInterval,
                              output: ((NSData) -> Void)?,
                              completion: @escaping (NSDictionary?, NSError?) -> Void) {
        Task {
            let result = await DylixSandboxCore.execute(
                sessionId: session, command: command, timeout: timeout,
                output: output.map { callback in { data in callback(data as NSData) } })
            finish(completion, result)
        }
    }

    @objc static func processes(_ session: String) -> NSArray {
        DylixPTYSessionTable.shared.listProcesses(sessionId: session) as NSArray
    }

    @objc static func performProcess(_ operation: String, arguments: NSDictionary,
                                     session: String,
                                     completion: @escaping (NSDictionary?, NSError?) -> Void) {
        Task {
            let result = await DylixSandboxOps.performProcess(
                sessionId: session, operation: operation,
                arguments: arguments as? [String: Any] ?? [:])
            finish(completion, result)
        }
    }

    // MARK: - Preview

    @objc static func preview(_ process: String, port: Int, path: String,
                              session: String,
                              completion: @escaping (NSDictionary?, NSError?) -> Void) {
        let result = DylixSandboxOps.preview(sessionId: session, processId: process,
                                             port: port, path: path)
        finish(completion, result)
    }

    @objc static func ownsPreviewURL(_ url: URL, process: String, session: String) -> Bool {
        DylixSandboxOps.ownsPreviewURL(url, processId: process, sessionId: session)
    }

    // MARK: - Files / import / export

    @objc static func fileOperation(_ operation: String, path: String,
                                    arguments: NSDictionary, session: String,
                                    completion: @escaping (NSDictionary?, NSError?) -> Void) {
        Task {
            let result = await DylixSandboxOps.fileOperation(
                sessionId: session, operation: operation, path: path,
                arguments: arguments as? [String: Any] ?? [:])
            finish(completion, result)
        }
    }

    @objc static func importFile(_ file: URL, name: String, session: String,
                                 completion: @escaping (NSDictionary?, NSError?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = DylixSandboxCore.importFile(sessionId: session,
                                                     fileURL: file, name: name)
            finish(completion, result)
        }
    }

    @objc static func exportFile(_ path: String, session: String,
                                 completion: @escaping (NSDictionary?, NSError?) -> Void) {
        Task {
            let result = await DylixSandboxCore.exportFile(sessionId: session, path: path)
            finish(completion, result)
        }
    }

    @objc static func importProjectCopy(_ root: String, session: String,
                                        completion: @escaping (NSDictionary?, NSError?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = DylixSandboxCore.importProjectCopy(sessionId: session,
                                                            projectRoot: root)
            finish(completion, result)
        }
    }

    // MARK: - Analysis / installs / inventory

    @objc static func analyzeBinaryFile(_ file: URL, arguments: NSDictionary,
                                        session: String,
                                        completion: @escaping (NSDictionary?, NSError?) -> Void) {
        Task {
            let result = await DylixSandboxOps.analyze(
                sessionId: session, fileURL: file,
                arguments: arguments as? [String: Any] ?? [:])
            finish(completion, result)
        }
    }

    @objc static func installPackage(_ identifier: String, session: String,
                                     completion: @escaping (NSDictionary?, NSError?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = DylixSandboxOps.installPackage(sessionId: session,
                                                        identifier: identifier)
            finish(completion, result)
        }
    }

    @objc static func installDeveloperTools(_ session: String,
                                            completion: @escaping (NSDictionary?, NSError?) -> Void) {
        Task {
            let result = await DylixSandboxOps.installArchiveTier(
                sessionId: session, tierId: "developer-tools")
            finish(completion, result)
        }
    }

    @objc static func installReverseTools(_ session: String,
                                          completion: @escaping (NSDictionary?, NSError?) -> Void) {
        Task {
            let result = await DylixSandboxOps.installArchiveTier(
                sessionId: session, tierId: "reverse-tools")
            finish(completion, result)
        }
    }

    @objc static func uninstallTool(_ identifier: String, session: String,
                                    completion: @escaping (NSDictionary?, NSError?) -> Void) {
        Task {
            let result = await DylixSandboxOps.uninstallTool(sessionId: session,
                                                             identifier: identifier)
            finish(completion, result)
        }
    }

    /// Bridge-level inventory rows (installed/managed/state/process_id);
    /// the façade adds the ObjC DXResourceStore cached/download fields.
    @objc static func toolInventory(_ session: String,
                                    completion: @escaping (NSDictionary) -> Void) {
        Task {
            let rows = await DylixSandboxOps.toolInventory(sessionId: session)
            DispatchQueue.main.async { completion(rows as NSDictionary) }
        }
    }

    // MARK: - Stdio (MCP local transport)

    @objc static func openStdio(_ executable: String, arguments: [String],
                                environment: [String: String], session: String,
                                completion: @escaping (NSString?, NSError?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try DylixSandboxCore.ensureGuestReady()
                let handle = try DylixPTYSessionTable.shared.openStdio(
                    sessionId: session, executable: executable,
                    arguments: arguments, environment: environment)
                DispatchQueue.main.async { completion(handle as NSString, nil) }
            } catch {
                DispatchQueue.main.async { completion(nil, ishError(error)) }
            }
        }
    }

    @objc static func stdio(_ identifier: String, input: NSData?, session: String,
                            completion: @escaping (NSDictionary?, NSError?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let result = try DylixPTYSessionTable.shared.stdio(
                    sessionId: session, handle: identifier,
                    input: input as Data?)
                DispatchQueue.main.async { completion(result as NSDictionary, nil) }
            } catch {
                DispatchQueue.main.async { completion(nil, ishError(error)) }
            }
        }
    }

    @objc static func isStdioRunning(_ identifier: String, session: String) -> Bool {
        DylixPTYSessionTable.shared.isStdioRunning(sessionId: session, handle: identifier)
    }

    @objc static func closeStdio(_ identifier: String, session: String) {
        DylixPTYSessionTable.shared.closeStdio(sessionId: session, handle: identifier)
    }

    // MARK: - Remote terminal (R group)

    /// DXRemoteWorkspace's terminal_* execution endpoint: the Swift
    /// DylixISHRemote grant/epoch/lease layer, with the PTY session
    /// table wired as its executor. Errors cross with the Swift error's
    /// own localized description (the auth layer's Chinese texts).
    @objc static func remotePerform(_ operation: String, arguments: NSDictionary,
                                    session: String, device: String,
                                    completion: @escaping (NSDictionary?, NSError?) -> Void) {
        wireUp()
        Task {
            do {
                let result = try await DylixISHRemote.perform(
                    operation: operation,
                    arguments: arguments as? [String: Any] ?? [:],
                    sessionId: session, device: device)
                DispatchQueue.main.async { completion(result as NSDictionary, nil) }
            } catch {
                let nsError = NSError(
                    domain: "Dylix.Remote.Terminal", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: error.localizedDescription])
                DispatchQueue.main.async { completion(nil, nsError) }
            }
        }
    }

    @objc static func remoteRevokeDevice(_ device: String?) {
        wireUp()
        DylixISHRemote.revokeDevice(device)
    }

    /// Phone-side grant toggle for a session (the Remote settings /
    /// terminal menu surface): DylixISHRemote.setAllowed has no other
    /// caller in the merged tree — the deleted terminal page used to
    /// host this switch.
    @objc static func remoteAllowed(_ session: String) -> Bool {
        DylixISHRemote.allowed(sessionId: session)
    }

    @objc static func setRemoteAllowed(_ allowed: Bool, session: String) {
        DylixISHRemote.setAllowed(allowed, sessionId: session)
    }
}
