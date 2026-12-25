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
        case .posterTitle: return "写个画报标题"
        case .footNote: return "写句票根落款"
        }
    }

    public var placeholder: String {
        switch self {
        case .photoNote: return "比如当时说的一句话，清空即收起"
        case .posterTitle: return "留空则不印标题"
        case .footNote: return "留空则只保留简洁编号"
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
}

/// Pure on-device offline dynamic layout engine for user real photos.
/// Zero hardcoded demo stories, zero fabricated dates/places, 100% driven by real photo geometry,
/// `CollectionSceneBrief` (1,303-class Vision taxonomy + pet/human boxes + sanitized OCR),
/// dominant color palette, and user-pinned hero + photo-bound notes.
public enum RealPhotoArtboardEngine {
    public static let canvasWidth: Double = 1200
    public static let canvasHeight: Double = 1600

    // MARK: - Scene-Adaptive Routing via CollectionSceneBrief

    private static let petTaxonomyTokens: Set<String> = [
        "dog", "puppy", "canine", "hound", "terrier", "retriever", "corgi", "poodle",
        "husky", "shiba", "beagle", "bulldog", "collie", "dachshund", "pug", "spaniel",
        "cat", "kitten", "feline", "tabby", "siamese", "persian_cat", "pet", "animal",
        "rabbit", "bunny", "hamster", "guinea_pig", "paw", "whiskers", "snout", "fur",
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

    /// Deterministically maps `CollectionSceneBrief` + Vision pet/face boxes + real EXIF time chapters
    /// onto the best-fitting real-photo artboard layout (`小票单` / `萌宠记` / `打卡券` / `从头看` / `画刊页` / `这一刻`).
    public static func detectScene(
        frames: [SemanticFrame],
        localMetadata: [String: FrameLocalMetadata]
    ) -> RealPhotoSceneDetection {
        let eligible = frames.filter { !$0.isCulled }
        let target = eligible.isEmpty ? frames : eligible
        guard !target.isEmpty else { return .generalFallback }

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

        // 1. Direct Vision animal bounding boxes (`VNRecognizeAnimalsRequest` -> `.pet`)
        let petFrameCount = target.filter { frame in
            (localMetadata[frame.assetToken]?.detectedFaceBoxes ?? []).contains { $0.kind == .pet }
        }.count
        if petFrameCount > 0 {
            petScore += 1.45 + Double(min(3, petFrameCount - 1)) * 0.35
            petSignals.append("pet_box:\(petFrameCount)")
        }

        // 2. Aggregated 1,303-class Vision taxonomy labels from CollectionSceneBrief
        for tag in brief.topAggregatedLabels {
            let id = tag.identifier.lowercased()
            let parts = Set(id.split(separator: "_").map(String.init) + [id])
            let conf = max(0.15, min(1.0, tag.confidence))

            if !parts.isDisjoint(with: petTaxonomyTokens) {
                petScore += conf * 1.35
                if petSignals.count < 4 { petSignals.append(id) }
            }
            if !parts.isDisjoint(with: diningTaxonomyTokens) {
                diningScore += conf * 1.30
                if diningSignals.count < 4 { diningSignals.append(id) }
            }
            if !parts.isDisjoint(with: outingTaxonomyTokens) {
                outingScore += conf * 1.12
                if outingSignals.count < 4 { outingSignals.append(id) }
            }
        }

        // 3. Sanitized ambient signage / menu OCR cues inside CollectionSceneBrief
        for kw in brief.ocrKeywords {
            let lower = kw.lowercased()
            if diningOCRCues.contains(where: { lower.contains($0) }) {
                diningScore += 0.42
                if diningSignals.count < 4 { diningSignals.append("ocr:\(kw)") }
            }
            if outingOCRCues.contains(where: { lower.contains($0) }) {
                outingScore += 0.38
                if outingSignals.count < 4 { outingSignals.append("ocr:\(kw)") }
            }
        }

        // 4. Indoor warm lighting gently reinforces dining when food/table tags already exist
        let indoorCount = target.filter { $0.sceneCategory == .indoor }.count
        if diningScore >= 0.45 && indoorCount * 2 >= target.count {
            diningScore += 0.22
        }

        // 5. Real EXIF multi-stop chapters reinforce outing / chronological journey
        if chapters.count >= 2 {
            outingScore += 0.34 + Double(min(2, chapters.count - 2)) * 0.20
            outingSignals.append("chapters:\(chapters.count)")
        }

        let portraitFrames = target.filter { $0.containsPortrait == true || $0.sceneCategory == .portrait }.count
        let petFlaggedCount = target.filter {
            $0.containsPet == true || ((localMetadata[$0.assetToken]?.detectedFaceBoxes ?? []).contains { $0.kind == .pet })
        }.count
        if petFlaggedCount > 0 && petScore < 1.45 {
            petScore += 1.25 + Double(min(3, petFlaggedCount - 1)) * 0.35
            if !petSignals.contains(where: { $0.hasPrefix("pet_") }) {
                petSignals.append("pet_frame:\(petFlaggedCount)")
            }
        }

        // 5b. True outdoor / low-key night street series -> Darkroom 35mm Contact Sheet (`胶片印样`)
        let nightFrameCount = target.filter { $0.sceneCategory == .nightScene }.count
        if nightFrameCount >= 2 && nightFrameCount * 2 >= target.count {
            return RealPhotoSceneDetection(
                kind: .outing,
                recommendedLayout: .contactSheet,
                badgeText: "已识别夜色街拍 · 已选「胶片印样」",
                matchedSignals: ["night_scene:\(nightFrameCount)"],
                confidence: 0.90
            )
        }

        let allTagTokens = Set(target.flatMap { $0.semanticTags.map { $0.lowercased() } } + brief.topAggregatedLabels.map { $0.identifier.lowercased() })
        let savoryMealTokens: Set<String> = [
            "cuisine", "meal", "dish", "soup", "hotpot", "hot_pot", "pot_cooking",
            "cookware", "noodle", "ramen", "meat", "seafood", "barbecue", "grill", "steak", "pizza", "burger",
        ]
        let cafeBeverageTokens: Set<String> = [
            "coffee", "espresso", "latte", "cappuccino", "tea", "matcha", "drink", "liquid",
            "straw_drinking", "cup", "mug", "cafe", "dessert", "bakery", "pastry", "croissant",
        ]
        let hasMenuOCR = brief.ocrKeywords.contains { $0.lowercased().contains("menu") || $0.contains("菜单") }

        let bestSpecialized = max(petScore, diningScore, outingScore)
        let activationThreshold = 0.58

        if bestSpecialized >= activationThreshold {
            if petScore >= diningScore && petScore >= outingScore {
                let conf = min(0.99, petScore / 1.8)
                // Human portrait outing with a single cameo pet frame -> Wide-margin Polaroid (`白边拍立得`)
                if portraitFrames >= 1 && petFlaggedCount * 2 < target.count {
                    return RealPhotoSceneDetection(
                        kind: .outing,
                        recommendedLayout: .polaroidNote,
                        badgeText: "已识别草坪随拍 · 已选「白边拍立得」",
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
                // Cafe / drink / tabletop light series without heavy savory meal/menu cues -> Golden-ratio Diptych (`双联画册`)
                if target.count >= 2 && !hasMenuOCR && allTagTokens.isDisjoint(with: savoryMealTokens) && !allTagTokens.isDisjoint(with: cafeBeverageTokens) {
                    return RealPhotoSceneDetection(
                        kind: .dining,
                        recommendedLayout: .editorialDiptych,
                        badgeText: "已识别咖啡器物 · 已选「双联画册」",
                        matchedSignals: diningSignals,
                        confidence: conf
                    )
                }
                return RealPhotoSceneDetection(
                    kind: .dining,
                    recommendedLayout: .diningReceipt,
                    badgeText: "已识别美食聚餐 · 已选「小票单」",
                    matchedSignals: diningSignals,
                    confidence: conf
                )
            }
            // Outing / travel: >=3 distinct EXIF time chapters prefers chronological storyboard; all-wide urban landscape prefers Editorial Diptych; else check-in ticket!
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
            if target.count >= 2 && target.allSatisfy({ $0.aspectRatio >= 1.25 }) {
                return RealPhotoSceneDetection(
                    kind: .outing,
                    recommendedLayout: .editorialDiptych,
                    badgeText: "已识别宽幅街景 · 已选「双联画册」",
                    matchedSignals: outingSignals,
                    confidence: conf
                )
            }
            return RealPhotoSceneDetection(
                kind: .outing,
                recommendedLayout: .outingTicket,
                badgeText: "已识别漫游打卡 · 已选「打卡券」",
                matchedSignals: outingSignals,
                confidence: conf
            )
        }

        // 6. Portrait / group portrait check from CollectionSceneBrief peopleDistribution
        if brief.maxPeopleBucket == .smallGroup || brief.maxPeopleBucket == .crowd {
            return RealPhotoSceneDetection(
                kind: .portrait,
                recommendedLayout: .thisMoment,
                badgeText: "已识别同行合影 · 已选「这一刻」",
                matchedSignals: ["people:\(brief.maxPeopleBucket.rawValue)"],
                confidence: 0.72
            )
        }
        if portraitFrames * 2 >= target.count && portraitFrames > 0 {
            let heroRatio = target.first?.aspectRatio ?? 1.0
            if heroRatio <= 0.82 {
                return RealPhotoSceneDetection(
                    kind: .portrait,
                    recommendedLayout: .coverBleed,
                    badgeText: "已识别竖幅人像 · 已选「满版封面」",
                    matchedSignals: ["portrait:\(portraitFrames)"],
                    confidence: 0.74
                )
            }
            return RealPhotoSceneDetection(
                kind: .portrait,
                recommendedLayout: .magazinePage,
                badgeText: "已识别人像画面 · 已选「画刊页」",
                matchedSignals: ["portrait:\(portraitFrames)"],
                confidence: 0.68
            )
        }

        return .generalFallback
    }

    // MARK: - Selection Helpers

    /// Picks 1...4 photos for the primary artboard poster.
    /// Always preserves a user-pinned hero and never silently drops 2...4 readable user-picked photos.
    public static func selectPosterFrames(
        from snapshot: FolioSnapshot,
        draft: RealPhotoArtboardDraft
    ) -> (frames: [SemanticFrame], heroToken: String) {
        let eligible = snapshot.eligibleFrames
        guard !eligible.isEmpty else { return ([], "") }
        let byToken = Dictionary(uniqueKeysWithValues: eligible.map { ($0.assetToken, $0) })

        // Determine authoritative hero token (user pinned hero always wins)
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

        // Respect explicit user-edited poster token order when valid
        var chosen: [SemanticFrame] = []
        var seen = Set<String>()

        if !draft.selectedTokens.isEmpty {
            for token in draft.selectedTokens where chosen.count < 4 {
                if let frame = byToken[token], seen.insert(token).inserted {
                    chosen.append(frame)
                }
            }
            // Ensure pinned hero is always included
            if !seen.contains(heroToken), let heroFrame = byToken[heroToken] {
                if chosen.count >= 4 {
                    chosen[chosen.count - 1] = heroFrame
                } else {
                    chosen.insert(heroFrame, at: 0)
                }
                seen.insert(heroToken)
            }
            // If user has <= 4 eligible photos, include any newly added readable ones up to 4
            if eligible.count <= 4 {
                for frame in eligible where chosen.count < 4 && seen.insert(frame.assetToken).inserted {
                    chosen.append(frame)
                }
            }
        } else if eligible.count <= 4 {
            // Preserve exact user selection order for 1...4 photos (never silently drop!)
            chosen = eligible
        } else {
            // >4 photos: pick hero + 3 highest-quality distinct frames, preserving original relative order
            if let heroFrame = byToken[heroToken] {
                chosen.append(heroFrame)
                seen.insert(heroToken)
            }
            let rankedOthers = eligible
                .filter { !seen.contains($0.assetToken) }
                .sorted { a, b in
                    let scoreA = candidateVisualScore(a, meta: snapshot.frameLocalMetadata[a.assetToken])
                    let scoreB = candidateVisualScore(b, meta: snapshot.frameLocalMetadata[b.assetToken])
                    return scoreA > scoreB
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
            // Re-sort selected 4 into their original input order for coherent reading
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
        let (selectedFrames, heroToken) = selectPosterFrames(from: snapshot, draft: draft)
        guard !selectedFrames.isEmpty,
              let heroFrame = selectedFrames.first(where: { $0.assetToken == heroToken }) ?? selectedFrames.first
        else {
            return nil
        }

        // Build real asset metadata for each selected photo
        var assets: [String: ArtboardAssetMeta] = [:]
        var hashParts: [String] = []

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
                if ratio >= 1 {
                    return CGSize(width: 1600, height: (1600.0 / ratio).rounded())
                } else {
                    return CGSize(width: (1600.0 * ratio).rounded(), height: 1600)
                }
            }()

            // Reuse cached Vision face/pet boxes from analysis stage (never silently dropped)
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

        // Authentic capture date (ONLY when verified reliable EXIF timestamp exists; never fabricated!)
        let authenticDate: Date? = resolveAuthenticPosterDate(
            frames: selectedFrames,
            heroToken: heroFrame.assetToken,
            localMetadata: snapshot.frameLocalMetadata,
            assetStore: assetStore
        )

        // Derive photo-grounded paper, ink & accent palette
        let paletteSpec = derivePalette(
            from: selectedFrames,
            toneVariantIndex: draft.toneVariantIndex,
            layoutKind: layoutKind
        )

        // Optional user-written title & footnote (never fabricate placeholder copy!)
        let userTitle: String? = {
            if let custom = draft.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
                return custom
            }
            if let anchor = snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines), !anchor.isEmpty {
                return anchor
            }
            return nil
        }()

        let userFootNote: String? = {
            let trimmed = draft.customFootNote?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }()

        let notesByToken: [String: String] = draft.notesByAssetToken.reduce(into: [:]) { acc, pair in
            let cleaned = pair.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                acc[pair.key] = cleaned
            }
        }

        var photoNodeTokenMap: [String: String] = [:]
        var textNodeBindingMap: [String: ArtboardEditableTextTarget] = [:]
        let nodes: [ArtboardNode]
        let direction: ArtboardDirection

        switch layoutKind {
        case .thisMoment:
            let built = buildThisMomentNodes(
                frames: selectedFrames,
                heroFrame: heroFrame,
                assets: assets,
                snapshot: snapshot,
                paletteSpec: paletteSpec,
                userTitle: userTitle,
                userFootNote: userFootNote,
                authenticDate: authenticDate,
                notesByToken: notesByToken
            )
            nodes = built.nodes
            photoNodeTokenMap = built.photoMap
            textNodeBindingMap = built.textMap
            direction = ArtboardDirection(
                title: "这一刻",
                concept: "以选定主角为核心的大画幅纪念页与票根落款",
                voice: "克制诚实",
                why: heroFrame.aspectRatio > 1.12
                    ? "主角为横幅画面，横向舒展给足呼吸空间，其余片段沿底缘承接"
                    : "主角为竖幅画面，纵向立住主视觉，其余片段沿侧栏自然排列",
                axes: ArtboardDirectionAxes(
                    layout: heroFrame.aspectRatio > 1.12 ? "横幅主角+底栏片段" : "竖幅主角+右侧分栏",
                    palette: paletteSpec.name,
                    type: "宋体标题 + 苹方旁注 + 等宽编号",
                    material: paletteSpec.materialLabel,
                    density: selectedFrames.count <= 2 ? .airy : .balanced,
                    voice: "私密手记"
                )
            )

        case .diningReceipt:
            let built = buildDiningReceiptNodes(
                frames: selectedFrames,
                heroFrame: heroFrame,
                assets: assets,
                snapshot: snapshot,
                paletteSpec: paletteSpec,
                userTitle: userTitle,
                userFootNote: userFootNote,
                authenticDate: authenticDate,
                notesByToken: notesByToken
            )
            nodes = built.nodes
            photoNodeTokenMap = built.photoMap
            textNodeBindingMap = built.textMap
            direction = ArtboardDirection(
                title: "小票单",
                concept: "热敏锯齿纸带承载真实餐桌影像、光学记录明细与骑缝圆章",
                voice: "烟火实录",
                why: "基于本机美食聚餐场景识别，以锯齿热敏纸带与等宽清单呈现真实画面，不编造任何菜名与店名",
                axes: ArtboardDirectionAxes(
                    layout: "热敏锯齿纸带 · 主角出片 + 实拍清单 + 条码圆章",
                    palette: paletteSpec.name,
                    type: "宋体店招 + 等宽热敏明细",
                    material: "热敏纸带",
                    density: .balanced,
                    voice: "餐桌存根"
                )
            )

        case .petJournal:
            let built = buildPetJournalNodes(
                frames: selectedFrames,
                heroFrame: heroFrame,
                assets: assets,
                snapshot: snapshot,
                paletteSpec: paletteSpec,
                userTitle: userTitle,
                userFootNote: userFootNote,
                authenticDate: authenticDate,
                notesByToken: notesByToken
            )
            nodes = built.nodes
            photoNodeTokenMap = built.photoMap
            textNodeBindingMap = built.textMap
            direction = ArtboardDirection(
                title: "萌宠记",
                concept: "活页孔点阵手账纸、和纸胶带拍立得与护脸防裁爪印",
                voice: "温柔手账",
                why: "基于本机宠物识别框自动开启 R1 护脸防裁，用拍立得宽白边与楷体手写旁注留住神态",
                axes: ArtboardDirectionAxes(
                    layout: "活页手账 · 和纸胶带拍立得拼贴",
                    palette: paletteSpec.name,
                    type: "楷体手写 + 等宽编号",
                    material: "活页点阵手账纸",
                    density: selectedFrames.count <= 2 ? .airy : .balanced,
                    voice: "日常观察"
                )
            )

        case .outingTicket:
            let built = buildOutingTicketNodes(
                frames: selectedFrames,
                heroFrame: heroFrame,
                assets: assets,
                snapshot: snapshot,
                paletteSpec: paletteSpec,
                userTitle: userTitle,
                userFootNote: userFootNote,
                authenticDate: authenticDate,
                notesByToken: notesByToken
            )
            nodes = built.nodes
            photoNodeTokenMap = built.photoMap
            textNodeBindingMap = built.textMap
            direction = ArtboardDirection(
                title: "打卡券",
                concept: "带侧边半圆齿孔的漫游通行票根、机位序号与打卡圆章",
                voice: "漫游纪行",
                why: "把一次外出的实拍机位整理成可撕副券的纪念入场票，只印真实时间与实采色板",
                axes: ArtboardDirectionAxes(
                    layout: heroFrame.aspectRatio > 1.12 ? "宽幅主景+机位分格+齿孔副券" : "竖幅主景+侧栏机位+齿孔副券",
                    palette: paletteSpec.name,
                    type: "紧凑无衬线票头 + 宋体标题 + 等宽机位号",
                    material: "厚卡齿孔票纸",
                    density: .balanced,
                    voice: "现场票根"
                )
            )

        case .fromStart:
            let built = buildFromStartNodes(
                frames: selectedFrames,
                heroFrame: heroFrame,
                assets: assets,
                snapshot: snapshot,
                paletteSpec: paletteSpec,
                userTitle: userTitle,
                authenticDate: authenticDate,
                notesByToken: notesByToken
            )
            nodes = built.nodes
            photoNodeTokenMap = built.photoMap
            textNodeBindingMap = built.textMap
            direction = ArtboardDirection(
                title: "从头看",
                concept: "按真实先后展开的连续分镜手记，在主角那一格放大停顿",
                voice: "叙事分镜",
                why: "保留完整先后顺序，把视觉停顿留给选定的主角那一格",
                axes: ArtboardDirectionAxes(
                    layout: "时间线连续分镜 · 主角停顿放大",
                    palette: paletteSpec.name,
                    type: "苹方正文 + 等宽序号",
                    material: paletteSpec.materialLabel,
                    density: .balanced,
                    voice: "胶片分镜"
                )
            )

        case .magazinePage:
            let built = buildMagazinePageNodes(
                frames: selectedFrames,
                heroFrame: heroFrame,
                assets: assets,
                snapshot: snapshot,
                paletteSpec: paletteSpec,
                userTitle: userTitle,
                authenticDate: authenticDate,
                notesByToken: notesByToken
            )
            nodes = built.nodes
            photoNodeTokenMap = built.photoMap
            textNodeBindingMap = built.textMap
            direction = ArtboardDirection(
                title: "画刊页",
                concept: selectedFrames.count == 1
                    ? (heroFrame.aspectRatio > 1.12 ? "电影宽幅剧照页" : "画刊封面页")
                    : (paletteSpec.prefersPolaroid ? "拍立得手账拼贴" : "画刊双栏编排"),
                voice: "画刊出版",
                why: "按照片横竖比例与实采色板自动匹配纸感与装帧结构",
                axes: ArtboardDirectionAxes(
                    layout: selectedFrames.count == 1 ? "单图画刊" : (paletteSpec.prefersPolaroid ? "拍立得手账" : "双栏画刊"),
                    palette: paletteSpec.name,
                    type: "得意黑 + Instrument Serif + JetBrains Mono",
                    material: paletteSpec.materialLabel,
                    density: selectedFrames.count == 1 ? .airy : .balanced,
                    voice: "编辑室"
                )
            )

        case .coverBleed:
            let built = buildCoverBleedNodes(
                frames: selectedFrames,
                heroFrame: heroFrame,
                assets: assets,
                snapshot: snapshot,
                paletteSpec: paletteSpec,
                userTitle: userTitle,
                userFootNote: userFootNote,
                authenticDate: authenticDate,
                notesByToken: notesByToken
            )
            nodes = built.nodes
            photoNodeTokenMap = built.photoMap
            textNodeBindingMap = built.textMap
            direction = ArtboardDirection(
                title: "满版封面",
                concept: "高冲击满幅出血主视觉配得意黑刊头、Instrument Serif 期号与等宽光学边注",
                voice: "先锋刊物",
                why: "以大尺度出血画面建立小红书首图第一眼冲击力，底缘保留干净呼吸纸白承接期号与副图",
                axes: ArtboardDirectionAxes(
                    layout: selectedFrames.count == 1 ? "1200x1600 满幅出血封面" : "72% 顶部出血主图 + 压边白框附图带",
                    palette: paletteSpec.name,
                    type: "SmileySans 得意黑 + InstrumentSerif + JetBrainsMono",
                    material: paletteSpec.materialLabel,
                    density: selectedFrames.count == 1 ? .airy : .balanced,
                    voice: "杂志首封"
                )
            )

        case .polaroidNote:
            let built = buildPolaroidNoteNodes(
                frames: selectedFrames,
                heroFrame: heroFrame,
                assets: assets,
                snapshot: snapshot,
                paletteSpec: paletteSpec,
                userTitle: userTitle,
                userFootNote: userFootNote,
                authenticDate: authenticDate,
                notesByToken: notesByToken
            )
            nodes = built.nodes
            photoNodeTokenMap = built.photoMap
            textNodeBindingMap = built.textMap
            direction = ArtboardDirection(
                title: "白边拍立得",
                concept: "宽底白边相纸、微倾叠放阴影与和纸胶带边注",
                voice: "纸上手记",
                why: "利用宽底白边相纸建立超过 26% 的自然呼吸留白，让日常随手拍脱离生硬网格拥有实体冲印质感",
                axes: ArtboardDirectionAxes(
                    layout: "宽底宝丽来相纸 · 非对称微倾叠放",
                    palette: paletteSpec.name,
                    type: "InstrumentSerif 斜体编号 + SmileySans + 楷体边注",
                    material: "绒面冲印相纸",
                    density: .airy,
                    voice: "冲印边注"
                )
            )

        case .editorialDiptych:
            let built = buildEditorialDiptychNodes(
                frames: selectedFrames,
                heroFrame: heroFrame,
                assets: assets,
                snapshot: snapshot,
                paletteSpec: paletteSpec,
                userTitle: userTitle,
                userFootNote: userFootNote,
                authenticDate: authenticDate,
                notesByToken: notesByToken
            )
            nodes = built.nodes
            photoNodeTokenMap = built.photoMap
            textNodeBindingMap = built.textMap
            direction = ArtboardDirection(
                title: "双联画册",
                concept: "黄金分割主副尺度对撞、0.8pt 极细版心线与超 28% 画册级留白",
                voice: "独立画册",
                why: "以大幅主画面对撞紧凑局部特写，拉开图文尺度反差与呼吸感",
                axes: ArtboardDirectionAxes(
                    layout: "黄金分割对页 · 大小尺度反差 + 极细版心线",
                    palette: paletteSpec.name,
                    type: "InstrumentSerif 期号 + SmileySans + JetBrainsMono 印张标",
                    material: paletteSpec.materialLabel,
                    density: .airy,
                    voice: "画册对页"
                )
            )

        case .contactSheet:
            let built = buildContactSheetNodes(
                frames: selectedFrames,
                heroFrame: heroFrame,
                assets: assets,
                snapshot: snapshot,
                paletteSpec: paletteSpec,
                userTitle: userTitle,
                userFootNote: userFootNote,
                authenticDate: authenticDate,
                notesByToken: notesByToken
            )
            nodes = built.nodes
            photoNodeTokenMap = built.photoMap
            textNodeBindingMap = built.textMap
            direction = ArtboardDirection(
                title: "胶片印样",
                concept: "暗房 35mm 接触印样底版、片边编号刻度与红铅笔勾片圆圈",
                voice: "暗房印样",
                why: "用暗房印样黑底与红铅笔勾片赋予日常连拍强烈的摄影师选片叙事感",
                axes: ArtboardDirectionAxes(
                    layout: "暗房接触印样 · 放大勾片主格 + 底片条带",
                    palette: paletteSpec.name,
                    type: "JetBrainsMono 片边码 + SmileySans 印样头",
                    material: "暗房银盐印样纸",
                    density: .balanced,
                    voice: "暗房选片"
                )
            )
        }

        let designSystem = buildDesignSystem(for: paletteSpec)
        let docId = "real_\(snapshot.tripId)_\(layoutKind.rawValue)_r\(snapshot.projectRevision)_t\(draft.toneVariantIndex)"
        let document = ArtboardDocument(
            id: docId,
            direction: direction,
            canvas: ArtboardCanvas(
                width: canvasWidth,
                height: canvasHeight,
                publishMode: .carousel34,
                background: "paper",
                safeInset: 48
            ),
            designSystem: designSystem,
            nodes: nodes
        )

        let rawSig = (hashParts + [draft.draftSignature, heroFrame.assetToken, userTitle ?? "", paletteSpec.name]).joined(separator: "||")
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
            photoNodeTokenMap: photoNodeTokenMap,
            textNodeBindingMap: textNodeBindingMap,
            cacheKey: cacheKey,
            usesAuthenticDate: authenticDate != nil,
            usedToneName: paletteSpec.name,
            detectedScene: detectedScene,
            bindContext: .empty,
            isDirectorCurated: false
        )
    }

    /// Hydrates a streamed/curated free-form `foliozero.artboard/1.0` document with on-device pixel sizes,
    /// cached Vision `.human`/`.pet` face bounding boxes, local darkroom grades, user light-edits, and authentic EXIF `bind` context.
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
                    if p.role == .hero && p.matte != .person && primaryHeroToken == nil {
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

        // Inject any user-added photo-bound notes on top of free-form layouts (R2/R3/R4 will solve collision & contrast!)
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
            isDirectorCurated: true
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

    /// Exports a strictly verified 1200x1600 Display P3 JPEG for a personal real-photo artboard.
    /// Rejects any missing/undecodable photo or unresolved R1 violation so bad files NEVER reach Photos or Share.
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

    /// Builds hydrated R1–R4-ready `RealPhotoArtboardOutput` pages for an active multi-page `curatedArtboardDeck`.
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

    /// Exports every page of `curatedArtboardDeck` as a strictly verified 1200x1600 Display P3 JPEG.
    /// Fails closed if any page has missing/undecodable assets or unresolved R1 violations.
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

    // MARK: - Interactive Hit-Testing (Normalized 0...1 View Point -> Canvas 1200x1600)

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
                    // Generous 18pt hit padding in 1200x1600 canvas space for comfortable finger taps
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

    /// Returns canvas-space rects for every photo node keyed by assetToken (for X-Ray peek & copper pin badge).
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
                    guard let id = p.id, let token = tokenMap[id] else { continue }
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

    // MARK: - Palette Derivation (100% Grounded in Real Photo Pixels)

    private struct DerivedPaletteSpec {
        let name: String
        let materialLabel: String
        let isDark: Bool
        let prefersPolaroid: Bool
        let paperHex: String
        let cardHex: String
        let tapeHex: String
        let inkHex: String
        let mutedHex: String
        let ruleHex: String
        let accentHex: String
        let swatchHexes: [String]
        let textureKind: ArtboardTextureKind
    }

    private static func derivePalette(
        from frames: [SemanticFrame],
        toneVariantIndex: Int,
        layoutKind: RealPhotoArtboardLayoutKind
    ) -> DerivedPaletteSpec {
        let allHexes = frames.flatMap(\.dominantPalette)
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

        let avgWarm = count > 0 ? warmSum / count : 0.05
        let avgLum = count > 0 ? lumSum / count : 0.35
        let lowKeyCount = frames.filter { $0.toneProfile?.keyMood == .lowKey || $0.sceneCategory == .nightScene }.count
        let portraitCount = frames.filter { $0.containsPortrait == true }.count
        let isWarmMood = avgWarm >= 0.02
        let isDarkMood = lowKeyCount * 2 >= max(1, frames.count) || avgLum < 0.14

        let variant = ((toneVariantIndex % 3) + 3) % 3
        let useDark: Bool = {
            if variant == 2 { return true }
            if variant == 1 { return false }
            if layoutKind == .contactSheet { return true }
            // Keep thermal receipt, pet journal, polaroid & diptych crisp light paper on variant 0 unless explicitly toggled to dark (variant 2)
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
        let textureKind: ArtboardTextureKind

        if useDark {
            paperHex = isWarmMood ? "#191715" : "#14171B"
            cardHex = isWarmMood ? "#24211D" : "#1E2228"
            tapeHex = "#C69C6D"
            inkHex = "#F3EFE8"
            mutedHex = "#B3AEA5"
            ruleHex = "#3D3832"
            name = isWarmMood ? "暗房暖炭" : "夜色画廊"
            materialLabel = "哑光暗房纸"
            textureKind = .filmGrain
        } else if layoutKind == .diningReceipt && variant == 0 {
            paperHex = "#EAE4D9"
            cardHex = "#FCFBF7"
            tapeHex = "#D8B384"
            inkHex = "#1E1C1A"
            mutedHex = "#635D55"
            ruleHex = "#D4CCC0"
            name = "热敏原浆"
            materialLabel = "热敏纸带"
            textureKind = .newsprint
        } else if layoutKind == .petJournal && variant == 0 {
            paperHex = "#F3ECE0"
            cardHex = "#FFFDF8"
            tapeHex = "#E4BE8E"
            inkHex = "#2A231D"
            mutedHex = "#6B6054"
            ruleHex = "#DED4C3"
            name = "奶油活页"
            materialLabel = "点阵手账纸"
            textureKind = .paperFiber
        } else if variant == 1 || !isWarmMood {
            paperHex = "#ECEFEA"
            cardHex = "#FAFAF8"
            tapeHex = "#B7C6BC"
            inkHex = "#1C2024"
            mutedHex = "#586069"
            ruleHex = "#CFD4CC"
            name = "矿石棉纸"
            materialLabel = "冷白棉纸"
            textureKind = .linen
        } else {
            paperHex = "#F5F0E6"
            cardHex = "#FCF9F2"
            tapeHex = "#DFB98B"
            inkHex = "#231E19"
            mutedHex = "#685E53"
            ruleHex = "#DDD4C5"
            name = "温润宣纸"
            materialLabel = "微纹暖纸"
            textureKind = .paperFiber
        }

        // Adapt real photo accent color so it meets WCAG >= 4.5:1 against both paper and card ground
        let cardCol = ArtboardColor.parse(cardHex) ?? .white
        let rawAccent = bestAccentColor ?? (useDark
            ? ArtboardColor(space: .displayP3, r: 0.86, g: 0.65, b: 0.41)
            : ArtboardColor(space: .displayP3, r: 0.72, g: 0.30, b: 0.20))
        let safeAccent: ArtboardColor = {
            if ArtboardColor.contrastRatio(rawAccent.relativeLuminance, cardCol.relativeLuminance) >= 4.6 {
                return rawAccent
            }
            if let adj = rawAccent.adjustedForContrast(against: cardCol.relativeLuminance, targetRatio: 4.8) {
                return adj.color
            }
            return ArtboardColor.parse(useDark ? "#E0AD72" : "#963B24") ?? rawAccent
        }()

        return DerivedPaletteSpec(
            name: name,
            materialLabel: materialLabel,
            isDark: useDark,
            prefersPolaroid: !useDark && (isWarmMood || portraitCount > 0),
            paperHex: paperHex,
            cardHex: cardHex,
            tapeHex: tapeHex,
            inkHex: inkHex,
            mutedHex: mutedHex,
            ruleHex: ruleHex,
            accentHex: safeAccent.cssString,
            swatchHexes: swatches,
            textureKind: textureKind
        )
    }

    private static func buildDesignSystem(for spec: DerivedPaletteSpec) -> ArtboardDesignSystem {
        let symbols: [String: ArtboardNode] = [
            "tape": .group(ArtboardGroupNode(
                role: .decor,
                children: [
                    .rect(ArtboardRectNode(
                        opacity: 0.58,
                        role: .decor,
                        x: -56,
                        y: -14,
                        w: 112,
                        h: 28,
                        r: 3,
                        fill: "currentColor"
                    )),
                    .line(ArtboardLineNode(
                        opacity: 0.45,
                        role: .decor,
                        x1: -44,
                        y1: 0,
                        x2: 44,
                        y2: 0,
                        stroke: "card",
                        strokeWidth: 1.5,
                        dash: [5, 5]
                    )),
                ]
            )),
            "paw": .group(ArtboardGroupNode(
                role: .decor,
                children: [
                    .ellipse(ArtboardEllipseNode(role: .decor, cx: 0, cy: 8, rx: 14, ry: 11, fill: "currentColor")),
                    .ellipse(ArtboardEllipseNode(role: .decor, cx: -15, cy: -8, rx: 5.5, ry: 7.5, fill: "currentColor")),
                    .ellipse(ArtboardEllipseNode(role: .decor, cx: -5, cy: -14, rx: 5.5, ry: 7.8, fill: "currentColor")),
                    .ellipse(ArtboardEllipseNode(role: .decor, cx: 6, cy: -14, rx: 5.5, ry: 7.8, fill: "currentColor")),
                    .ellipse(ArtboardEllipseNode(role: .decor, cx: 16, cy: -8, rx: 5.5, ry: 7.5, fill: "currentColor")),
                ]
            )),
            "receiptStamp": .group(ArtboardGroupNode(
                role: .decor,
                children: [
                    .ellipse(ArtboardEllipseNode(
                        opacity: 0.82,
                        role: .decor,
                        cx: 0,
                        cy: 0,
                        rx: 56,
                        ry: 56,
                        fill: "none",
                        stroke: "currentColor",
                        strokeWidth: 3
                    )),
                    .ellipse(ArtboardEllipseNode(
                        opacity: 0.72,
                        role: .decor,
                        cx: 0,
                        cy: 0,
                        rx: 45,
                        ry: 45,
                        fill: "none",
                        stroke: "currentColor",
                        strokeWidth: 1.5,
                        dash: [6, 5]
                    )),
                    .path(ArtboardPathNode(
                        opacity: 0.85,
                        role: .decor,
                        d: "M 0 -18 Q 3 -3 18 0 Q 3 3 0 18 Q -3 3 -18 0 Q -3 -3 0 -18 Z",
                        fill: "currentColor"
                    )),
                ]
            )),
            "spark": .path(ArtboardPathNode(
                role: .decor,
                d: "M 0 -14 Q 2.2 -2.2 14 0 Q 2.2 2.2 0 14 Q -2.2 2.2 -14 0 Q -2.2 -2.2 0 -14 Z",
                fill: "currentColor"
            )),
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
            ],
            fonts: [
                // Bundled SIL OFL-1.1 magazine display & archival mono fonts + CJK serif/handwriting harmony
                "title": ArtboardFontStyle(family: .SmileySans, weight: .bold, size: 56, letterSpacing: 1.6, lineHeight: 1.20, fill: "ink"),
                "masthead": ArtboardFontStyle(family: .SmileySans, weight: .bold, size: 72, letterSpacing: 2.0, lineHeight: 1.15, fill: "ink"),
                "serifTitle": ArtboardFontStyle(family: .SongtiSC, weight: .bold, size: 50, letterSpacing: 1.8, lineHeight: 1.24, fill: "ink"),
                "latinDisplay": ArtboardFontStyle(family: .InstrumentSerif, weight: .regular, size: 72, letterSpacing: 1.2, lineHeight: 1.08, fill: "ink"),
                "latinItalic": ArtboardFontStyle(family: .InstrumentSerif, weight: .regular, italic: true, size: 34, letterSpacing: 0.8, lineHeight: 1.16, fill: "accent"),
                "handTitle": ArtboardFontStyle(family: .KaitiSC, weight: .bold, size: 46, letterSpacing: 1.4, lineHeight: 1.24, fill: "ink"),
                "subtitle": ArtboardFontStyle(family: .PingFangSC, weight: .medium, size: 25, letterSpacing: 0.6, lineHeight: 1.36, fill: "ink"),
                "note": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 24, letterSpacing: 0.4, lineHeight: 1.40, fill: "ink"),
                "handNote": ArtboardFontStyle(family: .KaitiSC, weight: .regular, size: 24, letterSpacing: 0.5, lineHeight: 1.38, fill: "ink"),
                "caption": ArtboardFontStyle(family: .PingFangSC, weight: .regular, size: 22, letterSpacing: 0.4, lineHeight: 1.36, fill: "muted"),
                "kicker": ArtboardFontStyle(family: .SmileySans, weight: .regular, size: 22, letterSpacing: 2.4, lineHeight: 1.20, fill: "accent"),
                "mono": ArtboardFontStyle(family: .JetBrainsMono, weight: .regular, size: 20, letterSpacing: 1.4, lineHeight: 1.24, fill: "muted"),
                "receiptMono": ArtboardFontStyle(family: .JetBrainsMono, weight: .regular, size: 19, letterSpacing: 1.0, lineHeight: 1.28, fill: "ink"),
                "monoAccent": ArtboardFontStyle(family: .JetBrainsMono, weight: .bold, size: 21, letterSpacing: 1.8, lineHeight: 1.20, fill: "accent"),
            ],
            symbols: symbols,
            textures: [
                ArtboardCanvasTexture(
                    kind: spec.textureKind,
                    intensity: spec.isDark ? 0.16 : 0.22,
                    seed: 17,
                    layer: .under
                ),
            ]
        )
    }

    // MARK: - Shared Layout Output

    private struct BuiltLayout {
        let nodes: [ArtboardNode]
        let photoMap: [String: String]
        let textMap: [String: ArtboardEditableTextTarget]
    }

    // MARK: - Layout ①: 「这一刻」 (Hero-led Commemorative Sheet + Supporting Fragments + Ticket Stub)

    private static func buildThisMomentNodes(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        paletteSpec: DerivedPaletteSpec,
        userTitle: String?,
        userFootNote: String?,
        authenticDate: Date?,
        notesByToken: [String: String]
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let others = frames.filter { $0.assetToken != heroFrame.assetToken }
        let heroIndexOneBased = (frames.firstIndex(where: { $0.assetToken == heroFrame.assetToken }) ?? 0) + 1
        let isLandscapeHero = heroFrame.aspectRatio > 1.12

        var contentTopY: Double = 64
        if userTitle != nil || authenticDate != nil {
            if let title = userTitle {
                let titleId = "poster::title"
                nodes.append(.text(ArtboardTextNode(
                    id: titleId,
                    role: .title,
                    x: 68,
                    y: 56,
                    w: authenticDate != nil ? 760 : 1064,
                    h: 68,
                    text: title,
                    style: "title",
                    align: .start,
                    vAlign: .middle,
                    maxLines: 1,
                    minScale: 0.65
                )))
                textMap[titleId] = .posterTitle
            }
            if let date = authenticDate {
                nodes.append(.text(ArtboardTextNode(
                    id: "meta::date_top",
                    role: .label,
                    x: 848,
                    y: 72,
                    w: 284,
                    h: 36,
                    text: formatAuthenticDate(date),
                    style: "mono",
                    align: .end,
                    vAlign: .middle,
                    maxLines: 1
                )))
            }
            contentTopY = 144
        }

        let ticketTopY: Double = 1408
        let usableBottomY: Double = 1378
        let usableH = usableBottomY - contentTopY

        let heroNote = notesByToken[heroFrame.assetToken]
        let heroId = "photo::\(heroFrame.assetToken)"
        photoMap[heroId] = heroFrame.assetToken

        func makePhotoNode(frame: SemanticFrame, id: String, rect: CGRect, radius: Double = 6, isHero: Bool = false) -> ArtboardPhotoNode {
            let hasFaces = !(assets[frame.assetToken]?.faces.isEmpty ?? true)
            return ArtboardPhotoNode(
                id: id,
                role: isHero ? .hero : .support,
                x: rect.minX,
                y: rect.minY,
                w: rect.width,
                h: rect.height,
                asset: frame.assetToken,
                mask: ArtboardPhotoMask(shape: radius > 0 ? .roundedRect : .rect, radius: radius),
                cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken)),
                shadow: ArtboardShadow(dx: 0, dy: 8, blur: 20, color: "#000000", opacity: paletteSpec.isDark ? 0.36 : 0.10)
            )
        }

        func appendNote(_ text: String, forToken token: String, rect: CGRect, align: ArtboardTextAlign = .start) {
            let noteId = "note::\(token)"
            nodes.append(.text(ArtboardTextNode(
                id: noteId,
                role: .caption,
                x: rect.minX,
                y: rect.minY,
                w: rect.width,
                h: rect.height,
                text: text,
                style: "note",
                align: align,
                vAlign: .top,
                maxLines: 2
            )))
            textMap[noteId] = .photoNote(assetToken: token)
        }

        switch frames.count {
        case 1:
            if isLandscapeHero {
                let heroH = min(760, usableH - (heroNote != nil ? 120 : 40))
                let heroY = contentTopY + max(0, (usableH - heroH - (heroNote != nil ? 96 : 0)) * 0.45)
                let heroRect = CGRect(x: 68, y: heroY, width: 1064, height: heroH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: 110, y: heroRect.maxY + 28, width: 980, height: 84), align: .center)
                }
            } else {
                let noteReserve: Double = heroNote != nil ? 96 : 0
                let heroH = min(1160, usableH - noteReserve)
                let heroW = min(980, heroH * max(0.68, min(0.95, heroFrame.aspectRatio)))
                let heroX = (canvasWidth - heroW) * 0.5
                let heroY = contentTopY + max(0, (usableH - heroH - noteReserve) * 0.42)
                let heroRect = CGRect(x: heroX, y: heroY, width: heroW, height: heroH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: heroX, y: heroRect.maxY + 24, width: heroW, height: 76), align: .center)
                }
            }

        case 2:
            let second = others[0]
            let secondId = "photo::\(second.assetToken)"
            photoMap[secondId] = second.assetToken
            let secondNote = notesByToken[second.assetToken]

            if isLandscapeHero {
                let heroNoteH: Double = heroNote != nil ? 62 : 0
                let heroH = min(690, usableH * 0.56)
                let heroRect = CGRect(x: 68, y: contentTopY, width: 1064, height: heroH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: 68, y: heroRect.maxY + 14, width: 1064, height: 48), align: .start)
                }

                let rowY = heroRect.maxY + 24 + heroNoteH
                let remH = max(280, usableBottomY - rowY)
                let secondW = secondNote != nil ? 620.0 : 720.0
                let secondRect = CGRect(x: 68, y: rowY, width: secondW, height: remH)
                nodes.append(.photo(makePhotoNode(frame: second, id: secondId, rect: secondRect)))
                if let note = secondNote {
                    appendNote(note, forToken: second.assetToken, rect: CGRect(x: secondRect.maxX + 32, y: rowY + 12, width: 1132 - (secondRect.maxX + 32), height: min(180, remH - 12)), align: .start)
                }
            } else {
                let heroNoteH: Double = heroNote != nil ? 76 : 0
                let heroRect = CGRect(x: 68, y: contentTopY, width: 642, height: usableH - heroNoteH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: 68, y: heroRect.maxY + 16, width: 642, height: 64), align: .start)
                }

                let sideX: Double = 738
                let sideW: Double = 394
                let sideH = min(560, usableH * 0.52)
                let sideRect = CGRect(x: sideX, y: contentTopY + 48, width: sideW, height: sideH)
                nodes.append(.photo(makePhotoNode(frame: second, id: secondId, rect: sideRect)))
                if let note = secondNote {
                    appendNote(note, forToken: second.assetToken, rect: CGRect(x: sideX, y: sideRect.maxY + 20, width: sideW, height: 120), align: .start)
                }
            }

        case 3:
            if isLandscapeHero {
                let heroNoteH: Double = heroNote != nil ? 60 : 0
                let heroH = min(680, usableH * 0.55)
                let heroRect = CGRect(x: 68, y: contentTopY, width: 1064, height: heroH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: 68, y: heroRect.maxY + 12, width: 1064, height: 48), align: .start)
                }

                let rowY = heroRect.maxY + 24 + heroNoteH
                let anySubNote = others.contains { notesByToken[$0.assetToken] != nil }
                let subNoteH: Double = anySubNote ? 66 : 0
                let subH = max(260, usableBottomY - rowY - subNoteH)
                let gap: Double = 24
                let subW = (1064.0 - gap) * 0.5
                for (idx, sub) in others.prefix(2).enumerated() {
                    let sx = 68.0 + Double(idx) * (subW + gap)
                    let subId = "photo::\(sub.assetToken)"
                    photoMap[subId] = sub.assetToken
                    let sRect = CGRect(x: sx, y: rowY, width: subW, height: subH)
                    nodes.append(.photo(makePhotoNode(frame: sub, id: subId, rect: sRect)))
                    if let note = notesByToken[sub.assetToken] {
                        appendNote(note, forToken: sub.assetToken, rect: CGRect(x: sx, y: sRect.maxY + 12, width: subW, height: 56), align: .start)
                    }
                }
            } else {
                let heroNoteH: Double = heroNote != nil ? 76 : 0
                let heroRect = CGRect(x: 68, y: contentTopY, width: 626, height: usableH - heroNoteH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: 68, y: heroRect.maxY + 16, width: 626, height: 64), align: .start)
                }

                let sideX: Double = 722
                let sideW: Double = 410
                let gap: Double = 22
                let totalNotesH = others.prefix(2).reduce(0.0) { $0 + (notesByToken[$1.assetToken] != nil ? 58.0 : 0.0) }
                let eachH = max(240, (usableH - gap - totalNotesH) / 2.0)
                var curY = contentTopY
                for sub in others.prefix(2) {
                    let subId = "photo::\(sub.assetToken)"
                    photoMap[subId] = sub.assetToken
                    let sRect = CGRect(x: sideX, y: curY, width: sideW, height: eachH)
                    nodes.append(.photo(makePhotoNode(frame: sub, id: subId, rect: sRect)))
                    curY = sRect.maxY
                    if let note = notesByToken[sub.assetToken] {
                        appendNote(note, forToken: sub.assetToken, rect: CGRect(x: sideX, y: curY + 8, width: sideW, height: 50), align: .start)
                        curY += 58
                    }
                    curY += gap
                }
            }

        default:
            if isLandscapeHero {
                let heroNoteH: Double = heroNote != nil ? 58 : 0
                let anySubNote = others.prefix(3).contains { notesByToken[$0.assetToken] != nil }
                let subNoteH: Double = anySubNote ? 68 : 0
                let heroH = min(650, (usableH - heroNoteH - subNoteH - 26) * 0.58)
                let heroRect = CGRect(x: 68, y: contentTopY, width: 1064, height: heroH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: 68, y: heroRect.maxY + 12, width: 1064, height: 48), align: .start)
                }

                let rowY = heroRect.maxY + 24 + heroNoteH
                let subH = max(240, usableBottomY - rowY - subNoteH)
                let gap: Double = 20
                let subW = (1064.0 - gap * 2) / 3.0
                for (idx, sub) in others.prefix(3).enumerated() {
                    let sx = 68.0 + Double(idx) * (subW + gap)
                    let subId = "photo::\(sub.assetToken)"
                    photoMap[subId] = sub.assetToken
                    let sRect = CGRect(x: sx, y: rowY, width: subW, height: subH)
                    nodes.append(.photo(makePhotoNode(frame: sub, id: subId, rect: sRect)))
                    if let note = notesByToken[sub.assetToken] {
                        appendNote(note, forToken: sub.assetToken, rect: CGRect(x: sx, y: sRect.maxY + 10, width: subW, height: 58), align: .start)
                    }
                }
            } else {
                let heroNoteH: Double = heroNote != nil ? 76 : 0
                let heroRect = CGRect(x: 68, y: contentTopY, width: 612, height: usableH - heroNoteH)
                nodes.append(.photo(makePhotoNode(frame: heroFrame, id: heroId, rect: heroRect, isHero: true)))
                if let note = heroNote {
                    appendNote(note, forToken: heroFrame.assetToken, rect: CGRect(x: 68, y: heroRect.maxY + 16, width: 612, height: 64), align: .start)
                }

                let sideX: Double = 708
                let sideW: Double = 424
                let gap: Double = 18
                let totalNotesH = others.prefix(3).reduce(0.0) { $0 + (notesByToken[$1.assetToken] != nil ? 52.0 : 0.0) }
                let eachH = max(180, (usableH - gap * 2 - totalNotesH) / 3.0)
                var curY = contentTopY
                for sub in others.prefix(3) {
                    let subId = "photo::\(sub.assetToken)"
                    photoMap[subId] = sub.assetToken
                    let sRect = CGRect(x: sideX, y: curY, width: sideW, height: eachH)
                    nodes.append(.photo(makePhotoNode(frame: sub, id: subId, rect: sRect)))
                    curY = sRect.maxY
                    if let note = notesByToken[sub.assetToken] {
                        appendNote(note, forToken: sub.assetToken, rect: CGRect(x: sideX, y: curY + 6, width: sideW, height: 46), align: .start)
                        curY += 52
                    }
                    curY += gap
                }
            }
        }

        nodes.append(.line(ArtboardLineNode(
            id: "ticket::perforation",
            role: .decor,
            x1: 68,
            y1: ticketTopY,
            x2: 1132,
            y2: ticketTopY,
            stroke: "rule",
            strokeWidth: 2,
            dash: [10, 8]
        )))
        nodes.append(.rect(ArtboardRectNode(
            id: "ticket::surface",
            role: .decor,
            x: 68,
            y: ticketTopY + 16,
            w: 1064,
            h: 112,
            r: 10,
            fill: "card",
            stroke: "rule",
            strokeWidth: 1.5
        )))
        nodes.append(.text(ArtboardTextNode(
            id: "ticket::index",
            role: .label,
            x: 96,
            y: ticketTopY + 46,
            w: 220,
            h: 48,
            text: String(format: "NO.%02d / %02d", heroIndexOneBased, frames.count),
            style: "monoAccent",
            align: .start,
            vAlign: .middle,
            maxLines: 1
        )))

        if let foot = userFootNote {
            let footId = "ticket::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: footId,
                role: .caption,
                x: 332,
                y: ticketTopY + 40,
                w: 540,
                h: 64,
                text: foot,
                style: "subtitle",
                align: .center,
                vAlign: .middle,
                maxLines: 2
            )))
            textMap[footId] = .footNote
        } else if let date = authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "ticket::date_center",
                role: .label,
                x: 360,
                y: ticketTopY + 48,
                w: 480,
                h: 46,
                text: formatAuthenticDateTime(date),
                style: "mono",
                align: .center,
                vAlign: .middle,
                maxLines: 1
            )))
        }

        let swatchCount = min(4, paletteSpec.swatchHexes.count)
        if swatchCount > 0 {
            let swSize: Double = 20
            let swGap: Double = 10
            let startX = 1104.0 - Double(swatchCount) * swSize - Double(max(0, swatchCount - 1)) * swGap
            for (idx, hex) in paletteSpec.swatchHexes.prefix(swatchCount).enumerated() {
                nodes.append(.rect(ArtboardRectNode(
                    id: "ticket::swatch_\(idx)",
                    role: .decor,
                    x: startX + Double(idx) * (swSize + swGap),
                    y: ticketTopY + 62,
                    w: swSize,
                    h: swSize,
                    r: 4,
                    fill: hex
                )))
            }
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // MARK: - Layout ②: 「小票单」 (Thermal Serrated Receipt + Real Photo Plates + Factual Spec Ledger + Barcode & Seal)

    private static func buildDiningReceiptNodes(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        paletteSpec: DerivedPaletteSpec,
        userTitle: String?,
        userFootNote: String?,
        authenticDate: Date?,
        notesByToken: [String: String]
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        // Serrated thermal paper slip centered on warm ambient background
        let slipX: Double = 96
        let slipY: Double = 48
        let slipW: Double = 1008
        let slipH: Double = 1504
        let innerX: Double = 148
        let innerW: Double = 904

        nodes.append(.path(ArtboardPathNode(
            id: "receipt::paper_slip",
            role: .decor,
            d: zigzagReceiptPath(x: slipX, y: slipY, w: slipW, h: slipH, toothW: 24, toothH: 12),
            fill: "card",
            stroke: "rule",
            strokeWidth: 1.5,
            shadow: ArtboardShadow(dx: 0, dy: 14, blur: 30, color: "#000000", opacity: paletteSpec.isDark ? 0.38 : 0.12)
        )))

        // Receipt header band
        nodes.append(.text(ArtboardTextNode(
            id: "receipt::kicker",
            role: .label,
            x: innerX,
            y: 82,
            w: 440,
            h: 30,
            text: "TABLE SLIP · 实拍存根",
            style: "kicker",
            align: .start,
            vAlign: .middle,
            maxLines: 1
        )))

        let rightMetaText: String = {
            if let d = authenticDate {
                return formatAuthenticDateTime(d)
            }
            return String(format: "QTY %02d", frames.count)
        }()
        nodes.append(.text(ArtboardTextNode(
            id: "receipt::top_meta",
            role: .label,
            x: innerX + 440,
            y: 82,
            w: innerW - 440,
            h: 30,
            text: rightMetaText,
            style: "mono",
            align: .end,
            vAlign: .middle,
            maxLines: 1
        )))

        var curY: Double = 124
        if let title = userTitle {
            let tid = "poster::title"
            nodes.append(.text(ArtboardTextNode(
                id: tid,
                role: .title,
                x: innerX,
                y: curY,
                w: innerW,
                h: 66,
                text: title,
                style: "title",
                align: .start,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.65
            )))
            textMap[tid] = .posterTitle
            curY += 76
        }

        nodes.append(.line(ArtboardLineNode(
            id: "receipt::rule_top_1",
            role: .decor,
            x1: innerX,
            y1: curY,
            x2: innerX + innerW,
            y2: curY,
            stroke: "ink",
            strokeWidth: 2
        )))
        nodes.append(.line(ArtboardLineNode(
            id: "receipt::rule_top_2",
            role: .decor,
            x1: innerX,
            y1: curY + 6,
            x2: innerX + innerW,
            y2: curY + 6,
            stroke: "rule",
            strokeWidth: 1,
            dash: [6, 5]
        )))
        curY += 26

        let others = frames.filter { $0.assetToken != heroFrame.assetToken }
        let ordered = [heroFrame] + others

        func appendReceiptPhoto(_ frame: SemanticFrame, rect: CGRect, isHero: Bool) {
            let pid = "photo::\(frame.assetToken)"
            photoMap[pid] = frame.assetToken
            let hasFaces = !(assets[frame.assetToken]?.faces.isEmpty ?? true)
            nodes.append(.photo(ArtboardPhotoNode(
                id: pid,
                role: isHero ? .hero : .support,
                x: rect.minX,
                y: rect.minY,
                w: rect.width,
                h: rect.height,
                asset: frame.assetToken,
                mask: ArtboardPhotoMask(shape: .roundedRect, radius: 6),
                cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken)),
                stroke: "rule",
                strokeWidth: 1
            )))
        }

        func appendReceiptNote(_ text: String, token: String, rect: CGRect, align: ArtboardTextAlign = .start) {
            let nid = "note::\(token)"
            nodes.append(.text(ArtboardTextNode(
                id: nid,
                role: .caption,
                x: rect.minX,
                y: rect.minY,
                w: rect.width,
                h: rect.height,
                text: text,
                style: "note",
                align: align,
                vAlign: .top,
                maxLines: 2
            )))
            textMap[nid] = .photoNote(assetToken: token)
        }

        // Photo plates zone (adaptive across 1...4 photos while leaving room for factual thermal ledger below)
        let heroNote = notesByToken[heroFrame.assetToken]
        switch ordered.count {
        case 1:
            let pH: Double = heroFrame.aspectRatio > 1.12 ? 600 : 760
            let pW: Double = heroFrame.aspectRatio < 0.85 ? min(innerW, 720) : innerW
            let pX = innerX + (innerW - pW) * 0.5
            let heroRect = CGRect(x: pX, y: curY, width: pW, height: pH)
            appendReceiptPhoto(heroFrame, rect: heroRect, isHero: true)
            curY = heroRect.maxY + 18
            if let note = heroNote {
                appendReceiptNote(note, token: heroFrame.assetToken, rect: CGRect(x: pX, y: curY, width: pW, height: 64), align: .center)
                curY += 72
            }

        case 2:
            let second = ordered[1]
            let secondNote = notesByToken[second.assetToken]
            let heroH: Double = heroFrame.aspectRatio > 1.12 ? 450 : 490
            let heroW: Double = heroFrame.aspectRatio < 0.85 ? 720 : innerW
            let heroX = innerX + (innerW - heroW) * 0.5
            let heroRect = CGRect(x: heroX, y: curY, width: heroW, height: heroH)
            appendReceiptPhoto(heroFrame, rect: heroRect, isHero: true)
            curY = heroRect.maxY + 12
            if let note = heroNote {
                appendReceiptNote(note, token: heroFrame.assetToken, rect: CGRect(x: heroX, y: curY, width: heroW, height: 52))
                curY += 58
            }
            curY += 10
            let subH: Double = 300
            let subW: Double = secondNote != nil ? 520 : 620
            let subRect = CGRect(x: innerX, y: curY, width: subW, height: subH)
            appendReceiptPhoto(second, rect: subRect, isHero: false)
            if let sNote = secondNote {
                appendReceiptNote(
                    sNote,
                    token: second.assetToken,
                    rect: CGRect(x: subRect.maxX + 24, y: curY + 24, width: innerX + innerW - (subRect.maxX + 24), height: 160)
                )
            }
            curY = subRect.maxY + 20

        case 3:
            let heroH: Double = 450
            let heroW: Double = heroFrame.aspectRatio < 0.85 ? 720 : innerW
            let heroX = innerX + (innerW - heroW) * 0.5
            let heroRect = CGRect(x: heroX, y: curY, width: heroW, height: heroH)
            appendReceiptPhoto(heroFrame, rect: heroRect, isHero: true)
            curY = heroRect.maxY + 10
            if let note = heroNote {
                appendReceiptNote(note, token: heroFrame.assetToken, rect: CGRect(x: heroX, y: curY, width: heroW, height: 50))
                curY += 56
            }
            curY += 10
            let gap: Double = 24
            let cellW = (innerW - gap) * 0.5
            let cellH: Double = 285
            var maxSubBottom = curY + cellH
            for (idx, sub) in ordered.dropFirst().prefix(2).enumerated() {
                let cx = innerX + Double(idx) * (cellW + gap)
                let cRect = CGRect(x: cx, y: curY, width: cellW, height: cellH)
                appendReceiptPhoto(sub, rect: cRect, isHero: false)
                if let sNote = notesByToken[sub.assetToken] {
                    appendReceiptNote(sNote, token: sub.assetToken, rect: CGRect(x: cx, y: cRect.maxY + 8, width: cellW, height: 52))
                    maxSubBottom = max(maxSubBottom, cRect.maxY + 64)
                }
            }
            curY = maxSubBottom + 18

        default:
            let heroH: Double = 430
            let heroW: Double = heroFrame.aspectRatio < 0.85 ? 720 : innerW
            let heroX = innerX + (innerW - heroW) * 0.5
            let heroRect = CGRect(x: heroX, y: curY, width: heroW, height: heroH)
            appendReceiptPhoto(heroFrame, rect: heroRect, isHero: true)
            curY = heroRect.maxY + 10
            if let note = heroNote {
                appendReceiptNote(note, token: heroFrame.assetToken, rect: CGRect(x: heroX, y: curY, width: heroW, height: 48))
                curY += 54
            }
            curY += 10
            let gap: Double = 20
            let cellW = (innerW - gap * 2) / 3.0
            let cellH: Double = 264
            var maxSubBottom = curY + cellH
            for (idx, sub) in ordered.dropFirst().prefix(3).enumerated() {
                let cx = innerX + Double(idx) * (cellW + gap)
                let cRect = CGRect(x: cx, y: curY, width: cellW, height: cellH)
                appendReceiptPhoto(sub, rect: cRect, isHero: false)
                if let sNote = notesByToken[sub.assetToken] {
                    appendReceiptNote(sNote, token: sub.assetToken, rect: CGRect(x: cx, y: cRect.maxY + 8, width: cellW, height: 52))
                    maxSubBottom = max(maxSubBottom, cRect.maxY + 64)
                }
            }
            curY = maxSubBottom + 16
        }

        // Thermal itemized factual ledger (100% honest metadata: frame index, scene/OCR fact, authentic time or aspect ratio)
        let ledgerTopY = max(curY, 1140)
        nodes.append(.line(ArtboardLineNode(
            id: "receipt::ledger_div",
            role: .decor,
            x1: innerX,
            y1: ledgerTopY,
            x2: innerX + innerW,
            y2: ledgerTopY,
            stroke: "rule",
            strokeWidth: 1.5,
            dash: [8, 6]
        )))

        var rowY = ledgerTopY + 18
        let maxLedgerRows = min(ordered.count, 4)
        for idx in 0..<maxLedgerRows where rowY + 38 <= 1368 {
            let f = ordered[idx]
            let isHeroRow = f.assetToken == heroFrame.assetToken
            let ocrFact = (f.ambientKeywords ?? []).first
            let leftText: String = {
                let prefix = String(format: "%02d", idx + 1)
                let roleTag = isHeroRow ? "主画面" : f.sceneCategory.displayName
                if let ocr = ocrFact, !ocr.isEmpty {
                    return "\(prefix)  \(roleTag) · \(ocr)"
                }
                return "\(prefix)  \(roleTag) · \(humanAspectLabel(f.aspectRatio))"
            }()
            let rightText: String = {
                if let meta = snapshot.frameLocalMetadata[f.assetToken],
                   meta.hasReliableCaptureTime,
                   let ts = meta.capturedTimestamp
                {
                    return formatAuthenticTime(Date(timeIntervalSince1970: ts))
                }
                return f.toneProfile?.keyMood.displayName ?? f.sceneCategory.displayName
            }()

            nodes.append(.text(ArtboardTextNode(
                id: "receipt::item_left_\(idx)",
                role: .label,
                x: innerX,
                y: rowY,
                w: 580,
                h: 34,
                text: leftText,
                style: "receiptMono",
                align: .start,
                vAlign: .middle,
                maxLines: 1
            )))
            nodes.append(.text(ArtboardTextNode(
                id: "receipt::item_right_\(idx)",
                role: .label,
                x: innerX + 590,
                y: rowY,
                w: innerW - 590,
                h: 34,
                text: rightText,
                style: isHeroRow ? "monoAccent" : "mono",
                align: .end,
                vAlign: .middle,
                maxLines: 1
            )))
            rowY += 38
        }

        if let foot = userFootNote {
            let fid = "ticket::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid,
                role: .caption,
                x: innerX,
                y: min(1378, rowY + 6),
                w: 700,
                h: 48,
                text: foot,
                style: "subtitle",
                align: .start,
                vAlign: .middle,
                maxLines: 1
            )))
            textMap[fid] = .footNote
        }

        // Bottom barcode + real swatches + verification round stamp
        let barcodeY: Double = 1436
        nodes.append(.line(ArtboardLineNode(
            id: "receipt::bottom_div",
            role: .decor,
            x1: innerX,
            y1: barcodeY - 16,
            x2: innerX + innerW,
            y2: barcodeY - 16,
            stroke: "rule",
            strokeWidth: 1.5,
            dash: [6, 5]
        )))

        appendDeterministicBarcode(
            into: &nodes,
            seedText: ordered.map(\.assetToken).joined(),
            x: innerX,
            y: barcodeY,
            totalWidth: 340,
            height: 52
        )

        let swatchCount = min(5, paletteSpec.swatchHexes.count)
        if swatchCount > 0 {
            let swSize: Double = 22
            let swGap: Double = 10
            let sx0: Double = innerX + 380
            for (idx, hex) in paletteSpec.swatchHexes.prefix(swatchCount).enumerated() {
                nodes.append(.rect(ArtboardRectNode(
                    id: "receipt::swatch_\(idx)",
                    role: .decor,
                    x: sx0 + Double(idx) * (swSize + swGap),
                    y: barcodeY + 15,
                    w: swSize,
                    h: swSize,
                    r: 4,
                    fill: hex
                )))
            }
        }

        nodes.append(.use(ArtboardUseNode(
            id: "receipt::seal",
            rotate: -11,
            role: .decor,
            symbol: "receiptStamp",
            x: innerX + innerW - 76,
            y: barcodeY + 14,
            scale: 0.92,
            color: "accent"
        )))

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // MARK: - Layout ③: 「萌宠记」 (Loose-Leaf Notebook + Washi Tape Polaroids + Paw Trail + Face/Pet-Safe Framing)

    private static func buildPetJournalNodes(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        paletteSpec: DerivedPaletteSpec,
        userTitle: String?,
        userFootNote: String?,
        authenticDate: Date?,
        notesByToken: [String: String]
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        // Loose-leaf cream notebook sheet
        nodes.append(.rect(ArtboardRectNode(
            id: "pet::sheet",
            role: .decor,
            x: 56,
            y: 44,
            w: 1088,
            h: 1512,
            r: 24,
            fill: "card",
            stroke: "rule",
            strokeWidth: 1.5,
            shadow: ArtboardShadow(dx: 0, dy: 10, blur: 24, color: "#000000", opacity: paletteSpec.isDark ? 0.34 : 0.08)
        )))

        // Left loose-leaf binder holes (7 evenly spaced punch rings)
        for i in 0..<7 {
            let cy = 170.0 + Double(i) * 210.0
            nodes.append(.ellipse(ArtboardEllipseNode(
                id: "pet::hole_\(i)",
                role: .decor,
                cx: 96,
                cy: cy,
                rx: 13,
                ry: 13,
                fill: "paper",
                stroke: "rule",
                strokeWidth: 1.5
            )))
        }

        // Subtle horizontal notebook guide lines in background
        for i in 0..<8 {
            let ly = 210.0 + Double(i) * 172.0
            nodes.append(.line(ArtboardLineNode(
                id: "pet::guide_\(i)",
                opacity: 0.45,
                role: .decor,
                x1: 140,
                y1: ly,
                x2: 1100,
                y2: ly,
                stroke: "rule",
                strokeWidth: 1,
                dash: [4, 10]
            )))
        }

        // Journal header with paw icon + kicker + authentic date
        nodes.append(.use(ArtboardUseNode(
            id: "pet::header_paw",
            rotate: -12,
            role: .decor,
            symbol: "paw",
            x: 160,
            y: 94,
            scale: 0.85,
            color: "accent"
        )))
        nodes.append(.text(ArtboardTextNode(
            id: "pet::kicker",
            role: .label,
            x: 188,
            y: 78,
            w: 440,
            h: 32,
            text: "DAILY PAW LOG · 观察手账",
            style: "kicker",
            align: .start,
            vAlign: .middle,
            maxLines: 1
        )))
        if let date = authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "pet::date",
                role: .label,
                x: 800,
                y: 78,
                w: 296,
                h: 32,
                text: formatAuthenticDate(date),
                style: "mono",
                align: .end,
                vAlign: .middle,
                maxLines: 1
            )))
        }

        var topY: Double = 132
        if let title = userTitle {
            let tid = "poster::title"
            nodes.append(.text(ArtboardTextNode(
                id: tid,
                role: .title,
                x: 146,
                y: 120,
                w: 948,
                h: 68,
                text: title,
                style: "handTitle",
                align: .start,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.65
            )))
            textMap[tid] = .posterTitle
            topY = 204
        }

        let others = frames.filter { $0.assetToken != heroFrame.assetToken }
        let ordered = [heroFrame] + others

        let slots: [(rect: CGRect, angle: Double, tapeAngle: Double)] = {
            switch ordered.count {
            case 1:
                let isLand = heroFrame.aspectRatio > 1.12
                let w: Double = isLand ? 920 : 820
                let h: Double = isLand ? 760 : 1080
                let x = 140 + (960 - w) * 0.5
                let y = topY + max(16, (1220 - h) * 0.36)
                return [(CGRect(x: x, y: y, width: w, height: h), -1.4, 4.0)]
            case 2:
                return [
                    (CGRect(x: 144, y: topY + 12, width: 660, height: 700), -2.0, 5.0),
                    (CGRect(x: 492, y: topY + 560, width: 596, height: 640), 2.2, -6.0),
                ]
            case 3:
                return [
                    (CGRect(x: 144, y: topY + 10, width: 636, height: 680), -1.8, 4.5),
                    (CGRect(x: 656, y: topY + 390, width: 440, height: 500), 2.4, -5.0),
                    (CGRect(x: 164, y: topY + 726, width: 484, height: 520), 1.4, -3.5),
                ]
            default:
                return [
                    (CGRect(x: 140, y: topY + 8, width: 556, height: 616), -1.8, 4.0),
                    (CGRect(x: 676, y: topY + 54, width: 424, height: 496), 2.1, -5.5),
                    (CGRect(x: 156, y: topY + 668, width: 448, height: 536), 1.5, -4.0),
                    (CGRect(x: 626, y: topY + 626, width: 472, height: 566), -1.7, 5.0),
                ]
            }
        }()

        let border: Double = 20
        let bottomChin: Double = 84
        let verticalChrome = border + bottomChin

        for (idx, frame) in ordered.prefix(slots.count).enumerated() {
            let slot = slots[idx]
            var rect = slot.rect
            let pid = "photo::\(frame.assetToken)"
            photoMap[pid] = frame.assetToken
            let hasFaces = !(assets[frame.assetToken]?.faces.isEmpty ?? true)

            // Adapt Polaroid inner window aspect for landscape pet shots so wide subjects
            // fit cleanly inside the Polaroid border without triggering R1 polaroid->rect fallback.
            if ordered.count >= 2 && frame.aspectRatio > 1.15 {
                let winW = max(120, Double(rect.width) - 2 * border)
                let baseWinH = max(120, Double(rect.height) - verticalChrome)
                let baseWinAspect = winW / baseWinH
                let maxTargetAspect = (idx == 0 || hasFaces) ? 1.48 : 1.35
                let targetWinAspect = min(max(baseWinAspect, frame.aspectRatio), maxTargetAspect)
                let adaptedH = (winW / targetWinAspect + verticalChrome).rounded()
                if adaptedH < Double(rect.height) - 8 {
                    let yShift = ((Double(rect.height) - adaptedH) * (idx == 0 ? 0.18 : 0.30)).rounded()
                    rect = CGRect(
                        x: rect.minX,
                        y: rect.minY + yShift,
                        width: rect.width,
                        height: adaptedH
                    )
                }
            }

            // Polaroid mask keeps inner photo window rectangular & R1 pet-face safe!
            nodes.append(.photo(ArtboardPhotoNode(
                id: pid,
                role: idx == 0 ? .hero : .support,
                rotate: slot.angle,
                x: rect.minX,
                y: rect.minY,
                w: rect.width,
                h: rect.height,
                asset: frame.assetToken,
                mask: ArtboardPhotoMask(shape: .polaroid, border: border, bottom: bottomChin, frameFill: "paper"),
                cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken)),
                stroke: "rule",
                strokeWidth: 1,
                shadow: ArtboardShadow(dx: 0, dy: 10, blur: 22, color: "#000000", opacity: 0.13)
            )))

            // Washi tape strip pinned onto the top white border of the Polaroid (outside photo window!)
            nodes.append(.use(ArtboardUseNode(
                id: "pet::tape_\(idx)",
                rotate: slot.tapeAngle,
                role: .decor,
                symbol: "tape",
                x: rect.midX,
                y: rect.minY + 4,
                scale: idx == 0 ? 1.08 : 0.92,
                color: idx % 2 == 0 ? "tape" : "accent"
            )))

            if let note = notesByToken[frame.assetToken] {
                let nid = "note::\(frame.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid,
                    rotate: slot.angle,
                    role: .caption,
                    x: rect.minX + 24,
                    y: rect.maxY - bottomChin + 14,
                    w: rect.width - 48,
                    h: bottomChin - 20,
                    text: note,
                    style: "handNote",
                    align: .center,
                    vAlign: .middle,
                    maxLines: 2
                )))
                textMap[nid] = .photoNote(assetToken: frame.assetToken)
            }
        }

        // Gentle paw-print trail & pigment dots along bottom margin
        let footerY: Double = 1474
        let swatchCount = min(5, paletteSpec.swatchHexes.count)
        for (idx, hex) in paletteSpec.swatchHexes.prefix(swatchCount).enumerated() {
            nodes.append(.ellipse(ArtboardEllipseNode(
                id: "pet::swatch_\(idx)",
                role: .decor,
                cx: 162 + Double(idx) * 34,
                cy: footerY + 18,
                rx: 11,
                ry: 11,
                fill: hex
            )))
        }

        if let foot = userFootNote {
            let fid = "ticket::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid,
                role: .caption,
                x: 360,
                y: footerY - 4,
                w: 480,
                h: 44,
                text: foot,
                style: "handNote",
                align: .center,
                vAlign: .middle,
                maxLines: 1
            )))
            textMap[fid] = .footNote
        }

        nodes.append(.use(ArtboardUseNode(
            id: "pet::paw_trail_1",
            opacity: 0.35,
            rotate: 18,
            role: .decor,
            symbol: "paw",
            x: 968,
            y: footerY + 20,
            scale: 0.72,
            color: "accent"
        )))
        nodes.append(.use(ArtboardUseNode(
            id: "pet::paw_trail_2",
            opacity: 0.55,
            rotate: -8,
            role: .decor,
            symbol: "paw",
            x: 1012,
            y: footerY + 8,
            scale: 0.78,
            color: "accent"
        )))
        nodes.append(.text(ArtboardTextNode(
            id: "pet::count_tag",
            role: .label,
            x: 1036,
            y: footerY,
            w: 72,
            h: 36,
            text: String(format: "%02dP", ordered.count),
            style: "monoAccent",
            align: .end,
            vAlign: .middle,
            maxLines: 1
        )))

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // MARK: - Layout ④: 「打卡券」 (Perforated Check-In Pass + Numbered Stops + Tear-Off Stub & Round Seal)

    private static func buildOutingTicketNodes(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        paletteSpec: DerivedPaletteSpec,
        userTitle: String?,
        userFootNote: String?,
        authenticDate: Date?,
        notesByToken: [String: String]
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let cardX: Double = 56
        let cardY: Double = 48
        let cardW: Double = 1088
        let cardH: Double = 1504
        let notchY: Double = 1316
        let innerX: Double = 98
        let innerW: Double = 1004

        // Perforated ticket card body with semicircular punch cutouts on left & right edges
        nodes.append(.path(ArtboardPathNode(
            id: "checkin::card_body",
            role: .decor,
            d: ticketCardPath(x: cardX, y: cardY, w: cardW, h: cardH, notchY: notchY, notchR: 22, cornerR: 20),
            fill: "card",
            stroke: "rule",
            strokeWidth: 1.5,
            shadow: ArtboardShadow(dx: 0, dy: 12, blur: 26, color: "#000000", opacity: paletteSpec.isDark ? 0.38 : 0.10)
        )))

        // Top ticket header bar
        let heroPos = (frames.firstIndex(where: { $0.assetToken == heroFrame.assetToken }) ?? 0) + 1
        nodes.append(.text(ArtboardTextNode(
            id: "checkin::kicker",
            role: .label,
            x: innerX,
            y: 80,
            w: 520,
            h: 30,
            text: String(format: "FIELD PASS · CHECK-IN %02d/%02d", heroPos, frames.count),
            style: "kicker",
            align: .start,
            vAlign: .middle,
            maxLines: 1
        )))

        if let date = authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "checkin::date_top",
                role: .label,
                x: innerX + 640,
                y: 80,
                w: innerW - 640,
                h: 30,
                text: formatAuthenticDate(date),
                style: "mono",
                align: .end,
                vAlign: .middle,
                maxLines: 1
            )))
        }

        var contentTopY: Double = 124
        if let title = userTitle {
            let tid = "poster::title"
            nodes.append(.text(ArtboardTextNode(
                id: tid,
                role: .title,
                x: innerX,
                y: 116,
                w: innerW,
                h: 66,
                text: title,
                style: "title",
                align: .start,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.65
            )))
            textMap[tid] = .posterTitle
            contentTopY = 194
        }

        nodes.append(.line(ArtboardLineNode(
            id: "checkin::header_rule",
            role: .decor,
            x1: innerX,
            y1: contentTopY,
            x2: innerX + innerW,
            y2: contentTopY,
            stroke: "rule",
            strokeWidth: 1.5
        )))
        contentTopY += 22

        let usableBottomY = notchY - 26
        let usableH = usableBottomY - contentTopY
        let others = frames.filter { $0.assetToken != heroFrame.assetToken }
        let isLandscapeHero = heroFrame.aspectRatio > 1.12
        let heroNote = notesByToken[heroFrame.assetToken]

        func appendStopPhoto(_ frame: SemanticFrame, stopNumber: Int, rect: CGRect, isHero: Bool) {
            let pid = "photo::\(frame.assetToken)"
            photoMap[pid] = frame.assetToken
            let hasFaces = !(assets[frame.assetToken]?.faces.isEmpty ?? true)
            nodes.append(.photo(ArtboardPhotoNode(
                id: pid,
                role: isHero ? .hero : .support,
                x: rect.minX,
                y: rect.minY,
                w: rect.width,
                h: rect.height,
                asset: frame.assetToken,
                mask: ArtboardPhotoMask(shape: .roundedRect, radius: 10),
                cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken))
            )))
            // Small factual stop number label above/beside frame (outside photo window so 0 face collision!)
            nodes.append(.text(ArtboardTextNode(
                id: "checkin::stop_tag_\(stopNumber)",
                role: .decor,
                x: rect.minX + 12,
                y: max(48, rect.minY + 10),
                w: 84,
                h: 28,
                text: String(format: "#%02d", stopNumber),
                style: "monoAccent",
                align: .center,
                vAlign: .middle,
                maxLines: 1,
                badge: ArtboardTextBadge(fill: "card", stroke: "rule", strokeWidth: 1, padX: 6, padY: 2, radius: 6)
            )))
        }

        func appendStopNote(_ text: String, token: String, rect: CGRect, align: ArtboardTextAlign = .start) {
            let nid = "note::\(token)"
            nodes.append(.text(ArtboardTextNode(
                id: nid,
                role: .caption,
                x: rect.minX,
                y: rect.minY,
                w: rect.width,
                h: rect.height,
                text: text,
                style: "note",
                align: align,
                vAlign: .top,
                maxLines: 2
            )))
            textMap[nid] = .photoNote(assetToken: token)
        }

        switch frames.count {
        case 1:
            let noteReserve: Double = heroNote != nil ? 78 : 0
            let h = min(isLandscapeHero ? 680 : 1040, usableH - noteReserve)
            let w = isLandscapeHero ? innerW : min(860, h * max(0.70, min(0.95, heroFrame.aspectRatio)))
            let x = innerX + (innerW - w) * 0.5
            let y = contentTopY + max(0, (usableH - h - noteReserve) * 0.42)
            let hRect = CGRect(x: x, y: y, width: w, height: h)
            appendStopPhoto(heroFrame, stopNumber: 1, rect: hRect, isHero: true)
            if let note = heroNote {
                appendStopNote(note, token: heroFrame.assetToken, rect: CGRect(x: x, y: hRect.maxY + 18, width: w, height: 60), align: .center)
            }

        case 2:
            let second = others[0]
            let secondNote = notesByToken[second.assetToken]
            let heroNoteH: Double = heroNote != nil ? 58 : 0
            let heroH = min(580, usableH * 0.55)
            let hRect = CGRect(x: innerX, y: contentTopY, width: innerW, height: heroH)
            appendStopPhoto(heroFrame, stopNumber: 1, rect: hRect, isHero: true)
            if let note = heroNote {
                appendStopNote(note, token: heroFrame.assetToken, rect: CGRect(x: innerX, y: hRect.maxY + 10, width: innerW, height: 48))
            }
            let rowY = hRect.maxY + 22 + heroNoteH
            let remH = max(240, usableBottomY - rowY)
            let subW: Double = secondNote != nil ? 590 : 720
            let sRect = CGRect(x: innerX, y: rowY, width: subW, height: remH)
            appendStopPhoto(second, stopNumber: 2, rect: sRect, isHero: false)
            if let sNote = secondNote {
                appendStopNote(sNote, token: second.assetToken, rect: CGRect(x: sRect.maxX + 26, y: rowY + 18, width: innerX + innerW - (sRect.maxX + 26), height: min(180, remH - 20)))
            }

        case 3:
            if isLandscapeHero {
                let heroNoteH: Double = heroNote != nil ? 56 : 0
                let anySubNote = others.prefix(2).contains { notesByToken[$0.assetToken] != nil }
                let subNoteH: Double = anySubNote ? 60 : 0
                let heroH = min(580, (usableH - heroNoteH - subNoteH - 24) * 0.56)
                let hRect = CGRect(x: innerX, y: contentTopY, width: innerW, height: heroH)
                appendStopPhoto(heroFrame, stopNumber: 1, rect: hRect, isHero: true)
                if let note = heroNote {
                    appendStopNote(note, token: heroFrame.assetToken, rect: CGRect(x: innerX, y: hRect.maxY + 10, width: innerW, height: 46))
                }
                let rowY = hRect.maxY + 22 + heroNoteH
                let subH = max(230, usableBottomY - rowY - subNoteH)
                let gap: Double = 22
                let subW = (innerW - gap) * 0.5
                for (idx, sub) in others.prefix(2).enumerated() {
                    let sx = innerX + Double(idx) * (subW + gap)
                    let sRect = CGRect(x: sx, y: rowY, width: subW, height: subH)
                    appendStopPhoto(sub, stopNumber: idx + 2, rect: sRect, isHero: false)
                    if let sNote = notesByToken[sub.assetToken] {
                        appendStopNote(sNote, token: sub.assetToken, rect: CGRect(x: sx, y: sRect.maxY + 10, width: subW, height: 52))
                    }
                }
            } else {
                let heroNoteH: Double = heroNote != nil ? 68 : 0
                let hRect = CGRect(x: innerX, y: contentTopY, width: 584, height: usableH - heroNoteH)
                appendStopPhoto(heroFrame, stopNumber: 1, rect: hRect, isHero: true)
                if let note = heroNote {
                    appendStopNote(note, token: heroFrame.assetToken, rect: CGRect(x: innerX, y: hRect.maxY + 12, width: 584, height: 56))
                }
                let sideX = innerX + 608
                let sideW = innerW - 608
                let gap: Double = 20
                let totalNotesH = others.prefix(2).reduce(0.0) { $0 + (notesByToken[$1.assetToken] != nil ? 54.0 : 0.0) }
                let eachH = max(210, (usableH - gap - totalNotesH) * 0.5)
                var sy = contentTopY
                for (idx, sub) in others.prefix(2).enumerated() {
                    let sRect = CGRect(x: sideX, y: sy, width: sideW, height: eachH)
                    appendStopPhoto(sub, stopNumber: idx + 2, rect: sRect, isHero: false)
                    sy = sRect.maxY
                    if let sNote = notesByToken[sub.assetToken] {
                        appendStopNote(sNote, token: sub.assetToken, rect: CGRect(x: sideX, y: sy + 8, width: sideW, height: 46))
                        sy += 54
                    }
                    sy += gap
                }
            }

        default:
            if isLandscapeHero {
                let heroNoteH: Double = heroNote != nil ? 56 : 0
                let anySubNote = others.prefix(3).contains { notesByToken[$0.assetToken] != nil }
                let subNoteH: Double = anySubNote ? 60 : 0
                let heroH = min(560, (usableH - heroNoteH - subNoteH - 24) * 0.56)
                let hRect = CGRect(x: innerX, y: contentTopY, width: innerW, height: heroH)
                appendStopPhoto(heroFrame, stopNumber: 1, rect: hRect, isHero: true)
                if let note = heroNote {
                    appendStopNote(note, token: heroFrame.assetToken, rect: CGRect(x: innerX, y: hRect.maxY + 10, width: innerW, height: 46))
                }
                let rowY = hRect.maxY + 22 + heroNoteH
                let subH = max(220, usableBottomY - rowY - subNoteH)
                let gap: Double = 20
                let subW = (innerW - gap * 2) / 3.0
                for (idx, sub) in others.prefix(3).enumerated() {
                    let sx = innerX + Double(idx) * (subW + gap)
                    let sRect = CGRect(x: sx, y: rowY, width: subW, height: subH)
                    appendStopPhoto(sub, stopNumber: idx + 2, rect: sRect, isHero: false)
                    if let sNote = notesByToken[sub.assetToken] {
                        appendStopNote(sNote, token: sub.assetToken, rect: CGRect(x: sx, y: sRect.maxY + 8, width: subW, height: 52))
                    }
                }
            } else {
                let heroNoteH: Double = heroNote != nil ? 68 : 0
                let hRect = CGRect(x: innerX, y: contentTopY, width: 572, height: usableH - heroNoteH)
                appendStopPhoto(heroFrame, stopNumber: 1, rect: hRect, isHero: true)
                if let note = heroNote {
                    appendStopNote(note, token: heroFrame.assetToken, rect: CGRect(x: innerX, y: hRect.maxY + 12, width: 572, height: 56))
                }
                let sideX = innerX + 596
                let sideW = innerW - 596
                let gap: Double = 16
                let totalNotesH = others.prefix(3).reduce(0.0) { $0 + (notesByToken[$1.assetToken] != nil ? 48.0 : 0.0) }
                let eachH = max(164, (usableH - gap * 2 - totalNotesH) / 3.0)
                var sy = contentTopY
                for (idx, sub) in others.prefix(3).enumerated() {
                    let sRect = CGRect(x: sideX, y: sy, width: sideW, height: eachH)
                    appendStopPhoto(sub, stopNumber: idx + 2, rect: sRect, isHero: false)
                    sy = sRect.maxY
                    if let sNote = notesByToken[sub.assetToken] {
                        appendStopNote(sNote, token: sub.assetToken, rect: CGRect(x: sideX, y: sy + 6, width: sideW, height: 42))
                        sy += 48
                    }
                    sy += gap
                }
            }
        }

        // Perforated tear-off line between side punch notches + bottom stub
        nodes.append(.line(ArtboardLineNode(
            id: "checkin::perforation",
            role: .decor,
            x1: cardX + 34,
            y1: notchY,
            x2: cardX + cardW - 34,
            y2: notchY,
            stroke: "rule",
            strokeWidth: 2,
            dash: [10, 8]
        )))

        // Factual tear-off stub content (verified EXIF time span if available + optional user footnote + swatches + seal)
        let verifiedTimestamps: [Date] = frames.compactMap { f in
            guard let m = snapshot.frameLocalMetadata[f.assetToken], m.hasReliableCaptureTime, let ts = m.capturedTimestamp else {
                return nil
            }
            return Date(timeIntervalSince1970: ts)
        }.sorted()

        let stubHeadline: String = {
            if let first = verifiedTimestamps.first, let last = verifiedTimestamps.last, verifiedTimestamps.count >= 2,
               last.timeIntervalSince(first) >= 60
            {
                return "\(formatAuthenticTime(first)) — \(formatAuthenticTime(last)) · \(frames.count) STOPS"
            }
            if let single = verifiedTimestamps.first ?? authenticDate {
                return "\(formatAuthenticDateTime(single)) · \(frames.count) STOPS"
            }
            return String(format: "CHECKED IN · %02d STOPS", frames.count)
        }()

        nodes.append(.text(ArtboardTextNode(
            id: "checkin::stub_meta",
            role: .label,
            x: innerX,
            y: notchY + 36,
            w: 620,
            h: 36,
            text: stubHeadline,
            style: "monoAccent",
            align: .start,
            vAlign: .middle,
            maxLines: 1
        )))

        if let foot = userFootNote {
            let fid = "ticket::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid,
                role: .caption,
                x: innerX,
                y: notchY + 84,
                w: 660,
                h: 54,
                text: foot,
                style: "subtitle",
                align: .start,
                vAlign: .middle,
                maxLines: 1
            )))
            textMap[fid] = .footNote
        } else {
            let swatchCount = min(5, paletteSpec.swatchHexes.count)
            for (idx, hex) in paletteSpec.swatchHexes.prefix(swatchCount).enumerated() {
                nodes.append(.rect(ArtboardRectNode(
                    id: "checkin::swatch_\(idx)",
                    role: .decor,
                    x: innerX + Double(idx) * 44,
                    y: notchY + 98,
                    w: 32,
                    h: 16,
                    r: 4,
                    fill: hex
                )))
            }
        }

        nodes.append(.use(ArtboardUseNode(
            id: "checkin::stamp",
            rotate: 12,
            role: .decor,
            symbol: "receiptStamp",
            x: innerX + innerW - 88,
            y: notchY + 96,
            scale: 1.05,
            color: "accent"
        )))

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // MARK: - Layout ⑤: 「从头看」 (Chronological / Sequential Storyboard · Hero Pauses Larger In Place)

    private static func buildFromStartNodes(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        paletteSpec: DerivedPaletteSpec,
        userTitle: String?,
        authenticDate: Date?,
        notesByToken: [String: String]
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let reliableTimes = frames.compactMap { f -> (String, TimeInterval)? in
            guard let m = snapshot.frameLocalMetadata[f.assetToken], m.hasReliableCaptureTime, let ts = m.capturedTimestamp else {
                return nil
            }
            return (f.assetToken, ts)
        }
        let orderedFrames: [SemanticFrame] = {
            if reliableTimes.count >= 2 {
                let tsMap = Dictionary(uniqueKeysWithValues: reliableTimes)
                return frames.enumerated().sorted { a, b in
                    let ta = tsMap[a.element.assetToken]
                    let tb = tsMap[b.element.assetToken]
                    if let ta, let tb, abs(ta - tb) > 0.5 { return ta < tb }
                    return a.offset < b.offset
                }.map(\.element)
            }
            return frames
        }()

        var topY: Double = 72
        if let title = userTitle {
            let titleId = "poster::title"
            nodes.append(.text(ArtboardTextNode(
                id: titleId,
                role: .title,
                x: 72,
                y: 56,
                w: 780,
                h: 64,
                text: title,
                style: "title",
                align: .start,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.65
            )))
            textMap[titleId] = .posterTitle
            topY = 148
        }
        if let date = authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "story::date",
                role: .label,
                x: 860,
                y: 70,
                w: 272,
                h: 36,
                text: formatAuthenticDate(date),
                style: "mono",
                align: .end,
                vAlign: .middle,
                maxLines: 1
            )))
            topY = max(topY, 134)
        }

        let bottomLimit: Double = 1524
        let totalSpan = bottomLimit - topY
        let gap: Double = 24
        let count = orderedFrames.count

        nodes.append(.line(ArtboardLineNode(
            id: "story::spine",
            role: .decor,
            x1: 88,
            y1: topY + 12,
            x2: 88,
            y2: bottomLimit - 12,
            stroke: "rule",
            strokeWidth: 2
        )))

        let weights: [Double] = orderedFrames.map { $0.assetToken == heroFrame.assetToken ? 1.78 : 1.0 }
        let weightSum = max(1.0, weights.reduce(0, +))
        let netPhotoSpan = totalSpan - gap * Double(max(0, count - 1))

        var curY = topY
        for (idx, frame) in orderedFrames.enumerated() {
            let isHero = frame.assetToken == heroFrame.assetToken
            let slotH = max(170, netPhotoSpan * (weights[idx] / weightSum))
            let hasNote = notesByToken[frame.assetToken] != nil
            let photoId = "photo::\(frame.assetToken)"
            photoMap[photoId] = frame.assetToken

            nodes.append(.ellipse(ArtboardEllipseNode(
                id: "story::dot_\(idx)",
                role: .decor,
                cx: 88,
                cy: curY + 24,
                rx: isHero ? 8 : 5,
                ry: isHero ? 8 : 5,
                fill: isHero ? "accent" : "muted"
            )))
            nodes.append(.text(ArtboardTextNode(
                id: "story::num_\(idx)",
                role: .label,
                x: 112,
                y: curY + 8,
                w: 74,
                h: 34,
                text: String(format: "%02d", idx + 1),
                style: isHero ? "monoAccent" : "mono",
                align: .start,
                vAlign: .middle,
                maxLines: 1
            )))

            let contentX: Double = 188
            let contentMaxW: Double = 944
            let hasFaces = !(assets[frame.assetToken]?.faces.isEmpty ?? true)

            if isHero {
                let heroNoteH: Double = hasNote ? 58 : 0
                let rawPH = max(210, slotH - heroNoteH)
                let pW = frame.aspectRatio < 0.85 ? min(contentMaxW, rawPH * max(0.75, frame.aspectRatio) * 1.15) : contentMaxW
                let naturalMaxH = frame.aspectRatio > 1.05 ? (pW / max(1.0, frame.aspectRatio)) * 1.28 : rawPH
                let pH = min(rawPH, max(320, naturalMaxH))
                let pRect = CGRect(x: contentX, y: curY, width: pW, height: pH)
                nodes.append(.photo(ArtboardPhotoNode(
                    id: photoId,
                    role: .hero,
                    x: pRect.minX,
                    y: pRect.minY,
                    w: pRect.width,
                    h: pRect.height,
                    asset: frame.assetToken,
                    mask: ArtboardPhotoMask(shape: .roundedRect, radius: 8),
                    cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                    grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken)),
                    shadow: ArtboardShadow(dx: 0, dy: 8, blur: 18, color: "#000000", opacity: paletteSpec.isDark ? 0.34 : 0.10)
                )))

                if let note = notesByToken[frame.assetToken] {
                    let noteId = "note::\(frame.assetToken)"
                    if pW < contentMaxW - 220 {
                        nodes.append(.text(ArtboardTextNode(
                            id: noteId,
                            role: .caption,
                            x: pRect.maxX + 26,
                            y: curY + 14,
                            w: contentX + contentMaxW - (pRect.maxX + 26),
                            h: min(220, pH - 20),
                            text: note,
                            style: "subtitle",
                            align: .start,
                            vAlign: .top,
                            maxLines: 4
                        )))
                    } else {
                        nodes.append(.text(ArtboardTextNode(
                            id: noteId,
                            role: .caption,
                            x: contentX,
                            y: pRect.maxY + 10,
                            w: contentMaxW,
                            h: 50,
                            text: note,
                            style: "subtitle",
                            align: .start,
                            vAlign: .top,
                            maxLines: 2
                        )))
                    }
                    textMap[noteId] = .photoNote(assetToken: frame.assetToken)
                }
            } else {
                let pW: Double = hasNote ? 560 : (frame.aspectRatio > 1.1 ? 760 : 520)
                let pRect = CGRect(x: contentX, y: curY, width: pW, height: slotH)
                nodes.append(.photo(ArtboardPhotoNode(
                    id: photoId,
                    role: .support,
                    x: pRect.minX,
                    y: pRect.minY,
                    w: pRect.width,
                    h: pRect.height,
                    asset: frame.assetToken,
                    mask: ArtboardPhotoMask(shape: .roundedRect, radius: 6),
                    cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                    grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken)),
                    shadow: ArtboardShadow(dx: 0, dy: 6, blur: 14, color: "#000000", opacity: paletteSpec.isDark ? 0.28 : 0.08)
                )))
                if let note = notesByToken[frame.assetToken] {
                    let noteId = "note::\(frame.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: noteId,
                        role: .caption,
                        x: pRect.maxX + 26,
                        y: curY + 8,
                        w: contentX + contentMaxW - (pRect.maxX + 26),
                        h: max(60, slotH - 16),
                        text: note,
                        style: "note",
                        align: .start,
                        vAlign: .middle,
                        maxLines: 3
                    )))
                    textMap[noteId] = .photoNote(assetToken: frame.assetToken)
                } else if let m = snapshot.frameLocalMetadata[frame.assetToken],
                          m.hasReliableCaptureTime,
                          let ts = m.capturedTimestamp
                {
                    nodes.append(.text(ArtboardTextNode(
                        id: "story::time_\(idx)",
                        role: .label,
                        x: pRect.maxX + 24,
                        y: curY + slotH - 42,
                        w: contentX + contentMaxW - (pRect.maxX + 24),
                        h: 34,
                        text: formatAuthenticTime(Date(timeIntervalSince1970: ts)),
                        style: "mono",
                        align: .start,
                        vAlign: .bottom,
                        maxLines: 1
                    )))
                }
            }

            curY += slotH + gap
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // MARK: - Layout ⑥: 「画刊页」 (Cinema Still / Magazine Cover / Polaroid Hand-Journal / Swiss Spread)

    private static func buildMagazinePageNodes(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        paletteSpec: DerivedPaletteSpec,
        userTitle: String?,
        authenticDate: Date?,
        notesByToken: [String: String]
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        if frames.count == 1 {
            let photoId = "photo::\(heroFrame.assetToken)"
            photoMap[photoId] = heroFrame.assetToken
            let hasFaces = !(assets[heroFrame.assetToken]?.faces.isEmpty ?? true)
            let isLandscape = heroFrame.aspectRatio > 1.12

            nodes.append(.rect(ArtboardRectNode(
                id: "mag::frame_border",
                role: .decor,
                x: 44,
                y: 44,
                w: 1112,
                h: 1512,
                r: 2,
                fill: "none",
                stroke: "rule",
                strokeWidth: 1.5
            )))

            if isLandscape {
                let frameH: Double = 640
                let frameY: Double = 420
                nodes.append(.rect(ArtboardRectNode(
                    id: "mag::cinema_mat",
                    role: .decor,
                    x: 72,
                    y: frameY - 22,
                    w: 1056,
                    h: frameH + 44,
                    fill: "card",
                    stroke: "rule",
                    strokeWidth: 1
                )))
                nodes.append(.photo(ArtboardPhotoNode(
                    id: photoId,
                    role: .hero,
                    x: 92,
                    y: frameY,
                    w: 1016,
                    h: frameH,
                    asset: heroFrame.assetToken,
                    mask: ArtboardPhotoMask(shape: .rect),
                    cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                    grade: photoGrade(for: heroFrame, isMono: snapshot.monochromeAssets.contains(heroFrame.assetToken))
                )))
                if let title = userTitle {
                    let tid = "poster::title"
                    nodes.append(.text(ArtboardTextNode(
                        id: tid,
                        role: .title,
                        x: 92,
                        y: 268,
                        w: 1016,
                        h: 78,
                        text: title,
                        style: "title",
                        align: .center,
                        vAlign: .bottom,
                        maxLines: 1,
                        minScale: 0.65
                    )))
                    textMap[tid] = .posterTitle
                }
                if let note = notesByToken[heroFrame.assetToken] {
                    let nid = "note::\(heroFrame.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid,
                        role: .caption,
                        x: 130,
                        y: frameY + frameH + 54,
                        w: 940,
                        h: 96,
                        text: note,
                        style: "subtitle",
                        align: .center,
                        vAlign: .top,
                        maxLines: 2
                    )))
                    textMap[nid] = .photoNote(assetToken: heroFrame.assetToken)
                }
            } else {
                var topY: Double = 88
                if let title = userTitle {
                    let tid = "poster::title"
                    nodes.append(.text(ArtboardTextNode(
                        id: tid,
                        role: .title,
                        x: 84,
                        y: 78,
                        w: 1032,
                        h: 72,
                        text: title,
                        style: "title",
                        align: .center,
                        vAlign: .middle,
                        maxLines: 1,
                        minScale: 0.65
                    )))
                    textMap[tid] = .posterTitle
                    topY = 174
                }
                let hasNote = notesByToken[heroFrame.assetToken] != nil
                let photoH = 1448.0 - topY - (hasNote ? 104 : 36)
                nodes.append(.photo(ArtboardPhotoNode(
                    id: photoId,
                    role: .hero,
                    x: 88,
                    y: topY,
                    w: 1024,
                    h: photoH,
                    asset: heroFrame.assetToken,
                    mask: ArtboardPhotoMask(shape: .rect),
                    cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                    grade: photoGrade(for: heroFrame, isMono: snapshot.monochromeAssets.contains(heroFrame.assetToken)),
                    shadow: ArtboardShadow(dx: 0, dy: 10, blur: 24, color: "#000000", opacity: paletteSpec.isDark ? 0.35 : 0.10)
                )))
                if let note = notesByToken[heroFrame.assetToken] {
                    let nid = "note::\(heroFrame.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid,
                        role: .caption,
                        x: 104,
                        y: topY + photoH + 26,
                        w: 992,
                        h: 72,
                        text: note,
                        style: "subtitle",
                        align: .center,
                        vAlign: .top,
                        maxLines: 2
                    )))
                    textMap[nid] = .photoNote(assetToken: heroFrame.assetToken)
                }
            }

            appendMagazineFooter(nodes: &nodes, paletteSpec: paletteSpec, authenticDate: authenticDate, count: 1)
            return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
        }

        let others = frames.filter { $0.assetToken != heroFrame.assetToken }
        let ordered = [heroFrame] + others

        if paletteSpec.prefersPolaroid {
            var topY: Double = 78
            if let title = userTitle {
                let tid = "poster::title"
                nodes.append(.text(ArtboardTextNode(
                    id: tid,
                    role: .title,
                    x: 72,
                    y: 56,
                    w: 780,
                    h: 64,
                    text: title,
                    style: "title",
                    align: .start,
                    vAlign: .middle,
                    maxLines: 1,
                    minScale: 0.65
                )))
                textMap[tid] = .posterTitle
                topY = 142
            }

            let rectsAndAngles: [(CGRect, Double)] = {
                switch ordered.count {
                case 2:
                    return [
                        (CGRect(x: 92, y: topY + 12, width: 700, height: 740), -2.2),
                        (CGRect(x: 470, y: topY + 560, width: 620, height: 670), 2.4),
                    ]
                case 3:
                    return [
                        (CGRect(x: 96, y: topY + 12, width: 690, height: 720), -1.8),
                        (CGRect(x: 640, y: topY + 410, width: 472, height: 530), 2.5),
                        (CGRect(x: 112, y: topY + 756, width: 510, height: 540), -1.4),
                    ]
                default:
                    return [
                        (CGRect(x: 78, y: topY + 8, width: 616, height: 660), -2.0),
                        (CGRect(x: 684, y: topY + 64, width: 448, height: 520), 2.2),
                        (CGRect(x: 102, y: topY + 706, width: 476, height: 560), 1.6),
                        (CGRect(x: 622, y: topY + 664, width: 500, height: 590), -1.8),
                    ]
                }
            }()

            for (idx, frame) in ordered.prefix(rectsAndAngles.count).enumerated() {
                let (rect, angle) = rectsAndAngles[idx]
                let photoId = "photo::\(frame.assetToken)"
                photoMap[photoId] = frame.assetToken
                let hasFaces = !(assets[frame.assetToken]?.faces.isEmpty ?? true)
                let bottomChin: Double = 84

                let polaroidNode = ArtboardPhotoNode(
                    id: photoId,
                    role: idx == 0 ? .hero : .support,
                    rotate: angle,
                    x: rect.minX,
                    y: rect.minY,
                    w: rect.width,
                    h: rect.height,
                    asset: frame.assetToken,
                    mask: ArtboardPhotoMask(shape: .polaroid, border: 20, bottom: bottomChin, frameFill: "card"),
                    cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                    grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken)),
                    shadow: ArtboardShadow(dx: 0, dy: 12, blur: 24, color: "#000000", opacity: 0.14)
                )
                nodes.append(.photo(polaroidNode))

                if let note = notesByToken[frame.assetToken] {
                    let noteId = "note::\(frame.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: noteId,
                        rotate: angle,
                        role: .caption,
                        x: rect.minX + 26,
                        y: rect.maxY - bottomChin + 14,
                        w: rect.width - 52,
                        h: bottomChin - 20,
                        text: note,
                        style: "caption",
                        align: .center,
                        vAlign: .middle,
                        maxLines: 2
                    )))
                    textMap[noteId] = .photoNote(assetToken: frame.assetToken)
                }
            }

            appendMagazineFooter(nodes: &nodes, paletteSpec: paletteSpec, authenticDate: authenticDate, count: ordered.count)
        } else {
            nodes.append(.rect(ArtboardRectNode(
                id: "mag::outer_rule",
                role: .decor,
                x: 44,
                y: 44,
                w: 1112,
                h: 1512,
                fill: "none",
                stroke: "rule",
                strokeWidth: 1.5
            )))

            var topY: Double = 84
            if let title = userTitle {
                let tid = "poster::title"
                nodes.append(.text(ArtboardTextNode(
                    id: tid,
                    role: .title,
                    x: 78,
                    y: 72,
                    w: 760,
                    h: 64,
                    text: title,
                    style: "title",
                    align: .start,
                    vAlign: .middle,
                    maxLines: 1,
                    minScale: 0.65
                )))
                textMap[tid] = .posterTitle
                nodes.append(.line(ArtboardLineNode(
                    id: "mag::header_rule",
                    role: .decor,
                    x1: 78,
                    y1: 150,
                    x2: 1122,
                    y2: 150,
                    stroke: "rule",
                    strokeWidth: 1.5
                )))
                topY = 178
            }

            let bottomY: Double = 1450
            let colGap: Double = 28
            let leftColW: Double = 590
            let rightColX: Double = 78 + leftColW + colGap
            let rightColW: Double = 1122 - rightColX

            let leftFrames: [SemanticFrame] = ordered.count == 4 ? [ordered[0], ordered[2]] : [ordered[0]]
            let rightFrames: [SemanticFrame] = ordered.count == 4 ? [ordered[1], ordered[3]] : Array(ordered.dropFirst())

            func layoutColumn(_ colFrames: [SemanticFrame], x: Double, width: Double, startY: Double, endY: Double, isLeft: Bool) {
                let n = colFrames.count
                guard n > 0 else { return }
                let rowGap: Double = 26
                let totalNotesH = colFrames.reduce(0.0) { $0 + (notesByToken[$1.assetToken] != nil ? 62.0 : 0.0) }
                let netH = (endY - startY) - rowGap * Double(max(0, n - 1)) - totalNotesH
                var y = startY
                for (i, frame) in colFrames.enumerated() {
                    let weight: Double = (n == 2 && isLeft) ? (i == 0 ? 0.62 : 0.38) : (n == 2 ? (i == 0 ? 0.42 : 0.58) : 1.0)
                    let rawH = max(210, netH * weight)
                    let maxNaturalH = (n == 1 && frame.aspectRatio > 1.05) ? min(rawH, width * 1.45) : min(rawH, 1260)
                    let h = max(210, maxNaturalH)
                    let yOffset = (n == 1 && h < rawH) ? (rawH - h) * 0.38 : 0
                    let pid = "photo::\(frame.assetToken)"
                    photoMap[pid] = frame.assetToken
                    let hasFaces = !(assets[frame.assetToken]?.faces.isEmpty ?? true)
                    nodes.append(.photo(ArtboardPhotoNode(
                        id: pid,
                        role: (isLeft && i == 0) ? .hero : .support,
                        x: x,
                        y: y + yOffset,
                        w: width,
                        h: h,
                        asset: frame.assetToken,
                        mask: ArtboardPhotoMask(shape: .roundedRect, radius: 4),
                        cropIntent: hasFaces ? .keepAllFaces : .salientCenter,
                        grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken))
                    )))
                    y += yOffset + h
                    if let note = notesByToken[frame.assetToken] {
                        let nid = "note::\(frame.assetToken)"
                        nodes.append(.text(ArtboardTextNode(
                            id: nid,
                            role: .caption,
                            x: x,
                            y: y + 10,
                            w: width,
                            h: 52,
                            text: note,
                            style: "note",
                            align: .start,
                            vAlign: .top,
                            maxLines: 2
                        )))
                        textMap[nid] = .photoNote(assetToken: frame.assetToken)
                        y += 62
                    }
                    y += rowGap
                }
            }

            layoutColumn(leftFrames, x: 78, width: leftColW, startY: topY, endY: bottomY, isLeft: true)
            layoutColumn(rightFrames, x: rightColX, width: rightColW, startY: topY, endY: bottomY, isLeft: false)
            appendMagazineFooter(nodes: &nodes, paletteSpec: paletteSpec, authenticDate: authenticDate, count: ordered.count)
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    private static func appendMagazineFooter(
        nodes: inout [ArtboardNode],
        paletteSpec: DerivedPaletteSpec,
        authenticDate: Date?,
        count: Int
    ) {
        let footY: Double = 1486
        let swatchCount = min(5, paletteSpec.swatchHexes.count)
        if swatchCount > 0 {
            let swW: Double = 28
            let swH: Double = 12
            let gap: Double = 8
            for (idx, hex) in paletteSpec.swatchHexes.prefix(swatchCount).enumerated() {
                nodes.append(.rect(ArtboardRectNode(
                    id: "mag::swatch_\(idx)",
                    role: .decor,
                    x: 78 + Double(idx) * (swW + gap),
                    y: footY + 10,
                    w: swW,
                    h: swH,
                    r: 2,
                    fill: hex
                )))
            }
        }
        let metaText: String = {
            if let d = authenticDate {
                return "\(formatAuthenticDate(d)) · \(count) FRAMES"
            }
            return String(format: "%02d FRAMES", count)
        }()
        nodes.append(.text(ArtboardTextNode(
            id: "mag::footer_meta",
            role: .label,
            x: 680,
            y: footY,
            w: 442,
            h: 36,
            text: metaText,
            style: "mono",
            align: .end,
            vAlign: .middle,
            maxLines: 1
        )))
    }

    // MARK: - Layout ⑦: 「满版封面」 (Full-Bleed Editorial Cover + SmileySans Masthead + InstrumentSerif Numeral)

    private static func buildCoverBleedNodes(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        paletteSpec: DerivedPaletteSpec,
        userTitle: String?,
        userFootNote: String?,
        authenticDate: Date?,
        notesByToken: [String: String]
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let others = frames.filter { $0.assetToken != heroFrame.assetToken }
        let heroId = "photo::\(heroFrame.assetToken)"
        let heroGrade = photoGrade(for: heroFrame, isMono: snapshot.monochromeAssets.contains(heroFrame.assetToken))
        let canDepthMatte = (heroFrame.supportsPersonMatte == true) && ((heroFrame.headroomRatio ?? 0) >= 0.12)

        let heroH: Double = others.isEmpty ? 1260 : (userTitle == nil ? 1116 : 980)
        nodes.append(.photo(ArtboardPhotoNode(
            id: heroId,
            role: .hero,
            x: 0,
            y: 0,
            w: 1200,
            h: heroH,
            asset: heroFrame.assetToken,
            cropIntent: .keepAllFaces,
            grade: heroGrade
        )))
        photoMap[heroId] = heroFrame.assetToken

        if let title = userTitle {
            let titleId = "poster::title"
            let placeBehindMatte = canDepthMatte && others.isEmpty
            nodes.append(.text(ArtboardTextNode(
                id: titleId,
                role: .title,
                x: 72,
                y: placeBehindMatte ? 88 : (heroH + 34),
                w: 820,
                h: 98,
                text: title,
                style: "masthead",
                fill: placeBehindMatte ? "#FAF7F2" : "ink",
                align: .start,
                vAlign: .middle,
                maxLines: 1,
                minScale: 0.62
            )))
            textMap[titleId] = .posterTitle

            if placeBehindMatte {
                nodes.append(.photo(ArtboardPhotoNode(
                    id: "hero::matte_fg",
                    role: .detail,
                    x: 0,
                    y: 0,
                    w: 1200,
                    h: heroH,
                    asset: heroFrame.assetToken,
                    cropIntent: .keepAllFaces,
                    grade: heroGrade,
                    matte: heroFrame.containsPortrait == true ? .person : .subject
                )))
            }
        }

        // Crisp editorial issue numeral & optical stamp in open lower paper margin
        let marginTop = heroH + (userTitle != nil && !(canDepthMatte && others.isEmpty) ? 140 : 42)
        nodes.append(.line(ArtboardLineNode(
            id: "bleed::rule",
            role: .decor,
            x1: 72,
            y1: heroH + 18,
            x2: 1128,
            y2: heroH + 18,
            stroke: "rule",
            strokeWidth: 1.2
        )))
        nodes.append(.text(ArtboardTextNode(
            id: "bleed::kicker",
            role: .label,
            x: 900,
            y: heroH + 114,
            w: 228,
            h: 32,
            text: "COVER EDITION · 首封",
            style: "kicker",
            size: 19,
            align: .end,
            maxLines: 1
        )))
        nodes.append(.text(ArtboardTextNode(
            id: "bleed::issue_no",
            role: .label,
            x: 940,
            y: heroH + 30,
            w: 188,
            h: 82,
            text: String(format: "No.%02d", frames.count),
            style: "latinDisplay",
            size: 58,
            align: .end,
            vAlign: .top,
            maxLines: 1
        )))

        if !others.isEmpty {
            let count = min(3, others.count)
            let gap: Double = 24
            let cardW = min(296.0, (810.0 - Double(max(0, count - 1)) * gap) / Double(count))
            let cardH: Double = userTitle == nil ? 256 : 228
            let stripY = min(1240.0, marginTop)
            for (idx, frame) in others.prefix(3).enumerated() {
                let cx = 72.0 + Double(idx) * (cardW + gap)
                let pid = "photo::\(frame.assetToken)"
                nodes.append(.rect(ArtboardRectNode(
                    id: "bleed::frame_bg_\(idx)",
                    role: .decor,
                    x: cx - 8,
                    y: stripY - 8,
                    w: cardW + 16,
                    h: cardH + 16,
                    r: 6,
                    fill: "card",
                    stroke: "rule",
                    strokeWidth: 1
                )))
                nodes.append(.photo(ArtboardPhotoNode(
                    id: pid,
                    role: .support,
                    x: cx,
                    y: stripY,
                    w: cardW,
                    h: cardH,
                    asset: frame.assetToken,
                    mask: ArtboardPhotoMask(shape: .roundedRect, radius: 4),
                    cropIntent: .keepAllFaces,
                    grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken))
                )))
                photoMap[pid] = frame.assetToken

                if let note = notesByToken[frame.assetToken] {
                    let nid = "note::\(frame.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid,
                        role: .body,
                        x: cx,
                        y: stripY + cardH + 14,
                        w: cardW,
                        h: 44,
                        text: note,
                        style: "caption",
                        size: 20,
                        maxLines: 1,
                        minScale: 0.72
                    )))
                    textMap[nid] = .photoNote(assetToken: frame.assetToken)
                }
            }
        }

        if let heroNote = notesByToken[heroFrame.assetToken] {
            let nid = "note::\(heroFrame.assetToken)"
            let noteY = others.isEmpty ? min(1450.0, marginTop + 20) : 1492.0
            nodes.append(.text(ArtboardTextNode(
                id: nid,
                role: .body,
                x: 72,
                y: noteY,
                w: 620,
                h: 48,
                text: heroNote,
                style: "note",
                maxLines: 1,
                minScale: 0.72
            )))
            textMap[nid] = .photoNote(assetToken: heroFrame.assetToken)
        }

        let colophonY: Double = 1536
        if let foot = userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid,
                role: .caption,
                x: 72,
                y: colophonY - 4,
                w: 520,
                h: 36,
                text: foot,
                style: "caption",
                maxLines: 1
            )))
            textMap[fid] = .footNote
        }
        let metaRight: String = {
            if let d = authenticDate {
                return "\(formatAuthenticDate(d)) · \(humanAspectLabel(heroFrame.aspectRatio))"
            }
            return "\(humanAspectLabel(heroFrame.aspectRatio)) · \(String(format: "%02dP", frames.count))"
        }()
        nodes.append(.text(ArtboardTextNode(
            id: "bleed::meta_footer",
            role: .label,
            x: 640,
            y: colophonY,
            w: 488,
            h: 32,
            text: metaRight,
            style: "mono",
            align: .end,
            maxLines: 1
        )))

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // MARK: - Layout ⑧: 「白边拍立得」 (Wide-Margin Polaroid Prints + Washi Tape + InstrumentSerif Italic Fig Numbers)

    private static func buildPolaroidNoteNodes(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        paletteSpec: DerivedPaletteSpec,
        userTitle: String?,
        userFootNote: String?,
        authenticDate: Date?,
        notesByToken: [String: String]
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let others = frames.filter { $0.assetToken != heroFrame.assetToken }
        let ordered = [heroFrame] + Array(others.prefix(3))

        // Header strip
        if let title = userTitle {
            let tid = "poster::title"
            nodes.append(.text(ArtboardTextNode(
                id: tid,
                role: .title,
                x: 84,
                y: 64,
                w: 760,
                h: 76,
                text: title,
                style: "title",
                maxLines: 1,
                minScale: 0.65
            )))
            textMap[tid] = .posterTitle
        }
        nodes.append(.text(ArtboardTextNode(
            id: "polaroid::header_idx",
            role: .label,
            x: 860,
            y: 76,
            w: 256,
            h: 48,
            text: authenticDate.map { formatAuthenticDate($0) } ?? String(format: "PRINT · %02d", ordered.count),
            style: "mono",
            align: .end,
            maxLines: 1
        )))

        struct PolaroidSlot {
            let x: Double
            let y: Double
            let w: Double
            let h: Double
            let tilt: Double
        }
        let slots: [PolaroidSlot] = {
            switch ordered.count {
            case 1:
                return [PolaroidSlot(x: 136, y: 176, w: 928, h: 1180, tilt: -0.8)]
            case 2:
                return [
                    PolaroidSlot(x: 92, y: 172, w: 660, h: 820, tilt: -1.5),
                    PolaroidSlot(x: 528, y: 748, w: 580, h: 684, tilt: 1.8),
                ]
            case 3:
                return [
                    PolaroidSlot(x: 84, y: 168, w: 620, h: 812, tilt: -1.2),
                    PolaroidSlot(x: 736, y: 204, w: 380, h: 520, tilt: 1.6),
                    PolaroidSlot(x: 560, y: 856, w: 548, h: 584, tilt: -1.4),
                ]
            default:
                return [
                    PolaroidSlot(x: 84, y: 164, w: 560, h: 684, tilt: -1.3),
                    PolaroidSlot(x: 676, y: 184, w: 440, h: 568, tilt: 1.5),
                    PolaroidSlot(x: 104, y: 896, w: 468, h: 556, tilt: 1.2),
                    PolaroidSlot(x: 616, y: 836, w: 496, h: 612, tilt: -1.4),
                ]
            }
        }()

        for (idx, frame) in ordered.enumerated() {
            let slot = slots[idx]
            let pid = "photo::\(frame.assetToken)"
            let bottomPad: Double = ordered.count == 1 ? 116 : 84
            nodes.append(.photo(ArtboardPhotoNode(
                id: pid,
                role: idx == 0 ? .hero : .support,
                rotate: slot.tilt,
                x: slot.x,
                y: slot.y,
                w: slot.w,
                h: slot.h,
                asset: frame.assetToken,
                mask: ArtboardPhotoMask(shape: .polaroid, border: 22, bottom: bottomPad, frameFill: "card"),
                cropIntent: .keepAllFaces,
                grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken)),
                shadow: ArtboardShadow(dx: 0, dy: 14, blur: 28, color: "#000000", opacity: 0.13)
            )))
            photoMap[pid] = frame.assetToken

            nodes.append(.use(ArtboardUseNode(
                id: "polaroid::tape_\(idx)",
                rotate: slot.tilt * -1.4,
                role: .decor,
                symbol: "tape",
                x: slot.x + slot.w * 0.5,
                y: slot.y + 4,
                scale: ordered.count == 1 ? 1.15 : 0.92,
                color: "tape"
            )))

            // Italic serif figure index on the white bottom border of the Polaroid
            nodes.append(.text(ArtboardTextNode(
                id: "polaroid::fig_\(idx)",
                role: .label,
                x: slot.x + 28,
                y: slot.y + slot.h - bottomPad + 18,
                w: 132,
                h: 44,
                text: String(format: "Fig.%02d", idx + 1),
                style: "latinItalic",
                size: ordered.count == 1 ? 34 : 26,
                maxLines: 1
            )))

            if let note = notesByToken[frame.assetToken] {
                let nid = "note::\(frame.assetToken)"
                nodes.append(.text(ArtboardTextNode(
                    id: nid,
                    role: .body,
                    x: slot.x + 156,
                    y: slot.y + slot.h - bottomPad + 20,
                    w: max(180, slot.w - 184),
                    h: 44,
                    text: note,
                    style: "note",
                    size: ordered.count == 1 ? 26 : 22,
                    align: .end,
                    maxLines: 1,
                    minScale: 0.70
                )))
                textMap[nid] = .photoNote(assetToken: frame.assetToken)
            }
        }

        if let foot = userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid,
                role: .caption,
                x: 84,
                y: 1508,
                w: 1032,
                h: 40,
                text: foot,
                style: "caption",
                align: .end,
                maxLines: 1
            )))
            textMap[fid] = .footNote
        }

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // MARK: - Layout ⑨: 「双联画册」 (Golden-Ratio Editorial Diptych + >=28% Whitespace + Hairline Rules)

    private static func buildEditorialDiptychNodes(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        paletteSpec: DerivedPaletteSpec,
        userTitle: String?,
        userFootNote: String?,
        authenticDate: Date?,
        notesByToken: [String: String]
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let others = Array(frames.filter { $0.assetToken != heroFrame.assetToken }.prefix(3))
        let isLandscapeHero = heroFrame.aspectRatio > 1.12

        // Fine editorial top margin rule + InstrumentSerif folio marker
        nodes.append(.line(ArtboardLineNode(
            id: "diptych::top_rule",
            role: .decor,
            x1: 84,
            y1: 124,
            x2: 1116,
            y2: 124,
            stroke: "rule",
            strokeWidth: 1
        )))
        nodes.append(.text(ArtboardTextNode(
            id: "diptych::folio_num",
            role: .label,
            x: 84,
            y: 52,
            w: 220,
            h: 64,
            text: String(format: "FOLIO / %02d", frames.count),
            style: "latinItalic",
            size: 32,
            maxLines: 1
        )))
        if let date = authenticDate {
            nodes.append(.text(ArtboardTextNode(
                id: "diptych::date",
                role: .label,
                x: 820,
                y: 66,
                w: 296,
                h: 36,
                text: formatAuthenticDate(date),
                style: "mono",
                align: .end,
                maxLines: 1
            )))
        }

        if let title = userTitle {
            let tid = "poster::title"
            nodes.append(.text(ArtboardTextNode(
                id: tid,
                role: .title,
                x: 312,
                y: 48,
                w: 500,
                h: 68,
                text: title,
                style: "title",
                align: .center,
                maxLines: 1,
                minScale: 0.65
            )))
            textMap[tid] = .posterTitle
        }

        let heroId = "photo::\(heroFrame.assetToken)"
        let heroRect: CGRect = {
            if others.isEmpty {
                return isLandscapeHero
                    ? CGRect(x: 112, y: 248, width: 976, height: 732)
                    : CGRect(x: 196, y: 184, width: 808, height: 1060)
            }
            return isLandscapeHero
                ? CGRect(x: 84, y: 168, width: 1032, height: 696)
                : CGRect(x: 84, y: 168, width: 652, height: 960)
        }()

        nodes.append(.photo(ArtboardPhotoNode(
            id: heroId,
            role: .hero,
            x: heroRect.minX,
            y: heroRect.minY,
            w: heroRect.width,
            h: heroRect.height,
            asset: heroFrame.assetToken,
            cropIntent: .keepAllFaces,
            grade: photoGrade(for: heroFrame, isMono: snapshot.monochromeAssets.contains(heroFrame.assetToken))
        )))
        photoMap[heroId] = heroFrame.assetToken

        if let heroNote = notesByToken[heroFrame.assetToken] {
            let nid = "note::\(heroFrame.assetToken)"
            nodes.append(.text(ArtboardTextNode(
                id: nid,
                role: .body,
                x: heroRect.minX,
                y: heroRect.maxY + 20,
                w: heroRect.width,
                h: 48,
                text: heroNote,
                style: "note",
                maxLines: 1,
                minScale: 0.72
            )))
            textMap[nid] = .photoNote(assetToken: heroFrame.assetToken)
        }

        // Contrasting tight detail inset plates across generous breathing room
        if !others.isEmpty {
            if isLandscapeHero {
                let count = others.count
                let gap: Double = 36
                let totalW: Double = 1032
                let slotW = min(340.0, (totalW - Double(max(0, count - 1)) * gap) / Double(count))
                let slotH: Double = 372
                let startX = 1116.0 - (Double(count) * slotW + Double(max(0, count - 1)) * gap)
                let topY: Double = notesByToken[heroFrame.assetToken] != nil ? 948 : 916
                for (idx, frame) in others.enumerated() {
                    let sx = startX + Double(idx) * (slotW + gap)
                    let pid = "photo::\(frame.assetToken)"
                    nodes.append(.photo(ArtboardPhotoNode(
                        id: pid,
                        role: .support,
                        x: sx,
                        y: topY,
                        w: slotW,
                        h: slotH,
                        asset: frame.assetToken,
                        cropIntent: .keepAllFaces,
                        grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken))
                    )))
                    photoMap[pid] = frame.assetToken
                    if let note = notesByToken[frame.assetToken] {
                        let nid = "note::\(frame.assetToken)"
                        nodes.append(.text(ArtboardTextNode(
                            id: nid,
                            role: .body,
                            x: sx,
                            y: topY + slotH + 14,
                            w: slotW,
                            h: 40,
                            text: note,
                            style: "caption",
                            maxLines: 1,
                            minScale: 0.72
                        )))
                        textMap[nid] = .photoNote(assetToken: frame.assetToken)
                    }
                }
            } else {
                // Vertical separator hairline + stacked smaller plates on the right column
                nodes.append(.line(ArtboardLineNode(
                    id: "diptych::v_rule",
                    role: .decor,
                    x1: 772,
                    y1: 168,
                    x2: 772,
                    y2: 1380,
                    stroke: "rule",
                    strokeWidth: 1
                )))
                let colX: Double = 808
                let colW: Double = 308
                let slotH: Double = others.count == 1 ? 420 : (others.count == 2 ? 360 : 284)
                let startY: Double = others.count == 1 ? 520 : 240
                let stepY: Double = slotH + 72
                for (idx, frame) in others.enumerated() {
                    let sy = startY + Double(idx) * stepY
                    let pid = "photo::\(frame.assetToken)"
                    nodes.append(.photo(ArtboardPhotoNode(
                        id: pid,
                        role: .support,
                        x: colX,
                        y: sy,
                        w: colW,
                        h: slotH,
                        asset: frame.assetToken,
                        cropIntent: .keepAllFaces,
                        grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken))
                    )))
                    photoMap[pid] = frame.assetToken
                    if let note = notesByToken[frame.assetToken] {
                        let nid = "note::\(frame.assetToken)"
                        nodes.append(.text(ArtboardTextNode(
                            id: nid,
                            role: .body,
                            x: colX,
                            y: sy + slotH + 10,
                            w: colW,
                            h: 38,
                            text: note,
                            style: "caption",
                            maxLines: 1,
                            minScale: 0.72
                        )))
                        textMap[nid] = .photoNote(assetToken: frame.assetToken)
                    }
                }
            }
        }

        // Palette swatches + colophon hairline
        nodes.append(.line(ArtboardLineNode(
            id: "diptych::bottom_rule",
            role: .decor,
            x1: 84,
            y1: 1468,
            x2: 1116,
            y2: 1468,
            stroke: "rule",
            strokeWidth: 1
        )))
        for (sIdx, hex) in paletteSpec.swatchHexes.prefix(4).enumerated() {
            nodes.append(.rect(ArtboardRectNode(
                id: "diptych::swatch_\(sIdx)",
                role: .decor,
                x: 84 + Double(sIdx) * 34,
                y: 1496,
                w: 22,
                h: 22,
                r: 11,
                fill: hex
            )))
        }
        if let foot = userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid,
                role: .caption,
                x: 248,
                y: 1490,
                w: 520,
                h: 36,
                text: foot,
                style: "caption",
                maxLines: 1
            )))
            textMap[fid] = .footNote
        }
        nodes.append(.text(ArtboardTextNode(
            id: "diptych::colophon",
            role: .label,
            x: 780,
            y: 1492,
            w: 336,
            h: 34,
            text: "\(humanAspectLabel(heroFrame.aspectRatio)) · \(paletteSpec.name)",
            style: "mono",
            align: .end,
            maxLines: 1
        )))

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // MARK: - Layout ⑩: 「胶片印样」 (Darkroom 35mm Contact Sheet + Frame Edge Codes + Grease-Pencil Hero Circle)

    private static func buildContactSheetNodes(
        frames: [SemanticFrame],
        heroFrame: SemanticFrame,
        assets: [String: ArtboardAssetMeta],
        snapshot: FolioSnapshot,
        paletteSpec: DerivedPaletteSpec,
        userTitle: String?,
        userFootNote: String?,
        authenticDate: Date?,
        notesByToken: [String: String]
    ) -> BuiltLayout {
        var nodes: [ArtboardNode] = []
        var photoMap: [String: String] = [:]
        var textMap: [String: ArtboardEditableTextTarget] = [:]

        let others = Array(frames.filter { $0.assetToken != heroFrame.assetToken }.prefix(3))

        // Procedural 35mm sprocket holes along left & right contact-sheet margins
        for row in 0..<18 {
            let sy = 96.0 + Double(row) * 80.0
            nodes.append(.rect(ArtboardRectNode(
                id: "contact::sprocket_l_\(row)",
                opacity: 0.36,
                role: .decor,
                x: 34,
                y: sy,
                w: 18,
                h: 28,
                r: 4,
                fill: "rule"
            )))
            nodes.append(.rect(ArtboardRectNode(
                id: "contact::sprocket_r_\(row)",
                opacity: 0.36,
                role: .decor,
                x: 1148,
                y: sy,
                w: 18,
                h: 28,
                r: 4,
                fill: "rule"
            )))
        }

        // Proof-sheet archival header
        nodes.append(.text(ArtboardTextNode(
            id: "contact::roll_code",
            role: .label,
            x: 84,
            y: 62,
            w: 420,
            h: 36,
            text: authenticDate.map { "PROOF // \(formatAuthenticDate($0))" } ?? String(format: "PROOF // ROLL %02dA", frames.count),
            style: "monoAccent",
            maxLines: 1
        )))
        if let title = userTitle {
            let tid = "poster::title"
            nodes.append(.text(ArtboardTextNode(
                id: tid,
                role: .title,
                x: 520,
                y: 52,
                w: 596,
                h: 64,
                text: title,
                style: "title",
                align: .end,
                maxLines: 1,
                minScale: 0.65
            )))
            textMap[tid] = .posterTitle
        }
        nodes.append(.line(ArtboardLineNode(
            id: "contact::header_rule",
            role: .decor,
            x1: 84,
            y1: 122,
            x2: 1116,
            y2: 122,
            stroke: "rule",
            strokeWidth: 1.2
        )))

        // Loupe-selected primary frame + grease-pencil selection mark
        let heroBox = others.isEmpty
            ? CGRect(x: 96, y: 168, width: 1008, height: 1160)
            : CGRect(x: 96, y: 164, width: 1008, height: 780)
        let heroId = "photo::\(heroFrame.assetToken)"
        nodes.append(.rect(ArtboardRectNode(
            id: "contact::hero_cell",
            role: .decor,
            x: heroBox.minX - 10,
            y: heroBox.minY - 10,
            w: heroBox.width + 20,
            h: heroBox.height + 20,
            fill: "card",
            stroke: "rule",
            strokeWidth: 1.5
        )))
        nodes.append(.photo(ArtboardPhotoNode(
            id: heroId,
            role: .hero,
            x: heroBox.minX,
            y: heroBox.minY,
            w: heroBox.width,
            h: heroBox.height,
            asset: heroFrame.assetToken,
            cropIntent: .keepAllFaces,
            grade: photoGrade(for: heroFrame, isMono: snapshot.monochromeAssets.contains(heroFrame.assetToken))
        )))
        photoMap[heroId] = heroFrame.assetToken

        // Editorial grease-pencil selection badge on bottom-right corner of selected hero
        nodes.append(.ellipse(ArtboardEllipseNode(
            id: "contact::grease_circle",
            opacity: 0.92,
            rotate: -8,
            role: .decor,
            cx: heroBox.maxX - 74,
            cy: heroBox.maxY - 46,
            rx: 56,
            ry: 28,
            fill: "none",
            stroke: "accent",
            strokeWidth: 3.5,
            dash: [18, 6]
        )))
        nodes.append(.text(ArtboardTextNode(
            id: "contact::hero_edge_no",
            role: .label,
            x: heroBox.minX,
            y: heroBox.maxY + 14,
            w: 220,
            h: 34,
            text: "► 01A  SELECT",
            style: "monoAccent",
            size: 19,
            maxLines: 1
        )))

        if let heroNote = notesByToken[heroFrame.assetToken] {
            let nid = "note::\(heroFrame.assetToken)"
            nodes.append(.text(ArtboardTextNode(
                id: nid,
                role: .body,
                x: heroBox.minX + 240,
                y: heroBox.maxY + 12,
                w: heroBox.width - 240,
                h: 40,
                text: heroNote,
                style: "note",
                align: .end,
                maxLines: 1,
                minScale: 0.72
            )))
            textMap[nid] = .photoNote(assetToken: heroFrame.assetToken)
        }

        // Contact strip for companion frames (02A..04A)
        if !others.isEmpty {
            let count = others.count
            let gap: Double = 24
            let stripY: Double = 1024
            let cellW = (1008.0 - Double(max(0, count - 1)) * gap) / Double(count)
            let cellH: Double = 336
            for (idx, frame) in others.enumerated() {
                let cx = 96.0 + Double(idx) * (cellW + gap)
                let pid = "photo::\(frame.assetToken)"
                nodes.append(.rect(ArtboardRectNode(
                    id: "contact::cell_\(idx)",
                    role: .decor,
                    x: cx - 6,
                    y: stripY - 6,
                    w: cellW + 12,
                    h: cellH + 12,
                    fill: "card",
                    stroke: "rule",
                    strokeWidth: 1
                )))
                nodes.append(.photo(ArtboardPhotoNode(
                    id: pid,
                    role: .support,
                    x: cx,
                    y: stripY,
                    w: cellW,
                    h: cellH,
                    asset: frame.assetToken,
                    cropIntent: .keepAllFaces,
                    grade: photoGrade(for: frame, isMono: snapshot.monochromeAssets.contains(frame.assetToken))
                )))
                photoMap[pid] = frame.assetToken

                nodes.append(.text(ArtboardTextNode(
                    id: "contact::edge_\(idx)",
                    role: .label,
                    x: cx,
                    y: stripY + cellH + 12,
                    w: 112,
                    h: 32,
                    text: String(format: "%02dA", idx + 2),
                    style: "monoAccent",
                    size: 18,
                    maxLines: 1
                )))

                if let note = notesByToken[frame.assetToken] {
                    let nid = "note::\(frame.assetToken)"
                    nodes.append(.text(ArtboardTextNode(
                        id: nid,
                        role: .body,
                        x: cx + 96,
                        y: stripY + cellH + 10,
                        w: max(120, cellW - 96),
                        h: 36,
                        text: note,
                        style: "caption",
                        align: .end,
                        maxLines: 1,
                        minScale: 0.70
                    )))
                    textMap[nid] = .photoNote(assetToken: frame.assetToken)
                }
            }
        }

        if let foot = userFootNote {
            let fid = "poster::footnote"
            nodes.append(.text(ArtboardTextNode(
                id: fid,
                role: .caption,
                x: 96,
                y: 1496,
                w: 620,
                h: 36,
                text: foot,
                style: "caption",
                maxLines: 1
            )))
            textMap[fid] = .footNote
        }
        nodes.append(.text(ArtboardTextNode(
            id: "contact::colophon",
            role: .label,
            x: 720,
            y: 1498,
            w: 384,
            h: 34,
            text: String(format: "%02d EXP · CONTACT PROOF", frames.count),
            style: "mono",
            align: .end,
            maxLines: 1
        )))

        return BuiltLayout(nodes: nodes, photoMap: photoMap, textMap: textMap)
    }

    // MARK: - Procedural Paper Craft SVG Path & Barcode Builders

    /// Generates a closed serrated thermal receipt SVG path with crisp top and bottom sawteeth.
    private static func zigzagReceiptPath(
        x: Double,
        y: Double,
        w: Double,
        h: Double,
        toothW: Double,
        toothH: Double
    ) -> String {
        let steps = max(8, Int((w / max(8, toothW)).rounded()))
        let dx = w / Double(steps)
        var parts: [String] = [String(format: "M %.1f %.1f", x, y + toothH)]
        for i in 0..<steps {
            let midX = x + (Double(i) + 0.5) * dx
            let endX = x + Double(i + 1) * dx
            parts.append(String(format: "L %.1f %.1f L %.1f %.1f", midX, y, endX, y + toothH))
        }
        parts.append(String(format: "L %.1f %.1f", x + w, y + h - toothH))
        for i in stride(from: steps - 1, through: 0, by: -1) {
            let midX = x + (Double(i) + 0.5) * dx
            let startX = x + Double(i) * dx
            parts.append(String(format: "L %.1f %.1f L %.1f %.1f", midX, y + h, startX, y + h - toothH))
        }
        parts.append("Z")
        return parts.joined(separator: " ")
    }

    /// Generates a closed rounded ticket card SVG path with left and right semicircular punch notches at `notchY`.
    private static func ticketCardPath(
        x: Double,
        y: Double,
        w: Double,
        h: Double,
        notchY: Double,
        notchR: Double,
        cornerR: Double
    ) -> String {
        let r = min(cornerR, 28)
        let nr = min(notchR, 28)
        let x1 = x + w
        let y1 = y + h
        return [
            String(format: "M %.1f %.1f", x + r, y),
            String(format: "L %.1f %.1f", x1 - r, y),
            String(format: "Q %.1f %.1f %.1f %.1f", x1, y, x1, y + r),
            String(format: "L %.1f %.1f", x1, notchY - nr),
            String(format: "A %.1f %.1f 0 0 0 %.1f %.1f", nr, nr, x1, notchY + nr),
            String(format: "L %.1f %.1f", x1, y1 - r),
            String(format: "Q %.1f %.1f %.1f %.1f", x1, y1, x1 - r, y1),
            String(format: "L %.1f %.1f", x + r, y1),
            String(format: "Q %.1f %.1f %.1f %.1f", x, y1, x, y1 - r),
            String(format: "L %.1f %.1f", x, notchY + nr),
            String(format: "A %.1f %.1f 0 0 0 %.1f %.1f", nr, nr, x, notchY - nr),
            String(format: "L %.1f %.1f", x, y + r),
            String(format: "Q %.1f %.1f %.1f %.1f", x, y, x + r, y),
            "Z",
        ].joined(separator: " ")
    }

    private static func appendDeterministicBarcode(
        into nodes: inout [ArtboardNode],
        seedText: String,
        x: Double,
        y: Double,
        totalWidth: Double,
        height: Double
    ) {
        let digest = Array(SHA256.hash(data: Data(seedText.utf8)))
        var curX = x
        var barIdx = 0
        while curX < x + totalWidth - 6 && barIdx < 28 {
            let byte = Int(digest[barIdx % digest.count])
            let barW = Double(2 + (byte % 4) * 2)
            let gapW = Double(3 + ((byte >> 3) % 3) * 2)
            if curX + barW > x + totalWidth { break }
            nodes.append(.rect(ArtboardRectNode(
                id: "receipt::bar_\(barIdx)",
                opacity: 0.78,
                role: .decor,
                x: curX,
                y: y,
                w: barW,
                h: height,
                fill: "ink"
            )))
            curX += barW + gapW
            barIdx += 1
        }
    }

    private static func humanAspectLabel(_ ratio: Double) -> String {
        if abs(ratio - 1.0) <= 0.08 { return "1:1 方画幅" }
        if ratio >= 1.42 { return "3:2 横画幅" }
        if ratio > 1.08 { return "4:3 横画幅" }
        if ratio <= 0.70 { return "2:3 竖画幅" }
        return "3:4 竖画幅"
    }

    // MARK: - Helpers (Authentic Date, Grading Bridge)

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

    public static func recommendedFilmStock(for frame: SemanticFrame) -> (lut: ArtboardFilmLUT, intensity: Double, agxRollOff: Double) {
        if frame.sceneCategory == .nightScene {
            return (.kodakCinema, 0.48, 0.44)
        }
        let warmTags: Set<String> = ["food", "dish", "hotpot", "meat", "dinner", "dessert", "bakery", "dog", "cat", "pet"]
        let hasWarmSubject = frame.containsPortrait == true
            || frame.containsPet == true
            || frame.sceneCategory == .goldenHour
            || frame.semanticTags.contains(where: { warmTags.contains($0.lowercased()) })
        if hasWarmSubject {
            return (.portraWarm, 0.44, 0.38)
        }
        return (.fujiClean, 0.40, 0.36)
    }

    private static func photoGrade(for frame: SemanticFrame, isMono: Bool) -> ArtboardPhotoGrade? {
        let g = frame.manualGrade
        // Honor explicit user "Original" reset (`manualGrade == .neutral`) without forcing a LUT
        if !isMono, let explicit = g, explicit.isNeutral {
            return nil
        }
        if isMono {
            let exposure = g?.exposureEv.map { max(-0.5, min(0.5, $0)) }
            let contrast = g.map { max(0.85, min(1.2, 1.0 + $0.contrast * 0.6)) }
            let fade = g.map { max(0.0, min(0.25, $0.fade)) }
            return ArtboardPhotoGrade(
                exposure: exposure,
                temperature: nil,
                tint: nil,
                saturation: 0.0,
                contrast: contrast,
                fade: fade,
                lut: nil,
                lutIntensity: nil,
                agxRollOff: 0.34
            )
        }

        let stock = recommendedFilmStock(for: frame)
        guard let g else {
            // Default subtle editorial film stock + AgX highlight shoulder protection on unedited daily snapshots
            return ArtboardPhotoGrade(
                lut: stock.lut,
                lutIntensity: stock.intensity,
                agxRollOff: stock.agxRollOff
            )
        }
        let chosenLUT: ArtboardFilmLUT = g.tempDeltaK >= 180
            ? .portraWarm
            : (g.tempDeltaK <= -180 ? .fujiClean : stock.lut)
        return ArtboardPhotoGrade(
            exposure: g.exposureEv.map { max(-0.5, min(0.5, $0)) },
            temperature: max(-1000.0, min(1000.0, Double(g.tempDeltaK))),
            tint: nil,
            saturation: nil,
            contrast: max(0.85, min(1.2, 1.0 + g.contrast * 0.6)),
            fade: max(0.0, min(0.25, g.fade)),
            lut: chosenLUT,
            lutIntensity: 0.42,
            agxRollOff: 0.38
        )
    }

    private static func gradeSignature(for frame: SemanticFrame, isMono: Bool) -> String {
        let stock = recommendedFilmStock(for: frame)
        if let g = frame.manualGrade {
            let modeTag = g.isNeutral ? "orig" : stock.lut.rawValue
            return "\(isMono ? 1 : 0),\(modeTag),\(g.tempDeltaK),\(String(format: "%.2f", g.contrast)),\(String(format: "%.2f", g.fade)),\(String(format: "%.2f", g.exposureEv ?? 0))"
        }
        return "\(isMono ? 1 : 0),auto_\(stock.lut.rawValue)"
    }
}
