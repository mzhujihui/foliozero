import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Unified Artboard Art Director Seam (Offline / Apple Foundation Models / Cloud BYOK)

/// Identifies which Artboard Art Director engine produced a `foliozero.artboard.v1` AG-UI event stream.
/// All three backends converge onto the exact same `SurfaceStore.applyEventBatchAtomically` transaction gate
/// and on-device `ArtboardConstraintSolver` (R1–R4) + Display P3 `ArtboardNativeRenderer`.
public enum ArtboardDirectorBackendKind: String, Codable, Sendable, CaseIterable {
    case offlineSceneBrief = "offline_scene_brief"
    case onDeviceFoundationModels = "on_device_foundation_models"
    case remoteBYOK = "remote_byok"

    public var displayName: String {
        switch self {
        case .offlineSceneBrief:
            return "本机场景引擎"
        case .onDeviceFoundationModels:
            return "本机 Apple Foundation Models"
        case .remoteBYOK:
            return "云端 BYOK 艺术总监"
        }
    }
}

public enum ArtboardDirectorError: Error, LocalizedError, Equatable {
    case noEligibleFrames
    case onDeviceFoundationModelUnavailable(String)
    case generationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noEligibleFrames:
            return "当前没有可编排的照片"
        case .onDeviceFoundationModelUnavailable(let reason):
            return "本机端侧大模型暂不可用：\(reason)"
        case .generationFailed(let detail):
            return "画报编排失败：\(detail)"
        }
    }
}

/// Unified input passed to any `ArtboardDirectorProvider`.
/// Note: `sceneBrief` (`CollectionSceneBrief`) stays 100% local on-device for `.offlineSceneBrief` and
/// `.onDeviceFoundationModels`; `.remoteBYOK` strictly transmits only `outboundPayload` audited by `PrivacyFirewall`.
public struct ArtboardDirectorInput: Sendable {
    public let snapshot: FolioSnapshot
    public let sceneBrief: CollectionSceneBrief
    public let outboundPayload: OutboundPrivacyPayload
    public let userPrompt: String?
    public let serverBaseURL: String
    public let existingRunId: String?
    public let consentGrant: ConsentGrant?
    public let requireConsentGrant: Bool

    public init(
        snapshot: FolioSnapshot,
        sceneBrief: CollectionSceneBrief,
        outboundPayload: OutboundPrivacyPayload,
        userPrompt: String? = nil,
        serverBaseURL: String,
        existingRunId: String? = nil,
        consentGrant: ConsentGrant? = nil,
        requireConsentGrant: Bool = false
    ) {
        self.snapshot = snapshot
        self.sceneBrief = sceneBrief
        self.outboundPayload = outboundPayload
        self.userPrompt = userPrompt
        self.serverBaseURL = serverBaseURL
        self.existingRunId = existingRunId
        self.consentGrant = consentGrant
        self.requireConsentGrant = requireConsentGrant
    }
}

/// Canonical AG-UI 1.0 event batch emitted by any `ArtboardDirectorProvider`.
public struct ArtboardDirectorRunOutput: Sendable {
    public let backend: ArtboardDirectorBackendKind
    public let runId: String?
    public let events: [AgUiEvent]
    /// Always `0` for `.offlineSceneBrief` and `.onDeviceFoundationModels`; audited JSON byte count for `.remoteBYOK`.
    public let sentWireBytes: Int

    public init(
        backend: ArtboardDirectorBackendKind,
        runId: String?,
        events: [AgUiEvent],
        sentWireBytes: Int
    ) {
        self.backend = backend
        self.runId = runId
        self.events = events
        self.sentWireBytes = sentWireBytes
    }
}

/// Lightweight creative plan that an on-device small model (`FoundationModels`) or custom local model produces,
/// which is then deterministically compiled into a schema-valid `ArtboardDocument` while honoring `userLockedCoverToken`.
public struct OnDeviceArtboardCreativePlan: Codable, Sendable, Equatable {
    public let layoutKind: RealPhotoArtboardLayoutKind
    public let toneVariantIndex: Int
    public let headline: String?
    public let footNote: String?
    public let reasoningSummary: String
    public let assistantSummary: String

    public init(
        layoutKind: RealPhotoArtboardLayoutKind,
        toneVariantIndex: Int = 0,
        headline: String? = nil,
        footNote: String? = nil,
        reasoningSummary: String,
        assistantSummary: String
    ) {
        self.layoutKind = layoutKind
        self.toneVariantIndex = toneVariantIndex
        self.headline = headline
        self.footNote = footNote
        self.reasoningSummary = reasoningSummary
        self.assistantSummary = assistantSummary
    }
}

/// Unified Artboard Art Director protocol seam.
public protocol ArtboardDirectorProvider: Sendable {
    var backendKind: ArtboardDirectorBackendKind { get }
    var isAvailable: Bool { get }
    func directArtboard(input: ArtboardDirectorInput) async throws -> ArtboardDirectorRunOutput
}

// MARK: - Shared AG-UI Event Stream Envelope Builder for On-Device Directors

enum ArtboardAgUiEnvelopeBuilder {
    static func parseRequestedLayout(from prompt: String?) -> (layout: RealPhotoArtboardLayoutKind?, toneVariant: Int?) {
        guard let raw = prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return (nil, nil)
        }
        let lower = raw.lowercased()
        let tone: Int? = {
            if lower.contains("暗") || lower.contains("夜") || lower.contains("dark") || lower.contains("night") {
                return 2
            }
            if lower.contains("冷") || lower.contains("棉纸") || lower.contains("cool") {
                return 1
            }
            if lower.contains("暖") || lower.contains("宣纸") || lower.contains("warm") {
                return 0
            }
            return nil
        }()
        let layout: RealPhotoArtboardLayoutKind? = {
            if lower.contains("小票") || lower.contains("receipt") || lower.contains("清单") {
                return .diningReceipt
            }
            if lower.contains("萌宠") || lower.contains("毛孩子") || lower.contains("拍立得") || lower.contains("pet") {
                return .petJournal
            }
            if lower.contains("打卡") || lower.contains("票根") || lower.contains("副券") || lower.contains("ticket") {
                return .outingTicket
            }
            if lower.contains("从头") || lower.contains("时间线") || lower.contains("分镜") {
                return .fromStart
            }
            if lower.contains("画刊") || lower.contains("杂志") || lower.contains("magazine") {
                return .magazinePage
            }
            if lower.contains("这一刻") || lower.contains("留白") || lower.contains("minimal") {
                return .thisMoment
            }
            return nil
        }()
        return (layout, tone)
    }

    static func wrapDocumentAsAgUiStream(
        snapshot: FolioSnapshot,
        document: ArtboardDocument,
        heroToken: String,
        reasoning: String,
        assistantMessage: String,
        runIdPrefix: String
    ) throws -> (runId: String, events: [AgUiEvent]) {
        let docJSON = try JSONValue.fromEncodable(document)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let runId = "\(runIdPrefix)_\(abs(nowMs) % 1_000_000)"
        let msgId = "msg_\(runId)"

        var lockedObj: [String: JSONValue] = [:]
        for (tok, rec) in snapshot.lockedAssets where rec.locked {
            if let encoded = try? JSONValue.fromEncodable(rec) {
                lockedObj[tok] = encoded
            }
        }
        if let pinned = snapshot.userLockedCoverToken, lockedObj[pinned] == nil {
            let grade = snapshot.frames.first(where: { $0.assetToken == pinned })?.manualGrade
            let rec = LockedAssetRecord(locked: true, role: "cover", manualGrade: grade)
            if let encoded = try? JSONValue.fromEncodable(rec) {
                lockedObj[pinned] = encoded
            }
        }

        let events: [AgUiEvent] = [
            AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: nowMs, threadId: snapshot.threadId, runId: runId),
            AgUiEvent(
                type: "CUSTOM",
                seq: 2,
                timestamp: nowMs + 10,
                threadId: snapshot.threadId,
                runId: runId,
                name: CatalogRegistry.reasoningNamespace,
                value: .object(["delta": .string(reasoning)])
            ),
            AgUiEvent(
                type: "TEXT_MESSAGE_START",
                seq: 3,
                timestamp: nowMs + 20,
                threadId: snapshot.threadId,
                runId: runId,
                messageId: msgId,
                role: "assistant"
            ),
            AgUiEvent(
                type: "TEXT_MESSAGE_CONTENT",
                seq: 4,
                timestamp: nowMs + 30,
                threadId: snapshot.threadId,
                runId: runId,
                messageId: msgId,
                delta: .string(assistantMessage)
            ),
            AgUiEvent(
                type: "TEXT_MESSAGE_END",
                seq: 5,
                timestamp: nowMs + 40,
                threadId: snapshot.threadId,
                runId: runId,
                messageId: msgId
            ),
            AgUiEvent(
                type: "STATE_SNAPSHOT",
                seq: 6,
                timestamp: nowMs + 50,
                threadId: snapshot.threadId,
                runId: runId,
                snapshot: .object([
                    "tripId": .string(snapshot.tripId),
                    "surfaceId": .string(snapshot.surfaceId),
                    "status": .string("projecting"),
                    "coverAssetToken": .string(heroToken),
                    "lockedAssets": .object(lockedObj),
                ])
            ),
            AgUiEvent(
                type: "CUSTOM",
                seq: 7,
                timestamp: nowMs + 60,
                threadId: snapshot.threadId,
                runId: runId,
                name: CatalogRegistry.artboardNamespace,
                value: .object([
                    "updateArtboard": .object([
                        "surfaceId": .string(snapshot.surfaceId),
                        "document": docJSON,
                    ]),
                ])
            ),
            AgUiEvent(
                type: "STATE_DELTA",
                seq: 8,
                timestamp: nowMs + 70,
                threadId: snapshot.threadId,
                runId: runId,
                delta: .array([
                    .object([
                        "op": .string("replace"),
                        "path": .string("/status"),
                        "value": .string("ready"),
                    ]),
                ])
            ),
            AgUiEvent(type: "RUN_FINISHED", seq: 9, timestamp: nowMs + 80, threadId: snapshot.threadId, runId: runId),
        ]
        return (runId, events)
    }
}

// MARK: - 1. Offline SceneBrief Artboard Director (Zero-Network, Zero-Latency Default)

public struct OfflineSceneBriefArtboardDirector: ArtboardDirectorProvider {
    public let backendKind: ArtboardDirectorBackendKind = .offlineSceneBrief
    public var isAvailable: Bool { true }
    private let assetStore: LocalAssetStore

    public init(assetStore: LocalAssetStore = .shared) {
        self.assetStore = assetStore
    }

    public func directArtboard(input: ArtboardDirectorInput) async throws -> ArtboardDirectorRunOutput {
        guard !input.snapshot.eligibleFrames.isEmpty else {
            throw ArtboardDirectorError.noEligibleFrames
        }

        let detected = RealPhotoArtboardEngine.detectScene(from: input.snapshot)
        let parsed = ArtboardAgUiEnvelopeBuilder.parseRequestedLayout(from: input.userPrompt)

        var workingSnap = input.snapshot
        var draft = workingSnap.resolvedArtboardDraft()
        draft.layoutKind = parsed.layout ?? detected.recommendedLayout
        if let tone = parsed.toneVariant {
            draft.toneVariantIndex = tone
        }
        workingSnap.artboardDraft = draft

        guard let built = RealPhotoArtboardEngine.buildArtboard(
            from: workingSnap,
            layoutOverride: draft.layoutKind,
            ignoreCuratedDocument: true,
            assetStore: assetStore
        ) else {
            throw ArtboardDirectorError.noEligibleFrames
        }

        let topLabels = input.sceneBrief.topAggregatedLabels.prefix(3).map(\.identifier).joined(separator: ", ")
        let reasoning = "本机离线场景引擎（0 字节外发）：聚合 1,303 类标签 [\(topLabels)] 与人物/毛孩子分布，匹配「\(built.layoutKind.displayTitle)」母版与「\(built.usedToneName)」纸感，已钉主角只读保留。"
        let assistant = "已在本机按画面内容排好「\(built.layoutKind.displayTitle)」画报（\(built.usedToneName)）。"

        let wrapped = try ArtboardAgUiEnvelopeBuilder.wrapDocumentAsAgUiStream(
            snapshot: workingSnap,
            document: built.document,
            heroToken: built.heroToken,
            reasoning: reasoning,
            assistantMessage: assistant,
            runIdPrefix: "run_offline_artboard"
        )
        return ArtboardDirectorRunOutput(
            backend: .offlineSceneBrief,
            runId: wrapped.runId,
            events: wrapped.events,
            sentWireBytes: 0
        )
    }
}

// MARK: - 2. On-Device Apple Foundation Models Artboard Director Seam (0 Wire Bytes)

/// Pluggable seam for Apple's on-device `FoundationModels` (`SystemLanguageModel` / `LanguageModelSession`, iOS 26+).
/// Consumes full on-device `CollectionSceneBrief` locally (never transmitted over network, `sentWireBytes == 0`),
/// enforces `userLockedCoverToken` preservation, and emits the exact same AG-UI `foliozero.artboard.v1` stream.
public struct OnDeviceFoundationModelArtboardDirector: ArtboardDirectorProvider {
    public typealias StructuredPlanGenerator = @Sendable (
        _ brief: CollectionSceneBrief,
        _ detected: RealPhotoSceneDetection,
        _ userPrompt: String?,
        _ lockedHeroToken: String?
    ) async throws -> OnDeviceArtboardCreativePlan

    public let backendKind: ArtboardDirectorBackendKind = .onDeviceFoundationModels
    private let customGenerator: StructuredPlanGenerator?
    private let fallbackToOfflineWhenUnavailable: Bool
    private let assetStore: LocalAssetStore

    public init(
        assetStore: LocalAssetStore = .shared,
        fallbackToOfflineWhenUnavailable: Bool = true,
        customGenerator: StructuredPlanGenerator? = nil
    ) {
        self.assetStore = assetStore
        self.fallbackToOfflineWhenUnavailable = fallbackToOfflineWhenUnavailable
        self.customGenerator = customGenerator
    }

    /// True when either an injected on-device model generator is wired or Apple's `FoundationModels` runtime is available.
    public static var isSystemFoundationModelAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            return SystemLanguageModel.default.isAvailable
        }
        #endif
        return false
    }

    public var isAvailable: Bool {
        customGenerator != nil || Self.isSystemFoundationModelAvailable
    }

    public func directArtboard(input: ArtboardDirectorInput) async throws -> ArtboardDirectorRunOutput {
        guard !input.snapshot.eligibleFrames.isEmpty else {
            throw ArtboardDirectorError.noEligibleFrames
        }

        let detected = RealPhotoArtboardEngine.detectScene(from: input.snapshot)
        let lockedHero = input.snapshot.userLockedCoverToken

        let plan: OnDeviceArtboardCreativePlan
        if let generator = customGenerator {
            plan = try await generator(input.sceneBrief, detected, input.userPrompt, lockedHero)
        } else if let sysPlan = try await runAppleFoundationModelIfAvailable(
            brief: input.sceneBrief,
            detected: detected,
            userPrompt: input.userPrompt
        ) {
            plan = sysPlan
        } else if fallbackToOfflineWhenUnavailable {
            return try await OfflineSceneBriefArtboardDirector(assetStore: assetStore).directArtboard(input: input)
        } else {
            throw ArtboardDirectorError.onDeviceFoundationModelUnavailable("当前系统或机型未启用 Apple Intelligence 端侧模型")
        }

        var workingSnap = input.snapshot
        var draft = workingSnap.resolvedArtboardDraft()
        draft.layoutKind = plan.layoutKind
        draft.toneVariantIndex = ((plan.toneVariantIndex % 3) + 3) % 3
        if let headline = plan.headline?.trimmingCharacters(in: .whitespacesAndNewlines), !headline.isEmpty {
            // Audit model-suggested headline through PrivacyFirewall sensitive text filter (no PII/URL/GPS)
            if PrivacyFirewall.validateSensitiveText(headline, fieldLabel: "headline", maxLength: 32).isEmpty {
                draft.customTitle = headline
            }
        }
        if let foot = plan.footNote?.trimmingCharacters(in: .whitespacesAndNewlines), !foot.isEmpty {
            if PrivacyFirewall.validateSensitiveText(foot, fieldLabel: "footNote", maxLength: 36).isEmpty {
                draft.customFootNote = foot
            }
        }
        workingSnap.artboardDraft = draft

        guard let built = RealPhotoArtboardEngine.buildArtboard(
            from: workingSnap,
            layoutOverride: plan.layoutKind,
            ignoreCuratedDocument: true,
            assetStore: assetStore
        ) else {
            throw ArtboardDirectorError.noEligibleFrames
        }

        // Guarantee pinned hero was never overridden by any creative plan
        if let lockedHero, built.heroToken != lockedHero {
            throw ArtboardDirectorError.generationFailed("LOCKED_FRAME_OVERWRITE_FORBIDDEN:\(lockedHero)")
        }

        let wrapped = try ArtboardAgUiEnvelopeBuilder.wrapDocumentAsAgUiStream(
            snapshot: workingSnap,
            document: built.document,
            heroToken: built.heroToken,
            reasoning: plan.reasoningSummary,
            assistantMessage: plan.assistantSummary,
            runIdPrefix: "run_ondevice_fm"
        )
        return ArtboardDirectorRunOutput(
            backend: .onDeviceFoundationModels,
            runId: wrapped.runId,
            events: wrapped.events,
            sentWireBytes: 0
        )
    }

    private func runAppleFoundationModelIfAvailable(
        brief: CollectionSceneBrief,
        detected: RealPhotoSceneDetection,
        userPrompt: String?
    ) async throws -> OnDeviceArtboardCreativePlan? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            let labels = brief.topAggregatedLabels.prefix(5).map(\.identifier).joined(separator: ", ")
            let ocr = brief.ocrKeywords.prefix(3).joined(separator: ", ")
            let session = LanguageModelSession(
                instructions: """
                你是「零印 · FolioZero」本机端侧画报艺术总监。只能基于观察到的画面标签与招牌短词挑选最贴切的讲法（diningReceipt / petJournal / outingTicket / fromStart / magazinePage / thisMoment），绝不编造未出现的店名、价格或日期。只输出一行格式：layoutKind|toneIndex(0/1/2)|简短点睛短句(不超过12字)
                """
            )
            let promptText = "标签:\(labels); 招牌词:\(ocr); 推荐:\(detected.recommendedLayout.rawValue); 用户指令:\(userPrompt ?? "自然发挥")"
            let response = try await session.respond(to: promptText)
            let parts = response.content
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            let parsedLayout = parts.first.flatMap { RealPhotoArtboardLayoutKind.fromProtocolIdentifier($0) }
                ?? ArtboardAgUiEnvelopeBuilder.parseRequestedLayout(from: userPrompt).layout
                ?? detected.recommendedLayout
            let toneIdx = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
            let shortHeadline = parts.count > 2 && !parts[2].isEmpty ? String(parts[2].prefix(16)) : nil
            return OnDeviceArtboardCreativePlan(
                layoutKind: parsedLayout,
                toneVariantIndex: toneIdx,
                headline: shortHeadline,
                footNote: nil,
                reasoningSummary: "本机 Apple Foundation Models 端侧推理完成（0 字节离机），选定「\(parsedLayout.displayTitle)」母版。",
                assistantSummary: "已由本机端侧模型为你排好「\(parsedLayout.displayTitle)」画报。"
            )
        }
        #endif
        return nil
    }
}

public extension RealPhotoArtboardLayoutKind {
    /// Resolves both snake_case (`dining_receipt`) and camelCase (`diningReceipt`) protocol identifiers.
    static func fromProtocolIdentifier(_ raw: String) -> RealPhotoArtboardLayoutKind? {
        if let direct = RealPhotoArtboardLayoutKind(rawValue: raw) {
            return direct
        }
        switch raw {
        case "thisMoment": return .thisMoment
        case "diningReceipt": return .diningReceipt
        case "petJournal": return .petJournal
        case "outingTicket": return .outingTicket
        case "fromStart": return .fromStart
        case "magazinePage": return .magazinePage
        default: return nil
        }
    }
}

// MARK: - 3. Remote BYOK AG-UI Artboard Director (0 Raw Pixels, Byte-Bound ConsentGrant)

public struct RemoteAgUiArtboardDirector: ArtboardDirectorProvider {
    public let backendKind: ArtboardDirectorBackendKind = .remoteBYOK
    public var isAvailable: Bool { true }
    private let client: AgUiClient

    public init(client: AgUiClient = AgUiClient()) {
        self.client = client
    }

    public func directArtboard(input: ArtboardDirectorInput) async throws -> ArtboardDirectorRunOutput {
        let trimmedBase = input.serverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBase.isEmpty else {
            throw AgUiClient.ClientError.invalidURL(input.serverBaseURL)
        }

        // Incremental RFC 6902 `patchArtboard` relayout when an active remote run & prompt exist
        if let runId = input.existingRunId, !runId.isEmpty,
           let prompt = input.userPrompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty
        {
            let res = try await client.sendArtboardRelayoutActionWithMetrics(
                baseURLString: trimmedBase,
                runId: runId,
                threadId: input.snapshot.threadId,
                surfaceId: input.snapshot.surfaceId,
                prompt: prompt,
                userConfirmed: input.outboundPayload.userConfirmedAudit,
                consentGrant: input.consentGrant,
                requireConsentGrant: input.requireConsentGrant
            )
            return ArtboardDirectorRunOutput(
                backend: .remoteBYOK,
                runId: runId,
                events: res.events,
                sentWireBytes: res.sentBytes
            )
        }

        // Full streaming zero-pixel curation via POST /v1/artboards/stream
        var payload = input.outboundPayload
        if let prompt = input.userPrompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty {
            payload.editorialGoal = prompt
        }
        let res = try await client.streamArtboardRun(
            baseURLString: trimmedBase,
            payload: payload,
            consentGrant: input.consentGrant,
            requireConsentGrant: input.requireConsentGrant
        )
        return ArtboardDirectorRunOutput(
            backend: .remoteBYOK,
            runId: res.runId,
            events: res.events,
            sentWireBytes: res.audit.structuredPayloadBytes
        )
    }
}

// MARK: - Unified Artboard Director Router

public struct ArtboardDirectorRouter: Sendable {
    public let offlineDirector: OfflineSceneBriefArtboardDirector
    public let onDeviceDirector: OnDeviceFoundationModelArtboardDirector
    public let remoteDirector: RemoteAgUiArtboardDirector

    public init(
        offlineDirector: OfflineSceneBriefArtboardDirector = OfflineSceneBriefArtboardDirector(),
        onDeviceDirector: OnDeviceFoundationModelArtboardDirector = OnDeviceFoundationModelArtboardDirector(fallbackToOfflineWhenUnavailable: true),
        remoteDirector: RemoteAgUiArtboardDirector = RemoteAgUiArtboardDirector()
    ) {
        self.offlineDirector = offlineDirector
        self.onDeviceDirector = onDeviceDirector
        self.remoteDirector = remoteDirector
    }

    /// Resolves the active director along a single AG-UI event seam:
    /// 1. Explicit `.remoteBYOK` when `preferRemoteBYOK == true`
    /// 2. `.onDeviceFoundationModels` when available on device (`sentWireBytes == 0`)
    /// 3. `.offlineSceneBrief` deterministic scene-adaptive engine (`sentWireBytes == 0`)
    public func selectDirector(preferRemoteBYOK: Bool = false) -> any ArtboardDirectorProvider {
        if preferRemoteBYOK {
            return remoteDirector
        }
        if onDeviceDirector.isAvailable {
            return onDeviceDirector
        }
        return offlineDirector
    }
}
