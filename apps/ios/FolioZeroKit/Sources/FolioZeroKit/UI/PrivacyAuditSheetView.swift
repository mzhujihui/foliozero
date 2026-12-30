import SwiftUI

/// Single-source-of-truth pillar badge shown in the primary 0 B privacy hero card.
/// Keeps every consumer-facing promise scannable (4-6 char headline + 4-8 char micro-note).
public struct FolioPrivacyPillar: Identifiable, Equatable, Sendable {
    public let id: String
    public let iconName: String
    public let title: String
    public let caption: String

    public init(id: String, iconName: String, title: String, caption: String) {
        self.id = id
        self.iconName = iconName
        self.title = title
        self.caption = caption
    }
}

/// Pure-Swift presentation model for `PrivacyAuditSheetView`'s 0 B hero seal.
/// Guarantees zero jargon, zero scary mismatched permission labels, and zero remote-server confusion in offline mode.
public struct FolioPrivacySealPresentation: Equatable, Sendable {
    public enum SignalTone: Equatable, Sendable {
        case verifiedOffline
        case pendingRemote
        case blocked
    }

    public let heroCounter: String
    public let heroHeadline: String
    public let signalLabel: String
    public let signalIcon: String
    public let signalTone: SignalTone
    public let liveStatusNote: String?
    public let footerModeLabel: String
    public let showsRemoteDisclosureInDetails: Bool
    public let networkBoundarySummary: String
    public let pillars: [FolioPrivacyPillar]

    public static func makePillars(hasRemoteTransmissionActivity: Bool) -> [FolioPrivacyPillar] {
        [
            FolioPrivacyPillar(
                id: "zero_raw_upload",
                iconName: "wifi.slash",
                title: "原图零上传",
                caption: hasRemoteTransmissionActivity ? "仅发脱敏摘要" : "断网也能做"
            ),
            FolioPrivacyPillar(
                id: "zero_account",
                iconName: "person.slash",
                title: "零账号",
                caption: "免登录即用"
            ),
            FolioPrivacyPillar(
                id: "untouched_originals",
                iconName: "photo.badge.checkmark",
                title: "不改原片",
                caption: "工作图不备份"
            ),
        ]
    }

    /// Resolves the privacy seal strictly from a real `PrivacyAuditReport` and live `OutboundTransmissionState`.
    /// Distinguishes genuine content/PII violations from local frame-count bounds (0 empty home or > 60 local-only cap),
    /// and keeps hero badges, live status, and footer 100% honest when remote summaries are pending, sent, or timed out.
    public static func resolve(
        report: PrivacyAuditReport,
        outboundState: OutboundTransmissionState,
        hasPendingRemotePrompt: Bool,
        isRemoteServerConfigured: Bool,
        eligibleFrameCount: Int,
        totalFrameCount: Int,
        sessionTransmissionHistory: SessionRemoteTransmissionRecord? = nil
    ) -> FolioPrivacySealPresentation {
        let hasActiveRemoteActivity: Bool = {
            if sessionTransmissionHistory != nil { return true }
            switch outboundState {
            case .sending, .unconfirmedTimeout, .serverConfirmed:
                return true
            case .localPreflight, .blocked, .healthCheckUnreachable:
                return false
            }
        }()
        let pillars = makePillars(hasRemoteTransmissionActivity: hasActiveRemoteActivity)

        if report.hasContentPrivacyViolation {
            return FolioPrivacySealPresentation(
                heroCounter: "0 B",
                heroHeadline: "原图不出手机",
                signalLabel: "已拦截不合规内容",
                signalIcon: "exclamationmark.shield.fill",
                signalTone: .blocked,
                liveStatusNote: "检测到敏感字段，已自动中止发送",
                footerModeLabel: "已拦截发送 · 原图 0 B",
                showsRemoteDisclosureInDetails: isRemoteServerConfigured || hasPendingRemotePrompt || hasActiveRemoteActivity,
                networkBoundarySummary: "安全防火墙检测到敏感或非法字段，已阻止本次外发；所有照片原图均留在手机本地，0 字节出站。",
                pillars: pillars
            )
        }

        switch outboundState {
        case .blocked(let reasons):
            return FolioPrivacySealPresentation(
                heroCounter: "0 B",
                heroHeadline: "原图不出手机",
                signalLabel: "已拦截不合规内容",
                signalIcon: "xmark.shield.fill",
                signalTone: .blocked,
                liveStatusNote: reasons.first ?? "未通过安全检查，已中止发送",
                footerModeLabel: "已拦截发送 · 原图 0 B",
                showsRemoteDisclosureInDetails: isRemoteServerConfigured || hasPendingRemotePrompt || hasActiveRemoteActivity,
                networkBoundarySummary: "安全检查未通过，已自动拦截本次外发请求；原图字节始终 0 出站。",
                pillars: pillars
            )
        case .healthCheckUnreachable(let host, _):
            if let history = sessionTransmissionHistory {
                let histBytes: String = {
                    guard let b = history.sentBytes else { return "" }
                    return b < 1024 ? "（\(b) B）" : String(format: "（%.1f KB）", Double(b) / 1024.0)
                }()
                let signal = history.confirmedDelivery
                    ? "本会话曾发脱敏摘要 · 原图 0 B 离机"
                    : "本会话曾尝试外发 · 原图 0 B 离机"
                return FolioPrivacySealPresentation(
                    heroCounter: "0 B",
                    heroHeadline: "原图不出手机",
                    signalLabel: signal,
                    signalIcon: "checkmark.shield.fill",
                    signalTone: history.confirmedDelivery ? .verifiedOffline : .pendingRemote,
                    liveStatusNote: "本次探活未连通 \(host)，未发送新摘要；此前曾发过脱敏摘要\(histBytes)",
                    footerModeLabel: history.confirmedDelivery ? "曾发脱敏摘要 · 原图 0 B" : "曾尝试外发 · 原图 0 B",
                    showsRemoteDisclosureInDetails: true,
                    networkBoundarySummary: "本次连接检测未连通 \(host)，未发出新摘要；本会话此前曾向 \(history.host) 发起过不含原图的脱敏摘要请求，照片原图始终 0 字节离机。",
                    pillars: pillars
                )
            }
            return FolioPrivacySealPresentation(
                heroCounter: "0 B",
                heroHeadline: "原图不出手机",
                signalLabel: "纯离线暗房 · 断网可用",
                signalIcon: "checkmark.shield.fill",
                signalTone: .verifiedOffline,
                liveStatusNote: "未连通 \(host)，尚未发送任何摘要",
                footerModeLabel: "纯离线暗房",
                showsRemoteDisclosureInDetails: true,
                networkBoundarySummary: "仅执行了服务连通性检测且未连通 \(host)，未发送任何照片摘要；当前继续在手机本机离线运行，原图字节零出站。",
                pillars: pillars
            )
        case .sending(let host):
            return FolioPrivacySealPresentation(
                heroCounter: "0 B",
                heroHeadline: "原图不出手机",
                signalLabel: "发送脱敏摘要 · 原图 0 B 离机",
                signalIcon: "arrow.up.circle",
                signalTone: .pendingRemote,
                liveStatusNote: "正在向 \(host) 发送不含原图的文字摘要",
                footerModeLabel: "发送脱敏摘要 · 原图 0 B",
                showsRemoteDisclosureInDetails: true,
                networkBoundarySummary: "正在向已配置的外部排版服务发送不含原图的文字摘要；照片原图与像素始终 0 字节离机。",
                pillars: pillars
            )
        case .unconfirmedTimeout(let host, _):
            return FolioPrivacySealPresentation(
                heroCounter: "0 B",
                heroHeadline: "原图不出手机",
                signalLabel: "请求未确认 · 原图 0 B 离机",
                signalIcon: "clock.badge.exclamationmark",
                signalTone: .pendingRemote,
                liveStatusNote: "\(host) · 未收到响应，无法确认送达",
                footerModeLabel: "请求未确认 · 原图 0 B",
                showsRemoteDisclosureInDetails: true,
                networkBoundarySummary: "最近一次发往 \(host) 的脱敏文字摘要未收到响应，无法确认服务端是否已收到；原图字节始终 0 出站。",
                pillars: pillars
            )
        case .serverConfirmed(let host, let sentBytes, let count, _):
            let kb = sentBytes < 1024 ? "\(sentBytes) B" : String(format: "%.1f KB", Double(sentBytes) / 1024.0)
            return FolioPrivacySealPresentation(
                heroCounter: "0 B",
                heroHeadline: "原图不出手机",
                signalLabel: "已发脱敏摘要 · 原图 0 B 离机",
                signalIcon: "checkmark.shield.fill",
                signalTone: .verifiedOffline,
                liveStatusNote: "\(host) · 已发 \(count) 条脱敏摘要（\(kb)）",
                footerModeLabel: "已发脱敏摘要 · 原图 0 B",
                showsRemoteDisclosureInDetails: true,
                networkBoundarySummary: "本次会话仅向 \(host) 发送过不含原图的脱敏文字摘要（\(kb)）；所有原图像素始终留在手机本地，0 字节离机。",
                pillars: pillars
            )
        case .localPreflight:
            if hasPendingRemotePrompt {
                let overCap = eligibleFrameCount > 60
                let hasHistory = sessionTransmissionHistory != nil
                let fallbackFooter: String = {
                    if let history = sessionTransmissionHistory {
                        return history.confirmedDelivery ? "曾发脱敏摘要 · 原图 0 B" : "曾尝试外发 · 原图 0 B"
                    }
                    return overCap ? "纯离线暗房" : "待确认发送 · 原图 0 B"
                }()
                return FolioPrivacySealPresentation(
                    heroCounter: "0 B",
                    heroHeadline: "原图不出手机",
                    signalLabel: overCap ? "仅本机排版 · 原图 0 B 离机" : "待确认 · 尚未发送",
                    signalIcon: "checkmark.shield",
                    signalTone: overCap && !hasHistory ? .verifiedOffline : .pendingRemote,
                    liveStatusNote: overCap ? "当前 \(eligibleFrameCount) 张，超出远端 60 张上限，仅在本机离线排版" : nil,
                    footerModeLabel: fallbackFooter,
                    showsRemoteDisclosureInDetails: true,
                    networkBoundarySummary: "排版、调色与导出均在手机离线完成；仅当你点击确认后，才会发送不含原图的文字摘要。",
                    pillars: pillars
                )
            }

            if let history = sessionTransmissionHistory {
                let sizeLabel: String = {
                    guard let b = history.sentBytes else { return "" }
                    return b < 1024 ? "（\(b) B）" : String(format: "（%.1f KB）", Double(b) / 1024.0)
                }()
                if history.confirmedDelivery {
                    return FolioPrivacySealPresentation(
                        heroCounter: "0 B",
                        heroHeadline: "原图不出手机",
                        signalLabel: "本会话曾发脱敏摘要 · 原图 0 B 离机",
                        signalIcon: "checkmark.shield.fill",
                        signalTone: .verifiedOffline,
                        liveStatusNote: "曾向 \(history.host) 发送脱敏摘要\(sizeLabel)，当前仅本机编辑",
                        footerModeLabel: "曾发脱敏摘要 · 原图 0 B",
                        showsRemoteDisclosureInDetails: true,
                        networkBoundarySummary: "本会话此前向 \(history.host) 发送过不含原图的脱敏文字摘要\(sizeLabel)；后续本地调色与排版均未重新联网，照片原图始终 0 字节离机。",
                        pillars: pillars
                    )
                }
                return FolioPrivacySealPresentation(
                    heroCounter: "0 B",
                    heroHeadline: "原图不出手机",
                    signalLabel: "本会话曾尝试外发 · 原图 0 B 离机",
                    signalIcon: "clock.badge.exclamationmark",
                    signalTone: .pendingRemote,
                    liveStatusNote: "曾向 \(history.host) 发起摘要请求未确认送达，当前仅本机编辑",
                    footerModeLabel: "曾尝试外发 · 原图 0 B",
                    showsRemoteDisclosureInDetails: true,
                    networkBoundarySummary: "本会话此前向 \(history.host) 发起过不含原图的脱敏摘要请求但未收到响应；后续本地操作均未联网，照片原图始终 0 字节离机。",
                    pillars: pillars
                )
            }

            let overCapCount = max(eligibleFrameCount, totalFrameCount)
            let statusNote: String? = (eligibleFrameCount > 60 || totalFrameCount > 60)
                ? "当前 \(overCapCount) 张 · 仅在本机离线排版"
                : nil
            let detailSummary = isRemoteServerConfigured
                ? "当前尚未发起任何外发请求；仅当你主动发起外部重排并逐次确认时，才会发送不含原图的文字摘要。"
                : "当前处于纯离线模式，未连接任何外部服务器；选片、调色、成片与翻书短片均在手机本地完成，原图字节零出站。"

            return FolioPrivacySealPresentation(
                heroCounter: "0 B",
                heroHeadline: "原图不出手机",
                signalLabel: "纯离线暗房 · 断网可用",
                signalIcon: "checkmark.shield.fill",
                signalTone: .verifiedOffline,
                liveStatusNote: statusNote,
                footerModeLabel: "纯离线暗房",
                showsRemoteDisclosureInDetails: isRemoteServerConfigured,
                networkBoundarySummary: detailSummary,
                pillars: pillars
            )
        }
    }
}

#if canImport(UIKit)
import UIKit

/// Host Chrome: Visual Zero-Pixel Privacy Booth, Honest Preflight/Transmission Audit,
/// Local Cull Basket, and Isolated 5-Case Chaos Self-Tests.
/// Never exposed to the A2UI model catalog.
public struct PrivacyAuditSheetView: View {
    public enum Tab: String, CaseIterable, Identifiable {
        case summary = "本机隐私"
        case cullBasket = "暂未选中"

        public var id: String { rawValue }
    }

    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let pendingRemotePrompt: String?
    public let onApproveRemoteSend: ((String) -> Void)?
    public let onUseLocalRelayoutOnly: ((String) -> Void)?
    public let onTriggerExport: () -> Void
    public let onTestServerConnection: (String) async -> Bool
    public let recommendationController: PhotoLibraryRecommendationController?
    public let onRequestEnableRecommendation: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    @State private var activeTab: Tab
    @State private var showTechnicalDetailsDrawer: Bool = false
    @State private var showCulledDescriptions: Bool = false
    #if DEBUG
    @State private var showAllSerializedFields: Bool = false
    #endif
    @State private var showEligibleCullManager: Bool = false
    @State private var showDeveloperOptions: Bool = false
    @State private var devVersionTapCount: Int = 0
    @State private var isLanDebugUnlockedInRelease: Bool = false
    @State private var expandedTagFrames: Set<String> = []
    @State private var serverDraftURL: String = ""
    @State private var serverProbeMessage: String?
    @State private var isProbingServer: Bool = false
    @FocusState private var isServerURLFieldFocused: Bool
    @State private var recommendationActionBanner: String?

    // Isolated 5-case chaos self-test state
    @State private var isRunningChaos: Bool = false
    @State private var chaosPulseProgress: CGFloat = 0
    @State private var chaosShieldFlash: Bool = false
    @State private var chaosResults: [ChaosSelfTestItemResult] = []
    @State private var showChaosDetails: Bool = false

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        initialTab: Tab = .summary,
        pendingRemotePrompt: String? = nil,
        onApproveRemoteSend: ((String) -> Void)? = nil,
        onUseLocalRelayoutOnly: ((String) -> Void)? = nil,
        onTriggerExport: @escaping () -> Void,
        onTestServerConnection: @escaping (String) async -> Bool,
        recommendationController: PhotoLibraryRecommendationController? = nil,
        onRequestEnableRecommendation: (() -> Void)? = nil
    ) {
        self.store = store
        self.palette = palette
        self.pendingRemotePrompt = pendingRemotePrompt
        self.onApproveRemoteSend = onApproveRemoteSend
        self.onUseLocalRelayoutOnly = onUseLocalRelayoutOnly
        self.onTriggerExport = onTriggerExport
        self.onTestServerConnection = onTestServerConnection
        self.recommendationController = recommendationController
        self.onRequestEnableRecommendation = onRequestEnableRecommendation
        _activeTab = State(initialValue: initialTab)
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var isRemoteServerConfigured: Bool {
        !FolioSnapshot.isLoopbackServerURL(store.snapshot.serverBaseURL) && store.serverConnected
    }

    private var preflightPayload: OutboundPrivacyPayload {
        store.buildOutboundPrivacyPayload(
            editorialGoal: pendingRemotePrompt,
            confirmedOverride: false
        )
    }

    private var preflightInspection: (data: Data?, report: PrivacyAuditReport) {
        PrivacyFirewall.encodeAndInspectOutboundPayload(preflightPayload)
    }

    public var body: some View {
        VStack(spacing: 0) {
            FolioSheetHeader(
                title: "隐私与安心",
                palette: palette,
                onDismiss: { dismiss() }
            )

            ScrollViewReader { scrollProxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        if activeTab == .cullBasket {
                            segmentedBar
                            cullBasketContent
                        } else {
                            summaryContent
                        }
                    }
                    .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                    .padding(.top, 10)
                    .padding(.bottom, isServerURLFieldFocused ? 40 : 32)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: isServerURLFieldFocused) { _, focused in
                    guard focused else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                        withAnimation(reduceMotion ? .none : .easeOut(duration: 0.22)) {
                            scrollProxy.scrollTo("privacy_server_section_bottom", anchor: .bottom)
                        }
                    }
                }
            }
        }
        .background(palette.canvas.ignoresSafeArea())
        .accessibilityIdentifier("privacy_audit_sheet")
        .onAppear {
            serverDraftURL = store.snapshot.serverBaseURL
            let configuredURL = store.snapshot.serverBaseURL
            let usesLoopback = FolioSnapshot.isLoopbackServerURL(configuredURL)
            if pendingRemotePrompt != nil {
                showTechnicalDetailsDrawer = true
                if !store.serverConnected || usesLoopback {
                    showDeveloperOptions = true
                }
            }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--folio-privacy-expand=1") {
                showTechnicalDetailsDrawer = true
            }
            if !usesLoopback && !store.serverConnected && !isProbingServer {
                Task {
                    isProbingServer = true
                    let ok = await onTestServerConnection(configuredURL)
                    store.setServerConnected(ok)
                    isProbingServer = false
                    if !ok {
                        serverProbeMessage = "未连通 \(store.normalizedServerHost)，将继续离线运行"
                    }
                }
            }
            #endif
        }
    }

    // MARK: - Segmented Switcher (本机隐私 / 暂未选中 N)

    private var segmentedBar: some View {
        let culledCount = store.snapshot.culledFrames.count
        return HStack(spacing: 6) {
            segmentButton(title: "本机隐私", tab: .summary)
            segmentButton(title: culledCount > 0 ? "暂未选中 \(culledCount)" : "暂未选中", tab: .cullBasket)
        }
        .padding(4)
        .background(palette.ghostButtonBg)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func segmentButton(title: String, tab: Tab) -> some View {
        let isSelected = activeTab == tab
        return Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.18)) {
                activeTab = tab
            }
        } label: {
            Text(title)
                .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? palette.primaryText : palette.secondaryText)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(isSelected ? palette.surface : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 1: Privacy Seal Page (0 B Hero Card + Separate Photo Scan Control + Folded Technical Details)

    private var summaryContent: some View {
        let inspection = preflightInspection
        let report = inspection.report
        let hasPendingRequest = pendingRemotePrompt != nil
        let seal = FolioPrivacySealPresentation.resolve(
            report: report,
            outboundState: store.outboundState,
            hasPendingRemotePrompt: hasPendingRequest,
            isRemoteServerConfigured: isRemoteServerConfigured,
            eligibleFrameCount: store.snapshot.eligibleFrames.count,
            totalFrameCount: store.snapshot.frames.count,
            sessionTransmissionHistory: store.sessionRemoteTransmissionHistory
        )

        return VStack(alignment: .leading, spacing: 14) {
            // 1. Primary Hero Card: Monumental "0 B · 原图不出手机" Darkroom Copper Seal
            zeroBytesHeroStage(seal: seal)

            // 2. Pending remote approval card (only shown when explicitly requesting remote relayout)
            if let prompt = pendingRemotePrompt {
                pendingRemoteApprovalCard(prompt: prompt, report: report)
            }

            // 3. Dedicated compact Photo Library Scan control card (decoupled from privacy manifesto)
            if let recController = recommendationController {
                photoLibraryRecommendationPrivacyCard(controller: recController)
            }

            // 4. Single-line collapsible technical basis & current-set audit drawer (folded by default)
            technicalDetailsAccordion(
                seal: seal,
                report: report,
                encodedData: inspection.data
            )

            #if DEBUG
            developerDebugAccordion
            #endif

            // Quiet footer version caption — tap 5 times in Release builds to unlock developer LAN debugging.
            HStack {
                Spacer()
                Text(appVersionFooterLabel(modeLabel: seal.footerModeLabel))
                    .font(FolioType.mono)
                    .foregroundStyle(palette.secondaryText.opacity(0.68))
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        #if !DEBUG
                        guard !isLanDebugUnlockedInRelease else { return }
                        devVersionTapCount += 1
                        if devVersionTapCount >= 5 {
                            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : FolioMotion.snap) {
                                isLanDebugUnlockedInRelease = true
                                showDeveloperOptions = true
                            }
                        }
                        #endif
                    }
                Spacer()
            }
        }
    }

    private var shouldExposeLanServerTools: Bool {
        #if DEBUG
        return true
        #else
        return isLanDebugUnlockedInRelease
        #endif
    }

    private func appVersionFooterLabel(modeLabel: String) -> String {
        let shortVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let buildVersion = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "零印 v\(shortVersion) (\(buildVersion)) · \(modeLabel)"
    }

    // MARK: - 0 B Darkroom Copper Seal Hero Card (Zero Dense Paragraphs, Visual-First)

    private func zeroBytesHeroStage(seal: FolioPrivacySealPresentation) -> some View {
        let signalColors = resolveSignalColors(for: seal.signalTone)

        return VStack(alignment: .leading, spacing: 18) {
            // Top signal row: single crisp status signal pill (dynamic-type safe height)
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(signalColors.dot)
                        .frame(width: 7, height: 7)
                    Text(seal.signalLabel)
                        .font(FolioType.monoSemibold)
                        .tracking(0.4)
                        .foregroundStyle(signalColors.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(signalColors.fill)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(signalColors.stroke, lineWidth: hairline)
                )

                Spacer(minLength: 6)

                Image(systemName: seal.signalIcon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.copperAccent)
            }

            // Monumental 0 B copper numeral + Songti anchor headline
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("0")
                        .font(FolioType.heroSealMono)
                        .monospacedDigit()
                        .foregroundStyle(palette.copperAccent)
                    Text("B")
                        .font(FolioType.displayMono)
                        .foregroundStyle(palette.copperAccent.opacity(0.88))
                }
                .lineLimit(1)

                Text(seal.heroHeadline)
                    .font(FolioType.editorialTitle)
                    .foregroundStyle(palette.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                if let note = seal.liveStatusNote, !note.isEmpty {
                    Text(note)
                        .font(FolioType.label)
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel({
                var parts = [seal.heroCounter, seal.heroHeadline, seal.signalLabel]
                if let note = seal.liveStatusNote, !note.isEmpty {
                    parts.append(note)
                }
                return parts.joined(separator: "，")
            }())

            // 3 high-breathing-room core promise tiles (Icon + 3-4 char title + 5-6 char note)
            HStack(spacing: 8) {
                ForEach(seal.pillars) { pillar in
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: pillar.iconName)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(palette.copperAccent)
                            .frame(height: 18)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(pillar.title)
                                .font(FolioType.labelSemibold)
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(2)
                                .minimumScaleFactor(0.84)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(pillar.caption)
                                .font(FolioType.micro)
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(2)
                                .minimumScaleFactor(0.84)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 12)
                    .background(palette.surface.opacity(palette.isDark ? 0.68 : 0.86))
                    .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                            .stroke(palette.border.opacity(0.65), lineWidth: hairline)
                    )
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                LinearGradient(
                    colors: [palette.envelopeInnerSurface, palette.envelopeSurface],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                FolioPaperGrainOverlay(palette: palette)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(palette.copperStroke.opacity(palette.isDark ? 0.62 : 0.55), lineWidth: max(0.75, hairline))
        )
        .folioPrintShadow(isDark: palette.isDark)
        .accessibilityIdentifier("privacy_zero_bytes_hero_card")
    }

    private func resolveSignalColors(for tone: FolioPrivacySealPresentation.SignalTone) -> (dot: Color, text: Color, fill: Color, stroke: Color) {
        switch tone {
        case .verifiedOffline:
            return (palette.emeraldDot, palette.emeraldText, palette.emeraldFill, palette.emeraldStroke)
        case .pendingRemote:
            return (palette.copperAccent, palette.copperAccent, palette.copperFill, palette.copperStroke)
        case .blocked:
            return (palette.dangerText, palette.dangerText, palette.dangerBg, palette.dangerStroke)
        }
    }

    // MARK: - Collapsible Technical Details & Current-Set Audit Drawer (Folded by Default)

    private func technicalDetailsAccordion(
        seal: FolioPrivacySealPresentation,
        report: PrivacyAuditReport,
        encodedData: Data?
    ) -> some View {
        let totalCount = store.snapshot.frames.count
        let countSuffix = totalCount == 0 ? nil : "\(totalCount) 张"

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? .easeOut(duration: 0.12) : FolioMotion.snap) {
                    showTechnicalDetailsDrawer.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Text("离线技术依据与本组明细")
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if let countSuffix {
                        Text(countSuffix)
                            .font(FolioType.mono)
                            .monospacedDigit()
                            .foregroundStyle(palette.secondaryText)
                    }
                    Image(systemName: showTechnicalDetailsDrawer ? "chevron.up" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("privacy_technical_details_toggle")

            if showTechnicalDetailsDrawer {
                Rectangle().fill(palette.border).frame(height: hairline)

                VStack(alignment: .leading, spacing: 16) {
                    // 1. Transparent local working-copy & iCloud backup exclusion boundary
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(LocalAssetStore.backupPolicy.headline)
                                .font(FolioType.labelSemibold)
                                .foregroundStyle(palette.primaryText)
                            Spacer(minLength: 4)
                            Text(LocalAssetStore.backupPolicy.shortBadge)
                                .font(FolioType.mono)
                                .foregroundStyle(palette.copperAccent)
                        }
                        Text(LocalAssetStore.backupPolicy.plainLanguageExplanation)
                            .font(FolioType.label)
                            .foregroundStyle(palette.secondaryText)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // 2. Honest boundary on network & optional remote relayout (only detailed here, zero clutter on hero)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("离线运行与网络边界")
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.primaryText)
                        Text(seal.networkBoundarySummary)
                        .font(FolioType.label)
                        .foregroundStyle(palette.secondaryText)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    if let anchor = store.snapshot.narrativeAnchor, !anchor.isEmpty {
                        HStack(spacing: 6) {
                            Text("当前作品")
                                .font(FolioType.micro)
                                .foregroundStyle(palette.secondaryText)
                            Text("「\(anchor)」")
                                .font(FolioType.labelSemibold)
                                .foregroundStyle(palette.copperAccent)
                        }
                    }

                    // 3. Per-frame local original vs structured summary audit (when photos exist)
                    if !store.snapshot.frames.isEmpty {
                        Rectangle().fill(palette.border).frame(height: hairline)
                        localVsStructuredSection(report: report, encodedData: encodedData)
                    }
                }
                .padding(16)
            }
        }
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.border, lineWidth: hairline)
        )
        .accessibilityIdentifier("privacy_technical_details_card")
    }

    #if DEBUG
    private var developerDebugAccordion: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? .easeOut(duration: 0.12) : FolioMotion.snap) {
                    showDeveloperOptions.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Text("开发者调试与安全自检（DEBUG）")
                        .font(FolioType.label)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Image(systemName: showDeveloperOptions ? "chevron.up" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showDeveloperOptions {
                Rectangle().fill(palette.border).frame(height: hairline)
                VStack(alignment: .leading, spacing: 20) {
                    isolatedChaosSelfTestSection
                    if shouldExposeLanServerTools {
                        Rectangle().fill(palette.border).frame(height: hairline)
                        advancedServerConnectionSection
                    }
                }
                .padding(16)
            }
        }
        .background(palette.surface.opacity(0.68))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.border, lineWidth: hairline)
        )
    }
    #endif

    private func photoLibraryRecommendationPrivacyCard(controller: PhotoLibraryRecommendationController) -> some View {
        RecommendationPrivacyStatusCardView(
            controller: controller,
            palette: palette,
            hairline: hairline,
            actionBanner: $recommendationActionBanner,
            onRequestEnableRecommendation: {
                dismiss()
                onRequestEnableRecommendation?()
            },
            onOpenSettings: {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
        )
    }

    // MARK: - Pending Remote Send Approval Card (Single-Use SHA-256 Byte-Bound ConsentGrant)

    private func pendingRemoteApprovalCard(prompt: String, report: PrivacyAuditReport) -> some View {
        let mode = store.snapshot.publishMode
        let isArtboardMode = (mode == .artboardPoster)
        let isDeckMode = (mode == .xiaohongshuCarousel)
        let isRelayoutAction: Bool = {
            if isArtboardMode {
                return store.hasActiveVerifiedRemoteSessionForCurrentHost && store.snapshot.curatedArtboardDocument != nil
            }
            if isDeckMode {
                return store.hasActiveVerifiedRemoteSessionForCurrentHost && store.snapshot.curatedArtboardDeck != nil
            }
            return store.hasActiveVerifiedRemoteSessionForCurrentHost
        }()
        let actionId: String = {
            if isArtboardMode {
                return isRelayoutAction ? "relayout_artboard" : "curate_artboard_stream"
            }
            if isDeckMode {
                return isRelayoutAction ? "relayout_artboard_deck" : "curate_artboard_deck_stream"
            }
            return isRelayoutAction ? "relayout_narrative" : "curate_stream"
        }()
        let relayoutValidationActionId: String = {
            if isArtboardMode { return "relayout_artboard" }
            if isDeckMode { return "relayout_artboard_deck" }
            return "relayout_narrative"
        }()
        let actionValidation = PrivacyFirewall.encodeAndValidateRelayoutAction(
            threadId: store.snapshot.threadId,
            surfaceId: store.snapshot.surfaceId,
            prompt: prompt,
            actionId: relayoutValidationActionId,
            userConfirmed: true
        )
        let confirmedPayload = store.buildOutboundPrivacyPayload(
            editorialGoal: prompt,
            confirmedOverride: true
        )
        let confirmedInspection = PrivacyFirewall.encodeAndInspectOutboundPayload(confirmedPayload)
        let actualBytes = isRelayoutAction
            ? (actionValidation.data?.count ?? 0)
            : confirmedInspection.report.structuredPayloadBytes
        let byteDesc = actualBytes < 1024 ? "\(actualBytes) 字节" : String(format: "%.2f KB", Double(actualBytes) / 1024.0)
        let eligibleCount = store.snapshot.eligibleFrames.count
        let blocked = isRelayoutAction
            ? !actionValidation.violations.isEmpty
            : (!confirmedInspection.report.isAllowed || eligibleCount == 0 || eligibleCount > 60)

        let digestPreview: String? = {
            let wireData = isRelayoutAction ? actionValidation.data : confirmedInspection.data
            guard let wireData else { return nil }
            return String(PrivacyFirewall.computeConsentDigest(
                host: store.normalizedServerHost,
                actionId: actionId,
                wireData: wireData
            ).prefix(12))
        }()

        return VStack(alignment: .leading, spacing: 12) {
            Text(
                isArtboardMode
                    ? (isRelayoutAction ? "即将发送自由画报改稿指令" : "即将向大模型发送零原图摘要 · 自由现画画报")
                    : (isDeckMode
                        ? (isRelayoutAction ? "即将发送多页刊自由改稿指令" : "即将向大模型发送零原图摘要 · 自由现画多页刊")
                        : (isRelayoutAction ? "即将发送本次排版指令" : "即将向远端排版服务发送文字描述"))
            )
            .font(FolioFonts.action())
            .foregroundStyle(palette.primaryText)

            VStack(alignment: .leading, spacing: 4) {
                Text("目标地址：\(store.normalizedServerHost)")
                Text("你的要求：「\(prompt)」")
                Text(
                    isRelayoutAction
                        ? "本次仅发文字指令（约 \(byteDesc)），不含原图"
                        : "本次仅发 \(eligibleCount) 张有效照片的文字描述（约 \(byteDesc)），默认不含图片内文字识别词，不含原图"
                )
                if let digestPreview {
                    Text("单次内容校验码：\(digestPreview)…（任何本地修改将自动作废）")
                        .font(.system(size: 11, design: .monospaced))
                }
                if eligibleCount > 60 {
                    Text("当前照片超过 60 张，已直接在你手机里完成排版。")
                        .foregroundStyle(palette.copperAccent)
                }
            }
            .font(FolioFonts.secondary())
            .foregroundStyle(palette.secondaryText)

            HStack(spacing: 10) {
                Button {
                    dismiss()
                    onUseLocalRelayoutOnly?(prompt)
                } label: {
                    Text("仅在手机排版")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(palette.ghostButtonBg)
                        .foregroundStyle(palette.primaryText)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                Button {
                    _ = store.grantSessionConsent(editorialGoal: prompt, actionId: actionId)
                    dismiss()
                    onApproveRemoteSend?(prompt)
                } label: {
                    Text("确认并允许本次发送")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(blocked ? palette.ghostButtonBg : palette.primaryButtonBg)
                        .foregroundStyle(blocked ? palette.secondaryText : palette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .disabled(blocked)
            }
        }
        .padding(16)
        .background(palette.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(palette.copperStroke, lineWidth: 1.0)
        )
    }

    // MARK: - Local Original Photo vs Structured Info Cards

    private func localVsStructuredSection(report: PrivacyAuditReport, encodedData: Data?) -> some View {
        let eligible = store.snapshot.eligibleFrames
        let culled = store.snapshot.culledFrames

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("留在手机里的原图  /  提取出的画面摘要")
                    .font(FolioFonts.action())
                    .foregroundStyle(palette.primaryText)
                Spacer()
            }

            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(Array(eligible.enumerated()), id: \.element.assetToken) { idx, frame in
                    privacyFrameRow(frame: frame, index: idx + 1, isCulled: false)
                }
            }

            if !culled.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Rectangle().fill(palette.border).frame(height: hairline)

                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            showCulledDescriptions.toggle()
                        }
                    } label: {
                        HStack {
                            Text("还有 \(culled.count) 张暂未选中的照片信息")
                                .font(FolioFonts.secondary())
                                .foregroundStyle(palette.primaryText)
                            Spacer()
                            Text(showCulledDescriptions ? "收起" : "查看")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.copperAccent)
                        }
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if showCulledDescriptions {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(Array(culled.enumerated()), id: \.element.assetToken) { idx, frame in
                                privacyFrameRow(frame: frame, index: eligible.count + idx + 1, isCulled: true)
                            }
                        }
                    }
                }
            }

            #if DEBUG
            // Full serialized fields inspector (DEBUG builds only; never expose raw JSON to consumer Release builds)
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        showAllSerializedFields.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(showAllSerializedFields ? "收起完整文字记录" : "查看完整文字记录（\(report.formattedPayloadSize)）")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.secondaryText)
                        Image(systemName: showAllSerializedFields ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.secondaryText)
                    }
                    .frame(minHeight: 36)
                }
                .buttonStyle(.plain)

                if showAllSerializedFields, let encodedData, let jsonText = prettyJSONString(from: encodedData) {
                    ScrollView(.horizontal, showsIndicators: true) {
                        Text(jsonText)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(palette.bodyText)
                            .textSelection(.enabled)
                            .padding(12)
                    }
                    .frame(maxHeight: 260)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(palette.border, lineWidth: hairline)
                    )
                }
            }
            #endif
        }
    }

    private func privacyFrameRow(frame: SemanticFrame, index: Int, isCulled: Bool) -> some View {
        let hasLocalFile = LocalAssetStore.shared.hasAsset(for: frame.assetToken)
        let isExpandedTags = expandedTagFrames.contains(frame.assetToken)
        let readableTags = frame.semanticTags.map(humanReadableTag)
        let visibleTags = isExpandedTags ? readableTags : Array(readableTags.prefix(3))
        let hiddenTagCount = max(0, readableTags.count - 3)
        let isDefaultBox = abs(frame.saliencyBox.x - 0.15) < 0.01 && abs(frame.saliencyBox.width - 0.70) < 0.01

        return HStack(alignment: .top, spacing: 14) {
            // Left: Un-graded original thumbnail (local only) with mapped saliency overlay
            VStack(spacing: 4) {
                if hasLocalFile {
                    SaliencyOriginalThumb(
                        assetToken: frame.assetToken,
                        saliencyBox: isDefaultBox ? nil : frame.saliencyBox,
                        borderColor: palette.border,
                        accentColor: palette.copperAccent
                    )
                    .frame(width: 80, height: 100)
                } else {
                    ZStack {
                        Rectangle()
                            .fill(palette.ghostButtonBg)
                        VStack(spacing: 4) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 16, weight: .light))
                                .foregroundStyle(palette.secondaryText)
                            Text("无原片")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.secondaryText)
                        }
                    }
                    .frame(width: 80, height: 100)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                }

                Text(hasLocalFile ? "仅在本机" : "示例记录")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
            }

            // Physical 1px divider separating local pixel vs outbound structured description
            Rectangle()
                .fill(palette.border)
                .frame(width: hairline)
                .padding(.vertical, 2)

            // Right: Structured metadata summary
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(String(format: "%02d", index))
                        .font(FolioFonts.indexMono())
                        .foregroundStyle(palette.secondaryText)
                    Text(frame.sceneCategory.displayName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                    if frame.locked {
                        Text("已钉住")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.copperAccent)
                    }
                    if isCulled {
                        Text("暂未选中")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                    }
                }

                // 9pt Tone Distribution Bar (Largest Remainder allocation, zero segments omitted!)
                if let tone = frame.toneProfile {
                    ToneRatioBarView(tone: tone, palette: palette)
                } else {
                    Text("影调：未分析")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.secondaryText)
                }

                // Subject saliency coverage
                if let cov = frame.subjectCoverage, cov.isFinite, cov > 0 {
                    Text(isDefaultBox ? "主体框估算约 \(Int((cov * 100).rounded()))%" : "主体框约 \(Int((cov * 100).rounded()))%")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.secondaryText)
                }

                // Semantic tags (3 max + "+N" expand) & ambient keywords with source note
                FlowTagRow(
                    tags: visibleTags,
                    ambientKeywords: frame.ambientKeywords ?? [],
                    hiddenCount: isExpandedTags ? 0 : hiddenTagCount,
                    palette: palette,
                    onExpand: {
                        expandedTagFrames.insert(frame.assetToken)
                    }
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Tab 2: Unselected Pool ("暂未选中")

    private var cullBasketContent: some View {
        let culled = store.snapshot.culledFrames
        let eligible = store.snapshot.eligibleFrames

        return VStack(alignment: .leading, spacing: 16) {
            Text("重复、偏糊或截图照片会暂存于此，随时可一键放回。")
                .font(FolioType.label)
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.90)

            if culled.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "tray")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(palette.secondaryText)
                    Text("目前所有照片都已选中")
                        .font(FolioFonts.action())
                        .foregroundStyle(palette.primaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
            } else {
                LazyVStack(spacing: 14) {
                    ForEach(culled) { frame in
                        let hasAsset = LocalAssetStore.shared.hasAsset(for: frame.assetToken)
                        let meta = store.snapshot.frameLocalMetadata[frame.assetToken]
                        let reasonText = FrameLocalMetadata.plainCullReason(for: frame, metadata: meta)
                        let badge = cullReasonBadge(reasonText)
                        HStack(spacing: 14) {
                            if hasAsset {
                                GradedPhotoView(
                                    assetToken: frame.assetToken,
                                    grade: nil,
                                    tier: .analysis,
                                    bypassGrade: true,
                                    saliencyBox: frame.saliencyBox
                                )
                                .frame(width: 72, height: 88)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .stroke(palette.border, lineWidth: hairline)
                                )
                            } else {
                                ZStack {
                                    Rectangle().fill(palette.ghostButtonBg)
                                    VStack(spacing: 4) {
                                        Image(systemName: "photo.badge.exclamationmark")
                                            .font(.system(size: 16, weight: .light))
                                            .foregroundStyle(palette.secondaryText)
                                        Text("无原图")
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(palette.secondaryText)
                                    }
                                }
                                .frame(width: 72, height: 88)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 5) {
                                    Image(systemName: badge.icon)
                                        .font(.system(size: 10, weight: .semibold))
                                    Text(badge.label)
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(badge.isWarning ? palette.dangerBg : palette.copperFill)
                                .foregroundStyle(badge.isWarning ? palette.dangerText : palette.copperAccent)
                                .clipShape(Capsule())

                                Text(frame.sceneCategory.displayName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.primaryText)
                                    .lineLimit(1)

                                if let timeText = FrameLocalMetadata.displayTimeText(
                                    for: frame,
                                    metadata: meta,
                                    isBuiltInDemo: store.snapshot.isBuiltInDemo
                                ) {
                                    Text(timeText)
                                        .font(FolioFonts.secondary())
                                        .foregroundStyle(palette.secondaryText)
                                }
                            }

                            Spacer(minLength: 4)

                            Button("放回") {
                                withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.28)) {
                                    _ = store.restoreCulledFrame(assetToken: frame.assetToken)
                                }
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(minWidth: 52, minHeight: 38)
                            .background(hasAsset ? palette.primaryButtonBg : palette.ghostButtonBg)
                            .foregroundStyle(hasAsset ? palette.primaryButtonFg : palette.secondaryText)
                            .clipShape(Capsule())
                            .disabled(!hasAsset)
                        }
                        .padding(12)
                        .background(palette.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(palette.border, lineWidth: hairline)
                        )
                    }
                }
            }

            // Reversible toggle to move any unpinned selected photo into "暂未选中"
            if !eligible.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Rectangle().fill(palette.border).frame(height: hairline)

                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            showEligibleCullManager.toggle()
                        }
                    } label: {
                        HStack {
                            Text("已选中的照片（\(eligible.count) 张 · 可移到暂未选中）")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(palette.primaryText)
                            Spacer()
                            Text(showEligibleCullManager ? "收起" : "展开")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.copperAccent)
                        }
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if showEligibleCullManager {
                        LazyVStack(spacing: 10) {
                            ForEach(eligible) { frame in
                                let meta = store.snapshot.frameLocalMetadata[frame.assetToken]
                                let timeText = FrameLocalMetadata.displayTimeText(
                                    for: frame,
                                    metadata: meta,
                                    isBuiltInDemo: store.snapshot.isBuiltInDemo
                                )
                                HStack(spacing: 12) {
                                    GradedPhotoView(
                                        assetToken: frame.assetToken,
                                        grade: frame.manualGrade,
                                        isMonochrome: store.isMonochrome(assetToken: frame.assetToken),
                                        tier: .analysis,
                                        saliencyBox: frame.saliencyBox
                                    )
                                    .frame(width: 48, height: 56)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(frame.sceneCategory.displayName)
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(palette.primaryText)
                                            .lineLimit(1)
                                        Text(
                                            frame.locked
                                                ? "封面已钉住"
                                                : (meta?.selectionReason ?? timeText ?? "已选中")
                                        )
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.secondaryText)
                                    }

                                    Spacer()

                                    if frame.locked {
                                        Text("已钉住")
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(palette.copperAccent)
                                            .padding(.horizontal, 10)
                                    } else {
                                        Button("暂不选") {
                                            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.24)) {
                                                store.cullFrame(assetToken: frame.assetToken, reason: "手动移至暂未选中")
                                            }
                                        }
                                        .font(.system(size: 13, weight: .semibold))
                                        .padding(.horizontal, 12)
                                        .frame(minHeight: 34)
                                        .background(palette.ghostButtonBg)
                                        .foregroundStyle(palette.primaryText)
                                        .clipShape(Capsule())
                                    }
                                }
                                .padding(10)
                                .background(palette.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(palette.border, lineWidth: hairline)
                                )
                            }
                        }
                    }
                }
            }

            if !eligible.isEmpty && !store.isReadOnlyDemoSession {
                Button {
                    dismiss()
                    onTriggerExport()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.up")
                        Text("导出当前成片（\(store.snapshot.publishMode.shortTitle)）")
                            .font(FolioFonts.action())
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(palette.primaryButtonBg)
                    .foregroundStyle(palette.primaryButtonFg)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(.top, 4)
            }

            // Fixed reassurance footer per V1.0 contract
            HStack(spacing: 6) {
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
                Text("都还在你的相册里，零印不会删除任何照片")
                    .font(FolioType.label)
                    .foregroundStyle(palette.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 6)
        }
    }

    private func cullReasonBadge(_ reason: String) -> (label: String, icon: String, isWarning: Bool) {
        if reason.contains("截图") || reason.contains("文档") {
            return ("是截图 / 文档", "doc.text.viewfinder", false)
        }
        if reason.contains("眼睛闭") || reason.contains("闭眼") {
            return ("眼睛闭了", "eye.slash", true)
        }
        if reason.contains("糊") {
            return ("有点糊", "camera.metering.unknown", true)
        }
        if reason.contains("很像") || reason.contains("连拍") || reason.contains("重复") {
            return ("和旁边那张很像", "square.on.square", false)
        }
        return (reason, "tray.and.arrow.down", false)
    }

    // MARK: - Isolated 5-Case Chaos Self-Test Section

    private var isolatedChaosSelfTestSection: some View {
        let passedCount = chaosResults.filter(\.passed).count
        let allPassed = !chaosResults.isEmpty && passedCount == chaosResults.count

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("本机安全拦截自测")
                        .font(FolioFonts.action())
                        .foregroundStyle(palette.primaryText)
                    Text("在隔离样片副本上验证 5 项恶意载荷，不触碰当前画册与相册。")
                        .font(FolioFonts.secondary())
                        .foregroundStyle(palette.secondaryText)
                }
                Spacer()
            }

            // Compact visual boundary defense indicator
            ZStack {
                HStack(spacing: 12) {
                    // Miniature folio outline
                    VStack(alignment: .leading, spacing: 3) {
                        RoundedRectangle(cornerRadius: 2).fill(palette.border).frame(width: 34, height: 22)
                        HStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 1).fill(palette.border).frame(width: 18, height: 12)
                            RoundedRectangle(cornerRadius: 1).fill(palette.border).frame(width: 13, height: 12)
                        }
                    }
                    .padding(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(palette.border, lineWidth: 1)
                    )

                    // Shield boundary line
                    Rectangle()
                        .fill(chaosShieldFlash ? palette.emeraldText : palette.copperAccent.opacity(0.65))
                        .frame(width: 2, height: 42)
                        .scaleEffect(y: chaosShieldFlash ? 1.15 : 1.0)

                    // Incoming probe bar that bounces back off the shield
                    GeometryReader { geo in
                        let travel = max(0, geo.size.width - 56)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(palette.copperAccent)
                            .frame(width: 48, height: 4)
                            .offset(x: travel * (1 - chaosPulseProgress), y: 19)
                    }
                    .frame(height: 42)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(palette.border, lineWidth: hairline)
                )
            }
            .accessibilityHidden(true)

            Button {
                runIsolatedSuiteWithAnimation()
            } label: {
                HStack(spacing: 8) {
                    if isRunningChaos {
                        FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .compact)
                    } else {
                        Image(systemName: "shield.checkered")
                    }
                    Text(isRunningChaos ? "正在隔离校验 5 项防线…" : "运行 5 项本机自测")
                        .font(FolioFonts.action())
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(palette.ghostButtonBg)
                .foregroundStyle(palette.primaryText)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .disabled(isRunningChaos)

            if !chaosResults.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: allPassed ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(allPassed ? palette.emeraldText : palette.dangerText)
                        Text(allPassed ? "\(passedCount)/\(chaosResults.count) 已拦截 · 样片保持原样" : "\(passedCount)/\(chaosResults.count) 通过 · 存在异常项")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(allPassed ? palette.emeraldText : palette.dangerText)
                        Spacer()
                        Button(showChaosDetails ? "收起" : "查看详情") {
                            showChaosDetails.toggle()
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                    }

                    if showChaosDetails || !allPassed {
                        ForEach(chaosResults) { item in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: item.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(item.passed ? palette.emeraldText : palette.dangerText)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.testCase.title)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(palette.primaryText)
                                    Text(item.detail + (item.primaryErrorCode.map { " · \($0)" } ?? ""))
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.secondaryText)
                                }
                            }
                        }
                    }
                }
                .padding(12)
                .background(allPassed ? palette.emeraldFill : palette.dangerBg)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func runIsolatedSuiteWithAnimation() {
        guard !isRunningChaos else { return }
        isRunningChaos = true
        chaosResults = []

        Task { @MainActor in
            if !reduceMotion {
                withAnimation(.easeIn(duration: 0.14)) {
                    chaosPulseProgress = 1.0
                }
                try? await Task.sleep(nanoseconds: 140_000_000)
                withAnimation(.easeOut(duration: 0.10)) {
                    chaosShieldFlash = true
                }
                withAnimation(.easeOut(duration: 0.18)) {
                    chaosPulseProgress = 0.0
                }
                try? await Task.sleep(nanoseconds: 180_000_000)
                chaosShieldFlash = false
            }

            let results = store.runIsolatedChaosSuite()
            chaosResults = results
            isRunningChaos = false

            if results.allSatisfy(\.passed) {
                FolioHaptics.notifySuccess()
            } else {
                FolioHaptics.notifyError()
            }
        }
    }

    // MARK: - Advanced Server Connection Section (Bottom of Sheet, Draft Editing)

    private var advancedServerConnectionSection: some View {
        let trimmedDraft = serverDraftURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let isLocalhostOnPhone = trimmedDraft.contains("127.0.0.1") || trimmedDraft.contains("localhost")

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("高级 · 远端排版服务（可选）")
                    .font(FolioFonts.action())
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text(store.serverConnected ? "已连上" : "仅本机模式")
                    .font(FolioFonts.secondary())
                    .foregroundStyle(store.serverConnected ? palette.emeraldText : palette.secondaryText)
            }

            Text("不填也能用，选照片、调颜色和保存全部都在手机里安静完成。")
                .font(FolioFonts.secondary())
                .foregroundStyle(palette.secondaryText)

            HStack(spacing: 8) {
                TextField("http://192.168.x.x:8787", text: $serverDraftURL)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(palette.primaryText)
                    .tint(palette.copperAccent)
                    .focused($isServerURLFieldFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .frame(minHeight: 44)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(
                                isServerURLFieldFocused ? palette.copperAccent : palette.border,
                                lineWidth: isServerURLFieldFocused ? 1.2 : hairline
                            )
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        isServerURLFieldFocused = true
                    }
                    .accessibilityIdentifier("privacy_server_url_field")

                Button {
                    isServerURLFieldFocused = false
                    Task {
                        isProbingServer = true
                        store.setServerBaseURL(serverDraftURL)
                        let host = store.normalizedServerHost
                        let ok = await onTestServerConnection(store.snapshot.serverBaseURL)
                        store.setServerConnected(ok)
                        isProbingServer = false
                        serverProbeMessage = ok
                            ? "已连上 \(host)（还没有发送任何照片信息）"
                            : "连不上 \(host)，将继续在手机内离线运行"
                    }
                } label: {
                    Text(isProbingServer ? "探测中" : "保存并探测")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(palette.ghostButtonBg)
                        .foregroundStyle(palette.primaryText)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .fixedSize(horizontal: true, vertical: false)
                .disabled(isProbingServer || trimmedDraft.isEmpty)
            }

            if isLocalhostOnPhone {
                Text("提示：在真机上 127.0.0.1 指向手机本机而非局域网电脑。")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.secondaryText)
            }

            if let serverProbeMessage {
                Text(serverProbeMessage)
                    .font(.system(size: 13))
                    .foregroundStyle(store.serverConnected ? palette.emeraldText : palette.secondaryText)
            }

            Color.clear
                .frame(height: 4)
                .id("privacy_server_section_bottom")
        }
    }

    // MARK: - Formatting Helpers

    private func humanReadableTag(_ raw: String) -> String {
        let map: [String: String] = [
            "stone_alley": "石巷",
            "cedar_eaves": "杉木檐",
            "sunlight": "斜阳",
            "morning_mist": "晨雾",
            "concrete_architecture": "清水建筑",
            "geometric_shadow": "几何投影",
            "clear_sky": "晴空",
            "minimal": "极简",
            "travertine_table": "洞石桌",
            "sunbeam": "光束",
            "pour_over_coffee": "手冲咖啡",
            "warm_window": "暖窗",
            "paper_lantern": "纸灯笼",
            "rain_reflection": "雨夜倒影",
            "night_street": "夜街",
            "amber_glow": "琥珀微光",
            "riverside_portrait": "河畔人像",
            "natural_skin": "自然肤色",
            "canal_bridge": "白川木桥",
            "linen_coat": "亚麻风衣",
            "matcha_bowl": "抹茶茶碗",
            "wagashi": "和菓子",
            "wood_counter": "木质茶台",
            "sunlight_slash": "斜阳切光",
            "plaster_wall": "灰泥素墙",
            "bamboo_shadow": "竹影",
            "minimal_texture": "极简肌理",
            "afternoon_sun": "午后晴光",
            "vintage_tram": "有轨电车",
            "river_bridge": "跨河长桥",
            "dusk_glow": "黄昏余晖",
            "amber_sky": "琥珀暮色",
            "rain_window": "雨滴玻璃窗",
            "night_bokeh": "夜景散景",
            "blue_hour": "蓝调时刻",
            "warm_lights": "暖光街灯",
            "cafe_table": "咖啡桌面",
            "burst_duplicate": "连拍重复",
            "motion_blur": "运动模糊",
        ]
        return map[raw] ?? raw.replacingOccurrences(of: "_", with: " ")
    }

    private func humanReadableCullReason(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "暂未选中" }
        if raw.contains("截图") || raw.contains("文档") { return "是截图 / 文档" }
        if raw.contains("眼睛闭") || raw.contains("闭眼") { return "眼睛闭了" }
        if raw.contains("连拍") || raw.contains("重复") || raw.contains("很像") { return "和旁边那张很像" }
        if raw.contains("模糊") || raw.contains("糊") { return "有点糊" }
        if raw.contains("手动") || raw.contains("用户") { return "手动移至暂未选中" }
        return raw
    }

    #if DEBUG
    private func prettyJSONString(from data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: pretty, encoding: .utf8)
        else {
            return String(data: data, encoding: .utf8)
        }
        return str
    }
    #endif
}

// MARK: - Un-graded Original Thumbnail with Accurate Saliency Box Mapping

private struct SaliencyOriginalThumb: View {
    let assetToken: String
    let saliencyBox: SaliencyBox?
    let borderColor: Color
    let accentColor: Color

    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                DarkroomPalette(isDark: true).studioOverlaySurface
                if let image {
                    let fitRect = aspectFitRect(imageSize: image.size, in: geo.size)
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: fitRect.width, height: fitRect.height)
                        .position(x: fitRect.midX, y: fitRect.midY)

                    if let box = saliencyBox, box.width > 0, box.height > 0 {
                        let boxRect = CGRect(
                            x: fitRect.minX + CGFloat(box.x) * fitRect.width,
                            y: fitRect.minY + CGFloat(box.y) * fitRect.height,
                            width: CGFloat(box.width) * fitRect.width,
                            height: CGFloat(box.height) * fitRect.height
                        )
                        Rectangle()
                            .stroke(accentColor, lineWidth: 1.0)
                            .frame(width: max(4, boxRect.width), height: max(4, boxRect.height))
                            .position(x: boxRect.midX, y: boxRect.midY)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(borderColor, lineWidth: 0.75)
            )
        }
        .task(id: assetToken) {
            let token = assetToken
            let loaded: UIImage? = await withCheckedContinuation { cont in
                DispatchQueue.global(qos: .userInitiated).async {
                    cont.resume(returning: LocalAssetStore.shared.loadDisplayUIImage(for: token, tier: .analysis))
                }
            }
            image = loaded
        }
    }

    private func aspectFitRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        let w = max(1, imageSize.width)
        let h = max(1, imageSize.height)
        let scale = min(container.width / w, container.height / h)
        let fw = w * scale
        let fh = h * scale
        return CGRect(x: (container.width - fw) * 0.5, y: (container.height - fh) * 0.5, width: fw, height: fh)
    }
}

// MARK: - Largest-Remainder 9pt Tone Distribution Bar (Zero-Ratio Never Occupies Space)

private struct ToneRatioBarView: View {
    let tone: ToneProfile
    let palette: DarkroomPalette

    private var percentages: (shadow: Int, midtone: Int, highlight: Int)? {
        let s = tone.shadowRatio.isFinite && tone.shadowRatio > 0 ? tone.shadowRatio : 0
        let m = tone.midtoneRatio.isFinite && tone.midtoneRatio > 0 ? tone.midtoneRatio : 0
        let h = tone.highlightRatio.isFinite && tone.highlightRatio > 0 ? tone.highlightRatio : 0
        let sum = s + m + h
        guard sum > 0.0001 else { return nil }
        let allocated = largestRemainder([s / sum, m / sum, h / sum], totalUnits: 100)
        return (allocated[0], allocated[1], allocated[2])
    }

    var body: some View {
        if let pct = percentages {
            VStack(alignment: .leading, spacing: 5) {
                GeometryReader { geo in
                    let totalW = max(1, geo.size.width)
                    let activeSegments: [(pct: Int, color: Color)] = [
                        (pct.shadow, palette.toneShadow),
                        (pct.midtone, palette.toneMidtone),
                        (pct.highlight, palette.toneHighlight),
                    ].filter { $0.pct > 0 }
                    let gap: CGFloat = 2
                    let usableW = max(0, totalW - gap * CGFloat(max(0, activeSegments.count - 1)))
                    let ratios = activeSegments.map { Double($0.pct) / 100.0 }
                    let widths = largestRemainder(ratios, totalUnits: Int(usableW.rounded()))

                    HStack(spacing: gap) {
                        ForEach(Array(activeSegments.enumerated()), id: \.offset) { i, seg in
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(seg.color)
                                .frame(width: CGFloat(max(1, widths[i])), height: 9)
                        }
                    }
                }
                .frame(height: 9)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        Text("暗部 \(pct.shadow)%")
                        Text("中间调 \(pct.midtone)%")
                        Text("高光 \(pct.highlight)%")
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 10) {
                            Text("暗部 \(pct.shadow)%")
                            Text("中间调 \(pct.midtone)%")
                        }
                        Text("高光 \(pct.highlight)%")
                    }
                }
                .font(.system(size: 11, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(palette.secondaryText)
            }
        } else {
            Text("影调：未分析")
                .font(.system(size: 12))
                .foregroundStyle(palette.secondaryText)
        }
    }

    private func largestRemainder(_ ratios: [Double], totalUnits: Int) -> [Int] {
        guard totalUnits > 0, !ratios.isEmpty else { return Array(repeating: 0, count: ratios.count) }
        let raw = ratios.map { $0 * Double(totalUnits) }
        var floors = raw.map { Int(floor($0)) }
        var remainder = totalUnits - floors.reduce(0, +)
        let order = raw.enumerated().sorted { ($0.element - floor($0.element)) > ($1.element - floor($1.element)) }
        for item in order where remainder > 0 {
            floors[item.offset] += 1
            remainder -= 1
        }
        return floors
    }
}

private struct FlowTagRow: View {
    let tags: [String]
    let ambientKeywords: [String]
    let hiddenCount: Int
    let palette: DarkroomPalette
    let onExpand: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                ForEach(tags, id: \.self) { tag in
                    Text(tag)
                        .font(.system(size: 11))
                        .foregroundStyle(palette.bodyText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(palette.ghostButtonBg)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                if hiddenCount > 0 {
                    Button("+\(hiddenCount)") {
                        onExpand()
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.copperAccent)
                }
            }

            if !ambientKeywords.isEmpty {
                Text("环境词：\(ambientKeywords.joined(separator: " · "))")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondaryText)
            }
        }
    }
}
#endif
