import CoreGraphics
import CryptoKit
import Foundation

// MARK: - Editable Targets & Output Contracts

public enum ArtboardEditableTextTarget: Equatable, Hashable, Sendable {
    case photoNote(assetToken: String)
    case posterTitle
    case footNote
    case colophonDedication
    case colophonAuthor

    public var promptTitle: String {
        switch self {
        case .photoNote: return fzL("artboard.edit.photo_note")
        case .posterTitle: return fzL("artboard.edit.poster_title")
        case .footNote: return fzL("artboard.edit.footnote")
        case .colophonDedication: return fzL("artboard.edit.dedication")
        case .colophonAuthor: return fzL("artboard.edit.author")
        }
    }

    public var placeholder: String {
        switch self {
        case .photoNote: return fzL("artboard.hint.photo_note")
        case .posterTitle: return fzL("artboard.hint.poster_title")
        case .footNote: return fzL("artboard.hint.footnote")
        case .colophonDedication: return fzL("artboard.hint.dedication")
        case .colophonAuthor: return fzL("artboard.hint.author")
        }
    }
}

/// Marks whether an offline multi-page deck page is one half of a seamless cross-spread wide plate.
public enum CrossSpreadPageRole: Equatable, Hashable, Sendable {
    case left(assetToken: String)
    case right(assetToken: String)

    public var assetToken: String {
        switch self {
        case .left(let t), .right(let t): return t
        }
    }
}

public struct RealPhotoArtboardOutput: Sendable {
    public let document: ArtboardDocument
    public let assets: [String: ArtboardAssetMeta]
    public let layoutKind: RealPhotoArtboardLayoutKind
    public let includedTokens: [String]
    public let heroToken: String
    /// Maps `ArtboardPhotoNode.id` -> `assetToken`
    public let photoNodeTokenMap: [String: String]
    /// Maps `ArtboardTextNode.id` -> editable target (`photoNote` / `posterTitle` / `footNote`)
    public let textNodeBindingMap: [String: ArtboardEditableTextTarget]
    /// Whole-page cache identity bound to project, revision, layout, tokens, content hashes, grades & text.
    public let cacheKey: ArtboardRenderCacheKey
    public let usesAuthenticDate: Bool
    public let usedToneName: String
    /// Offline scene routing inferred from `CollectionSceneBrief` + Vision pet/face boxes + real EXIF chapters.
    public let detectedScene: RealPhotoSceneDetection
    /// Honest on-device bind context (authentic EXIF date/time + user title) resolved during R1-R4 solving.
    public let bindContext: ArtboardBindContext
    /// True when hydrated from a streamed `foliozero.artboard.v1` director document.
    public let isDirectorCurated: Bool
    /// Three distinct, zero-hallucination factual title candidates grounded in EXIF/OCR/palette/subject cues.
    public let suggestedTitles: [String]
    /// Non-nil when this page is the left or right half of a seamless cross-spread wide photo in a multi-page deck.
    public let crossSpreadRole: CrossSpreadPageRole?

    public init(
        document: ArtboardDocument,
        assets: [String: ArtboardAssetMeta],
        layoutKind: RealPhotoArtboardLayoutKind,
        includedTokens: [String],
        heroToken: String,
        photoNodeTokenMap: [String: String],
        textNodeBindingMap: [String: ArtboardEditableTextTarget],
        cacheKey: ArtboardRenderCacheKey,
        usesAuthenticDate: Bool,
        usedToneName: String,
        detectedScene: RealPhotoSceneDetection,
        bindContext: ArtboardBindContext,
        isDirectorCurated: Bool,
        suggestedTitles: [String] = [],
        crossSpreadRole: CrossSpreadPageRole? = nil
    ) {
        self.document = document
        self.assets = assets
        self.layoutKind = layoutKind
        self.includedTokens = includedTokens
        self.heroToken = heroToken
        self.photoNodeTokenMap = photoNodeTokenMap
        self.textNodeBindingMap = textNodeBindingMap
        self.cacheKey = cacheKey
        self.usesAuthenticDate = usesAuthenticDate
        self.usedToneName = usedToneName
        self.detectedScene = detectedScene
        self.bindContext = bindContext
        self.isDirectorCurated = isDirectorCurated
        self.suggestedTitles = suggestedTitles
        self.crossSpreadRole = crossSpreadRole
    }
}

/// Pure on-device offline dynamic editorial artboard engine for user real photos.
/// Zero hardcoded demo stories, zero fabricated dates/places, zero machine jargon or cheap programmer decor.
/// Powered by single-photo Pre-LUT rescue, Hero-anchored cross-frame harmonization, unified film stock LUT,
/// aspect-aware proportional slot matching, Vision 2.5D depth matte, and zero-hallucination factual 3-candidate titles.
public enum RealPhotoArtboardEngine {
    public static let canvasWidth: Double = 1200
    public static let canvasHeight: Double = 1600

    public struct GroupFilmStock: Sendable, Equatable {
        public let lut: ArtboardFilmLUT
        public let intensity: Double
        public let agxRollOff: Double
        public let proMistBloom: Double
        public let halation: Double
        public let halationThreshold: Double
        public let vignette: Double
        public let grain: Double

        public init(
            lut: ArtboardFilmLUT,
            intensity: Double,
            agxRollOff: Double,
            proMistBloom: Double = 0.22,
            halation: Double,
            halationThreshold: Double = 0.78,
            vignette: Double,
            grain: Double
        ) {
            self.lut = lut
            self.intensity = intensity
            self.agxRollOff = agxRollOff
            self.proMistBloom = proMistBloom
            self.halation = halation
            self.halationThreshold = halationThreshold
            self.vignette = vignette
            self.grain = grain
        }
    }

    // MARK: - Scene-Adaptive Hero-First Routing via CollectionSceneBrief

    /// Strictly domestic pet taxonomy tokens (excludes generic "animal" so mounted horses/birds in travel crowds never trigger petJournal).
    private static let petTaxonomyTokens: Set<String> = [
        "dog", "puppy", "canine", "hound", "terrier", "retriever", "corgi", "poodle",
        "husky", "shiba", "beagle", "bulldog", "collie", "dachshund", "pug", "spaniel",
        "cat", "kitten", "feline", "tabby", "siamese", "persian_cat",
        "rabbit", "bunny", "hamster", "guinea_pig",
    ]

    private static let diningTaxonomyTokens: Set<String> = [
        "food", "meal", "dish", "cuisine", "dining", "dining_room", "restaurant",
        "cafe", "coffee", "espresso", "latte", "cappuccino", "tea", "matcha",
        "bakery", "dessert", "cake", "pastry", "bread", "croissant", "cookie", "ice_cream",
        "noodle", "ramen", "soup", "hotpot", "hot_pot", "barbecue", "grill", "steak",
        "meat", "seafood", "sushi", "sashimi", "pizza", "burger", "sandwich", "pasta",
        "salad", "fruit", "drink", "beverage", "cocktail", "wine", "beer", "bar",
        "tableware", "plate", "bowl", "cup", "mug", "chopsticks", "cutlery", "brunch", "dinner",
    ]

    private static let outingTaxonomyTokens: Set<String> = [
        "architecture", "building", "skyscraper", "tower", "bridge", "street", "alley", "road",
        "temple", "shrine", "torii", "church", "cathedral", "palace", "castle", "pagoda",
        "museum", "gallery", "exhibition", "sculpture", "statue", "monument", "landmark",
        "park", "garden", "tree", "forest", "woods", "bamboo", "flower", "blossom",
        "mountain", "hill", "cliff", "valley", "lake", "river", "waterfall", "pond",
        "sea", "ocean", "beach", "coast", "harbor", "island", "camping", "tent", "trail",
        "train", "tram", "station", "airport", "bicycle", "plaza", "courtyard", "facade",
    ]

    private static let diningOCRCues: [String] = [
        "menu", "cafe", "coffee", "espresso", "tea", "bakery", "bistro", "bar", "izakaya", "ramen",
        "餐", "食", "锅", "面", "茶", "咖", "酒", "料理", "烧烤", "甜品", "冰", "堂食",
    ]

    private static let outingOCRCues: [String] = [
        "station", "museum", "gallery", "park", "gate", "exit", "platform", "ticket", "hall",
        "站", "馆", "园", "路", "街", "巷", "门", "展", "寺", "社", "桥", "岛", "山",
    ]

    public static func detectScene(from snapshot: FolioSnapshot) -> RealPhotoSceneDetection {
        detectScene(frames: snapshot.eligibleFrames, localMetadata: snapshot.frameLocalMetadata)
    }

    /// Hero-first, zero-overfitting scene routing with content-driven layout diversity to prevent consecutive collisions.
    public static func detectScene(
        frames: [SemanticFrame],
        localMetadata: [String: FrameLocalMetadata]
    ) -> RealPhotoSceneDetection {
        let eligible = frames.filter { !$0.isCulled }
        let target = eligible.isEmpty ? frames : eligible
        guard !target.isEmpty else { return .generalFallback }

        let hero = MomentsGridPlanner.selectAutoCover(from: target, localMetadata: localMetadata) ?? target[0]
        let brief = OnDevicePhotoAnalyzer.buildCollectionSceneBrief(
            frames: target,
            metadataByToken: localMetadata
        )
        let chapters = OnDevicePhotoAnalyzer.buildRealTimeChapters(
            frames: target,
            metadataByToken: localMetadata
        )

        var petScore = 0.0
        var diningScore = 0.0
        var outingScore = 0.0

        var petSignals: [String] = []
        var diningSignals: [String] = []
        var outingSignals: [String] = []

        // 1. Vision domestic pet bounding boxes (blocked when image is a human crowd with incidental animals like mounted horses)
        let isCrowdSet = (brief.maxPeopleBucket == .crowd)
        let petFrameCount = target.filter { frame in
            (localMetadata[frame.assetToken]?.detectedFaceBoxes ?? []).contains { $0.kind == .pet }
        }.count
        let heroHasPetBox = (localMetadata[hero.assetToken]?.detectedFaceBoxes ?? []).contains { $0.kind == .pet }
        if petFrameCount > 0 && !isCrowdSet && (heroHasPetBox || petFrameCount * 2 >= target.count) {
            petScore += 1.45 + Double(min(3, petFrameCount - 1)) * 0.35
            petSignals.append("pet_box:\(petFrameCount)")
        }

        // 2. Aggregated 1,303-class Vision taxonomy labels (Hero labels get 1.35x priority weight)
        let heroTagSet = Set(
            hero.semanticTags.map { $0.lowercased() }
            + (localMetadata[hero.assetToken]?.classifiedTags ?? []).map { $0.identifier.lowercased() }
        )
        for tag in brief.topAggregatedLabels {
            let id = tag.identifier.lowercased()
            let parts = Set(id.split(separator: "_").map(String.init) + [id])
            let conf = max(0.15, min(1.0, tag.confidence))
            let heroWeight = heroTagSet.contains(id) ? 1.35 : 1.0

            if !isCrowdSet && !parts.isDisjoint(with: petTaxonomyTokens) {
                petScore += conf * 1.35 * heroWeight
                if petSignals.count < 4 { petSignals.append(id) }
            }
            if !parts.isDisjoint(with: diningTaxonomyTokens) {
                diningScore += conf * 1.30 * heroWeight
                if diningSignals.count < 4 { diningSignals.append(id) }
            }
            if !parts.isDisjoint(with: outingTaxonomyTokens) {
                outingScore += conf * 1.12 * heroWeight
                if outingSignals.count < 4 { outingSignals.append(id) }
            }
        }

        // 3. Sanitized ambient signage / menu OCR cues
        for kw in brief.ocrKeywords {
            let lower = kw.lowercased()
            if diningOCRCues.contains(where: { lower.contains($0) }) {
                diningScore += 0.44
                if diningSignals.count < 4 { diningSignals.append("ocr:\(kw)") }
            }
            if outingOCRCues.contains(where: { lower.contains($0) }) {
                outingScore += 0.38
                if outingSignals.count < 4 { outingSignals.append("ocr:\(kw)") }
            }
        }

        let indoorCount = target.filter { $0.sceneCategory == .indoor }.count
        if diningScore >= 0.45 && indoorCount * 2 >= target.count {
            diningScore += 0.22
        }
        if chapters.count >= 2 {
            outingScore += 0.34 + Double(min(2, chapters.count - 2)) * 0.20
            outingSignals.append("chapters:\(chapters.count)")
        }

        let portraitFrames = target.filter { $0.containsPortrait == true || $0.sceneCategory == .portrait }.count
        let heroIsPortrait = (hero.containsPortrait == true || hero.sceneCategory == .portrait)
        let heroChroma = dominantChromaScore(from: hero.dominantPalette)
        let heroHasVividColorField = (heroChroma >= 0.24)

        // Single photo rule: clean editorial routing (zero novelty receipt/ticket/pet templates)
        if target.count == 1 {
            if isGenuinelyNightLightFrame(hero) {
                return RealPhotoSceneDetection(
                    kind: .outing,
                    recommendedLayout: .cinemaSequence,
                    badgeText: "夜色宽幅 · 已选「银盐宽幅」",
                    matchedSignals: ["single_night_cinema"],
                    confidence: 0.90
                )
            }
            if hero.aspectRatio <= 1.08 || heroIsPortrait || hero.supportsPersonMatte == true {
                return RealPhotoSceneDetection(
                    kind: heroIsPortrait ? .portrait : .general,
                    recommendedLayout: .coverBleed,
                    badgeText: "单幅封面 · 已选「满幅封面」",
                    matchedSignals: ["single_bleed"],
                    confidence: 0.90
                )
            }
            let singleWideLayout: RealPhotoArtboardLayoutKind = (hero.toneProfile?.keyMood == .lowKey) ? .atmosphericPlate : .magazinePage
            return RealPhotoSceneDetection(
                kind: .general,
                recommendedLayout: singleWideLayout,
                badgeText: singleWideLayout == .atmosphericPlate ? "暗房雾面 · 已选「暗房黑刊」" : "暖棉留白 · 已选「素棉日刊」",
                matchedSignals: [singleWideLayout == .atmosphericPlate ? "single_darkroom_matte" : "single_cotton_book"],
                confidence: 0.88
            )
        }

        // Visual signals across multi-photo collections (100% content-driven, zero filename/ID special cases)
        let nightFrameCount = target.filter { isGenuinelyNightLightFrame($0) }.count
        let duskOrLowKeyCount = target.filter {
            isGenuinelyNightLightFrame($0) || $0.sceneCategory == .goldenHour || $0.toneProfile?.keyMood == .lowKey
        }.count
        let wideFrameCount = target.filter { $0.aspectRatio >= 1.20 }.count
        let allLandscape = target.allSatisfy { $0.aspectRatio >= 1.15 }
        let aspectMin = target.map(\.aspectRatio).min() ?? 1.0
        let aspectMax = target.map(\.aspectRatio).max() ?? 1.0
        let aspectSpread = aspectMax - aspectMin
        let avgAspect = target.map(\.aspectRatio).reduce(0, +) / Double(target.count)

        let styleFingerprint = computeVisualStyleFingerprint(frames: target, hero: hero)

        let allTagTokens = Set(target.flatMap { $0.semanticTags.map { $0.lowercased() } } + brief.topAggregatedLabels.map { $0.identifier.lowercased() })
        let savoryMealTokens: Set<String> = [
            "cuisine", "meal", "dish", "soup", "hotpot", "hot_pot", "pot_cooking",
            "cookware", "noodle", "ramen", "meat", "seafood", "barbecue", "grill", "steak", "pizza", "burger",
        ]
        let cafeBeverageTokens: Set<String> = [
            "coffee", "espresso", "latte", "cappuccino", "tea", "matcha", "drink", "liquid",
            "straw_drinking", "cup", "mug", "cafe", "dessert", "bakery", "pastry", "croissant",
        ]

        // Detect homogeneous subject series suitable for Paradigm D: Typology Grid (咖啡杯 / 美食 / 展品 / 建筑立面 / 均衡多图)
        let isHomogeneousTypology: Bool = {
            guard target.count >= 2 else { return false }
            let coreTags = ["coffee", "cup", "mug", "latte", "espresso", "tea", "dessert", "cake", "dish", "meal", "food", "plate", "bowl", "facade", "architecture", "exhibition", "museum", "sculpture", "flower", "dog", "cat"]
            for tag in coreTags {
                let hits = target.filter { f in
                    let fTags = Set(f.semanticTags.map { $0.lowercased() } + (localMetadata[f.assetToken]?.classifiedTags ?? []).filter { $0.confidence >= 0.40 }.map { $0.identifier.lowercased() })
                    return fTags.contains { $0 == tag || $0.contains(tag) }
                }.count
                if hits >= 2 && hits * 2 >= target.count {
                    return true
                }
            }
            return false
        }()

        // Paradigm E · Cinema Sequence: true night/concert mood OR wide-hero dusk/landscape cinema sequence
        if (nightFrameCount >= 2 && nightFrameCount * 2 >= target.count)
            || (hero.sceneCategory == .nightScene && nightFrameCount >= 2)
        {
            return RealPhotoSceneDetection(
                kind: .outing,
                recommendedLayout: .cinemaSequence,
                badgeText: "已识别夜色影调 · 已选「电影分镜」",
                matchedSignals: ["night_cinema:\(nightFrameCount)"],
                confidence: 0.92
            )
        }
        if duskOrLowKeyCount >= 2 && duskOrLowKeyCount * 2 >= target.count && hero.aspectRatio >= 1.08 && avgAspect >= 1.10 {
            return RealPhotoSceneDetection(
                kind: .outing,
                recommendedLayout: .cinemaSequence,
                badgeText: "已识别暮色宽幅 · 已选「电影分镜」",
                matchedSignals: ["dusk_cinema:\(duskOrLowKeyCount)"],
                confidence: 0.88
            )
        }

        let bestSpecialized = max(petScore, diningScore, outingScore)
        let activationThreshold = 0.58

        // Hero portrait priority (avoid letting companion frames hijack a clear individual portrait hero)
        if heroIsPortrait && !isCrowdSet && petScore < 1.1 && diningScore < 1.1 {
            if heroHasVividColorField && (styleFingerprint % 2 == 0) {
                return RealPhotoSceneDetection(
                    kind: .portrait,
                    recommendedLayout: .colorField,
                    badgeText: "已识别人像主色场 · 已选「色场对撞」",
                    matchedSignals: ["hero_portrait_color_field"],
                    confidence: 0.86
                )
            }
            if hero.aspectRatio <= 1.05 || hero.supportsPersonMatte == true {
                return RealPhotoSceneDetection(
                    kind: .portrait,
                    recommendedLayout: .coverBleed,
                    badgeText: "已识别人像主视觉 · 已选「满版封面」",
                    matchedSignals: ["hero_portrait"],
                    confidence: 0.84
                )
            }
            return RealPhotoSceneDetection(
                kind: .portrait,
                recommendedLayout: .magazinePage,
                badgeText: "已识别人像画面 · 已选「美术馆白墙」",
                matchedSignals: ["hero_portrait"],
                confidence: 0.78
            )
        }

        if bestSpecialized >= activationThreshold {
            if petScore >= diningScore && petScore >= outingScore {
                let conf = min(0.99, petScore / 1.8)
                return RealPhotoSceneDetection(
                    kind: .pet,
                    recommendedLayout: .magazinePage,
                    badgeText: "已识别日常主体 · 已选「素棉书页」",
                    matchedSignals: petSignals,
                    confidence: conf
                )
            }

            if diningScore >= petScore && diningScore >= outingScore {
                let conf = min(0.99, diningScore / 1.6)
                // Pure cafe / coffee / dessert series -> Typology Specimen or Warm Cotton Book
                if allTagTokens.isDisjoint(with: savoryMealTokens) && !allTagTokens.isDisjoint(with: cafeBeverageTokens) {
                    let layout: RealPhotoArtboardLayoutKind = (target.count >= 4 || isHomogeneousTypology)
                        ? .typologyGrid
                        : .magazinePage
                    return RealPhotoSceneDetection(
                        kind: .dining,
                        recommendedLayout: layout,
                        badgeText: "已识别静物器物 · 已选「\(layout.displayTitle)」",
                        matchedSignals: diningSignals,
                        confidence: conf
                    )
                }
                let chosen: RealPhotoArtboardLayoutKind = (target.count >= 4) ? .typologyGrid : .magazinePage
                return RealPhotoSceneDetection(
                    kind: .dining,
                    recommendedLayout: chosen,
                    badgeText: "已识别餐桌影像 · 已选「\(chosen.displayTitle)」",
                    matchedSignals: diningSignals,
                    confidence: conf
                )
            }

            // Outing / travel: >=3 distinct EXIF time chapters -> chronological storyboard (.fromStart)
            let conf = min(0.99, outingScore / 1.6)
            if chapters.count >= 3 && target.count >= 3 {
                return RealPhotoSceneDetection(
                    kind: .outing,
                    recommendedLayout: .fromStart,
                    badgeText: "已识别多时段行程 · 已选「序幕长卷」",
                    matchedSignals: outingSignals,
                    confidence: conf
                )
            }

            if allLandscape && wideFrameCount >= 2 {
                let chosen: RealPhotoArtboardLayoutKind = duskOrLowKeyCount >= 1 ? .cinemaSequence : .magazinePage
                return RealPhotoSceneDetection(
                    kind: .outing,
                    recommendedLayout: chosen,
                    badgeText: "已识别宽幅风景 · 已选「\(chosen.displayTitle)」",
                    matchedSignals: outingSignals,
                    confidence: conf
                )
            }
            if isHomogeneousTypology || (target.count >= 4 && aspectSpread <= 0.55) {
                return RealPhotoSceneDetection(
                    kind: .outing,
                    recommendedLayout: .typologyGrid,
                    badgeText: "已按这组画面配好「等距方阵」",
                    matchedSignals: outingSignals + ["typology"],
                    confidence: conf
                )
            }
            let chosen: RealPhotoArtboardLayoutKind = heroHasVividColorField ? .colorField : .magazinePage
            return RealPhotoSceneDetection(
                kind: .outing,
                recommendedLayout: chosen,
                badgeText: "已识别漫游实拍 · 已选「\(chosen.displayTitle)」",
                matchedSignals: outingSignals,
                confidence: conf
            )
        }

        // General / Portrait / Group fallback across the 5 flagship paradigms + Atmospheric Plate
        if isCrowdSet || brief.maxPeopleBucket == .smallGroup {
            let groupPool: [RealPhotoArtboardLayoutKind] = [.atmosphericPlate, .colorField, .typologyGrid, .magazinePage]
            let chosen = groupPool[styleFingerprint % groupPool.count]
            return RealPhotoSceneDetection(
                kind: .portrait,
                recommendedLayout: chosen,
                badgeText: "已识别同行画面 · 已选「\(chosen.displayTitle)」",
                matchedSignals: ["people:\(brief.maxPeopleBucket.rawValue)"],
                confidence: 0.72
            )
        }
        if portraitFrames * 2 >= target.count && portraitFrames > 0 {
            if hero.aspectRatio <= 0.90 {
                let layout: RealPhotoArtboardLayoutKind = (heroHasVividColorField && styleFingerprint % 2 == 1) ? .colorField : .coverBleed
                return RealPhotoSceneDetection(
                    kind: .portrait,
                    recommendedLayout: layout,
                    badgeText: "已识别竖幅人像 · 已选「\(layout.displayTitle)」",
                    matchedSignals: ["portrait:\(portraitFrames)"],
                    confidence: 0.78
                )
            }
            let portraitWideLayout: RealPhotoArtboardLayoutKind = (styleFingerprint % 2 == 0) ? .atmosphericPlate : .magazinePage
            return RealPhotoSceneDetection(
                kind: .portrait,
                recommendedLayout: portraitWideLayout,
                badgeText: "已识别人像画面 · 已选「\(portraitWideLayout.displayTitle)」",
                matchedSignals: ["portrait:\(portraitFrames)"],
                confidence: 0.74
            )
        }
        if target.count >= 4 && aspectSpread <= 0.60 {
            let quadPool: [RealPhotoArtboardLayoutKind] = [.atmosphericPlate, .typologyGrid, .colorField, .cinemaSequence]
            let chosen = quadPool[styleFingerprint % quadPool.count]
            return RealPhotoSceneDetection(
                kind: .general,
                recommendedLayout: chosen,
                badgeText: "已按画面节奏配好「\(chosen.displayTitle)」",
                matchedSignals: ["balanced_multi"],
                confidence: 0.70
            )
        }

        let generalPool: [RealPhotoArtboardLayoutKind] = hero.aspectRatio <= 0.88
            ? [.coverBleed, .atmosphericPlate, .colorField, .magazinePage]
            : [.atmosphericPlate, .colorField, .cinemaSequence, .magazinePage, .typologyGrid]
        let chosen = generalPool[styleFingerprint % generalPool.count]
        return RealPhotoSceneDetection(
            kind: .general,
            recommendedLayout: chosen,
            badgeText: nil,
            matchedSignals: ["general"],
            confidence: 0.62
        )
    }

    /// Computes maximum perceptual chromaticity (0...1) among the hero's dominant palette swatches.
    static func dominantChromaScore(from palette: [String]) -> Double {
        var best = 0.0
        for hex in palette.prefix(3) {
            guard let c = ArtboardColor.parse(hex) else { continue }
            let lum = (max(c.r, c.g, c.b) + min(c.r, c.g, c.b)) * 0.5
            guard lum >= 0.08 && lum <= 0.88 else { continue }
            let chroma = max(c.r, c.g, c.b) - min(c.r, c.g, c.b)
            if chroma > best { best = chroma }
        }
        return best
    }

    /// Deterministic hash derived purely from real visual signals (aspect ratios, palette hexes, tone mood, count).
    static func computeVisualStyleFingerprint(frames: [SemanticFrame], hero: SemanticFrame) -> Int {
        var parts: [String] = [
            "n=\(frames.count)",
            String(format: "hr=%.2f", hero.aspectRatio),
            hero.dominantPalette.first ?? "#808080",
            hero.toneProfile?.keyMood.rawValue ?? "bal",
        ]
        for f in frames.prefix(4) {
            parts.append(String(format: "%.2f:%@:%@", f.aspectRatio, f.dominantPalette.first ?? "", f.sceneCategory.rawValue))
        }
        let digest = SHA256.hash(data: Data(parts.joined(separator: "|").utf8))
        let bytes = Array(digest)
        let val = (Int(bytes[0]) << 8) | Int(bytes[1])
        return abs(val)
    }

    // MARK: - Selection Helpers

    /// Picks 1...4 photos for the primary artboard poster.
    /// Preserves user-pinned hero and prioritizes higher-resolution photos for Hero when unpinned.
    public static func selectPosterFrames(
        from snapshot: FolioSnapshot,
        draft: RealPhotoArtboardDraft
    ) -> (frames: [SemanticFrame], heroToken: String) {
        let eligible = snapshot.eligibleFrames
        guard !eligible.isEmpty else { return ([], "") }
        let byToken = Dictionary(uniqueKeysWithValues: eligible.map { ($0.assetToken, $0) })

        let heroToken: String = {
            if let pinned = snapshot.userLockedCoverToken, byToken[pinned] != nil {
                return pinned
            }
            if let cover = snapshot.coverAssetToken, byToken[cover] != nil {
                return cover
            }
            return MomentsGridPlanner.selectAutoCover(
                from: eligible,
                localMetadata: snapshot.frameLocalMetadata
            )?.assetToken ?? eligible[0].assetToken
        }()

        var chosen: [SemanticFrame] = []
        var seen = Set<String>()

        if !draft.selectedTokens.isEmpty {
            for token in draft.selectedTokens where chosen.count < 4 {
                if let frame = byToken[token], seen.insert(token).inserted {
                    chosen.append(frame)
                }
            }
            if !seen.contains(heroToken), let heroFrame = byToken[heroToken] {
                if chosen.count >= 4 {
                    chosen[chosen.count - 1] = heroFrame
                } else {
                    chosen.insert(heroFrame, at: 0)
                }
                seen.insert(heroToken)
            }
            if eligible.count <= 4 {
                for frame in eligible where chosen.count < 4 && seen.insert(frame.assetToken).inserted {
                    chosen.append(frame)
                }
            }
        } else if eligible.count <= 4 {
            chosen = eligible
        } else {
            if let heroFrame = byToken[heroToken] {
                chosen.append(heroFrame)
                seen.insert(heroToken)
            }
            let rankedOthers = eligible
                .filter { !seen.contains($0.assetToken) }
                .sorted { a, b in
                    candidateVisualScore(a, meta: snapshot.frameLocalMetadata[a.assetToken])
                        > candidateVisualScore(b, meta: snapshot.frameLocalMetadata[b.assetToken])
                }
            var usedClusters = Set(chosen.map(\.clusterId))
            for frame in rankedOthers where chosen.count < 4 {
                if usedClusters.insert(frame.clusterId).inserted {
                    chosen.append(frame)
                    seen.insert(frame.assetToken)
                }
            }
            for frame in rankedOthers where chosen.count < 4 && seen.insert(frame.assetToken).inserted {
                chosen.append(frame)
            }
            let orderIndex = Dictionary(uniqueKeysWithValues: eligible.enumerated().map { ($0.element.assetToken, $0.offset) })
            chosen.sort { (orderIndex[$0.assetToken] ?? 0) < (orderIndex[$1.assetToken] ?? 0) }
        }

        return (chosen, heroToken)
    }

    static func candidateVisualScore(_ frame: SemanticFrame, meta: FrameLocalMetadata?) -> Double {
        var score = frame.aestheticsScore * 0.55 + frame.sharpnessScore * 0.35
        if frame.containsPortrait == true && meta?.eyesOpenDetected != false {
            score += 0.14
        }
        if let q = meta?.faceCaptureQuality {
            score += q * 0.10
        }
        if (meta?.detectedFaceBoxes ?? []).contains(where: { $0.kind == .pet }) {
            score += 0.12
        }
        return score
    }

    // MARK: - Zero-Hallucination 100% Fact-Driven Editorial Title Engine (3 Distinct Angles)

    /// Extracts a verified, clean 2–8 char signage/landmark OCR phrase (e.g. "誠品書店", "PATTAYA", "COMPASS"),
    /// strictly rejecting mixed-case OCR noise (like "Iilxl" / "rJmnoii"), paragraphs, pure numbers, watermarks, and UI chrome.
    public static func extractCleanOCRSignage(
        from frames: [SemanticFrame],
        heroFrame: SemanticFrame
    ) -> String? {
        let bannedCJK: Set<String> = [
            "菜单", "目录", "首页", "返回", "取消", "确定", "发送", "更多", "分享", "收藏", "点赞", "评论", "关注",
            "搜索", "设置", "微信", "支付宝", "小红书", "抖音", "美团", "大众点评", "营业时间", "扫码点餐", "欢迎光临",
            "温馨提示", "免费", "特价", "会员", "出口", "入口", "安全出口", "禁止吸烟", "请勿", "截图", "保存", "堂食",
            "外带", "结账", "小计", "合计", "实付", "支付", "时间", "日期", "全部", "商品", "价格", "优惠", "折扣",
        ]
        let bannedLatin: Set<String> = [
            "menu", "open", "exit", "select", "proof", "qty", "stop", "sale", "wifi", "free", "vip", "atm", "push", "pull",
            "coffee", "cafe", "real", "good", "city", "shop", "food", "love", "life", "time", "home", "more", "next", "back",
            "save", "send", "like", "post", "info", "news", "live", "only", "here", "from", "with", "this", "that", "have",
            "been", "were", "will", "your", "they", "them", "then", "when", "what", "just", "make", "take", "come", "look",
            "want", "most", "very", "also", "even", "such", "much", "some", "over", "into", "year", "days", "week", "hour",
            "hotel", "store", "house", "water", "world", "great", "fresh", "clean", "sweet", "night", "light", "black", "white",
            "green", "price", "order", "check", "phone", "email", "photo", "image", "video", "music", "start", "close", "enter",
            "place", "party", "happy", "today", "since", "brand", "style", "class", "super", "ultra", "extra", "local", "total",
            "chicken", "dinners", "dinner", "lunch", "drink", "drinks", "table", "street", "station", "center", "market", "park",
            "circle", "tram", "south", "north", "east", "west", "line", "route", "zone", "central", "plaza", "square", "number",
        ]

        // When compiling a large multi-scene collection (>=5 frames), only trust Hero's own signage OCR for the cover title
        // so signage on an unrelated companion frame never leaks onto the cover photo!
        let ordered = frames.count >= 5
            ? [heroFrame]
            : ([heroFrame] + frames.filter { $0.assetToken != heroFrame.assetToken })
        for frame in ordered {
            for raw in frame.ambientKeywords ?? [] {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                // Also inspect clean single tokens inside short 2-word signs (e.g. "COMPASS COFFEE" -> "COMPASS")
                var candidates: [String] = [trimmed]
                let splitWords = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                if splitWords.count == 2 {
                    candidates.append(contentsOf: splitWords)
                }
                for kw in candidates {
                    guard kw.count >= 2 && kw.count <= 8 else { continue }
                    let lower = kw.lowercased()
                    if bannedCJK.contains(kw) || bannedLatin.contains(lower) { continue }
                    if kw.range(of: #"^[\d\.\-/:%￥$¥\s]+$"#, options: .regularExpression) != nil { continue }

                    // 1. Clean Han signage (2–8 pure CJK characters, e.g. 「誠品書店」「京都珈琲」)
                    if kw.range(of: #"^[\u4e00-\u9fff]{2,8}$"#, options: .regularExpression) != nil {
                        return kw
                    }

                    // 2. Clean ALL-CAPS Latin landmark/brand signage (4–8 letters, e.g. "PATTAYA", "COMPASS", "KYOTO")
                    // Strictly rejects mixed-case OCR hallucinations like "Iilxl" or "rJmnoii"!
                    if kw.range(of: #"^[A-Z]{4,8}$"#, options: .regularExpression) != nil {
                        let vowels = kw.filter { "AEIOU".contains($0) }.count
                        let vowelRatio = Double(vowels) / Double(kw.count)
                        let hasBadCluster = kw.range(of: #"[^AEIOU]{4,}"#, options: .regularExpression) != nil
                        let hasConfusableRun = kw.range(of: #"[IL]{3,}"#, options: .regularExpression) != nil
                        let hasRareTrash = kw.range(of: #"[QXZ]{2,}|[IL][XZ]"#, options: .regularExpression) != nil
                        if vowelRatio >= 0.25 && vowelRatio <= 0.70 && !hasBadCluster && !hasConfusableRun && !hasRareTrash {
                            return kw
                        }
                    }
                }
            }
        }
        return nil
    }

    /// Generates 3 distinct, 100% fact-grounded editorial headline candidates with ZERO generic poetic guesswork.
    /// Strict priority chain:
    /// 1. Clean verified short OCR signage/landmark (e.g. 「誠品書店」「PATTAYA」)
    /// 2. Authentic EXIF capture date/time anchor (e.g. 「四月 · 午后」「星期六 · 傍晚」「APRIL 18」「21:40」)
    /// 3. 100% verifiable visual hard facts (high-purity dominant pigment 「蓝。」「琥珀。」, verified counts 「两杯。」「三杯。」, verified group 「同行。」, verified night 「夜色。」, high-confidence sea 「海边。」)
    /// 4. Restrained factual frame count / visual silence fallback (never fabricates scenery or dining mood!)
    static func chineseDayLabel(for day: Int) -> String {
        let digits = ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
        switch day {
        case 1...9: return digits[day]
        case 10: return "十"
        case 11...19: return "十\(digits[day - 10])"
        case 20: return "二十"
        case 21...29: return "二十\(digits[day - 20])"
        case 30: return "三十"
        case 31: return "三十一"
        default: return "\(day)"
        }
    }

    /// Generates 3 distinct, 100% fact-grounded editorial headline candidates with ZERO calendar check-in clichés.
    /// Strictly bans `星期X · 上午`, `五月二日`, `APRIL 18`, `同行。`, and `ISSUE 01` from giant cover headlines.
    /// Note: when no clean OCR signage exists and the user has not typed a title, `defaultAutoHeadline` returns `nil`
    /// so everyday photographs breathe as pure photography with a fine archival catalog corner mark.
    public static func defaultAutoHeadline(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame
    ) -> String? {
        extractCleanOCRSignage(from: frames, heroFrame: heroFrame)
    }

    public static func generateFactualTitleCandidates(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        localMetadata: [String: FrameLocalMetadata],
        authenticDate: Date?,
        detectedScene: RealPhotoSceneDetection
    ) -> [String] {
        let cal = Calendar(identifier: .gregorian)
        let exifHour: Int? = authenticDate.map { cal.component(.hour, from: $0) }
        let isDaytimeEXIF = exifHour.map { $0 >= 6 && $0 <= 18 } ?? false

        let highConfHeroTags = Set(
            (localMetadata[heroFrame.assetToken]?.classifiedTags ?? [])
                .filter { $0.confidence >= 0.72 }
                .map { $0.identifier.lowercased() }
        )
        let nonSeaConflictTags: Set<String> = ["aircraft", "airplane", "jet", "hangar", "airport", "building", "architecture", "indoor", "room", "wedding", "book", "bookstore", "library", "museum"]
        let allLowConfHeroTags = Set(
            heroFrame.semanticTags.map { $0.lowercased() }
            + (localMetadata[heroFrame.assetToken]?.classifiedTags ?? []).filter { $0.confidence >= 0.35 }.map { $0.identifier.lowercased() }
        )

        let pureColorMark = extractHighPurityColorMark(from: heroFrame.dominantPalette)
        let subtleColorTone = extractSubtleColorToneMark(from: heroFrame.dominantPalette, heroFrame: heroFrame)

        let cupFrameCount = frames.filter { f in
            let tags = (localMetadata[f.assetToken]?.classifiedTags ?? []).filter { $0.confidence >= 0.55 }.map { $0.identifier.lowercased() }
                + f.semanticTags.map { $0.lowercased() }
            return tags.contains { $0.contains("coffee") || $0.contains("espresso") || $0.contains("latte") || $0 == "cup" || $0 == "mug" || $0 == "tea" }
        }.count
        let cupMark: String? = cupFrameCount >= 1 ? fzL("artboard.mark.cup") : nil

        let nightCount = frames.filter { isGenuinelyNightLightFrame($0) }.count
        let heroIsGenuineNight = isGenuinelyNightLightFrame(heroFrame)
        let nightMark: String? = (!isDaytimeEXIF && ((heroIsGenuineNight && nightCount >= 1) || (nightCount >= 2 && nightCount * 2 >= max(1, frames.count)))) ? fzL("artboard.mark.night") : nil

        let seaTokens: Set<String> = ["ocean", "sea", "beach", "seashore", "coast"]
        let seaMark: String? = (!highConfHeroTags.isDisjoint(with: seaTokens) && allLowConfHeroTags.isDisjoint(with: nonSeaConflictTags)) ? fzL("artboard.mark.sea") : nil

        var pool: [String] = []
        if let ocr = extractCleanOCRSignage(from: frames, heroFrame: heroFrame) {
            pool.append(ocr)
        }
        if let cm = pureColorMark { pool.append(cm) }
        if let n = nightMark { pool.append(n) }
        if let s = seaMark { pool.append(s) }
        if let c = cupMark { pool.append(c) }
        if let subtleColorTone { pool.append(subtleColorTone) }

        // Restrained editorial quiet words for optional user opt-in (NEVER calendar weekdays or `ISSUE 01`)
        pool.append(contentsOf: [fzL("artboard.mark.moment"), fzL("artboard.mark.frame"), fzL("artboard.mark.light")])

        var unique: [String] = []
        var seen = Set<String>()
        for candidate in pool {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 && trimmed.count <= 12 else { continue }
            if seen.insert(trimmed).inserted {
                unique.append(trimmed)
                if unique.count == 3 { break }
            }
        }
        return unique
    }

    /// Returns true ONLY when a frame is genuinely a dark/night photograph (blocks daytime portraits wearing dark clothes from falling into「夜色 / 墨夜」).
    static func isGenuinelyNightLightFrame(_ frame: SemanticFrame) -> Bool {
        if frame.sceneCategory == .daylight || frame.sceneCategory == .goldenHour {
            return false
        }
        if let tp = frame.toneProfile {
            if tp.keyMood == .highKey || tp.keyMood == .balanced {
                return false
            }
            if (tp.highlightRatio + tp.midtoneRatio) >= 0.48 {
                return false
            }
        }
        let parsed = frame.dominantPalette.prefix(3).compactMap(ArtboardColor.parse)
        if !parsed.isEmpty {
            let avgLum = parsed.map { (max($0.r, $0.g, $0.b) + min($0.r, $0.g, $0.b)) * 0.5 }.reduce(0, +) / Double(parsed.count)
            let avgWarm = parsed.map { $0.r - $0.b }.reduce(0, +) / Double(parsed.count)
            if avgLum >= 0.36 || avgWarm >= 0.12 {
                return false
            }
        }
        return frame.sceneCategory == .nightScene || frame.toneProfile?.keyMood == .lowKey
    }

    /// Low-priority honest color-tone mark derived strictly from hero pixels when EXIF & OCR are absent.
    private static func extractSubtleColorToneMark(from palette: [String], heroFrame: SemanticFrame? = nil) -> String? {
        let allowNightWord = heroFrame.map(isGenuinelyNightLightFrame) ?? false
        for hex in palette.prefix(3) {
            guard let c = ArtboardColor.parse(hex) else { continue }
            let maxC = max(c.r, c.g, c.b)
            let minC = min(c.r, c.g, c.b)
            let delta = maxC - minC
            let lum = (maxC + minC) * 0.5
            if delta >= 0.12 {
                var hue: Double = 0
                if maxC == c.r {
                    hue = 60.0 * (((c.g - c.b) / delta).truncatingRemainder(dividingBy: 6.0))
                } else if maxC == c.g {
                    hue = 60.0 * (((c.b - c.r) / delta) + 2.0)
                } else {
                    hue = 60.0 * (((c.r - c.g) / delta) + 4.0)
                }
                if hue < 0 { hue += 360.0 }
                switch hue {
                case 190..<252: return fzL("artboard.mark.cobalt")
                case 145..<190: return fzL("artboard.mark.pine")
                case 75..<145: return fzL("artboard.mark.forest")
                case 36..<75: return fzL("artboard.mark.amber")
                case 12..<36: return fzL("artboard.mark.terracotta")
                case 252..<336: return fzL("artboard.mark.violet")
                default: return fzL("artboard.mark.crimson")
                }
            }
            if lum < 0.28 {
                if allowNightWord { return fzL("artboard.mark.noir") }
                return (c.r - c.b >= 0.05) ? fzL("artboard.mark.apricot") : fzL("artboard.mark.daylight")
            }
            if lum > 0.72 { return fzL("artboard.mark.ivory") }
            return fzL("artboard.mark.quiet")
        }
        return nil
    }

    /// Returns a crisp editorial color-field mark ONLY when hero pixels have unmistakable chromatic purity (`chroma >= 0.25`).
    private static func extractHighPurityColorMark(from palette: [String]) -> String? {
        for hex in palette.prefix(2) {
            guard let c = ArtboardColor.parse(hex) else { continue }
            let maxC = max(c.r, c.g, c.b)
            let minC = min(c.r, c.g, c.b)
            let delta = maxC - minC
            let lum = (maxC + minC) * 0.5
            guard delta >= 0.25 && lum >= 0.14 && lum <= 0.82 else { continue }
            var hue: Double = 0
            if delta > 1e-5 {
                if maxC == c.r {
                    hue = 60.0 * (((c.g - c.b) / delta).truncatingRemainder(dividingBy: 6.0))
                } else if maxC == c.g {
                    hue = 60.0 * (((c.b - c.r) / delta) + 2.0)
                } else {
                    hue = 60.0 * (((c.r - c.g) / delta) + 4.0)
                }
                if hue < 0 { hue += 360.0 }
            }
            switch hue {
            case 194..<248: return fzL("artboard.mark.blue")
            case 18..<36: return fzL("artboard.mark.apricot")
            case 36..<62: return fzL("artboard.mark.amber_pure")
            case 88..<158: return fzL("artboard.mark.emerald")
            case 255..<332: return fzL("artboard.mark.violet")
            default:
                if hue < 18 || hue >= 338 { return fzL("artboard.mark.crimson") }
            }
        }
        return nil
    }

    // MARK: - Pre-LUT Single-Photo Rescue + Hero-Anchor Harmonization + Unified Group Film Stock

    private struct FrameColorMetrics {
        let meanLum: Double
        let lumStd: Double
        let deadBlackRatio: Double
        let highlightRatio: Double
        let meanWarmth: Double
        let meanGreenTint: Double
        let faceMeanLum: Double?
        let hasHumanFace: Bool
        let edgeClutterScore: Double
    }

    private static func sampleFrameColorMetrics(
        cgImage: CGImage?,
        frame: SemanticFrame,
        faces: [ArtboardFaceBox]
    ) -> FrameColorMetrics {
        let humanFaces = faces.filter { $0.kind == .human && !$0.isMinor }
        let hasHumanFace = !humanFaces.isEmpty || frame.containsPortrait == true

        guard let cgImage else {
            let shadow = frame.toneProfile?.shadowRatio ?? 0.20
            let hi = frame.toneProfile?.highlightRatio ?? 0.15
            var warm = 0.0
            var lum = 0.45
            if let hex = frame.dominantPalette.first, let c = ArtboardColor.parse(hex) {
                warm = c.r - c.b
                lum = c.relativeLuminance
            }
            return FrameColorMetrics(
                meanLum: lum,
                lumStd: 0.22,
                deadBlackRatio: max(0, (shadow - 0.35) * 0.7),
                highlightRatio: hi,
                meanWarmth: warm,
                meanGreenTint: 0.0,
                faceMeanLum: nil,
                hasHumanFace: hasHumanFace,
                edgeClutterScore: 0.0
            )
        }

        let n = 48
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var rgba = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(
            data: &rgba,
            width: n,
            height: n,
            bitsPerComponent: 8,
            bytesPerRow: n * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return FrameColorMetrics(
                meanLum: 0.45, lumStd: 0.22, deadBlackRatio: 0, highlightRatio: 0,
                meanWarmth: 0, meanGreenTint: 0, faceMeanLum: nil, hasHumanFace: hasHumanFace,
                edgeClutterScore: 0.0
            )
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: n, height: n))

        var lumGrid = [Double](repeating: 0, count: n * n)
        var lumSum = 0.0
        var lumSqSum = 0.0
        var deadBlack = 0
        var hiCount = 0
        var warmSum = 0.0
        var greenSum = 0.0
        var midCount = 0
        let total = n * n

        for i in 0..<total {
            let off = i * 4
            let r = Double(rgba[off]) / 255.0
            let g = Double(rgba[off + 1]) / 255.0
            let b = Double(rgba[off + 2]) / 255.0
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            lumGrid[i] = lum
            lumSum += lum
            lumSqSum += lum * lum
            if lum < 0.05 { deadBlack += 1 }
            if lum > 0.90 { hiCount += 1 }
            if lum >= 0.08 && lum <= 0.92 {
                warmSum += (r - b)
                greenSum += (g - 0.5 * (r + b))
                midCount += 1
            }
        }

        // Measure outer 12% perimeter edge clutter (high gradient energy along borders indicates cluttered corners)
        let borderBand = 6
        var edgeGradSum = 0.0
        var edgeGradCnt = 0
        for y in 0..<(n - 1) {
            for x in 0..<(n - 1) {
                let inBorder = (x < borderBand || x >= n - borderBand || y < borderBand || y >= n - borderBand)
                if !inBorder { continue }
                let v = lumGrid[y * n + x]
                let gx = abs(lumGrid[y * n + (x + 1)] - v)
                let gy = abs(lumGrid[(y + 1) * n + x] - v)
                edgeGradSum += (gx + gy) * 0.5
                edgeGradCnt += 1
            }
        }
        let edgeClutterScore = edgeGradCnt > 0 ? (edgeGradSum / Double(edgeGradCnt)) : 0.0

        let meanLum = lumSum / Double(total)
        let lumVar = max(0.0, lumSqSum / Double(total) - meanLum * meanLum)
        let lumStd = sqrt(lumVar)
        let meanWarmth = midCount > 0 ? warmSum / Double(midCount) : 0.0
        let meanGreenTint = midCount > 0 ? greenSum / Double(midCount) : 0.0

        // Sample average luminance inside primary human face box to detect backlit dark faces
        var faceLum: Double? = nil
        if let primaryFace = humanFaces.first {
            let fr = primaryFace.normalizedRect
            let x0 = max(0, min(n - 1, Int((fr.minX * Double(n)).rounded())))
            let x1 = max(x0 + 1, min(n, Int((fr.maxX * Double(n)).rounded())))
            let y0 = max(0, min(n - 1, Int((fr.minY * Double(n)).rounded())))
            let y1 = max(y0 + 1, min(n, Int((fr.maxY * Double(n)).rounded())))
            var fSum = 0.0
            var fCnt = 0
            for y in y0..<y1 {
                for x in x0..<x1 {
                    fSum += lumGrid[y * n + x]
                    fCnt += 1
                }
            }
            if fCnt > 0 { faceLum = fSum / Double(fCnt) }
        }

        return FrameColorMetrics(
            meanLum: meanLum,
            lumStd: lumStd,
            deadBlackRatio: Double(deadBlack) / Double(total),
            highlightRatio: Double(hiCount) / Double(total),
            meanWarmth: meanWarmth,
            meanGreenTint: meanGreenTint,
            faceMeanLum: faceLum,
            hasHumanFace: hasHumanFace,
            edgeClutterScore: edgeClutterScore
        )
    }

    /// Returns the calibrated real film stock recipe for one of the 4 proprietary FolioZero editions.
    public static func filmStock(for pack: FolioStylePack) -> GroupFilmStock {
        switch pack {
        case .warmCotton:
            return GroupFilmStock(
                lut: .fz01CleanNeg,
                intensity: 0.86,
                agxRollOff: 0.32,
                proMistBloom: 0.22,
                halation: 0.14,
                halationThreshold: 0.79,
                vignette: 0.06,
                grain: 0.14
            )
        case .daylightPress:
            return GroupFilmStock(
                lut: .fz06DaylightPorcelain,
                intensity: 0.84,
                agxRollOff: 0.24,
                proMistBloom: 0.14,
                halation: 0.04,
                halationThreshold: 0.84,
                vignette: 0.02,
                grain: 0.06
            )
        case .darkroomNoir:
            return GroupFilmStock(
                lut: .fz02WarmSkin,
                intensity: 0.88,
                agxRollOff: 0.34,
                proMistBloom: 0.24,
                halation: 0.22,
                halationThreshold: 0.76,
                vignette: 0.09,
                grain: 0.18
            )
        case .silverScope:
            return GroupFilmStock(
                lut: .fz03SilverHalide,
                intensity: 0.92,
                agxRollOff: 0.36,
                proMistBloom: 0.24,
                halation: 0.38,
                halationThreshold: 0.72,
                vignette: 0.12,
                grain: 0.24
            )
        }
    }

    /// Returns a calibrated film stock recipe for an explicit `ArtboardFilmLUT` selection (darkroom dial / film strip).
    public static func filmStock(for lut: ArtboardFilmLUT, isDarkroom: Bool = false) -> GroupFilmStock {
        switch lut {
        case .fz01CleanNeg:
            return filmStock(for: .warmCotton)
        case .fz06DaylightPorcelain:
            return filmStock(for: .daylightPress)
        case .fz02WarmSkin:
            return filmStock(for: .darkroomNoir)
        case .fz03SilverHalide:
            return filmStock(for: .silverScope)
        case .fz04AiryMist:
            return GroupFilmStock(
                lut: .fz04AiryMist,
                intensity: 0.86,
                agxRollOff: 0.30,
                proMistBloom: 0.24,
                halation: 0.12,
                halationThreshold: 0.80,
                vignette: 0.06,
                grain: 0.13
            )
        case .fz05DarkroomMono:
            return GroupFilmStock(
                lut: .fz05DarkroomMono,
                intensity: 0.92,
                agxRollOff: 0.34,
                proMistBloom: 0.18,
                halation: isDarkroom ? 0.18 : 0.12,
                halationThreshold: 0.76,
                vignette: 0.11,
                grain: 0.28
            )
        }
    }

    /// Selects ONE unified real film stock for the entire collection (`intensity` 0.85–0.92, never mixing LUTs across frames).
    public static func recommendedGroupFilmStock(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        layoutKind: RealPhotoArtboardLayoutKind,
        stylePack: FolioStylePack? = nil,
        lutOverride: ArtboardFilmLUT? = nil
    ) -> GroupFilmStock {
        if let lutOverride {
            return filmStock(for: lutOverride, isDarkroom: layoutKind == .cinemaSequence || layoutKind == .contactSheet)
        }
        if let stylePack {
            return filmStock(for: stylePack)
        }
        let nightCount = frames.filter { $0.sceneCategory == .nightScene }.count
        if layoutKind == .cinemaSequence || layoutKind == .contactSheet || heroFrame.sceneCategory == .nightScene || nightCount * 2 >= max(1, frames.count) {
            return filmStock(for: .silverScope)
        }
        if layoutKind == .daylightEditorial {
            return filmStock(for: .daylightPress)
        }
        if layoutKind == .atmosphericPlate {
            return filmStock(for: .darkroomNoir)
        }
        return filmStock(for: .warmCotton)
    }

    public static func recommendedFilmStock(for frame: SemanticFrame) -> (lut: ArtboardFilmLUT, intensity: Double, agxRollOff: Double) {
        let stock = recommendedGroupFilmStock(frames: [frame], heroFrame: frame, layoutKind: .thisMoment)
        return (stock.lut, stock.intensity, stock.agxRollOff)
    }

    /// Phase 2A: Darkroom optical details policy — strictly isolated to darkroom/film packs so
    /// warm cotton editorial pages remain 100% clean.
    public struct DarkroomOpticsSpec: Sendable, Equatable {
        public let filmGate: Double?
        public let cornerLightLeak: Double?
        public let allowQuartzDate: Bool

        public static let none = DarkroomOpticsSpec(filmGate: nil, cornerLightLeak: nil, allowQuartzDate: false)
    }

    public static func darkroomOpticsSpec(
        for layoutKind: RealPhotoArtboardLayoutKind,
        stylePack: FolioStylePack?
    ) -> DarkroomOpticsSpec {
        if stylePack == .silverScope || layoutKind == .cinemaSequence || layoutKind == .contactSheet {
            return DarkroomOpticsSpec(filmGate: 0.88, cornerLightLeak: 0.20, allowQuartzDate: true)
        }
        if stylePack == .darkroomNoir || layoutKind == .polaroidNote {
            return DarkroomOpticsSpec(filmGate: nil, cornerLightLeak: 0.14, allowQuartzDate: true)
        }
        return .none
    }

    /// Formats a verified EXIF capture date into authentic 90s quartz camera back imprint format (e.g. `’26  5 14`).
    public static func formatQuartzDateImprint(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        let yy = (comps.year ?? 2000) % 100
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "’%02d %2d %2d", yy, m, d)
    }

    /// Returns a quartz date imprint string ONLY when `enabled == true` AND this specific photo has a verified reliable EXIF capture date.
    /// Zero hallucination invariant: returns `nil` whenever reliable EXIF is missing.
    public static func authenticQuartzDateImprint(
        for frame: SemanticFrame,
        localMetadata: [String: FrameLocalMetadata],
        assetStore: LocalAssetStore,
        enabled: Bool
    ) -> String? {
        guard enabled else { return nil }
        let token = frame.assetToken
        if let meta = localMetadata[token] {
            guard meta.hasReliableCaptureTime, let ts = meta.capturedTimestamp else {
                return nil
            }
            return formatQuartzDateImprint(Date(timeIntervalSince1970: ts))
        }
        if let authentic = assetStore.authenticCaptureDate(for: token) {
            return formatQuartzDateImprint(authentic)
        }
        return nil
    }

    private static func deterministicOpticalSeed(for token: String) -> Int {
        var h: UInt64 = 14695981039346656037
        for b in token.utf8 {
            h ^= UInt64(b)
            h = h &* 1099511628211
        }
        return Int(h & 0x7FFF_FFFF)
    }

    /// Single source of truth for film LUT final mix strength (`0.0...1.0`).
    /// Eliminates double-multiplication (`0.92 * 0.92 = 0.8464`) when users move the dial away from default and back.
    public static func resolvedFilmMixStrength(
        baseStockIntensity: Double,
        explicitStrength: Double?
    ) -> Double {
        max(0.0, min(1.0, explicitStrength ?? baseStockIntensity))
    }

    /// Computes unified-LUT + Pre-LUT rescue + Hero-anchor harmonized grades AND outer-edge clutter scores.
    static func computeGroupPhotoGrades(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        layoutKind: RealPhotoArtboardLayoutKind,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?,
        forcedFilmStock: GroupFilmStock? = nil,
        stylePack: FolioStylePack? = nil,
        lutOverride: ArtboardFilmLUT? = nil,
        filmIntensityScale: Double? = nil
    ) -> (grades: [String: ArtboardPhotoGrade], edgeClutterByToken: [String: Double]) {
        let draft = snapshot.resolvedArtboardDraft()
        let activePack = stylePack ?? draft.stylePack
        let activeLUTOverride = lutOverride ?? draft.filmLUTOverride
        let explicitStrength = filmIntensityScale ?? draft.filmIntensityScale
        let opticsSpec = darkroomOpticsSpec(for: layoutKind, stylePack: activePack)
        let quartzEnabled = opticsSpec.allowQuartzDate && draft.isQuartzDateImprintEnabled
        let stock = forcedFilmStock ?? recommendedGroupFilmStock(
            frames: frames,
            heroFrame: heroFrame,
            layoutKind: layoutKind,
            stylePack: activePack,
            lutOverride: activeLUTOverride
        )
        let finalLutMix = resolvedFilmMixStrength(baseStockIntensity: stock.intensity, explicitStrength: explicitStrength)
        let opticalScale = stock.intensity > 1e-4 ? min(1.25, finalLutMix / stock.intensity) : finalLutMix
        let monoFinalLutMix = resolvedFilmMixStrength(baseStockIntensity: 0.94, explicitStrength: explicitStrength)
        let monoOpticalScale = min(1.25, monoFinalLutMix / 0.94)

        var metricsByToken: [String: FrameColorMetrics] = [:]
        var edgeClutterByToken: [String: Double] = [:]
        for frame in frames {
            let tok = frame.assetToken
            let cg = imageProvider?(tok) ?? assetStore.loadDownsampledCGImage(for: tok, tier: .analysis)
            let faces = assets[tok]?.faces ?? []
            let m = sampleFrameColorMetrics(cgImage: cg, frame: frame, faces: faces)
            metricsByToken[tok] = m
            edgeClutterByToken[tok] = m.edgeClutterScore
        }

        // Step 1: Single-photo Pre-LUT Rescue estimates
        struct RescueDraft {
            var exp: Double
            var temp: Double
            var tint: Double
            var sat: Double
            var con: Double
            var fade: Double
            var shadowLift: Double
            var highlightProtect: Double
            var estLum: Double
            var estWarmth: Double
            var hasHumanFace: Bool
            var neededShadowRescue: Bool
        }

        var drafts: [String: RescueDraft] = [:]
        for frame in frames {
            let tok = frame.assetToken
            let m = metricsByToken[tok]!
            let skinDamp = m.hasHumanFace ? 0.55 : 1.0

            // ① Adaptive White Balance (de-yellow / de-green with human skin-hue lock)
            var wbTemp = 0.0
            if m.meanWarmth > 0.13 {
                wbTemp = -min(460.0, (m.meanWarmth - 0.11) * 1450.0) * skinDamp
            } else if m.meanWarmth < -0.14 {
                wbTemp = min(380.0, (-0.12 - m.meanWarmth) * 1300.0) * skinDamp
            }
            var wbTint = 0.0
            if m.meanGreenTint > 0.032 {
                wbTint = min(13.0, (m.meanGreenTint - 0.024) * 260.0) * skinDamp
            } else if m.meanGreenTint < -0.055 {
                wbTint = -min(8.0, (-0.048 - m.meanGreenTint) * 180.0) * skinDamp
            }

            // ② Dynamic Shadow Lift & Highlight Shield (targets backlit dark faces & dead-black night shots)
            let rawShadow = max(frame.toneProfile?.shadowRatio ?? 0.0, m.deadBlackRatio * 1.45)
            let backlitFace = (m.faceMeanLum ?? 1.0) < 0.34
            var shadowLift = 0.0
            var rescueExp = 0.0
            var toeFade = 0.0
            var neededShadowRescue = false

            if backlitFace {
                shadowLift = max(shadowLift, min(0.88, 0.48 + (0.36 - (m.faceMeanLum ?? 0.25)) * 1.6))
                rescueExp = max(rescueExp, 0.20)
                neededShadowRescue = true
            }
            if m.deadBlackRatio > 0.09 || rawShadow > 0.42 {
                let liftFromBlack = 0.30 + m.deadBlackRatio * 1.35 + max(0.0, rawShadow - 0.38) * 0.65
                shadowLift = max(shadowLift, min(0.95, liftFromBlack))
                if m.meanLum < 0.36 {
                    let hiCap = m.highlightRatio > 0.22 ? 0.26 : 0.48
                    rescueExp = max(rescueExp, min(hiCap, (0.36 - m.meanLum) * 1.45))
                }
                if m.deadBlackRatio > 0.20 {
                    toeFade = min(0.068, 0.022 + m.deadBlackRatio * 0.065)
                }
                neededShadowRescue = true
            }

            let rawHi = max(frame.toneProfile?.highlightRatio ?? 0.0, m.highlightRatio * 2.2)
            let highlightProtect = min(0.72, rawHi * 0.85 + (backlitFace ? 0.24 : 0.0))

            // ③ Overcast low-contrast de-haze micro-contrast
            var con = 1.0
            var sat = 1.0
            if m.lumStd < 0.175 && m.deadBlackRatio < 0.12 {
                con = min(1.14, 1.0 + (0.18 - m.lumStd) * 0.95)
                sat = min(1.09, 1.0 + (0.18 - m.lumStd) * 0.45)
            }

            let estLum = min(0.92, max(0.08, m.meanLum * pow(2.0, rescueExp) + shadowLift * 0.10 + toeFade))
            let estWarmth = m.meanWarmth + (wbTemp / 1000.0) * 0.12
            drafts[tok] = RescueDraft(
                exp: rescueExp,
                temp: wbTemp,
                tint: wbTint,
                sat: sat,
                con: con,
                fade: toeFade,
                shadowLift: shadowLift,
                highlightProtect: highlightProtect,
                estLum: estLum,
                estWarmth: estWarmth,
                hasHumanFace: m.hasHumanFace,
                neededShadowRescue: neededShadowRescue
            )
        }

        // Step 2: Hero-Anchor Cross-Frame Color & Exposure Convergence (pull companion frames toward Hero;
        // explicitly pinned Soul Hero anchors whole-roll tone even more decisively)
        if frames.count >= 2, let heroDraft = drafts[heroFrame.assetToken] {
            let isExplicitlyPinnedHero = (snapshot.userLockedCoverToken == heroFrame.assetToken)
            let heroWeight = isExplicitlyPinnedHero ? 0.74 : 0.62
            let groupWeight = 1.0 - heroWeight
            let groupMeanLum = drafts.values.map(\.estLum).reduce(0, +) / Double(drafts.count)
            let groupMeanWarm = drafts.values.map(\.estWarmth).reduce(0, +) / Double(drafts.count)
            let anchorLum = heroDraft.estLum * heroWeight + groupMeanLum * groupWeight
            let anchorWarm = heroDraft.estWarmth * heroWeight + groupMeanWarm * groupWeight

            for frame in frames {
                let tok = frame.assetToken
                guard var d = drafts[tok] else { continue }
                let isHero = (tok == heroFrame.assetToken)
                let pullStrength = isHero ? 0.22 : 0.64
                let skinGuard = d.hasHumanFace ? 0.60 : 1.0

                let warmDelta = (anchorWarm - d.estWarmth) * 2800.0 * pullStrength * skinGuard
                d.temp = max(-720.0, min(720.0, d.temp + max(-560.0, min(560.0, warmDelta))))

                let lumDelta = (anchorLum - d.estLum) * 1.75 * pullStrength
                // Never darken a frame that needed shadow rescue!
                let safeLumDelta = d.neededShadowRescue ? max(0.0, lumDelta) : max(-0.36, min(0.36, lumDelta))
                d.exp = max(-0.55, min(0.60, d.exp + safeLumDelta))

                drafts[tok] = d
            }
        }

        // Step 3: Materialize final ArtboardPhotoGrade per frame with unified group LUT + Subject Relight + Darkroom Optics + halation + vignette + grain
        var result: [String: ArtboardPhotoGrade] = [:]
        for frame in frames {
            let tok = frame.assetToken
            let isMono = snapshot.monochromeAssets.contains(tok)
            if !isMono, let explicit = frame.manualGrade, explicit.isNeutral {
                // Honor explicit user "Original" reset
                continue
            }
            if !isMono && frame.manualGrade == nil && finalLutMix <= 0.005 {
                // Explicit 0% film concentration ("原图") returns ungraded original image
                continue
            }
            let d = drafts[tok]!
            // Phase 2A Subject Relight eligibility signal: portraits, pets, or clear matte-capable focal subjects
            let hasRelightSubjectSignal = (frame.containsPortrait == true)
                || (frame.supportsPersonMatte == true)
                || (frame.containsPet == true)
                || (tok == heroFrame.assetToken && frame.sharpnessScore >= 0.34 && frame.saliencyBox.width * frame.saliencyBox.height >= 0.08 && frame.saliencyBox.width * frame.saliencyBox.height <= 0.72)
            let relightAmount: Double? = (hasRelightSubjectSignal && finalLutMix > 0.05)
                ? min(1.0, max(0.75, opticalScale))
                : nil
            let relightMode: ArtboardMatteMode? = relightAmount != nil
                ? ((frame.containsPortrait == true) ? .person : .subject)
                : nil

            // Phase 2A Authentic 35mm Film Gate + Organic Corner Light Leak + Authentic EXIF-only Quartz Date Imprint
            let opticalSeed = deterministicOpticalSeed(for: tok)
            let filmGateVal = opticsSpec.filmGate
            let cornerLeakVal = opticsSpec.cornerLightLeak.map { $0 * max(0.35, min(1.0, opticalScale)) }
            let quartzText = authenticQuartzDateImprint(
                for: frame,
                localMetadata: snapshot.frameLocalMetadata,
                assetStore: assetStore,
                enabled: quartzEnabled
            )

            if isMono {
                let g = frame.manualGrade
                result[tok] = ArtboardPhotoGrade(
                    exposure: g?.exposureEv.map { max(-0.5, min(0.5, $0)) } ?? (abs(d.exp) > 0.02 ? d.exp : nil),
                    temperature: nil,
                    tint: nil,
                    saturation: 1.0,
                    contrast: g.map { max(0.85, min(1.22, 1.0 + $0.contrast * 0.6)) } ?? max(1.04, d.con),
                    fade: g.map { max(0.0, min(0.25, $0.fade)) } ?? (d.fade > 0.005 ? d.fade : nil),
                    lut: .fz05DarkroomMono,
                    lutIntensity: monoFinalLutMix,
                    lutStrengthScale: 1.0,
                    proMistBloom: 0.18 * monoOpticalScale,
                    agxRollOff: 0.34,
                    shadowLift: d.shadowLift > 0.02 ? d.shadowLift : nil,
                    highlightProtect: d.highlightProtect > 0.02 ? d.highlightProtect : nil,
                    halation: nil,
                    halationThreshold: nil,
                    vignette: max(0.10, stock.vignette),
                    grain: max(0.26, stock.grain),
                    subjectRelight: relightAmount,
                    subjectRelightMode: relightMode,
                    filmGate: filmGateVal,
                    cornerLightLeak: nil,
                    cornerLightLeakSeed: opticalSeed,
                    quartzDateText: quartzText
                )
                continue
            }

            if let g = frame.manualGrade {
                result[tok] = ArtboardPhotoGrade(
                    exposure: max(-0.65, min(0.65, (g.exposureEv ?? 0) + d.exp * 0.45)),
                    temperature: max(-1000.0, min(1000.0, Double(g.tempDeltaK) + d.temp * 0.35)),
                    tint: abs(d.tint) > 0.4 ? d.tint : nil,
                    saturation: abs(d.sat - 1.0) > 0.01 ? d.sat : nil,
                    contrast: max(0.85, min(1.25, 1.0 + g.contrast * 0.6)),
                    fade: max(0.0, min(0.25, max(g.fade, d.fade))),
                    lut: stock.lut,
                    lutIntensity: finalLutMix,
                    lutStrengthScale: 1.0,
                    proMistBloom: stock.proMistBloom * opticalScale,
                    agxRollOff: stock.agxRollOff,
                    shadowLift: d.shadowLift > 0.02 ? d.shadowLift : nil,
                    highlightProtect: d.highlightProtect > 0.02 ? d.highlightProtect : nil,
                    halation: stock.halation * opticalScale,
                    halationThreshold: stock.halationThreshold,
                    vignette: stock.vignette,
                    grain: max(stock.grain, g.grain),
                    subjectRelight: relightAmount,
                    subjectRelightMode: relightMode,
                    filmGate: filmGateVal,
                    cornerLightLeak: cornerLeakVal,
                    cornerLightLeakSeed: opticalSeed,
                    quartzDateText: quartzText
                )
            } else {
                result[tok] = ArtboardPhotoGrade(
                    exposure: abs(d.exp) > 0.015 ? d.exp : nil,
                    temperature: abs(d.temp) > 8.0 ? d.temp : nil,
                    tint: abs(d.tint) > 0.4 ? d.tint : nil,
                    saturation: abs(d.sat - 1.0) > 0.01 ? d.sat : nil,
                    contrast: abs(d.con - 1.0) > 0.01 ? d.con : nil,
                    fade: d.fade > 0.005 ? d.fade : nil,
                    lut: stock.lut,
                    lutIntensity: finalLutMix,
                    lutStrengthScale: 1.0,
                    proMistBloom: stock.proMistBloom * opticalScale,
                    agxRollOff: stock.agxRollOff,
                    shadowLift: d.shadowLift > 0.02 ? d.shadowLift : nil,
                    highlightProtect: d.highlightProtect > 0.02 ? d.highlightProtect : nil,
                    halation: stock.halation * opticalScale,
                    halationThreshold: stock.halationThreshold,
                    vignette: stock.vignette,
                    grain: stock.grain,
                    subjectRelight: relightAmount,
                    subjectRelightMode: relightMode,
                    filmGate: filmGateVal,
                    cornerLightLeak: cornerLeakVal,
                    cornerLightLeakSeed: opticalSeed,
                    quartzDateText: quartzText
                )
            }
        }
        return (result, edgeClutterByToken)
    }

    private static func photoGrade(for frame: SemanticFrame, isMono: Bool) -> ArtboardPhotoGrade? {
        let g = frame.manualGrade
        if !isMono, let explicit = g, explicit.isNeutral {
            return nil
        }
        let stock = recommendedGroupFilmStock(frames: [frame], heroFrame: frame, layoutKind: .thisMoment)
        if isMono {
            return ArtboardPhotoGrade(
                exposure: g?.exposureEv.map { max(-0.5, min(0.5, $0)) },
                saturation: 0.0,
                contrast: g.map { max(0.85, min(1.2, 1.0 + $0.contrast * 0.6)) },
                fade: g.map { max(0.0, min(0.25, $0.fade)) },
                agxRollOff: 0.34,
                vignette: stock.vignette,
                grain: stock.grain
            )
        }
        guard let g else {
            return ArtboardPhotoGrade(
                lut: stock.lut,
                lutIntensity: stock.intensity,
                agxRollOff: stock.agxRollOff,
                halation: stock.halation,
                vignette: stock.vignette,
                grain: stock.grain
            )
        }
        return ArtboardPhotoGrade(
            exposure: g.exposureEv.map { max(-0.5, min(0.5, $0)) },
            temperature: max(-1000.0, min(1000.0, Double(g.tempDeltaK))),
            contrast: max(0.85, min(1.2, 1.0 + g.contrast * 0.6)),
            fade: max(0.0, min(0.25, g.fade)),
            lut: stock.lut,
            lutIntensity: stock.intensity,
            agxRollOff: stock.agxRollOff,
            halation: stock.halation,
            vignette: stock.vignette,
            grain: max(stock.grain, g.grain)
        )
    }

    // MARK: - Single Source of Truth: Effective Layout & Publish-Mode Export

    /// Resolved single-page artboard layout shared identically by stage preview, gallery wall thumbnail, and export.
    public struct ResolvedArtboardLayoutSpec: Sendable, Equatable {
        public let layoutKind: RealPhotoArtboardLayoutKind
        public let stylePack: FolioStylePack?
        public let isFlagshipPrimaryLayout: Bool
    }

    /// Resolves the single authoritative layout & style pack for a snapshot so stage preview, gallery thumbnail,
    /// and export NEVER diverge (fixes non-primary draft layouts such as `typologyGrid` being overwritten on stage).
    public static func resolveEffectiveArtboardLayout(
        for snapshot: FolioSnapshot,
        layoutOverride: RealPhotoArtboardLayoutKind? = nil,
        stylePackOverride: FolioStylePack? = nil
    ) -> ResolvedArtboardLayoutSpec {
        let draft = snapshot.resolvedArtboardDraft()
        let activeStylePack: FolioStylePack? = stylePackOverride ?? draft.stylePack
        let resolvedLayout: RealPhotoArtboardLayoutKind = layoutOverride ?? stylePackOverride?.primaryLayout ?? draft.layoutKind
        let matchesFlagshipPrimary: Bool = {
            guard snapshot.curatedArtboardDocument == nil else { return false }
            if let pack = activeStylePack {
                return resolvedLayout == pack.primaryLayout
            }
            return FolioStylePack.allCases.contains(where: { $0.primaryLayout == resolvedLayout })
        }()
        return ResolvedArtboardLayoutSpec(
            layoutKind: resolvedLayout,
            stylePack: activeStylePack,
            isFlagshipPrimaryLayout: matchesFlagshipPrimary
        )
    }

    // MARK: - Build Dynamic ArtboardDocument

    public static func buildArtboard(
        from snapshot: FolioSnapshot,
        layoutOverride: RealPhotoArtboardLayoutKind? = nil,
        stylePackOverride: FolioStylePack? = nil,
        densityOverride: ArtboardDensity? = nil,
        preferVerticalTitleOverride: Bool? = nil,
        ignoreCuratedDocument: Bool = false,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> RealPhotoArtboardOutput? {
        let baseDetectedScene = detectScene(from: snapshot)
        let draft = snapshot.resolvedArtboardDraft()
        if !ignoreCuratedDocument,
           layoutOverride == nil,
           stylePackOverride == nil,
           let curated = snapshot.curatedArtboardDocument,
           let hydrated = hydrateCuratedArtboard(
               curated,
               from: snapshot,
               detectedScene: baseDetectedScene,
               draft: draft,
               assetStore: assetStore,
               imageProvider: imageProvider
           )
        {
            return hydrated
        }
        let resolvedSpec = resolveEffectiveArtboardLayout(
            for: snapshot,
            layoutOverride: layoutOverride,
            stylePackOverride: stylePackOverride
        )
        let activeStylePack = resolvedSpec.stylePack
        let layoutKind = resolvedSpec.layoutKind
        let detectedScene: RealPhotoSceneDetection = {
            if let pack = activeStylePack {
                return RealPhotoSceneDetection(
                    kind: baseDetectedScene.kind,
                    recommendedLayout: layoutKind,
                    badgeText: "「\(pack.displayName)」· \(pack.filmLUT.displayName) × \(layoutKind.displayTitle)",
                    matchedSignals: baseDetectedScene.matchedSignals,
                    confidence: baseDetectedScene.confidence
                )
            }
            if layoutKind != baseDetectedScene.recommendedLayout {
                return RealPhotoSceneDetection(
                    kind: baseDetectedScene.kind,
                    recommendedLayout: layoutKind,
                    badgeText: "当前版式 · 已选「\(layoutKind.displayTitle)」",
                    matchedSignals: baseDetectedScene.matchedSignals,
                    confidence: baseDetectedScene.confidence
                )
            }
            return baseDetectedScene
        }()
        let (selectedFrames, initialHeroToken) = selectPosterFrames(from: snapshot, draft: draft)
        guard !selectedFrames.isEmpty else { return nil }

        // Build real asset metadata for each selected photo
        var assets: [String: ArtboardAssetMeta] = [:]
        var hashParts: [String] = []
        var pixelWidthByToken: [String: CGFloat] = [:]

        for frame in selectedFrames {
            let token = frame.assetToken
            let meta = snapshot.frameLocalMetadata[token]
            let pxSize: CGSize = {
                if let customImg = imageProvider?(token) {
                    return CGSize(width: customImg.width, height: customImg.height)
                }
                if let dims = assetStore.pixelDimensions(for: token) {
                    return dims
                }
                let ratio = max(0.35, min(3.0, frame.aspectRatio))
                return ratio >= 1
                    ? CGSize(width: 1600, height: (1600.0 / ratio).rounded())
                    : CGSize(width: (1600.0 * ratio).rounded(), height: 1600)
            }()
            pixelWidthByToken[token] = pxSize.width

            var faceBoxes: [ArtboardFaceBox] = meta?.detectedFaceBoxes ?? []
            if faceBoxes.isEmpty && (meta?.detectedFaceCount ?? 0) > 0 {
                if let cg = imageProvider?(token) ?? assetStore.loadDownsampledCGImage(for: token, tier: .analysis) {
                    faceBoxes = ArtboardConstraintSolver.detectFacesWithVision(cgImage: cg)
                }
            }

            let salient = [
                ArtboardSalientBox(
                    label: "subject",
                    box: [frame.saliencyBox.x, frame.saliencyBox.y, frame.saliencyBox.width, frame.saliencyBox.height]
                ),
            ]
            assets[token] = ArtboardAssetMeta(
                file: token,
                pixelSize: [max(1, Int(pxSize.width.rounded())), max(1, Int(pxSize.height.rounded()))],
                originalPixelSize: [max(1, Int(pxSize.width.rounded())), max(1, Int(pxSize.height.rounded()))],
                faces: faceBoxes,
                salient: salient,
                observed: Array(frame.semanticTags.prefix(6))
            )

            let cHash = assetStore.contentHash(for: token) ?? token
            let gradeStr = gradeSignature(for: frame, isMono: snapshot.monochromeAssets.contains(token))
            hashParts.append("\(token):\(cHash):\(Int(pxSize.width))x\(Int(pxSize.height)):\(gradeStr)")
        }

        // If hero is unpinned and much lower-res (<760px) while a crisp high-res (>=1100px) photo exists,
        // prefer placing the low-res photo in a companion slot to protect main-visual crispness.
        let heroFrame: SemanticFrame = {
            let baseHero = selectedFrames.first(where: { $0.assetToken == initialHeroToken }) ?? selectedFrames[0]
            guard snapshot.userLockedCoverToken == nil, selectedFrames.count >= 2 else { return baseHero }
            let heroW = pixelWidthByToken[baseHero.assetToken] ?? 1600
            if heroW < 760 {
                if let crispReplacement = selectedFrames
                    .filter({ (pixelWidthByToken[$0.assetToken] ?? 0) >= 1100 })
                    .max(by: { $0.aestheticsScore < $1.aestheticsScore })
                {
                    return crispReplacement
                }
            }
            return baseHero
        }()

        // Authentic capture date (ONLY when verified reliable EXIF timestamp exists; never fabricated!)
        let authenticDate: Date? = resolveAuthenticPosterDate(
            frames: selectedFrames,
            heroToken: heroFrame.assetToken,
            localMetadata: snapshot.frameLocalMetadata,
            assetStore: assetStore
        )

        // Photo-grounded clean editorial palette
        let paletteSpec = derivePalette(
            from: selectedFrames,
            heroFrame: heroFrame,
            toneVariantIndex: draft.toneVariantIndex,
            layoutKind: layoutKind
        )

        // Zero-hallucination 3 factual title candidates (user custom title always wins)
        let suggestedTitles = generateFactualTitleCandidates(
            frames: selectedFrames,
            heroFrame: heroFrame,
            localMetadata: snapshot.frameLocalMetadata,
            authenticDate: authenticDate,
            detectedScene: detectedScene
        )

        let activeTitle: String? = {
            if let custom = draft.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
                return custom
            }
            if draft.hideAutoTitle {
                return nil
            }
            if let anchor = snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines), !anchor.isEmpty {
                return anchor
            }
            // Default to pure photography + fine archival catalog mark unless verified OCR signage exists.
            // Eliminates giant calendar check-in titles ("星期三 · 上午", "五月二日", "同行。").
            return defaultAutoHeadline(frames: selectedFrames, heroFrame: heroFrame)
        }()

        let userFootNote: String? = {
            let trimmed = draft.customFootNote?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }()

        let notesByToken: [String: String] = draft.notesByAssetToken.reduce(into: [:]) { acc, pair in
            let cleaned = pair.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty { acc[pair.key] = cleaned }
        }

        // Pre-LUT rescue + Hero-anchor cross-frame harmonization + ONE unified film stock LUT + edge clutter
        let (groupGrades, edgeClutterByToken) = computeGroupPhotoGrades(
            frames: selectedFrames,
            heroFrame: heroFrame,
            layoutKind: layoutKind,
            assets: assets,
            snapshot: snapshot,
            assetStore: assetStore,
            imageProvider: imageProvider,
            stylePack: activeStylePack,
            lutOverride: draft.filmLUTOverride,
            filmIntensityScale: draft.filmIntensityScale
        )

        // Verified Vision 2.5D depth-matte pre-flight on Hero (disabled when user explicitly overrides hero framing so matte never misaligns)
        let heroFramingOverride = draft.framingOverride(for: heroFrame.assetToken)
        let heroMatte: VerifiedHeroMatte = (heroFramingOverride.mode == .auto)
            ? resolveVerifiedHeroMatte(
                heroFrame: heroFrame,
                assetStore: assetStore,
                imageProvider: imageProvider
            )
            : VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: 0, lowerBandCoverage: 0, mask: nil)

        let effectiveDensity = densityOverride ?? draft.resolvedLayoutDensity
        let effectiveVerticalTitle = preferVerticalTitleOverride ?? draft.isVerticalTitlePreferred
        let ctx = LayoutBuildContext(
            frames: selectedFrames,
            heroFrame: heroFrame,
            assets: assets,
            snapshot: snapshot,
            paletteSpec: paletteSpec,
            gradesByToken: groupGrades,
            edgeClutterByToken: edgeClutterByToken,
            activeTitle: activeTitle,
            userFootNote: userFootNote,
            authenticDate: authenticDate,
            notesByToken: notesByToken,
            heroMatte: heroMatte,
            layoutDensity: effectiveDensity,
            preferVerticalTitle: effectiveVerticalTitle,
            issueLabel: snapshot.formattedIssueNumber,
            hideAutoTitle: draft.hideAutoTitle,
            isCoverPage: selectedFrames.count == 1
        )

        let built: BuiltLayout
        let direction: ArtboardDirection

        switch layoutKind {
        case .thisMoment:
            built = buildThisMomentNodes(ctx)
            direction = ArtboardDirection(
                title: "这一刻",
                concept: "主视觉大画幅定格与比例适配随拍",
                voice: "克制诚实",
                why: heroFrame.aspectRatio > 1.12
                    ? "主角为横幅画面，横向舒展占据主视觉，配图按原比例顺排"
                    : "主角为竖幅画面，纵向立住主视觉，配图按原比例沿侧栏承接",
                axes: ArtboardDirectionAxes(
                    layout: heroFrame.aspectRatio > 1.12 ? "横幅主角+比例适配底栏" : "竖幅主角+比例适配侧栏",
                    palette: paletteSpec.name,
                    type: "细宋刊头 + 苹方旁注 + 等宽微注",
                    material: paletteSpec.materialLabel,
                    density: effectiveDensity,
                    voice: "独立出版"
                )
            )

        case .fromStart:
            built = buildFromStartNodes(ctx)
            direction = ArtboardDirection(
                title: "序幕长卷",
                concept: "按真实先后展开的连续比例分镜",
                voice: "叙事分镜",
                why: "保留真实时间先后，按每张原比例舒展排布并放大主角停顿",
                axes: ArtboardDirectionAxes(
                    layout: "时间线连续分镜 · 主角停顿放大",
                    palette: paletteSpec.name,
                    type: "细宋标题 + 苹方旁注",
                    material: paletteSpec.materialLabel,
                    density: effectiveDensity,
                    voice: "胶片分镜"
                )
            )

        case .magazinePage:
            built = buildMagazinePageNodes(ctx)
            direction = ArtboardDirection(
                title: "素棉书页",
                concept: selectedFrames.count == 1 ? "暖棉纸居中留白与无框编目边注" : "暖棉纸非对称出版展陈",
                voice: "零印出版",
                why: "暖棉压纹纸托住画面，克制留白与显影铜编目边注呈现独立摄影书手感",
                axes: ArtboardDirectionAxes(
                    layout: selectedFrames.count == 1 ? "暖棉纸居中留白" : "暖棉纸非对称陈列",
                    palette: paletteSpec.name,
                    type: "克制宋体 + 显影铜编目边注",
                    material: paletteSpec.materialLabel,
                    density: effectiveDensity,
                    voice: "素棉日刊"
                )
            )

        case .daylightEditorial:
            built = buildDaylightEditorialNodes(ctx)
            direction = ArtboardDirection(
                title: "日光画报",
                concept: selectedFrames.count == 1 ? "白瓷画报纸高明度清透单幅与极细排版线" : "白瓷画报纸清朗秩序网格展陈",
                voice: "日光出版",
                why: "高白涂布画报纸配自然清透显影曲线与极细排版线，让日常人像与餐桌鲜活透亮",
                axes: ArtboardDirectionAxes(
                    layout: selectedFrames.count == 1 ? "白瓷画报居中呼吸留白" : "白瓷画报清朗秩序展陈",
                    palette: paletteSpec.name,
                    type: "现代衬线大标 + 极细排版线 + 克制边注",
                    material: paletteSpec.materialLabel,
                    density: effectiveDensity,
                    voice: "日光画报"
                )
            )

        case .coverBleed:
            built = buildCoverBleedNodes(ctx)
            direction = ArtboardDirection(
                title: "满幅封面",
                concept: "大画幅主视觉与底部胶片索引条",
                voice: "零印封面",
                why: "大画幅主图立住首封统治力，多图时以底部齐边胶片索引条克制收录",
                axes: ArtboardDirectionAxes(
                    layout: selectedFrames.count == 1 ? "满幅单图封面" : "大画幅主图 + 底部胶片索引条",
                    palette: paletteSpec.name,
                    type: "细宋标题 + 显影铜编目",
                    material: paletteSpec.materialLabel,
                    density: effectiveDensity,
                    voice: "独立首封"
                )
            )

        case .atmosphericPlate:
            built = buildAtmosphericPlateNodes(ctx)
            direction = ArtboardDirection(
                title: "暗房相纸",
                concept: "低饱和雾面暗房底与无框显影铜编目边注",
                voice: "暗房黑刊",
                why: "低饱和深炭雾面相纸衬托胶片影调，配真实 EXIF 铭牌与显影铜边注",
                axes: ArtboardDirectionAxes(
                    layout: selectedFrames.count == 1 ? "雾面暗房单幅相纸" : "雾面暗房非对称展陈",
                    palette: paletteSpec.name,
                    type: "克制宋体 + 真实 EXIF 铭牌",
                    material: "深炭雾面相纸",
                    density: effectiveDensity,
                    voice: "暗房黑刊"
                )
            )

        case .colorField:
            built = buildColorFieldNodes(ctx)
            direction = ArtboardDirection(
                title: "期色对撞",
                concept: "主图提取当期色场与直角出血照片对撞",
                voice: "独立出版",
                why: "从主图提炼当期期色收束版面，保留干净呼吸空间与细腻纸纹",
                axes: ArtboardDirectionAxes(
                    layout: heroFrame.aspectRatio < 0.95 ? "左色场竖排 + 右出血照片" : "上色场 + 下出血照片",
                    palette: paletteSpec.name,
                    type: "克制宋体 + 等宽编目",
                    material: paletteSpec.materialLabel,
                    density: effectiveDensity,
                    voice: "独立期刊"
                )
            )

        case .typologyGrid:
            built = buildTypologyGridNodes(ctx)
            direction = ArtboardDirection(
                title: "标本方阵",
                concept: "暖棉纸上完全等大的画廊标本方阵",
                voice: "标本图录",
                why: "统一居中紧裁成等大方阵或品字陈列，让日常随拍凭秩序感跃升为画廊作品",
                axes: ArtboardDirectionAxes(
                    layout: selectedFrames.count == 4 ? "2×2 等大方阵" : (selectedFrames.count == 3 ? "品字三联方阵" : "双联等大方阵"),
                    palette: paletteSpec.name,
                    type: "细宋对齐标题 + 编目微注",
                    material: paletteSpec.materialLabel,
                    density: effectiveDensity,
                    voice: "标本图录"
                )
            )

        case .cinemaSequence:
            built = buildCinemaSequenceNodes(ctx)
            direction = ArtboardDirection(
                title: "电影分镜",
                concept: "深炭影院底 2.39:1 宽银幕叠帧与电影胶片光晕颗粒",
                voice: "宽银幕电影",
                why: "纯黑影院底纵向叠放 2.39:1 宽银幕画幅，搭配胶片红橙光晕、颗粒与克制白色微字幕",
                axes: ArtboardDirectionAxes(
                    layout: "2.39:1 宽银幕分镜叠帧",
                    palette: paletteSpec.name,
                    type: "影院反白标题 + 电影字幕微注",
                    material: "哑光影院黑底",
                    density: .balanced,
                    voice: "电影分镜"
                )
            )

        case .polaroidNote:
            built = buildPolaroidNoteNodes(ctx)
            direction = ArtboardDirection(
                title: "白边拍立得",
                concept: "洁净白边冲印相纸与比例适配主次排布",
                voice: "冲印手记",
                why: "保留纯粹白边相纸质感并按原图比例匹配内窗，去除一切廉价模板符号",
                axes: ArtboardDirectionAxes(
                    layout: "比例适配白边相纸 · 主次分明",
                    palette: paletteSpec.name,
                    type: "粗宋主标 + 楷体边注",
                    material: "绒面冲印纸",
                    density: .airy,
                    voice: "冲印边注"
                )
            )

        case .editorialDiptych:
            built = buildEditorialDiptychNodes(ctx)
            direction = ArtboardDirection(
                title: "双联画册",
                concept: "高占比主视觉与满宽比例附图带，彻底消灭左下死角",
                voice: "独立画册",
                why: "大主图主导画面，副图按真实画幅铺满节奏带并拉开图文尺度反差",
                axes: ArtboardDirectionAxes(
                    layout: "高占比主图 + 满宽比例适配副条",
                    palette: paletteSpec.name,
                    type: "粗宋刊头 + 精密微注",
                    material: paletteSpec.materialLabel,
                    density: .airy,
                    voice: "画册对页"
                )
            )

        case .contactSheet:
            built = buildContactSheetNodes(ctx)
            direction = ArtboardDirection(
                title: "胶片印样",
                concept: "暗房精印宽画幅主格与比例适配底片条带",
                voice: "暗房精印",
                why: "深色暗房纸托起夜景与光晕，按真实横竖比排布附图且不加假齿孔与虚线圈",
                axes: ArtboardDirectionAxes(
                    layout: "暗房大主格 + 比例适配底片条带",
                    palette: paletteSpec.name,
                    type: "粗宋反白标题 + 等宽微注",
                    material: "哑光暗房纸",
                    density: .balanced,
                    voice: "暗房精印"
                )
            )
        }

        let designSystem = buildDesignSystem(for: paletteSpec, layoutKind: layoutKind)
        let docId = "real_\(snapshot.tripId)_\(layoutKind.rawValue)_r\(snapshot.projectRevision)_t\(draft.toneVariantIndex)"
        let document = ArtboardDocument(
            id: docId,
            direction: direction,
            canvas: ArtboardCanvas(
                width: canvasWidth,
                height: canvasHeight,
                publishMode: .carousel34,
                background: "paper",
                safeInset: 44
            ),
            designSystem: designSystem,
            nodes: built.nodes
        )

        let rawSig = (hashParts + [draft.draftSignature, heroFrame.assetToken, activeTitle ?? "", paletteSpec.name]).joined(separator: "||")
        let sigDigest = SHA256.hash(data: Data(rawSig.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let cacheKey = ArtboardRenderCacheKey(
            projectId: snapshot.tripId,
            projectRevision: snapshot.projectRevision,
            documentId: docId,
            scale: 1.0,
            contentSignature: sigDigest
        )

        return RealPhotoArtboardOutput(
            document: document,
            assets: assets,
            layoutKind: layoutKind,
            includedTokens: selectedFrames.map(\.assetToken),
            heroToken: heroFrame.assetToken,
            photoNodeTokenMap: built.photoMap,
            textNodeBindingMap: built.textMap,
            cacheKey: cacheKey,
            usesAuthenticDate: authenticDate != nil,
            usedToneName: paletteSpec.name,
            detectedScene: detectedScene,
            bindContext: .empty,
            isDirectorCurated: false,
            suggestedTitles: suggestedTitles
        )
    }

    // MARK: - Verified Vision 2.5D Depth Matte Pre-Flight

    struct VerifiedHeroMatte {
        let isAvailable: Bool
        let mode: ArtboardMatteMode
        let upperBandCoverage: Double
        let lowerBandCoverage: Double
        let mask: CGImage?
        let haloRisk: Double

        init(
            isAvailable: Bool,
            mode: ArtboardMatteMode,
            upperBandCoverage: Double,
            lowerBandCoverage: Double,
            mask: CGImage?,
            haloRisk: Double = 0.0
        ) {
            self.isAvailable = isAvailable
            self.mode = mode
            self.upperBandCoverage = upperBandCoverage
            self.lowerBandCoverage = lowerBandCoverage
            self.mask = mask
            self.haloRisk = haloRisk
        }
    }

    static func resolveVerifiedHeroMatte(
        heroFrame: SemanticFrame,
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) -> VerifiedHeroMatte {
        guard heroFrame.sharpnessScore >= 0.30 else {
            return VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: 0, lowerBandCoverage: 0, mask: nil, haloRisk: 1.0)
        }
        guard let cg = imageProvider?(heroFrame.assetToken) ?? assetStore.loadDownsampledCGImage(for: heroFrame.assetToken, tier: .display) else {
            return VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: 0, lowerBandCoverage: 0, mask: nil, haloRisk: 1.0)
        }
        let preferred: ArtboardMatteMode = (heroFrame.containsPortrait == true) ? .person : .subject
        let check = ArtboardNativeRenderer.shared.checkForegroundMatteAvailability(for: cg, preferredMode: preferred)
        guard check.isAvailable, let q = check.quality, q.isCleanForCutout, q.haloRisk <= 0.42, let mask = check.mask else {
            return VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: 0, lowerBandCoverage: 0, mask: nil, haloRisk: check.quality?.haloRisk ?? 1.0)
        }
        guard q.upperBandCoverage >= 0.04 && q.upperBandCoverage <= 0.72 else {
            return VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: q.upperBandCoverage, lowerBandCoverage: q.lowerBandCoverage, mask: nil, haloRisk: q.haloRisk)
        }
        return VerifiedHeroMatte(
            isAvailable: true,
            mode: check.resolvedMode,
            upperBandCoverage: q.upperBandCoverage,
            lowerBandCoverage: q.lowerBandCoverage,
            mask: mask,
            haloRisk: q.haloRisk
        )
    }

    // MARK: - Curated Document Hydration

    private static func hydrateCuratedArtboard(
        _ rawDoc: ArtboardDocument,
        from snapshot: FolioSnapshot,
        detectedScene: RealPhotoSceneDetection,
        draft: RealPhotoArtboardDraft,
        enforceLockedHero: Bool = true,
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) -> RealPhotoArtboardOutput? {
        let eligibleByToken = Dictionary(uniqueKeysWithValues: snapshot.eligibleFrames.map { ($0.assetToken, $0) })
        guard !eligibleByToken.isEmpty else { return nil }

        let customTitleTrimmed: String? = {
            let t = draft.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return t.isEmpty ? nil : t
        }()
        let customFootTrimmed: String? = {
            let f = draft.customFootNote?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return f.isEmpty ? nil : f
        }()
        let activeNotesByToken: [String: String] = draft.notesByAssetToken.reduce(into: [:]) { acc, pair in
            let cleaned = pair.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty { acc[pair.key] = cleaned }
        }

        var photoMap: [String: String] = [:]
        var photoRectByToken: [String: CGRect] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]
        var referencedTokens: [String] = []
        var seenTokens = Set<String>()
        var primaryHeroToken: String?
        var photoSeq = 0
        var textSeq = 0
        var missingEligibleAsset = false
        var satisfiedNoteTokens = Set<String>()

        func hydrateNodes(_ nodes: [ArtboardNode], groupOffset: CGPoint) -> [ArtboardNode] {
            nodes.map { node in
                switch node {
                case .photo(var p):
                    guard let frame = eligibleByToken[p.asset] else {
                        missingEligibleAsset = true
                        return .photo(p)
                    }
                    photoSeq += 1
                    let nodeId = p.id ?? "curated_photo_\(photoSeq)"
                    p.id = nodeId
                    photoMap[nodeId] = p.asset
                    if photoRectByToken[p.asset] == nil {
                        photoRectByToken[p.asset] = CGRect(
                            x: p.x + groupOffset.x,
                            y: p.y + groupOffset.y,
                            width: p.w,
                            height: p.h
                        )
                    }
                    if seenTokens.insert(p.asset).inserted {
                        referencedTokens.append(p.asset)
                    }
                    if p.role == .hero && p.matte != .person && p.matte != .subject && primaryHeroToken == nil {
                        primaryHeroToken = p.asset
                    }
                    let isMono = snapshot.monochromeAssets.contains(p.asset)
                    if let localGrade = photoGrade(for: frame, isMono: isMono) {
                        p.grade = localGrade
                    }
                    let framing = draft.framingOverride(for: p.asset)
                    if framing.mode != .auto {
                        p = Self.applyingFramingOverride(framing, to: p)
                    }
                    return .photo(p)
                case .text(var t):
                    textSeq += 1
                    let nodeId = t.id ?? "curated_text_\(textSeq)"
                    t.id = nodeId
                    if nodeId.hasPrefix("note::") {
                        let tok = String(nodeId.dropFirst("note::".count))
                        if let updatedNote = activeNotesByToken[tok] {
                            t.text = updatedNote
                            textMap[nodeId] = .photoNote(assetToken: tok)
                            satisfiedNoteTokens.insert(tok)
                        }
                    } else if t.bind?.key == .userTitle || t.role == .headline || t.role == .title {
                        if !textMap.values.contains(.posterTitle) {
                            textMap[nodeId] = .posterTitle
                            if let customTitleTrimmed {
                                t.text = customTitleTrimmed
                            }
                        }
                    } else if (t.bind?.key == .userPlace || t.role == .caption) && !textMap.values.contains(.footNote) {
                        textMap[nodeId] = .footNote
                        if let customFootTrimmed {
                            t.text = customFootTrimmed
                        }
                    }
                    return .text(t)
                case .group(var g):
                    let nextOffset = CGPoint(x: groupOffset.x + (g.x ?? 0), y: groupOffset.y + (g.y ?? 0))
                    g.children = hydrateNodes(g.children, groupOffset: nextOffset)
                    return .group(g)
                default:
                    return node
                }
            }
        }

        var doc = rawDoc
        doc.nodes = hydrateNodes(doc.nodes, groupOffset: .zero)
        guard !missingEligibleAsset, !referencedTokens.isEmpty else { return nil }

        let fallbackNoteStyleKey: String = {
            if doc.designSystem.fonts["note"] != nil { return "note" }
            if doc.designSystem.fonts["body"] != nil { return "body" }
            if doc.designSystem.fonts["caption"] != nil { return "caption" }
            return doc.designSystem.fonts.keys.sorted().first ?? "body"
        }()
        if doc.designSystem.fonts[fallbackNoteStyleKey] == nil {
            doc.designSystem.fonts[fallbackNoteStyleKey] = ArtboardFontStyle(
                family: .PingFangSC,
                weight: .regular,
                size: 24,
                lineHeight: 1.36,
                fill: doc.designSystem.palette["ink"] != nil ? "ink" : "#221E1A"
            )
        }
        for tok in referencedTokens where !satisfiedNoteTokens.contains(tok) {
            guard let noteText = activeNotesByToken[tok],
                  let pRect = photoRectByToken[tok]
            else { continue }
            let nid = "note::\(tok)"
            let noteW = max(220, min(doc.canvas.width - 96, Double(pRect.width)))
            let noteX = max(48, min(doc.canvas.width - 48 - noteW, Double(pRect.minX)))
            var noteY = min(doc.canvas.height - 88, Double(pRect.maxY) + 12)
            let candidateRect = CGRect(x: noteX, y: noteY, width: noteW, height: 48)
            let collidesOtherPhoto = photoRectByToken.contains { otherTok, otherRect in
                otherTok != tok && candidateRect.intersects(otherRect.insetBy(dx: -4, dy: -4))
            }
            if collidesOtherPhoto, let lowestBottom = photoRectByToken.values.map(\.maxY).max() {
                noteY = min(doc.canvas.height - 72, Double(lowestBottom) + 16)
            }
            doc.nodes.append(.text(ArtboardTextNode(
                id: nid,
                role: .caption,
                x: noteX,
                y: noteY,
                w: noteW,
                h: 48,
                text: noteText,
                style: fallbackNoteStyleKey,
                align: .start,
                vAlign: .top,
                maxLines: 2
            )))
            textMap[nid] = .photoNote(assetToken: tok)
        }

        let heroToken = primaryHeroToken ?? referencedTokens[0]
        if enforceLockedHero,
           let pinned = snapshot.userLockedCoverToken,
           eligibleByToken[pinned] != nil,
           heroToken != pinned
        {
            return nil
        }

        let referencedFrames = referencedTokens.compactMap { eligibleByToken[$0] }
        var assets: [String: ArtboardAssetMeta] = [:]
        var hashParts: [String] = []

        for frame in referencedFrames {
            let token = frame.assetToken
            let meta = snapshot.frameLocalMetadata[token]
            let pxSize: CGSize = {
                if let customImg = imageProvider?(token) {
                    return CGSize(width: customImg.width, height: customImg.height)
                }
                if let dims = assetStore.pixelDimensions(for: token) {
                    return dims
                }
                let ratio = max(0.35, min(3.0, frame.aspectRatio))
                return ratio >= 1
                    ? CGSize(width: 1600, height: (1600.0 / ratio).rounded())
                    : CGSize(width: (1600.0 * ratio).rounded(), height: 1600)
            }()

            var faceBoxes: [ArtboardFaceBox] = meta?.detectedFaceBoxes ?? []
            if faceBoxes.isEmpty && (meta?.detectedFaceCount ?? 0) > 0 {
                if let cg = imageProvider?(token) ?? assetStore.loadDownsampledCGImage(for: token, tier: .analysis) {
                    faceBoxes = ArtboardConstraintSolver.detectFacesWithVision(cgImage: cg)
                }
            }
            let salient = [
                ArtboardSalientBox(
                    label: "subject",
                    box: [frame.saliencyBox.x, frame.saliencyBox.y, frame.saliencyBox.width, frame.saliencyBox.height]
                ),
            ]
            assets[token] = ArtboardAssetMeta(
                file: token,
                pixelSize: [max(1, Int(pxSize.width.rounded())), max(1, Int(pxSize.height.rounded()))],
                originalPixelSize: [max(1, Int(pxSize.width.rounded())), max(1, Int(pxSize.height.rounded()))],
                faces: faceBoxes,
                salient: salient,
                observed: Array(frame.semanticTags.prefix(6))
            )
            let cHash = assetStore.contentHash(for: token) ?? token
            let gradeStr = gradeSignature(for: frame, isMono: snapshot.monochromeAssets.contains(token))
            hashParts.append("\(token):\(cHash):\(Int(pxSize.width))x\(Int(pxSize.height)):\(gradeStr)")
        }

        guard ArtboardValidator.validate(document: doc, assets: assets).isValid else {
            return nil
        }

        let authenticDate = resolveAuthenticPosterDate(
            frames: referencedFrames,
            heroToken: heroToken,
            localMetadata: snapshot.frameLocalMetadata,
            assetStore: assetStore
        )
        let userTitle: String? = {
            if let customTitleTrimmed { return customTitleTrimmed }
            if draft.hideAutoTitle { return nil }
            if let anchor = snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines), !anchor.isEmpty {
                return anchor
            }
            return nil
        }()
        let bindContext = ArtboardBindContext(
            exifDate: authenticDate,
            userPlace: customFootTrimmed,
            userTitle: userTitle,
            peopleCount: nil
        )

        let heroFrame = referencedFrames.first(where: { $0.assetToken == heroToken }) ?? referencedFrames[0]
        let suggestedTitles = generateFactualTitleCandidates(
            frames: referencedFrames,
            heroFrame: heroFrame,
            localMetadata: snapshot.frameLocalMetadata,
            authenticDate: authenticDate,
            detectedScene: detectedScene
        )

        let inferredLayout = RealPhotoArtboardLayoutKind.fromProtocolIdentifier(doc.direction.axes.layout) ?? draft.layoutKind
        let docBytesCount = (try? JSONEncoder().encode(doc).count) ?? doc.nodes.count
        let rawSig = (hashParts + [doc.id, "\(docBytesCount)", draft.draftSignature, userTitle ?? "", authenticDate.map(formatAuthenticDateTime) ?? ""]).joined(separator: "||")
        let sigDigest = SHA256.hash(data: Data(rawSig.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let cacheKey = ArtboardRenderCacheKey(
            projectId: snapshot.tripId,
            projectRevision: snapshot.projectRevision,
            documentId: doc.id,
            scale: 1.0,
            contentSignature: sigDigest
        )

        return RealPhotoArtboardOutput(
            document: doc,
            assets: assets,
            layoutKind: inferredLayout,
            includedTokens: referencedTokens,
            heroToken: heroToken,
            photoNodeTokenMap: photoMap,
            textNodeBindingMap: textMap,
            cacheKey: cacheKey,
            usesAuthenticDate: authenticDate != nil,
            usedToneName: doc.direction.axes.palette,
            detectedScene: detectedScene,
            bindContext: bindContext,
            isDirectorCurated: true,
            suggestedTitles: suggestedTitles
        )
    }

    // MARK: - Strict Render & Export

    public static func render(
        output: RealPhotoArtboardOutput,
        scale: Double = 0.85,
        strict: Bool = true,
        preferAnalysisTier: Bool = false,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> (image: CGImage?, report: ArtboardSolverResult) {
        let tier: AssetRenderTier = {
            if preferAnalysisTier || scale <= 0.45 { return .analysis }
            return scale >= 0.95 ? .export : .display
        }()
        let provider: (String) -> CGImage? = { fileKey in
            if let custom = imageProvider {
                return custom(fileKey)
            }
            return assetStore.loadDownsampledCGImage(for: fileKey, tier: tier)
        }
        let pageKey = ArtboardRenderCacheKey(
            projectId: output.cacheKey.projectId,
            projectRevision: output.cacheKey.projectRevision,
            documentId: output.document.id,
            scale: scale,
            contentSignature: output.cacheKey.contentSignature
        )
        return ArtboardNativeRenderer.shared.solveAndRender(
            document: output.document,
            assets: output.assets,
            imageProvider: provider,
            bindContext: output.bindContext,
            scale: scale,
            allowPlaceholderFallback: !strict,
            allowAutoBadge: false,
            cacheNamespace: pageKey.namespaceString
        )
    }

    public static func exportStrict1200x1600JPEG(
        from snapshot: FolioSnapshot,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> (fileURL: URL, data: Data, report: ArtboardSolverResult)? {
        guard let output = buildArtboard(from: snapshot, assetStore: assetStore, imageProvider: imageProvider) else {
            return nil
        }
        let (cgOpt, report) = render(
            output: output,
            scale: 1.0,
            strict: true,
            assetStore: assetStore,
            imageProvider: imageProvider
        )
        guard let cg = cgOpt,
              report.unresolvedViolations.isEmpty,
              let jpegData = ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: cg, quality: 0.93)
        else {
            return nil
        }

        let exportDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroExports", isDirectory: true)
            .appendingPathComponent("Artboard-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
            let fileURL = exportDir.appendingPathComponent("foliozero-artboard-\(output.layoutKind.rawValue).jpg")
            try jpegData.write(to: fileURL, options: [.atomic])
            return (fileURL, jpegData, report)
        } catch {
            return nil
        }
    }

    /// Unified exported artifact produced strictly according to `snapshot.publishMode`.
    /// Shared by Gallery Wall quick share, stage direct share, and save-to-Photos export.
    public struct ResolvedExportArtifact: Sendable {
        public let mode: PublishMode
        public let fileURLs: [URL]
        public let itemCount: Int
        public let unitLabel: String

        public init(mode: PublishMode, fileURLs: [URL], itemCount: Int, unitLabel: String) {
            self.mode = mode
            self.fileURLs = fileURLs
            self.itemCount = itemCount
            self.unitLabel = unitLabel
        }
    }

    public enum UnifiedExportError: LocalizedError, Sendable {
        case singleArtboardFailed
        case multiPageDeckFailed

        public var errorDescription: String? {
            switch self {
            case .singleArtboardFailed:
                return fzL("renderer.error.artboard_audit")
            case .multiPageDeckFailed:
                return fzL("renderer.error.deck_audit")
            }
        }
    }

    /// Single source of truth for exporting a snapshot's active `publishMode`.
    /// - `deckShareMode == .carouselSplit`: Xiaohongshu / carousel 0px split pages (1200×1600 each).
    /// - `deckShareMode == .spreadMerged`: WeChat / chat sharing with cross-spreads merged into 2400×1600 wide plates.
    public static func exportArtifactForCurrentPublishMode(
        from snapshot: FolioSnapshot,
        deckShareMode: DeckShareLayoutMode = .carouselSplit,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) throws -> ResolvedExportArtifact {
        try Task.checkCancellation()
        try FolioGPUBackgroundGate.shared.requireForegroundForMetalExport(stage: fzL("gpu.stage.poster_export"))

        let dna = snapshot.computedStyleDNA()
        let paper = dna.paperTheme
        let activeFilm = snapshot.resolvedEffectiveFilmSetting()
        let activeFilmLUT: ArtboardFilmLUT? = activeFilm.intensityPercent > 0 ? activeFilm.filmLUT : nil
        let activeFilmScale = Double(activeFilm.intensityPercent) / 100.0

        switch snapshot.publishMode {
        case .artboardPoster:
            guard let exported = exportStrict1200x1600JPEG(
                from: snapshot,
                assetStore: assetStore,
                imageProvider: imageProvider
            ) else {
                throw UnifiedExportError.singleArtboardFailed
            }
            return ResolvedExportArtifact(
                mode: .artboardPoster,
                fileURLs: [exported.fileURL],
                itemCount: 1,
                unitLabel: fzL("export.unit.poster")
            )

        case .xiaohongshuCarousel:
            let hasNativeDeck = (snapshot.curatedArtboardDeck != nil && !(snapshot.curatedArtboardDeck?.pages.isEmpty ?? true))
                || shouldUseOfflineNativeDeck(for: snapshot)
            if hasNativeDeck {
                guard let exported = exportStrictDeck1200x1600JPEGs(
                    from: snapshot,
                    shareMode: deckShareMode,
                    assetStore: assetStore,
                    imageProvider: imageProvider
                ), !exported.fileURLs.isEmpty else {
                    throw UnifiedExportError.multiPageDeckFailed
                }
                return ResolvedExportArtifact(
                    mode: .xiaohongshuCarousel,
                    fileURLs: exported.fileURLs,
                    itemCount: exported.fileURLs.count,
                    unitLabel: deckShareMode == .spreadMerged ? fzL("export.unit.spread") : fzL("export.unit.zine_page")
                )
            } else {
                let slides = snapshot.plannedCarouselSlides()
                let isTriptych = slides.count == 1 && slides.first?.kind == .triptychPlate
                let useArtboardCover = snapshot.resolvedArtboardDraft().useAsCarouselCover && slides.count >= 2
                var coverOverride: CGImage?
                if useArtboardCover {
                    guard let output = buildArtboard(
                        from: snapshot,
                        assetStore: assetStore,
                        imageProvider: imageProvider
                    ) else {
                        throw DarkroomRenderer.ExportError.contextAllocationFailed
                    }
                    let (cg, report) = render(
                        output: output,
                        scale: 1.0,
                        strict: true,
                        assetStore: assetStore,
                        imageProvider: imageProvider
                    )
                    guard let cg, report.unresolvedViolations.isEmpty else {
                        throw DarkroomRenderer.ExportError.contextAllocationFailed
                    }
                    coverOverride = cg
                }
                let result = try DarkroomRenderer.shared.exportEditorialCarouselBatch(
                    slides: slides,
                    monochromeAssets: snapshot.monochromeAssets,
                    isDarkTheme: paper.isDark,
                    styleDNA: dna,
                    coverOverrideCGImage: coverOverride,
                    filmLUT: activeFilmLUT,
                    filmIntensityScale: activeFilmScale,
                    assetStore: assetStore
                )
                return ResolvedExportArtifact(
                    mode: .xiaohongshuCarousel,
                    fileURLs: result.allFileURLs,
                    itemCount: result.slides.count,
                    unitLabel: isTriptych ? fzL("export.unit.plate") : fzL("export.unit.page")
                )
            }

        case .momentsGrid:
            let cells = snapshot.plannedMomentsCells()
            let activeFilm = snapshot.resolvedEffectiveFilmSetting()
            let result = try DarkroomRenderer.shared.exportMomentsGridBatch(
                cells: cells,
                monochromeAssets: snapshot.monochromeAssets,
                isDarkTheme: paper.isDark,
                paperTheme: paper,
                preserveNaturalAspectForSingle: cells.count == 1,
                filmLUT: activeFilm.filmLUT,
                filmIntensityScale: Double(activeFilm.intensityPercent) / 100.0,
                assetStore: assetStore
            )
            return ResolvedExportArtifact(
                mode: .momentsGrid,
                fileURLs: result.allFileURLs,
                itemCount: result.tiles.count,
                unitLabel: fzL("export.unit.photo")
            )

        case .longFormZine:
            let plan = DarkroomRenderer.PrintPlan.build(
                from: snapshot,
                isDarkTheme: paper.isDark,
                paperTheme: paper
            )
            let heroProps = snapshot.components[snapshot.rootComponentId]?.props ?? [:]
            let config = DarkroomRenderer.ExportConfiguration(
                title: heroProps["title"]?.stringValue ?? snapshot.title,
                subtitle: "",
                issueLabel: plan.issueLabel,
                editorialNote: "",
                paletteHexes: snapshot.palette,
                frames: snapshot.frames,
                isDarkTheme: paper.isDark,
                printPlan: plan,
                filmLUT: activeFilmLUT,
                filmIntensityScale: activeFilmScale
            )
            let result = try DarkroomRenderer.shared.exportEditorialPoster2048(
                config: config,
                assetStore: assetStore
            )
            return ResolvedExportArtifact(
                mode: .longFormZine,
                fileURLs: [result.fileURL],
                itemCount: 1,
                unitLabel: fzL("export.unit.strip")
            )
        }
    }

    public static func buildCuratedDeckOutputs(
        from snapshot: FolioSnapshot,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> [RealPhotoArtboardOutput]? {
        guard let deck = snapshot.curatedArtboardDeck, !deck.pages.isEmpty else { return nil }
        let detectedScene = detectScene(from: snapshot)
        let draft = snapshot.resolvedArtboardDraft()
        var outputs: [RealPhotoArtboardOutput] = []
        for (idx, pageDoc) in deck.pages.enumerated() {
            guard let hydrated = hydrateCuratedArtboard(
                pageDoc,
                from: snapshot,
                detectedScene: detectedScene,
                draft: draft,
                enforceLockedHero: idx == 0,
                assetStore: assetStore,
                imageProvider: imageProvider
            ) else {
                return nil
            }
            outputs.append(hydrated)
        }
        return outputs
    }

    public static func exportStrictCuratedDeck1200x1600JPEGs(
        from snapshot: FolioSnapshot,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> (fileURLs: [URL], datas: [Data], reports: [ArtboardSolverResult])? {
        guard let outputs = buildCuratedDeckOutputs(
            from: snapshot,
            assetStore: assetStore,
            imageProvider: imageProvider
        ), !outputs.isEmpty else {
            return nil
        }

        let exportDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroExports", isDirectory: true)
            .appendingPathComponent("ArtboardDeck-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        } catch {
            return nil
        }

        var urls: [URL] = []
        var datas: [Data] = []
        var reports: [ArtboardSolverResult] = []

        for (idx, pageOut) in outputs.enumerated() {
            if Task.isCancelled || !FolioGPUBackgroundGate.shared.canSubmitMetalWork {
                try? FileManager.default.removeItem(at: exportDir)
                return nil
            }
            let (cgOpt, report) = render(
                output: pageOut,
                scale: 1.0,
                strict: true,
                assetStore: assetStore,
                imageProvider: imageProvider
            )
            guard let cg = cgOpt,
                  report.unresolvedViolations.isEmpty,
                  let jpegData = ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: cg, quality: 0.93)
            else {
                try? FileManager.default.removeItem(at: exportDir)
                return nil
            }
            let fileURL = exportDir.appendingPathComponent(String(format: "foliozero-deck-p%02d.jpg", idx + 1))
            do {
                try jpegData.write(to: fileURL, options: [.atomic])
            } catch {
                try? FileManager.default.removeItem(at: exportDir)
                return nil
            }
            urls.append(fileURL)
            datas.append(jpegData)
            reports.append(report)
        }
        return (urls, datas, reports)
    }

    // MARK: - Interactive Hit-Testing

    public static func hitTestPhotoToken(
        atNormalizedPoint normalized: CGPoint,
        in solvedDoc: ArtboardDocument,
        tokenMap: [String: String]
    ) -> String? {
        let pt = CGPoint(
            x: normalized.x * solvedDoc.canvas.width,
            y: normalized.y * solvedDoc.canvas.height
        )
        var matched: String?
        func walk(_ nodes: [ArtboardNode], offset: CGPoint) {
            for node in nodes {
                switch node {
                case .group(let g):
                    walk(g.children, offset: CGPoint(x: offset.x + (g.x ?? 0), y: offset.y + (g.y ?? 0)))
                case .photo(let p):
                    let rect = CGRect(x: p.x + offset.x, y: p.y + offset.y, width: p.w, height: p.h)
                    if rect.contains(pt), let id = p.id, let token = tokenMap[id] {
                        matched = token
                    }
                default:
                    break
                }
            }
        }
        walk(solvedDoc.nodes, offset: .zero)
        return matched
    }

    public static func hitTestEditableText(
        atNormalizedPoint normalized: CGPoint,
        in solvedDoc: ArtboardDocument,
        bindingMap: [String: ArtboardEditableTextTarget]
    ) -> (nodeId: String, target: ArtboardEditableTextTarget, currentText: String)? {
        let pt = CGPoint(
            x: normalized.x * solvedDoc.canvas.width,
            y: normalized.y * solvedDoc.canvas.height
        )
        var matched: (String, ArtboardEditableTextTarget, String)?
        func walk(_ nodes: [ArtboardNode], offset: CGPoint) {
            for node in nodes {
                switch node {
                case .group(let g):
                    walk(g.children, offset: CGPoint(x: offset.x + (g.x ?? 0), y: offset.y + (g.y ?? 0)))
                case .text(let t):
                    guard let id = t.id, let target = bindingMap[id] else { continue }
                    let rect = CGRect(x: t.x + offset.x, y: t.y + offset.y, width: t.w, height: t.h).insetBy(dx: -18, dy: -16)
                    if rect.contains(pt) {
                        matched = (id, target, t.text)
                    }
                default:
                    break
                }
            }
        }
        walk(solvedDoc.nodes, offset: .zero)
        return matched
    }

    public static func photoRectsByToken(
        in solvedDoc: ArtboardDocument,
        tokenMap: [String: String]
    ) -> [String: CGRect] {
        var out: [String: CGRect] = [:]
        func walk(_ nodes: [ArtboardNode], offset: CGPoint) {
            for node in nodes {
                switch node {
                case .group(let g):
                    walk(g.children, offset: CGPoint(x: offset.x + (g.x ?? 0), y: offset.y + (g.y ?? 0)))
                case .photo(let p):
                    guard p.matte == nil || p.matte == ArtboardMatteMode.none, let id = p.id, let token = tokenMap[id] else { continue }
                    let (win, _) = ArtboardMaskGeometry.photoWindow(for: p)
                    out[token] = win.offsetBy(dx: offset.x, dy: offset.y)
                default:
                    break
                }
            }
        }
        walk(solvedDoc.nodes, offset: .zero)
        return out
    }

    // MARK: - Clean Gallery & Editorial Color Field Palette Derivation

    struct DerivedPaletteSpec {
        let name: String
        let materialLabel: String
        let isDark: Bool
        let paperHex: String
        let cardHex: String
        let tapeHex: String
        let inkHex: String
        let mutedHex: String
        let ruleHex: String
        let accentHex: String
        let colorFieldHex: String
        let colorFieldInkHex: String
        let colorFieldMutedHex: String
    }

    private struct EditorialColorFieldPigment {
        let bgHex: String
        let inkHex: String
        let mutedHex: String
        let name: String
    }

    /// Extracts hero's most distinctive chromatic hue and clamps it to a magazine-grade Color Field pigment
    /// (Cobalt Blue, Caramel Amber, Forest Green, Terracotta Red, Charcoal Teal, Deep Plum) with guaranteed WCAG >= 5.5:1 text legibility.
    private static func extractEditorialColorFieldPigment(
        from heroFrame: SemanticFrame,
        fallbackWarm: Bool,
        alternateShift: Int = 0
    ) -> EditorialColorFieldPigment {
        let curatedPigments: [EditorialColorFieldPigment] = [
            EditorialColorFieldPigment(bgHex: "#1B4978", inkHex: "#FAF8F4", mutedHex: "#C6D8EA", name: "钴蓝色场"),
            EditorialColorFieldPigment(bgHex: "#9A3B24", inkHex: "#FAF6EE", mutedHex: "#F0CFC5", name: "陶土色场"),
            EditorialColorFieldPigment(bgHex: "#1F4430", inkHex: "#F6F4EC", mutedHex: "#C0D5C6", name: "森绿色场"),
            EditorialColorFieldPigment(bgHex: "#965018", inkHex: "#FFF8EE", mutedHex: "#F2DEC5", name: "琥珀色场"),
            EditorialColorFieldPigment(bgHex: "#174B50", inkHex: "#F7F6F0", mutedHex: "#BCD6D8", name: "炭青色场"),
            EditorialColorFieldPigment(bgHex: "#86222B", inkHex: "#FAF6EE", mutedHex: "#EBC8CC", name: "绯红色场"),
            EditorialColorFieldPigment(bgHex: "#392652", inkHex: "#F8F5FA", mutedHex: "#CFC4DF", name: "暮紫色场"),
        ]

        var bestHue: Double?
        var bestChroma = 0.0
        for hex in heroFrame.dominantPalette.prefix(4) {
            guard let c = ArtboardColor.parse(hex) else { continue }
            let maxC = max(c.r, c.g, c.b)
            let minC = min(c.r, c.g, c.b)
            let delta = maxC - minC
            let lum = (maxC + minC) * 0.5
            guard delta >= 0.12 && lum >= 0.08 && lum <= 0.88 else { continue }
            if delta > bestChroma {
                bestChroma = delta
                var hue: Double = 0
                if maxC == c.r {
                    hue = 60.0 * (((c.g - c.b) / delta).truncatingRemainder(dividingBy: 6.0))
                } else if maxC == c.g {
                    hue = 60.0 * (((c.b - c.r) / delta) + 2.0)
                } else {
                    hue = 60.0 * (((c.r - c.g) / delta) + 4.0)
                }
                if hue < 0 { hue += 360.0 }
                bestHue = hue
            }
        }

        let baseIdx: Int
        if let hue = bestHue {
            switch hue {
            case 192..<248: baseIdx = 0
            case 152..<192: baseIdx = 4
            case 82..<152: baseIdx = 2
            case 38..<82: baseIdx = 3
            case 14..<38: baseIdx = 1
            case 248..<336: baseIdx = 6
            default: baseIdx = 5
            }
        } else {
            baseIdx = fallbackWarm ? 1 : 4
        }

        let shiftedIdx = ((baseIdx + alternateShift) % curatedPigments.count + curatedPigments.count) % curatedPigments.count
        return curatedPigments[shiftedIdx]
    }

    static func derivePalette(
        from frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        toneVariantIndex: Int,
        layoutKind: RealPhotoArtboardLayoutKind
    ) -> DerivedPaletteSpec {
        let allHexes = heroFrame.dominantPalette + frames.flatMap(\.dominantPalette)
        let swatches = Array(NSOrderedSet(array: allHexes).compactMap { $0 as? String }.prefix(5))

        var warmSum = 0.0
        var lumSum = 0.0
        var count = 0.0
        var bestAccentColor: ArtboardColor?
        var bestAccentChroma = 0.0

        for hex in swatches {
            guard let col = ArtboardColor.parse(hex) else { continue }
            warmSum += (col.r - col.b)
            lumSum += col.relativeLuminance
            count += 1
            let chroma = max(col.r, col.g, col.b) - min(col.r, col.g, col.b)
            if chroma > bestAccentChroma && col.relativeLuminance > 0.06 && col.relativeLuminance < 0.85 {
                bestAccentChroma = chroma
                bestAccentColor = col
            }
        }

        let avgWarm = count > 0 ? warmSum / count : 0.04
        let avgLum = count > 0 ? lumSum / count : 0.35
        let lowKeyCount = frames.filter { $0.toneProfile?.keyMood == .lowKey || $0.sceneCategory == .nightScene }.count
        let isWarmMood = avgWarm >= 0.02
        let isDarkMood = (lowKeyCount * 2 >= max(1, frames.count) && avgLum < 0.26) || avgLum < 0.14

        // Fix Bug #3b: Every layout (including colorField / typologyGrid / magazinePage / cinemaSequence)
        // now produces 3 visually unmistakable material tiers across toneVariantIndex 0 -> 1 -> 2!
        let variant = ((toneVariantIndex % 3) + 3) % 3
        let pigmentShift: Int = (variant == 1) ? 1 : (variant == 2 ? 3 : 0)
        let pigment = extractEditorialColorFieldPigment(
            from: heroFrame,
            fallbackWarm: isWarmMood,
            alternateShift: pigmentShift
        )

        let useDark: Bool = {
            if variant == 2 { return true }
            if variant == 1 {
                // Cinema / ContactSheet shift to warm sepia darkroom in variant 1; light layouts shift to crisp cool mineral paper
                return layoutKind == .cinemaSequence || layoutKind == .contactSheet
            }
            if layoutKind == .cinemaSequence || layoutKind == .contactSheet || layoutKind == .atmosphericPlate {
                return true
            }
            if layoutKind == .magazinePage || layoutKind == .daylightEditorial || layoutKind == .typologyGrid || layoutKind == .colorField
                || layoutKind == .polaroidNote || layoutKind == .editorialDiptych
            {
                return false
            }
            return isDarkMood
        }()

        let paperHex: String
        let cardHex: String
        let tapeHex: String
        let inkHex: String
        let mutedHex: String
        let ruleHex: String
        let name: String
        let materialLabel: String

        if useDark {
            if layoutKind == .cinemaSequence || layoutKind == .contactSheet {
                if variant == 1 {
                    paperHex = "#1B1612"
                    cardHex = "#251F19"
                    name = "暖棕暗房"
                    materialLabel = "暖调暗房炭纸"
                } else if variant == 2 {
                    paperHex = "#0D1218"
                    cardHex = "#151D26"
                    name = "冷银影院"
                    materialLabel = "冷银深炭影院底"
                } else {
                    paperHex = "#0B0B0D"
                    cardHex = "#141418"
                    name = "影院深炭"
                    materialLabel = "哑光影院黑底"
                }
            } else if layoutKind == .atmosphericPlate {
                // Low-saturation matte darkroom archival paper (clean, never muddy blurred photo background)
                paperHex = variant == 1 ? "#1B1A18" : (variant == 2 ? "#111214" : "#151517")
                cardHex = "#1E1D1B"
                name = "暗房雾面纸"
                materialLabel = "低饱和深炭雾面相纸"
            } else {
                paperHex = isWarmMood ? "#141311" : "#111316"
                cardHex = isWarmMood ? "#1D1B18" : "#181B20"
                name = layoutKind == .colorField ? "\(pigment.name) · 暗纸" : (isWarmMood ? "暗房墨炭" : "静夜画廊")
                materialLabel = "哑光暗房炭纸"
            }
            tapeHex = "#C69C6D"
            inkHex = "#F5F2EC"
            mutedHex = "#B6B0A6"
            ruleHex = "#34302C"
        } else if variant == 1 {
            // Distinct Variant 1 for ALL light layouts: cool mineral gallery paper + shifted contrast pigment
            if layoutKind == .colorField {
                paperHex = "#ECEFED"
                cardHex = "#FAFBFA"
                tapeHex = "#B7C4BC"
                inkHex = "#161B1F"
                mutedHex = "#5A636B"
                ruleHex = "#D2D8D4"
                name = "\(pigment.name) · 矿石纸"
                materialLabel = "冷灰矿石铜版纸"
            } else if layoutKind == .typologyGrid {
                paperHex = "#EAECEB"
                cardHex = "#FFFFFF"
                tapeHex = "#BCC3BF"
                inkHex = "#171A1D"
                mutedHex = "#5B6168"
                ruleHex = "#D2D7D5"
                name = "冷灰标本纸"
                materialLabel = "冷灰画廊标本纸"
            } else if layoutKind == .daylightEditorial {
                paperHex = "#F3F5F7"
                cardHex = "#FFFFFF"
                tapeHex = "#CFD6DC"
                inkHex = "#141618"
                mutedHex = "#626870"
                ruleHex = "#DCE1E6"
                name = "冰瓷冷白纸"
                materialLabel = "冷白涂布画报纸"
            } else if layoutKind == .magazinePage {
                paperHex = "#EBEEEB"
                cardHex = "#FCFDFB"
                tapeHex = "#B8C4BA"
                inkHex = "#171B18"
                mutedHex = "#5A635D"
                ruleHex = "#D2D8D3"
                name = "清冷矿石纸"
                materialLabel = "日系清冷矿石棉纸"
            } else {
                paperHex = "#ECEFF0"
                cardHex = "#FFFFFF"
                tapeHex = "#BCC8C0"
                inkHex = "#171A1E"
                mutedHex = "#5A626C"
                ruleHex = "#D2D8DB"
                name = "冷白美术纸"
                materialLabel = "冷白棉纹美术纸"
            }
        } else if layoutKind == .daylightEditorial {
            // High-white coated editorial magazine stock (&Premium / Brutus aesthetic: #FAF9F6 crisp porcelain paper)
            paperHex = "#FAF9F6"
            cardHex = "#FFFFFF"
            tapeHex = "#E4E2DC"
            inkHex = "#151517"
            mutedHex = "#6E6D6A"
            ruleHex = "#E4E2DC"
            name = "白瓷画报纸"
            materialLabel = "高白涂布画报纸"
        } else if layoutKind == .colorField {
            paperHex = "#F7F4EC"
            cardHex = "#FCFBF8"
            tapeHex = "#D8B384"
            inkHex = "#17171A"
            mutedHex = "#62605C"
            ruleHex = "#DFDBD3"
            name = pigment.name
            materialLabel = "撞色哑光棉纹纸"
        } else if layoutKind == .typologyGrid {
            paperHex = "#FAF8F3"
            cardHex = "#FFFFFF"
            tapeHex = "#D8D4CC"
            inkHex = "#18181A"
            mutedHex = "#696660"
            ruleHex = "#E5E2DC"
            name = "画廊暖棉纸"
            materialLabel = "纯净画廊棉纹纸"
        } else if layoutKind == .magazinePage {
            paperHex = isWarmMood ? "#F5F1E9" : "#F3F0E9"
            cardHex = "#FCFBF8"
            tapeHex = "#D6D1C8"
            inkHex = "#1A1917"
            mutedHex = "#68645E"
            ruleHex = "#E2DFD8"
            name = isWarmMood ? "素棉暖纸" : "素棉原纸"
            materialLabel = "暖棉压纹纸"
        } else {
            paperHex = "#F8F5EE"
            cardHex = "#FFFFFF"
            tapeHex = "#DFB98B"
            inkHex = "#1E1A16"
            mutedHex = "#6A6157"
            ruleHex = "#E2DACD"
            name = "象牙棉纸"
            materialLabel = "象牙棉纹纸"
        }

        let paperCol = ArtboardColor.parse(paperHex) ?? .white
        let rawAccent = bestAccentColor ?? (useDark
            ? ArtboardColor(space: .displayP3, r: 0.88, g: 0.68, b: 0.44)
            : ArtboardColor(space: .displayP3, r: 0.68, g: 0.28, b: 0.18))
        let safeAccent: ArtboardColor = {
            if ArtboardColor.contrastRatio(rawAccent.relativeLuminance, paperCol.relativeLuminance) >= 4.6 {
                return rawAccent
            }
            if let adj = rawAccent.adjustedForContrast(against: paperCol.relativeLuminance, targetRatio: 4.8) {
                return adj.color
            }
            return ArtboardColor.parse(useDark ? "#E0AD72" : "#8F3620") ?? rawAccent
        }()

        return DerivedPaletteSpec(
            name: name,
            materialLabel: materialLabel,
            isDark: useDark,
            paperHex: paperHex,
            cardHex: cardHex,
            tapeHex: tapeHex,
            inkHex: inkHex,
            mutedHex: mutedHex,
            ruleHex: ruleHex,
            accentHex: safeAccent.cssString,
            colorFieldHex: pigment.bgHex,
            colorFieldInkHex: pigment.inkHex,
            colorFieldMutedHex: pigment.mutedHex
        )
    }

    static func buildDesignSystem(
        for spec: DerivedPaletteSpec,
        layoutKind: RealPhotoArtboardLayoutKind
    ) -> ArtboardDesignSystem {
        let symbols: [String: ArtboardNode] = [
            "tape": .rect(ArtboardRectNode(
                opacity: 0.42,
                role: .decor,
                x: -44,
                y: -11,
                w: 88,
                h: 22,
                r: 1,
                fill: "currentColor"
            )),
        ]

        // Natural soft scrim gradients + physical book-spine fold gutter gradients for cross-spread seams
        let gradients: [String: ArtboardGradient] = [
            "topScrim": ArtboardGradient(
                x1: 0, y1: 0, x2: 0, y2: 1,
                stops: [
                    ArtboardGradientStop(offset: 0.0, color: "#08080B", opacity: 0.72),
                    ArtboardGradientStop(offset: 0.56, color: "#08080B", opacity: 0.44),
                    ArtboardGradientStop(offset: 1.0, color: "#08080B", opacity: 0.0),
                ]
            ),
            "depthTopScrim": ArtboardGradient(
                x1: 0, y1: 0, x2: 0, y2: 1,
                stops: [
                    ArtboardGradientStop(offset: 0.0, color: "#08080B", opacity: 0.48),
                    ArtboardGradientStop(offset: 0.46, color: "#08080B", opacity: 0.22),
                    ArtboardGradientStop(offset: 1.0, color: "#08080B", opacity: 0.0),
                ]
            ),
            "bottomScrim": ArtboardGradient(
                x1: 0, y1: 0, x2: 0, y2: 1,
                stops: [
                    ArtboardGradientStop(offset: 0.0, color: "#08080B", opacity: 0.0),
                    ArtboardGradientStop(offset: 0.42, color: "#08080B", opacity: 0.42),
                    ArtboardGradientStop(offset: 1.0, color: "#08080B", opacity: 0.76),
                ]
            ),
            "spineLeft": ArtboardGradient(
                x1: 0, y1: 0, x2: 1, y2: 0,
                stops: [
                    ArtboardGradientStop(offset: 0.0, color: "#000000", opacity: 0.0),
                    ArtboardGradientStop(offset: 0.62, color: "#000000", opacity: 0.05),
                    ArtboardGradientStop(offset: 1.0, color: "#000000", opacity: 0.16),
                ]
            ),
            "spineRight": ArtboardGradient(
                x1: 0, y1: 0, x2: 1, y2: 0,
                stops: [
                    ArtboardGradientStop(offset: 0.0, color: "#000000", opacity: 0.15),
                    ArtboardGradientStop(offset: 0.08, color: "#FFFFFF", opacity: 0.06),
                    ArtboardGradientStop(offset: 0.45, color: "#000000", opacity: 0.05),
                    ArtboardGradientStop(offset: 1.0, color: "#000000", opacity: 0.0),
                ]
            ),
        ]

        var textures: [ArtboardCanvasTexture] = []
        // Tactile paper stock embossing: Daylight Press uses clean coated porcelain stock across cover, interiors, finale & colophon (zero warm cotton cast)
        let isDaylightPorcelainStock = (layoutKind == .daylightEditorial)
            || (spec.name == "白瓷画报纸")
            || (spec.name == "冰瓷冷白纸")
        if !spec.isDark {
            if isDaylightPorcelainStock {
                textures.append(ArtboardCanvasTexture(
                    kind: .paperFiber,
                    intensity: 0.07,
                    color: "#B6B3AC",
                    seed: 17,
                    layer: .under
                ))
            } else {
                textures.append(ArtboardCanvasTexture(
                    kind: .paperFiber,
                    intensity: 0.24,
                    color: "#766348",
                    seed: 13,
                    layer: .under
                ))
            }
        } else if layoutKind == .atmosphericPlate {
            textures.append(ArtboardCanvasTexture(
                kind: .paperFiber,
                intensity: 0.14,
                color: "#2C2925",
                seed: 19,
                layer: .under
            ))
        }
        textures.append(ArtboardCanvasTexture(
            kind: .filmGrain,
            intensity: (layoutKind == .cinemaSequence) ? 0.22 : (isDaylightPorcelainStock ? 0.05 : (spec.isDark ? 0.18 : 0.13)),
            seed: 29,
            layer: .over
        ))

        let copperHex = spec.isDark ? "#D9A066" : "#9A6736"

        return ArtboardDesignSystem(
            palette: [
                "paper": spec.paperHex,
                "card": spec.cardHex,
                "tape": spec.tapeHex,
                "ink": spec.inkHex,
                "muted": spec.mutedHex,
                "rule": spec.ruleHex,
                "accent": spec.accentHex,
                "copper": copperHex,
                "colorField": spec.colorFieldHex,
                "colorFieldInk": spec.colorFieldInkHex,
                "colorFieldMuted": spec.colorFieldMutedHex,
            ],
            gradients: gradients,
            fonts: [
                // Harmonized Chinese-Latin editorial typography: restrained Regular/Medium/SemiBold Songti pairing with InstrumentSerif
                "giant": ArtboardFontStyle(family: .SongtiSC, weight: .semibold, size: 136, letterSpacing: 2.4, lineHeight: 1.04, fill: "ink"),
                "masthead": ArtboardFontStyle(family: .SongtiSC, weight: .semibold, size: 108, letterSpacing: 2.6, lineHeight: 1.08, fill: "ink"),
                "lockupTitle": ArtboardFontStyle(family: .SongtiSC, weight: .medium, size: 54, letterSpacing: 2.6, lineHeight: 1.14, fill: "ink"),
                "latinItalicDisplay": ArtboardFontStyle(family: .InstrumentSerif, weight: .regular, italic: true, size: 132, letterSpacing: -1.8, lineHeight: 0.98, fill: "ink"),
                "lockupMicro": ArtboardFontStyle(family: .JetBrainsMono, weight: .medium, size: 12.5, letterSpacing: 2.6, lineHeight: 1.20, fill: "muted"),
                "title": ArtboardFontStyle(family: .SongtiSC, weight: .semibold, size: 68, letterSpacing: 2.2, lineHeight: 1.14, fill: "ink"),
                "galleryTitle": ArtboardFontStyle(family: .SongtiSC, weight: .medium, size: 48, letterSpacing: 2.8, lineHeight: 1.18, fill: "ink"),
                "serifTitle": ArtboardFontStyle(family: .SongtiSC, weight: .medium, size: 64, letterSpacing: 2.4, lineHeight: 1.16, fill: "ink"),
                "latinDisplay": ArtboardFontStyle(family: .InstrumentSerif, weight: .regular, size: 108, letterSpacing: 0.8, lineHeight: 1.04, fill: "ink"),
                "handTitle": ArtboardFontStyle(family: .SongtiSC, weight: .medium, size: 64, letterSpacing: 2.0, lineHeight: 1.16, fill: "ink"),
                "cinemaSub": ArtboardFontStyle(family: .SongtiSC, weight: .regular, size: 22, letterSpacing: 2.6, lineHeight: 1.30, fill: "#F2EFE9"),
                "cinemaSubLatin": ArtboardFontStyle(family: .InstrumentSerif, weight: .regular, italic: true, size: 19, letterSpacing: 1.2, lineHeight: 1.22, fill: "#C9C3B8"),
                "subtitle": ArtboardFontStyle(family: .PingFangSC, weight: .medium, size: 21, letterSpacing: 0.5, lineHeight: 1.36, fill: "ink"),
                "note": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 21, letterSpacing: 0.4, lineHeight: 1.38, fill: "ink"),
                "handNote": ArtboardFontStyle(family: .KaitiSC, weight: .regular, size: 21, letterSpacing: 0.5, lineHeight: 1.36, fill: "ink"),
                "caption": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 18, letterSpacing: 0.4, lineHeight: 1.34, fill: "muted"),
                "mono": ArtboardFontStyle(family: .JetBrainsMono, weight: .regular, size: 15, letterSpacing: 1.8, lineHeight: 1.22, fill: "muted"),
                "micro": ArtboardFontStyle(family: .JetBrainsMono, weight: .regular, size: 13, letterSpacing: 2.4, lineHeight: 1.20, fill: "muted"),
                "micro11": ArtboardFontStyle(family: .JetBrainsMono, weight: .regular, size: 11.5, letterSpacing: 2.6, lineHeight: 1.20, fill: "muted"),
                "monoAccent": ArtboardFontStyle(family: .JetBrainsMono, weight: .medium, size: 13, letterSpacing: 2.2, lineHeight: 1.20, fill: "copper"),
            ],
            symbols: symbols,
            textures: textures
        )
    }

    // MARK: - Shared Layout Context, Strict 2.5D Matte Gate & Smart Tight-Crop

    struct LayoutBuildContext {
        let frames: [SemanticFrame]
        let heroFrame: SemanticFrame
        let assets: [String: ArtboardAssetMeta]
        let snapshot: FolioSnapshot
        let paletteSpec: DerivedPaletteSpec
        let gradesByToken: [String: ArtboardPhotoGrade]
        let edgeClutterByToken: [String: Double]
        let activeTitle: String?
        let userFootNote: String?
        let authenticDate: Date?
        let notesByToken: [String: String]
        let heroMatte: VerifiedHeroMatte
        let layoutDensity: ArtboardDensity
        let preferVerticalTitle: Bool
        let issueLabel: String
        let deckTotalPhotoCount: Int?
        let deckTotalPageCount: Int?
        let hideAutoTitle: Bool
        let isCoverPage: Bool

        init(
            frames: [SemanticFrame],
            heroFrame: SemanticFrame,
            assets: [String: ArtboardAssetMeta],
            snapshot: FolioSnapshot,
            paletteSpec: DerivedPaletteSpec,
            gradesByToken: [String: ArtboardPhotoGrade],
            edgeClutterByToken: [String: Double],
            activeTitle: String?,
            userFootNote: String?,
            authenticDate: Date?,
            notesByToken: [String: String],
            heroMatte: VerifiedHeroMatte,
            layoutDensity: ArtboardDensity = .balanced,
            preferVerticalTitle: Bool = false,
            issueLabel: String = "No.001",
            deckTotalPhotoCount: Int? = nil,
            deckTotalPageCount: Int? = nil,
            hideAutoTitle: Bool = false,
            isCoverPage: Bool = false
        ) {
            self.frames = frames
            self.heroFrame = heroFrame
            self.assets = assets
            self.snapshot = snapshot
            self.paletteSpec = paletteSpec
            self.gradesByToken = gradesByToken
            self.edgeClutterByToken = edgeClutterByToken
            self.activeTitle = activeTitle
            self.userFootNote = userFootNote
            self.authenticDate = authenticDate
            self.notesByToken = notesByToken
            self.heroMatte = heroMatte
            self.layoutDensity = layoutDensity
            self.preferVerticalTitle = preferVerticalTitle
            self.issueLabel = issueLabel
            self.deckTotalPhotoCount = deckTotalPhotoCount
            self.deckTotalPageCount = deckTotalPageCount
            self.hideAutoTitle = hideAutoTitle
            self.isCoverPage = isCoverPage
        }

        /// Margin multiplier reflecting user's foreground density setting (`dense` 更满 / `balanced` 适中 / `airy` 更呼吸).
        var densityMarginScale: Double {
            switch layoutDensity {
            case .dense: return 0.72
            case .balanced: return 1.0
            case .airy: return 1.32
            }
        }

        func grade(for token: String) -> ArtboardPhotoGrade? {
            gradesByToken[token]
        }

        func hasFaces(_ token: String) -> Bool {
            !(assets[token]?.faces.isEmpty ?? true)
        }

        func edgeClutter(for token: String) -> Double {
            edgeClutterByToken[token] ?? 0.0
        }

        func framingOverride(for token: String) -> ArtboardPhotoFramingOverride {
            snapshot.resolvedArtboardDraft().framingOverride(for: token)
        }
    }

    struct BuiltLayout {
        let nodes: [ArtboardNode]
        let photoMap: [String: String]
        let textMap: [String: ArtboardEditableTextTarget]
    }

    /// Auditable result of the strict 4-guardrail 2.5D behind-subject depth matte gate:
    /// 1. Overall foreground occlusion strictly within `4.0% ... 20.0%`
    /// 2. Per-character max occlusion strictly `<= 36.0%` (prevents any single glyph becoming illegible)
    /// 3. Zero intersection with any `NormalizedFaceBox` core facial feature band (lower `82%` of face box)
    /// 4. Foreground cutout edge `haloRisk <= 0.42` (plus upper headroom `<= 0.42 * photoH` and `fontSize >= 100pt`)
    public struct DepthMattePlacementDecision: Sendable, Equatable {
        public let shouldPlaceBehindForeground: Bool
        public let titleY: Double?
        public let occlusionRatio: Double
        public let maxCharacterOcclusion: Double
        public let rejectionReason: String?

        public init(
            shouldPlaceBehindForeground: Bool,
            titleY: Double?,
            occlusionRatio: Double,
            maxCharacterOcclusion: Double = 0.0,
            rejectionReason: String?
        ) {
            self.shouldPlaceBehindForeground = shouldPlaceBehindForeground
            self.titleY = titleY
            self.occlusionRatio = occlusionRatio
            self.maxCharacterOcclusion = maxCharacterOcclusion
            self.rejectionReason = rejectionReason
        }
    }

    public static func evaluateDepthMattePlacement(
        heroRect: CGRect,
        titleX: Double,
        titleWidth: Double,
        titleText: String,
        fontSize: Double,
        titleHeight: Double,
        align: ArtboardTextAlign,
        heroFrame: SemanticFrame,
        asset: ArtboardAssetMeta?,
        matteMask: CGImage?,
        forcedCandidateY: Double? = nil,
        haloRisk: Double? = nil,
        photoFocus: ArtboardFocusPoint? = nil,
        photoZoom: Double? = nil,
        isLatinDisplay: Bool = false
    ) -> DepthMattePlacementDecision {
        guard fontSize >= 100.0 else {
            return DepthMattePlacementDecision(
                shouldPlaceBehindForeground: false,
                titleY: nil,
                occlusionRatio: 0.0,
                maxCharacterOcclusion: 0.0,
                rejectionReason: "font_size_below_100pt"
            )
        }
        if let haloRisk, haloRisk > 0.42 {
            return DepthMattePlacementDecision(
                shouldPlaceBehindForeground: false,
                titleY: nil,
                occlusionRatio: 0.0,
                maxCharacterOcclusion: 0.0,
                rejectionReason: "halo_risk_over_0.42"
            )
        }
        guard let asset, let matteMask else {
            return DepthMattePlacementDecision(
                shouldPlaceBehindForeground: false,
                titleY: nil,
                occlusionRatio: 0.0,
                maxCharacterOcclusion: 0.0,
                rejectionReason: "missing_matte_or_asset"
            )
        }

        // Strict upper-headroom ceiling: title center MUST sit in upper headroom band (<= 0.42 * photoHeight).
        // Lower-body / leg occlusion is strictly prohibited!
        let upperLimitY = Double(heroRect.minY) + Double(heroRect.height) * 0.42
        let minY = Double(heroRect.minY) + 18.0
        let maxY = upperLimitY - titleHeight * 0.5

        let tempPhoto = ArtboardPhotoNode(
            x: heroRect.minX,
            y: heroRect.minY,
            w: heroRect.width,
            h: heroRect.height,
            asset: heroFrame.assetToken,
            cropIntent: asset.faces.isEmpty ? .salientCenter : .keepAllFaces,
            focus: photoFocus,
            zoom: photoZoom
        )
        let (crop, _) = ArtboardConstraintSolver.computeCropRect(photo: tempPhoto, asset: asset)
        let pw = Double(asset.cgPixelSize.width)
        let ph = Double(asset.cgPixelSize.height)
        let s = Double(heroRect.width) / max(1.0, Double(crop.width))

        // Guardrail 3: Core facial features exclusion zone = lower 82% of every NormalizedFaceBox (eyes, nose, mouth, chin).
        // Hair crown & forehead upper 18% remain eligible to naturally layer in front of the masthead lower edge.
        let coreFaceRects: [CGRect] = asset.faces.compactMap { face in
            let r = face.normalizedRect
            let fx0 = Double(r.minX) * pw
            let fx1 = Double(r.maxX) * pw
            let fyCoreTop = (Double(r.minY) + Double(r.height) * 0.18) * ph
            let fyCoreBottom = Double(r.maxY) * ph
            let cx0 = Double(heroRect.minX) + (fx0 - Double(crop.minX)) * s
            let cx1 = Double(heroRect.minX) + (fx1 - Double(crop.minX)) * s
            let cy0 = Double(heroRect.minY) + (fyCoreTop - Double(crop.minY)) * s
            let cy1 = Double(heroRect.minY) + (fyCoreBottom - Double(crop.minY)) * s
            let w = max(0, cx1 - cx0)
            let h = max(0, cy1 - cy0)
            guard w >= 4, h >= 4 else { return nil }
            let padX = w * 0.06
            return CGRect(x: cx0 - padX, y: cy0, width: w + padX * 2.0, height: h)
        }

        // Compute tight horizontal text box so empty margins don't artificially dilute occlusion percentage!
        let style = ArtboardResolvedTextStyle(
            family: isLatinDisplay ? .InstrumentSerif : .SongtiSC,
            weight: isLatinDisplay ? .regular : .semibold,
            italic: false,
            size: fontSize,
            letterSpacing: isLatinDisplay ? 1.6 : 2.0,
            lineHeight: 1.05,
            fill: "#FAF7F2"
        )
        var fb = false
        let measured = ArtboardConstraintSolver.measureText(
            text: titleText,
            style: style,
            boxSize: CGSize(width: titleWidth, height: titleHeight),
            writingMode: .horizontalTB,
            align: align,
            fontFallbackOut: &fb
        )
        let tightW = max(fontSize * 1.4, min(titleWidth, Double(measured.neededSize.width) + 12.0))
        let tightH = max(fontSize * 0.80, min(titleHeight, Double(measured.neededSize.height)))
        let tightX: Double
        switch align {
        case .center:
            tightX = titleX + (titleWidth - tightW) * 0.5
        case .end:
            tightX = titleX + titleWidth - tightW
        default:
            tightX = titleX
        }

        let readableCharCount = max(
            1,
            titleText.filter { !$0.isWhitespace && $0 != "·" && $0 != "•" && $0 != "。" && $0 != "." }.count
        )

        let candidates: [Double]
        if let forced = forcedCandidateY {
            // Explicit Y audit (used by unit tests & locked placement checks)
            let forcedCenterY = forced + titleHeight * 0.5
            if forcedCenterY > upperLimitY || forced > upperLimitY {
                return DepthMattePlacementDecision(
                    shouldPlaceBehindForeground: false,
                    titleY: nil,
                    occlusionRatio: 1.0,
                    maxCharacterOcclusion: 1.0,
                    rejectionReason: "below_upper_0.42_headroom_band"
                )
            }
            candidates = [forced]
        } else {
            guard maxY >= minY else {
                return DepthMattePlacementDecision(
                    shouldPlaceBehindForeground: false,
                    titleY: nil,
                    occlusionRatio: 0.0,
                    maxCharacterOcclusion: 0.0,
                    rejectionReason: "no_upper_headroom_above_face"
                )
            }
            let steps = 17
            if abs(maxY - minY) < 4.0 {
                candidates = [minY]
            } else {
                candidates = (0..<steps).map { i in
                    minY + (maxY - minY) * (Double(i) / Double(steps - 1))
                }
            }
        }

        var bestValid: (y: Double, occ: Double, maxChar: Double, dist: Double)?
        var lastMeasuredOcc = 0.0
        var lastMeasuredMaxChar = 0.0
        var sawOver20 = false
        var sawCharOver36 = false
        var sawFaceCollision = false

        for candY in candidates {
            guard candY + titleHeight * 0.5 <= upperLimitY + 0.5 else { continue }
            let tightBox = CGRect(
                x: tightX,
                y: candY + (titleHeight - tightH) * 0.5,
                width: tightW,
                height: tightH
            )
            // Guardrail 3: Never intersect core facial features (lower 82% of any face box)
            if coreFaceRects.contains(where: { tightBox.intersects($0) }) {
                sawFaceCollision = true
                continue
            }
            let metrics = ArtboardNativeRenderer.measureForegroundAlphaOcclusionMetrics(
                mask: matteMask,
                sourcePixelSize: asset.cgPixelSize,
                cropRect: crop,
                photoWindowRect: heroRect,
                titleBoxInCanvas: tightBox,
                characterCount: readableCharCount,
                titleText: titleText,
                textStyle: style
            )
            let occ = metrics.overallOcclusion
            let maxChar = metrics.maxCharacterOcclusion
            lastMeasuredOcc = occ
            lastMeasuredMaxChar = maxChar
            // Guardrail 1: Overall occlusion strictly 4.0% ... 20.0%
            if occ > 0.20 {
                sawOver20 = true
                continue
            }
            // Guardrail 2: Per-character max occlusion strictly <= 36.0%
            if maxChar > 0.36 {
                sawCharOver36 = true
                continue
            }
            if occ >= 0.04 && occ <= 0.20 {
                let dist = abs(occ - 0.11) + max(0, maxChar - 0.24) * 0.35
                if bestValid == nil || dist < bestValid!.dist {
                    bestValid = (candY, occ, maxChar, dist)
                }
            }
        }

        if let best = bestValid {
            return DepthMattePlacementDecision(
                shouldPlaceBehindForeground: true,
                titleY: best.y.rounded(),
                occlusionRatio: best.occ,
                maxCharacterOcclusion: best.maxChar,
                rejectionReason: nil
            )
        }
        let reason: String
        if sawFaceCollision && !sawOver20 && !sawCharOver36 && lastMeasuredOcc == 0 {
            reason = "intersects_face_core_features"
        } else if sawCharOver36 && !sawOver20 {
            reason = "char_occlusion_over_36pct"
        } else if sawOver20 {
            reason = "occlusion_over_20pct"
        } else if sawFaceCollision {
            reason = "intersects_face_core_features"
        } else {
            reason = "occlusion_under_4pct"
        }
        return DepthMattePlacementDecision(
            shouldPlaceBehindForeground: false,
            titleY: nil,
            occlusionRatio: lastMeasuredOcc,
            maxCharacterOcclusion: lastMeasuredMaxChar,
            rejectionReason: reason
        )
    }

    /// Restrained magazine masthead supply for verified 2.5D depth covers:
    /// Priority: User custom title / narrative anchor / verified OCR signage > EXIF English month masthead > `"FOLIO"`.
    /// Never emits poetic guesses; only rendered when the masthead passes ALL 4 depth-cover guardrails.
    static func resolveDepthCoverMastheadText(ctx: LayoutBuildContext) -> (text: String, isAutoMasthead: Bool)? {
        if let active = ctx.activeTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !active.isEmpty {
            return (active, false)
        }
        guard !ctx.hideAutoTitle else { return nil }
        if let date = ctx.authenticDate {
            let monthIdx = Calendar(identifier: .gregorian).component(.month, from: date)
            let months = [
                "", "JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE",
                "JULY", "AUGUST", "SEPTEMBER", "OCTOBER", "NOVEMBER", "DECEMBER"
            ]
            if monthIdx >= 1 && monthIdx < months.count {
                return (months[monthIdx], true)
            }
        }
        return ("FOLIO", true)
    }

    static func isPureLatinMasthead(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { $0.isASCII }
    }

    struct DepthCoverSandwich {
        let basePhoto: ArtboardPhotoNode
        let scrimNode: ArtboardRectNode
        let titleNode: ArtboardTextNode
        let matteForegroundNode: ArtboardPhotoNode
        let decision: DepthMattePlacementDecision
        let resolvedTitle: String
        let isAutoMasthead: Bool
    }

    /// Reusable single-photo 2.5D Subject-Through-Title cover enhancer shared across warmCotton,
    /// daylightPress, darkroomNoir, and coverBleed (both single-poster and multi-page deck P1).
    /// Returns `nil` with zero side effects if any of the 4 safety guardrails fails.
    static func attemptDepthCoverSandwich(
        ctx: LayoutBuildContext,
        heroRect: CGRect,
        shadow: ArtboardShadow? = nil,
        photoStroke: String? = nil,
        photoStrokeWidth: Double? = nil,
        titleFill: String = "#FAF7F2"
    ) -> DepthCoverSandwich? {
        guard ctx.frames.count == 1,
              ctx.isCoverPage,
              !ctx.preferVerticalTitle,
              ctx.heroMatte.isAvailable,
              ctx.heroMatte.haloRisk <= 0.42,
              let masthead = resolveDepthCoverMastheadText(ctx: ctx)
        else {
            return nil
        }

        let hero = ctx.heroFrame
        let predictedTightZoom = computeSmartTightCrop(
            frame: hero,
            asset: ctx.assets[hero.assetToken],
            slotRect: heroRect,
            edgeClutterScore: ctx.edgeClutter(for: hero.assetToken)
        ).zoom ?? 1.0
        let lowResCheck = predictedLowResProtectedCoverRect(
            desired: heroRect,
            asset: ctx.assets[hero.assetToken],
            zoom: predictedTightZoom
        )
        guard !lowResCheck.isShrunkAwayFromTop else { return nil }

        let heroId = "photo::\(hero.assetToken)"
        var basePhoto = makePrintPhotoNode(
            frame: hero,
            id: heroId,
            rect: heroRect,
            isHero: true,
            ctx: ctx,
            shadow: shadow,
            allowSmartTightCrop: !(lowResCheck.isShrunkAwayFromTop || lowResCheck.isShrunkAwayFromBottom)
        )
        if let photoStroke { basePhoto.stroke = photoStroke }
        if let photoStrokeWidth { basePhoto.strokeWidth = photoStrokeWidth }

        let titlePadX = max(32.0, min(56.0, Double(heroRect.width) * 0.045))
        let titleX = Double(heroRect.minX) + titlePadX
        let titleW = max(240.0, Double(heroRect.width) - titlePadX * 2.0)
        let isLatin = isPureLatinMasthead(masthead.text)
        let fontSize: Double = {
            if isLatin {
                let len = max(1, masthead.text.count)
                let base: Double = len <= 5 ? 196.0 : (len <= 7 ? 168.0 : 144.0)
                let cap = titleW / max(2.2, Double(len) * 0.56)
                return max(112.0, min(base, cap)).rounded()
            } else {
                return giantCoverFontSize(for: masthead.text, availableWidth: titleW)
            }
        }()
        let titleH = (fontSize * 1.12).rounded()

        let decision = evaluateDepthMattePlacement(
            heroRect: heroRect,
            titleX: titleX,
            titleWidth: titleW,
            titleText: masthead.text,
            fontSize: fontSize,
            titleHeight: titleH,
            align: .center,
            heroFrame: hero,
            asset: ctx.assets[hero.assetToken],
            matteMask: ctx.heroMatte.mask,
            haloRisk: ctx.heroMatte.haloRisk,
            photoFocus: basePhoto.focus,
            photoZoom: basePhoto.zoom,
            isLatinDisplay: isLatin
        )
        guard decision.shouldPlaceBehindForeground, let ty = decision.titleY else {
            return nil
        }

        let scrimH = min(Double(heroRect.height) * 0.44, (ty - Double(heroRect.minY)) + titleH + 112.0)
        let scrimNode = ArtboardRectNode(
            id: "cover::top_scrim",
            role: .decor,
            x: Double(heroRect.minX),
            y: Double(heroRect.minY),
            w: Double(heroRect.width),
            h: max(180.0, scrimH.rounded()),
            fill: "depthTopScrim"
        )
        let titleNode = ArtboardTextNode(
            id: "poster::title",
            role: .headline,
            x: titleX,
            y: ty,
            w: titleW,
            h: titleH,
            text: masthead.text,
            style: isLatin ? "latinDisplay" : "giant",
            fill: titleFill,
            size: fontSize,
            letterSpacing: isLatin ? 2.4 : 2.2,
            lineHeight: 1.04,
            align: .center,
            vAlign: .middle,
            maxLines: 1,
            minScale: 0.56
        )
        let matteForegroundNode = ArtboardPhotoNode(
            id: "hero::matte_fg",
            role: .detail,
            x: Double(heroRect.minX),
            y: Double(heroRect.minY),
            w: Double(heroRect.width),
            h: Double(heroRect.height),
            asset: hero.assetToken,
            mask: basePhoto.mask,
            cropIntent: basePhoto.cropIntent,
            focus: basePhoto.focus,
            zoom: basePhoto.zoom,
            grade: basePhoto.grade,
            matte: ctx.heroMatte.mode
        )
        return DepthCoverSandwich(
            basePhoto: basePhoto,
            scrimNode: scrimNode,
            titleNode: titleNode,
            matteForegroundNode: matteForegroundNode,
            decision: decision,
            resolvedTitle: masthead.text,
            isAutoMasthead: masthead.isAutoMasthead
        )
    }

    /// Smart Tight-Crop for cluttered casual snapshots:
    /// When subject coverage < 0.42 AND outer 12% perimeter shows messy clutter (`edgeClutterScore >= 0.055`),
    /// applies a gentle 8%–16% area centripetal crop (`zoom` 1.045–1.088) toward `saliencyBox` / face union
    /// while strictly guaranteeing zero human/pet face clipping, total crop loss <= 0.35, and no R1 upscale shrink!
    public static func computeSmartTightCrop(
        frame: SemanticFrame,
        asset: ArtboardAssetMeta?,
        slotRect: CGRect,
        edgeClutterScore: Double
    ) -> (zoom: Double?, focus: ArtboardFocusPoint?) {
        guard let asset else { return (nil, nil) }
        let coverage = frame.subjectCoverage ?? (frame.saliencyBox.width * frame.saliencyBox.height)
        guard coverage < 0.42 && edgeClutterScore >= 0.055 else {
            return (nil, nil)
        }

        let srcW = Double(asset.cgPixelSize.width)
        let srcH = Double(asset.cgPixelSize.height)
        let origW = Double(asset.cgOriginalPixelSize.width)
        guard srcW > 0, srcH > 0, slotRect.width > 0, slotRect.height > 0 else { return (nil, nil) }

        let srcAR = srcW / srcH
        let slotAR = Double(slotRect.width) / Double(slotRect.height)
        let baseKept = min(srcAR, slotAR) / max(0.0001, max(srcAR, slotAR))
        // Target 8%–16% gentle area removal -> linear zoom 1.045...1.088
        let clutterStrength = min(1.0, max(0.0, (edgeClutterScore - 0.055) / 0.12))
        let covStrength = min(1.0, max(0.0, (0.42 - coverage) / 0.30))
        let desiredZoom = 1.045 + 0.043 * (0.55 * clutterStrength + 0.45 * covStrength)

        // Cap zoom so total crop loss stays <= 0.35 and R1 upscale ratio stays <= 1.32
        let maxZoomForCropLoss = sqrt(max(1.0, baseKept / 0.65))
        let baseCropW = (srcAR > slotAR) ? (srcH * slotAR) : srcW
        let maxZoomForResolution = (1.32 * origW * baseCropW) / max(1.0, Double(slotRect.width) * srcW)
        let safeZoom = min(desiredZoom, min(maxZoomForCropLoss, maxZoomForResolution))
        guard safeZoom >= 1.042 else { return (nil, nil) }

        // Blend saliency center & face union center toward optical core
        let salCX = min(0.85, max(0.15, frame.saliencyBox.x + frame.saliencyBox.width * 0.5))
        let salCY = min(0.85, max(0.15, frame.saliencyBox.y + frame.saliencyBox.height * 0.5))
        let nonMinorFaces = asset.faces.filter { !$0.isMinor }
        let focusX: Double
        let focusY: Double
        if !nonMinorFaces.isEmpty {
            let fMinX = nonMinorFaces.map { Double($0.normalizedRect.minX) }.min() ?? 0.3
            let fMaxX = nonMinorFaces.map { Double($0.normalizedRect.maxX) }.max() ?? 0.7
            let fMinY = nonMinorFaces.map { Double($0.normalizedRect.minY) }.min() ?? 0.2
            let fMaxY = nonMinorFaces.map { Double($0.normalizedRect.maxY) }.max() ?? 0.6
            focusX = ((fMinX + fMaxX) * 0.5) * 0.72 + salCX * 0.28
            focusY = ((fMinY + fMaxY) * 0.5) * 0.72 + salCY * 0.28
        } else {
            focusX = salCX * 0.65 + 0.5 * 0.35
            focusY = salCY * 0.65 + 0.5 * 0.35
        }
        let candidateFocus = ArtboardFocusPoint(x: focusX, y: focusY)

        // Strict face/pet safety check: verify zoom never clips or overflows ANY protected face!
        let probe = ArtboardPhotoNode(
            x: slotRect.minX,
            y: slotRect.minY,
            w: slotRect.width,
            h: slotRect.height,
            asset: frame.assetToken,
            cropIntent: nonMinorFaces.isEmpty ? .salientCenter : .keepAllFaces,
            focus: candidateFocus,
            zoom: safeZoom
        )
        let (_, overflowed) = ArtboardConstraintSolver.computeCropRect(photo: probe, asset: asset)
        if overflowed {
            return (nil, nil)
        }
        return (safeZoom, candidateFocus)
    }

    /// Applies a persisted user `ArtboardPhotoFramingOverride` onto a constructed `ArtboardPhotoNode`.
    static func applyingFramingOverride(
        _ override: ArtboardPhotoFramingOverride,
        to photo: ArtboardPhotoNode
    ) -> ArtboardPhotoNode {
        var next = photo
        switch override.mode {
        case .auto:
            return next
        case .fitWhole:
            next.cropIntent = .fitWhole
            next.focus = ArtboardFocusPoint(x: 0.5, y: 0.5)
            next.zoom = 1.0
            next.matte = nil
            return next
        case .customFocus:
            // Explicit user focus overrides face-union auto-centering so the user's chosen framing is strictly respected
            next.cropIntent = .fill
            next.focus = ArtboardFocusPoint(x: override.focusX, y: override.focusY)
            next.zoom = 1.0
            next.matte = nil
            return next
        }
    }

    /// Emits a clean rectangular photo print (zero rounded corners!) with automatic Smart Tight-Crop on cluttered borders,
    /// honoring any persisted per-photo user framing override (`auto` / `fitWhole` / `customFocus`).
    static func makePrintPhotoNode(
        frame: SemanticFrame,
        id: String,
        rect: CGRect,
        isHero: Bool,
        ctx: LayoutBuildContext,
        shadow: ArtboardShadow? = nil,
        allowSmartTightCrop: Bool = true
    ) -> ArtboardPhotoNode {
        let framing = ctx.framingOverride(for: frame.assetToken)
        let tight: (zoom: Double?, focus: ArtboardFocusPoint?) = (allowSmartTightCrop && framing.mode == .auto)
            ? computeSmartTightCrop(
                frame: frame,
                asset: ctx.assets[frame.assetToken],
                slotRect: rect,
                edgeClutterScore: ctx.edgeClutter(for: frame.assetToken)
            )
            : (nil, nil)
        let base = ArtboardPhotoNode(
            id: id,
            role: isHero ? .hero : .support,
            x: rect.minX,
            y: rect.minY,
            w: rect.width,
            h: rect.height,
            asset: frame.assetToken,
            mask: ArtboardPhotoMask(shape: .rect),
            cropIntent: ctx.hasFaces(frame.assetToken) ? .keepAllFaces : .salientCenter,
            focus: tight.focus,
            zoom: tight.zoom,
            grade: ctx.grade(for: frame.assetToken),
            shadow: shadow
        )
        return applyingFramingOverride(framing, to: base)
    }

    /// Computes proportional widths & ideal aspect-matched height for a horizontal companion row (1...3 frames),
    /// eliminating vertical slicing of landscape photos and keeping crop loss tight.
    static func computeProportionalRow(
        frames: [SemanticFrame],
        x: Double,
        totalWidth: Double,
        gap: Double,
        minHeight: Double,
        maxHeight: Double
    ) -> (rects: [CGRect], rowHeight: Double) {
        guard !frames.isEmpty else { return ([], 0) }
        let clampedRatios = frames.map { max(0.62, min(1.85, $0.aspectRatio)) }
        let sumRatios = clampedRatios.reduce(0, +)
        let netW = max(120.0, totalWidth - gap * Double(max(0, frames.count - 1)))
        let idealH = netW / max(0.5, sumRatios)
        let rowH = max(minHeight, min(maxHeight, idealH)).rounded()

        var rects: [CGRect] = []
        var curX = x
        for (idx, r) in clampedRatios.enumerated() {
            let w: Double
            if idx == frames.count - 1 {
                w = max(80.0, (x + totalWidth) - curX)
            } else {
                w = max(80.0, (netW * (r / sumRatios)).rounded())
            }
            rects.append(CGRect(x: curX, y: 0, width: w, height: rowH))
            curX += w + gap
        }
        return (rects, rowH)
    }

    /// Computes proportional heights for a vertical companion column (1...3 frames) matched to each photo's natural aspect.
    private static func computeProportionalColumn(
        frames: [SemanticFrame],
        x: Double,
        y: Double,
        width: Double,
        totalHeight: Double,
        gap: Double,
        noteHeights: [Double]
    ) -> [CGRect] {
        guard !frames.isEmpty else { return [] }
        let invRatios = frames.map { 1.0 / max(0.60, min(1.75, $0.aspectRatio)) }
        let sumInv = invRatios.reduce(0, +)
        let totalNotes = noteHeights.reduce(0, +)
        let netH = max(160.0, totalHeight - gap * Double(max(0, frames.count - 1)) - totalNotes)

        var rects: [CGRect] = []
        var curY = y
        for (idx, inv) in invRatios.enumerated() {
            let h = max(150.0, (netH * (inv / sumInv)).rounded())
            rects.append(CGRect(x: x, y: curY, width: width, height: h))
            curY += h + noteHeights[idx] + gap
        }
        return rects
    }

    /// Selects dramatic 120–168pt giant masthead size based on title length for true 14:1 scale contrast vs 11pt micro date.
    static func giantCoverFontSize(for title: String, availableWidth: Double) -> Double {
        let len = max(1, title.count)
        let base: Double
        switch len {
        case 1...3: base = 166
        case 4...5: base = 144
        case 6...7: base = 128
        default: base = 116
        }
        // Keep comfortable horizontal fit while staying >= 108pt for dramatic cover punch
        let widthCap = (availableWidth / max(2.2, Double(len) * 0.92))
        return max(108.0, min(base, widthCap)).rounded()
    }

    /// Predicts whether an edge-to-edge cover photo will trigger R1 low-resolution upscale protection
    /// (`scaleRatio > 1.35` even at `exportScale = 0.9`, accounting for any `smartTightCrop` `zoom`)
    /// and shrink away from the top/bottom canvas edges.
    /// When `shrunkRect.minY > 40`, callers avoid placing a dark `topScrim` gradient over exposed light paper
    /// and switch top masthead ink directly to high-contrast dark ink.
    static func predictedLowResProtectedCoverRect(
        desired: CGRect,
        asset: ArtboardAssetMeta?,
        zoom: Double = 1.0
    ) -> (rect: CGRect, isShrunkAwayFromTop: Bool, isShrunkAwayFromBottom: Bool) {
        guard let asset else { return (desired, false, false) }
        let origW = Double(asset.cgOriginalPixelSize.width)
        let origH = Double(asset.cgOriginalPixelSize.height)
        guard origW > 1, origH > 1, desired.width > 1, desired.height > 1 else {
            return (desired, false, false)
        }
        let targetAR = Double(desired.width / desired.height)
        let srcAR = origW / origH
        let baseCropW: Double = srcAR > targetAR ? (origH * targetAR) : origW
        let effectiveZoom = max(1.0, zoom)
        let cropW = max(1.0, baseCropW / effectiveZoom)
        let minExportScale = 0.9
        let maxAllowedUpscale = 1.35
        let scaleRatioAtMinExport = (Double(desired.width) / cropW) * minExportScale
        guard scaleRatioAtMinExport > maxAllowedUpscale + 0.0001 else {
            return (desired, false, false)
        }
        // Compute shrunk geometry using zoom=1.0 base crop when disabling smartTightCrop on low-res heroes
        let baseScaleRatioAtMinExport = (Double(desired.width) / max(1.0, baseCropW)) * minExportScale
        let effectiveRatio = max(scaleRatioAtMinExport, baseScaleRatioAtMinExport)
        let shrink = maxAllowedUpscale / (baseScaleRatioAtMinExport > maxAllowedUpscale + 0.0001 ? baseScaleRatioAtMinExport : effectiveRatio)
        let newW = (Double(desired.width) * shrink).rounded()
        let newH = (Double(desired.height) * shrink).rounded()
        let newX = (Double(desired.midX) - newW * 0.5).rounded()
        let newY = (Double(desired.midY) - newH * 0.5).rounded()
        let shrunk = CGRect(x: newX, y: newY, width: newW, height: newH)
        let awayFromTop = shrunk.minY > 40.0
        let awayFromBottom = shrunk.maxY < (canvasHeight - 40.0)
        return (shrunk, awayFromTop, awayFromBottom)
    }

    /// Helper: Paradigm A 1-photo Cover Kill (100% full-bleed + 14:1 contrast + strict upper-headroom 2.5D matte)
    /// OR Paradigm B 1-photo Gallery Silence (pure museum white wall, centered 38–52% + ultra-thin 12pt plate caption).
    static func buildSinglePhotoHeroShowcase(
        ctx: LayoutBuildContext,
        preferGalleryWall: Bool
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let hero = ctx.heroFrame
        let heroId = "photo::\(hero.assetToken)"
        photoMap[heroId] = hero.assetToken
        let isLandscape = hero.aspectRatio > 1.15

        if !preferGalleryWall {
            // Paradigm A · Cover Kill: 100% Full-Bleed (for portrait/square/mild landscape) or Full-Width Bleed for ultra-wide
            let desiredRect: CGRect = isLandscape
                ? CGRect(x: 0, y: 0, width: canvasWidth, height: min(1240.0, max(960.0, (canvasWidth / max(1.15, hero.aspectRatio)) * 1.32)).rounded())
                : CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)
            let predictedTightZoom = computeSmartTightCrop(
                frame: hero,
                asset: ctx.assets[hero.assetToken],
                slotRect: desiredRect,
                edgeClutterScore: ctx.edgeClutter(for: hero.assetToken)
            ).zoom ?? 1.0
            let lowResCheck = predictedLowResProtectedCoverRect(
                desired: desiredRect,
                asset: ctx.assets[hero.assetToken],
                zoom: predictedTightZoom
            )
            let isLowResShrunk = lowResCheck.isShrunkAwayFromTop || lowResCheck.isShrunkAwayFromBottom
            let heroRect = lowResCheck.isShrunkAwayFromTop ? lowResCheck.rect : desiredRect
            let isPaperLight = !ctx.paletteSpec.isDark

            let basePhoto = makePrintPhotoNode(
                frame: hero,
                id: heroId,
                rect: heroRect,
                isHero: true,
                ctx: ctx,
                allowSmartTightCrop: !isLowResShrunk
            )
            nodes.append(.photo(basePhoto))

            if let title = ctx.activeTitle {
                let titleId = "poster::title"
                let titleX: Double = 56
                let titleW: Double = canvasWidth - 112
                let giantSize = giantCoverFontSize(for: title, availableWidth: titleW)
                let titleH = (giantSize * 1.16).rounded()

                // Strict Deliverable 1 Depth Matte Gate (only when hero genuinely fills top edge)
                let matteDecision = (!lowResCheck.isShrunkAwayFromTop && ctx.heroMatte.isAvailable)
                    ? evaluateDepthMattePlacement(
                        heroRect: heroRect,
                        titleX: titleX,
                        titleWidth: titleW,
                        titleText: title,
                        fontSize: giantSize,
                        titleHeight: titleH,
                        align: .center,
                        heroFrame: hero,
                        asset: ctx.assets[hero.assetToken],
                        matteMask: ctx.heroMatte.mask
                    )
                    : DepthMattePlacementDecision(shouldPlaceBehindForeground: false, titleY: nil, occlusionRatio: 0, rejectionReason: "matte_unavailable")

                if matteDecision.shouldPlaceBehindForeground, let ty = matteDecision.titleY {
                    nodes.append(.rect(ArtboardRectNode(
                        id: "cover::top_scrim",
                        role: .decor,
                        x: 0, y: 0, w: canvasWidth, h: min(heroRect.height * 0.46, ty + titleH + 120),
                        fill: "topScrim"
                    )))
                    nodes.append(.text(ArtboardTextNode(
                        id: titleId,
                        role: .headline,
                        x: titleX,
                        y: ty,
                        w: titleW,
                        h: titleH,
                        text: title,
                        style: "giant",
                        fill: "#FAF7F2",
                        size: giantSize,
                        align: .center,
                        vAlign: .middle,
                        maxLines: 1,
                        minScale: 0.56
                    )))
                    textMap[titleId] = .posterTitle

                    // 2.5D Vision Foreground Depth Matte over giant masthead (verified 4%–22% upper-headroom overlap!)
                    nodes.append(.photo(ArtboardPhotoNode(
                        id: "hero::matte_fg",
                        role: .detail,
                        x: heroRect.minX, y: heroRect.minY, w: heroRect.width, h: heroRect.height,
                        asset: hero.assetToken,
                        mask: ArtboardPhotoMask(shape: .rect),
                        cropIntent: ctx.hasFaces(hero.assetToken) ? .keepAllFaces : .salientCenter,
                        focus: basePhoto.focus,
                        zoom: basePhoto.zoom,
                        grade: ctx.grade(for: hero.assetToken),
                        matte: ctx.heroMatte.mode
                    )))
                } else if lowResCheck.isShrunkAwayFromTop {
                    // D14 fix: Low-res protected hero sits cleanly on bare paper -> NO top/bottom scrim gradient,
                    // crisp high-contrast ink directly on clean paper surface!
                    let paperInk = isPaperLight ? "ink" : "#FAF7F2"
                    let placeOnTopPaper = heroRect.minY >= 150
                    let targetY: Double = placeOnTopPaper
                        ? max(44.0, (heroRect.minY - min(titleH, 132.0)) * 0.5)
                        : min(canvasHeight - 168.0, heroRect.maxY + 28.0)
                    nodes.append(.text(ArtboardTextNode(
                        id: titleId,
                        role: .headline,
                        x: 64,
                        y: targetY,
                        w: canvasWidth - 128,
                        h: min(titleH, 132.0),
                        text: title,
                        style: "giant",
                        fill: paperInk,
                        size: min(118.0, giantSize),
                        align: .start,
                        vAlign: .middle,
                        maxLines: 1,
                        minScale: 0.56
                    )))
                    textMap[titleId] = .posterTitle
                } else if heroRect.height >= 1520 && !lowResCheck.isShrunkAwayFromBottom {
                    // Foreground-safe placement on 100% full-bleed cover with natural soft gradient scrim
                    nodes.append(.rect(ArtboardRectNode(
                        id: "cover::bottom_scrim",
                        role: .decor,
                        x: 0, y: 1080, w: canvasWidth, h: 520,
                        fill: "bottomScrim"
                    )))
                    nodes.append(.text(ArtboardTextNode(
                        id: titleId,
                        role: .headline,
                        x: 60,
                        y: 1276,
                        w: canvasWidth - 120,
                        h: titleH,
                        text: title,
                        style: "giant",
                        fill: "#FAF7F2",
                        size: giantSize,
                        align: .start,
                        vAlign: .bottom,
                        maxLines: 1,
                        minScale: 0.56
                    )))
                    textMap[titleId] = .posterTitle
                } else {
                    // Landscape bleed above clean bottom masthead band
                    nodes.append(.text(ArtboardTextNode(
                        id: titleId,
                        role: .headline,
                        x: 64,
                        y: heroRect.maxY + 44,
                        w: canvasWidth - 128,
                        h: titleH,
                        text: title,
                        style: "giant",
                        size: min(136, giantSize),
                        align: .start,
                        vAlign: .middle,
                        maxLines: 1,
                        minScale: 0.56
                    )))
                    textMap[titleId] = .posterTitle
                }
            }

            let overPhoto = (heroRect.height >= 1520 && !lowResCheck.isShrunkAwayFromTop && !lowResCheck.isShrunkAwayFromBottom)
            if let note = ctx.notesByToken[hero.assetToken] {
                let nid = "note::\(hero.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid,
                    role: .caption,
                    x: 60,
                    y: 1468,
                    w: 760,
                    h: 44,
                    text: note,
                    style: "note",
                    fill: overPhoto ? "#F4F1EA" : "ink",
                    align: .start,
                    vAlign: .middle,
                    maxLines: 1,
                    minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: hero.assetToken)
            }
            if let foot = ctx.userFootNote {
                let fid = "poster::footnote"
                nodes.append(.text(ArtboardTextNode(
                    id: fid,
                    role: .caption,
                    x: 60,
                    y: 1526,
                    w: 620,
                    h: 30,
                    text: foot,
                    style: "caption",
                    fill: overPhoto ? "#EAE6DD" : "muted",
                    align: .start,
                    maxLines: 1
                )))
                textMap[fid] = .footNote
            }
            if let date = ctx.authenticDate {
                // 11pt micro date vs 150pt giant masthead -> true ~14:1 editorial scale contrast!
                nodes.append(.text(ArtboardTextNode(
                    id: "cover::date_micro",
                    role: .label,
                    x: 820,
                    y: 1528,
                    w: 320,
                    h: 28,
                    text: formatAuthenticDate(date),
                    style: "micro11",
                    fill: overPhoto ? "#EAE6DD" : "muted",
                    align: .end,
                    vAlign: .middle,
                    maxLines: 1
                )))
            }
            return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
        }

        // Paradigm B · Gallery Silence (美术馆白墙):
        // Pure museum warm-white / cool-mist wall, single photo restrained & centered at 38%–52% canvas area
        // with symmetrical breathing room and ultra-fine 12pt single-line museum plate note below!
        let canvasArea = canvasWidth * canvasHeight
        let targetPhotoArea = canvasArea * (isLandscape ? 0.44 : 0.46)
        let clampedAR = max(0.62, min(1.85, hero.aspectRatio))
        let idealW = sqrt(targetPhotoArea * clampedAR)
        let photoW = max(660.0, min(1080.0, idealW)).rounded()
        let naturalH = photoW / clampedAR
        // Ensure even wide 16:9 landscapes hit the 38%–52% museum wall presence without exceeding 16% gentle crop
        let minGalleryH = (canvasArea * 0.39) / photoW
        let photoH = max(540.0, min(1060.0, max(naturalH, min(naturalH * 1.20, minGalleryH)))).rounded()
        let photoX = ((canvasWidth - photoW) * 0.5).rounded()
        let photoY = max(172.0, ((canvasHeight - photoH) * 0.41).rounded())
        let heroRect = CGRect(x: photoX, y: photoY, width: photoW, height: photoH)

        // Subtle gallery print drop shadow on white wall
        nodes.append(.photo(makePrintPhotoNode(
            frame: hero,
            id: heroId,
            rect: heroRect,
            isHero: true,
            ctx: ctx,
            shadow: ArtboardShadow(dx: 0, dy: 10, blur: 28, color: "#000000", opacity: ctx.paletteSpec.isDark ? 0.36 : 0.08)
        )))

        // Quiet single-line gallery exhibition plate caption aligned cleanly to the print's left & right edges
        let plateY = heroRect.maxY + 46.0
        if let title = ctx.activeTitle {
            let tid = "poster::title"
            nodes.append(.text(ArtboardTextNode(
                id: tid,
                role: .headline,
                x: heroRect.minX,
                y: plateY,
                w: ctx.authenticDate != nil ? heroRect.width - 200 : heroRect.width,
                h: 48,
                text: title,
                style: "galleryTitle",
                size: 32,
                align: .start,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.68
            )))
            textMap[tid] = .posterTitle
        }

        if let date = ctx.authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "gallery::date_micro",
                role: .label,
                x: heroRect.maxX - 200,
                y: plateY + 11,
                w: 200,
                h: 26,
                text: formatAuthenticDate(date),
                style: "micro11",
                size: 12,
                align: .end,
                vAlign: .middle,
                maxLines: 1
            )))
        }

        if let note = ctx.notesByToken[hero.assetToken] {
            let nid = "note::\(hero.assetToken)"
            nodes.append(.text(ArtboardTextNode(
                id: nid,
                role: .caption,
                x: heroRect.minX,
                y: plateY + 56,
                w: heroRect.width,
                h: 36,
                text: note,
                style: "caption",
                size: 18,
                align: .start,
                vAlign: .top,
                maxLines: 1,
                minScale: 0.72
            )))
            textMap[nid] = .photoNote(assetToken: hero.assetToken)
        }

        if let foot = ctx.userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid,
                role: .caption,
                x: heroRect.minX,
                y: 1516,
                w: heroRect.width,
                h: 30,
                text: foot,
                style: "micro",
                size: 13,
                align: .start,
                maxLines: 1
            )))
            textMap[fid] = .footNote
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    /// Helper: shared hero + aspect-matched companion multi-photo composer with optional Vision 2.5D depth matte.
    /// Enforces aspect-safe slot bounds across 2...4 photos (including 9:16 portraits, 16:9 landscapes, and low-res photos)
    /// so no photo is ever sliced into a skinny skyscraper or ultra-wide ribbon.
    private static func buildAspectMatchedEditorialLayout(
        ctx: LayoutBuildContext,
        outerMargin: Double,
        bleedHero: Bool,
        headerAtTop: Bool,
        gap: Double,
        footerText: String?,
        allowDepthMatte: Bool
    ) -> BuiltLayout {
        if ctx.frames.count == 1 {
            return buildSinglePhotoHeroShowcase(ctx: ctx, preferGalleryWall: !bleedHero)
        }

        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let hero = ctx.heroFrame
        let others = Array(ctx.frames.filter { $0.assetToken != hero.assetToken }.prefix(3))
        let heroId = "photo::\(hero.assetToken)"
        photoMap[heroId] = hero.assetToken

        let innerX = outerMargin
        let innerW = canvasWidth - outerMargin * 2
        let heroOrigW = Double(ctx.assets[hero.assetToken]?.cgOriginalPixelSize.width ?? 1600)
        let isLowResHero = heroOrigW < 880.0
        let effectiveBleed = bleedHero && !isLowResHero

        let isLandscapeHero = hero.aspectRatio > 1.08
        let avgOtherAspect = others.map(\.aspectRatio).reduce(0, +) / Double(max(1, others.count))

        let hasAnySubNote = others.contains { ctx.notesByToken[$0.assetToken] != nil }
        let subNoteReserve: Double = hasAnySubNote ? 48.0 : 0.0
        let heroNote = ctx.notesByToken[hero.assetToken]
        let heroNoteReserve: Double = heroNote != nil ? 48.0 : 0.0
        let bottomMarginY: Double = (ctx.userFootNote != nil || footerText != nil || ctx.authenticDate != nil) ? 1516.0 : 1544.0

        // Choose side-by-side (Portrait Hero Left + Companion Right) when Hero is portrait/square AND companions fit vertically.
        // Note: if Hero is portrait and all companions are landscape (e.g. D05), Top-Hero + Proportional-Bottom-Row gives much lower crop loss!
        let useSideBySide: Bool = {
            guard !isLandscapeHero && others.count <= 3 else { return false }
            if others.count == 1 {
                return others[0].aspectRatio <= 1.18
            }
            if others.count == 2 && avgOtherAspect > 1.18 {
                return false
            }
            return !effectiveBleed || hero.aspectRatio <= 0.78
        }()

        var titlePlaced = false

        /// Attempts to place 2.5D Vision depth-matte masthead inside `heroRect` under strict Deliverable 1 gates:
        /// upper headroom <= 0.42 * photoH, fontSize >= 100pt, measured foreground alpha occlusion in 4%–22%.
        func tryPlaceDepthMatteTitle(on heroRect: CGRect, heroPhoto: ArtboardPhotoNode, fontSize: Double, titleHeight: Double) -> Bool {
            guard allowDepthMatte, ctx.heroMatte.isAvailable, let title = ctx.activeTitle,
                  heroRect.width >= 560, heroRect.height >= 640
            else {
                return false
            }
            let effectiveSize = max(100.0, fontSize)
            let decision = evaluateDepthMattePlacement(
                heroRect: heroRect,
                titleX: heroRect.minX + 36,
                titleWidth: heroRect.width - 72,
                titleText: title,
                fontSize: effectiveSize,
                titleHeight: titleHeight,
                align: .center,
                heroFrame: hero,
                asset: ctx.assets[hero.assetToken],
                matteMask: ctx.heroMatte.mask
            )
            guard decision.shouldPlaceBehindForeground, let matteY = decision.titleY else {
                return false
            }
            let tid = "poster::title"
            nodes.append(.rect(ArtboardRectNode(
                id: "ed::matte_scrim",
                role: .decor,
                x: heroRect.minX,
                y: heroRect.minY,
                w: heroRect.width,
                h: min(heroRect.height * 0.44, (matteY - heroRect.minY) + titleHeight + 110),
                fill: "topScrim"
            )))
            nodes.append(.text(ArtboardTextNode(
                id: tid,
                role: .headline,
                x: heroRect.minX + 36,
                y: matteY,
                w: heroRect.width - 72,
                h: titleHeight,
                text: title,
                style: "masthead",
                fill: "#FAF7F2",
                size: effectiveSize,
                align: .center,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.56
            )))
            textMap[tid] = .posterTitle
            nodes.append(.photo(ArtboardPhotoNode(
                id: "hero::matte_fg",
                role: .detail,
                x: heroRect.minX,
                y: heroRect.minY,
                w: heroRect.width,
                h: heroRect.height,
                asset: hero.assetToken,
                mask: ArtboardPhotoMask(shape: .rect),
                cropIntent: ctx.hasFaces(hero.assetToken) ? .keepAllFaces : .salientCenter,
                focus: heroPhoto.focus,
                zoom: heroPhoto.zoom,
                grade: ctx.grade(for: hero.assetToken),
                matte: ctx.heroMatte.mode
            )))
            return true
        }

        if useSideBySide {
            let leftX = effectiveBleed ? 0.0 : innerX
            let spanW = effectiveBleed ? (canvasWidth - outerMargin) : innerW
            let heroFrac: Double = others.count == 1 ? 0.58 : 0.62
            let rawHeroW = ((spanW - gap) * heroFrac).rounded()
            let heroW = isLowResHero ? min(rawHeroW, max(540.0, (heroOrigW * 1.33).rounded())) : rawHeroW

            // Pre-check whether strict upper-headroom 2.5D depth matte passes on Hero
            let previewTopY: Double = effectiveBleed ? 0.0 : 52.0
            let previewMaxH = bottomMarginY - previewTopY - heroNoteReserve
            let maxAspectHeroH = (heroW / max(0.52, hero.aspectRatio)) * 1.28
            let minAspectHeroH = (heroW / max(0.52, hero.aspectRatio)) * 0.78
            let preHeroH = max(560.0, min(previewMaxH, max(minAspectHeroH, min(previewMaxH, maxAspectHeroH)))).rounded()
            let canMatteHere: Bool = {
                guard allowDepthMatte, ctx.heroMatte.isAvailable, let title = ctx.activeTitle else { return false }
                let d = evaluateDepthMattePlacement(
                    heroRect: CGRect(x: leftX, y: previewTopY, width: heroW, height: preHeroH),
                    titleX: leftX + 36,
                    titleWidth: heroW - 72,
                    titleText: title,
                    fontSize: 108,
                    titleHeight: 122,
                    align: .center,
                    heroFrame: hero,
                    asset: ctx.assets[hero.assetToken],
                    matteMask: ctx.heroMatte.mask
                )
                return d.shouldPlaceBehindForeground
            }()

            let useTopHeader = headerAtTop && !effectiveBleed && !canMatteHere && ctx.activeTitle != nil
            var topY: Double = effectiveBleed ? 0.0 : 52.0

            if useTopHeader, let title = ctx.activeTitle {
                let tid = "poster::title"
                nodes.append(.text(ArtboardTextNode(
                    id: tid,
                    role: .headline,
                    x: innerX,
                    y: 44,
                    w: ctx.authenticDate != nil ? innerW - 220 : innerW,
                    h: 96,
                    text: title,
                    style: "title",
                    size: 80,
                    align: .start,
                    vAlign: .middle,
                    maxLines: 1,
                    minScale: 0.58
                )))
                textMap[tid] = .posterTitle
                if let date = ctx.authenticDate {
                    nodes.append(.text(ArtboardTextNode(
                        id: "ed::date_top",
                        role: .label,
                        x: innerX + innerW - 210,
                        y: 74,
                        w: 210,
                        h: 34,
                        text: formatAuthenticDate(date),
                        style: "micro",
                        align: .end,
                        vAlign: .middle,
                        maxLines: 1
                    )))
                }
                titlePlaced = true
                topY = 158
            } else if !effectiveBleed, let date = ctx.authenticDate {
                nodes.append(.text(ArtboardTextNode(
                    id: "ed::date_top",
                    role: .label,
                    x: innerX + innerW - 240,
                    y: 44,
                    w: 240,
                    h: 32,
                    text: formatAuthenticDate(date),
                    style: "micro",
                    align: .end,
                    maxLines: 1
                )))
                topY = 92
            }

            let bottomTitleReserve: Double = (!titlePlaced && !canMatteHere && ctx.activeTitle != nil) ? 116.0 : 0.0
            let usableH = bottomMarginY - topY - bottomTitleReserve

            // Cap Hero height so Hero's own crop loss stays <= ~22% (eliminates D07 53% crop!)
            let heroH = max(560.0, min(usableH - heroNoteReserve, (heroW / max(0.52, hero.aspectRatio)) * 1.28)).rounded()
            let heroY = topY + max(0.0, ((usableH - heroNoteReserve - heroH) * 0.25).rounded())
            let heroRect = CGRect(x: leftX, y: heroY, width: heroW, height: heroH)
            let heroPhotoNode = makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)
            nodes.append(.photo(heroPhotoNode))

            if !titlePlaced {
                titlePlaced = tryPlaceDepthMatteTitle(on: heroRect, heroPhoto: heroPhotoNode, fontSize: 108, titleHeight: 122)
            }

            if let note = heroNote {
                let nid = "note::\(hero.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid,
                    role: .caption,
                    x: max(innerX, heroRect.minX),
                    y: heroRect.maxY + 10,
                    w: min(heroRect.width, innerW),
                    h: 40,
                    text: note,
                    style: "note",
                    maxLines: 1,
                    minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: hero.assetToken)
            }

            // Right column: strictly aspect-safe heights (eliminates D04 71% skyscraper sliver & D03 76% ribbon!)
            let sideX = heroRect.maxX + gap
            let sideW = (canvasWidth - outerMargin) - sideX

            if others.count == 1 {
                let sub = others[0]
                let subNote = ctx.notesByToken[sub.assetToken]
                let maxSafeSubH = (sideW / max(0.52, sub.aspectRatio)) * 1.26
                let minSafeSubH = (sideW / max(0.52, sub.aspectRatio)) * 0.78
                let subH = max(min(usableH - (subNote != nil ? 48 : 0), minSafeSubH), min(usableH - (subNote != nil ? 48 : 0), maxSafeSubH)).rounded()

                // Place companion cleanly in lower half if title can live in the upper right editorial space!
                let canPutTitleAboveSub = !titlePlaced && ctx.activeTitle != nil && (usableH - subH >= 170)
                let subY: Double = canPutTitleAboveSub
                    ? (heroRect.maxY - subH - (subNote != nil ? 44 : 0))
                    : (heroRect.minY + max(0.0, ((heroRect.height - subH) * 0.5).rounded()))
                let sRect = CGRect(x: sideX, y: max(topY, subY), width: sideW, height: subH)
                let sid = "photo::\(sub.assetToken)"
                photoMap[sid] = sub.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx)))

                if canPutTitleAboveSub, let title = ctx.activeTitle {
                    let tid = "poster::title"
                    nodes.append(.text(ArtboardTextNode(
                        id: tid,
                        role: .headline,
                        x: sideX,
                        y: max(56.0, sRect.minY - 148),
                        w: sideW,
                        h: 112,
                        text: title,
                        style: "title",
                        size: 68,
                        align: .start,
                        vAlign: .bottom,
                        maxLines: 2,
                        minScale: 0.58
                    )))
                    textMap[tid] = .posterTitle
                    titlePlaced = true
                }

                if let sNote = subNote {
                    let nid = "note::\(sub.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: sRect.minX, y: sRect.maxY + 8,
                        w: sRect.width, h: 40, text: sNote, style: "caption", maxLines: 1, minScale: 0.70
                    )))
                    textMap[nid] = .photoNote(assetToken: sub.assetToken)
                }
            } else {
                let noteHeights = others.map { ctx.notesByToken[$0.assetToken] != nil ? 44.0 : 0.0 }
                let rawColRects = computeProportionalColumn(
                    frames: others,
                    x: sideX,
                    y: heroRect.minY,
                    width: sideW,
                    totalHeight: heroRect.height,
                    gap: gap,
                    noteHeights: noteHeights
                )
                // Clamp each right-column photo's height so landscape companions never get crushed vertically!
                var curColY = heroRect.minY
                for (idx, sub) in others.enumerated() where idx < rawColRects.count {
                    let rawH = Double(rawColRects[idx].height)
                    let aspectCapH = (sideW / max(0.55, sub.aspectRatio)) * 1.30
                    let clampedH = max(160.0, min(rawH, aspectCapH)).rounded()
                    let sRect = CGRect(x: sideX, y: curColY, width: sideW, height: clampedH)
                    let sid = "photo::\(sub.assetToken)"
                    photoMap[sid] = sub.assetToken
                    nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx)))
                    curColY = sRect.maxY
                    if let sNote = ctx.notesByToken[sub.assetToken] {
                        let nid = "note::\(sub.assetToken)"
                        nodes.append(.text(ArtboardTextNode(
                            id: nid, role: .caption, x: sRect.minX, y: curColY + 6,
                            w: sRect.width, h: 38, text: sNote, style: "caption", maxLines: 1, minScale: 0.70
                        )))
                        textMap[nid] = .photoNote(assetToken: sub.assetToken)
                        curColY += 44
                    }
                    curColY += gap
                }
            }

            if !titlePlaced, let title = ctx.activeTitle {
                let tid = "poster::title"
                let titleY = min(1408.0, heroRect.maxY + heroNoteReserve + 18)
                nodes.append(.text(ArtboardTextNode(
                    id: tid,
                    role: .headline,
                    x: innerX,
                    y: titleY,
                    w: ctx.authenticDate != nil ? innerW - 220 : innerW,
                    h: 92,
                    text: title,
                    style: "title",
                    size: 78,
                    align: .start,
                    vAlign: .middle,
                    maxLines: 1,
                    minScale: 0.58
                )))
                textMap[tid] = .posterTitle
                titlePlaced = true
            }
        } else {
            // Wide / Top Hero + Aspect-Matched Proportional Bottom Companion Strip
            // (Also handles Portrait Hero + Landscape Companions cleanly by placing Hero at natural width beside title!)
            let rawHeroW = effectiveBleed ? canvasWidth : innerW
            let cappedHeroW = isLowResHero ? min(innerW, max(740.0, (heroOrigW * 1.33).rounded())) : rawHeroW

            // First solve ideal aspect-matched companion row height
            let maxRowH: Double = others.count == 1 ? 480.0 : (others.count == 2 ? 430.0 : 350.0)
            let minRowH: Double = others.count == 1 ? 280.0 : 210.0
            let (baseRowRects, rowH) = computeProportionalRow(
                frames: others,
                x: innerX,
                totalWidth: innerW,
                gap: gap,
                minHeight: minRowH,
                maxHeight: maxRowH
            )

            // Special split for 1 non-wide companion (e.g. D06): companion sits on right at natural aspect,
            // bold editorial title sits cleanly on left — ZERO 76% ultra-wide ribbon crop!
            let useSplitSingleCompanionRow: Bool = {
                guard others.count == 1 else { return false }
                let natW = rowH * max(0.65, others[0].aspectRatio) * 1.24
                return natW < innerW - 240.0
            }()

            let reserveTopHeader = headerAtTop && !effectiveBleed && !useSplitSingleCompanionRow && ctx.activeTitle != nil
            let heroTopY: Double = {
                if effectiveBleed { return 0.0 }
                if reserveTopHeader { return 154.0 }
                return ctx.authenticDate != nil ? 86.0 : 52.0
            }()

            let middleTitleBand: Double = (!effectiveBleed && !headerAtTop && !useSplitSingleCompanionRow && ctx.activeTitle != nil) ? 104.0 : 0.0
            let bleedTitleBand: Double = (effectiveBleed && !useSplitSingleCompanionRow && ctx.activeTitle != nil && !ctx.heroMatte.isAvailable) ? 104.0 : 0.0

            let totalAvailableForHero = bottomMarginY - heroTopY - rowH - subNoteReserve - gap - heroNoteReserve - middleTitleBand - bleedTitleBand

            // Match Hero box aspect ratio strictly within [0.74x, 1.34x] of hero.aspectRatio (kills D05/D06 hero crop!)
            let heroW: Double
            let heroH: Double
            let heroX: Double
            if !isLandscapeHero && cappedHeroW / max(600.0, totalAvailableForHero) > hero.aspectRatio * 1.34 {
                // Portrait hero above landscape companions (e.g. D05): give hero its true portrait width on left,
                // and place bold editorial title + date right beside it on the right!
                heroH = max(620.0, min(totalAvailableForHero + middleTitleBand, 920.0)).rounded()
                heroW = min(cappedHeroW, max(540.0, (heroH * hero.aspectRatio * 1.22).rounded()))
                heroX = innerX
            } else {
                heroW = cappedHeroW
                let idealHeroH = heroW / max(0.60, hero.aspectRatio)
                let minSafeH = idealHeroH * 0.74
                let maxSafeH = idealHeroH * 1.34
                heroH = max(560.0, min(totalAvailableForHero, max(minSafeH, min(totalAvailableForHero, maxSafeH)))).rounded()
                heroX = effectiveBleed ? 0.0 : (canvasWidth - heroW) * 0.5
            }

            let heroRect = CGRect(x: heroX, y: heroTopY, width: heroW, height: heroH)

            // Check if hero leaves clean right editorial panel beside it (portrait hero over landscape row, e.g. D05!)
            let rightHeroGutter = (innerX + innerW) - heroRect.maxX
            let canPlaceTitleBesideHero = !effectiveBleed && rightHeroGutter >= 260.0 && ctx.activeTitle != nil

            if reserveTopHeader && !canPlaceTitleBesideHero, let title = ctx.activeTitle {
                let tid = "poster::title"
                nodes.append(.text(ArtboardTextNode(
                    id: tid,
                    role: .headline,
                    x: innerX,
                    y: 42,
                    w: ctx.authenticDate != nil ? innerW - 220 : innerW,
                    h: 96,
                    text: title,
                    style: "title",
                    size: 80,
                    align: .start,
                    vAlign: .middle,
                    maxLines: 1,
                    minScale: 0.58
                )))
                textMap[tid] = .posterTitle
                if let date = ctx.authenticDate {
                    nodes.append(.text(ArtboardTextNode(
                        id: "ed::date_top",
                        role: .label,
                        x: innerX + innerW - 210,
                        y: 72,
                        w: 210,
                        h: 34,
                        text: formatAuthenticDate(date),
                        style: "micro",
                        align: .end,
                        vAlign: .middle,
                        maxLines: 1
                    )))
                }
                titlePlaced = true
            }

            let heroPhotoNode = makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)
            nodes.append(.photo(heroPhotoNode))

            // Try strict upper-headroom 2.5D Vision depth matte on Hero if title not placed yet
            if !titlePlaced && !canPlaceTitleBesideHero && !useSplitSingleCompanionRow {
                titlePlaced = tryPlaceDepthMatteTitle(on: heroRect, heroPhoto: heroPhotoNode, fontSize: effectiveBleed ? 116 : 104, titleHeight: 126)
            }

            if canPlaceTitleBesideHero && !titlePlaced, let title = ctx.activeTitle {
                let tid = "poster::title"
                let tx = heroRect.maxX + 28
                let tw = (innerX + innerW) - tx
                nodes.append(.text(ArtboardTextNode(
                    id: tid,
                    role: .headline,
                    x: tx,
                    y: heroRect.minY + 36,
                    w: tw,
                    h: 110,
                    text: title,
                    style: "title",
                    size: 62,
                    align: .start,
                    vAlign: .top,
                    maxLines: 1,
                    minScale: 0.48
                )))
                textMap[tid] = .posterTitle
                if let date = ctx.authenticDate {
                    nodes.append(.text(ArtboardTextNode(
                        id: "ed::date_beside",
                        role: .label,
                        x: tx,
                        y: heroRect.maxY - 36,
                        w: tw,
                        h: 34,
                        text: formatAuthenticDate(date),
                        style: "micro",
                        align: .start,
                        vAlign: .bottom,
                        maxLines: 1
                    )))
                }
                titlePlaced = true
            }

            var curY = heroRect.maxY
            if let note = heroNote {
                let nid = "note::\(hero.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid,
                    role: .caption,
                    x: heroRect.minX > 20 ? heroRect.minX : innerX,
                    y: curY + 10,
                    w: min(heroRect.width, innerW),
                    h: 40,
                    text: note,
                    style: "note",
                    maxLines: 1,
                    minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: hero.assetToken)
                curY += heroNoteReserve
            }

            if !titlePlaced && !useSplitSingleCompanionRow, let title = ctx.activeTitle {
                let tid = "poster::title"
                let bandH: Double = 92
                nodes.append(.text(ArtboardTextNode(
                    id: tid,
                    role: .headline,
                    x: innerX,
                    y: curY + 12,
                    w: ctx.authenticDate != nil ? innerW - 220 : innerW,
                    h: bandH,
                    text: title,
                    style: "title",
                    size: 78,
                    align: .start,
                    vAlign: .middle,
                    maxLines: 1,
                    minScale: 0.58
                )))
                textMap[tid] = .posterTitle
                if let date = ctx.authenticDate {
                    nodes.append(.text(ArtboardTextNode(
                        id: "ed::date_mid",
                        role: .label,
                        x: innerX + innerW - 210,
                        y: curY + 42,
                        w: 210,
                        h: 34,
                        text: formatAuthenticDate(date),
                        style: "micro",
                        align: .end,
                        vAlign: .middle,
                        maxLines: 1
                    )))
                }
                titlePlaced = true
                curY += bandH + 14
            } else {
                curY += gap
            }

            let availRowH = max(minRowH, bottomMarginY - curY - subNoteReserve)
            let finalRowH = min(availRowH, max(rowH, min(maxRowH, availRowH * 0.94))).rounded()
            let rowY = curY

            if useSplitSingleCompanionRow, let sub = others.first {
                // Single non-wide companion on right at true aspect ratio + bold title & date on left!
                let subW = min(innerW - 260.0, max(360.0, (finalRowH * max(0.62, sub.aspectRatio) * 1.18).rounded()))
                let sRect = CGRect(x: innerX + innerW - subW, y: rowY, width: subW, height: finalRowH)
                let sid = "photo::\(sub.assetToken)"
                photoMap[sid] = sub.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx)))

                let leftW = sRect.minX - innerX - 32.0
                if !titlePlaced, let title = ctx.activeTitle, leftW >= 200 {
                    let tid = "poster::title"
                    nodes.append(.text(ArtboardTextNode(
                        id: tid,
                        role: .headline,
                        x: innerX,
                        y: rowY + 12,
                        w: leftW,
                        h: 140,
                        text: title,
                        style: "title",
                        size: 74,
                        align: .start,
                        vAlign: .top,
                        maxLines: 2,
                        minScale: 0.58
                    )))
                    textMap[tid] = .posterTitle
                    titlePlaced = true
                }
                if let date = ctx.authenticDate, leftW >= 180 {
                    nodes.append(.text(ArtboardTextNode(
                        id: "ed::date_split",
                        role: .label,
                        x: innerX,
                        y: sRect.maxY - 36,
                        w: leftW,
                        h: 34,
                        text: formatAuthenticDate(date),
                        style: "micro",
                        align: .start,
                        vAlign: .bottom,
                        maxLines: 1
                    )))
                }
                if let sNote = ctx.notesByToken[sub.assetToken] {
                    let nid = "note::\(sub.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: sRect.minX, y: sRect.maxY + 8,
                        w: sRect.width, h: 40, text: sNote, style: "caption", maxLines: 1, minScale: 0.70
                    )))
                    textMap[nid] = .photoNote(assetToken: sub.assetToken)
                }
            } else {
                for (idx, sub) in others.enumerated() where idx < baseRowRects.count {
                    let r0 = baseRowRects[idx]
                    let sRect = CGRect(x: r0.minX, y: rowY, width: r0.width, height: finalRowH)
                    let sid = "photo::\(sub.assetToken)"
                    photoMap[sid] = sub.assetToken
                    nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx)))
                    if let sNote = ctx.notesByToken[sub.assetToken] {
                        let nid = "note::\(sub.assetToken)"
                        nodes.append(.text(ArtboardTextNode(
                            id: nid,
                            role: .caption,
                            x: sRect.minX,
                            y: sRect.maxY + 8,
                            w: sRect.width,
                            h: 40,
                            text: sNote,
                            style: "caption",
                            maxLines: 1,
                            minScale: 0.70
                        )))
                        textMap[nid] = .photoNote(assetToken: sub.assetToken)
                    }
                }
            }
        }

        // Ultra-clean bottom micro-colophon (only authentic EXIF date/time or user footnote; ZERO counts or jargon!)
        let footY: Double = 1532
        if let foot = ctx.userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid,
                role: .caption,
                x: innerX,
                y: footY - 4,
                w: 660,
                h: 36,
                text: foot,
                style: "caption",
                align: .start,
                vAlign: .middle,
                maxLines: 1
            )))
            textMap[fid] = .footNote
        } else if let extra = footerText, !extra.isEmpty {
            nodes.append(.text(ArtboardTextNode(
                id: "ed::footer_left",
                role: .label,
                x: innerX,
                y: footY,
                w: 620,
                h: 30,
                text: extra,
                style: "micro",
                align: .start,
                vAlign: .middle,
                maxLines: 1
            )))
        }

        if let date = ctx.authenticDate, !nodes.contains(where: { $0.id?.contains("date") == true }) {
            nodes.append(.text(ArtboardTextNode(
                id: "ed::date_bottom",
                role: .label,
                x: innerX + innerW - 280,
                y: footY,
                w: 280,
                h: 30,
                text: formatAuthenticDate(date),
                style: "micro",
                align: .end,
                vAlign: .middle,
                maxLines: 1
            )))
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // MARK: - 10 Clean Editorial Layout Builders (Zero Cheap Decor, Zero Machine Jargon, High Hero Dominance)

    // ① 「这一刻」
    private static func buildThisMomentNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        let baseMargin = (56.0 * ctx.densityMarginScale).rounded()
        return buildAspectMatchedEditorialLayout(
            ctx: ctx,
            outerMargin: max(36.0, min(88.0, baseMargin)),
            bleedHero: false,
            headerAtTop: true,
            gap: 20,
            footerText: nil,
            allowDepthMatte: true
        )
    }

    // ⑤ 「序幕长卷」 (Chronological aspect-preserving storyboard with strong hero pause)
    private static func buildFromStartNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        if ctx.frames.count == 1 {
            return buildSinglePhotoHeroShowcase(ctx: ctx, preferGalleryWall: true)
        }
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let reliableTimes = ctx.frames.compactMap { f -> (String, TimeInterval)? in
            guard let m = ctx.snapshot.frameLocalMetadata[f.assetToken], m.hasReliableCaptureTime, let ts = m.capturedTimestamp else { return nil }
            return (f.assetToken, ts)
        }
        let orderedFrames: [SemanticFrame] = {
            if reliableTimes.count >= 2 {
                let tsMap = Dictionary(uniqueKeysWithValues: reliableTimes)
                return ctx.frames.enumerated().sorted { a, b in
                    let ta = tsMap[a.element.assetToken]
                    let tb = tsMap[b.element.assetToken]
                    if let ta, let tb, abs(ta - tb) > 0.5 { return ta < tb }
                    return a.offset < b.offset
                }.map(\.element)
            }
            return ctx.frames
        }()

        let innerX: Double = 56
        let innerW: Double = canvasWidth - 112
        var topY: Double = 56

        if let title = ctx.activeTitle {
            let tid = "poster::title"
            nodes.append(.text(ArtboardTextNode(
                id: tid,
                role: .headline,
                x: innerX,
                y: 44,
                w: ctx.authenticDate != nil ? innerW - 220 : innerW,
                h: 92,
                text: title,
                style: "title",
                size: 78,
                align: .start,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.58
            )))
            textMap[tid] = .posterTitle
            topY = 154
        }
        if let date = ctx.authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "story::date",
                role: .label,
                x: innerX + innerW - 210,
                y: 72,
                w: 210,
                h: 34,
                text: formatAuthenticDate(date),
                style: "micro",
                align: .end,
                vAlign: .middle,
                maxLines: 1
            )))
            topY = max(topY, 120)
        }

        let bottomLimit: Double = 1544
        let gap: Double = 22
        let heroIdx = orderedFrames.firstIndex(where: { $0.assetToken == ctx.heroFrame.assetToken }) ?? 0

        // Allocate vertical spans proportionally to natural aspect (hero gets 1.7x weight)
        let weights: [Double] = orderedFrames.enumerated().map { idx, f in
            let base = (idx == heroIdx) ? 1.75 : 1.0
            let aspectFactor = f.aspectRatio < 0.90 ? 1.18 : 0.92
            return base * aspectFactor
        }
        let weightSum = max(1.0, weights.reduce(0, +))
        let totalSpan = bottomLimit - topY - gap * Double(max(0, orderedFrames.count - 1))

        var curY = topY
        for (idx, frame) in orderedFrames.enumerated() {
            let isHero = (idx == heroIdx)
            let slotH = max(210.0, (totalSpan * (weights[idx] / weightSum)).rounded())
            let note = ctx.notesByToken[frame.assetToken]
            let pid = "photo::\(frame.assetToken)"
            photoMap[pid] = frame.assetToken

            // Match photo width to slotH * aspectRatio so vertical frames aren't stretched into wide horizontal bars!
            let idealW = slotH * max(0.65, min(1.85, frame.aspectRatio))
            let pW: Double = isHero
                ? min(innerW, max(innerW * 0.62, idealW)).rounded()
                : min(innerW, max(innerW * 0.44, idealW)).rounded()
            let pX: Double = (idx % 2 == 1 && pW < innerW - 140) ? (innerX + innerW - pW) : innerX
            let pRect = CGRect(x: pX, y: curY, width: pW, height: slotH)
            nodes.append(.photo(makePrintPhotoNode(frame: frame, id: pid, rect: pRect, isHero: isHero, ctx: ctx)))

            // Side-gutter note or authentic timestamp in clean negative space beside narrow frame
            let sideSpaceLeft = pX - innerX
            let sideSpaceRight = (innerX + innerW) - pRect.maxX
            if let note {
                let nid = "note::\(frame.assetToken)"
                if sideSpaceRight >= 210 {
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: pRect.maxX + 24, y: curY + 12,
                        w: sideSpaceRight - 24, h: min(140, slotH - 16),
                        text: note, style: "note", align: .start, vAlign: .top, maxLines: 3
                    )))
                } else if sideSpaceLeft >= 210 {
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: innerX, y: curY + 12,
                        w: sideSpaceLeft - 24, h: min(140, slotH - 16),
                        text: note, style: "note", align: .end, vAlign: .top, maxLines: 3
                    )))
                } else {
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: pRect.minX + 16, y: pRect.maxY - 52,
                        w: pRect.width - 32, h: 42,
                        text: note, style: "note", fill: "#FAF7F2", align: .start, vAlign: .bottom, maxLines: 1,
                        badge: ArtboardTextBadge(fill: "#141416", padX: 10, padY: 4, radius: 2)
                    )))
                }
                textMap[nid] = .photoNote(assetToken: frame.assetToken)
            } else if let m = ctx.snapshot.frameLocalMetadata[frame.assetToken], m.hasReliableCaptureTime, let ts = m.capturedTimestamp {
                let timeStr = formatAuthenticTime(Date(timeIntervalSince1970: ts))
                if sideSpaceRight >= 120 {
                    nodes.append(.text(ArtboardTextNode(
                        id: "story::time_\(idx)", role: .label, x: pRect.maxX + 20, y: pRect.maxY - 34,
                        w: sideSpaceRight - 20, h: 30, text: timeStr, style: "micro", align: .start, maxLines: 1
                    )))
                } else if sideSpaceLeft >= 120 {
                    nodes.append(.text(ArtboardTextNode(
                        id: "story::time_\(idx)", role: .label, x: innerX, y: pRect.maxY - 34,
                        w: sideSpaceLeft - 20, h: 30, text: timeStr, style: "micro", align: .end, maxLines: 1
                    )))
                }
            }

            curY += slotH + gap
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // ⑥ 范式 B · 日系棉纸册 / 美术馆白墙（Kinfolk Cotton Book）：
    // 暖棉纸压纹肌理 + 三层中西混排杂志刊头 + 非对称呼吸留白 + 竖排汉字导览
    // ⑥ 素棉日刊（Warm Cotton Edition）：
    // 暖棉纸压纹肌理 + 无框显影铜编目边注 / 真实 EXIF 铭牌 + 留白密度响应 + 支持竖排标题
    static func buildMagazinePageNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let hero = ctx.heroFrame
        let others = Array(ctx.frames.filter { $0.assetToken != hero.assetToken }.prefix(3))
        let wallMargin: Double = max(48.0, min(116.0, (78.0 * ctx.densityMarginScale).rounded()))
        let innerW = canvasWidth - wallMargin * 2
        let galleryShadow = ArtboardShadow(dx: 0, dy: 10, blur: 26, color: "#000000", opacity: ctx.paletteSpec.isDark ? 0.34 : 0.08)

        let exifPlate = formatAuthenticExifPlate(ctx: ctx)
        let useVerticalTitle = ctx.preferVerticalTitle && (ctx.activeTitle != nil)

        if others.isEmpty {
            let depthHeroRect: CGRect = {
                let stageTop: Double = 114.0
                let stageBottom: Double = (ctx.userFootNote != nil || ctx.notesByToken[hero.assetToken] != nil) ? 1476.0 : 1516.0
                let stageMaxH = stageBottom - stageTop
                let ar = max(0.66, min(1.50, hero.aspectRatio))
                var pW = innerW
                var pH = (pW / ar).rounded()
                if pH > stageMaxH {
                    pH = stageMaxH
                    pW = min(innerW, (pH * ar).rounded())
                }
                let pX = ((canvasWidth - pW) * 0.5).rounded()
                let pY = (stageTop + (stageMaxH - pH) * 0.42).rounded()
                return CGRect(x: pX, y: pY, width: pW, height: pH)
            }()
            if let depth = attemptDepthCoverSandwich(
                ctx: ctx,
                heroRect: depthHeroRect,
                shadow: galleryShadow,
                titleFill: "#FAF8F4"
            ) {
                let topLockup = buildEditorialLockupNodes(
                    x: wallMargin,
                    y: 52,
                    width: innerW,
                    issueLabel: ctx.issueLabel,
                    mesoTitle: nil,
                    microText: exifPlate,
                    inkFill: "ink",
                    mutedFill: "muted",
                    copperFill: "copper",
                    ruleFill: "rule",
                    align: .start,
                    mesoSize: 52.0,
                    idPrefix: "cotton_lockup",
                    textMap: &textMap
                )
                nodes.append(contentsOf: topLockup.nodes)
                let heroId = depth.basePhoto.id ?? "photo::\(hero.assetToken)"
                photoMap[heroId] = hero.assetToken
                nodes.append(.photo(depth.basePhoto))
                nodes.append(.rect(depth.scrimNode))
                nodes.append(.text(depth.titleNode))
                textMap[depth.titleNode.id ?? "poster::title"] = .posterTitle
                nodes.append(.photo(depth.matteForegroundNode))

                if let hNote = ctx.notesByToken[hero.assetToken] {
                    let nid = "note::\(hero.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: depthHeroRect.minX, y: depthHeroRect.maxY + 18,
                        w: depthHeroRect.width, h: 36, text: hNote, style: "caption", size: 18, align: .center, maxLines: 1, minScale: 0.72
                    )))
                    textMap[nid] = .photoNote(assetToken: hero.assetToken)
                }
            } else {
                let lockup = buildEditorialLockupNodes(
                    x: wallMargin,
                    y: 56,
                    width: innerW,
                    issueLabel: ctx.issueLabel,
                    mesoTitle: useVerticalTitle ? nil : ctx.activeTitle,
                    microText: exifPlate,
                    inkFill: "ink",
                    mutedFill: "muted",
                    copperFill: "copper",
                    ruleFill: "rule",
                    align: .start,
                    mesoSize: 52.0,
                    idPrefix: "cotton_lockup",
                    textMap: &textMap
                )
                nodes.append(contentsOf: lockup.nodes)

                let stageTop = max(136.0, lockup.bottomY + 26.0)
                let stageBottom: Double = ctx.userFootNote != nil ? 1480.0 : 1516.0
                let stageMaxH = max(480.0, stageBottom - stageTop)
                let rightColW: Double = useVerticalTitle ? 124.0 : 0.0
                let availW = innerW - rightColW
                let ar = max(0.62, min(1.85, hero.aspectRatio))
                var pW = min(availW, ctx.layoutDensity == .airy ? 820.0 : (ctx.layoutDensity == .dense ? availW : 940.0))
                var pH = (pW / ar).rounded()
                if pH > stageMaxH {
                    pH = stageMaxH
                    pW = (pH * ar).rounded()
                }
                let pX = useVerticalTitle ? wallMargin : ((canvasWidth - pW) * 0.5).rounded()
                let pY = (stageTop + (stageMaxH - pH) * 0.46).rounded()
                let heroRect = CGRect(x: pX, y: pY, width: pW, height: pH)
                let heroId = "photo::\(hero.assetToken)"
                photoMap[heroId] = hero.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx, shadow: galleryShadow)))

                if useVerticalTitle, let title = ctx.activeTitle {
                    let tid = "poster::title"
                    let colX = heroRect.maxX + 24
                    let colW = max(72.0, canvasWidth - wallMargin - colX)
                    nodes.append(.text(ArtboardTextNode(
                        id: tid, role: .headline,
                        x: colX, y: heroRect.minY, w: colW, h: min(640.0, heroRect.height),
                        text: title, style: "galleryTitle", fill: "ink",
                        size: min(56.0, max(38.0, colW * 0.54)),
                        letterSpacing: 8.0, lineHeight: 1.20, align: .center, vAlign: .top,
                        writingMode: .verticalRL, minScale: 0.60
                    )))
                    textMap[tid] = .posterTitle
                }

                if let hNote = ctx.notesByToken[hero.assetToken] {
                    let nid = "note::\(hero.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: pX, y: heroRect.maxY + 18,
                        w: pW, h: 36, text: hNote, style: "caption", size: 18, align: .center, maxLines: 1, minScale: 0.72
                    )))
                    textMap[nid] = .photoNote(assetToken: hero.assetToken)
                }
            }
        } else if others.count == 1 {
            let sub = others[0]
            let heroW: Double = hero.aspectRatio >= 1.10 ? min(innerW * 0.74, 760) : min(innerW * 0.58, 590)
            let heroH = max(440.0, min(720.0, (heroW / max(0.62, min(1.75, hero.aspectRatio))).rounded()))
            let heroRect = CGRect(x: wallMargin, y: 120, width: heroW, height: heroH)
            let heroId = "photo::\(hero.assetToken)"
            photoMap[heroId] = hero.assetToken
            nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx, shadow: galleryShadow)))

            // Vertical Chinese editorial column in open upper-right gallery pocket
            let rightPocketW = canvasWidth - wallMargin - heroRect.maxX - 28
            if rightPocketW >= 96, let title = ctx.activeTitle {
                let compactCJK = title.replacingOccurrences(of: " ", with: "")
                if useVerticalTitle || compactCJK.range(of: #"^[\u4e00-\u9fff。·日]{2,7}$"#, options: .regularExpression) != nil {
                    let tid = "poster::title"
                    nodes.append(.text(ArtboardTextNode(
                        id: tid, role: .headline,
                        x: heroRect.maxX + 24, y: 126, w: rightPocketW, h: min(560, heroH),
                        text: compactCJK, style: "galleryTitle", size: min(56.0, max(38.0, rightPocketW * 0.42)),
                        letterSpacing: 8.0, lineHeight: 1.2, align: .center, vAlign: .top, writingMode: .verticalRL, minScale: 0.62
                    )))
                    textMap[tid] = .posterTitle
                }
            }

            let subMaxW = innerW - 340
            let subW: Double = max(420.0, min(subMaxW, sub.aspectRatio >= 1.10 ? 630 : 490))
            let subH = max(360.0, min(1450.0 - heroRect.maxY - 64.0, (subW / max(0.62, min(1.75, sub.aspectRatio))).rounded()))
            let subRect = CGRect(x: canvasWidth - wallMargin - subW, y: max(heroRect.maxY + 52, 1450.0 - subH), width: subW, height: subH)
            let sid = "photo::\(sub.assetToken)"
            photoMap[sid] = sub.assetToken
            nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: subRect, isHero: false, ctx: ctx, shadow: galleryShadow)))

            let leftPocketW = max(300.0, subRect.minX - wallMargin - 36)
            let needTitleInLockup = (textMap["poster::title"] == nil)
            let lockup = buildEditorialLockupNodes(
                x: wallMargin,
                y: max(heroRect.maxY + 46, subRect.maxY - (needTitleInLockup && ctx.activeTitle != nil ? 170 : 88)),
                width: leftPocketW,
                issueLabel: ctx.issueLabel,
                mesoTitle: needTitleInLockup ? ctx.activeTitle : nil,
                microText: exifPlate,
                inkFill: "ink",
                mutedFill: "muted",
                copperFill: "copper",
                ruleFill: "rule",
                align: .start,
                mesoSize: 48.0,
                idPrefix: "cotton_lockup",
                textMap: &textMap
            )
            nodes.append(contentsOf: lockup.nodes)

            if let hNote = ctx.notesByToken[hero.assetToken] {
                let nid = "note::\(hero.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption, x: heroRect.minX, y: heroRect.maxY + 12,
                    w: heroRect.width, h: 34, text: hNote, style: "caption", size: 18, maxLines: 1, minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: hero.assetToken)
            }
            if let sNote = ctx.notesByToken[sub.assetToken] {
                let nid = "note::\(sub.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption, x: subRect.minX, y: subRect.maxY + 12,
                    w: subRect.width, h: 34, text: sNote, style: "caption", size: 18, align: .end, maxLines: 1, minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: sub.assetToken)
            }
        } else {
            let lockup = buildEditorialLockupNodes(
                x: wallMargin,
                y: 52,
                width: innerW,
                issueLabel: ctx.issueLabel,
                mesoTitle: useVerticalTitle ? nil : ctx.activeTitle,
                microText: exifPlate,
                inkFill: "ink",
                mutedFill: "muted",
                copperFill: "copper",
                ruleFill: "rule",
                align: .start,
                mesoSize: 50.0,
                idPrefix: "cotton_lockup",
                textMap: &textMap
            )
            nodes.append(contentsOf: lockup.nodes)

            let hasHeroNote = (ctx.notesByToken[hero.assetToken] != nil)
            let heroTop = max(136.0, lockup.bottomY + 26.0)
            let rightColW: Double = useVerticalTitle ? 116.0 : 0.0
            let heroAreaW = innerW - rightColW
            // S2-01: Align 3-4 photo hero strictly to the outer grid axis (`wallMargin ... canvasWidth - wallMargin`)
            // matching both top editorial title and lower companion row, eliminating awkward inset & 17% dead bottom margin!
            let heroW = heroAreaW
            let heroMaxH: Double = hasHeroNote ? 736.0 : 776.0
            let heroH = max(500.0, min(heroMaxH, (heroW / max(1.18, min(1.75, hero.aspectRatio))).rounded()))
            let heroX = wallMargin
            let heroRect = CGRect(x: heroX, y: heroTop, width: heroW, height: heroH)
            let heroId = "photo::\(hero.assetToken)"
            photoMap[heroId] = hero.assetToken
            nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx, shadow: galleryShadow)))

            if useVerticalTitle, let title = ctx.activeTitle {
                let tid = "poster::title"
                let colX = heroRect.maxX + 20
                let colW = max(72.0, canvasWidth - wallMargin - colX)
                nodes.append(.text(ArtboardTextNode(
                    id: tid, role: .headline,
                    x: colX, y: heroRect.minY, w: colW, h: min(560.0, heroRect.height),
                    text: title, style: "galleryTitle", fill: "ink",
                    size: min(52.0, max(36.0, colW * 0.52)),
                    letterSpacing: 8.0, lineHeight: 1.2, align: .center, vAlign: .top,
                    writingMode: .verticalRL, minScale: 0.60
                )))
                textMap[tid] = .posterTitle
            }

            let gap: Double = max(16.0, (22.0 * ctx.densityMarginScale).rounded())
            let (rowRects, rawH) = computeProportionalRow(
                frames: others, x: wallMargin, totalWidth: innerW, gap: gap, minHeight: 260, maxHeight: 480
            )
            // Reserve >=54px clean vertical gutter when hero_note is present so caption NEVER touches lower companion row!
            let heroRowClearance: Double = hasHeroNote ? max(56.0, gap + 32.0) : max(24.0, gap + 6.0)
            let rowY = heroRect.maxY + heroRowClearance
            let finalH = min(rawH, max(240.0, 1484.0 - rowY)).rounded()
            for (idx, sub) in others.enumerated() where idx < rowRects.count {
                let r0 = rowRects[idx]
                let sRect = CGRect(x: r0.minX, y: rowY, width: r0.width, height: finalH)
                let sid = "photo::\(sub.assetToken)"
                photoMap[sid] = sub.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx, shadow: galleryShadow)))
                if let sNote = ctx.notesByToken[sub.assetToken] {
                    let nid = "note::\(sub.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: sRect.minX, y: sRect.maxY + 10,
                        w: sRect.width, h: 34, text: sNote, style: "caption", size: 17, maxLines: 1, minScale: 0.70
                    )))
                    textMap[nid] = .photoNote(assetToken: sub.assetToken)
                }
            }
            if let hNote = ctx.notesByToken[hero.assetToken] {
                let nid = "note::\(hero.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption, x: heroRect.minX, y: heroRect.maxY + 12,
                    w: heroRect.width, h: 30, text: hNote, style: "caption", size: 17, vAlign: .middle, maxLines: 1, minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: hero.assetToken)
            }
        }

        if let foot = ctx.userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid, role: .caption, x: wallMargin, y: 1524, w: 620, h: 30,
                text: foot, style: "micro", size: 13, align: .start, maxLines: 1
            )))
            textMap[fid] = .footNote
        }
        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // ⑦ 日光画报（Daylight Press · &Premium / Brutus High-White Coated Editorial Stock）
    // 白瓷画报纸底 (#FAF9F6) + 清朗极细排版线 + 现代衬线大标 + 克制边注（零贴纸、零花边、零手账风）
    static func buildDaylightEditorialNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let hero = ctx.heroFrame
        let others = Array(ctx.frames.filter { $0.assetToken != hero.assetToken }.prefix(3))
        let margin: Double = max(48.0, min(104.0, (70.0 * ctx.densityMarginScale).rounded()))
        let innerW = canvasWidth - margin * 2
        let softShadow = ArtboardShadow(dx: 0, dy: 8, blur: 22, color: "#000000", opacity: ctx.paletteSpec.isDark ? 0.28 : 0.05)

        // Authentic right-hand header metadata (never fabricates date or software slogans)
        let headerRightText: String = {
            if let date = ctx.authenticDate {
                let cal = Calendar(identifier: .gregorian)
                let mo = cal.component(.month, from: date)
                let day = cal.component(.day, from: date)
                let hour = cal.component(.hour, from: date)
                let min = cal.component(.minute, from: date)
                if let meta = ctx.snapshot.frameLocalMetadata[hero.assetToken],
                   let fl = meta.exifFocalLengthMm, fl >= 8, fl <= 1200
                {
                    return String(format: "%dmm  ·  %02d.%02d", Int(fl.rounded()), mo, day)
                }
                return String(format: "%02d.%02d  ·  %02d:%02d", mo, day, hour, min)
            }
            if let meta = ctx.snapshot.frameLocalMetadata[hero.assetToken],
               let fl = meta.exifFocalLengthMm, fl >= 8, fl <= 1200
            {
                if let ap = meta.exifAperture, ap >= 0.7, ap <= 64 {
                    let apStr = abs(ap - ap.rounded()) < 0.05 ? String(format: "f/%.0f", ap) : String(format: "f/%.1f", ap)
                    return "\(Int(fl.rounded()))mm  ·  \(apStr)"
                }
                return "\(Int(fl.rounded()))mm"
            }
            return "DAYLIGHT PRESS"
        }()

        // Crisp top editorial running header (&Premium / Brutus magazine header rule)
        let headerY: Double = 52.0
        nodes.append(.text(ArtboardTextNode(
            id: "daylight::header_left",
            role: .label,
            x: margin,
            y: headerY,
            w: innerW * 0.56,
            h: 22,
            text: "\(ctx.issueLabel.uppercased())  ·  DAYLIGHT",
            style: "lockupMicro",
            fill: "muted",
            size: 13.0,
            letterSpacing: 2.8,
            align: .start,
            vAlign: .middle,
            maxLines: 1
        )))
        nodes.append(.text(ArtboardTextNode(
            id: "daylight::header_right",
            role: .label,
            x: margin + innerW * 0.52,
            y: headerY,
            w: innerW * 0.48,
            h: 22,
            text: headerRightText,
            style: "lockupMicro",
            fill: "muted",
            size: 13.0,
            letterSpacing: 2.2,
            align: .end,
            vAlign: .middle,
            maxLines: 1
        )))
        let topRuleY = headerY + 34.0
        nodes.append(.line(ArtboardLineNode(
            id: "daylight::top_rule",
            opacity: 0.90,
            role: .decor,
            x1: margin,
            y1: topRuleY,
            x2: canvasWidth - margin,
            y2: topRuleY,
            stroke: "rule",
            strokeWidth: 1.0
        )))

        let useVerticalTitle = ctx.preferVerticalTitle && (ctx.activeTitle != nil)

        if others.isEmpty {
            let depthHeroRect: CGRect = {
                let stageTop = topRuleY + 26.0
                let stageBottom: Double = (ctx.notesByToken[hero.assetToken] != nil || ctx.userFootNote != nil) ? 1476.0 : 1516.0
                let stageMaxH = stageBottom - stageTop
                let ar = max(0.66, min(1.50, hero.aspectRatio))
                var pW = innerW
                var pH = (pW / ar).rounded()
                if pH > stageMaxH {
                    pH = stageMaxH
                    pW = min(innerW, (pH * ar).rounded())
                }
                let pX = ((canvasWidth - pW) * 0.5).rounded()
                let pY = (stageTop + (stageMaxH - pH) * 0.44).rounded()
                return CGRect(x: pX, y: pY, width: pW, height: pH)
            }()
            if let depth = attemptDepthCoverSandwich(
                ctx: ctx,
                heroRect: depthHeroRect,
                shadow: softShadow,
                titleFill: "#FAF9F6"
            ) {
                let heroId = depth.basePhoto.id ?? "photo::\(hero.assetToken)"
                photoMap[heroId] = hero.assetToken
                nodes.append(.photo(depth.basePhoto))
                nodes.append(.rect(depth.scrimNode))
                nodes.append(.text(depth.titleNode))
                textMap[depth.titleNode.id ?? "poster::title"] = .posterTitle
                nodes.append(.photo(depth.matteForegroundNode))

                if let hNote = ctx.notesByToken[hero.assetToken] {
                    let nid = "note::\(hero.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption,
                        x: depthHeroRect.minX, y: depthHeroRect.maxY + 20.0,
                        w: depthHeroRect.width, h: 36.0,
                        text: hNote, style: "caption", fill: "muted",
                        size: 19.0, align: .center,
                        vAlign: .middle, maxLines: 1, minScale: 0.72
                    )))
                    textMap[nid] = .photoNote(assetToken: hero.assetToken)
                }
            } else {
                // Single-frame Daylight Editorial Plate: spacious porcelain frame + crisp rule + modern serif title & margin note below
                let hasBottomHeadline = !useVerticalTitle && (ctx.activeTitle != nil)
                let bottomReserve: Double = hasBottomHeadline ? 204.0 : (ctx.notesByToken[hero.assetToken] != nil || ctx.userFootNote != nil ? 128.0 : 88.0)
                let stageTop = topRuleY + 34.0
                let stageBottom = canvasHeight - bottomReserve
                let stageMaxH = max(560.0, stageBottom - stageTop)
                let rightColW: Double = useVerticalTitle ? 126.0 : 0.0
                let availW = innerW - rightColW
                let ar = max(0.62, min(1.85, hero.aspectRatio))
                var pW = min(availW, ctx.layoutDensity == .airy ? 880.0 : (ctx.layoutDensity == .dense ? availW : 990.0))
                var pH = (pW / ar).rounded()
                if pH > stageMaxH {
                    pH = stageMaxH
                    pW = (pH * ar).rounded()
                }
                let pX = useVerticalTitle ? margin : ((canvasWidth - pW) * 0.5).rounded()
                let pY = (stageTop + (stageMaxH - pH) * 0.45).rounded()
                let heroRect = CGRect(x: pX, y: pY, width: pW, height: pH)
                let heroId = "photo::\(hero.assetToken)"
                photoMap[heroId] = hero.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx, shadow: softShadow)))

                if useVerticalTitle, let title = ctx.activeTitle {
                    let tid = "poster::title"
                    let colX = heroRect.maxX + 24
                    let colW = max(72.0, canvasWidth - margin - colX)
                    nodes.append(.text(ArtboardTextNode(
                        id: tid, role: .headline,
                        x: colX, y: heroRect.minY, w: colW, h: min(640.0, heroRect.height),
                        text: title, style: "galleryTitle", fill: "ink",
                        size: min(56.0, max(38.0, colW * 0.54)),
                        letterSpacing: 8.0, lineHeight: 1.20, align: .center, vAlign: .top,
                        writingMode: .verticalRL, minScale: 0.60
                    )))
                    textMap[tid] = .posterTitle
                }

                // Crisp hairline rule separating plate & modern serif colophon row
                let footerRuleY = min(canvasHeight - 156.0, heroRect.maxY + 36.0)
                nodes.append(.line(ArtboardLineNode(
                    id: "daylight::bottom_rule",
                    opacity: 0.85,
                    role: .decor,
                    x1: margin,
                    y1: footerRuleY,
                    x2: canvasWidth - margin,
                    y2: footerRuleY,
                    stroke: "rule",
                    strokeWidth: 1.0
                )))

                if hasBottomHeadline, let title = ctx.activeTitle {
                    let tid = "poster::title"
                    let hasSideNote = (ctx.notesByToken[hero.assetToken] != nil || ctx.userFootNote != nil)
                    let titleW = hasSideNote ? (innerW * 0.62) : innerW
                    nodes.append(.text(ArtboardTextNode(
                        id: tid, role: .headline,
                        x: margin, y: footerRuleY + 24.0, w: titleW, h: 72.0,
                        text: title, style: "lockupTitle", fill: "ink",
                        size: 50.0, letterSpacing: 2.6, lineHeight: 1.12,
                        align: .start, vAlign: .top, maxLines: 1, minScale: 0.62
                    )))
                    textMap[tid] = .posterTitle
                }

                if let hNote = ctx.notesByToken[hero.assetToken] {
                    let nid = "note::\(hero.assetToken)"
                    let noteX = hasBottomHeadline ? (margin + innerW * 0.60) : margin
                    let noteW = hasBottomHeadline ? (innerW * 0.40) : innerW
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption,
                        x: noteX, y: footerRuleY + (hasBottomHeadline ? 38.0 : 24.0),
                        w: noteW, h: 42.0,
                        text: hNote, style: "caption", fill: "muted",
                        size: 19.0, align: hasBottomHeadline ? .end : .start,
                        vAlign: .middle, maxLines: 1, minScale: 0.72
                    )))
                    textMap[nid] = .photoNote(assetToken: hero.assetToken)
                }
            }
        } else if others.count == 1 {
            // Two-frame Daylight Editorial Spread: crisp horizontal hero + thin rule + modern editorial title block & companion plate
            let sub = others[0]
            let stageTop = topRuleY + 28.0
            let heroW = (hero.aspectRatio >= 1.10) ? innerW : min(innerW * 0.74, 780.0).rounded()
            let heroH = max(460.0, min(720.0, (heroW / max(0.66, min(1.85, hero.aspectRatio))).rounded()))
            let heroX = ((canvasWidth - heroW) * 0.5).rounded()
            let heroRect = CGRect(x: heroX, y: stageTop, width: heroW, height: heroH)
            let heroId = "photo::\(hero.assetToken)"
            photoMap[heroId] = hero.assetToken
            nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx, shadow: softShadow)))

            let midRuleY = heroRect.maxY + 30.0
            nodes.append(.line(ArtboardLineNode(
                id: "daylight::mid_rule",
                opacity: 0.85,
                role: .decor,
                x1: margin,
                y1: midRuleY,
                x2: canvasWidth - margin,
                y2: midRuleY,
                stroke: "rule",
                strokeWidth: 1.0
            )))

            let lowerTop = midRuleY + 30.0
            let lowerMaxH = max(360.0, 1480.0 - lowerTop)
            let subW = max(440.0, min(innerW * 0.56, sub.aspectRatio >= 1.10 ? 580.0 : 480.0)).rounded()
            let subH = max(320.0, min(lowerMaxH, (subW / max(0.64, min(1.75, sub.aspectRatio))).rounded()))
            let subRect = CGRect(x: canvasWidth - margin - subW, y: lowerTop, width: subW, height: subH)
            let sid = "photo::\(sub.assetToken)"
            photoMap[sid] = sub.assetToken
            nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: subRect, isHero: false, ctx: ctx, shadow: softShadow)))

            let leftColW = max(280.0, subRect.minX - margin - 36.0)
            if let title = ctx.activeTitle {
                let tid = "poster::title"
                if useVerticalTitle {
                    nodes.append(.text(ArtboardTextNode(
                        id: tid, role: .headline,
                        x: margin, y: lowerTop, w: leftColW, h: min(440.0, subH),
                        text: title, style: "galleryTitle", fill: "ink",
                        size: min(50.0, max(36.0, leftColW * 0.24)),
                        letterSpacing: 8.0, lineHeight: 1.20, align: .start, vAlign: .top,
                        writingMode: .verticalRL, minScale: 0.62
                    )))
                } else {
                    nodes.append(.text(ArtboardTextNode(
                        id: tid, role: .headline,
                        x: margin, y: lowerTop + 8.0, w: leftColW, h: 164.0,
                        text: title, style: "lockupTitle", fill: "ink",
                        size: 46.0, letterSpacing: 2.4, lineHeight: 1.18,
                        align: .start, vAlign: .top, maxLines: 2, minScale: 0.62
                    )))
                }
                textMap[tid] = .posterTitle
            }
            if let hNote = ctx.notesByToken[hero.assetToken] {
                let nid = "note::\(hero.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption,
                    x: margin, y: max(lowerTop + 188.0, subRect.maxY - 64.0),
                    w: leftColW, h: 40.0, text: hNote, style: "caption", fill: "muted",
                    size: 18.0, align: .start, maxLines: 2, minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: hero.assetToken)
            }
            if let sNote = ctx.notesByToken[sub.assetToken] {
                let nid = "note::\(sub.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption,
                    x: subRect.minX, y: subRect.maxY + 12.0,
                    w: subRect.width, h: 34.0, text: sNote, style: "caption", fill: "muted",
                    size: 18.0, align: .end, maxLines: 1, minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: sub.assetToken)
            }
        } else {
            // S2-01: 3-4 Frame Daylight Editorial Grid: crisp header + bold modern serif masthead (>=72px!)
            // + full-axis aligned hero + hairline rule + aligned companion row (distinct identity vs warmCotton!)
            var cursorY = topRuleY + 26.0
            if !useVerticalTitle, let title = ctx.activeTitle {
                let tid = "poster::title"
                let isLatin = isPureLatinMasthead(title)
                let headlineSize: Double = isLatin ? 84.0 : (title.count <= 5 ? 78.0 : 72.0)
                nodes.append(.text(ArtboardTextNode(
                    id: tid, role: .headline,
                    x: margin, y: cursorY, w: innerW, h: 92.0,
                    text: title, style: isLatin ? "latinDisplay" : "title", fill: "ink",
                    size: headlineSize, letterSpacing: isLatin ? 1.4 : 3.2, lineHeight: 1.08,
                    align: .start, vAlign: .middle, maxLines: 1, minScale: 0.60
                )))
                textMap[tid] = .posterTitle
                cursorY += 106.0
            }

            let hasHeroNote = (ctx.notesByToken[hero.assetToken] != nil)
            let rightColW: Double = useVerticalTitle ? 116.0 : 0.0
            let heroAreaW = innerW - rightColW
            // Strict outer grid-axis alignment (`margin ... canvasWidth - margin`)
            let heroW = heroAreaW
            let heroH = max(480.0, min(hasHeroNote ? 700.0 : 748.0, (heroW / max(1.22, min(1.75, hero.aspectRatio))).rounded()))
            let heroX = margin
            let heroRect = CGRect(x: heroX, y: cursorY, width: heroW, height: heroH)
            let heroId = "photo::\(hero.assetToken)"
            photoMap[heroId] = hero.assetToken
            nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx, shadow: softShadow)))

            if useVerticalTitle, let title = ctx.activeTitle {
                let tid = "poster::title"
                let colX = heroRect.maxX + 20
                let colW = max(72.0, canvasWidth - margin - colX)
                nodes.append(.text(ArtboardTextNode(
                    id: tid, role: .headline,
                    x: colX, y: heroRect.minY, w: colW, h: min(560.0, heroRect.height),
                    text: title, style: "galleryTitle", fill: "ink",
                    size: min(52.0, max(36.0, colW * 0.52)),
                    letterSpacing: 8.0, lineHeight: 1.2, align: .center, vAlign: .top,
                    writingMode: .verticalRL, minScale: 0.60
                )))
                textMap[tid] = .posterTitle
            }

            let dividerY = heroRect.maxY + (hasHeroNote ? 48.0 : 22.0)
            nodes.append(.line(ArtboardLineNode(
                id: "daylight::grid_rule",
                opacity: 0.80,
                role: .decor,
                x1: margin,
                y1: dividerY,
                x2: canvasWidth - margin,
                y2: dividerY,
                stroke: "rule",
                strokeWidth: 0.9
            )))

            let gap: Double = max(16.0, (20.0 * ctx.densityMarginScale).rounded())
            let (rowRects, rawH) = computeProportionalRow(
                frames: others, x: margin, totalWidth: innerW, gap: gap, minHeight: 260, maxHeight: 460
            )
            let rowY = dividerY + 22.0
            let finalH = min(rawH, max(240.0, 1484.0 - rowY)).rounded()
            for (idx, sub) in others.enumerated() where idx < rowRects.count {
                let r0 = rowRects[idx]
                let sRect = CGRect(x: r0.minX, y: rowY, width: r0.width, height: finalH)
                let sid = "photo::\(sub.assetToken)"
                photoMap[sid] = sub.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx, shadow: softShadow)))
                if let sNote = ctx.notesByToken[sub.assetToken] {
                    let nid = "note::\(sub.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: sRect.minX, y: sRect.maxY + 10,
                        w: sRect.width, h: 34, text: sNote, style: "caption", fill: "muted", size: 17, maxLines: 1, minScale: 0.70
                    )))
                    textMap[nid] = .photoNote(assetToken: sub.assetToken)
                }
            }
            if let hNote = ctx.notesByToken[hero.assetToken] {
                let nid = "note::\(hero.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption, x: margin, y: heroRect.maxY + 12,
                    w: innerW, h: 24, text: hNote, style: "micro11", fill: "muted", size: 14, align: .end, vAlign: .middle, maxLines: 1, minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: hero.assetToken)
            }
        }

        if let foot = ctx.userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid, role: .caption, x: margin, y: 1528, w: innerW, h: 28,
                text: foot, style: "micro", fill: "muted", size: 13, align: .start, maxLines: 1
            )))
            textMap[fid] = .footNote
        }
        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // MARK: - Editorial Frameless Developing-Copper Catalog Lockup & Authentic EXIF Plate

    /// Formats a genuine EXIF camera nameplate (`28mm · f/1.8 · 04.22`) from verified on-device metadata only.
    /// Falls back quietly to authentic date or compact frame count (`04.22 · 04P` or `04P · 零印`), never black capsules (`03 FRAMES`).
    public static func formatAuthenticExifPlate(
        frame: SemanticFrame,
        localMetadata: [String: FrameLocalMetadata],
        authenticDate: Date?,
        frameCount: Int
    ) -> String {
        let meta = localMetadata[frame.assetToken]
        var parts: [String] = []
        if let fl = meta?.exifFocalLengthMm, fl >= 8, fl <= 1200 {
            parts.append("\(Int(fl.rounded()))mm")
        }
        if let ap = meta?.exifAperture, ap >= 0.7, ap <= 64 {
            let formattedAp = (abs(ap - ap.rounded()) < 0.05)
                ? String(format: "f/%.0f", ap)
                : String(format: "f/%.1f", ap)
            parts.append(formattedAp)
        }
        if let date = authenticDate {
            let cal = Calendar(identifier: .gregorian)
            let mo = cal.component(.month, from: date)
            let day = cal.component(.day, from: date)
            parts.append(String(format: "%02d.%02d", mo, day))
        }
        if parts.isEmpty {
            return fzL("artboard.meta.frames_brand", max(1, frameCount))
        }
        if parts.count == 1 {
            parts.append(fzL("common.frame_count", max(1, frameCount)))
        }
        return parts.joined(separator: "  ·  ")
    }

    static func formatAuthenticExifPlate(ctx: LayoutBuildContext) -> String {
        let resolvedFrameCount = max(ctx.frames.count, ctx.deckTotalPhotoCount ?? 0)
        let base = formatAuthenticExifPlate(
            frame: ctx.heroFrame,
            localMetadata: ctx.snapshot.frameLocalMetadata,
            authenticDate: ctx.authenticDate,
            frameCount: resolvedFrameCount
        )
        if let totalPages = ctx.deckTotalPageCount, totalPages > 1, base.hasSuffix("FOLIOZERO") {
            return fzL("artboard.meta.pages_frames", totalPages, max(1, resolvedFrameCount))
        }
        return base
    }

    static func editorialMacroAnchor(
        authenticDate: Date?,
        heroFrame: SemanticFrame,
        preferTime: Bool = false
    ) -> String {
        if let date = authenticDate {
            let cal = Calendar(identifier: .gregorian)
            if preferTime {
                let h = cal.component(.hour, from: date)
                let m = cal.component(.minute, from: date)
                return String(format: "%02d:%02d", h, m)
            }
            let mo = cal.component(.month, from: date)
            let d = cal.component(.day, from: date)
            return String(format: "%02d.%02d", mo, d)
        }
        return "FOLIO"
    }

    private static func containsCJK(_ text: String) -> Bool {
        text.range(of: #"[\u4e00-\u9fff]"#, options: .regularExpression) != nil
    }

    /// Quiet, zero-capsule editorial catalog caption (never emits black pill `03 FRAMES` or `03P` jargon).
    static func editorialMicroCaption(
        authenticDate: Date?,
        frameCount: Int,
        filmName: String? = nil
    ) -> String {
        var parts: [String] = []
        if let date = authenticDate {
            parts.append(formatAuthenticDate(date))
        }
        parts.append(fzL("common.frame_count", max(1, frameCount)))
        if let filmName, !filmName.isEmpty {
            parts.append(filmName)
        }
        return parts.joined(separator: "  ·  ")
    }

    /// Builds a frameless archival editorial header:
    /// - When `mesoTitle == nil` (default pure-photo mode): renders ONLY a crisp frameless Developing Copper
    ///   catalog edge note (`No.001` + `0.75px` architectural rule + authentic EXIF nameplate `28mm · f/1.8 · 04.22`).
    ///   Zero giant calendar dates or heavy blocks competing with the photograph.
    /// - When `mesoTitle != nil` (user-written or OCR title): pairs restrained Regular/Medium Songti title with the fine copper catalog bar.
    static func buildEditorialLockupNodes(
        x: Double,
        y: Double,
        width: Double,
        issueLabel: String = "No.001",
        mesoTitle: String?,
        microText: String,
        inkFill: String,
        mutedFill: String,
        copperFill: String = "copper",
        ruleFill: String,
        align: ArtboardTextAlign = .start,
        mesoSize: Double = 52.0,
        idPrefix: String = "lockup",
        textMap: inout [String: ArtboardEditableTextTarget]
    ) -> (nodes: [ArtboardNode], bottomY: Double) {
        var out: [ArtboardNode] = []
        var cursorY = y

        // 1. Frameless Developing Copper issue/chapter mark (left) + authentic EXIF nameplate (right)
        let issueW: Double = issueLabel.count > 9 ? min(360.0, width * 0.48) : min(180.0, width * 0.36)
        out.append(.text(ArtboardTextNode(
            id: "\(idPrefix)::issue",
            role: .label,
            x: x,
            y: cursorY,
            w: issueW,
            h: 22,
            text: issueLabel,
            style: "monoAccent",
            fill: copperFill,
            size: 13.0,
            letterSpacing: 2.4,
            align: .start,
            vAlign: .middle,
            maxLines: 1,
            minScale: 0.72
        )))

        let exifX = x + issueW + 12.0
        let exifW = max(120.0, width - issueW - 12.0)
        out.append(.text(ArtboardTextNode(
            id: "\(idPrefix)::micro",
            role: .label,
            x: exifX,
            y: cursorY,
            w: exifW,
            h: 22,
            text: microText,
            style: "lockupMicro",
            fill: mutedFill,
            size: 12.0,
            letterSpacing: 2.4,
            align: .end,
            vAlign: .middle,
            maxLines: 1,
            minScale: 0.68
        )))
        cursorY += 28.0

        // 2. Hairline 0.75px architectural rule
        out.append(.line(ArtboardLineNode(
            id: "\(idPrefix)::rule",
            opacity: 0.28,
            role: .decor,
            x1: x,
            y1: cursorY,
            x2: x + width,
            y2: cursorY,
            stroke: ruleFill,
            strokeWidth: 0.75
        )))
        cursorY += 12.0

        // 3. Optional restrained Medium/SemiBold Songti headline (only when user wrote a title or clean signage exists)
        if let title = mesoTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            let tid = "poster::title"
            let titleWidthCap = width / max(2.2, Double(title.count) * 1.08)
            let finalMesoSize = max(42.0, min(62.0, min(mesoSize, titleWidthCap))).rounded()
            let mesoH = (finalMesoSize * 1.20).rounded()
            out.append(.text(ArtboardTextNode(
                id: tid,
                role: .headline,
                x: x,
                y: cursorY,
                w: width,
                h: mesoH,
                text: title,
                style: "lockupTitle",
                fill: inkFill,
                size: finalMesoSize,
                letterSpacing: 2.6,
                lineHeight: 1.14,
                align: align,
                vAlign: .top,
                maxLines: 1,
                minScale: 0.58
            )))
            textMap[tid] = .posterTitle
            cursorY += mesoH + 14.0
        }

        return (out, cursorY)
    }

    /// Computes non-minor face & pet bounding boxes mapped onto canvas coordinates for a full-bleed photo node.
    private static func canvasFaceRects(
        for photo: ArtboardPhotoNode,
        asset: ArtboardAssetMeta?
    ) -> [CGRect] {
        guard let asset, !asset.faces.isEmpty else { return [] }
        let (win, _) = ArtboardMaskGeometry.photoWindow(for: photo)
        let (crop, _) = ArtboardConstraintSolver.computeCropRect(photo: photo, asset: asset)
        let PW = Double(asset.cgPixelSize.width)
        let PH = Double(asset.cgPixelSize.height)
        let s = Double(win.width) / max(1.0, Double(crop.width))
        var out: [CGRect] = []
        for f in asset.faces where !f.isMinor {
            let r = f.normalizedRect
            let fx = Double(r.minX) * PW
            let fy = Double(r.minY) * PH
            let fw = Double(r.width) * PW
            let fh = Double(r.height) * PH
            let cx = Double(win.minX) + (fx - Double(crop.minX)) * s
            let cy = Double(win.minY) + (fy - Double(crop.minY)) * s
            out.append(CGRect(x: cx, y: cy, width: fw * s, height: fh * s).insetBy(dx: -24, dy: -24))
        }
        return out
    }

    /// Renders a tactile darkroom print plate without harsh thick white stickers.
    private static func makeFloatingPrintPlateNodes(
        frame: SemanticFrame,
        id: String,
        outerRect: CGRect,
        border: Double = 10.0,
        isHero: Bool,
        ctx: LayoutBuildContext,
        shadowDy: Double = 14.0,
        shadowBlur: Double = 28.0,
        shadowOpacity: Double = 0.24
    ) -> [ArtboardNode] {
        let plateShadow = ArtboardShadow(
            dx: 0,
            dy: shadowDy,
            blur: shadowBlur,
            color: "#000000",
            opacity: shadowOpacity
        )
        let plateFill = ctx.paletteSpec.isDark ? "#1C1B19" : "#FCFBF8"
        let paperNode = ArtboardNode.rect(ArtboardRectNode(
            id: "\(id)::plate",
            role: .decor,
            x: outerRect.minX,
            y: outerRect.minY,
            w: outerRect.width,
            h: outerRect.height,
            r: 0,
            fill: plateFill,
            stroke: ctx.paletteSpec.isDark ? "#FFFFFF18" : "#00000010",
            strokeWidth: 1.0,
            shadow: plateShadow
        ))
        let innerRect = CGRect(
            x: outerRect.minX + border,
            y: outerRect.minY + border,
            width: max(40, outerRect.width - border * 2),
            height: max(40, outerRect.height - border * 2)
        )
        let photo = makePrintPhotoNode(
            frame: frame,
            id: id,
            rect: innerRect,
            isHero: isHero,
            ctx: ctx
        )
        return [paperNode, .photo(photo)]
    }

    // ⑦-B 暗房黑刊（Darkroom Noir Matte Paper）：
    // 彻底移除脏糊底图与黑底圆角胶囊 -> 低饱和深炭雾面相纸 + 无框显影铜编目边注 + 真实 EXIF 铭牌
    static func buildAtmosphericPlateNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let hero = ctx.heroFrame
        let others = Array(ctx.frames.filter { $0.assetToken != hero.assetToken }.prefix(3))
        let heroId = "photo::\(hero.assetToken)"
        photoMap[heroId] = hero.assetToken

        let margin: Double = max(48.0, min(110.0, (72.0 * ctx.densityMarginScale).rounded()))
        let innerW = canvasWidth - margin * 2
        let exifPlate = formatAuthenticExifPlate(ctx: ctx)
        let useVerticalTitle = ctx.preferVerticalTitle && (ctx.activeTitle != nil)

        // Check single-hero 2.5D depth cover first so header omits duplicate mesoTitle when masthead layers behind subject
        let darkShadow = ArtboardShadow(dx: 0, dy: 16, blur: 36, color: "#000000", opacity: 0.42)
        let darkDepthHeroRect: CGRect? = {
            guard others.isEmpty else { return nil }
            let top: Double = 114.0
            let bottom: Double = (ctx.userFootNote != nil || ctx.notesByToken[hero.assetToken] != nil) ? 1480.0 : 1520.0
            let maxH = bottom - top
            let ar = max(0.66, min(1.50, hero.aspectRatio))
            var pW = innerW
            var pH = (pW / ar).rounded()
            if pH > maxH {
                pH = maxH
                pW = min(innerW, (pH * ar).rounded())
            }
            let pX = ((canvasWidth - pW) * 0.5).rounded()
            let pY = (top + (maxH - pH) * 0.42).rounded()
            return CGRect(x: pX, y: pY, width: pW, height: pH)
        }()
        let darkDepthSandwich: DepthCoverSandwich? = darkDepthHeroRect.flatMap { rect in
            attemptDepthCoverSandwich(
                ctx: ctx,
                heroRect: rect,
                shadow: darkShadow,
                photoStroke: "#FFFFFF16",
                photoStrokeWidth: 1.0,
                titleFill: "#F6F1E9"
            )
        }

        // 1. Frameless Developing Copper catalog header + authentic EXIF plate (ZERO muddy blurred background, ZERO black pills)
        let lockup = buildEditorialLockupNodes(
            x: margin,
            y: 52,
            width: innerW,
            issueLabel: ctx.issueLabel,
            mesoTitle: (useVerticalTitle || darkDepthSandwich != nil) ? nil : ctx.activeTitle,
            microText: exifPlate,
            inkFill: "ink",
            mutedFill: "muted",
            copperFill: "copper",
            ruleFill: "rule",
            align: .start,
            mesoSize: 52.0,
            idPrefix: "darkroom_lockup",
            textMap: &textMap
        )
        nodes.append(contentsOf: lockup.nodes)

        let stageTop = max(132.0, lockup.bottomY + 22.0)
        let stageBottom: Double = ctx.userFootNote != nil ? 1488.0 : 1520.0
        let stageH = max(520.0, stageBottom - stageTop)
        let rightColW: Double = useVerticalTitle ? 116.0 : 0.0

        if others.isEmpty {
            if let depth = darkDepthSandwich, let heroRect = darkDepthHeroRect {
                nodes.append(.photo(depth.basePhoto))
                nodes.append(.rect(depth.scrimNode))
                nodes.append(.text(depth.titleNode))
                textMap[depth.titleNode.id ?? "poster::title"] = .posterTitle
                nodes.append(.photo(depth.matteForegroundNode))

                if let hNote = ctx.notesByToken[hero.assetToken] {
                    let nid = "note::\(hero.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: heroRect.minX, y: heroRect.maxY + 20,
                        w: heroRect.width, h: 36, text: hNote, style: "note", fill: "ink",
                        align: .center, maxLines: 1, minScale: 0.72
                    )))
                    textMap[nid] = .photoNote(assetToken: hero.assetToken)
                }
            } else {
                let availW = innerW - rightColW
                let maxW = ctx.layoutDensity == .airy ? min(availW, 840.0) : availW
                let maxH = min(stageH - 24.0, ctx.layoutDensity == .airy ? 940.0 : 1140.0)
                let ar = max(0.58, min(1.85, hero.aspectRatio))
                var pW = maxW
                var pH = (pW / ar).rounded()
                if pH > maxH {
                    pH = maxH
                    pW = (pH * ar).rounded()
                }
                let pX = useVerticalTitle ? margin : ((canvasWidth - pW) * 0.5).rounded()
                let pY = (stageTop + (stageH - pH) * 0.46).rounded()
                let heroRect = CGRect(x: pX, y: pY, width: pW, height: pH)
                var photo = makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx, shadow: darkShadow)
                photo.stroke = "#FFFFFF16"
                photo.strokeWidth = 1.0
                nodes.append(.photo(photo))

                if useVerticalTitle, let title = ctx.activeTitle {
                    let tid = "poster::title"
                    let colX = heroRect.maxX + 20
                    let colW = max(72.0, canvasWidth - margin - colX)
                    nodes.append(.text(ArtboardTextNode(
                        id: tid, role: .headline,
                        x: colX, y: heroRect.minY, w: colW, h: min(600.0, heroRect.height),
                        text: title, style: "galleryTitle", fill: "ink",
                        size: min(54.0, max(36.0, colW * 0.52)),
                        letterSpacing: 8.0, lineHeight: 1.2, align: .center, vAlign: .top,
                        writingMode: .verticalRL, minScale: 0.60
                    )))
                    textMap[tid] = .posterTitle
                }

                if let hNote = ctx.notesByToken[hero.assetToken] {
                    let nid = "note::\(hero.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: pX, y: heroRect.maxY + 20,
                        w: pW, h: 36, text: hNote, style: "note", fill: "ink",
                        align: .center, maxLines: 1, minScale: 0.72
                    )))
                    textMap[nid] = .photoNote(assetToken: hero.assetToken)
                }
            }
        } else if others.count == 1, let sub = others.first {
            let heroAr = max(0.60, min(1.75, hero.aspectRatio))
            let heroW: Double = min(innerW - rightColW, max(540.0, heroAr >= 1.0 ? 780.0 : 600.0))
            let heroH = min(stageH * 0.56, max(380.0, (heroW / heroAr).rounded()))
            let heroRect = CGRect(x: margin, y: stageTop + 8, width: heroW, height: heroH)
            var hPhoto = makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx, shadow: darkShadow)
            hPhoto.stroke = "#FFFFFF16"
            hPhoto.strokeWidth = 1.0
            nodes.append(.photo(hPhoto))

            if useVerticalTitle, let title = ctx.activeTitle {
                let tid = "poster::title"
                let colX = heroRect.maxX + 20
                let colW = max(72.0, canvasWidth - margin - colX)
                nodes.append(.text(ArtboardTextNode(
                    id: tid, role: .headline,
                    x: colX, y: heroRect.minY, w: colW, h: min(560.0, heroRect.height),
                    text: title, style: "galleryTitle", fill: "ink",
                    size: min(52.0, max(36.0, colW * 0.50)),
                    letterSpacing: 8.0, lineHeight: 1.2, align: .center, vAlign: .top,
                    writingMode: .verticalRL, minScale: 0.60
                )))
                textMap[tid] = .posterTitle
            }

            let subAr = max(0.60, min(1.75, sub.aspectRatio))
            let availSubH = max(320.0, stageBottom - heroRect.maxY - 36.0)
            var subH = min(availSubH, 500.0)
            var subW = (subH * subAr).rounded()
            if subW > 720.0 {
                subW = 720.0
                subH = (subW / subAr).rounded()
            }
            let subRect = CGRect(
                x: canvasWidth - margin - subW,
                y: min(stageBottom - subH, heroRect.maxY + 32),
                width: subW,
                height: subH
            )
            let sid = "photo::\(sub.assetToken)"
            photoMap[sid] = sub.assetToken
            var sPhoto = makePrintPhotoNode(frame: sub, id: sid, rect: subRect, isHero: false, ctx: ctx, shadow: darkShadow)
            sPhoto.stroke = "#FFFFFF14"
            sPhoto.strokeWidth = 1.0
            nodes.append(.photo(sPhoto))

            // Frameless copper vertical side-catalog mark in bottom-left negative space (skip if identical to top-right header)
            let pocketW = max(180.0, subRect.minX - margin - 28.0)
            if pocketW >= 200.0 {
                let subExif = formatAuthenticExifPlate(
                    frame: sub,
                    localMetadata: ctx.snapshot.frameLocalMetadata,
                    authenticDate: ctx.authenticDate,
                    frameCount: ctx.frames.count
                )
                if subExif != exifPlate {
                    nodes.append(.line(ArtboardLineNode(
                        id: "darkroom::side_copper_rule", opacity: 0.65, role: .decor,
                        x1: margin, y1: subRect.maxY - 56, x2: margin + 36, y2: subRect.maxY - 56,
                        stroke: "copper", strokeWidth: 1.2
                    )))
                    nodes.append(.text(ArtboardTextNode(
                        id: "darkroom::side_exif", role: .label,
                        x: margin, y: subRect.maxY - 40, w: pocketW, h: 24,
                        text: subExif, style: "micro11", fill: "muted", align: .start, maxLines: 1, minScale: 0.70
                    )))
                }
            }

            if let hNote = ctx.notesByToken[hero.assetToken] {
                let nid = "note::\(hero.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption, x: margin, y: subRect.minY + 12,
                    w: max(200, subRect.minX - margin - 28), h: 52, text: hNote, style: "note",
                    fill: "ink", maxLines: 2, minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: hero.assetToken)
            }
        } else {
            let hasHeroNote = (ctx.notesByToken[hero.assetToken] != nil)
            let gap: Double = max(16.0, (22.0 * ctx.densityMarginScale).rounded())
            let (subRowRects, rawSubH) = computeProportionalRow(
                frames: others, x: margin, totalWidth: innerW, gap: gap, minHeight: 250, maxHeight: 420
            )
            let subH = min(420.0, max(250.0, rawSubH)).rounded()
            let heroSubClearance: Double = hasHeroNote ? 54.0 : 26.0
            let heroAvailH = max(460.0, stageH - subH - heroSubClearance - 8.0)
            let heroAreaW = innerW - rightColW
            // S2-01: Align darkroom 3-4 photo hero strictly to outer grid axis (`margin ... canvasWidth - margin`)
            let heroW = heroAreaW
            let heroH = max(460.0, min(heroAvailH, (heroW / max(1.18, min(1.75, hero.aspectRatio))).rounded()))
            let heroX = margin
            let heroRect = CGRect(x: heroX, y: stageTop + 6, width: heroW, height: heroH)
            var hPhoto = makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx, shadow: darkShadow)
            hPhoto.stroke = "#FFFFFF16"
            hPhoto.strokeWidth = 1.0
            nodes.append(.photo(hPhoto))

            if useVerticalTitle, let title = ctx.activeTitle {
                let tid = "poster::title"
                let colX = heroRect.maxX + 20
                let colW = max(72.0, canvasWidth - margin - colX)
                nodes.append(.text(ArtboardTextNode(
                    id: tid, role: .headline,
                    x: colX, y: heroRect.minY, w: colW, h: min(560.0, heroRect.height),
                    text: title, style: "galleryTitle", fill: "ink",
                    size: min(52.0, max(36.0, colW * 0.50)),
                    letterSpacing: 8.0, lineHeight: 1.2, align: .center, vAlign: .top,
                    writingMode: .verticalRL, minScale: 0.60
                )))
                textMap[tid] = .posterTitle
            }

            let subY = min(stageBottom - subH, heroRect.maxY + heroSubClearance)
            for (idx, sub) in others.enumerated() where idx < subRowRects.count {
                let r0 = subRowRects[idx]
                let subRect = CGRect(x: r0.minX, y: subY, width: r0.width, height: subH)
                let sid = "photo::\(sub.assetToken)"
                photoMap[sid] = sub.assetToken
                var sPhoto = makePrintPhotoNode(frame: sub, id: sid, rect: subRect, isHero: false, ctx: ctx, shadow: darkShadow)
                sPhoto.stroke = "#FFFFFF14"
                sPhoto.strokeWidth = 1.0
                nodes.append(.photo(sPhoto))
                if let sNote = ctx.notesByToken[sub.assetToken] {
                    let nid = "note::\(sub.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: subRect.minX, y: min(1512, subRect.maxY + 8),
                        w: subRect.width, h: 30, text: sNote, style: "caption", fill: "muted",
                        align: .start, maxLines: 1, minScale: 0.70
                    )))
                    textMap[nid] = .photoNote(assetToken: sub.assetToken)
                }
            }
            if let hNote = ctx.notesByToken[hero.assetToken] {
                let nid = "note::\(hero.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption, x: heroRect.minX, y: heroRect.maxY + 12,
                    w: heroRect.width, h: 28, text: hNote, style: "note", fill: "ink",
                    align: .start, vAlign: .middle, maxLines: 1, minScale: 0.70
                )))
                textMap[nid] = .photoNote(assetToken: hero.assetToken)
            }
        }

        if let foot = ctx.userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid, role: .caption, x: margin, y: 1540, w: innerW, h: 28,
                text: foot, style: "caption", fill: "muted", align: .start, maxLines: 1
            )))
            textMap[fid] = .footNote
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // ⑦ 满幅封面（Cover Bleed）：
    // 彻底砍掉右下角硬贴 1-3 张“邮票小图”的补丁构图！
    // 改为：单图时 100% 满幅纯图 + 无框极细编目角标；多图时主图占 77%+ 完整主体画幅 + 底部齐边胶片索引条
    static func buildCoverBleedNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let hero = ctx.heroFrame
        let others = Array(ctx.frames.filter { $0.assetToken != hero.assetToken }.prefix(3))
        let heroId = "photo::\(hero.assetToken)"
        photoMap[heroId] = hero.assetToken

        let hasFilmStripBar = !others.isEmpty
        let filmStripHeight: Double = hasFilmStripBar ? 296.0 : 0.0
        let desiredHeroH: Double = canvasHeight - filmStripHeight
        let desiredHeroRect = CGRect(x: 0, y: 0, width: canvasWidth, height: desiredHeroH)

        // Single-photo full-bleed 2.5D depth cover path (hero -> topScrim -> masthead -> hero::matte_fg)
        if !hasFilmStripBar,
           let depth = attemptDepthCoverSandwich(
               ctx: ctx,
               heroRect: desiredHeroRect,
               titleFill: "#FAF8F4"
           )
        {
            nodes.append(.photo(depth.basePhoto))
            nodes.append(.rect(depth.scrimNode))
            nodes.append(.text(depth.titleNode))
            textMap[depth.titleNode.id ?? "poster::title"] = .posterTitle
            nodes.append(.photo(depth.matteForegroundNode))

            let exifPlate = formatAuthenticExifPlate(ctx: ctx)
            nodes.append(.text(ArtboardTextNode(
                id: "cover_lockup::issue", role: .label, x: 56, y: 38, w: 260, h: 22,
                text: ctx.issueLabel, style: "monoAccent", fill: "#D9A066",
                size: 13, letterSpacing: 2.4, align: .start, maxLines: 1
            )))
            nodes.append(.text(ArtboardTextNode(
                id: "cover_lockup::micro", role: .label, x: canvasWidth - 456, y: 38, w: 400, h: 22,
                text: exifPlate, style: "lockupMicro", fill: "#FAF8F4",
                size: 12.5, letterSpacing: 2.2, align: .end, maxLines: 1
            )))

            if let note = ctx.notesByToken[hero.assetToken] {
                let nid = "note::\(hero.assetToken)"
                nodes.append(.rect(ArtboardRectNode(
                    id: "cover::note_scrim", role: .decor, x: 0, y: canvasHeight - 200,
                    w: canvasWidth, h: 200, fill: "bottomScrim"
                )))
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption, x: 56, y: 1476, w: canvasWidth - 112, h: 36,
                    text: note, style: "note", fill: "#FAF8F4", align: .start, maxLines: 1, minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: hero.assetToken)
            }
            if let foot = ctx.userFootNote {
                let fid = "poster::footnote"
                if ctx.notesByToken[hero.assetToken] == nil {
                    nodes.append(.rect(ArtboardRectNode(
                        id: "cover::foot_scrim", role: .decor, x: 0, y: canvasHeight - 160,
                        w: canvasWidth, h: 160, fill: "bottomScrim"
                    )))
                }
                nodes.append(.text(ArtboardTextNode(
                    id: fid, role: .caption, x: 56, y: 1524, w: canvasWidth - 112, h: 28,
                    text: foot, style: "micro", fill: "#E8E2D8", align: .start, maxLines: 1
                )))
                textMap[fid] = .footNote
            }
            return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
        }

        let predictedTightZoom = computeSmartTightCrop(
            frame: hero,
            asset: ctx.assets[hero.assetToken],
            slotRect: desiredHeroRect,
            edgeClutterScore: ctx.edgeClutter(for: hero.assetToken)
        ).zoom ?? 1.0
        let lowResCheck = predictedLowResProtectedCoverRect(
            desired: desiredHeroRect,
            asset: ctx.assets[hero.assetToken],
            zoom: predictedTightZoom
        )
        let heroExposedTopPaper = lowResCheck.isShrunkAwayFromTop
        let heroExposedBottomPaper = lowResCheck.isShrunkAwayFromBottom
        let isLowResShrunk = heroExposedTopPaper || heroExposedBottomPaper
        let isLightPaper = !ctx.paletteSpec.isDark
        let heroRect: CGRect = {
            guard heroExposedTopPaper else { return desiredHeroRect }
            let topReserve = ctx.activeTitle != nil ? 176.0 : 108.0
            let maxSafeY = max(48.0, desiredHeroH - Double(lowResCheck.rect.height) - 32.0)
            let placedY = min(maxSafeY, max(Double(lowResCheck.rect.minY), topReserve)).rounded()
            return CGRect(
                x: lowResCheck.rect.minX,
                y: placedY,
                width: lowResCheck.rect.width,
                height: lowResCheck.rect.height
            )
        }()

        let heroPhoto = makePrintPhotoNode(
            frame: hero,
            id: heroId,
            rect: heroRect,
            isHero: true,
            ctx: ctx,
            allowSmartTightCrop: !isLowResShrunk
        )
        nodes.append(.photo(heroPhoto))

        let heroFaceRects = canvasFaceRects(for: heroPhoto, asset: ctx.assets[hero.assetToken])
        let exifPlate = formatAuthenticExifPlate(ctx: ctx)
        let useVerticalTitle = ctx.preferVerticalTitle && (ctx.activeTitle != nil)

        // 2. Restrained bottom Film Index Strip for multi-photo cover (77%+ clean hero above, ZERO postage-stamp stickers on hero!)
        if hasFilmStripBar {
            let barY = desiredHeroH
            let barBg = ctx.paletteSpec.isDark ? "#121214" : "paper"
            nodes.append(.rect(ArtboardRectNode(
                id: "cover::film_strip_bg",
                role: .decor,
                x: 0,
                y: barY,
                w: canvasWidth,
                h: filmStripHeight,
                r: 0,
                fill: barBg
            )))
            nodes.append(.line(ArtboardLineNode(
                id: "cover::film_strip_rule",
                opacity: 0.45,
                role: .decor,
                x1: 56,
                y1: barY + 18,
                x2: canvasWidth - 56,
                y2: barY + 18,
                stroke: "copper",
                strokeWidth: 0.85
            )))

            // Left catalog metadata column + right aligned film-strip frames
            let metaColW: Double = 280.0
            let stripStartX: Double = 56.0 + metaColW + 24.0
            let stripTotalW: Double = canvasWidth - 56.0 - stripStartX
            let thumbGap: Double = 14.0
            let thumbY: Double = barY + 42.0
            let thumbH: Double = 204.0

            nodes.append(.text(ArtboardTextNode(
                id: "cover::strip_issue",
                role: .label,
                x: 56,
                y: thumbY + 4,
                w: metaColW,
                h: 24,
                text: fzL("brand.issue_stamp", ctx.issueLabel),
                style: "monoAccent",
                fill: "copper",
                size: 13.0,
                letterSpacing: 2.2,
                align: .start,
                maxLines: 1
            )))
            nodes.append(.text(ArtboardTextNode(
                id: "cover::strip_exif",
                role: .label,
                x: 56,
                y: thumbY + 36,
                w: metaColW,
                h: 48,
                text: exifPlate,
                style: "micro11",
                fill: "muted",
                size: 11.5,
                letterSpacing: 2.0,
                align: .start,
                maxLines: 2,
                minScale: 0.72
            )))
            if let hNote = ctx.notesByToken[hero.assetToken] {
                let nid = "note::\(hero.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption, x: 56, y: thumbY + 96,
                    w: metaColW, h: 68, text: hNote, style: "note", fill: "ink",
                    size: 18, align: .start, vAlign: .top, maxLines: 2, minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: hero.assetToken)
            }
            if let foot = ctx.userFootNote {
                let fid = "poster::footnote"
                nodes.append(.text(ArtboardTextNode(
                    id: fid, role: .caption, x: 56, y: thumbY + thumbH - 32,
                    w: metaColW, h: 30, text: foot, style: "caption", fill: "muted", align: .start, maxLines: 1
                )))
                textMap[fid] = .footNote
            }

            let cellCount = others.count
            let cellW = ((stripTotalW - thumbGap * Double(max(0, cellCount - 1))) / Double(max(1, cellCount))).rounded()
            for (idx, sub) in others.enumerated() {
                let sx = stripStartX + Double(idx) * (cellW + thumbGap)
                let sRect = CGRect(x: sx, y: thumbY, width: cellW, height: thumbH)
                let sid = "photo::\(sub.assetToken)"
                photoMap[sid] = sub.assetToken
                var subPhoto = makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx)
                subPhoto.stroke = ctx.paletteSpec.isDark ? "#FFFFFF18" : "#00000012"
                subPhoto.strokeWidth = 0.8
                nodes.append(.photo(subPhoto))
                if let sNote = ctx.notesByToken[sub.assetToken] {
                    let nid = "note::\(sub.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: sx, y: thumbY + thumbH + 6,
                        w: cellW, h: 28, text: sNote, style: "caption", fill: "muted",
                        size: 16, align: .start, maxLines: 1, minScale: 0.70
                    )))
                    textMap[nid] = .photoNote(assetToken: sub.assetToken)
                }
            }
        }

        // 3. Frameless Top/Bottom Catalog Edge Mark + Optional Title (with vertical title support)
        let topHasPhotoBackdrop = !heroExposedTopPaper
        let topLockupZone = CGRect(x: 56, y: 44, width: 680, height: 220)
        let topHitsFace = heroFaceRects.contains { fRect in
            let inter = topLockupZone.intersection(fRect)
            return !inter.isNull && inter.width > 12 && inter.height > 12
        }

        if useVerticalTitle, let title = ctx.activeTitle {
            // Vertical right-edge editorial column with gentle protective scrim over photo
            if topHasPhotoBackdrop {
                nodes.append(.rect(ArtboardRectNode(
                    id: "cover::top_scrim", role: .decor, x: 0, y: 0, w: canvasWidth,
                    h: 220, fill: "topScrim"
                )))
            }
            let useDarkPaperInk = !topHasPhotoBackdrop && isLightPaper
            let tid = "poster::title"
            nodes.append(.text(ArtboardTextNode(
                id: tid, role: .headline,
                x: canvasWidth - 148, y: 84, w: 92, h: min(560.0, desiredHeroH - 160.0),
                text: title, style: "galleryTitle", fill: useDarkPaperInk ? "ink" : "#FAF8F4",
                size: 56, letterSpacing: 10.0, lineHeight: 1.20,
                align: .center, vAlign: .top, writingMode: .verticalRL, minScale: 0.60
            )))
            textMap[tid] = .posterTitle
            if !hasFilmStripBar {
                nodes.append(.text(ArtboardTextNode(
                    id: "cover_lockup::issue", role: .label, x: 56, y: 52, w: 180, h: 24,
                    text: ctx.issueLabel, style: "monoAccent", fill: useDarkPaperInk ? "copper" : "#D9A066",
                    size: 13, letterSpacing: 2.4, align: .start, maxLines: 1
                )))
            }
        } else if hasFilmStripBar && ctx.activeTitle == nil {
            // Bottom film strip already carries the copper issue mark & authentic EXIF plate: keep hero 100% pure photography
        } else if !topHitsFace || hasFilmStripBar {
            if topHasPhotoBackdrop && (ctx.activeTitle != nil || !hasFilmStripBar) {
                nodes.append(.rect(ArtboardRectNode(
                    id: "cover::top_scrim", role: .decor, x: 0, y: 0, w: canvasWidth,
                    h: ctx.activeTitle != nil ? 300 : 170, fill: "topScrim"
                )))
            }
            let useDarkPaperInk = !topHasPhotoBackdrop && isLightPaper
            let lockup = buildEditorialLockupNodes(
                x: 56,
                y: 48,
                width: canvasWidth - 112,
                issueLabel: ctx.issueLabel,
                mesoTitle: ctx.activeTitle,
                microText: hasFilmStripBar ? "FOLIOZERO" : exifPlate,
                inkFill: useDarkPaperInk ? "ink" : "#FAF8F4",
                mutedFill: useDarkPaperInk ? "muted" : "#E8E2D8",
                copperFill: useDarkPaperInk ? "copper" : "#D9A066",
                ruleFill: useDarkPaperInk ? "rule" : "#FAF8F4",
                align: .start,
                mesoSize: 56.0,
                idPrefix: "cover_lockup",
                textMap: &textMap
            )
            nodes.append(contentsOf: lockup.nodes)
        } else {
            let bottomHasPhotoBackdrop = !heroExposedBottomPaper && (heroRect.maxY >= desiredHeroH - 40.0)
            if bottomHasPhotoBackdrop {
                nodes.append(.rect(ArtboardRectNode(
                    id: "cover::bottom_scrim", role: .decor, x: 0, y: desiredHeroH - 280, w: canvasWidth,
                    h: 280, fill: "bottomScrim"
                )))
            }
            let useDarkPaperInk = !bottomHasPhotoBackdrop && isLightPaper
            let lockup = buildEditorialLockupNodes(
                x: 56,
                y: desiredHeroH - (ctx.activeTitle != nil ? 176 : 96),
                width: canvasWidth - 112,
                issueLabel: ctx.issueLabel,
                mesoTitle: ctx.activeTitle,
                microText: exifPlate,
                inkFill: useDarkPaperInk ? "ink" : "#FAF8F4",
                mutedFill: useDarkPaperInk ? "muted" : "#E8E2D8",
                copperFill: useDarkPaperInk ? "copper" : "#D9A066",
                ruleFill: useDarkPaperInk ? "rule" : "#FAF8F4",
                align: .start,
                mesoSize: 54.0,
                idPrefix: "cover_lockup",
                textMap: &textMap
            )
            nodes.append(contentsOf: lockup.nodes)
        }

        // Optional user photo-bound notes (single-photo cover)
        if !hasFilmStripBar {
            if let note = ctx.notesByToken[hero.assetToken] {
                let nid = "note::\(hero.assetToken)"
                if !heroExposedBottomPaper {
                    nodes.append(.rect(ArtboardRectNode(
                        id: "cover::note_scrim", role: .decor, x: 0, y: canvasHeight - 200,
                        w: canvasWidth, h: 200, fill: "bottomScrim"
                    )))
                }
                let noteInk = (heroExposedBottomPaper && isLightPaper) ? "ink" : "#FAF8F4"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption, x: 56, y: 1476, w: canvasWidth - 112, h: 36,
                    text: note, style: "note", fill: noteInk, align: .start, maxLines: 1, minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: hero.assetToken)
            }
            if let foot = ctx.userFootNote {
                let fid = "poster::footnote"
                let footInk = (heroExposedBottomPaper && isLightPaper) ? "muted" : "#ECE6DC"
                nodes.append(.text(ArtboardTextNode(
                    id: fid, role: .caption, x: 56, y: 1536, w: canvasWidth - 112, h: 28,
                    text: foot, style: "caption", fill: footInk, align: .start, maxLines: 1
                )))
                textMap[fid] = .footNote
            }
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    /// Computes magazine-cover Color Field display font size (120–156pt for punchy 2–6 char titles & single-word marks).
    static func colorFieldTitleFontSize(for title: String, availableWidth: Double) -> Double {
        let compact = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let len = max(1, compact.count)
        let target: Double
        switch len {
        case 1...2: target = 156.0
        case 3: target = 148.0
        case 4: target = 136.0
        case 5...6: target = 124.0
        default: target = 114.0
        }
        let widthCap = availableWidth / max(1.8, Double(len) * 0.90)
        return max(108.0, min(target, widthCap)).rounded()
    }

    // ⑧ 范式 C · 色场对撞（Color Field / 撞色独立志）：
    // 36% 精炼主图纯色场 + 跨缝破格咬合（Cross-Seam Overlap）照片嵌入 + 三层中西混排刊头 + 纸纤维微肌理
    static func buildColorFieldNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        // S1-04 Guardrail: Never render a 33% blank dead red/color block when no headline is present!
        let hasActiveHeadline = !(ctx.activeTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        guard hasActiveHeadline else {
            return buildMagazinePageNodes(ctx)
        }
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let hero = ctx.heroFrame
        let others = Array(ctx.frames.filter { $0.assetToken != hero.assetToken }.prefix(3))
        let heroId = "photo::\(hero.assetToken)"
        photoMap[heroId] = hero.assetToken

        let heroOrigW = Double(ctx.assets[hero.assetToken]?.cgOriginalPixelSize.width ?? 1600)
        let othersAvgAR = others.isEmpty ? 1.0 : (others.map(\.aspectRatio).reduce(0, +) / Double(others.count))
        let hasLowResHero = heroOrigW < 760.0
        let useVerticalSplit = (hero.aspectRatio < 0.96 && !hasLowResHero && (others.count <= 1 || (others.count == 2 && othersAvgAR <= 1.15)))

        let exifPlate = formatAuthenticExifPlate(ctx: ctx)
        let overlapShadow = ArtboardShadow(dx: 0, dy: 14, blur: 32, color: "#000000", opacity: 0.24)

        if useVerticalSplit {
            // Left Vertical Color Field (36% width) + Cross-Seam Overlap Hero piercing 38px into the Color Field!
            let fieldW: Double = 432.0
            let overlapX: Double = 38.0
            let frameBorder: Double = 8.0
            nodes.append(.rect(ArtboardRectNode(
                id: "colorfield::block",
                role: .decor,
                x: 0,
                y: 0,
                w: fieldW,
                h: canvasHeight,
                r: 0,
                fill: "colorField"
            )))

            // Top frameless issue catalog mark on Left Color Field (zero giant calendar date!)
            nodes.append(.text(ArtboardTextNode(
                id: "colorfield::issue",
                role: .label,
                x: 42,
                y: 56,
                w: fieldW - 84,
                h: 24,
                text: fzL("brand.issue_stamp", ctx.issueLabel),
                style: "monoAccent",
                fill: "colorFieldInk",
                size: 13.5,
                letterSpacing: 2.6,
                align: .start,
                vAlign: .top,
                maxLines: 1
            )))

            // High-contrast vertical title on the Color Field (only when user wrote a title or verified signage exists)
            if let title = ctx.activeTitle {
                let tid = "poster::title"
                let compactCJK = title.replacingOccurrences(of: " ", with: "")
                let isPureShortCJK = compactCJK.range(of: #"^[\u4e00-\u9fff。·日]{2,6}$"#, options: .regularExpression) != nil
                    && compactCJK.range(of: #"[\u4e00-\u9fff]"#, options: .regularExpression) != nil
                if ctx.preferVerticalTitle || isPureShortCJK {
                    let vLen = compactCJK.count
                    let vSize: Double = vLen <= 2 ? 128 : (vLen <= 3 ? 116 : (vLen <= 4 ? 104 : 92))
                    nodes.append(.text(ArtboardTextNode(
                        id: tid,
                        role: .headline,
                        x: 48,
                        y: 160,
                        w: fieldW - 116,
                        h: 1080,
                        text: compactCJK,
                        style: "giant",
                        fill: "colorFieldInk",
                        size: vSize,
                        letterSpacing: 10.0,
                        lineHeight: 1.16,
                        align: .center,
                        vAlign: .top,
                        writingMode: .verticalRL,
                        minScale: 0.62
                    )))
                } else {
                    let hSize = min(96.0, max(50.0, (fieldW - 96.0) / max(2.0, Double(title.count) * 0.88))).rounded()
                    nodes.append(.text(ArtboardTextNode(
                        id: tid,
                        role: .headline,
                        x: 42,
                        y: 440,
                        w: fieldW - 96,
                        h: 220,
                        text: title,
                        style: "giant",
                        fill: "colorFieldInk",
                        size: hSize,
                        align: .start,
                        vAlign: .middle,
                        maxLines: 1,
                        minScale: 0.50
                    )))
                }
                textMap[tid] = .posterTitle
            }

            nodes.append(.line(ArtboardLineNode(
                id: "colorfield::rule", opacity: 0.28, role: .decor,
                x1: 42, y1: 1492, x2: fieldW - 56, y2: 1492, stroke: "colorFieldInk", strokeWidth: 0.75
            )))
            nodes.append(.text(ArtboardTextNode(
                id: "colorfield::micro",
                role: .label,
                x: 42,
                y: 1506,
                w: fieldW - 84,
                h: 26,
                text: exifPlate,
                style: "lockupMicro",
                fill: "colorFieldMuted",
                size: 11.5,
                letterSpacing: 2.2,
                align: .start,
                maxLines: 1,
                minScale: 0.68
            )))
            if let foot = ctx.userFootNote {
                let fid = "poster::footnote"
                nodes.append(.text(ArtboardTextNode(
                    id: fid, role: .caption, x: 42, y: 1446, w: fieldW - 84, h: 36,
                    text: foot, style: "caption", fill: "colorFieldMuted", align: .start, maxLines: 1
                )))
                textMap[fid] = .footNote
            }

            // Right side: Hero actively pierces LEFT across the vertical seam by 38px with crisp breathing border!
            let heroX = fieldW - overlapX
            let heroW = canvasWidth - heroX - 28.0
            if others.isEmpty {
                let photoH = min(1440.0, max(980.0, (heroW / max(0.54, hero.aspectRatio) * 1.12).rounded()))
                let photoY = ((canvasHeight - photoH) * 0.5).rounded()
                let outer = CGRect(x: heroX, y: photoY, width: heroW, height: photoH)
                nodes.append(contentsOf: makeFloatingPrintPlateNodes(
                    frame: hero, id: heroId, outerRect: outer, border: frameBorder, isHero: true, ctx: ctx,
                    shadowDy: 14, shadowBlur: 32, shadowOpacity: 0.24
                ))
            } else if others.count == 1, let sub = others.first {
                let gap: Double = 16
                let idealHeroH = min(980.0, max(760.0, (heroW / max(0.56, hero.aspectRatio)).rounded()))
                let heroOuter = CGRect(x: heroX, y: 44, width: heroW, height: idealHeroH)
                nodes.append(contentsOf: makeFloatingPrintPlateNodes(
                    frame: hero, id: heroId, outerRect: heroOuter, border: frameBorder, isHero: true, ctx: ctx,
                    shadowDy: 14, shadowBlur: 32, shadowOpacity: 0.24
                ))
                let subRect = CGRect(x: fieldW, y: heroOuter.maxY + gap, width: canvasWidth - fieldW, height: max(400.0, canvasHeight - heroOuter.maxY - gap))
                let sid = "photo::\(sub.assetToken)"
                photoMap[sid] = sub.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: subRect, isHero: false, ctx: ctx)))
            } else {
                let gap: Double = 14
                let (rowRects, rawH) = computeProportionalRow(
                    frames: others, x: fieldW, totalWidth: canvasWidth - fieldW, gap: gap, minHeight: 320, maxHeight: 460
                )
                let finalH = min(460.0, max(320.0, rawH)).rounded()
                let heroH = canvasHeight - finalH - gap - 44
                let heroOuter = CGRect(x: heroX, y: 44, width: heroW, height: heroH)
                nodes.append(contentsOf: makeFloatingPrintPlateNodes(
                    frame: hero, id: heroId, outerRect: heroOuter, border: frameBorder, isHero: true, ctx: ctx,
                    shadowDy: 14, shadowBlur: 32, shadowOpacity: 0.24
                ))
                let rowY = heroOuter.maxY + gap
                for (idx, sub) in others.enumerated() where idx < rowRects.count {
                    let r0 = rowRects[idx]
                    let sRect = CGRect(x: r0.minX, y: rowY, width: r0.width, height: finalH)
                    let sid = "photo::\(sub.assetToken)"
                    photoMap[sid] = sub.assetToken
                    nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx)))
                }
            }
            return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
        }

        // Horizontal Color Field Split: Top 36% Color Field (`576px`) + 3-Tier Editorial Lockup
        // + Cross-Seam Overlap Hero actively piercing UP 44px across the seam!
        let fieldH: Double = 576.0
        let crossSeamOverlap: Double = 44.0
        nodes.append(.rect(ArtboardRectNode(
            id: "colorfield::block",
            role: .decor,
            x: 0,
            y: 0,
            w: canvasWidth,
            h: fieldH,
            r: 0,
            fill: "colorField"
        )))

        // Clean frameless catalog lockup inside Color Field (clears bottom 44px where Hero pierces upward)
        let lockup = buildEditorialLockupNodes(
            x: 64,
            y: 52,
            width: canvasWidth - 128,
            issueLabel: ctx.issueLabel,
            mesoTitle: ctx.activeTitle,
            microText: exifPlate,
            inkFill: "colorFieldInk",
            mutedFill: "colorFieldMuted",
            copperFill: "colorFieldInk",
            ruleFill: "colorFieldInk",
            align: .start,
            mesoSize: 64.0,
            idPrefix: "cf_lockup",
            textMap: &textMap
        )
        nodes.append(contentsOf: lockup.nodes)
        let lockupBottomY = lockup.bottomY

        if let foot = ctx.userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid, role: .caption, x: canvasWidth - 480, y: 58, w: 416, h: 32,
                text: foot, style: "caption", fill: "colorFieldMuted", align: .end, maxLines: 1
            )))
            textMap[fid] = .footNote
        }

        // Bottom photo composition with Hero piercing UP 44px across the horizontal Color Field boundary!
        let piercedHeroY = max(lockupBottomY + 18.0, fieldH - crossSeamOverlap)
        let bottomH = canvasHeight - piercedHeroY
        let plateMargin: Double = 36.0
        let plateW = canvasWidth - plateMargin * 2

        if others.isEmpty {
            let heroOuter = CGRect(x: plateMargin, y: piercedHeroY, width: plateW, height: bottomH - 36.0)
            nodes.append(contentsOf: makeFloatingPrintPlateNodes(
                frame: hero, id: heroId, outerRect: heroOuter, border: 8.0, isHero: true, ctx: ctx,
                shadowDy: 14, shadowBlur: 32, shadowOpacity: 0.22
            ))
        } else if others.count == 1, let sub = others.first {
            // Pierced Hero on left breaking across seam + crisp companion anchored cleanly below seam on right
            let gap: Double = 16
            let pair = [hero, sub]
            let (pairRects, _) = computeProportionalRow(
                frames: pair, x: plateMargin, totalWidth: plateW, gap: gap, minHeight: bottomH - 44, maxHeight: bottomH - 44
            )
            let hOuter = CGRect(x: pairRects[0].minX, y: piercedHeroY, width: pairRects[0].width, height: bottomH - 44)
            nodes.append(contentsOf: makeFloatingPrintPlateNodes(
                frame: hero, id: heroId, outerRect: hOuter, border: 8.0, isHero: true, ctx: ctx,
                shadowDy: 14, shadowBlur: 30, shadowOpacity: 0.22
            ))
            let sRect = CGRect(x: pairRects[1].minX, y: fieldH + 18, width: pairRects[1].width, height: canvasHeight - fieldH - 54)
            let sid = "photo::\(sub.assetToken)"
            photoMap[sid] = sub.assetToken
            nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx, shadow: overlapShadow)))
        } else if hero.aspectRatio < 0.95 && others.count == 2 {
            let gap: Double = 14
            let maxSafeHeroW = min(610.0, max(440.0, (heroOrigW * 1.30).rounded()))
            let idealHeroW = ((bottomH - 40) * max(0.58, hero.aspectRatio) * 1.12).rounded()
            let heroW = min(maxSafeHeroW, max(420.0, idealHeroW)).rounded()
            let heroOuter = CGRect(x: plateMargin, y: piercedHeroY, width: heroW, height: bottomH - 40)
            nodes.append(contentsOf: makeFloatingPrintPlateNodes(
                frame: hero, id: heroId, outerRect: heroOuter, border: 8.0, isHero: true, ctx: ctx,
                shadowDy: 14, shadowBlur: 30, shadowOpacity: 0.22
            ))

            let rightX = heroOuter.maxX + gap
            let rightW = canvasWidth - plateMargin - rightX
            let rightStartY = fieldH + 18
            let rightTotalH = canvasHeight - rightStartY - 40
            let eachH = ((rightTotalH - gap) * 0.5).rounded()
            for (idx, sub) in others.enumerated() {
                let sy = rightStartY + Double(idx) * (eachH + gap)
                let sh = (idx == others.count - 1) ? (canvasHeight - 40 - sy) : eachH
                let sRect = CGRect(x: rightX, y: sy, width: rightW, height: sh)
                let sid = "photo::\(sub.assetToken)"
                photoMap[sid] = sub.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx)))
            }
        } else {
            // Pierced Hero breaking 44px upward into Color Field + sleek companion strip below
            let gap: Double = 14
            let (rowRects, rawSubH) = computeProportionalRow(
                frames: others, x: plateMargin, totalWidth: plateW, gap: gap, minHeight: 230, maxHeight: 320
            )
            let subH = min(320.0, max(230.0, rawSubH)).rounded()
            let heroH = bottomH - subH - gap - 36
            let heroOuter = CGRect(x: plateMargin, y: piercedHeroY, width: plateW, height: heroH)
            nodes.append(contentsOf: makeFloatingPrintPlateNodes(
                frame: hero, id: heroId, outerRect: heroOuter, border: 8.0, isHero: true, ctx: ctx,
                shadowDy: 14, shadowBlur: 32, shadowOpacity: 0.22
            ))
            let rowY = heroOuter.maxY + gap
            for (idx, sub) in others.enumerated() where idx < rowRects.count {
                let r0 = rowRects[idx]
                let sRect = CGRect(x: r0.minX, y: rowY, width: r0.width, height: subH)
                let sid = "photo::\(sub.assetToken)"
                photoMap[sid] = sub.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx)))
            }
        }

        // Photo-bound notes cleanly placed on top-right of Color Field
        var noteSlotIdx = 0
        for f in ctx.frames {
            if let note = ctx.notesByToken[f.assetToken] {
                let nid = "note::\(f.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid,
                    role: .caption,
                    x: canvasWidth - 460,
                    y: 112 + Double(noteSlotIdx) * 44,
                    w: 396,
                    h: 38,
                    text: note,
                    style: "note",
                    fill: "colorFieldInk",
                    align: .end,
                    maxLines: 1,
                    minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: f.assetToken)
                noteSlotIdx += 1
            }
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // ⑨ 范式 D · 标本陈列（Typology）：2 联等大 / 品字等大三联 / 2×2 等距方阵，纯净白纸 + 居中紧裁
    static func buildTypologyGridNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let ordered = [ctx.heroFrame] + ctx.frames.filter { $0.assetToken != ctx.heroFrame.assetToken }
        let count = ordered.count
        let outerX: Double = 80
        let innerW = canvasWidth - outerX * 2
        let specimenShadow = ArtboardShadow(dx: 0, dy: 6, blur: 18, color: "#000000", opacity: ctx.paletteSpec.isDark ? 0.30 : 0.06)

        // Choose ONE uniform specimen aspect ratio (4:5 = 0.80, 1:1 = 1.00, or 5:4 = 1.25) matching group median
        // so EVERY single specimen cell has 100% IDENTICAL width & height while keeping crop loss safely < 36%!
        let sortedARs = ordered.map(\.aspectRatio).sorted()
        let medianAR = sortedARs[sortedARs.count / 2]
        let cellAR: Double = {
            if medianAR <= 0.88 { return 0.82 }      // Crisp 4:5 portrait specimen
            if medianAR >= 1.28 { return 1.20 }      // Crisp 6:5 horizontal specimen
            return 1.0                                // Classic 1:1 square Becher typology specimen
        }()

        // Clean top typographic gallery header
        if let title = ctx.activeTitle {
            let tid = "poster::title"
            nodes.append(.text(ArtboardTextNode(
                id: tid,
                role: .headline,
                x: outerX,
                y: 84,
                w: ctx.authenticDate != nil ? innerW - 220 : innerW,
                h: 88,
                text: title,
                style: "title",
                size: 72,
                align: .start,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.58
            )))
            textMap[tid] = .posterTitle
        }
        if let date = ctx.authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "typology::date_micro",
                role: .label,
                x: canvasWidth - outerX - 210,
                y: 114,
                w: 210,
                h: 28,
                text: formatAuthenticDate(date),
                style: "micro11",
                size: 12,
                align: .end,
                vAlign: .middle,
                maxLines: 1
            )))
        }

        // Compute identical-size cell rects for 1 / 2 / 3 (品-shape) / 4 (2×2 matrix)
        var cellRects: [CGRect] = []
        let gap: Double = 36
        let noteReserve: Double = ordered.contains(where: { ctx.notesByToken[$0.assetToken] != nil }) ? 44.0 : 0.0

        switch count {
        case 1:
            let cw: Double = 820
            let ch = min(980.0, max(620.0, (cw / cellAR).rounded()))
            let cx = ((canvasWidth - cw) * 0.5).rounded()
            let cy = max(250.0, ((canvasHeight - ch) * 0.48).rounded())
            cellRects = [CGRect(x: cx, y: cy, width: cw, height: ch)]

        case 2:
            // Two 100% identically sized specimen plates side-by-side with generous gallery breathing room top & bottom!
            let cw = ((innerW - gap) * 0.5).rounded()
            let ch = min(680.0, max(420.0, (cw / cellAR).rounded()))
            let cy = max(320.0, ((canvasHeight - ch) * 0.50).rounded())
            cellRects = [
                CGRect(x: outerX, y: cy, width: cw, height: ch),
                CGRect(x: outerX + cw + gap, y: cy, width: cw, height: ch),
            ]

        case 3:
            // 品-shape (1 centered top + 2 equal bottom) where ALL THREE plates are 100% IDENTICAL (cw x ch)!
            let maxCellH = ((1450.0 - 240.0 - gap - noteReserve * 2) * 0.5).rounded()
            let maxCellW = ((innerW - gap) * 0.5).rounded()
            let cw = min(maxCellW, (maxCellH * cellAR).rounded())
            let ch = min(maxCellH, (cw / cellAR).rounded())
            let rowGap = gap + noteReserve
            let totalGridH = ch * 2 + rowGap
            let topY = max(236.0, (220.0 + (1260.0 - totalGridH) * 0.45).rounded())
            let topCenterX = ((canvasWidth - cw) * 0.5).rounded()
            let botPairW = cw * 2 + gap
            let botStartX = ((canvasWidth - botPairW) * 0.5).rounded()
            cellRects = [
                CGRect(x: topCenterX, y: topY, width: cw, height: ch),
                CGRect(x: botStartX, y: topY + ch + rowGap, width: cw, height: ch),
                CGRect(x: botStartX + cw + gap, y: topY + ch + rowGap, width: cw, height: ch),
            ]

        default:
            // Immaculate 2x2 Identical-Size Square / 4:5 Specimen Matrix!
            let maxCellH = ((1460.0 - 240.0 - gap - noteReserve * 2) * 0.5).rounded()
            let maxCellW = ((innerW - gap) * 0.5).rounded()
            let cw = min(maxCellW, (maxCellH * cellAR).rounded())
            let ch = min(maxCellH, (cw / cellAR).rounded())
            let rowGap = gap + noteReserve
            let gridW = cw * 2 + gap
            let gridH = ch * 2 + rowGap
            let startX = ((canvasWidth - gridW) * 0.5).rounded()
            let startY = max(236.0, (220.0 + (1260.0 - gridH) * 0.45).rounded())
            cellRects = [
                CGRect(x: startX, y: startY, width: cw, height: ch),
                CGRect(x: startX + cw + gap, y: startY, width: cw, height: ch),
                CGRect(x: startX, y: startY + ch + rowGap, width: cw, height: ch),
                CGRect(x: startX + cw + gap, y: startY + ch + rowGap, width: cw, height: ch),
            ]
        }

        for (idx, frame) in ordered.enumerated() where idx < cellRects.count {
            let rect = cellRects[idx]
            let pid = "photo::\(frame.assetToken)"
            photoMap[pid] = frame.assetToken
            nodes.append(.photo(makePrintPhotoNode(
                frame: frame,
                id: pid,
                rect: rect,
                isHero: idx == 0,
                ctx: ctx,
                shadow: specimenShadow
            )))
            if let note = ctx.notesByToken[frame.assetToken] {
                let nid = "note::\(frame.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid,
                    role: .caption,
                    x: rect.minX,
                    y: rect.maxY + 10,
                    w: rect.width,
                    h: 34,
                    text: note,
                    style: "caption",
                    size: 18,
                    align: .center,
                    vAlign: .top,
                    maxLines: 1,
                    minScale: 0.70
                )))
                textMap[nid] = .photoNote(assetToken: frame.assetToken)
            }
        }

        if let foot = ctx.userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid, role: .caption, x: outerX, y: 1518, w: innerW, h: 30,
                text: foot, style: "micro", size: 13, align: .start, maxLines: 1
            )))
            textMap[fid] = .footNote
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // ⑩ 银盐宽幅（Silver Scope 2.35:1）：
    // 强制统一齐边 2.35:1 宽银幕构图 + 电影感中英双语字幕条 + 显影铜编目顶栏
    static func buildCinemaSequenceNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let ordered = Array(([ctx.heroFrame] + ctx.frames.filter { $0.assetToken != ctx.heroFrame.assetToken }).prefix(4))
        let count = ordered.count
        let cinemaX: Double = max(48.0, min(88.0, (64.0 * ctx.densityMarginScale).rounded()))
        let stripW: Double = canvasWidth - cinemaX * 2
        let subtitleColor = ctx.paletteSpec.isDark ? "#F2EFE9" : "ink"
        let subLatinColor = ctx.paletteSpec.isDark ? "#B8B0A4" : "muted"
        let exifPlate = formatAuthenticExifPlate(ctx: ctx)

        let singleHeroIsPortrait: Bool = {
            guard count == 1, let f = ordered.first else { return false }
            return f.aspectRatio < 0.96 || f.orientation == .portrait
        }()
        let singleAspectRatio: Double = {
            guard count == 1, let f = ordered.first else { return 2.35 }
            if singleHeroIsPortrait {
                // Breathing cinema widescreen (16:9 for portrait / 1.85:1 for near-square) to protect head crown & eliminate 70% dead black
                return (f.containsPortrait == true || ctx.hasFaces(f.assetToken)) ? (16.0 / 9.0) : 1.85
            }
            return 2.35
        }()
        let lockupRatioLabel: String = {
            if count == 1 && singleHeroIsPortrait {
                return abs(singleAspectRatio - (16.0 / 9.0)) < 0.02 ? "16:9" : "1.85:1"
            }
            return "2.35:1"
        }()

        /// Enforces uniform flush-aligned cinema widescreen frames across strips on the page.
        func flushCinemaRect(y: Double, stripWidth: Double, aspect: Double = 2.35) -> CGRect {
            let h = (stripWidth / max(1.2, aspect)).rounded()
            let x = ((canvasWidth - stripWidth) * 0.5).rounded()
            return CGRect(x: x, y: y, width: stripWidth, height: h)
        }

        // Top frameless Developing Copper cinema catalog bar
        let lockup = buildEditorialLockupNodes(
            x: cinemaX,
            y: 44,
            width: stripW,
            issueLabel: "\(ctx.issueLabel)  ·  \(lockupRatioLabel)",
            mesoTitle: ctx.preferVerticalTitle ? nil : ctx.activeTitle,
            microText: exifPlate,
            inkFill: subtitleColor,
            mutedFill: subLatinColor,
            copperFill: "copper",
            ruleFill: "rule",
            align: .start,
            mesoSize: 48.0,
            idPrefix: "cinema_lockup",
            textMap: &textMap
        )
        nodes.append(contentsOf: lockup.nodes)

        func appendCinemaSubtitle(for frame: SemanticFrame, below rect: CGRect, fallbackLatin: String?) {
            if let note = ctx.notesByToken[frame.assetToken] {
                let nid = "note::\(frame.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption, x: rect.minX, y: rect.maxY + 14, w: rect.width, h: 30,
                    text: note, style: "cinemaSub", fill: subtitleColor, size: 20, align: .center, vAlign: .middle, maxLines: 1, minScale: 0.70
                )))
                textMap[nid] = .photoNote(assetToken: frame.assetToken)
                if let latin = fallbackLatin {
                    nodes.append(.text(ArtboardTextNode(
                        id: "cinema_sub_en::\(frame.assetToken)", role: .label, x: rect.minX, y: rect.maxY + 46, w: rect.width, h: 22,
                        text: latin, style: "cinemaSubLatin", fill: subLatinColor, size: 15, align: .center, vAlign: .middle, maxLines: 1
                    )))
                }
            } else if let latin = fallbackLatin {
                nodes.append(.text(ArtboardTextNode(
                    id: "cinema_sub_en::\(frame.assetToken)", role: .label, x: rect.minX, y: rect.maxY + 14, w: rect.width, h: 22,
                    text: latin, style: "cinemaSubLatin", fill: subLatinColor, size: 15.5, align: .center, vAlign: .middle, maxLines: 1
                )))
            }
        }

        let stageTop = max(126.0, lockup.bottomY + 18.0)

        switch count {
        case 1:
            let f = ordered[0]
            let frameH = (stripW / singleAspectRatio).rounded()
            let targetY = singleHeroIsPortrait
                ? max(stageTop + 120.0, ((1480.0 - stageTop - frameH) * 0.44 + stageTop).rounded())
                : max(stageTop + 260.0, 540.0)
            let rect = flushCinemaRect(y: targetY, stripWidth: stripW, aspect: singleAspectRatio)
            let pid = "photo::\(f.assetToken)"
            photoMap[pid] = f.assetToken
            var photoNode = makePrintPhotoNode(frame: f, id: pid, rect: rect, isHero: true, ctx: ctx, allowSmartTightCrop: false)
            if singleHeroIsPortrait && !ctx.hasFaces(f.assetToken) && ctx.framingOverride(for: f.assetToken).mode == .auto {
                // Keep upper-third headroom for portrait silhouettes even when no face box was detected
                photoNode.focus = ArtboardFocusPoint(x: 0.50, y: 0.36)
            }
            nodes.append(.photo(photoNode))
            let singleFooter = singleHeroIsPortrait ? "SILVER SCOPE  ·  \(lockupRatioLabel)" : "ANAMORPHIC 2.35:1  ·  \(exifPlate)"
            appendCinemaSubtitle(for: f, below: rect, fallbackLatin: singleFooter)

        case 2:
            let rectH = (stripW / 2.35).rounded()
            let totalH = rectH * 2 + 96.0
            let startY = max(stageTop + 36, ((1520.0 - stageTop - totalH) * 0.45 + stageTop).rounded())
            for (idx, f) in ordered.enumerated() {
                let rect = flushCinemaRect(y: startY + Double(idx) * (rectH + 96.0), stripWidth: stripW)
                let pid = "photo::\(f.assetToken)"
                photoMap[pid] = f.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: f, id: pid, rect: rect, isHero: idx == 0, ctx: ctx, allowSmartTightCrop: false)))
                let subLine = (idx == 1) ? exifPlate : nil
                appendCinemaSubtitle(for: f, below: rect, fallbackLatin: subLine)
            }

        case 3:
            // Three flush-aligned 2.35:1 widescreen strips (zero repetitive FRAME 01 · 2.35:1 machine labels!)
            let threeW = min(stripW, 960.0)
            let rectH = (threeW / 2.35).rounded() // ~409px
            let gap: Double = 58.0
            let startY = max(stageTop + 10.0, 154.0)
            for (idx, f) in ordered.enumerated() {
                let y = startY + Double(idx) * (rectH + gap)
                let rect = flushCinemaRect(y: y, stripWidth: threeW)
                let pid = "photo::\(f.assetToken)"
                photoMap[pid] = f.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: f, id: pid, rect: rect, isHero: idx == 0, ctx: ctx, allowSmartTightCrop: false)))
                appendCinemaSubtitle(for: f, below: rect, fallbackLatin: nil)
            }

        default:
            // 4-frame flush-aligned 2.35:1 widescreen strips (zero dropped photos, zero machine spam)
            let fourW = min(stripW, 740.0)
            let rectH = (fourW / 2.35).rounded() // ~315px
            let gap: Double = 38.0
            let startY = max(stageTop + 6.0, 142.0)
            for (idx, f) in ordered.enumerated() {
                let y = startY + Double(idx) * (rectH + gap)
                let rect = flushCinemaRect(y: y, stripWidth: fourW)
                let pid = "photo::\(f.assetToken)"
                photoMap[pid] = f.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: f, id: pid, rect: rect, isHero: idx == 0, ctx: ctx, allowSmartTightCrop: false)))
                appendCinemaSubtitle(for: f, below: rect, fallbackLatin: nil)
            }
        }

        if let foot = ctx.userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid, role: .caption, x: cinemaX, y: 1536, w: stripW, h: 28,
                text: foot, style: "cinemaSub", fill: subtitleColor, size: 18, align: .center, maxLines: 1
            )))
            textMap[fid] = .footNote
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // ⑧ 「白边拍立得」 (Clean aspect-matched Polaroid prints — ZERO dashed tape lines, ZERO Fig.01, ZERO PRINT · 03!)
    private static func buildPolaroidNoteNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        if ctx.frames.count == 1 {
            return buildSinglePhotoHeroShowcase(ctx: ctx, preferGalleryWall: false)
        }
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let hero = ctx.heroFrame
        let others = Array(ctx.frames.filter { $0.assetToken != hero.assetToken }.prefix(3))
        let innerX: Double = 56
        let innerW: Double = canvasWidth - 112

        if let title = ctx.activeTitle {
            let tid = "poster::title"
            nodes.append(.text(ArtboardTextNode(
                id: tid,
                role: .headline,
                x: innerX,
                y: 44,
                w: ctx.authenticDate != nil ? innerW - 220 : innerW,
                h: 92,
                text: title,
                style: "title",
                size: 78,
                align: .start,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.58
            )))
            textMap[tid] = .posterTitle
        }
        if let date = ctx.authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "polaroid::date",
                role: .label,
                x: innerX + innerW - 210,
                y: 72,
                w: 210,
                h: 34,
                text: formatAuthenticDate(date),
                style: "micro",
                align: .end,
                vAlign: .middle,
                maxLines: 1
            )))
        }

        let border: Double = 18
        let bottomChin: Double = 64
        let topY: Double = 158
        let bottomLimit: Double = 1524
        let gap: Double = 22

        // Compute aspect-matched Polaroid companion row first so inner windows never severely crop landscape/portrait photos
        let (baseRowRects, rawRowH) = computeProportionalRow(
            frames: others,
            x: innerX,
            totalWidth: innerW,
            gap: gap,
            minHeight: 240,
            maxHeight: 400
        )
        let rowOuterH = min(460.0, rawRowH + border + bottomChin).rounded()
        let heroOuterH = max(580.0, bottomLimit - topY - rowOuterH - gap).rounded()
        let heroRect = CGRect(x: innerX, y: topY, width: innerW, height: heroOuterH)

        let heroId = "photo::\(hero.assetToken)"
        photoMap[heroId] = hero.assetToken
        nodes.append(.photo(applyingFramingOverride(
            ctx.framingOverride(for: hero.assetToken),
            to: ArtboardPhotoNode(
                id: heroId,
                role: .hero,
                x: heroRect.minX,
                y: heroRect.minY,
                w: heroRect.width,
                h: heroRect.height,
                asset: hero.assetToken,
                mask: ArtboardPhotoMask(shape: .polaroid, border: border, bottom: bottomChin, frameFill: "card"),
                cropIntent: ctx.hasFaces(hero.assetToken) ? .keepAllFaces : .salientCenter,
                grade: ctx.grade(for: hero.assetToken),
                shadow: ArtboardShadow(dx: 0, dy: 12, blur: 26, color: "#000000", opacity: 0.11)
            )
        )))

        if let hNote = ctx.notesByToken[hero.assetToken] {
            let nid = "note::\(hero.assetToken)"
            nodes.append(.text(ArtboardTextNode(
                id: nid,
                role: .caption,
                x: heroRect.minX + 24,
                y: heroRect.maxY - bottomChin + 10,
                w: heroRect.width - 48,
                h: bottomChin - 16,
                text: hNote,
                style: "handNote",
                align: .center,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.72
            )))
            textMap[nid] = .photoNote(assetToken: hero.assetToken)
        }

        let rowY = heroRect.maxY + gap
        for (idx, sub) in others.enumerated() where idx < baseRowRects.count {
            let r0 = baseRowRects[idx]
            let sRect = CGRect(x: r0.minX, y: rowY, width: r0.width, height: rowOuterH)
            let sid = "photo::\(sub.assetToken)"
            photoMap[sid] = sub.assetToken
            nodes.append(.photo(applyingFramingOverride(
                ctx.framingOverride(for: sub.assetToken),
                to: ArtboardPhotoNode(
                    id: sid,
                    role: .support,
                    x: sRect.minX,
                    y: sRect.minY,
                    w: sRect.width,
                    h: sRect.height,
                    asset: sub.assetToken,
                    mask: ArtboardPhotoMask(shape: .polaroid, border: 14, bottom: 52, frameFill: "card"),
                    cropIntent: ctx.hasFaces(sub.assetToken) ? .keepAllFaces : .salientCenter,
                    grade: ctx.grade(for: sub.assetToken),
                    shadow: ArtboardShadow(dx: 0, dy: 10, blur: 22, color: "#000000", opacity: 0.10)
                )
            )))
            if let sNote = ctx.notesByToken[sub.assetToken] {
                let nid = "note::\(sub.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid,
                    role: .caption,
                    x: sRect.minX + 16,
                    y: sRect.maxY - 46,
                    w: sRect.width - 32,
                    h: 38,
                    text: sNote,
                    style: "handNote",
                    size: 19,
                    align: .center,
                    vAlign: .middle,
                    maxLines: 1,
                    minScale: 0.70
                )))
                textMap[nid] = .photoNote(assetToken: sub.assetToken)
            }
        }

        if let foot = ctx.userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid,
                role: .caption,
                x: innerX,
                y: 1534,
                w: innerW,
                h: 34,
                text: foot,
                style: "caption",
                align: .end,
                maxLines: 1
            )))
            textMap[fid] = .footNote
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // ⑨ 「双联画册」 (Golden-ratio full-width diptych — ZERO FOLIO/03, ZERO bottom-left dead corner, ZERO color dots, ZERO aspect/paper jargon!)
    private static func buildEditorialDiptychNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        buildAspectMatchedEditorialLayout(
            ctx: ctx,
            outerMargin: 56,
            bleedHero: false,
            headerAtTop: true,
            gap: 24,
            footerText: nil,
            allowDepthMatte: true
        )
    }

    // ⑩ 「胶片印样」 (Clean darkroom contact sheet — ZERO fake sprockets, ZERO dashed grease circle, ZERO ROLL/EXP/SELECT jargon!)
    private static func buildContactSheetNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        buildAspectMatchedEditorialLayout(
            ctx: ctx,
            outerMargin: 44,
            bleedHero: ctx.frames.count == 1,
            headerAtTop: true,
            gap: 18,
            footerText: nil,
            allowDepthMatte: true
        )
    }

    // MARK: - Helpers (Authentic Date & Cache Signature)

    static func resolveAuthenticPosterDate(
        frames: [SemanticFrame],
        heroToken: String,
        localMetadata: [String: FrameLocalMetadata],
        assetStore: LocalAssetStore
    ) -> Date? {
        if let meta = localMetadata[heroToken], meta.hasReliableCaptureTime, let ts = meta.capturedTimestamp {
            return Date(timeIntervalSince1970: ts)
        }
        if let authentic = assetStore.authenticCaptureDate(for: heroToken) {
            return authentic
        }
        for frame in frames {
            if let meta = localMetadata[frame.assetToken], meta.hasReliableCaptureTime, let ts = meta.capturedTimestamp {
                return Date(timeIntervalSince1970: ts)
            }
        }
        return nil
    }

    static func formatAuthenticDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy.MM.dd"
        return fmt.string(from: date)
    }

    static func formatAuthenticTime(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: date)
    }

    static func formatAuthenticDateTime(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy.MM.dd · HH:mm"
        return fmt.string(from: date)
    }

    static func gradeSignature(for frame: SemanticFrame, isMono: Bool) -> String {
        let stock = recommendedFilmStock(for: frame)
        if let g = frame.manualGrade {
            let modeTag = g.isNeutral ? "orig" : stock.lut.rawValue
            return "\(isMono ? 1 : 0),\(modeTag),\(g.tempDeltaK),\(String(format: "%.2f", g.contrast)),\(String(format: "%.2f", g.fade)),\(String(format: "%.2f", g.exposureEv ?? 0))"
        }
        return "\(isMono ? 1 : 0),w1_\(stock.lut.rawValue)"
    }
}
