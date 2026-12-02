import Foundation

// MARK: - Dylix default subtask child executor (G-16)
//
// DylixSubtaskChildExecutor 的默认实现。对应原版
// App/AI/Core/AIRuntime.m 的 -childExecutor（TFProjectAIRuntime 子会话 +
// 独立审批）：
//   - 子任务是当前项目内的有界工作，kind 只有 analysis / build，深度固定 1
//    （子任务不能再派生；DylixToolRouter 在 isChild 上下文里直接拒绝
//     subtask_task，见 DylixToolRouter.route 的第 5 步）。
//   - 原版子会话的 prompt 是固定的专用指令 + 目标 + 此前部分结果；本文件
//     的 subagent 路径沿用同一措辞（见 childBrief）。
//   - 原版子会话的证据上限是 8 条 × 1000 字符（childExecutor 的 done 分支）；
//     进度回调 stage ≤ 160 字符、partial ≤ 8192 字符、result 超 32 KiB 只留
//     summary（TFAISubtasks.m run:）；status 列表里 summary 再截到 2048
//     字符（DylixSubtasks.swift boundedStatusList）。本文件在调用 update
//     与返回结果前按同一数字截断。
//   - 取消：按步骤边界停止。delegate 路径里 Task 取消会级联进子会话
//     （HelperRunner 的 wait 循环检查 Task.isCancelled）；直跑路径在每
//     个工具调用前检查 Task.isCancelled 并抛 CancellationError；
//     DylixSubtasksRunner 在 executor 返回后仍会把已取消的任务记为取消
//     （部分结果保留在 TFAISubtasks 的 partial 里）。
//
// 两条执行路径（按优先级）：
//   1. subagent 路径：调用方在会话开始时通过 parentViewModelProvider 给
//      一个 AIChatViewModel，本执行器用 Dylix 的 subagent 机制
//      （HelperRunner.executeDelegateTask，delegate_task，wait 模式）在隐藏
//      子会话里跑完整 agent 循环，子会话共享父会话的工作区（HelperRunner
//      的 fsSessionId 语义），结果取回的是子会话的最终回答文本。
//      注意：subtask 委派没有现成的父工具块可写进度，msgIdx 传 Int.max，
//      HelperRunner 里所有按 msgIdx/blockIdx 的写操作都有
//      `msgIdx < messages.count` 守卫，会直接 no-op，不会误写父会话的
//      任何消息块；进度仍通过 update 回调上报给 TFAISubtasks。
//   2. 确定性直跑路径（无父 VM 时）：按 kind 的 allowlist
//      （DylixSubtasks.buildChildAllowlist / analysisChildAllowlist）
//      用 DylixToolRouter + 会话 backend 直接调只读工具，步数上限 12，
//      每步结果只留证据预览。build_project 不执行：它需要独立批准，
//      直跑只走 prepare 拿 plan 摘要并记一笔“构建需独立批准，未执行”。
//      这条路径没有模型综合，summary 里会明确写清这一点，不伪造综合
//      结论；它返回的是真实工具输出，不是编造的结果。
//
// 未注入时保持原有报错行为：本文件不改 DylixSubtasksRunner；只有 AI 层
// 在会话开始时调 installDefaultExecutor() 把执行器挂到
// DylixSubtasksRunner.shared.childExecutor 之后，subtask_task 的
// start/resume 才会工作，在此之前仍报“子任务执行器未连接”。

final class DylixDefaultSubtaskExecutor: DylixSubtaskChildExecutor {

    /// 有界工具循环步数上限（直跑路径；原版子会话没有显式步数上限，
    /// 这里的上限是新底座的防跑飞措施）。
    static let maxToolSteps = 12
    /// subagent 子会话的分钟预算（HelperRunner helperDefaultMinutes）。
    static let subagentMinutes = 10
    /// 证据上限（原版 childExecutor：8 条）。
    static let maxEvidence = 8
    /// 单条证据预览上限字符数（原版 childExecutor：1000）。
    static let maxEvidencePreview = 1000

    /// 按父会话 ID 取 backend（默认：DylixSessionBindingStore）。
    var backendProvider: ((String) -> DylixObjCToolBackend?)?
    /// 父会话的 AIChatViewModel（MainActor 侧持有；无 = 走确定性直跑）。
    var parentViewModelProvider: (() -> AIChatViewModel?)?

    init(backendProvider: ((String) -> DylixObjCToolBackend?)? = nil,
         parentViewModelProvider: (() -> AIChatViewModel?)? = nil) {
        self.backendProvider = backendProvider ?? { parentSessionID in
            DylixSessionBindingStore.binding(for: parentSessionID)?.makeBackend()
        }
        self.parentViewModelProvider = parentViewModelProvider
    }

    // MARK: - Install (session start wiring)

    /// 强持有安装的执行器：DylixSubtasksRunner.childExecutor 是 weak，
    /// 不持有会立刻释放。AI 层在会话开始时调一次；未调用时 runner
    /// 保持原有的“执行器未连接”报错。
    private static var retained: DylixDefaultSubtaskExecutor?

    @discardableResult
    static func installDefaultExecutor(
        parentViewModelProvider: (() -> AIChatViewModel?)? = nil
    ) -> DylixDefaultSubtaskExecutor {
        let executor = DylixDefaultSubtaskExecutor(parentViewModelProvider: parentViewModelProvider)
        retained = executor
        DylixSubtasksRunner.shared.childExecutor = executor
        return executor
    }

    // MARK: - DylixSubtaskChildExecutor

    func run(task: [String: Any], update: @escaping (String, String) -> Void) async throws -> [String: Any] {
        let kind = task["kind"] as? String ?? ""
        let prompt = task["prompt"] as? String ?? ""
        let root = task["root"] as? String ?? ""
        let parent = task["parent"] as? String ?? ""
        let previousPartial = task["partial"] as? String ?? ""
        guard ["analysis", "build"].contains(kind),
              !prompt.isEmpty, !root.isEmpty,
              FileManager.default.fileExists(atPath: root) else {
            throw NSError(domain: "Dylix.Subtask", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "子任务需有效项目、analysis/build 与目标。",
            ])
        }
        if let depth = task["depth"] as? NSNumber, depth.intValue != 1 {
            throw NSError(domain: "Dylix.Subtask", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "子任务深度上限1",
            ])
        }
        try Task.checkCancellation()

        if let parentViewModel = parentViewModelProvider?() {
            return try await runViaSubagent(
                kind: kind, prompt: prompt, root: root, parent: parent,
                taskID: task["id"] as? String ?? "",
                previousPartial: previousPartial,
                parentViewModel: parentViewModel, update: update)
        }
        return try await runDirect(
            kind: kind, prompt: prompt, root: root, parent: parent,
            update: update)
    }

    // MARK: - Path 1: Dylix subagent (HelperRunner)

    /// 原版 childExecutor 的专用指令措辞（AIRuntime.m），只改了 kind 占位。
    private func childBrief(kind: String, prompt: String, previousPartial: String) -> String {
        "专用\(kind)子任务。只处理下述目标，不修改文件，不派生任务。构建需独立批准。核对真实工具结果，在最终回复中简述结论、证据、未验证项。\n目标：\(prompt)\n此前部分结果（仅参考，须重新核查现场）：\(previousPartial)"
    }

    private func runViaSubagent(kind: String, prompt: String, root: String, parent: String,
                                taskID: String, previousPartial: String,
                                parentViewModel: AIChatViewModel,
                                update: @escaping (String, String) -> Void) async throws -> [String: Any] {
        report(update, stage: "正在派生专用子会话", partial: "")
        // delegate_task 的 wait 模式：父工具调用阻塞等子会话结束；结果是
        // HelperRunner 拼的 JSON（含 ok/status/result/turns/elapsed_s）。
        // toolUseId 用子任务 ID 命名；msgIdx 用 Int.max 见文件头说明。
        let (output, success) = await parentViewModel.executeDelegateTask(
            args: [
                "task": childBrief(kind: kind, prompt: prompt, previousPartial: previousPartial),
                "wait": true,
                "max_minutes": Self.subagentMinutes,
            ],
            toolUseId: "dylix-subtask-\(taskID)",
            msgIdx: .max, blockIdx: 0)
        try Task.checkCancellation()
        guard let data = output.data(using: .utf8),
              let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "Dylix.Subtask", code: 5, userInfo: [
                NSLocalizedDescriptionKey: "子会话返回了无法解析的结果。",
            ])
        }
        let status = payload["status"] as? String ?? ""
        guard success, status == "completed" else {
            let detail = (payload["error_detail"] as? String)
                ?? (payload["detail"] as? String)
                ?? "子任务未完成，部分结果已保留"
            throw NSError(domain: "Dylix.Subtask", code: 5, userInfo: [
                NSLocalizedDescriptionKey: detail,
            ])
        }
        let resultText = payload["result"] as? String ?? ""
        report(update, stage: "正在整理结果", partial: resultText)
        var result: [String: Any] = [
            "summary": String(resultText.prefix(2048)),
            "evidence": [],
            "state": "completed",
            "depth": 1,
            "requiresParentVerification": true,
        ]
        if let turns = payload["turns"] { result["turns"] = turns }
        if let elapsed = payload["elapsed_s"] { result["elapsed_s"] = elapsed }
        if let childSession = payload["child_session_id"] { result["child_session_id"] = childSession }
        return boundedResult(result)
    }

    // MARK: - Path 2: deterministic bounded tool loop (no parent VM)

    private func runDirect(kind: String, prompt: String, root: String, parent: String,
                           update: @escaping (String, String) -> Void) async throws -> [String: Any] {
        guard let backend = backendProvider?(parent) else {
            throw NSError(domain: "Dylix.Subtask", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "子任务执行器未连接（会话未绑定项目后端）。",
            ])
        }
        let allowlist = kind == "build"
            ? DylixSubtasks.buildChildAllowlist
            : DylixSubtasks.analysisChildAllowlist
        let state = DylixToolRouterStateStore.shared.state(for: parent)
        let context = DylixToolCallContext(
            projectRoot: root, projectID: "general", sessionID: parent,
            isChild: true, childKind: kind, grants: backend.sessionGrants())
        // 固定步骤表：只读工具先行；build 再看队列与诊断；build_project
        // 只 prepare、不执行（见 stepBuild 的说明）。
        var steps: [(String, [String: Any])] = [("list_files", [:]), ("read_project_config", [:])]
        if kind == "analysis" {
            for keyword in keywords(from: prompt) {
                steps.append(("search_text", ["query": keyword]))
            }
        }
        steps.append(("read_diagnostics", [:]))
        if kind == "build" {
            steps.append(("agent_build_tasks", [:]))
            steps.append(("list_builds", [:]))
        }
        var evidence: [[String: Any]] = []
        var lines: [String] = []
        var failedSteps = 0
        var stepsRun = 0
        for (name, arguments) in steps {
            guard allowlist.contains(name) else { continue }
            if stepsRun >= Self.maxToolSteps { break }
            try Task.checkCancellation()
            stepsRun += 1
            report(update, stage: "调用 \(name)", partial: lines.joined(separator: "\n"))
            let outcome = await DylixToolRouter.route(
                name: name, arguments: arguments, context: context, state: state,
                backend: backend, availableDefinitions: [], approved: false)
            let text: String
            switch outcome {
            case .result(let value):
                text = value
            case .error(let message):
                failedSteps += 1
                text = "{\"error\": \(message.debugDescription)}"
            case .needsApproval(let summary, _):
                // 直跑不执行需要审批的调用；只记一笔，不当作失败。
                text = "{\"needsApproval\": \(summary.debugDescription)}"
            }
            lines.append("\(name): \(String(text.prefix(1000)))")
            if evidence.count < Self.maxEvidence {
                evidence.append(["tool": name, "preview": String(text.prefix(Self.maxEvidencePreview))])
            }
        }
        if kind == "build" {
            // build_project：prepare 拿 plan 摘要，绝不执行；执行要走父会
            // 话的独立审批（原版 childExecutor：构建需独立批准）。
            try Task.checkCancellation()
            report(update, stage: "构建需独立批准，未执行", partial: lines.joined(separator: "\n"))
            let outcome = await DylixToolRouter.route(
                name: "build_project", arguments: [:], context: context, state: state,
                backend: backend, availableDefinitions: [], approved: false)
            switch outcome {
            case .needsApproval(let summary, _):
                lines.append("build_project: 构建需独立批准，未执行。\(summary)")
            case .result(let value):
                // prepare 通过且无需审批（不应出现）：只记录，不执行。
                lines.append("build_project: 未执行（仅 prepare）：\(String(value.prefix(500)))")
            case .error(let message):
                failedSteps += 1
                lines.append("build_project: \(message)")
            }
        }
        let summary = (lines.joined(separator: "\n")
            + "\n（无模型子会话：本轮为确定性工具直跑，未做模型综合；须父会话核对当前文件与构建状态。）")
        report(update, stage: "正在整理结果", partial: summary)
        return boundedResult([
            "summary": String(summary.prefix(2048)),
            "evidence": evidence,
            "state": failedSteps == 0 ? "completed" : "partial",
            "depth": 1,
            "requiresParentVerification": true,
        ])
    }

    // MARK: - Helpers (truncation mirrors TFAISubtasks.m run:)

    /// update 回调前截断：stage ≤ 160 字符，partial ≤ 8192 字符。
    private func report(_ update: (String, String) -> Void, stage: String, partial: String) {
        update(String(stage.prefix(160)), String(partial.prefix(8192)))
    }

    /// 返回结果前截断：summary ≤ 2048 字符；整个 result 超 32 KiB 时
    /// 只留 summary（并标 truncated），与 TFAISubtasks.m 的处理一致。
    private func boundedResult(_ result: [String: Any]) -> [String: Any] {
        var bounded = result
        if let summary = bounded["summary"] as? String {
            bounded["summary"] = String(summary.prefix(2048))
        }
        if let data = try? JSONSerialization.data(withJSONObject: bounded),
           data.count > 32 * 1024 {
            return [
                "summary": bounded["summary"] ?? "",
                "truncated": true,
                "state": bounded["state"] ?? "completed",
                "depth": 1,
                "requiresParentVerification": true,
            ]
        }
        return bounded
    }

    /// 从 prompt 里抽最多 3 个搜索关键词（≥2 字符的最长去重词），
    /// 供直跑路径的 search_text 用；抽不到则跳过搜索步骤。
    private func keywords(from prompt: String) -> [String] {
        let separators = CharacterSet.alphanumerics.inverted
        let words = prompt.components(separatedBy: separators)
            .filter { $0.count >= 2 }
        var seen = Set<String>()
        var out: [String] = []
        for word in words.sorted(by: { $0.count > $1.count }) {
            guard !seen.contains(word) else { continue }
            seen.insert(word)
            out.append(word)
            if out.count == 3 { break }
        }
        return out
    }
}
