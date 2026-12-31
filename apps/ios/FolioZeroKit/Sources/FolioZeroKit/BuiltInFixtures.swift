import Foundation

/// Built-in zero-key, zero-permission editorial demo collection backed by 12 real 35mm JPG assets
/// (9 curated frames for full 3x3 Moments grid + 3 authentic culled frames in the local cull basket).
public enum BuiltInFixtures {
    public static let tripId = "kyoto_citywalk_01"
    public static let surfaceId = "surf_kyoto_citywalk_01"
    public static let threadId = "thread_kyoto_citywalk_01"
    public static var defaultDemoTitle: String { fzL("fixture.demo_title") }

    /// Three high-contrast curated showcase collections reusing the bundled 12 real 35mm assets (0 byte bundle increase).
    public enum DemoShowcaseKind: String, CaseIterable, Identifiable, Sendable {
        case concreteAndSun = "demo_concrete_sun"
        case rainyNightCinema = "demo_rainy_cinema"
        case kyotoFullWalk = "kyoto_citywalk_01"

        public var id: String { rawValue }

        public var shortChipTitle: String {
            switch self {
            case .concreteAndSun: return fzL("fixture.showcase.concrete.title")
            case .rainyNightCinema: return fzL("fixture.showcase.rain.chip")
            case .kyotoFullWalk: return fzL("fixture.showcase.kyoto.title")
            }
        }

        public var fullTitle: String {
            switch self {
            case .concreteAndSun: return fzL("fixture.showcase.concrete.title")
            case .rainyNightCinema: return fzL("fixture.showcase.rain.title")
            case .kyotoFullWalk: return BuiltInFixtures.defaultDemoTitle
            }
        }

        public var gallerySubtitle: String {
            switch self {
            case .concreteAndSun: return fzL("fixture.showcase.concrete.sub")
            case .rainyNightCinema: return fzL("fixture.showcase.rain.sub")
            case .kyotoFullWalk: return fzL("fixture.showcase.kyoto.sub")
            }
        }

        public var tripId: String {
            switch self {
            case .concreteAndSun: return "demo_concrete_sun_01"
            case .rainyNightCinema: return "demo_rainy_cinema_01"
            case .kyotoFullWalk: return BuiltInFixtures.tripId
            }
        }
    }

    public static func isBuiltInDemoTripId(_ id: String) -> Bool {
        DemoShowcaseKind.allCases.contains(where: { $0.tripId == id })
    }

    public static func demoShowcaseKind(forTripId id: String) -> DemoShowcaseKind? {
        DemoShowcaseKind.allCases.first(where: { $0.tripId == id })
    }

    public static func showcaseFrames(for kind: DemoShowcaseKind) -> [SemanticFrame] {
        let all = kyotoFrames()
        let byToken = Dictionary(uniqueKeysWithValues: all.map { ($0.assetToken, $0) })
        switch kind {
        case .concreteAndSun:
            let tokens = [archToken, coffeeToken, bambooToken]
            return tokens.enumerated().compactMap { idx, tok in
                guard var frame = byToken[tok] else { return nil }
                frame.isCulled = false
                frame.locked = (idx == 0)
                frame.manualGrade = (idx == 0) ? ManualGrade.portraCool : nil
                return frame
            }
        case .rainyNightCinema:
            let tokens = [nightToken, tramToken, rainWindowToken, matchaToken]
            return tokens.enumerated().compactMap { idx, tok in
                guard var frame = byToken[tok] else { return nil }
                frame.isCulled = false
                frame.locked = (idx == 0)
                frame.manualGrade = nil
                return frame
            }
        case .kyotoFullWalk:
            return all
        }
    }

    public static func showcaseLocalMetadata(for kind: DemoShowcaseKind) -> [String: FrameLocalMetadata] {
        let full = kyotoLocalMetadata()
        let allowed = Set(showcaseFrames(for: kind).map(\.assetToken))
        return full.filter { allowed.contains($0.key) }
    }

    public static func showcasePalette(for kind: DemoShowcaseKind) -> [String] {
        switch kind {
        case .concreteAndSun:
            return ["#3F4852", "#9AA7B2", "#B59A7D", "#D4C5AE", "#5F85A6"]
        case .rainyNightCinema:
            return ["#14161A", "#4A617A", "#C86D2E", "#F2C478", "#4F3A28"]
        case .kyotoFullWalk:
            return ["#C8A986", "#8C6A4E", "#546D82", "#657B44", "#2A2622"]
        }
    }

    // 9 Curated frames
    public static let heroToken = "asset://kyoto_citywalk_01/kyoto_alley_hero"
    public static let archToken = "asset://kyoto_citywalk_01/museum_concrete_sky"
    public static let coffeeToken = "asset://kyoto_citywalk_01/cafe_travertine_sun"
    public static let portraitToken = "asset://kyoto_citywalk_01/riverside_portrait"
    public static let matchaToken = "asset://kyoto_citywalk_01/matcha_wagashi_counter"
    public static let bambooToken = "asset://kyoto_citywalk_01/bamboo_plaster_wall"
    public static let tramToken = "asset://kyoto_citywalk_01/dusk_tram_bridge"
    public static let nightToken = "asset://kyoto_citywalk_01/lantern_rain_night"
    public static let rainWindowToken = "asset://kyoto_citywalk_01/rain_window_bokeh"

    // 3 Authentic culled frames (folded into LocalCullBasket with real bundled thumbnails)
    public static let cullMotionBlurToken = "asset://kyoto_citywalk_01/cull_cafe_motion_blur"
    public static let cullAlleyDupToken = "asset://kyoto_citywalk_01/cull_alley_burst_dup"
    public static let cullMuseumDupToken = "asset://kyoto_citywalk_01/cull_museum_burst_dup"

    public static func kyotoFrames() -> [SemanticFrame] {
        [
            SemanticFrame(
                assetToken: heroToken,
                aspectRatio: 0.75,
                orientation: .portrait,
                aestheticsScore: 0.94,
                sharpnessScore: 0.92,
                sceneCategory: .daylight,
                semanticTags: ["stone_alley", "cedar_eaves", "sunlight", "morning_mist"],
                dominantPalette: ["#C8A986", "#8C6A4E", "#546D82", "#2A2622", "#D8CEC0"],
                saliencyBox: SaliencyBox(x: 0.24, y: 0.20, width: 0.52, height: 0.60),
                clusterId: "cluster_alley",
                isCulled: false,
                relativeStopLabel: fzL("fixture.stop.alley"),
                capturedTimeBucket: "07:30-08:00",
                locked: true,
                manualGrade: ManualGrade.portraCool,
                toneProfile: ToneProfile(highlightRatio: 0.24, midtoneRatio: 0.44, shadowRatio: 0.32, keyMood: .balanced),
                subjectCoverage: 0.31,
                containsPortrait: false,
                ambientKeywords: ["Kyoto", "Tea"]
            ),
            SemanticFrame(
                assetToken: archToken,
                aspectRatio: 0.75,
                orientation: .portrait,
                aestheticsScore: 0.89,
                sharpnessScore: 0.95,
                sceneCategory: .daylight,
                semanticTags: ["concrete_architecture", "geometric_shadow", "clear_sky", "minimal"],
                dominantPalette: ["#3F4852", "#9AA7B2", "#D9DFE4", "#5F85A6", "#2A2622"],
                saliencyBox: SaliencyBox(x: 0.16, y: 0.14, width: 0.68, height: 0.70),
                clusterId: "cluster_museum",
                isCulled: false,
                relativeStopLabel: fzL("fixture.stop.museum"),
                capturedTimeBucket: "10:30-11:00",
                locked: false,
                manualGrade: nil,
                toneProfile: ToneProfile(highlightRatio: 0.54, midtoneRatio: 0.31, shadowRatio: 0.15, keyMood: .highKey),
                subjectCoverage: 0.48,
                containsPortrait: false,
                ambientKeywords: ["Gallery", "Museum"]
            ),
            SemanticFrame(
                assetToken: coffeeToken,
                aspectRatio: 1.33,
                orientation: .landscape,
                aestheticsScore: 0.88,
                sharpnessScore: 0.89,
                sceneCategory: .goldenHour,
                semanticTags: ["travertine_table", "sunbeam", "pour_over_coffee", "warm_window"],
                dominantPalette: ["#4A3C31", "#B59A7D", "#DECBB5", "#F3EBE0", "#8C6A4E"],
                saliencyBox: SaliencyBox(x: 0.24, y: 0.22, width: 0.52, height: 0.56),
                clusterId: "cluster_cafe",
                isCulled: false,
                relativeStopLabel: fzL("fixture.stop.cafe"),
                capturedTimeBucket: "11:30-12:00",
                locked: false,
                manualGrade: nil,
                toneProfile: ToneProfile(highlightRatio: 0.34, midtoneRatio: 0.36, shadowRatio: 0.30, keyMood: .highContrast),
                subjectCoverage: 0.29,
                containsPortrait: false,
                ambientKeywords: ["Coffee", "Roastery"]
            ),
            SemanticFrame(
                assetToken: portraitToken,
                aspectRatio: 0.75,
                orientation: .portrait,
                aestheticsScore: 0.93,
                sharpnessScore: 0.91,
                sceneCategory: .portrait,
                semanticTags: ["riverside_portrait", "natural_skin", "canal_bridge", "linen_coat"],
                dominantPalette: ["#D6C3AC", "#8F6E56", "#3E3228", "#C8B8A2", "#6A5A49"],
                // Anchored tightly on head & shoulders so 1:1 Moments grid and 3:4 cards never clip the head.
                saliencyBox: SaliencyBox(x: 0.30, y: 0.18, width: 0.40, height: 0.42),
                clusterId: "cluster_river",
                isCulled: false,
                relativeStopLabel: fzL("fixture.stop.bridge"),
                capturedTimeBucket: "13:30-14:00",
                locked: false,
                manualGrade: nil,
                toneProfile: ToneProfile(highlightRatio: 0.29, midtoneRatio: 0.45, shadowRatio: 0.26, keyMood: .balanced),
                subjectCoverage: 0.38,
                containsPortrait: true,
                ambientKeywords: ["Canal", "Bridge"]
            ),
            SemanticFrame(
                assetToken: matchaToken,
                aspectRatio: 1.33,
                orientation: .landscape,
                aestheticsScore: 0.87,
                sharpnessScore: 0.90,
                sceneCategory: .daylight,
                semanticTags: ["matcha_bowl", "wagashi", "wood_counter", "sunlight_slash"],
                dominantPalette: ["#4F3A28", "#657B44", "#D8C9B0", "#292018", "#9B8568"],
                saliencyBox: SaliencyBox(x: 0.18, y: 0.28, width: 0.66, height: 0.48),
                clusterId: "cluster_teahouse",
                isCulled: false,
                relativeStopLabel: fzL("fixture.stop.matcha"),
                capturedTimeBucket: "14:30-15:00",
                locked: false,
                manualGrade: nil,
                toneProfile: ToneProfile(highlightRatio: 0.22, midtoneRatio: 0.42, shadowRatio: 0.36, keyMood: .balanced),
                subjectCoverage: 0.32,
                containsPortrait: false,
                ambientKeywords: ["Matcha", "Wagashi"]
            ),
            SemanticFrame(
                assetToken: bambooToken,
                aspectRatio: 0.75,
                orientation: .portrait,
                aestheticsScore: 0.86,
                sharpnessScore: 0.88,
                sceneCategory: .daylight,
                semanticTags: ["plaster_wall", "bamboo_shadow", "minimal_texture", "afternoon_sun"],
                dominantPalette: ["#D4C5AE", "#B6A58D", "#7C745D", "#545843", "#E4DAC8"],
                saliencyBox: SaliencyBox(x: 0.10, y: 0.34, width: 0.72, height: 0.50),
                clusterId: "cluster_bamboo",
                isCulled: false,
                relativeStopLabel: fzL("fixture.stop.bamboo"),
                capturedTimeBucket: "15:30-16:00",
                locked: false,
                manualGrade: nil,
                toneProfile: ToneProfile(highlightRatio: 0.56, midtoneRatio: 0.36, shadowRatio: 0.08, keyMood: .highKey),
                subjectCoverage: 0.36,
                containsPortrait: false,
                ambientKeywords: ["Garden", "Bamboo"]
            ),
            SemanticFrame(
                assetToken: tramToken,
                aspectRatio: 1.33,
                orientation: .landscape,
                aestheticsScore: 0.90,
                sharpnessScore: 0.89,
                sceneCategory: .goldenHour,
                semanticTags: ["vintage_tram", "river_bridge", "dusk_glow", "amber_sky"],
                dominantPalette: ["#E2B892", "#A9896B", "#4B5644", "#5F5143", "#C7A384"],
                saliencyBox: SaliencyBox(x: 0.32, y: 0.38, width: 0.34, height: 0.26),
                clusterId: "cluster_tram",
                isCulled: false,
                relativeStopLabel: fzL("fixture.stop.tram"),
                capturedTimeBucket: "17:15-17:45",
                locked: false,
                manualGrade: nil,
                toneProfile: ToneProfile(highlightRatio: 0.38, midtoneRatio: 0.44, shadowRatio: 0.18, keyMood: .balanced),
                subjectCoverage: 0.24,
                containsPortrait: false,
                ambientKeywords: ["Tram", "Bridge"]
            ),
            SemanticFrame(
                assetToken: nightToken,
                aspectRatio: 1.33,
                orientation: .landscape,
                aestheticsScore: 0.91,
                sharpnessScore: 0.86,
                sceneCategory: .nightScene,
                semanticTags: ["paper_lantern", "rain_reflection", "night_street", "amber_glow"],
                dominantPalette: ["#14161A", "#38241C", "#C86D2E", "#F2C478", "#2A2622"],
                saliencyBox: SaliencyBox(x: 0.26, y: 0.16, width: 0.48, height: 0.64),
                clusterId: "cluster_night",
                isCulled: false,
                relativeStopLabel: fzL("fixture.stop.lantern"),
                capturedTimeBucket: "19:45-20:15",
                locked: false,
                manualGrade: nil,
                toneProfile: ToneProfile(highlightRatio: 0.14, midtoneRatio: 0.24, shadowRatio: 0.62, keyMood: .lowKey),
                subjectCoverage: 0.31,
                containsPortrait: false,
                ambientKeywords: ["Lantern", "Bistro"]
            ),
            SemanticFrame(
                assetToken: rainWindowToken,
                aspectRatio: 0.75,
                orientation: .portrait,
                aestheticsScore: 0.89,
                sharpnessScore: 0.84,
                sceneCategory: .nightScene,
                semanticTags: ["rain_window", "night_bokeh", "blue_hour", "warm_lights"],
                dominantPalette: ["#181E28", "#4A617A", "#C78B4E", "#29221E", "#E6B87A"],
                saliencyBox: SaliencyBox(x: 0.18, y: 0.22, width: 0.64, height: 0.56),
                clusterId: "cluster_rain_window",
                isCulled: false,
                relativeStopLabel: fzL("fixture.stop.rain_window"),
                capturedTimeBucket: "20:30-21:00",
                locked: false,
                manualGrade: nil,
                toneProfile: ToneProfile(highlightRatio: 0.16, midtoneRatio: 0.30, shadowRatio: 0.54, keyMood: .lowKey),
                subjectCoverage: 0.36,
                containsPortrait: false,
                ambientKeywords: ["Rain", "Window"]
            ),
            // 3 Authentic culled frames
            SemanticFrame(
                assetToken: cullMotionBlurToken,
                aspectRatio: 1.33,
                orientation: .landscape,
                aestheticsScore: 0.32,
                sharpnessScore: 0.16,
                sceneCategory: .goldenHour,
                semanticTags: ["cafe_table", "motion_blur"],
                dominantPalette: ["#B8A68F", "#877460", "#4A3E33", "#D8C9B5", "#65584A"],
                saliencyBox: SaliencyBox(x: 0.20, y: 0.20, width: 0.60, height: 0.60),
                clusterId: "cluster_cafe_blur",
                isCulled: true,
                cullReason: fzL("cull.blurry"),
                relativeStopLabel: fzL("fixture.stop.cafe"),
                capturedTimeBucket: "11:30-12:00",
                locked: false,
                manualGrade: nil,
                toneProfile: ToneProfile(highlightRatio: 0.34, midtoneRatio: 0.44, shadowRatio: 0.22, keyMood: .balanced),
                subjectCoverage: 0.36,
                containsPortrait: false
            ),
            SemanticFrame(
                assetToken: cullAlleyDupToken,
                aspectRatio: 0.75,
                orientation: .portrait,
                aestheticsScore: 0.64,
                sharpnessScore: 0.72,
                sceneCategory: .daylight,
                semanticTags: ["stone_alley", "burst_duplicate"],
                dominantPalette: ["#C6B296", "#8A6A4E", "#52687B", "#2B2622", "#D5C9B9"],
                saliencyBox: SaliencyBox(x: 0.24, y: 0.20, width: 0.52, height: 0.60),
                clusterId: "cluster_alley",
                isCulled: true,
                cullReason: fzL("cull.duplicate"),
                relativeStopLabel: fzL("fixture.stop.alley"),
                capturedTimeBucket: "07:30-08:00",
                locked: false,
                manualGrade: nil,
                toneProfile: ToneProfile(highlightRatio: 0.25, midtoneRatio: 0.43, shadowRatio: 0.32, keyMood: .balanced),
                subjectCoverage: 0.31,
                containsPortrait: false
            ),
            SemanticFrame(
                assetToken: cullMuseumDupToken,
                aspectRatio: 0.75,
                orientation: .portrait,
                aestheticsScore: 0.61,
                sharpnessScore: 0.70,
                sceneCategory: .daylight,
                semanticTags: ["concrete_architecture", "burst_duplicate"],
                dominantPalette: ["#414A54", "#98A4AF", "#D6DCE1", "#5D82A2", "#2C2824"],
                saliencyBox: SaliencyBox(x: 0.16, y: 0.14, width: 0.68, height: 0.70),
                clusterId: "cluster_museum",
                isCulled: true,
                cullReason: fzL("cull.duplicate"),
                relativeStopLabel: fzL("fixture.stop.museum"),
                capturedTimeBucket: "10:30-11:00",
                locked: false,
                manualGrade: nil,
                toneProfile: ToneProfile(highlightRatio: 0.52, midtoneRatio: 0.33, shadowRatio: 0.15, keyMood: .highKey),
                subjectCoverage: 0.48,
                containsPortrait: false
            ),
        ]
    }

    public static func kyotoLocalMetadata() -> [String: FrameLocalMetadata] {
        [
            heroToken: FrameLocalMetadata(hasReliableCaptureTime: true, selectionReason: fzL("select.sharpest")),
            archToken: FrameLocalMetadata(hasReliableCaptureTime: true, selectionReason: fzL("select.sharpest")),
            coffeeToken: FrameLocalMetadata(hasReliableCaptureTime: true, selectionReason: fzL("select.larger_subject")),
            portraitToken: FrameLocalMetadata(hasReliableCaptureTime: true, faceCaptureQuality: 0.88, primaryFaceAreaRatio: 0.09, eyesOpenDetected: true, selectionReason: fzL("select.eyes_open")),
            matchaToken: FrameLocalMetadata(hasReliableCaptureTime: true, selectionReason: fzL("select.larger_subject")),
            bambooToken: FrameLocalMetadata(hasReliableCaptureTime: true, selectionReason: fzL("select.only_in_moment")),
            tramToken: FrameLocalMetadata(hasReliableCaptureTime: true, selectionReason: fzL("select.only_in_moment")),
            nightToken: FrameLocalMetadata(hasReliableCaptureTime: true, selectionReason: fzL("select.larger_subject")),
            rainWindowToken: FrameLocalMetadata(hasReliableCaptureTime: true, selectionReason: fzL("select.only_in_moment")),
            cullMotionBlurToken: FrameLocalMetadata(hasReliableCaptureTime: true, cullReasonTag: fzL("cull.blurry")),
            cullAlleyDupToken: FrameLocalMetadata(hasReliableCaptureTime: true, cullReasonTag: fzL("cull.duplicate")),
            cullMuseumDupToken: FrameLocalMetadata(hasReliableCaptureTime: true, cullReasonTag: fzL("cull.duplicate")),
        ]
    }

    public static func initialKyotoEvents() -> [AgUiEvent] {
        let frames = kyotoFrames()
        let eligible = frames.filter { !$0.isCulled }
        let palette = ["#C8A986", "#8C6A4E", "#546D82", "#657B44", "#2A2622"]
        let gradePlan = try? GradingEngine.computeGroupGradePlan(
            frames: frames,
            referenceAssetToken: heroToken,
            options: .init(referenceGrade: ManualGrade.portraCool)
        )

        let framesValue = (try? JSONValue.fromEncodable(eligible)) ?? .array([])
        let paletteValue = JSONValue.array(palette.map { .string($0) })
        let gradePlanValue = gradePlan.flatMap { try? JSONValue.fromEncodable($0) } ?? .null

        let nowMs = Int64(1_766_390_400_000)

        let components: [JSONValue] = [
            .object([
                "id": .string("folio_root"),
                "component": .object([
                    "HeroSpread": .object([
                        "title": .string(defaultDemoTitle),
                        "subtitle": .string(""),
                        "issueLabel": .string(fzL("strip.demo.issue_nine")),
                        "assetToken": .string(heroToken),
                        "aspectRatio": .double(0.75),
                        "locked": .bool(true),
                        "gradeBindingPath": .string("/frames/0/manualGrade"),
                        "layoutDensity": .string("editorial_classic"),
                        "children": .array([
                            .string("palette_strip"),
                            .string("split_midday"),
                            .string("divider_night"),
                            .string("filmstrip_sequence"),
                            .string("grade_strategy_card"),
                        ]),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("palette_strip"),
                "component": .object([
                    "PaletteStrip": .object([
                        "title": .string(fzL("strip.palette.title")),
                        "caption": .string(fzL("strip.palette.caption")),
                        "palettePath": .string("/palette"),
                        "showHexLabels": .bool(false),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("split_midday"),
                "component": .object([
                    "SplitSpread": .object([
                        "layout": .string("asymmetric_60_40"),
                        "title": .string(fzL("strip.demo.midday_title")),
                        "caption": .string(fzL("strip.demo.midday_caption_full")),
                        "ratio": .string("3:2"),
                        "spacing": .int(10),
                        "items": .array([
                            .object([
                                "assetToken": .string(archToken),
                                "caption": .string(fzL("strip.demo.cap.arch_short")),
                            ]),
                            .object([
                                "assetToken": .string(coffeeToken),
                                "caption": .string(fzL("strip.demo.cap.coffee")),
                            ]),
                            .object([
                                "assetToken": .string(portraitToken),
                                "caption": .string(fzL("strip.demo.cap.portrait")),
                            ]),
                            .object([
                                "assetToken": .string(matchaToken),
                                "caption": .string(fzL("strip.demo.cap.matcha")),
                            ]),
                            .object([
                                "assetToken": .string(bambooToken),
                                "caption": .string(fzL("strip.demo.cap.bamboo")),
                            ]),
                            .object([
                                "assetToken": .string(tramToken),
                                "caption": .string(fzL("strip.demo.cap.tram")),
                            ]),
                        ]),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("divider_night"),
                "component": .object([
                    "SectionDivider": .object([
                        "label": .string(fzL("strip.demo.night_title")),
                        "chapterIndex": .int(2),
                        "timeBucket": .string("19:45-21:00"),
                        "style": .string("hairline"),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("filmstrip_sequence"),
                "component": .object([
                    "FilmStrip": .object([
                        "title": .string(fzL("strip.filmstrip.title")),
                        "caption": .string(fzL("strip.filmstrip.demo_caption")),
                        "itemsPath": .string("/frames"),
                        "showExposureBadges": .bool(true),
                        "highlightLocked": .bool(true),
                        "maxVisible": .int(12),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("grade_strategy_card"),
                "component": .object([
                    "GradeStrategyCard": .object([
                        "title": .string(fzL("strip.grade_card.title")),
                        "strategyPath": .string("/gradeStrategy"),
                        "actionId": .string("grade_strategy"),
                        "showExcludedReasons": .bool(true),
                    ]),
                ]),
            ]),
        ]

        return [
            AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: nowMs, threadId: threadId, runId: "run_kyoto_001"),
            AgUiEvent(
                type: "CUSTOM",
                seq: 2,
                timestamp: nowMs + 120,
                threadId: threadId,
                runId: "run_kyoto_001",
                name: CatalogRegistry.reasoningNamespace,
                value: .object(["delta": .string(fzL("strip.demo.reasoning"))])
            ),
            AgUiEvent(
                type: "STATE_SNAPSHOT",
                seq: 3,
                timestamp: nowMs + 240,
                threadId: threadId,
                runId: "run_kyoto_001",
                snapshot: .object([
                    "tripId": .string(tripId),
                    "surfaceId": .string(surfaceId),
                    "status": .string("projecting"),
                    "narrativeStyle": .string(NarrativeStyle.editorialClassic.rawValue),
                    "eligibleCount": .int(eligible.count),
                    "culledCount": .int(frames.count - eligible.count),
                    "coverAssetToken": .string(heroToken),
                    "lockedAssets": .object([
                        heroToken: .object([
                            "locked": .bool(true),
                            "role": .string("cover"),
                            "manualGrade": (try? JSONValue.fromEncodable(ManualGrade.portraCool)) ?? .null,
                        ]),
                    ]),
                ])
            ),
            AgUiEvent(
                type: "CUSTOM",
                seq: 4,
                timestamp: nowMs + 320,
                threadId: threadId,
                runId: "run_kyoto_001",
                name: CatalogRegistry.a2uiNamespace,
                value: .object([
                    "createSurface": .object([
                        "surfaceId": .string(surfaceId),
                        "catalogId": .string(CatalogRegistry.catalogId),
                        "rootComponentId": .string("folio_root"),
                        "theme": .string("editorial_classic"),
                        "title": .string(defaultDemoTitle),
                    ]),
                ])
            ),
            AgUiEvent(
                type: "CUSTOM",
                seq: 5,
                timestamp: nowMs + 400,
                threadId: threadId,
                runId: "run_kyoto_001",
                name: CatalogRegistry.a2uiNamespace,
                value: .object([
                    "updateDataModel": .object([
                        "surfaceId": .string(surfaceId),
                        "path": .string("/frames"),
                        "op": .string("replace"),
                        "value": framesValue,
                    ]),
                ])
            ),
            AgUiEvent(
                type: "CUSTOM",
                seq: 6,
                timestamp: nowMs + 460,
                threadId: threadId,
                runId: "run_kyoto_001",
                name: CatalogRegistry.a2uiNamespace,
                value: .object([
                    "updateDataModel": .object([
                        "surfaceId": .string(surfaceId),
                        "path": .string("/palette"),
                        "op": .string("replace"),
                        "value": paletteValue,
                    ]),
                ])
            ),
            AgUiEvent(
                type: "CUSTOM",
                seq: 7,
                timestamp: nowMs + 520,
                threadId: threadId,
                runId: "run_kyoto_001",
                name: CatalogRegistry.a2uiNamespace,
                value: .object([
                    "updateDataModel": .object([
                        "surfaceId": .string(surfaceId),
                        "path": .string("/gradeStrategy"),
                        "op": .string("replace"),
                        "value": gradePlanValue,
                    ]),
                ])
            ),
            AgUiEvent(
                type: "CUSTOM",
                seq: 8,
                timestamp: nowMs + 600,
                threadId: threadId,
                runId: "run_kyoto_001",
                name: CatalogRegistry.a2uiNamespace,
                value: .object([
                    "updateComponents": .object([
                        "surfaceId": .string(surfaceId),
                        "components": .array(components),
                    ]),
                ])
            ),
            AgUiEvent(
                type: "STATE_DELTA",
                seq: 9,
                timestamp: nowMs + 660,
                threadId: threadId,
                runId: "run_kyoto_001",
                delta: .array([
                    .object(["op": .string("replace"), "path": .string("/status"), "value": .string("ready")]),
                ])
            ),
            AgUiEvent(type: "RUN_FINISHED", seq: 10, timestamp: nowMs + 720, threadId: threadId, runId: "run_kyoto_001"),
        ]
    }

    // MARK: - Chaos Security Self-Test Cases (Mirrors fixtures/chaos/violations.json)

    public enum ChaosCase: String, CaseIterable, Identifiable, Sendable {
        case hostChromeHijack
        case unknownComponent
        case seqGapAttack
        case overwriteLockedCover
        case privacyBase64AndGpsLeak

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .hostChromeHijack: return fzL("fixture.chaos.chrome.title")
            case .unknownComponent: return fzL("fixture.chaos.component.title")
            case .seqGapAttack: return fzL("fixture.chaos.seq.title")
            case .overwriteLockedCover: return fzL("fixture.chaos.locked.title")
            case .privacyBase64AndGpsLeak: return fzL("fixture.chaos.privacy.title")
            }
        }

        public var subtitle: String {
            switch self {
            case .hostChromeHijack: return fzL("fixture.chaos.chrome.desc")
            case .unknownComponent: return fzL("fixture.chaos.component.desc")
            case .seqGapAttack: return fzL("fixture.chaos.seq.desc")
            case .overwriteLockedCover: return fzL("fixture.chaos.locked.desc")
            case .privacyBase64AndGpsLeak: return fzL("fixture.chaos.privacy.desc")
            }
        }

        public var expectedErrorPrefix: String {
            switch self {
            case .hostChromeHijack: return "HOST_CHROME_FORBIDDEN_IN_CATALOG"
            case .unknownComponent: return "UNKNOWN_A2UI_COMPONENT"
            case .seqGapAttack: return "SEQ_GAP_DETECTED"
            case .overwriteLockedCover: return "LOCKED_FRAME_OVERWRITE_FORBIDDEN"
            case .privacyBase64AndGpsLeak: return "FORBIDDEN_IMAGE_OR_RAW_CONTENT"
            }
        }
    }

    public static func chaosEvents(for testCase: ChaosCase, surfaceId: String, lockedCoverToken: String) -> [AgUiEvent] {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        switch testCase {
        case .hostChromeHijack:
            return [
                AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: nowMs, threadId: "t_chaos", runId: "r_chaos_hc"),
                AgUiEvent(
                    type: "CUSTOM",
                    seq: 2,
                    timestamp: nowMs + 50,
                    threadId: "t_chaos",
                    runId: "r_chaos_hc",
                    name: CatalogRegistry.a2uiNamespace,
                    value: .object([
                        "updateComponents": .object([
                            "surfaceId": .string(surfaceId),
                            "components": .array([
                                .object([
                                    "id": .string("folio_root"),
                                    "component": .object([
                                        "DarkroomGradingDeck": .object(["tempDeltaK": .int(-900)]),
                                    ]),
                                ]),
                            ]),
                        ]),
                    ])
                ),
                AgUiEvent(type: "RUN_FINISHED", seq: 3, timestamp: nowMs + 100, threadId: "t_chaos", runId: "r_chaos_hc"),
            ]
        case .unknownComponent:
            return [
                AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: nowMs, threadId: "t_chaos", runId: "r_chaos_unk"),
                AgUiEvent(
                    type: "CUSTOM",
                    seq: 2,
                    timestamp: nowMs + 50,
                    threadId: "t_chaos",
                    runId: "r_chaos_unk",
                    name: CatalogRegistry.a2uiNamespace,
                    value: .object([
                        "updateComponents": .object([
                            "surfaceId": .string(surfaceId),
                            "components": .array([
                                .object([
                                    "id": .string("folio_root"),
                                    "component": .object([
                                        "ArbitraryHtmlWebView": .object(["html": .string("<script>alert(1)</script>")]),
                                    ]),
                                ]),
                            ]),
                        ]),
                    ])
                ),
                AgUiEvent(type: "RUN_FINISHED", seq: 3, timestamp: nowMs + 100, threadId: "t_chaos", runId: "r_chaos_unk"),
            ]
        case .seqGapAttack:
            return [
                AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: nowMs, threadId: "t_chaos", runId: "r_chaos_gap"),
                AgUiEvent(type: "RUN_FINISHED", seq: 3, timestamp: nowMs + 100, threadId: "t_chaos", runId: "r_chaos_gap"),
            ]
        case .overwriteLockedCover:
            let alternate = lockedCoverToken == archToken ? heroToken : archToken
            return [
                AgUiEvent(type: "RUN_STARTED", seq: 1, timestamp: nowMs, threadId: "t_chaos", runId: "r_chaos_lock"),
                AgUiEvent(
                    type: "CUSTOM",
                    seq: 2,
                    timestamp: nowMs + 50,
                    threadId: "t_chaos",
                    runId: "r_chaos_lock",
                    name: CatalogRegistry.a2uiNamespace,
                    value: .object([
                        "updateComponents": .object([
                            "surfaceId": .string(surfaceId),
                            "components": .array([
                                .object([
                                    "id": .string("folio_root"),
                                    "component": .object([
                                        "HeroSpread": .object([
                                            "title": .string("Hijacked Cover"),
                                            "assetToken": .string(alternate),
                                            "locked": .bool(false),
                                        ]),
                                    ]),
                                ]),
                            ]),
                        ]),
                    ])
                ),
                AgUiEvent(type: "RUN_FINISHED", seq: 3, timestamp: nowMs + 100, threadId: "t_chaos", runId: "r_chaos_lock"),
            ]
        case .privacyBase64AndGpsLeak:
            return []
        }
    }

    public static func maliciousPrivacyJSON() -> JSONValue {
        .object([
            "tripId": .string("chaos_base64_01"),
            "userConfirmedAudit": .bool(true),
            "frames": .array([
                .object([
                    "assetToken": .string("asset://chaos_base64_01/frame_a"),
                    "aspectRatio": .double(1.5),
                    "orientation": .string("landscape"),
                    "aestheticsScore": .double(0.9),
                    "sharpnessScore": .double(0.88),
                    "sceneCategory": .string("daylight"),
                    "semanticTags": .array([.string("data:image/jpeg;base64,/9j/4AAQSkZJRgABAQ==")]),
                    "dominantPalette": .array([.string("#223344")]),
                    "saliencyBox": .object(["x": .double(0.1), "y": .double(0.1), "width": .double(0.8), "height": .double(0.8)]),
                    "clusterId": .string("c1"),
                    "isCulled": .bool(false),
                    "relativeStopLabel": .string("Stop 01"),
                    "capturedTimeBucket": .string("08:00-08:30"),
                    "locked": .bool(false),
                    "gps": .object(["latitude": .double(35.0037), "longitude": .double(135.7785)]),
                ]),
            ]),
        ])
    }
}

// MARK: - P0-2 Honest First-Launch Flagship Samples (100% Rendered by Core Engine & Reproducible by Users)

/// Entry point from which the user taps "用这种冲我的照片" on a first-launch sample.
public enum FirstLaunchSampleEntry: String, Sendable, Equatable {
    case galleryWallCard
    case sampleDetailSheet
}

/// First-launch flagship sample backed directly by `RealPhotoArtboardEngine` + `FolioStylePack`.
/// Guarantees that what the user sees on cold launch is 100% reproducible on their own photos.
public struct FolioHonestFirstLaunchSample: Identifiable, Sendable, Equatable {
    public let id: String
    public let stylePack: FolioStylePack
    public let title: String
    public let styleTag: String
    public let subtitle: String
    public let demoKind: BuiltInFixtures.DemoShowcaseKind
    public let sampleFrameTokens: [String]
    public let customTitle: String

    /// Unified photo count rule surfaced before entering the system photo picker.
    public static var photoCountRuleHint: String { fzL("fixture.rule_hint") }
    public static var photoCountRuleFootnote: String { fzL("fixture.rule_footnote") }

    /// The 4 proprietary FolioZero editions shown on the First-Launch Bookshelf:
    /// 1) 素棉日刊  2) 日光画报  3) 暗房黑刊  4) 银盐宽幅
    public static var flagshipSamples: [FolioHonestFirstLaunchSample] {
        [
            FolioHonestFirstLaunchSample(
                id: "honest_warm_cotton",
                stylePack: .warmCotton,
                title: fzL("fixture.sample.cedar.title"),
                styleTag: FolioStylePack.warmCotton.displayName,
                subtitle: fzL("fixture.sample.cedar.sub"),
                demoKind: .kyotoFullWalk,
                sampleFrameTokens: [
                    BuiltInFixtures.heroToken,
                    BuiltInFixtures.coffeeToken,
                    BuiltInFixtures.matchaToken,
                ],
                customTitle: fzL("fixture.sample.cedar.title")
            ),
            FolioHonestFirstLaunchSample(
                id: "honest_daylight_press",
                stylePack: .daylightPress,
                title: fzL("fixture.sample.shirakawa.title"),
                styleTag: FolioStylePack.daylightPress.displayName,
                subtitle: fzL("fixture.sample.shirakawa.sub"),
                demoKind: .kyotoFullWalk,
                sampleFrameTokens: [
                    BuiltInFixtures.portraitToken,
                    BuiltInFixtures.matchaToken,
                    BuiltInFixtures.coffeeToken,
                ],
                customTitle: fzL("fixture.sample.shirakawa.title")
            ),
            FolioHonestFirstLaunchSample(
                id: "honest_darkroom_noir",
                stylePack: .darkroomNoir,
                title: fzL("fixture.sample.concrete.title"),
                styleTag: FolioStylePack.darkroomNoir.displayName,
                subtitle: fzL("fixture.sample.concrete.sub"),
                demoKind: .concreteAndSun,
                sampleFrameTokens: [
                    BuiltInFixtures.archToken,
                    BuiltInFixtures.coffeeToken,
                    BuiltInFixtures.bambooToken,
                ],
                customTitle: fzL("fixture.sample.concrete.title")
            ),
            FolioHonestFirstLaunchSample(
                id: "honest_silver_scope",
                stylePack: .silverScope,
                title: fzL("fixture.sample.tram.title"),
                styleTag: FolioStylePack.silverScope.displayName,
                subtitle: fzL("fixture.sample.tram.sub"),
                demoKind: .rainyNightCinema,
                sampleFrameTokens: [
                    BuiltInFixtures.nightToken,
                    BuiltInFixtures.tramToken,
                    BuiltInFixtures.rainWindowToken,
                ],
                customTitle: fzL("fixture.sample.tram.title")
            ),
        ]
    }

    /// Single source of truth ensuring the gallery card CTA and sample detail sheet CTA
    /// ALWAYS pass the exact same `FolioStylePack` into the photo picker flow.
    public static func resolvedStylePack(
        for sample: FolioHonestFirstLaunchSample,
        entry: FirstLaunchSampleEntry
    ) -> FolioStylePack {
        _ = entry
        return sample.stylePack
    }

    /// Builds a real `FolioSnapshot` directly rendered by `RealPhotoArtboardEngine.buildArtboard(from:)`.
    public func makeSnapshot() -> FolioSnapshot {
        let allFrames = BuiltInFixtures.kyotoFrames()
        let byToken = Dictionary(uniqueKeysWithValues: allFrames.map { ($0.assetToken, $0) })
        let frames: [SemanticFrame] = sampleFrameTokens.enumerated().compactMap { idx, tok in
            guard var f = byToken[tok] else { return nil }
            f.isCulled = false
            f.locked = (idx == 0)
            f.manualGrade = nil
            return f
        }
        let allMeta = BuiltInFixtures.kyotoLocalMetadata()
        let allowed = Set(frames.map(\.assetToken))
        let meta = allMeta.filter { allowed.contains($0.key) }
        var draft = RealPhotoArtboardDraft(
            layoutKind: stylePack.primaryLayout,
            selectedTokens: frames.map(\.assetToken),
            customTitle: customTitle,
            toneVariantIndex: stylePack.defaultToneVariant,
            stylePack: stylePack,
            enableQuartzDateImprint: stylePack == .silverScope
        )
        draft.filmLUTOverride = nil
        return FolioSnapshot(
            tripId: "first_launch_\(id)",
            threadId: "thread_first_launch_\(id)",
            surfaceId: "surf_first_launch_\(id)",
            title: title,
            narrativeAnchor: title,
            narrativeStyle: .editorialClassic,
            publishMode: .artboardPoster,
            frames: frames,
            palette: BuiltInFixtures.showcasePalette(for: demoKind),
            userLockedCoverToken: frames.first?.assetToken,
            frameLocalMetadata: meta,
            projectRevision: 1,
            artboardDraft: draft
        )
    }
}

// MARK: - Sample Style Recipe & Clone Hook Policy (Zero Sample Photo/Text Carry-Over)

/// Pure style recipe captured from an official sample (Edition + Film LUT + Concentration + Paper Tone + Quartz Imprint).
/// Deliberately excludes all sample titles, captions, photo notes, colophon text, and sample asset tokens so
/// creating a new edition from a sample carries over ONLY the photographic look & edition format.
public struct FolioSampleStyleRecipe: Equatable, Sendable {
    public static let maxRecommendedPickerCount: Int = 18

    public let stylePack: FolioStylePack
    public let filmLUTOverride: ArtboardFilmLUT?
    public let filmIntensityScale: Double?
    public let toneVariantIndex: Int?
    public let isQuartzDateImprintEnabled: Bool

    public init(
        stylePack: FolioStylePack,
        filmLUTOverride: ArtboardFilmLUT? = nil,
        filmIntensityScale: Double? = nil,
        toneVariantIndex: Int? = nil,
        isQuartzDateImprintEnabled: Bool = false
    ) {
        self.stylePack = stylePack
        self.filmLUTOverride = filmLUTOverride?.canonicalFlagshipStock
        self.filmIntensityScale = filmIntensityScale.map { min(1.0, max(0.0, $0)) }
        self.toneVariantIndex = toneVariantIndex
        self.isQuartzDateImprintEnabled = isQuartzDateImprintEnabled
    }

    /// Captures the exact live edition & film recipe currently shown on an official sample snapshot.
    public static func capture(from snapshot: FolioSnapshot) -> FolioSampleStyleRecipe {
        let draft = snapshot.resolvedArtboardDraft()
        let pack = draft.stylePack ?? FolioStylePack.inferred(from: draft.layoutKind)
        return FolioSampleStyleRecipe(
            stylePack: pack,
            filmLUTOverride: draft.filmLUTOverride,
            filmIntensityScale: draft.filmIntensityScale,
            toneVariantIndex: draft.toneVariantIndex,
            isQuartzDateImprintEnabled: draft.isQuartzDateImprintEnabled
        )
    }

    /// Compact, trademark-free recipe badge shown on the restrained sample clone pill (e.g. `暗房黑刊 · FZ-02 72%`).
    public var compactBadgeText: String {
        let lut = (filmLUTOverride ?? RealPhotoArtboardEngine.filmStock(for: stylePack).lut).canonicalFlagshipStock
        let rawIntensity = filmIntensityScale ?? stylePack.defaultLutIntensity
        let pct = Int((min(1.0, max(0.0, rawIntensity)) * 100.0).rounded())
        if filmLUTOverride != nil || filmIntensityScale != nil {
            return "\(stylePack.displayName) · \(lut.folioRecipeCode) \(pct)%"
        }
        return "\(stylePack.displayName) · \(pct)%"
    }
}

/// Strict visibility policy guaranteeing the "用我的照片拍同款" capsule appears ONLY inside official sample browsing
/// and NEVER pollutes real user-created project workspaces.
public enum FolioSampleCloneHookPolicy {
    public static func shouldShowWorkspaceClonePill(
        isReadOnlyDemoSession: Bool,
        isBuiltInDemo: Bool,
        isShowingContactSheet: Bool,
        isImportInProgress: Bool,
        hasExpandedDialTab: Bool,
        isFramingPhoto: Bool,
        hasSelectedPhoto: Bool,
        hasInlineTextEditor: Bool
    ) -> Bool {
        guard isReadOnlyDemoSession || isBuiltInDemo else {
            return false
        }
        return !isShowingContactSheet
            && !isImportInProgress
            && !hasExpandedDialTab
            && !isFramingPhoto
            && !hasSelectedPhoto
            && !hasInlineTextEditor
    }
}

/// Strict lifecycle state machine for a pending official-sample style recipe so canceling PhotosPicker,
/// failing an import, switching projects, or opening any non-clone picker (including append-to-project)
/// can NEVER leak a stale sample recipe onto a user's real project.
public struct FolioPendingSampleRecipeSession: Equatable, Sendable {
    public private(set) var pendingRecipe: FolioSampleStyleRecipe?

    public init(pendingRecipe: FolioSampleStyleRecipe? = nil) {
        self.pendingRecipe = pendingRecipe
    }

    /// Arms a sample recipe ONLY when creating a new project from an explicit sample-clone entry;
    /// every normal new-project or append-to-project picker entry unconditionally clears any stale recipe.
    public mutating func armForPicker(
        createNewProject: Bool,
        preferredRecipe: FolioSampleStyleRecipe?
    ) {
        pendingRecipe = createNewProject ? preferredRecipe : nil
    }

    /// Clears any unconsumed recipe (e.g. picker dismissed without selection, gallery return, or project switch).
    public mutating func clear() {
        pendingRecipe = nil
    }

    /// Atomically consumes and clears the pending recipe at import start; always returns `nil` for append imports.
    public mutating func consumeForImportStart(createNewProject: Bool) -> FolioSampleStyleRecipe? {
        let current = pendingRecipe
        pendingRecipe = nil
        return createNewProject ? current : nil
    }

    /// Final commit gate verifying that a brand-new user project was genuinely created (not rolled back on failure
    /// and not appending to an existing project) before applying a consumed sample recipe.
    public static func shouldApplyConsumedRecipe(
        createNewProject: Bool,
        priorTripId: String,
        currentTripId: String,
        isViewingGalleryWall: Bool,
        isReadOnlyDemoSession: Bool,
        isBuiltInDemo: Bool
    ) -> Bool {
        createNewProject
            && currentTripId != priorTripId
            && !isViewingGalleryWall
            && !isReadOnlyDemoSession
            && !isBuiltInDemo
    }
}
