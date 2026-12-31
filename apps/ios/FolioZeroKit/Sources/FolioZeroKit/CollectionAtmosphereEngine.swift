import CoreGraphics
import Foundation

// MARK: - Adaptive Presentation Archetype & Ambient Paper Theme

/// Distinct, 100% exportable visual aesthetic directions decoupled from PublishMode.
/// Switching aesthetic feel NEVER alters the user's chosen publish format (Moments / 3:4 / Long-Form).
public enum AdaptivePresentationArchetype: String, Codable, Sendable, CaseIterable, Identifiable {
    case galleryTriptychPlate = "gallery_triptych_plate"
    case cinemaDarkroom = "cinema_darkroom"
    case editorialZineDeck = "editorial_zine_deck"
    case rhythmicMosaic = "rhythmic_mosaic"
    case chapteredStory = "chaptered_story"
    case polaroidScrapbook = "polaroid_scrapbook"
    case monoGalleryPress = "mono_gallery_press"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .galleryTriptychPlate: return fzL("atmo.gallery_triptych")
        case .cinemaDarkroom: return fzL("atmo.cinema_darkroom")
        case .editorialZineDeck: return fzL("atmo.editorial_zine")
        case .rhythmicMosaic: return fzL("atmo.rhythmic_mosaic")
        case .chapteredStory: return fzL("atmo.chaptered_story")
        case .polaroidScrapbook: return fzL("atmo.scrapbook")
        case .monoGalleryPress: return fzL("atmo.mono_press")
        }
    }

    /// Initial suggested publish format ONLY when creating a brand-new project from scratch.
    /// NEVER enforced when cycling visual feel ("换个感觉").
    public var defaultPublishMode: PublishMode {
        switch self {
        case .galleryTriptychPlate, .cinemaDarkroom, .editorialZineDeck, .polaroidScrapbook, .monoGalleryPress:
            return .xiaohongshuCarousel
        case .rhythmicMosaic:
            return .momentsGrid
        case .chapteredStory:
            return .longFormZine
        }
    }

    /// Framing & graphic rhythm shared 1:1 between SwiftUI preview and CoreGraphics export.
    public var frameStyle: EditorialFrameStyle {
        switch self {
        case .galleryTriptychPlate: return .galleryMat
        case .cinemaDarkroom: return .cinemaLetterbox
        case .editorialZineDeck: return .clean
        case .rhythmicMosaic: return .celadonJournal
        case .chapteredStory: return .walnutDarkroom
        case .polaroidScrapbook: return .polaroidCard
        case .monoGalleryPress: return .newsprintRule
        }
    }
}

/// Visual framing & graphic language shared identically across SwiftUI preview and DarkroomRenderer export.
public enum EditorialFrameStyle: String, Codable, Sendable, Equatable {
    case clean
    case galleryMat
    case cinemaLetterbox
    case celadonJournal
    case walnutDarkroom
    case polaroidCard
    case newsprintRule
}

/// Paper and ink theme decoupled from the device system appearance.
/// Guarantees WCAG contrast >= 5.5:1 for all body/secondary ink against canvas paper.
public struct AmbientPaperTheme: Codable, Sendable, Equatable {
    public let themeKey: String
    public let isDark: Bool
    public let canvasHex: String
    public let surfaceHex: String
    public let borderHex: String
    public let primaryInkHex: String
    public let secondaryInkHex: String
    public let accentHex: String

    public init(
        themeKey: String,
        isDark: Bool,
        canvasHex: String,
        surfaceHex: String,
        borderHex: String,
        primaryInkHex: String,
        secondaryInkHex: String,
        accentHex: String
    ) {
        self.themeKey = themeKey
        self.isDark = isDark
        self.canvasHex = canvasHex
        self.surfaceHex = surfaceHex
        self.borderHex = borderHex
        self.primaryInkHex = primaryInkHex
        self.secondaryInkHex = secondaryInkHex
        self.accentHex = accentHex
    }

    /// Stable hash string for export-task anti-cross-contamination binding.
    public var themeHash: String {
        "\(themeKey)_\(canvasHex)_\(primaryInkHex)_\(accentHex)"
    }

    // Curated museum-grade gallery papers
    public static let coolMistGallery = AmbientPaperTheme(
        themeKey: "cool_mist_gallery",
        isDark: false,
        canvasHex: "#F2F4F6",
        surfaceHex: "#FAFBFC",
        borderHex: "#D4DCE3",
        primaryInkHex: "#182028",
        secondaryInkHex: "#485665",
        accentHex: "#335473"
    )

    public static let deepIndigoDarkroom = AmbientPaperTheme(
        themeKey: "deep_indigo_darkroom",
        isDark: true,
        canvasHex: "#0B0E14",
        surfaceHex: "#131822",
        borderHex: "#283142",
        primaryInkHex: "#F2EFE9",
        secondaryInkHex: "#A4AEBE",
        accentHex: "#F2B872"
    )

    public static let warmRicePaper = AmbientPaperTheme(
        themeKey: "warm_rice_paper",
        isDark: false,
        canvasHex: "#F7F3EC",
        surfaceHex: "#FFFEFA",
        borderHex: "#DAD2C5",
        primaryInkHex: "#1C1917",
        secondaryInkHex: "#595149",
        accentHex: "#8C4E14"
    )

    public static let celadonWashi = AmbientPaperTheme(
        themeKey: "celadon_washi",
        isDark: false,
        canvasHex: "#F3F5F0",
        surfaceHex: "#FCFDFB",
        borderHex: "#D2D9CE",
        primaryInkHex: "#1B211B",
        secondaryInkHex: "#495549",
        accentHex: "#3D5A3E"
    )

    public static let warmWalnutDarkroom = AmbientPaperTheme(
        themeKey: "warm_walnut_darkroom",
        isDark: true,
        canvasHex: "#100E0C",
        surfaceHex: "#1A1613",
        borderHex: "#342E28",
        primaryInkHex: "#F4F0E8",
        secondaryInkHex: "#AEA69B",
        accentHex: "#E8B57C"
    )

    public static let creamPolaroidStock = AmbientPaperTheme(
        themeKey: "cream_polaroid_stock",
        isDark: false,
        canvasHex: "#FAF6EE",
        surfaceHex: "#FFFFFF",
        borderHex: "#DDD4C4",
        primaryInkHex: "#1E1A16",
        secondaryInkHex: "#5A5147",
        accentHex: "#B8422E"
    )

    public static let archivalNewsprint = AmbientPaperTheme(
        themeKey: "archival_newsprint",
        isDark: false,
        canvasHex: "#EFECE6",
        surfaceHex: "#F8F6F1",
        borderHex: "#C5C0B6",
        primaryInkHex: "#141414",
        secondaryInkHex: "#4A4945",
        accentHex: "#9E2A2B"
    )

    public static let allCuratedThemes: [AmbientPaperTheme] = [
        .coolMistGallery,
        .deepIndigoDarkroom,
        .warmRicePaper,
        .celadonWashi,
        .warmWalnutDarkroom,
        .creamPolaroidStock,
        .archivalNewsprint,
    ]
}

/// Complete deterministic collection DNA shared between SwiftUI preview and DarkroomRenderer export.
public struct CollectionStyleDNA: Codable, Sendable, Equatable {
    public let archetype: AdaptivePresentationArchetype
    public let paperTheme: AmbientPaperTheme
    public let recommendedPublishMode: PublishMode
    public let shuffleVariants: [AdaptivePresentationArchetype]
    public let badgeTitle: String
    public let badgeSubtitle: String
    public let primaryPaletteHexes: [String]

    public init(
        archetype: AdaptivePresentationArchetype,
        paperTheme: AmbientPaperTheme,
        recommendedPublishMode: PublishMode,
        shuffleVariants: [AdaptivePresentationArchetype],
        badgeTitle: String,
        badgeSubtitle: String,
        primaryPaletteHexes: [String]
    ) {
        self.archetype = archetype
        self.paperTheme = paperTheme
        self.recommendedPublishMode = recommendedPublishMode
        self.shuffleVariants = shuffleVariants
        self.badgeTitle = badgeTitle
        self.badgeSubtitle = badgeSubtitle
        self.primaryPaletteHexes = primaryPaletteHexes
    }

    /// Returns the next archetype when the user taps "换个感觉 ↻".
    public func nextShuffledArchetype() -> AdaptivePresentationArchetype {
        guard !shuffleVariants.isEmpty else { return archetype }
        if let idx = shuffleVariants.firstIndex(of: archetype) {
            return shuffleVariants[(idx + 1) % shuffleVariants.count]
        }
        return shuffleVariants[0]
    }
}

// MARK: - Deterministic On-Device Collection Atmosphere Engine (<5ms, Zero Network)

public enum CollectionAtmosphereEngine {
    /// Deterministic analysis of existing SemanticFrames to produce CollectionStyleDNA.
    /// Output paper theme is strictly derived from photo atmosphere and NEVER from device dark/light mode.
    public static func analyze(
        frames: [SemanticFrame],
        localMetadata: [String: FrameLocalMetadata] = [:],
        paletteHexes: [String] = [],
        overrideArchetype: AdaptivePresentationArchetype? = nil,
        isBuiltInDemo: Bool = false
    ) -> CollectionStyleDNA {
        let eligible = frames.filter { !$0.isCulled }
        let count = eligible.count

        let resolvedPalette: [String] = {
            if !paletteHexes.isEmpty { return Array(paletteHexes.prefix(5)) }
            let aggregated = eligible.flatMap { Array($0.dominantPalette.prefix(2)) }
            var unique: [String] = []
            for hex in aggregated where PrivacyFirewall.isValidHexColor(hex) {
                if !unique.contains(hex) { unique.append(hex) }
                if unique.count >= 5 { break }
            }
            return unique.isEmpty ? ["#C8A986", "#8C6A4E", "#546D82", "#657B44", "#2A2622"] : unique
        }()

        guard count > 0 else {
            return CollectionStyleDNA(
                archetype: .editorialZineDeck,
                paperTheme: .warmRicePaper,
                recommendedPublishMode: .xiaohongshuCarousel,
                shuffleVariants: [.editorialZineDeck, .rhythmicMosaic],
                badgeTitle: fzL("atmo.default.title"),
                badgeSubtitle: fzL("atmo.default.sub"),
                primaryPaletteHexes: resolvedPalette
            )
        }

        let dCount = Double(count)
        let nightCount = eligible.filter { $0.sceneCategory == .nightScene }.count
        let lowKeyCount = eligible.filter { $0.toneProfile?.keyMood == .lowKey }.count
        let highKeyCount = eligible.filter { $0.toneProfile?.keyMood == .highKey }.count
        let portraitCount = eligible.filter { $0.sceneCategory == .portrait || $0.containsPortrait == true }.count
        let portraitOrientationCount = eligible.filter { $0.orientation == .portrait }.count
        let landscapeCount = eligible.filter { $0.orientation == .landscape }.count

        let nightRatio = Double(nightCount) / dCount
        let lowKeyRatio = Double(lowKeyCount) / dCount
        let highKeyRatio = Double(highKeyCount) / dCount
        let portraitRatio = Double(portraitCount) / dCount
        let portraitOrientRatio = Double(portraitOrientationCount) / dCount
        let landscapeRatio = Double(landscapeCount) / dCount

        let chapters = OnDevicePhotoAnalyzer.buildRealTimeChapters(
            frames: eligible,
            metadataByToken: localMetadata
        )

        // 1. Deterministic archetype scoring
        let detectedArchetype: AdaptivePresentationArchetype = {
            if nightRatio >= 0.35 || lowKeyRatio >= 0.45 {
                return .cinemaDarkroom
            }
            if (2...4).contains(count) && portraitRatio < 0.50 {
                return .galleryTriptychPlate
            }
            if count >= 10 || (!isBuiltInDemo && chapters.count >= 2 && count >= 6) {
                return .chapteredStory
            }
            if portraitRatio >= 0.50 || (portraitCount >= 1 && portraitOrientRatio >= 0.50 && count <= 9) {
                return .editorialZineDeck
            }
            if count >= 6 && count <= 9 {
                return .rhythmicMosaic
            }
            if count >= 2 && count <= 4 && (highKeyRatio >= 0.33 || landscapeRatio >= 0.33) {
                return .galleryTriptychPlate
            }
            return .editorialZineDeck
        }()

        let activeArchetype = overrideArchetype ?? detectedArchetype

        // 2. Ambient paper theme derived strictly from collection tone & archetype (never system UI appearance)
        let paperTheme = resolvePaperTheme(
            archetype: activeArchetype,
            isExplicitOverride: overrideArchetype != nil,
            frames: eligible,
            paletteHexes: resolvedPalette,
            nightRatio: nightRatio,
            highKeyRatio: highKeyRatio
        )

        // 3. Curated visually contrasting aesthetic directions (decoupled from publishMode!)
        let shuffleVariants = buildShuffleVariants(
            detected: detectedArchetype,
            active: activeArchetype,
            count: count
        )

        // 4. Concise human-friendly visual mood badge copy
        let (badgeTitle, badgeSubtitle) = buildBadgeCopy(
            archetype: activeArchetype,
            count: count,
            chaptersCount: chapters.count
        )

        return CollectionStyleDNA(
            archetype: activeArchetype,
            paperTheme: paperTheme,
            recommendedPublishMode: detectedArchetype.defaultPublishMode,
            shuffleVariants: shuffleVariants,
            badgeTitle: badgeTitle,
            badgeSubtitle: badgeSubtitle,
            primaryPaletteHexes: resolvedPalette
        )
    }

    private static func resolvePaperTheme(
        archetype: AdaptivePresentationArchetype,
        isExplicitOverride: Bool,
        frames: [SemanticFrame],
        paletteHexes: [String],
        nightRatio: Double,
        highKeyRatio: Double
    ) -> AmbientPaperTheme {
        // When user explicitly cycles "换个感觉", every direction maps to its own signature paper & ink
        // so tapping "换个感觉" inside the same publishMode ALWAYS yields a visibly distinct visual mood.
        if isExplicitOverride {
            switch archetype {
            case .galleryTriptychPlate: return .coolMistGallery
            case .cinemaDarkroom: return .deepIndigoDarkroom
            case .editorialZineDeck: return .warmRicePaper
            case .rhythmicMosaic: return .celadonWashi
            case .chapteredStory: return .warmWalnutDarkroom
            case .polaroidScrapbook: return .creamPolaroidStock
            case .monoGalleryPress: return .archivalNewsprint
            }
        }

        let dominantHue = extractRepresentativeHSL(from: paletteHexes)

        switch archetype {
        case .cinemaDarkroom:
            let hasCoolNight = frames.contains { frame in
                frame.dominantPalette.contains { hex in
                    if let hsl = hexToHSL(hex) {
                        return hsl.h >= 180 && hsl.h <= 255 && hsl.s >= 0.12
                    }
                    return false
                }
            }
            if hasCoolNight || nightRatio >= 0.25 {
                return .deepIndigoDarkroom
            }
            return .warmWalnutDarkroom

        case .galleryTriptychPlate:
            let hasCoolArch = frames.contains { frame in
                frame.semanticTags.contains(where: { $0.contains("concrete") || $0.contains("sky") || $0.contains("architecture") })
            }
            if hasCoolArch || highKeyRatio >= 0.45 {
                return .coolMistGallery
            }
            if let hsl = dominantHue, hsl.h >= 175 && hsl.h <= 255 {
                return .coolMistGallery
            }
            if let hsl = dominantHue, hsl.h >= 75 && hsl.h <= 165 && hsl.s >= 0.14 {
                return .celadonWashi
            }
            return .warmRicePaper

        case .polaroidScrapbook:
            return .creamPolaroidStock

        case .monoGalleryPress:
            return .archivalNewsprint

        case .chapteredStory:
            if nightRatio >= 0.35 {
                return .warmWalnutDarkroom
            }
            return .warmRicePaper

        case .rhythmicMosaic:
            if nightRatio >= 0.50 {
                return .deepIndigoDarkroom
            }
            if let hsl = dominantHue, hsl.h >= 85 && hsl.h <= 160 && hsl.s >= 0.16 {
                return .celadonWashi
            }
            return .warmRicePaper

        case .editorialZineDeck:
            if nightRatio >= 0.50 {
                return .deepIndigoDarkroom
            }
            if let hsl = dominantHue {
                if hsl.h >= 85 && hsl.h <= 160 && hsl.s >= 0.18 && frames.allSatisfy({ $0.sceneCategory != .goldenHour }) {
                    return .celadonWashi
                }
                if hsl.h >= 195 && hsl.h <= 245 && hsl.s >= 0.18 && highKeyRatio >= 0.50 {
                    return .coolMistGallery
                }
            }
            return .warmRicePaper
        }
    }

    private static func buildShuffleVariants(
        detected: AdaptivePresentationArchetype,
        active: AdaptivePresentationArchetype,
        count: Int
    ) -> [AdaptivePresentationArchetype] {
        _ = count
        // Ordered to maximize consecutive visual contrast (paper tone, light/dark, framing, typography)
        // within ANY single publishMode — never proxying format changes!
        let contrastRing: [AdaptivePresentationArchetype] = [
            .editorialZineDeck,     // warm rice paper + classic serif editorial
            .cinemaDarkroom,        // deep indigo darkroom + amber monospace
            .polaroidScrapbook,     // cream archival Polaroid mat + vermilion stamp
            .monoGalleryPress,      // archival newsprint + double hairline press rules
            .rhythmicMosaic,        // celadon washi + moss ink journal
            .chapteredStory,        // warm walnut darkroom + toasted gold
            .galleryTriptychPlate,  // cool mist gallery + slate minimalism
        ]

        var variants: [AdaptivePresentationArchetype] = [detected]
        for candidate in contrastRing where !variants.contains(candidate) {
            variants.append(candidate)
        }
        if !variants.contains(active) {
            variants.insert(active, at: 0)
        }
        return variants
    }

    private static func buildBadgeCopy(
        archetype: AdaptivePresentationArchetype,
        count: Int,
        chaptersCount: Int
    ) -> (String, String) {
        switch archetype {
        case .galleryTriptychPlate:
            if (2...4).contains(count) {
                return ("冷雾画廊 · 高留白展板", "冷雾白纸与细线装裱")
            }
            return ("冷雾画廊 · 极简白墙", "高留白冷调展陈")
        case .cinemaDarkroom:
            return ("夜色电影 · 深靛暗房", "宽银幕与琥珀时间码")
        case .editorialZineDeck:
            return ("暖纸画刊 · 经典衬线", "温润米纸杂志节奏")
        case .rhythmicMosaic:
            return ("清雅手账 · 青瓷和纸", "松弛留白与柔和绿墨")
        case .chapteredStory:
            if chaptersCount >= 2 {
                return ("胡桃暗房 · \(chaptersCount) 段光影", "暖木深底与鎏金字阶")
            }
            return ("胡桃暗房 · 暖木深底", "沉静暗调与鎏金点缀")
        case .polaroidScrapbook:
            return ("拍立得手贴 · 厚底相纸", "奶油卡纸与朱红印章")
        case .monoGalleryPress:
            return ("复古报刊 · 排印细线", "报刊灰纸与双线版头")
        }
    }

    // MARK: - Color & WCAG Contrast Math (Guarantees >= 5.5:1 Contrast)

    public static func wcagContrastRatio(hexA: String, hexB: String) -> Double {
        let l1 = relativeLuminance(hex: hexA)
        let l2 = relativeLuminance(hex: hexB)
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    private static func relativeLuminance(hex: String) -> Double {
        let rgb = hexToRGB(hex)
        func linearize(_ c: Double) -> Double {
            c <= 0.03928 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(rgb.r) + 0.7152 * linearize(rgb.g) + 0.0722 * linearize(rgb.b)
    }

    private static func extractRepresentativeHSL(from hexes: [String]) -> (h: Double, s: Double, l: Double)? {
        for hex in hexes {
            if let hsl = hexToHSL(hex), hsl.l > 0.12 && hsl.l < 0.88 && hsl.s > 0.08 {
                return hsl
            }
        }
        return hexes.first.flatMap(hexToHSL)
    }

    public static func hexToRGB(_ hex: String) -> (r: Double, g: Double, b: Double) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var val: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&val)
        return (
            r: Double((val & 0xFF0000) >> 16) / 255.0,
            g: Double((val & 0x00FF00) >> 8) / 255.0,
            b: Double(val & 0x0000FF) / 255.0
        )
    }

    private static func hexToHSL(_ hex: String) -> (h: Double, s: Double, l: Double)? {
        guard PrivacyFirewall.isValidHexColor(hex) else { return nil }
        let (r, g, b) = hexToRGB(hex)
        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let l = (maxC + minC) * 0.5
        let d = maxC - minC
        if d < 1e-5 {
            return (0, 0, l)
        }
        let s = l > 0.5 ? d / (2.0 - maxC - minC) : d / (maxC + minC)
        var h: Double
        if maxC == r {
            h = (g - b) / d + (g < b ? 6.0 : 0.0)
        } else if maxC == g {
            h = (b - r) / d + 2.0
        } else {
            h = (r - g) / d + 4.0
        }
        h *= 60.0
        return (h, s, l)
    }
}

// MARK: - Single Source of Truth PageSpec (Shared Identically by SwiftUI Preview & DarkroomRenderer Export)

public struct NormalizedRect: Codable, Sendable, Equatable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// Converts normalized coordinates into exact pixel or point CGRect for any 3:4 target canvas size.
    public func resolvedRect(in canvasSize: CGSize) -> CGRect {
        CGRect(
            x: (CGFloat(x) * canvasSize.width).rounded(),
            y: (CGFloat(y) * canvasSize.height).rounded(),
            width: (CGFloat(width) * canvasSize.width).rounded(),
            height: (CGFloat(height) * canvasSize.height).rounded()
        )
    }
}

public enum SlotContentFit: String, Codable, Sendable, Equatable {
    /// Saliency-centered aspect fill (fills slot cleanly with zero empty bars).
    case aspectFillSaliency
    /// Preserves natural wide/tall aspect ratio inside slot without slicing the subject waist.
    case aspectFitNatural
}

public enum TextSlotAlignment: String, Codable, Sendable, Equatable {
    case leading
    case center
    case trailing
}

public enum TextSlotRole: String, Codable, Sendable, Equatable {
    case title
    case subtitle
    case caption
    case issueLabel
    case timecode
}

public struct EditorialPhotoSlotSpec: Sendable, Equatable, Identifiable {
    public var id: String { "\(slotIndex)_\(frame.assetToken)" }
    public let slotIndex: Int
    public let frame: SemanticFrame
    public let normalizedRect: NormalizedRect
    public let contentFit: SlotContentFit

    public init(
        slotIndex: Int,
        frame: SemanticFrame,
        normalizedRect: NormalizedRect,
        contentFit: SlotContentFit = .aspectFillSaliency
    ) {
        self.slotIndex = slotIndex
        self.frame = frame
        self.normalizedRect = normalizedRect
        self.contentFit = contentFit
    }
}

public struct EditorialTextSlotSpec: Sendable, Equatable, Identifiable {
    public var id: String { "\(role.rawValue)_\(text.prefix(12))" }
    public let role: TextSlotRole
    public let text: String
    public let normalizedRect: NormalizedRect
    public let fontSizeAt1200: Double
    public let lineHeightAt1200: Double
    public let trackingAt1200: Double
    public let isSerif: Bool
    public let isMonospaced: Bool
    public let alignment: TextSlotAlignment
    public let usesAccentColor: Bool
    public let usesSecondaryColor: Bool
    public let maxLines: Int

    public init(
        role: TextSlotRole,
        text: String,
        normalizedRect: NormalizedRect,
        fontSizeAt1200: Double,
        lineHeightAt1200: Double,
        trackingAt1200: Double = 0.6,
        isSerif: Bool = false,
        isMonospaced: Bool = false,
        alignment: TextSlotAlignment = .leading,
        usesAccentColor: Bool = false,
        usesSecondaryColor: Bool = false,
        maxLines: Int = 2
    ) {
        self.role = role
        self.text = text
        self.normalizedRect = normalizedRect
        self.fontSizeAt1200 = fontSizeAt1200
        self.lineHeightAt1200 = lineHeightAt1200
        self.trackingAt1200 = trackingAt1200
        self.isSerif = isSerif
        self.isMonospaced = isMonospaced
        self.alignment = alignment
        self.usesAccentColor = usesAccentColor
        self.usesSecondaryColor = usesSecondaryColor
        self.maxLines = maxLines
    }
}

public struct EditorialPaletteBarSpec: Sendable, Equatable {
    public let normalizedRect: NormalizedRect
    public let hexes: [String]

    public init(normalizedRect: NormalizedRect, hexes: [String]) {
        self.normalizedRect = normalizedRect
        self.hexes = hexes
    }
}

/// Unified 3:4 page geometry spec (canonical 1200×1600) consumed identically by
/// SwiftUI `EditorialCarouselView` and `DarkroomRenderer.exportEditorialCarouselBatch`.
public struct EditorialPageSpec: Sendable, Equatable {
    public static let canonicalSize = CGSize(width: 1200, height: 1600)

    public let slideId: String
    public let kind: EditorialCarouselSlide.Kind
    public let paperTheme: AmbientPaperTheme
    public let frameStyle: EditorialFrameStyle
    public let photoSlots: [EditorialPhotoSlotSpec]
    public let textSlots: [EditorialTextSlotSpec]
    public let paletteBar: EditorialPaletteBarSpec?

    public init(
        slideId: String,
        kind: EditorialCarouselSlide.Kind,
        paperTheme: AmbientPaperTheme,
        frameStyle: EditorialFrameStyle = .clean,
        photoSlots: [EditorialPhotoSlotSpec],
        textSlots: [EditorialTextSlotSpec],
        paletteBar: EditorialPaletteBarSpec? = nil
    ) {
        self.slideId = slideId
        self.kind = kind
        self.paperTheme = paperTheme
        self.frameStyle = frameStyle
        self.photoSlots = photoSlots
        self.textSlots = textSlots
        self.paletteBar = paletteBar
    }

    public static func build(
        for slide: EditorialCarouselSlide,
        dna: CollectionStyleDNA
    ) -> EditorialPageSpec {
        let paper = dna.paperTheme
        let style = dna.archetype.frameStyle
        var photos: [EditorialPhotoSlotSpec] = []
        var texts: [EditorialTextSlotSpec] = []
        var paletteBar: EditorialPaletteBarSpec?

        // Polaroid Scrapbook & Archival Newsprint & Celadon Journal & Walnut Darkroom custom 3:4 geometry
        if slide.kind != .triptychPlate && slide.kind != .cinemaWide {
            if style == .polaroidCard, let hero = slide.frames.first {
                // Polaroid thick-chin archival card centered on cream stock
                if slide.frames.count >= 2 {
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 0,
                        frame: slide.frames[0],
                        normalizedRect: NormalizedRect(x: 0.11, y: 0.095, width: 0.78, height: 0.34),
                        contentFit: .aspectFillSaliency
                    ))
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 1,
                        frame: slide.frames[1],
                        normalizedRect: NormalizedRect(x: 0.11, y: 0.455, width: 0.78, height: 0.34),
                        contentFit: .aspectFillSaliency
                    ))
                } else {
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 0,
                        frame: hero,
                        normalizedRect: NormalizedRect(x: 0.11, y: 0.105, width: 0.78, height: 0.61),
                        contentFit: .aspectFillSaliency
                    ))
                }

                texts.append(EditorialTextSlotSpec(
                    role: .title,
                    text: slide.title,
                    normalizedRect: NormalizedRect(x: 0.11, y: 0.822, width: 0.56, height: 0.055),
                    fontSizeAt1200: 44,
                    lineHeightAt1200: 54,
                    trackingAt1200: 0.8,
                    isSerif: true,
                    alignment: .leading,
                    maxLines: 1
                ))

                let stampText = slide.subtitle ?? slide.issueLabel
                if !stampText.isEmpty {
                    texts.append(EditorialTextSlotSpec(
                        role: .timecode,
                        text: stampText,
                        normalizedRect: NormalizedRect(x: 0.68, y: 0.832, width: 0.21, height: 0.036),
                        fontSizeAt1200: 22,
                        lineHeightAt1200: 30,
                        trackingAt1200: 1.4,
                        isMonospaced: true,
                        alignment: .trailing,
                        usesAccentColor: true,
                        maxLines: 1
                    ))
                }

                if !slide.caption.isEmpty {
                    texts.append(EditorialTextSlotSpec(
                        role: .caption,
                        text: slide.caption,
                        normalizedRect: NormalizedRect(x: 0.11, y: 0.885, width: 0.78, height: 0.055),
                        fontSizeAt1200: 25,
                        lineHeightAt1200: 34,
                        trackingAt1200: 0.5,
                        isMonospaced: true,
                        alignment: .leading,
                        usesSecondaryColor: true,
                        maxLines: 2
                    ))
                }

                return EditorialPageSpec(
                    slideId: slide.id,
                    kind: slide.kind,
                    paperTheme: paper,
                    frameStyle: style,
                    photoSlots: photos,
                    textSlots: texts,
                    paletteBar: nil
                )
            }

            if style == .newsprintRule, let hero = slide.frames.first {
                // Archival newsprint masthead at top + framed plate below + crisp centered footer caption
                texts.append(EditorialTextSlotSpec(
                    role: .issueLabel,
                    text: slide.subtitle ?? slide.issueLabel,
                    normalizedRect: NormalizedRect(x: 0.065, y: 0.045, width: 0.87, height: 0.028),
                    fontSizeAt1200: 22,
                    lineHeightAt1200: 28,
                    trackingAt1200: 2.2,
                    isMonospaced: true,
                    alignment: .center,
                    usesAccentColor: true,
                    maxLines: 1
                ))

                texts.append(EditorialTextSlotSpec(
                    role: .title,
                    text: slide.title,
                    normalizedRect: NormalizedRect(x: 0.065, y: 0.082, width: 0.87, height: 0.075),
                    fontSizeAt1200: 58,
                    lineHeightAt1200: 70,
                    trackingAt1200: 1.4,
                    isSerif: true,
                    alignment: .center,
                    maxLines: 1
                ))

                if slide.frames.count >= 2 {
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 0,
                        frame: slide.frames[0],
                        normalizedRect: NormalizedRect(x: 0.065, y: 0.185, width: 0.425, height: 0.65),
                        contentFit: .aspectFillSaliency
                    ))
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 1,
                        frame: slide.frames[1],
                        normalizedRect: NormalizedRect(x: 0.51, y: 0.185, width: 0.425, height: 0.65),
                        contentFit: .aspectFillSaliency
                    ))
                } else {
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 0,
                        frame: hero,
                        normalizedRect: NormalizedRect(x: 0.065, y: 0.185, width: 0.87, height: 0.65),
                        contentFit: .aspectFillSaliency
                    ))
                }

                if !slide.caption.isEmpty {
                    texts.append(EditorialTextSlotSpec(
                        role: .caption,
                        text: slide.caption,
                        normalizedRect: NormalizedRect(x: 0.085, y: 0.865, width: 0.83, height: 0.075),
                        fontSizeAt1200: 26,
                        lineHeightAt1200: 36,
                        trackingAt1200: 0.6,
                        isSerif: true,
                        alignment: .center,
                        usesSecondaryColor: true,
                        maxLines: 2
                    ))
                }

                return EditorialPageSpec(
                    slideId: slide.id,
                    kind: slide.kind,
                    paperTheme: paper,
                    frameStyle: style,
                    photoSlots: photos,
                    textSlots: texts,
                    paletteBar: nil
                )
            }

            if style == .celadonJournal, let hero = slide.frames.first {
                // Airy centered Japanese washi journal with extra horizontal whitespace and centered quiet title
                if slide.frames.count >= 2 {
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 0,
                        frame: slide.frames[0],
                        normalizedRect: NormalizedRect(x: 0.10, y: 0.08, width: 0.80, height: 0.345),
                        contentFit: .aspectFillSaliency
                    ))
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 1,
                        frame: slide.frames[1],
                        normalizedRect: NormalizedRect(x: 0.10, y: 0.445, width: 0.80, height: 0.345),
                        contentFit: .aspectFillSaliency
                    ))
                } else {
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 0,
                        frame: hero,
                        normalizedRect: NormalizedRect(x: 0.10, y: 0.09, width: 0.80, height: 0.68),
                        contentFit: .aspectFillSaliency
                    ))
                }

                texts.append(EditorialTextSlotSpec(
                    role: .title,
                    text: slide.title,
                    normalizedRect: NormalizedRect(x: 0.10, y: 0.815, width: 0.80, height: 0.056),
                    fontSizeAt1200: 46,
                    lineHeightAt1200: 56,
                    trackingAt1200: 1.6,
                    isSerif: true,
                    alignment: .center,
                    maxLines: 1
                ))

                let sub = slide.caption.isEmpty ? (slide.subtitle ?? slide.issueLabel) : slide.caption
                if !sub.isEmpty {
                    texts.append(EditorialTextSlotSpec(
                        role: .caption,
                        text: sub,
                        normalizedRect: NormalizedRect(x: 0.12, y: 0.878, width: 0.76, height: 0.055),
                        fontSizeAt1200: 24,
                        lineHeightAt1200: 34,
                        trackingAt1200: 0.8,
                        alignment: .center,
                        usesSecondaryColor: true,
                        maxLines: 2
                    ))
                }

                return EditorialPageSpec(
                    slideId: slide.id,
                    kind: slide.kind,
                    paperTheme: paper,
                    frameStyle: style,
                    photoSlots: photos,
                    textSlots: texts,
                    paletteBar: slide.pageIndex == 1
                        ? EditorialPaletteBarSpec(
                            normalizedRect: NormalizedRect(x: 0.38, y: 0.945, width: 0.24, height: 0.009),
                            hexes: Array(slide.paletteHexes.prefix(5))
                        )
                        : nil
                )
            }
        }

        switch slide.kind {
        case .triptychPlate:
            let frames = slide.frames
            if frames.count == 2 {
                let bothPortrait = frames.allSatisfy { $0.orientation == .portrait }
                if bothPortrait {
                    // Side-by-side museum diptych with generous top/bottom mat margin
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 0,
                        frame: frames[0],
                        normalizedRect: NormalizedRect(x: 0.075, y: 0.14, width: 0.41, height: 0.56),
                        contentFit: .aspectFillSaliency
                    ))
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 1,
                        frame: frames[1],
                        normalizedRect: NormalizedRect(x: 0.515, y: 0.14, width: 0.41, height: 0.56),
                        contentFit: .aspectFillSaliency
                    ))
                } else {
                    // Stacked wide diptych preserving natural landscape ratio without waist slicing
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 0,
                        frame: frames[0],
                        normalizedRect: NormalizedRect(x: 0.075, y: 0.075, width: 0.85, height: 0.365),
                        contentFit: .aspectFillSaliency
                    ))
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 1,
                        frame: frames[1],
                        normalizedRect: NormalizedRect(x: 0.075, y: 0.465, width: 0.85, height: 0.365),
                        contentFit: .aspectFillSaliency
                    ))
                }
            } else if frames.count >= 3 {
                // Smart museum triptych: place a landscape frame in the wide top plate so it is never waist-sliced,
                // and pair two portrait/companion plates cleanly below.
                let ordered: [SemanticFrame] = {
                    if let firstLandscapeIdx = frames.firstIndex(where: { $0.orientation == .landscape }),
                       frames.filter({ $0.orientation == .portrait }).count >= 2
                    {
                        var reordered = [frames[firstLandscapeIdx]]
                        for (i, f) in frames.enumerated() where i != firstLandscapeIdx {
                            reordered.append(f)
                        }
                        return reordered
                    }
                    return frames
                }()

                let allLandscape = ordered.prefix(3).allSatisfy { $0.orientation == .landscape }
                if allLandscape {
                    // 3 vertical cinematic strips with clean gallery margin
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 0,
                        frame: ordered[0],
                        normalizedRect: NormalizedRect(x: 0.075, y: 0.06, width: 0.85, height: 0.255),
                        contentFit: .aspectFillSaliency
                    ))
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 1,
                        frame: ordered[1],
                        normalizedRect: NormalizedRect(x: 0.075, y: 0.335, width: 0.85, height: 0.255),
                        contentFit: .aspectFillSaliency
                    ))
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 2,
                        frame: ordered[2],
                        normalizedRect: NormalizedRect(x: 0.075, y: 0.61, width: 0.85, height: 0.255),
                        contentFit: .aspectFillSaliency
                    ))
                } else {
                    // Top wide plate (ratio ~1.48) + bottom twin portrait plates (ratio ~0.88 each)
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 0,
                        frame: ordered[0],
                        normalizedRect: NormalizedRect(x: 0.075, y: 0.06, width: 0.85, height: 0.425),
                        contentFit: .aspectFillSaliency
                    ))
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 1,
                        frame: ordered[1],
                        normalizedRect: NormalizedRect(x: 0.075, y: 0.505, width: 0.412, height: 0.35),
                        contentFit: .aspectFillSaliency
                    ))
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 2,
                        frame: ordered[2],
                        normalizedRect: NormalizedRect(x: 0.513, y: 0.505, width: 0.412, height: 0.35),
                        contentFit: .aspectFillSaliency
                    ))
                }
            } else if let solo = frames.first {
                let isWide = solo.orientation == .landscape
                photos.append(EditorialPhotoSlotSpec(
                    slotIndex: 0,
                    frame: solo,
                    normalizedRect: isWide
                        ? NormalizedRect(x: 0.075, y: 0.16, width: 0.85, height: 0.48)
                        : NormalizedRect(x: 0.075, y: 0.07, width: 0.85, height: 0.74),
                    contentFit: .aspectFillSaliency
                ))
            }

            texts.append(EditorialTextSlotSpec(
                role: .title,
                text: slide.title,
                normalizedRect: NormalizedRect(x: 0.075, y: 0.88, width: 0.58, height: 0.052),
                fontSizeAt1200: 46,
                lineHeightAt1200: 56,
                trackingAt1200: 1.0,
                isSerif: true,
                alignment: .leading,
                maxLines: 1
            ))

            if let sub = slide.subtitle, !sub.isEmpty {
                texts.append(EditorialTextSlotSpec(
                    role: .subtitle,
                    text: sub,
                    normalizedRect: NormalizedRect(x: 0.66, y: 0.892, width: 0.265, height: 0.03),
                    fontSizeAt1200: 24,
                    lineHeightAt1200: 32,
                    trackingAt1200: 1.2,
                    isMonospaced: true,
                    alignment: .trailing,
                    usesSecondaryColor: true,
                    maxLines: 1
                ))
            }

            // Palette bar appears ONCE on the triptych plate
            paletteBar = EditorialPaletteBarSpec(
                normalizedRect: NormalizedRect(x: 0.075, y: 0.942, width: 0.24, height: 0.011),
                hexes: Array(slide.paletteHexes.prefix(5))
            )

        case .cinemaWide:
            if let frame = slide.frames.first {
                let isWide = frame.orientation == .landscape || frame.aspectRatio >= 1.05
                if slide.pageIndex == 1 {
                    // Cinema darkroom cover: widescreen frame floating in deep indigo space
                    let photoRect = isWide
                        ? NormalizedRect(x: 0.055, y: 0.145, width: 0.89, height: 0.46)
                        : NormalizedRect(x: 0.12, y: 0.10, width: 0.76, height: 0.57)
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 0,
                        frame: frame,
                        normalizedRect: photoRect,
                        contentFit: .aspectFillSaliency
                    ))

                    texts.append(EditorialTextSlotSpec(
                        role: .issueLabel,
                        text: slide.subtitle ?? slide.issueLabel,
                        normalizedRect: NormalizedRect(x: 0.075, y: 0.705, width: 0.85, height: 0.032),
                        fontSizeAt1200: 24,
                        lineHeightAt1200: 32,
                        trackingAt1200: 2.2,
                        isMonospaced: true,
                        alignment: .leading,
                        usesAccentColor: true,
                        maxLines: 1
                    ))

                    texts.append(EditorialTextSlotSpec(
                        role: .title,
                        text: slide.title,
                        normalizedRect: NormalizedRect(x: 0.075, y: 0.748, width: 0.85, height: 0.095),
                        fontSizeAt1200: 66,
                        lineHeightAt1200: 82,
                        trackingAt1200: 1.0,
                        isSerif: true,
                        alignment: .leading,
                        maxLines: 2
                    ))

                    if !slide.caption.isEmpty {
                        texts.append(EditorialTextSlotSpec(
                            role: .caption,
                            text: slide.caption,
                            normalizedRect: NormalizedRect(x: 0.075, y: 0.848, width: 0.85, height: 0.058),
                            fontSizeAt1200: 28,
                            lineHeightAt1200: 40,
                            trackingAt1200: 0.4,
                            alignment: .leading,
                            usesSecondaryColor: true,
                            maxLines: 2
                        ))
                    }

                    // Single subtle palette bar on cinema cover only
                    paletteBar = EditorialPaletteBarSpec(
                        normalizedRect: NormalizedRect(x: 0.075, y: 0.936, width: 0.24, height: 0.010),
                        hexes: Array(slide.paletteHexes.prefix(5))
                    )
                } else {
                    // Inner cinema still: wide letterboxed look + quiet subtitle & timecode
                    let photoRect = isWide
                        ? NormalizedRect(x: 0.055, y: 0.20, width: 0.89, height: 0.46)
                        : NormalizedRect(x: 0.13, y: 0.125, width: 0.74, height: 0.59)
                    photos.append(EditorialPhotoSlotSpec(
                        slotIndex: 0,
                        frame: frame,
                        normalizedRect: photoRect,
                        contentFit: .aspectFillSaliency
                    ))

                    let timeLabel = [slide.subtitle, slide.title]
                        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                        .joined(separator: " · ")

                    if !timeLabel.isEmpty {
                        texts.append(EditorialTextSlotSpec(
                            role: .timecode,
                            text: timeLabel,
                            normalizedRect: NormalizedRect(x: 0.08, y: 0.755, width: 0.84, height: 0.032),
                            fontSizeAt1200: 24,
                            lineHeightAt1200: 32,
                            trackingAt1200: 1.8,
                            isMonospaced: true,
                            alignment: .center,
                            usesAccentColor: true,
                            maxLines: 1
                        ))
                    }

                    if !slide.caption.isEmpty {
                        texts.append(EditorialTextSlotSpec(
                            role: .caption,
                            text: slide.caption,
                            normalizedRect: NormalizedRect(x: 0.10, y: 0.802, width: 0.80, height: 0.075),
                            fontSizeAt1200: 30,
                            lineHeightAt1200: 44,
                            trackingAt1200: 0.5,
                            alignment: .center,
                            usesSecondaryColor: false,
                            maxLines: 2
                        ))
                    }
                }
            }

        case .cover:
            if let hero = slide.frames.first {
                let isWide = hero.orientation == .landscape || hero.aspectRatio >= 1.15
                let photoRect = isWide
                    ? NormalizedRect(x: 0.055, y: 0.10, width: 0.89, height: 0.53)
                    : NormalizedRect(x: 0.055, y: 0.045, width: 0.89, height: 0.705)
                photos.append(EditorialPhotoSlotSpec(
                    slotIndex: 0,
                    frame: hero,
                    normalizedRect: photoRect,
                    contentFit: .aspectFillSaliency
                ))
            }

            texts.append(EditorialTextSlotSpec(
                role: .issueLabel,
                text: slide.issueLabel,
                normalizedRect: NormalizedRect(x: 0.055, y: 0.78, width: 0.89, height: 0.028),
                fontSizeAt1200: 24,
                lineHeightAt1200: 32,
                trackingAt1200: 1.4,
                isMonospaced: true,
                alignment: .leading,
                usesSecondaryColor: true,
                maxLines: 1
            ))

            texts.append(EditorialTextSlotSpec(
                role: .title,
                text: slide.title,
                normalizedRect: NormalizedRect(x: 0.055, y: 0.818, width: 0.89, height: 0.088),
                fontSizeAt1200: 62,
                lineHeightAt1200: 78,
                trackingAt1200: 0.8,
                isSerif: true,
                alignment: .leading,
                maxLines: 2
            ))

            // Color ribbon appears ONLY once on the cover slide (never duplicated on every page)
            paletteBar = EditorialPaletteBarSpec(
                normalizedRect: NormalizedRect(x: 0.055, y: 0.922, width: 0.24, height: 0.011),
                hexes: Array(slide.paletteHexes.prefix(5))
            )

        case .singlePlate:
            if let frame = slide.frames.first {
                let isWide = frame.orientation == .landscape || frame.aspectRatio >= 1.15
                let photoRect = isWide
                    ? NormalizedRect(x: 0.055, y: 0.155, width: 0.89, height: 0.50)
                    : NormalizedRect(x: 0.055, y: 0.045, width: 0.89, height: 0.76)
                photos.append(EditorialPhotoSlotSpec(
                    slotIndex: 0,
                    frame: frame,
                    normalizedRect: photoRect,
                    contentFit: .aspectFillSaliency
                ))

                let titleY = isWide ? 0.70 : 0.835
                texts.append(EditorialTextSlotSpec(
                    role: .title,
                    text: slide.title,
                    normalizedRect: NormalizedRect(x: 0.055, y: titleY, width: 0.62, height: 0.042),
                    fontSizeAt1200: 40,
                    lineHeightAt1200: 50,
                    trackingAt1200: 0.6,
                    isSerif: true,
                    alignment: .leading,
                    maxLines: 1
                ))

                if let sub = slide.subtitle, !sub.isEmpty {
                    texts.append(EditorialTextSlotSpec(
                        role: .subtitle,
                        text: sub,
                        normalizedRect: NormalizedRect(x: 0.68, y: titleY + 0.008, width: 0.265, height: 0.028),
                        fontSizeAt1200: 22,
                        lineHeightAt1200: 30,
                        trackingAt1200: 1.0,
                        isMonospaced: true,
                        alignment: .trailing,
                        usesSecondaryColor: true,
                        maxLines: 1
                    ))
                }

                if !slide.caption.isEmpty {
                    texts.append(EditorialTextSlotSpec(
                        role: .caption,
                        text: slide.caption,
                        normalizedRect: NormalizedRect(x: 0.055, y: titleY + 0.048, width: 0.89, height: 0.07),
                        fontSizeAt1200: 28,
                        lineHeightAt1200: 40,
                        trackingAt1200: 0.4,
                        alignment: .leading,
                        usesSecondaryColor: true,
                        maxLines: 2
                    ))
                }
            }

        case .diptych:
            if slide.frames.count >= 2 {
                // Clean twin landscape-friendly stack with photo taking 79% of card height
                photos.append(EditorialPhotoSlotSpec(
                    slotIndex: 0,
                    frame: slide.frames[0],
                    normalizedRect: NormalizedRect(x: 0.055, y: 0.045, width: 0.89, height: 0.392),
                    contentFit: .aspectFillSaliency
                ))
                photos.append(EditorialPhotoSlotSpec(
                    slotIndex: 1,
                    frame: slide.frames[1],
                    normalizedRect: NormalizedRect(x: 0.055, y: 0.453, width: 0.89, height: 0.392),
                    contentFit: .aspectFillSaliency
                ))
            }

            if !slide.caption.isEmpty {
                texts.append(EditorialTextSlotSpec(
                    role: .caption,
                    text: slide.caption,
                    normalizedRect: NormalizedRect(x: 0.055, y: 0.87, width: 0.68, height: 0.078),
                    fontSizeAt1200: 28,
                    lineHeightAt1200: 40,
                    trackingAt1200: 0.4,
                    alignment: .leading,
                    usesSecondaryColor: false,
                    maxLines: 2
                ))
            }

            if let sub = slide.subtitle, !sub.isEmpty {
                texts.append(EditorialTextSlotSpec(
                    role: .subtitle,
                    text: sub,
                    normalizedRect: NormalizedRect(x: 0.74, y: 0.878, width: 0.205, height: 0.03),
                    fontSizeAt1200: 21,
                    lineHeightAt1200: 28,
                    trackingAt1200: 1.0,
                    isMonospaced: true,
                    alignment: .trailing,
                    usesSecondaryColor: true,
                    maxLines: 1
                ))
            }
        }

        return EditorialPageSpec(
            slideId: slide.id,
            kind: slide.kind,
            paperTheme: paper,
            frameStyle: style,
            photoSlots: photos,
            textSlots: texts,
            paletteBar: paletteBar
        )
    }
}
