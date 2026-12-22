import Foundation

// MARK: - Appearance & Fallback Error Models

public enum FolioThemePreference: String, Codable, Sendable, CaseIterable {
    case system
    case light
    case dark

    public var label: String {
        switch self {
        case .dark: return "暗房黑"
        case .light: return "展馆白"
        case .system: return "跟随系统"
        }
    }
}

public enum UndoActionKind: String, Sendable, Equatable {
    case relayout
    case lock
    case cull
    case restore
    case importBatch
    case reset

    public var undoTitle: String {
        switch self {
        case .relayout: return "撤销重排"
        case .lock: return "撤销锁定"
        case .cull: return "撤销移入废片"
        case .restore: return "撤销恢复照片"
        case .importBatch: return "撤销导入"
        case .reset: return "撤销恢复样片"
        }
    }
}

public enum OutboundTransmissionState: Sendable, Equatable {
    case localPreflight
    case blocked(reasons: [String])
    case sending(host: String)
    case unconfirmedTimeout(host: String, reason: String)
    case serverConfirmed(host: String, sentBytes: Int, frameCount: Int, at: Date)

    public var statusTitle: String {
        switch self {
        case .localPreflight: return "本地预检 · 尚未发送"
        case .blocked: return "已阻止发送"
        case .sending: return "正在发送摘要…"
        case .unconfirmedTimeout: return "未收到确认"
        case .serverConfirmed: return "服务已响应"
        }
    }
}

public struct ChaosSelfTestItemResult: Sendable, Equatable, Identifiable {
    public var id: String { testCase.rawValue }
    public let testCase: BuiltInFixtures.ChaosCase
    public let passed: Bool
    public let primaryErrorCode: String?
    public let snapshotPreserved: Bool
    public let detail: String

    public init(
        testCase: BuiltInFixtures.ChaosCase,
        passed: Bool,
        primaryErrorCode: String?,
        snapshotPreserved: Bool,
        detail: String
    ) {
        self.testCase = testCase
        self.passed = passed
        self.primaryErrorCode = primaryErrorCode
        self.snapshotPreserved = snapshotPreserved
        self.detail = detail
    }
}

public struct FallbackErrorAlert: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let code: String
    public let title: String
    public let detail: String
    public let rolledBack: Bool
    public let timestamp: Date

    public init(
        id: UUID = UUID(),
        code: String,
        title: String,
        detail: String,
        rolledBack: Bool = true,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.code = code
        self.title = title
        self.detail = detail
        self.rolledBack = rolledBack
        self.timestamp = timestamp
    }
}

// MARK: - Transactional Persisted Folio Snapshot

public struct FolioSnapshot: Codable, Sendable, Equatable {
    public var tripId: String
    public var threadId: String
    public var surfaceId: String
    public var rootComponentId: String
    public var title: String
    public var narrativeAnchor: String?
    public var narrativeStyle: NarrativeStyle
    public var publishMode: PublishMode
    public var whitespaceScale: Double
    public var frames: [SemanticFrame]
    public var palette: [String]
    public var components: [String: A2UIComponentNode]
    public var dataModel: JSONValue
    public var lockedAssets: [String: LockedAssetRecord]
    public var gradeStrategy: GroupGradePlan?
    public var lastAssistantSummary: String
    public var lastReasoning: String
    public var userConfirmedAudit: Bool
    public var themePreference: FolioThemePreference
    public var serverBaseURL: String
    public var activeRunId: String?
    /// Local-only monochrome flags keyed by assetToken (never serialized into OutboundPrivacyPayload).
    public var monochromeAssets: Set<String>

    enum CodingKeys: String, CodingKey {
        case tripId, threadId, surfaceId, rootComponentId, title, narrativeAnchor, narrativeStyle, publishMode
        case whitespaceScale, frames, palette, components, dataModel, lockedAssets, gradeStrategy
        case lastAssistantSummary, lastReasoning, userConfirmedAudit, themePreference
        case serverBaseURL, activeRunId, monochromeAssets
    }

    public init(
        tripId: String = BuiltInFixtures.tripId,
        threadId: String = BuiltInFixtures.threadId,
        surfaceId: String = BuiltInFixtures.surfaceId,
        rootComponentId: String = "folio_root",
        title: String = "午后杉木与斜阳",
        narrativeAnchor: String? = nil,
        narrativeStyle: NarrativeStyle = .editorialClassic,
        publishMode: PublishMode = .momentsGrid,
        whitespaceScale: Double = 1.0,
        frames: [SemanticFrame] = [],
        palette: [String] = [],
        components: [String: A2UIComponentNode] = [:],
        dataModel: JSONValue = .object([:]),
        lockedAssets: [String: LockedAssetRecord] = [:],
        gradeStrategy: GroupGradePlan? = nil,
        lastAssistantSummary: String = "",
        lastReasoning: String = "",
        userConfirmedAudit: Bool = true,
        themePreference: FolioThemePreference = .system,
        serverBaseURL: String = "http://127.0.0.1:8787",
        activeRunId: String? = nil,
        monochromeAssets: Set<String> = []
    ) {
        self.tripId = tripId
        self.threadId = threadId
        self.surfaceId = surfaceId
        self.rootComponentId = rootComponentId
        self.title = title
        self.narrativeAnchor = narrativeAnchor
        self.narrativeStyle = narrativeStyle
        self.publishMode = publishMode
        self.whitespaceScale = whitespaceScale
        self.frames = frames
        self.palette = palette
        self.components = components
        self.dataModel = dataModel
        self.lockedAssets = lockedAssets
        self.gradeStrategy = gradeStrategy
        self.lastAssistantSummary = lastAssistantSummary
        self.lastReasoning = lastReasoning
        self.userConfirmedAudit = userConfirmedAudit
        self.themePreference = themePreference
        self.serverBaseURL = serverBaseURL
        self.activeRunId = activeRunId
        self.monochromeAssets = monochromeAssets
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tripId = try c.decode(String.self, forKey: .tripId)
        threadId = try c.decode(String.self, forKey: .threadId)
        surfaceId = try c.decode(String.self, forKey: .surfaceId)
        rootComponentId = try c.decode(String.self, forKey: .rootComponentId)
        title = try c.decode(String.self, forKey: .title)
        narrativeAnchor = try c.decodeIfPresent(String.self, forKey: .narrativeAnchor)
        narrativeStyle = try c.decode(NarrativeStyle.self, forKey: .narrativeStyle)
        publishMode = try c.decodeIfPresent(PublishMode.self, forKey: .publishMode) ?? .momentsGrid
        whitespaceScale = try c.decode(Double.self, forKey: .whitespaceScale)
        frames = try c.decode([SemanticFrame].self, forKey: .frames)
        palette = try c.decode([String].self, forKey: .palette)
        components = try c.decode([String: A2UIComponentNode].self, forKey: .components)
        dataModel = try c.decode(JSONValue.self, forKey: .dataModel)
        lockedAssets = try c.decode([String: LockedAssetRecord].self, forKey: .lockedAssets)
        gradeStrategy = try c.decodeIfPresent(GroupGradePlan.self, forKey: .gradeStrategy)
        lastAssistantSummary = try c.decode(String.self, forKey: .lastAssistantSummary)
        lastReasoning = try c.decode(String.self, forKey: .lastReasoning)
        userConfirmedAudit = try c.decode(Bool.self, forKey: .userConfirmedAudit)
        themePreference = try c.decode(FolioThemePreference.self, forKey: .themePreference)
        serverBaseURL = try c.decode(String.self, forKey: .serverBaseURL)
        activeRunId = try c.decodeIfPresent(String.self, forKey: .activeRunId)
        monochromeAssets = try c.decodeIfPresent(Set<String>.self, forKey: .monochromeAssets) ?? []
    }

    public var isBuiltInDemo: Bool {
        tripId == BuiltInFixtures.tripId
    }

    public var eligibleFrames: [SemanticFrame] {
        frames.filter { !$0.isCulled }
    }

    public var culledFrames: [SemanticFrame] {
        frames.filter(\.isCulled)
    }

    public var coverAssetToken: String? {
        if let root = components[rootComponentId],
           let token = root.props["assetToken"]?.stringValue
        {
            return token
        }
        return eligibleFrames.first?.assetToken
    }

    public var isCoverLocked: Bool {
        guard let token = coverAssetToken else { return false }
        if lockedAssets[token]?.locked == true { return true }
        return frames.first(where: { $0.assetToken == token })?.locked == true
    }
}

public struct BatchValidationResult: Sendable, Equatable {
    public let committed: Bool
    public let errors: [String]
    public let appliedEventCount: Int
}

/// Local-First A2UI Surface Store with Atomic Patch-in-Place Transactions,
/// Locked Cover Protection, Single-Step Undo, and Disk Persistence.
@MainActor
public final class SurfaceStore: ObservableObject {
    @Published public private(set) var snapshot: FolioSnapshot
    @Published public private(set) var fallbackAlert: FallbackErrorAlert?
    @Published public private(set) var lastAuditReport: PrivacyAuditReport
    @Published public private(set) var isBusy: Bool = false
    @Published public private(set) var busyMessage: String?
    @Published public private(set) var statusBanner: String?
    @Published public private(set) var serverConnected: Bool = false
    @Published public private(set) var outboundState: OutboundTransmissionState = .localPreflight
    @Published public private(set) var verifiedRemoteRunId: String?
    @Published public private(set) var verifiedRemoteHost: String?
    @Published public private(set) var mutationGeneration: Int = 0

    private struct UndoEntry {
        let snapshot: FolioSnapshot
        let kind: UndoActionKind
        let label: String
    }

    private struct GradeSyncRecord {
        let undoSnapshot: GradeUndoSnapshot
        let previousMonochrome: [String: Bool]
        let tripId: String
    }

    private var undoStack: [UndoEntry] = []
    private var gradeUndoStack: [GradeSyncRecord] = []
    private var sessionConsentFingerprint: String?
    private let storageURL: URL
    private let assetStore: LocalAssetStore
    private let analyzer: OnDevicePhotoAnalyzer

    public var canUndoLayout: Bool { !undoStack.isEmpty }
    public var lastUndoKind: UndoActionKind? { undoStack.last?.kind }
    public var lastUndoLabel: String? { undoStack.last?.label }
    public var canUndoGrade: Bool {
        guard let last = gradeUndoStack.last else { return false }
        return last.tripId == snapshot.tripId
    }
    public var lastGradeSyncTargetCount: Int {
        gradeUndoStack.last?.undoSnapshot.affectedTokens.count ?? 0
    }

    public init(
        storageURL: URL? = nil,
        assetStore: LocalAssetStore = .shared,
        autoLoadBuiltInIfEmpty: Bool = true
    ) {
        self.assetStore = assetStore
        self.analyzer = OnDevicePhotoAnalyzer(assetStore: assetStore)

        if let customURL = storageURL {
            self.storageURL = customURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.storageURL = appSupport
                .appendingPathComponent("FolioZero", isDirectory: true)
                .appendingPathComponent("folio-snapshot.json")
        }

        let initialSnapshot = Self.loadFromDisk(url: self.storageURL) ?? FolioSnapshot()
        let isOutdatedDemoSeed = initialSnapshot.isBuiltInDemo && initialSnapshot.frames.count < 12
        let needsBuiltInSeed = (initialSnapshot.components.isEmpty || isOutdatedDemoSeed) && autoLoadBuiltInIfEmpty
        let resolvedInitial = needsBuiltInSeed ? FolioSnapshot(
            themePreference: initialSnapshot.themePreference,
            serverBaseURL: initialSnapshot.serverBaseURL
        ) : initialSnapshot
        self.snapshot = resolvedInitial
        self.lastAuditReport = Self.buildAuditReport(for: resolvedInitial)

        if needsBuiltInSeed {
            let seedFrames = BuiltInFixtures.kyotoFrames()
            self.snapshot.frames = seedFrames
            self.snapshot.narrativeAnchor = "京都雨后半日建筑散步"
            _ = applyEventBatchAtomically(BuiltInFixtures.initialKyotoEvents(), recordUndo: false, persistAfter: false)
            self.snapshot.frames = seedFrames
            self.recomputeGradeStrategy()
            self.refreshAuditReport()
            self.persistToDisk()
        }
    }

    // MARK: - Persistence (Local-First)

    public func persistToDisk() {
        let dir = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: storageURL, options: [.atomic])
        }
    }

    public static func loadFromDisk(url: URL) -> FolioSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(FolioSnapshot.self, from: data),
              !decoded.components.isEmpty
        else {
            return nil
        }
        return decoded
    }

    public func resetToBuiltInDemo() {
        pushUndoSnapshot(kind: .reset, label: "撤销恢复样片")
        let seedFrames = BuiltInFixtures.kyotoFrames()
        var fresh = FolioSnapshot(
            narrativeAnchor: "京都雨后半日建筑散步",
            publishMode: snapshot.publishMode,
            themePreference: snapshot.themePreference,
            serverBaseURL: snapshot.serverBaseURL
        )
        fresh.frames = seedFrames
        snapshot = fresh
        gradeUndoStack.removeAll()
        invalidateRemoteSession()
        _ = applyEventBatchAtomically(BuiltInFixtures.initialKyotoEvents(), recordUndo: false, persistAfter: false)
        snapshot.frames = seedFrames
        recomputeGradeStrategy()
        fallbackAlert = nil
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已恢复京都 12 张 35mm 内置样片库"
    }

    // MARK: - Atomic Transactional Event Validation & Commit

    @discardableResult
    public func applyEventBatchAtomically(
        _ events: [AgUiEvent],
        recordUndo: Bool = true,
        persistAfter: Bool = true
    ) -> BatchValidationResult {
        guard !events.isEmpty else {
            return triggerRollback(errors: ["EMPTY_EVENT_STREAM"], title: "空事件流被拦截")
        }

        var working = snapshot
        var errors: [String] = []
        var expectedSeq = 1
        var createdSurfaceRoots: [String: String] = [:]
        var deletedSurfaces = Set<String>()

        // Snapshot existing locked cover before applying incoming patch
        var enforcedLockedAssets = working.lockedAssets
        if let existingCover = working.coverAssetToken,
           let coverFrame = working.frames.first(where: { $0.assetToken == existingCover }),
           coverFrame.locked
        {
            enforcedLockedAssets[existingCover] = LockedAssetRecord(
                locked: true,
                role: "cover",
                manualGrade: coverFrame.manualGrade
            )
        }

        let allowedAgUiTypes: Set<String> = [
            "RUN_STARTED", "RUN_FINISHED", "RUN_ERROR",
            "TEXT_MESSAGE_START", "TEXT_MESSAGE_CONTENT", "TEXT_MESSAGE_END",
            "STATE_SNAPSHOT", "STATE_DELTA", "CUSTOM",
        ]
        let allowedPatchOps: Set<String> = ["add", "replace", "remove", "move", "copy", "test"]

        var streamedText = ""

        for ev in events {
            if !allowedAgUiTypes.contains(ev.type) {
                errors.append("UNKNOWN_AG_UI_EVENT:\(ev.type)")
            }

            if ev.seq > expectedSeq {
                errors.append("SEQ_GAP_DETECTED:expected_\(expectedSeq)_got_\(ev.seq)")
            } else if ev.seq < expectedSeq {
                errors.append("NON_MONOTONIC_SEQ:expected_\(expectedSeq)_got_\(ev.seq)")
            }
            expectedSeq = ev.seq + 1

            if let ts = ev.timestamp, ts < 0 {
                errors.append("INVALID_TIMESTAMP_FORMAT")
            }

            if let threadId = ev.threadId, !threadId.isEmpty {
                working.threadId = threadId
            }
            if let runId = ev.runId, !runId.isEmpty {
                working.activeRunId = runId
            }

            switch ev.type {
            case "TEXT_MESSAGE_CONTENT":
                if let chunk = ev.delta?.stringValue {
                    streamedText += chunk
                } else {
                    errors.append("INVALID_TEXT_MESSAGE_DELTA")
                }

            case "STATE_SNAPSHOT":
                guard let snapObj = ev.snapshot?.objectValue else {
                    errors.append("INVALID_STATE_SNAPSHOT")
                    continue
                }
                if let trip = snapObj["tripId"]?.stringValue { working.tripId = trip }
                if let sid = snapObj["surfaceId"]?.stringValue { working.surfaceId = sid }
                if let styleRaw = snapObj["narrativeStyle"]?.stringValue,
                   let style = NarrativeStyle(rawValue: styleRaw)
                {
                    working.narrativeStyle = style
                }
                if let lockedMap = snapObj["lockedAssets"]?.objectValue {
                    for (token, recVal) in lockedMap {
                        if let rec = try? recVal.decode(LockedAssetRecord.self), rec.locked {
                            enforcedLockedAssets[token] = rec
                            working.lockedAssets[token] = rec
                        }
                    }
                }

            case "STATE_DELTA":
                guard let ops = ev.delta?.arrayValue, !ops.isEmpty else {
                    errors.append("INVALID_STATE_DELTA_ARRAY")
                    continue
                }
                for opVal in ops {
                    guard let obj = opVal.objectValue,
                          let op = obj["op"]?.stringValue,
                          let path = obj["path"]?.stringValue,
                          allowedPatchOps.contains(op),
                          path.hasPrefix("/")
                    else {
                        errors.append("INVALID_RFC6902_PATCH_OP")
                        continue
                    }
                    if path == "/narrativeStyle", let styleRaw = obj["value"]?.stringValue,
                       let style = NarrativeStyle(rawValue: styleRaw)
                    {
                        working.narrativeStyle = style
                    } else if path == "/whitespaceScale", let scale = obj["value"]?.doubleValue {
                        working.whitespaceScale = scale
                    }
                }

            case "CUSTOM":
                guard let ns = ev.name else {
                    errors.append("UNKNOWN_CUSTOM_NAMESPACE:missing")
                    continue
                }
                if ns == CatalogRegistry.reasoningNamespace {
                    if let delta = ev.value?["delta"]?.stringValue {
                        working.lastReasoning = delta
                    }
                    continue
                }
                guard ns == CatalogRegistry.a2uiNamespace else {
                    errors.append("UNKNOWN_CUSTOM_NAMESPACE:\(ns)")
                    continue
                }
                guard let envelope = ev.value?.objectValue, envelope.count == 1,
                      let kind = envelope.keys.first
                else {
                    errors.append("A2UI_ENVELOPE_MUST_HAVE_SINGLE_KEY")
                    continue
                }

                if CatalogRegistry.legacyEnvelopeMessages.contains(kind) {
                    errors.append("LEGACY_A2UI_ENVELOPE_FORBIDDEN:\(kind)")
                    continue
                }
                guard CatalogRegistry.allowedEnvelopeMessages.contains(kind) else {
                    errors.append("UNKNOWN_A2UI_ENVELOPE:\(kind)")
                    continue
                }

                let body = envelope[kind]?.objectValue ?? [:]

                switch kind {
                case "createSurface":
                    guard let sid = body["surfaceId"]?.stringValue, !sid.isEmpty else {
                        errors.append("MISSING_SURFACE_ID")
                        continue
                    }
                    if body["catalogId"]?.stringValue != CatalogRegistry.catalogId {
                        errors.append("CATALOG_ID_MISMATCH:\(body["catalogId"]?.stringValue ?? "nil")")
                    }
                    if body["sendDataModel"]?.boolValue == true {
                        errors.append("FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN")
                    }
                    guard let rootId = body["rootComponentId"]?.stringValue, !rootId.isEmpty else {
                        errors.append("MISSING_ROOT_COMPONENT:\(sid)")
                        continue
                    }
                    working.surfaceId = sid
                    working.rootComponentId = rootId
                    if let title = body["title"]?.stringValue { working.title = title }
                    createdSurfaceRoots[sid] = rootId

                case "updateComponents":
                    guard let sid = body["surfaceId"]?.stringValue, !sid.isEmpty,
                          let compArray = body["components"]?.arrayValue, !compArray.isEmpty
                    else {
                        errors.append("INVALID_UPDATE_COMPONENTS")
                        continue
                    }
                    let lockedCover = enforcedLockedAssets.first(where: { $0.value.role == "cover" && $0.value.locked })

                    for rawNode in compArray {
                        guard let node = try? rawNode.decode(A2UIComponentNode.self),
                              let compName = node.componentName
                        else {
                            errors.append("INVALID_COMPONENT_WRAPPER")
                            continue
                        }
                        if CatalogRegistry.isHostChrome(compName) {
                            errors.append("HOST_CHROME_FORBIDDEN_IN_CATALOG:\(compName)")
                            continue
                        }
                        guard CatalogRegistry.isAllowedEditorialComponent(compName) else {
                            errors.append("UNKNOWN_A2UI_COMPONENT:\(compName)")
                            continue
                        }
                        let missing = CatalogRegistry.missingRequiredProps(for: compName, props: node.props)
                        for m in missing {
                            errors.append("MISSING_REQUIRED_PROP:\(compName).\(m)")
                        }
                        if let token = node.props["assetToken"]?.stringValue, !PrivacyFirewall.isValidAssetToken(token) {
                            errors.append("INVALID_ASSET_TOKEN:\(token)")
                        }

                        // Guard against overwriting locked HeroSpread cover
                        if compName == "HeroSpread", let (lockedToken, _) = lockedCover {
                            let incomingToken = node.props["assetToken"]?.stringValue
                            let incomingLocked = node.props["locked"]?.boolValue
                            if incomingToken != lockedToken || incomingLocked == false {
                                errors.append("LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(lockedToken)")
                                continue
                            }
                        }

                        working.components[node.id] = node
                        if compName == "HeroSpread", let t = node.props["title"]?.stringValue {
                            working.title = t
                        }
                    }

                case "updateDataModel":
                    guard let sid = body["surfaceId"]?.stringValue, !sid.isEmpty,
                          let ptr = body["path"]?.stringValue, ptr.hasPrefix("/")
                    else {
                        errors.append("INVALID_JSON_POINTER:\(body["path"]?.stringValue ?? "nil")")
                        continue
                    }
                    _ = sid
                    let op = body["op"]?.stringValue ?? "replace"
                    let val = body["value"]

                    if ptr == "/frames", let incomingFrames = try? val?.decode([SemanticFrame].self) {
                        for f in incomingFrames {
                            if !PrivacyFirewall.isValidAssetToken(f.assetToken) {
                                errors.append("INVALID_ASSET_TOKEN:\(f.assetToken)")
                            }
                            if let lockRec = enforcedLockedAssets[f.assetToken], lockRec.locked {
                                if !f.locked {
                                    errors.append("LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(f.assetToken)")
                                }
                                if let lockedGrade = lockRec.manualGrade, f.manualGrade != lockedGrade {
                                    errors.append("LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(f.assetToken).manualGrade")
                                }
                            }
                        }
                        // Merge eligible frames while preserving local culled frames
                        let culledLocal = working.frames.filter(\.isCulled)
                        let incomingTokens = Set(incomingFrames.map(\.assetToken))
                        working.frames = incomingFrames + culledLocal.filter { !incomingTokens.contains($0.assetToken) }
                    } else if ptr == "/palette", let hexes = val?.arrayValue?.compactMap(\.stringValue) {
                        working.palette = hexes
                    } else if ptr == "/gradeStrategy", let plan = try? val?.decode(GroupGradePlan.self) {
                        working.gradeStrategy = plan
                    } else if ptr == "/layoutMeta", let meta = val?.objectValue {
                        if let (lockedToken, lockRec) = enforcedLockedAssets.first(where: { $0.value.role == "cover" && $0.value.locked }) {
                            if let preserved = meta["preservedCoverToken"]?.stringValue, preserved != lockedToken {
                                errors.append("LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(lockedToken)")
                            }
                            if let lockedGrade = lockRec.manualGrade,
                               let preservedGrade = try? meta["preservedManualGrade"]?.decode(ManualGrade.self),
                               preservedGrade != lockedGrade
                            {
                                errors.append("LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(lockedToken).manualGrade")
                            }
                        }
                        if let styleRaw = meta["narrativeStyle"]?.stringValue,
                           let style = NarrativeStyle(rawValue: styleRaw)
                        {
                            working.narrativeStyle = style
                        }
                        if let ws = meta["whitespaceScale"]?.doubleValue {
                            working.whitespaceScale = ws
                        }
                    }

                    if op == "remove" {
                        working.dataModel = working.dataModel.setting(value: nil, atPointer: ptr)
                    } else if let val {
                        working.dataModel = working.dataModel.setting(value: val, atPointer: ptr)
                    }

                case "deleteSurface":
                    if let sid = body["surfaceId"]?.stringValue, !sid.isEmpty {
                        deletedSurfaces.insert(sid)
                    } else {
                        errors.append("MISSING_SURFACE_ID")
                    }

                default:
                    break
                }

            default:
                break
            }
        }

        // Post-batch surface integrity verification (explicit root + no dangling children)
        for (sid, rootId) in createdSurfaceRoots where !deletedSurfaces.contains(sid) {
            if working.components[rootId] == nil {
                errors.append("MISSING_ROOT_COMPONENT:\(sid).\(rootId)")
            }
        }
        for (id, node) in working.components {
            for childId in node.childIds where working.components[childId] == nil {
                errors.append("DANGLING_CHILD_REF:\(id)->\(childId)")
            }
        }

        if !errors.isEmpty {
            return triggerRollback(errors: errors, title: "A2UI 协议安全门禁已拦截违规变更")
        }

        if !streamedText.isEmpty {
            working.lastAssistantSummary = streamedText
        }

        if recordUndo {
            pushUndoSnapshot(kind: .relayout, label: "撤销重排")
        }
        snapshot = working
        mutationGeneration += 1
        fallbackAlert = nil
        refreshAuditReport()
        if persistAfter {
            persistToDisk()
        }

        return BatchValidationResult(committed: true, errors: [], appliedEventCount: events.count)
    }

    private func triggerRollback(errors: [String], title: String) -> BatchValidationResult {
        let unique = Array(NSOrderedSet(array: errors)) as? [String] ?? errors
        let primaryCode = unique.first ?? "PROTOCOL_VIOLATION"
        let humanReason = Self.humanReadableReason(for: primaryCode)
        fallbackAlert = FallbackErrorAlert(
            code: primaryCode,
            title: title,
            detail: "\(humanReason)（原画册封面、排版与手调参数保持原样）",
            rolledBack: true
        )
        return BatchValidationResult(committed: false, errors: unique, appliedEventCount: 0)
    }

    public func dismissFallbackAlert() {
        fallbackAlert = nil
    }

    // MARK: - Cover Lock, Darkroom Grading & Group Sync

    public func toggleCoverLock() {
        guard let token = snapshot.coverAssetToken else { return }
        setFrameLocked(assetToken: token, locked: !snapshot.isCoverLocked, isCover: true)
    }

    public func setFrameLocked(assetToken: String, locked: Bool, isCover: Bool = false) {
        pushUndoSnapshot(kind: .lock, label: locked ? "撤销锁定" : "撤销解锁")
        var updated = snapshot
        guard let idx = updated.frames.firstIndex(where: { $0.assetToken == assetToken }) else { return }
        updated.frames[idx].locked = locked

        if locked {
            updated.lockedAssets[assetToken] = LockedAssetRecord(
                locked: true,
                role: isCover || assetToken == updated.coverAssetToken ? "cover" : "frame",
                manualGrade: updated.frames[idx].manualGrade
            )
        } else {
            updated.lockedAssets.removeValue(forKey: assetToken)
        }

        if let root = updated.components[updated.rootComponentId],
           root.props["assetToken"]?.stringValue == assetToken
        {
            var props = root.props
            props["locked"] = .bool(locked)
            updated.components[updated.rootComponentId] = A2UIComponentNode(
                id: root.id,
                component: ["HeroSpread": .object(props)]
            )
        }

        invalidateGradeUndoIfTargetMutated(assetToken)
        snapshot = updated
        mutationGeneration += 1
        invalidateSessionConsent()
        recomputeGradeStrategy()
        refreshAuditReport()
        persistToDisk()
    }

    public func isMonochrome(assetToken: String) -> Bool {
        snapshot.monochromeAssets.contains(assetToken)
    }

    public func updateManualGrade(for assetToken: String, grade: ManualGrade) {
        commitDarkroomGrade(for: assetToken, grade: grade, isMonochrome: isMonochrome(assetToken: assetToken))
    }

    /// Commits a darkroom edit for a single frame. Passing `grade == nil` and `isMonochrome == false` keeps the frame ungraded.
    public func commitDarkroomGrade(
        for assetToken: String,
        grade: ManualGrade?,
        isMonochrome: Bool
    ) {
        var updated = snapshot
        guard let idx = updated.frames.firstIndex(where: { $0.assetToken == assetToken }) else { return }
        let normalizedGrade: ManualGrade? = grade.map { GradingEngine.clampGrade($0) }
        updated.frames[idx].manualGrade = normalizedGrade
        if isMonochrome {
            updated.monochromeAssets.insert(assetToken)
        } else {
            updated.monochromeAssets.remove(assetToken)
        }
        if var lockRec = updated.lockedAssets[assetToken] {
            lockRec.manualGrade = normalizedGrade
            updated.lockedAssets[assetToken] = lockRec
        }
        invalidateGradeUndoIfTargetMutated(assetToken)
        snapshot = updated
        mutationGeneration += 1
        invalidateSessionConsent()
        recomputeGradeStrategy(referenceToken: assetToken)
        refreshAuditReport()
        persistToDisk()
    }

    /// Computes a deterministic local group grade plan without silently injecting a default filter when ungraded.
    public func recomputeGradeStrategy(
        referenceToken: String? = nil,
        overrideGrade: ManualGrade? = nil,
        includeIndoor: Bool = false,
        excludedTargetTokens: [String] = []
    ) {
        let ref = referenceToken ?? snapshot.coverAssetToken ?? snapshot.eligibleFrames.first?.assetToken
        guard let ref,
              let refFrame = snapshot.frames.first(where: { $0.assetToken == ref })
        else {
            snapshot.gradeStrategy = nil
            return
        }
        guard let grade = overrideGrade ?? refFrame.manualGrade else {
            snapshot.gradeStrategy = nil
            snapshot.dataModel = snapshot.dataModel.setting(value: nil, atPointer: "/gradeStrategy")
            return
        }
        if let plan = try? GradingEngine.computeGroupGradePlan(
            frames: snapshot.frames,
            referenceAssetToken: ref,
            options: .init(
                referenceGrade: grade,
                includeIndoor: includeIndoor,
                userExcludedAssetTokens: excludedTargetTokens
            )
        ) {
            snapshot.gradeStrategy = plan
            if let encoded = try? JSONValue.fromEncodable(plan) {
                snapshot.dataModel = snapshot.dataModel.setting(value: encoded, atPointer: "/gradeStrategy")
            }
        }
    }

    /// Single atomic transaction: saves the edited reference frame (including lock record & monochrome flag)
    /// and syncs all eligible targets using deterministic cross-lighting damping. Records a single grade undo entry.
    @discardableResult
    public func commitDarkroomGradeAndSync(
        referenceToken: String,
        grade: ManualGrade,
        isMonochrome: Bool,
        excludedTargetTokens: Set<String> = []
    ) -> Int {
        let clampedRef = GradingEngine.clampGrade(grade)
        var working = snapshot
        guard let refIdx = working.frames.firstIndex(where: { $0.assetToken == referenceToken }) else { return 0 }

        working.frames[refIdx].manualGrade = clampedRef
        if isMonochrome {
            working.monochromeAssets.insert(referenceToken)
        } else {
            working.monochromeAssets.remove(referenceToken)
        }
        if var lockRec = working.lockedAssets[referenceToken] {
            lockRec.manualGrade = clampedRef
            working.lockedAssets[referenceToken] = lockRec
        }

        guard let plan = try? GradingEngine.computeGroupGradePlan(
            frames: working.frames,
            referenceAssetToken: referenceToken,
            options: .init(
                referenceGrade: clampedRef,
                userExcludedAssetTokens: Array(excludedTargetTokens)
            )
        ), !plan.targets.isEmpty else {
            snapshot = working
            mutationGeneration += 1
            recomputeGradeStrategy(referenceToken: referenceToken)
            refreshAuditReport()
            persistToDisk()
            return 0
        }

        var prevMono: [String: Bool] = [:]
        for target in plan.targets {
            prevMono[target.assetToken] = working.monochromeAssets.contains(target.assetToken)
            if isMonochrome {
                working.monochromeAssets.insert(target.assetToken)
            } else {
                working.monochromeAssets.remove(target.assetToken)
            }
        }

        let applied = GradingEngine.applyGradePlanWithUndo(frames: working.frames, plan: plan)
        working.frames = applied.nextFrames
        working.gradeStrategy = plan
        if let encoded = try? JSONValue.fromEncodable(plan) {
            working.dataModel = working.dataModel.setting(value: encoded, atPointer: "/gradeStrategy")
        }

        snapshot = working
        mutationGeneration += 1
        gradeUndoStack.append(GradeSyncRecord(
            undoSnapshot: applied.undoSnapshot,
            previousMonochrome: prevMono,
            tripId: working.tripId
        ))
        invalidateSessionConsent()
        refreshAuditReport()
        persistToDisk()
        statusBanner = Self.gradeSyncBanner(plan: plan, frames: working.frames)
        return plan.targets.count
    }

    @discardableResult
    public func applyGroupGradeStrategy() -> Int {
        guard let plan = snapshot.gradeStrategy, !plan.targets.isEmpty else { return 0 }
        let refMono = isMonochrome(assetToken: plan.referenceAssetToken)
        var prevMono: [String: Bool] = [:]
        var working = snapshot
        for target in plan.targets {
            prevMono[target.assetToken] = working.monochromeAssets.contains(target.assetToken)
            if refMono {
                working.monochromeAssets.insert(target.assetToken)
            } else {
                working.monochromeAssets.remove(target.assetToken)
            }
        }
        let result = GradingEngine.applyGradePlanWithUndo(frames: working.frames, plan: plan)
        working.frames = result.nextFrames
        snapshot = working
        mutationGeneration += 1
        gradeUndoStack.append(GradeSyncRecord(
            undoSnapshot: result.undoSnapshot,
            previousMonochrome: prevMono,
            tripId: working.tripId
        ))
        invalidateSessionConsent()
        refreshAuditReport()
        persistToDisk()
        statusBanner = Self.gradeSyncBanner(plan: plan, frames: working.frames)
        return plan.targets.count
    }

    public static func gradeSyncBanner(plan: GroupGradePlan, frames: [SemanticFrame]) -> String {
        let frameMap = Dictionary(uniqueKeysWithValues: frames.map { ($0.assetToken, $0) })
        let portraitCount = plan.excluded.filter {
            $0.reasonCode == .autoExcludedPortrait && !(frameMap[$0.assetToken]?.isCulled ?? true)
        }.count
        let nightCount = plan.excluded.filter {
            $0.reasonCode == .autoExcludedNightScene && !(frameMap[$0.assetToken]?.isCulled ?? true)
        }.count
        var protectedParts: [String] = []
        if portraitCount > 0 { protectedParts.append("\(portraitCount) 张人像肤色") }
        if nightCount > 0 { protectedParts.append("\(nightCount) 张夜景暖光") }
        if protectedParts.isEmpty {
            return "已同步调色至 \(plan.targets.count) 张照片"
        }
        return "已同步调色至 \(plan.targets.count) 张，自动保护 \(protectedParts.joined(separator: "与 "))"
    }

    @discardableResult
    public func undoLastGradeSync(keepingReferenceToken: String? = nil) -> Bool {
        guard let record = gradeUndoStack.popLast(), record.tripId == snapshot.tripId else {
            return false
        }
        var working = snapshot
        working.frames = GradingEngine.undoGradePlan(frames: working.frames, snapshot: record.undoSnapshot)
        for (token, wasMono) in record.previousMonochrome {
            if wasMono {
                working.monochromeAssets.insert(token)
            } else {
                working.monochromeAssets.remove(token)
            }
        }
        snapshot = working
        mutationGeneration += 1
        recomputeGradeStrategy(referenceToken: keepingReferenceToken ?? record.undoSnapshot.referenceAssetToken)
        invalidateSessionConsent()
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已还原被同步的 \(record.undoSnapshot.affectedTokens.count) 张照片，当前主图保留"
        return true
    }

    @discardableResult
    public func undoLastLayout() -> Bool {
        guard let entry = undoStack.popLast() else { return false }
        snapshot = entry.snapshot
        mutationGeneration += 1
        gradeUndoStack.removeAll()
        invalidateSessionConsent()
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已\(entry.label)"
        return true
    }

    // MARK: - Local Cull Basket

    public func cullFrame(assetToken: String, reason: String = "手动移入废片篮") {
        guard snapshot.lockedAssets[assetToken]?.locked != true,
              snapshot.frames.first(where: { $0.assetToken == assetToken })?.locked != true
        else {
            _ = triggerRollback(
                errors: ["LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(assetToken)"],
                title: "已锁定照片受保护"
            )
            return
        }
        pushUndoSnapshot(kind: .cull, label: "撤销移入废片")
        guard let idx = snapshot.frames.firstIndex(where: { $0.assetToken == assetToken }) else { return }
        snapshot.frames[idx].isCulled = true
        snapshot.frames[idx].cullReason = reason
        gradeUndoStack.removeAll()
        invalidateSessionConsent()
        rebuildEditorialSurfaceFromFrames(narrativeStyle: snapshot.narrativeStyle)
        persistToDisk()
        statusBanner = "已移入废片篮，相册原图保持不变"
    }

    @discardableResult
    public func restoreCulledFrame(assetToken: String) -> Bool {
        guard let idx = snapshot.frames.firstIndex(where: { $0.assetToken == assetToken }) else { return false }
        guard assetStore.hasAsset(for: assetToken) else {
            statusBanner = "该记录缺少本地原片文件，无法恢复到画册"
            return false
        }
        pushUndoSnapshot(kind: .restore, label: "撤销恢复照片")
        snapshot.frames[idx].isCulled = false
        snapshot.frames[idx].cullReason = nil
        gradeUndoStack.removeAll()
        invalidateSessionConsent()
        rebuildEditorialSurfaceFromFrames(narrativeStyle: snapshot.narrativeStyle)
        persistToDisk()
        statusBanner = "已从废片篮恢复照片到画册"
        return true
    }

    // MARK: - Real Imported Photos Pipeline (Appending with Stable IDs, Never Wiping)

    public func setBusyState(_ busy: Bool, message: String? = nil) {
        isBusy = busy
        busyMessage = busy ? message : nil
    }

    public func importPhotoDataBatch(_ items: [(data: Data, fileExtension: String)]) async {
        guard !items.isEmpty else { return }
        isBusy = true
        busyMessage = "正在分析选中的 \(min(items.count, 24)) 张照片…"
        defer {
            isBusy = false
            busyMessage = nil
        }

        let targetTripId = "local_roll_01"
        var newTokens: [String] = []
        var failedCount = 0
        for item in items.prefix(24) {
            if let token = try? assetStore.registerImportedImageData(
                item.data,
                tripId: targetTripId,
                fileExtension: item.fileExtension
            ) {
                newTokens.append(token)
            } else {
                failedCount += 1
            }
        }
        guard !newTokens.isEmpty else {
            statusBanner = "未能读取选中照片，原画册保持不变"
            return
        }

        let startingStop = snapshot.frames.count + 1
        let existingNonBuiltIn = snapshot.tripId == BuiltInFixtures.tripId ? [] : snapshot.frames
        let analysis = await analyzer.analyzeBatch(
            assetTokens: newTokens,
            startingStopIndex: existingNonBuiltIn.isEmpty ? 1 : startingStop,
            existingFrames: existingNonBuiltIn
        )

        pushUndoSnapshot(kind: .importBatch, label: "撤销导入")
        gradeUndoStack.removeAll()
        invalidateRemoteSession()

        if existingNonBuiltIn.isEmpty {
            // Transition cleanly from built-in sample showcase to user's own photo roll
            snapshot.tripId = targetTripId
            snapshot.threadId = "thread_\(targetTripId)"
            snapshot.surfaceId = "surf_\(targetTripId)"
            snapshot.narrativeAnchor = nil
            snapshot.lockedAssets = [:]
            snapshot.monochromeAssets = []
            snapshot.gradeStrategy = nil
            snapshot.frames = analysis.frames
            if let firstEligibleIdx = snapshot.frames.firstIndex(where: { !$0.isCulled }) {
                snapshot.frames[firstEligibleIdx].locked = true
                let token = snapshot.frames[firstEligibleIdx].assetToken
                snapshot.lockedAssets[token] = LockedAssetRecord(locked: true, role: "cover", manualGrade: nil)
            }
        } else {
            // Append stably without clearing or reusing old IDs
            snapshot.frames.append(contentsOf: analysis.frames)
        }

        snapshot.palette = OnDevicePhotoAnalyzer.aggregateDominantPalette(from: snapshot.eligibleFrames)
        rebuildEditorialSurfaceFromFrames(narrativeStyle: snapshot.narrativeStyle)
        persistToDisk()

        var summary = "已导入 \(newTokens.count) 张照片"
        let folded = analysis.duplicateCount + analysis.blurryCount
        if folded > 0 {
            summary += " · 折叠 \(folded) 张重复或模糊"
        }
        if failedCount > 0 {
            summary += " · \(failedCount) 张读取失败"
        }
        if snapshot.frames.count > 60 {
            summary += "（超过 60 张远端上限，仅在本机编排）"
        }
        statusBanner = summary
    }

    // MARK: - Offline Patch-in-Place Relayout (Strict Protocol Transaction)

    public static func parseOfflineStyle(from prompt: String) -> NarrativeStyle? {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()
        if trimmed.contains("留白") || trimmed.contains("极简") || lowered.contains("minimal") {
            return .minimalWhitespace
        }
        if trimmed.contains("建筑") || lowered.contains("architect") {
            return .architecturalZine
        }
        if trimmed.contains("胶片") || trimmed.contains("接触") || lowered.contains("contact") {
            return .cinematicContact
        }
        if trimmed.contains("经典") || trimmed.contains("恢复") || lowered.contains("classic") {
            return .editorialClassic
        }
        return nil
    }

    @discardableResult
    public func performOfflineRelayout(prompt: String, preserveLockedCover: Bool = true) -> BatchValidationResult {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetStyle: NarrativeStyle
        if let parsed = Self.parseOfflineStyle(from: trimmed) {
            targetStyle = parsed
        } else if trimmed.isEmpty {
            targetStyle = snapshot.narrativeStyle
        } else {
            statusBanner = "离线排版仅支持「经典 / 留白 / 建筑 / 接触」四种版式，请先点选样张"
            return BatchValidationResult(committed: false, errors: ["UNRECOGNIZED_OFFLINE_STYLE"], appliedEventCount: 0)
        }

        let whitespaceScale: Double = switch targetStyle {
        case .minimalWhitespace: 1.6
        case .architecturalZine: 1.35
        case .cinematicContact: 1.0
        case .editorialClassic: 1.0
        }

        let eligible = snapshot.eligibleFrames
        guard let coverToken = snapshot.coverAssetToken ?? eligible.first?.assetToken else {
            return triggerRollback(errors: ["NO_ELIGIBLE_FRAMES"], title: "无可排版照片")
        }
        let previousCover = snapshot.coverAssetToken
        let coverFrame = snapshot.frames.first(where: { $0.assetToken == coverToken })
        let isLocked = preserveLockedCover ? snapshot.isCoverLocked : false
        let preservedGrade = coverFrame?.manualGrade
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        let isDemo = snapshot.isBuiltInDemo
        let anchor = snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeAnchor = (anchor?.isEmpty == false) ? anchor : nil

        let heroTitle: String
        let heroSub: String
        let issueLabel: String
        let countLabel = isDemo ? "样片 · \(eligible.count) 张" : "\(eligible.count) 张精选"

        switch targetStyle {
        case .minimalWhitespace:
            heroTitle = activeAnchor ?? (isDemo ? "午后杉木与斜阳" : "光影留白选集")
            heroSub = ""
            issueLabel = "ISSUE 04 · \(countLabel)"
        case .architecturalZine:
            heroTitle = activeAnchor ?? (isDemo ? "光影与几何" : "建筑与光线")
            heroSub = ""
            issueLabel = "ISSUE 04 · ARCHITECTURAL · \(eligible.count) FRAMES"
        case .cinematicContact:
            heroTitle = activeAnchor ?? (isDemo ? "35mm 接触印相" : "35mm 接触印相")
            heroSub = ""
            issueLabel = "ISSUE 04 · CONTACT · \(eligible.count) FRAMES"
        case .editorialClassic:
            heroTitle = activeAnchor ?? (isDemo ? "午后杉木与斜阳" : "精选摄影集")
            heroSub = ""
            issueLabel = "ISSUE 04 · \(countLabel)"
        }

        let secondary = eligible.filter { $0.assetToken != coverToken }
        let splitItems: [JSONValue] = secondary.map { f in
            var captionParts: [String] = []
            if let localCap = f.localCaption, !localCap.isEmpty {
                captionParts.append(localCap)
            } else if isDemo {
                if f.assetToken == BuiltInFixtures.archToken {
                    captionParts.append("清水混凝土切开冷蓝天空。")
                } else if f.assetToken == BuiltInFixtures.coffeeToken {
                    captionParts.append("斜阳落进手冲杯沿。")
                } else {
                    captionParts.append("\(f.sceneCategory.displayName) · \(f.capturedTimeBucket)")
                }
            } else {
                captionParts.append("\(f.sceneCategory.displayName) · \(f.capturedTimeBucket)")
            }
            return .object([
                "assetToken": .string(f.assetToken),
                "caption": .string(captionParts.joined(separator: " · ")),
            ])
        }

        var children: [JSONValue] = []
        var components: [JSONValue] = []

        if targetStyle == .minimalWhitespace {
            children = [
                .string("palette_strip"),
                .string("divider_minimal"),
                .string("note_opening"),
                .string("split_midday"),
                .string("filmstrip_sequence"),
                .string("grade_strategy_card"),
            ]
            components.append(.object([
                "id": .string("divider_minimal"),
                "component": .object([
                    "SectionDivider": .object([
                        "label": .string("01 / 留白序章"),
                        "chapterIndex": .int(1),
                        "timeBucket": .string(isDemo ? "07:30-20:30" : (coverFrame?.capturedTimeBucket ?? "")),
                        "style": .string("spacious"),
                        "whitespaceScale": .double(whitespaceScale),
                    ]),
                ]),
            ]))
            components.append(.object([
                "id": .string("note_opening"),
                "component": .object([
                    "EditorialNote": .object([
                        "kicker": .string("MINIMAL EDIT"),
                        "headline": .string("留白即呼吸"),
                        "body": .string(
                            isDemo
                                ? "收束旁白并拉大页边距，让湿润石板、清水混凝土与雨夜微光以更大留白独立发声。"
                                : "拉大页边距并克制文字干扰，让画面本身的构图、影调与节奏成为唯一主角。"
                        ),
                        "tone": .string("minimal"),
                        "align": .string("center"),
                    ]),
                ]),
            ]))
        } else if targetStyle == .cinematicContact {
            children = [
                .string("palette_strip"),
                .string("filmstrip_sequence"),
                .string("split_midday"),
                .string("grade_strategy_card"),
            ]
        } else {
            children = [
                .string("palette_strip"),
                .string("split_midday"),
                .string("divider_night"),
                .string("filmstrip_sequence"),
                .string("grade_strategy_card"),
            ]
            components.append(.object([
                "id": .string("divider_night"),
                "component": .object([
                    "SectionDivider": .object([
                        "label": .string(isDemo ? "02 / 雨夜与暖灯" : "02 / 接触印相"),
                        "chapterIndex": .int(2),
                        "timeBucket": .string(isDemo ? "20:00-20:30" : (eligible.last?.capturedTimeBucket ?? "")),
                        "style": .string("hairline"),
                    ]),
                ]),
            ]))
        }

        components.insert(.object([
            "id": .string("folio_root"),
            "component": .object([
                "HeroSpread": .object([
                    "title": .string(heroTitle),
                    "subtitle": .string(heroSub),
                    "issueLabel": .string(issueLabel),
                    "assetToken": .string(coverToken),
                    "aspectRatio": .double(coverFrame?.aspectRatio ?? 0.75),
                    "locked": .bool(isLocked),
                    "gradeBindingPath": .string("/frames/0/manualGrade"),
                    "layoutDensity": .string(targetStyle.rawValue),
                    "children": .array(children),
                ]),
            ]),
        ]), at: 0)

        components.append(.object([
            "id": .string("palette_strip"),
            "component": .object([
                "PaletteStrip": .object([
                    "title": .string("画册主色"),
                    "palettePath": .string("/palette"),
                    "showHexLabels": .bool(targetStyle == .architecturalZine),
                ]),
            ]),
        ]))

        let splitCaption: String = {
            if isDemo {
                return targetStyle == .minimalWhitespace
                    ? "大留白装裱，让混凝土与斜阳各自呼吸。"
                    : "斜阳落进手冲杯沿。"
            }
            return secondary.dropFirst().first?.localCaption ?? ""
        }()

        components.append(.object([
            "id": .string("split_midday"),
            "component": .object([
                "SplitSpread": .object([
                    "layout": .string(targetStyle == .minimalWhitespace ? "minimal_framed" : "asymmetric_60_40"),
                    "title": .string(isDemo ? "光影对位" : "画面对位"),
                    "caption": .string(splitCaption),
                    "ratio": .string(targetStyle == .minimalWhitespace ? "1:1" : "3:2"),
                    "spacing": .int(targetStyle == .minimalWhitespace ? 20 : 12),
                    "whitespaceScale": .double(whitespaceScale),
                    "items": .array(splitItems),
                ]),
            ]),
        ]))

        components.append(.object([
            "id": .string("filmstrip_sequence"),
            "component": .object([
                "FilmStrip": .object([
                    "title": .string(targetStyle == .cinematicContact ? "35mm 宽格印相" : "接触印相"),
                    "itemsPath": .string("/frames"),
                    "showExposureBadges": .bool(targetStyle != .minimalWhitespace),
                    "highlightLocked": .bool(true),
                    "maxVisible": .int(12),
                ]),
            ]),
        ]))

        components.append(.object([
            "id": .string("grade_strategy_card"),
            "component": .object([
                "GradeStrategyCard": .object([
                    "title": .string("色调对齐建议"),
                    "strategyPath": .string("/gradeStrategy"),
                    "actionId": .string("grade_strategy"),
                    "showExcludedReasons": .bool(true),
                ]),
            ]),
        ]))

        var layoutMeta: [String: JSONValue] = [
            "narrativeStyle": .string(targetStyle.rawValue),
            "whitespaceScale": .double(whitespaceScale),
            "preservedCoverToken": .string(coverToken),
        ]
        if let preservedGrade, let encodedGrade = try? JSONValue.fromEncodable(preservedGrade) {
            layoutMeta["preservedManualGrade"] = encodedGrade
        }

        let runId = "run_relayout_\(nowMs % 100_000)"
        let events: [AgUiEvent] = [
            AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: nowMs, threadId: snapshot.threadId, runId: runId),
            AgUiEvent(
                type: "STATE_DELTA",
                seq: 2,
                timestamp: nowMs + 40,
                threadId: snapshot.threadId,
                runId: runId,
                delta: .array([
                    .object(["op": .string("replace"), "path": .string("/narrativeStyle"), "value": .string(targetStyle.rawValue)]),
                    .object(["op": .string("add"), "path": .string("/whitespaceScale"), "value": .double(whitespaceScale)]),
                ])
            ),
            AgUiEvent(
                type: "CUSTOM",
                seq: 3,
                timestamp: nowMs + 80,
                threadId: snapshot.threadId,
                runId: runId,
                name: CatalogRegistry.a2uiNamespace,
                value: .object([
                    "updateDataModel": .object([
                        "surfaceId": .string(snapshot.surfaceId),
                        "path": .string("/layoutMeta"),
                        "op": .string("replace"),
                        "value": .object(layoutMeta),
                    ]),
                ])
            ),
            AgUiEvent(
                type: "CUSTOM",
                seq: 4,
                timestamp: nowMs + 120,
                threadId: snapshot.threadId,
                runId: runId,
                name: CatalogRegistry.a2uiNamespace,
                value: .object([
                    "updateComponents": .object([
                        "surfaceId": .string(snapshot.surfaceId),
                        "components": .array(components),
                    ]),
                ])
            ),
            AgUiEvent(type: "RUN_FINISHED", seq: 5, timestamp: nowMs + 160, threadId: snapshot.threadId, runId: runId),
        ]

        let result = applyEventBatchAtomically(events, recordUndo: true, persistAfter: true)
        if result.committed {
            let coverUnchanged = previousCover == snapshot.coverAssetToken
            statusBanner = coverUnchanged
                ? "已改为\(targetStyle.shortName) · 封面未变"
                : "已改为\(targetStyle.shortName)"
        }
        return result
    }

    // MARK: - Chaos Security Self-Tests (Isolated & Non-Destructive)

    /// Runs a single chaos case against this store without ever mutating lock state if the live cover is unlocked.
    @discardableResult
    public func runChaosSelfTest(_ testCase: BuiltInFixtures.ChaosCase) -> BatchValidationResult {
        if testCase == .privacyBase64AndGpsLeak {
            let report = PrivacyFirewall.inspectJSONValue(BuiltInFixtures.maliciousPrivacyJSON())
            return triggerRollback(
                errors: report.violations,
                title: "这次改动已拦下"
            )
        }

        let coverToken = snapshot.coverAssetToken ?? BuiltInFixtures.heroToken
        if testCase == .overwriteLockedCover && !snapshot.isCoverLocked {
            // Do not mutate user's live unlock state; verify against an isolated sample store instead.
            let isolatedURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("FolioZeroChaosSingle-\(UUID().uuidString)", isDirectory: true)
                .appendingPathComponent("snapshot.json")
            let isolated = SurfaceStore(storageURL: isolatedURL, assetStore: assetStore, autoLoadBuiltInIfEmpty: true)
            let chaosEvents = BuiltInFixtures.chaosEvents(
                for: testCase,
                surfaceId: isolated.snapshot.surfaceId,
                lockedCoverToken: isolated.snapshot.coverAssetToken ?? BuiltInFixtures.heroToken
            )
            let res = isolated.applyEventBatchAtomically(chaosEvents, recordUndo: false, persistAfter: false)
            try? FileManager.default.removeItem(at: isolatedURL.deletingLastPathComponent())
            if !res.committed {
                return triggerRollback(errors: res.errors, title: "这次改动已拦下")
            }
            return res
        }

        let chaosEvents = BuiltInFixtures.chaosEvents(
            for: testCase,
            surfaceId: snapshot.surfaceId,
            lockedCoverToken: coverToken
        )
        return applyEventBatchAtomically(chaosEvents, recordUndo: false, persistAfter: false)
    }

    /// Runs all 5 ChaosCase tests against fresh isolated sample stores so the user's live store, lock state,
    /// disk snapshot, and undo stack are never touched.
    public func runIsolatedChaosSuite() -> [ChaosSelfTestItemResult] {
        var results: [ChaosSelfTestItemResult] = []
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroChaosSuite-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        for testCase in BuiltInFixtures.ChaosCase.allCases {
            let caseURL = tempRoot
                .appendingPathComponent(testCase.rawValue, isDirectory: true)
                .appendingPathComponent("folio-snapshot.json")
            let sandbox = SurfaceStore(storageURL: caseURL, assetStore: assetStore, autoLoadBuiltInIfEmpty: true)
            let before = sandbox.snapshot

            if testCase == .privacyBase64AndGpsLeak {
                let report = PrivacyFirewall.inspectJSONValue(BuiltInFixtures.maliciousPrivacyJSON())
                let hasPrefix = report.violations.contains(where: { $0.hasPrefix(testCase.expectedErrorPrefix) })
                let preserved = sandbox.snapshot == before
                let passed = !report.isAllowed && hasPrefix && preserved
                results.append(ChaosSelfTestItemResult(
                    testCase: testCase,
                    passed: passed,
                    primaryErrorCode: report.violations.first,
                    snapshotPreserved: preserved,
                    detail: passed ? "已拦截原图与经纬度偷渡" : "自测未通过：防火墙未返回预期错误"
                ))
            } else {
                let lockedToken = sandbox.snapshot.coverAssetToken ?? BuiltInFixtures.heroToken
                let events = BuiltInFixtures.chaosEvents(
                    for: testCase,
                    surfaceId: sandbox.snapshot.surfaceId,
                    lockedCoverToken: lockedToken
                )
                let res = sandbox.applyEventBatchAtomically(events, recordUndo: false, persistAfter: false)
                let hasPrefix = res.errors.contains(where: { $0.hasPrefix(testCase.expectedErrorPrefix) })
                let preserved = sandbox.snapshot == before
                let passed = !res.committed && res.appliedEventCount == 0 && hasPrefix && preserved
                results.append(ChaosSelfTestItemResult(
                    testCase: testCase,
                    passed: passed,
                    primaryErrorCode: res.errors.first,
                    snapshotPreserved: preserved,
                    detail: passed ? "已拦截并保持样片原样" : "自测异常：committed=\(res.committed), applied=\(res.appliedEventCount)"
                ))
            }
        }
        return results
    }

    // MARK: - Theme, Anchor & Honest Outbound Consent State

    public func setThemePreference(_ pref: FolioThemePreference) {
        snapshot.themePreference = pref
        persistToDisk()
    }

    public func setPublishMode(_ mode: PublishMode) {
        guard snapshot.publishMode != mode else { return }
        snapshot.publishMode = mode
        persistToDisk()
    }

    public func setCoverAsset(assetToken: String) {
        guard let idx = snapshot.frames.firstIndex(where: { $0.assetToken == assetToken && !$0.isCulled }) else { return }
        pushUndoSnapshot(kind: .relayout, label: "撤销更换封面")
        var updated = snapshot
        // Unlock previous cover role entry if different
        if let prevCover = updated.coverAssetToken, prevCover != assetToken {
            if let prevIdx = updated.frames.firstIndex(where: { $0.assetToken == prevCover }) {
                updated.frames[prevIdx].locked = false
            }
            updated.lockedAssets.removeValue(forKey: prevCover)
        }
        updated.frames[idx].locked = true
        updated.lockedAssets[assetToken] = LockedAssetRecord(
            locked: true,
            role: "cover",
            manualGrade: updated.frames[idx].manualGrade
        )
        if let root = updated.components[updated.rootComponentId], root.componentName == "HeroSpread" {
            var props = root.props
            props["assetToken"] = .string(assetToken)
            props["aspectRatio"] = .double(updated.frames[idx].aspectRatio)
            props["locked"] = .bool(true)
            updated.components[updated.rootComponentId] = A2UIComponentNode(
                id: root.id,
                component: ["HeroSpread": .object(props)]
            )
        }
        snapshot = updated
        mutationGeneration += 1
        recomputeGradeStrategy(referenceToken: assetToken)
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已将所选照片设为 C 位锁定封面"
    }

    /// Sets or clears the optional 3-second thematic anchor (≤ 64 chars) after PrivacyFirewall PII/GPS/Base64 auditing.
    @discardableResult
    public func setNarrativeAnchor(_ rawAnchor: String?) -> [String] {
        let trimmed = rawAnchor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            snapshot.narrativeAnchor = nil
            invalidateSessionConsent()
            refreshAuditReport()
            persistToDisk()
            statusBanner = "已清除主题"
            return []
        }

        let violations = PrivacyFirewall.validateSensitiveText(trimmed, fieldLabel: "narrativeAnchor", maxLength: 64)
        if !violations.isEmpty {
            _ = triggerRollback(
                errors: violations,
                title: "主题包含敏感信息，已拦下"
            )
            return violations
        }

        snapshot.narrativeAnchor = trimmed
        if let root = snapshot.components[snapshot.rootComponentId],
           root.componentName == "HeroSpread"
        {
            var props = root.props
            props["title"] = .string(trimmed)
            snapshot.components[snapshot.rootComponentId] = A2UIComponentNode(
                id: root.id,
                component: ["HeroSpread": .object(props)]
            )
            snapshot.title = trimmed
        }
        invalidateSessionConsent()
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已更新主题「\(trimmed)」"
        return []
    }

    public func setUserConfirmedAudit(_ confirmed: Bool) {
        snapshot.userConfirmedAudit = confirmed
        if !confirmed {
            sessionConsentFingerprint = nil
        }
        refreshAuditReport()
        persistToDisk()
    }

    public func setServerBaseURL(_ url: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != snapshot.serverBaseURL else { return }
        snapshot.serverBaseURL = trimmed
        invalidateRemoteSession()
        persistToDisk()
    }

    public func setServerConnected(_ connected: Bool) {
        serverConnected = connected
        if !connected {
            verifiedRemoteRunId = nil
            verifiedRemoteHost = nil
        }
    }

    public func setOutboundState(_ state: OutboundTransmissionState) {
        outboundState = state
    }

    public func markVerifiedRemoteSession(runId: String?, host: String) {
        verifiedRemoteRunId = runId
        verifiedRemoteHost = host
    }

    public func invalidateRemoteSession() {
        serverConnected = false
        verifiedRemoteRunId = nil
        verifiedRemoteHost = nil
        sessionConsentFingerprint = nil
        outboundState = .localPreflight
    }

    public func computeOutboundFingerprint(editorialGoal: String?) -> String {
        let frameSig = snapshot.frames.map { "\($0.assetToken):\($0.isCulled):\($0.locked):\($0.manualGrade?.tempDeltaK ?? 0)" }.joined(separator: "|")
        return "\(snapshot.tripId)|\(snapshot.serverBaseURL)|\(snapshot.narrativeAnchor ?? "")|\(editorialGoal ?? "")|\(verifiedRemoteRunId ?? "")|\(frameSig)"
    }

    public func grantSessionConsent(editorialGoal: String?) {
        snapshot.userConfirmedAudit = true
        sessionConsentFingerprint = computeOutboundFingerprint(editorialGoal: editorialGoal)
        refreshAuditReport()
    }

    public func revokeSessionConsent() {
        sessionConsentFingerprint = nil
        outboundState = .localPreflight
    }

    public func hasValidSessionConsent(editorialGoal: String?) -> Bool {
        guard let granted = sessionConsentFingerprint else { return false }
        return granted == computeOutboundFingerprint(editorialGoal: editorialGoal)
    }

    public var hasActiveVerifiedRemoteSessionForCurrentHost: Bool {
        guard let runId = verifiedRemoteRunId, !runId.isEmpty,
              let host = verifiedRemoteHost,
              host == normalizedServerHost
        else { return false }
        return true
    }

    public var normalizedServerHost: String {
        let raw = snapshot.serverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: raw), let host = url.host {
            if let port = url.port {
                return "\(host):\(port)"
            }
            return host
        }
        return raw
    }

    public func setStatusBanner(_ text: String?) {
        statusBanner = text
    }

    public func buildOutboundPrivacyPayload(
        editorialGoal: String? = nil,
        confirmedOverride: Bool? = nil
    ) -> OutboundPrivacyPayload {
        OutboundPrivacyPayload(
            tripId: snapshot.tripId,
            userConfirmedAudit: confirmedOverride ?? snapshot.userConfirmedAudit,
            editorialGoal: editorialGoal ?? "以暗房杂志美学编排画册并保持锁定封面与手调色温",
            narrativeAnchor: snapshot.narrativeAnchor,
            narrativeStyle: snapshot.narrativeStyle,
            frames: snapshot.frames
        )
    }

    // MARK: - Helpers

    private func invalidateSessionConsent() {
        sessionConsentFingerprint = nil
        if case .serverConfirmed = outboundState {
            outboundState = .localPreflight
        }
    }

    private func invalidateGradeUndoIfTargetMutated(_ assetToken: String) {
        if let last = gradeUndoStack.last,
           last.undoSnapshot.affectedTokens.contains(assetToken)
        {
            gradeUndoStack.removeAll()
        }
    }

    private func pushUndoSnapshot(kind: UndoActionKind, label: String) {
        undoStack.append(UndoEntry(snapshot: snapshot, kind: kind, label: label))
        if undoStack.count > 12 {
            undoStack.removeFirst()
        }
    }

    private func rebuildEditorialSurfaceFromFrames(narrativeStyle: NarrativeStyle) {
        let eligible = snapshot.eligibleFrames
        guard let hero = eligible.first else {
            snapshot.components = [:]
            snapshot.gradeStrategy = nil
            snapshot.palette = []
            refreshAuditReport()
            return
        }
        snapshot.palette = OnDevicePhotoAnalyzer.aggregateDominantPalette(from: eligible)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let isDemo = snapshot.isBuiltInDemo

        let splitItems: [JSONValue] = eligible.dropFirst().map { f in
            let cap: String
            if let localCap = f.localCaption, !localCap.isEmpty {
                cap = localCap
            } else if isDemo && f.assetToken == BuiltInFixtures.coffeeToken {
                cap = "斜阳落进手冲杯沿。"
            } else {
                cap = "\(f.sceneCategory.displayName) · \(f.capturedTimeBucket)"
            }
            return .object([
                "assetToken": .string(f.assetToken),
                "caption": .string(cap),
            ])
        }

        let defaultTitle = snapshot.narrativeAnchor ?? (isDemo ? "午后杉木与斜阳" : "精选摄影集")
        let countLabel = isDemo ? "样片 · \(eligible.count) 张" : "\(eligible.count) 张精选"

        let components: [JSONValue] = [
            .object([
                "id": .string("folio_root"),
                "component": .object([
                    "HeroSpread": .object([
                        "title": .string(defaultTitle),
                        "subtitle": .string(""),
                        "issueLabel": .string("ISSUE 04 · \(countLabel)"),
                        "assetToken": .string(hero.assetToken),
                        "aspectRatio": .double(hero.aspectRatio),
                        "locked": .bool(hero.locked),
                        "gradeBindingPath": .string("/frames/0/manualGrade"),
                        "layoutDensity": .string(narrativeStyle.rawValue),
                        "children": .array([
                            .string("palette_strip"),
                            .string("split_midday"),
                            .string("filmstrip_sequence"),
                            .string("grade_strategy_card"),
                        ]),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("palette_strip"),
                "component": .object([
                    "PaletteStrip": .object([
                        "title": .string("画册主色"),
                        "palettePath": .string("/palette"),
                        "showHexLabels": .bool(false),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("split_midday"),
                "component": .object([
                    "SplitSpread": .object([
                        "layout": .string("asymmetric_60_40"),
                        "title": .string("画面对位"),
                        "caption": .string(isDemo ? "斜阳落进手冲杯沿。" : (eligible.dropFirst(2).first?.localCaption ?? "")),
                        "ratio": .string("3:2"),
                        "spacing": .int(12),
                        "items": .array(splitItems),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("filmstrip_sequence"),
                "component": .object([
                    "FilmStrip": .object([
                        "title": .string("接触印相"),
                        "itemsPath": .string("/frames"),
                        "showExposureBadges": .bool(true),
                        "highlightLocked": .bool(true),
                        "maxVisible": .int(12),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("grade_strategy_card"),
                "component": .object([
                    "GradeStrategyCard": .object([
                        "title": .string("色调对齐建议"),
                        "strategyPath": .string("/gradeStrategy"),
                        "actionId": .string("grade_strategy"),
                        "showExcludedReasons": .bool(true),
                    ]),
                ]),
            ]),
        ]

        let events: [AgUiEvent] = [
            AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: nowMs, threadId: snapshot.threadId, runId: "run_local_rebuild"),
            AgUiEvent(
                type: "CUSTOM",
                seq: 2,
                timestamp: nowMs + 20,
                threadId: snapshot.threadId,
                runId: "run_local_rebuild",
                name: CatalogRegistry.a2uiNamespace,
                value: .object([
                    "createSurface": .object([
                        "surfaceId": .string(snapshot.surfaceId),
                        "catalogId": .string(CatalogRegistry.catalogId),
                        "rootComponentId": .string("folio_root"),
                    ]),
                ])
            ),
            AgUiEvent(
                type: "CUSTOM",
                seq: 3,
                timestamp: nowMs + 40,
                threadId: snapshot.threadId,
                runId: "run_local_rebuild",
                name: CatalogRegistry.a2uiNamespace,
                value: .object([
                    "updateComponents": .object([
                        "surfaceId": .string(snapshot.surfaceId),
                        "components": .array(components),
                    ]),
                ])
            ),
            AgUiEvent(type: "RUN_FINISHED", seq: 4, timestamp: nowMs + 60, threadId: snapshot.threadId, runId: "run_local_rebuild"),
        ]

        _ = applyEventBatchAtomically(events, recordUndo: false, persistAfter: false)
        recomputeGradeStrategy(referenceToken: hero.assetToken)
        refreshAuditReport()
    }

    private func refreshAuditReport() {
        lastAuditReport = Self.buildAuditReport(for: snapshot)
    }

    private static func buildAuditReport(for snap: FolioSnapshot) -> PrivacyAuditReport {
        let payload = OutboundPrivacyPayload(
            tripId: snap.tripId,
            userConfirmedAudit: snap.userConfirmedAudit,
            editorialGoal: "以暗房杂志美学编排画册并保持锁定封面与手调色温",
            narrativeAnchor: snap.narrativeAnchor,
            narrativeStyle: snap.narrativeStyle,
            frames: snap.frames
        )
        return PrivacyFirewall.inspectOutboundPayload(payload)
    }

    private static func humanReadableReason(for code: String) -> String {
        if code.hasPrefix("HOST_CHROME_FORBIDDEN_IN_CATALOG") {
            return "检测到模型企图接管调色或隐私等安全面板，已按白名单拦截"
        }
        if code.hasPrefix("UNKNOWN_A2UI_COMPONENT") {
            return "检测到未登记的画册组件类型，已拒绝渲染"
        }
        if code.hasPrefix("SEQ_GAP_DETECTED") || code.hasPrefix("NON_MONOTONIC_SEQ") {
            return "检测到事件序列跳号或乱序，已中止本次更新"
        }
        if code.hasPrefix("LOCKED_FRAME_OVERWRITE_FORBIDDEN") {
            return "已保护锁定照片与手调参数，未允许覆盖"
        }
        if code.hasPrefix("FORBIDDEN_IMAGE_OR_RAW_CONTENT") || code.hasPrefix("FORBIDDEN_GPS_COORDINATES") {
            return "检测到包含原图数据或精确坐标，已在本地拦下"
        }
        if code.hasPrefix("FORBIDDEN_PII_OR_RAW_OCR") {
            return "检测到手机号、邮箱、证件号或链接等敏感信息，已拦下"
        }
        if code.hasPrefix("FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN") {
            return "检测到违规的整包数据回传请求，已拦截"
        }
        return "检测到不符合协议约束的更新：\(code)"
    }
}
