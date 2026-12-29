import SwiftUI

#if canImport(UIKit)
import UIKit

/// The 4 fixed darkroom dial tabs on the bottom brushed-aluminum rail.
public enum FolioDialTab: String, CaseIterable, Identifiable, Sendable {
    case style
    case film
    case text
    case export

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .style: return "刊格"
        case .film: return "胶片"
        case .text: return "文字"
        case .export: return "导出"
        }
    }

    public var iconName: String {
        switch self {
        case .style: return "square.stack.3d.up"
        case .film: return "camera.filters"
        case .text: return "text.alignleft"
        case .export: return "square.and.arrow.up"
        }
    }
}

/// Inline keyboard-docked text editing target (replaces the old 230pt sheet).
public enum FolioInlineTextSlot: Equatable, Identifiable, Sendable {
    case posterTitle
    case photoNote(assetToken: String)
    case footNote

    public var id: String {
        switch self {
        case .posterTitle: return "poster_title"
        case .photoNote(let token): return "photo_note_\(token)"
        case .footNote: return "foot_note"
        }
    }

    public var placeholder: String {
        switch self {
        case .posterTitle: return "写一句简洁标题（留空则收起）"
        case .photoNote: return "给这张照片写一句小旁注"
        case .footNote: return "写一句时间或地点落款"
        }
    }

    public var label: String {
        switch self {
        case .posterTitle: return "主标题"
        case .photoNote: return "照片旁注"
        case .footNote: return "落款"
        }
    }
}

/// Concise monospaced proprietary film-stock codes for the Vernier readout (e.g. `FZ-01 · 86`).
public extension ArtboardFilmLUT {
    var dialShortCode: String {
        switch self {
        case .fujiClassicNeg, .fujiClean: return "FZ-01"
        case .kodakPortra400, .portraWarm: return "FZ-02"
        case .cinema2383TealAmber, .kodakCinema: return "FZ-03"
        case .kinfolkAiryMist: return "FZ-04"
        case .ilfordHP5Darkroom: return "FZ-BW"
        }
    }

    var dialShortName: String {
        switch self {
        case .fujiClassicNeg, .fujiClean: return "清负 01"
        case .kodakPortra400, .portraWarm: return "暖肤 02"
        case .cinema2383TealAmber, .kodakCinema: return "银盐 03"
        case .kinfolkAiryMist: return "雾白 04"
        case .ilfordHP5Darkroom: return "黑白 05"
        }
    }

    /// Best matching legacy `DarkroomPreset` for Modes that use `DarkroomRenderer` (Moments Grid / Long Zine).
    var mappedLegacyPreset: DarkroomPreset {
        switch self {
        case .fujiClassicNeg, .fujiClean: return .portraCool
        case .kodakPortra400, .portraWarm: return .kyotoGold
        case .cinema2383TealAmber, .kodakCinema: return .kyotoGold
        case .kinfolkAiryMist: return .softMist
        case .ilfordHP5Darkroom: return .silverMono
        }
    }
}

/// The sole brushed-black-aluminum frosted rail (`.ultraThinMaterial`) in FolioZero.
/// Hosts:
/// - Collapsed single-row 4-tab bar: `流派 · 胶片 · 文字 · 导出` with Developing Copper underline
/// - Expanded focused panel for the active tab (Style thumbnails, Film strip + VernierRuler concentration, Factual title candidates + keyboard-docked editor, One-step Export & Share)
/// - Contextual photo-selected quick bar (`钉主角 · 换一张 · 旁注 · 细调`) when tapping a photo on stage
public struct FolioDialRail: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    @Binding public var activeTab: FolioDialTab?
    @Binding public var selectedPhotoToken: String?
    @Binding public var isFramingPhoto: Bool
    @Binding public var inlineTextSlot: FolioInlineTextSlot?
    @Binding public var inlineTextDraft: String

    public let suggestedTitles: [String]
    public let packThumbnails: [FolioStylePack: UIImage]
    public let replacementCandidates: [SemanticFrame]
    public let currentCaption: String
    public let activeCopyStyle: MomentsCopyStyle
    public let isSavingExport: Bool
    public let exportProgressMessage: String
    public let hasSavedCurrentExport: Bool
    public let copiedCaptionRecently: Bool
    public let showExportFeedback: Bool
    /// Locks editing & export actions while a new batch import is in flight so old drafts can never be edited/exported by mistake.
    public let isImportLocked: Bool

    public let onSelectStylePack: (FolioStylePack) -> Void
    public let onOpenMoreLayouts: () -> Void
    public let onOpenLongFormLayoutSheet: () -> Void
    public let onOpenDarkroom: (String) -> Void
    public let onReplacePhoto: (String, String) -> Void
    public let onCommitInlineText: (FolioInlineTextSlot, String) -> Void
    public let onCancelInlineText: () -> Void
    public let onTriggerSaveAndShare: () -> Void
    public let onTriggerDirectShare: () -> Void
    public let onTriggerDirectShareWithMode: ((DeckShareLayoutMode) -> Void)?
    public let onTriggerRevealVideoExport: (() -> Void)?
    public let onTriggerSaveRevealVideoToPhotos: (() -> Void)?
    public let onTriggerPrintPDFExport: (() -> Void)?
    public let readyRevealVideoURL: URL?
    public let onTriggerRepeatSave: () -> Void
    public let onRetryExport: () -> Void
    public let onOpenShareSheet: () -> Void
    public let onCopyCaption: () -> Void
    public let onSelectCopyStyle: (MomentsCopyStyle) -> Void
    public let onOpenPrivacy: () -> Void
    public let onOpenSystemSettings: () -> Void
    public let onOpenUnselectedPool: () -> Void
    public let onShowToast: (String) -> Void
    public let resolvedMultiPageTotal: Int?
    public let containerWidth: CGFloat
    @Binding public var isShowingPhotoSwapStrip: Bool

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Namespace private var tabIndicatorNamespace

    @State private var isInlineFieldFocused: Bool = false
    @State private var isInlineTextMarkingIME: Bool = false
    @State private var filmThumbnails: [String: UIImage] = [:]
    @State private var legacyPresetThumbnails: [DarkroomPreset: UIImage] = [:]
    @State private var filmThumbLoadKey: String?
    @State private var filmThumbLoadFailed: Bool = false
    @State private var liveFilmStrengthPercent: Int?
    @State private var liveFilmTargetTripId: String?
    @State private var filmCommitDebounceTask: Task<Void, Never>?
    @State private var isCaptionExpanded: Bool = false
    @State private var cachedQuartzDateAvailable: Bool = false
    @State private var cachedQuartzDateKey: String?

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        activeTab: Binding<FolioDialTab?>,
        selectedPhotoToken: Binding<String?>,
        isFramingPhoto: Binding<Bool> = .constant(false),
        isShowingPhotoSwapStrip: Binding<Bool> = .constant(false),
        inlineTextSlot: Binding<FolioInlineTextSlot?>,
        inlineTextDraft: Binding<String>,
        suggestedTitles: [String],
        packThumbnails: [FolioStylePack: UIImage],
        replacementCandidates: [SemanticFrame],
        currentCaption: String,
        activeCopyStyle: MomentsCopyStyle = .minimal,
        resolvedMultiPageTotal: Int? = nil,
        containerWidth: CGFloat = 400,
        isSavingExport: Bool,
        exportProgressMessage: String,
        hasSavedCurrentExport: Bool,
        copiedCaptionRecently: Bool,
        showExportFeedback: Bool,
        isImportLocked: Bool = false,
        onSelectStylePack: @escaping (FolioStylePack) -> Void,
        onOpenMoreLayouts: @escaping () -> Void,
        onOpenLongFormLayoutSheet: @escaping () -> Void = {},
        onOpenDarkroom: @escaping (String) -> Void,
        onReplacePhoto: @escaping (String, String) -> Void,
        onCommitInlineText: @escaping (FolioInlineTextSlot, String) -> Void,
        onCancelInlineText: @escaping () -> Void = {},
        onTriggerSaveAndShare: @escaping () -> Void,
        onTriggerDirectShare: @escaping () -> Void = {},
        onTriggerDirectShareWithMode: ((DeckShareLayoutMode) -> Void)? = nil,
        onTriggerRevealVideoExport: (() -> Void)? = nil,
        onTriggerSaveRevealVideoToPhotos: (() -> Void)? = nil,
        onTriggerPrintPDFExport: (() -> Void)? = nil,
        readyRevealVideoURL: URL? = nil,
        onTriggerRepeatSave: @escaping () -> Void,
        onRetryExport: @escaping () -> Void = {},
        onOpenShareSheet: @escaping () -> Void,
        onCopyCaption: @escaping () -> Void,
        onSelectCopyStyle: @escaping (MomentsCopyStyle) -> Void,
        onOpenPrivacy: @escaping () -> Void,
        onOpenSystemSettings: @escaping () -> Void,
        onOpenUnselectedPool: @escaping () -> Void,
        onShowToast: @escaping (String) -> Void
    ) {
        self.store = store
        self.palette = palette
        _activeTab = activeTab
        _selectedPhotoToken = selectedPhotoToken
        _isFramingPhoto = isFramingPhoto
        _isShowingPhotoSwapStrip = isShowingPhotoSwapStrip
        _inlineTextSlot = inlineTextSlot
        _inlineTextDraft = inlineTextDraft
        self.suggestedTitles = suggestedTitles
        self.packThumbnails = packThumbnails
        self.replacementCandidates = replacementCandidates
        self.currentCaption = currentCaption
        self.activeCopyStyle = activeCopyStyle
        self.resolvedMultiPageTotal = resolvedMultiPageTotal
        self.containerWidth = containerWidth
        self.isSavingExport = isSavingExport
        self.exportProgressMessage = exportProgressMessage
        self.hasSavedCurrentExport = hasSavedCurrentExport
        self.copiedCaptionRecently = copiedCaptionRecently
        self.showExportFeedback = showExportFeedback
        self.isImportLocked = isImportLocked
        self.onSelectStylePack = onSelectStylePack
        self.onOpenMoreLayouts = onOpenMoreLayouts
        self.onOpenLongFormLayoutSheet = onOpenLongFormLayoutSheet
        self.onOpenDarkroom = onOpenDarkroom
        self.onReplacePhoto = onReplacePhoto
        self.onCommitInlineText = onCommitInlineText
        self.onCancelInlineText = onCancelInlineText
        self.onTriggerSaveAndShare = onTriggerSaveAndShare
        self.onTriggerDirectShare = onTriggerDirectShare
        self.onTriggerDirectShareWithMode = onTriggerDirectShareWithMode
        self.onTriggerRevealVideoExport = onTriggerRevealVideoExport
        self.onTriggerSaveRevealVideoToPhotos = onTriggerSaveRevealVideoToPhotos
        self.onTriggerPrintPDFExport = onTriggerPrintPDFExport
        self.readyRevealVideoURL = readyRevealVideoURL
        self.onTriggerRepeatSave = onTriggerRepeatSave
        self.onRetryExport = onRetryExport
        self.onOpenShareSheet = onOpenShareSheet
        self.onCopyCaption = onCopyCaption
        self.onSelectCopyStyle = onSelectCopyStyle
        self.onOpenPrivacy = onOpenPrivacy
        self.onOpenSystemSettings = onOpenSystemSettings
        self.onOpenUnselectedPool = onOpenUnselectedPool
        self.onShowToast = onShowToast
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var draft: RealPhotoArtboardDraft {
        store.snapshot.resolvedArtboardDraft()
    }

    private var activeStylePack: FolioStylePack {
        draft.stylePack ?? FolioStylePack.inferred(from: draft.layoutKind)
    }

    private var heroReferenceToken: String? {
        store.snapshot.userLockedCoverToken
            ?? store.snapshot.coverAssetToken
            ?? store.snapshot.eligibleFrames.first?.assetToken
    }

    private var effectiveFilmSetting: (filmLUT: ArtboardFilmLUT, intensityPercent: Int) {
        store.resolvedEffectiveFilmSetting()
    }

    private var activeFilmLUT: ArtboardFilmLUT {
        effectiveFilmSetting.filmLUT
    }

    private var persistedFilmStrengthPercent: Int {
        effectiveFilmSetting.intensityPercent
    }

    private var displayedFilmStrengthPercent: Int {
        liveFilmStrengthPercent ?? persistedFilmStrengthPercent
    }

    private var isOriginalFilmSelected: Bool {
        displayedFilmStrengthPercent <= 0
    }

    private var usesNativeArtboardFilmDial: Bool {
        switch store.snapshot.publishMode {
        case .artboardPoster:
            return true
        case .xiaohongshuCarousel:
            return (store.snapshot.curatedArtboardDeck?.pages.isEmpty == false)
                || RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: store.snapshot)
        case .momentsGrid, .longFormZine:
            return false
        }
    }

    /// Mode-accurate visible tabs:
    /// - Artboard / Native Multi-page: 流派 · 胶片 · 文字 · 导出
    /// - Legacy Multi-page (<5 photos): 胶片(调色) · 导出
    /// - Moments Grid: 调色 · 导出 (reorder stays in canvas)
    /// - Long-Form Zine: 版式 · 调色 · 导出
    private var visibleDialTabs: [FolioDialTab] {
        switch store.snapshot.publishMode {
        case .artboardPoster:
            return [.style, .film, .text, .export]
        case .xiaohongshuCarousel:
            return usesNativeArtboardFilmDial ? [.style, .film, .text, .export] : [.film, .export]
        case .momentsGrid:
            return [.film, .export]
        case .longFormZine:
            return [.style, .film, .export]
        }
    }

    private func displayTitle(for tab: FolioDialTab) -> String {
        switch (store.snapshot.publishMode, tab) {
        case (.longFormZine, .style): return "版式"
        case (.momentsGrid, .film), (.longFormZine, .film): return "调色"
        case (.xiaohongshuCarousel, .film) where !usesNativeArtboardFilmDial: return "调色"
        default: return tab.title
        }
    }

    /// Flushes any pending debounced VernierRuler intensity into the EXACT project it belonged to (never leaking to next project).
    private func flushPendingFilmIntensityIfNeeded() {
        filmCommitDebounceTask?.cancel()
        filmCommitDebounceTask = nil
        if let pending = liveFilmStrengthPercent,
           liveFilmTargetTripId == store.snapshot.tripId,
           usesNativeArtboardFilmDial
        {
            store.setFilmIntensityScale(Double(pending) / 100.0)
        }
        liveFilmStrengthPercent = nil
        liveFilmTargetTripId = nil
    }

    private func consumePendingFilmIntensityForSave() -> Int? {
        filmCommitDebounceTask?.cancel()
        filmCommitDebounceTask = nil
        let pending = (liveFilmTargetTripId == store.snapshot.tripId) ? liveFilmStrengthPercent : nil
        liveFilmStrengthPercent = nil
        liveFilmTargetTripId = nil
        return pending
    }

    private var filmReadoutText: String {
        let pct = displayedFilmStrengthPercent
        if pct <= 0 {
            return "RAW · 00"
        }
        return String(format: "%@ · %02d", activeFilmLUT.dialShortCode, pct)
    }

    private var shouldShowQuartzDateToggle: Bool {
        let optics = RealPhotoArtboardEngine.darkroomOpticsSpec(for: draft.layoutKind, stylePack: draft.stylePack)
        guard optics.allowQuartzDate else { return false }
        return cachedQuartzDateAvailable
    }

    private func refreshQuartzDateAvailabilityIfNeeded() async {
        let key = "\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|\(store.snapshot.eligibleFrames.count)"
        guard cachedQuartzDateKey != key else { return }
        cachedQuartzDateKey = key
        let eligible = store.snapshot.eligibleFrames
        let localMeta = store.snapshot.frameLocalMetadata
        if eligible.contains(where: { f in
            if let m = localMeta[f.assetToken], m.hasReliableCaptureTime, m.capturedTimestamp != nil {
                return true
            }
            return false
        }) {
            cachedQuartzDateAvailable = true
            return
        }
        let tokens = eligible.map(\.assetToken)
        let found = await Task.detached(priority: .utility) { () -> Bool in
            tokens.contains { LocalAssetStore.shared.authenticCaptureDate(for: $0) != nil }
        }.value
        if cachedQuartzDateKey == key {
            cachedQuartzDateAvailable = found
        }
    }

    /// Top 28×3pt grabber pill with dedicated >=44pt hit zone (never overlapping ruler or horizontal strips).
    /// Downward swipe peels strictly ONE layer at a time: framing -> photo tools -> close swap -> clear selection -> collapse panel.
    private var panelGrabberRow: some View {
        ZStack {
            Capsule()
                .fill(palette.secondaryText.opacity(0.36))
                .frame(width: 28, height: 3)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 22)
        .contentShape(Rectangle().inset(by: -11))
        .highPriorityGesture(
            DragGesture(minimumDistance: 16)
                .onEnded { value in
                    guard value.translation.height > 20, value.translation.height > abs(value.translation.width) * 1.2 else {
                        return
                    }
                    FolioHaptics.trigger(.detent)
                    withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.28, dampingFraction: 0.88)) {
                        if isFramingPhoto {
                            isFramingPhoto = false
                        } else if isShowingPhotoSwapStrip {
                            isShowingPhotoSwapStrip = false
                        } else if selectedPhotoToken != nil {
                            selectedPhotoToken = nil
                        } else if activeTab != nil {
                            flushPendingFilmIntensityIfNeeded()
                            activeTab = nil
                        }
                    }
                }
        )
        .accessibilityLabel("向下轻扫收起当前面板")
    }

    public var body: some View {
        let hasExpandableOverlay = !isImportLocked && (inlineTextSlot != nil || selectedPhotoToken != nil || activeTab != nil)
        VStack(spacing: 0) {
            if hasExpandableOverlay && inlineTextSlot == nil {
                panelGrabberRow
            }

            if !isImportLocked, let textSlot = inlineTextSlot {
                inlineKeyboardTextBar(slot: textSlot)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if !isImportLocked, let photoToken = selectedPhotoToken {
                selectedPhotoContextPanel(token: photoToken)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                if !isImportLocked, let tab = activeTab, visibleDialTabs.contains(tab) {
                    expandedPanel(for: tab)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))

                    Rectangle()
                        .fill(palette.dialHairline)
                        .frame(height: hairline)
                }

                fourTabBar
            }
        }
        .opacity(isImportLocked ? 0.45 : 1.0)
        .allowsHitTesting(!isImportLocked)
        .background(
            ZStack {
                if palette.isDark {
                    Rectangle().fill(.ultraThinMaterial)
                }
                Rectangle().fill(palette.dialAluminumTint)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(alignment: .top) {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(palette.dialTopHighlight, lineWidth: hairline)
                .mask(
                    VStack(spacing: 0) {
                        Rectangle().frame(height: 1.5)
                        Spacer(minLength: 0)
                    }
                )
        }
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(palette.dialHairline, lineWidth: hairline)
        )
        .shadow(
            color: Color.black.opacity(palette.isDark ? 0.42 : 0.10),
            radius: 16,
            x: 0,
            y: 6
        )
        .onChange(of: selectedPhotoToken) { _, newVal in
            if newVal == nil {
                isShowingPhotoSwapStrip = false
                isFramingPhoto = false
            }
        }
        .onChange(of: store.snapshot.tripId) { _, _ in
            flushPendingFilmIntensityIfNeeded()
        }
        .onChange(of: store.snapshot.publishMode) { _, _ in
            flushPendingFilmIntensityIfNeeded()
            if let tab = activeTab, !visibleDialTabs.contains(tab) {
                activeTab = nil
            }
        }
        .onChange(of: activeTab) { oldTab, newTab in
            if oldTab == .film && newTab != .film {
                flushPendingFilmIntensityIfNeeded()
            }
            if newTab != .export {
                isCaptionExpanded = false
            }
        }
        .onChange(of: inlineTextSlot) { _, newSlot in
            isInlineTextMarkingIME = false
            if newSlot != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    isInlineFieldFocused = true
                }
            } else {
                isInlineFieldFocused = false
            }
        }
        .task(id: "\(activeTab?.rawValue ?? "none")|\(store.snapshot.tripId)|\(store.snapshot.publishMode.rawValue)|\(heroReferenceToken ?? "")|\(activeFilmLUT.rawValue)") {
            if activeTab == .film {
                async let thumbsTask: Void = loadFilmStockThumbnails()
                async let quartzTask: Void = refreshQuartzDateAvailabilityIfNeeded()
                _ = await (thumbsTask, quartzTask)
            }
        }
    }

    // MARK: - Collapsed / Base Tab Bar (Mode-Aware)

    private var fourTabBar: some View {
        HStack(spacing: 0) {
            ForEach(visibleDialTabs) { tab in
                let isSelected = (activeTab == tab)
                let showExportDot = (tab == .export && hasSavedCurrentExport)
                Button {
                    if store.snapshot.publishMode == .longFormZine && tab == .style {
                        FolioHaptics.trigger(.detent)
                        activeTab = nil
                        onOpenLongFormLayoutSheet()
                        return
                    }
                    withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.88)) {
                        activeTab = (activeTab == tab) ? nil : tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: tab.iconName)
                                .font(.system(size: 14, weight: isSelected ? .medium : .regular))
                                .foregroundStyle(isSelected ? palette.copperAccent : palette.primaryText.opacity(0.84))
                            if showExportDot {
                                Circle()
                                    .fill(palette.emeraldDot)
                                    .frame(width: 5, height: 5)
                                    .offset(x: 5, y: -2)
                            }
                        }
                        Text(displayTitle(for: tab))
                            .font(FolioType.micro)
                            .tracking(FolioType.microTracking)
                            .foregroundStyle(isSelected ? palette.copperAccent : palette.secondaryText)

                        if isSelected {
                            Rectangle()
                                .fill(palette.copperAccent)
                                .frame(width: 20, height: 2)
                                .matchedGeometryEffect(id: "folio_dial_tab_underline", in: tabIndicatorNamespace)
                        } else {
                            Color.clear.frame(width: 20, height: 2)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dial_tab_\(tab.rawValue)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
    }

    // MARK: - Expanded Tab Router

    @ViewBuilder
    private func expandedPanel(for tab: FolioDialTab) -> some View {
        switch tab {
        case .style:
            styleDialPanel
        case .film:
            filmDialPanel
        case .text:
            textDialPanel
        case .export:
            exportDialPanel
        }
    }

    // MARK: - Tab 1: 流派 (5 Flagship Pack Real Thumbs + Non-Blind Paper Swatches + 更多 ›)

    private var styleDialPanel: some View {
        let isPackMode = (draft.stylePack != nil) || FolioStylePack.allCases.contains(where: { $0.primaryLayout == draft.layoutKind })
        let toneOptions: [(index: Int, name: String, color: Color)] = [
            (0, "暖棉", palette.paperSwatchWarm),
            (1, "素白", palette.paperSwatchAiry),
            (2, "暗房", palette.paperSwatchDarkroom),
        ]

        let densityOptions: [(density: ArtboardDensity, label: String)] = [
            (.dense, "更满"),
            (.balanced, "适中"),
            (.airy, "更呼吸"),
        ]
        let currentDensity = draft.resolvedLayoutDensity

        let currentShortMaterial: String = {
            switch activeStylePack {
            case .warmCotton: return "暖棉纸"
            case .darkroomNoir: return "深炭雾面"
            case .silverScope: return "2.35:1 宽幅"
            }
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(activeStylePack.displayName)
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Text(currentShortMaterial)
                    .font(FolioType.micro)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)

                Spacer(minLength: 4)

                // Restrained foreground whitespace density control (更满 / 适中 / 更呼吸)
                HStack(spacing: 4) {
                    ForEach(densityOptions, id: \.density) { opt in
                        let selected = (currentDensity == opt.density)
                        Button {
                            FolioHaptics.trigger(.detent)
                            store.setArtboardLayoutDensity(opt.density)
                        } label: {
                            Text(opt.label)
                                .font(FolioType.micro)
                                .foregroundStyle(selected ? palette.copperAccent : palette.secondaryText)
                                .padding(.horizontal, 8)
                                .frame(minHeight: 26)
                                .background(selected ? palette.copperFill : palette.surface.opacity(0.65))
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule().stroke(selected ? palette.copperAccent.opacity(0.72) : palette.border, lineWidth: hairline)
                                )
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityIdentifier("dial_density_\(opt.density.rawValue)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }

            // 3 Proprietary FolioZero Paper & Print Editions + quiet custom-direction button (14 underlying skeletons stay automated)
            HStack(spacing: 8) {
                ForEach(FolioStylePack.allCases) { pack in
                    let isSelected = (activeStylePack == pack)
                    Button {
                        FolioHaptics.trigger(.detent)
                        onSelectStylePack(pack)
                    } label: {
                        VStack(spacing: 5) {
                            ZStack {
                                if let thumb = packThumbnails[pack] {
                                    Image(uiImage: thumb)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    ZStack {
                                        Rectangle()
                                            .fill(pack.isDarkBackdrop ? palette.studioDeckSurface : palette.paperSwatchWarm)
                                        VStack(spacing: 3) {
                                            RoundedRectangle(cornerRadius: 1, style: .continuous)
                                                .fill((pack.isDarkBackdrop ? Color.white : Color.black).opacity(0.16))
                                                .frame(width: 24, height: 22)
                                            RoundedRectangle(cornerRadius: 1, style: .continuous)
                                                .fill(palette.copperAccent.opacity(0.65))
                                                .frame(width: 16, height: 2)
                                        }
                                    }
                                }
                            }
                            .frame(width: 36, height: 46)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .stroke(isSelected ? palette.copperAccent : palette.border, lineWidth: isSelected ? 1.5 : hairline)
                            )

                            Text(pack.displayName)
                                .font(isSelected ? FolioType.labelSemibold : FolioType.label)
                                .foregroundStyle(isSelected ? palette.copperAccent : palette.primaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 7)
                        .background(isSelected ? palette.copperFill : palette.surface.opacity(0.72))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(isSelected ? palette.copperAccent : palette.border, lineWidth: isSelected ? 1.2 : hairline)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dial_style_pack_\(pack.rawValue)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }

                // Quiet custom layout instruction trigger
                Button {
                    onOpenMoreLayouts()
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.primaryText)
                        Text("重排")
                            .font(FolioType.micro)
                            .foregroundStyle(palette.secondaryText)
                    }
                    .frame(width: 52, height: 80)
                    .background(palette.surface.opacity(0.65))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(palette.border, lineWidth: hairline)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dial_style_more_button")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    // MARK: - Tab 2: 胶片 / 调色 (Native Film LUTs + VernierRuler for Artboard/Deck; Authentic 5 DarkroomPresets for Moments/Long-Form)

    @ViewBuilder
    private var filmDialPanel: some View {
        if usesNativeArtboardFilmDial {
            nativeFilmDialPanel
        } else {
            legacyGroupGradingDialPanel
        }
    }

    private var legacyGroupGradingDialPanel: some View {
        let activePreset = store.snapshot.activeOneTapPreset
        let scopeCount = SurfaceStore.resolvedGroupGradeScopeFrames(for: store.snapshot).count

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("整组调色")
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(palette.primaryText)
                Text("影响当前 \(scopeCount) 张")
                    .font(FolioType.mono)
                    .monospacedDigit()
                    .foregroundStyle(palette.secondaryText)
                Spacer(minLength: 4)
                Button {
                    if let target = heroReferenceToken {
                        onOpenDarkroom(target)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11, weight: .semibold))
                        Text("微调 ›")
                            .font(FolioType.label)
                    }
                    .foregroundStyle(palette.copperAccent)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 30)
                    .background(palette.copperFill)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dial_film_finetune_button")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(DarkroomPreset.allCases) { preset in
                        let isSelected = (activePreset == preset)
                        filmStockCell(
                            id: "preset_\(preset.rawValue)",
                            title: preset.displayName,
                            isSelected: isSelected,
                            thumb: legacyPresetThumbnails[preset]
                        ) {
                            FolioHaptics.trigger(.detent)
                            _ = store.applyOneTapStylePreset(preset)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private var nativeFilmDialPanel: some View {
        let isCompactLayout = dynamicTypeSize.isAccessibilitySize || containerWidth < 385
        let isWideForSixEqual = !dynamicTypeSize.isAccessibilitySize && containerWidth >= 390

        return VStack(alignment: .leading, spacing: 8) {
            // Row 1: Width-adaptive header (`FUJI · 88` + Quartz Date / Favorite / Fine-Tune; narrow screens fold into labeled menu)
            HStack(spacing: 6) {
                Text(filmReadoutText)
                    .font(FolioType.monoSemibold)
                    .monospacedDigit()
                    .foregroundStyle(isOriginalFilmSelected ? palette.secondaryText : palette.copperAccent)
                    .lineLimit(1)
                    .accessibilityIdentifier("dial_film_readout")

                if !isCompactLayout {
                    Text(isOriginalFilmSelected ? "数码原片" : activeFilmLUT.dialShortName)
                        .font(FolioType.micro)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if filmThumbLoadFailed {
                    Button("重试缩略图") {
                        filmThumbLoadKey = nil
                        filmThumbLoadFailed = false
                        Task { await loadFilmStockThumbnails() }
                    }
                    .font(FolioType.micro)
                    .foregroundStyle(palette.copperAccent)
                }

                if isCompactLayout && (shouldShowQuartzDateToggle || store.supportsFavoriteFilmActions) {
                    // Narrow-screen / large Dynamic Type labeled menu preserving all favorite + quartz actions visibly
                    Menu {
                        if shouldShowQuartzDateToggle {
                            let isDateOn = draft.isQuartzDateImprintEnabled
                            Button {
                                store.setQuartzDateImprintEnabled(!isDateOn)
                            } label: {
                                Label(isDateOn ? "关闭角落印日期" : "开启角落印日期", systemImage: isDateOn ? "calendar.badge.checkmark" : "calendar")
                            }
                        }

                        if store.supportsFavoriteFilmActions {
                            if let fav = store.savedFavoriteFilmSetting {
                                Button {
                                    _ = consumePendingFilmIntensityForSave()
                                    if store.applySavedFavoriteFilm() {
                                        onShowToast("已套用常用 · \(fav.shortSummary)")
                                    } else {
                                        onShowToast("当前已是常用胶片")
                                    }
                                } label: {
                                    Label("套用常用 · \(fav.shortSummary)", systemImage: "bookmark.fill")
                                }
                                Button {
                                    let pending = consumePendingFilmIntensityForSave()
                                    if let saved = store.saveCurrentFilmAsFavorite(pendingIntensityPercent: pending) {
                                        onShowToast("已更新常用 · \(saved.shortSummary)")
                                    }
                                } label: {
                                    Label("更新常用胶片", systemImage: "arrow.triangle.2.circlepath")
                                }
                                Button(role: .destructive) {
                                    store.clearFavoriteFilmSetting()
                                    onShowToast("已清除常用胶片")
                                } label: {
                                    Label("清除常用胶片", systemImage: "trash")
                                }
                            } else {
                                Button {
                                    let pending = consumePendingFilmIntensityForSave()
                                    if let saved = store.saveCurrentFilmAsFavorite(pendingIntensityPercent: pending) {
                                        onShowToast("已记住常用 · \(saved.shortSummary)")
                                    }
                                } label: {
                                    Label("记住这卷为常用", systemImage: "bookmark")
                                }
                            }
                            if store.canUndoFavoriteFilmOverwrite {
                                Button {
                                    if store.undoFavoriteFilmOverwrite(), let restored = store.savedFavoriteFilmSetting {
                                        onShowToast("已恢复常用 · \(restored.shortSummary)")
                                    }
                                } label: {
                                    Label("撤回常用更改", systemImage: "arrow.uturn.backward")
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "bookmark")
                                .font(.system(size: 10, weight: .semibold))
                            Text("常用与日期")
                                .font(FolioType.micro)
                                .lineLimit(1)
                        }
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 9)
                        .frame(minHeight: 28)
                        .background(palette.surface.opacity(0.85))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(palette.border, lineWidth: hairline))
                    }
                    .accessibilityIdentifier("dial_film_compact_menu")
                } else if shouldShowQuartzDateToggle {
                    let isDateOn = draft.isQuartzDateImprintEnabled
                    Button {
                        store.setQuartzDateImprintEnabled(!isDateOn)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: isDateOn ? "calendar.badge.checkmark" : "calendar")
                                .font(.system(size: 10, weight: .semibold))
                            Text("角落印日期")
                                .font(FolioType.micro)
                        }
                        .foregroundStyle(isDateOn ? palette.copperAccent : palette.secondaryText)
                        .padding(.horizontal, 8)
                        .frame(minHeight: 28)
                        .background(isDateOn ? palette.copperFill : palette.surface.opacity(0.65))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule().stroke(isDateOn ? palette.copperAccent.opacity(0.65) : palette.border, lineWidth: hairline)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dial_film_quartz_date_toggle")
                    .accessibilityValue(isDateOn ? "已开启" : "已关闭")
                }

                Button {
                    flushPendingFilmIntensityIfNeeded()
                    if let target = heroReferenceToken {
                        onOpenDarkroom(target)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11, weight: .semibold))
                        Text("微调 ›")
                            .font(FolioType.label)
                    }
                    .foregroundStyle(palette.copperAccent)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 28)
                    .background(palette.copperFill)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dial_film_finetune_button")
            }

            // Row 2: 6 Film Cells (equal 6-column distribution when wide enough, horizontal scroll on compact widths)
            if isWideForSixEqual {
                HStack(spacing: 6) {
                    filmStockCell(
                        id: "raw",
                        title: "原图",
                        isSelected: isOriginalFilmSelected,
                        thumb: filmThumbnails["raw"],
                        flexibleWidth: true
                    ) {
                        FolioHaptics.trigger(.detent)
                        filmCommitDebounceTask?.cancel()
                        liveFilmStrengthPercent = 0
                        liveFilmTargetTripId = store.snapshot.tripId
                        store.setFilmIntensityScale(0.0)
                    }

                    ForEach(ArtboardFilmLUT.flagshipStocks, id: \.rawValue) { lut in
                        let isSelected = !isOriginalFilmSelected && (activeFilmLUT == lut)
                        filmStockCell(
                            id: lut.rawValue,
                            title: lut.dialShortName,
                            isSelected: isSelected,
                            thumb: filmThumbnails[lut.rawValue],
                            flexibleWidth: true
                        ) {
                            FolioHaptics.trigger(.detent)
                            filmCommitDebounceTask?.cancel()
                            store.setFilmLUTOverride(lut)
                            if isOriginalFilmSelected || (draft.filmIntensityScale ?? 1.0) <= 0.05 {
                                let targetPct = Int((activeStylePack.defaultLutIntensity * 100.0).rounded())
                                liveFilmStrengthPercent = targetPct
                                liveFilmTargetTripId = store.snapshot.tripId
                                store.setFilmIntensityScale(Double(targetPct) / 100.0)
                            }
                        }
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        filmStockCell(
                            id: "raw",
                            title: "原图",
                            isSelected: isOriginalFilmSelected,
                            thumb: filmThumbnails["raw"]
                        ) {
                            FolioHaptics.trigger(.detent)
                            filmCommitDebounceTask?.cancel()
                            liveFilmStrengthPercent = 0
                            liveFilmTargetTripId = store.snapshot.tripId
                            store.setFilmIntensityScale(0.0)
                        }

                        ForEach(ArtboardFilmLUT.flagshipStocks, id: \.rawValue) { lut in
                            let isSelected = !isOriginalFilmSelected && (activeFilmLUT == lut)
                            filmStockCell(
                                id: lut.rawValue,
                                title: lut.dialShortName,
                                isSelected: isSelected,
                                thumb: filmThumbnails[lut.rawValue]
                            ) {
                                FolioHaptics.trigger(.detent)
                                filmCommitDebounceTask?.cancel()
                                store.setFilmLUTOverride(lut)
                                if isOriginalFilmSelected || (draft.filmIntensityScale ?? 1.0) <= 0.05 {
                                    let targetPct = Int((activeStylePack.defaultLutIntensity * 100.0).rounded())
                                    liveFilmStrengthPercent = targetPct
                                    liveFilmTargetTripId = store.snapshot.tripId
                                    store.setFilmIntensityScale(Double(targetPct) / 100.0)
                                }
                            }
                        }
                    }
                }
            }

            // Row 3: Shared Physical VernierRuler for Film Concentration (0–100)
            VernierRuler(
                minStep: 0,
                maxStep: 100,
                currentStep: Double(displayedFilmStrengthPercent),
                pitch: 6.5,
                isBipolar: false,
                tintMode: .monochrome,
                inkColor: palette.primaryText,
                needleColor: palette.copperAccent,
                accessibilityLabelText: "胶片浓度刻度尺",
                accessibilityValueText: "\(displayedFilmStrengthPercent)%",
                onStepChange: { step in
                    let targetTrip = store.snapshot.tripId
                    liveFilmStrengthPercent = step
                    liveFilmTargetTripId = targetTrip
                    filmCommitDebounceTask?.cancel()
                    filmCommitDebounceTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 110_000_000)
                        guard !Task.isCancelled, self.store.snapshot.tripId == targetTrip else { return }
                        store.setFilmIntensityScale(Double(step) / 100.0)
                    }
                },
                onDragEnd: { finalStep in
                    let targetTrip = store.snapshot.tripId
                    filmCommitDebounceTask?.cancel()
                    liveFilmStrengthPercent = nil
                    liveFilmTargetTripId = nil
                    if store.snapshot.tripId == targetTrip {
                        store.setFilmIntensityScale(Double(finalStep) / 100.0)
                    }
                }
            )
            .frame(height: 38)
            .accessibilityIdentifier("dial_film_vernier_ruler")

            // Row 4: Local-only Favorite Film Capsule (inline on wide screens; compact screens surface it via labeled Menu above)
            if store.supportsFavoriteFilmActions && !isCompactLayout {
                favoriteFilmCapsuleBar
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var favoriteFilmCapsuleBar: some View {
        if let fav = store.savedFavoriteFilmSetting {
            let isAlreadyUsingFavorite =
                activeFilmLUT.canonicalFlagshipStock == fav.filmLUT.canonicalFlagshipStock
                && displayedFilmStrengthPercent == fav.intensityPercent
                && draft.filmLUTOverride != nil
                && draft.filmIntensityScale != nil

            HStack(spacing: 6) {
                Button {
                    FolioHaptics.trigger(.detent)
                    _ = consumePendingFilmIntensityForSave()
                    if store.applySavedFavoriteFilm() {
                        onShowToast("已套用常用 · \(fav.shortSummary)")
                    } else {
                        onShowToast("当前已是常用胶片")
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isAlreadyUsingFavorite ? "checkmark.circle.fill" : "bookmark.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text(
                            isAlreadyUsingFavorite
                                ? "已用常用 · \(fav.filmLUT.dialShortName) \(fav.intensityPercent)%"
                                : "套用常用 · \(fav.filmLUT.dialShortName) \(fav.intensityPercent)%"
                        )
                        .font(FolioType.labelSemibold)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                    }
                    .foregroundStyle(isAlreadyUsingFavorite ? palette.primaryText : palette.copperAccent)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(isAlreadyUsingFavorite ? palette.surface.opacity(palette.isDark ? 0.85 : 0.94) : palette.copperFill)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule().stroke(
                            isAlreadyUsingFavorite ? palette.border : palette.copperAccent.opacity(0.62),
                            lineWidth: hairline
                        )
                    )
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        let pending = consumePendingFilmIntensityForSave()
                        if let saved = store.saveCurrentFilmAsFavorite(pendingIntensityPercent: pending) {
                            onShowToast("已更新常用 · \(saved.shortSummary)")
                        }
                    } label: {
                        Label("更新为当前胶片", systemImage: "arrow.triangle.2.circlepath")
                    }
                    Button(role: .destructive) {
                        store.clearFavoriteFilmSetting()
                        onShowToast("已清除常用胶片")
                    } label: {
                        Label("清除常用胶片", systemImage: "trash")
                    }
                }
                .accessibilityIdentifier("dial_film_favorite_apply")

                Spacer(minLength: 2)

                if store.canUndoFavoriteFilmOverwrite {
                    Button {
                        FolioHaptics.trigger(.detent)
                        if store.undoFavoriteFilmOverwrite(), let restored = store.savedFavoriteFilmSetting {
                            onShowToast("已恢复常用 · \(restored.shortSummary)")
                        }
                    } label: {
                        Text("撤回")
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.copperAccent)
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(palette.copperFill.opacity(0.8))
                            .clipShape(Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dial_film_favorite_undo")
                } else if !isAlreadyUsingFavorite {
                    Button {
                        FolioHaptics.trigger(.detent)
                        let pending = consumePendingFilmIntensityForSave()
                        if let saved = store.saveCurrentFilmAsFavorite(pendingIntensityPercent: pending) {
                            onShowToast("已更新常用 · \(saved.shortSummary)")
                        }
                    } label: {
                        Text("更新")
                            .font(FolioType.label)
                            .foregroundStyle(palette.primaryText)
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(palette.surface.opacity(palette.isDark ? 0.78 : 0.92))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(palette.border, lineWidth: hairline))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dial_film_favorite_update")
                }

                Button {
                    FolioHaptics.trigger(.detent)
                    store.clearFavoriteFilmSetting()
                    onShowToast("已清除常用胶片")
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 30, height: 30)
                        .background(palette.surface.opacity(palette.isDark ? 0.72 : 0.90))
                        .clipShape(Circle())
                        .overlay(Circle().stroke(palette.border, lineWidth: hairline))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除常用胶片")
                .accessibilityIdentifier("dial_film_favorite_clear")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("dial_film_favorite_bar")
        } else {
            HStack(spacing: 8) {
                Text("本机常用胶片")
                    .font(FolioType.micro)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if store.canUndoFavoriteFilmOverwrite {
                    Button {
                        FolioHaptics.trigger(.detent)
                        if store.undoFavoriteFilmOverwrite(), let restored = store.savedFavoriteFilmSetting {
                            onShowToast("已恢复常用 · \(restored.shortSummary)")
                        }
                    } label: {
                        Text("撤回清除")
                            .font(FolioType.micro)
                            .foregroundStyle(palette.secondaryText)
                            .padding(.horizontal, 8)
                            .frame(height: 30)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dial_film_favorite_undo_clear")
                }

                Button {
                    FolioHaptics.trigger(.detent)
                    let pending = consumePendingFilmIntensityForSave()
                    if let saved = store.saveCurrentFilmAsFavorite(pendingIntensityPercent: pending) {
                        onShowToast("已记住常用 · \(saved.shortSummary)")
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 11, weight: .semibold))
                        Text("记住这卷")
                            .font(FolioType.labelSemibold)
                    }
                    .foregroundStyle(palette.primaryText)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(palette.surface.opacity(palette.isDark ? 0.78 : 0.94))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(palette.border, lineWidth: hairline))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dial_film_favorite_save")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("dial_film_favorite_bar")
        }
    }

    private func filmStockCell(
        id: String,
        title: String,
        isSelected: Bool,
        thumb: UIImage?,
        flexibleWidth: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Group {
                    if let thumb {
                        Image(uiImage: thumb)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Rectangle().fill(palette.ghostButtonBg)
                    }
                }
                .frame(width: flexibleWidth ? nil : 44, height: 34)
                .frame(maxWidth: flexibleWidth ? .infinity : nil)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(isSelected ? palette.copperAccent : palette.border, lineWidth: isSelected ? 1.8 : hairline)
                )

                Text(title)
                    .font(FolioType.micro)
                    .foregroundStyle(isSelected ? palette.copperAccent : palette.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .frame(width: flexibleWidth ? nil : 52)
            .frame(maxWidth: flexibleWidth ? .infinity : nil)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("dial_film_stock_\(id)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Tab 3: 文字 (3 Factual Candidates + Keyboard-Docked Custom Edit + Slot List)

    private var textDialPanel: some View {
        let activeTitle: String? = {
            if let custom = draft.customTitle, !custom.isEmpty { return custom }
            if let anchor = store.snapshot.narrativeAnchor, !anchor.isEmpty { return anchor }
            if draft.hideAutoTitle { return nil }
            return nil
        }()
        let heroToken = heroReferenceToken
        let heroNote = heroToken.flatMap { draft.notesByAssetToken[$0] } ?? ""
        let footNote = draft.customFootNote ?? ""
        let isPureNoTitle = (activeTitle == nil)
        let isVerticalOn = draft.isVerticalTitlePreferred

        return VStack(alignment: .leading, spacing: 10) {
            // Row 1: Pure Photo (no headline) + 3 restrained candidates + Vertical toggle + Custom write
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    Button {
                        FolioHaptics.trigger(.detent)
                        store.setArtboardCustomTitle(nil)
                    } label: {
                        Text("无大字纯图")
                            .font(isPureNoTitle ? FolioType.labelSemibold : FolioType.label)
                            .foregroundStyle(isPureNoTitle ? palette.copperAccent : palette.primaryText)
                            .padding(.horizontal, 11)
                            .frame(minHeight: 34)
                            .background(isPureNoTitle ? palette.copperFill : palette.surface.opacity(0.75))
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().stroke(isPureNoTitle ? palette.copperAccent : palette.border, lineWidth: isPureNoTitle ? 1.2 : hairline)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dial_text_hide_title_button")

                    ForEach(suggestedTitles.prefix(3), id: \.self) { candidate in
                        let selected = (activeTitle == candidate)
                        Button {
                            FolioHaptics.trigger(.detent)
                            store.setArtboardCustomTitle(candidate)
                        } label: {
                            Text(candidate)
                                .font(selected ? FolioType.labelSemibold : FolioType.label)
                                .foregroundStyle(selected ? palette.copperAccent : palette.primaryText)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 34)
                                .background(selected ? palette.copperFill : palette.surface.opacity(0.75))
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule().stroke(selected ? palette.copperAccent : palette.border, lineWidth: selected ? 1.2 : hairline)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        FolioHaptics.trigger(.detent)
                        store.setPreferVerticalTitle(!isVerticalOn)
                    } label: {
                        Text("竖排")
                            .font(isVerticalOn ? FolioType.labelSemibold : FolioType.label)
                            .foregroundStyle(isVerticalOn ? palette.copperAccent : palette.primaryText)
                            .padding(.horizontal, 11)
                            .frame(minHeight: 34)
                            .background(isVerticalOn ? palette.copperFill : palette.surface.opacity(0.75))
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().stroke(isVerticalOn ? palette.copperAccent : palette.border, lineWidth: isVerticalOn ? 1.2 : hairline)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dial_text_vertical_toggle")

                    Button {
                        inlineTextDraft = activeTitle ?? ""
                        withAnimation(reduceMotion ? .none : .easeOut(duration: 0.16)) {
                            inlineTextSlot = .posterTitle
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "pencil")
                                .font(.system(size: 11, weight: .semibold))
                            Text("自己写")
                                .font(FolioType.labelSemibold)
                        }
                        .foregroundStyle(palette.copperAccent)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background(palette.copperFill)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dial_text_custom_button")
                }
            }

            // Row 2: All editable text slots on stage (solves fat-finger tapping on small notes)
            HStack(spacing: 8) {
                textSlotChip(
                    title: "标题",
                    preview: activeTitle ?? "未显示"
                ) {
                    inlineTextDraft = activeTitle ?? ""
                    inlineTextSlot = .posterTitle
                }

                if let heroToken {
                    textSlotChip(
                        title: "主角旁注",
                        preview: heroNote.isEmpty ? "添加" : heroNote
                    ) {
                        inlineTextDraft = heroNote
                        inlineTextSlot = .photoNote(assetToken: heroToken)
                    }
                }

                textSlotChip(
                    title: "落款",
                    preview: footNote.isEmpty ? "添加" : footNote
                ) {
                    inlineTextDraft = footNote
                    inlineTextSlot = .footNote
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private func textSlotChip(title: String, preview: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(FolioType.micro)
                    .foregroundStyle(palette.secondaryText)
                Text(preview)
                    .font(FolioType.label)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(palette.surface.opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.border, lineWidth: hairline)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 4: 导出 (Streamlined Core Save + Direct Share + Collapsible Caption; Format Switch Moved to Top Bar!)

    private var exportDialPanel: some View {
        let hasFailure = store.exportPermissionDenied
            || store.exportPermissionRestrictedMessage != nil
            || store.exportFailureMessage != nil
        let bundle = (store.pendingShareBundle?.binding == store.currentExportBindingKey) ? store.pendingShareBundle : nil
        let savedRecord = hasSavedCurrentExport ? store.lastSavedExport : nil

        return VStack(alignment: .leading, spacing: 10) {
            // Row 1: Failure fallback OR Verified Saved state OR Clear Save (actual count & unit) + Direct Share
            if hasFailure {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.copperAccent)
                            .padding(.top, 1)
                        Text(
                            store.exportPermissionRestrictedMessage
                                ?? store.exportFailureMessage
                                ?? "未开启相册写入权限，可直接分享成片或去设置开启。"
                        )
                        .font(FolioType.label)
                        .foregroundStyle(palette.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.copperFill)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(palette.copperStroke, lineWidth: 1.0)
                    )

                    HStack(spacing: 8) {
                        Button {
                            onRetryExport()
                        } label: {
                            Label("原地重试", systemImage: "arrow.clockwise")
                                .font(FolioType.labelSemibold)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(palette.primaryButtonBg)
                                .foregroundStyle(palette.primaryButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isSavingExport)
                        .accessibilityIdentifier("dial_export_retry_button")

                        if let verified = store.validatedShareableFileURLs(), !verified.isEmpty {
                            Button {
                                onOpenShareSheet()
                            } label: {
                                Label("直接分享", systemImage: "square.and.arrow.up")
                                    .font(FolioType.labelSemibold)
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .background(palette.surface)
                                    .foregroundStyle(palette.primaryText)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(palette.border, lineWidth: hairline)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        if store.exportPermissionDenied {
                            Button("去设置") {
                                onOpenSystemSettings()
                            }
                            .font(FolioType.labelSemibold)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(palette.ghostButtonBg)
                            .foregroundStyle(palette.primaryText)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
            } else if showExportFeedback && hasSavedCurrentExport, let savedCount = bundle?.itemCount ?? savedRecord?.savedCount {
                let unit = bundle?.unitLabel ?? exportUnitLabel
                HStack(spacing: 8) {
                    Button {
                        onOpenShareSheet()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 14, weight: .semibold))
                            Text("已存 \(savedCount) \(unit) · 分享")
                                .font(FolioType.bodySemibold)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(palette.emeraldFill)
                        .foregroundStyle(palette.emeraldText)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(palette.emeraldStroke, lineWidth: 1.0)
                        )
                    }
                    .buttonStyle(.plain)

                    Button("再存一份") {
                        onTriggerRepeatSave()
                    }
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(palette.border, lineWidth: hairline)
                    )
                }
            } else if store.isReadOnlyDemoSession {
                Button {
                    onTriggerSaveAndShare()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 13, weight: .semibold))
                        Text(exportActionTitle)
                            .font(FolioType.bodySemibold)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(palette.primaryButtonBg)
                    .foregroundStyle(palette.primaryButtonFg)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isSavingExport)
                .accessibilityIdentifier("dial_export_save_share_button")
            } else {
                // Step 3: Restrained 4-Endpoint Editorial Publishing Matrix (WeChat Spread · XHS Split · 4s Reveal MP4 · A5 Bleed PDF)
                VStack(alignment: .leading, spacing: 8) {
                    if let videoURL = readyRevealVideoURL,
                       FileManager.default.fileExists(atPath: videoURL.path)
                    {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.copperAccent)
                            Text("4 秒翻书短片已就绪")
                                .font(FolioType.labelSemibold)
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if let saveVideo = onTriggerSaveRevealVideoToPhotos {
                                Button("存相册") {
                                    saveVideo()
                                }
                                .font(FolioType.micro)
                                .foregroundStyle(palette.copperAccent)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 28)
                                .background(palette.copperFill)
                                .clipShape(Capsule())
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("dial_export_video_save_photos")
                            }
                            if let exportVideo = onTriggerRevealVideoExport {
                                Button("分享") {
                                    exportVideo()
                                }
                                .font(FolioType.micro)
                                .foregroundStyle(palette.primaryText)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 28)
                                .background(palette.surface)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(palette.border, lineWidth: hairline))
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("dial_export_video_reshare")
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(palette.copperFill.opacity(0.62))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(palette.copperStroke, lineWidth: hairline)
                        )
                    }

                    let isCarousel = (store.snapshot.publishMode == .xiaohongshuCarousel)
                    let pageSubtitle: String = {
                        if isCarousel {
                            if let total = resolvedMultiPageTotal, total > 0 {
                                return "\(total) 页 0px 拆页 · 存相册"
                            }
                            return "逐页 0px 拆页 · 存相册"
                        }
                        switch store.snapshot.publishMode {
                        case .artboardPoster: return "1 张高清画报 · 存相册"
                        case .momentsGrid: return "\(max(1, store.snapshot.plannedMomentsCells().count)) 张九宫格 · 存相册"
                        case .longFormZine: return "1 张成品长图 · 存相册"
                        case .xiaohongshuCarousel: return "逐页 0px 拆页 · 存相册"
                        }
                    }()

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 8),
                            GridItem(.flexible(), spacing: 8),
                        ],
                        spacing: 8
                    ) {
                        publishEndpointTile(
                            title: isCarousel ? "微信跨页整图" : "直接分享成片",
                            subtitle: isCarousel ? "跨页不拆半 · 2400px" : "Display P3 · 系统分享",
                            iconName: isCarousel ? "rectangle.split.2x1" : "square.and.arrow.up",
                            emphasized: false,
                            identifier: "dial_export_direct_share_button"
                        ) {
                            if isCarousel, let shareWithMode = onTriggerDirectShareWithMode {
                                shareWithMode(.spreadMerged)
                            } else {
                                onTriggerDirectShare()
                            }
                        }

                        publishEndpointTile(
                            title: isCarousel ? "小红书无缝拆页" : "存到系统相册",
                            subtitle: pageSubtitle,
                            iconName: isCarousel ? "rectangle.portrait.on.rectangle.portrait" : "arrow.down.to.line.compact",
                            emphasized: true,
                            identifier: "dial_export_save_share_button"
                        ) {
                            onTriggerSaveAndShare()
                        }

                        publishEndpointTile(
                            title: "4 秒翻书短片",
                            subtitle: "9:16 竖屏 · 离线 MP4",
                            iconName: "film",
                            emphasized: false,
                            identifier: "dial_export_reveal_video_button"
                        ) {
                            onTriggerRevealVideoExport?()
                        }

                        publishEndpointTile(
                            title: "A5 印刷 PDF",
                            subtitle: "300dpi · +3mm 出血",
                            iconName: "doc.richtext",
                            emphasized: false,
                            identifier: "dial_export_print_pdf_button"
                        ) {
                            onTriggerPrintPDFExport?()
                        }
                    }
                    .disabled(isSavingExport)
                    .opacity(isSavingExport ? 0.60 : 1.0)
                }
            }

            // Row 2: Single calm editor-in-chief caption (zero 3-way template switcher, zero social clichés)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.88)) {
                            isCaptionExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text("刊记")
                                .font(FolioType.labelSemibold)
                                .foregroundStyle(palette.primaryText)
                            Text(currentCaption.replacingOccurrences(of: "\n", with: " "))
                                .font(FolioType.micro)
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                            Image(systemName: isCaptionExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.secondaryText)
                        }
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("export_caption_collapse_toggle")

                    Button {
                        onCopyCaption()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: copiedCaptionRecently ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 11, weight: .semibold))
                            Text(copiedCaptionRecently ? "已复制" : "复制")
                                .font(FolioType.labelSemibold)
                        }
                        .padding(.horizontal, 11)
                        .frame(minHeight: 32)
                        .background(copiedCaptionRecently ? palette.emeraldFill : palette.ghostButtonBg)
                        .foregroundStyle(copiedCaptionRecently ? palette.emeraldText : palette.primaryText)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if isCaptionExpanded {
                    Text(currentCaption.replacingOccurrences(of: "\n\n", with: " · ").replacingOccurrences(of: "\n", with: " "))
                        .font(FolioType.micro)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("export_prepared_caption_preview")
                        .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private func publishEndpointTile(
        title: String,
        subtitle: String,
        iconName: String,
        emphasized: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            FolioHaptics.trigger(.detent)
            action()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: iconName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(emphasized ? palette.primaryButtonFg : palette.copperAccent)
                    Text(title)
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(emphasized ? palette.primaryButtonFg : palette.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.86)
                    Spacer(minLength: 0)
                }

                Text(subtitle)
                    .font(FolioType.micro)
                    .monospacedDigit()
                    .foregroundStyle(
                        emphasized
                            ? palette.primaryButtonFg.opacity(0.76)
                            : palette.secondaryText
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
            }
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(emphasized ? palette.primaryButtonBg : palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(emphasized ? Color.clear : palette.border, lineWidth: hairline)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private var exportUnitLabel: String {
        switch store.snapshot.publishMode {
        case .artboardPoster: return "张画报"
        case .xiaohongshuCarousel: return "页画刊"
        case .momentsGrid: return "张"
        case .longFormZine: return "张长图"
        }
    }

    private var exportActionTitle: String {
        if store.isReadOnlyDemoSession {
            return "用我的照片开始付印"
        }
        switch store.snapshot.publishMode {
        case .artboardPoster:
            return "存到相册 · 1 张画报"
        case .xiaohongshuCarousel:
            if let total = resolvedMultiPageTotal, total > 0 {
                return "存到相册 · \(total) 页画刊"
            }
            return "存到相册 · 编排中"
        case .momentsGrid:
            let count = max(1, store.snapshot.plannedMomentsCells().count)
            return "存到相册 · \(count) 张九宫格"
        case .longFormZine:
            return "存到相册 · 1 张长图"
        }
    }

    // MARK: - Contextual State A: Photo Selected Bar (`钉主角 · 换一张 · 构图 · 旁注 · 微调`)
    // When `isFramingPhoto == true`, switches to restrained 3-pill darkroom framing bar (`自动 · 保全图 · 完成`).

    private func selectedPhotoContextPanel(token: String) -> some View {
        let isPinned = (store.snapshot.userLockedCoverToken == token)
        let currentNote = draft.notesByAssetToken[token] ?? ""
        let framing = draft.framingOverride(for: token)
        let supportsInFrameFraming = (store.snapshot.publishMode == .artboardPoster || store.snapshot.publishMode == .xiaohongshuCarousel)

        return Group {
            if isFramingPhoto && supportsInFrameFraming {
                framingControlPanel(token: token, framing: framing)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        photoActionButton(
                            title: isPinned ? "取消钉选" : "钉主角",
                            icon: isPinned ? "pin.slash.fill" : "pin.fill",
                            highlighted: isPinned
                        ) {
                            if isPinned {
                                FolioHaptics.trigger(.detent)
                                store.unpinArtboardHero()
                                onShowToast("已取消钉选，恢复自动选片")
                            } else {
                                FolioHaptics.trigger(.detent)
                                store.pinArtboardHero(assetToken: token)
                                onShowToast("已钉选为本刊主角")
                            }
                        }
                        .accessibilityIdentifier("photo_context_pin_hero_button")

                        photoActionButton(
                            title: "换一张",
                            icon: "arrow.left.arrow.right",
                            highlighted: isShowingPhotoSwapStrip
                        ) {
                            if replacementCandidates.isEmpty {
                                onOpenUnselectedPool()
                            } else {
                                withAnimation(reduceMotion ? .none : .easeOut(duration: 0.16)) {
                                    isShowingPhotoSwapStrip.toggle()
                                }
                            }
                        }

                        if supportsInFrameFraming {
                            photoActionButton(
                                title: framing.mode == .fitWhole ? "全图" : "构图",
                                icon: "crop",
                                highlighted: framing.mode != .auto
                            ) {
                                FolioHaptics.trigger(.detent)
                                isShowingPhotoSwapStrip = false
                                withAnimation(reduceMotion ? .none : .easeOut(duration: 0.16)) {
                                    isFramingPhoto = true
                                }
                            }
                            .accessibilityIdentifier("photo_context_framing_button")
                        }

                        if usesNativeArtboardFilmDial {
                            photoActionButton(
                                title: currentNote.isEmpty ? "旁注" : "改旁注",
                                icon: "text.bubble",
                                highlighted: !currentNote.isEmpty
                            ) {
                                inlineTextDraft = currentNote
                                withAnimation(reduceMotion ? .none : .easeOut(duration: 0.16)) {
                                    inlineTextSlot = .photoNote(assetToken: token)
                                }
                            }
                        }

                        photoActionButton(
                            title: "微调",
                            icon: "slider.horizontal.3",
                            highlighted: false
                        ) {
                            onOpenDarkroom(token)
                        }

                        Button {
                            withAnimation(reduceMotion ? .none : .easeOut(duration: 0.16)) {
                                isShowingPhotoSwapStrip = false
                                isFramingPhoto = false
                                selectedPhotoToken = nil
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.secondaryText)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("退出照片选中态")
                    }

                    if isShowingPhotoSwapStrip && !replacementCandidates.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(replacementCandidates.prefix(12), id: \.assetToken) { candidate in
                                    Button {
                                        FolioHaptics.trigger(.detent)
                                        onReplacePhoto(token, candidate.assetToken)
                                        isShowingPhotoSwapStrip = false
                                    } label: {
                                        if let img = LocalAssetStore.shared.loadDisplayUIImage(for: candidate.assetToken, tier: .analysis) {
                                            Image(uiImage: img)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 48, height: 48)
                                                .clipped()
                                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                        .stroke(palette.border, lineWidth: hairline)
                                                )
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }
    }

    private func framingControlPanel(token: String, framing: ArtboardPhotoFramingOverride) -> some View {
        let statusHint: String = {
            switch framing.mode {
            case .auto: return "自动护脸裁切 · 铜框内单指拖动可改焦点"
            case .fitWhole: return "已保全图不裁切 · 拖动画面可切回自定焦点"
            case .customFocus: return "已自定焦点 · 点「自动」一键归位"
            }
        }()

        return VStack(alignment: .leading, spacing: 10) {
            Text(statusHint)
                .font(FolioType.micro)
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
                .padding(.horizontal, 2)

            HStack(spacing: 10) {
                framingModeCapsule(
                    title: "自动",
                    isSelected: framing.mode == .auto,
                    identifier: "framing_pill_auto"
                ) {
                    FolioHaptics.trigger(.detent)
                    store.setPhotoFraming(.auto, forAssetToken: token)
                }

                framingModeCapsule(
                    title: "保全图",
                    isSelected: framing.mode == .fitWhole,
                    identifier: "framing_pill_fit_whole"
                ) {
                    FolioHaptics.trigger(.detent)
                    store.setPhotoFraming(.fitWhole, forAssetToken: token)
                }

                Button {
                    FolioHaptics.trigger(.detent)
                    withAnimation(reduceMotion ? .none : .easeOut(duration: 0.16)) {
                        isFramingPhoto = false
                    }
                } label: {
                    Text("完成")
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(palette.primaryButtonFg)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(palette.primaryButtonBg)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("framing_pill_done")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .accessibilityIdentifier("framing_control_panel")
    }

    private func framingModeCapsule(
        title: String,
        isSelected: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(isSelected ? FolioType.labelSemibold : FolioType.label)
                .foregroundStyle(isSelected ? palette.copperAccent : palette.primaryText)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isSelected ? palette.copperFill : palette.surface.opacity(0.75))
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(isSelected ? palette.copperAccent : palette.border, lineWidth: isSelected ? 1.2 : hairline)
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func photoActionButton(
        title: String,
        icon: String,
        highlighted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                Text(title)
                    .font(FolioType.micro)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(highlighted ? palette.copperFill : palette.surface.opacity(0.65))
            .foregroundStyle(highlighted ? palette.copperAccent : palette.primaryText)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(highlighted ? palette.copperAccent : palette.border, lineWidth: highlighted ? 1.1 : hairline)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Contextual State B: IME-Safe Keyboard-Docked Inline Text Editor

    private func inlineKeyboardTextBar(slot: FolioInlineTextSlot) -> some View {
        let primaryUIColor: UIColor = palette.isDark
            ? UIColor(red: 0.957, green: 0.949, blue: 0.929, alpha: 1.0)
            : UIColor(red: 0.102, green: 0.098, blue: 0.094, alpha: 1.0)
        let placeholderUIColor: UIColor = palette.isDark
            ? UIColor(red: 0.659, green: 0.643, blue: 0.620, alpha: 1.0)
            : UIColor(red: 0.400, green: 0.373, blue: 0.345, alpha: 1.0)

        return VStack(alignment: .leading, spacing: 10) {
            if slot == .posterTitle && !suggestedTitles.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestedTitles.prefix(3), id: \.self) { cand in
                            Button {
                                FolioHaptics.trigger(.detent)
                                inlineTextDraft = cand
                                onCommitInlineText(slot, cand)
                                inlineTextSlot = nil
                            } label: {
                                Text(cand)
                                    .font(FolioType.label)
                                    .foregroundStyle(palette.primaryText)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 34)
                                    .background(palette.surface.opacity(0.88))
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(palette.border, lineWidth: hairline))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HStack(spacing: 6) {
                Button("取消") {
                    FolioHaptics.trigger(.detent)
                    onCancelInlineText()
                }
                .font(FolioType.label)
                .foregroundStyle(palette.secondaryText)
                .padding(.horizontal, 8)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityIdentifier("inline_text_cancel_button")

                FolioIMESafeTextField(
                    text: $inlineTextDraft,
                    placeholder: slot.placeholder,
                    isFocused: isInlineFieldFocused,
                    textColor: primaryUIColor,
                    placeholderColor: placeholderUIColor,
                    onCommit: { finalText in
                        onCommitInlineText(slot, finalText)
                        inlineTextSlot = nil
                    },
                    onMarkingChanged: { marking in
                        isInlineTextMarkingIME = marking
                    }
                )
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(
                            isInlineFieldFocused ? palette.copperAccent : palette.copperStroke,
                            lineWidth: isInlineFieldFocused ? 1.2 : 1.0
                        )
                )

                if !inlineTextDraft.isEmpty {
                    Button {
                        FolioHaptics.trigger(.detent)
                        inlineTextDraft = ""
                        onCommitInlineText(slot, "")
                        inlineTextSlot = nil
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                            .frame(width: 44, height: 44)
                            .background(palette.surface.opacity(0.75))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(palette.border, lineWidth: hairline)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空并移除文字")
                }

                Button("完成") {
                    FolioHaptics.trigger(.detent)
                    if isInlineTextMarkingIME {
                        // Force-end IME composition cleanly before committing
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                    onCommitInlineText(slot, inlineTextDraft)
                    inlineTextSlot = nil
                }
                .font(FolioType.bodySemibold)
                .foregroundStyle(palette.primaryButtonFg)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(palette.primaryButtonBg)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityIdentifier("inline_text_done_button")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: - Progressive Fast Film-Stock Thumbnails (144–180px Downsampled Source; Raw + Selected First, Then Remaining 4 One-by-One)

    private func loadFilmStockThumbnails() async {
        guard let token = heroReferenceToken else {
            filmThumbnails = [:]
            legacyPresetThumbnails = [:]
            filmThumbLoadKey = nil
            filmThumbLoadFailed = false
            return
        }
        let targetPx = min(180, max(144, Int((54.0 * max(2.0, displayScale)).rounded())))
        let assetFP = FolioOutputIdentity.assetFingerprint(for: token)
        let key = "\(store.snapshot.tripId)|\(token)|\(assetFP)|\(targetPx)|\(usesNativeArtboardFilmDial ? "native" : "legacy")|v1"
        if filmThumbLoadKey == key && (usesNativeArtboardFilmDial ? filmThumbnails.count >= ArtboardFilmLUT.flagshipStocks.count + 1 : legacyPresetThumbnails.count >= DarkroomPreset.allCases.count) {
            return
        }
        filmThumbLoadKey = key
        filmThumbLoadFailed = false

        // Decode & downsample ONE small local source image (144–180px) off the main thread
        let smallBaseCG: CGImage? = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            if let url = LocalAssetStore.shared.fileURL(for: token),
               let downsampled = LocalAssetStore.downsampleImage(at: url, maxPixelSize: targetPx)
            {
                return downsampled
            }
            if let analysisCG = LocalAssetStore.shared.loadDownsampledCGImage(for: token, tier: .analysis) {
                return LocalAssetStore.scaleDownCGImage(analysisCG, maxPixelSize: targetPx) ?? analysisCG
            }
            return nil
        }.value

        guard !Task.isCancelled, filmThumbLoadKey == key else { return }
        guard let baseCG = smallBaseCG else {
            filmThumbLoadFailed = true
            return
        }

        let rawUI = UIImage(cgImage: baseCG)
        if !usesNativeArtboardFilmDial {
            legacyPresetThumbnails[.original] = rawUI
            let activePreset = store.snapshot.activeOneTapPreset
            let orderedPresets: [DarkroomPreset] = {
                var rest = DarkroomPreset.allCases.filter { $0 != .original && $0 != activePreset }
                if activePreset != .original {
                    rest.insert(activePreset, at: 0)
                }
                return rest
            }()
            for preset in orderedPresets {
                guard !Task.isCancelled, filmThumbLoadKey == key else { return }
                let graded = await Task.detached(priority: .userInitiated) { () -> UIImage in
                    let cg = DarkroomRenderer.shared.renderGradedCGImage(
                        source: baseCG,
                        grade: preset.baseGrade,
                        isMonochrome: preset.isMonochrome
                    )
                    return UIImage(cgImage: cg)
                }.value
                guard !Task.isCancelled, filmThumbLoadKey == key else { return }
                legacyPresetThumbnails[preset] = graded
            }
            return
        }

        // Native film stocks: publish RAW immediately, then priority-render active stock first, then remaining 4 one-by-one!
        filmThumbnails["raw"] = rawUI
        let selectedLUT = activeFilmLUT.canonicalFlagshipStock
        let orderedLUTs: [ArtboardFilmLUT] = {
            var list = ArtboardFilmLUT.flagshipStocks.filter { $0 != selectedLUT }
            list.insert(selectedLUT, at: 0)
            return list
        }()

        for lut in orderedLUTs {
            guard !Task.isCancelled, filmThumbLoadKey == key else { return }
            let gradedUI = await Task.detached(priority: .userInitiated) { () -> UIImage in
                let previewGrade = ArtboardPhotoGrade(
                    lut: lut,
                    lutIntensity: 0.90,
                    lutStrengthScale: 1.0,
                    proMistBloom: 0.14,
                    agxRollOff: 0.28,
                    halation: lut == .cinema2383TealAmber ? 0.30 : nil,
                    halationThreshold: lut == .cinema2383TealAmber ? 0.72 : nil,
                    grain: lut == .ilfordHP5Darkroom ? 0.22 : 0.08
                )
                let graded = ArtboardNativeRenderer.shared.applyGrade(
                    previewGrade,
                    to: baseCG,
                    cacheKeyPrefix: "dial_thumb_v1_\(token)_\(targetPx)_\(lut.rawValue)",
                    renderScale: 1.0
                )
                return UIImage(cgImage: graded)
            }.value
            guard !Task.isCancelled, filmThumbLoadKey == key else { return }
            filmThumbnails[lut.rawValue] = gradedUI
        }
    }
}

/// Clean gallery-grade secondary sheet for specialized layouts (小票单 / 拍立得 / 胶片印样 / 萌宠记 / 标本陈列 / 双联画册...)
/// and 3 tactile rounded paper tone swatch cards.
public struct FolioMoreLayoutsSheet: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let onRequestCustomCompose: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        onRequestCustomCompose: (() -> Void)? = nil
    ) {
        self.store = store
        self.palette = palette
        self.onRequestCustomCompose = onRequestCustomCompose
    }

    private var hairline: CGFloat { 1.0 / max(1.0, displayScale) }
    private var draft: RealPhotoArtboardDraft { store.snapshot.resolvedArtboardDraft() }

    private var longTailLayouts: [RealPhotoArtboardLayoutKind] {
        let flagshipSet = Set(FolioStylePack.allCases.map(\.primaryLayout))
        return RealPhotoArtboardLayoutKind.allCases.filter { !flagshipSet.contains($0) }
    }

    private func layoutIconName(for kind: RealPhotoArtboardLayoutKind) -> String {
        switch kind {
        case .polaroidNote: return "photo.on.rectangle.angled"
        case .contactSheet: return "film"
        case .typologyGrid: return "square.grid.2x2"
        case .editorialDiptych: return "rectangle.split.2x1"
        case .fromStart: return "clock.arrow.circlepath"
        case .magazinePage: return "book.pages"
        case .thisMoment: return "sparkles.rectangle.stack"
        case .coverBleed, .atmosphericPlate, .colorField, .cinemaSequence:
            return "rectangle.portrait"
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            FolioSheetHeader(
                title: "更多版式与相纸",
                subtitle: "挑选相纸底色或特色构图",
                palette: palette,
                onDismiss: { dismiss() }
            )

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    // Section 1: 3 Tactile Rounded Paper Swatch Cards
                    VStack(alignment: .leading, spacing: 10) {
                        Text("相纸底色")
                            .font(FolioType.micro)
                            .tracking(FolioType.microTracking)
                            .foregroundStyle(palette.secondaryText)

                        let moods: [(idx: Int, name: String, desc: String, color: Color, isDarkSwatch: Bool)] = [
                            (0, "温润棉纸", "自然暖白", palette.paperSwatchWarm, false),
                            (1, "画廊素白", "清透留白", palette.paperSwatchAiry, false),
                            (2, "深邃暗房", "低明高对比", palette.paperSwatchDarkroom, true),
                        ]
                        HStack(spacing: 10) {
                            ForEach(moods, id: \.idx) { mood in
                                let selected = (draft.toneVariantIndex % 3) == mood.idx
                                Button {
                                    FolioHaptics.trigger(.detent)
                                    store.setArtboardToneVariant(mood.idx)
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        ZStack(alignment: .topTrailing) {
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(mood.color)
                                                .frame(height: 44)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                        .stroke(
                                                            mood.isDarkSwatch ? Color.white.opacity(0.16) : Color.black.opacity(0.10),
                                                            lineWidth: hairline
                                                        )
                                                )

                                            if selected {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.system(size: 14, weight: .semibold))
                                                    .foregroundStyle(palette.copperAccent)
                                                    .padding(6)
                                            }
                                        }

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(mood.name)
                                                .font(FolioType.labelSemibold)
                                                .foregroundStyle(selected ? palette.copperAccent : palette.primaryText)
                                                .lineLimit(1)
                                            Text(mood.desc)
                                                .font(FolioType.micro)
                                                .foregroundStyle(palette.secondaryText)
                                                .lineLimit(1)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(10)
                                    .background(selected ? palette.copperFill : palette.surface)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(selected ? palette.copperAccent : palette.border, lineWidth: selected ? 1.2 : hairline)
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("more_layouts_paper_\(mood.idx)")
                            }
                        }
                    }

                    // Section 2: Clean 2-Column Gallery Layout Grid
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("更多特色版式")
                                .font(FolioType.micro)
                                .tracking(FolioType.microTracking)
                                .foregroundStyle(palette.secondaryText)
                            Spacer()
                            Text(String(format: "%02d LAYOUTS", longTailLayouts.count))
                                .font(FolioType.mono)
                                .monospacedDigit()
                                .foregroundStyle(palette.secondaryText)
                        }

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(longTailLayouts) { kind in
                                let selected = (draft.stylePack == nil && draft.layoutKind == kind)
                                Button {
                                    FolioHaptics.trigger(.detent)
                                    store.setArtboardLayoutKind(kind)
                                    dismiss()
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Image(systemName: layoutIconName(for: kind))
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundStyle(selected ? palette.copperAccent : palette.secondaryText)
                                            Spacer()
                                            if selected {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.system(size: 14, weight: .semibold))
                                                    .foregroundStyle(palette.copperAccent)
                                            }
                                        }

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(kind.displayTitle)
                                                .font(FolioType.bodySemibold)
                                                .foregroundStyle(selected ? palette.copperAccent : palette.primaryText)
                                                .lineLimit(1)
                                            Text(kind.subtitle)
                                                .font(FolioType.micro)
                                                .foregroundStyle(palette.secondaryText)
                                                .lineLimit(2)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                                    .padding(13)
                                    .background(selected ? palette.copperFill : palette.surface)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(selected ? palette.copperAccent : palette.border, lineWidth: selected ? 1.2 : hairline)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if let onRequestCustomCompose {
                        Button {
                            FolioHaptics.trigger(.detent)
                            dismiss()
                            onRequestCustomCompose()
                        } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle()
                                        .fill(palette.copperFill)
                                        .frame(width: 34, height: 34)
                                    Image(systemName: "wand.and.stars")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(palette.copperAccent)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("自由构图重排")
                                        .font(FolioType.bodySemibold)
                                        .foregroundStyle(palette.primaryText)
                                    Text("写一句想要的画面感觉，保留已钉主角")
                                        .font(FolioType.micro)
                                        .foregroundStyle(palette.secondaryText)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.secondaryText)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(palette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(palette.border, lineWidth: hairline)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
        }
        .background(palette.canvas.ignoresSafeArea())
        .accessibilityIdentifier("more_layouts_sheet")
    }
}
#endif
