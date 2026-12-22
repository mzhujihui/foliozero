import Foundation

// MARK: - Appearance & Fallback Error Models

public enum FolioThemePreference: String, Codable, Sendable, CaseIterable {
    case dark
    case light
    case system

    public var label: String {
        switch self {
        case .dark: return "暗房"
        case .light: return "棉纸"
        case .system: return "系统"
        }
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

    public init(
        tripId: String = BuiltInFixtures.tripId,
        threadId: String = BuiltInFixtures.threadId,
        surfaceId: String = BuiltInFixtures.surfaceId,
        rootComponentId: String = "folio_root",
        title: String = "午后杉木与斜阳",
        narrativeAnchor: String? = nil,
        narrativeStyle: NarrativeStyle = .editorialClassic,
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
        activeRunId: String? = nil
    ) {
        self.tripId = tripId
        self.threadId = threadId
        self.surfaceId = surfaceId
        self.rootComponentId = rootComponentId
        self.title = title
        self.narrativeAnchor = narrativeAnchor
        self.narrativeStyle = narrativeStyle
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
    @Published public private(set) var statusBanner: String?
    @Published public private(set) var serverConnected: Bool = false

    private var undoStack: [FolioSnapshot] = []
    private var gradeUndoStack: [GradeUndoSnapshot] = []
    private let storageURL: URL
    private let assetStore: LocalAssetStore
    private let analyzer: OnDevicePhotoAnalyzer

    public var canUndoLayout: Bool { !undoStack.isEmpty }
    public var canUndoGrade: Bool { !gradeUndoStack.isEmpty }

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
        let needsBuiltInSeed = initialSnapshot.components.isEmpty && autoLoadBuiltInIfEmpty
        self.snapshot = initialSnapshot
        self.lastAuditReport = Self.buildAuditReport(for: initialSnapshot)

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
        pushUndoSnapshot()
        let seedFrames = BuiltInFixtures.kyotoFrames()
        var fresh = FolioSnapshot(
            narrativeAnchor: "京都雨后半日建筑散步",
            themePreference: snapshot.themePreference,
            serverBaseURL: snapshot.serverBaseURL
        )
        fresh.frames = seedFrames
        snapshot = fresh
        _ = applyEventBatchAtomically(BuiltInFixtures.initialKyotoEvents(), recordUndo: false, persistAfter: false)
        snapshot.frames = seedFrames
        recomputeGradeStrategy()
        fallbackAlert = nil
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已恢复京都 35mm 内置样片画册"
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
            pushUndoSnapshot()
        }
        snapshot = working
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
            detail: "\(humanReason)（已原子回滚，原画册封面、排版与手调参数完好无损）",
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
        pushUndoSnapshot()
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

        snapshot = updated
        recomputeGradeStrategy()
        refreshAuditReport()
        persistToDisk()
    }

    public func updateManualGrade(for assetToken: String, grade: ManualGrade) {
        let clamped = GradingEngine.clampGrade(grade)
        var updated = snapshot
        guard let idx = updated.frames.firstIndex(where: { $0.assetToken == assetToken }) else { return }
        updated.frames[idx].manualGrade = clamped
        if var lockRec = updated.lockedAssets[assetToken] {
            lockRec.manualGrade = clamped
            updated.lockedAssets[assetToken] = lockRec
        }
        snapshot = updated
        recomputeGradeStrategy(referenceToken: assetToken)
        refreshAuditReport()
        persistToDisk()
    }

    public func recomputeGradeStrategy(referenceToken: String? = nil, includeIndoor: Bool = false) {
        let ref = referenceToken ?? snapshot.coverAssetToken ?? snapshot.eligibleFrames.first?.assetToken
        guard let ref,
              let refFrame = snapshot.frames.first(where: { $0.assetToken == ref })
        else {
            return
        }
        let grade = refFrame.manualGrade ?? ManualGrade.portraCool
        if let plan = try? GradingEngine.computeGroupGradePlan(
            frames: snapshot.frames,
            referenceAssetToken: ref,
            options: .init(referenceGrade: grade, includeIndoor: includeIndoor)
        ) {
            snapshot.gradeStrategy = plan
            if let encoded = try? JSONValue.fromEncodable(plan) {
                snapshot.dataModel = snapshot.dataModel.setting(value: encoded, atPointer: "/gradeStrategy")
            }
        }
    }

    @discardableResult
    public func applyGroupGradeStrategy() -> Int {
        guard let plan = snapshot.gradeStrategy, !plan.targets.isEmpty else { return 0 }
        pushUndoSnapshot()
        let result = GradingEngine.applyGradePlanWithUndo(frames: snapshot.frames, plan: plan)
        snapshot.frames = result.nextFrames
        gradeUndoStack.append(result.undoSnapshot)
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已同步调色至 \(plan.targets.count) 张日景照片，自动保护夜景"
        return plan.targets.count
    }

    @discardableResult
    public func undoLastGradeSync() -> Bool {
        guard let undo = gradeUndoStack.popLast() else { return false }
        snapshot.frames = GradingEngine.undoGradePlan(frames: snapshot.frames, snapshot: undo)
        recomputeGradeStrategy()
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已撤销上一次同组调色同步"
        return true
    }

    @discardableResult
    public func undoLastLayout() -> Bool {
        guard let prev = undoStack.popLast() else { return false }
        snapshot = prev
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已恢复至上一版画册排版"
        return true
    }

    // MARK: - Local Cull Basket

    public func cullFrame(assetToken: String, reason: String = "用户移入本地废片篮") {
        guard snapshot.lockedAssets[assetToken]?.locked != true else {
            _ = triggerRollback(
                errors: ["LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(assetToken)"],
                title: "已锁定封面受保护"
            )
            return
        }
        pushUndoSnapshot()
        guard let idx = snapshot.frames.firstIndex(where: { $0.assetToken == assetToken }) else { return }
        snapshot.frames[idx].isCulled = true
        snapshot.frames[idx].cullReason = reason
        rebuildEditorialSurfaceFromFrames(narrativeStyle: snapshot.narrativeStyle)
        persistToDisk()
    }

    public func restoreCulledFrame(assetToken: String) {
        pushUndoSnapshot()
        guard let idx = snapshot.frames.firstIndex(where: { $0.assetToken == assetToken }) else { return }
        snapshot.frames[idx].isCulled = false
        snapshot.frames[idx].cullReason = nil
        rebuildEditorialSurfaceFromFrames(narrativeStyle: snapshot.narrativeStyle)
        persistToDisk()
    }

    // MARK: - Real Imported Photos Pipeline (Appending with Stable IDs, Never Wiping)

    public func importPhotoDataBatch(_ items: [(data: Data, fileExtension: String)]) async {
        guard !items.isEmpty else { return }
        isBusy = true
        defer { isBusy = false }

        let targetTripId = "local_roll_01"
        var newTokens: [String] = []
        for item in items.prefix(24) {
            if let token = try? assetStore.registerImportedImageData(
                item.data,
                tripId: targetTripId,
                fileExtension: item.fileExtension
            ) {
                newTokens.append(token)
            }
        }
        guard !newTokens.isEmpty else { return }

        let startingStop = snapshot.frames.count + 1
        let existingNonBuiltIn = snapshot.tripId == BuiltInFixtures.tripId ? [] : snapshot.frames
        let analysis = await analyzer.analyzeBatch(
            assetTokens: newTokens,
            startingStopIndex: existingNonBuiltIn.isEmpty ? 1 : startingStop,
            existingFrames: existingNonBuiltIn
        )

        pushUndoSnapshot()
        if existingNonBuiltIn.isEmpty {
            // Transition cleanly from built-in sample showcase to user's own photo roll
            snapshot.tripId = targetTripId
            snapshot.threadId = "thread_\(targetTripId)"
            snapshot.surfaceId = "surf_\(targetTripId)"
            snapshot.lockedAssets = [:]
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

        snapshot.palette = analysis.aggregatedPalette
        rebuildEditorialSurfaceFromFrames(narrativeStyle: snapshot.narrativeStyle)
        persistToDisk()
        statusBanner = "端侧分析完成：导入 \(newTokens.count) 张（折叠 \(analysis.duplicateCount) 张重复、\(analysis.blurryCount) 张糊片）"
    }

    // MARK: - Offline Patch-in-Place Relayout (Strict Protocol Transaction)

    @discardableResult
    public func performOfflineRelayout(prompt: String) -> BatchValidationResult {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetStyle: NarrativeStyle
        if trimmed.contains("留白") || trimmed.contains("极简") || trimmed.lowercased().contains("minimal") {
            targetStyle = .minimalWhitespace
        } else if trimmed.contains("建筑") || trimmed.lowercased().contains("architect") {
            targetStyle = .architecturalZine
        } else if trimmed.contains("胶片") || trimmed.contains("接触") || trimmed.lowercased().contains("contact") {
            targetStyle = .cinematicContact
        } else if trimmed.contains("经典") || trimmed.contains("恢复") {
            targetStyle = .editorialClassic
        } else {
            targetStyle = snapshot.narrativeStyle == .minimalWhitespace ? .editorialClassic : .minimalWhitespace
        }

        let whitespaceScale: Double = (targetStyle == .minimalWhitespace) ? 1.6 : (targetStyle == .architecturalZine ? 1.35 : 1.0)
        let eligible = snapshot.eligibleFrames
        guard let coverToken = snapshot.coverAssetToken ?? eligible.first?.assetToken else {
            return triggerRollback(errors: ["NO_ELIGIBLE_FRAMES"], title: "无可排版照片")
        }
        let coverFrame = snapshot.frames.first(where: { $0.assetToken == coverToken })
        let isLocked = snapshot.isCoverLocked
        let preservedGrade = coverFrame?.manualGrade
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        let heroTitle: String
        let heroSub: String
        let issueLabel: String
        let anchor = snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeAnchor = (anchor?.isEmpty == false) ? anchor : nil
        let moodLabel = coverFrame?.toneProfile?.keyMood.displayName
        let moodTag = coverFrame?.toneProfile?.keyMood.shortTag ?? "DAYLIGHT"
        let ambientBadge = eligible.compactMap { $0.ambientKeywords?.first }.prefix(2).joined(separator: " / ")
        let toneHint = [moodLabel, ambientBadge.isEmpty ? nil : ambientBadge].compactMap { $0 }.joined(separator: " · ")

        switch targetStyle {
        case .minimalWhitespace:
            heroTitle = activeAnchor.map { "\($0) · 留白版" } ?? "午后杉木 · 留白版"
            heroSub = isLocked
                ? "已 100% 保留锁定封面与暗房手调参数\(toneHint.isEmpty ? "" : " · \(toneHint)")"
                : "极简留白装裱 · 收束文字呼吸感\(toneHint.isEmpty ? "" : " · \(toneHint)")"
            issueLabel = "ISSUE 04 · MINIMAL · \(moodTag)"
        case .architecturalZine:
            heroTitle = activeAnchor ?? "光影与几何"
            heroSub = "建筑画册节奏 · 强化线条与冷暖对比\(toneHint.isEmpty ? "" : " · \(toneHint)")"
            issueLabel = "ISSUE 04 · ARCHITECTURAL · \(moodTag)"
        case .cinematicContact:
            heroTitle = activeAnchor ?? "35mm 接触印相"
            heroSub = "电影分镜序列 · 突出胶片颗粒与时间轴\(toneHint.isEmpty ? "" : " · \(toneHint)")"
            issueLabel = "ISSUE 04 · CONTACT · \(moodTag)"
        case .editorialClassic:
            heroTitle = activeAnchor ?? "午后杉木与斜阳"
            heroSub = "端侧已折叠 \(snapshot.culledFrames.count) 张重复与糊片 · \(eligible.count) 张精选\(toneHint.isEmpty ? "" : " · \(toneHint)")"
            issueLabel = "ISSUE 04 · \(eligible.count) FRAMES · \(moodTag)"
        }

        let secondary = eligible.filter { $0.assetToken != coverToken }
        let splitItems: [JSONValue] = secondary.prefix(2).map { f in
            let parts = [
                f.relativeStopLabel,
                f.toneProfile?.keyMood.displayName,
                f.ambientKeywords?.first,
            ].compactMap { $0 }
            return .object([
                "assetToken": .string(f.assetToken),
                "caption": .string(parts.joined(separator: " · ")),
            ])
        }

        var children: [JSONValue] = []
        var components: [JSONValue] = []

        if targetStyle == .minimalWhitespace {
            children = [
                .string("divider_minimal"),
                .string("note_opening"),
                .string("palette_strip"),
                .string("split_midday"),
                .string("filmstrip_sequence"),
                .string("grade_strategy_card"),
            ]
            components.append(.object([
                "id": .string("divider_minimal"),
                "component": .object([
                    "SectionDivider": .object([
                        "label": .string("01 / NEGATIVE SPACE"),
                        "chapterIndex": .int(1),
                        "timeBucket": .string("07:30-20:30"),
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
                        "body": .string("收束旁白并拉大页边距，让湿润石板、清水混凝土与雨夜微光以更大留白独立发声。"),
                        "tone": .string("minimal"),
                        "align": .string("center"),
                    ]),
                ]),
            ]))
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
                        "label": .string("ACT II · RAIN & AMBER"),
                        "chapterIndex": .int(2),
                        "timeBucket": .string("20:00-20:30"),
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
                    "aspectRatio": .double(coverFrame?.aspectRatio ?? 1.5),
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
                    "title": .string(targetStyle == .minimalWhitespace ? "克制色阶 · 5-Color" : "CoreImage · 5-Color Palette"),
                    "palettePath": .string("/palette"),
                    "showHexLabels": .bool(targetStyle != .minimalWhitespace),
                ]),
            ]),
        ]))

        components.append(.object([
            "id": .string("split_midday"),
            "component": .object([
                "SplitSpread": .object([
                    "layout": .string(targetStyle == .minimalWhitespace ? "minimal_framed" : "asymmetric_60_40"),
                    "title": .string(targetStyle == .minimalWhitespace ? "光影对位" : "清水混凝土与午后斜阳"),
                    "caption": .string(targetStyle == .minimalWhitespace ? "大留白装裱 · 零裁切呼吸感" : "清水混凝土切开冷蓝天空，斜阳落进手冲杯沿。"),
                    "ratio": .string(targetStyle == .minimalWhitespace ? "1:1" : "3:2"),
                    "spacing": .int(targetStyle == .minimalWhitespace ? 24 : 10),
                    "whitespaceScale": .double(whitespaceScale),
                    "items": .array(splitItems),
                ]),
            ]),
        ]))

        components.append(.object([
            "id": .string("filmstrip_sequence"),
            "component": .object([
                "FilmStrip": .object([
                    "title": .string(targetStyle == .minimalWhitespace ? "序列索引" : "精选接触印相序列"),
                    "itemsPath": .string("/frames"),
                    "showExposureBadges": .bool(targetStyle != .minimalWhitespace),
                    "highlightLocked": .bool(true),
                    "maxVisible": .int(8),
                ]),
            ]),
        ]))

        components.append(.object([
            "id": .string("grade_strategy_card"),
            "component": .object([
                "GradeStrategyCard": .object([
                    "title": .string("AG-UI 色调对齐策略"),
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
            statusBanner = "已切换「\(targetStyle.displayName)」· 封面与暗房调色 100% 保留"
        }
        return result
    }

    // MARK: - Chaos Security Self-Tests

    @discardableResult
    public func runChaosSelfTest(_ testCase: BuiltInFixtures.ChaosCase) -> BatchValidationResult {
        if testCase == .privacyBase64AndGpsLeak {
            let report = PrivacyFirewall.inspectJSONValue(BuiltInFixtures.maliciousPrivacyJSON())
            return triggerRollback(
                errors: report.violations,
                title: "零像素防火墙已拦截违规外发"
            )
        }

        // Ensure cover is locked when testing locked-cover overwrite protection
        let coverToken = snapshot.coverAssetToken ?? BuiltInFixtures.heroToken
        if testCase == .overwriteLockedCover && !snapshot.isCoverLocked {
            setFrameLocked(assetToken: coverToken, locked: true, isCover: true)
        }

        let chaosEvents = BuiltInFixtures.chaosEvents(
            for: testCase,
            surfaceId: snapshot.surfaceId,
            lockedCoverToken: coverToken
        )
        return applyEventBatchAtomically(chaosEvents, recordUndo: false, persistAfter: false)
    }

    // MARK: - Theme & Settings

    public func setThemePreference(_ pref: FolioThemePreference) {
        snapshot.themePreference = pref
        persistToDisk()
    }

    /// Stage 3: Sets or clears the optional 3-second thematic anchor (≤ 64 chars) after PrivacyFirewall PII/GPS/Base64 auditing.
    @discardableResult
    public func setNarrativeAnchor(_ rawAnchor: String?) -> [String] {
        let trimmed = rawAnchor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            snapshot.narrativeAnchor = nil
            refreshAuditReport()
            persistToDisk()
            statusBanner = "已清除主题锚点"
            return []
        }

        let violations = PrivacyFirewall.validateSensitiveText(trimmed, fieldLabel: "narrativeAnchor", maxLength: 64)
        if !violations.isEmpty {
            _ = triggerRollback(
                errors: violations,
                title: "主题锚点包含敏感信息已被防火墙拦截"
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
        refreshAuditReport()
        persistToDisk()
        statusBanner = "已锚定主题「\(trimmed)」"
        return []
    }

    public func setUserConfirmedAudit(_ confirmed: Bool) {
        snapshot.userConfirmedAudit = confirmed
        refreshAuditReport()
        persistToDisk()
    }

    public func setServerBaseURL(_ url: String) {
        snapshot.serverBaseURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        persistToDisk()
    }

    public func setServerConnected(_ connected: Bool) {
        serverConnected = connected
    }

    public func setStatusBanner(_ text: String?) {
        statusBanner = text
    }

    public func buildOutboundPrivacyPayload(editorialGoal: String? = nil) -> OutboundPrivacyPayload {
        OutboundPrivacyPayload(
            tripId: snapshot.tripId,
            userConfirmedAudit: snapshot.userConfirmedAudit,
            editorialGoal: editorialGoal ?? "以暗房杂志美学编排画册并保持锁定封面与手调色温",
            narrativeAnchor: snapshot.narrativeAnchor,
            narrativeStyle: snapshot.narrativeStyle,
            frames: snapshot.frames
        )
    }

    // MARK: - Helpers

    private func pushUndoSnapshot() {
        undoStack.append(snapshot)
        if undoStack.count > 12 {
            undoStack.removeFirst()
        }
    }

    private func rebuildEditorialSurfaceFromFrames(narrativeStyle: NarrativeStyle) {
        let eligible = snapshot.eligibleFrames
        guard let hero = eligible.first else {
            return
        }
        snapshot.palette = OnDevicePhotoAnalyzer.aggregateDominantPalette(from: eligible)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        let splitItems: [JSONValue] = eligible.dropFirst().prefix(2).map { f in
            .object([
                "assetToken": .string(f.assetToken),
                "caption": .string("\(f.relativeStopLabel) · \(f.capturedTimeBucket)"),
            ])
        }

        let components: [JSONValue] = [
            .object([
                "id": .string("folio_root"),
                "component": .object([
                    "HeroSpread": .object([
                        "title": .string(snapshot.tripId == BuiltInFixtures.tripId ? "午后杉木与斜阳" : "本地暗房精选集"),
                        "subtitle": .string("端侧已筛选 \(eligible.count) 张精选 · 折叠 \(snapshot.culledFrames.count) 张废片"),
                        "issueLabel": .string("ISSUE 04 · \(eligible.count) FRAMES · \(hero.sceneCategory.rawValue.uppercased())"),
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
                        "title": .string("CoreImage · 5-Color Palette"),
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
                        "title": .string("光影与秩序"),
                        "caption": .string("端侧 Vision 显著性与色温分析自动编排，原图 0 字节外发。"),
                        "ratio": .string("3:2"),
                        "spacing": .int(10),
                        "items": .array(splitItems),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("filmstrip_sequence"),
                "component": .object([
                    "FilmStrip": .object([
                        "title": .string("精选接触印相序列"),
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
                        "title": .string("AG-UI 色调对齐策略"),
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
            return "检测到模型企图越权下发宿主安全组件（Host Chrome），已按协议白名单硬拦截"
        }
        if code.hasPrefix("UNKNOWN_A2UI_COMPONENT") {
            return "检测到未在 A2UI 杂志积木白名单登记的未知组件，已拒绝渲染"
        }
        if code.hasPrefix("SEQ_GAP_DETECTED") || code.hasPrefix("NON_MONOTONIC_SEQ") {
            return "检测到 AG-UI 事件序列跳号或乱序，触发完整性熔断"
        }
        if code.hasPrefix("LOCKED_FRAME_OVERWRITE_FORBIDDEN") {
            return "检测到重排补丁试图替换已锁定封面或篡改手调暗房参数，已强制保护"
        }
        if code.hasPrefix("FORBIDDEN_IMAGE_OR_RAW_CONTENT") || code.hasPrefix("FORBIDDEN_GPS_COORDINATES") {
            return "检测到违规外发原始图像数据或精确 GPS 坐标，零像素防火墙已硬拦截"
        }
        if code.hasPrefix("FORBIDDEN_PII_OR_RAW_OCR") {
            return "检测到手机号、邮箱、身份证或外部链接等敏感信息，隐私防火墙已硬拦截"
        }
        if code.hasPrefix("FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN") {
            return "检测到违规的整包 DataModel 回传请求，已按协议拦截"
        }
        return "检测到不符合 FolioZero 协议规范的事件：\(code)"
    }
}
