import Foundation
import Observation

public struct A2UIComponentNode: Equatable, Identifiable, Sendable {
    public let id: String
    public let componentName: String
    public let props: [String: JSONValue]

    public init(id: String, componentName: String, props: [String: JSONValue]) {
        self.id = id
        self.componentName = componentName
        self.props = props
    }
}

public struct FallbackDiagnostic: Identifiable, Equatable, Sendable {
    public let id: String
    public let code: String
    public let title: String
    public let detail: String
    public let nodeId: String?
    public let seq: Int?

    public init(
        id: String = UUID().uuidString,
        code: String,
        title: String,
        detail: String,
        nodeId: String? = nil,
        seq: Int? = nil
    ) {
        self.id = id
        self.code = code
        self.title = title
        self.detail = detail
        self.nodeId = nodeId
        self.seq = seq
    }
}

public struct A2UISurfaceState: Equatable, Sendable {
    public let surfaceId: String
    public var rootId: String?
    public var catalogId: String?
    public var isRendering: Bool = false
    public var components: [String: A2UIComponentNode] = [:]
    public var nodeFallbacks: [String: FallbackDiagnostic] = [:]
    public var surfaceFallback: FallbackDiagnostic?
    public var dataModel: JSONValue = .object([:])

    public init(surfaceId: String) {
        self.surfaceId = surfaceId
    }
}

public enum RunLifecycleState: String, Equatable, Sendable {
    case idle
    case running
    case finished
    case stopped
    case error
}

/// AG-UI + A2UI 1.0 端侧状态机。
/// 负责消费下行事件流、维护扁平组件表与 JSON Pointer 数据模型、驱动本地 60fps 零网络重排、
/// 并对一切未知组件、Host Chrome 伪造与乱序 `seq` 实施确定性安全隔离。
@Observable
@MainActor
public final class A2UISurfaceStore {
    public var lifecycle: RunLifecycleState = .idle
    public var activeThreadId: String?
    public var activeRunId: String?
    public var activeSurfaceId: String?
    public var lastSeq: Int = 0
    public var processedEventCount: Int = 0

    public var reasoningText: String = ""
    public var assistantMessage: String = ""

    public var surfaces: [String: A2UISurfaceState] = [:]
    public var diagnostics: [FallbackDiagnostic] = []
    public var privacyAudit: PrivacyAuditRecord?

    public var localRescoreCount: Int = 0
    public var networkRequestCount: Int = 0
    public var lastActionBanner: String?

    /// 撤销栈：记录被左滑淘汰的 item ID，支持一键撤销。
    public var eliminationUndoStack: [String] = []

    /// 仅由宿主 UI 驱动的危险删除确认弹窗状态（严禁模型通过 A2UI 触发或绕过）。
    public var isDestructiveConfirmPresented: Bool = false
    public var deletedItemIds: Set<String> = []

    private var activeTask: Task<Void, Never>?

    public init() {}

    public var activeSurface: A2UISurfaceState? {
        guard let id = activeSurfaceId else { return nil }
        return surfaces[id]
    }

    public func reset(keepAudit: Bool = false) {
        activeTask?.cancel()
        activeTask = nil
        lifecycle = .idle
        activeThreadId = nil
        activeRunId = nil
        activeSurfaceId = nil
        lastSeq = 0
        processedEventCount = 0
        reasoningText = ""
        assistantMessage = ""
        surfaces = [:]
        diagnostics = []
        eliminationUndoStack = []
        isDestructiveConfirmPresented = false
        deletedItemIds = []
        lastActionBanner = nil
        if !keepAudit {
            privacyAudit = nil
        }
    }

    /// 离线一键回放黄金场景（零 API Key、零网络请求）。
    public func replayGoldenScenario(
        _ scenario: BuiltInFixtures.GoldenScenario,
        frameDelayNanoseconds: UInt64 = 90_000_000
    ) {
        reset(keepAudit: false)
        if let prepared = try? PrivacyFirewall.prepareAuthorizedOutboundData(
            payload: scenario.outboundPayload,
            modeDescription: "离线 JSONL 回放（模拟外发审计）"
        ) {
            privacyAudit = prepared.audit
        }

        let stream = JSONLReplayPlayer.replayStream(
            jsonl: scenario.jsonl,
            frameDelayNanoseconds: frameDelayNanoseconds
        )
        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                for try await event in stream {
                    if Task.isCancelled { break }
                    self.ingest(event: event)
                }
            } catch {
                self.recordProtocolFailure(error)
            }
        }
    }

    /// 同步立即回放 JSONL（适合单元测试与即时切换）。
    public func replaySynchronously(jsonl: String) {
        reset(keepAudit: true)
        do {
            let events = try JSONLReplayPlayer.parseEvents(jsonl: jsonl)
            for event in events {
                ingest(event: event)
            }
        } catch {
            recordProtocolFailure(error)
        }
    }

    /// 注入混沌流式安全反例，用于验证宿主确定性降级绝不闪退。
    public func runChaosStreamCase(_ chaosCase: BuiltInFixtures.ChaosStreamCase) {
        reset(keepAudit: true)
        replaySynchronously(jsonl: chaosCase.jsonl)
    }

    /// 连接真实服务端（POST /v1/runs/stream SSE 下行），强制先过端侧 PrivacyFirewall。
    public func startRemoteRun(baseURL: URL, payload: OutboundPrivacyPayload) {
        reset(keepAudit: false)
        let client = AgUiClient(baseURL: baseURL)
        do {
            let (audit, stream) = try client.streamRun(payload: payload)
            privacyAudit = audit
            networkRequestCount += 1
            activeTask = Task { [weak self] in
                guard let self else { return }
                do {
                    for try await event in stream {
                        if Task.isCancelled { break }
                        self.ingest(event: event)
                    }
                } catch {
                    self.recordProtocolFailure(error)
                }
            }
        } catch {
            recordProtocolFailure(error)
        }
    }

    // MARK: - 核心 AG-UI / A2UI 1.0 事件消费

    public func ingest(event: AgUiEvent) {
        // 1. 严格单调 seq 断层 / 重复检测
        if event.seq <= lastSeq {
            let diag = FallbackDiagnostic(
                code: "NON_MONOTONIC_SEQ:\(event.seq)<=\(lastSeq)",
                title: "检测到异常事件序号",
                detail: "收到 seq=\(event.seq)，未大于上一条 seq=\(lastSeq)，已安全拦截并阻止状态污染。",
                seq: event.seq
            )
            diagnostics.append(diag)
            lifecycle = .error
            if let sid = activeSurfaceId, var surface = surfaces[sid] {
                surface.surfaceFallback = diag
                surfaces[sid] = surface
            } else {
                let sid = activeSurfaceId ?? "surf_protocol_guard"
                var surface = surfaces[sid] ?? A2UISurfaceState(surfaceId: sid)
                surface.surfaceFallback = diag
                surface.isRendering = true
                surfaces[sid] = surface
                activeSurfaceId = sid
            }
            return
        }

        lastSeq = event.seq
        processedEventCount += 1
        if let threadId = event.threadId { activeThreadId = threadId }
        if let runId = event.runId { activeRunId = runId }

        switch event.type {
        case .runStarted:
            lifecycle = .running

        case .runFinished:
            if lifecycle != .error {
                lifecycle = .finished
            }

        case .runError:
            lifecycle = .error
            let diag = FallbackDiagnostic(
                code: event.code ?? "RUN_ERROR",
                title: "服务端运行错误",
                detail: event.message ?? "远端执行中断，当前界面已保持安全降级状态。",
                seq: event.seq
            )
            diagnostics.append(diag)
            attachSurfaceFallback(diag)

        case .textMessageStart:
            assistantMessage = ""

        case .textMessageContent:
            if let delta = event.delta {
                assistantMessage += delta
            }

        case .textMessageEnd:
            break

        case .stateSnapshot:
            if let snapshot = event.snapshot, let sid = activeSurfaceId {
                updateSurface(sid) { surface in
                    surface.dataModel = snapshot
                    recomputeDerivedData(for: &surface)
                }
            }

        case .stateDelta:
            if let patches = event.patches, let sid = activeSurfaceId {
                updateSurface(sid) { surface in
                    for patch in patches {
                        switch patch.op {
                        case .add, .replace:
                            if let val = patch.value {
                                surface.dataModel = JSONPointer.setting(val, at: patch.path, in: surface.dataModel)
                            }
                        case .remove:
                            surface.dataModel = JSONPointer.removing(at: patch.path, in: surface.dataModel)
                        }
                    }
                    recomputeDerivedData(for: &surface)
                }
            }

        case .custom:
            handleCustomEvent(event)
        }
    }

    private func handleCustomEvent(_ event: AgUiEvent) {
        guard let name = event.name else {
            let diag = FallbackDiagnostic(
                code: "UNKNOWN_CUSTOM_NAMESPACE:<missing>",
                title: "未知扩展命名空间",
                detail: "CUSTOM 事件缺少 name 字段，已安全忽略。",
                seq: event.seq
            )
            diagnostics.append(diag)
            return
        }

        switch name {
        case AgUiCustomNamespace.reasoningV1.rawValue:
            if let delta = event.value?.objectValue?["delta"]?.stringValue {
                if !reasoningText.isEmpty { reasoningText += "\n" }
                reasoningText += delta
            }

        case AgUiCustomNamespace.a2uiV1.rawValue:
            handleA2UIMessage(event.value, seq: event.seq)

        default:
            let diag = FallbackDiagnostic(
                code: "UNKNOWN_CUSTOM_NAMESPACE:\(name)",
                title: "未注册的 CUSTOM 命名空间",
                detail: "命名空间 \(name) 不在协议白名单内，已拦截。",
                seq: event.seq
            )
            diagnostics.append(diag)
        }
    }

    private func handleA2UIMessage(_ payload: JSONValue?, seq: Int) {
        guard case .object(let dict) = payload, dict.count == 1, let (kind, body) = dict.first else {
            let diag = FallbackDiagnostic(
                code: "A2UI_ENVELOPE_MUST_HAVE_SINGLE_KEY",
                title: "畸形 A2UI 载荷",
                detail: "rollmorph.a2ui.v1 必须且只能包含一个 A2UI 1.0 消息键。",
                seq: seq
            )
            diagnostics.append(diag)
            attachSurfaceFallback(diag)
            return
        }

        switch kind {
        case "surfaceUpdate":
            handleSurfaceUpdate(body, seq: seq)
        case "dataModelUpdate":
            handleDataModelUpdate(body, seq: seq)
        case "beginRendering":
            handleBeginRendering(body, seq: seq)
        case "deleteSurface":
            if let sid = body.objectValue?["surfaceId"]?.stringValue {
                surfaces.removeValue(forKey: sid)
                if activeSurfaceId == sid {
                    activeSurfaceId = surfaces.keys.sorted().first
                }
            }
        default:
            let diag = FallbackDiagnostic(
                code: "UNKNOWN_A2UI_MESSAGE:\(kind)",
                title: "未知 A2UI 指令",
                detail: "收到未声明的 A2UI 指令 \(kind)，已安全忽略。",
                seq: seq
            )
            diagnostics.append(diag)
        }
    }

    private func handleSurfaceUpdate(_ body: JSONValue, seq: Int) {
        guard let obj = body.objectValue,
              let surfaceId = obj["surfaceId"]?.stringValue,
              let rawComponents = obj["components"]?.arrayValue else {
            let diag = FallbackDiagnostic(
                code: "MALFORMED_SURFACE_UPDATE",
                title: "畸形 surfaceUpdate 载荷",
                detail: "缺少 surfaceId 或 components 数组。",
                seq: seq
            )
            diagnostics.append(diag)
            attachSurfaceFallback(diag)
            return
        }

        activeSurfaceId = surfaceId
        updateSurface(surfaceId) { surface in
            for rawNode in rawComponents {
                guard let nodeObj = rawNode.objectValue,
                      let nodeId = nodeObj["id"]?.stringValue,
                      let wrapper = nodeObj["component"]?.objectValue,
                      wrapper.count == 1,
                      let (compName, compPropsValue) = wrapper.first else {
                    let nodeId = rawNode.objectValue?["id"]?.stringValue ?? "unknown"
                    let diag = FallbackDiagnostic(
                        code: "INVALID_COMPONENT_WRAPPER:\(nodeId)",
                        title: "组件封装格式无效",
                        detail: "节点 \(nodeId) 的 component 对象不合法，已降级为兜底错误卡。",
                        nodeId: nodeId,
                        seq: seq
                    )
                    surface.nodeFallbacks[nodeId] = diag
                    diagnostics.append(diag)
                    continue
                }

                let props = compPropsValue.objectValue ?? [:]
                let validation = CatalogRegistry.validate(componentName: compName, props: props)
                switch validation {
                case .allowed:
                    surface.components[nodeId] = A2UIComponentNode(
                        id: nodeId,
                        componentName: compName,
                        props: props
                    )
                    surface.nodeFallbacks.removeValue(forKey: nodeId)

                case .hostChromeForbidden(let forbidden):
                    let diag = FallbackDiagnostic(
                        code: validation.errorCode ?? "HOST_CHROME_FORBIDDEN_IN_CATALOG:\(forbidden)",
                        title: "已拦截越权伪造宿主组件",
                        detail: "模型试图通过 A2UI 渲染宿主专有安全组件「\(forbidden)」。安全边界已拦截该节点，绝不交出控制权。",
                        nodeId: nodeId,
                        seq: seq
                    )
                    surface.components.removeValue(forKey: nodeId)
                    surface.nodeFallbacks[nodeId] = diag
                    diagnostics.append(diag)

                case .unknownComponent(let unknown):
                    let diag = FallbackDiagnostic(
                        code: validation.errorCode ?? "UNKNOWN_A2UI_COMPONENT:\(unknown)",
                        title: "已拦截未注册组件",
                        detail: "组件「\(unknown)」不在 rollmorph.catalog.v1 白名单内，已安全降级为 FallbackErrorCard。",
                        nodeId: nodeId,
                        seq: seq
                    )
                    surface.components.removeValue(forKey: nodeId)
                    surface.nodeFallbacks[nodeId] = diag
                    diagnostics.append(diag)

                case .missingRequiredProp(let component, let prop):
                    let diag = FallbackDiagnostic(
                        code: validation.errorCode ?? "MISSING_REQUIRED_PROP:\(component).\(prop)",
                        title: "组件缺少必填属性",
                        detail: "组件 \(component) 缺少必填属性 \(prop)，已安全降级展示。",
                        nodeId: nodeId,
                        seq: seq
                    )
                    surface.components.removeValue(forKey: nodeId)
                    surface.nodeFallbacks[nodeId] = diag
                    diagnostics.append(diag)
                }
            }
        }
    }

    private func handleDataModelUpdate(_ body: JSONValue, seq: Int) {
        guard let obj = body.objectValue,
              let surfaceId = obj["surfaceId"]?.stringValue,
              let path = obj["path"]?.stringValue,
              let value = obj["value"] else {
            let diag = FallbackDiagnostic(
                code: "MALFORMED_DATA_MODEL_UPDATE",
                title: "畸形 dataModelUpdate",
                detail: "缺少 surfaceId、path 或 value。",
                seq: seq
            )
            diagnostics.append(diag)
            return
        }

        guard path.hasPrefix("/") else {
            let diag = FallbackDiagnostic(
                code: "INVALID_JSON_POINTER:\(path)",
                title: "非法 JSON Pointer",
                detail: "数据路径 \(path) 未以 '/' 开头，已拒绝写入。",
                seq: seq
            )
            diagnostics.append(diag)
            return
        }

        // 零原图防线：/items 中每个条目必须携带合法不透明 asset:// Token
        if path == "/items", let itemsArray = value.arrayValue {
            for item in itemsArray {
                let token = item.objectValue?["assetToken"]?.stringValue ?? ""
                if !PrivacyFirewall.isValidOpaqueAssetToken(token) {
                    let diag = FallbackDiagnostic(
                        code: "INVALID_ASSET_TOKEN:\(token)",
                        title: "拦截非不透明图片标识",
                        detail: "下行 /items 包含非法图片路径 \(token)，仅允许 asset://<batch>/<item>。",
                        seq: seq
                    )
                    diagnostics.append(diag)
                    attachSurfaceFallback(diag)
                    return
                }
            }
        }

        activeSurfaceId = surfaceId
        updateSurface(surfaceId) { surface in
            surface.dataModel = JSONPointer.setting(value, at: path, in: surface.dataModel)
            recomputeDerivedData(for: &surface)
        }
    }

    private func handleBeginRendering(_ body: JSONValue, seq: Int) {
        guard let obj = body.objectValue,
              let surfaceId = obj["surfaceId"]?.stringValue,
              let root = obj["root"]?.stringValue,
              let catalogId = obj["catalogId"]?.stringValue else {
            let diag = FallbackDiagnostic(
                code: "MALFORMED_BEGIN_RENDERING",
                title: "畸形 beginRendering",
                detail: "缺少 surfaceId、root 或 catalogId。",
                seq: seq
            )
            diagnostics.append(diag)
            attachSurfaceFallback(diag)
            return
        }

        activeSurfaceId = surfaceId
        updateSurface(surfaceId) { surface in
            surface.rootId = root
            surface.catalogId = catalogId
            surface.isRendering = true

            if catalogId != CatalogRegistry.catalogId {
                let diag = FallbackDiagnostic(
                    code: "CATALOG_ID_MISMATCH:\(catalogId)",
                    title: "Catalog 版本不匹配",
                    detail: "期望 \(CatalogRegistry.catalogId)，实际收到 \(catalogId)。",
                    seq: seq
                )
                surface.surfaceFallback = diag
                diagnostics.append(diag)
                return
            }

            let hasRootNode = surface.components[root] != nil
            let hasRootFallback = surface.nodeFallbacks[root] != nil

            if !hasRootNode && !hasRootFallback {
                let diag = FallbackDiagnostic(
                    code: "MISSING_ROOT_COMPONENT:\(surfaceId).\(root)",
                    title: "缺少显式 root 根节点",
                    detail: "beginRendering 指向的根节点「\(root)」未在扁平组件表中定义，已切换至兜底错误卡。",
                    nodeId: root,
                    seq: seq
                )
                surface.surfaceFallback = diag
                diagnostics.append(diag)
                return
            }

            // 校验 Stack 悬空子引用
            for (nodeId, node) in surface.components where node.componentName == "Stack" {
                let children = node.props["children"]?.arrayValue?.compactMap(\.stringValue) ?? []
                for childId in children {
                    if surface.components[childId] == nil && surface.nodeFallbacks[childId] == nil {
                        let diag = FallbackDiagnostic(
                            code: "DANGLING_CHILD_REF:\(nodeId)->\(childId)",
                            title: "组件树存在悬空引用",
                            detail: "容器 \(nodeId) 引用了不存在的子节点 \(childId)。",
                            nodeId: childId,
                            seq: seq
                        )
                        surface.nodeFallbacks[childId] = diag
                        diagnostics.append(diag)
                    }
                }
            }

            recomputeDerivedData(for: &surface)
        }
    }

    // MARK: - 本地 60fps 零网络交互与 JSON Pointer 查询

    public func value(at pointer: String, in surfaceId: String? = nil) -> JSONValue? {
        let sid = surfaceId ?? activeSurfaceId
        guard let sid, let surface = surfaces[sid] else { return nil }
        return JSONPointer.value(at: pointer, in: surface.dataModel)
    }

    public func scoringExpression(in surfaceId: String? = nil, path: String = "/scoring") -> ScoringExpression? {
        guard let val = value(at: path, in: surfaceId) else { return nil }
        return try? val.decode(ScoringExpression.self)
    }

    public func candidateItems(in surfaceId: String? = nil, path: String = "/items") -> [CandidateItem] {
        guard let val = value(at: path, in: surfaceId) else { return [] }
        return (try? val.decode([CandidateItem].self)) ?? []
    }

    public func weights(in surfaceId: String? = nil, path: String = "/weights") -> [String: Double] {
        guard let obj = value(at: path, in: surfaceId)?.objectValue else { return [:] }
        var map: [String: Double] = [:]
        for (k, v) in obj {
            if let num = v.doubleValue {
                map[k] = num
            }
        }
        return map
    }

    public func selectedEliminatedIds(in surfaceId: String? = nil, path: String = "/selection") -> Set<String> {
        let arr = value(at: "\(path)/eliminatedIds", in: surfaceId)?.arrayValue ?? []
        return Set(arr.compactMap(\.stringValue))
    }

    public func rankedCandidates(
        in surfaceId: String? = nil,
        itemsPath: String = "/items",
        scoringPath: String = "/scoring",
        weightsPath: String = "/weights"
    ) -> [RankedCandidate] {
        let items = candidateItems(in: surfaceId, path: itemsPath)
        guard let scoring = scoringExpression(in: surfaceId, path: scoringPath) else { return [] }
        let currentWeights = weights(in: surfaceId, path: weightsPath)
        return (try? ScoringEngine.rankItems(items, scoring: scoring, weightsOverride: currentWeights)) ?? []
    }

    /// 拖动权重滑块：纯本地 60fps 重算排位，绝不发起任何网络请求！
    public func updateWeight(
        key: String,
        value newWeight: Double,
        surfaceId: String? = nil,
        weightsPath: String = "/weights"
    ) {
        let sid = surfaceId ?? activeSurfaceId
        guard let sid else { return }
        let clamped = newWeight.isFinite ? max(0.0, min(1.0, newWeight)) : 0.0
        updateSurface(sid) { surface in
            surface.dataModel = JSONPointer.setting(.number(clamped), at: "\(weightsPath)/\(key)", in: surface.dataModel)
            recomputeDerivedData(for: &surface)
        }
        localRescoreCount += 1
    }

    /// 端侧快速开关硬过滤（例如「仅看 800 元以内」）。
    public func setHardFilters(_ filters: [HardFilter], surfaceId: String? = nil, scoringPath: String = "/scoring") {
        let sid = surfaceId ?? activeSurfaceId
        guard let sid, let encoded = try? JSONValue.fromEncodable(filters) else { return }
        updateSurface(sid) { surface in
            surface.dataModel = JSONPointer.setting(encoded, at: "\(scoringPath)/hardFilters", in: surface.dataModel)
            recomputeDerivedData(for: &surface)
        }
        localRescoreCount += 1
    }

    /// 左滑淘汰候选项：本地立即重排并更新待清理列表，记录撤销栈。
    public func eliminateItem(id itemId: String, surfaceId: String? = nil) {
        let sid = surfaceId ?? activeSurfaceId
        guard let sid else { return }
        setItemEliminated(itemId: itemId, eliminated: true, surfaceId: sid)
        if eliminationUndoStack.last != itemId {
            eliminationUndoStack.append(itemId)
        }
    }

    /// 恢复已淘汰候选项。
    public func restoreItem(id itemId: String, surfaceId: String? = nil) {
        let sid = surfaceId ?? activeSurfaceId
        guard let sid else { return }
        setItemEliminated(itemId: itemId, eliminated: false, surfaceId: sid)
        eliminationUndoStack.removeAll { $0 == itemId }
    }

    public func toggleSelectionEliminated(id itemId: String, surfaceId: String? = nil) {
        let sid = surfaceId ?? activeSurfaceId
        guard let sid else { return }
        let items = candidateItems(in: sid)
        let isCurrentlyEliminated = items.first(where: { $0.id == itemId })?.eliminated ?? false
        let inSelection = selectedEliminatedIds(in: sid).contains(itemId)
        if isCurrentlyEliminated || inSelection {
            restoreItem(id: itemId, surfaceId: sid)
        } else {
            eliminateItem(id: itemId, surfaceId: sid)
        }
    }

    public func undoLastElimination(surfaceId: String? = nil) {
        guard let last = eliminationUndoStack.popLast() else { return }
        restoreItem(id: last, surfaceId: surfaceId)
    }

    /// 供宿主 `DestructiveConfirmSheet` 使用：汇总当前待移入「最近删除」的候选列表。
    public var pendingDestructiveItems: [CandidateItem] {
        guard let sid = activeSurfaceId else { return [] }
        let items = candidateItems(in: sid)
        let selectedIds = selectedEliminatedIds(in: sid)
        return items.filter { ($0.eliminated || selectedIds.contains($0.id)) && !deletedItemIds.contains($0.id) }
    }

    /// 仅由宿主外壳按钮调用，打开独立确认弹窗。
    public func requestHostDestructiveConfirmation() {
        guard !pendingDestructiveItems.isEmpty else { return }
        isDestructiveConfirmPresented = true
    }

    /// 用户在宿主独立确认弹窗点击确认后执行（本地模拟移入「最近删除」）。
    public func confirmHostDestructiveDeletion() {
        let ids = pendingDestructiveItems.map(\.id)
        for id in ids {
            deletedItemIds.insert(id)
        }
        isDestructiveConfirmPresented = false
        lastActionBanner = "已将 \(ids.count) 张废片安全移入本地「最近删除」（0 字节原图出手机）"
    }

    /// 生成可复制/可朗读的一句话决策摘要。
    public func buildDecisionSummaryText() -> String {
        let ranked = rankedCandidates().filter { !$0.eliminated && !$0.filteredOut }
        if let top = ranked.first {
            let scoreText = String(format: "%.1f", top.score)
            if !assistantMessage.isEmpty {
                return "当前综合第一：\(top.label)（\(scoreText) 分）。\(assistantMessage)"
            }
            return "当前综合第一：\(top.label)（\(scoreText) 分），共 \(ranked.count) 项活跃候选。"
        }
        return assistantMessage.isEmpty ? "暂无可朗读的决策摘要。" : assistantMessage
    }

    // MARK: - 内部工具

    private func setItemEliminated(itemId: String, eliminated: Bool, surfaceId: String) {
        updateSurface(surfaceId) { surface in
            var items = (try? JSONPointer.value(at: "/items", in: surface.dataModel)?.decode([CandidateItem].self)) ?? []
            for idx in items.indices where items[idx].id == itemId {
                items[idx].eliminated = eliminated
            }
            if let encodedItems = try? JSONValue.fromEncodable(items) {
                surface.dataModel = JSONPointer.setting(encodedItems, at: "/items", in: surface.dataModel)
            }

            var selected = Set(
                (JSONPointer.value(at: "/selection/eliminatedIds", in: surface.dataModel)?.arrayValue ?? [])
                    .compactMap(\.stringValue)
            )
            if eliminated {
                selected.insert(itemId)
            } else {
                selected.remove(itemId)
            }
            let sortedIds = selected.sorted().map { JSONValue.string($0) }
            surface.dataModel = JSONPointer.setting(
                .object(["eliminatedIds": .array(sortedIds)]),
                at: "/selection",
                in: surface.dataModel
            )

            recomputeDerivedData(for: &surface)
        }
        localRescoreCount += 1
    }

    private func updateSurface(_ surfaceId: String, mutate: (inout A2UISurfaceState) -> Void) {
        var surface = surfaces[surfaceId] ?? A2UISurfaceState(surfaceId: surfaceId)
        mutate(&surface)
        surfaces[surfaceId] = surface
    }

    private func attachSurfaceFallback(_ diag: FallbackDiagnostic) {
        let sid = activeSurfaceId ?? "surf_error"
        activeSurfaceId = sid
        updateSurface(sid) { surface in
            surface.surfaceFallback = diag
            surface.isRendering = true
        }
    }

    private func recordProtocolFailure(_ error: Error) {
        lifecycle = .error
        let code: String
        if let protoErr = error as? AgUiProtocolError {
            code = protoErr.code
        } else if let fwErr = error as? PrivacyFirewallError {
            code = fwErr.codes.first ?? "PRIVACY_FIREWALL_BLOCKED"
        } else {
            code = "RUNTIME_ERROR"
        }
        let diag = FallbackDiagnostic(
            code: code,
            title: "安全边界已拦截异常",
            detail: error.localizedDescription
        )
        diagnostics.append(diag)
        attachSurfaceFallback(diag)
    }

    private func recomputeDerivedData(for surface: inout A2UISurfaceState) {
        guard let scoringVal = JSONPointer.value(at: "/scoring", in: surface.dataModel),
              let scoring = try? scoringVal.decode(ScoringExpression.self),
              let itemsVal = JSONPointer.value(at: "/items", in: surface.dataModel),
              let items = try? itemsVal.decode([CandidateItem].self) else {
            return
        }

        var weightMap: [String: Double] = [:]
        if let weightObj = JSONPointer.value(at: "/weights", in: surface.dataModel)?.objectValue {
            for (k, v) in weightObj {
                if let n = v.doubleValue { weightMap[k] = n }
            }
        }

        guard let ranked = try? ScoringEngine.rankItems(items, scoring: scoring, weightsOverride: weightMap) else {
            return
        }

        var scoresDict: [String: JSONValue] = [:]
        for item in ranked {
            scoresDict[item.id] = .number(item.score)
        }

        let active = ranked.filter { !$0.eliminated && !$0.filteredOut }
        let topLabel = active.first?.label ?? "暂无候选"
        let topScore = active.first?.score ?? 0

        let computed: JSONValue = .object([
            "topItemLabel": .string(topLabel),
            "topItemScore": .number(topScore),
            "scores": .object(scoresDict),
            "activeCount": .number(Double(active.count)),
            "eliminatedCount": .number(Double(ranked.filter(\.eliminated).count))
        ])
        surface.dataModel = JSONPointer.setting(computed, at: "/computed", in: surface.dataModel)
    }
}
