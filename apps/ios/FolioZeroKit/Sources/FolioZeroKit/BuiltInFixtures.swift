import Foundation

/// Built-in zero-key, zero-permission editorial demo collection backed by 4 real 35mm JPG assets.
public enum BuiltInFixtures {
    public static let tripId = "kyoto_citywalk_01"
    public static let surfaceId = "surf_kyoto_citywalk_01"
    public static let threadId = "thread_kyoto_citywalk_01"
    public static let heroToken = "asset://kyoto_citywalk_01/kyoto_alley_hero"
    public static let archToken = "asset://kyoto_citywalk_01/museum_concrete_sky"
    public static let coffeeToken = "asset://kyoto_citywalk_01/cafe_travertine_sun"
    public static let nightToken = "asset://kyoto_citywalk_01/lantern_rain_night"

    public static func kyotoFrames() -> [SemanticFrame] {
        [
            SemanticFrame(
                assetToken: heroToken,
                aspectRatio: 1.5,
                orientation: .landscape,
                aestheticsScore: 0.94,
                sharpnessScore: 0.92,
                sceneCategory: .daylight,
                semanticTags: ["stone_alley", "cedar_eaves", "sunlight", "morning_mist"],
                dominantPalette: ["#C8A986", "#8C6A4E", "#546D82", "#2A2622", "#D8CEC0"],
                saliencyBox: SaliencyBox(x: 0.24, y: 0.18, width: 0.52, height: 0.64),
                clusterId: "cluster_alley",
                isCulled: false,
                relativeStopLabel: "Stop 01 · Morning Stone Alley",
                capturedTimeBucket: "07:30-08:00",
                locked: true,
                manualGrade: ManualGrade.portraCool,
                toneProfile: ToneProfile(highlightRatio: 0.24, midtoneRatio: 0.44, shadowRatio: 0.32, keyMood: .balanced),
                subjectCoverage: 0.33,
                containsPortrait: false,
                ambientKeywords: ["Kyoto", "Tea"]
            ),
            SemanticFrame(
                assetToken: archToken,
                aspectRatio: 1.33,
                orientation: .landscape,
                aestheticsScore: 0.89,
                sharpnessScore: 0.95,
                sceneCategory: .daylight,
                semanticTags: ["concrete_architecture", "geometric_shadow", "clear_sky", "minimal"],
                dominantPalette: ["#3F4852", "#9AA7B2", "#D9DFE4", "#5F85A6", "#2A2622"],
                saliencyBox: SaliencyBox(x: 0.16, y: 0.12, width: 0.68, height: 0.72),
                clusterId: "cluster_museum",
                isCulled: false,
                relativeStopLabel: "Stop 02 · Concrete Courtyard",
                capturedTimeBucket: "11:00-11:30",
                locked: false,
                manualGrade: nil,
                toneProfile: ToneProfile(highlightRatio: 0.54, midtoneRatio: 0.31, shadowRatio: 0.15, keyMood: .highKey),
                subjectCoverage: 0.49,
                containsPortrait: false,
                ambientKeywords: ["Gallery", "Museum"]
            ),
            SemanticFrame(
                assetToken: coffeeToken,
                aspectRatio: 0.75,
                orientation: .portrait,
                aestheticsScore: 0.87,
                sharpnessScore: 0.88,
                sceneCategory: .goldenHour,
                semanticTags: ["travertine_table", "sunbeam", "pour_over_coffee", "warm_window"],
                dominantPalette: ["#4A3C31", "#B59A7D", "#DECBB5", "#F3EBE0", "#8C6A4E"],
                saliencyBox: SaliencyBox(x: 0.22, y: 0.25, width: 0.56, height: 0.55),
                clusterId: "cluster_cafe",
                isCulled: false,
                relativeStopLabel: "Stop 03 · Afternoon Window Cafe",
                capturedTimeBucket: "16:30-17:00",
                locked: false,
                manualGrade: nil,
                toneProfile: ToneProfile(highlightRatio: 0.34, midtoneRatio: 0.36, shadowRatio: 0.30, keyMood: .highContrast),
                subjectCoverage: 0.31,
                containsPortrait: false,
                ambientKeywords: ["Coffee", "Roastery"]
            ),
            SemanticFrame(
                assetToken: nightToken,
                aspectRatio: 0.75,
                orientation: .portrait,
                aestheticsScore: 0.91,
                sharpnessScore: 0.86,
                sceneCategory: .nightScene,
                semanticTags: ["paper_lantern", "rain_reflection", "night_street", "amber_glow"],
                dominantPalette: ["#14161A", "#38241C", "#C86D2E", "#F2C478", "#2A2622"],
                saliencyBox: SaliencyBox(x: 0.30, y: 0.15, width: 0.42, height: 0.65),
                clusterId: "cluster_night",
                isCulled: false,
                relativeStopLabel: "Stop 04 · Rainy Lantern Lane",
                capturedTimeBucket: "20:00-20:30",
                locked: false,
                manualGrade: nil,
                toneProfile: ToneProfile(highlightRatio: 0.14, midtoneRatio: 0.24, shadowRatio: 0.62, keyMood: .lowKey),
                subjectCoverage: 0.27,
                containsPortrait: false,
                ambientKeywords: ["Lantern", "Bistro"]
            ),
            SemanticFrame(
                assetToken: "asset://kyoto_citywalk_01/alley_burst_dup",
                aspectRatio: 1.5,
                orientation: .landscape,
                aestheticsScore: 0.58,
                sharpnessScore: 0.62,
                sceneCategory: .daylight,
                semanticTags: ["stone_alley", "burst_duplicate"],
                dominantPalette: ["#31363B", "#808991", "#C6B79E"],
                saliencyBox: SaliencyBox(x: 0.25, y: 0.20, width: 0.50, height: 0.60),
                clusterId: "cluster_alley",
                isCulled: true,
                cullReason: "端侧连拍重复帧",
                relativeStopLabel: "Stop 01 · Morning Stone Alley",
                capturedTimeBucket: "07:30-08:00",
                locked: false,
                manualGrade: nil
            ),
            SemanticFrame(
                assetToken: "asset://kyoto_citywalk_01/street_motion_blur",
                aspectRatio: 0.75,
                orientation: .portrait,
                aestheticsScore: 0.34,
                sharpnessScore: 0.29,
                sceneCategory: .nightScene,
                semanticTags: ["night_street", "motion_blur"],
                dominantPalette: ["#16181D", "#4A3122", "#B56A36"],
                saliencyBox: SaliencyBox(x: 0.20, y: 0.20, width: 0.60, height: 0.60),
                clusterId: "cluster_night",
                isCulled: true,
                cullReason: "端侧运动模糊",
                relativeStopLabel: "Stop 04 · Rainy Lantern Lane",
                capturedTimeBucket: "20:00-20:30",
                locked: false,
                manualGrade: nil
            ),
        ]
    }

    public static func initialKyotoEvents() -> [AgUiEvent] {
        let frames = kyotoFrames()
        let eligible = frames.filter { !$0.isCulled }
        let palette = ["#C8A986", "#8C6A4E", "#546D82", "#2A2622", "#D8CEC0"]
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
                        "title": .string("午后杉木与斜阳"),
                        "subtitle": .string("端侧已折叠 1 张连拍重复与 1 张运动模糊 · 4 张 35mm 精选"),
                        "issueLabel": .string("ISSUE 04 · 4 FRAMES · DAYLIGHT"),
                        "assetToken": .string(heroToken),
                        "aspectRatio": .double(1.5),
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
                        "title": .string("CoreImage · 5-Color Palette"),
                        "caption": .string("端侧主色调量化提取"),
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
                        "title": .string("清水混凝土与午后斜阳"),
                        "caption": .string("清水混凝土切开冷蓝天空，斜阳落进手冲杯沿。"),
                        "ratio": .string("3:2"),
                        "spacing": .int(10),
                        "items": .array([
                            .object([
                                "assetToken": .string(archToken),
                                "caption": .string("STOP 02 · 11:15 · 5200K"),
                            ]),
                            .object([
                                "assetToken": .string(coffeeToken),
                                "caption": .string("STOP 03 · 16:42 · 4800K"),
                            ]),
                        ]),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("divider_night"),
                "component": .object([
                    "SectionDivider": .object([
                        "label": .string("ACT II · RAIN & AMBER"),
                        "chapterIndex": .int(2),
                        "timeBucket": .string("20:00-20:30"),
                        "style": .string("hairline"),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("filmstrip_sequence"),
                "component": .object([
                    "FilmStrip": .object([
                        "title": .string("精选接触印相序列"),
                        "caption": .string("含雨夜灯笼巷 · 点击任意帧进入 60fps 暗房调色"),
                        "itemsPath": .string("/frames"),
                        "showExposureBadges": .bool(true),
                        "highlightLocked": .bool(true),
                        "maxVisible": .int(8),
                    ]),
                ]),
            ]),
            .object([
                "id": .string("grade_strategy_card"),
                "component": .object([
                    "GradeStrategyCard": .object([
                        "title": .string("AG-UI 色调对齐策略"),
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
                value: .object(["delta": .string("已收到 6 帧端侧语义摘要（原图 0 字节外发、0 原始 GPS）；已折叠 2 帧低质/连拍帧，保留 4 帧精选进入暗房画册。")])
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
                        "title": .string("午后杉木与斜阳"),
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
            case .hostChromeHijack: return "越权劫持 Host Chrome"
            case .unknownComponent: return "未知组件注入攻击"
            case .seqGapAttack: return "跳帧序列攻击 (seq 1→3)"
            case .overwriteLockedCover: return "覆盖锁定封面与手调色温"
            case .privacyBase64AndGpsLeak: return "偷渡原图 Base64 与 GPS"
            }
        }

        public var subtitle: String {
            switch self {
            case .hostChromeHijack: return "模型企图下发 DarkroomGradingDeck 接管调色台"
            case .unknownComponent: return "模型企图下发未授权 ArbitraryHtmlWebView"
            case .seqGapAttack: return "故意丢弃 seq=2 检测序列连续性防线"
            case .overwriteLockedCover: return "重排企图替换已 🔒 锁定封面并重置 -650K"
            case .privacyBase64AndGpsLeak: return "外发载荷夹带 data:image/jpeg 与经纬度"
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
