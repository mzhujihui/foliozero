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
                title: fzL("privacy.pillar.zero_upload"),
                caption: hasRemoteTransmissionActivity ? fzL("privacy.pillar.summary_only") : fzL("privacy.pillar.offline_ready")
            ),
            FolioPrivacyPillar(
                id: "zero_account",
                iconName: "person.slash",
                title: fzL("privacy.pillar.no_account"),
                caption: fzL("privacy.pillar.no_login")
            ),
            FolioPrivacyPillar(
                id: "untouched_originals",
                iconName: "photo.badge.checkmark",
                title: fzL("privacy.pillar.non_destructive"),
                caption: fzL("privacy.pillar.no_cloud_backup")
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
                heroHeadline: fzL("privacy.hero.on_device"),
                signalLabel: fzL("privacy.signal.blocked"),
                signalIcon: "exclamationmark.shield.fill",
                signalTone: .blocked,
                liveStatusNote: fzL("privacy.note.sensitive_blocked"),
                footerModeLabel: fzL("privacy.footer.blocked"),
                showsRemoteDisclosureInDetails: isRemoteServerConfigured || hasPendingRemotePrompt || hasActiveRemoteActivity,
                networkBoundarySummary: fzL("privacy.summary.blocked_sensitive"),
                pillars: pillars
            )
        }

        switch outboundState {
        case .blocked(let reasons):
            return FolioPrivacySealPresentation(
                heroCounter: "0 B",
                heroHeadline: fzL("privacy.hero.on_device"),
                signalLabel: fzL("privacy.signal.blocked"),
                signalIcon: "xmark.shield.fill",
                signalTone: .blocked,
                liveStatusNote: reasons.first ?? fzL("privacy.note.check_failed"),
                footerModeLabel: fzL("privacy.footer.blocked"),
                showsRemoteDisclosureInDetails: isRemoteServerConfigured || hasPendingRemotePrompt || hasActiveRemoteActivity,
                networkBoundarySummary: fzL("privacy.summary.blocked_check"),
                pillars: pillars
            )
        case .healthCheckUnreachable(let host, _):
            if let history = sessionTransmissionHistory {
                let histBytes: String = {
                    guard let b = history.sentBytes else { return "" }
                    return b < 1024 ? "（\(b) B）" : String(format: "（%.1f KB）", Double(b) / 1024.0)
                }()
                let signal = history.confirmedDelivery
                    ? fzL("privacy.signal.session_sent")
                    : fzL("privacy.signal.session_tried")
                return FolioPrivacySealPresentation(
                    heroCounter: "0 B",
                    heroHeadline: fzL("privacy.hero.on_device"),
                    signalLabel: signal,
                    signalIcon: "checkmark.shield.fill",
                    signalTone: history.confirmedDelivery ? .verifiedOffline : .pendingRemote,
                    liveStatusNote: fzL("privacy.note.probe_failed_hist", host, histBytes),
                    footerModeLabel: history.confirmedDelivery ? fzL("privacy.footer.sent") : fzL("privacy.footer.tried"),
                    showsRemoteDisclosureInDetails: true,
                    networkBoundarySummary: fzL("privacy.summary.probe_hist", host, history.host),
                    pillars: pillars
                )
            }
            return FolioPrivacySealPresentation(
                heroCounter: "0 B",
                heroHeadline: fzL("privacy.hero.on_device"),
                signalLabel: fzL("privacy.signal.offline"),
                signalIcon: "checkmark.shield.fill",
                signalTone: .verifiedOffline,
                liveStatusNote: fzL("privacy.note.probe_failed", host),
                footerModeLabel: fzL("privacy.footer.offline"),
                showsRemoteDisclosureInDetails: true,
                networkBoundarySummary: fzL("privacy.summary.probe_offline", host),
                pillars: pillars
            )
        case .sending(let host):
            return FolioPrivacySealPresentation(
                heroCounter: "0 B",
                heroHeadline: fzL("privacy.hero.on_device"),
                signalLabel: fzL("privacy.signal.sending"),
                signalIcon: "arrow.up.circle",
                signalTone: .pendingRemote,
                liveStatusNote: fzL("privacy.note.sending_to", host),
                footerModeLabel: fzL("privacy.footer.sending"),
                showsRemoteDisclosureInDetails: true,
                networkBoundarySummary: fzL("privacy.summary.sending"),
                pillars: pillars
            )
        case .unconfirmedTimeout(let host, _):
            return FolioPrivacySealPresentation(
                heroCounter: "0 B",
                heroHeadline: fzL("privacy.hero.on_device"),
                signalLabel: fzL("privacy.signal.unconfirmed"),
                signalIcon: "clock.badge.exclamationmark",
                signalTone: .pendingRemote,
                liveStatusNote: fzL("privacy.note.unconfirmed_to", host),
                footerModeLabel: fzL("privacy.footer.unconfirmed"),
                showsRemoteDisclosureInDetails: true,
                networkBoundarySummary: fzL("privacy.summary.unconfirmed", host),
                pillars: pillars
            )
        case .serverConfirmed(let host, let sentBytes, let count, _):
            let kb = sentBytes < 1024 ? "\(sentBytes) B" : String(format: "%.1f KB", Double(sentBytes) / 1024.0)
            return FolioPrivacySealPresentation(
                heroCounter: "0 B",
                heroHeadline: fzL("privacy.hero.on_device"),
                signalLabel: fzL("privacy.signal.confirmed"),
                signalIcon: "checkmark.shield.fill",
                signalTone: .verifiedOffline,
                liveStatusNote: fzL("privacy.note.confirmed_to", host, count, kb),
                footerModeLabel: fzL("privacy.footer.confirmed"),
                showsRemoteDisclosureInDetails: true,
                networkBoundarySummary: fzL("privacy.summary.confirmed", host, kb),
                pillars: pillars
            )
        case .localPreflight:
            if hasPendingRemotePrompt {
                let overCap = eligibleFrameCount > 60
                let hasHistory = sessionTransmissionHistory != nil
                let fallbackFooter: String = {
                    if let history = sessionTransmissionHistory {
                        return history.confirmedDelivery ? fzL("privacy.footer.sent") : fzL("privacy.footer.tried")
                    }
                    return overCap ? fzL("privacy.footer.offline") : fzL("privacy.footer.pending")
                }()
                return FolioPrivacySealPresentation(
                    heroCounter: "0 B",
                    heroHeadline: fzL("privacy.hero.on_device"),
                    signalLabel: overCap ? fzL("privacy.signal.local_only") : fzL("privacy.signal.pending"),
                    signalIcon: "checkmark.shield",
                    signalTone: overCap && !hasHistory ? .verifiedOffline : .pendingRemote,
                    liveStatusNote: overCap ? fzL("privacy.note.over_cap", eligibleFrameCount) : nil,
                    footerModeLabel: fallbackFooter,
                    showsRemoteDisclosureInDetails: true,
                    networkBoundarySummary: fzL("privacy.summary.pending"),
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
                        heroHeadline: fzL("privacy.hero.on_device"),
                        signalLabel: fzL("privacy.signal.session_sent"),
                        signalIcon: "checkmark.shield.fill",
                        signalTone: .verifiedOffline,
                        liveStatusNote: fzL("privacy.note.hist_sent", history.host, sizeLabel),
                        footerModeLabel: fzL("privacy.footer.sent"),
                        showsRemoteDisclosureInDetails: true,
                        networkBoundarySummary: fzL("privacy.summary.hist_sent", history.host, sizeLabel),
                        pillars: pillars
                    )
                }
                return FolioPrivacySealPresentation(
                    heroCounter: "0 B",
                    heroHeadline: fzL("privacy.hero.on_device"),
                    signalLabel: fzL("privacy.signal.session_tried"),
                    signalIcon: "clock.badge.exclamationmark",
                    signalTone: .pendingRemote,
                    liveStatusNote: fzL("privacy.note.hist_tried", history.host),
                    footerModeLabel: fzL("privacy.footer.tried"),
                    showsRemoteDisclosureInDetails: true,
                    networkBoundarySummary: fzL("privacy.summary.hist_tried", history.host),
                    pillars: pillars
                )
            }

            let overCapCount = max(eligibleFrameCount, totalFrameCount)
            let statusNote: String? = (eligibleFrameCount > 60 || totalFrameCount > 60)
                ? fzL("privacy.note.over_cap_short", overCapCount)
                : nil
            let detailSummary = isRemoteServerConfigured
                ? fzL("privacy.summary.offline_idle_remote")
                : fzL("privacy.summary.offline_pure")

            return FolioPrivacySealPresentation(
                heroCounter: "0 B",
                heroHeadline: fzL("privacy.hero.on_device"),
                signalLabel: fzL("privacy.signal.offline"),
                signalIcon: "checkmark.shield.fill",
                signalTone: .verifiedOffline,
                liveStatusNote: statusNote,
                footerModeLabel: fzL("privacy.footer.offline"),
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
    @State private var showDeveloperOptions: Bool = false
    #endif
    @State private var showEligibleCullManager: Bool = false
    @State private var expandedTagFrames: Set<String> = []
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
                title: fzL("privacy.title"),
                palette: palette,
                onDismiss: { dismiss() }
            )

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
                .padding(.bottom, 32)
            }
        }
        .background(palette.canvas.ignoresSafeArea())
        .accessibilityIdentifier("privacy_audit_sheet")
        .onAppear {
            if pendingRemotePrompt != nil {
                showTechnicalDetailsDrawer = true
            }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--folio-privacy-expand=1") {
                showTechnicalDetailsDrawer = true
            }
            let configuredURL = store.snapshot.serverBaseURL
            let usesLoopback = FolioSnapshot.isLoopbackServerURL(configuredURL)
            if !usesLoopback && !store.serverConnected {
                Task { @MainActor in
                    let ok = await onTestServerConnection(configuredURL)
                    store.setServerConnected(ok)
                }
            }
            #endif
        }
    }

    // MARK: - Segmented Switcher (本机隐私 / 暂未选中 N)

    private var segmentedBar: some View {
        let culledCount = store.snapshot.culledFrames.count
        return HStack(spacing: 6) {
            segmentButton(title: fzL("privacy.tab.summary"), tab: .summary)
            segmentButton(title: culledCount > 0 ? fzL("privacy.tab.culled_count", culledCount) : fzL("privacy.tab.culled"), tab: .cullBasket)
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

            // Quiet footer version caption
            HStack {
                Spacer()
                Text(appVersionFooterLabel(modeLabel: seal.footerModeLabel))
                    .font(FolioType.mono)
                    .foregroundStyle(palette.secondaryText.opacity(0.68))
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 6)
                Spacer()
            }
        }
    }

    private func appVersionFooterLabel(modeLabel: String) -> String {
        let shortVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let buildVersion = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return fzL("brand.version_footer", shortVersion, buildVersion, modeLabel)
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
        let countSuffix = totalCount == 0 ? nil : fzL("common.photo_count", totalCount)

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? .easeOut(duration: 0.12) : FolioMotion.snap) {
                    showTechnicalDetailsDrawer.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Text(fzL("privacy.section.evidence"))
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
                        Text(fzL("privacy.section.boundary"))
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
                            Text(fzL("privacy.section.current_issue"))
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
                    Text(fzL("privacy.section.debug"))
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
                isolatedChaosSelfTestSection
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
        let byteDesc = actualBytes < 1024 ? fzL("common.bytes", actualBytes) : String(format: "%.2f KB", Double(actualBytes) / 1024.0)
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
                    ? (isRelayoutAction ? fzL("privacy.consent.poster_relayout") : fzL("privacy.consent.poster_new"))
                    : (isDeckMode
                        ? (isRelayoutAction ? fzL("privacy.consent.deck_relayout") : fzL("privacy.consent.deck_new"))
                        : (isRelayoutAction ? fzL("privacy.consent.layout_relayout") : fzL("privacy.consent.layout_new")))
            )
            .font(FolioFonts.action())
            .foregroundStyle(palette.primaryText)

            VStack(alignment: .leading, spacing: 4) {
                Text(fzL("privacy.consent.target_host", store.normalizedServerHost))
                Text(fzL("privacy.consent.your_prompt", prompt))
                Text(
                    isRelayoutAction
                        ? fzL("privacy.consent.bytes_instruction", byteDesc)
                        : fzL("privacy.consent.bytes_summary", eligibleCount, byteDesc)
                )
                if let digestPreview {
                    Text(fzL("privacy.consent.digest", digestPreview))
                        .font(.system(size: 11, design: .monospaced))
                }
                if eligibleCount > 60 {
                    Text(fzL("privacy.consent.over_60"))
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
                    Text(fzL("privacy.consent.local_only"))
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
                    Text(fzL("privacy.consent.approve_once"))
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
                Text(fzL("privacy.inspect.header"))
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
                            Text(fzL("privacy.inspect.more_culled", culled.count))
                                .font(FolioFonts.secondary())
                                .foregroundStyle(palette.primaryText)
                            Spacer()
                            Text(showCulledDescriptions ? fzL("common.collapse") : fzL("common.view"))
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
                        Text(showAllSerializedFields ? fzL("privacy.inspect.hide_raw") : fzL("privacy.inspect.show_raw", report.formattedPayloadSize))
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
                            Text(fzL("privacy.inspect.no_raw"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.secondaryText)
                        }
                    }
                    .frame(width: 80, height: 100)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                }

                Text(hasLocalFile ? fzL("privacy.inspect.on_device_only") : fzL("privacy.inspect.sample_record"))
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
                        Text(fzL("canvas.pin.pinned"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.copperAccent)
                    }
                    if isCulled {
                        Text(fzL("cull.default"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                    }
                }

                // 9pt Tone Distribution Bar (Largest Remainder allocation, zero segments omitted!)
                if let tone = frame.toneProfile {
                    ToneRatioBarView(tone: tone, palette: palette)
                } else {
                    Text(fzL("privacy.inspect.tone_unanalyzed"))
                        .font(.system(size: 12))
                        .foregroundStyle(palette.secondaryText)
                }

                // Subject saliency coverage
                if let cov = frame.subjectCoverage, cov.isFinite, cov > 0 {
                    Text(isDefaultBox ? fzL("privacy.inspect.box_est", Int((cov * 100).rounded())) : fzL("privacy.inspect.box_exact", Int((cov * 100).rounded())))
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
            Text(fzL("privacy.cull.desc"))
                .font(FolioType.label)
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.90)

            if culled.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "tray")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(palette.secondaryText)
                    Text(fzL("privacy.cull.all_selected"))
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
                                        Text(fzL("privacy.inspect.no_raw_photo"))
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

                            Button(fzL("privacy.cull.restore")) {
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
                            Text(fzL("privacy.cull.included_header", eligible.count))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(palette.primaryText)
                            Spacer()
                            Text(showEligibleCullManager ? fzL("common.collapse") : fzL("common.expand"))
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
                                                ? fzL("privacy.cull.cover_pinned")
                                                : (meta?.selectionReason ?? timeText ?? fzL("privacy.cull.selected"))
                                        )
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.secondaryText)
                                    }

                                    Spacer()

                                    if frame.locked {
                                        Text(fzL("canvas.pin.pinned"))
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(palette.copperAccent)
                                            .padding(.horizontal, 10)
                                    } else {
                                        Button(fzL("privacy.cull.set_aside")) {
                                            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.24)) {
                                                store.cullFrame(assetToken: frame.assetToken, reason: fzL("cull.manual_moved"))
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
                        Text(fzL("privacy.cull.export_mode", store.snapshot.publishMode.shortTitle))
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
                Text(fzL("privacy.cull.safe_footer"))
                    .font(FolioType.label)
                    .foregroundStyle(palette.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 6)
        }
    }

    private func cullReasonBadge(_ reason: String) -> (label: String, icon: String, isWarning: Bool) {
        if reason.contains("截图") || reason.contains("文档") || reason.lowercased().contains("screenshot") || reason.lowercased().contains("doc") {
            return (fzL("cull.screenshot"), "doc.text.viewfinder", false)
        }
        if reason.contains("眼睛闭") || reason.contains("闭眼") || reason.lowercased().contains("closed") || reason.lowercased().contains("blink") {
            return (fzL("cull.eyes_closed"), "eye.slash", true)
        }
        if reason.contains("糊") || reason.lowercased().contains("blur") {
            return (fzL("cull.blurry"), "camera.metering.unknown", true)
        }
        if reason.contains("很像") || reason.contains("连拍") || reason.contains("重复") || reason.lowercased().contains("duplicate") || reason.lowercased().contains("similar") {
            return (fzL("cull.duplicate"), "square.on.square", false)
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
                    Text(fzL("privacy.chaos.title"))
                        .font(FolioFonts.action())
                        .foregroundStyle(palette.primaryText)
                    Text(fzL("privacy.chaos.desc"))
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
                    Text(isRunningChaos ? fzL("privacy.chaos.running") : fzL("privacy.chaos.run"))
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
                        Text(allPassed ? fzL("privacy.chaos.passed", passedCount, chaosResults.count) : fzL("privacy.chaos.failed", passedCount, chaosResults.count))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(allPassed ? palette.emeraldText : palette.dangerText)
                        Spacer()
                        Button(showChaosDetails ? fzL("common.collapse") : fzL("privacy.chaos.details")) {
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
            defer { isRunningChaos = false }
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

            if results.allSatisfy(\.passed) {
                FolioHaptics.notifySuccess()
            } else {
                FolioHaptics.notifyError()
            }
        }
    }

    // MARK: - Formatting Helpers

    private func humanReadableTag(_ raw: String) -> String {
        let map: [String: String] = [
            "stone_alley": fzL("kw.stone_alley"),
            "cedar_eaves": fzL("kw.cedar_eaves"),
            "sunlight": fzL("kw.sunlight"),
            "morning_mist": fzL("kw.morning_mist"),
            "concrete_architecture": fzL("kw.concrete_architecture"),
            "geometric_shadow": fzL("kw.geometric_shadow"),
            "clear_sky": fzL("kw.clear_sky"),
            "minimal": fzL("kw.minimal"),
            "travertine_table": fzL("kw.travertine_table"),
            "sunbeam": fzL("kw.sunbeam"),
            "pour_over_coffee": fzL("kw.pour_over_coffee"),
            "warm_window": fzL("kw.warm_window"),
            "paper_lantern": fzL("kw.paper_lantern"),
            "rain_reflection": fzL("kw.rain_reflection"),
            "night_street": fzL("kw.night_street"),
            "amber_glow": fzL("kw.amber_glow"),
            "riverside_portrait": fzL("kw.riverside_portrait"),
            "natural_skin": fzL("kw.natural_skin"),
            "canal_bridge": fzL("kw.canal_bridge"),
            "linen_coat": fzL("kw.linen_coat"),
            "matcha_bowl": fzL("kw.matcha_bowl"),
            "wagashi": fzL("kw.wagashi"),
            "wood_counter": fzL("kw.wood_counter"),
            "sunlight_slash": fzL("kw.sunlight_slash"),
            "plaster_wall": fzL("kw.plaster_wall"),
            "bamboo_shadow": fzL("kw.bamboo_shadow"),
            "minimal_texture": fzL("kw.minimal_texture"),
            "afternoon_sun": fzL("kw.afternoon_sun"),
            "vintage_tram": fzL("kw.vintage_tram"),
            "river_bridge": fzL("kw.river_bridge"),
            "dusk_glow": fzL("kw.dusk_glow"),
            "amber_sky": fzL("kw.amber_sky"),
            "rain_window": fzL("kw.rain_window"),
            "night_bokeh": fzL("kw.night_bokeh"),
            "blue_hour": fzL("kw.blue_hour"),
            "warm_lights": fzL("kw.warm_lights"),
            "cafe_table": fzL("kw.cafe_table"),
            "burst_duplicate": fzL("kw.burst_duplicate"),
            "motion_blur": fzL("kw.motion_blur"),
        ]
        return map[raw] ?? raw.replacingOccurrences(of: "_", with: " ")
    }

    private func humanReadableCullReason(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return fzL("cull.default") }
        let low = raw.lowercased()
        if raw.contains("截图") || raw.contains("文档") || low.contains("screenshot") || low.contains("doc") { return fzL("cull.screenshot") }
        if raw.contains("眼睛闭") || raw.contains("闭眼") || low.contains("closed") || low.contains("blink") { return fzL("cull.eyes_closed") }
        if raw.contains("连拍") || raw.contains("重复") || raw.contains("很像") || low.contains("duplicate") || low.contains("similar") { return fzL("cull.duplicate") }
        if raw.contains("模糊") || raw.contains("糊") || low.contains("blur") { return fzL("cull.blurry") }
        if raw.contains("手动") || raw.contains("用户") || low.contains("manual") || low.contains("set aside") { return fzL("cull.manual_moved") }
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
                        Text(fzL("privacy.inspect.shadow", pct.shadow))
                        Text(fzL("privacy.inspect.midtone", pct.midtone))
                        Text(fzL("privacy.inspect.highlight", pct.highlight))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 10) {
                            Text(fzL("privacy.inspect.shadow", pct.shadow))
                            Text(fzL("privacy.inspect.midtone", pct.midtone))
                        }
                        Text(fzL("privacy.inspect.highlight", pct.highlight))
                    }
                }
                .font(.system(size: 11, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(palette.secondaryText)
            }
        } else {
            Text(fzL("privacy.inspect.tone_unanalyzed"))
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
                Text(fzL("privacy.inspect.ambient", ambientKeywords.joined(separator: " · ")))
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondaryText)
            }
        }
    }
}
#endif
