import Foundation

// MARK: - Dylix Subtasks (subtask_task)
//
// Dylix 的子任务机制（TFAISubtasks，Build255 新增），与 Dylix 的
// subagent_task 是两个不同的东西，都要保留，不要混为一谈：
//
//   TFAISubtasks / subtask_task（本文件）：
//     任务运行器，不是 agent。start / resume / cancel 三个动作；
//     kind 只有 analysis / build 两种；深度上限 1（子任务不能再派生）；
//     每父会话最多 3 个运行中任务；执行器是一个 block，跑的是当前项目内
//     的有界工作（analysis 用读工具，build 用构建队列）；结果持久化到
//     ApplicationSupport/Dylix/Agent/subtasks.json（100 条上限，重启后
//     running 状态记为 interrupted）；结果是结构化数据（summary + state），
//     父会话必须核对当前文件与构建状态后才能采信（requiresParentVerification）。
//   Dylix subagent_task：
//     独立 agent 会话（HelperRunner），有自己的上下文与工具循环，
//     可并发、可 steer、可后台等待。见 AIChatViewModel+ToolDefinitions.swift。
//
// 本文件是 Swift 侧的 subtask_task 分发：参数校验、动作分发、结果截断、
// 深度守卫；执行体仍是 ObjC TFAISubtasks（start/resume/cancel/tasks），
// 由 backend 适配器注入的 executor 跑实际工作。
// executor 的工作内容在新底座里由调用方提供（AI 层按 allowlist 开一个
// 有界工具循环）；本文件不调用 subagent_task，也不伪造执行结果。

// MARK: - Child tool allowlists (AIRuntime.m availableSchemas:139)

enum DylixSubtasks {
    /// build 子任务可用工具（8 个）。
    static let buildChildAllowlist: Set<String> = [
        "list_files", "read_file", "read_project_config", "build_project",
        "read_diagnostics", "list_builds", "list_artifacts", "agent_skill_read",
    ]

    /// analysis 子任务可用工具（15 个）。
    static let analysisChildAllowlist: Set<String> = [
        "list_files", "read_file", "search_text", "list_symbols",
        "read_project_config", "git_status", "git_diff", "read_diagnostics",
        "agent_skill_read", "agent_memory_read", "read_attachment",
        "binary_inspect", "binary_obfuscation_scan",
        "classdump_headers", "classdump_export",
    ]

    /// 子任务记录上限（TFAISubtasks.m：100 条，满了先删非 running 的）。
    static let maxRecords = 100
    /// 每父会话最多运行中任务数（TFAISubtasks.m capacity：3）。
    static let maxRunningPerParent = 3
    /// prompt 长度上限（TFAISubtasks.m start：1-8000 字）。
    static let maxPromptLength = 8000
}

// MARK: - Child executor (provided by the AI layer)

/// 子任务的实际工作执行器。由 AI 层提供：按 kind 对应的 allowlist 开一个
/// 有界工具循环，跑当前项目内的分析或构建工作。
///   - task：TFAISubtasks 的任务记录（含 id/kind/prompt/root/depth）。
///   - update(stage, partial)：进度回调（stage ≤160 字符，partial ≤8192
///     字符，见 TFAISubtasks.m run:）。
///   - 返回：结构化结果字典（summary 字段会被截断到 2048 字符后返回给父会话；
///     result 总长度超过 32 KiB 时只保留 summary，见 TFAISubtasks.m）。
///   - 取消：调用方在 cancel 时通过 Task 取消；executor 须响应
///     Task.isCancelled 并尽快收尾（构建按步骤边界停止）。
protocol DylixSubtaskChildExecutor: AnyObject {
    func run(task: [String: Any], update: @escaping (String, String) -> Void) async throws -> [String: Any]
}

// MARK: - Runner (subtask_task action dispatch)

/// subtask_task 的分发。对应 AIRuntime.m 的 subtask_task 分支
/// （action=start/status/cancel/resume，默认 status）。
/// executor 由构造时注入；未注入时 start/resume 返回错误，不伪造结果。
final class DylixSubtasksRunner {
    private let tasks: TFAISubtasks
    weak var childExecutor: DylixSubtaskChildExecutor?

    init(tasks: TFAISubtasks = TFAISubtasks.shared(), childExecutor: DylixSubtaskChildExecutor? = nil) {
        self.tasks = tasks
        self.childExecutor = childExecutor
    }

    static func route(arguments: [String: Any], context: DylixToolCallContext,
                      approved: Bool) async -> DylixToolOutcome {
        // router 层已保证不在子任务内调用；这里再守一道。
        if context.isChild {
            return .error("子任务深度上限1")
        }
        // Runner 实例由调用方（hook）持有；无实例时用共享实例 + 无 executor。
        return await DylixSubtasksRunner.shared.route(arguments: arguments, context: context)
    }

    /// hook 持有的共享 runner；childExecutor 由 AI 层在会话开始时设置。
    static let shared = DylixSubtasksRunner()

    func route(arguments: [String: Any], context: DylixToolCallContext) async -> DylixToolOutcome {
        let action = (arguments["action"] as? String) ?? "status"
        let parent = context.sessionID
        do {
            switch action {
            case "start":
                return try await start(arguments: arguments, parent: parent, root: context.projectRoot)
            case "resume":
                return try await resume(arguments: arguments, parent: parent)
            case "cancel":
                let cancelled = tasks.cancel(arguments["id"] as? String ?? "", parent: parent)
                return .result(DylixToolRouter.jsonString(of: ["cancelled": cancelled]))
            default: // status（含 action 缺省与未知值：返回状态列表）
                return .result(DylixToolRouter.jsonString(of: ["tasks": boundedStatusList(arguments: arguments, parent: parent)]))
            }
        } catch {
            return .error(error.localizedDescription)
        }
    }

    private func start(arguments: [String: Any], parent: String, root: String) async throws -> DylixToolOutcome {
        let kind = arguments["kind"] as? String ?? ""
        let prompt = arguments["prompt"] as? String ?? ""
        guard ["analysis", "build"].contains(kind),
              !prompt.isEmpty, prompt.count <= DylixSubtasks.maxPromptLength,
              !parent.isEmpty, !root.isEmpty else {
            throw NSError(domain: "Dylix.Subtask", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "子任务需有效项目、analysis/build、1–8000字目标；每父会话最多3个运行中任务。",
            ])
        }
        guard let executor = childExecutor else {
            throw NSError(domain: "Dylix.Subtask", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "子任务执行器未连接（AI 层未注入 DylixSubtaskChildExecutor）。",
            ])
        }
        // TFAISubtasks.start 的 executor block：把 Swift executor 桥成
        // ObjC block；返回的 dispatch_block_t 是取消回调（Task 取消时触发）。
        let result = try tasks.start(kind, prompt: prompt, parent: parent, root: root) { task, update, done in
            let swiftTask = Task {
                do {
                    let output = try await executor.run(task: task as? [String: Any] ?? [:]) { stage, partial in
                        update?(stage, partial)
                    }
                    if Task.isCancelled {
                        done?([:], NSError(domain: "Dylix.Subtask", code: 3, userInfo: [
                            NSLocalizedDescriptionKey: "任务已取消，部分结果保留",
                        ]))
                    } else {
                        done?(output as [AnyHashable: Any], nil)
                    }
                } catch {
                    done?([:], error as NSError)
                }
            }
            // 返回取消 block：取消 Swift Task（构建按步骤边界停止）。
            return {
                swiftTask.cancel()
            }
        }
        return .result(DylixToolRouter.jsonString(of: result))
    }

    private func resume(arguments: [String: Any], parent: String) async throws -> DylixToolOutcome {
        guard let executor = childExecutor else {
            throw NSError(domain: "Dylix.Subtask", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "子任务执行器未连接（AI 层未注入 DylixSubtaskChildExecutor）。",
            ])
        }
        let identifier = arguments["id"] as? String ?? ""
        // 必须属于当前会话（AIRuntime.m resume 分支的 belongs 检查）。
        let belongs = tasks.tasks(parent).contains { ($0["id"] as? String) == identifier }
        guard belongs else {
            throw NSError(domain: "Dylix.Subtask", code: 4, userInfo: [
                NSLocalizedDescriptionKey: "子任务不属于此会话",
            ])
        }
        let result = try tasks.resume(identifier, parent: parent) { task, update, done in
            let swiftTask = Task {
                do {
                    let output = try await executor.run(task: task as? [String: Any] ?? [:]) { stage, partial in
                        update?(stage, partial)
                    }
                    done?(output as [AnyHashable: Any], nil)
                } catch {
                    done?([:], error as NSError)
                }
            }
            return { swiftTask.cancel() }
        }
        return .result(DylixToolRouter.jsonString(of: result))
    }

    /// status：最近 10 条（倒序），partial 截断 512 字符，result 只保留
    /// summary（截断 2048 字符）+ requiresParentVerification（AIRuntime.m
    /// subtask_task status 分支的截断口径）。
    private func boundedStatusList(arguments: [String: Any], parent: String) -> [[AnyHashable: Any]] {
        let filterID = arguments["id"] as? String ?? ""
        var rows: [[AnyHashable: Any]] = []
        for task in tasks.tasks(parent).reversed() {
            if !filterID.isEmpty, (task["id"] as? String) != filterID { continue }
            var bounded = task
            if let partial = bounded["partial"] as? String, partial.count > 512 {
                bounded["partial"] = String(partial.prefix(512))
            }
            if let full = bounded["result"] as? [String: Any] {
                let summary = full["summary"] as? String ?? ""
                bounded["result"] = [
                    "summary": String(summary.prefix(2048)),
                    "requiresParentVerification": true,
                ]
            }
            rows.append(bounded)
            if rows.count == 10 { break }
        }
        return rows
    }
}
