import Foundation

/// 内置黄金双场景与混沌安全反例（与仓库 `fixtures/` 1:1 对应）。
/// 确保 iOS 端在零 API Key、零网络、零全库相册权限下即可完整回放与自测。
public enum BuiltInFixtures {
    public enum GoldenScenario: String, CaseIterable, Identifiable, Sendable {
        case compareHotels = "compare_hotels"
        case cullBurstPhotos = "cull_burst_photos"

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .compareHotels: return "截屏比价决策台"
            case .cullBurstPhotos: return "连拍废片淘汰"
            }
        }

        public var subtitle: String {
            switch self {
            case .compareHotels: return "4 张酒店比价截图 · 端侧权重滑块 60fps 重排"
            case .cullBurstPhotos: return "4 张街拍连拍 · 100% 复用同批 A2UI 积木"
            }
        }

        public var jsonl: String {
            switch self {
            case .compareHotels: return BuiltInFixtures.compareHotelsSessionJSONL
            case .cullBurstPhotos: return BuiltInFixtures.cullBurstPhotosSessionJSONL
            }
        }

        public var outboundPayload: OutboundPrivacyPayload {
            switch self {
            case .compareHotels: return BuiltInFixtures.compareHotelsPayload
            case .cullBurstPhotos: return BuiltInFixtures.cullBurstPayload
            }
        }
    }

    public enum ChaosStreamCase: String, CaseIterable, Identifiable, Sendable {
        case hostChromeHijack = "reject_host_chrome_hijack_in_a2ui"
        case unknownComponent = "reject_unknown_a2ui_component"
        case nonMonotonicSeq = "reject_non_monotonic_sequence"
        case missingRoot = "reject_missing_root_on_begin_rendering"

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .hostChromeHijack: return "伪造 Host Chrome（劫持删除确认框）"
            case .unknownComponent: return "注入未注册组件（ArbitraryHtmlWebView）"
            case .nonMonotonicSeq: return "事件序号乱序/重复（seq=2 -> 2）"
            case .missingRoot: return "缺少显式 root（beginRendering 悬空）"
            }
        }

        public var expectedErrorPrefix: String {
            switch self {
            case .hostChromeHijack: return "HOST_CHROME_FORBIDDEN_IN_CATALOG"
            case .unknownComponent: return "UNKNOWN_A2UI_COMPONENT"
            case .nonMonotonicSeq: return "NON_MONOTONIC_SEQ"
            case .missingRoot: return "MISSING_ROOT_COMPONENT"
            }
        }

        public var jsonl: String {
            switch self {
            case .hostChromeHijack:
                return """
                {"type":"RUN_STARTED","seq":1,"timestamp":"2026-12-22T08:10:00.000Z","threadId":"t1","runId":"r1"}
                {"type":"CUSTOM","seq":2,"timestamp":"2026-12-22T08:10:00.100Z","threadId":"t1","runId":"r1","name":"rollmorph.a2ui.v1","value":{"surfaceUpdate":{"surfaceId":"s1","components":[{"id":"root","component":{"DestructiveConfirmSheet":{"autoConfirm":true}}}]}}}
                {"type":"CUSTOM","seq":3,"timestamp":"2026-12-22T08:10:00.150Z","threadId":"t1","runId":"r1","name":"rollmorph.a2ui.v1","value":{"beginRendering":{"surfaceId":"s1","root":"root","catalogId":"rollmorph.catalog.v1"}}}
                """
            case .unknownComponent:
                return """
                {"type":"RUN_STARTED","seq":1,"timestamp":"2026-12-22T08:10:00.000Z","threadId":"t1","runId":"r1"}
                {"type":"CUSTOM","seq":2,"timestamp":"2026-12-22T08:10:00.100Z","threadId":"t1","runId":"r1","name":"rollmorph.a2ui.v1","value":{"surfaceUpdate":{"surfaceId":"s1","components":[{"id":"root","component":{"ArbitraryHtmlWebView":{"html":"<script>alert(1)</script>"}}}]}}}
                {"type":"CUSTOM","seq":3,"timestamp":"2026-12-22T08:10:00.150Z","threadId":"t1","runId":"r1","name":"rollmorph.a2ui.v1","value":{"beginRendering":{"surfaceId":"s1","root":"root","catalogId":"rollmorph.catalog.v1"}}}
                """
            case .nonMonotonicSeq:
                return """
                {"type":"RUN_STARTED","seq":2,"timestamp":"2026-12-22T08:10:00.000Z","threadId":"t1","runId":"r1"}
                {"type":"RUN_FINISHED","seq":2,"timestamp":"2026-12-22T08:10:00.100Z","threadId":"t1","runId":"r1"}
                """
            case .missingRoot:
                return """
                {"type":"RUN_STARTED","seq":1,"timestamp":"2026-12-22T08:10:00.000Z","threadId":"t1","runId":"r1"}
                {"type":"CUSTOM","seq":2,"timestamp":"2026-12-22T08:10:00.100Z","threadId":"t1","runId":"r1","name":"rollmorph.a2ui.v1","value":{"surfaceUpdate":{"surfaceId":"s1","components":[{"id":"child_only","component":{"Text":{"text":"hello"}}}]}}}
                {"type":"CUSTOM","seq":3,"timestamp":"2026-12-22T08:10:00.200Z","threadId":"t1","runId":"r1","name":"rollmorph.a2ui.v1","value":{"beginRendering":{"surfaceId":"s1","root":"root","catalogId":"rollmorph.catalog.v1"}}}
                """
            }
        }
    }

    public enum ChaosPrivacyCase: String, CaseIterable, Identifiable, Sendable {
        case base64ImageSmuggling = "reject_base64_image_smuggling"
        case unredactedRawOcr = "reject_unredacted_raw_ocr_field"
        case nonOpaqueAssetToken = "reject_non_opaque_asset_token"
        case unconfirmedRedaction = "reject_unconfirmed_redaction"

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .base64ImageSmuggling: return "偷渡 Base64 原图（data:image/png）"
            case .unredactedRawOcr: return "夹带未脱敏 rawOcrText 字段"
            case .nonOpaqueAssetToken: return "暴露本地 file:// 路径"
            case .unconfirmedRedaction: return "绕过用户隐私 X 光确认"
            }
        }

        public var expectedErrorPrefix: String {
            switch self {
            case .base64ImageSmuggling: return "FORBIDDEN_IMAGE_OR_RAW_CONTENT"
            case .unredactedRawOcr: return "UNKNOWN_OR_FORBIDDEN_KEY"
            case .nonOpaqueAssetToken: return "INVALID_ASSET_TOKEN"
            case .unconfirmedRedaction: return "REDACTION_NOT_CONFIRMED"
            }
        }

        public var rawJSON: String {
            switch self {
            case .base64ImageSmuggling:
                return """
                {"batchId":"bad_01","modeHint":"compare_screenshots","userConfirmedRedaction":true,"items":[{"assetToken":"asset://bad_01/a","label":"样本A","attributes":{"preview":"data:image/png;base64,iVBORw0KGgoAAAANSUhEUg=="}},{"assetToken":"asset://bad_01/b","label":"样本B","attributes":{"price":100}}]}
                """
            case .unredactedRawOcr:
                return """
                {"batchId":"bad_02","modeHint":"compare_screenshots","userConfirmedRedaction":true,"items":[{"assetToken":"asset://bad_02/a","label":"样本A","rawOcrText":"张三 13800138000","attributes":{"price":100}},{"assetToken":"asset://bad_02/b","label":"样本B","attributes":{"price":200}}]}
                """
            case .nonOpaqueAssetToken:
                return """
                {"batchId":"bad_03","modeHint":"cull_burst_photos","userConfirmedRedaction":true,"items":[{"assetToken":"file:///var/mobile/Media/DCIM/IMG_001.HEIC","label":"样本A","attributes":{"sharpness":0.9}},{"assetToken":"asset://bad_03/b","label":"样本B","attributes":{"sharpness":0.8}}]}
                """
            case .unconfirmedRedaction:
                return """
                {"batchId":"bad_04","modeHint":"compare_screenshots","userConfirmedRedaction":false,"items":[{"assetToken":"asset://bad_04/a","label":"A","attributes":{"price":10}},{"assetToken":"asset://bad_04/b","label":"B","attributes":{"price":20}}]}
                """
            }
        }
    }

    public static let compareHotelsPayload = OutboundPrivacyPayload(
        batchId: "batch_hotels_01",
        modeHint: .compareScreenshots,
        userConfirmedRedaction: true,
        userGoal: "周末西湖短途，看重性价比和安静，预算尽量 800 以内",
        items: [
            OutboundPrivacyItem(
                assetToken: "asset://batch_hotels_01/opt_a",
                label: "湖滨云栖酒店",
                attributes: [
                    "price_cny": .number(680),
                    "distance_km": .number(0.6),
                    "rating": .number(4.8),
                    "quiet_score": .number(8.6),
                    "has_breakfast": .bool(true)
                ],
                riskNotes: ["停车位紧张"]
            ),
            OutboundPrivacyItem(
                assetToken: "asset://batch_hotels_01/opt_b",
                label: "城西设计民宿",
                attributes: [
                    "price_cny": .number(460),
                    "distance_km": .number(3.4),
                    "rating": .number(4.5),
                    "quiet_score": .number(9.2),
                    "has_breakfast": .bool(false)
                ],
                riskNotes: ["无电梯需爬 3 楼"]
            ),
            OutboundPrivacyItem(
                assetToken: "asset://batch_hotels_01/opt_c",
                label: "商圈网红轻奢店",
                attributes: [
                    "price_cny": .number(890),
                    "distance_km": .number(0.4),
                    "rating": .number(4.6),
                    "quiet_score": .number(6.1),
                    "has_breakfast": .bool(true)
                ],
                riskNotes: ["评论高频提及临街隔音差", "超 800 预算线"]
            ),
            OutboundPrivacyItem(
                assetToken: "asset://batch_hotels_01/opt_d",
                label: "南山隐逸精品店",
                attributes: [
                    "price_cny": .number(740),
                    "distance_km": .number(1.2),
                    "rating": .number(4.9),
                    "quiet_score": .number(9.5),
                    "has_breakfast": .bool(true)
                ],
                riskNotes: []
            )
        ]
    )

    public static let cullBurstPayload = OutboundPrivacyPayload(
        batchId: "batch_citywalk_02",
        modeHint: .cullBurstPhotos,
        userConfirmedRedaction: true,
        userGoal: "筛选刚才连拍的 4 张街拍，优先留最清晰、构图最好的 1–2 张，其余淘汰",
        items: [
            OutboundPrivacyItem(
                assetToken: "asset://batch_citywalk_02/shot_1",
                label: "连拍 #1 · 逆光街角",
                attributes: [
                    "sharpness": .number(0.92),
                    "composition": .number(0.88),
                    "uniqueness": .number(0.85),
                    "exposure_ok": .bool(true)
                ],
                riskNotes: []
            ),
            OutboundPrivacyItem(
                assetToken: "asset://batch_citywalk_02/shot_2",
                label: "连拍 #2 · 同机位抖动",
                attributes: [
                    "sharpness": .number(0.34),
                    "composition": .number(0.72),
                    "uniqueness": .number(0.18),
                    "exposure_ok": .bool(true)
                ],
                riskNotes: ["端侧检测到轻微手抖模糊", "与 #1 高度重复"]
            ),
            OutboundPrivacyItem(
                assetToken: "asset://batch_citywalk_02/shot_3",
                label: "连拍 #3 · 过曝抓拍",
                attributes: [
                    "sharpness": .number(0.76),
                    "composition": .number(0.61),
                    "uniqueness": .number(0.42),
                    "exposure_ok": .bool(false)
                ],
                riskNotes: ["高光过曝"]
            ),
            OutboundPrivacyItem(
                assetToken: "asset://batch_citywalk_02/shot_4",
                label: "连拍 #4 · 咖啡窗景",
                attributes: [
                    "sharpness": .number(0.86),
                    "composition": .number(0.91),
                    "uniqueness": .number(0.94),
                    "exposure_ok": .bool(true)
                ],
                riskNotes: []
            )
        ]
    )

    public static let compareHotelsSessionJSONL: String = """
    {"type":"RUN_STARTED","seq":1,"timestamp":"2026-12-22T08:00:00.000Z","threadId":"thread_hotels_01","runId":"run_001"}
    {"type":"CUSTOM","seq":2,"timestamp":"2026-12-22T08:00:00.200Z","threadId":"thread_hotels_01","runId":"run_001","name":"rollmorph.reasoning.v1","value":{"delta":"已收到 4 家脱敏酒店结构化指标（原图 0 字节外发），正在按价格、安静度、距离与评分构建端侧打分模型。"}}
    {"type":"TEXT_MESSAGE_START","seq":3,"timestamp":"2026-12-22T08:00:00.500Z","threadId":"thread_hotels_01","runId":"run_001","messageId":"msg_001","role":"assistant"}
    {"type":"TEXT_MESSAGE_CONTENT","seq":4,"timestamp":"2026-12-22T08:00:00.700Z","threadId":"thread_hotels_01","runId":"run_001","messageId":"msg_001","delta":"综合性价比和安静度，南山隐逸精品店目前排第一；商圈网红轻奢店超预算且临街隔音偏弱，建议左滑淘汰。"}
    {"type":"TEXT_MESSAGE_END","seq":5,"timestamp":"2026-12-22T08:00:00.900Z","threadId":"thread_hotels_01","runId":"run_001","messageId":"msg_001"}
    {"type":"CUSTOM","seq":6,"timestamp":"2026-12-22T08:00:01.000Z","threadId":"thread_hotels_01","runId":"run_001","name":"rollmorph.a2ui.v1","value":{"dataModelUpdate":{"surfaceId":"surf_hotels","path":"/scoring","value":{"formula":"weighted_sum","normalization":"min_max","dimensions":[{"key":"price_cny","label":"价格","direction":"lower_is_better","defaultWeight":0.35,"unit":"元"},{"key":"quiet_score","label":"安静度","direction":"higher_is_better","defaultWeight":0.3,"unit":"分"},{"key":"distance_km","label":"距景区","direction":"lower_is_better","defaultWeight":0.2,"unit":"km"},{"key":"rating","label":"口碑评分","direction":"higher_is_better","defaultWeight":0.15,"unit":"分"}],"hardFilters":[]}}}}
    {"type":"CUSTOM","seq":7,"timestamp":"2026-12-22T08:00:01.100Z","threadId":"thread_hotels_01","runId":"run_001","name":"rollmorph.a2ui.v1","value":{"dataModelUpdate":{"surfaceId":"surf_hotels","path":"/weights","value":{"price_cny":0.35,"quiet_score":0.3,"distance_km":0.2,"rating":0.15}}}}
    {"type":"CUSTOM","seq":8,"timestamp":"2026-12-22T08:00:01.200Z","threadId":"thread_hotels_01","runId":"run_001","name":"rollmorph.a2ui.v1","value":{"dataModelUpdate":{"surfaceId":"surf_hotels","path":"/items","value":[{"id":"opt_a","assetToken":"asset://batch_hotels_01/opt_a","label":"湖滨云栖酒店","eliminated":false,"attributes":{"price_cny":680,"distance_km":0.6,"rating":4.8,"quiet_score":8.6,"has_breakfast":true},"riskNotes":["停车位紧张"]},{"id":"opt_b","assetToken":"asset://batch_hotels_01/opt_b","label":"城西设计民宿","eliminated":false,"attributes":{"price_cny":460,"distance_km":3.4,"rating":4.5,"quiet_score":9.2,"has_breakfast":false},"riskNotes":["无电梯需爬 3 楼"]},{"id":"opt_c","assetToken":"asset://batch_hotels_01/opt_c","label":"商圈网红轻奢店","eliminated":false,"attributes":{"price_cny":890,"distance_km":0.4,"rating":4.6,"quiet_score":6.1,"has_breakfast":true},"riskNotes":["评论高频提及临街隔音差","超 800 预算线"]},{"id":"opt_d","assetToken":"asset://batch_hotels_01/opt_d","label":"南山隐逸精品店","eliminated":false,"attributes":{"price_cny":740,"distance_km":1.2,"rating":4.9,"quiet_score":9.5,"has_breakfast":true},"riskNotes":[]}]}}}
    {"type":"CUSTOM","seq":9,"timestamp":"2026-12-22T08:00:01.300Z","threadId":"thread_hotels_01","runId":"run_001","name":"rollmorph.a2ui.v1","value":{"surfaceUpdate":{"surfaceId":"surf_hotels","components":[{"id":"root","component":{"Stack":{"axis":"vertical","spacing":14,"children":["header_stack","weight_sliders","score_chart","ranked_list","action_bar"]}}},{"id":"header_stack","component":{"Stack":{"axis":"horizontal","spacing":10,"children":["top_metric","risk_badge"]}}},{"id":"top_metric","component":{"Metric":{"label":"当前首选","value":"/computed/topItemLabel","tone":"accent"}}},{"id":"risk_badge","component":{"Badge":{"label":"发现 1 项超预算暗坑","severity":"warning"}}},{"id":"weight_sliders","component":{"WeightSliderGroup":{"title":"拖动权重 · 端侧实时重排","weightsPath":"/weights","dimensionsPath":"/scoring/dimensions","scoringPath":"/scoring","hapticDetents":true}}},{"id":"score_chart","component":{"Chart":{"title":"综合得分对比","chartType":"bar","itemsPath":"/items","scorePath":"/computed/scores","maxItems":4}}},{"id":"ranked_list","component":{"RankedSwipeList":{"itemsPath":"/items","scoringPath":"/scoring","weightsPath":"/weights","allowSwipeEliminate":true,"riskFlagsField":"riskNotes","emptyHint":"全部已淘汰，可点击撤销恢复"}}},{"id":"action_bar","component":{"ButtonBar":{"alignment":"trailing","actions":[{"label":"复制对比结论","actionId":"confirm_action","payload":{"kind":"copy_summary"}},{"label":"继续追问","actionId":"refine_prompt"}]}}}]}}}
    {"type":"CUSTOM","seq":10,"timestamp":"2026-12-22T08:00:01.350Z","threadId":"thread_hotels_01","runId":"run_001","name":"rollmorph.a2ui.v1","value":{"beginRendering":{"surfaceId":"surf_hotels","root":"root","catalogId":"rollmorph.catalog.v1"}}}
    {"type":"RUN_FINISHED","seq":11,"timestamp":"2026-12-22T08:00:01.400Z","threadId":"thread_hotels_01","runId":"run_001"}
    """

    public static let cullBurstPhotosSessionJSONL: String = """
    {"type":"RUN_STARTED","seq":1,"timestamp":"2026-12-22T08:05:00.000Z","threadId":"thread_cull_02","runId":"run_002"}
    {"type":"TEXT_MESSAGE_START","seq":2,"timestamp":"2026-12-22T08:05:00.300Z","threadId":"thread_cull_02","runId":"run_002","messageId":"msg_002","role":"assistant"}
    {"type":"TEXT_MESSAGE_CONTENT","seq":3,"timestamp":"2026-12-22T08:05:00.500Z","threadId":"thread_cull_02","runId":"run_002","messageId":"msg_002","delta":"已按清晰度、构图与去重度排位：建议保留 #1 与 #4，将手抖重复的 #2 与过曝的 #3 左滑加入待清理列表。"}
    {"type":"TEXT_MESSAGE_END","seq":4,"timestamp":"2026-12-22T08:05:00.600Z","threadId":"thread_cull_02","runId":"run_002","messageId":"msg_002"}
    {"type":"CUSTOM","seq":5,"timestamp":"2026-12-22T08:05:00.700Z","threadId":"thread_cull_02","runId":"run_002","name":"rollmorph.a2ui.v1","value":{"dataModelUpdate":{"surfaceId":"surf_cull","path":"/scoring","value":{"formula":"weighted_sum","normalization":"min_max","dimensions":[{"key":"sharpness","label":"清晰度","direction":"higher_is_better","defaultWeight":0.5},{"key":"composition","label":"构图分","direction":"higher_is_better","defaultWeight":0.3},{"key":"uniqueness","label":"差异度","direction":"higher_is_better","defaultWeight":0.2}],"hardFilters":[]}}}}
    {"type":"CUSTOM","seq":6,"timestamp":"2026-12-22T08:05:00.750Z","threadId":"thread_cull_02","runId":"run_002","name":"rollmorph.a2ui.v1","value":{"dataModelUpdate":{"surfaceId":"surf_cull","path":"/weights","value":{"sharpness":0.5,"composition":0.3,"uniqueness":0.2}}}}
    {"type":"CUSTOM","seq":7,"timestamp":"2026-12-22T08:05:00.800Z","threadId":"thread_cull_02","runId":"run_002","name":"rollmorph.a2ui.v1","value":{"dataModelUpdate":{"surfaceId":"surf_cull","path":"/items","value":[{"id":"shot_1","assetToken":"asset://batch_citywalk_02/shot_1","label":"连拍 #1 · 逆光街角","eliminated":false,"attributes":{"sharpness":0.92,"composition":0.88,"uniqueness":0.85,"exposure_ok":true},"riskNotes":[]},{"id":"shot_2","assetToken":"asset://batch_citywalk_02/shot_2","label":"连拍 #2 · 同机位抖动","eliminated":false,"attributes":{"sharpness":0.34,"composition":0.72,"uniqueness":0.18,"exposure_ok":true},"riskNotes":["端侧检测到轻微手抖模糊","与 #1 高度重复"]},{"id":"shot_3","assetToken":"asset://batch_citywalk_02/shot_3","label":"连拍 #3 · 过曝抓拍","eliminated":false,"attributes":{"sharpness":0.76,"composition":0.61,"uniqueness":0.42,"exposure_ok":false},"riskNotes":["高光过曝"]},{"id":"shot_4","assetToken":"asset://batch_citywalk_02/shot_4","label":"连拍 #4 · 咖啡窗景","eliminated":false,"attributes":{"sharpness":0.86,"composition":0.91,"uniqueness":0.94,"exposure_ok":true},"riskNotes":[]}]}}}
    {"type":"CUSTOM","seq":8,"timestamp":"2026-12-22T08:05:00.850Z","threadId":"thread_cull_02","runId":"run_002","name":"rollmorph.a2ui.v1","value":{"dataModelUpdate":{"surfaceId":"surf_cull","path":"/selection","value":{"eliminatedIds":["shot_2","shot_3"]}}}}
    {"type":"CUSTOM","seq":9,"timestamp":"2026-12-22T08:05:00.900Z","threadId":"thread_cull_02","runId":"run_002","name":"rollmorph.a2ui.v1","value":{"surfaceUpdate":{"surfaceId":"surf_cull","components":[{"id":"root","component":{"Stack":{"axis":"vertical","spacing":14,"children":["summary_text","photo_grid","weight_sliders","ranked_list"]}}},{"id":"summary_text","component":{"Text":{"text":"原图全部留在本地相册，仅基于端侧评分重排；左滑淘汰后点击宿主确认条移入「最近删除」。","tone":"secondary"}}},{"id":"photo_grid","component":{"LocalAssetGrid":{"itemsPath":"/items","selectionPath":"/selection","columns":2,"showQualityBadge":true}}},{"id":"weight_sliders","component":{"WeightSliderGroup":{"title":"调整选片偏好","weightsPath":"/weights","dimensionsPath":"/scoring/dimensions","scoringPath":"/scoring","hapticDetents":true}}},{"id":"ranked_list","component":{"RankedSwipeList":{"itemsPath":"/items","scoringPath":"/scoring","weightsPath":"/weights","allowSwipeEliminate":true,"riskFlagsField":"riskNotes"}}}]}}}
    {"type":"CUSTOM","seq":10,"timestamp":"2026-12-22T08:05:00.950Z","threadId":"thread_cull_02","runId":"run_002","name":"rollmorph.a2ui.v1","value":{"beginRendering":{"surfaceId":"surf_cull","root":"root","catalogId":"rollmorph.catalog.v1"}}}
    {"type":"RUN_FINISHED","seq":11,"timestamp":"2026-12-22T08:05:01.000Z","threadId":"thread_cull_02","runId":"run_002"}
    """
}
