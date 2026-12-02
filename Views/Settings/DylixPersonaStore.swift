//  DylixPersonaStore.swift
//  Dylix — persona (人设) store, Swift port of TFAIPersonaStore.
//
//  Source: App/AI/Persona/TFAIPersona.h/.m (Dylix v1.1.1 Build255, a5564965).
//  - File: ApplicationSupport/DylixPersona/personas.json, schema v3
//    ("Additive v3 metadata; v1/v2 readers migrate with a private snapshot").
//  - Top-level keys: schemaVersion (3), catalogVersion, enabled (default NO),
//    personas[], activeID (or null), hiddenBuiltins[], tailEnabled (default NO),
//    matchingMode ("auto" default / "manual"), includeDeveloperPrompt (default YES).
//  - Persona fields: id (UUID), name, body, mode (prepend/append/replace),
//    summary, replyPrefix, selfCheckCommand, selfCheckReply, generation,
//    modelPatterns[], providerIDs[], matchPriority, isBuiltin, builtinKey,
//    pinned (v3), updatedAt.
//  - Sorting (TFAIPersonasSorted): pinned first, then updatedAt desc.
//  - Builtins come from the catalog (DylixResources/Personas/Builtins.json,
//    catalogVersion 5); retired builtin keys are dropped on load.
//  - Snapshot adds tailBody + prefixTemplate from the catalog.
//  - Mode labels: prepend 前置 / append 后置 / replace 替换.
//
//  NOTE: the catalog file is only visible here when the resource lane bundles
//  DylixResources into the app. If it is absent, `builtinsMissing` is true
//  and the list says so instead of showing an empty library as if Dylix
//  shipped no builtins. The store never invents builtin bodies.

import Foundation

// MARK: - Model

public struct DylixPersona: Identifiable, Hashable, Codable {
    public var id: String
    public var name: String
    public var body: String
    public var mode: String  // prepend | append | replace
    public var summary: String
    public var replyPrefix: String
    public var selfCheckCommand: String
    public var selfCheckReply: String
    public var generation: String
    public var modelPatterns: [String]
    public var providerIDs: [String]
    public var matchPriority: Int
    public var isBuiltin: Bool
    public var builtinKey: String
    public var pinned: Bool
    public var updatedAt: TimeInterval

    public var byteCount: Int { body.lengthOfBytes(using: .utf8) }

    public static func modeLabel(_ mode: String) -> String {
        mode == "prepend" ? "前置" : mode == "replace" ? "替换" : "后置"
    }

    enum CodingKeys: String, CodingKey {
        case id, name, body, mode, summary, replyPrefix, selfCheckCommand,
             selfCheckReply, generation, modelPatterns, providerIDs,
             matchPriority, isBuiltin, builtinKey, pinned, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        body = try c.decode(String.self, forKey: .body)
        mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? "append"
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        replyPrefix = try c.decodeIfPresent(String.self, forKey: .replyPrefix) ?? ""
        selfCheckCommand = try c.decodeIfPresent(String.self, forKey: .selfCheckCommand) ?? ""
        selfCheckReply = try c.decodeIfPresent(String.self, forKey: .selfCheckReply) ?? ""
        generation = try c.decodeIfPresent(String.self, forKey: .generation) ?? ""
        modelPatterns = try c.decodeIfPresent([String].self, forKey: .modelPatterns) ?? []
        providerIDs = try c.decodeIfPresent([String].self, forKey: .providerIDs) ?? []
        matchPriority = try c.decodeIfPresent(Int.self, forKey: .matchPriority) ?? 0
        isBuiltin = try c.decodeIfPresent(Bool.self, forKey: .isBuiltin) ?? false
        builtinKey = try c.decodeIfPresent(String.self, forKey: .builtinKey) ?? ""
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        updatedAt = try c.decodeIfPresent(TimeInterval.self, forKey: .updatedAt) ?? 0
    }

    public init(id: String = UUID().uuidString, name: String, body: String, mode: String = "append",
                summary: String = "", replyPrefix: String = "", selfCheckCommand: String = "",
                selfCheckReply: String = "", generation: String = "", modelPatterns: [String] = [],
                providerIDs: [String] = [], matchPriority: Int = 0, isBuiltin: Bool = false,
                builtinKey: String = "", pinned: Bool = false, updatedAt: TimeInterval = Date().timeIntervalSince1970) {
        self.id = id; self.name = name; self.body = body; self.mode = mode
        self.summary = summary; self.replyPrefix = replyPrefix
        self.selfCheckCommand = selfCheckCommand; self.selfCheckReply = selfCheckReply
        self.generation = generation; self.modelPatterns = modelPatterns; self.providerIDs = providerIDs
        self.matchPriority = matchPriority; self.isBuiltin = isBuiltin; self.builtinKey = builtinKey
        self.pinned = pinned; self.updatedAt = updatedAt
    }
}

// MARK: - Store

/// Observable Swift port of TFAIPersonaStore. Same file, same schema version,
/// same defaults — a personas.json written here is readable by the ObjC store
/// and vice versa.
public final class DylixPersonaStore: ObservableObject {
    public static let shared = DylixPersonaStore()

    public static var storeURL: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return root.appendingPathComponent("DylixPersona", isDirectory: true)
            .appendingPathComponent("personas.json")
    }

    @Published public private(set) var personas: [DylixPersona] = []
    @Published public private(set) var enabled = false
    @Published public private(set) var matchingMode = "auto"
    @Published public private(set) var includeDeveloperPrompt = true
    @Published public private(set) var tailEnabled = false
    @Published public private(set) var activeID: String?
    @Published public private(set) var loadError: String?
    @Published public private(set) var builtinsMissing = false
    @Published public private(set) var catalogVersion = 0
    public private(set) var tailBody = ""
    public private(set) var prefixTemplate = "## 回复前缀约定\n每条回复以以下字符串开头：\n"
    public private(set) var hiddenBuiltins: [String] = []

    private var catalogPersonas: [DylixPersona] = []
    private var retiredBuiltinKeys: Set<String> = []

    public init() { load() }

    // MARK: - Load

    private func loadCatalog() {
        // Try every plausible bundle location for the resource payload.
        var url: URL?
        if let found = Bundle.main.url(forResource: "Builtins", withExtension: "json", subdirectory: "Personas") {
            url = found
        } else if let resource = Bundle.main.resourceURL {
            let candidates = [
                resource.appendingPathComponent("DylixResources/Personas/Builtins.json"),
                resource.appendingPathComponent("Personas/Builtins.json"),
            ]
            url = candidates.first { FileManager.default.fileExists(atPath: $0.path) }
        }
        guard let catalogURL = url,
              let data = try? Data(contentsOf: catalogURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            builtinsMissing = true
            return
        }
        catalogVersion = json["catalogVersion"] as? Int ?? 0
        tailBody = json["tailBody"] as? String ?? ""
        if let template = json["prefixTemplate"] as? String { prefixTemplate = template }
        retiredBuiltinKeys = Set((json["retiredBuiltinKeys"] as? [String]) ?? [])
        if let rows = json["personas"] as? [[String: Any]] {
            let decoder = JSONDecoder()
            catalogPersonas = rows.compactMap { row in
                guard let rowData = try? JSONSerialization.data(withJSONObject: row) else { return nil }
                return try? decoder.decode(DylixPersona.self, from: rowData)
            }
        }
    }

    private func load() {
        loadCatalog()
        let url = Self.storeURL
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              [1, 2, 3].contains(json["schemaVersion"] as? Int ?? 0),
              json["enabled"] is Bool,
              let rows = json["personas"] as? [[String: Any]] else {
            if FileManager.default.fileExists(atPath: url.path) {
                loadError = "人设存储格式异常，原文件已保留。"
            }
            // Fresh install: seed with the catalog builtins.
            personas = catalogPersonas
            enabled = false
            matchingMode = "auto"
            includeDeveloperPrompt = true
            tailEnabled = false
            activeID = nil
            hiddenBuiltins = []
            save()
            return
        }
        let decoder = JSONDecoder()
        var items: [DylixPersona] = rows.compactMap { row in
            guard let rowData = try? JSONSerialization.data(withJSONObject: row) else { return nil }
            return try? decoder.decode(DylixPersona.self, from: rowData)
        }
        // Retired builtins drop out; missing builtins are restored (pinned kept).
        let storedCatalog = json["catalogVersion"] as? Int ?? 0
        if storedCatalog != catalogVersion {
            for builtin in catalogPersonas where !retiredBuiltinKeys.contains(builtin.builtinKey) {
                if let index = items.firstIndex(where: { $0.builtinKey == builtin.builtinKey && !$0.builtinKey.isEmpty }) {
                    // Keep the user's edited copy, but preserve its pinned flag.
                    _ = items[index]
                } else if !(json["hiddenBuiltins"] as? [String] ?? []).contains(builtin.builtinKey) {
                    items.append(builtin)
                }
            }
            items.removeAll { $0.isBuiltin && retiredBuiltinKeys.contains($0.builtinKey) }
        }
        personas = items
        enabled = json["enabled"] as? Bool ?? false
        matchingMode = (json["matchingMode"] as? String) ?? "auto"
        includeDeveloperPrompt = json["includeDeveloperPrompt"] as? Bool ?? true
        tailEnabled = json["tailEnabled"] as? Bool ?? false
        activeID = json["activeID"] as? String
        hiddenBuiltins = json["hiddenBuiltins"] as? [String] ?? []
        catalogVersion = storedCatalog
    }

    // MARK: - Save

    @discardableResult
    private func save() -> Error? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let rows = try personas.map { try encoder.encode($0) }
                .map { try JSONSerialization.jsonObject(with: $0) }
            let state: [String: Any] = [
                "schemaVersion": 3,
                "catalogVersion": catalogVersion,
                "enabled": enabled,
                "personas": rows,
                "activeID": activeID ?? NSNull(),
                "hiddenBuiltins": hiddenBuiltins,
                "tailEnabled": tailEnabled,
                "matchingMode": matchingMode,
                "includeDeveloperPrompt": includeDeveloperPrompt,
            ]
            let data = try JSONSerialization.data(withJSONObject: state, options: .prettyPrinted)
            try FileManager.default.createDirectory(at: Self.storeURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: Self.storeURL, options: .atomic)
            objectWillChange.send()
            return nil
        } catch {
            loadError = error.localizedDescription
            return error
        }
    }

    // MARK: - Queries (TFAIPersonaEngine, simplified to what the UI can know)

    /// Pinned first, then updatedAt desc (TFAIPersonasSorted).
    public var sorted: [DylixPersona] {
        personas.sorted {
            if $0.pinned != $1.pinned { return $0.pinned }
            return $0.updatedAt > $1.updatedAt
        }
    }

    public func persona(id: String?) -> DylixPersona? {
        guard let id else { return nil }
        return personas.first { $0.id == id }
    }

    /// Recommended persona for a model id: highest matchPriority whose
    /// modelPatterns match (substring, case-insensitive) or whose providerIDs
    /// match. Without a model there is no recommendation.
    public func recommended(forModel model: String?, provider: String? = nil) -> DylixPersona? {
        guard let model, !model.isEmpty else { return nil }
        let lower = model.lowercased()
        let candidates = personas.filter { persona in
            persona.modelPatterns.contains { $0.lowercased() == lower || lower.contains($0.lowercased()) }
                || (provider.map { persona.providerIDs.contains($0) } ?? false)
        }
        return candidates.sorted { $0.matchPriority > $1.matchPriority }.first
    }

    /// Effective persona: manual → activeID; auto → recommended for the model.
    public func effective(forModel model: String?, provider: String? = nil) -> DylixPersona? {
        if matchingMode == "auto" { return recommended(forModel: model, provider: provider) }
        return persona(id: activeID)
    }

    public var statusBadge: String {
        if !enabled { return "已关闭" }
        if matchingMode == "auto" { return "自动匹配模型" }
        if let active = persona(id: activeID) { return "（已启用·\(active.name)）" }
        return "未选择生效项"
    }

    /// System text the persona layer would inject (TFAIPersonaEngine.build,
    /// developer-prompt base empty here — see DylixPersonaPreviewView note).
    public func buildSystemText(base: String, forModel model: String? = nil) -> String {
        guard let persona = effective(forModel: model) else {
            return includeDeveloperPrompt ? base : ""
        }
        var system: String
        switch persona.mode {
        case "prepend": system = persona.body + "\n\n" + base
        case "replace": system = persona.body
        default: system = base + "\n\n" + persona.body
        }
        if !persona.replyPrefix.isEmpty {
            system += "\n\n\(prefixTemplate)\(persona.replyPrefix)"
        }
        if tailEnabled, !tailBody.isEmpty {
            system += "\n\n<!-- dylix-persona-tail:begin -->\n\(tailBody)\n<!-- dylix-persona-tail:end -->"
        }
        return system
    }

    // MARK: - Mutations (each persists immediately, like the ObjC store)

    @discardableResult public func setEnabled(_ value: Bool) -> Error? { enabled = value; return save() }
    @discardableResult public func setMatchingMode(_ mode: String) -> Error? { matchingMode = mode; return save() }
    @discardableResult public func setIncludeDeveloperPrompt(_ value: Bool) -> Error? { includeDeveloperPrompt = value; return save() }
    @discardableResult public func setTailEnabled(_ value: Bool) -> Error? { tailEnabled = value; return save() }

    @discardableResult public func activateOnly(_ id: String?) -> Error? { activeID = id; return save() }

    @discardableResult public func setPinned(_ pinned: Bool, id: String) -> Error? {
        guard let index = personas.firstIndex(where: { $0.id == id }) else { return nil }
        personas[index].pinned = pinned
        personas[index].updatedAt = Date().timeIntervalSince1970
        return save()
    }

    @discardableResult public func remove(id: String) -> Error? {
        if activeID == id { activeID = nil }
        personas.removeAll { $0.id == id }
        return save()
    }

    /// Saves a new or edited persona. Names and bodies must be non-empty
    /// (the edit view enforces this before calling).
    @discardableResult public func savePersona(_ persona: DylixPersona) -> Error? {
        if let index = personas.firstIndex(where: { $0.id == persona.id }) {
            var updated = persona
            // Builtin restore keeps the pinned flag (inventory §1.2).
            updated.pinned = personas[index].pinned
            updated.updatedAt = Date().timeIntervalSince1970
            personas[index] = updated
        } else {
            personas.append(persona)
        }
        return save()
    }

    /// Restores a builtin to its catalog text (pinned kept).
    @discardableResult public func resetBuiltin(id: String) -> Error? {
        guard let stored = personas.first(where: { $0.id == id }),
              let catalog = catalogPersonas.first(where: { $0.builtinKey == stored.builtinKey }) else { return nil }
        var restored = catalog
        restored.id = stored.id
        restored.pinned = stored.pinned
        restored.updatedAt = Date().timeIntervalSince1970
        return savePersona(restored)
    }

    /// Re-adds deleted builtins (existing edits untouched).
    @discardableResult public func restoreBuiltins() -> Error? {
        for builtin in catalogPersonas where !retiredBuiltinKeys.contains(builtin.builtinKey) {
            if !personas.contains(where: { $0.builtinKey == builtin.builtinKey && !$0.builtinKey.isEmpty }) {
                personas.append(builtin)
            }
        }
        hiddenBuiltins.removeAll()
        return save()
    }
}
