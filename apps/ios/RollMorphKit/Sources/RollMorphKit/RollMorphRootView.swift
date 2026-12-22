import SwiftUI
import PhotosUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public enum RollMorphTab: String, CaseIterable, Identifiable, Sendable {
    case compareHotels = "比价决策台"
    case cullBurst = "连拍选片"
    case privacyXRay = "隐私 X 光"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .compareHotels: return "slider.horizontal.below.rectangle"
        case .cullBurst: return "photo.stack"
        case .privacyXRay: return "viewfinder.rectangular"
        }
    }
}

public enum TransportSourceMode: String, CaseIterable, Identifiable, Sendable {
    case offlineReplay = "零 Key 离线回放"
    case liveServer = "连接本地服务端"

    public var id: String { rawValue }
}

/// RollMorph 原生主界面：
/// - 顶部常驻 Host Chrome `PrivacyShieldHUD`（原图 0 Bytes + 外发包检视）
/// - 一键切换双黄金场景 + 隐私 X 光透视 + 前台 PhotosPicker（零全库相册权限）
/// - 内置混沌畸形包与隐私偷渡自测开关，直观验证三层隔离与 `FallbackErrorCard` 降级
public struct RollMorphRootView: View {
    @State private var store = A2UISurfaceStore()
    @State private var assetStore = LocalAssetStore()

    @State private var selectedTab: RollMorphTab = .compareHotels
    @State private var transportMode: TransportSourceMode = .offlineReplay
    @State private var serverURLText: String = "http://127.0.0.1:8787"

    @State private var showChaosDrawer: Bool = false
    @State private var chaosPrivacyResultText: String?
    @State private var pickedPhotoItems: [PhotosPickerItem] = []
    @State private var importedNotice: String?

    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Host Chrome #1：常驻顶部隐私盾牌
                    PrivacyShieldHUD(
                        audit: store.privacyAudit,
                        localRescoreCount: store.localRescoreCount,
                        networkRequestCount: store.networkRequestCount
                    )

                    // 模式切换器
                    Picker("场景", selection: $selectedTab) {
                        ForEach(RollMorphTab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)

                    // 前台 PhotosPicker（零全库相册权限）+ 传输模式切换条
                    controlStrip

                    if let importedNotice {
                        bannerView(text: importedNotice, tint: .blue) {
                            self.importedNotice = nil
                        }
                    }

                    if let actionBanner = store.lastActionBanner {
                        bannerView(text: actionBanner, tint: .green) {
                            store.lastActionBanner = nil
                        }
                    }

                    // 主内容区
                    if selectedTab == .privacyXRay {
                        PrivacyXRaySliderView { payload in
                            launchFromXRay(payload: payload)
                        }
                    } else {
                        // Host Chrome #2：可折叠思考流与结论
                        ReasoningDrawer(
                            reasoningText: store.reasoningText,
                            assistantMessage: store.assistantMessage
                        )

                        // Host Chrome #3：默认关闭、手动触发语音摘要条
                        SpeechSummaryBar(summaryText: store.buildDecisionSummaryText())

                        // A2UI 1.0 渲染引擎（仅渲染白名单 6 原语 + 3 领域积木，异常自动降级 Host Chrome #5 FallbackErrorCard）
                        A2UIRendererView(
                            store: store,
                            assetStore: assetStore,
                            onAction: handleA2UIAction,
                            onResetFallback: {
                                loadCurrentScenario()
                            }
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(platformBackgroundColor)
            .navigationTitle("RollMorph")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    Button {
                        showChaosDrawer = true
                    } label: {
                        Label("混沌自测", systemImage: "ladybug.fill")
                            .font(.subheadline.weight(.medium))
                    }
                }
            }
            // Host Chrome #4：宿主独立危险操作确认弹窗（模型永远无法伪造或绕过）
            .sheet(isPresented: Binding(
                get: { store.isDestructiveConfirmPresented },
                set: { store.isDestructiveConfirmPresented = $0 }
            )) {
                DestructiveConfirmSheet(
                    items: store.pendingDestructiveItems,
                    assetStore: assetStore,
                    onConfirm: {
                        store.confirmHostDestructiveDeletion()
                    },
                    onCancel: {
                        store.isDestructiveConfirmPresented = false
                    }
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showChaosDrawer) {
                chaosSelfTestSheet
            }
            .onAppear {
                if store.lifecycle == .idle {
                    loadCurrentScenario()
                }
            }
            .onChange(of: selectedTab) { _, newTab in
                if newTab != .privacyXRay {
                    loadCurrentScenario()
                }
            }
            .onChange(of: transportMode) { _, _ in
                if selectedTab != .privacyXRay {
                    loadCurrentScenario()
                }
            }
            .onChange(of: pickedPhotoItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                Task {
                    await importPickedPhotos(newItems)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .rollMorphOpenModeRequested)) { note in
                guard let raw = note.userInfo?["mode"] as? String,
                      let launchMode = RollMorphLaunchMode(rawValue: raw) else {
                    return
                }
                switch launchMode {
                case .compareHotels: selectedTab = .compareHotels
                case .cullBurstPhotos: selectedTab = .cullBurst
                case .privacyXRay: selectedTab = .privacyXRay
                }
            }
        }
    }

    // MARK: - 顶部控制条（离线回放 / 本地服务端 / 前台 PhotosPicker）

    private var controlStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if selectedTab != .privacyXRay {
                    Menu {
                        ForEach(TransportSourceMode.allCases) { mode in
                            Button {
                                transportMode = mode
                            } label: {
                                if transportMode == mode {
                                    Label(mode.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(mode.rawValue)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: transportMode == .offlineReplay ? "bolt.fill" : "network")
                                .font(.caption)
                            Text(transportMode.rawValue)
                                .font(.caption.weight(.semibold))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.teal.opacity(0.14), in: Capsule())
                        .foregroundStyle(.teal)
                    }

                    Button {
                        loadCurrentScenario()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                            .padding(7)
                            .background(Color.secondary.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("重新回放当前场景")
                }

                Spacer(minLength: 4)

                // 前台 PhotosPicker：仅让用户显式挑选 2–6 张图，零全库相册权限起步
                PhotosPicker(
                    selection: $pickedPhotoItems,
                    maxSelectionCount: 6,
                    matching: .images
                ) {
                    HStack(spacing: 5) {
                        Image(systemName: "photo.badge.plus")
                            .font(.caption)
                        Text("选图（免全库权限）")
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.secondary.opacity(0.14), in: Capsule())
                    .foregroundStyle(.primary)
                }
            }

            if selectedTab != .privacyXRay && transportMode == .liveServer {
                HStack(spacing: 8) {
                    TextField("服务端地址", text: $serverURLText)
                        .font(.caption.monospaced())
                        .textFieldStyle(.roundedBorder)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        #endif

                    Button("拉流") {
                        loadCurrentScenario()
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                }
            }
        }
    }

    // MARK: - 混沌安全自测抽屉

    private var chaosSelfTestSheet: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(BuiltInFixtures.ChaosStreamCase.allCases) { item in
                        Button {
                            selectedTab = .compareHotels
                            store.runChaosStreamCase(item)
                            showChaosDrawer = false
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("预期安全降级：\(item.expectedErrorPrefix)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.orange)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    Text("A2UI 流式畸形与越权注入（验证 FallbackErrorCard 绝不闪退）")
                }

                Section {
                    ForEach(BuiltInFixtures.ChaosPrivacyCase.allCases) { item in
                        Button {
                            let data = Data(item.rawJSON.utf8)
                            let violations = PrivacyFirewall.validate(rawJSONData: data)
                            let codes = violations.map(\.code).joined(separator: ", ")
                            chaosPrivacyResultText = "已拦截「\(item.title)」\n错误码：\(codes)"
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("预期防火墙拦截：\(item.expectedErrorPrefix)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.red)
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    if let chaosPrivacyResultText {
                        Text(chaosPrivacyResultText)
                            .font(.caption.monospaced())
                            .foregroundStyle(.green)
                            .padding(.vertical, 4)
                    }
                } header: {
                    Text("隐私偷渡反例自测（验证 PrivacyFirewall 0 原图出网）")
                }
            }
            .navigationTitle("混沌安全自测")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { showChaosDrawer = false }
                }
            }
        }
    }

    // MARK: - 场景调度与交互

    private func loadCurrentScenario() {
        let scenario: BuiltInFixtures.GoldenScenario =
            selectedTab == .cullBurst ? .cullBurstPhotos : .compareHotels

        switch transportMode {
        case .offlineReplay:
            store.replayGoldenScenario(scenario, frameDelayNanoseconds: 70_000_000)
        case .liveServer:
            if let url = URL(string: serverURLText.trimmingCharacters(in: .whitespacesAndNewlines)) {
                store.startRemoteRun(baseURL: url, payload: scenario.outboundPayload)
            } else {
                store.replayGoldenScenario(scenario)
            }
        }
    }

    private func launchFromXRay(payload: OutboundPrivacyPayload) {
        do {
            let (_, audit) = try PrivacyFirewall.prepareAuthorizedOutboundData(
                payload: payload,
                modeDescription: "隐私 X 光确认后生成"
            )
            store.privacyAudit = audit
            selectedTab = .compareHotels
            if transportMode == .liveServer, let url = URL(string: serverURLText) {
                store.startRemoteRun(baseURL: url, payload: payload)
            } else {
                store.replayGoldenScenario(.compareHotels)
            }
        } catch {
            store.lastActionBanner = "防火墙已拦截：\(error.localizedDescription)"
        }
    }

    private func handleA2UIAction(actionId: String, payload: [String: JSONValue]) {
        if actionId == "confirm_action", payload["kind"]?.stringValue == "copy_summary" {
            let summary = store.buildDecisionSummaryText()
            copyToClipboard(summary)
            store.lastActionBanner = "已复制对比结论到本地剪贴板（不含原图）"
            return
        }
        if actionId == "refine_prompt" {
            // 端侧快速演示：启用 800 元硬过滤规则
            let currentFilters = store.scoringExpression()?.hardFilters ?? []
            if currentFilters.isEmpty {
                store.setHardFilters([HardFilter(key: "price_cny", op: .lte, value: .number(800))])
                store.lastActionBanner = "已本地叠加硬过滤：预算 ≤ 800 元（超预算项自动置底）"
            } else {
                store.setHardFilters([])
                store.lastActionBanner = "已清除预算硬过滤，恢复全部候选项"
            }
            return
        }
        store.lastActionBanner = "已处理用户操作：\(actionId)"
    }

    private func importPickedPhotos(_ items: [PhotosPickerItem]) async {
        assetStore.clearUserPickedImages()
        var importedCount = 0
        for (index, item) in items.enumerated() {
            if let data = try? await item.loadTransferable(type: Data.self) {
                _ = assetStore.registerUserPickedImage(
                    data: data,
                    batchId: "local_pick",
                    index: index + 1,
                    label: "本地选图 #\(index + 1)"
                )
                importedCount += 1
            }
        }
        pickedPhotoItems = []
        if importedCount > 0 {
            importedNotice = "已通过前台 PhotosPicker 载入 \(importedCount) 张本地图（未申请全库相册权限，0 字节出网）"
        }
    }

    private func copyToClipboard(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    private var platformBackgroundColor: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    private func bannerView(text: String, tint: Color, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(tint)
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
            Spacer()
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
