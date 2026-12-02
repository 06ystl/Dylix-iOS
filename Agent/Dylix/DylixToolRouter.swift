import Foundation

// MARK: - Dylix Tool Router
//
// 把 Dylix 的 73 个工具分发到 DylixCore / DylixFeatures 的 ObjC 实现。
// 只调接口，不直接碰实现：本文件只依赖 DylixToolBackend 协议；
// 具体的 ObjC 调用在 DylixObjCToolBackend.swift（对着真实接口写的适配器，
// 见该文件头部的编译依赖说明）。
//
// 分发映射（逐项核对自 AIRuntime.m runCall:，行号见 lane-2 报告 §3）：
//   TFAIToolbox prepare/execute   list_files/read_file/search_text/
//     list_symbols/read_project_config/propose_*/apply_approved_patch/
//     create_directory/create_file/request_delete/prepare_project/git_*/
//     download_file/extract_archive/list_builds/read_diagnostics/
//     list_artifacts/clean_builds/cancel_build/build_project
//   TFAIISHRuntime                sandbox_execute/import/export/process_*/
//     files/preview/browser/install_tools/reverse
//   TFAIWebTools                  web_read/web_search/github_query
//   TFAIReadOnlyBrowser           web_browse
//   TFAIAgentContext              agent_memory_append/read, agent_skill_read
//   TFAIBuildQueue                agent_build_tasks
//   TFAIToolRemoteStatus()        remote_workspace_status
//   DXFlexBridge                  flex_current_context/live_read/
//     sensitive_read/control
//   TFAIToolIsolation             target_app_metadata/own_plugin_logs
//   TFAIDevelopmentGuide          read_development_guide
//   TFAIContextProjection         read_context
//   TFAIActionExecute/Validate    app_action
//   TFAIAppState/Apply/Validate   read_app_state/set_app_settings
//   TFAIBinaryExecute             binary_inspect（+ obfuscation_scan 改写）
//   TFAIClassDumpExecute/Read     classdump_export/headers
//   TFAIReadAttachmentReferences  read_attachment
//   项目桥 bridge 回调             list/create/clone/select_project
//   TFAISubtasks                  subtask_task（见 DylixSubtasks.swift）
//   TFAILoadTools                 search_tools（见 DylixLazyTools.swift，
//                                 不进 backend）
//
// 审批（TFAIToolRegistry.m Declarations() 的 approvalPolicy，Build255 的
// 放宽语义：sandbox 系从 every_call 改为 existing——搬新值，不要抄旧值）：
//   none       直接执行。
//   existing   会话持有对应授权时直接执行，否则走一次用户确认。
//   every_call 每次都要用户确认（agent_memory_append、flex_sensitive_read、
//              flex_control、target_app_metadata、own_plugin_logs）。
// Dylix 没有 Dylix 的原生审批卡片；确认走已有的 user_ask confirm
// 流程（见 ConcurrentTools.swift 里的 Dylix 分发分支）：router 返回
// .needsApproval，hook 用 user_ask confirm 问用户，确认后以 approved=true
// 重新调 route。user_ask 未暴露时，hook 直接把审批请求当作工具错误返回，
// 让模型用文字向用户确认——不静默放行。
//   授权（grants）来自 ObjC 侧 TFAIRuntimePolicy（project-full 预设、
//   allowsSessionTerminalAutomation），由 backend 适配器在会话开始时读出，
//   存在 DylixSessionGrants 里。拿不到授权信息时默认“无授权”，即
//   existing 工具也要确认——安全方向，不反向放宽。

// MARK: - Approval policy (registry Declarations, Build255 values)

enum DylixApprovalPolicy: String {
    case none
    case existing
    case everyCall = "every_call"
}

/// 会话级授权。由 backend 适配器从 ObjC TFAIRuntimePolicy 读出；
/// 默认全 NO（无授权 → existing 工具走确认）。
struct DylixSessionGrants {
    /// policy allowsSessionTerminalAutomation：会话终端自动化已授权。
    /// 覆盖 sandbox_execute / sandbox_process_* / sandbox_files /
    /// sandbox_preview / sandbox_install_tools / sandbox_reverse。
    var terminalAutomation: Bool = false
    /// project-full 预设：会话级项目完全授权。覆盖项目桥写工具与
    /// sandbox_import_attachment / sandbox_export_file。
    var projectFull: Bool = false
    /// FLEX 临时授权（flex_sensitive_read 的临时 grant）。只影响
    /// flex_sensitive_read 的 existing 部分——注意该工具本身是
    /// every_call，临时授权不免除逐次确认，这里只记录供 backend 参考。
    var flexTemporaryGrant: Bool = false
}

enum DylixToolRouter {
    static func approvalPolicy(for name: String) -> DylixApprovalPolicy {
        switch name {
        case "agent_memory_append", "flex_sensitive_read", "flex_control",
             "target_app_metadata", "own_plugin_logs":
            return .everyCall
        case "set_app_settings", "app_action",
             "create_project", "clone_project", "select_project",
             "apply_approved_patch", "create_directory", "create_file",
             "request_delete", "prepare_project", "git_stage",
             "git_save_version", "git_download_updates", "git_upload",
             "download_file", "extract_archive",
             "clean_builds", "cancel_build", "build_project",
             "sandbox_install_tools", "sandbox_process_start",
             "sandbox_process_write", "sandbox_process_resize",
             "sandbox_process_stop", "sandbox_reverse", "sandbox_browser",
             "sandbox_execute", "sandbox_import_attachment",
             "sandbox_export_file", "subtask_task", "web_browse":
            return .existing
        default:
            return .none
        }
    }

    /// existing 工具在当前授权下是否可直接执行。
    static func existingGranted(name: String, grants: DylixSessionGrants) -> Bool {
        if name.hasPrefix("sandbox_") {
            if name == "sandbox_import_attachment" || name == "sandbox_export_file" {
                return grants.projectFull || grants.terminalAutomation
            }
            return grants.terminalAutomation || grants.projectFull
        }
        switch name {
        case "web_browse":
            // web_browse 的 existing 是“网页交互确认”，不由终端授权覆盖。
            return false
        case "subtask_task":
            return false
        default:
            // 项目桥写工具与设置类：只有 project-full 预设才免确认。
            return grants.projectFull
        }
    }

    static func isDylixTool(_ name: String) -> Bool {
        DylixToolDefinitions.all.contains(where: { $0.name == name })
    }

    /// 工具族（只用于分发，不用于审批）。
    enum Family {
        case toolbox, sandbox, webTools, webBrowse, memory, skill, binary,
             classDump, flex, isolation, appControls, appAction,
             developmentGuide, contextRead, attachment, projectBridge,
             buildTasks, remoteStatus, subtask, searchTools, unknown
    }

    static func family(of name: String) -> Family {
        switch name {
        case "list_files", "read_file", "search_text", "list_symbols",
             "read_project_config", "git_status", "git_diff", "git_history",
             "propose_patch", "propose_config_change", "propose_build_settings",
             "apply_approved_patch", "create_directory", "create_file",
             "request_delete", "prepare_project", "git_stage",
             "git_save_version", "git_download_updates", "git_upload",
             "download_file", "extract_archive", "list_builds",
             "read_diagnostics", "list_artifacts", "clean_builds",
             "cancel_build", "build_project":
            return .toolbox
        case "sandbox_execute", "sandbox_import_attachment", "sandbox_export_file",
             "sandbox_process_start", "sandbox_process_list", "sandbox_process_read",
             "sandbox_process_write", "sandbox_process_resize", "sandbox_process_stop",
             "sandbox_install_tools", "sandbox_reverse", "sandbox_files",
             "sandbox_preview", "sandbox_browser":
            return .sandbox
        case "web_read", "web_search", "github_query":
            return .webTools
        case "web_browse":
            return .webBrowse
        case "agent_memory_append", "agent_memory_read":
            return .memory
        case "agent_skill_read":
            return .skill
        case "binary_inspect", "binary_obfuscation_scan":
            return .binary
        case "classdump_export", "classdump_headers":
            return .classDump
        case "flex_current_context", "flex_live_read", "flex_sensitive_read", "flex_control":
            return .flex
        case "target_app_metadata", "own_plugin_logs":
            return .isolation
        case "read_app_state", "set_app_settings":
            return .appControls
        case "app_action":
            return .appAction
        case "read_development_guide":
            return .developmentGuide
        case "read_context":
            return .contextRead
        case "read_attachment":
            return .attachment
        case "list_projects", "create_project", "clone_project", "select_project":
            return .projectBridge
        case "agent_build_tasks":
            return .buildTasks
        case "remote_workspace_status":
            return .remoteStatus
        case "subtask_task":
            return .subtask
        case "search_tools":
            return .searchTools
        default:
            return .unknown
        }
    }

    // MARK: - Argument coercion

    /// AgentToolParam 没有 number/object 类型：小数与 JSON 对象在 schema
    /// 里以 string 承载，这里在交给 ObjC 前还原。
    ///   小数 → NSNumber(double)：flex 的 x/y/end_x/end_y/duration/value/
    ///     pages/alpha/start_radius/end_radius/radius/angle、
    ///     sandbox_process_read.wait_seconds。
    ///   JSON 对象 → NSDictionary：propose_config_change.config、
    ///     set_app_settings.changes、app_action.changes。
    ///   还原失败 → 原样返回字符串，让 ObjC 侧校验报错（不静默丢参数）。
    static func coerceArguments(name: String, args: [String: Any]) -> [String: Any] {
        var out = args
        let numericParams: [String: Set<String>] = [
            "flex_control": ["x", "y", "end_x", "end_y", "duration", "value", "pages",
                             "alpha", "start_radius", "end_radius", "radius", "angle"],
            "flex_live_read": ["x", "y"],
            "sandbox_process_read": ["wait_seconds"],
        ]
        if let numeric = numericParams[name] {
            for key in numeric {
                if let text = out[key] as? String, let value = Double(text) {
                    out[key] = NSNumber(value: value)
                }
            }
        }
        let objectParams: [String: Set<String>] = [
            "propose_config_change": ["config"],
            "set_app_settings": ["changes"],
            "app_action": ["changes"],
        ]
        if let objects = objectParams[name] {
            for key in objects {
                if let text = out[key] as? String,
                   let data = text.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: data),
                   let dict = obj as? [String: Any] {
                    out[key] = dict
                }
            }
        }
        return out
    }

    /// 历史上下文占位符检查（AIRuntime.m:305，
    /// TFAIContextProjection.containsPlaceholder）。参数里出现
    /// [DYLIX_CONTEXT_OFFLOADED] 占位符必须先用 read_context 取回原文，
    /// 不能把占位符当源码/参数执行。
    static func containsContextPlaceholder(_ value: Any) -> Bool {
        if let text = value as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("[DYLIX_CONTEXT_OFFLOADED]") { return true }
            return text.contains("[DYLIX_CONTEXT_OFFLOADED] bytes=")
        }
        if let dict = value as? [String: Any] {
            return dict.values.contains(where: { containsContextPlaceholder($0) })
        }
        if let array = value as? [Any] {
            return array.contains(where: { containsContextPlaceholder($0) })
        }
        return false
    }
}

// MARK: - Call context & outcome

/// 一次 Dylix 工具调用的上下文。由 ConcurrentTools 的 Dylix 分发分支填写。
struct DylixToolCallContext {
    var projectRoot: String
    var projectID: String
    var sessionID: String
    /// 子任务内调用（isChild）。subtask_task 在子任务内直接拒绝（深度上限 1）。
    var isChild: Bool = false
    var childKind: String? = nil
    var grants: DylixSessionGrants = DylixSessionGrants()
    /// read_context 需要的历史消息（role/content/tool_calls/tool_call_id）。
    /// 由 hook 在调用前从当前会话消息里拼出；不需要时传空数组。
    var historyMessages: [[String: Any]] = []
    /// 本轮已执行过的调用 ID（防重放，AIRuntime.m completedCalls）。
    /// router 实例按会话持有，见 DylixToolRouterState。
    var callID: String = ""
}

/// 路由结果。needsApproval 由 hook 用 user_ask confirm 向用户确认，
/// 确认后以 approved=true + 同一 planJSON 重新调 route。
enum DylixToolOutcome {
    case result(String)
    case needsApproval(summary: String, planJSON: String?)
    case error(String)

    var jsonString: String {
        switch self {
        case .result(let text): return text
        case .error(let message):
            return "{\"error\": \((message as NSString).description.debugDescription)}"
        case .needsApproval(let summary, _):
            return "{\"error\": \"Approval required: \(summary)\"}"
        }
    }
}

/// 每会话的路由状态：防重放集合 + 懒加载状态。由 hook 按 sessionID 持有。
final class DylixToolRouterState {
    let lazy = DylixLazyToolState()
    private var completedCallIDs: Set<String> = []

    func alreadyCompleted(_ callID: String) -> Bool {
        completedCallIDs.contains(callID)
    }

    func markCompleted(_ callID: String) {
        if !callID.isEmpty { completedCallIDs.insert(callID) }
    }
}

// MARK: - Backend protocol (the seam to ObjC)

/// ObjC 实现侧的接口。每个方法对应一个已核实的 ObjC 入口（见文件头
/// 的分发映射与 DylixObjCToolBackend.swift 的逐项注释）。
/// 返回值统一为 JSON 字符串（与 AIRuntime.m recordCall: 的序列化口径
/// 一致：结果字典 → JSON 文本；错误抛 NSError → router 转成 error 结果）。
/// approved：本轮调用是否已获用户确认。backend 只在 approved 为真时
/// 执行写操作；为假时对需要审批的工具只做 prepare（toolbox）或直接
/// 返回“需要确认”（其余族），不产生副作用。
protocol DylixToolBackend: AnyObject {
    /// 项目桥工具族（TFAIToolbox prepare → execute）。
    /// approvedPlanJSON：上一轮 prepare 返回的 plan（hook 在用户确认后
    /// 回传）；为 nil 时 backend 先 prepare，plan 需要审批则不执行。
    func executeToolbox(name: String, arguments: [String: Any],
                        projectRoot: String, projectID: String, sessionID: String,
                        approved: Bool, approvedPlanJSON: String?) async throws -> DylixToolOutcome
    /// 沙箱工具族（TFAIISHRuntime）。
    func executeSandbox(name: String, arguments: [String: Any],
                        sessionID: String, approved: Bool) async throws -> DylixToolOutcome
    /// 网页静态工具（TFAIWebTools execute:arguments:error:）。
    func executeWebTools(name: String, arguments: [String: Any]) async throws -> String
    /// 只读浏览器（TFAIReadOnlyBrowser perform:completion:）。
    func executeWebBrowse(arguments: [String: Any], sessionID: String,
                          approved: Bool) async throws -> DylixToolOutcome
    /// 记忆（TFAIAgentContext memoryResult / appendDaily）。
    func executeMemory(name: String, arguments: [String: Any],
                       projectRoot: String, approved: Bool) async throws -> DylixToolOutcome
    /// skill 正文（TFAIAgentContext readSkill:root:error:）。
    func executeSkillRead(arguments: [String: Any], projectRoot: String) async throws -> String
    /// 二进制检查（TFAIBinaryExecute）。binary_obfuscation_scan 由 router
    /// 改写成 binary_inspect + action=obfuscation_scan 后再进这里。
    func executeBinary(name: String, arguments: [String: Any]) async throws -> String
    /// class-dump（TFAIClassDumpExecute / TFAIClassDumpRead）。
    func executeClassDump(name: String, arguments: [String: Any]) async throws -> String
    /// FLEX（DXFlexBridge contextForSession / enqueueForSession）。
    func executeFlex(name: String, arguments: [String: Any],
                     sessionID: String, approved: Bool) async throws -> DylixToolOutcome
    /// 隔离只读查询（TFAIToolIsolation prepare/execute，逐次前台确认）。
    func executeIsolation(name: String, arguments: [String: Any],
                          approved: Bool) async throws -> DylixToolOutcome
    /// 应用状态/设置（TFAIAppState / TFAIApplyAppSettings）。
    func executeAppControls(name: String, arguments: [String: Any],
                            approved: Bool) async throws -> DylixToolOutcome
    /// 应用操作（TFAIActionExecute）。
    func executeAppAction(arguments: [String: Any], projectRoot: String,
                          projectID: String, sessionID: String,
                          approved: Bool) async throws -> DylixToolOutcome
    /// 内置开发指南（TFAIDevelopmentGuide）。
    func executeDevelopmentGuide(arguments: [String: Any]) throws -> String
    /// 历史上下文读取（TFAIContextProjection read:messages:error:）。
    func executeContextRead(arguments: [String: Any],
                            historyMessages: [[String: Any]]) throws -> String
    /// 附件读取（TFAIReadAttachmentReferences）。
    func executeAttachment(arguments: [String: Any]) async throws -> String
    /// 项目管理（bridge 回调：list/create/clone/select_project）。
    func executeProjectBridge(name: String, arguments: [String: Any],
                              approved: Bool) async throws -> DylixToolOutcome
    /// 构建队列只读（TFAIBuildQueue.shared.tasks）。
    func executeBuildTasks(projectRoot: String) throws -> String
    /// 远程工作台状态（TFAIToolRemoteStatus()）。
    func executeRemoteStatus() throws -> String
    /// 当前会话授权（从 TFAIRuntimePolicy 读出，见 DylixSessionGrants）。
    func sessionGrants() -> DylixSessionGrants
}

// MARK: - Router entry

extension DylixToolRouter {
    /// 路由一次 Dylix 工具调用。
    ///
    /// 顺序 = AIRuntime.m runCall: 的分发顺序（先特殊分支，后通用 tail）：
    ///   1. 防重放（completedCalls）。
    ///   2. search_tools → 懒加载层，不进 backend。
    ///   3. binary_obfuscation_scan → 改写成 binary_inspect。
    ///   4. 上下文占位符检查。
    ///   5. subtask_task → DylixSubtasks（深度上限 1：子任务内拒绝）。
    ///   6. 审批门：none 直接执行；existing 按 grants；every_call 一律确认。
    ///      未确认 → .needsApproval（hook 用 user_ask confirm 问用户）。
    ///   7. 按族分发到 backend。
    static func route(
        name: String,
        arguments: [String: Any],
        context: DylixToolCallContext,
        state: DylixToolRouterState,
        backend: DylixToolBackend,
        availableDefinitions: [AgentToolDefinition],
        approved: Bool = false,
        approvedPlanJSON: String? = nil
    ) async -> DylixToolOutcome {
        // 1. 防重放。
        if !context.callID.isEmpty && state.alreadyCompleted(context.callID) {
            return .error("该调用 ID 已执行；为避免重复操作，本次不重放。")
        }
        // 2. search_tools：懒加载元工具，不进 backend。
        if name == "search_tools" {
            let (result, error) = state.lazy.load(args: arguments, available: availableDefinitions)
            if let error = error { return .error(error) }
            state.markCompleted(context.callID)
            return .result(jsonString(of: result))
        }
        // 3. binary_obfuscation_scan 改写（AIRuntime.m:304）。
        var name = name
        var arguments = coerceArguments(name: name, args: arguments)
        if name == "binary_obfuscation_scan" {
            name = "binary_inspect"
            arguments["action"] = "obfuscation_scan"
        }
        // 4. 上下文占位符检查。
        if containsContextPlaceholder(arguments) {
            return .error("工具参数含有历史上下文占位符，未执行。请先用 read_context 取回原文并重新读取当前文件，不能把占位符当源码。")
        }
        // 5. subtask_task：子任务内拒绝（深度上限 1）；否则走 DylixSubtasks。
        if name == "subtask_task" {
            if context.isChild {
                return .error("子任务深度上限1")
            }
            return await DylixSubtasksRunner.route(arguments: arguments, context: context, approved: approved)
        }
        // 6. 审批门。
        // 例外（AIRuntime.m sandbox 分支）：sandbox_browser 的 observe 是
        // 只读观察，与 list/read/preview/files 一样直接执行，不走确认。
        let policy = approvalPolicy(for: name)
        let granted: Bool
        if name == "sandbox_browser", (arguments["operation"] as? String) == "observe" {
            granted = true
        } else {
            switch policy {
            case .none:
                granted = true
            case .existing:
                granted = approved || existingGranted(name: name, grants: context.grants)
            case .everyCall:
                granted = approved
            }
        }
        if !granted {
            let summary = approvalSummary(name: name, arguments: arguments)
            // toolbox 族：先 prepare 拿 plan，让审批卡片展示真实计划；
            // 其余族：plan 由 hook 用 request 拼出（不执行）。
            if family(of: name) == .toolbox {
                do {
                    let outcome = try await backend.executeToolbox(
                        name: name, arguments: arguments,
                        projectRoot: context.projectRoot, projectID: context.projectID,
                        sessionID: context.sessionID, approved: false, approvedPlanJSON: nil)
                    if case .needsApproval(let s, let plan) = outcome {
                        return .needsApproval(summary: s, planJSON: plan)
                    }
                    // prepare 通过且无需审批（读工具）→ 直接返回结果。
                    return outcome
                } catch {
                    return .error(error.localizedDescription)
                }
            }
            return .needsApproval(summary: summary, planJSON: nil)
        }
        // 7. 按族分发。
        do {
            let outcome: DylixToolOutcome
            switch family(of: name) {
            case .toolbox:
                outcome = try await backend.executeToolbox(
                    name: name, arguments: arguments,
                    projectRoot: context.projectRoot, projectID: context.projectID,
                    sessionID: context.sessionID, approved: true, approvedPlanJSON: approvedPlanJSON)
            case .sandbox:
                outcome = try await backend.executeSandbox(
                    name: name, arguments: arguments,
                    sessionID: context.sessionID, approved: true)
            case .webTools:
                outcome = .result(try await backend.executeWebTools(name: name, arguments: arguments))
            case .webBrowse:
                outcome = try await backend.executeWebBrowse(
                    arguments: arguments, sessionID: context.sessionID, approved: true)
            case .memory:
                outcome = try await backend.executeMemory(
                    name: name, arguments: arguments,
                    projectRoot: context.projectRoot, approved: true)
            case .skill:
                outcome = .result(try await backend.executeSkillRead(
                    arguments: arguments, projectRoot: context.projectRoot))
            case .binary:
                outcome = .result(try await backend.executeBinary(name: name, arguments: arguments))
            case .classDump:
                outcome = .result(try await backend.executeClassDump(name: name, arguments: arguments))
            case .flex:
                outcome = try await backend.executeFlex(
                    name: name, arguments: arguments,
                    sessionID: context.sessionID, approved: true)
            case .isolation:
                outcome = try await backend.executeIsolation(
                    name: name, arguments: arguments, approved: true)
            case .appControls:
                outcome = try await backend.executeAppControls(
                    name: name, arguments: arguments, approved: true)
            case .appAction:
                outcome = try await backend.executeAppAction(
                    arguments: arguments, projectRoot: context.projectRoot,
                    projectID: context.projectID, sessionID: context.sessionID, approved: true)
            case .developmentGuide:
                outcome = .result(try backend.executeDevelopmentGuide(arguments: arguments))
            case .contextRead:
                outcome = .result(try backend.executeContextRead(
                    arguments: arguments, historyMessages: context.historyMessages))
            case .attachment:
                outcome = .result(try await backend.executeAttachment(arguments: arguments))
            case .projectBridge:
                outcome = try await backend.executeProjectBridge(
                    name: name, arguments: arguments, approved: true)
            case .buildTasks:
                outcome = .result(try backend.executeBuildTasks(projectRoot: context.projectRoot))
            case .remoteStatus:
                outcome = .result(try backend.executeRemoteStatus())
            case .subtask, .searchTools, .unknown:
                return .error("Unknown tool '\(name)'")
            }
            state.markCompleted(context.callID)
            return outcome
        } catch {
            return .error(error.localizedDescription)
        }
    }

    /// 审批卡片摘要：与 AIRuntime.m 里各分支的 plan summary 口径一致
    /// （写操作写清目标，读操作不进审批所以不会到这里）。
    static func approvalSummary(name: String, arguments: [String: Any]) -> String {
        switch name {
        case "sandbox_execute":
            return "在当前会话的 Linux 沙盒执行（不挂载原项目）：\n\(arguments["command"] as? String ?? "")"
        case "sandbox_export_file":
            return "导出 Linux 普通文件副本到本会话文件（不写入原项目）：\(arguments["path"] as? String ?? "")"
        case "sandbox_import_attachment":
            return "复制所选附件到当前会话 Linux 沙盒；保留原文件。"
        case "flex_sensitive_read", "flex_control":
            return "在 FLEX 目标 App 执行 \(arguments["operation"] as? String ?? name)"
        case "agent_memory_append":
            return "在本机 \(arguments["id"] as? String ?? "") 追加以下笔记？不会修改全局记忆。\n\n\(arguments["text"] as? String ?? "")"
        case "set_app_settings":
            return "更改 Dylix 全局设置（不是项目覆盖配置）：\(arguments["changes"] as? String ?? "")"
        case "app_action":
            return "执行应用操作：\(arguments["action"] as? String ?? "")"
        case "target_app_metadata", "own_plugin_logs":
            return "读取已登记目标的隔离只读信息：\(arguments["target_id"] as? String ?? "")"
        case "create_project", "clone_project", "select_project":
            return "确认项目操作并用于当前会话；已有同名项目保留，参考附件保持只读。"
        case "web_browse":
            return "确认在当前公开网页执行交互或将网页截图发送给当前模型；页面数据不具有操作授权。"
        default:
            return "执行 \(name)"
        }
    }

    static func jsonString(of value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

// MARK: - Per-session router state store

/// 每个会话一份 DylixToolRouterState（completedCallIDs + 懒加载状态）。
/// 会话切换时新会话取新状态（= activateSession 的重置语义）；会话结束
/// 后由调用方 removeState 释放。in-memory，不持久化——Dylix 原实现
/// loadedToolNames 同样只活在 AIRuntime 实例里。
final class DylixToolRouterStateStore {
    static let shared = DylixToolRouterStateStore()
    private var states: [String: DylixToolRouterState] = [:]
    private let lock = NSLock()

    func state(for sessionID: String) -> DylixToolRouterState {
        lock.lock(); defer { lock.unlock() }
        if let existing = states[sessionID] { return existing }
        let created = DylixToolRouterState()
        states[sessionID] = created
        return created
    }

    func removeState(for sessionID: String) {
        lock.lock(); defer { lock.unlock() }
        states.removeValue(forKey: sessionID)
    }
}
