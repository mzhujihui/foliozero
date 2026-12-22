import Foundation

// MARK: - Core Enums

public enum FrameOrientation: String, Codable, Sendable, CaseIterable {
    case portrait
    case landscape
    case square
}

public enum SceneCategory: String, Codable, Sendable, CaseIterable {
    case daylight
    case goldenHour = "golden_hour"
    case nightScene = "night_scene"
    case indoor
    case portrait

    public var displayName: String {
        switch self {
        case .daylight: return "日景"
        case .goldenHour: return "黄金时刻"
        case .nightScene: return "夜景"
        case .indoor: return "室内"
        case .portrait: return "人像"
        }
    }
}

public enum NarrativeStyle: String, Codable, Sendable, CaseIterable {
    case editorialClassic = "editorial_classic"
    case minimalWhitespace = "minimal_whitespace"
    case cinematicContact = "cinematic_contact"
    case architecturalZine = "architectural_zine"

    public var displayName: String {
        switch self {
        case .editorialClassic: return "经典杂志风"
        case .minimalWhitespace: return "极简留白风"
        case .cinematicContact: return "胶片接触印相"
        case .architecturalZine: return "建筑画册风"
        }
    }

    public var shortName: String {
        switch self {
        case .editorialClassic: return "经典"
        case .minimalWhitespace: return "留白"
        case .cinematicContact: return "接触"
        case .architecturalZine: return "建筑"
        }
    }

    public var layoutHint: String {
        switch self {
        case .editorialClassic: return "封面呼吸感与不对称双栏"
        case .minimalWhitespace: return "收束内边距，放大章节留白"
        case .architecturalZine: return "硬边秩序与冷暖结构对照"
        case .cinematicContact: return "压低封面，强化宽格底片序"
        }
    }

    public var relayoutKeyword: String {
        switch self {
        case .editorialClassic: return "经典"
        case .minimalWhitespace: return "留白"
        case .cinematicContact: return "接触"
        case .architecturalZine: return "建筑"
        }
    }
}

/// Three high-frequency social publishing formats supported by FolioZero.
public enum PublishMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case momentsGrid = "moments_grid"
    case xiaohongshuCarousel = "xiaohongshu_carousel"
    case longFormZine = "long_form_zine"

    public var id: String { rawValue }

    public var shortTitle: String {
        switch self {
        case .momentsGrid: return "九宫格"
        case .xiaohongshuCarousel: return "3:4 轮播"
        case .longFormZine: return "长图画册"
        }
    }

    public var fullTitle: String {
        switch self {
        case .momentsGrid: return "朋友圈 · 九宫格"
        case .xiaohongshuCarousel: return "小红书 · 3:4 轮播"
        case .longFormZine: return "画册 · 经典长图"
        }
    }

    public var systemIcon: String {
        switch self {
        case .momentsGrid: return "square.grid.3x3"
        case .xiaohongshuCarousel: return "rectangle.portrait.on.rectangle.portrait"
        case .longFormZine: return "doc.richtext"
        }
    }
}

/// Three restrained caption tones for WeChat Moments 9-grid publishing.
public enum MomentsCopyStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case minimal = "minimal"
    case atmosphere = "atmosphere"
    case whitespace = "whitespace"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .minimal: return "极简短句"
        case .atmosphere: return "光影氛围"
        case .whitespace: return "留白一句"
        }
    }
}

public enum GradeExclusionReasonCode: String, Codable, Sendable {
    case autoExcludedNightScene = "AUTO_EXCLUDED_NIGHT_SCENE"
    case autoExcludedPortrait = "AUTO_EXCLUDED_PORTRAIT"
    case autoExcludedIndoor = "AUTO_EXCLUDED_INDOOR"
    case userLocked = "USER_LOCKED"
    case userExcluded = "USER_EXCLUDED"
    case culled = "CULLED"

    public var shortBadge: String {
        switch self {
        case .autoExcludedNightScene: return "夜景保留"
        case .autoExcludedPortrait: return "人像保护"
        case .autoExcludedIndoor: return "室内保留"
        case .userLocked: return "已锁定"
        case .userExcluded: return "手动取消"
        case .culled: return "已筛除"
        }
    }
}

public enum ToneKeyMood: String, Codable, Sendable, CaseIterable {
    case highKey = "high_key"
    case balanced
    case lowKey = "low_key"
    case highContrast = "high_contrast"

    public var displayName: String {
        switch self {
        case .highKey: return "明净高调"
        case .balanced: return "均衡影调"
        case .lowKey: return "暗调微光"
        case .highContrast: return "高反差"
        }
    }

    public var shortTag: String {
        switch self {
        case .highKey: return "HIGH KEY"
        case .balanced: return "BALANCED"
        case .lowKey: return "LOW KEY"
        case .highContrast: return "HIGH CONTRAST"
        }
    }
}

public struct ToneProfile: Codable, Sendable, Equatable {
    public var highlightRatio: Double
    public var midtoneRatio: Double
    public var shadowRatio: Double
    public var keyMood: ToneKeyMood

    public init(
        highlightRatio: Double,
        midtoneRatio: Double,
        shadowRatio: Double,
        keyMood: ToneKeyMood
    ) {
        self.highlightRatio = highlightRatio
        self.midtoneRatio = midtoneRatio
        self.shadowRatio = shadowRatio
        self.keyMood = keyMood
    }
}

// MARK: - Geometry & Darkroom Grading Models

public struct SaliencyBox: Codable, Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct ManualGrade: Codable, Sendable, Equatable {
    public var tempDeltaK: Int
    public var contrast: Double
    public var fade: Double
    public var grain: Double
    public var exposureEv: Double?

    public init(
        tempDeltaK: Int = 0,
        contrast: Double = 0,
        fade: Double = 0,
        grain: Double = 0,
        exposureEv: Double? = nil
    ) {
        self.tempDeltaK = tempDeltaK
        self.contrast = contrast
        self.fade = fade
        self.grain = grain
        self.exposureEv = exposureEv
    }

    public static let neutral = ManualGrade(tempDeltaK: 0, contrast: 0, fade: 0, grain: 0, exposureEv: nil)
    public static let portraCool = ManualGrade(tempDeltaK: -650, contrast: 0.16, fade: 0.08, grain: 0.12, exposureEv: nil)
    public static let kyotoGold = ManualGrade(tempDeltaK: 450, contrast: 0.10, fade: 0.12, grain: 0.09, exposureEv: nil)
    public static let softMist = ManualGrade(tempDeltaK: 100, contrast: -0.08, fade: 0.24, grain: 0.06, exposureEv: nil)
    public static let silverMonoBase = ManualGrade(tempDeltaK: 0, contrast: 0.22, fade: 0.10, grain: 0.16, exposureEv: nil)

    public var isNeutral: Bool {
        tempDeltaK == 0 && contrast == 0 && fade == 0 && grain == 0 && (exposureEv ?? 0) == 0
    }

    public var formattedTemp: String {
        if tempDeltaK > 0 { return "+\(tempDeltaK) K" }
        if tempDeltaK < 0 { return "−\(abs(tempDeltaK)) K" }
        return "0 K"
    }

    /// Exact parameter matching against known darkroom film presets (never guesses brand from temp alone).
    public func matchedPreset(isMonochrome: Bool = false) -> DarkroomPreset? {
        if isMonochrome {
            if matchesCoreChannels(Self.silverMonoBase) {
                return .silverMono
            }
            return nil
        }
        if matchesCoreChannels(.neutral) && (exposureEv ?? 0) == 0 {
            return .original
        }
        if matchesCoreChannels(.portraCool) {
            return .portraCool
        }
        if matchesCoreChannels(.kyotoGold) {
            return .kyotoGold
        }
        if matchesCoreChannels(.softMist) {
            return .softMist
        }
        return nil
    }

    public func matchesCoreChannels(_ other: ManualGrade) -> Bool {
        tempDeltaK == other.tempDeltaK
            && abs(contrast - other.contrast) < 0.005
            && abs(fade - other.fade) < 0.005
            && abs(grain - other.grain) < 0.005
    }

    public var presetBadge: String {
        if let preset = matchedPreset(isMonochrome: false) {
            return preset.displayName
        }
        return "自定 · \(formattedTemp)"
    }
}

/// Curated local darkroom film presets. Silver Mono uses a local-only monochrome flag (zero wire schema expansion).
public enum DarkroomPreset: String, CaseIterable, Identifiable, Sendable {
    case original
    case portraCool
    case kyotoGold
    case softMist
    case silverMono

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .original: return "原图"
        case .portraCool: return "Portra Cool"
        case .kyotoGold: return "Kyoto Gold"
        case .softMist: return "柔雾"
        case .silverMono: return "Silver Mono"
        }
    }

    public var baseGrade: ManualGrade {
        switch self {
        case .original: return .neutral
        case .portraCool: return .portraCool
        case .kyotoGold: return .kyotoGold
        case .softMist: return .softMist
        case .silverMono: return .silverMonoBase
        }
    }

    public var isMonochrome: Bool {
        self == .silverMono
    }

    public func applying(preservingExposureFrom existing: ManualGrade?) -> ManualGrade {
        if self == .original {
            return .neutral
        }
        var next = baseGrade
        next.exposureEv = existing?.exposureEv
        return next
    }
}

// MARK: - Zero-Raw-Image Semantic Frame & Outbound Payload

public struct SemanticFrame: Codable, Sendable, Equatable, Identifiable {
    public var id: String { assetToken }

    public var assetToken: String
    public var aspectRatio: Double
    public var orientation: FrameOrientation
    public var aestheticsScore: Double
    public var sharpnessScore: Double
    public var sceneCategory: SceneCategory
    public var semanticTags: [String]
    public var dominantPalette: [String]
    public var saliencyBox: SaliencyBox
    public var clusterId: String
    public var isCulled: Bool
    public var cullReason: String?
    public var relativeStopLabel: String
    public var capturedTimeBucket: String
    public var locked: Bool
    public var manualGrade: ManualGrade?
    public var toneProfile: ToneProfile?
    public var subjectCoverage: Double?
    public var containsPortrait: Bool?
    public var ambientKeywords: [String]?
    public var localCaption: String?

    public init(
        assetToken: String,
        aspectRatio: Double,
        orientation: FrameOrientation,
        aestheticsScore: Double,
        sharpnessScore: Double,
        sceneCategory: SceneCategory,
        semanticTags: [String],
        dominantPalette: [String],
        saliencyBox: SaliencyBox,
        clusterId: String,
        isCulled: Bool = false,
        cullReason: String? = nil,
        relativeStopLabel: String,
        capturedTimeBucket: String,
        locked: Bool = false,
        manualGrade: ManualGrade? = nil,
        toneProfile: ToneProfile? = nil,
        subjectCoverage: Double? = nil,
        containsPortrait: Bool? = nil,
        ambientKeywords: [String]? = nil,
        localCaption: String? = nil
    ) {
        self.assetToken = assetToken
        self.aspectRatio = aspectRatio
        self.orientation = orientation
        self.aestheticsScore = aestheticsScore
        self.sharpnessScore = sharpnessScore
        self.sceneCategory = sceneCategory
        self.semanticTags = semanticTags
        self.dominantPalette = dominantPalette
        self.saliencyBox = saliencyBox
        self.clusterId = clusterId
        self.isCulled = isCulled
        self.cullReason = cullReason
        self.relativeStopLabel = relativeStopLabel
        self.capturedTimeBucket = capturedTimeBucket
        self.locked = locked
        self.manualGrade = manualGrade
        self.toneProfile = toneProfile
        self.subjectCoverage = subjectCoverage
        self.containsPortrait = containsPortrait
        self.ambientKeywords = ambientKeywords
        self.localCaption = localCaption
    }
}

public struct OutboundPrivacyPayload: Codable, Sendable, Equatable {
    public var tripId: String
    public var userConfirmedAudit: Bool
    public var editorialGoal: String?
    public var narrativeAnchor: String?
    public var narrativeStyle: NarrativeStyle?
    public var frames: [SemanticFrame]

    public init(
        tripId: String,
        userConfirmedAudit: Bool,
        editorialGoal: String? = nil,
        narrativeAnchor: String? = nil,
        narrativeStyle: NarrativeStyle? = nil,
        frames: [SemanticFrame]
    ) {
        self.tripId = tripId
        self.userConfirmedAudit = userConfirmedAudit
        self.editorialGoal = editorialGoal
        self.narrativeAnchor = narrativeAnchor
        self.narrativeStyle = narrativeStyle
        self.frames = frames
    }
}

// MARK: - Group Grading Math Models (spec/grading-math.schema.json)

public struct GroupGradeTarget: Codable, Sendable, Equatable, Identifiable {
    public var id: String { assetToken }
    public var assetToken: String
    public var sceneCategory: SceneCategory
    public var dampingFactor: Double
    public var appliedGrade: ManualGrade

    public init(
        assetToken: String,
        sceneCategory: SceneCategory,
        dampingFactor: Double,
        appliedGrade: ManualGrade
    ) {
        self.assetToken = assetToken
        self.sceneCategory = sceneCategory
        self.dampingFactor = dampingFactor
        self.appliedGrade = appliedGrade
    }
}

public struct GroupGradeExcluded: Codable, Sendable, Equatable, Identifiable {
    public var id: String { assetToken }
    public var assetToken: String
    public var sceneCategory: SceneCategory
    public var reasonCode: GradeExclusionReasonCode
    public var reason: String

    public init(
        assetToken: String,
        sceneCategory: SceneCategory,
        reasonCode: GradeExclusionReasonCode,
        reason: String
    ) {
        self.assetToken = assetToken
        self.sceneCategory = sceneCategory
        self.reasonCode = reasonCode
        self.reason = reason
    }
}

public struct GroupGradePlan: Codable, Sendable, Equatable {
    public var algorithm: String
    public var version: String
    public var referenceAssetToken: String
    public var referenceSceneCategory: SceneCategory?
    public var referenceGrade: ManualGrade
    public var eligibleSceneCategories: [SceneCategory]
    public var autoExcludeSceneCategories: [SceneCategory]
    public var crossLightingDamping: Double
    public var excludeLockedFrames: Bool
    public var excludeCulledFrames: Bool
    public var userExcludedAssetTokens: [String]
    public var supportsUndoSnapshot: Bool
    public var targets: [GroupGradeTarget]
    public var excluded: [GroupGradeExcluded]

    public init(
        algorithm: String = "deterministic_group_grade_sync",
        version: String = "1.0",
        referenceAssetToken: String,
        referenceSceneCategory: SceneCategory? = nil,
        referenceGrade: ManualGrade,
        eligibleSceneCategories: [SceneCategory],
        autoExcludeSceneCategories: [SceneCategory],
        crossLightingDamping: Double = 0.85,
        excludeLockedFrames: Bool = true,
        excludeCulledFrames: Bool = true,
        userExcludedAssetTokens: [String] = [],
        supportsUndoSnapshot: Bool = true,
        targets: [GroupGradeTarget],
        excluded: [GroupGradeExcluded]
    ) {
        self.algorithm = algorithm
        self.version = version
        self.referenceAssetToken = referenceAssetToken
        self.referenceSceneCategory = referenceSceneCategory
        self.referenceGrade = referenceGrade
        self.eligibleSceneCategories = eligibleSceneCategories
        self.autoExcludeSceneCategories = autoExcludeSceneCategories
        self.crossLightingDamping = crossLightingDamping
        self.excludeLockedFrames = excludeLockedFrames
        self.excludeCulledFrames = excludeCulledFrames
        self.userExcludedAssetTokens = userExcludedAssetTokens
        self.supportsUndoSnapshot = supportsUndoSnapshot
        self.targets = targets
        self.excluded = excluded
    }
}

public struct GradeUndoSnapshot: Codable, Sendable, Equatable {
    public var snapshotId: String
    public var createdAt: Int64
    public var referenceAssetToken: String
    public var affectedTokens: [String]
    public var previousGrades: [String: ManualGrade?]

    public init(
        snapshotId: String,
        createdAt: Int64,
        referenceAssetToken: String,
        affectedTokens: [String],
        previousGrades: [String: ManualGrade?]
    ) {
        self.snapshotId = snapshotId
        self.createdAt = createdAt
        self.referenceAssetToken = referenceAssetToken
        self.affectedTokens = affectedTokens
        self.previousGrades = previousGrades
    }
}

// MARK: - AG-UI 1.0 & A2UI v1.0 Protocol Envelopes

public struct JSONPatchOperation: Codable, Sendable, Equatable {
    public var op: String
    public var path: String
    public var from: String?
    public var value: JSONValue?

    public init(op: String, path: String, from: String? = nil, value: JSONValue? = nil) {
        self.op = op
        self.path = path
        self.from = from
        self.value = value
    }
}

public struct A2UIComponentNode: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var component: [String: JSONValue]

    public init(id: String, component: [String: JSONValue]) {
        self.id = id
        self.component = component
    }

    public var componentName: String? {
        component.count == 1 ? component.keys.first : nil
    }

    public var props: [String: JSONValue] {
        guard let name = componentName else { return [:] }
        return component[name]?.objectValue ?? [:]
    }

    public var childIds: [String] {
        props["children"]?.arrayValue?.compactMap(\.stringValue) ?? []
    }
}

public struct AgUiEvent: Codable, Sendable, Equatable {
    public var type: String
    public var seq: Int
    public var timestamp: Int64?
    public var threadId: String?
    public var runId: String?
    public var messageId: String?
    public var role: String?
    public var delta: JSONValue?
    public var snapshot: JSONValue?
    public var name: String?
    public var value: JSONValue?
    public var code: String?
    public var message: String?

    public init(
        type: String,
        seq: Int,
        timestamp: Int64? = nil,
        threadId: String? = nil,
        runId: String? = nil,
        messageId: String? = nil,
        role: String? = nil,
        delta: JSONValue? = nil,
        snapshot: JSONValue? = nil,
        name: String? = nil,
        value: JSONValue? = nil,
        code: String? = nil,
        message: String? = nil
    ) {
        self.type = type
        self.seq = seq
        self.timestamp = timestamp
        self.threadId = threadId
        self.runId = runId
        self.messageId = messageId
        self.role = role
        self.delta = delta
        self.snapshot = snapshot
        self.name = name
        self.value = value
        self.code = code
        self.message = message
    }
}

public struct UpstreamUserAction: Codable, Sendable, Equatable {
    public var threadId: String
    public var surfaceId: String
    public var actionId: String
    public var payload: [String: JSONValue]?
    public var timestamp: Int64?

    public init(
        threadId: String,
        surfaceId: String,
        actionId: String,
        payload: [String: JSONValue]? = nil,
        timestamp: Int64? = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.threadId = threadId
        self.surfaceId = surfaceId
        self.actionId = actionId
        self.payload = payload
        self.timestamp = timestamp
    }
}

public struct LockedAssetRecord: Codable, Sendable, Equatable {
    public var locked: Bool
    public var role: String?
    public var manualGrade: ManualGrade?

    public init(locked: Bool = true, role: String? = nil, manualGrade: ManualGrade? = nil) {
        self.locked = locked
        self.role = role
        self.manualGrade = manualGrade
    }
}
