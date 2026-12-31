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
        case .daylight: return fzL("scene.daylight")
        case .goldenHour: return fzL("scene.golden_hour")
        case .nightScene: return fzL("scene.night")
        case .indoor: return fzL("scene.indoor")
        case .portrait: return fzL("scene.portrait")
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
        case .editorialClassic: return fzL("narrative.classic.name")
        case .minimalWhitespace: return fzL("narrative.minimal.name")
        case .cinematicContact: return fzL("narrative.contact.name")
        case .architecturalZine: return fzL("narrative.arch.name")
        }
    }

    public var shortName: String {
        switch self {
        case .editorialClassic: return fzL("narrative.classic.short")
        case .minimalWhitespace: return fzL("narrative.minimal.short")
        case .cinematicContact: return fzL("narrative.contact.short")
        case .architecturalZine: return fzL("narrative.arch.short")
        }
    }

    public var layoutHint: String {
        switch self {
        case .editorialClassic: return fzL("narrative.classic.desc")
        case .minimalWhitespace: return fzL("narrative.minimal.desc")
        case .architecturalZine: return fzL("narrative.arch.desc")
        case .cinematicContact: return fzL("narrative.contact.desc")
        }
    }

    public var relayoutKeyword: String {
        switch self {
        case .editorialClassic: return fzL("narrative.classic.kw")
        case .minimalWhitespace: return fzL("narrative.minimal.kw")
        case .cinematicContact: return fzL("narrative.contact.kw")
        case .architecturalZine: return fzL("narrative.arch.kw")
        }
    }
}

/// Four unified social publishing formats supported by FolioZero.
public enum PublishMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case artboardPoster = "artboard_poster"
    case xiaohongshuCarousel = "xiaohongshu_carousel"
    case momentsGrid = "moments_grid"
    case longFormZine = "long_form_zine"

    public var id: String { rawValue }

    public var shortTitle: String {
        switch self {
        case .artboardPoster: return fzL("mode.poster")
        case .xiaohongshuCarousel: return fzL("mode.zine")
        case .momentsGrid: return fzL("mode.grid")
        case .longFormZine: return fzL("mode.strip")
        }
    }

    public var fullTitle: String {
        switch self {
        case .artboardPoster: return fzL("mode.poster")
        case .xiaohongshuCarousel: return fzL("mode.zine")
        case .momentsGrid: return fzL("mode.grid")
        case .longFormZine: return fzL("mode.strip")
        }
    }

    public var systemIcon: String {
        switch self {
        case .artboardPoster: return "rectangle.portrait.inset.filled"
        case .xiaohongshuCarousel: return "rectangle.portrait.on.rectangle.portrait"
        case .momentsGrid: return "square.grid.3x3"
        case .longFormZine: return "doc.richtext"
        }
    }
}

/// Eleven structurally distinct offline editorial skeletons managed behind the scenes by FolioZero.
/// Legacy scene-novelty raw values (`dining_receipt`, `pet_journal`, `outing_ticket`) decode safely
/// onto clean editorial skeletons so historical drafts never crash.
public enum RealPhotoArtboardLayoutKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case thisMoment = "this_moment"
    case coverBleed = "cover_bleed"
    case atmosphericPlate = "atmospheric_plate"
    case colorField = "color_field"
    case typologyGrid = "typology_grid"
    case cinemaSequence = "cinema_sequence"
    case polaroidNote = "polaroid_note"
    case editorialDiptych = "editorial_diptych"
    case contactSheet = "contact_sheet"
    case fromStart = "from_start"
    case magazinePage = "magazine_page"
    case daylightEditorial = "daylight_editorial"

    public var id: String { rawValue }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? ""
        if let exact = RealPhotoArtboardLayoutKind(rawValue: raw) {
            self = exact
            return
        }
        switch raw {
        case "dining_receipt":
            self = .magazinePage
        case "pet_journal":
            self = .thisMoment
        case "outing_ticket":
            self = .fromStart
        default:
            self = .magazinePage
        }
    }

    public var displayTitle: String {
        switch self {
        case .thisMoment: return fzL("layout.this_moment.name")
        case .coverBleed: return fzL("layout.cover_bleed.name")
        case .atmosphericPlate: return fzL("layout.atmospheric_plate.name")
        case .colorField: return fzL("layout.color_field.name")
        case .typologyGrid: return fzL("layout.typology_grid.name")
        case .cinemaSequence: return fzL("layout.cinema_sequence.name")
        case .polaroidNote: return fzL("layout.polaroid_note.name")
        case .editorialDiptych: return fzL("layout.editorial_diptych.name")
        case .contactSheet: return fzL("layout.contact_sheet.name")
        case .fromStart: return fzL("layout.from_start.name")
        case .magazinePage: return fzL("layout.magazine_page.name")
        case .daylightEditorial: return fzL("layout.daylight_editorial.name")
        }
    }

    public var subtitle: String {
        switch self {
        case .thisMoment: return fzL("layout.this_moment.sub")
        case .coverBleed: return fzL("layout.cover_bleed.sub")
        case .atmosphericPlate: return fzL("layout.atmospheric_plate.sub")
        case .colorField: return fzL("layout.color_field.sub")
        case .typologyGrid: return fzL("layout.typology_grid.sub")
        case .cinemaSequence: return fzL("layout.cinema_sequence.sub")
        case .polaroidNote: return fzL("layout.polaroid_note.sub")
        case .editorialDiptych: return fzL("layout.editorial_diptych.sub")
        case .contactSheet: return fzL("layout.contact_sheet.sub")
        case .fromStart: return fzL("layout.from_start.sub")
        case .magazinePage: return fzL("layout.magazine_page.sub")
        case .daylightEditorial: return fzL("layout.daylight_editorial.sub")
        }
    }

    public var isSceneSpecialized: Bool {
        false
    }

    public var next: RealPhotoArtboardLayoutKind {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .magazinePage }
        return all[(idx + 1) % all.count]
    }
}

/// Four proprietary FolioZero paper & print editions defining a unified editorial voice:
/// 1) 素棉日刊  2) 日光画报  3) 暗房黑刊  4) 银盐宽幅
/// Historical raw values (`fuji_cover`, `atmospheric_plate`, `color_field_zine`,
/// `wong_kar_wai_darkroom`, `kinfolk_cotton_book`) decode safely without losing user drafts.
public enum FolioStylePack: String, Codable, Sendable, CaseIterable, Identifiable {
    case warmCotton = "warm_cotton"
    case daylightPress = "daylight_press"
    case darkroomNoir = "darkroom_noir"
    case silverScope = "silver_scope"

    public var id: String { rawValue }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? ""
        if let exact = FolioStylePack(rawValue: raw) {
            self = exact
            return
        }
        switch raw {
        case "fuji_cover", "kinfolk_cotton_book", "color_field_zine":
            self = .warmCotton
        case "daylight", "daylight_editorial", "porcelain_press":
            self = .daylightPress
        case "atmospheric_plate":
            self = .darkroomNoir
        case "wong_kar_wai_darkroom":
            self = .silverScope
        default:
            self = .warmCotton
        }
    }

    public var displayName: String {
        switch self {
        case .warmCotton: return fzL("pack.warm_cotton.name")
        case .daylightPress: return fzL("pack.daylight_press.name")
        case .darkroomNoir: return fzL("pack.darkroom_noir.name")
        case .silverScope: return fzL("pack.silver_scope.name")
        }
    }

    public var subtitle: String {
        switch self {
        case .warmCotton: return fzL("pack.warm_cotton.sub")
        case .daylightPress: return fzL("pack.daylight_press.sub")
        case .darkroomNoir: return fzL("pack.darkroom_noir.sub")
        case .silverScope: return fzL("pack.silver_scope.sub")
        }
    }

    public var primaryLayout: RealPhotoArtboardLayoutKind {
        switch self {
        case .warmCotton: return .magazinePage
        case .daylightPress: return .daylightEditorial
        case .darkroomNoir: return .atmosphericPlate
        case .silverScope: return .cinemaSequence
        }
    }

    public var filmLUT: ArtboardFilmLUT {
        switch self {
        case .warmCotton: return .fz01CleanNeg
        case .daylightPress: return .fz06DaylightPorcelain
        case .darkroomNoir: return .fz02WarmSkin
        case .silverScope: return .fz03SilverHalide
        }
    }

    public var defaultLutIntensity: Double {
        switch self {
        case .warmCotton: return 0.86
        case .daylightPress: return 0.84
        case .darkroomNoir: return 0.88
        case .silverScope: return 0.92
        }
    }

    public var defaultToneVariant: Int {
        switch self {
        case .warmCotton: return 0
        case .daylightPress: return 0
        case .darkroomNoir: return 2
        case .silverScope: return 2
        }
    }

    public var isDarkBackdrop: Bool {
        self == .darkroomNoir || self == .silverScope
    }

    public var next: FolioStylePack {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .warmCotton }
        return all[(idx + 1) % all.count]
    }

    public static func inferred(from layout: RealPhotoArtboardLayoutKind) -> FolioStylePack {
        switch layout {
        case .daylightEditorial:
            return .daylightPress
        case .cinemaSequence, .contactSheet:
            return .silverScope
        case .atmosphericPlate:
            return .darkroomNoir
        case .magazinePage, .coverBleed, .colorField, .typologyGrid, .editorialDiptych, .polaroidNote, .thisMoment, .fromStart:
            return .warmCotton
        }
    }
}

/// Multi-page zine export layout mode distinguishing 0px split carousel vs merged wide cross-spreads for chat sharing.
public enum DeckShareLayoutMode: String, Codable, Sendable, Equatable {
    /// Xiaohongshu / carousel mode: keeps every page as an individual 1200×1600 0px split plate.
    case carouselSplit = "carousel_split"
    /// WeChat / chat sharing mode: merges paired cross-spread left+right pages into one 2400×1600 wide spread image.
    case spreadMerged = "spread_merged"
}

/// Local-only scene archetype inferred from `CollectionSceneBrief` (1,303-class Vision tags + pet/human boxes + sanitized OCR).
public enum RealPhotoSceneKind: String, Codable, Sendable, Equatable, CaseIterable {
    case dining
    case pet
    case outing
    case portrait
    case general

    public var shortLabel: String {
        switch self {
        case .dining: return fzL("theme.dining")
        case .pet: return fzL("theme.pet")
        case .outing: return fzL("theme.outing")
        case .portrait: return fzL("theme.portrait")
        case .general: return fzL("theme.general")
        }
    }
}

/// Deterministic offline scene-routing result driving the real-photo artboard stage.
public struct RealPhotoSceneDetection: Codable, Sendable, Equatable {
    public let kind: RealPhotoSceneKind
    public let recommendedLayout: RealPhotoArtboardLayoutKind
    public let badgeText: String?
    public let matchedSignals: [String]
    public let confidence: Double

    public init(
        kind: RealPhotoSceneKind,
        recommendedLayout: RealPhotoArtboardLayoutKind,
        badgeText: String?,
        matchedSignals: [String] = [],
        confidence: Double = 0
    ) {
        self.kind = kind
        self.recommendedLayout = recommendedLayout
        self.badgeText = badgeText
        self.matchedSignals = matchedSignals
        self.confidence = confidence
    }

    public static let generalFallback = RealPhotoSceneDetection(
        kind: .general,
        recommendedLayout: .thisMoment,
        badgeText: nil,
        matchedSignals: [],
        confidence: 0
    )
}

/// Per-photo user framing override inside an artboard slot (single-page & multi-page unified source of truth).
public enum ArtboardPhotoFramingMode: String, Codable, Sendable, Equatable {
    /// Default smart face-safe / saliency crop.
    case auto
    /// Preserves the entire photo without cropping inside the slot using clean aspect-fit paper margins.
    case fitWhole = "fit_whole"
    /// User-dragged focal center inside the slot (`focusX`, `focusY` in `0...1`).
    case customFocus = "custom_focus"
}

/// Persisted lightweight framing override keyed by `assetToken` inside `RealPhotoArtboardDraft`.
public struct ArtboardPhotoFramingOverride: Codable, Sendable, Equatable {
    public var mode: ArtboardPhotoFramingMode
    public var focusX: Double
    public var focusY: Double

    public init(
        mode: ArtboardPhotoFramingMode = .auto,
        focusX: Double = 0.5,
        focusY: Double = 0.5
    ) {
        self.mode = mode
        self.focusX = min(1.0, max(0.0, focusX))
        self.focusY = min(1.0, max(0.0, focusY))
    }

    public static let auto = ArtboardPhotoFramingOverride(mode: .auto, focusX: 0.5, focusY: 0.5)
    public static let fitWhole = ArtboardPhotoFramingOverride(mode: .fitWhole, focusX: 0.5, focusY: 0.5)

    public static func customFocus(x: Double, y: Double) -> ArtboardPhotoFramingOverride {
        ArtboardPhotoFramingOverride(mode: .customFocus, focusX: x, focusY: y)
    }

    public var signature: String {
        switch mode {
        case .auto: return "auto"
        case .fitWhole: return "fit"
        case .customFocus: return String(format: "f:%.3f,%.3f", focusX, focusY)
        }
    }
}

/// Persisted personal real-photo artboard draft inside FolioSnapshot (revision-tracked & undoable).
public struct RealPhotoArtboardDraft: Codable, Sendable, Equatable {
    public var layoutKind: RealPhotoArtboardLayoutKind
    /// Explicit included photo tokens (1...4). Empty falls back to deterministic selection from eligibleFrames.
    public var selectedTokens: [String]
    /// Photo-bound notes keyed strictly by assetToken so notes always travel with their photo across hero/layout switches.
    public var notesByAssetToken: [String: String]
    /// Optional user-written title; nil falls back to factual auto-title unless `hideAutoTitle` is true.
    public var customTitle: String?
    /// Explicit user toggle to suppress automatic factual title when they intentionally clear the headline.
    public var hideAutoTitle: Bool
    /// Optional user-written bottom ticket note; nil/empty means cleanly omitted.
    public var customFootNote: String?
    /// Whether 「多页刊」 Slide 1 reuses the current rendered artboard poster as its cover.
    public var useAsCarouselCover: Bool
    /// Subtle paper/ink tone variant index (0, 1, 2).
    public var toneVariantIndex: Int
    /// Selected flagship all-in-one Style Pack (controls Film LUT + Layout + Tactile Material + Typography for single & multi-page).
    public var stylePack: FolioStylePack?
    /// Optional explicit film stock override (for darkroom dial / 1-tap film strip).
    public var filmLUTOverride: ArtboardFilmLUT?
    /// Optional external film intensity multiplier (0.0...1.0, default 1.0) wired for darkroom dial tuning.
    public var filmIntensityScale: Double?
    /// Phase 2A: User toggle for authentic EXIF quartz date imprint in darkroom/film packs (nil defaults to true when real EXIF exists; never fabricates dates).
    public var enableQuartzDateImprint: Bool?
    /// Per-photo user framing overrides keyed by assetToken (auto / fitWhole / customFocus).
    public var photoFramingByToken: [String: ArtboardPhotoFramingOverride]
    /// Foreground whitespace density preference (`dense` 更满 / `balanced` 适中 / `airy` 更呼吸).
    public var layoutDensity: ArtboardDensity?
    /// Prefer vertical Chinese title placement when supported on the page.
    public var preferVerticalTitle: Bool?
    /// Optional user hand-written social post caption; when non-empty, NEVER overwritten by automatic copy styles.
    public var customPostCaption: String?
    /// Optional private keepsake colophon dedication (<=60 chars, 0 bytes off-device).
    public var colophonDedication: String?
    /// Optional private photographer / editor signature on colophon (<=24 chars, 0 bytes off-device).
    public var colophonAuthor: String?

    public var isQuartzDateImprintEnabled: Bool {
        enableQuartzDateImprint ?? true
    }

    public var resolvedLayoutDensity: ArtboardDensity {
        layoutDensity ?? .balanced
    }

    public var isVerticalTitlePreferred: Bool {
        preferVerticalTitle ?? false
    }

    public func framingOverride(for token: String) -> ArtboardPhotoFramingOverride {
        photoFramingByToken[token] ?? .auto
    }

    public init(
        layoutKind: RealPhotoArtboardLayoutKind = .magazinePage,
        selectedTokens: [String] = [],
        notesByAssetToken: [String: String] = [:],
        customTitle: String? = nil,
        hideAutoTitle: Bool = false,
        customFootNote: String? = nil,
        useAsCarouselCover: Bool = true,
        toneVariantIndex: Int = 0,
        stylePack: FolioStylePack? = nil,
        filmLUTOverride: ArtboardFilmLUT? = nil,
        filmIntensityScale: Double? = nil,
        enableQuartzDateImprint: Bool? = nil,
        photoFramingByToken: [String: ArtboardPhotoFramingOverride] = [:],
        layoutDensity: ArtboardDensity? = nil,
        preferVerticalTitle: Bool? = nil,
        customPostCaption: String? = nil,
        colophonDedication: String? = nil,
        colophonAuthor: String? = nil
    ) {
        self.layoutKind = layoutKind
        self.selectedTokens = selectedTokens
        self.notesByAssetToken = notesByAssetToken
        self.customTitle = customTitle
        self.hideAutoTitle = hideAutoTitle
        self.customFootNote = customFootNote
        self.useAsCarouselCover = useAsCarouselCover
        self.toneVariantIndex = toneVariantIndex
        self.stylePack = stylePack
        self.filmLUTOverride = filmLUTOverride
        self.filmIntensityScale = filmIntensityScale
        self.enableQuartzDateImprint = enableQuartzDateImprint
        self.photoFramingByToken = photoFramingByToken
        self.layoutDensity = layoutDensity
        self.preferVerticalTitle = preferVerticalTitle
        self.customPostCaption = customPostCaption
        self.colophonDedication = colophonDedication
        self.colophonAuthor = colophonAuthor
    }

    private enum CodingKeys: String, CodingKey {
        case layoutKind, selectedTokens, notesByAssetToken, customTitle, hideAutoTitle, customFootNote, useAsCarouselCover, toneVariantIndex, stylePack, filmLUTOverride, filmIntensityScale, enableQuartzDateImprint, photoFramingByToken, layoutDensity, preferVerticalTitle, customPostCaption, colophonDedication, colophonAuthor
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        layoutKind = try c.decodeIfPresent(RealPhotoArtboardLayoutKind.self, forKey: .layoutKind) ?? .magazinePage
        selectedTokens = try c.decodeIfPresent([String].self, forKey: .selectedTokens) ?? []
        notesByAssetToken = try c.decodeIfPresent([String: String].self, forKey: .notesByAssetToken) ?? [:]
        customTitle = try c.decodeIfPresent(String.self, forKey: .customTitle)
        hideAutoTitle = try c.decodeIfPresent(Bool.self, forKey: .hideAutoTitle) ?? false
        customFootNote = try c.decodeIfPresent(String.self, forKey: .customFootNote)
        useAsCarouselCover = try c.decodeIfPresent(Bool.self, forKey: .useAsCarouselCover) ?? true
        toneVariantIndex = try c.decodeIfPresent(Int.self, forKey: .toneVariantIndex) ?? 0
        stylePack = try c.decodeIfPresent(FolioStylePack.self, forKey: .stylePack)
        filmLUTOverride = try c.decodeIfPresent(ArtboardFilmLUT.self, forKey: .filmLUTOverride)
        filmIntensityScale = try c.decodeIfPresent(Double.self, forKey: .filmIntensityScale)
        enableQuartzDateImprint = try c.decodeIfPresent(Bool.self, forKey: .enableQuartzDateImprint)
        photoFramingByToken = try c.decodeIfPresent([String: ArtboardPhotoFramingOverride].self, forKey: .photoFramingByToken) ?? [:]
        layoutDensity = try c.decodeIfPresent(ArtboardDensity.self, forKey: .layoutDensity)
        preferVerticalTitle = try c.decodeIfPresent(Bool.self, forKey: .preferVerticalTitle)
        customPostCaption = try c.decodeIfPresent(String.self, forKey: .customPostCaption)
        colophonDedication = try c.decodeIfPresent(String.self, forKey: .colophonDedication)
        colophonAuthor = try c.decodeIfPresent(String.self, forKey: .colophonAuthor)
    }

    /// Deterministic compact signature for cache isolation & export identity verification.
    public var draftSignature: String {
        let sortedNotes = notesByAssetToken
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: ";")
        let sortedFraming = photoFramingByToken
            .filter { $0.value.mode != .auto }
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.signature)" }
            .joined(separator: ";")
        let strengthStr = filmIntensityScale.map { String(format: "%.2f", $0) } ?? ""
        let quartzStr = isQuartzDateImprintEnabled ? "Q1" : "Q0"
        let densityStr = resolvedLayoutDensity.rawValue
        let verticalStr = isVerticalTitlePreferred ? "V1" : "V0"
        let parts: [String] = [
            layoutKind.rawValue,
            selectedTokens.joined(separator: ","),
            sortedNotes,
            sortedFraming,
            customTitle ?? "",
            hideAutoTitle ? "H1" : "H0",
            customFootNote ?? "",
            useAsCarouselCover ? "1" : "0",
            "\(toneVariantIndex)",
            stylePack?.rawValue ?? "",
            filmLUTOverride?.rawValue ?? "",
            strengthStr,
            quartzStr,
            densityStr,
            verticalStr,
            colophonDedication ?? "",
            colophonAuthor ?? "",
        ]
        return parts.joined(separator: "|")
    }
}

/// Three real, natural caption options for social publishing:
/// - `minimal` (极简): authentic weekday/period + title (e.g. `周六午后 · 公园散步`)
/// - `atmosphere` (平实): calm, human modern Chinese sentence without software jargon or frame counts
/// - `whitespace` (不附文案): empty string `""`
/// Raw values remain stable for backward draft compatibility.
public enum MomentsCopyStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case minimal = "minimal"
    case atmosphere = "atmosphere"
    case whitespace = "whitespace"

    public var id: String { rawValue }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? ""
        if let exact = MomentsCopyStyle(rawValue: raw) {
            self = exact
            return
        }
        switch raw {
        case "plain": self = .atmosphere
        case "none", "empty": self = .whitespace
        default: self = .minimal
        }
    }

    public var label: String {
        switch self {
        case .minimal: return fzL("export.caption.style.minimal")
        case .atmosphere: return fzL("export.caption.style.plain")
        case .whitespace: return fzL("export.caption.style.none")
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
        case .autoExcludedNightScene: return fzL("exclusion.night")
        case .autoExcludedPortrait: return fzL("exclusion.portrait")
        case .autoExcludedIndoor: return fzL("exclusion.indoor")
        case .userLocked: return fzL("exclusion.locked")
        case .userExcluded: return fzL("exclusion.user")
        case .culled: return fzL("exclusion.culled")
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
        case .highKey: return fzL("mood.high_key")
        case .balanced: return fzL("mood.balanced")
        case .lowKey: return fzL("mood.low_key")
        case .highContrast: return fzL("mood.high_contrast")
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

/// Eight outer 3x3 compositional quadrants indicating calm, low-texture negative space suitable for overlaid typography.
public enum NegativeSpaceZone: String, Codable, Sendable, CaseIterable {
    case topLeft = "top_left"
    case topCenter = "top_center"
    case topRight = "top_right"
    case middleLeft = "middle_left"
    case middleRight = "middle_right"
    case bottomLeft = "bottom_left"
    case bottomCenter = "bottom_center"
    case bottomRight = "bottom_right"
}

/// Coarse privacy-safe subject group scale bucket (zero raw face boxes or coordinates).
public enum SubjectGroupScale: String, Codable, Sendable, CaseIterable {
    case none
    case solo
    case duoTrio = "duo_trio"
    case group

    public init(faceCount: Int) {
        switch faceCount {
        case ..<1: self = .none
        case 1: self = .solo
        case 2...3: self = .duoTrio
        default: self = .group
        }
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

    /// Plain-language temperature cue without technical Kelvin units for consumer UI.
    public var humanTempCue: String {
        if tempDeltaK > 0 { return fzL("temp.warm") }
        if tempDeltaK < 0 { return fzL("temp.cool") }
        return fzL("temp.neutral")
    }

    /// Exact parameter matching against known darkroom film presets (never guesses brand from temp alone).
    /// When `requireNeutralExposure` is true (default), any non-zero `exposureEv` disqualifies a pure preset
    /// match so exposure tweaks are never silently discarded by one-tap preset application.
    public func matchedPreset(
        isMonochrome: Bool = false,
        requireNeutralExposure: Bool = true
    ) -> DarkroomPreset? {
        let hasExposureOffset = abs(exposureEv ?? 0) >= 0.005
        if isMonochrome {
            if matchesCoreChannels(Self.silverMonoBase) && (!requireNeutralExposure || !hasExposureOffset) {
                return .silverMono
            }
            return nil
        }
        if matchesCoreChannels(.neutral) && !hasExposureOffset {
            return .original
        }
        if requireNeutralExposure && hasExposureOffset {
            return nil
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
        return fzL("grading.badge.tuned")
    }
}

/// Curated local color presets. Raw values stay stable for backward snapshot compatibility.
public enum DarkroomPreset: String, CaseIterable, Identifiable, Sendable {
    case original
    case portraCool
    case kyotoGold
    case softMist
    case silverMono

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .original: return fzL("preset.original")
        case .portraCool: return fzL("preset.clean")
        case .kyotoGold: return fzL("preset.warm")
        case .softMist: return fzL("preset.mist")
        case .silverMono: return fzL("preset.mono")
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
    public var negativeSpaceZones: [NegativeSpaceZone]?
    public var supportsPersonMatte: Bool?
    public var containsPet: Bool?
    public var groupScale: SubjectGroupScale?
    public var headroomRatio: Double?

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
        localCaption: String? = nil,
        negativeSpaceZones: [NegativeSpaceZone]? = nil,
        supportsPersonMatte: Bool? = nil,
        containsPet: Bool? = nil,
        groupScale: SubjectGroupScale? = nil,
        headroomRatio: Double? = nil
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
        self.negativeSpaceZones = negativeSpaceZones
        self.supportsPersonMatte = supportsPersonMatte
        self.containsPet = containsPet
        self.groupScale = groupScale
        self.headroomRatio = headroomRatio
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

/// Real Vision taxonomy label with confidence from Apple's 1,303-class VNClassifyImageRequest.
/// Stored strictly in local metadata / L1 SceneBrief and never added to wire SemanticFrame schema.
public struct ClassifiedSceneTag: Codable, Sendable, Equatable {
    public var identifier: String
    public var confidence: Double

    public init(identifier: String, confidence: Double) {
        self.identifier = identifier
        self.confidence = confidence
    }
}

/// Coarse people-count bucket derived strictly from on-device face detection count (0 / 1 / 2-3 / 4+).
public enum PeopleCountBucket: String, Codable, Sendable, Equatable, CaseIterable {
    case none = "0"
    case solo = "1"
    case smallGroup = "2-3"
    case crowd = "4+"

    public init(faceCount: Int) {
        switch faceCount {
        case ...0: self = .none
        case 1: self = .solo
        case 2...3: self = .smallGroup
        default: self = .crowd
        }
    }

    public var displayLabel: String {
        switch self {
        case .none: return fzL("group.none")
        case .solo: return fzL("group.solo")
        case .smallGroup: return fzL("group.small")
        case .crowd: return fzL("group.crowd")
        }
    }
}

/// Local-only L1 SceneBrief for a single frame (top-15 real Vision tags + people bucket + sanitized OCR + EXIF time).
/// Consumed locally by future Solution C art-director or offline fallback without violating the 0-pixel wire contract.
public struct FrameSceneBrief: Codable, Sendable, Equatable {
    public var assetToken: String
    public var topLabels: [ClassifiedSceneTag]
    public var peopleCountBucket: PeopleCountBucket
    public var detectedFaceCount: Int
    public var ocrKeywords: [String]
    public var capturedTimeBucket: String?
    public var sceneCategory: SceneCategory
    public var aspectRatio: Double
    public var orientation: FrameOrientation

    public init(
        assetToken: String,
        topLabels: [ClassifiedSceneTag],
        peopleCountBucket: PeopleCountBucket,
        detectedFaceCount: Int,
        ocrKeywords: [String],
        capturedTimeBucket: String?,
        sceneCategory: SceneCategory,
        aspectRatio: Double,
        orientation: FrameOrientation
    ) {
        self.assetToken = assetToken
        self.topLabels = topLabels
        self.peopleCountBucket = peopleCountBucket
        self.detectedFaceCount = detectedFaceCount
        self.ocrKeywords = ocrKeywords
        self.capturedTimeBucket = capturedTimeBucket
        self.sceneCategory = sceneCategory
        self.aspectRatio = aspectRatio
        self.orientation = orientation
    }
}

/// Aggregated collection-level L1 SceneBrief (local-only, zero raw pixels, zero PII/GPS).
public struct CollectionSceneBrief: Codable, Sendable, Equatable {
    public var frameCount: Int
    public var topAggregatedLabels: [ClassifiedSceneTag]
    public var peopleDistribution: [String: Int]
    public var maxPeopleBucket: PeopleCountBucket
    public var ocrKeywords: [String]
    public var timeBuckets: [String]
    public var frames: [FrameSceneBrief]

    public init(
        frameCount: Int,
        topAggregatedLabels: [ClassifiedSceneTag],
        peopleDistribution: [String: Int],
        maxPeopleBucket: PeopleCountBucket,
        ocrKeywords: [String],
        timeBuckets: [String],
        frames: [FrameSceneBrief]
    ) {
        self.frameCount = frameCount
        self.topAggregatedLabels = topAggregatedLabels
        self.peopleDistribution = peopleDistribution
        self.maxPeopleBucket = maxPeopleBucket
        self.ocrKeywords = ocrKeywords
        self.timeBuckets = timeBuckets
        self.frames = frames
    }

    /// Plain-text structured L1 summary ready for local creative fallback or future Solution C art-director prompt.
    public var promptSummaryText: String {
        var lines: [String] = []
        lines.append("frames: \(frameCount)")
        if !topAggregatedLabels.isEmpty {
            let tagList = topAggregatedLabels.prefix(15).map {
                String(format: "%@(%.2f)", $0.identifier, $0.confidence)
            }.joined(separator: ", ")
            lines.append("scene_labels: \(tagList)")
        }
        lines.append("people_peak: \(maxPeopleBucket.rawValue) (\(maxPeopleBucket.displayLabel))")
        if !ocrKeywords.isEmpty {
            lines.append("ocr_keywords: \(ocrKeywords.joined(separator: ", "))")
        }
        if !timeBuckets.isEmpty {
            lines.append("time_buckets: \(timeBuckets.joined(separator: ", "))")
        }
        return lines.joined(separator: "\n")
    }
}

/// Local-only on-device metadata stored inside FolioSnapshot, never serialized into OutboundPrivacyPayload.
/// Keeps wire schema 100% unchanged while preserving true EXIF capture time, utility flags, face quality,
/// rich 1,303-class Vision tags, people buckets, L1 SceneBrief, and plain-language explainable selection / exclusion reasons.
public struct FrameLocalMetadata: Codable, Sendable, Equatable {
    public var capturedTimestamp: TimeInterval?
    public var hasReliableCaptureTime: Bool
    public var isUtility: Bool
    public var faceCaptureQuality: Double?
    public var primaryFaceAreaRatio: Double?
    public var eyesOpenDetected: Bool?
    public var selectionReason: String?
    public var cullReasonTag: String?
    public var classifiedTags: [ClassifiedSceneTag]?
    public var detectedFaceCount: Int?
    public var peopleCountBucket: PeopleCountBucket?
    public var sceneBrief: FrameSceneBrief?
    /// Local-only cached Vision face & pet boxes (top-left normalized 0...1) reused by the real-photo artboard solver.
    /// Never serialized into OutboundPrivacyPayload.
    public var detectedFaceBoxes: [ArtboardFaceBox]?
    /// Local-only authentic EXIF 35mm-equivalent focal length in mm (never fabricated, never leaves device).
    public var exifFocalLengthMm: Double?
    /// Local-only authentic EXIF f-number aperture (e.g. 1.8, never fabricated, never leaves device).
    public var exifAperture: Double?

    public init(
        capturedTimestamp: TimeInterval? = nil,
        hasReliableCaptureTime: Bool = false,
        isUtility: Bool = false,
        faceCaptureQuality: Double? = nil,
        primaryFaceAreaRatio: Double? = nil,
        eyesOpenDetected: Bool? = nil,
        selectionReason: String? = nil,
        cullReasonTag: String? = nil,
        classifiedTags: [ClassifiedSceneTag]? = nil,
        detectedFaceCount: Int? = nil,
        peopleCountBucket: PeopleCountBucket? = nil,
        sceneBrief: FrameSceneBrief? = nil,
        detectedFaceBoxes: [ArtboardFaceBox]? = nil,
        exifFocalLengthMm: Double? = nil,
        exifAperture: Double? = nil
    ) {
        self.capturedTimestamp = capturedTimestamp
        self.hasReliableCaptureTime = hasReliableCaptureTime
        self.isUtility = isUtility
        self.faceCaptureQuality = faceCaptureQuality
        self.primaryFaceAreaRatio = primaryFaceAreaRatio
        self.eyesOpenDetected = eyesOpenDetected
        self.selectionReason = selectionReason
        self.cullReasonTag = cullReasonTag
        self.classifiedTags = classifiedTags
        self.detectedFaceCount = detectedFaceCount
        self.peopleCountBucket = peopleCountBucket
        self.sceneBrief = sceneBrief
        self.detectedFaceBoxes = detectedFaceBoxes
        self.exifFocalLengthMm = exifFocalLengthMm
        self.exifAperture = exifAperture
    }

    public var capturedDate: Date? {
        guard hasReliableCaptureTime, let ts = capturedTimestamp else { return nil }
        return Date(timeIntervalSince1970: ts)
    }

    /// Returns a display-safe time string only when the capture time is genuinely known (or part of built-in demo).
    /// Never surfaces "unknown" or legacy guessed time buckets in UI or exports.
    public static func displayTimeText(
        for frame: SemanticFrame,
        metadata: FrameLocalMetadata?,
        isBuiltInDemo: Bool
    ) -> String? {
        let bucket = frame.capturedTimeBucket.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bucket.isEmpty, bucket.lowercased() != "unknown" else { return nil }
        if isBuiltInDemo {
            return bucket
        }
        guard metadata?.hasReliableCaptureTime == true else { return nil }
        return bucket
    }

    /// Maps internal or legacy cull reason strings into plain consumer-facing labels.
    public static func plainCullReason(for frame: SemanticFrame, metadata: FrameLocalMetadata?) -> String {
        if let tag = metadata?.cullReasonTag, !tag.isEmpty {
            return localizedCullReason(tag)
        }
        if metadata?.isUtility == true {
            return fzL("cull.screenshot")
        }
        guard let raw = frame.cullReason?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return fzL("cull.default")
        }
        return localizedCullReason(raw)
    }

    private static func localizedCullReason(_ raw: String) -> String {
        let low = raw.lowercased()
        if raw.contains("截图") || raw.contains("文档") || raw.contains("工具") || low.contains("screenshot") || low.contains("doc") {
            return fzL("cull.screenshot")
        }
        if raw.contains("闭眼") || raw.contains("眼睛闭") || low.contains("eyes closed") || low.contains("blink") {
            return fzL("cull.eyes_closed")
        }
        if raw.contains("模糊") || raw.contains("糊") || low.contains("blur") {
            return fzL("cull.blurry")
        }
        if raw.contains("连拍") || raw.contains("重复") || raw.contains("很像") || low.contains("duplicate") || low.contains("similar") {
            return fzL("cull.duplicate")
        }
        if raw.contains("替换") || low.contains("swap") {
            return fzL("cull.manual_swap")
        }
        if raw.contains("收起") || low.contains("hide") {
            return fzL("cull.hide_for_now")
        }
        if raw.contains("手动") || raw.contains("用户") || raw.contains("移入") || raw.contains("移回") || low.contains("manual") || low.contains("set aside") {
            return fzL("cull.manual_aside")
        }
        return raw
    }
}

/// Real-time chapter segment derived from adjacent EXIF capture gaps (>2h or cross-day).
public struct PhotoTimeChapter: Sendable, Equatable, Identifiable {
    public var id: String { "\(index)_\(title)" }
    public let index: Int
    public let title: String
    public let timeRangeText: String?
    public let assetTokens: [String]

    public init(index: Int, title: String, timeRangeText: String?, assetTokens: [String]) {
        self.index = index
        self.title = title
        self.timeRangeText = timeRangeText
        self.assetTokens = assetTokens
    }
}
