import Foundation

// MARK: - PersonaBridge (Dylix Persona, schema v3)
//
// Swift 侧读写接口，底层是原样搬运的 ObjC 实现
// （DylixAI/Persona/TFAIPersona.h/.m，a5564965 逐字照搬，未改行为）。
//
// 存储（不变）：
//   路径  ApplicationSupport/DylixPersona/personas.json
//   schema v3（PersonaStorageVersion() 返回 @3；v1/v2 文件读入后迁移，
//     迁移前在 MigrationBackups/ 里留一份 0600 权限的私有快照）。
//   pinned 字段（BOOL，默认 NO）；TFAIPersonasSorted()：pinned 在前、
//     按 updatedAt 倒序，其余在后。
//   内置人设：bundle 内 Personas/Builtins.json（catalogVersion 5，4 条），
//     目录升级时只刷新未改动的内置项，保留 pinned 与用户改动；
//     删除内置项只记 hiddenBuiltins，不删记录原文。
//
// 保留标记校验（TFAIPersona.m saveName:…）：body / summary / replyPrefix /
// selfCheckCommand / selfCheckReply 里出现以下任一标记即拒绝保存：
//   <!-- dylix-persona:begin --> / <!-- dylix-persona:end -->
//   <!-- dylix-persona-tail:begin --> / <!-- dylix-persona-tail:end -->
// 校验在 ObjC 侧（saveName 返回 NSError）；本桥只把错误原样抛给调用方，
// 不在 Swift 侧再造一套校验。
//
// 注意：TFAIPersonaStore.shared 的 builtinsURL 是
// [NSBundle.mainBundle URLForResource:@"Builtins" withExtension:@"json"
// subdirectory:@"Personas"]。构建方须把 DylixResources/Personas/
// Builtins.json 以 Personas/Builtins.json 的相对路径打进 app bundle，
// 否则内置人设读不到（loadError = “内置人设资源异常，请重新安装完整版本。”）。
// 路径本身不改。

/// Swift 侧的 Persona 值类型（TFAIPersona 的只读镜像）。
/// 名为 DylixPersonaRecord，以区别于 Views/Settings/DylixPersonaStore.swift
/// 里的 public struct DylixPersona（Codable 持久化模型，全树使用）。
struct DylixPersonaRecord: Identifiable, Equatable {
    var identifier: String
    var name: String
    var body: String
    /// 注入方式：prepend / append / replace。
    var mode: String
    var builtinKey: String
    var summary: String
    var replyPrefix: String
    var selfCheckCommand: String
    var selfCheckReply: String
    var generation: String
    var modelPatterns: [String]
    var providerIDs: [String]
    var matchPriority: Int
    var isBuiltin: Bool
    /// 置顶（schema v3 新增字段）。
    var pinned: Bool
    var updatedAt: TimeInterval

    var id: String { identifier }

    init(objc persona: TFAIPersona) {
        identifier = persona.identifier
        name = persona.name
        body = persona.body
        mode = persona.mode
        builtinKey = persona.builtinKey
        summary = persona.summary
        replyPrefix = persona.replyPrefix
        selfCheckCommand = persona.selfCheckCommand
        selfCheckReply = persona.selfCheckReply
        generation = persona.generation
        modelPatterns = persona.modelPatterns as? [String] ?? []
        providerIDs = persona.providerIDs as? [String] ?? []
        matchPriority = persona.matchPriority
        isBuiltin = persona.isBuiltin
        pinned = persona.pinned
        updatedAt = persona.updatedAt
    }
}

enum PersonaBridge {
    /// 保留标记（与 ObjC 常量同一来源，不在 Swift 侧重写字面量）。
    static var beginMarker: String { TFAIPersonaBeginMarker as String }
    static var endMarker: String { TFAIPersonaEndMarker as String }
    static let tailBeginMarker = "<!-- dylix-persona-tail:begin -->"
    static let tailEndMarker = "<!-- dylix-persona-tail:end -->"

    static var store: TFAIPersonaStore { TFAIPersonaStore.shared() }

    /// 全部人设（置顶在前、按 updatedAt 倒序；其余在后）。
    /// 与 ObjC 的 TFAIPersonasSorted() 同一排序，不要在 Swift 侧重排。
    static func personasSorted() -> [DylixPersonaRecord] {
        // TFAIPersonasSorted 是无泛型的 C 函数（NSArray * → NSArray *），
        // Swift 侧按 [Any] 导入，须显式转回 [TFAIPersona] 再映射。
        let sorted = TFAIPersonasSorted(store.personas) as? [TFAIPersona] ?? []
        return sorted.map(DylixPersonaRecord.init(objc:))
    }

    static var isEnabled: Bool { store.enabled }
    static var activeID: String? { store.activeID }
    static var loadError: Error? { store.loadError }
    static var statusBadge: String { store.statusBadge() }

    /// 人设启用开关。
    static func setEnabled(_ enabled: Bool) throws {
        _ = try store.setEnabled(enabled)
    }

    /// 匹配方式：auto（按 modelPatterns/providerIDs 自动推荐）/ manual。
    static func setMatchingMode(_ mode: String) throws {
        _ = try store.setMatchingMode(mode)
    }

    /// 只激活指定人设（传 nil = 取消激活）。
    static func activateOnly(_ identifier: String?) throws {
        _ = try store.activateOnly(identifier)
    }

    /// 保存人设（新建时 identifier 传 nil）。
    /// 保留标记校验在 ObjC 侧：body/summary/replyPrefix/selfCheckCommand/
    /// selfCheckReply 含 begin/end 标记时抛出 “内容包含人设保留标记，
    /// 请移除 begin / end 标记后保存。”。
    /// 保存时保留旧 pinned（编辑不丢置顶）。
    @discardableResult
    static func save(name: String, body: String, mode: String,
                     summary: String = "", replyPrefix: String = "",
                     selfCheckCommand: String = "", selfCheckReply: String = "",
                     identifier: String? = nil) throws -> Bool {
        _ = try store.saveName(name, body: body, mode: mode, summary: summary,
                               replyPrefix: replyPrefix, selfCheckCommand: selfCheckCommand,
                               selfCheckReply: selfCheckReply, identifier: identifier)
        return true
    }

    /// 置顶 / 取消置顶（局部字段更新，不动其他字段）。
    static func setPinned(_ pinned: Bool, identifier: String) throws {
        _ = try store.setPinned(pinned, identifier: identifier)
    }

    /// 删除人设（内置项只记 hiddenBuiltins，不删原文；激活项被删时清除 activeID）。
    static func remove(identifier: String) throws {
        _ = try store.remove(identifier)
    }

    /// 内置人设恢复原文（保留 pinned）。
    static func resetBuiltin(identifier: String) throws {
        _ = try store.resetBuiltin(identifier)
    }

    /// 恢复全部内置人设（清空 hiddenBuiltins）。
    static func restoreBuiltins() throws {
        _ = try store.restoreBuiltins()
    }

    // MARK: - Prompt building (TFAIPersonaEngine)

    /// 当前快照（store.snapshot()：含 tailBody / prefixTemplate）。
    static func snapshot() -> [AnyHashable: Any] {
        store.snapshot()
    }

    /// 把 developer prompt 与生效人设拼成最终 system prompt。
    /// mode=replace 或 developer prompt 为空时只用人设体；
    /// prepend/append 时按 <!-- dylix-persona:begin --> … end 包裹后拼接；
    /// tailEnabled 时追加 tail 段。connection 含 model/protocol 时走
    /// auto 推荐（modelPatterns 正则 + providerIDs 过滤 + matchPriority）。
    static func buildSystemPrompt(developerPrompt: String,
                                  connection: [String: Any]? = nil) -> String {
        let snapshot = snapshot()
        if let connection = connection {
            return TFAIPersonaEngine.build(developerPrompt, snapshot: snapshot,
                                           connection: connection as [AnyHashable: Any])
        }
        return TFAIPersonaEngine.build(developerPrompt, snapshot: snapshot)
    }

    /// 去掉 system prompt 里的人设段与 tail 段（嵌套标记按深度处理）。
    static func strip(_ text: String) -> String {
        TFAIPersonaEngine.strip(text)
    }

    /// 给人设体包上 begin/end 标记。
    static func wrap(_ body: String) -> String {
        TFAIPersonaEngine.wrap(body)
    }

    /// 预览：最终 system 文本 + 生效人设名/mode/字节数。
    static func preview(developerPrompt: String,
                        connection: [String: Any]? = nil) -> [String: Any] {
        let snapshot = snapshot()
        let result: [AnyHashable: Any]
        if let connection = connection {
            result = TFAIPersonaEngine.preview(developerPrompt, snapshot: snapshot,
                                               connection: connection as [AnyHashable: Any])
        } else {
            result = TFAIPersonaEngine.preview(developerPrompt, snapshot: snapshot)
        }
        return result as? [String: Any] ?? [:]
    }

    /// 自检回复：如果最后一条是用户消息且内容等于生效人设的
    /// selfCheckCommand，返回 selfCheckReply；否则 nil。
    static func selfCheckResponse(messages: [[String: Any]],
                                  connection: [String: Any]? = nil) -> String? {
        let snapshot = snapshot()
        let objcMessages = messages.map { $0 as [AnyHashable: Any] }
        if let connection = connection {
            return TFAIPersonaEngine.selfCheckResponse(
                objcMessages, snapshot: snapshot, connection: connection as [AnyHashable: Any])
        }
        return TFAIPersonaEngine.selfCheckResponse(objcMessages, snapshot: snapshot)
    }
}
