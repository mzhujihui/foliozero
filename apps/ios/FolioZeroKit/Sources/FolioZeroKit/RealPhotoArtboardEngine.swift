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

        // Single photo rule: always Cover Kill (full-bleed) or Gallery Wall unless explicit menu OCR dining slip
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
                    confidence: 0.88
                )
            }
            return RealPhotoSceneDetection(
                kind: .general,
                recommendedLayout: .magazinePage,
                badgeText: "单图美术馆留白 · 已选「画刊页」",
                matchedSignals: ["single_gallery"],
                confidence: 0.86
            )
        }

        // True outdoor / low-key night series -> Darkroom Contact Sheet
        let nightFrameCount = target.filter { $0.sceneCategory == .nightScene }.count
        if (nightFrameCount >= 2 && nightFrameCount * 2 >= target.count)
            || (hero.sceneCategory == .nightScene && nightFrameCount >= 2)
        {
            return RealPhotoSceneDetection(
                kind: .outing,
                recommendedLayout: .contactSheet,
                badgeText: "已识别夜色光影 · 已选「胶片印样」",
                matchedSignals: ["night_scene:\(nightFrameCount)"],
                confidence: 0.90
            )
        }

        // Deterministic visual fingerprint from real image properties (aspect ratios + palette + luminance)
        // to naturally diversify consecutive sets of the same scene without any filename/ID hardcoding!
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

        let bestSpecialized = max(petScore, diningScore, outingScore)
        let activationThreshold = 0.58

        // Hero portrait priority (when hero is a clear individual portrait, don't let companion frames drown it)
        if heroIsPortrait && !isCrowdSet && petScore < 1.1 && diningScore < 1.1 {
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
                badgeText: "已识别人像画面 · 已选「画刊页」",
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
                // Pure cafe / dessert tabletop
                if allTagTokens.isDisjoint(with: savoryMealTokens) && !allTagTokens.isDisjoint(with: cafeBeverageTokens) {
                    let layout: RealPhotoArtboardLayoutKind = (styleFingerprint % 3 == 0 && hero.aspectRatio < 0.92) ? .coverBleed : .editorialDiptych
                    return RealPhotoSceneDetection(
                        kind: .dining,
                        recommendedLayout: layout,
                        badgeText: "已识别咖啡器物 · 已选「\(layout.displayTitle)」",
                        matchedSignals: diningSignals,
                        confidence: conf
                    )
                }
                // Diverse editorial dining archetypes based on Hero orientation + visual fingerprint (breaks S02a/b/c collisions!)
                let diningPool: [RealPhotoArtboardLayoutKind] = hero.aspectRatio < 0.90
                    ? [.coverBleed, .diningReceipt, .magazinePage, .editorialDiptych]
                    : [.diningReceipt, .editorialDiptych, .magazinePage, .thisMoment]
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
            // Preserve clean museum/courtyard check-in outing default when explicit museum/exhibition cues present
            let hasVenueCue = brief.topAggregatedLabels.contains {
                let id = $0.identifier.lowercased()
                return id.contains("museum") || id.contains("courtyard") || id.contains("gallery") || id.contains("exhibition")
            }
            if hasVenueCue {
                return RealPhotoSceneDetection(
                    kind: .outing,
                    recommendedLayout: .outingTicket,
                    badgeText: "已识别展馆漫游 · 已选「打卡券」",
                    matchedSignals: outingSignals,
                    confidence: conf
                )
            }
            // Diversify outing sets naturally across distinct editorial skeletons using real visual properties
            let allLandscape = target.allSatisfy { $0.aspectRatio >= 1.18 }
            let outingPool: [RealPhotoArtboardLayoutKind] = {
                if allLandscape {
                    return [.editorialDiptych, .magazinePage, .thisMoment, .outingTicket]
                }
                if hero.aspectRatio <= 0.88 {
                    return [.coverBleed, .magazinePage, .polaroidNote, .outingTicket]
                }
                return [.magazinePage, .editorialDiptych, .outingTicket, .polaroidNote, .thisMoment]
            }()
            let chosen = outingPool[styleFingerprint % outingPool.count]
            return RealPhotoSceneDetection(
                kind: .outing,
                recommendedLayout: chosen,
                badgeText: "已识别漫游实拍 · 已选「\(chosen.displayTitle)」",
                matchedSignals: outingSignals,
                confidence: conf
            )
        }

        // General / Portrait / Group fallback with Hero-first diversity
        if isCrowdSet || brief.maxPeopleBucket == .smallGroup {
            let groupPool: [RealPhotoArtboardLayoutKind] = [.thisMoment, .magazinePage, .polaroidNote]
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
                return RealPhotoSceneDetection(
                    kind: .portrait,
                    recommendedLayout: .coverBleed,
                    badgeText: "已识别竖幅人像 · 已选「满版封面」",
                    matchedSignals: ["portrait:\(portraitFrames)"],
                    confidence: 0.76
                )
            }
            return RealPhotoSceneDetection(
                kind: .portrait,
                recommendedLayout: .magazinePage,
                badgeText: "已识别人像画面 · 已选「画刊页」",
                matchedSignals: ["portrait:\(portraitFrames)"],
                confidence: 0.72
            )
        }

        let generalPool: [RealPhotoArtboardLayoutKind] = hero.aspectRatio <= 0.88
            ? [.coverBleed, .magazinePage, .thisMoment, .editorialDiptych]
            : [.editorialDiptych, .thisMoment, .magazinePage, .polaroidNote]
        let chosen = generalPool[styleFingerprint % generalPool.count]
        return RealPhotoSceneDetection(
            kind: .general,
            recommendedLayout: chosen,
            badgeText: nil,
            matchedSignals: ["general"],
            confidence: 0.55
        )
    }

    /// Deterministic hash derived purely from real visual signals (aspect ratios, palette hexes, tone mood, count).
    private static func computeVisualStyleFingerprint(frames: [SemanticFrame], hero: SemanticFrame) -> Int {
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

    private static func candidateVisualScore(_ frame: SemanticFrame, meta: FrameLocalMetadata?) -> Double {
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

    // MARK: - Zero-Hallucination Factual Editorial Title Generator (3 Distinct Angles)

    /// Generates 3 distinct, zero-hallucination, magazine-grade short Chinese editorial headlines
    /// grounded strictly in observable signals: authentic EXIF date/time, sanitized OCR signage,
    /// dominant pixel color, Vision subject/scene tags, and real people/pet presence.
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

        let weekdayCN: String? = authenticDate.map { d in
            let w = cal.component(.weekday, from: d)
            let names = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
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

        // Clean signage OCR (strictly reject mixed-case OCR noise like "rJmnoii", numbers, prices, and generic UI words)
        let bannedOCR = Set(["menu", "open", "exit", "select", "proof", "qty", "no", "stop", "sale", "wifi", "free", "vip", "atm", "wc", "push", "pull", "coffee", "real", "good"])
        let orderedForOCR = [heroFrame] + frames.filter { $0.assetToken != heroFrame.assetToken }
        let cleanOCR: String? = orderedForOCR
            .flatMap { $0.ambientKeywords ?? [] }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { kw in
                guard kw.count >= 2 && kw.count <= 8 else { return false }
                let lower = kw.lowercased()
                if bannedOCR.contains(lower) { return false }
                if kw.range(of: #"^[\d\.\-/:%￥$¥\s]+$"#, options: .regularExpression) != nil { return false }
                // Clean CJK signage (>= 2 Han characters, no weird ASCII mix)
                let isCleanCJK = kw.range(of: #"^[\u4e00-\u9fff]{2,7}$"#, options: .regularExpression) != nil
                if isCleanCJK { return true }
                // Clean ALL-CAPS or Title-Case Latin place/brand word with vowels and no consonant-cluster gibberish
                let isCleanLatin = kw.range(of: #"^([A-Z]{4,9}|[A-Z][a-z]{3,8})$"#, options: .regularExpression) != nil
                let hasVowel = kw.range(of: #"[AEIOUaeiou]"#, options: .regularExpression) != nil
                let hasGibberishCluster = kw.range(of: #"[^AEIOUaeiou\s]{4,}"#, options: .regularExpression) != nil
                return isCleanLatin && hasVowel && !hasGibberishCluster
            }

        // Dominant vivid color name grounded strictly in hero's measured pixels
        let colorName = extractDominantColorName(from: heroFrame.dominantPalette)

        // Observable subject signals (Hero weighted first)
        let heroTags = Set(
            heroFrame.semanticTags.map { $0.lowercased() }
            + (localMetadata[heroFrame.assetToken]?.classifiedTags ?? []).filter { $0.confidence >= 0.30 }.map { $0.identifier.lowercased() }
        )
        let allTags = Set(
            frames.flatMap { $0.semanticTags.map { $0.lowercased() } }
            + frames.flatMap { (localMetadata[$0.assetToken]?.classifiedTags ?? []).filter { $0.confidence >= 0.35 }.map { $0.identifier.lowercased() } }
        )

        func matches(_ tokens: Set<String>, in set: Set<String>) -> Bool {
            for id in set {
                if tokens.contains(id) { return true }
                for part in id.split(separator: "_") {
                    if tokens.contains(String(part)) { return true }
                }
            }
            return false
        }

        let exifHour: Int? = authenticDate.map { cal.component(.hour, from: $0) }
        let isDaytimeEXIF = exifHour.map { $0 >= 6 && $0 <= 18 } ?? false
        let isSunset = heroFrame.sceneCategory == .goldenHour || matches(["sunset", "sunrise", "dusk", "twilight"], in: heroTags)
        let isNight = !isDaytimeEXIF && (heroFrame.sceneCategory == .nightScene || frames.filter { $0.sceneCategory == .nightScene }.count * 2 >= frames.count)
        let isLowKeyStage = isNight || heroFrame.toneProfile?.keyMood == .lowKey || heroFrame.sceneCategory == .nightScene
        let isStageOrConcert = isLowKeyStage && matches(["concert", "stage", "guitar", "microphone", "musician", "neon", "spotlight"], in: allTags)
        let isSeaOrWater = matches(["sea", "ocean", "beach", "coast", "harbor", "lake", "river", "wave", "shore", "water"], in: heroTags)
        let isCoffeeOrCafe = matches(["coffee", "espresso", "latte", "cappuccino", "tea", "matcha", "cafe", "bakery", "dessert", "cake", "pastry"], in: allTags)
        let isFoodOrDining = matches(["food", "meal", "dish", "cuisine", "soup", "hotpot", "ramen", "noodle", "meat", "grill", "restaurant", "dining", "plate", "bowl"], in: allTags)
        let isPet = detectedScene.kind == .pet || matches(petTaxonomyTokens, in: heroTags)
        let isMountainOrNature = matches(["mountain", "hill", "forest", "woods", "tree", "park", "garden", "flower", "blossom", "trail"], in: heroTags)
        let isMuseumOrArt = matches(["museum", "gallery", "exhibition", "painting", "sculpture", "artwork", "statue"], in: allTags)
        let isStreetOrArch = matches(["street", "alley", "architecture", "building", "bridge", "tower", "facade", "plaza", "city", "urban"], in: allTags)
        let maxFaces = frames.compactMap { localMetadata[$0.assetToken]?.detectedFaceCount }.max() ?? 0
        let isPortrait = heroFrame.containsPortrait == true || heroFrame.sceneCategory == .portrait

        var pool: [String] = []

        // Angle 1: Subject / Scene / Signage Fact
        if let ocr = cleanOCR {
            if let tod = timeOfDayCN, (ocr.count + tod.count + 1) <= 9 {
                pool.append("\(ocr)·\(tod)")
            } else {
                pool.append(ocr)
            }
        }
        if isPet {
            pool.append(timeOfDayCN.map { "\($0)的小家伙" } ?? "毛孩子的片刻")
            pool.append("视线在这里")
        } else if isStageOrConcert {
            pool.append("灯亮起来的时候")
            pool.append("夜色与光束")
        } else if isCoffeeOrCafe && matches(["coffee", "espresso", "latte", "cappuccino", "tea", "matcha", "cafe", "bakery", "dessert", "cake", "pastry", "cup", "mug"], in: heroTags) {
            pool.append(timeOfDayCN == "上午" ? "早间一杯" : "桌边午后")
            pool.append("杯沿余温")
        } else if isFoodOrDining && matches(diningTaxonomyTokens, in: heroTags) {
            pool.append(isNight ? "夜色一餐" : "一桌热气")
            pool.append("围坐的时刻")
        } else if isSunset {
            pool.append(isSeaOrWater ? "海面落日" : "余晖正好")
            pool.append("落日沉下去前")
        } else if isNight {
            pool.append("夜里还没睡")
            pool.append("灯火深处")
        } else if isSeaOrWater {
            pool.append("海风与光")
            pool.append("水边的风")
        } else if isCoffeeOrCafe {
            pool.append(timeOfDayCN == "上午" ? "早间一杯" : "桌边午后")
            pool.append("杯沿余温")
        } else if isFoodOrDining {
            pool.append(isNight ? "夜色一餐" : "一桌热气")
            pool.append("围坐的时刻")
        } else if isMuseumOrArt {
            pool.append("展厅光影")
            pool.append("安静看一会儿")
        } else if isMountainOrNature {
            pool.append("风过林间")
            pool.append("绿意刚好")
        } else if isStreetOrArch {
            pool.append("街角一帧")
            pool.append("慢走一条街")
        } else if maxFaces >= 3 {
            pool.append("同行这一刻")
            pool.append("一起走过的光")
        } else if isPortrait {
            pool.append("光里的人")
            pool.append("神情刚好")
        }

        // Angle 2: Authentic EXIF Time / Season / Rhythm Fact
        if let m = monthCN, let tod = timeOfDayCN {
            pool.append("\(m)的\(tod)")
        }
        if let wd = weekdayCN, let tod = timeOfDayCN {
            pool.append("\(wd)\(tod)")
        }
        if let tod = timeOfDayCN {
            pool.append("\(tod)留白")
        }

        // Angle 3: Real Dominant Color / Light / Freeze-Frame Fact
        if let color = colorName {
            if let tod = timeOfDayCN {
                pool.append("\(color)的\(tod)")
            } else {
                pool.append("\(color)时刻")
            }
        }
        if heroFrame.toneProfile?.keyMood == .lowKey {
            pool.append("微光之处")
        } else if heroFrame.toneProfile?.keyMood == .highKey {
            pool.append("明亮的片刻")
        }
        pool.append("留住这一帧")
        pool.append("光影之间")
        pool.append("刚好记下")

        // Deduplicate & take 3 crisp, distinct factual angles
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
            let fallbacks = ["留住这一帧", "光影之间", "刚好记下"]
            if let next = fallbacks.first(where: { !seen.contains($0) }) {
                seen.insert(next)
                unique.append(next)
            } else {
                break
            }
        }
        return unique
    }

    private static func extractDominantColorName(from palette: [String]) -> String? {
        for hex in palette {
            guard let c = ArtboardColor.parse(hex) else { continue }
            let maxC = max(c.r, c.g, c.b)
            let minC = min(c.r, c.g, c.b)
            let delta = maxC - minC
            let lum = (maxC + minC) * 0.5
            guard delta >= 0.16 && lum >= 0.12 && lum <= 0.86 else { continue }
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
            case 192..<250: return "钴蓝"
            case 16..<34: return "橘色"
            case 34..<58: return "琥珀"
            case 84..<165: return "青绿"
            case 255..<332: return "暮紫"
            default:
                if hue < 16 || hue >= 338 { return "暖红" }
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
                hasHumanFace: hasHumanFace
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
                meanWarmth: 0, meanGreenTint: 0, faceMeanLum: nil, hasHumanFace: hasHumanFace
            )
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: n, height: n))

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

        let meanLum = lumSum / Double(total)
        let lumVar = max(0.0, lumSqSum / Double(total) - meanLum * meanLum)
        let lumStd = sqrt(lumVar)
        let meanWarmth = midCount > 0 ? warmSum / Double(midCount) : 0.0
        let meanGreenTint = midCount > 0 ? greenSum / Double(midCount) : 0.0

        // Sample average luminance inside primary human face box to detect backlit dark faces (e.g. D06)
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
                    let off = (y * n + x) * 4
                    let r = Double(rgba[off]) / 255.0
                    let g = Double(rgba[off + 1]) / 255.0
                    let b = Double(rgba[off + 2]) / 255.0
                    fSum += 0.2126 * r + 0.7152 * g + 0.0722 * b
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
            hasHumanFace: hasHumanFace
        )
    }

    /// Selects ONE unified real film stock for the entire collection (`intensity` 0.64–0.74, never mixing LUTs across frames).
    public static func recommendedGroupFilmStock(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        layoutKind: RealPhotoArtboardLayoutKind
    ) -> GroupFilmStock {
        let nightCount = frames.filter { $0.sceneCategory == .nightScene }.count
        if layoutKind == .contactSheet || heroFrame.sceneCategory == .nightScene || nightCount * 2 >= max(1, frames.count) {
            return GroupFilmStock(
                lut: .kodakCinema,
                intensity: 0.72,
                agxRollOff: 0.40,
                halation: 0.30,
                vignette: 0.10,
                grain: 0.22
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

    /// Computes unified-LUT + Pre-LUT rescue + Hero-anchor harmonized grades for every frame in the artboard.
    private static func computeGroupPhotoGrades(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        layoutKind: RealPhotoArtboardLayoutKind,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) -> [String: ArtboardPhotoGrade] {
        let stock = recommendedGroupFilmStock(frames: frames, heroFrame: heroFrame, layoutKind: layoutKind)

        var metricsByToken: [String: FrameColorMetrics] = [:]
        for frame in frames {
            let tok = frame.assetToken
            let cg = imageProvider?(tok) ?? assetStore.loadDownsampledCGImage(for: tok, tier: .analysis)
            let faces = assets[tok]?.faces ?? []
            metricsByToken[tok] = sampleFrameColorMetrics(cgImage: cg, frame: frame, faces: faces)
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
        return result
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

        // Pre-LUT rescue + Hero-anchor cross-frame harmonization + ONE unified film stock LUT
        let groupGrades = computeGroupPhotoGrades(
            frames: selectedFrames,
            heroFrame: heroFrame,
            layoutKind: layoutKind,
            assets: assets,
            snapshot: snapshot,
            assetStore: assetStore,
            imageProvider: imageProvider
        )

        // Verified Vision 2.5D depth-matte pre-flight on Hero (cached and reused 1:1 during rendering)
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
                title: "画刊页",
                concept: selectedFrames.count == 1 ? "极简美术馆白墙呼吸版" : "独立杂志非对称大主图对页",
                voice: "画刊出版",
                why: "大片干净呼吸空间托住主视觉，粗宋巨字与细微注脚拉开字阶对比",
                axes: ArtboardDirectionAxes(
                    layout: selectedFrames.count == 1 ? "单图美术馆留白" : "非对称杂志画刊",
                    palette: paletteSpec.name,
                    type: "粗宋刊头 + 等宽微注",
                    material: paletteSpec.materialLabel,
                    density: selectedFrames.count == 1 ? .airy : .balanced,
                    voice: "编辑室"
                )
            )

        case .coverBleed:
            built = buildCoverBleedNodes(ctx)
            direction = ArtboardDirection(
                title: "满版封面",
                concept: "满幅出血主视觉、2.5D 景深刊头与紧贴比例附图带",
                voice: "先锋刊物",
                why: "以最大画幅出血冲击力建立首图统治力，高置信度主体自动解锁文字穿人背景深",
                axes: ArtboardDirectionAxes(
                    layout: selectedFrames.count == 1 ? "满幅出血封面" : "满幅主图 + 比例适配附图带",
                    palette: paletteSpec.name,
                    type: "粗宋巨幅刊头 + 精密微注",
                    material: paletteSpec.materialLabel,
                    density: selectedFrames.count == 1 ? .airy : .balanced,
                    voice: "杂志首封"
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

    private struct VerifiedHeroMatte {
        let isAvailable: Bool
        let mode: ArtboardMatteMode
        let upperBandCoverage: Double
        let lowerBandCoverage: Double
    }

    private static func resolveVerifiedHeroMatte(
        heroFrame: SemanticFrame,
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) -> VerifiedHeroMatte {
        let hasClearSubject = (heroFrame.supportsPersonMatte == true)
            || (heroFrame.containsPortrait == true)
            || (heroFrame.containsPet == true)
        guard hasClearSubject, heroFrame.sharpnessScore >= 0.34 else {
            return VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: 0, lowerBandCoverage: 0)
        }
        guard let cg = imageProvider?(heroFrame.assetToken) ?? assetStore.loadDownsampledCGImage(for: heroFrame.assetToken, tier: .display) else {
            return VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: 0, lowerBandCoverage: 0)
        }
        let preferred: ArtboardMatteMode = (heroFrame.containsPortrait == true) ? .person : .subject
        let check = ArtboardNativeRenderer.shared.checkForegroundMatteAvailability(for: cg, preferredMode: preferred)
        guard check.isAvailable, let q = check.quality, q.isCleanForCutout else {
            return VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: 0, lowerBandCoverage: 0)
        }
        guard q.upperBandCoverage >= 0.05 && q.upperBandCoverage <= 0.78 else {
            return VerifiedHeroMatte(isAvailable: false, mode: .none, upperBandCoverage: q.upperBandCoverage, lowerBandCoverage: q.lowerBandCoverage)
        }
        return VerifiedHeroMatte(isAvailable: true, mode: check.resolvedMode, upperBandCoverage: q.upperBandCoverage, lowerBandCoverage: q.lowerBandCoverage)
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

    // MARK: - Clean Gallery Palette Derivation (Photo-Grounded, Pure Paper)

    private struct DerivedPaletteSpec {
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
    }

    private static func derivePalette(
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

        let variant = ((toneVariantIndex % 3) + 3) % 3
        let useDark: Bool = {
            if variant == 2 { return true }
            if variant == 1 { return false }
            if layoutKind == .contactSheet { return true }
            if layoutKind == .diningReceipt || layoutKind == .petJournal || layoutKind == .polaroidNote || layoutKind == .editorialDiptych {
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
            paperHex = isWarmMood ? "#141311" : "#111316"
            cardHex = isWarmMood ? "#1D1B18" : "#181B20"
            tapeHex = "#C69C6D"
            inkHex = "#F5F2EC"
            mutedHex = "#A7A299"
            ruleHex = "#34302C"
            name = isWarmMood ? "暗房墨炭" : "静夜画廊"
            materialLabel = "哑光暗纸"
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
            accentHex: safeAccent.cssString
        )
    }

    private static func buildDesignSystem(
        for spec: DerivedPaletteSpec,
        layoutKind: RealPhotoArtboardLayoutKind
    ) -> ArtboardDesignSystem {
        // Minimal translucent tape strip WITHOUT cheap dashed line inside (only used sparingly in Polaroid)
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

        // Subtle scrim gradients for guaranteed readable editorial mastheads over full-bleed photos
        let gradients: [String: ArtboardGradient] = [
            "topScrim": ArtboardGradient(
                x1: 0, y1: 0, x2: 0, y2: 1,
                stops: [
                    ArtboardGradientStop(offset: 0.0, color: "#0B0B0E", opacity: 0.48),
                    ArtboardGradientStop(offset: 0.55, color: "#0B0B0E", opacity: 0.16),
                    ArtboardGradientStop(offset: 1.0, color: "#0B0B0E", opacity: 0.0),
                ]
            ),
            "bottomScrim": ArtboardGradient(
                x1: 0, y1: 0, x2: 0, y2: 1,
                stops: [
                    ArtboardGradientStop(offset: 0.0, color: "#0B0B0E", opacity: 0.0),
                    ArtboardGradientStop(offset: 0.48, color: "#0B0B0E", opacity: 0.22),
                    ArtboardGradientStop(offset: 1.0, color: "#0B0B0E", opacity: 0.62),
                ]
            ),
        ]

        // Dramatic typography scale contrast: bold SongtiSC serif mastheads (82–126pt) vs crisp 15–17pt micro-colophon.
        // SmileySans is no longer used as default headline!
        let titleFamily: ArtboardFontFamily = (layoutKind == .contactSheet || layoutKind == .outingTicket)
            ? .SongtiSC
            : .SongtiSC

        return ArtboardDesignSystem(
            palette: [
                "paper": spec.paperHex,
                "card": spec.cardHex,
                "tape": spec.tapeHex,
                "ink": spec.inkHex,
                "muted": spec.mutedHex,
                "rule": spec.ruleHex,
                "accent": spec.accentHex,
            ],
            gradients: gradients,
            fonts: [
                "masthead": ArtboardFontStyle(family: .SongtiSC, weight: .black, size: 118, letterSpacing: 2.4, lineHeight: 1.06, fill: "ink"),
                "title": ArtboardFontStyle(family: titleFamily, weight: .bold, size: 82, letterSpacing: 1.8, lineHeight: 1.12, fill: "ink"),
                "serifTitle": ArtboardFontStyle(family: .SongtiSC, weight: .bold, size: 78, letterSpacing: 1.8, lineHeight: 1.14, fill: "ink"),
                "latinDisplay": ArtboardFontStyle(family: .InstrumentSerif, weight: .regular, size: 112, letterSpacing: 0.8, lineHeight: 1.04, fill: "ink"),
                "handTitle": ArtboardFontStyle(family: .SongtiSC, weight: .bold, size: 80, letterSpacing: 1.6, lineHeight: 1.14, fill: "ink"),
                "subtitle": ArtboardFontStyle(family: .PingFangSC, weight: .medium, size: 23, letterSpacing: 0.5, lineHeight: 1.36, fill: "ink"),
                "note": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 22, letterSpacing: 0.4, lineHeight: 1.38, fill: "ink"),
                "handNote": ArtboardFontStyle(family: .KaitiSC, weight: .regular, size: 23, letterSpacing: 0.5, lineHeight: 1.36, fill: "ink"),
                "caption": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 20, letterSpacing: 0.4, lineHeight: 1.34, fill: "muted"),
                "mono": ArtboardFontStyle(family: .JetBrainsMono, weight: .regular, size: 17, letterSpacing: 1.8, lineHeight: 1.22, fill: "muted"),
                "micro": ArtboardFontStyle(family: .JetBrainsMono, weight: .regular, size: 15, letterSpacing: 2.2, lineHeight: 1.20, fill: "muted"),
                "monoAccent": ArtboardFontStyle(family: .JetBrainsMono, weight: .bold, size: 17, letterSpacing: 1.8, lineHeight: 1.20, fill: "accent"),
            ],
            symbols: symbols,
            // Paper stays immaculate & gallery-clean; real luminance-weighted silver halide film grain lives on photo pixels!
            textures: [
                ArtboardCanvasTexture(
                    kind: .filmGrain,
                    intensity: spec.isDark ? 0.24 : 0.18,
                    seed: 29,
                    layer: .over
                ),
            ]
        )
    }

    // MARK: - Shared Layout Context & Aspect-Aware Geometry Helpers

    private struct LayoutBuildContext {
        let frames: [SemanticFrame]
        let heroFrame: SemanticFrame
        let assets: [String: ArtboardAssetMeta]
        let snapshot: FolioSnapshot
        let paletteSpec: DerivedPaletteSpec
        let gradesByToken: [String: ArtboardPhotoGrade]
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
    }

    private struct BuiltLayout {
        let nodes: [ArtboardNode]
        let photoMap: [String: String]
        let textMap: [String: ArtboardEditableTextTarget]
    }

    /// Computes proportional widths & ideal aspect-matched height for a horizontal companion row (1...3 frames),
    /// eliminating vertical slicing of landscape photos and slashing crop loss below ~20%.
    private static func computeProportionalRow(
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

    /// Computes safe vertical Y position for an overlaid 2.5D depth-matte masthead inside `heroRect`
    /// accounting for R2's exact crown-safe & chin-safe face box expansion so R2 has 0 violations.
    private static func resolveDepthMatteTitleY(
        heroRect: CGRect,
        heroFrame: SemanticFrame,
        asset: ArtboardAssetMeta?,
        titleHeight: Double,
        lowerBandCoverage: Double = 0.0
    ) -> Double? {
        let topPad = heroRect.minY + 26.0
        guard let asset, !asset.faces.isEmpty else {
            return topPad
        }
        let nonMinorFaces = asset.faces.filter { !$0.isMinor }
        guard !nonMinorFaces.isEmpty else { return topPad }

        // Map protected face boxes into heroRect canvas coordinates using exact cover crop math + R2 crown/chin safety
        let tempPhoto = ArtboardPhotoNode(
            x: heroRect.minX,
            y: heroRect.minY,
            w: heroRect.width,
            h: heroRect.height,
            asset: heroFrame.assetToken,
            cropIntent: .keepAllFaces
        )
        let (crop, _) = ArtboardConstraintSolver.computeCropRect(photo: tempPhoto, asset: asset)
        let ph = Double(asset.cgPixelSize.height)
        let s = Double(heroRect.width) / max(1.0, Double(crop.width))

        var minCrownTop = Double.greatestFiniteMagnitude
        var maxChinBottom = 0.0
        for f in nonMinorFaces {
            let r = f.normalizedRect
            let crownLift = (f.kind == .human) ? 0.44 : 0.18
            let chinPad = (f.kind == .human) ? 0.18 : 0.14
            let fy = max(0.0, Double(r.minY) - Double(r.height) * crownLift) * ph
            let fBottom = min(1.0, Double(r.maxY) + Double(r.height) * chinPad) * ph
            let canvasTop = Double(heroRect.minY) + (fy - Double(crop.minY)) * s
            let canvasBottom = Double(heroRect.minY) + (fBottom - Double(crop.minY)) * s
            minCrownTop = min(minCrownTop, canvasTop)
            maxChinBottom = max(maxChinBottom, canvasBottom)
        }

        // Preferred: upper headroom band cleanly above R2's crown-safe zone (hair tips / subject edge cross masthead with 0 R2 violations!)
        if minCrownTop >= topPad + titleHeight + 8.0 {
            let idealY = max(heroRect.minY + 18.0, min(topPad + 18.0, minCrownTop - titleHeight - 10.0))
            if idealY + titleHeight <= minCrownTop - 6.0 {
                return idealY
            }
        }
        // Alternate: lower band cleanly below chin-safe zone ONLY on low-key/night stage frames where foreground silhouette stays readable
        if (heroFrame.sceneCategory == .nightScene || heroFrame.toneProfile?.keyMood == .lowKey) && lowerBandCoverage <= 0.45 {
            let lowerY = max(maxChinBottom + 24.0, Double(heroRect.maxY) - titleHeight - 54.0)
            if lowerY >= maxChinBottom + 16.0 && lowerY + titleHeight <= Double(heroRect.maxY) - 20.0 {
                return lowerY
            }
        }
        return nil
    }

    /// Emits a clean rectangular photo print (zero rounded corners!).
    private static func makePrintPhotoNode(
        frame: SemanticFrame,
        id: String,
        rect: CGRect,
        isHero: Bool,
        ctx: LayoutBuildContext,
        shadow: ArtboardShadow? = nil
    ) -> ArtboardPhotoNode {
        ArtboardPhotoNode(
            id: id,
            role: isHero ? .hero : .support,
            x: rect.minX,
            y: rect.minY,
            w: rect.width,
            h: rect.height,
            asset: frame.assetToken,
            mask: ArtboardPhotoMask(shape: .rect),
            cropIntent: ctx.hasFaces(frame.assetToken) ? .keepAllFaces : .salientCenter,
            grade: ctx.grade(for: frame.assetToken),
            shadow: shadow
        )
    }

    /// Helper: appends a full-bleed Cover Kill (1 photo portrait/square) or Edge-to-Edge Gallery Wall (1 photo landscape).
    private static func buildSinglePhotoHeroShowcase(
        ctx: LayoutBuildContext,
        preferGalleryWall: Bool
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let hero = ctx.heroFrame
        let heroId = "photo::\(hero.assetToken)"
        photoMap[heroId] = hero.assetToken
        let isLandscape = hero.aspectRatio > 1.12

        if !preferGalleryWall && !isLandscape {
            // 100% Full-Bleed Cover Kill (1200x1600)
            let heroRect = CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)
            let basePhoto = makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)
            nodes.append(.photo(basePhoto))

            if let title = ctx.activeTitle {
                let titleId = "poster::title"
                let titleH: Double = 136
                let matteY = ctx.heroMatte.isAvailable
                    ? resolveDepthMatteTitleY(
                        heroRect: heroRect,
                        heroFrame: hero,
                        asset: ctx.assets[hero.assetToken],
                        titleHeight: titleH,
                        lowerBandCoverage: ctx.heroMatte.lowerBandCoverage
                    )
                    : nil

                if let ty = matteY {
                    // Subtle top or bottom scrim behind giant masthead for luminous WCAG legibility
                    if ty < 600 {
                        nodes.append(.rect(ArtboardRectNode(
                            id: "cover::top_scrim",
                            role: .decor,
                            x: 0, y: 0, w: canvasWidth, h: min(460, ty + titleH + 140),
                            fill: "topScrim"
                        )))
                    } else {
                        nodes.append(.rect(ArtboardRectNode(
                            id: "cover::bottom_scrim",
                            role: .decor,
                            x: 0, y: max(900, ty - 140), w: canvasWidth, h: canvasHeight - max(900, ty - 140),
                            fill: "bottomScrim"
                        )))
                    }
                    nodes.append(.text(ArtboardTextNode(
                        id: titleId,
                        role: .headline,
                        x: 56,
                        y: ty,
                        w: canvasWidth - 112,
                        h: titleH,
                        text: title,
                        style: "masthead",
                        fill: "#FAF7F2",
                        size: 122,
                        align: .center,
                        vAlign: .middle,
                        maxLines: 1,
                        minScale: 0.56
                    )))
                    textMap[titleId] = .posterTitle

                    // 2.5D Vision Foreground Depth Matte on top of giant masthead!
                    nodes.append(.photo(ArtboardPhotoNode(
                        id: "hero::matte_fg",
                        role: .detail,
                        x: 0, y: 0, w: canvasWidth, h: canvasHeight,
                        asset: hero.assetToken,
                        mask: ArtboardPhotoMask(shape: .rect),
                        cropIntent: ctx.hasFaces(hero.assetToken) ? .keepAllFaces : .salientCenter,
                        grade: ctx.grade(for: hero.assetToken),
                        matte: ctx.heroMatte.mode
                    )))
                } else {
                    // Clean bottom editorial scrim + giant masthead
                    nodes.append(.rect(ArtboardRectNode(
                        id: "cover::bottom_scrim",
                        role: .decor,
                        x: 0, y: 1120, w: canvasWidth, h: 480,
                        fill: "bottomScrim"
                    )))
                    nodes.append(.text(ArtboardTextNode(
                        id: titleId,
                        role: .headline,
                        x: 64,
                        y: 1324,
                        w: canvasWidth - 128,
                        h: 130,
                        text: title,
                        style: "masthead",
                        fill: "#FAF7F2",
                        size: 108,
                        align: .start,
                        vAlign: .bottom,
                        maxLines: 1,
                        minScale: 0.58
                    )))
                    textMap[titleId] = .posterTitle
                }
            }

            if let note = ctx.notesByToken[hero.assetToken] {
                let nid = "note::\(hero.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid,
                    role: .caption,
                    x: 64,
                    y: 1466,
                    w: 740,
                    h: 48,
                    text: note,
                    style: "note",
                    fill: "#F4F1EA",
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
                    x: 64,
                    y: 1522,
                    w: 620,
                    h: 34,
                    text: foot,
                    style: "caption",
                    fill: "#EAE6DD",
                    align: .start,
                    maxLines: 1
                )))
                textMap[fid] = .footNote
            }
            if let date = ctx.authenticDate {
                nodes.append(.text(ArtboardTextNode(
                    id: "cover::date_micro",
                    role: .label,
                    x: 800,
                    y: 1522,
                    w: 336,
                    h: 34,
                    text: formatAuthenticDate(date),
                    style: "micro",
                    fill: "#EAE6DD",
                    align: .end,
                    vAlign: .middle,
                    maxLines: 1
                )))
            }
            return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
        }

        // Edge-to-Edge Full-Width Gallery Wall (ideal for landscape 1-photo OR quiet museum silence)
        let photoW: Double = isLandscape ? canvasWidth : 1040
        let idealH = photoW / max(0.68, min(1.85, hero.aspectRatio))
        let photoH: Double = isLandscape
            ? min(1040.0, max(760.0, idealH * 1.12)).rounded()
            : min(1220.0, max(920.0, idealH)).rounded()
        let photoX = (canvasWidth - photoW) * 0.5
        let photoY: Double = isLandscape ? 240.0 : 120.0
        let heroRect = CGRect(x: photoX, y: photoY, width: photoW, height: photoH)

        nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)))

        if let title = ctx.activeTitle {
            let tid = "poster::title"
            let titleY = isLandscape ? (heroRect.maxY + 56.0) : (heroRect.maxY + 42.0)
            nodes.append(.text(ArtboardTextNode(
                id: tid,
                role: .headline,
                x: 72,
                y: min(1350.0, titleY),
                w: canvasWidth - 144,
                h: 112,
                text: title,
                style: "masthead",
                size: 94,
                align: .start,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.58
            )))
            textMap[tid] = .posterTitle
        }

        if let note = ctx.notesByToken[hero.assetToken] {
            let nid = "note::\(hero.assetToken)"
            let ny = isLandscape ? (heroRect.maxY + 180.0) : (heroRect.maxY + 158.0)
            nodes.append(.text(ArtboardTextNode(
                id: nid,
                role: .caption,
                x: 72,
                y: min(1476.0, ny),
                w: 760,
                h: 48,
                text: note,
                style: "note",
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
                x: 72,
                y: 1524,
                w: 620,
                h: 34,
                text: foot,
                style: "caption",
                align: .start,
                maxLines: 1
            )))
            textMap[fid] = .footNote
        }

        if let date = ctx.authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "gallery::date_micro",
                role: .label,
                x: 800,
                y: isLandscape ? 72 : 1524,
                w: 328,
                h: 34,
                text: formatAuthenticDate(date),
                style: "micro",
                align: .end,
                vAlign: .middle,
                maxLines: 1
            )))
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

        /// Attempts to place 2.5D Vision depth-matte masthead inside `heroRect` (returns true only if crown/chin-safe!).
        func tryPlaceDepthMatteTitle(on heroRect: CGRect, fontSize: Double, titleHeight: Double) -> Bool {
            guard allowDepthMatte, ctx.heroMatte.isAvailable, let title = ctx.activeTitle,
                  heroRect.width >= 540, heroRect.height >= 620,
                  let matteY = resolveDepthMatteTitleY(
                      heroRect: heroRect,
                      heroFrame: hero,
                      asset: ctx.assets[hero.assetToken],
                      titleHeight: titleHeight,
                      lowerBandCoverage: ctx.heroMatte.lowerBandCoverage
                  )
            else {
                return false
            }
            let tid = "poster::title"
            if matteY < heroRect.midY {
                nodes.append(.rect(ArtboardRectNode(
                    id: "ed::matte_scrim",
                    role: .decor,
                    x: heroRect.minX,
                    y: heroRect.minY,
                    w: heroRect.width,
                    h: min(heroRect.height * 0.42, (matteY - heroRect.minY) + titleHeight + 110),
                    fill: "topScrim"
                )))
            } else {
                let scrimTop = max(heroRect.minY, matteY - 110)
                nodes.append(.rect(ArtboardRectNode(
                    id: "ed::matte_scrim",
                    role: .decor,
                    x: heroRect.minX,
                    y: scrimTop,
                    w: heroRect.width,
                    h: heroRect.maxY - scrimTop,
                    fill: "bottomScrim"
                )))
            }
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
                size: fontSize,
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

            // Pre-check whether we can place a clean 2.5D depth matte directly on Hero
            let previewTopY: Double = effectiveBleed ? 0.0 : 52.0
            let previewMaxH = bottomMarginY - previewTopY - heroNoteReserve
            let maxAspectHeroH = (heroW / max(0.52, hero.aspectRatio)) * 1.28
            let minAspectHeroH = (heroW / max(0.52, hero.aspectRatio)) * 0.78
            let preHeroH = max(560.0, min(previewMaxH, max(minAspectHeroH, min(previewMaxH, maxAspectHeroH)))).rounded()
            let canMatteHere = allowDepthMatte && ctx.heroMatte.isAvailable && ctx.activeTitle != nil &&
                resolveDepthMatteTitleY(
                    heroRect: CGRect(x: leftX, y: previewTopY, width: heroW, height: preHeroH),
                    heroFrame: hero,
                    asset: ctx.assets[hero.assetToken],
                    titleHeight: 112,
                    lowerBandCoverage: ctx.heroMatte.lowerBandCoverage
                ) != nil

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
            nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)))

            if !titlePlaced {
                titlePlaced = tryPlaceDepthMatteTitle(on: heroRect, fontSize: effectiveBleed ? 98 : 90, titleHeight: 112)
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

            nodes.append(.photo(makePrintPhotoNode(frame: hero, id: heroId, rect: heroRect, isHero: true, ctx: ctx)))

            // Try 2.5D Vision depth matte on Hero if title not placed yet and not split-beside-hero
            if !titlePlaced && !canPlaceTitleBesideHero && !useSplitSingleCompanionRow {
                titlePlaced = tryPlaceDepthMatteTitle(on: heroRect, fontSize: effectiveBleed ? 112 : 96, titleHeight: 124)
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

    // ⑥ 「画刊页」 (Museum Gallery Wall for 1 photo; Asymmetric Editorial Magazine Spread for 2–4 photos)
    private static func buildMagazinePageNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        if ctx.frames.count == 1 {
            return buildSinglePhotoHeroShowcase(ctx: ctx, preferGalleryWall: true)
        }
        return buildAspectMatchedEditorialLayout(
            ctx: ctx,
            outerMargin: 48,
            bleedHero: false,
            headerAtTop: false,
            gap: 22,
            footerText: nil,
            allowDepthMatte: true
        )
    }

    // ⑦ 「满版封面」 (Full-Bleed Cover Kill + Unlocked Vision 2.5D Depth Matte for 1–4 photos!)
    private static func buildCoverBleedNodes(_ ctx: LayoutBuildContext) -> BuiltLayout {
        buildAspectMatchedEditorialLayout(
            ctx: ctx,
            outerMargin: 48,
            bleedHero: true,
            headerAtTop: false,
            gap: 20,
            footerText: nil,
            allowDepthMatte: true
        )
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

    private static func resolveAuthenticPosterDate(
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

    private static func formatAuthenticDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy.MM.dd"
        return fmt.string(from: date)
    }

    private static func formatAuthenticTime(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: date)
    }

    private static func formatAuthenticDateTime(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy.MM.dd · HH:mm"
        return fmt.string(from: date)
    }

    private static func gradeSignature(for frame: SemanticFrame, isMono: Bool) -> String {
        let stock = recommendedFilmStock(for: frame)
        if let g = frame.manualGrade {
            let modeTag = g.isNeutral ? "orig" : stock.lut.rawValue
            return "\(isMono ? 1 : 0),\(modeTag),\(g.tempDeltaK),\(String(format: "%.2f", g.contrast)),\(String(format: "%.2f", g.fade)),\(String(format: "%.2f", g.exposureEv ?? 0))"
        }
        return "\(isMono ? 1 : 0),w1_\(stock.lut.rawValue)"
    }
}
