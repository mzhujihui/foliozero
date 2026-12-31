import CoreGraphics
import Foundation

// MARK: - A2UI v1.0 & Artboard v1 Atomic Protocol Transaction Validator

/// Namespace for atomic A2UI v1.0 & `foliozero.artboard.v1` stream validation and chaos self-testing.
public enum A2UITransactionValidator {
    @MainActor
    public static func humanReadableReason(for code: String) -> String {
        SurfaceStore.humanReadableReason(for: code)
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


public struct BatchValidationResult: Sendable, Equatable {
    public let committed: Bool
    public let errors: [String]
    public let appliedEventCount: Int
}


@MainActor
extension SurfaceStore {
    // MARK: - Atomic Transactional Event Validation & Commit

    @discardableResult
    public func applyEventBatchAtomically(
        _ events: [AgUiEvent],
        recordUndo: Bool = true,
        persistAfter: Bool = true,
        expectedRevision: UInt64? = nil
    ) -> BatchValidationResult {
        if let expectedRevision, expectedRevision != snapshot.projectRevision {
            return BatchValidationResult(committed: false, errors: ["STALE_PROJECT_REVISION"], appliedEventCount: 0)
        }
        guard !events.isEmpty else {
            return triggerRollback(errors: ["EMPTY_EVENT_STREAM"], title: fzL("validator.empty_stream"))
        }

        var working = snapshot
        var errors: [String] = []
        var expectedSeq = 1
        var createdSurfaceRoots: [String: String] = [:]
        var deletedSurfaces = Set<String>()

        // Snapshot existing locked cover (including explicit userLockedCoverToken) before applying incoming patch
        var enforcedLockedAssets = working.lockedAssets
        if let pinnedHero = working.userLockedCoverToken,
           let pinnedFrame = working.frames.first(where: { $0.assetToken == pinnedHero && !$0.isCulled })
        {
            enforcedLockedAssets[pinnedHero] = LockedAssetRecord(
                locked: true,
                role: "cover",
                manualGrade: pinnedFrame.manualGrade
            )
        } else if let existingCover = working.coverAssetToken,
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
                if ns == CatalogRegistry.artboardNamespace {
                    guard let envelope = ev.value?.objectValue, envelope.count == 1,
                          let kind = envelope.keys.first
                    else {
                        errors.append("ARTBOARD_ENVELOPE_MUST_HAVE_SINGLE_KEY")
                        continue
                    }
                    guard CatalogRegistry.artboardEnvelopeMessages.contains(kind) else {
                        errors.append("UNKNOWN_ARTBOARD_ENVELOPE:\(kind)")
                        continue
                    }
                    let body = envelope[kind]?.objectValue ?? [:]
                    guard let sid = body["surfaceId"]?.stringValue, !sid.isEmpty else {
                        errors.append("MISSING_SURFACE_ID")
                        continue
                    }

                    if kind == "updateArtboard" {
                        guard let rawDocVal = body["document"] else {
                            errors.append("INVALID_ARTBOARD_OBJECT")
                            continue
                        }
                        if let decodedDoc = Self.validateAndDecodeStreamedArtboard(
                            rawDocVal,
                            snapshot: working,
                            enforcedLockedAssets: enforcedLockedAssets,
                            errors: &errors
                        ) {
                            working.surfaceId = sid
                            working.curatedArtboardDocument = decodedDoc
                            if let matchedLayout = RealPhotoArtboardLayoutKind.fromProtocolIdentifier(decodedDoc.direction.axes.layout) {
                                var draft = working.resolvedArtboardDraft()
                                draft.layoutKind = matchedLayout
                                working.artboardDraft = draft
                            }
                        }
                    } else if kind == "patchArtboard" {
                        guard let patchOps = body["patches"]?.arrayValue, !patchOps.isEmpty else {
                            errors.append("INVALID_ARTBOARD_PATCH_ARRAY")
                            continue
                        }
                        guard let existingDoc = working.curatedArtboardDocument,
                              let baseDocVal = try? JSONValue.fromEncodable(existingDoc)
                        else {
                            errors.append("MISSING_ARTBOARD_FOR_PATCH:\(sid)")
                            continue
                        }
                        if let patchedVal = Self.applyRFC6902PatchToJSONValue(
                            base: baseDocVal,
                            patches: patchOps,
                            allowedOps: allowedPatchOps,
                            errors: &errors
                        ),
                           let decodedDoc = Self.validateAndDecodeStreamedArtboard(
                               patchedVal,
                               snapshot: working,
                               enforcedLockedAssets: enforcedLockedAssets,
                               errors: &errors
                           )
                        {
                            working.surfaceId = sid
                            working.curatedArtboardDocument = decodedDoc
                            if let matchedLayout = RealPhotoArtboardLayoutKind.fromProtocolIdentifier(decodedDoc.direction.axes.layout) {
                                var draft = working.resolvedArtboardDraft()
                                draft.layoutKind = matchedLayout
                                working.artboardDraft = draft
                            }
                        }
                    } else if kind == "updateArtboardDeck" {
                        guard let rawDeckVal = body["deck"] else {
                            errors.append("INVALID_ARTBOARD_DECK_OBJECT")
                            continue
                        }
                        if let decodedDeck = Self.validateAndDecodeStreamedArtboardDeck(
                            rawDeckVal,
                            snapshot: working,
                            enforcedLockedAssets: enforcedLockedAssets,
                            errors: &errors
                        ) {
                            working.surfaceId = sid
                            working.curatedArtboardDeck = decodedDeck
                        }
                    } else if kind == "patchArtboardDeck" {
                        guard let patchOps = body["patches"]?.arrayValue, !patchOps.isEmpty else {
                            errors.append("INVALID_ARTBOARD_DECK_PATCH_ARRAY")
                            continue
                        }
                        guard let existingDeck = working.curatedArtboardDeck,
                              let baseDeckVal = try? JSONValue.fromEncodable(existingDeck)
                        else {
                            errors.append("MISSING_ARTBOARD_DECK_FOR_PATCH:\(sid)")
                            continue
                        }
                        if let patchedVal = Self.applyRFC6902PatchToJSONValue(
                            base: baseDeckVal,
                            patches: patchOps,
                            allowedOps: allowedPatchOps,
                            errors: &errors
                        ),
                           let decodedDeck = Self.validateAndDecodeStreamedArtboardDeck(
                               patchedVal,
                               snapshot: working,
                               enforcedLockedAssets: enforcedLockedAssets,
                               errors: &errors
                           )
                        {
                            working.surfaceId = sid
                            working.curatedArtboardDeck = decodedDeck
                        }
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
            return triggerRollback(errors: errors, title: fzL("canvas.blocked.title"))
        }

        if !streamedText.isEmpty {
            working.lastAssistantSummary = streamedText
        }

        if recordUndo {
            pushUndoSnapshot(kind: .relayout, label: fzL("undo.relayout"))
        }
        working.projectRevision = snapshot.projectRevision &+ 1
        snapshot = working
        mutationGeneration += 1
        invalidateSessionConsent()
        fallbackAlert = nil
        refreshAuditReport()
        if persistAfter {
            persistToDisk()
        }

        return BatchValidationResult(committed: true, errors: [], appliedEventCount: events.count)
    }

    func triggerRollback(errors: [String], title: String) -> BatchValidationResult {
        let unique = Array(NSOrderedSet(array: errors)) as? [String] ?? errors
        let primaryCode = unique.first ?? "PROTOCOL_VIOLATION"
        let humanReason = Self.humanReadableReason(for: primaryCode)
        fallbackAlert = FallbackErrorAlert(
            code: primaryCode,
            title: title,
            detail: fzL("validator.rollback_detail", humanReason),
            rolledBack: true
        )
        return BatchValidationResult(committed: false, errors: unique, appliedEventCount: 0)
    }

    public func dismissFallbackAlert() {
        fallbackAlert = nil
    }


    // MARK: - Offline Patch-in-Place Relayout (Strict Protocol Transaction)

    public static func parseOfflineStyle(from prompt: String) -> NarrativeStyle? {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()
        if trimmed.contains("留白") || trimmed.contains("极简") || lowered.contains("minimal") {
            return .minimalWhitespace
        }
        if trimmed.contains("建筑") || trimmed.contains("对称") || trimmed.contains("规整") || lowered.contains("architect") {
            return .architecturalZine
        }
        if trimmed.contains("胶片") || trimmed.contains("接触") || trimmed.contains("一览") || lowered.contains("contact") {
            return .cinematicContact
        }
        if trimmed.contains("经典") || trimmed.contains("大图") || trimmed.contains("恢复") || lowered.contains("classic") {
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
            statusBanner = fzL("validator.offline_hint")
            return BatchValidationResult(committed: false, errors: ["UNRECOGNIZED_OFFLINE_STYLE"], appliedEventCount: 0)
        }

        let whitespaceScale: Double = switch targetStyle {
        case .minimalWhitespace: 1.6
        case .architecturalZine: 1.35
        case .cinematicContact: 1.0
        case .editorialClassic: 1.0
        }

        let eligible = snapshot.eligibleFrames
        let resolvedCoverToken: String? = {
            if let pinned = snapshot.userLockedCoverToken,
               eligible.contains(where: { $0.assetToken == pinned })
            {
                return pinned
            }
            if let current = snapshot.coverAssetToken,
               eligible.contains(where: { $0.assetToken == current })
            {
                return current
            }
            return MomentsGridPlanner.selectAutoCover(from: eligible, localMetadata: snapshot.frameLocalMetadata)?.assetToken
                ?? eligible.first?.assetToken
        }()
        guard let coverToken = resolvedCoverToken else {
            return triggerRollback(errors: ["NO_ELIGIBLE_FRAMES"], title: fzL("validator.no_frames"))
        }
        let previousCover = snapshot.coverAssetToken
        let coverFrame = snapshot.frames.first(where: { $0.assetToken == coverToken })
        let isLocked = preserveLockedCover ? snapshot.isCoverLocked : false
        let preservedGrade = coverFrame?.manualGrade
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        let isDemo = snapshot.isBuiltInDemo
        let anchor = snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeAnchor = (anchor?.isEmpty == false) ? anchor : nil
        let chapters = isDemo ? [] : snapshot.realTimeChapters()

        let countLabel = isDemo ? fzL("canvas.issue.demo_count", eligible.count) : fzL("canvas.issue.curated_count", eligible.count)
        let defaultUserTitle: String = {
            if let firstChapter = chapters.first {
                return "\(firstChapter.title) · \(fzL("social.count_curated", eligible.count))"
            }
            return fzL("store.default.issue_title")
        }()

        let heroTitle: String
        let heroSub: String = ""
        let issueLabel: String = countLabel

        switch targetStyle {
        case .minimalWhitespace:
            heroTitle = activeAnchor ?? (isDemo ? BuiltInFixtures.defaultDemoTitle : defaultUserTitle)
        case .architecturalZine:
            heroTitle = activeAnchor ?? (isDemo ? fzL("strip.demo.arch_title") : defaultUserTitle)
        case .cinematicContact:
            heroTitle = activeAnchor ?? (isDemo ? BuiltInFixtures.defaultDemoTitle : defaultUserTitle)
        case .editorialClassic:
            heroTitle = activeAnchor ?? (isDemo ? BuiltInFixtures.defaultDemoTitle : defaultUserTitle)
        }

        let secondary = eligible.filter { $0.assetToken != coverToken }
        let chaptered = Self.buildChapteredSpreadComponents(
            secondaryFrames: secondary,
            chapters: chapters,
            narrativeStyle: targetStyle,
            whitespaceScale: whitespaceScale,
            isDemo: isDemo,
            localMetadata: snapshot.frameLocalMetadata
        )

        var children: [JSONValue] = [.string("palette_strip")]
        var components: [JSONValue] = []

        if targetStyle == .cinematicContact {
            children.append(.string("filmstrip_sequence"))
            children.append(contentsOf: chaptered.childIds.map { .string($0) })
            children.append(.string("grade_strategy_card"))
        } else {
            // Never inject instructional EditorialNote copy ("放大页边距，减少多余装饰…") into the printed artwork!
            children.append(contentsOf: chaptered.childIds.map { .string($0) })
            children.append(.string("filmstrip_sequence"))
            children.append(.string("grade_strategy_card"))
        }

        components.append(.object([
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
        ]))

        components.append(.object([
            "id": .string("palette_strip"),
            "component": .object([
                "PaletteStrip": .object([
                    "title": .string(fzL("strip.palette.title")),
                    "palettePath": .string("/palette"),
                    "showHexLabels": .bool(targetStyle == .architecturalZine),
                ]),
            ]),
        ]))

        components.append(contentsOf: chaptered.components)

        components.append(.object([
            "id": .string("filmstrip_sequence"),
            "component": .object([
                "FilmStrip": .object([
                    "title": .string(fzL("strip.filmstrip.title")),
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
                    "title": .string(fzL("strip.grade_card.title")),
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
                ? fzL("validator.switched_keep_cover", targetStyle.displayName)
                : fzL("validator.switched", targetStyle.displayName)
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
                title: fzL("canvas.blocked.title")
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
                return triggerRollback(errors: res.errors, title: fzL("canvas.blocked.title"))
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
                    detail: passed ? fzL("validator.chaos_privacy_pass") : fzL("validator.chaos_privacy_fail")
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
                    detail: passed ? fzL("validator.chaos_sample_pass") : fzL("validator.chaos_sample_fail", String(res.committed), res.appliedEventCount)
                ))
            }
        }
        return results
    }


    /// Shared chaptered SplitSpread + SectionDivider builder so every SectionDivider is strictly placed
    /// BEFORE its own chapter's photos (never trailing after all photos), with zero empty dividers.
    static func buildChapteredSpreadComponents(
        secondaryFrames: [SemanticFrame],
        chapters: [PhotoTimeChapter],
        narrativeStyle: NarrativeStyle,
        whitespaceScale: Double,
        isDemo: Bool,
        localMetadata: [String: FrameLocalMetadata]
    ) -> (childIds: [String], components: [JSONValue]) {
        func makeSplitItem(_ f: SemanticFrame) -> JSONValue {
            var captionParts: [String] = []
            if let localCap = f.localCaption, !localCap.isEmpty {
                captionParts.append(localCap)
            } else if isDemo {
                switch f.assetToken {
                case BuiltInFixtures.archToken: captionParts.append(fzL("strip.demo.cap.arch"))
                case BuiltInFixtures.coffeeToken: captionParts.append(fzL("strip.demo.cap.coffee"))
                case BuiltInFixtures.portraitToken: captionParts.append(fzL("strip.demo.cap.portrait"))
                case BuiltInFixtures.matchaToken: captionParts.append(fzL("strip.demo.cap.matcha"))
                case BuiltInFixtures.bambooToken: captionParts.append(fzL("strip.demo.cap.bamboo"))
                case BuiltInFixtures.tramToken: captionParts.append(fzL("strip.demo.cap.tram"))
                case BuiltInFixtures.nightToken: captionParts.append(fzL("strip.demo.cap.night"))
                case BuiltInFixtures.rainWindowToken: captionParts.append(fzL("strip.demo.cap.rain_window"))
                default: captionParts.append(f.sceneCategory.displayName)
                }
            } else {
                captionParts.append(f.sceneCategory.displayName)
                if let timeText = FrameLocalMetadata.displayTimeText(
                    for: f,
                    metadata: localMetadata[f.assetToken],
                    isBuiltInDemo: false
                ) {
                    captionParts.append(timeText)
                }
            }
            return .object([
                "assetToken": .string(f.assetToken),
                "caption": .string(captionParts.joined(separator: " · ")),
            ])
        }

        let layoutStr = narrativeStyle == .minimalWhitespace ? "minimal_framed" : "asymmetric_60_40"
        let ratioStr = narrativeStyle == .minimalWhitespace ? "1:1" : "3:2"
        let spacingInt = narrativeStyle == .minimalWhitespace ? 20 : 12

        guard !secondaryFrames.isEmpty else { return ([], []) }

        var childIds: [String] = []
        var components: [JSONValue] = []

        if isDemo {
            let daytimeFrames = secondaryFrames.filter { $0.sceneCategory != .nightScene }
            let nightFrames = secondaryFrames.filter { $0.sceneCategory == .nightScene }
            if !daytimeFrames.isEmpty {
                let id = "split_midday"
                childIds.append(id)
                components.append(.object([
                    "id": .string(id),
                    "component": .object([
                        "SplitSpread": .object([
                            "layout": .string(layoutStr),
                            "title": .string(fzL("strip.demo.midday_title")),
                            "caption": .string(fzL("strip.demo.cap.coffee")),
                            "ratio": .string(ratioStr),
                            "spacing": .int(spacingInt),
                            "whitespaceScale": .double(whitespaceScale),
                            "items": .array(daytimeFrames.map(makeSplitItem)),
                        ]),
                    ]),
                ]))
            }
            if !nightFrames.isEmpty {
                let divId = "divider_night"
                childIds.append(divId)
                components.append(.object([
                    "id": .string(divId),
                    "component": .object([
                        "SectionDivider": .object([
                            "label": .string(fzL("strip.demo.night_title")),
                            "chapterIndex": .int(2),
                            "timeBucket": .string("19:45-21:00"),
                            "style": .string("hairline"),
                        ]),
                    ]),
                ]))
                let nightSplitId = "split_night"
                childIds.append(nightSplitId)
                components.append(.object([
                    "id": .string(nightSplitId),
                    "component": .object([
                        "SplitSpread": .object([
                            "layout": .string(layoutStr),
                            "title": .string(fzL("strip.demo.night_title")),
                            "caption": .string(fzL("strip.demo.night_caption")),
                            "ratio": .string(ratioStr),
                            "spacing": .int(spacingInt),
                            "whitespaceScale": .double(whitespaceScale),
                            "items": .array(nightFrames.map(makeSplitItem)),
                        ]),
                    ]),
                ]))
            }
            return (childIds, components)
        }

        // User-imported photos with >= 2 genuine EXIF time chapters: place each SectionDivider strictly BEFORE its chapter's SplitSpread!
        if chapters.count >= 2 {
            let secondaryByToken = Dictionary(uniqueKeysWithValues: secondaryFrames.map { ($0.assetToken, $0) })
            var used = Set<String>()
            for (cIdx, chapter) in chapters.enumerated() {
                let chapterFrames = chapter.assetTokens.compactMap { tok -> SemanticFrame? in
                    guard let f = secondaryByToken[tok], used.insert(tok).inserted else { return nil }
                    return f
                }
                guard !chapterFrames.isEmpty else { continue }
                if cIdx > 0 {
                    let divId = "divider_chapter_\(cIdx + 1)"
                    childIds.append(divId)
                    components.append(.object([
                        "id": .string(divId),
                        "component": .object([
                            "SectionDivider": .object([
                                "label": .string(chapter.title),
                                "chapterIndex": .int(cIdx + 1),
                                "timeBucket": .string(chapter.timeRangeText ?? ""),
                                "style": .string("hairline"),
                            ]),
                        ]),
                    ]))
                }
                let splitId = cIdx == 0 ? "split_midday" : "split_chapter_\(cIdx + 1)"
                childIds.append(splitId)
                components.append(.object([
                    "id": .string(splitId),
                    "component": .object([
                        "SplitSpread": .object([
                            "layout": .string(layoutStr),
                            "title": .string(chapter.title),
                            "caption": .string(chapterFrames.dropFirst().first?.localCaption ?? ""),
                            "ratio": .string(ratioStr),
                            "spacing": .int(spacingInt),
                            "whitespaceScale": .double(whitespaceScale),
                            "items": .array(chapterFrames.map(makeSplitItem)),
                        ]),
                    ]),
                ]))
            }
            let remaining = secondaryFrames.filter { !used.contains($0.assetToken) }
            if !remaining.isEmpty {
                let tailId = childIds.isEmpty ? "split_midday" : "split_remaining"
                childIds.append(tailId)
                components.append(.object([
                    "id": .string(tailId),
                    "component": .object([
                        "SplitSpread": .object([
                            "layout": .string(layoutStr),
                            "title": .string(fzL("strip.section.echo")),
                            "caption": .string(""),
                            "ratio": .string(ratioStr),
                            "spacing": .int(spacingInt),
                            "whitespaceScale": .double(whitespaceScale),
                            "items": .array(remaining.map(makeSplitItem)),
                        ]),
                    ]),
                ]))
            }
            return (childIds, components)
        }

        // Single chapter / undated user photos
        let splitId = "split_midday"
        childIds.append(splitId)
        components.append(.object([
            "id": .string(splitId),
            "component": .object([
                "SplitSpread": .object([
                    "layout": .string(layoutStr),
                    "title": .string(fzL("strip.section.echo")),
                    "caption": .string(secondaryFrames.dropFirst().first?.localCaption ?? ""),
                    "ratio": .string(ratioStr),
                    "spacing": .int(spacingInt),
                    "whitespaceScale": .double(whitespaceScale),
                    "items": .array(secondaryFrames.map(makeSplitItem)),
                ]),
            ]),
        ]))
        return (childIds, components)
    }

    func rebuildEditorialSurfaceFromFrames(narrativeStyle: NarrativeStyle) {
        let eligible = snapshot.eligibleFrames
        let hero: SemanticFrame? = {
            if let pinned = snapshot.userLockedCoverToken,
               let matched = eligible.first(where: { $0.assetToken == pinned })
            {
                return matched
            }
            if let current = snapshot.coverAssetToken,
               let matched = eligible.first(where: { $0.assetToken == current && $0.locked })
            {
                return matched
            }
            return MomentsGridPlanner.selectAutoCover(from: eligible, localMetadata: snapshot.frameLocalMetadata)
                ?? eligible.first
        }()
        guard let hero else {
            snapshot.components = [:]
            snapshot.gradeStrategy = nil
            snapshot.palette = []
            refreshAuditReport()
            return
        }
        snapshot.palette = OnDevicePhotoAnalyzer.aggregateDominantPalette(from: eligible)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let isDemo = snapshot.isBuiltInDemo
        let chapters = isDemo ? [] : snapshot.realTimeChapters()

        let secondary = eligible.filter { $0.assetToken != hero.assetToken }
        let chaptered = Self.buildChapteredSpreadComponents(
            secondaryFrames: secondary,
            chapters: chapters,
            narrativeStyle: narrativeStyle,
            whitespaceScale: snapshot.whitespaceScale,
            isDemo: isDemo,
            localMetadata: snapshot.frameLocalMetadata
        )

        let defaultUserTitle = chapters.first.map { "\($0.title) · \(fzL("social.count_curated", eligible.count))" } ?? fzL("store.default.issue_title")
        let defaultTitle = snapshot.narrativeAnchor ?? (isDemo ? BuiltInFixtures.defaultDemoTitle : defaultUserTitle)
        let countLabel = isDemo ? fzL("canvas.issue.demo_count", eligible.count) : fzL("canvas.issue.curated_count", eligible.count)

        var children: [JSONValue] = [.string("palette_strip")]
        children.append(contentsOf: chaptered.childIds.map { .string($0) })
        children.append(contentsOf: [.string("filmstrip_sequence"), .string("grade_strategy_card")])

        var components: [JSONValue] = [
            .object([
                "id": .string("folio_root"),
                "component": .object([
                    "HeroSpread": .object([
                        "title": .string(defaultTitle),
                        "subtitle": .string(""),
                        "issueLabel": .string(countLabel),
                        "assetToken": .string(hero.assetToken),
                        "aspectRatio": .double(hero.aspectRatio),
                        "locked": .bool(hero.locked),
                        "gradeBindingPath": .string("/frames/0/manualGrade"),
                        "layoutDensity": .string(narrativeStyle.rawValue),
                        "children": .array(children),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("palette_strip"),
                "component": .object([
                    "PaletteStrip": .object([
                        "title": .string(fzL("strip.palette.title")),
                        "palettePath": .string("/palette"),
                        "showHexLabels": .bool(false),
                    ]),
                ]),
            ]),
        ]

        components.append(contentsOf: chaptered.components)

        components.append(contentsOf: [
            .object([
                "id": .string("filmstrip_sequence"),
                "component": .object([
                    "FilmStrip": .object([
                        "title": .string(fzL("strip.filmstrip.title")),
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
                        "title": .string(fzL("strip.grade_card.title")),
                        "strategyPath": .string("/gradeStrategy"),
                        "actionId": .string("grade_strategy"),
                        "showExcludedReasons": .bool(true),
                    ]),
                ]),
            ]),
        ])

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


    // MARK: - Unified Artboard Art Director Seam & Streamed Artboard Validation

    /// Runs any `ArtboardDirectorProvider` (`.offlineSceneBrief`, `.onDeviceFoundationModels`, or `.remoteBYOK`)
    /// through the unified AG-UI `foliozero.artboard.v1` event stream transaction gate.
    @discardableResult
    public func runArtboardDirector(
        _ director: any ArtboardDirectorProvider,
        prompt: String? = nil,
        consentGrant: ConsentGrant? = nil,
        requireConsentGrant: Bool = false
    ) async throws -> BatchValidationResult {
        let expectedRev = snapshot.projectRevision
        let trimmedPrompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveGoal = (trimmedPrompt?.isEmpty == false)
            ? trimmedPrompt!
            : "按画面语义自由现画零印画报，不套固定模板，严格保留已钉住的主角照片与调色参数"
        let resolvedGrant = consentGrant ?? activeConsentGrant
        let payload = buildOutboundPrivacyPayload(
            editorialGoal: effectiveGoal,
            confirmedOverride: snapshot.userConfirmedAudit || (resolvedGrant != nil)
        )
        let activeArtboardRunId: String? = (
            director.backendKind == .remoteBYOK
            && hasActiveVerifiedRemoteSessionForCurrentHost
            && snapshot.curatedArtboardDocument != nil
            && (trimmedPrompt?.isEmpty == false)
        ) ? verifiedRemoteRunId : nil

        let input = ArtboardDirectorInput(
            snapshot: snapshot,
            sceneBrief: snapshot.localSceneBrief(),
            outboundPayload: payload,
            userPrompt: effectiveGoal,
            serverBaseURL: snapshot.serverBaseURL,
            existingRunId: activeArtboardRunId,
            consentGrant: resolvedGrant,
            requireConsentGrant: requireConsentGrant
        )

        if director.backendKind == .remoteBYOK {
            outboundState = .sending(host: normalizedServerHost)
        }

        let output = try await director.directArtboard(input: input)
        let result = applyEventBatchAtomically(
            output.events,
            recordUndo: true,
            persistAfter: true,
            expectedRevision: expectedRev
        )

        if director.backendKind == .remoteBYOK && result.committed {
            markVerifiedRemoteSession(runId: output.runId, host: normalizedServerHost)
            outboundState = .serverConfirmed(
                host: normalizedServerHost,
                sentBytes: output.sentWireBytes,
                frameCount: payload.frames.count,
                at: Date()
            )
        }
        if result.committed {
            let concept = snapshot.curatedArtboardDocument?.direction.concept ?? output.backend.displayName
            statusBanner = fzL("validator.freeform_poster", concept)
        }
        return result
    }

    /// Runs any `ArtboardDeckDirectorProvider` (`.offlineSceneBrief`, `.onDeviceFoundationModels`, or `.remoteBYOK`)
    /// through the unified AG-UI `foliozero.artboard.v1` (`updateArtboardDeck` / `patchArtboardDeck`) transaction gate.
    @discardableResult
    public func runArtboardDeckDirector(
        _ director: any ArtboardDeckDirectorProvider,
        prompt: String? = nil,
        consentGrant: ConsentGrant? = nil,
        requireConsentGrant: Bool = false
    ) async throws -> BatchValidationResult {
        let expectedRev = snapshot.projectRevision
        let trimmedPrompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveGoal = (trimmedPrompt?.isEmpty == false)
            ? trimmedPrompt!
            : "按这组照片的节奏自由现画一套 3:4 多页独立画刊，每页独立自由构图，严格保留第 1 页已钉住的封面与调色参数"
        let resolvedGrant = consentGrant ?? activeConsentGrant
        let payload = buildOutboundPrivacyPayload(
            editorialGoal: effectiveGoal,
            confirmedOverride: snapshot.userConfirmedAudit || (resolvedGrant != nil)
        )
        let activeDeckRunId: String? = (
            director.backendKind == .remoteBYOK
            && hasActiveVerifiedRemoteSessionForCurrentHost
            && snapshot.curatedArtboardDeck != nil
            && (trimmedPrompt?.isEmpty == false)
        ) ? verifiedRemoteRunId : nil

        let input = ArtboardDirectorInput(
            snapshot: snapshot,
            sceneBrief: snapshot.localSceneBrief(),
            outboundPayload: payload,
            userPrompt: effectiveGoal,
            serverBaseURL: snapshot.serverBaseURL,
            existingRunId: activeDeckRunId,
            consentGrant: resolvedGrant,
            requireConsentGrant: requireConsentGrant
        )

        if director.backendKind == .remoteBYOK {
            outboundState = .sending(host: normalizedServerHost)
        }

        let output = try await director.directArtboardDeck(input: input)
        let result = applyEventBatchAtomically(
            output.events,
            recordUndo: true,
            persistAfter: true,
            expectedRevision: expectedRev
        )

        if director.backendKind == .remoteBYOK && result.committed {
            markVerifiedRemoteSession(runId: output.runId, host: normalizedServerHost)
            outboundState = .serverConfirmed(
                host: normalizedServerHost,
                sentBytes: output.sentWireBytes,
                frameCount: payload.frames.count,
                at: Date()
            )
        }
        if result.committed {
            let pageCount = snapshot.curatedArtboardDeck?.pages.count ?? 0
            let concept = snapshot.curatedArtboardDeck?.concept ?? output.backend.displayName
            statusBanner = fzL("validator.freeform_deck", pageCount, concept)
        }
        return result
    }

    static func validateAndDecodeStreamedArtboard(
        _ rawDocVal: JSONValue,
        snapshot: FolioSnapshot,
        enforcedLockedAssets: [String: LockedAssetRecord],
        enforceLockedHero: Bool = true,
        errors: inout [String]
    ) -> ArtboardDocument? {
        guard case .object(let root) = rawDocVal else {
            errors.append("INVALID_ARTBOARD_OBJECT")
            return nil
        }
        let schemaStr = root["schema"]?.stringValue ?? ""
        if schemaStr != CatalogRegistry.artboardSchemaId {
            errors.append("INVALID_ARTBOARD_SCHEMA:\(schemaStr)")
        }

        let eligibleByToken = Dictionary(uniqueKeysWithValues: snapshot.eligibleFrames.map { ($0.assetToken, $0) })

        func precheckRawNode(_ nodeVal: JSONValue) {
            guard case .object(let obj) = nodeVal else {
                errors.append("INVALID_ARTBOARD_NODE")
                return
            }
            let typeName = obj["type"]?.stringValue ?? ""
            guard CatalogRegistry.artboardNodeTypes.contains(typeName) else {
                errors.append("UNKNOWN_ARTBOARD_NODE_TYPE:\(typeName)")
                return
            }
            if typeName == "text", let bindObj = obj["bind"]?.objectValue {
                let bindKey = bindObj["key"]?.stringValue ?? ""
                if !CatalogRegistry.artboardBindKeys.contains(bindKey) {
                    errors.append("UNKNOWN_ARTBOARD_BIND_KEY:\(bindKey)")
                }
            } else if typeName == "photo" {
                let assetTok = obj["asset"]?.stringValue ?? ""
                if !PrivacyFirewall.isValidAssetToken(assetTok) {
                    errors.append("INVALID_ASSET_TOKEN:\(assetTok)")
                } else if eligibleByToken[assetTok] == nil {
                    errors.append("UNKNOWN_ARTBOARD_ASSET:\(assetTok)")
                }
                if let maskObj = obj["mask"]?.objectValue,
                   let shape = maskObj["shape"]?.stringValue,
                   !CatalogRegistry.artboardMaskShapes.contains(shape)
                {
                    errors.append("UNKNOWN_ARTBOARD_MASK_SHAPE:\(shape)")
                }
            } else if typeName == "group", let children = obj["children"]?.arrayValue {
                for child in children {
                    precheckRawNode(child)
                }
            }
        }

        if let nodesArr = root["nodes"]?.arrayValue, !nodesArr.isEmpty {
            for n in nodesArr {
                precheckRawNode(n)
            }
        } else {
            errors.append("EMPTY_ARTBOARD_NODES")
        }

        if let fontsObj = root["designSystem"]?.objectValue?["fonts"]?.objectValue {
            for (_, fVal) in fontsObj {
                if let fObj = fVal.objectValue,
                   let fam = fObj["family"]?.stringValue,
                   !CatalogRegistry.artboardFontFamilies.contains(fam)
                {
                    errors.append("UNAVAILABLE_ARTBOARD_FONT:\(fam)")
                }
            }
        }

        if let symbolsObj = root["designSystem"]?.objectValue?["symbols"]?.objectValue {
            for (_, symVal) in symbolsObj {
                precheckRawNode(symVal)
            }
        }

        guard errors.isEmpty else { return nil }

        guard let doc = try? rawDocVal.decode(ArtboardDocument.self) else {
            errors.append("INVALID_ARTBOARD_DOCUMENT_DECODE")
            return nil
        }

        var syntheticAssets: [String: ArtboardAssetMeta] = [:]
        for (tok, frame) in eligibleByToken {
            let w = frame.aspectRatio >= 1 ? 1600 : max(1, Int((1600.0 * frame.aspectRatio).rounded()))
            let h = frame.aspectRatio >= 1 ? max(1, Int((1600.0 / max(0.2, frame.aspectRatio)).rounded())) : 1600
            syntheticAssets[tok] = ArtboardAssetMeta(file: tok, pixelSize: [w, h])
        }

        let validation = ArtboardValidator.validate(document: doc, assets: syntheticAssets)
        if !validation.isValid {
            for vErr in validation.errors {
                if vErr.contains("weight") && vErr.contains("unavailable") {
                    errors.append("UNAVAILABLE_ARTBOARD_FONT:\(vErr)")
                } else {
                    errors.append("ARTBOARD_VALIDATION_FAILED:\(vErr)")
                }
            }
            return nil
        }

        // Enforce locked hero protection (`userLockedCoverToken` & `enforcedLockedAssets`)
        let lockedCoverToken: String? = {
            if let pinned = snapshot.userLockedCoverToken, eligibleByToken[pinned] != nil {
                return pinned
            }
            if let lockedPair = enforcedLockedAssets.first(where: { $0.value.role == "cover" && $0.value.locked }),
               eligibleByToken[lockedPair.key] != nil
            {
                return lockedPair.key
            }
            return nil
        }()

        if enforceLockedHero, let lockedHero = lockedCoverToken {
            var collectedPhotos: [ArtboardPhotoNode] = []
            func collectPhotos(_ list: [ArtboardNode]) {
                for item in list {
                    switch item {
                    case .photo(let p): collectedPhotos.append(p)
                    case .group(let g): collectPhotos(g.children)
                    default: break
                    }
                }
            }
            collectPhotos(doc.nodes)
            let basePhotos = collectedPhotos.filter { $0.matte != .person }
            let pool = basePhotos.isEmpty ? collectedPhotos : basePhotos
            let heroCandidates = pool.filter { $0.role == .hero }
            let primaryHero = heroCandidates.first ?? pool.first
            if primaryHero?.asset != lockedHero {
                errors.append("LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(lockedHero)")
                return nil
            }
        }

        return doc
    }

    static func validateAndDecodeStreamedArtboardDeck(
        _ rawDeckVal: JSONValue,
        snapshot: FolioSnapshot,
        enforcedLockedAssets: [String: LockedAssetRecord],
        errors: inout [String]
    ) -> ArtboardDeck? {
        guard case .object(let root) = rawDeckVal else {
            errors.append("INVALID_ARTBOARD_DECK_OBJECT")
            return nil
        }
        let schemaStr = root["schema"]?.stringValue ?? ""
        if schemaStr != CatalogRegistry.artboardDeckSchemaId {
            errors.append("INVALID_ARTBOARD_DECK_SCHEMA:\(schemaStr)")
        }
        guard let idStr = root["id"]?.stringValue, !idStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errors.append("MISSING_ARTBOARD_DECK_ID")
            return nil
        }
        guard let titleStr = root["title"]?.stringValue, !titleStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errors.append("MISSING_ARTBOARD_DECK_TITLE")
            return nil
        }
        guard let conceptStr = root["concept"]?.stringValue, !conceptStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errors.append("MISSING_ARTBOARD_DECK_CONCEPT")
            return nil
        }
        guard let pagesArr = root["pages"]?.arrayValue, !pagesArr.isEmpty, pagesArr.count <= 12 else {
            errors.append("INVALID_ARTBOARD_DECK_PAGES_COUNT")
            return nil
        }

        var seenPageIds = Set<String>()
        var decodedPages: [ArtboardDocument] = []
        for (pIdx, pageVal) in pagesArr.enumerated() {
            guard let pageDoc = validateAndDecodeStreamedArtboard(
                pageVal,
                snapshot: snapshot,
                enforcedLockedAssets: enforcedLockedAssets,
                enforceLockedHero: pIdx == 0,
                errors: &errors
            ) else {
                return nil
            }
            if !seenPageIds.insert(pageDoc.id).inserted {
                errors.append("DUPLICATE_ARTBOARD_DECK_PAGE_ID:\(pageDoc.id)")
                return nil
            }
            decodedPages.append(pageDoc)
        }

        var decodedPost: ArtboardDeckPost?
        if let postVal = root["post"], postVal != .null {
            guard let p = try? postVal.decode(ArtboardDeckPost.self),
                  !p.caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                errors.append("INVALID_ARTBOARD_DECK_POST")
                return nil
            }
            decodedPost = p
        }

        guard errors.isEmpty else { return nil }
        return ArtboardDeck(
            schema: schemaStr,
            id: idStr,
            title: titleStr,
            concept: conceptStr,
            pages: decodedPages,
            post: decodedPost
        )
    }

    static func applyRFC6902PatchToJSONValue(
        base: JSONValue,
        patches: [JSONValue],
        allowedOps: Set<String>,
        errors: inout [String]
    ) -> JSONValue? {
        var current = base
        for patchVal in patches {
            guard let obj = patchVal.objectValue,
                  let op = obj["op"]?.stringValue,
                  let path = obj["path"]?.stringValue,
                  allowedOps.contains(op),
                  path.hasPrefix("/")
            else {
                errors.append("INVALID_RFC6902_PATCH_OP")
                return nil
            }
            let segments = path
                .dropFirst()
                .split(separator: "/", omittingEmptySubsequences: false)
                .map {
                    String($0)
                        .replacingOccurrences(of: "~1", with: "/")
                        .replacingOccurrences(of: "~0", with: "~")
                }
            guard !segments.isEmpty else {
                errors.append("INVALID_RFC6902_PATCH_OP")
                return nil
            }
            guard let updated = mutateJSONValue(current, segments: segments[...], op: op, value: obj["value"], fullPath: path, errors: &errors) else {
                return nil
            }
            current = updated
        }
        return current
    }

    static func mutateJSONValue(
        _ node: JSONValue,
        segments: ArraySlice<String>,
        op: String,
        value: JSONValue?,
        fullPath: String,
        errors: inout [String]
    ) -> JSONValue? {
        guard let head = segments.first else { return node }
        let tail = segments.dropFirst()

        if tail.isEmpty {
            switch node {
            case .object(var dict):
                switch op {
                case "add":
                    guard let value else {
                        errors.append("INVALID_RFC6902_PATCH_OP")
                        return nil
                    }
                    dict[head] = value
                    return .object(dict)
                case "replace":
                    guard dict[head] != nil, let value else {
                        errors.append("PATCH_TARGET_NOT_FOUND:\(fullPath)")
                        return nil
                    }
                    dict[head] = value
                    return .object(dict)
                case "remove":
                    guard dict.removeValue(forKey: head) != nil else {
                        errors.append("PATCH_TARGET_NOT_FOUND:\(fullPath)")
                        return nil
                    }
                    return .object(dict)
                default:
                    errors.append("UNSUPPORTED_ARTBOARD_PATCH_OP:\(op)")
                    return nil
                }
            case .array(var arr):
                let idx: Int
                if head == "-" && op == "add" {
                    idx = arr.count
                } else if let parsed = Int(head), parsed >= 0 {
                    idx = parsed
                } else {
                    errors.append("PATCH_INVALID_ARRAY_INDEX:\(fullPath)")
                    return nil
                }
                switch op {
                case "add":
                    guard idx <= arr.count, let value else {
                        errors.append("PATCH_ARRAY_OUT_OF_BOUNDS:\(fullPath)")
                        return nil
                    }
                    arr.insert(value, at: idx)
                    return .array(arr)
                case "replace":
                    guard idx < arr.count, let value else {
                        errors.append("PATCH_ARRAY_OUT_OF_BOUNDS:\(fullPath)")
                        return nil
                    }
                    arr[idx] = value
                    return .array(arr)
                case "remove":
                    guard idx < arr.count else {
                        errors.append("PATCH_ARRAY_OUT_OF_BOUNDS:\(fullPath)")
                        return nil
                    }
                    arr.remove(at: idx)
                    return .array(arr)
                default:
                    errors.append("UNSUPPORTED_ARTBOARD_PATCH_OP:\(op)")
                    return nil
                }
            default:
                errors.append("PATCH_TARGET_NOT_CONTAINER:\(fullPath)")
                return nil
            }
        } else {
            switch node {
            case .object(var dict):
                guard let child = dict[head] else {
                    errors.append("PATCH_TARGET_NOT_FOUND:\(fullPath)")
                    return nil
                }
                guard let nextChild = mutateJSONValue(child, segments: tail, op: op, value: value, fullPath: fullPath, errors: &errors) else {
                    return nil
                }
                dict[head] = nextChild
                return .object(dict)
            case .array(var arr):
                guard let idx = Int(head), idx >= 0, idx < arr.count else {
                    errors.append("PATCH_ARRAY_OUT_OF_BOUNDS:\(fullPath)")
                    return nil
                }
                guard let nextChild = mutateJSONValue(arr[idx], segments: tail, op: op, value: value, fullPath: fullPath, errors: &errors) else {
                    return nil
                }
                arr[idx] = nextChild
                return .array(arr)
            default:
                errors.append("PATCH_TARGET_NOT_CONTAINER:\(fullPath)")
                return nil
            }
        }
    }

    static func humanReadableReason(for code: String) -> String {
        if code.hasPrefix("HOST_CHROME_FORBIDDEN_IN_CATALOG") {
            return fzL("validator.reason.chrome")
        }
        if code.hasPrefix("UNKNOWN_A2UI_COMPONENT") || code.hasPrefix("UNKNOWN_ARTBOARD_NODE_TYPE") {
            return fzL("validator.reason.component")
        }
        if code.hasPrefix("UNAVAILABLE_ARTBOARD_FONT") {
            return fzL("validator.reason.font")
        }
        if code.hasPrefix("UNKNOWN_ARTBOARD_BIND_KEY") {
            return fzL("validator.reason.bind")
        }
        if code.hasPrefix("SEQ_GAP_DETECTED") || code.hasPrefix("NON_MONOTONIC_SEQ") {
            return fzL("validator.reason.seq")
        }
        if code.hasPrefix("LOCKED_FRAME_OVERWRITE_FORBIDDEN") {
            return fzL("validator.reason.locked")
        }
        if code.hasPrefix("FORBIDDEN_IMAGE_OR_RAW_CONTENT") || code.hasPrefix("FORBIDDEN_GPS_COORDINATES") {
            return fzL("validator.reason.privacy")
        }
        if code.hasPrefix("FORBIDDEN_PII_OR_RAW_OCR") {
            return fzL("validator.reason.pii")
        }
        if code.hasPrefix("FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN") {
            return fzL("validator.reason.roundtrip")
        }
        return fzL("validator.reason.generic", code)
    }
}
