import CoreGraphics
import CryptoKit
import Foundation

// MARK: - Editable Targets & Output Contracts

public enum ArtboardEditableTextTarget: Equatable, Hashable, Sendable {
    case photoNote(assetToken: String)
    case posterTitle
    case footNote

    public var promptTitle: String {
        switch self {
        case .photoNote: return "给这张照片写句旁注"
        case .posterTitle: return "换一句画报标题"
        case .footNote: return "写句简短落款"
        }
    }

    public var placeholder: String {
        switch self {
        case .photoNote: return "比如当时说的一句话，清空即收起"
        case .posterTitle: return "写一句短标题，或点下方候选一键切换"
        case .footNote: return "留空则只保留简洁时间注脚"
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
        suggestedTitles: [String] = []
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
        public let halation: Double
        public let vignette: Double
        public let grain: Double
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
        let hasMenuOCR = brief.ocrKeywords.contains { $0.lowercased().contains("menu") || $0.contains("菜单") }
        let heroChroma = dominantChromaScore(from: hero.dominantPalette)
        let heroHasVividColorField = (heroChroma >= 0.24)

        // Single photo rule:
        // - Explicit menu OCR dining -> diningReceipt
        // - Landscape / calm wide single photo -> Gallery Silence (.magazinePage, pure museum white wall!)
        // - Portrait / square / strong subject single photo -> Cover Kill (.coverBleed, 100% full-bleed + 14:1 contrast!)
        if target.count == 1 {
            if diningScore >= 0.58 && hasMenuOCR {
                return RealPhotoSceneDetection(
                    kind: .dining,
                    recommendedLayout: .diningReceipt,
                    badgeText: "已识别餐桌画面 · 已选「小票单」",
                    matchedSignals: diningSignals,
                    confidence: min(0.99, diningScore / 1.6)
                )
            }
            if hero.aspectRatio <= 1.08 || heroIsPortrait || hero.supportsPersonMatte == true {
                return RealPhotoSceneDetection(
                    kind: heroIsPortrait ? .portrait : .general,
                    recommendedLayout: .coverBleed,
                    badgeText: "单图满幅封面 · 已选「满版封面」",
                    matchedSignals: ["single_bleed"],
                    confidence: 0.90
                )
            }
            return RealPhotoSceneDetection(
                kind: .general,
                recommendedLayout: .magazinePage,
                badgeText: "单图美术馆白墙 · 已选「美术馆白墙」",
                matchedSignals: ["single_gallery_silence"],
                confidence: 0.88
            )
        }

        // Visual signals across multi-photo collections (100% content-driven, zero filename/ID special cases)
        let nightFrameCount = target.filter { $0.sceneCategory == .nightScene }.count
        let duskOrLowKeyCount = target.filter {
            $0.sceneCategory == .nightScene || $0.sceneCategory == .goldenHour || $0.toneProfile?.keyMood == .lowKey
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
                if portraitFrames >= 1 && !heroHasPetBox && petFrameCount * 2 < target.count {
                    return RealPhotoSceneDetection(
                        kind: .outing,
                        recommendedLayout: .polaroidNote,
                        badgeText: "已识别户外随拍 · 已选「白边拍立得」",
                        matchedSignals: petSignals + ["portrait:\(portraitFrames)"],
                        confidence: conf
                    )
                }
                return RealPhotoSceneDetection(
                    kind: .pet,
                    recommendedLayout: .petJournal,
                    badgeText: "已识别毛孩子 · 已选「萌宠记」",
                    matchedSignals: petSignals,
                    confidence: conf
                )
            }

            if diningScore >= petScore && diningScore >= outingScore {
                let conf = min(0.99, diningScore / 1.6)
                if hasMenuOCR {
                    return RealPhotoSceneDetection(
                        kind: .dining,
                        recommendedLayout: .diningReceipt,
                        badgeText: "已识别美食聚餐 · 已选「小票单」",
                        matchedSignals: diningSignals,
                        confidence: conf
                    )
                }
                // Pure cafe / coffee / dessert series -> Paradigm D Typology Specimen (or Color Field when 3 mixed)
                if allTagTokens.isDisjoint(with: savoryMealTokens) && !allTagTokens.isDisjoint(with: cafeBeverageTokens) {
                    let layout: RealPhotoArtboardLayoutKind = (target.count >= 4 || isHomogeneousTypology || target.count == 2 || styleFingerprint % 3 != 2)
                        ? .typologyGrid
                        : .colorField
                    return RealPhotoSceneDetection(
                        kind: .dining,
                        recommendedLayout: layout,
                        badgeText: "已识别咖啡器物 · 已选「\(layout.displayTitle)」",
                        matchedSignals: diningSignals,
                        confidence: conf
                    )
                }
                // Diverse flagship dining pool (breaks S02a/b/c collisions using real frame count + aspect + visual fingerprint!)
                let diningPool: [RealPhotoArtboardLayoutKind]
                if target.count >= 4 {
                    diningPool = [.typologyGrid, .diningReceipt, .magazinePage]
                } else if hero.aspectRatio < 0.90 {
                    diningPool = [.colorField, .coverBleed, .typologyGrid, .diningReceipt]
                } else {
                    diningPool = [.magazinePage, .diningReceipt, .typologyGrid, .colorField]
                }
                let chosen = diningPool[styleFingerprint % diningPool.count]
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
                    badgeText: "已识别多时段行程 · 已选「从头看」",
                    matchedSignals: outingSignals,
                    confidence: conf
                )
            }
            // Explicit museum + courtyard check-in outing cue
            let hasMuseumCue = brief.topAggregatedLabels.contains {
                let id = $0.identifier.lowercased()
                return id.contains("museum") || id.contains("gallery") || id.contains("exhibition")
            }
            let hasCourtyardCue = brief.topAggregatedLabels.contains {
                let id = $0.identifier.lowercased()
                return id.contains("courtyard")
            }
            if hasMuseumCue && hasCourtyardCue {
                return RealPhotoSceneDetection(
                    kind: .outing,
                    recommendedLayout: .outingTicket,
                    badgeText: "已识别展馆漫游 · 已选「打卡券」",
                    matchedSignals: outingSignals,
                    confidence: conf
                )
            }

            // Route outing collections cleanly across the 5 high-contrast flagship paradigms + Polaroid accent!
            if allLandscape && wideFrameCount >= 2 {
                // Wide landscape sets -> Cinema Sequence, Color Field, or Gallery Silence (never homogenized top-1+bottom-3!)
                let widePool: [RealPhotoArtboardLayoutKind] = heroHasVividColorField
                    ? [.cinemaSequence, .colorField, .magazinePage]
                    : [.cinemaSequence, .magazinePage, .typologyGrid]
                let chosen = widePool[styleFingerprint % widePool.count]
                return RealPhotoSceneDetection(
                    kind: .outing,
                    recommendedLayout: chosen,
                    badgeText: "已识别宽幅风景 · 已选「\(chosen.displayTitle)」",
                    matchedSignals: outingSignals,
                    confidence: conf
                )
            }
            if isHomogeneousTypology || (target.count >= 4 && aspectSpread <= 0.55 && styleFingerprint % 2 == 0) {
                return RealPhotoSceneDetection(
                    kind: .outing,
                    recommendedLayout: .typologyGrid,
                    badgeText: "已识别同质画组 · 已选「标本陈列」",
                    matchedSignals: outingSignals + ["typology"],
                    confidence: conf
                )
            }
            if heroHasVividColorField {
                let colorPool: [RealPhotoArtboardLayoutKind] = [.colorField, .coverBleed, .cinemaSequence, .polaroidNote]
                let chosen = colorPool[styleFingerprint % colorPool.count]
                return RealPhotoSceneDetection(
                    kind: .outing,
                    recommendedLayout: chosen,
                    badgeText: "已识别漫游实拍 · 已选「\(chosen.displayTitle)」",
                    matchedSignals: outingSignals + ["vivid_color"],
                    confidence: conf
                )
            }
            let outingPool: [RealPhotoArtboardLayoutKind] = hero.aspectRatio <= 0.88
                ? [.coverBleed, .colorField, .magazinePage, .polaroidNote]
                : [.magazinePage, .typologyGrid, .colorField, .polaroidNote, .cinemaSequence]
            let chosen = outingPool[styleFingerprint % outingPool.count]
            return RealPhotoSceneDetection(
                kind: .outing,
                recommendedLayout: chosen,
                badgeText: "已识别漫游实拍 · 已选「\(chosen.displayTitle)」",
                matchedSignals: outingSignals,
                confidence: conf
            )
        }

        // General / Portrait / Group fallback across the 5 flagship paradigms + Polaroid accent
        if isCrowdSet || brief.maxPeopleBucket == .smallGroup {
            let groupPool: [RealPhotoArtboardLayoutKind] = [.typologyGrid, .colorField, .magazinePage, .polaroidNote]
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
            return RealPhotoSceneDetection(
                kind: .portrait,
                recommendedLayout: .magazinePage,
                badgeText: "已识别人像画面 · 已选「美术馆白墙」",
                matchedSignals: ["portrait:\(portraitFrames)"],
                confidence: 0.74
            )
        }
        if target.count >= 4 && aspectSpread <= 0.60 {
            let quadPool: [RealPhotoArtboardLayoutKind] = [.typologyGrid, .colorField, .cinemaSequence]
            let chosen = quadPool[styleFingerprint % quadPool.count]
            return RealPhotoSceneDetection(
                kind: .general,
                recommendedLayout: chosen,
                badgeText: "已匹配旗舰版式 · 已选「\(chosen.displayTitle)」",
                matchedSignals: ["balanced_multi"],
                confidence: 0.70
            )
        }

        let generalPool: [RealPhotoArtboardLayoutKind] = hero.aspectRatio <= 0.88
            ? [.coverBleed, .colorField, .magazinePage, .typologyGrid]
            : [.colorField, .magazinePage, .cinemaSequence, .typologyGrid, .polaroidNote]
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

    public static func generateFactualTitleCandidates(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        localMetadata: [String: FrameLocalMetadata],
        authenticDate: Date?,
        detectedScene: RealPhotoSceneDetection
    ) -> [String] {
        let cal = Calendar(identifier: .gregorian)
        let monthCN: String? = authenticDate.map { d in
            let m = cal.component(.month, from: d)
            let names = ["", "一月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "十一月", "十二月"]
            return (m >= 1 && m <= 12) ? names[m] : ""
        }.flatMap { $0.isEmpty ? nil : $0 }

        let monthDayCN: String? = authenticDate.map { d in
            let m = cal.component(.month, from: d)
            let day = cal.component(.day, from: d)
            let mNames = ["", "一月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "十一月", "十二月"]
            guard m >= 1 && m <= 12 else { return "" }
            return "\(mNames[m])\(chineseDayLabel(for: day))日"
        }.flatMap { $0.isEmpty ? nil : $0 }

        let engFullMonthDay: String? = authenticDate.map { d in
            let m = cal.component(.month, from: d)
            let day = cal.component(.day, from: d)
            let names = ["", "JAN", "FEB", "MAR", "APRIL", "MAY", "JUNE", "JULY", "AUG", "SEPT", "OCT", "NOV", "DEC"]
            guard m >= 1 && m <= 12 else { return "" }
            return String(format: "%@ %02d", names[m], day)
        }.flatMap { $0.isEmpty ? nil : $0 }

        let weekdayFullCN: String? = authenticDate.map { d in
            let w = cal.component(.weekday, from: d)
            let names = ["", "星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"]
            return (w >= 1 && w <= 7) ? names[w] : ""
        }.flatMap { $0.isEmpty ? nil : $0 }

        let timeOfDayCN: String? = authenticDate.map { d in
            let h = cal.component(.hour, from: d)
            switch h {
            case 5..<9: return "清晨"
            case 9..<12: return "上午"
            case 12..<14: return "午间"
            case 14..<17: return "午后"
            case 17..<20: return "傍晚"
            case 20..<24: return "夜里"
            default: return "深夜"
            }
        }

        let exactHHMM: String? = authenticDate.map(formatAuthenticTime)
        let exifHour: Int? = authenticDate.map { cal.component(.hour, from: $0) }
        let exifDay: Int = authenticDate.map { cal.component(.day, from: $0) } ?? frames.count
        let isDaytimeEXIF = exifHour.map { $0 >= 6 && $0 <= 18 } ?? false

        // Compute 100% verifiable visual hard facts first so paradigm-matched hard facts can shine alongside EXIF!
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

        let cupFrameCount = frames.filter { f in
            let tags = (localMetadata[f.assetToken]?.classifiedTags ?? []).filter { $0.confidence >= 0.55 }.map { $0.identifier.lowercased() }
                + f.semanticTags.map { $0.lowercased() }
            return tags.contains { $0.contains("coffee") || $0.contains("espresso") || $0.contains("latte") || $0 == "cup" || $0 == "mug" || $0 == "tea" }
        }.count
        let cupMark: String? = cupFrameCount >= 2 ? "\(["", "一", "两", "三", "四"][min(4, cupFrameCount)])杯。" : nil

        let petBoxFrameCount = frames.filter { f in
            (localMetadata[f.assetToken]?.detectedFaceBoxes ?? []).contains { $0.kind == .pet }
        }.count
        let petMark: String? = petBoxFrameCount >= 2
            ? "\(["", "一", "两", "三", "四"][min(4, petBoxFrameCount)])只。"
            : (petBoxFrameCount == 1 ? "毛孩子。" : nil)

        let humanFaceFrameCount = frames.filter { f in
            (localMetadata[f.assetToken]?.detectedFaceBoxes ?? []).contains { $0.kind == .human && !$0.isMinor }
        }.count
        let maxHumanFaces = frames.compactMap { f in
            (localMetadata[f.assetToken]?.detectedFaceBoxes ?? []).filter { $0.kind == .human }.count
        }.max() ?? 0
        let groupMark: String? = (maxHumanFaces >= 3 || humanFaceFrameCount >= 2) ? "同行。" : nil

        let nightCount = frames.filter { $0.sceneCategory == .nightScene }.count
        let nightMark: String? = (!isDaytimeEXIF && ((heroFrame.sceneCategory == .nightScene && nightCount >= 1) || nightCount * 2 >= max(1, frames.count))) ? "夜色。" : nil

        let seaTokens: Set<String> = ["ocean", "sea", "beach", "seashore", "coast"]
        let seaMark: String? = (!highConfHeroTags.isDisjoint(with: seaTokens) && allLowConfHeroTags.isDisjoint(with: nonSeaConflictTags)) ? "海边。" : nil

        // Build diverse authentic EXIF formats so consecutive sets don't all repeat "X月 · 傍晚"
        var exifAnchors: [String] = []
        if let m = monthCN, let tod = timeOfDayCN { exifAnchors.append("\(m) · \(tod)") }
        if let wd = weekdayFullCN, let tod = timeOfDayCN { exifAnchors.append("\(wd) · \(tod)") }
        if let mdCN = monthDayCN { exifAnchors.append(mdCN) }
        if let engMD = engFullMonthDay, engMD.range(of: #"[A-Z]{4,}"#, options: .regularExpression) != nil {
            exifAnchors.append(engMD)
        }
        if !exifAnchors.isEmpty {
            let rot = abs(exifDay + (exifHour ?? 0)) % exifAnchors.count
            exifAnchors = Array(exifAnchors[rot...]) + Array(exifAnchors[..<rot])
        }

        var pool: [String] = []

        // ① Priority 1: Verified clean short OCR signage / landmark ALWAYS wins
        if let ocr = extractCleanOCRSignage(from: frames, heroFrame: heroFrame) {
            pool.append(ocr)
        }

        // Paradigm-aligned 100% hard visual fact promotion (Color Field -> pigment mark; Typology -> cup/pet count; Cinema -> night)
        // For large multi-scene collections (>=5 frames), only promote "同行。" onto the cover when Hero itself has human faces!
        let heroHumanFaces = (localMetadata[heroFrame.assetToken]?.detectedFaceBoxes ?? []).filter { $0.kind == .human }.count
        switch detectedScene.recommendedLayout {
        case .colorField:
            if let cm = pureColorMark { pool.append(cm) }
        case .typologyGrid:
            if let c = cupMark { pool.append(c) }
            if let p = petMark { pool.append(p) }
        case .cinemaSequence:
            if let n = nightMark { pool.append(n) }
        case .petJournal:
            if let p = petMark { pool.append(p) }
        default:
            if (frames.count < 5 ? maxHumanFaces >= 4 : heroHumanFaces >= 3), let g = groupMark {
                pool.append(g)
            }
        }

        // ② Priority 2: Authentic EXIF capture date / time anchors
        pool.append(contentsOf: exifAnchors)

        // ③ Priority 3: Remaining 100% verifiable visual hard facts
        if let cm = pureColorMark { pool.append(cm) }
        if let c = cupMark { pool.append(c) }
        if let p = petMark { pool.append(p) }
        if let g = groupMark { pool.append(g) }
        if let n = nightMark { pool.append(n) }
        if let s = seaMark { pool.append(s) }
        if let hhmm = exactHHMM { pool.append(hhmm) }

        // ④ Priority 4: Ultra-restrained factual frame count / pure visual silence (NEVER poetic hallucination!)
        let countFact: String = {
            switch frames.count {
            case 1: return "独幅。"
            case 2: return "双帧。"
            case 3...31: return "\(chineseDayLabel(for: frames.count))张。"
            default: return "\(frames.count) 张。"
            }
        }()
        pool.append(countFact)
        pool.append("留白。")
        pool.append("定格。")

        // Deduplicate & return 3 distinct factual candidates
        var unique: [String] = []
        var seen = Set<String>()
        for candidate in pool {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 && trimmed.count <= 10 else { continue }
            if seen.insert(trimmed).inserted {
                unique.append(trimmed)
                if unique.count == 3 { break }
            }
        }
        while unique.count < 3 {
            let fallbacks = [countFact, "留白。", "定格。", "此帧。"]
            if let next = fallbacks.first(where: { !seen.contains($0) }) {
                seen.insert(next)
                unique.append(next)
            } else {
                break
            }
        }
        return unique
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
            case 194..<248: return "蓝。"
            case 18..<36: return "暖橘。"
            case 36..<62: return "琥珀。"
            case 88..<158: return "翠绿。"
            case 255..<332: return "暮紫。"
            default:
                if hue < 18 || hue >= 338 { return "绯红。" }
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

    /// Selects ONE unified real film stock for the entire collection (`intensity` 0.64–0.74, never mixing LUTs across frames).
    public static func recommendedGroupFilmStock(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        layoutKind: RealPhotoArtboardLayoutKind
    ) -> GroupFilmStock {
        let nightCount = frames.filter { $0.sceneCategory == .nightScene }.count
        if layoutKind == .cinemaSequence || layoutKind == .contactSheet || heroFrame.sceneCategory == .nightScene || nightCount * 2 >= max(1, frames.count) {
            return GroupFilmStock(
                lut: .kodakCinema,
                intensity: layoutKind == .cinemaSequence ? 0.74 : 0.72,
                agxRollOff: 0.40,
                halation: layoutKind == .cinemaSequence ? 0.32 : 0.30,
                vignette: 0.10,
                grain: layoutKind == .cinemaSequence ? 0.24 : 0.22
            )
        }
        let warmTags: Set<String> = ["food", "dish", "hotpot", "meat", "dinner", "dessert", "bakery", "coffee", "cafe", "dog", "cat", "pet"]
        let warmCount = frames.filter { f in
            f.containsPortrait == true
                || f.containsPet == true
                || f.sceneCategory == .goldenHour
                || f.semanticTags.contains { warmTags.contains($0.lowercased()) }
        }.count
        if layoutKind == .diningReceipt || layoutKind == .petJournal || warmCount * 2 >= max(1, frames.count) || heroFrame.containsPortrait == true || heroFrame.sceneCategory == .goldenHour {
            return GroupFilmStock(
                lut: .portraWarm,
                intensity: 0.68,
                agxRollOff: 0.38,
                halation: 0.18,
                vignette: 0.09,
                grain: 0.17
            )
        }
        return GroupFilmStock(
            lut: .fujiClean,
            intensity: 0.65,
            agxRollOff: 0.36,
            halation: 0.14,
            vignette: 0.09,
            grain: 0.16
        )
    }

    public static func recommendedFilmStock(for frame: SemanticFrame) -> (lut: ArtboardFilmLUT, intensity: Double, agxRollOff: Double) {
        let stock = recommendedGroupFilmStock(frames: [frame], heroFrame: frame, layoutKind: .thisMoment)
        return (stock.lut, stock.intensity, stock.agxRollOff)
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
        forcedFilmStock: GroupFilmStock? = nil
    ) -> (grades: [String: ArtboardPhotoGrade], edgeClutterByToken: [String: Double]) {
        let stock = forcedFilmStock ?? recommendedGroupFilmStock(frames: frames, heroFrame: heroFrame, layoutKind: layoutKind)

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

        // Step 2: Hero-Anchor Cross-Frame Color & Exposure Convergence (pull companion frames toward Hero)
        if frames.count >= 2, let heroDraft = drafts[heroFrame.assetToken] {
            let groupMeanLum = drafts.values.map(\.estLum).reduce(0, +) / Double(drafts.count)
            let groupMeanWarm = drafts.values.map(\.estWarmth).reduce(0, +) / Double(drafts.count)
            let anchorLum = heroDraft.estLum * 0.62 + groupMeanLum * 0.38
            let anchorWarm = heroDraft.estWarmth * 0.62 + groupMeanWarm * 0.38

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

        // Step 3: Materialize final ArtboardPhotoGrade per frame with unified group LUT + halation + vignette + grain
        var result: [String: ArtboardPhotoGrade] = [:]
        for frame in frames {
            let tok = frame.assetToken
            let isMono = snapshot.monochromeAssets.contains(tok)
            if !isMono, let explicit = frame.manualGrade, explicit.isNeutral {
                // Honor explicit user "Original" reset
                continue
            }
            let d = drafts[tok]!
            if isMono {
                let g = frame.manualGrade
                result[tok] = ArtboardPhotoGrade(
                    exposure: g?.exposureEv.map { max(-0.5, min(0.5, $0)) } ?? (abs(d.exp) > 0.02 ? d.exp : nil),
                    temperature: nil,
                    tint: nil,
                    saturation: 0.0,
                    contrast: g.map { max(0.85, min(1.22, 1.0 + $0.contrast * 0.6)) } ?? max(1.06, d.con),
                    fade: g.map { max(0.0, min(0.25, $0.fade)) } ?? (d.fade > 0.005 ? d.fade : nil),
                    lut: nil,
                    lutIntensity: nil,
                    agxRollOff: 0.34,
                    shadowLift: d.shadowLift > 0.02 ? d.shadowLift : nil,
                    highlightProtect: d.highlightProtect > 0.02 ? d.highlightProtect : nil,
                    halation: nil,
                    vignette: stock.vignette,
                    grain: max(0.22, stock.grain)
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
                    lutIntensity: stock.intensity,
                    agxRollOff: stock.agxRollOff,
                    shadowLift: d.shadowLift > 0.02 ? d.shadowLift : nil,
                    highlightProtect: d.highlightProtect > 0.02 ? d.highlightProtect : nil,
                    halation: stock.halation,
                    vignette: stock.vignette,
                    grain: max(stock.grain, g.grain)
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
                    lutIntensity: stock.intensity,
                    agxRollOff: stock.agxRollOff,
                    shadowLift: d.shadowLift > 0.02 ? d.shadowLift : nil,
                    highlightProtect: d.highlightProtect > 0.02 ? d.highlightProtect : nil,
                    halation: stock.halation,
                    vignette: stock.vignette,
                    grain: stock.grain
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

    // MARK: - Build Dynamic ArtboardDocument

    public static func buildArtboard(
        from snapshot: FolioSnapshot,
        layoutOverride: RealPhotoArtboardLayoutKind? = nil,
        ignoreCuratedDocument: Bool = false,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> RealPhotoArtboardOutput? {
        let detectedScene = detectScene(from: snapshot)
        let draft = snapshot.resolvedArtboardDraft()
        if !ignoreCuratedDocument,
           layoutOverride == nil,
           let curated = snapshot.curatedArtboardDocument,
           let hydrated = hydrateCuratedArtboard(
               curated,
               from: snapshot,
               detectedScene: detectedScene,
               draft: draft,
               assetStore: assetStore,
               imageProvider: imageProvider
           )
        {
            return hydrated
        }
        let layoutKind = layoutOverride ?? draft.layoutKind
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
            if let anchor = snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines), !anchor.isEmpty {
                return anchor
            }
            if draft.hideAutoTitle {
                return nil
            }
            return suggestedTitles.first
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
            imageProvider: imageProvider
        )

        // Verified Vision 2.5D depth-matte pre-flight on Hero (cached mask reused 1:1 during occlusion check & render)
        let heroMatte = resolveVerifiedHeroMatte(
            heroFrame: heroFrame,
            assetStore: assetStore,
            imageProvider: imageProvider
        )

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
            heroMatte: heroMatte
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
                    type: "宋体刊头 + 苹方旁注 + 等宽微注",
                    material: paletteSpec.materialLabel,
                    density: selectedFrames.count <= 2 ? .airy : .balanced,
                    voice: "独立出版"
                )
            )

        case .diningReceipt:
            built = buildDiningReceiptNodes(ctx)
            direction = ArtboardDirection(
                title: "小票单",
                concept: "极简暖纸餐桌实录与比例适配画幅",
                voice: "烟火克制",
                why: "大主图承接餐桌氛围，比例适配副图零死白收口",
                axes: ArtboardDirectionAxes(
                    layout: "暖纸主图 + 比例适配副图 + 极简时刻注脚",
                    palette: paletteSpec.name,
                    type: "粗宋大题 + 等宽微注",
                    material: "温润哑光纸",
                    density: .balanced,
                    voice: "餐桌志"
                )
            )

        case .petJournal:
            built = buildPetJournalNodes(ctx)
            direction = ArtboardDirection(
                title: "萌宠记",
                concept: "高占比主图与洁净相纸边注留住毛孩子神态",
                voice: "温柔聚焦",
                why: "放大主角神态并开启护脸与景深层次，去掉一切多余手账符号",
                axes: ArtboardDirectionAxes(
                    layout: "高占比主图 + 比例适配副图",
                    palette: paletteSpec.name,
                    type: "粗宋主标 + 楷体旁注",
                    material: "哑光暖白纸",
                    density: selectedFrames.count <= 2 ? .airy : .balanced,
                    voice: "日常观察"
                )
            )

        case .outingTicket:
            built = buildOutingTicketNodes(ctx)
            direction = ArtboardDirection(
                title: "打卡券",
                concept: "极简纪行单页与真实时间脉络",
                voice: "漫游纪行",
                why: "按照片真实横竖比动态匹配槽位，大主图领衔、零暴裁零废话",
                axes: ArtboardDirectionAxes(
                    layout: heroFrame.aspectRatio > 1.12 ? "宽幅主景+比例适配副条" : "竖幅主景+比例适配侧栏",
                    palette: paletteSpec.name,
                    type: "粗宋主标 + 等宽时间微注",
                    material: "厚卡哑光纸",
                    density: .balanced,
                    voice: "纪行单页"
                )
            )

        case .fromStart:
            built = buildFromStartNodes(ctx)
            direction = ArtboardDirection(
                title: "从头看",
                concept: "按真实先后展开的连续比例分镜",
                voice: "叙事分镜",
                why: "保留真实时间先后，按每张原比例舒展排布并放大主角停顿",
                axes: ArtboardDirectionAxes(
                    layout: "时间线连续分镜 · 主角停顿放大",
                    palette: paletteSpec.name,
                    type: "粗宋大题 + 苹方旁注",
                    material: paletteSpec.materialLabel,
                    density: .balanced,
                    voice: "胶片分镜"
                )
            )

        case .magazinePage:
            built = buildMagazinePageNodes(ctx)
            direction = ArtboardDirection(
                title: "美术馆白墙",
                concept: selectedFrames.count == 1 ? "纯净美术馆白墙与克制居中呼吸留白" : "画廊白墙非对称静谧展陈",
                voice: "美术馆静谧",
                why: "纯净暖白/极浅灰白墙托住画面，对称呼吸留白与极细 12pt 说明呈现高定展陈质感",
                axes: ArtboardDirectionAxes(
                    layout: selectedFrames.count == 1 ? "美术馆白墙居中留白" : "画廊白墙非对称陈列",
                    palette: paletteSpec.name,
                    type: "克制宋体 + 极细 12pt 等宽说明",
                    material: paletteSpec.materialLabel,
                    density: .airy,
                    voice: "画廊图录"
                )
            )

        case .coverBleed:
            built = buildCoverBleedNodes(ctx)
            direction = ArtboardDirection(
                title: "满版封面",
                concept: "满幅出血主视觉、14:1 极端字阶巨字与头顶安全穿字景深",
                voice: "先锋刊物",
                why: "以最大画幅出血冲击力建立首图统治力，严格门控头顶安全穿字景深（4%–22% 遮挡）",
                axes: ArtboardDirectionAxes(
                    layout: selectedFrames.count == 1 ? "100% 满幅出血封面" : "满幅出血主视觉 + 紧贴底栏",
                    palette: paletteSpec.name,
                    type: "120–168pt 粗宋巨字 vs 11pt 精密微注",
                    material: paletteSpec.materialLabel,
                    density: selectedFrames.count == 1 ? .airy : .balanced,
                    voice: "杂志首封"
                )
            )

        case .colorField:
            built = buildColorFieldNodes(ctx)
            direction = ArtboardDirection(
                title: "色场对撞",
                concept: "主图取色 34%–38% 精炼纯色场与高饱满直角出血照片高反差对撞",
                voice: "潮刊撞色",
                why: "从主图提取高辨识度杂志色相收束为精炼色场，120–156pt 巨幅反白大字压住色场，直角照片满幅饱满出血",
                axes: ArtboardDirectionAxes(
                    layout: heroFrame.aspectRatio < 0.95 ? "左色场竖排巨字 + 右出血照片" : "上色场巨幅横标 + 下出血照片",
                    palette: paletteSpec.name,
                    type: "120–156pt 粗宋巨字色场反白 + 11pt 等宽微注",
                    material: paletteSpec.materialLabel,
                    density: .balanced,
                    voice: "独立潮刊"
                )
            )

        case .typologyGrid:
            built = buildTypologyGridNodes(ctx)
            direction = ArtboardDirection(
                title: "标本陈列",
                concept: "纯净白纸上完全等大的画廊标本方阵",
                voice: "画廊标本",
                why: "统一居中紧裁成等大方阵或品字陈列，让普通随手拍凭借秩序感跃升为画廊作品",
                axes: ArtboardDirectionAxes(
                    layout: selectedFrames.count == 4 ? "2×2 等大方阵标本" : (selectedFrames.count == 3 ? "品字等大三联标本" : "双联等大标本"),
                    palette: paletteSpec.name,
                    type: "粗宋对齐标题 + 12pt 标本微注",
                    material: paletteSpec.materialLabel,
                    density: .balanced,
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
    }

    static func resolveVerifiedHeroMatte(
        heroFrame: SemanticFrame,
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) -> VerifiedHeroMatte {
        let hasClearSubject = (heroFrame.supportsPersonMatte == true)
            || (heroFrame.containsPortrait == true)
            || (heroFrame.containsPet == true)
        guard hasClearSubject, heroFrame.sharpnessScore >= 0.34 else {
            return VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: 0, lowerBandCoverage: 0, mask: nil)
        }
        guard let cg = imageProvider?(heroFrame.assetToken) ?? assetStore.loadDownsampledCGImage(for: heroFrame.assetToken, tier: .display) else {
            return VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: 0, lowerBandCoverage: 0, mask: nil)
        }
        let preferred: ArtboardMatteMode = (heroFrame.containsPortrait == true) ? .person : .subject
        let check = ArtboardNativeRenderer.shared.checkForegroundMatteAvailability(for: cg, preferredMode: preferred)
        guard check.isAvailable, let q = check.quality, q.isCleanForCutout, let mask = check.mask else {
            return VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: 0, lowerBandCoverage: 0, mask: nil)
        }
        guard q.upperBandCoverage >= 0.04 && q.upperBandCoverage <= 0.72 else {
            return VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: q.upperBandCoverage, lowerBandCoverage: q.lowerBandCoverage, mask: nil)
        }
        return VerifiedHeroMatte(isAvailable: true, mode: check.resolvedMode, upperBandCoverage: q.upperBandCoverage, lowerBandCoverage: q.lowerBandCoverage, mask: mask)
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
            let noteY = min(doc.canvas.height - 88, Double(pRect.maxY) + 12)
            doc.nodes.append(.text(ArtboardTextNode(
                id: nid,
                role: .caption,
                x: noteX,
                y: noteY,
                w: noteW,
                h: 56,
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
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> (image: CGImage?, report: ArtboardSolverResult) {
        let tier: AssetRenderTier = scale >= 0.95 ? .export : .display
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
        fallbackWarm: Bool
    ) -> EditorialColorFieldPigment {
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

        if let hue = bestHue {
            switch hue {
            case 192..<248:
                return EditorialColorFieldPigment(bgHex: "#1B4978", inkHex: "#FAF8F4", mutedHex: "#C6D8EA", name: "钴蓝色场")
            case 152..<192:
                return EditorialColorFieldPigment(bgHex: "#174B50", inkHex: "#F7F6F0", mutedHex: "#BCD6D8", name: "炭青色场")
            case 82..<152:
                return EditorialColorFieldPigment(bgHex: "#1F4430", inkHex: "#F6F4EC", mutedHex: "#C0D5C6", name: "森绿色场")
            case 38..<82:
                return EditorialColorFieldPigment(bgHex: "#965018", inkHex: "#FFF8EE", mutedHex: "#F2DEC5", name: "琥珀色场")
            case 14..<38:
                return EditorialColorFieldPigment(bgHex: "#9A3B24", inkHex: "#FAF6EE", mutedHex: "#F0CFC5", name: "陶土色场")
            case 248..<336:
                return EditorialColorFieldPigment(bgHex: "#392652", inkHex: "#F8F5FA", mutedHex: "#CFC4DF", name: "暮紫色场")
            default:
                return EditorialColorFieldPigment(bgHex: "#86222B", inkHex: "#FAF6EE", mutedHex: "#EBC8CC", name: "绯红色场")
            }
        }
        return fallbackWarm
            ? EditorialColorFieldPigment(bgHex: "#924229", inkHex: "#FAF6EE", mutedHex: "#ECD0C6", name: "陶土色场")
            : EditorialColorFieldPigment(bgHex: "#1E3540", inkHex: "#F5F7F8", mutedHex: "#BFCED5", name: "炭青色场")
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
        let pigment = extractEditorialColorFieldPigment(from: heroFrame, fallbackWarm: isWarmMood)

        let variant = ((toneVariantIndex % 3) + 3) % 3
        let useDark: Bool = {
            if variant == 2 { return true }
            if variant == 1 { return false }
            if layoutKind == .cinemaSequence || layoutKind == .contactSheet { return true }
            // Paradigm B (Gallery Silence / magazinePage) & Paradigm D (Typology) & Color Field stay crisp light paper!
            if layoutKind == .magazinePage || layoutKind == .typologyGrid || layoutKind == .colorField
                || layoutKind == .diningReceipt || layoutKind == .petJournal || layoutKind == .polaroidNote || layoutKind == .editorialDiptych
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
            paperHex = (layoutKind == .cinemaSequence) ? "#0B0B0D" : (isWarmMood ? "#141311" : "#111316")
            cardHex = (layoutKind == .cinemaSequence) ? "#141418" : (isWarmMood ? "#1D1B18" : "#181B20")
            tapeHex = "#C69C6D"
            inkHex = "#F5F2EC"
            mutedHex = "#A7A299"
            ruleHex = "#34302C"
            name = (layoutKind == .cinemaSequence) ? "影院深炭" : (isWarmMood ? "暗房墨炭" : "静夜画廊")
            materialLabel = (layoutKind == .cinemaSequence) ? "哑光影院黑底" : "哑光暗纸"
        } else if layoutKind == .colorField {
            paperHex = "#F7F5F0"
            cardHex = "#FFFFFF"
            tapeHex = "#D8B384"
            inkHex = "#17171A"
            mutedHex = "#62605C"
            ruleHex = "#DFDBD3"
            name = pigment.name
            materialLabel = "撞色哑光铜版纸"
        } else if layoutKind == .typologyGrid {
            paperHex = "#FAF9F6"
            cardHex = "#FFFFFF"
            tapeHex = "#D8D4CC"
            inkHex = "#18181A"
            mutedHex = "#696660"
            ruleHex = "#E5E2DC"
            name = "画廊白纸"
            materialLabel = "纯净画廊白纸"
        } else if layoutKind == .magazinePage {
            paperHex = isWarmMood ? "#F7F5F0" : "#F3F4F2"
            cardHex = "#FFFFFF"
            tapeHex = "#D6D1C8"
            inkHex = "#1A1917"
            mutedHex = "#68645E"
            ruleHex = "#E2DFD8"
            name = isWarmMood ? "美术馆暖白" : "美术馆极浅灰"
            materialLabel = "纯净美术馆白墙"
        } else if layoutKind == .diningReceipt && variant == 0 {
            paperHex = "#F4F0E8"
            cardHex = "#FCFAF5"
            tapeHex = "#D8B384"
            inkHex = "#1A1816"
            mutedHex = "#6A635A"
            ruleHex = "#DBD3C7"
            name = "米白原纸"
            materialLabel = "哑光暖纸"
        } else if layoutKind == .petJournal && variant == 0 {
            paperHex = "#F7F3EC"
            cardHex = "#FFFFFF"
            tapeHex = "#DFB98B"
            inkHex = "#211C17"
            mutedHex = "#6E655B"
            ruleHex = "#E4DDD2"
            name = "暖白画纸"
            materialLabel = "纯色暖白纸"
        } else if variant == 1 || !isWarmMood {
            paperHex = "#F5F6F4"
            cardHex = "#FFFFFF"
            tapeHex = "#BCC8C0"
            inkHex = "#171A1E"
            mutedHex = "#5E6670"
            ruleHex = "#D8DDD8"
            name = "冷白美术纸"
            materialLabel = "纯白美术纸"
        } else {
            paperHex = "#F8F5EE"
            cardHex = "#FFFFFF"
            tapeHex = "#DFB98B"
            inkHex = "#1E1A16"
            mutedHex = "#6A6157"
            ruleHex = "#E2DACD"
            name = "象牙白纸"
            materialLabel = "纯色象牙纸"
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

        // Natural soft scrim gradients for foreground-safe mastheads over full-bleed photos (never ugly solid black blocks!)
        let gradients: [String: ArtboardGradient] = [
            "topScrim": ArtboardGradient(
                x1: 0, y1: 0, x2: 0, y2: 1,
                stops: [
                    ArtboardGradientStop(offset: 0.0, color: "#0B0B0E", opacity: 0.44),
                    ArtboardGradientStop(offset: 0.52, color: "#0B0B0E", opacity: 0.14),
                    ArtboardGradientStop(offset: 1.0, color: "#0B0B0E", opacity: 0.0),
                ]
            ),
            "bottomScrim": ArtboardGradient(
                x1: 0, y1: 0, x2: 0, y2: 1,
                stops: [
                    ArtboardGradientStop(offset: 0.0, color: "#0B0B0E", opacity: 0.0),
                    ArtboardGradientStop(offset: 0.48, color: "#0B0B0E", opacity: 0.18),
                    ArtboardGradientStop(offset: 1.0, color: "#0B0B0E", opacity: 0.56),
                ]
            ),
        ]

        return ArtboardDesignSystem(
            palette: [
                "paper": spec.paperHex,
                "card": spec.cardHex,
                "tape": spec.tapeHex,
                "ink": spec.inkHex,
                "muted": spec.mutedHex,
                "rule": spec.ruleHex,
                "accent": spec.accentHex,
                "colorField": spec.colorFieldHex,
                "colorFieldInk": spec.colorFieldInkHex,
                "colorFieldMuted": spec.colorFieldMutedHex,
            ],
            gradients: gradients,
            fonts: [
                "giant": ArtboardFontStyle(family: .SongtiSC, weight: .black, size: 152, letterSpacing: 2.0, lineHeight: 1.02, fill: "ink"),
                "masthead": ArtboardFontStyle(family: .SongtiSC, weight: .black, size: 124, letterSpacing: 2.2, lineHeight: 1.05, fill: "ink"),
                "title": ArtboardFontStyle(family: .SongtiSC, weight: .bold, size: 80, letterSpacing: 1.8, lineHeight: 1.12, fill: "ink"),
                "galleryTitle": ArtboardFontStyle(family: .SongtiSC, weight: .regular, size: 32, letterSpacing: 3.2, lineHeight: 1.24, fill: "ink"),
                "serifTitle": ArtboardFontStyle(family: .SongtiSC, weight: .bold, size: 78, letterSpacing: 1.8, lineHeight: 1.14, fill: "ink"),
                "latinDisplay": ArtboardFontStyle(family: .InstrumentSerif, weight: .regular, size: 120, letterSpacing: 0.8, lineHeight: 1.04, fill: "ink"),
                "handTitle": ArtboardFontStyle(family: .SongtiSC, weight: .bold, size: 76, letterSpacing: 1.6, lineHeight: 1.14, fill: "ink"),
                "cinemaSub": ArtboardFontStyle(family: .SongtiSC, weight: .regular, size: 22, letterSpacing: 2.4, lineHeight: 1.28, fill: "#F2EFE9"),
                "subtitle": ArtboardFontStyle(family: .PingFangSC, weight: .medium, size: 22, letterSpacing: 0.5, lineHeight: 1.36, fill: "ink"),
                "note": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 22, letterSpacing: 0.4, lineHeight: 1.38, fill: "ink"),
                "handNote": ArtboardFontStyle(family: .KaitiSC, weight: .regular, size: 22, letterSpacing: 0.5, lineHeight: 1.36, fill: "ink"),
                "caption": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 19, letterSpacing: 0.4, lineHeight: 1.34, fill: "muted"),
                "mono": ArtboardFontStyle(family: .JetBrainsMono, weight: .regular, size: 16, letterSpacing: 1.8, lineHeight: 1.22, fill: "muted"),
                "micro": ArtboardFontStyle(family: .JetBrainsMono, weight: .regular, size: 13, letterSpacing: 2.4, lineHeight: 1.20, fill: "muted"),
                "micro11": ArtboardFontStyle(family: .JetBrainsMono, weight: .regular, size: 11, letterSpacing: 2.6, lineHeight: 1.20, fill: "muted"),
                "monoAccent": ArtboardFontStyle(family: .JetBrainsMono, weight: .bold, size: 15, letterSpacing: 1.8, lineHeight: 1.20, fill: "accent"),
            ],
            symbols: symbols,
            textures: [
                ArtboardCanvasTexture(
                    kind: .filmGrain,
                    intensity: (layoutKind == .cinemaSequence) ? 0.26 : (spec.isDark ? 0.23 : 0.17),
                    seed: 29,
                    layer: .over
                ),
            ]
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

        func grade(for token: String) -> ArtboardPhotoGrade? {
            gradesByToken[token]
        }

        func hasFaces(_ token: String) -> Bool {
            !(assets[token]?.faces.isEmpty ?? true)
        }

        func edgeClutter(for token: String) -> Double {
            edgeClutterByToken[token] ?? 0.0
        }
    }

    struct BuiltLayout {
        let nodes: [ArtboardNode]
        let photoMap: [String: String]
        let textMap: [String: ArtboardEditableTextTarget]
    }

    /// Auditable result of the strict 2.5D behind-subject depth matte gate:
    /// ONLY approves behind-foreground placement when title sits in upper headroom (`<= 0.42 * photoH`),
    /// fontSize >= 100pt, clears protected face crown zones, AND measured foreground alpha occlusion over
    /// the tight title bounding box is strictly within `4%–22%`.
    public struct DepthMattePlacementDecision: Sendable, Equatable {
        public let shouldPlaceBehindForeground: Bool
        public let titleY: Double?
        public let occlusionRatio: Double
        public let rejectionReason: String?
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
        forcedCandidateY: Double? = nil
    ) -> DepthMattePlacementDecision {
        guard fontSize >= 100.0 else {
            return DepthMattePlacementDecision(
                shouldPlaceBehindForeground: false,
                titleY: nil,
                occlusionRatio: 0.0,
                rejectionReason: "font_size_below_100pt"
            )
        }
        guard let asset, let matteMask else {
            return DepthMattePlacementDecision(
                shouldPlaceBehindForeground: false,
                titleY: nil,
                occlusionRatio: 0.0,
                rejectionReason: "missing_matte_or_asset"
            )
        }

        // Strict upper-headroom ceiling: title center & top MUST sit in upper sky/headroom band (<= 0.42 * photoHeight).
        // Lower-body / leg occlusion is strictly prohibited!
        let upperLimitY = Double(heroRect.minY) + Double(heroRect.height) * 0.42
        let minY = Double(heroRect.minY) + 18.0
        var maxY = upperLimitY - titleHeight * 0.5

        let tempPhoto = ArtboardPhotoNode(
            x: heroRect.minX,
            y: heroRect.minY,
            w: heroRect.width,
            h: heroRect.height,
            asset: heroFrame.assetToken,
            cropIntent: asset.faces.isEmpty ? .salientCenter : .keepAllFaces
        )
        let (crop, _) = ArtboardConstraintSolver.computeCropRect(photo: tempPhoto, asset: asset)
        let ph = Double(asset.cgPixelSize.height)
        let s = Double(heroRect.width) / max(1.0, Double(crop.width))

        let nonMinorFaces = asset.faces.filter { !$0.isMinor }
        if !nonMinorFaces.isEmpty {
            var minCrownTop = Double.greatestFiniteMagnitude
            for f in nonMinorFaces {
                let r = f.normalizedRect
                let crownLift = (f.kind == .human) ? 0.44 : 0.18
                let fy = max(0.0, Double(r.minY) - Double(r.height) * crownLift) * ph
                let canvasTop = Double(heroRect.minY) + (fy - Double(crop.minY)) * s
                minCrownTop = min(minCrownTop, canvasTop)
            }
            maxY = min(maxY, minCrownTop - titleHeight - 6.0)
        }

        // Compute tight horizontal text box so empty margins don't artificially dilute occlusion percentage!
        let style = ArtboardResolvedTextStyle(
            family: .SongtiSC,
            weight: .black,
            italic: false,
            size: fontSize,
            letterSpacing: 2.0,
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
        let tightH = max(fontSize * 0.82, min(titleHeight, Double(measured.neededSize.height)))
        let tightX: Double
        switch align {
        case .center:
            tightX = titleX + (titleWidth - tightW) * 0.5
        case .end:
            tightX = titleX + titleWidth - tightW
        default:
            tightX = titleX
        }

        let candidates: [Double]
        if let forced = forcedCandidateY {
            // Explicit Y audit (used by unit tests & locked placement checks)
            let forcedCenterY = forced + titleHeight * 0.5
            if forcedCenterY > upperLimitY || forced > upperLimitY {
                return DepthMattePlacementDecision(
                    shouldPlaceBehindForeground: false,
                    titleY: nil,
                    occlusionRatio: 1.0,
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
                    rejectionReason: "no_upper_headroom_above_face"
                )
            }
            let steps = 5
            if abs(maxY - minY) < 4.0 {
                candidates = [minY]
            } else {
                candidates = (0..<steps).map { i in
                    minY + (maxY - minY) * (Double(i) / Double(steps - 1))
                }
            }
        }

        var bestValid: (y: Double, occ: Double, dist: Double)?
        var lastMeasuredOcc = 0.0
        var sawOver22 = false

        for candY in candidates {
            guard candY + titleHeight * 0.5 <= upperLimitY + 0.5 else { continue }
            let tightBox = CGRect(
                x: tightX,
                y: candY + (titleHeight - tightH) * 0.5,
                width: tightW,
                height: tightH
            )
            let occ = ArtboardNativeRenderer.measureForegroundAlphaOcclusion(
                mask: matteMask,
                sourcePixelSize: asset.cgPixelSize,
                cropRect: crop,
                photoWindowRect: heroRect,
                titleBoxInCanvas: tightBox
            )
            lastMeasuredOcc = occ
            if occ > 0.22 {
                sawOver22 = true
                continue
            }
            if occ >= 0.04 && occ <= 0.22 {
                let dist = abs(occ - 0.11)
                if bestValid == nil || dist < bestValid!.dist {
                    bestValid = (candY, occ, dist)
                }
            }
        }

        if let best = bestValid {
            return DepthMattePlacementDecision(
                shouldPlaceBehindForeground: true,
                titleY: best.y.rounded(),
                occlusionRatio: best.occ,
                rejectionReason: nil
            )
        }
        return DepthMattePlacementDecision(
            shouldPlaceBehindForeground: false,
            titleY: nil,
            occlusionRatio: lastMeasuredOcc,
            rejectionReason: sawOver22 ? "occlusion_over_22pct" : "occlusion_under_4pct"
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

    /// Emits a clean rectangular photo print (zero rounded corners!) with automatic Smart Tight-Crop on cluttered borders.
    static func makePrintPhotoNode(
        frame: SemanticFrame,
        id: String,
        rect: CGRect,
        isHero: Bool,
        ctx: LayoutBuildContext,
        shadow: ArtboardShadow? = nil,
        allowSmartTightCrop: Bool = true
    ) -> ArtboardPhotoNode {
        let tight: (zoom: Double?, focus: ArtboardFocusPoint?) = allowSmartTightCrop
            ? computeSmartTightCrop(
                frame: frame,
                asset: ctx.assets[frame.assetToken],
                slotRect: rect,
                edgeClutterScore: ctx.edgeClutter(for: frame.assetToken)
            )
            : (nil, nil)
        return ArtboardPhotoNode(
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
            let heroRect: CGRect = isLandscape
                ? CGRect(x: 0, y: 0, width: canvasWidth, height: min(1240.0, max(960.0, (canvasWidth / max(1.15, hero.aspectRatio)) * 1.32)).rounded())
                : CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)

            let basePhoto = makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)
            nodes.append(.photo(basePhoto))

            if let title = ctx.activeTitle {
                let titleId = "poster::title"
                let titleX: Double = 56
                let titleW: Double = canvasWidth - 112
                let giantSize = giantCoverFontSize(for: title, availableWidth: titleW)
                let titleH = (giantSize * 1.16).rounded()

                // Strict Deliverable 1 Depth Matte Gate (upper <= 0.42*photoH, fontSize >= 100, alpha occlusion 4%-22%)
                let matteDecision = ctx.heroMatte.isAvailable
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
                } else if heroRect.height >= 1520 {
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

            let overPhoto = (heroRect.height >= 1520)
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
        buildAspectMatchedEditorialLayout(
            ctx: ctx,
            outerMargin: 52,
            bleedHero: false,
            headerAtTop: true,
            gap: 20,
            footerText: nil,
            allowDepthMatte: true
        )
    }

    // ② 「小票单」 (Clean warm dining editorial sheet — ZERO barcode, ZERO star stamp, ZERO 255px white pit, ZERO jargon!)
    private static func buildDiningReceiptNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        if ctx.frames.count == 1 {
            return buildSinglePhotoHeroShowcase(ctx: ctx, preferGalleryWall: false)
        }
        let timeFooter: String? = {
            let verifiedTimes = ctx.frames.compactMap { f -> Date? in
                guard let m = ctx.snapshot.frameLocalMetadata[f.assetToken], m.hasReliableCaptureTime, let ts = m.capturedTimestamp else { return nil }
                return Date(timeIntervalSince1970: ts)
            }.sorted()
            if let first = verifiedTimes.first, let last = verifiedTimes.last, verifiedTimes.count >= 2, last.timeIntervalSince(first) >= 60 {
                return "\(formatAuthenticTime(first)) — \(formatAuthenticTime(last))"
            }
            return verifiedTimes.first.map(formatAuthenticDateTime)
        }()

        // Crisp elevated warm editorial slip with zero cheap decor
        let built = buildAspectMatchedEditorialLayout(
            ctx: ctx,
            outerMargin: 64,
            bleedHero: false,
            headerAtTop: false,
            gap: 18,
            footerText: timeFooter,
            allowDepthMatte: true
        )
        let cardBackdrop = ArtboardNode.rect(ArtboardRectNode(
            id: "dining::clean_slip",
            role: .decor,
            x: 34,
            y: 34,
            w: canvasWidth - 68,
            h: canvasHeight - 68,
            r: 0,
            fill: "card",
            shadow: ArtboardShadow(dx: 0, dy: 12, blur: 28, color: "#000000", opacity: ctx.paletteSpec.isDark ? 0.34 : 0.08)
        ))
        return BuiltLayout(
            nodes: [cardBackdrop] + built.nodes,
            photoMap: built.photoMap,
            textMap: built.textMap
        )
    }

    // ③ 「萌宠记」 (High-dominance clean pet editorial — ZERO binder rings, ZERO paw icons, ZERO dashed lines, ZERO 04P!)
    private static func buildPetJournalNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        buildAspectMatchedEditorialLayout(
            ctx: ctx,
            outerMargin: 52,
            bleedHero: ctx.frames.count <= 3 && ctx.heroMatte.isAvailable,
            headerAtTop: !ctx.heroMatte.isAvailable,
            gap: 20,
            footerText: nil,
            allowDepthMatte: true
        )
    }

    // ④ 「打卡券」 (Clean editorial outing sheet — ZERO #01 tags, ZERO FIELD PASS, ZERO STOPS, ZERO star stamp!)
    private static func buildOutingTicketNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        let timeSpan: String? = {
            let verifiedTimes = ctx.frames.compactMap { f -> Date? in
                guard let m = ctx.snapshot.frameLocalMetadata[f.assetToken], m.hasReliableCaptureTime, let ts = m.capturedTimestamp else { return nil }
                return Date(timeIntervalSince1970: ts)
            }.sorted()
            if let first = verifiedTimes.first, let last = verifiedTimes.last, verifiedTimes.count >= 2, last.timeIntervalSince(first) >= 60 {
                return "\(formatAuthenticTime(first)) — \(formatAuthenticTime(last))"
            }
            return nil
        }()
        return buildAspectMatchedEditorialLayout(
            ctx: ctx,
            outerMargin: 56,
            bleedHero: false,
            headerAtTop: true,
            gap: 20,
            footerText: timeSpan,
            allowDepthMatte: true
        )
    }

    // ⑤ 「从头看」 (Chronological aspect-preserving storyboard with strong hero pause)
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

    // ⑥ 范式 B · 美术馆白墙（Gallery Silence）：纯白/极浅灰墙面、对称或非对称大呼吸留白、克制 12pt 单行展签
    static func buildMagazinePageNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        if ctx.frames.count == 1 {
            return buildSinglePhotoHeroShowcase(ctx: ctx, preferGalleryWall: true)
        }
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let hero = ctx.heroFrame
        let others = Array(ctx.frames.filter { $0.assetToken != hero.assetToken }.prefix(3))
        let wallMargin: Double = 88
        let innerW = canvasWidth - wallMargin * 2
        let galleryShadow = ArtboardShadow(dx: 0, dy: 8, blur: 24, color: "#000000", opacity: ctx.paletteSpec.isDark ? 0.34 : 0.07)

        if others.count == 1 {
            // Two-photo quiet museum wall: staggered asymmetric exhibit with deliberate architectural white space
            let sub = others[0]
            let heroW: Double = hero.aspectRatio >= 1.10 ? 740 : 560
            let heroH = max(440.0, min(720.0, (heroW / max(0.62, min(1.75, hero.aspectRatio))).rounded()))
            let heroRect = CGRect(x: wallMargin, y: 156, width: heroW, height: heroH)
            let heroId = "photo::\(hero.assetToken)"
            photoMap[heroId] = hero.assetToken
            nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx, shadow: galleryShadow)))

            let subMaxW = innerW - 140
            let subW: Double = min(subMaxW, sub.aspectRatio >= 1.10 ? 640 : 480)
            let subH = max(360.0, min(1410.0 - heroRect.maxY - 64.0, (subW / max(0.62, min(1.75, sub.aspectRatio))).rounded()))
            let subRect = CGRect(x: canvasWidth - wallMargin - subW, y: max(heroRect.maxY + 56, 1410.0 - subH), width: subW, height: subH)
            let sid = "photo::\(sub.assetToken)"
            photoMap[sid] = sub.assetToken
            nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: subRect, isHero: false, ctx: ctx, shadow: galleryShadow)))

            // Quiet museum plate title in the clean open gallery pocket (bottom-left beside lower photo or upper-right)
            if let title = ctx.activeTitle {
                let tid = "poster::title"
                let leftPocketW = subRect.minX - wallMargin - 36
                if leftPocketW >= 240 {
                    nodes.append(.text(ArtboardTextNode(
                        id: tid, role: .headline, x: wallMargin, y: subRect.maxY - 96,
                        w: leftPocketW, h: 52, text: title, style: "galleryTitle", size: 36,
                        align: .start, vAlign: .bottom, maxLines: 1, minScale: 0.65
                    )))
                } else {
                    nodes.append(.text(ArtboardTextNode(
                        id: tid, role: .headline, x: wallMargin, y: 66,
                        w: innerW - 200, h: 52, text: title, style: "galleryTitle", size: 36,
                        align: .start, vAlign: .middle, maxLines: 1, minScale: 0.65
                    )))
                }
                textMap[tid] = .posterTitle
            }
            if let date = ctx.authenticDate {
                nodes.append(.text(ArtboardTextNode(
                    id: "gallery::date_micro", role: .label, x: canvasWidth - wallMargin - 200, y: 1510,
                    w: 200, h: 26, text: formatAuthenticDate(date), style: "micro11", size: 12, align: .end, maxLines: 1
                )))
            }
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
            // 3–4 photos: quiet architectural museum spread with generous 88px white wall surround & restrained 12pt plate line
            let heroW = (hero.aspectRatio >= 1.10) ? innerW : min(innerW * 0.72, 740.0).rounded()
            let heroH = max(500.0, min(720.0, (heroW / max(0.65, min(1.80, hero.aspectRatio))).rounded()))
            let heroX = ((canvasWidth - heroW) * 0.5).rounded()
            let heroRect = CGRect(x: heroX, y: 146, width: heroW, height: heroH)
            let heroId = "photo::\(hero.assetToken)"
            photoMap[heroId] = hero.assetToken
            nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx, shadow: galleryShadow)))

            let gap: Double = 28
            let (rowRects, rawH) = computeProportionalRow(
                frames: others, x: wallMargin, totalWidth: innerW, gap: gap, minHeight: 200, maxHeight: 330
            )
            let rowY = heroRect.maxY + 56
            let finalH = min(rawH, max(190.0, 1360.0 - rowY)).rounded()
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
                    w: heroRect.width, h: 34, text: hNote, style: "caption", size: 18, maxLines: 1, minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: hero.assetToken)
            }
            if let title = ctx.activeTitle {
                let tid = "poster::title"
                nodes.append(.text(ArtboardTextNode(
                    id: tid, role: .headline, x: wallMargin, y: 1446,
                    w: innerW - 220, h: 48, text: title, style: "galleryTitle", size: 34,
                    align: .start, vAlign: .middle, maxLines: 1, minScale: 0.65
                )))
                textMap[tid] = .posterTitle
            }
            if let date = ctx.authenticDate {
                nodes.append(.text(ArtboardTextNode(
                    id: "gallery::date_micro", role: .label, x: canvasWidth - wallMargin - 210, y: 1458,
                    w: 210, h: 26, text: formatAuthenticDate(date), style: "micro11", size: 12,
                    align: .end, vAlign: .middle, maxLines: 1
                )))
            }
        }

        if let foot = ctx.userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid, role: .caption, x: wallMargin, y: 1516, w: 620, h: 30,
                text: foot, style: "micro", size: 13, align: .start, maxLines: 1
            )))
            textMap[fid] = .footNote
        }
        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // ⑦ 范式 A · 封面一击（Cover Kill）：满幅出血主视觉 + 120–168pt 极端字阶巨字 vs 11pt 微注 + 严格头顶 4–22% 景深穿字
    static func buildCoverBleedNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        if ctx.frames.count == 1 {
            return buildSinglePhotoHeroShowcase(ctx: ctx, preferGalleryWall: false)
        }
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let hero = ctx.heroFrame
        let others = Array(ctx.frames.filter { $0.assetToken != hero.assetToken }.prefix(3))
        let heroId = "photo::\(hero.assetToken)"
        photoMap[heroId] = hero.assetToken

        // Full-bleed edge-to-edge Hero dominating top 68%–76% of the magazine cover (x=0, y=0, w=1200)
        // For narrow portrait hero + 1 portrait companion, bleed Hero flush left+top+bottom at 64% width!
        let heroOrigW = Double(ctx.assets[hero.assetToken]?.cgOriginalPixelSize.width ?? 1600)
        let isPortraitCover = hero.aspectRatio <= 0.88 && others.count == 1 && others[0].aspectRatio <= 1.15 && heroOrigW >= 800

        if isPortraitCover, let sub = others.first {
            // Vertical Cover Bleed: Hero bleeds full left & top (0, 0, 748, 1260), companion tucked cleanly on right,
            // giant 120–148pt masthead either in verified upper headroom behind head OR foreground-safe with soft scrim!
            let heroW: Double = min(756.0, max(620.0, (heroOrigW * 1.30).rounded()))
            let heroH = min(1320.0, max(980.0, (heroW / max(0.54, hero.aspectRatio) * 1.24).rounded()))
            let heroRect = CGRect(x: 0, y: 0, width: heroW, height: heroH)
            let heroPhoto = makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)
            nodes.append(.photo(heroPhoto))

            // Companion on right column aligned flush right with crisp editorial air above it
            let subX = heroRect.maxX + 24
            let subW = canvasWidth - subX - 36
            let subH = min(720.0, max(320.0, (subW / max(0.55, sub.aspectRatio) * 1.16).rounded()))
            let subRect = CGRect(x: subX, y: max(280.0, heroRect.maxY - subH), width: subW, height: subH)
            let sid = "photo::\(sub.assetToken)"
            photoMap[sid] = sub.assetToken
            nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: subRect, isHero: false, ctx: ctx)))

            if let title = ctx.activeTitle {
                let tid = "poster::title"
                let giantSize = min(132.0, giantCoverFontSize(for: title, availableWidth: heroRect.width - 72))
                let titleH = (giantSize * 1.16).rounded()
                let matteDec = ctx.heroMatte.isAvailable
                    ? evaluateDepthMattePlacement(
                        heroRect: heroRect,
                        titleX: 36,
                        titleWidth: heroRect.width - 72,
                        titleText: title,
                        fontSize: giantSize,
                        titleHeight: titleH,
                        align: .center,
                        heroFrame: hero,
                        asset: ctx.assets[hero.assetToken],
                        matteMask: ctx.heroMatte.mask
                    )
                    : DepthMattePlacementDecision(shouldPlaceBehindForeground: false, titleY: nil, occlusionRatio: 0, rejectionReason: "unavailable")

                if matteDec.shouldPlaceBehindForeground, let ty = matteDec.titleY {
                    nodes.append(.rect(ArtboardRectNode(
                        id: "cover::top_scrim", role: .decor, x: 0, y: 0, w: heroRect.width,
                        h: min(heroRect.height * 0.44, ty + titleH + 100), fill: "topScrim"
                    )))
                    nodes.append(.text(ArtboardTextNode(
                        id: tid, role: .headline, x: 36, y: ty, w: heroRect.width - 72, h: titleH,
                        text: title, style: "giant", fill: "#FAF7F2", size: giantSize,
                        align: .center, vAlign: .middle, maxLines: 1, minScale: 0.56
                    )))
                    nodes.append(.photo(ArtboardPhotoNode(
                        id: "hero::matte_fg", role: .detail,
                        x: heroRect.minX, y: heroRect.minY, w: heroRect.width, h: heroRect.height,
                        asset: hero.assetToken, mask: ArtboardPhotoMask(shape: .rect),
                        cropIntent: ctx.hasFaces(hero.assetToken) ? .keepAllFaces : .salientCenter,
                        focus: heroPhoto.focus, zoom: heroPhoto.zoom,
                        grade: ctx.grade(for: hero.assetToken), matte: ctx.heroMatte.mode
                    )))
                } else {
                    // Clean foreground-safe giant masthead in open lower editorial band (NEVER behind pants/legs!)
                    let bandY = min(1390.0, heroRect.maxY + 34.0)
                    let fullSize = min(132.0, giantCoverFontSize(for: title, availableWidth: canvasWidth - 112))
                    nodes.append(.text(ArtboardTextNode(
                        id: tid, role: .headline, x: 52, y: bandY, w: canvasWidth - 104, h: 136,
                        text: title, style: "giant", size: fullSize,
                        align: .start, vAlign: .middle, maxLines: 1, minScale: 0.56
                    )))
                }
                textMap[tid] = .posterTitle
            }

            if let hNote = ctx.notesByToken[hero.assetToken] {
                let nid = "note::\(hero.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption, x: subX, y: 120, w: subW, h: 72,
                    text: hNote, style: "note", align: .start, vAlign: .top, maxLines: 2, minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: hero.assetToken)
            }
            if let sNote = ctx.notesByToken[sub.assetToken] {
                let nid = "note::\(sub.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption, x: subRect.minX, y: subRect.maxY + 10,
                    w: subRect.width, h: 36, text: sNote, style: "caption", maxLines: 1, minScale: 0.70
                )))
                textMap[nid] = .photoNote(assetToken: sub.assetToken)
            }
            if let date = ctx.authenticDate {
                nodes.append(.text(ArtboardTextNode(
                    id: "cover::date_micro", role: .label, x: canvasWidth - 340, y: 52,
                    w: 304, h: 26, text: formatAuthenticDate(date), style: "micro11", align: .end, maxLines: 1
                )))
            }
            if let foot = ctx.userFootNote {
                let fid = "poster::footnote"
                nodes.append(.text(ArtboardTextNode(
                    id: fid, role: .caption, x: 52, y: 1536, w: 720, h: 30,
                    text: foot, style: "caption", align: .start, maxLines: 1
                )))
                textMap[fid] = .footNote
            }
            return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
        }

        // Standard Multi-Photo Cover Kill: Full-Bleed Top Hero (x=0, y=0, w=1200) + Giant 120–152pt Masthead ON Hero + Sleek Bottom Dock
        let dockGap: Double = 14
        let dockMargin: Double = 36
        let dockW = canvasWidth - dockMargin * 2
        let (dockRects, rawDockH) = computeProportionalRow(
            frames: others, x: dockMargin, totalWidth: dockW, gap: dockGap, minHeight: 220, maxHeight: 340
        )
        let hasSubNote = others.contains { ctx.notesByToken[$0.assetToken] != nil }
        let dockH = rawDockH
        let bottomReserve: Double = (hasSubNote ? 42.0 : 0.0) + 56.0
        let maxHeroH = 1600.0 - dockH - bottomReserve - 24.0
        let idealHeroH = canvasWidth / max(0.68, min(1.70, hero.aspectRatio))
        let heroH = max(780.0, min(maxHeroH, max(idealHeroH * 0.76, min(maxHeroH, idealHeroH * 1.28)))).rounded()
        let heroRect = CGRect(x: 0, y: 0, width: canvasWidth, height: heroH)
        let heroPhoto = makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)
        nodes.append(.photo(heroPhoto))

        if let title = ctx.activeTitle {
            let tid = "poster::title"
            let titleW = canvasWidth - 112
            let giantSize = min(148.0, giantCoverFontSize(for: title, availableWidth: titleW))
            let titleH = (giantSize * 1.15).rounded()
            let matteDec = ctx.heroMatte.isAvailable
                ? evaluateDepthMattePlacement(
                    heroRect: heroRect,
                    titleX: 56,
                    titleWidth: titleW,
                    titleText: title,
                    fontSize: giantSize,
                    titleHeight: titleH,
                    align: .center,
                    heroFrame: hero,
                    asset: ctx.assets[hero.assetToken],
                    matteMask: ctx.heroMatte.mask
                )
                : DepthMattePlacementDecision(shouldPlaceBehindForeground: false, titleY: nil, occlusionRatio: 0, rejectionReason: "unavailable")

            if matteDec.shouldPlaceBehindForeground, let ty = matteDec.titleY {
                nodes.append(.rect(ArtboardRectNode(
                    id: "cover::top_scrim", role: .decor, x: 0, y: 0, w: canvasWidth,
                    h: min(heroRect.height * 0.46, ty + titleH + 110), fill: "topScrim"
                )))
                nodes.append(.text(ArtboardTextNode(
                    id: tid, role: .headline, x: 56, y: ty, w: titleW, h: titleH,
                    text: title, style: "giant", fill: "#FAF7F2", size: giantSize,
                    align: .center, vAlign: .middle, maxLines: 1, minScale: 0.56
                )))
                nodes.append(.photo(ArtboardPhotoNode(
                    id: "hero::matte_fg", role: .detail,
                    x: heroRect.minX, y: heroRect.minY, w: heroRect.width, h: heroRect.height,
                    asset: hero.assetToken, mask: ArtboardPhotoMask(shape: .rect),
                    cropIntent: ctx.hasFaces(hero.assetToken) ? .keepAllFaces : .salientCenter,
                    focus: heroPhoto.focus, zoom: heroPhoto.zoom,
                    grade: ctx.grade(for: hero.assetToken), matte: ctx.heroMatte.mode
                )))
            } else {
                // Foreground-safe giant title on bottom edge of full-bleed Hero with soft gradient scrim
                let scrimH = min(380.0, heroRect.height * 0.42)
                nodes.append(.rect(ArtboardRectNode(
                    id: "cover::hero_scrim", role: .decor, x: 0, y: heroRect.maxY - scrimH,
                    w: canvasWidth, h: scrimH, fill: "bottomScrim"
                )))
                nodes.append(.text(ArtboardTextNode(
                    id: tid, role: .headline, x: 52, y: heroRect.maxY - titleH - 22,
                    w: titleW, h: titleH, text: title, style: "giant", fill: "#FAF7F2",
                    size: giantSize, align: .start, vAlign: .bottom, maxLines: 1, minScale: 0.56
                )))
            }
            textMap[tid] = .posterTitle
        }

        let dockY = heroRect.maxY + 20
        for (idx, sub) in others.enumerated() where idx < dockRects.count {
            let r0 = dockRects[idx]
            let sRect = CGRect(x: r0.minX, y: dockY, width: r0.width, height: dockH)
            let sid = "photo::\(sub.assetToken)"
            photoMap[sid] = sub.assetToken
            nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx)))
            if let sNote = ctx.notesByToken[sub.assetToken] {
                let nid = "note::\(sub.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption, x: sRect.minX, y: sRect.maxY + 6,
                    w: sRect.width, h: 34, text: sNote, style: "caption", size: 17, maxLines: 1, minScale: 0.70
                )))
                textMap[nid] = .photoNote(assetToken: sub.assetToken)
            }
        }
        if let hNote = ctx.notesByToken[hero.assetToken] {
            let nid = "note::\(hero.assetToken)"
            nodes.append(.text(ArtboardTextNode(
                id: nid, role: .caption, x: dockMargin, y: 1516, w: 720, h: 36,
                text: hNote, style: "note", maxLines: 1, minScale: 0.72
            )))
            textMap[nid] = .photoNote(assetToken: hero.assetToken)
        }
        if let foot = ctx.userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid, role: .caption, x: dockMargin, y: 1548, w: 680, h: 30,
                text: foot, style: "caption", align: .start, maxLines: 1
            )))
            textMap[fid] = .footNote
        }
        if let date = ctx.authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "cover::date_micro", role: .label, x: canvasWidth - dockMargin - 280, y: 1548,
                w: 280, h: 28, text: formatAuthenticDate(date), style: "micro11", align: .end, maxLines: 1
            )))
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

    // ⑧ 范式 C · 色场对撞（Color Field）：34%–38% 精炼主图纯色块 + 高饱满直角出血照片 + 120–156pt 高对比巨幅横/竖排大字
    static func buildColorFieldNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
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
        // Use Left Vertical Color Field when Hero is portrait AND resolution/companions fit cleanly without squeezing wide multi-face companions
        let useVerticalSplit = (hero.aspectRatio < 0.96 && !hasLowResHero && (others.count <= 1 || (others.count == 2 && othersAvgAR <= 1.15)))

        if useVerticalSplit {
            // Left Vertical Color Field (~38% of canvas!) + Sharp Edge-Bleed Photo(s) flush to Right Edge!
            let fieldW: Double = (others.isEmpty) ? 464.0 : 456.0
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

            // Giant high-contrast title on the Color Field (Vertical-RL 120–156pt for clean CJK <= 6 chars, crisp horizontal otherwise!)
            if let title = ctx.activeTitle {
                let tid = "poster::title"
                let compactCJK = title.replacingOccurrences(of: " ", with: "")
                let isPureShortCJK = compactCJK.range(of: #"^[\u4e00-\u9fff。·日]{2,6}$"#, options: .regularExpression) != nil
                    && compactCJK.range(of: #"[\u4e00-\u9fff]"#, options: .regularExpression) != nil
                if isPureShortCJK {
                    let vLen = compactCJK.count
                    let vSize: Double = vLen <= 2 ? 156 : (vLen <= 3 ? 148 : (vLen <= 4 ? 132 : 120))
                    nodes.append(.text(ArtboardTextNode(
                        id: tid,
                        role: .headline,
                        x: 56,
                        y: 120,
                        w: fieldW - 112,
                        h: 1180,
                        text: compactCJK,
                        style: "giant",
                        fill: "colorFieldInk",
                        size: vSize,
                        letterSpacing: 10.0,
                        lineHeight: 1.14,
                        align: .center,
                        vAlign: .top,
                        writingMode: .verticalRL,
                        minScale: 0.62
                    )))
                } else {
                    let hSize = min(124.0, max(58.0, (fieldW - 84.0) / max(2.0, Double(title.count) * 0.84))).rounded()
                    nodes.append(.text(ArtboardTextNode(
                        id: tid,
                        role: .headline,
                        x: 42,
                        y: 520,
                        w: fieldW - 84,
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

            if let date = ctx.authenticDate {
                nodes.append(.text(ArtboardTextNode(
                    id: "colorfield::date_micro",
                    role: .label,
                    x: 52,
                    y: 1510,
                    w: fieldW - 104,
                    h: 28,
                    text: formatAuthenticDate(date),
                    style: "micro11",
                    fill: "colorFieldMuted",
                    align: .start,
                    maxLines: 1
                )))
            }
            if let foot = ctx.userFootNote {
                let fid = "poster::footnote"
                nodes.append(.text(ArtboardTextNode(
                    id: fid, role: .caption, x: 52, y: 1464, w: fieldW - 104, h: 36,
                    text: foot, style: "caption", fill: "colorFieldMuted", align: .start, maxLines: 1
                )))
                textMap[fid] = .footNote
            }

            // Right half: sharp-cornered bleed flush to right edge (x = fieldW ... 1200)
            let rightX = fieldW
            let rightW = canvasWidth - rightX
            if others.isEmpty {
                // Single portrait hero bleeding flush right, top/bottom subtle color extension keeps aspect crop < 20%
                let photoH = min(canvasHeight, max(920.0, (rightW / max(0.54, hero.aspectRatio) * 1.18).rounded()))
                let photoY = ((canvasHeight - photoH) * 0.5).rounded()
                let heroRect = CGRect(x: rightX, y: photoY, width: rightW, height: photoH)
                nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)))
                if let hNote = ctx.notesByToken[hero.assetToken] {
                    let nid = "note::\(hero.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: 52, y: 1380, w: fieldW - 104, h: 64,
                        text: hNote, style: "note", fill: "colorFieldInk", maxLines: 2, minScale: 0.72
                    )))
                    textMap[nid] = .photoNote(assetToken: hero.assetToken)
                }
            } else if others.count == 1, let sub = others.first {
                // Two stacked right-edge bleed plates filling full height cleanly (zero bottom-right white notch!)
                let gap: Double = 12
                let idealHeroH = min(980.0, max(760.0, (rightW / max(0.56, hero.aspectRatio)).rounded()))
                let heroRect = CGRect(x: rightX, y: 0, width: rightW, height: idealHeroH)
                let subH = max(440.0, canvasHeight - heroRect.maxY - gap)
                let subRect = CGRect(x: rightX, y: heroRect.maxY + gap, width: rightW, height: subH)
                nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)))
                let sid = "photo::\(sub.assetToken)"
                photoMap[sid] = sub.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: subRect, isHero: false, ctx: ctx)))
                if let hNote = ctx.notesByToken[hero.assetToken] {
                    let nid = "note::\(hero.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: 52, y: 1340, w: fieldW - 104, h: 48,
                        text: hNote, style: "note", fill: "colorFieldInk", maxLines: 2, minScale: 0.72
                    )))
                    textMap[nid] = .photoNote(assetToken: hero.assetToken)
                }
                if let sNote = ctx.notesByToken[sub.assetToken] {
                    let nid = "note::\(sub.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: 52, y: 1404, w: fieldW - 104, h: 44,
                        text: sNote, style: "caption", fill: "colorFieldMuted", maxLines: 1, minScale: 0.72
                    )))
                    textMap[nid] = .photoNote(assetToken: sub.assetToken)
                }
            } else {
                // Hero top-right + 2 companions side-by-side below flush right-and-bottom (zero white gap!)
                let gap: Double = 12
                let (rowRects, rawH) = computeProportionalRow(
                    frames: others, x: rightX, totalWidth: rightW, gap: gap, minHeight: 320, maxHeight: 490
                )
                let finalH = min(490.0, max(340.0, rawH)).rounded()
                let heroH = canvasHeight - finalH - gap
                let heroRect = CGRect(x: rightX, y: 0, width: rightW, height: heroH)
                nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)))
                let rowY = heroRect.maxY + gap
                for (idx, sub) in others.enumerated() where idx < rowRects.count {
                    let r0 = rowRects[idx]
                    let sRect = CGRect(x: r0.minX, y: rowY, width: r0.width, height: finalH)
                    let sid = "photo::\(sub.assetToken)"
                    photoMap[sid] = sub.assetToken
                    nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx)))
                    if let sNote = ctx.notesByToken[sub.assetToken] {
                        let nid = "note::\(sub.assetToken)"
                        nodes.append(.text(ArtboardTextNode(
                            id: nid, role: .caption, x: 52, y: 1360 + Double(idx) * 44,
                            w: fieldW - 104, h: 36, text: sNote, style: "caption", fill: "colorFieldMuted", maxLines: 1, minScale: 0.70
                        )))
                        textMap[nid] = .photoNote(assetToken: sub.assetToken)
                    }
                }
                if let hNote = ctx.notesByToken[hero.assetToken] {
                    let nid = "note::\(hero.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: 52, y: 1300, w: fieldW - 104, h: 44,
                        text: hNote, style: "note", fill: "colorFieldInk", maxLines: 1, minScale: 0.72
                    )))
                    textMap[nid] = .photoNote(assetToken: hero.assetToken)
                }
            }
            return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
        }

        // Horizontal Color Field Split: Top 34.5%–37% bold pure Color Field + Bottom 63%–65.5% full-bleed sharp photos!
        let fieldH: Double = others.isEmpty ? 592.0 : (others.count == 1 ? 568.0 : 552.0)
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

        if let date = ctx.authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "colorfield::date_micro",
                role: .label,
                x: 64,
                y: 54,
                w: 320,
                h: 28,
                text: formatAuthenticDate(date),
                style: "micro11",
                fill: "colorFieldMuted",
                align: .start,
                maxLines: 1
            )))
        }

        if let title = ctx.activeTitle {
            let tid = "poster::title"
            let titleW = canvasWidth - 128
            let giantSize = colorFieldTitleFontSize(for: title, availableWidth: titleW)
            let titleH = (giantSize * 1.18).rounded()
            nodes.append(.text(ArtboardTextNode(
                id: tid,
                role: .headline,
                x: 64,
                y: max(112.0, fieldH - titleH - 42),
                w: titleW,
                h: titleH,
                text: title,
                style: "giant",
                fill: "colorFieldInk",
                size: giantSize,
                align: .start,
                vAlign: .bottom,
                maxLines: 1,
                minScale: 0.56
            )))
            textMap[tid] = .posterTitle
        }

        if let foot = ctx.userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid, role: .caption, x: canvasWidth - 520, y: 62, w: 456, h: 32,
                text: foot, style: "caption", fill: "colorFieldMuted", align: .end, maxLines: 1
            )))
            textMap[fid] = .footNote
        }

        // Bottom half: sharp edge-to-edge full-bleed photo composition (`y: fieldH ... 1600`)
        let bottomH = canvasHeight - fieldH
        if others.isEmpty {
            let heroRect = CGRect(x: 0, y: fieldH, width: canvasWidth, height: bottomH)
            nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)))
        } else if others.count == 1, let sub = others.first {
            // Side-by-side edge-to-edge proportional bleed on bottom half!
            let gap: Double = 10
            let pair = [hero, sub]
            let (pairRects, _) = computeProportionalRow(
                frames: pair, x: 0, totalWidth: canvasWidth, gap: gap, minHeight: bottomH, maxHeight: bottomH
            )
            let hRect = CGRect(x: pairRects[0].minX, y: fieldH, width: pairRects[0].width, height: bottomH)
            let sRect = CGRect(x: pairRects[1].minX, y: fieldH, width: pairRects[1].width, height: bottomH)
            nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: hRect, isHero: true, ctx: ctx)))
            let sid = "photo::\(sub.assetToken)"
            photoMap[sid] = sub.assetToken
            nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx)))
        } else if hero.aspectRatio < 0.95 && others.count == 2 {
            // Portrait Hero (including low-res WeChat portraits!) + 2 Landscape Companions:
            // Place Portrait Hero at true natural aspect on bottom-left + 2 stacked landscape plates on bottom-right!
            let gap: Double = 10
            let maxSafeHeroW = min(620.0, max(440.0, (heroOrigW * 1.32).rounded()))
            let idealHeroW = (bottomH * max(0.58, hero.aspectRatio) * 1.14).rounded()
            let heroW = min(maxSafeHeroW, max(420.0, idealHeroW)).rounded()
            let heroRect = CGRect(x: 0, y: fieldH, width: heroW, height: bottomH)
            nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)))

            let rightX = heroRect.maxX + gap
            let rightW = canvasWidth - rightX
            let eachH = ((bottomH - gap) * 0.5).rounded()
            for (idx, sub) in others.enumerated() {
                let sy = fieldH + Double(idx) * (eachH + gap)
                let sh = (idx == others.count - 1) ? (canvasHeight - sy) : eachH
                let sRect = CGRect(x: rightX, y: sy, width: rightW, height: sh)
                let sid = "photo::\(sub.assetToken)"
                photoMap[sid] = sub.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx)))
            }
        } else {
            // Hero bleeds full-width directly beneath Color Field + sleek edge-to-edge companion strip flush to bottom!
            let gap: Double = 10
            let (rowRects, rawSubH) = computeProportionalRow(
                frames: others, x: 0, totalWidth: canvasWidth, gap: gap, minHeight: 240, maxHeight: 330
            )
            let subH = min(330.0, max(240.0, rawSubH)).rounded()
            let heroH = bottomH - subH - gap
            let heroRect = CGRect(x: 0, y: fieldH, width: canvasWidth, height: heroH)
            nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)))
            let rowY = heroRect.maxY + gap
            for (idx, sub) in others.enumerated() where idx < rowRects.count {
                let r0 = rowRects[idx]
                let sRect = CGRect(x: r0.minX, y: rowY, width: r0.width, height: subH)
                let sid = "photo::\(sub.assetToken)"
                photoMap[sid] = sub.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: sub, id: sid, rect: sRect, isHero: false, ctx: ctx)))
            }
        }

        // Photo-bound notes cleanly tucked in the Color Field top-right band so they never clutter full-bleed photos!
        var noteSlotIdx = 0
        for f in ctx.frames {
            if let note = ctx.notesByToken[f.assetToken] {
                let nid = "note::\(f.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid,
                    role: .caption,
                    x: 64,
                    y: 124 + Double(noteSlotIdx) * 44,
                    w: canvasWidth - 128,
                    h: 38,
                    text: note,
                    style: "note",
                    fill: "colorFieldInk",
                    align: .start,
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

    // ⑩ 范式 E · 电影分镜（Cinema Sequence）：纯黑/深炭影院底 + 2.39:1 宽银幕竖向叠放 + 电影光晕颗粒 + 克制白字幕
    static func buildCinemaSequenceNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let ordered = [ctx.heroFrame] + ctx.frames.filter { $0.assetToken != ctx.heroFrame.assetToken }
        let count = ordered.count
        let cinemaX: Double = 56
        let maxStripW: Double = canvasWidth - cinemaX * 2 // 1088px

        /// Computes cinema widescreen rect centered horizontally: true 2.39:1 for wide frames,
        /// and clean aspect-safe cinema pillarbox if a 4:3/portrait frame enters so cropLoss stays <= 34%!
        func cinemaFrameRect(for frame: SemanticFrame, y: Double, stripHeight: Double, maxWidth: Double) -> CGRect {
            let targetW = min(maxWidth, (stripHeight * 2.39).rounded())
            let stretchCap = (frame.aspectRatio < 0.95 && ctx.hasFaces(frame.assetToken)) ? 1.12 : (frame.aspectRatio < 0.95 ? 1.24 : 1.48)
            let maxSafeW = (stripHeight * max(0.62, frame.aspectRatio) * stretchCap).rounded()
            let w = max(280.0, min(targetW, maxSafeW)).rounded()
            let x = ((canvasWidth - w) * 0.5).rounded()
            return CGRect(x: x, y: y, width: w, height: stripHeight)
        }

        // Restrained cinema opening header
        if let title = ctx.activeTitle {
            let tid = "poster::title"
            nodes.append(.text(ArtboardTextNode(
                id: tid,
                role: .headline,
                x: cinemaX,
                y: count == 1 ? 300 : 42,
                w: (count == 1 || ctx.authenticDate == nil) ? maxStripW : maxStripW - 210,
                h: 72,
                text: title,
                style: "serifTitle",
                size: count == 1 ? 68 : 54,
                letterSpacing: 4.0,
                align: count == 1 ? .center : .start,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.58
            )))
            textMap[tid] = .posterTitle
        }
        if let date = ctx.authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "cinema::date_micro",
                role: .label,
                x: canvasWidth - cinemaX - 210,
                y: count == 1 ? 1518 : 66,
                w: 210,
                h: 26,
                text: formatAuthenticDate(date),
                style: "micro11",
                size: 12,
                align: .end,
                vAlign: .middle,
                maxLines: 1
            )))
        }

        let subtitleColor = ctx.paletteSpec.isDark ? "#F2EFE9" : "ink"

        switch count {
        case 1:
            let f = ordered[0]
            let stripH: Double = 456 // 1088 / 456 = 2.386:1!
            let rect = cinemaFrameRect(for: f, y: 530, stripHeight: stripH, maxWidth: maxStripW)
            let pid = "photo::\(f.assetToken)"
            photoMap[pid] = f.assetToken
            nodes.append(.photo(makePrintPhotoNode(frame: f, id: pid, rect: rect, isHero: true, ctx: ctx, allowSmartTightCrop: false)))
            if let note = ctx.notesByToken[f.assetToken] {
                let nid = "note::\(f.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid, role: .caption, x: cinemaX, y: rect.maxY + 26, w: maxStripW, h: 42,
                    text: note, style: "cinemaSub", fill: subtitleColor, align: .center, vAlign: .middle, maxLines: 1, minScale: 0.72
                )))
                textMap[nid] = .photoNote(assetToken: f.assetToken)
            }

        case 2:
            // Two dramatic 2.39:1 widescreen strips stacked vertically with generous cinema black letterbox!
            let stripH: Double = 456
            let ys: [Double] = [258, 846]
            for (idx, f) in ordered.enumerated() {
                let rect = cinemaFrameRect(for: f, y: ys[idx], stripHeight: stripH, maxWidth: maxStripW)
                let pid = "photo::\(f.assetToken)"
                photoMap[pid] = f.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: f, id: pid, rect: rect, isHero: idx == 0, ctx: ctx, allowSmartTightCrop: false)))
                if let note = ctx.notesByToken[f.assetToken] {
                    let nid = "note::\(f.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: cinemaX, y: rect.maxY + 18, w: maxStripW, h: 40,
                        text: note, style: "cinemaSub", fill: subtitleColor, align: .center, vAlign: .middle, maxLines: 1, minScale: 0.72
                    )))
                    textMap[nid] = .photoNote(assetToken: f.assetToken)
                }
            }

        case 3:
            // Three precision-stacked 2.39:1 widescreen strips with clean cinema subtitle tracks between frames!
            let stripH: Double = 414 // 990 / 414 = 2.391:1!
            let gap: Double = 54
            let startY: Double = 148
            for (idx, f) in ordered.enumerated() {
                let y = startY + Double(idx) * (stripH + gap)
                let rect = cinemaFrameRect(for: f, y: y, stripHeight: stripH, maxWidth: 992)
                let pid = "photo::\(f.assetToken)"
                photoMap[pid] = f.assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: f, id: pid, rect: rect, isHero: idx == 0, ctx: ctx, allowSmartTightCrop: false)))
                if let note = ctx.notesByToken[f.assetToken] {
                    let nid = "note::\(f.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: cinemaX, y: rect.maxY + 10, w: maxStripW, h: 36,
                        text: note, style: "cinemaSub", fill: subtitleColor, size: 20, align: .center, vAlign: .middle, maxLines: 1, minScale: 0.70
                    )))
                    textMap[nid] = .photoNote(assetToken: f.assetToken)
                }
            }

        default:
            // 4-frame Cinema Sequence:
            // If Hero is vertical portrait (e.g. concert stage portrait), place Hero tall on left + 2 widescreen stills on right + 2.39:1 bottom finale;
            // Otherwise classic Top 2.39:1 Hero + Middle Proportional Split-Screen + Bottom 2.39:1 Finale!
            let stripW: Double = 1040
            let startX = ((canvasWidth - stripW) * 0.5).rounded()
            if ordered[0].aspectRatio < 0.92 {
                let topY: Double = 142
                let upperH: Double = 832
                let heroW = min(560.0, max(440.0, (upperH * max(0.56, ordered[0].aspectRatio) * 1.12).rounded()))
                let heroRect = CGRect(x: startX, y: topY, width: heroW, height: upperH)
                let hId = "photo::\(ordered[0].assetToken)"
                photoMap[hId] = ordered[0].assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: ordered[0], id: hId, rect: heroRect, isHero: true, ctx: ctx, allowSmartTightCrop: false)))

                let rightX = heroRect.maxX + 20
                let rightW = (startX + stripW) - rightX
                let rightGap: Double = 24
                let eachH = ((upperH - rightGap) * 0.5).rounded()
                for (rIdx, rf) in [ordered[1], ordered[2]].enumerated() {
                    let ry = topY + Double(rIdx) * (eachH + rightGap)
                    let clampedH = min(eachH, max(240.0, (rightW / max(0.60, rf.aspectRatio) * 1.38).rounded()))
                    let rRect = CGRect(x: rightX, y: ry + (eachH - clampedH) * 0.5, width: rightW, height: clampedH)
                    let rid = "photo::\(rf.assetToken)"
                    photoMap[rid] = rf.assetToken
                    nodes.append(.photo(makePrintPhotoNode(frame: rf, id: rid, rect: rRect, isHero: false, ctx: ctx, allowSmartTightCrop: false)))
                    if let note = ctx.notesByToken[rf.assetToken] {
                        let nid = "note::\(rf.assetToken)"
                        nodes.append(.text(ArtboardTextNode(
                            id: nid, role: .caption, x: rRect.minX, y: rRect.maxY + 4, w: rRect.width, h: 28,
                            text: note, style: "cinemaSub", fill: subtitleColor, size: 17, align: .center, maxLines: 1, minScale: 0.70
                        )))
                        textMap[nid] = .photoNote(assetToken: rf.assetToken)
                    }
                }
                if let note = ctx.notesByToken[ordered[0].assetToken] {
                    let nid = "note::\(ordered[0].assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: heroRect.minX, y: heroRect.maxY + 8, w: heroRect.width, h: 32,
                        text: note, style: "cinemaSub", fill: subtitleColor, size: 18, align: .start, maxLines: 1, minScale: 0.70
                    )))
                    textMap[nid] = .photoNote(assetToken: ordered[0].assetToken)
                }

                let botY = topY + upperH + 48
                let botStripH: Double = 428
                let botRect = cinemaFrameRect(for: ordered[3], y: botY, stripHeight: botStripH, maxWidth: stripW)
                let bId = "photo::\(ordered[3].assetToken)"
                photoMap[bId] = ordered[3].assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: ordered[3], id: bId, rect: botRect, isHero: false, ctx: ctx, allowSmartTightCrop: false)))
                if let note = ctx.notesByToken[ordered[3].assetToken] {
                    let nid = "note::\(ordered[3].assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: cinemaX, y: botRect.maxY + 8, w: maxStripW, h: 32,
                        text: note, style: "cinemaSub", fill: subtitleColor, size: 18, align: .center, maxLines: 1, minScale: 0.70
                    )))
                    textMap[nid] = .photoNote(assetToken: ordered[3].assetToken)
                }
            } else {
                let topStripH: Double = 432 // 1040 / 432 = 2.40:1
                let botStripH: Double = 418
                let gap: Double = 46

                let heroRect = cinemaFrameRect(for: ordered[0], y: 144, stripHeight: topStripH, maxWidth: stripW)
                let hId = "photo::\(ordered[0].assetToken)"
                photoMap[hId] = ordered[0].assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: ordered[0], id: hId, rect: heroRect, isHero: true, ctx: ctx, allowSmartTightCrop: false)))
                if let note = ctx.notesByToken[ordered[0].assetToken] {
                    let nid = "note::\(ordered[0].assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: cinemaX, y: heroRect.maxY + 8, w: maxStripW, h: 34,
                        text: note, style: "cinemaSub", fill: subtitleColor, size: 19, align: .center, maxLines: 1, minScale: 0.70
                    )))
                    textMap[nid] = .photoNote(assetToken: ordered[0].assetToken)
                }

                let midY = heroRect.maxY + gap
                let midFrames = [ordered[1], ordered[2]]
                let (midRects, solvedMidH) = computeProportionalRow(
                    frames: midFrames, x: startX, totalWidth: stripW, gap: 18, minHeight: 270, maxHeight: 420
                )
                // Re-center the pair if any frame needed an aspect-safe width clamp (eliminates >40% crop on portrait/panoramic companions!)
                var adjustedMidWidths: [Double] = []
                for (mIdx, mf) in midFrames.enumerated() where mIdx < midRects.count {
                    let rawW = Double(midRects[mIdx].width)
                    let maxWForAspect = (solvedMidH * max(0.55, mf.aspectRatio) * 1.48).rounded()
                    let minWForAspect = (solvedMidH * min(2.40, mf.aspectRatio) / 1.48).rounded()
                    adjustedMidWidths.append(max(220.0, min(rawW, max(minWForAspect, maxWForAspect))))
                }
                let totalMidW = adjustedMidWidths.reduce(0, +) + 18.0 * Double(max(0, adjustedMidWidths.count - 1))
                var curMidX = ((canvasWidth - totalMidW) * 0.5).rounded()
                for (mIdx, mf) in midFrames.enumerated() where mIdx < adjustedMidWidths.count {
                    let mw = adjustedMidWidths[mIdx]
                    let mRect = CGRect(x: curMidX, y: midY, width: mw, height: solvedMidH)
                    curMidX += mw + 18.0
                    let midId = "photo::\(mf.assetToken)"
                    photoMap[midId] = mf.assetToken
                    nodes.append(.photo(makePrintPhotoNode(frame: mf, id: midId, rect: mRect, isHero: false, ctx: ctx, allowSmartTightCrop: false)))
                    if let note = ctx.notesByToken[mf.assetToken] {
                        let nid = "note::\(mf.assetToken)"
                        nodes.append(.text(ArtboardTextNode(
                            id: nid, role: .caption, x: mRect.minX, y: mRect.maxY + 8, w: mRect.width, h: 34,
                            text: note, style: "cinemaSub", fill: subtitleColor, size: 18, align: .center, maxLines: 1, minScale: 0.70
                        )))
                        textMap[nid] = .photoNote(assetToken: mf.assetToken)
                    }
                }

                let botY = midY + solvedMidH + gap
                let availBotH = max(310.0, min(botStripH, 1504.0 - botY))
                let botRect = cinemaFrameRect(for: ordered[3], y: botY, stripHeight: availBotH, maxWidth: stripW)
                let bId = "photo::\(ordered[3].assetToken)"
                photoMap[bId] = ordered[3].assetToken
                nodes.append(.photo(makePrintPhotoNode(frame: ordered[3], id: bId, rect: botRect, isHero: false, ctx: ctx, allowSmartTightCrop: false)))
                if let note = ctx.notesByToken[ordered[3].assetToken] {
                    let nid = "note::\(ordered[3].assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid, role: .caption, x: cinemaX, y: botRect.maxY + 8, w: maxStripW, h: 34,
                        text: note, style: "cinemaSub", fill: subtitleColor, size: 19, align: .center, maxLines: 1, minScale: 0.70
                    )))
                    textMap[nid] = .photoNote(assetToken: ordered[3].assetToken)
                }
            }
        }

        if let foot = ctx.userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid, role: .caption, x: cinemaX, y: 1528, w: 720, h: 32,
                text: foot, style: "cinemaSub", fill: subtitleColor, size: 18, align: .start, maxLines: 1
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
        nodes.append(.photo(ArtboardPhotoNode(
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
            nodes.append(.photo(ArtboardPhotoNode(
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
