import Foundation

// MARK: - Moments 9-Grid Visual-Balance Planner

public struct MomentsGridCell: Sendable, Equatable, Identifiable {
    public var id: String { frame.assetToken }
    public let slotIndex: Int
    public let frame: SemanticFrame
    public let isCenterHero: Bool
    public let isPortraitProtected: Bool
    public let isNightProtected: Bool

    public init(
        slotIndex: Int,
        frame: SemanticFrame,
        isCenterHero: Bool,
        isPortraitProtected: Bool,
        isNightProtected: Bool
    ) {
        self.slotIndex = slotIndex
        self.frame = frame
        self.isCenterHero = isCenterHero
        self.isPortraitProtected = isPortraitProtected
        self.isNightProtected = isNightProtected
    }
}

public enum MomentsGridPlanner {
    /// Arranges up to 9 curated frames into a balanced 3×3 Moments grid:
    /// - When >= 5 frames exist, the locked/cover hero is anchored at center C-slot (index 4).
    /// - Remaining outer 8 slots alternate warm/cool and separate night scenes diagonally so
    ///   visual weight stays centered and balanced.
    public static func planGrid(
        frames: [SemanticFrame],
        coverAssetToken: String?
    ) -> [MomentsGridCell] {
        let eligible = frames.filter { !$0.isCulled }
        guard !eligible.isEmpty else { return [] }

        let capped = Array(eligible.prefix(9))
        let heroFrame: SemanticFrame = {
            if let cover = coverAssetToken,
               let matched = capped.first(where: { $0.assetToken == cover })
            {
                return matched
            }
            if let locked = capped.first(where: \.locked) {
                return locked
            }
            return capped[0]
        }()

        let others = capped.filter { $0.assetToken != heroFrame.assetToken }

        // If fewer than 5 frames, keep hero first without forcing an empty center
        if capped.count < 5 {
            let ordered = [heroFrame] + others
            return ordered.enumerated().map { idx, f in
                MomentsGridCell(
                    slotIndex: idx,
                    frame: f,
                    isCenterHero: idx == 0,
                    isPortraitProtected: f.sceneCategory == .portrait || f.containsPortrait == true,
                    isNightProtected: f.sceneCategory == .nightScene
                )
            }
        }

        // Partition outer frames into cool/daylight, warm/golden, portrait, and night pools
        var coolPool = others.filter { $0.sceneCategory == .daylight || $0.sceneCategory == .indoor }
        var warmPool = others.filter { $0.sceneCategory == .goldenHour }
        var portraitPool = others.filter { $0.sceneCategory == .portrait }
        var nightPool = others.filter { $0.sceneCategory == .nightScene }

        func takeFirst(from pool: inout [SemanticFrame]) -> SemanticFrame? {
            guard !pool.isEmpty else { return nil }
            return pool.removeFirst()
        }

        func takeAnyRemaining() -> SemanticFrame? {
            if let f = takeFirst(from: &coolPool) { return f }
            if let f = takeFirst(from: &warmPool) { return f }
            if let f = takeFirst(from: &portraitPool) { return f }
            if let f = takeFirst(from: &nightPool) { return f }
            return nil
        }

        // Outer ring slot positions around C-slot (4):
        //   0 (TL)   1 (T)    2 (TR)
        //   3 (L)   [4 HERO]  5 (R)
        //   6 (BL)   7 (B)    8 (BR)
        // Place cool/warm across orthogonal anchors, portrait at top-center/upper-right breathing space,
        // and split multiple night scenes onto opposite corners (BL & TR or TL & BR) so they never clump.
        let totalSlots = capped.count
        var slots = Array<SemanticFrame?>(repeating: nil, count: totalSlots)
        slots[4] = heroFrame

        // Preferred semantic assignment for full 3x3 outer ring:
        // 0: cool/arch, 1: warm/cafe, 2: night #1 (or cool), 3: portrait (or warm),
        // 5: cool/matcha, 6: warm/tram, 7: cool/bamboo, 8: night #2 (or warm)
        let preferredPools: [(slot: Int, selector: () -> SemanticFrame?)] = [
            (0, { takeFirst(from: &coolPool) }),
            (1, { takeFirst(from: &warmPool) }),
            (2, { takeFirst(from: &nightPool) ?? takeFirst(from: &coolPool) }),
            (3, { takeFirst(from: &portraitPool) ?? takeFirst(from: &coolPool) }),
            (5, { takeFirst(from: &coolPool) ?? takeFirst(from: &warmPool) }),
            (6, { takeFirst(from: &warmPool) ?? takeFirst(from: &coolPool) }),
            (7, { takeFirst(from: &coolPool) ?? takeFirst(from: &portraitPool) }),
            (8, { takeFirst(from: &nightPool) ?? takeFirst(from: &warmPool) }),
        ]

        for entry in preferredPools where entry.slot < totalSlots && slots[entry.slot] == nil {
            slots[entry.slot] = entry.selector()
        }

        for i in 0..<totalSlots where slots[i] == nil {
            slots[i] = takeAnyRemaining()
        }

        return slots.enumerated().compactMap { idx, optFrame in
            guard let f = optFrame else { return nil }
            return MomentsGridCell(
                slotIndex: idx,
                frame: f,
                isCenterHero: idx == 4,
                isPortraitProtected: f.sceneCategory == .portrait || f.containsPortrait == true,
                isNightProtected: f.sceneCategory == .nightScene
            )
        }
    }
}

// MARK: - Editorial 3:4 Carousel Deck Planner (Xiaohongshu / Magazine Cards)

public struct EditorialCarouselSlide: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, Equatable {
        case cover
        case singlePlate
        case diptych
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
    /// Plans a cinema-grade sequence of 3:4 magazine cards covering all curated frames:
    /// - Page 1: Full editorial 3:4 serif cover with locked hero + 5-color palette swatches.
    /// - Portrait & hero night frames get standalone framed single plates; adjacent pairs compose refined diptychs.
    public static func planSlides(
        frames: [SemanticFrame],
        coverAssetToken: String?,
        title: String,
        narrativeAnchor: String?,
        paletteHexes: [String]
    ) -> [EditorialCarouselSlide] {
        let eligible = frames.filter { !$0.isCulled }
        guard !eligible.isEmpty else { return [] }

        let swatches = paletteHexes.isEmpty
            ? ["#C8A986", "#8C6A4E", "#546D82", "#657B44", "#2A2622"]
            : Array(paletteHexes.prefix(5))

        let coverFrame = eligible.first(where: { $0.assetToken == coverAssetToken })
            ?? eligible.first(where: \.locked)
            ?? eligible[0]
        let remaining = eligible.filter { $0.assetToken != coverFrame.assetToken }

        let resolvedTitle: String = {
            let trimmedAnchor = narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !trimmedAnchor.isEmpty { return trimmedAnchor }
            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmedTitle.isEmpty ? "午后杉木与斜阳" : trimmedTitle
        }()

        let issueLabel = String(format: "ISSUE 04 · %02d FRAMES", eligible.count)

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
                subtitle: "\(eligible.count) 张 35mm 光影精选",
                caption: shortCaption(for: coverFrame)
            ),
        ]

        var idx = 0
        while idx < remaining.count {
            let current = remaining[idx]
            let isStandaloneHero = current.sceneCategory == .portrait
                || (current.sceneCategory == .nightScene && idx == remaining.count - 1)
                || idx + 1 >= remaining.count

            if isStandaloneHero {
                drafts.append(DraftSlide(
                    kind: .singlePlate,
                    frames: [current],
                    title: slideHeading(for: current),
                    subtitle: current.capturedTimeBucket,
                    caption: shortCaption(for: current)
                ))
                idx += 1
            } else {
                let next = remaining[idx + 1]
                // If next frame is portrait, give current a single plate so portrait stands alone cleanly
                if next.sceneCategory == .portrait {
                    drafts.append(DraftSlide(
                        kind: .singlePlate,
                        frames: [current],
                        title: slideHeading(for: current),
                        subtitle: current.capturedTimeBucket,
                        caption: shortCaption(for: current)
                    ))
                    idx += 1
                } else {
                    drafts.append(DraftSlide(
                        kind: .diptych,
                        frames: [current, next],
                        title: "\(current.sceneCategory.displayName) · \(next.sceneCategory.displayName)",
                        subtitle: "\(current.capturedTimeBucket) / \(next.capturedTimeBucket)",
                        caption: diptychCaption(left: current, right: next)
                    ))
                    idx += 2
                }
            }
        }

        let total = drafts.count
        return drafts.enumerated().map { offset, draft in
            EditorialCarouselSlide(
                id: "slide_\(offset + 1)_\(draft.frames.first?.assetToken ?? "empty")",
                pageIndex: offset + 1,
                totalPages: total,
                kind: draft.kind,
                frames: draft.frames,
                title: draft.title,
                subtitle: draft.subtitle,
                caption: draft.caption,
                issueLabel: issueLabel,
                paletteHexes: swatches
            )
        }
    }

    private static func slideHeading(for frame: SemanticFrame) -> String {
        switch frame.assetToken {
        case BuiltInFixtures.portraitToken: return "白川桥畔"
        case BuiltInFixtures.nightToken: return "雨夜暖灯"
        case BuiltInFixtures.rainWindowToken: return "雨窗微光"
        case BuiltInFixtures.archToken: return "清水与晴空"
        case BuiltInFixtures.coffeeToken: return "午后斜阳"
        case BuiltInFixtures.matchaToken: return "茶席片刻"
        case BuiltInFixtures.bambooToken: return "墙面竹影"
        case BuiltInFixtures.tramToken: return "黄昏电车"
        default:
            return frame.sceneCategory.displayName
        }
    }

    private static func shortCaption(for frame: SemanticFrame) -> String {
        if let cap = frame.localCaption, !cap.isEmpty { return cap }
        switch frame.assetToken {
        case BuiltInFixtures.heroToken: return "清晨石板巷与杉木屋檐，空气里还有雨后微凉。"
        case BuiltInFixtures.archToken: return "清水混凝土切开晴空，留下干净的几何投影。"
        case BuiltInFixtures.coffeeToken: return "斜阳斜切洞石桌面，暖光落进手冲杯沿。"
        case BuiltInFixtures.portraitToken: return "白川水岸的自然光，保留肤色原本的温润通透。"
        case BuiltInFixtures.matchaToken: return "木桌茶席的一束日光，抹茶与和菓子刚好安静。"
        case BuiltInFixtures.bambooToken: return "灰泥素墙上缓慢移动的竹影，是午后最轻的构图。"
        case BuiltInFixtures.tramToken: return "黄昏有轨电车驶过河桥，整片水面泛起琥珀色。"
        case BuiltInFixtures.nightToken: return "雨落灯笼巷，保留暖光与湿润石板的夜间氛围。"
        case BuiltInFixtures.rainWindowToken: return "隔着雨滴玻璃望向街灯，蓝调与暖光各自成立。"
        default:
            return "\(frame.sceneCategory.displayName) · \(frame.capturedTimeBucket)"
        }
    }

    private static func diptychCaption(left: SemanticFrame, right: SemanticFrame) -> String {
        if left.assetToken == BuiltInFixtures.archToken && right.assetToken == BuiltInFixtures.coffeeToken {
            return "清水混凝土的冷蓝晴空，与午后洞石桌面的手冲斜阳。"
        }
        if left.assetToken == BuiltInFixtures.matchaToken && right.assetToken == BuiltInFixtures.bambooToken {
            return "木台一盏抹茶，墙面一斜竹影，午后节奏刚好放慢。"
        }
        if left.assetToken == BuiltInFixtures.tramToken && right.assetToken == BuiltInFixtures.nightToken {
            return "从黄昏电车过桥到雨夜灯笼亮起，光线自然过渡。"
        }
        if left.assetToken == BuiltInFixtures.nightToken && right.assetToken == BuiltInFixtures.rainWindowToken {
            return "两帧雨夜保留原本暖光，不被日景冷调误伤。"
        }
        return "\(left.sceneCategory.displayName)与\(right.sceneCategory.displayName)的一组光影对位。"
    }
}

// MARK: - Restrained Copy Generator (Moments 3 Styles + Xiaohongshu Editorial Post)

public struct XiaohongshuPostCopy: Sendable, Equatable {
    public let title: String
    public let body: String
    public let hashtags: [String]

    public var fullCopyText: String {
        let tagLine = hashtags.joined(separator: " ")
        return "\(title)\n\n\(body)\n\n\(tagLine)"
    }
}

public enum SocialCopyGenerator {
    public static func momentsCaption(
        style: MomentsCopyStyle,
        narrativeAnchor: String?,
        title: String,
        frames: [SemanticFrame]
    ) -> String {
        let eligible = frames.filter { !$0.isCulled }
        let count = min(9, max(1, eligible.count))
        let anchor = normalizedAnchor(narrativeAnchor: narrativeAnchor, fallbackTitle: title)
        let hasNight = eligible.contains { $0.sceneCategory == .nightScene }
        let hasPortrait = eligible.contains { $0.sceneCategory == .portrait || $0.containsPortrait == true }
        let hasGolden = eligible.contains { $0.sceneCategory == .goldenHour }

        switch style {
        case .minimal:
            if hasNight && hasGolden {
                return "\(anchor)，从日光走到雨夜，挑出 \(count) 帧留存。"
            }
            return "\(anchor)，\(count) 帧慢下来的光影记录。"

        case .atmosphere:
            var parts: [String] = []
            parts.append("沿着「\(anchor)」收拢了一卷 \(count) 张 35mm。")
            if hasPortrait && hasNight {
                parts.append("日景走清冷通透，人像守住自然肤色，雨夜留给原本的琥珀暖灯。")
            } else if hasNight {
                parts.append("白日线条干净利落，入夜后把暖光与雨意留给画面自己说话。")
            } else if hasGolden {
                parts.append("在正午明影与黄昏斜阳之间，把安静的质感排成九格。")
            } else {
                parts.append("滤掉连拍与晃动，只留下光线刚好落在心里的几张。")
            }
            return parts.joined()

        case .whitespace:
            if count == 9 {
                return "把半日的光线，折成九格安静。"
            }
            return "留白多一点，\(anchor)就更像记忆本身。"
        }
    }

    public static func xiaohongshuCopy(
        narrativeAnchor: String?,
        title: String,
        frames: [SemanticFrame],
        slideCount: Int
    ) -> XiaohongshuPostCopy {
        let eligible = frames.filter { !$0.isCulled }
        let culledCount = frames.filter(\.isCulled).count
        let nightCount = eligible.filter { $0.sceneCategory == .nightScene }.count
        let portraitCount = eligible.filter { $0.sceneCategory == .portrait || $0.containsPortrait == true }.count
        let anchor = normalizedAnchor(narrativeAnchor: narrativeAnchor, fallbackTitle: title)

        let postTitle = "\(anchor)｜用 \(slideCount) 页 3:4 胶片画册收尾这半日"

        var lines: [String] = []
        if culledCount > 0 {
            lines.append("从 \(frames.count) 张里筛掉了 \(culledCount) 张连拍与微糊片，留下 \(eligible.count) 张按光影节奏排成 \(slideCount) 页 3:4 杂志卡片。")
        } else {
            lines.append("把这组 \(eligible.count) 张照片按冷暖与呼吸感排成 \(slideCount) 页 3:4 杂志卡片。")
        }

        if portraitCount > 0 && nightCount > 0 {
            lines.append("日景统一走微冷清透胶片调，同时保留了 \(portraitCount) 张人像自然肤色与 \(nightCount) 张雨夜暖灯，整组翻下来不跳戏。")
        } else if nightCount > 0 {
            lines.append("日景统一通透胶片色温，\(nightCount) 张夜景单独保留原始暖光。")
        } else {
            lines.append("统一色温与细腻颗粒，每页保留一点留白与色卡标记。")
        }

        var tags = ["#35mm胶片", "#摄影画册", "#光影美学", "#极简排版"]
        if anchor.contains("京都") {
            tags.insert("#京都漫步", at: 1)
        } else {
            tags.insert("#城市散步", at: 1)
        }
        if nightCount > 0 {
            tags.append("#雨夜光影")
        }

        return XiaohongshuPostCopy(
            title: postTitle,
            body: lines.joined(separator: "\n"),
            hashtags: Array(tags.prefix(5))
        )
    }

    private static func normalizedAnchor(narrativeAnchor: String?, fallbackTitle: String) -> String {
        let a = narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !a.isEmpty { return a }
        let t = fallbackTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "午后杉木与斜阳" : t
    }
}
