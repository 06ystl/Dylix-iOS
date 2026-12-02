import Foundation

// MARK: - Dylix Lazy Tools (Build252, opt-in, a5564965)
//
// 保留现状，不重新设计。逻辑逐行对应：
//   App/AI/Core/TFAIRequestOptimization.h
//     TFAILazyToolsEnabled / TFAIAnswerStyle / TFAIAnswerGuidance /
//     TFAIToolSearchSchema / TFAISelectRequestTools / TFAILoadTools
//   App/AI/Core/AIRuntime.m
//     activateSession: / requestSchemas / runCall: 的 search_tools 分支
//     （AIRuntime.m:126, 141-150, 189, 307）
//
// 时序（必须原样保留，见本文件末尾的状态机注释）：
//   1. 会话激活时 loadedToolNames 置 nil（activateSession:126）；每轮开始
//      时也置 nil（AIRuntime.m:189，run 开始处）。
//   2. 每轮请求前算 requestSchemas：懒加载关 / 子任务 / 无可用工具 → 全量；
//      否则基础集 9 个 + search_tools + 已加载的工具。
//   3. search_tools 调用在本轮工具分发处处理（runCall:307）：TFAILoadTools
//      把名字记进 loadedToolNames，结果记入 completedCalls，加载“下一请求
//      生效”，权限不变（permissionsUnchanged=YES）。
//   4. binary_obfuscation_scan 被加载时连带加载 binary_inspect（:144）。
//   5. 历史消息里出现过的工具名全部恢复进 loadedToolNames（:146-147，
//      “names alone never authorize unavailable tools”——只恢复名字，
//      可用性仍由注册表门控决定）。
//   6. 若下发表里没有 search_tools（被项目级禁用），回落到全量
//      （:149-150），不能把剩余能力困住。

// MARK: - Switches & answer style (TFAIRequestOptimization.h)

/// 懒加载总开关：UserDefaults "Dylix.AI.LazyTools"，opt-in，默认关。
/// 已有关会话在用户打开开关前保持全量工具。
enum DylixLazyTools {
    static let lazyToolsDefaultsKey = "Dylix.AI.LazyTools"
    static let answerStyleDefaultsKey = "Dylix.AI.AnswerStyle"

    static var lazyToolsEnabled: Bool {
        UserDefaults.standard.bool(forKey: lazyToolsDefaultsKey)
    }

    /// 回答风格 3 档：concise / standard / detailed，默认 standard。
    enum AnswerStyle: String {
        case concise, standard, detailed
    }

    static var answerStyle: AnswerStyle {
        let raw = UserDefaults.standard.string(forKey: answerStyleDefaultsKey)
        return AnswerStyle(rawValue: raw ?? "") ?? .standard
    }

    /// TFAIAnswerGuidance() 的 Swift 版：风格档位 + 播报纪律。
    /// 原文照搬，只把“回答长度”按档位展开；用户明确指定的格式优先。
    static var answerGuidance: String {
        let length: String
        switch answerStyle {
        case .concise: length = "简洁回答，先给结论，只保留必要依据和下一步。"
        case .detailed: length = "按需详细解释实现、依据和限制。"
        case .standard: length = "回答长度与任务复杂度匹配，先给结果，避免重复叙述。"
        }
        return length + "执行中只播报有新信息的进展，不逐条复述工具参数或重复宣布即将操作；结果已经明确就交付。完整保留用户需要的代码、验证证据与重要限制，不为简短省略必要工作。用户明确指定的回答格式和详细程度优先。"
    }

    // MARK: - search_tools schema (TFAIToolSearchSchema)

    /// 动态 search_tools 定义：description 里附当次可用工具全名单。
    /// TFAIToolSearchSchema(available) 的逐行对应；names 列表来自
    /// TFAISelectRequestTools 的 available 参数（即本轮 gated 全表）。
    static func searchToolsDefinition(availableNames: [String]) -> AgentToolDefinition {
        AgentToolDefinition(
            name: "search_tools",
            description: "Discover and load tools for the NEXT request. Use names for exact loading (up to 12), query for keyword lookup in names/descriptions, or empty arguments to list the catalog. Loading never grants permissions. Keep working in this conversation. Available names: " + availableNames.joined(separator: ", "),
            parameters: [
                "query": AgentToolParam(type: .string, description: "Keyword lookup in tool names/descriptions (max 256 chars)."),
                "names": AgentToolParam(type: .array, description: "Exact tool names to load (up to 12).",
                                        schema: .array(description: "Exact tool names to load (up to 12).",
                                                       items: .string(description: nil), maxItems: 12)),
            ],
            required: [],
            propertyOrdering: ["query", "names"]
        )
    }

    // MARK: - TFAISelectRequestTools

    /// 基础集 9 个 + 已加载的工具。search_tools 由调用方（定义表注册
    /// 函数）放在首位；这里只做选择，不拼 search_tools 本身。
    /// binary_inspect 连带规则（AIRuntime.m:144）在这里实现。
    static func selectRequestTools(available: [AgentToolDefinition], loaded: Set<String>) -> [AgentToolDefinition] {
        var loaded = loaded
        if loaded.contains("binary_obfuscation_scan") { loaded.insert("binary_inspect") }
        return available.filter { DylixToolDefinitions.lazyBaseSet.contains($0.name) || loaded.contains($0.name) }
    }
}

// MARK: - Per-round loaded-set state machine (AIRuntime loadedToolNames)

/// 一轮对话的懒加载状态。生命周期 = 一个 AIChatViewModel 会话里的
/// loadedToolNames（NSMutableSet）：
///
///   activateSession → reset()            // AIRuntime.m:126，loadedToolNames=nil
///   run 开始（新用户消息）→ reset()     // AIRuntime.m:189，send: 开头置 nil
///   每轮请求前          → seedFromHistory() // AIRuntime.m:146-147，历史工具名恢复
///   search_tools   → load(args:)        // AIRuntime.m:307，TFAILoadTools
///   下一请求        → 注册函数读 loadedToolNames，见
///                     DylixToolDefinitions.definitions(context:lazyEnabled:)
///   会话切换        → reset()
///
/// 修正（2026-11-11，实测 AIRuntime.m:187-211 后改）：重置点是 send:（每条
/// 新用户消息开始一个 run 时），不是“每轮”。nextRound（:241）每轮只调
/// requestSchemas 播种，不清 loaded 集。所以 loaded 集在一个 run 内是
/// 只增不减的：search_tools 加载的、尚未调用过的工具，在同一 run 的下一
/// 轮里仍然在位——如果按“每轮重置”实现，那些工具会在下一轮丢失，模型
/// 永远调不到刚加载的工具。syncForRequest() 用最新用户消息的 anchorId
/// 识别 run 边界，只在新 run 开始时重置，同一 run 内只播种。
final class DylixLazyToolState {
    private(set) var loadedToolNames: Set<String> = []
    /// 本轮 search_tools 是否已被调用过（同一轮重复调只做目录查询，
    /// 不重复加载——与 TFAILoadTools 的幂等语义一致）。
    private(set) var searchCallsThisRound: Int = 0
    /// 最近一次 run 的锚点（agentHistory 里最新用户消息的 anchorId）。
    /// 换锚点 = 新用户消息开始了新 run；锚点不变 = 同一 run 的下一轮。
    private(set) var lastRunAnchorID: UUID?

    /// activateSession / send:（新用户消息开始 run）：loadedToolNames 置空。
    func resetForNewRound() {
        loadedToolNames = []
        searchCallsThisRound = 0
    }

    /// 每轮请求构建时调用（makeAgentTools 的 Dylix 接线处，见
    /// AIChatViewModel+ToolDefinitions.swift）。
    /// anchor 变化 → 新 run：先重置再播种；anchor 不变 → 同一 run 的
    /// 下一轮：只播种（已加载的工具保留在位，下一请求生效）。
    /// 已知偏差：用户在 run 进行中又发一条消息（queuedUsers drain），
    /// Dylix 不重置（drain 后仍是同一 run）；这里 anchor 已换，会重置
    /// 一次——历史播种会恢复所有已调用过的工具，只丢“已加载但尚未调用”
    /// 的工具名，下一轮模型需再调一次 search_tools。偏差已记录，见报告。
    func syncForRequest(historyToolNames: [String], latestUserAnchorID: UUID?) {
        if latestUserAnchorID != lastRunAnchorID {
            lastRunAnchorID = latestUserAnchorID
            resetForNewRound()
        }
        seedFromHistory(toolNames: historyToolNames)
    }

    /// 历史恢复：把历史消息里出现过的工具调用名种进 loaded 集。
    /// 只恢复名字，不授予权限——可用性仍由注册表门控决定。
    func seedFromHistory(toolNames: [String]) {
        for name in toolNames { loadedToolNames.insert(name) }
    }

    /// TFAILoadTools(args, available, loaded, &error) 的 Swift 版。
    /// 入参校验（与 ObjC 逐项对应）：
    ///   args 必须是对象、最多 2 个键（query/names）、query ≤ 256 字符、
    ///   names ≤ 12 个且全是字符串；否则返回错误，不加载任何工具。
    /// 返回：catalog（匹配项，描述截断 180 字符）、loaded（本次新加载、
    ///   ≤12 个）、unavailable（names 里不存在的）、effective=next_request、
    ///   permissionsUnchanged=true。
    /// listing（query 与 names 都空）只返回目录，不加载。
    func load(args: [String: Any], available: [AgentToolDefinition]) -> (result: [String: Any], error: String?) {
        searchCallsThisRound += 1
        let query = args["query"] as? String
        let names = args["names"] as? [String]
        let validKeys = Set(args.keys).isSubset(of: ["query", "names"])
        let valid = args.count <= 2 && validKeys
            && (query == nil || query!.count <= 256)
            && (names == nil || names!.count <= 12)
            && (args["query"] == nil || args["query"] is String)
            && (args["names"] == nil || args["names"] is [Any])
        guard valid else {
            return ([:], "使用 query 或最多 12 个 names 查询工具。")
        }
        let listing = (query ?? "").isEmpty && (names ?? []).isEmpty
        var catalog: [[String: String]] = []
        var selected: [String] = []
        var found: Set<String> = []
        for def in available {
            let desc = def.description
            let exact = names?.contains(def.name) ?? false
            let match = !(query ?? "").isEmpty
                && (def.name + " " + desc).localizedCaseInsensitiveContains(query!)
            if listing || exact || match {
                catalog.append(["name": def.name,
                                "description": desc.count > 180 ? String(desc.prefix(180)) : desc])
                if (exact || match) && selected.count < 12 {
                    selected.append(def.name)
                    loadedToolNames.insert(def.name)
                }
                found.insert(def.name)
            }
        }
        let missing = (names ?? []).filter { !found.contains($0) }
        // binary_obfuscation_scan → binary_inspect 连带加载（AIRuntime.m:144）。
        if loadedToolNames.contains("binary_obfuscation_scan") {
            loadedToolNames.insert("binary_inspect")
            if !selected.contains("binary_inspect") && available.contains(where: { $0.name == "binary_inspect" }) {
                selected.append("binary_inspect")
            }
        }
        let result: [String: Any] = [
            "catalog": catalog,
            "loaded": selected,
            "unavailable": missing,
            "effective": "next_request",
            "permissionsUnchanged": true,
        ]
        return (result, nil)
    }
}
