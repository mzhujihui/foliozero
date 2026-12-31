import Foundation

// MARK: - Moments 9-Grid Visual-Balance Planner

public struct MomentsGridCell: Sendable, Equatable, Identifiable {
    public var id: String { frame.assetToken }
    public let slotIndex: Int
    public let frame: SemanticFrame
    public let isCenterHero: Bool
    public let isPortraitProtected: Bool
    public let isNightProtected: Bool
    public let selectionReason: String?

    public init(
        slotIndex: Int,
        frame: SemanticFrame,
        isCenterHero: Bool,
        isPortraitProtected: Bool,
        isNightProtected: Bool,
        selectionReason: String? = nil
    ) {
        self.slotIndex = slotIndex
        self.frame = frame
        self.isCenterHero = isCenterHero
        self.isPortraitProtected = isPortraitProtected
        self.isNightProtected = isNightProtected
        self.selectionReason = selectionReason
    }
}

/// Natural adaptive row layout for 1–9 curated photos (no empty boxes, no fake "centered cover" on <9 photos).
public enum MomentsGridLayoutSpec {
    /// Returns row-by-row slot indices for 1–9 photos:
    /// 1: [0] | 2: [0,1] | 3: [0,1,2] | 4: 2x2 | 5: 3+2 | 6: 3+3 | 7: 3+3+1 | 8: 3+3+2 | 9: 3x3.
    public static func rowDistribution(for count: Int) -> [[Int]] {
        let clamped = max(0, min(9, count))
        switch clamped {
        case 0: return []
        case 1: return [[0]]
        case 2: return [[0, 1]]
        case 3: return [[0, 1, 2]]
        case 4: return [[0, 1], [2, 3]]
        case 5: return [[0, 1, 2], [3, 4]]
        case 6: return [[0, 1, 2], [3, 4, 5]]
        case 7: return [[0, 1, 2], [3, 4, 5], [6]]
        case 8: return [[0, 1, 2], [3, 4, 5], [6, 7]]
        default: return [[0, 1, 2], [3, 4, 5], [6, 7, 8]]
        }
    }

    /// Only 9 photos form a true 3×3 Moments grid with center slot index 4.
    /// For 1–8 photos, the primary photo sits naturally at index 0 (never pushed into an awkward tail corner).
    public static func heroSlotIndex(for count: Int) -> Int {
        count >= 9 ? 4 : 0
    }

    public static func displayFormatName(for count: Int) -> String {
        count >= 9 ? fzL("grid.label_full") : fzL("grid.label_single", max(1, count))
    }

    /// Exact geometry for the Moments grid plate so Polaroid inner frame padding never pushes
    /// rows beyond `plateWidth` or causes edge clipping.
    public struct PlateMetrics: Equatable, Sendable {
        public let matPadding: Double
        public let gap: Double
        public let plateWidth: Double
        public let maxColumns: Int
        public let outerTileSide: Double
        public let tileInset: Double
        public let photoSide: Double

        public var totalRowWidth: Double {
            guard maxColumns > 0 else { return 0 }
            return Double(maxColumns) * outerTileSide + gap * Double(maxColumns - 1)
        }
    }

    public static func plateMetrics(
        contentWidth: Double,
        photoCount: Int,
        frameStyle: EditorialFrameStyle
    ) -> PlateMetrics {
        let rows = rowDistribution(for: photoCount)
        let matPadding: Double = switch frameStyle {
        case .galleryMat, .celadonJournal: 14
        case .polaroidCard: 12
        case .newsprintRule, .cinemaLetterbox, .walnutDarkroom: 11
        case .clean: 8
        }
        let gap: Double = switch frameStyle {
        case .galleryMat, .celadonJournal: 8
        case .polaroidCard: 9
        case .newsprintRule: 4
        case .cinemaLetterbox, .walnutDarkroom: 6
        case .clean: 5
        }
        let plateWidth = max(220, contentWidth - matPadding * 2)
        let maxColumns = max(1, rows.map(\.count).max() ?? 1)
        let outerTileSide = floor((plateWidth - gap * Double(maxColumns - 1)) / Double(maxColumns))
        let tileInset: Double = (frameStyle == .polaroidCard) ? 2.5 : 0
        let photoSide = max(1, outerTileSide - tileInset * 2)
        return PlateMetrics(
            matPadding: matPadding,
            gap: gap,
            plateWidth: plateWidth,
            maxColumns: maxColumns,
            outerTileSide: outerTileSide,
            tileInset: tileInset,
            photoSide: photoSide
        )
    }
}

public enum MomentsGridPlanner {
    private static let diningCohesionTokens: Set<String> = [
        "food", "meal", "dish", "cuisine", "dining", "restaurant", "cafe", "coffee", "espresso",
        "latte", "tea", "matcha", "bakery", "dessert", "cake", "pastry", "bread", "noodle",
        "ramen", "soup", "hotpot", "hot_pot", "barbecue", "grill", "steak", "meat", "seafood",
        "sushi", "pizza", "burger", "pasta", "salad", "drink", "beverage", "tableware", "plate", "bowl", "cup",
    ]

    private static let petCohesionTokens: Set<String> = [
        "dog", "puppy", "canine", "retriever", "corgi", "poodle", "husky", "shiba", "beagle",
        "bulldog", "terrier", "cat", "kitten", "feline", "tabby", "siamese", "rabbit", "bunny", "hamster",
    ]

    /// Selects the best automatic cover across the entire eligible set (combining aesthetics,
    /// sharpness, balanced subject coverage, and dominant-scene cohesion so off-topic outliers
    /// don't hijack a dining/pet/portrait set).
    public static func selectAutoCover(
        from eligible: [SemanticFrame],
        localMetadata: [String: FrameLocalMetadata] = [:]
    ) -> SemanticFrame? {
        guard !eligible.isEmpty else { return nil }
        if eligible.count == 1 { return eligible[0] }

        // Detect dominant collection archetype (dining / pet / portrait / night)
        func frameTokens(_ f: SemanticFrame) -> Set<String> {
            var set = Set(f.semanticTags.map { $0.lowercased() })
            if let classified = localMetadata[f.assetToken]?.classifiedTags {
                for t in classified where t.confidence >= 0.35 {
                    let id = t.identifier.lowercased()
                    set.insert(id)
                    for part in id.split(separator: "_") { set.insert(String(part)) }
                }
            }
            return set
        }

        let diningMatches = eligible.map { !frameTokens($0).isDisjoint(with: diningCohesionTokens) }
        let petMatches = eligible.map { f in
            let metaPet = (localMetadata[f.assetToken]?.detectedFaceBoxes ?? []).contains { $0.kind == .pet }
            return metaPet || !frameTokens(f).isDisjoint(with: petCohesionTokens)
        }
        let portraitMatches = eligible.map { $0.containsPortrait == true || $0.sceneCategory == .portrait }

        let diningRatio = Double(diningMatches.filter { $0 }.count) / Double(eligible.count)
        let petRatio = Double(petMatches.filter { $0 }.count) / Double(eligible.count)
        let portraitRatio = Double(portraitMatches.filter { $0 }.count) / Double(eligible.count)

        let dominantKind: String? = {
            if diningRatio >= 0.50 { return "dining" }
            if petRatio >= 0.50 { return "pet" }
            if portraitRatio >= 0.50 { return "portrait" }
            return nil
        }()

        return eligible.enumerated().max { lhs, rhs in
            let scoreA = autoCoverScore(
                for: lhs.element,
                metadata: localMetadata[lhs.element.assetToken],
                matchesDominant: matchesDominantKind(
                    dominantKind,
                    isDining: diningMatches[lhs.offset],
                    isPet: petMatches[lhs.offset],
                    isPortrait: portraitMatches[lhs.offset]
                )
            )
            let scoreB = autoCoverScore(
                for: rhs.element,
                metadata: localMetadata[rhs.element.assetToken],
                matchesDominant: matchesDominantKind(
                    dominantKind,
                    isDining: diningMatches[rhs.offset],
                    isPet: petMatches[rhs.offset],
                    isPortrait: portraitMatches[rhs.offset]
                )
            )
            return scoreA < scoreB
        }?.element
    }

    private static func matchesDominantKind(
        _ kind: String?,
        isDining: Bool,
        isPet: Bool,
        isPortrait: Bool
    ) -> Bool? {
        guard let kind else { return nil }
        switch kind {
        case "dining": return isDining
        case "pet": return isPet
        case "portrait": return isPortrait
        default: return nil
        }
    }

    private static func autoCoverScore(
        for frame: SemanticFrame,
        metadata: FrameLocalMetadata?,
        matchesDominant: Bool?
    ) -> Double {
        let coverage = frame.subjectCoverage ?? (frame.saliencyBox.width * frame.saliencyBox.height)
        let coverageBonus: Double = (coverage >= 0.16 && coverage <= 0.72) ? 1.0 : 0.45
        let faceBonus = metadata?.faceCaptureQuality ?? (frame.containsPortrait == true ? 0.65 : 0.5)
        var score = frame.aestheticsScore * 0.52
            + frame.sharpnessScore * 0.24
            + coverageBonus * 0.14
            + faceBonus * 0.06
        if let matchesDominant {
            score += matchesDominant ? 0.16 : -0.10
        }
        if let shadow = frame.toneProfile?.shadowRatio, shadow > 0.78 {
            score -= 0.14
        }
        if metadata?.eyesOpenDetected == false {
            score -= 0.28
        }
        if metadata?.isUtility == true {
            score *= 0.50
        }
        return score
    }

    /// Plans up to 9 curated frames across the ENTIRE eligible set (never truncating with `prefix(9)`):
    /// 1. When `pinnedOrder` is supplied (user-edited slots/swaps), strictly preserves member identity & positions.
    /// 2. Always includes the user-locked cover (even if at index 10 or 24) and all explicitly locked frames.
    /// 3. Fills remaining slots by greedy quality × diversity (penalizing duplicate clusters, repeated scenes,
    ///    and clashing dominant colors while rewarding uncovered time buckets).
    /// 4. Anchors the hero cover at center slot (index 4) ONLY for a full 9-photo grid; for 1–8 photos,
    ///    keeps natural reading order with the hero first so 3/5/7-photo layouts never misalign.
    public static func planGrid(
        frames: [SemanticFrame],
        coverAssetToken: String?,
        userLockedCoverToken: String? = nil,
        localMetadata: [String: FrameLocalMetadata] = [:],
        pinnedOrder: [String]? = nil
    ) -> [MomentsGridCell] {
        let eligible = frames.filter { !$0.isCulled }
        guard !eligible.isEmpty else { return [] }
        let eligibleByToken = Dictionary(uniqueKeysWithValues: eligible.map { ($0.assetToken, $0) })

        // 1. Resolve hero across the ENTIRE eligible set
        let heroFrame: SemanticFrame = {
            if let pinned = userLockedCoverToken,
               let matched = eligibleByToken[pinned]
            {
                return matched
            }
            if let cover = coverAssetToken,
               let matched = eligibleByToken[cover]
            {
                return matched
            }
            let lockedCandidates = eligible.filter(\.locked)
            if let bestLocked = selectAutoCover(from: lockedCandidates, localMetadata: localMetadata) {
                return bestLocked
            }
            return selectAutoCover(from: eligible, localMetadata: localMetadata) ?? eligible[0]
        }()

        let targetCount = min(9, eligible.count)

        // 1.5 If user has an explicit persisted Moments order, preserve members and slot positions verbatim.
        if let pinnedOrder, !pinnedOrder.isEmpty {
            var orderedFrames: [SemanticFrame] = []
            var seen = Set<String>()
            for token in pinnedOrder where orderedFrames.count < targetCount {
                if let frame = eligibleByToken[token], seen.insert(token).inserted {
                    orderedFrames.append(frame)
                }
            }
            // Ensure explicitly user-locked cover is always present in the grid
            if let lockedCover = userLockedCoverToken,
               let coverFrame = eligibleByToken[lockedCover],
               !seen.contains(lockedCover)
            {
                let preferredIdx = min(MomentsGridLayoutSpec.heroSlotIndex(for: max(orderedFrames.count, 1)), max(0, orderedFrames.count - 1))
                if orderedFrames.count < targetCount {
                    orderedFrames.insert(coverFrame, at: preferredIdx)
                } else if !orderedFrames.isEmpty {
                    orderedFrames[preferredIdx] = coverFrame
                }
                seen.insert(lockedCover)
            }
            if !orderedFrames.isEmpty {
                let effectiveHeroToken = userLockedCoverToken ?? coverAssetToken ?? orderedFrames.first?.assetToken
                return orderedFrames.enumerated().map { idx, f in
                    MomentsGridCell(
                        slotIndex: idx,
                        frame: f,
                        isCenterHero: f.assetToken == effectiveHeroToken,
                        isPortraitProtected: f.sceneCategory == .portrait || f.containsPortrait == true,
                        isNightProtected: f.sceneCategory == .nightScene,
                        selectionReason: localMetadata[f.assetToken]?.selectionReason
                    )
                }
            }
        }

        // 2. Always include hero + every explicitly locked frame across the full eligible set
        var selected: [SemanticFrame] = [heroFrame]
        var selectedTokens = Set<String>([heroFrame.assetToken])

        let otherLocked = eligible
            .filter { $0.locked && !selectedTokens.contains($0.assetToken) }
            .sorted {
                frameQualityScore(for: $0, metadata: localMetadata[$0.assetToken])
                    > frameQualityScore(for: $1, metadata: localMetadata[$1.assetToken])
            }
        for lockedFrame in otherLocked where selected.count < targetCount {
            selected.append(lockedFrame)
            selectedTokens.insert(lockedFrame.assetToken)
        }

        // 3. Fill remaining slots across the full eligible pool via quality × diversity
        var remainingPool = eligible.filter { !selectedTokens.contains($0.assetToken) }
        while selected.count < targetCount && !remainingPool.isEmpty {
            var bestIdx = 0
            var bestScore = -Double.greatestFiniteMagnitude
            for (idx, candidate) in remainingPool.enumerated() {
                let quality = frameQualityScore(for: candidate, metadata: localMetadata[candidate.assetToken])
                let diversity = diversityMultiplier(
                    for: candidate,
                    alreadySelected: selected,
                    localMetadata: localMetadata
                )
                let combined = quality * diversity
                if combined > bestScore {
                    bestScore = combined
                    bestIdx = idx
                }
            }
            let winner = remainingPool.remove(at: bestIdx)
            selected.append(winner)
            selectedTokens.insert(winner.assetToken)
        }

        let others = selected.filter { $0.assetToken != heroFrame.assetToken }

        // For 1–8 frames, keep natural reading order with hero first (no forced center slot 4 in 5/7-photo grids)
        if selected.count < 9 {
            let ordered = [heroFrame] + others
            return ordered.enumerated().map { idx, f in
                MomentsGridCell(
                    slotIndex: idx,
                    frame: f,
                    isCenterHero: idx == 0,
                    isPortraitProtected: f.sceneCategory == .portrait || f.containsPortrait == true,
                    isNightProtected: f.sceneCategory == .nightScene,
                    selectionReason: localMetadata[f.assetToken]?.selectionReason
                )
            }
        }

        // 4. Chronological breathing order around center hero (slot 4),
        // keeping genuine time progression while preventing two night frames from clumping adjacently.
        let orderedOthers: [SemanticFrame] = {
            let hasReliableOrder = others.contains { localMetadata[$0.assetToken]?.capturedDate != nil }
                || others.allSatisfy { !$0.capturedTimeBucket.isEmpty && $0.capturedTimeBucket != OnDevicePhotoAnalyzer.unknownTimeBucket }
            if hasReliableOrder {
                return others.sorted { a, b in
                    if let da = localMetadata[a.assetToken]?.capturedDate,
                       let db = localMetadata[b.assetToken]?.capturedDate,
                       da != db
                    {
                        return da < db
                    }
                    if a.capturedTimeBucket != b.capturedTimeBucket {
                        return a.capturedTimeBucket < b.capturedTimeBucket
                    }
                    return a.aestheticsScore > b.aestheticsScore
                }
            }
            return others
        }()

        let outerSlotIndices = [0, 1, 2, 3, 5, 6, 7, 8]
        var slots = Array<SemanticFrame?>(repeating: nil, count: 9)
        slots[4] = heroFrame
        for (offset, frame) in orderedOthers.prefix(8).enumerated() {
            slots[outerSlotIndices[offset]] = frame
        }

        // Preserve diagonal balance when two night frames land on adjacent slots (e.g. slots 7 & 8 -> swap 6 & 7)
        let nightIndices = slots.enumerated().compactMap { idx, frame -> Int? in
            frame?.sceneCategory == .nightScene ? idx : nil
        }
        if nightIndices.count == 2 && abs(nightIndices[0] - nightIndices[1]) == 1 {
            let first = nightIndices[0]
            let second = nightIndices[1]
            if first == 7 && second == 8 {
                slots.swapAt(6, 7)
            } else if first == 0 && second == 1 {
                slots.swapAt(1, 2)
            } else if first == 6 && second == 7 {
                slots.swapAt(7, 8)
            } else if first == 2 && second == 3 {
                slots.swapAt(3, 6)
            } else if first == 5 && second == 6 {
                slots.swapAt(2, 5)
            } else {
                let candidate = outerSlotIndices.first { candidateIdx in
                    candidateIdx != first && candidateIdx != second && abs(candidateIdx - first) > 1
                }
                if let candidate {
                    slots.swapAt(second, candidate)
                }
            }
        }

        return slots.enumerated().compactMap { idx, optFrame in
            guard let f = optFrame else { return nil }
            return MomentsGridCell(
                slotIndex: idx,
                frame: f,
                isCenterHero: idx == 4,
                isPortraitProtected: f.sceneCategory == .portrait || f.containsPortrait == true,
                isNightProtected: f.sceneCategory == .nightScene,
                selectionReason: localMetadata[f.assetToken]?.selectionReason
            )
        }
    }

    private static func frameQualityScore(for frame: SemanticFrame, metadata: FrameLocalMetadata?) -> Double {
        let coverage = frame.subjectCoverage ?? (frame.saliencyBox.width * frame.saliencyBox.height)
        let coverageBonus: Double = (coverage >= 0.15 && coverage <= 0.78) ? 1.0 : 0.55
        let faceBonus = metadata?.faceCaptureQuality ?? (frame.containsPortrait == true ? 0.65 : 0.50)
        var score = frame.aestheticsScore * 0.50
            + frame.sharpnessScore * 0.30
            + coverageBonus * 0.12
            + faceBonus * 0.08
        if metadata?.eyesOpenDetected == false {
            score -= 0.25
        }
        if metadata?.isUtility == true {
            score *= 0.65
        }
        return max(0.05, score)
    }

    private static func diversityMultiplier(
        for candidate: SemanticFrame,
        alreadySelected: [SemanticFrame],
        localMetadata: [String: FrameLocalMetadata]
    ) -> Double {
        var factor = 1.0

        // 1. Strongly penalize duplicate clusters
        let sameClusterCount = alreadySelected.filter { $0.clusterId == candidate.clusterId }.count
        if sameClusterCount == 1 {
            factor *= 0.38
        } else if sameClusterCount >= 2 {
            factor *= 0.20
        }

        // 2. Mildly balance scene categories across the 9 slots without letting very low-quality frames sneak in
        let sameSceneCount = alreadySelected.filter { $0.sceneCategory == candidate.sceneCategory }.count
        factor *= max(0.72, 1.0 - Double(sameSceneCount) * 0.05)

        // 3. Penalize near-identical dominant primary colors
        if let candHex = candidate.dominantPalette.first,
           let candRGB = parseHexRGB(candHex)
        {
            let hasVerySimilarColor = alreadySelected.contains { existing in
                guard let exHex = existing.dominantPalette.first,
                      let exRGB = parseHexRGB(exHex)
                else { return false }
                let dr = candRGB.0 - exRGB.0
                let dg = candRGB.1 - exRGB.1
                let db = candRGB.2 - exRGB.2
                return sqrt(dr * dr + dg * dg + db * db) < 0.14
            }
            if hasVerySimilarColor {
                factor *= 0.80
            }
        }

        // 4. Reward covering an unseen real time bucket
        if let meta = localMetadata[candidate.assetToken], meta.hasReliableCaptureTime,
           candidate.capturedTimeBucket != OnDevicePhotoAnalyzer.unknownTimeBucket
        {
            let bucketAlreadyCovered = alreadySelected.contains {
                $0.capturedTimeBucket == candidate.capturedTimeBucket
            }
            if !bucketAlreadyCovered {
                factor *= 1.08
            }
        }

        return factor
    }

    private static func parseHexRGB(_ hex: String) -> (Double, Double, Double)? {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let val = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((val & 0xFF0000) >> 16) / 255.0
        let g = Double((val & 0x00FF00) >> 8) / 255.0
        let b = Double(val & 0x0000FF) / 255.0
        return (r, g, b)
    }
}

// MARK: - Editorial 3:4 Carousel Deck Planner (Magazine Cards)

public struct EditorialCarouselSlide: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, Equatable {
        case cover
        case singlePlate
        case diptych
        case triptychPlate
        case cinemaWide
    }

    public let id: String
    public let pageIndex: Int
    public let totalPages: Int
    public let kind: Kind
    public let frames: [SemanticFrame]
    public let title: String
    public let subtitle: String?
    public let caption: String
    public let issueLabel: String
    public let paletteHexes: [String]

    public init(
        id: String,
        pageIndex: Int,
        totalPages: Int,
        kind: Kind,
        frames: [SemanticFrame],
        title: String,
        subtitle: String? = nil,
        caption: String,
        issueLabel: String,
        paletteHexes: [String]
    ) {
        self.id = id
        self.pageIndex = pageIndex
        self.totalPages = totalPages
        self.kind = kind
        self.frames = frames
        self.title = title
        self.subtitle = subtitle
        self.caption = caption
        self.issueLabel = issueLabel
        self.paletteHexes = paletteHexes
    }
}

public enum EditorialCarouselPlanner {
    /// Platform hard ceiling (Xiaohongshu max 18 slides per post).
    public static let maxSlideCount = 18

    /// Plans a restrained, zero-jargon sequence of 3:4 magazine cards covering curated frames.
    /// Enforces the 18-page hard ceiling and adapts slide composition to `archetype` (triptych plate, cinema widescreen, or editorial deck).
    /// Demo-specific titles & scene copy NEVER leak to user-imported photo sets.
    public static func planSlides(
        frames: [SemanticFrame],
        coverAssetToken: String?,
        title: String,
        narrativeAnchor: String?,
        paletteHexes: [String],
        userLockedCoverToken: String? = nil,
        localMetadata: [String: FrameLocalMetadata] = [:],
        isBuiltInDemo: Bool? = nil,
        pinnedOrder: [String]? = nil,
        archetype: AdaptivePresentationArchetype? = nil
    ) -> [EditorialCarouselSlide] {
        let allEligible = frames.filter { !$0.isCulled }
        guard !allEligible.isEmpty else { return [] }
        let eligibleByToken = Dictionary(uniqueKeysWithValues: allEligible.map { ($0.assetToken, $0) })

        let eligible: [SemanticFrame] = {
            guard let pinnedOrder, !pinnedOrder.isEmpty else { return allEligible }
            var seen = Set<String>()
            let resolved = pinnedOrder.compactMap { token -> SemanticFrame? in
                guard seen.insert(token).inserted else { return nil }
                return eligibleByToken[token]
            }
            return resolved.isEmpty ? allEligible : resolved
        }()

        let isDemo = isBuiltInDemo ?? eligible.allSatisfy { $0.assetToken.hasPrefix("asset://\(BuiltInFixtures.tripId)/") }

        let swatches = paletteHexes.isEmpty
            ? ["#C8A986", "#8C6A4E", "#546D82", "#657B44", "#2A2622"]
            : Array(paletteHexes.prefix(5))

        let coverFrame: SemanticFrame = {
            if let pinned = userLockedCoverToken,
               let matched = eligible.first(where: { $0.assetToken == pinned })
            {
                return matched
            }
            if let pinnedOrder, !pinnedOrder.isEmpty, let firstPinned = eligible.first {
                if let cover = coverAssetToken, let matched = eligible.first(where: { $0.assetToken == cover }) {
                    return matched
                }
                return firstPinned
            }
            if let cover = coverAssetToken,
               let matched = eligible.first(where: { $0.assetToken == cover })
            {
                return matched
            }
            if let locked = eligible.first(where: \.locked) {
                return locked
            }
            return MomentsGridPlanner.selectAutoCover(from: eligible, localMetadata: localMetadata) ?? eligible[0]
        }()

        let remaining = eligible.filter { $0.assetToken != coverFrame.assetToken }

        let resolvedTitle: String = {
            let trimmedAnchor = narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !trimmedAnchor.isEmpty { return trimmedAnchor }
            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedTitle.isEmpty {
                if !isDemo && isLegacyDemoTitle(trimmedTitle) {
                    return defaultUserTitle(for: eligible, localMetadata: localMetadata)
                }
                return trimmedTitle
            }
            return isDemo ? BuiltInFixtures.defaultDemoTitle : defaultUserTitle(for: eligible, localMetadata: localMetadata)
        }()

        let countLabel = fzL("social.count_curated", eligible.count)

        // Archetype ①: Minimalist Gallery Triptych / Diptych Single Plate (2-4 frames -> 1 museum 1200x1600 composite!)
        if archetype == .galleryTriptychPlate && (2...4).contains(eligible.count) {
            let plateFrames = Array(([coverFrame] + remaining).prefix(3))
            let plateSub = plateFrames.count == 2 ? fzL("social.plate_two") : fzL("social.plate_multi", plateFrames.count)
            return [
                EditorialCarouselSlide(
                    id: "slide_1_triptych_\(coverFrame.assetToken)",
                    pageIndex: 1,
                    totalPages: 1,
                    kind: .triptychPlate,
                    frames: plateFrames,
                    title: resolvedTitle,
                    subtitle: plateSub,
                    caption: shortCaption(for: coverFrame, metadata: localMetadata[coverFrame.assetToken], isDemo: isDemo),
                    issueLabel: plateSub,
                    paletteHexes: swatches
                ),
            ]
        }

        // Archetype ②: Cinema Darkroom Widescreen Deck (16:10 / 4:3 frames in deep indigo space, never waist-sliced)
        if archetype == .cinemaDarkroom {
            let ordered = Array(([coverFrame] + remaining).prefix(maxSlideCount))
            let total = ordered.count
            return ordered.enumerated().map { offset, frame in
                let timeText = FrameLocalMetadata.displayTimeText(
                    for: frame,
                    metadata: localMetadata[frame.assetToken],
                    isBuiltInDemo: isDemo
                )
                let isFirst = (offset == 0)
                let slideTitle = isFirst ? resolvedTitle : slideHeading(for: frame, isDemo: isDemo)
                let slideSub: String? = isFirst
                    ? ([timeText, fzL("social.widescreen_count", total)].compactMap { $0 }.joined(separator: " · "))
                    : timeText
                return EditorialCarouselSlide(
                    id: "slide_cinema_\(offset + 1)_\(frame.assetToken)",
                    pageIndex: offset + 1,
                    totalPages: total,
                    kind: .cinemaWide,
                    frames: [frame],
                    title: slideTitle,
                    subtitle: slideSub,
                    caption: shortCaption(for: frame, metadata: localMetadata[frame.assetToken], isDemo: isDemo),
                    issueLabel: fzL("social.widescreen_count", total),
                    paletteHexes: swatches
                )
            }
        }

        struct DraftSlide {
            let kind: EditorialCarouselSlide.Kind
            let frames: [SemanticFrame]
            let title: String
            let subtitle: String?
            let caption: String
        }

        var drafts: [DraftSlide] = [
            DraftSlide(
                kind: .cover,
                frames: [coverFrame],
                title: resolvedTitle,
                subtitle: nil,
                caption: shortCaption(for: coverFrame, metadata: localMetadata[coverFrame.assetToken], isDemo: isDemo)
            ),
        ]

        var idx = 0
        while idx < remaining.count {
            let current = remaining[idx]
            let currentTime = FrameLocalMetadata.displayTimeText(
                for: current,
                metadata: localMetadata[current.assetToken],
                isBuiltInDemo: isDemo
            )
            let isStandaloneHero = current.sceneCategory == .portrait
                || (current.sceneCategory == .nightScene && idx == remaining.count - 1)
                || idx + 1 >= remaining.count

            if isStandaloneHero {
                drafts.append(DraftSlide(
                    kind: .singlePlate,
                    frames: [current],
                    title: slideHeading(for: current, isDemo: isDemo),
                    subtitle: currentTime,
                    caption: shortCaption(for: current, metadata: localMetadata[current.assetToken], isDemo: isDemo)
                ))
                idx += 1
            } else {
                let next = remaining[idx + 1]
                if next.sceneCategory == .portrait {
                    drafts.append(DraftSlide(
                        kind: .singlePlate,
                        frames: [current],
                        title: slideHeading(for: current, isDemo: isDemo),
                        subtitle: currentTime,
                        caption: shortCaption(for: current, metadata: localMetadata[current.assetToken], isDemo: isDemo)
                    ))
                    idx += 1
                } else {
                    let nextTime = FrameLocalMetadata.displayTimeText(
                        for: next,
                        metadata: localMetadata[next.assetToken],
                        isBuiltInDemo: isDemo
                    )
                    let combinedSub: String? = {
                        switch (currentTime, nextTime) {
                        case (let a?, let b?) where a == b: return a
                        case (let a?, let b?): return "\(a) / \(b)"
                        case (let a?, nil): return a
                        case (nil, let b?): return b
                        case (nil, nil): return nil
                        }
                    }()
                    drafts.append(DraftSlide(
                        kind: .diptych,
                        frames: [current, next],
                        title: "\(current.sceneCategory.displayName) · \(next.sceneCategory.displayName)",
                        subtitle: combinedSub,
                        caption: diptychCaption(
                            left: current,
                            right: next,
                            leftMeta: localMetadata[current.assetToken],
                            rightMeta: localMetadata[next.assetToken],
                            isDemo: isDemo
                        )
                    ))
                    idx += 2
                }
            }
        }

        // Enforce strict 18-slide ceiling (preserve cover + highest-value inner slides in natural reading order)
        let cappedDrafts: [DraftSlide]
        if drafts.count > maxSlideCount {
            let coverDraft = drafts[0]
            let innerIndexed = Array(drafts.dropFirst().enumerated())
            let bestInnerIndices = Set(
                innerIndexed
                    .sorted { a, b in
                        let scoreA = a.element.frames.map(\.aestheticsScore).max() ?? 0
                        let scoreB = b.element.frames.map(\.aestheticsScore).max() ?? 0
                        if abs(scoreA - scoreB) > 0.001 { return scoreA > scoreB }
                        return a.offset < b.offset
                    }
                    .prefix(maxSlideCount - 1)
                    .map(\.offset)
            )
            let keptInner = innerIndexed
                .filter { bestInnerIndices.contains($0.offset) }
                .map(\.element)
            cappedDrafts = [coverDraft] + keptInner
        } else {
            cappedDrafts = drafts
        }

        let total = cappedDrafts.count
        return cappedDrafts.enumerated().map { offset, draft in
            EditorialCarouselSlide(
                id: "slide_\(offset + 1)_\(draft.frames.first?.assetToken ?? "empty")",
                pageIndex: offset + 1,
                totalPages: total,
                kind: draft.kind,
                frames: draft.frames,
                title: draft.title,
                subtitle: draft.subtitle,
                caption: draft.caption,
                issueLabel: countLabel,
                paletteHexes: swatches
            )
        }
    }

    private static func isLegacyDemoTitle(_ text: String) -> Bool {
        text.contains("午后杉木与斜阳") || text.contains("京都") || text.contains("35mm")
    }

    private static func defaultUserTitle(
        for eligible: [SemanticFrame],
        localMetadata: [String: FrameLocalMetadata]
    ) -> String {
        let chapters = OnDevicePhotoAnalyzer.buildRealTimeChapters(frames: eligible, metadataByToken: localMetadata)
        if let first = chapters.first {
            return "\(first.title) · \(fzL("social.count_curated", eligible.count))"
        }
        return fzL("social.group_curated", eligible.count)
    }

    private static func slideHeading(for frame: SemanticFrame, isDemo: Bool) -> String {
        if isDemo {
            switch frame.assetToken {
            case BuiltInFixtures.portraitToken: return fzL("social.demo.heading.portrait")
            case BuiltInFixtures.nightToken: return fzL("social.demo.heading.night")
            case BuiltInFixtures.rainWindowToken: return fzL("social.demo.heading.rain_window")
            case BuiltInFixtures.archToken: return fzL("social.demo.heading.arch")
            case BuiltInFixtures.coffeeToken: return fzL("social.demo.heading.coffee")
            case BuiltInFixtures.matchaToken: return fzL("social.demo.heading.matcha")
            case BuiltInFixtures.bambooToken: return fzL("social.demo.heading.bamboo")
            case BuiltInFixtures.tramToken: return fzL("social.demo.heading.tram")
            default: break
            }
        }
        return frame.sceneCategory.displayName
    }

    private static func shortCaption(
        for frame: SemanticFrame,
        metadata: FrameLocalMetadata?,
        isDemo: Bool
    ) -> String {
        if let cap = frame.localCaption, !cap.isEmpty { return cap }
        if isDemo {
            switch frame.assetToken {
            case BuiltInFixtures.heroToken: return fzL("social.demo.cap.hero")
            case BuiltInFixtures.archToken: return fzL("social.demo.cap.arch")
            case BuiltInFixtures.coffeeToken: return fzL("social.demo.cap.coffee")
            case BuiltInFixtures.portraitToken: return fzL("social.demo.cap.portrait")
            case BuiltInFixtures.matchaToken: return fzL("social.demo.cap.matcha")
            case BuiltInFixtures.bambooToken: return fzL("social.demo.cap.bamboo")
            case BuiltInFixtures.tramToken: return fzL("social.demo.cap.tram")
            case BuiltInFixtures.nightToken: return fzL("social.demo.cap.night")
            case BuiltInFixtures.rainWindowToken: return fzL("social.demo.cap.rain_window")
            default: break
            }
        }
        var parts = [frame.sceneCategory.displayName]
        if let timeText = FrameLocalMetadata.displayTimeText(for: frame, metadata: metadata, isBuiltInDemo: false) {
            parts.append(timeText)
        }
        if let reason = metadata?.selectionReason, !reason.isEmpty {
            parts.append(reason)
        }
        return parts.joined(separator: " · ")
    }

    private static func diptychCaption(
        left: SemanticFrame,
        right: SemanticFrame,
        leftMeta: FrameLocalMetadata?,
        rightMeta: FrameLocalMetadata?,
        isDemo: Bool
    ) -> String {
        if isDemo {
            if left.assetToken == BuiltInFixtures.archToken && right.assetToken == BuiltInFixtures.coffeeToken {
                return fzL("social.demo.diptych.arch_coffee")
            }
            if left.assetToken == BuiltInFixtures.matchaToken && right.assetToken == BuiltInFixtures.bambooToken {
                return fzL("social.demo.diptych.matcha_bamboo")
            }
            if left.assetToken == BuiltInFixtures.tramToken && right.assetToken == BuiltInFixtures.nightToken {
                return fzL("social.demo.diptych.tram_night")
            }
            if left.assetToken == BuiltInFixtures.nightToken && right.assetToken == BuiltInFixtures.rainWindowToken {
                return fzL("social.demo.diptych.night_rain")
            }
        }
        if left.sceneCategory == right.sceneCategory {
            if let time = FrameLocalMetadata.displayTimeText(for: left, metadata: leftMeta, isBuiltInDemo: false) {
                return "\(left.sceneCategory.displayName) · \(time)"
            }
            return fzL("social.pair_same_scene", left.sceneCategory.displayName)
        }
        return fzL("social.pair_two_scenes", left.sceneCategory.displayName, right.sceneCategory.displayName)
    }
}

// MARK: - Fact-Grounded Copy Generator (Zero Hallucinated Locations / Time / Film Claims)

public struct XiaohongshuPostCopy: Sendable, Equatable {
    public let title: String
    public let body: String
    public let hashtags: [String]

    public var fullCopyText: String {
        let parts: [String] = [
            title.trimmingCharacters(in: .whitespacesAndNewlines),
            body.trimmingCharacters(in: .whitespacesAndNewlines),
            hashtags.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines),
        ].filter { !$0.isEmpty }
        return parts.joined(separator: "\n\n")
    }
}

public enum SocialCopyGenerator {
    private static let foodTagMarkers: Set<String> = [
        "food", "meal", "dish", "cuisine", "dining", "restaurant", "cafe", "coffee", "espresso",
        "latte", "tea", "matcha", "bakery", "dessert", "cake", "pastry", "bread", "noodle",
        "ramen", "soup", "hotpot", "steak", "meat", "seafood", "sushi", "pizza", "burger", "pasta", "salad",
    ]

    private static let petTagMarkers: Set<String> = [
        "dog", "puppy", "canine", "corgi", "shiba", "cat", "kitten", "feline", "pet",
    ]

    private static func authenticDayAndPeriod(
        frames: [SemanticFrame],
        localMetadata: [String: FrameLocalMetadata],
        calendar: Calendar = .current
    ) -> (weekday: String, period: String, monthDay: String)? {
        let dates: [Date] = frames.compactMap { frame in
            guard let meta = localMetadata[frame.assetToken],
                  meta.hasReliableCaptureTime,
                  let ts = meta.capturedTimestamp
            else {
                return nil
            }
            return Date(timeIntervalSince1970: ts)
        }.sorted()
        guard let earliest = dates.first else { return nil }
        let wd = FolioL10n.weekday(max(1, min(7, calendar.component(.weekday, from: earliest)))) ?? ""
        let hour = calendar.component(.hour, from: earliest)
        let period: String = {
            switch hour {
            case 5..<9: return fzL("time.dawn")
            case 9..<12: return fzL("time.morning")
            case 12..<14: return fzL("time.noon")
            case 14..<17: return fzL("time.afternoon")
            case 17..<20: return fzL("time.dusk")
            case 20..<24: return fzL("time.evening")
            default: return fzL("time.late_night")
            }
        }()
        let m = calendar.component(.month, from: earliest)
        let d = calendar.component(.day, from: earliest)
        return (wd, period, FolioL10n.monthDay(month: m, day: d))
    }

    private static func containsSemanticToken(
        in frames: [SemanticFrame],
        localMetadata: [String: FrameLocalMetadata],
        targetSet: Set<String>
    ) -> Bool {
        for frame in frames {
            for tag in frame.semanticTags where targetSet.contains(tag.lowercased()) {
                return true
            }
            if let classified = localMetadata[frame.assetToken]?.classifiedTags {
                for item in classified where item.confidence >= 0.40 {
                    let id = item.identifier.lowercased()
                    if targetSet.contains(id) { return true }
                    for part in id.split(separator: "_") where targetSet.contains(String(part)) {
                        return true
                    }
                }
            }
        }
        return false
    }

    private static func plainHumanSentence(
        hasPortrait: Bool,
        hasNight: Bool,
        hasGolden: Bool,
        hasFood: Bool,
        hasPet: Bool
    ) -> String {
        if hasPortrait && hasNight {
            return fzL("social.sent.night_group")
        }
        if hasPet {
            return fzL("social.sent.pet")
        }
        if hasFood {
            return fzL("social.sent.food")
        }
        if hasNight {
            return fzL("social.sent.night")
        }
        if hasGolden {
            return fzL("social.sent.golden")
        }
        if hasPortrait {
            return fzL("social.sent.portrait")
        }
        return fzL("social.sent.general")
    }

    private static func minimalFallbackPhrase(
        hasPortrait: Bool,
        hasNight: Bool,
        hasGolden: Bool,
        hasFood: Bool,
        hasPet: Bool
    ) -> String {
        if hasPet { return fzL("social.topic.pet") }
        if hasFood { return fzL("social.topic.food") }
        if hasNight { return fzL("social.topic.night") }
        if hasGolden { return fzL("social.topic.golden") }
        if hasPortrait { return fzL("social.topic.portrait") }
        return fzL("social.topic.general")
    }

    /// Only treats a roll as authentic golden-hour / sunset when verified EXIF timestamps fall in late afternoon (16:00–19:59)
    /// so warm-toned sunlit midday street photos without EXIF never get mislabeled as "日落时分".
    private static func hasVerifiedGoldenHour(
        in frames: [SemanticFrame],
        localMetadata: [String: FrameLocalMetadata]
    ) -> Bool {
        let goldenCount = frames.filter { $0.sceneCategory == .goldenHour }.count
        guard goldenCount > 0 else { return false }
        let authenticHours: [Int] = frames.compactMap { f in
            guard let m = localMetadata[f.assetToken], m.hasReliableCaptureTime, let ts = m.capturedTimestamp else { return nil }
            return Calendar(identifier: .gregorian).component(.hour, from: Date(timeIntervalSince1970: ts))
        }
        guard !authenticHours.isEmpty else { return false }
        return authenticHours.filter({ $0 >= 16 && $0 <= 19 }).count * 2 >= authenticHours.count
    }

    /// Generates genuine 3-tier human Chinese captions strictly from the FROZEN selected frames:
    /// - `.minimal` (极简): authentic weekday/period + title (e.g. `周六午后 · 公园散步`)
    /// - `.atmosphere` (平实): natural, calm modern Chinese sentence (zero software jargon, zero frame/page counts)
    /// - `.whitespace` (不附文案): empty string `""`
    /// Never overwrites a non-empty `userCustomCaption`.
    public static func momentsCaption(
        style: MomentsCopyStyle,
        narrativeAnchor: String?,
        title: String,
        frames: [SemanticFrame],
        localMetadata: [String: FrameLocalMetadata] = [:],
        isBuiltInDemo: Bool? = nil,
        userCustomCaption: String? = nil
    ) -> String {
        if style == .whitespace {
            return ""
        }
        if let custom = userCustomCaption?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }

        let selected = frames.filter { !$0.isCulled }
        let isDemo = isBuiltInDemo ?? (!selected.isEmpty && selected.allSatisfy { $0.assetToken.hasPrefix("asset://\(BuiltInFixtures.tripId)/") })

        let anchor = normalizedAnchor(
            narrativeAnchor: narrativeAnchor,
            fallbackTitle: title,
            isDemo: isDemo
        )
        let hasNight = selected.contains { $0.sceneCategory == .nightScene }
        let hasPortrait = selected.contains { $0.sceneCategory == .portrait || $0.containsPortrait == true }
        let hasGolden = hasVerifiedGoldenHour(in: selected, localMetadata: localMetadata)
        let hasFood = !isDemo && containsSemanticToken(in: selected, localMetadata: localMetadata, targetSet: foodTagMarkers)
        let hasPet = !isDemo && (
            selected.contains { ($0.containsPet == true) || (localMetadata[$0.assetToken]?.detectedFaceBoxes ?? []).contains(where: { $0.kind == .pet }) }
            || containsSemanticToken(in: selected, localMetadata: localMetadata, targetSet: petTagMarkers)
        )
        let authentic = isDemo ? nil : authenticDayAndPeriod(frames: selected, localMetadata: localMetadata)
        let chapters = isDemo ? [] : OnDevicePhotoAnalyzer.buildRealTimeChapters(frames: selected, metadataByToken: localMetadata)
        let timeText: String? = {
            guard !isDemo else { return nil }
            if let authentic {
                return FolioL10n.isEnglish ? "\(authentic.weekday) \(authentic.period)" : "\(authentic.weekday)\(authentic.period)"
            }
            if chapters.count >= 2, let first = chapters.first?.title, let last = chapters.last?.title, first != last {
                return fzL("time.from_to", first, last)
            }
            return chapters.first?.title
        }()

        // Built-in demo: authentic 3-tier voice
        if isDemo {
            let demoAnchor = anchor ?? BuiltInFixtures.defaultDemoTitle
            switch style {
            case .minimal:
                return demoAnchor
            case .atmosphere:
                if hasNight && hasGolden {
                    return fzL("social.demo.walk_night", demoAnchor)
                }
                return fzL("social.demo.walk_light", demoAnchor)
            case .whitespace:
                return ""
            }
        }

        // User-imported photos: genuine 3-tier living human copy (zero frame counts, zero tool jargon)
        switch style {
        case .whitespace:
            return ""
        case .minimal:
            if let timeText, let anchor {
                return "\(timeText) · \(anchor)"
            }
            if let anchor {
                return anchor
            }
            if let authentic {
                let dayPeriod = FolioL10n.isEnglish ? "\(authentic.weekday) \(authentic.period)" : "\(authentic.weekday)\(authentic.period)"
                return "\(authentic.monthDay) · \(dayPeriod)"
            }
            if let timeText {
                return timeText
            }
            return minimalFallbackPhrase(
                hasPortrait: hasPortrait,
                hasNight: hasNight,
                hasGolden: hasGolden,
                hasFood: hasFood,
                hasPet: hasPet
            )

        case .atmosphere:
            let sentence = plainHumanSentence(
                hasPortrait: hasPortrait,
                hasNight: hasNight,
                hasGolden: hasGolden,
                hasFood: hasFood,
                hasPet: hasPet
            )
            if let timeText, let anchor {
                return fzL("social.body.time_anchor", timeText, anchor, sentence)
            }
            if let anchor {
                return FolioL10n.isEnglish ? "\(anchor). \(sentence)" : "\(anchor)。\(sentence)"
            }
            if let timeText {
                return fzL("social.body.time_casual", timeText, sentence)
            }
            return sentence
        }
    }

    /// Single source of truth for carousel/multi-page copy framing across curated decks, offline native decks, and <5-photo slides.
    public static func resolvedCarouselCopyFrames(for snapshot: FolioSnapshot) -> [SemanticFrame] {
        RealPhotoArtboardEngine.resolvedCarouselFrames(for: snapshot)
    }

    public static func xiaohongshuCopy(
        for snapshot: FolioSnapshot,
        style: MomentsCopyStyle = .minimal,
        slideCount: Int?
    ) -> XiaohongshuPostCopy {
        let frames = resolvedCarouselCopyFrames(for: snapshot)
        let draft = snapshot.resolvedArtboardDraft()
        let effectiveAnchor: String? = {
            if let customTitle = draft.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !customTitle.isEmpty {
                return customTitle
            }
            return snapshot.narrativeAnchor
        }()
        return xiaohongshuCopy(
            style: style,
            narrativeAnchor: effectiveAnchor,
            title: snapshot.title,
            frames: frames,
            slideCount: slideCount,
            totalInputCount: snapshot.frames.count,
            localMetadata: snapshot.frameLocalMetadata,
            isBuiltInDemo: snapshot.isBuiltInDemo,
            userCustomCaption: draft.customPostCaption
        )
    }

    public static func xiaohongshuCopy(
        style: MomentsCopyStyle = .minimal,
        narrativeAnchor: String?,
        title: String,
        frames: [SemanticFrame],
        slideCount: Int?,
        totalInputCount: Int? = nil,
        localMetadata: [String: FrameLocalMetadata] = [:],
        isBuiltInDemo: Bool? = nil,
        userCustomCaption: String? = nil
    ) -> XiaohongshuPostCopy {
        _ = totalInputCount
        _ = slideCount
        if style == .whitespace {
            return XiaohongshuPostCopy(title: "", body: "", hashtags: [])
        }
        if let custom = userCustomCaption?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return XiaohongshuPostCopy(title: "", body: custom, hashtags: [])
        }

        let eligible = frames.filter { !$0.isCulled }
        let nightCount = eligible.filter { $0.sceneCategory == .nightScene }.count
        let portraitCount = eligible.filter { $0.sceneCategory == .portrait || $0.containsPortrait == true }.count
        let hasVerifiedGolden = hasVerifiedGoldenHour(in: eligible, localMetadata: localMetadata)
        let isDemo = isBuiltInDemo ?? (!eligible.isEmpty && eligible.allSatisfy { $0.assetToken.hasPrefix("asset://\(BuiltInFixtures.tripId)/") })
        let hasFood = !isDemo && containsSemanticToken(in: eligible, localMetadata: localMetadata, targetSet: foodTagMarkers)
        let hasPet = !isDemo && (
            eligible.contains { ($0.containsPet == true) || (localMetadata[$0.assetToken]?.detectedFaceBoxes ?? []).contains(where: { $0.kind == .pet }) }
            || containsSemanticToken(in: eligible, localMetadata: localMetadata, targetSet: petTagMarkers)
        )

        let anchor = normalizedAnchor(narrativeAnchor: narrativeAnchor, fallbackTitle: title, isDemo: isDemo)
        let authentic = isDemo ? nil : authenticDayAndPeriod(frames: eligible, localMetadata: localMetadata)
        let timeLabel: String? = authentic.map {
            FolioL10n.isEnglish ? "\($0.weekday) \($0.period)" : "\($0.weekday)\($0.period)"
        }

        let postTitle: String
        let body: String

        if isDemo {
            let demoAnchor = anchor ?? fzL("social.demo.anchor")
            switch style {
            case .minimal:
                postTitle = demoAnchor
                body = ""
            case .atmosphere:
                postTitle = demoAnchor
                body = fzL("social.xhs.demo_body")
            case .whitespace:
                return XiaohongshuPostCopy(title: "", body: "", hashtags: [])
            }
        } else {
            let sentence = plainHumanSentence(
                hasPortrait: portraitCount > 0,
                hasNight: nightCount > 0,
                hasGolden: hasVerifiedGolden,
                hasFood: hasFood,
                hasPet: hasPet
            )
            switch style {
            case .minimal:
                if let timeLabel, let anchor {
                    postTitle = "\(timeLabel) · \(anchor)"
                } else if let anchor {
                    postTitle = anchor
                } else if let authentic {
                    let dp = FolioL10n.isEnglish ? "\(authentic.weekday) \(authentic.period)" : "\(authentic.weekday)\(authentic.period)"
                    postTitle = "\(authentic.monthDay) · \(dp)"
                } else {
                    postTitle = minimalFallbackPhrase(
                        hasPortrait: portraitCount > 0,
                        hasNight: nightCount > 0,
                        hasGolden: hasVerifiedGolden,
                        hasFood: hasFood,
                        hasPet: hasPet
                    )
                }
                body = ""

            case .atmosphere:
                if let timeLabel, let anchor {
                    postTitle = "\(timeLabel) · \(anchor)"
                } else if let anchor {
                    postTitle = anchor
                } else if let timeLabel {
                    postTitle = fzL("social.xhs.time_fallback", timeLabel)
                } else {
                    postTitle = minimalFallbackPhrase(
                        hasPortrait: portraitCount > 0,
                        hasNight: nightCount > 0,
                        hasGolden: hasVerifiedGolden,
                        hasFood: hasFood,
                        hasPet: hasPet
                    )
                }
                if let authentic {
                    body = FolioL10n.isEnglish
                        ? "\(authentic.monthDay), \(authentic.weekday) \(authentic.period) — \(sentence)"
                        : "\(authentic.monthDay)\(authentic.weekday)\(authentic.period)，\(sentence)"
                } else {
                    body = sentence
                }

            case .whitespace:
                return XiaohongshuPostCopy(title: "", body: "", hashtags: [])
            }
        }

        var tags: [String]
        if isDemo {
            tags = [fzL("social.tag.daily"), fzL("social.tag.kyoto"), fzL("social.tag.life")]
        } else {
            tags = [fzL("social.tag.daily"), fzL("social.tag.life")]
            if hasFood {
                tags.append(fzL("social.tag.food"))
            } else if hasPet {
                tags.append(fzL("social.tag.pet"))
            } else if portraitCount > 0 {
                tags.append(fzL("social.tag.portrait"))
            } else if nightCount > 0 {
                tags.append(fzL("social.tag.night"))
            } else if hasVerifiedGolden {
                tags.append(fzL("social.tag.golden"))
            } else {
                tags.append(fzL("social.tag.snap"))
            }
        }

        return XiaohongshuPostCopy(
            title: postTitle,
            body: body,
            hashtags: style == .minimal ? [] : Array(tags.prefix(4))
        )
    }

    private static func normalizedAnchor(
        narrativeAnchor: String?,
        fallbackTitle: String,
        isDemo: Bool
    ) -> String? {
        let a = narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !a.isEmpty { return a }
        let t = fallbackTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return isDemo ? fzL("social.demo.anchor") : nil }
        if !isDemo {
            let legacyMarkers = ["午后杉木与斜阳", "京都", "35mm", "精选摄影集", "光影留白选集", "建筑与光线", "接触印相", "这组照片", "Untitled Issue"]
            if legacyMarkers.contains(where: { t.contains($0) }) {
                return nil
            }
        }
        return t
    }
}
