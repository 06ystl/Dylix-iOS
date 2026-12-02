import Foundation

// MARK: - Dylix Usage Mapping (TFAIUsageStore → ChatStore+UsageStats)
//
// Dylix 口径来源：App/AI/Usage/TFAIUsageStore.m（a5564965，逐行核对）。
// Dylix 口径：Agent/Chat/ChatStore+UsageStats.swift（UsageRecord /
// fetchUsageStats，per-message token_usage）、Agent/Chat/ChatModels.swift
// （StoredTokenUsage / TokenUsage）、Providers/LLMTypes.swift:1321
// （LLMUsage）。
//
// 映射总表（Dylix 字段 → Dylix 字段）：
//
//   Dylix 派生口径                  Dylix
//   ------------------------------ ----------------------------------------
//   input                          StoredTokenUsage.inputTokens
//                                  TokenUsage.inputTokens
//                                  LLMUsage.inputTokens
//   output                         StoredTokenUsage.outputTokens
//                                  TokenUsage.outputTokens
//                                  LLMUsage.outputTokens
//   cachedInput                    StoredTokenUsage.cacheReadTokens
//                                  TokenUsage.cacheReadTokens
//                                  LLMUsage.cacheReadInputTokens
//   cacheWrite                     StoredTokenUsage.cacheCreationTokens
//                                  TokenUsage.cacheCreationTokens
//                                  LLMUsage.cacheCreationInputTokens
//   total（providerTotal 或        无直接字段。total = input + output 是
//     input+output）                Dylix 的隐含算法（Usage 页按
//                                  input+output 求和）；providerTotal 只
//                                  在 DylixUsageCounts 里保留，供 totals 用。
//   reasoning                      无字段。见下“缺的口径”。
//   uncachedInput（anthropic）      无字段。= input - cachedInput - cacheWrite，
//                                  可由三者还原，保留在 DylixUsageCounts。
//   promptInput / toolInput        无字段。Gemini 的两个输入分量；
//   （gemini）                      已合并进 input，保留在 DylixUsageCounts。
//   visibleOutput（gemini）         无字段。已与 reasoning 合并进 output，
//                                  保留在 DylixUsageCounts。
//   providerTotal                  无字段。保留在 DylixUsageCounts；
//                                  totals 的 total 优先用它。
//   invalidCache                   无字段。cachedInput > input 时 Dylix
//                                  丢弃 cachedInput 并标记；转换时同样丢弃。
//   requests/reported/complete/    无对应聚合。DylixUsageTotals 按
//   sessions/cacheKnown/            TFAIUsageTotals 原样算出，供用量页使用。
//   cacheDenominator/cacheHitRate
//   status（running/completed/     无字段。Dylix 只保留“有 usage 的
//   failed/stopped/interrupted）    消息”；running 且不在 active 中视为
//                                  interrupted，只影响 totals 的 status 统计，
//                                  不影响 token 求和。
//   wire / project / session /     无字段。保留在 DylixUsageRecord 里，
//   connection_* / startedAt       供导入/核对用，不进 StoredTokenUsage。
//   latestContextTokens            StoredTokenUsage.latestContextTokens /
//                                  TokenUsage.latestContextTokens
//                                  （= 当次 input，见 TokenUsage.add）。
//   estimatedRequestTokens /       StoredTokenUsage 同名字段（Dylix
//   estimatedFixedTokens /         自有，Dylix 没有——Dylix 侧不产生，
//   calibrationModelId /           转换时留空，由 Dylix 的
//   estimatorVersion               ContextSizeMeter 在之后填）。
//
// 缺的口径（Dylix 没有，只能放 sidecar，不能硬塞进 StoredTokenUsage）：
//   1. reasoning tokens。Dylix 三路都有（anthropic 无独立 reasoning 字段，
//      但 gemini 的 thoughtsTokenCount 与 chat 线的
//      completion_tokens_details.reasoning_tokens 是独立口径）。
//      Dylix 的 StoredTokenUsage / TokenUsage / LLMUsage 三处都没有
//      reasoning 字段，Gemini 的 thoughts 目前被并进 output（见
//      TokenUsage.add 的注释逻辑——实际上 Gemini usage 是在 provider 层
//      把 thoughts 并进 outputTokens 的）。本文件把 reasoning 保留在
//      DylixUsageCounts.reasoningTokens，并提供 totals 求和；要让用量页
//      单独展示 reasoning，需要在 ChatStoreModels.swift 的
//      StoredTokenUsage 里加一个可选 reasoningTokens 字段（向后兼容，
//      旧行解码为 nil）——那是 ChatStore 的改动，不在本文件里偷改。
//   2. providerTotal（厂商上报的 total）。Dylix 一律用 input+output；
//      当厂商 total 与 input+output 不一致时（Gemini 的 total 含 thought
//      之外的分量），Dylix 用 providerTotal。本文件在 totals 里保留
//      Dylix 规则（providerTotal 优先），StoredTokenUsage 里没有该字段。
//   3. 请求级聚合（requests/reported/complete/sessions/cacheHitRate）。
//      Dylix 的用量页是按消息聚合（fetchUsageStats），没有“请求数 /
//      完整请求数 / 会话数 / 缓存命中率”这组聚合。本文件提供
//      DylixUsageTotals.compute，与 TFAIUsageTotals 逐行对应。
//
// 累积口径：两边都是 max() 语义（TFAIUsageStore.update 取 MAX；
// TokenUsage.add 取 max），因为厂商会在每个 SSE chunk 上报累积 usage，
// 用 += 会把中间值重复加总。转换时不改变这个语义。

// MARK: - Dylix derived counts (TFAINormalizeUsage + UDerived)

/// 一次 Dylix 请求的派生用量（TFAIUsageStore.m UDerived 之后的全量字段）。
struct DylixUsageCounts: Codable, Equatable {
    var input: Int?
    var output: Int?
    var total: Int?
    var cachedInput: Int?
    var cacheWrite: Int?
    var uncachedInput: Int?
    var reasoning: Int?
    var visibleOutput: Int?
    var promptInput: Int?
    var toolInput: Int?
    var providerTotal: Int?
    /// cachedInput > input 时 Dylix 丢弃 cachedInput 并标记（UDerived）。
    var invalidCache: Bool = false

    /// → StoredTokenUsage。reasoning / providerTotal / 分量字段不在
    /// Dylix 结构里，进 sidecar（本 struct），不丢但也不硬塞。
    func toStoredTokenUsage() -> StoredTokenUsage {
        StoredTokenUsage(
            inputTokens: input ?? 0,
            outputTokens: output ?? 0,
            cacheCreationTokens: cacheWrite ?? 0,
            cacheReadTokens: cachedInput ?? 0,
            latestContextTokens: input ?? 0
        )
    }

    /// → LLMUsage（实时流式路径，TokenUsage.add 用）。
    func toLLMUsage() -> LLMUsage {
        LLMUsage(
            inputTokens: input ?? 0,
            outputTokens: output ?? 0,
            cacheCreationInputTokens: cacheWrite,
            cacheReadInputTokens: cachedInput
        )
    }

    /// → TokenUsage（运行时累计对象）。latestContextTokens = input，
    /// 与 TokenUsage.add 的 `latestContextTokens = u.inputTokens` 一致。
    func toTokenUsage() -> TokenUsage {
        var usage = TokenUsage()
        usage.inputTokens = input ?? 0
        usage.outputTokens = output ?? 0
        usage.cacheCreationTokens = cacheWrite ?? 0
        usage.cacheReadTokens = cachedInput ?? 0
        usage.latestContextTokens = input ?? 0
        return usage
    }
}

enum DylixUsageNormalizer {
    /// TFAINormalizeUsage(raw, wire) 的 Swift 版。
    /// wire 取值：anthropic / gemini / 其他（chat / responses / custom 全走默认分支）。
    /// 数值校验与 ObjC 的 UCount 一致：非负整数、≤1e15，否则丢弃该字段。
    static func normalize(raw: [String: Any], wire: String) -> DylixUsageCounts {
        var counts = DylixUsageCounts()
        func num(_ value: Any?) -> Int? {
            guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
            let d = n.doubleValue
            guard d.isFinite, d >= 0, d <= 1e15, d == d.rounded() else { return nil }
            return n.intValue
        }
        func dict(_ value: Any?) -> [String: Any] {
            value as? [String: Any] ?? [:]
        }
        switch wire {
        case "anthropic":
            counts.uncachedInput = num(raw["input_tokens"])
            counts.cachedInput = num(raw["cache_read_input_tokens"])
            counts.cacheWrite = num(raw["cache_creation_input_tokens"])
            counts.output = num(raw["output_tokens"])
        case "gemini":
            counts.promptInput = num(raw["promptTokenCount"])
            counts.toolInput = num(raw["toolUsePromptTokenCount"])
            counts.cachedInput = num(raw["cachedContentTokenCount"])
            counts.visibleOutput = num(raw["candidatesTokenCount"])
            counts.reasoning = num(raw["thoughtsTokenCount"])
            counts.providerTotal = num(raw["totalTokenCount"])
        default:
            counts.input = num(raw["prompt_tokens"] ?? raw["input_tokens"])
            counts.output = num(raw["completion_tokens"] ?? raw["output_tokens"])
            counts.cachedInput = num(dict(raw["prompt_tokens_details"])["cached_tokens"]
                ?? dict(raw["input_tokens_details"])["cached_tokens"]
                ?? raw["prompt_cache_hit_tokens"])
            counts.reasoning = num(dict(raw["completion_tokens_details"])["reasoning_tokens"]
                ?? dict(raw["output_tokens_details"])["reasoning_tokens"])
            counts.providerTotal = num(raw["total_tokens"])
            if counts.input == nil,
               let hit = num(raw["prompt_cache_hit_tokens"]),
               let miss = num(raw["prompt_cache_miss_tokens"]) {
                counts.input = hit + miss
            }
        }
        return derive(counts, wire: wire)
    }

    /// UDerived(record) 的 Swift 版：算 input/output/total 派生值。
    static func derive(_ counts: DylixUsageCounts, wire: String) -> DylixUsageCounts {
        var c = counts
        if wire == "anthropic", let uncached = c.uncachedInput {
            c.input = uncached + (c.cachedInput ?? 0) + (c.cacheWrite ?? 0)
        }
        if wire == "gemini", let prompt = c.promptInput {
            c.input = prompt + (c.toolInput ?? 0)
        }
        if wire == "gemini", let visible = c.visibleOutput {
            c.output = visible + (c.reasoning ?? 0)
        }
        if let providerTotal = c.providerTotal {
            c.total = providerTotal
        } else if let input = c.input, let output = c.output {
            c.total = input + output
        }
        if let cached = c.cachedInput, let input = c.input, cached > input {
            c.cachedInput = nil
            c.invalidCache = true
        }
        return c
    }
}

// MARK: - Per-request record (TFAIUsageStore begin/update/finish/read)

/// 一条 Dylix 用量记录（ApplicationSupport/Dylix/AIUsage-v1/<uuid>.json）。
/// 字段与 TFAIUsageStore.m persist: 的记录逐项对应。
struct DylixUsageRecord: Codable {
    var id: String
    var project: String
    var session: String
    var wire: String
    var startedAt: TimeInterval
    var finishedAt: TimeInterval?
    var status: String
    var counts: DylixUsageCounts
    var connectionID: String?
    var connectionName: String?
    var connectionProtocol: String?
    var connectionModel: String?
    var invalidCache: Bool = false
}

/// 读 Dylix 用量目录（TFAIUsageStore.read 的校验口径）：
/// 只读 ≤16 KiB 的 .json 文件；id 必须是 UUID 且与文件名一致；
/// startedAt 与 counts 必须存在；counts 只保留白名单键；
/// status==running 且不在 active 集合中 → 改记 interrupted。
/// 返回按 startedAt 倒序的记录（与 ObjC 的排序一致）。
/// 注意：这是只读的导入/核对入口；写回 Dylix 的 messages.token_usage
///（ChatStore.fetchUsageStats 的来源）是调用方的事，本文件不写库。
enum DylixUsageStoreReader {
    static let directoryName = "Dylix/AIUsage-v1"
    static let maxFileBytes: UInt64 = 16384
    static let countKeys: Set<String> = [
        "input", "output", "cachedInput", "cacheWrite", "uncachedInput",
        "reasoning", "visibleOutput", "providerTotal", "promptInput", "toolInput",
    ]

    static func read(directory: URL, activeIDs: Set<String> = []) -> (records: [DylixUsageRecord], message: String?) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else {
            return ([], nil)
        }
        var records: [DylixUsageRecord] = []
        var damaged = 0
        for url in urls where url.pathExtension == "json" {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size <= maxFileBytes else { damaged += 1; continue }
            guard let data = try? Data(contentsOf: url),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = object["id"] as? String, UUID(uuidString: id) != nil,
                  url.lastPathComponent == id + ".json",
                  object["startedAt"] is NSNumber,
                  object["counts"] is [String: Any] else {
                damaged += 1
                continue
            }
            var counts = DylixUsageCounts()
            let rawCounts = object["counts"] as? [String: Any] ?? [:]
            for key in countKeys {
                if let value = rawCounts[key] as? NSNumber {
                    let v = value.intValue
                    switch key {
                    case "input": counts.input = v
                    case "output": counts.output = v
                    case "cachedInput": counts.cachedInput = v
                    case "cacheWrite": counts.cacheWrite = v
                    case "uncachedInput": counts.uncachedInput = v
                    case "reasoning": counts.reasoning = v
                    case "visibleOutput": counts.visibleOutput = v
                    case "providerTotal": counts.providerTotal = v
                    case "promptInput": counts.promptInput = v
                    case "toolInput": counts.toolInput = v
                    default: break
                    }
                }
            }
            counts = DylixUsageNormalizer.derive(counts, wire: object["wire"] as? String ?? "chat")
            var status = object["status"] as? String ?? ""
            if status == "running" && !activeIDs.contains(id) { status = "interrupted" }
            records.append(DylixUsageRecord(
                id: id,
                project: object["project"] as? String ?? "",
                session: object["session"] as? String ?? "",
                wire: object["wire"] as? String ?? "chat",
                startedAt: (object["startedAt"] as? NSNumber)?.doubleValue ?? 0,
                finishedAt: (object["finishedAt"] as? NSNumber)?.doubleValue,
                status: status,
                counts: counts,
                connectionID: object["connection_id"] as? String,
                connectionName: object["connection_name"] as? String,
                connectionProtocol: object["connection_protocol"] as? String,
                connectionModel: object["connection_model"] as? String,
                invalidCache: counts.invalidCache
            ))
        }
        records.sort { $0.startedAt > $1.startedAt }
        let message = damaged > 0 ? "已跳过 \(damaged) 条损坏记录。" : nil
        return (records, message)
    }

    static func defaultDirectory() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(directoryName, isDirectory: true)
    }
}

// MARK: - Totals (TFAIUsageTotals)

/// TFAIUsageTotals 的逐行对应。cacheHitRate 只在有已知输入分母时算，
/// 且只统计“有 input 又有 cachedInput”的请求的 cachedInput 之和
/// 除以其 input 之和（不要用全量 cached 除以全量 input）。
struct DylixUsageTotals {
    var input: Int = 0
    var output: Int = 0
    var total: Int = 0
    var cachedInput: Int = 0
    var cacheWrite: Int = 0
    var reasoning: Int = 0
    var requests: Int = 0
    /// 至少有一个 count 字段的记录数。
    var reported: Int = 0
    /// input 与 output 齐全的记录数。
    var complete: Int = 0
    /// 去重后的 (project, session) 对数。
    var sessions: Int = 0
    /// 有 input 又有 cachedInput 的记录数。
    var cacheKnown: Int = 0
    /// cacheKnown 记录的 input 之和（命中率分母）。
    var cacheDenominator: Int = 0
    /// 缓存命中率（nil = 无已知分母）。
    var cacheHitRate: Double?

    static func compute(records: [DylixUsageRecord]) -> DylixUsageTotals {
        var t = DylixUsageTotals()
        var sessions: Set<String> = []
        var hits = 0
        t.requests = records.count
        for record in records {
            let c = record.counts
            let hasAnyCount = c.input != nil || c.output != nil || c.total != nil
                || c.cachedInput != nil || c.cacheWrite != nil || c.reasoning != nil
            if hasAnyCount { t.reported += 1 }
            if c.input != nil && c.output != nil { t.complete += 1 }
            t.input += c.input ?? 0
            t.output += c.output ?? 0
            t.total += c.total ?? 0
            t.cachedInput += c.cachedInput ?? 0
            t.cacheWrite += c.cacheWrite ?? 0
            t.reasoning += c.reasoning ?? 0
            if let input = c.input, let cached = c.cachedInput {
                t.cacheKnown += 1
                t.cacheDenominator += input
                hits += cached
            }
            sessions.insert(record.project + "\u{0}" + record.session)
        }
        t.sessions = sessions.count
        if t.cacheDenominator > 0 {
            t.cacheHitRate = Double(hits) / Double(t.cacheDenominator)
        }
        return t
    }
}
