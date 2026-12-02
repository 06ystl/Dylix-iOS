import Foundation

// MARK: - Dylix session binding
//
// 一个会话的 Dylix 绑定：项目根目录 / 项目 ID / 项目桥回调 / 授权来源。
// 由应用层在会话绑定项目时设置（DylixSessionBindingStore.setBinding），
// 会话解绑或删除时清除。定义表接线（DylixToolContextProvider）与分发
// hook（AIChatViewModel+ConcurrentTools）都从这里取绑定；未设置时两者
// 都按“未绑定项目”处理——定义表只注册不依赖项目的工具，分发 hook 的
// 项目桥工具返回无项目错误，web/memory 等不依赖项目的工具仍可工作。
//
// 注意：这只是 Swift 侧的持有层。真正的项目根目录、TFAIRuntimePolicy、
// 附件授权清单来自 Dylix 的 ObjC 运行时（TFAIRebindRuntime /
// TFAIRuntimePolicy / TFAIReadAttachmentReferences），由应用层在设置
// binding 时把对应的值/回调传进来；本文件不凭空构造它们。

/// 一个会话的 Dylix 绑定（值由应用层在绑定项目时填入）。
final class DylixSessionBinding {
    /// 项目根目录（AIRuntime.root；空 = 未绑定项目）。
    var projectRoot: String
    /// 项目 ID（workspaceToolID 或 projectID；未绑定项目时为 "general"）。
    var projectID: String
    /// 项目桥回调：(name, arguments, completion(result, error))。
    /// 对应 TFAIToolbox.bridge（TFAIRebindRuntime 提供的回调）。
    var projectBridge: ((String, [String: Any], @escaping ([AnyHashable: Any]?, Error?) -> Void) -> Void)?
    /// 当前会话附件授权清单（TFAIReadAttachmentReferences）。
    var attachmentReferencesProvider: (() -> [String: [String: Any]])?
    /// 当前会话的 TFAIRuntimePolicy（授权来源；nil = 默认全不授权）。
    var policyProvider: (() -> TFAIRuntimePolicy?)?

    init(projectRoot: String = "", projectID: String = "general") {
        self.projectRoot = projectRoot
        self.projectID = projectID
    }

    var hasProject: Bool { !projectRoot.isEmpty }

    /// 按绑定造一个后端实例（注入 projectBridge / 附件清单 / 授权来源）。
    func makeBackend() -> DylixObjCToolBackend {
        let backend = DylixObjCToolBackend()
        backend.projectBridge = projectBridge
        backend.attachmentReferencesProvider = attachmentReferencesProvider
        backend.policyProvider = policyProvider
        return backend
    }

    /// [merge-v2 stage3b] 运行时重绑：把 ObjC 路径里
    /// TFAIRebindRuntime / TFProjectAIRuntime.activateSession 给 runtime
    /// 的两样东西装到本 binding 上，供 DylixObjCToolBackend 消费（它在
    /// executeToolbox 里把 projectBridge 设给 TFAIToolbox.bridge、在
    /// sessionGrants 里读 policyProvider——正是 runtime.bridge /
    /// runtime.policy 的对应物）。只填 nil 的项，重复调用不重置已有
    /// bridge/policy（policy 持有本会话授权状态，不能每次新建）。
    ///
    /// - projectBridge：与原版传给 TFAIRebindRuntime 的桥同一实现——
    ///   DXStudioWorkspace(owner, …)，即 AIWorkspaceTool 的导出适配层
    ///   （list/create/clone/select_project 本体，及其余工具转发
    ///   owner 的 editor.aiTool:）。owner 按原版 OpenAISession 的方式
    ///   预置一个以本项目为根的 StudioEditor 并 loadViewIfNeeded，使
    ///   构建类工具（build_project 等经 toolbox.bridge 转发）能落到
    ///   项目编辑器；create/clone/select 之后 AIWorkspaceTool 会把
    ///   owner 的 editor 换成新项目的编辑器，与原版一致。
    ///   DXStudioWorkspace 断言主线程，桥内先切主队列——与
    ///   StudioEditor、Remote 两个原版桥的调度方式相同。
    /// - policyProvider：与 activateSession: 相同构造的
    ///   TFAIRuntimePolicy(root, projectID, sessionID)；binding 持有
    ///   唯一实例，provider 恒返回它。
    func rebindRuntime(sessionID: String) {
        if projectBridge == nil {
            let owner = NSMutableDictionary()
            let editor = StudioEditor()
            editor.root = projectRoot
            editor.loadViewIfNeeded()
            owner["editor"] = editor
            projectBridge = { name, arguments, completion in
                DispatchQueue.main.async {
                    DXStudioWorkspace(owner, name, arguments) { result, error in
                        completion(result, error)
                    }
                }
            }
        }
        if policyProvider == nil {
            let policy = TFAIRuntimePolicy(root: projectRoot,
                                            projectID: projectID,
                                            sessionID: sessionID)
            policyProvider = { policy }
        }
    }
}

/// 按 sessionID 持有绑定。内存持有 + 落盘关联表（merge-v2 stage2b）：
/// setBinding 写入带项目的绑定时，把 (projectRoot, projectID) 一并落盘
/// ——字段与 ObjC 侧会话记录的 projectRoot / associatedProjectID 是同一
/// 套语义，只是 Swift 侧（底座 Agent 路径）自己的存储，两条路径各自
/// 自洽、不互相同步（对照表 §7.2 的定案）。binding(for:) 在内存未命中
/// 时按落盘表重建，所以 App 重启后从全局会话列表重开已绑定会话，项目
/// 上下文自动恢复，不必等工作区页面再调一次 setBinding。
/// projectBridge / policyProvider / attachmentReferencesProvider 是
/// 运行时回调，无法落盘，重建的绑定里为 nil（projectBridge /
/// policyProvider 由项目工作区打开会话时 rebindRuntime 重新绑定填入，
/// 见 stage3b；从全局会话列表直接重开的会话在进入其项目工作区前
/// 保持 nil）；projectRoot / projectID 足以让定义门控与分发 context 命中
/// 正确项目，TFAIToolbox 本体按 (root, projectID, sessionID) 现造。
/// 已删除会话的落盘条目是惰性的：sessionID 是 UUID、不会复用，且只有
/// 再次按该 ID 读绑定时才会被触及。
enum DylixSessionBindingStore {
    private static var bindings: [String: DylixSessionBinding] = [:]
    private static let lock = NSLock()

    /// 落盘关联表：UserDefaults["DylixSessionProjectBindings.v1"]
    /// = [sessionID: ["projectRoot": …, "projectID": …]]。
    private static let persistedKey = "DylixSessionProjectBindings.v1"

    static let didChange = Notification.Name("DylixSessionProjectBindingChanged")

    static func binding(for sessionID: String?) -> DylixSessionBinding? {
        guard let sessionID else { return nil }
        lock.lock()
        let cached = bindings[sessionID]
        let record = persistedTable()[sessionID]
        lock.unlock()
        guard let record, let projectID = record["projectID"], let savedRoot = record["projectRoot"] else { return nil }
        // Resolve by identity after directory migration, restore, or rename.
        guard let root = DylixProjectStore.resolveProjectRoot(id: projectID, preferredPath: savedRoot) else { return nil }
        if let cached, cached.projectRoot == root.path { return cached }
        let restored = DylixSessionBinding(projectRoot: root.path, projectID: projectID)
        lock.lock(); defer { lock.unlock() }
        guard persistedTable()[sessionID] == record else { return nil }
        if let current = bindings[sessionID], current.projectRoot == root.path { return current }
        bindings[sessionID] = restored
        return restored
    }

    static func projectName(for sessionID: String) -> String? {
        guard let binding = binding(for: sessionID) else { return nil }
        return DylixProjectStore.displayName(at: URL(fileURLWithPath: binding.projectRoot))
    }

    static func sessionIDs(for projectID: String) -> Set<String> {
        lock.lock(); defer { lock.unlock() }
        return Set(persistedTable().compactMap { $0.value["projectID"] == projectID ? $0.key : nil })
    }

    static func setBinding(_ binding: DylixSessionBinding?, for sessionID: String) {
        lock.lock()
        bindings[sessionID] = binding
        var table = persistedTable()
        let previous = table[sessionID]
        if let binding, binding.hasProject {
            table[sessionID] = ["projectRoot": binding.projectRoot, "projectID": binding.projectID]
        } else {
            table.removeValue(forKey: sessionID)
        }
        let changed = previous != table[sessionID]
        if changed { UserDefaults.standard.set(table, forKey: persistedKey) }
        lock.unlock()
        guard changed else { return }
        DylixFsRouter.shared.unbindProject(sessionId: sessionID)
        DispatchQueue.main.async { NotificationCenter.default.post(name: didChange, object: sessionID) }
    }

    private static func persistedTable() -> [String: [String: String]] {
        UserDefaults.standard.dictionary(forKey: persistedKey)
            as? [String: [String: String]] ?? [:]
    }
}
