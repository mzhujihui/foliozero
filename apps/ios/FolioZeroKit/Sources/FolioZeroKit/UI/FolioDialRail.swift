import Foundation
import SwiftUI

/// The 4 fixed darkroom dial tabs on the bottom brushed-aluminum rail.
public enum FolioDialTab: String, CaseIterable, Identifiable, Sendable {
    case style
    case film
    case text
    case export

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .style: return fzL("dial.tab.style")
        case .film: return fzL("dial.tab.film")
        case .text: return fzL("dial.tab.text")
        case .export: return fzL("dial.tab.export")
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

/// Pure presentation state for the Export panel's 3-tier living human caption bar.
public struct FolioExportCaptionPresentation: Equatable, Sendable {
    public let style: MomentsCopyStyle
    public let displayText: String
    public let showsCopyButton: Bool
    public let showsNoneCaptionHint: Bool
    public let preservesUserCustomCaption: Bool

    public static func resolve(
        style: MomentsCopyStyle,
        generatedCaption: String,
        userCustomCaption: String?
    ) -> FolioExportCaptionPresentation {
        let trimmedCustom = userCustomCaption?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hasCustom = !trimmedCustom.isEmpty
        if style == .whitespace {
            return FolioExportCaptionPresentation(
                style: style,
                displayText: "",
                showsCopyButton: false,
                showsNoneCaptionHint: true,
                preservesUserCustomCaption: hasCustom
            )
        }
        let text = hasCustom ? trimmedCustom : generatedCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        return FolioExportCaptionPresentation(
            style: style,
            displayText: text,
            showsCopyButton: !text.isEmpty,
            showsNoneCaptionHint: false,
            preservesUserCustomCaption: hasCustom
        )
    }
}

/// Pure presentation contract for P0-2 Export HUD & Permanent 4-Endpoint Export Panel (platform-independent for unit tests).
public struct FolioExportPanelPresentation: Equatable, Sendable {
    /// Minimum delay before showing the bottom non-blocking copper progress rail so <=200ms quick saves never flash.
    public static let fastSaveSuppressionDelayNanoseconds: UInt64 = 200_000_000

    public let showsFailureFallback: Bool
    public let showsReadOnlyDemoCTA: Bool
    public let showsInlineSavedReceipt: Bool

    public static func resolve(
        hasFailure: Bool,
        showExportFeedback: Bool,
        hasSavedCurrentExport: Bool,
        isReadOnlyDemo: Bool
    ) -> FolioExportPanelPresentation {
        if hasFailure {
            return FolioExportPanelPresentation(
                showsFailureFallback: true,
                showsReadOnlyDemoCTA: false,
                showsInlineSavedReceipt: false
            )
        }
        if isReadOnlyDemo {
            return FolioExportPanelPresentation(
                showsFailureFallback: false,
                showsReadOnlyDemoCTA: true,
                showsInlineSavedReceipt: false
            )
        }
        return FolioExportPanelPresentation(
            showsFailureFallback: false,
            showsReadOnlyDemoCTA: false,
            showsInlineSavedReceipt: showExportFeedback && hasSavedCurrentExport
        )
    }

    public static func shouldShowNonBlockingExportRail(
        isSavingExport: Bool,
        delayElapsed: Bool
    ) -> Bool {
        isSavingExport && delayElapsed
    }
}

/// Strictly bound receipt view-model for the inline emerald "Saved to Photos" banner.
/// Reads ONLY from the confirmed `SavedExportRecord` matching the save binding (never from a transient
/// `.spreadMerged` direct-share bundle), preventing count and file cross-contamination.
public struct FolioExportSavedReceiptPresentation: Equatable, Sendable {
    public let savedCount: Int
    public let unitLabel: String
    public let fileURLs: [URL]

    public static func resolve(
        savedRecord: SavedExportRecord?,
        expectedSaveBinding: ExportBindingKey
    ) -> FolioExportSavedReceiptPresentation? {
        guard let savedRecord, savedRecord.matches(binding: expectedSaveBinding) else {
            return nil
        }
        return FolioExportSavedReceiptPresentation(
            savedCount: savedRecord.savedCount,
            unitLabel: savedRecord.unitLabel,
            fileURLs: savedRecord.fileURLs
        )
    }
}

/// Pure source-of-truth resolver for inline text editing when a user taps a rendered text node on stage.
/// Reads strictly from the authoritative `RealPhotoArtboardDraft` instead of the rendered canvas string,
/// preventing auto-composed prefixes (e.g. `"2026.05.14  ·  京都"` or `"摄影  ·  记辉"`) from being written back as duplicates.
public enum FolioStageTextDraftResolver {
    public static func resolveInitialDraft(
        for target: ArtboardEditableTextTarget,
        draft: RealPhotoArtboardDraft,
        narrativeAnchor: String? = nil
    ) -> String {
        switch target {
        case .posterTitle:
            if let custom = draft.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
                return custom
            }
            if draft.hideAutoTitle {
                return ""
            }
            return narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        case .photoNote(let token):
            return draft.notesByAssetToken[token] ?? ""
        case .footNote:
            return draft.customFootNote ?? ""
        case .colophonDedication:
            return draft.colophonDedication ?? ""
        case .colophonAuthor:
            return draft.colophonAuthor ?? ""
        }
    }
}

#if canImport(UIKit)
import UIKit

/// Inline keyboard-docked text editing target (replaces the old 230pt sheet).
public enum FolioInlineTextSlot: Equatable, Identifiable, Sendable {
    case posterTitle
    case photoNote(assetToken: String)
    case footNote
    case postCaption
    case colophonDedication
    case colophonAuthor

    public var id: String {
        switch self {
        case .posterTitle: return "poster_title"
        case .photoNote(let token): return "photo_note_\(token)"
        case .footNote: return "foot_note"
        case .postCaption: return "post_caption"
        case .colophonDedication: return "colophon_dedication"
        case .colophonAuthor: return "colophon_author"
        }
    }

    public var placeholder: String {
        switch self {
        case .posterTitle: return fzL("dial.text.placeholder.title")
        case .photoNote: return fzL("dial.text.placeholder.note")
        case .footNote: return fzL("dial.text.placeholder.footnote")
        case .postCaption: return fzL("dial.text.placeholder.caption")
        case .colophonDedication: return fzL("dial.text.placeholder.dedication")
        case .colophonAuthor: return fzL("dial.text.placeholder.author")
        }
    }

    public var label: String {
        switch self {
        case .posterTitle: return fzL("dial.text.slot.title")
        case .photoNote: return fzL("dial.text.slot.note")
        case .footNote: return fzL("dial.text.slot.footnote")
        case .postCaption: return fzL("dial.text.slot.caption")
        case .colophonDedication: return fzL("dial.text.slot.dedication")
        case .colophonAuthor: return fzL("dial.text.slot.author")
        }
    }
}

/// Concise monospaced proprietary film-stock codes for the Vernier readout (e.g. `FZ-01 · 86`).
public extension ArtboardFilmLUT {
    var dialShortCode: String {
        switch self {
        case .fz01CleanNeg: return "FZ-01"
        case .fz06DaylightPorcelain: return "FZ-06"
        case .fz02WarmSkin: return "FZ-02"
        case .fz03SilverHalide: return "FZ-03"
        case .fz04AiryMist: return "FZ-04"
        case .fz05DarkroomMono: return "FZ-BW"
        }
    }

    var dialBaseName: String {
        switch self {
        case .fz01CleanNeg: return fzL("film.fz01.short")
        case .fz06DaylightPorcelain: return fzL("film.fz06.short")
        case .fz02WarmSkin: return fzL("film.fz02.short")
        case .fz03SilverHalide: return fzL("film.fz03.short")
        case .fz04AiryMist: return fzL("film.fz04.short")
        case .fz05DarkroomMono: return fzL("film.fz05.short")
        }
    }

    var dialShortName: String {
        switch self {
        case .fz01CleanNeg: return fzL("film.fz01.numbered")
        case .fz06DaylightPorcelain: return fzL("film.fz06.numbered")
        case .fz02WarmSkin: return fzL("film.fz02.numbered")
        case .fz03SilverHalide: return fzL("film.fz03.numbered")
        case .fz04AiryMist: return fzL("film.fz04.numbered")
        case .fz05DarkroomMono: return fzL("film.fz05.numbered")
        }
    }

    var dialSwatchLabel: String {
        switch self {
        case .fz01CleanNeg: return fzL("film.fz01.swatch")
        case .fz06DaylightPorcelain: return fzL("film.fz06.swatch")
        case .fz02WarmSkin: return fzL("film.fz02.swatch")
        case .fz03SilverHalide: return fzL("film.fz03.swatch")
        case .fz04AiryMist: return fzL("film.fz04.swatch")
        case .fz05DarkroomMono: return fzL("film.fz05.swatch")
        }
    }

    /// Best matching legacy `DarkroomPreset` for Modes that use `DarkroomRenderer` (Moments Grid / Long Zine).
    var mappedLegacyPreset: DarkroomPreset {
        switch self {
        case .fz01CleanNeg: return .portraCool
        case .fz06DaylightPorcelain: return .portraCool
        case .fz02WarmSkin: return .kyotoGold
        case .fz03SilverHalide: return .kyotoGold
        case .fz04AiryMist: return .softMist
        case .fz05DarkroomMono: return .silverMono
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
    public let onTriggerDesktopMockupExport: (() -> Void)?
    public let readyRevealVideoURL: URL?
    @Binding public var revealVideoIncludePaperAudio: Bool
    @Binding public var revealVideoIncludeMicroStamp: Bool
    public let onTriggerRepeatSave: () -> Void
    public let onRetryExport: () -> Void
    public let onOpenShareSheet: () -> Void
    public let onOpenSavedReceiptShareSheet: (() -> Void)?
    public let onCopyCaption: () -> Void
    public let onEditPostCaption: (() -> Void)?
    public let onSelectCopyStyle: (MomentsCopyStyle) -> Void
    public let onOpenPrivacy: () -> Void
    public let onOpenSystemSettings: () -> Void
    public let onOpenUnselectedPool: () -> Void
    public let onShowToast: (String) -> Void
    public let onLiveFilmIntensityChange: ((Double?) -> Void)?
    public let onOriginalComparePressingChanged: ((Bool) -> Void)?
    public let resolvedMultiPageTotal: Int?
    public let containerWidth: CGFloat
    public let externalInlineCommitNonce: UInt64
    @Binding public var isShowingPhotoSwapStrip: Bool

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var tabIndicatorNamespace

    @State private var isInlineFieldFocused: Bool = false
    @State private var isInlineTextMarkingIME: Bool = false
    @State private var localInlineCommitNonce: UInt64 = 0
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
    @State private var isPressingOriginalEye: Bool = false

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        activeTab: Binding<FolioDialTab?>,
        selectedPhotoToken: Binding<String?>,
        isFramingPhoto: Binding<Bool> = .constant(false),
        isShowingPhotoSwapStrip: Binding<Bool> = .constant(false),
        inlineTextSlot: Binding<FolioInlineTextSlot?>,
        inlineTextDraft: Binding<String>,
        externalInlineCommitNonce: UInt64 = 0,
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
        onTriggerDesktopMockupExport: (() -> Void)? = nil,
        readyRevealVideoURL: URL? = nil,
        revealVideoIncludePaperAudio: Binding<Bool> = .constant(true),
        revealVideoIncludeMicroStamp: Binding<Bool> = .constant(true),
        onTriggerRepeatSave: @escaping () -> Void,
        onRetryExport: @escaping () -> Void = {},
        onOpenShareSheet: @escaping () -> Void,
        onOpenSavedReceiptShareSheet: (() -> Void)? = nil,
        onCopyCaption: @escaping () -> Void,
        onEditPostCaption: (() -> Void)? = nil,
        onSelectCopyStyle: @escaping (MomentsCopyStyle) -> Void,
        onOpenPrivacy: @escaping () -> Void,
        onOpenSystemSettings: @escaping () -> Void,
        onOpenUnselectedPool: @escaping () -> Void,
        onShowToast: @escaping (String) -> Void,
        onLiveFilmIntensityChange: ((Double?) -> Void)? = nil,
        onOriginalComparePressingChanged: ((Bool) -> Void)? = nil
    ) {
        self.store = store
        self.palette = palette
        _activeTab = activeTab
        _selectedPhotoToken = selectedPhotoToken
        _isFramingPhoto = isFramingPhoto
        _isShowingPhotoSwapStrip = isShowingPhotoSwapStrip
        _inlineTextSlot = inlineTextSlot
        _inlineTextDraft = inlineTextDraft
        self.externalInlineCommitNonce = externalInlineCommitNonce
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
        self.onTriggerDesktopMockupExport = onTriggerDesktopMockupExport
        self.readyRevealVideoURL = readyRevealVideoURL
        _revealVideoIncludePaperAudio = revealVideoIncludePaperAudio
        _revealVideoIncludeMicroStamp = revealVideoIncludeMicroStamp
        self.onTriggerRepeatSave = onTriggerRepeatSave
        self.onRetryExport = onRetryExport
        self.onOpenShareSheet = onOpenShareSheet
        self.onOpenSavedReceiptShareSheet = onOpenSavedReceiptShareSheet
        self.onCopyCaption = onCopyCaption
        self.onEditPostCaption = onEditPostCaption
        self.onSelectCopyStyle = onSelectCopyStyle
        self.onOpenPrivacy = onOpenPrivacy
        self.onOpenSystemSettings = onOpenSystemSettings
        self.onOpenUnselectedPool = onOpenUnselectedPool
        self.onShowToast = onShowToast
        self.onLiveFilmIntensityChange = onLiveFilmIntensityChange
        self.onOriginalComparePressingChanged = onOriginalComparePressingChanged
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
        case .artboardPoster, .momentsGrid:
            return true
        case .xiaohongshuCarousel:
            return (store.snapshot.curatedArtboardDeck?.pages.isEmpty == false)
                || RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: store.snapshot)
        case .longFormZine:
            return false
        }
    }

    /// Mode-accurate visible tabs:
    /// - Artboard / Native Multi-page: 流派 · 胶片 · 文字 · 导出
    /// - Legacy Multi-page (<3 photos): 胶片(调色) · 导出
    /// - Moments Grid: 调色 · 导出 (unified 33^3 film LUT dial; reorder stays in canvas)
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
        case (.longFormZine, .style): return fzL("dial.tab.style")
        case (.momentsGrid, .film), (.longFormZine, .film): return fzL("dial.tab.grade")
        case (.xiaohongshuCarousel, .film) where !usesNativeArtboardFilmDial: return fzL("dial.tab.grade")
        default: return tab.title
        }
    }

    /// Flushes any pending debounced VernierRuler intensity into the EXACT project it belonged to (never dropping on switch or leaking to next project).
    private func flushPendingFilmIntensityIfNeeded() {
        filmCommitDebounceTask?.cancel()
        filmCommitDebounceTask = nil
        if let pending = liveFilmStrengthPercent,
           let targetTripId = liveFilmTargetTripId,
           usesNativeArtboardFilmDial
        {
            store.flushPendingFilmIntensity(forTripId: targetTripId, scale: Double(pending) / 100.0)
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
            return "RAW · 0%"
        }
        return "\(activeFilmLUT.dialShortCode) \(activeFilmLUT.dialBaseName) · \(pct)%"
    }

    private var shouldShowQuartzDateToggle: Bool {
        guard store.snapshot.publishMode != .momentsGrid else { return false }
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
        .accessibilityLabel(fzL("dial.dismiss_a11y"))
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
                } else {
                    Rectangle().fill(.thinMaterial)
                }
                Rectangle().fill(palette.dialAluminumTint)
                if palette.isDark {
                    FolioPaperGrainOverlay(palette: palette)
                }
            }
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: 20,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 20,
                    style: .continuous
                )
            )
            .ignoresSafeArea(edges: .bottom)
        )
        .overlay(alignment: .top) {
            // Crisp 0.5pt top specular highlight along the console shoulder
            UnevenRoundedRectangle(
                topLeadingRadius: 20,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 20,
                style: .continuous
            )
            .stroke(palette.dialTopHighlight, lineWidth: 0.5)
            .mask(
                VStack(spacing: 0) {
                    Rectangle().frame(height: 18)
                    Spacer(minLength: 0)
                }
            )
            .allowsHitTesting(false)
        }
        .shadow(
            color: Color.black.opacity(palette.isDark ? 0.34 : 0.06),
            radius: 12,
            x: 0,
            y: -4
        )
        .onChange(of: selectedPhotoToken) { _, newVal in
            if newVal == nil {
                isShowingPhotoSwapStrip = false
                isFramingPhoto = false
            }
        }
        .onAppear {
            store.pendingDialFlushHandler = {
                flushPendingFilmIntensityIfNeeded()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                flushPendingFilmIntensityIfNeeded()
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
            if let expectedSlot = newSlot {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    guard inlineTextSlot == expectedSlot else { return }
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
            (0, fzL("dial.paper.warm"), palette.paperSwatchWarm),
            (1, fzL("dial.paper.airy"), palette.paperSwatchAiry),
            (2, fzL("dial.paper.dark"), palette.paperSwatchDarkroom),
        ]

        let densityOptions: [(density: ArtboardDensity, label: String)] = [
            (.dense, fzL("dial.density.dense")),
            (.balanced, fzL("dial.density.balanced")),
            (.airy, fzL("dial.density.airy")),
        ]
        let currentDensity = draft.resolvedLayoutDensity

        let currentShortMaterial: String = {
            switch activeStylePack {
            case .warmCotton: return fzL("pack.warm_cotton.paper")
            case .daylightPress: return fzL("pack.daylight_press.paper")
            case .darkroomNoir: return fzL("pack.darkroom_noir.paper")
            case .silverScope: return fzL("pack.silver_scope.paper")
            }
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(activeStylePack.displayName)
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Text(currentShortMaterial)
                    .font(FolioType.mono)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)

                Spacer(minLength: 4)

                // Restrained frameless density switcher (copper underline replaces bordered capsules)
                HStack(spacing: 12) {
                    ForEach(densityOptions, id: \.density) { opt in
                        let selected = (currentDensity == opt.density)
                        Button {
                            store.setArtboardLayoutDensity(opt.density)
                        } label: {
                            VStack(spacing: 3) {
                                Text(opt.label)
                                    .font(selected ? FolioType.labelSemibold : FolioType.label)
                                    .foregroundStyle(selected ? palette.copperAccent : palette.secondaryText)
                                Rectangle()
                                    .fill(selected ? palette.copperAccent : Color.clear)
                                    .frame(width: 14, height: 1.5)
                            }
                            .frame(minHeight: 30)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityIdentifier("dial_density_\(opt.density.rawValue)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }

            // 4 Proprietary FolioZero Editions (素棉日刊 / 日光画报 / 暗房黑刊 / 银盐宽幅) — clean 4-slot layout without truncation
            HStack(alignment: .top, spacing: 8) {
                ForEach(FolioStylePack.allCases) { pack in
                    let isSelected = (activeStylePack == pack)
                    let placeholderBg: Color = {
                        if pack.isDarkBackdrop { return palette.studioDeckSurface }
                        if pack == .daylightPress { return Color(red: 0.980, green: 0.976, blue: 0.965) }
                        return palette.paperSwatchWarm
                    }()
                    Button {
                        if activeStylePack != pack {
                            FolioHapticsEngine.shared.triggerEditionSwitch()
                        }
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
                                            .fill(placeholderBg)
                                        VStack(spacing: 3) {
                                            RoundedRectangle(cornerRadius: 1, style: .continuous)
                                                .fill((pack.isDarkBackdrop ? Color.white : Color.black).opacity(0.16))
                                                .frame(width: 26, height: 26)
                                            RoundedRectangle(cornerRadius: 1, style: .continuous)
                                                .fill(palette.copperAccent.opacity(0.65))
                                                .frame(width: 16, height: 2)
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 58)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                                    .stroke(isSelected ? palette.copperAccent : palette.border.opacity(0.65), lineWidth: isSelected ? 1.5 : hairline)
                            )

                            VStack(spacing: 3) {
                                Text(pack.displayName)
                                    .font(isSelected ? FolioType.labelSemibold : FolioType.label)
                                    .foregroundStyle(isSelected ? palette.copperAccent : palette.primaryText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)

                                Rectangle()
                                    .fill(isSelected ? palette.copperAccent : Color.clear)
                                    .frame(width: 16, height: 1.5)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dial_style_pack_\(pack.rawValue)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }

                // Quiet frameless custom layout instruction trigger
                Button {
                    onOpenMoreLayouts()
                } label: {
                    VStack(spacing: 5) {
                        ZStack {
                            RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                                .fill(palette.ghostButtonBg.opacity(0.65))
                            Image(systemName: "wand.and.stars")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(palette.primaryText)
                        }
                        .frame(width: 42, height: 58)

                        VStack(spacing: 3) {
                            Text(fzL("dial.reflow"))
                                .font(FolioType.label)
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                            Color.clear.frame(width: 16, height: 1.5)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dial_style_more_button")
            }
        }
        .padding(.horizontal, FolioChromeLayout.horizontalPadding)
        .padding(.top, 10)
        .padding(.bottom, 8)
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
                Text(fzL("dial.group_grade"))
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(palette.primaryText)
                Text(fzL("dial.group_grade_scope", scopeCount))
                    .font(FolioType.mono)
                    .monospacedDigit()
                    .foregroundStyle(palette.secondaryText)
                Spacer(minLength: 4)
                Button {
                    if let target = heroReferenceToken {
                        onOpenDarkroom(target)
                    }
                } label: {
                    Text(fzL("dial.fine_tune_chevron"))
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(palette.copperAccent)
                        .padding(.horizontal, 4)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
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
                            _ = store.applyOneTapStylePreset(preset)
                        }
                    }
                }
                .padding(.trailing, 16)
            }
            .folioHorizontalEdgeFade(trailing: 18)
        }
        .padding(.horizontal, FolioChromeLayout.horizontalPadding)
        .padding(.top, 8)
        .padding(.bottom, 8)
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

                if !isCompactLayout && isOriginalFilmSelected {
                    Text(fzL("dial.digital_raw"))
                        .font(FolioType.micro)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if filmThumbLoadFailed {
                    Button(fzL("dial.retry_thumbs")) {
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
                                Label(isDateOn ? fzL("dial.date_stamp.turn_off") : fzL("dial.date_stamp.turn_on"), systemImage: isDateOn ? "calendar.badge.checkmark" : "calendar")
                            }
                        }

                        if store.supportsFavoriteFilmActions {
                            if let fav = store.savedFavoriteFilmSetting {
                                Button {
                                    _ = consumePendingFilmIntensityForSave()
                                    if store.applySavedFavoriteFilm() {
                                        onShowToast(fzL("dial.fav_film.applied", fav.shortSummary))
                                    } else {
                                        onShowToast(fzL("dial.fav_film.already"))
                                    }
                                } label: {
                                    Label(fzL("dial.fav_film.apply_menu", fav.shortSummary), systemImage: "bookmark.fill")
                                }
                                Button {
                                    let pending = consumePendingFilmIntensityForSave()
                                    if let saved = store.saveCurrentFilmAsFavorite(pendingIntensityPercent: pending) {
                                        onShowToast(fzL("dial.fav_film.updated", saved.shortSummary))
                                    }
                                } label: {
                                    Label(fzL("dial.fav_film.update_menu"), systemImage: "arrow.triangle.2.circlepath")
                                }
                                Button(role: .destructive) {
                                    store.clearFavoriteFilmSetting()
                                    onShowToast(fzL("dial.fav_film.cleared"))
                                } label: {
                                    Label(fzL("dial.fav_film.clear_menu"), systemImage: "trash")
                                }
                            } else {
                                Button {
                                    let pending = consumePendingFilmIntensityForSave()
                                    if let saved = store.saveCurrentFilmAsFavorite(pendingIntensityPercent: pending) {
                                        onShowToast(fzL("dial.fav_film.saved", saved.shortSummary))
                                    }
                                } label: {
                                    Label(fzL("dial.fav_film.save_menu"), systemImage: "bookmark")
                                }
                            }
                            if store.canUndoFavoriteFilmOverwrite {
                                Button {
                                    if store.undoFavoriteFilmOverwrite(), let restored = store.savedFavoriteFilmSetting {
                                        onShowToast(fzL("dial.fav_film.restored", restored.shortSummary))
                                    }
                                } label: {
                                    Label(fzL("dial.fav_film.undo_change"), systemImage: "arrow.uturn.backward")
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "bookmark")
                                .font(.system(size: 10, weight: .semibold))
                            Text(fzL("dial.fav_film.menu_title"))
                                .font(FolioType.micro)
                                .lineLimit(1)
                        }
                        .foregroundStyle(palette.secondaryText)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 30)
                    }
                    .accessibilityIdentifier("dial_film_compact_menu")
                } else if shouldShowQuartzDateToggle {
                    let isDateOn = draft.isQuartzDateImprintEnabled
                    Button {
                        store.setQuartzDateImprintEnabled(!isDateOn)
                    } label: {
                        HStack(spacing: 4) {
                            Text(isDateOn ? "☑" : "☐")
                                .font(FolioType.monoSemibold)
                            Text(fzL("dial.date_stamp.short"))
                                .font(FolioType.label)
                        }
                        .foregroundStyle(isDateOn ? palette.copperAccent : palette.secondaryText)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 30)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dial_film_quartz_date_toggle")
                    .accessibilityValue(isDateOn ? fzL("common.enabled") : fzL("common.disabled"))
                }

                if onOriginalComparePressingChanged != nil {
                    Image(systemName: isPressingOriginalEye ? "eye.fill" : "eye")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isPressingOriginalEye ? palette.copperAccent : palette.secondaryText)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { _ in
                                    if !isPressingOriginalEye {
                                        isPressingOriginalEye = true
                                        onOriginalComparePressingChanged?(true)
                                    }
                                }
                                .onEnded { _ in
                                    if isPressingOriginalEye {
                                        isPressingOriginalEye = false
                                        onOriginalComparePressingChanged?(false)
                                    }
                                }
                        )
                        .onDisappear {
                            if isPressingOriginalEye {
                                isPressingOriginalEye = false
                                onOriginalComparePressingChanged?(false)
                            }
                        }
                        .accessibilityElement()
                        .accessibilityLabel(fzL("dial.compare_a11y"))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier("dial_film_compare_original_eye")
                }

                Button {
                    flushPendingFilmIntensityIfNeeded()
                    if let target = heroReferenceToken {
                        onOpenDarkroom(target)
                    }
                } label: {
                    Text(fzL("dial.fine_tune_chevron"))
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(palette.copperAccent)
                        .padding(.horizontal, 4)
                        .frame(minHeight: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dial_film_finetune_button")
            }

            // Row 2: 6 Film Cells (equal 6-column distribution when wide enough, horizontal scroll on compact widths)
            if isWideForSixEqual {
                HStack(spacing: 6) {
                    filmStockCell(
                        id: "raw",
                        title: fzL("common.original"),
                        isSelected: isOriginalFilmSelected,
                        thumb: filmThumbnails["raw"],
                        flexibleWidth: true
                    ) {
                        filmCommitDebounceTask?.cancel()
                        liveFilmStrengthPercent = 0
                        liveFilmTargetTripId = store.snapshot.tripId
                        _ = store.applyOneTapStylePreset(.original)
                    }

                    ForEach(ArtboardFilmLUT.flagshipStocks, id: \.rawValue) { lut in
                        let isSelected = !isOriginalFilmSelected && (activeFilmLUT == lut)
                        filmStockCell(
                            id: lut.rawValue,
                            title: lut.dialSwatchLabel,
                            isSelected: isSelected,
                            thumb: filmThumbnails[lut.rawValue],
                            flexibleWidth: true
                        ) {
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
                            title: fzL("common.original"),
                            isSelected: isOriginalFilmSelected,
                            thumb: filmThumbnails["raw"]
                        ) {
                            filmCommitDebounceTask?.cancel()
                            liveFilmStrengthPercent = 0
                            liveFilmTargetTripId = store.snapshot.tripId
                            _ = store.applyOneTapStylePreset(.original)
                        }

                        ForEach(ArtboardFilmLUT.flagshipStocks, id: \.rawValue) { lut in
                            let isSelected = !isOriginalFilmSelected && (activeFilmLUT == lut)
                            filmStockCell(
                                id: lut.rawValue,
                                title: lut.dialSwatchLabel,
                                isSelected: isSelected,
                                thumb: filmThumbnails[lut.rawValue]
                            ) {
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
            // P0-3: Zero-latency GPU alpha blend during drag + single precise commit on release + double-tap reset
            VernierRuler(
                minStep: 0,
                maxStep: 100,
                currentStep: Double(displayedFilmStrengthPercent),
                pitch: 6.5,
                isBipolar: false,
                tintMode: .monochrome,
                inkColor: palette.primaryText,
                needleColor: palette.copperAccent,
                accessibilityLabelText: fzL("dial.vernier_a11y"),
                accessibilityValueText: "\(displayedFilmStrengthPercent)%",
                onDragStart: {
                    let targetTrip = store.snapshot.tripId
                    let currentPct = displayedFilmStrengthPercent
                    liveFilmStrengthPercent = currentPct
                    liveFilmTargetTripId = targetTrip
                    filmCommitDebounceTask?.cancel()
                    onLiveFilmIntensityChange?(Double(currentPct) / 100.0)
                },
                onStepChange: { step in
                    let targetTrip = store.snapshot.tripId
                    liveFilmStrengthPercent = step
                    liveFilmTargetTripId = targetTrip
                    filmCommitDebounceTask?.cancel()
                    if let onLiveFilmIntensityChange {
                        onLiveFilmIntensityChange(Double(step) / 100.0)
                    } else {
                        filmCommitDebounceTask = Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 110_000_000)
                            guard !Task.isCancelled, self.store.snapshot.tripId == targetTrip else { return }
                            store.setFilmIntensityScale(Double(step) / 100.0)
                        }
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
                    onLiveFilmIntensityChange?(nil)
                },
                onDoubleTapReset: {
                    let defaultPct = Int((activeStylePack.defaultLutIntensity * 100.0).rounded())
                    let targetPct = VernierRulerPolicy.filmDoubleTapTargetPercent(
                        currentPercent: displayedFilmStrengthPercent,
                        defaultPercent: defaultPct
                    )
                    filmCommitDebounceTask?.cancel()
                    liveFilmStrengthPercent = nil
                    liveFilmTargetTripId = nil
                    onLiveFilmIntensityChange?(nil)
                    store.setFilmIntensityScale(Double(targetPct) / 100.0)
                }
            )
            .frame(height: 38)
            .accessibilityIdentifier("dial_film_vernier_ruler")

            // Row 4: Local-only Favorite Film Bar (lightweight text controls, zero bordered capsules)
            if store.supportsFavoriteFilmActions && !isCompactLayout {
                favoriteFilmCapsuleBar
            }
        }
        .padding(.horizontal, FolioChromeLayout.horizontalPadding)
        .padding(.top, 8)
        .padding(.bottom, 6)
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
                    _ = consumePendingFilmIntensityForSave()
                    if store.applySavedFavoriteFilm() {
                        onShowToast(fzL("dial.fav_film.applied", fav.shortSummary))
                    } else {
                        onShowToast(fzL("dial.fav_film.already"))
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isAlreadyUsingFavorite ? "checkmark" : "bookmark.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text(
                            isAlreadyUsingFavorite
                                ? fzL("dial.fav_film.using_pill", fav.filmLUT.dialShortName, fav.intensityPercent)
                                : fzL("dial.fav_film.apply_pill", fav.filmLUT.dialShortName, fav.intensityPercent)
                        )
                        .font(FolioType.label)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                    }
                    .foregroundStyle(isAlreadyUsingFavorite ? palette.secondaryText : palette.copperAccent)
                    .frame(minHeight: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        let pending = consumePendingFilmIntensityForSave()
                        if let saved = store.saveCurrentFilmAsFavorite(pendingIntensityPercent: pending) {
                            onShowToast(fzL("dial.fav_film.updated", saved.shortSummary))
                        }
                    } label: {
                        Label(fzL("dial.fav_film.update_current"), systemImage: "arrow.triangle.2.circlepath")
                    }
                    Button(role: .destructive) {
                        store.clearFavoriteFilmSetting()
                        onShowToast(fzL("dial.fav_film.cleared"))
                    } label: {
                        Label(fzL("dial.fav_film.clear_menu"), systemImage: "trash")
                    }
                }
                .accessibilityIdentifier("dial_film_favorite_apply")

                Spacer(minLength: 2)

                if store.canUndoFavoriteFilmOverwrite {
                    Button {
                        if store.undoFavoriteFilmOverwrite(), let restored = store.savedFavoriteFilmSetting {
                            onShowToast(fzL("dial.fav_film.restored", restored.shortSummary))
                        }
                    } label: {
                        Text(fzL("common.undo"))
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.copperAccent)
                            .padding(.horizontal, 6)
                            .frame(minHeight: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dial_film_favorite_undo")
                } else if !isAlreadyUsingFavorite {
                    Button {
                        let pending = consumePendingFilmIntensityForSave()
                        if let saved = store.saveCurrentFilmAsFavorite(pendingIntensityPercent: pending) {
                            onShowToast(fzL("dial.fav_film.updated", saved.shortSummary))
                        }
                    } label: {
                        Text(fzL("dial.fav_film.update_short"))
                            .font(FolioType.label)
                            .foregroundStyle(palette.secondaryText)
                            .padding(.horizontal, 6)
                            .frame(minHeight: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dial_film_favorite_update")
                }

                Button {
                    store.clearFavoriteFilmSetting()
                    onShowToast(fzL("dial.fav_film.cleared"))
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(fzL("dial.fav_film.clear_menu"))
                .accessibilityIdentifier("dial_film_favorite_clear")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("dial_film_favorite_bar")
        } else {
            HStack(spacing: 8) {
                Text(fzL("dial.fav_film.label"))
                    .font(FolioType.mono)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if store.canUndoFavoriteFilmOverwrite {
                    Button {
                        if store.undoFavoriteFilmOverwrite(), let restored = store.savedFavoriteFilmSetting {
                            onShowToast(fzL("dial.fav_film.restored", restored.shortSummary))
                        }
                    } label: {
                        Text(fzL("dial.fav_film.undo_clear"))
                            .font(FolioType.label)
                            .foregroundStyle(palette.secondaryText)
                            .padding(.horizontal, 6)
                            .frame(minHeight: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dial_film_favorite_undo_clear")
                }

                Button {
                    let pending = consumePendingFilmIntensityForSave()
                    if let saved = store.saveCurrentFilmAsFavorite(pendingIntensityPercent: pending) {
                        onShowToast(fzL("dial.fav_film.saved", saved.shortSummary))
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 11, weight: .medium))
                        Text(fzL("dial.fav_film.save_short"))
                            .font(FolioType.labelSemibold)
                    }
                    .foregroundStyle(palette.copperAccent)
                    .frame(minHeight: 34)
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
                .frame(width: flexibleWidth ? nil : 46, height: 36)
                .frame(maxWidth: flexibleWidth ? .infinity : nil)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                        .stroke(isSelected ? palette.copperAccent : palette.border.opacity(0.65), lineWidth: isSelected ? 1.5 : hairline)
                )

                VStack(spacing: 2) {
                    Text(title)
                        .font(FolioType.micro)
                        .foregroundStyle(isSelected ? palette.copperAccent : palette.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                    Rectangle()
                        .fill(isSelected ? palette.copperAccent : Color.clear)
                        .frame(width: 12, height: 1.5)
                }
            }
            .frame(width: flexibleWidth ? nil : 54)
            .frame(maxWidth: flexibleWidth ? .infinity : nil)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("dial_film_stock_\(id)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Tab 3: 文字 (3 Factual Candidates + Keyboard-Docked Custom Edit + Slot List)

    private var textDialPanel: some View {
        let activeTitle: String? = {
            if let custom = draft.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty { return custom }
            if draft.hideAutoTitle { return nil }
            if let anchor = store.snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines), !anchor.isEmpty { return anchor }
            return nil
        }()
        let heroToken = heroReferenceToken
        let heroNote = heroToken.flatMap { draft.notesByAssetToken[$0] } ?? ""
        let footNote = draft.customFootNote ?? ""
        let colophonDedication = draft.colophonDedication ?? ""
        let colophonAuthor = draft.colophonAuthor ?? ""
        let showColophonSlots = (store.snapshot.publishMode == .xiaohongshuCarousel)
        let isPureNoTitle = (activeTitle == nil)
        let isVerticalOn = draft.isVerticalTitlePreferred

        return VStack(alignment: .leading, spacing: 10) {
            // Row 1: Scrollable Pure Photo + 3 candidates + Vertical toggle (edge-faded) + pinned「自己写」button (never clipped on 375pt!)
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        Button {
                            store.setArtboardCustomTitle(nil)
                        } label: {
                            VStack(spacing: 3) {
                                Text(fzL("dial.text.no_title"))
                                    .font(isPureNoTitle ? FolioType.labelSemibold : FolioType.label)
                                    .foregroundStyle(isPureNoTitle ? palette.copperAccent : palette.primaryText)
                                Rectangle()
                                    .fill(isPureNoTitle ? palette.copperAccent : Color.clear)
                                    .frame(width: 18, height: 1.5)
                            }
                            .frame(minHeight: 34)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("dial_text_hide_title_button")

                        ForEach(suggestedTitles.prefix(3), id: \.self) { candidate in
                            let selected = (activeTitle == candidate)
                            Button {
                                store.setArtboardCustomTitle(candidate)
                            } label: {
                                VStack(spacing: 3) {
                                    Text(candidate)
                                        .font(selected ? FolioType.labelSemibold : FolioType.label)
                                        .foregroundStyle(selected ? palette.copperAccent : palette.primaryText)
                                    Rectangle()
                                        .fill(selected ? palette.copperAccent : Color.clear)
                                        .frame(width: 18, height: 1.5)
                                }
                                .frame(minHeight: 34)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            store.setPreferVerticalTitle(!isVerticalOn)
                        } label: {
                            VStack(spacing: 3) {
                                Text(isVerticalOn ? fzL("dial.text.vertical_on") : fzL("dial.text.vertical_off"))
                                    .font(isVerticalOn ? FolioType.labelSemibold : FolioType.label)
                                    .foregroundStyle(isVerticalOn ? palette.copperAccent : palette.secondaryText)
                                Rectangle()
                                    .fill(isVerticalOn ? palette.copperAccent : Color.clear)
                                    .frame(width: 14, height: 1.5)
                            }
                            .frame(minHeight: 34)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("dial_text_vertical_toggle")
                    }
                    .padding(.trailing, 18)
                }
                .folioHorizontalEdgeFade(trailing: 20)

                Rectangle()
                    .fill(palette.dialHairline)
                    .frame(width: hairline, height: 16)
                    .accessibilityHidden(true)

                Button {
                    inlineTextDraft = activeTitle ?? ""
                    withAnimation(reduceMotion ? .none : FolioMotion.snap) {
                        inlineTextSlot = .posterTitle
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "pencil")
                            .font(.system(size: 11, weight: .medium))
                        Text(fzL("dial.text.custom"))
                            .font(FolioType.labelSemibold)
                            .lineLimit(1)
                    }
                    .foregroundStyle(palette.copperAccent)
                    .frame(minHeight: 34)
                    .fixedSize(horizontal: true, vertical: false)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dial_text_custom_button")
            }

            // Row 2: All editable text slots on stage (includes Keepsake Colophon dedication & signature in multi-page deck)
            if showColophonSlots {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        textSlotChip(
                            title: fzL("dial.text.slot.title_short"),
                            preview: activeTitle ?? fzL("dial.text.not_shown"),
                            accessibilityId: "dial_text_slot_title"
                        ) {
                            inlineTextDraft = activeTitle ?? ""
                            inlineTextSlot = .posterTitle
                        }
                        .frame(minWidth: 96)

                        textSlotChip(
                            title: fzL("dial.text.slot.dedication"),
                            preview: colophonDedication.isEmpty ? fzL("common.add") : colophonDedication,
                            accessibilityId: "dial_text_slot_dedication"
                        ) {
                            inlineTextDraft = colophonDedication
                            inlineTextSlot = .colophonDedication
                        }
                        .frame(minWidth: 96)

                        textSlotChip(
                            title: fzL("dial.text.slot.author"),
                            preview: colophonAuthor.isEmpty ? fzL("common.add") : colophonAuthor,
                            accessibilityId: "dial_text_slot_author"
                        ) {
                            inlineTextDraft = colophonAuthor
                            inlineTextSlot = .colophonAuthor
                        }
                        .frame(minWidth: 96)

                        textSlotChip(
                            title: fzL("dial.text.slot.footnote"),
                            preview: footNote.isEmpty ? fzL("common.add") : footNote,
                            accessibilityId: "dial_text_slot_footnote"
                        ) {
                            inlineTextDraft = footNote
                            inlineTextSlot = .footNote
                        }
                        .frame(minWidth: 96)

                        if let heroToken {
                            textSlotChip(
                                title: fzL("dial.text.slot.hero_note"),
                                preview: heroNote.isEmpty ? fzL("common.add") : heroNote,
                                accessibilityId: "dial_text_slot_note"
                            ) {
                                inlineTextDraft = heroNote
                                inlineTextSlot = .photoNote(assetToken: heroToken)
                            }
                            .frame(minWidth: 100)
                        }
                    }
                    .padding(.trailing, 18)
                }
                .folioHorizontalEdgeFade(trailing: 20)
            } else {
                HStack(spacing: 8) {
                    textSlotChip(
                        title: fzL("dial.text.slot.title_short"),
                        preview: activeTitle ?? fzL("dial.text.not_shown"),
                        accessibilityId: "dial_text_slot_title"
                    ) {
                        inlineTextDraft = activeTitle ?? ""
                        inlineTextSlot = .posterTitle
                    }

                    if let heroToken {
                        textSlotChip(
                            title: fzL("dial.text.slot.hero_note"),
                            preview: heroNote.isEmpty ? fzL("common.add") : heroNote,
                            accessibilityId: "dial_text_slot_note"
                        ) {
                            inlineTextDraft = heroNote
                            inlineTextSlot = .photoNote(assetToken: heroToken)
                        }
                    }

                    textSlotChip(
                        title: fzL("dial.text.slot.footnote"),
                        preview: footNote.isEmpty ? fzL("common.add") : footNote,
                        accessibilityId: "dial_text_slot_footnote"
                    ) {
                        inlineTextDraft = footNote
                        inlineTextSlot = .footNote
                    }
                }
            }
        }
        .padding(.horizontal, FolioChromeLayout.horizontalPadding)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func textSlotChip(
        title: String,
        preview: String,
        accessibilityId: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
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
        .accessibilityIdentifier(accessibilityId ?? "")
    }

    // MARK: - Tab 4: 导出 (Streamlined Core Save + Direct Share + Collapsible Caption; Format Switch Moved to Top Bar!)

    private var exportDialPanel: some View {
        let hasFailure = store.exportPermissionDenied
            || store.exportPermissionRestrictedMessage != nil
            || store.exportFailureMessage != nil
        let saveBinding = store.exportBindingKey(for: store.snapshot.publishMode, deckShareMode: .carouselSplit)
        let savedRecord = store.resolvedSavedExportRecord(for: saveBinding)
        let savedReceipt = FolioExportSavedReceiptPresentation.resolve(
            savedRecord: savedRecord,
            expectedSaveBinding: saveBinding
        )
        let failedDeckShareMode: DeckShareLayoutMode = {
            if case .directShare(let mode) = store.lastFailedExportAction {
                return mode
            }
            return .carouselSplit
        }()
        let exportPresentation = FolioExportPanelPresentation.resolve(
            hasFailure: hasFailure,
            showExportFeedback: showExportFeedback,
            hasSavedCurrentExport: hasSavedCurrentExport && savedReceipt != nil,
            isReadOnlyDemo: store.isReadOnlyDemoSession
        )

        return VStack(alignment: .leading, spacing: 10) {
            // Row 1: Failure fallback OR Demo CTA OR Permanent 4-Endpoint Export Panel (with inline emerald receipt banner on save!)
            if exportPresentation.showsFailureFallback {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.copperAccent)
                            .padding(.top, 1)
                        Text(
                            store.exportPermissionRestrictedMessage
                                ?? store.exportFailureMessage
                                ?? fzL("export.perm.denied_default")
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
                            Label(fzL("export.retry_inplace"), systemImage: "arrow.clockwise")
                                .font(FolioType.labelSemibold)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(palette.primaryButtonBg)
                                .foregroundStyle(palette.primaryButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isSavingExport)
                        .accessibilityIdentifier("dial_export_retry_button")

                        if let verified = store.validatedShareableFileURLs(deckShareMode: failedDeckShareMode),
                           !verified.isEmpty
                        {
                            Button {
                                onOpenShareSheet()
                            } label: {
                                Label(fzL("export.direct_share"), systemImage: "square.and.arrow.up")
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
                            Button(fzL("common.open_settings")) {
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
            } else if exportPresentation.showsReadOnlyDemoCTA {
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
                // P0-2: Permanent 4-endpoint export layout — saving to Photos slides an inline emerald receipt
                // above the endpoints and NEVER collapses or hides the 5.8s Reveal Video / Spread / Per-Page / A5 PDF buttons!
                VStack(alignment: .leading, spacing: 8) {
                    if exportPresentation.showsInlineSavedReceipt,
                       let receipt = savedReceipt
                    {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.emeraldText)
                            Text(fzL("export.saved_receipt", receipt.savedCount, receipt.unitLabel))
                                .font(FolioType.labelSemibold)
                                .monospacedDigit()
                                .foregroundStyle(palette.emeraldText)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Button(fzL("common.share")) {
                                if let shareSaved = onOpenSavedReceiptShareSheet {
                                    shareSaved()
                                } else {
                                    onOpenShareSheet()
                                }
                            }
                            .font(FolioType.micro)
                            .foregroundStyle(palette.emeraldText)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 28)
                            .background(palette.surface.opacity(palette.isDark ? 0.45 : 0.85))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(palette.emeraldStroke, lineWidth: hairline))
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("dial_export_receipt_share_button")

                            Button(fzL("export.save_again")) {
                                onTriggerRepeatSave()
                            }
                            .font(FolioType.micro)
                            .foregroundStyle(palette.secondaryText)
                            .padding(.horizontal, 8)
                            .frame(minHeight: 28)
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("dial_export_receipt_repeat_save_button")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(palette.emeraldFill)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(palette.emeraldStroke, lineWidth: 1.0)
                        )
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .accessibilityIdentifier("dial_export_saved_receipt_bar")
                    }
                    if let videoURL = readyRevealVideoURL,
                       FileManager.default.fileExists(atPath: videoURL.path)
                    {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.copperAccent)
                            Text(fzL("export.reel.ready"))
                                .font(FolioType.labelSemibold)
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if let saveVideo = onTriggerSaveRevealVideoToPhotos {
                                Button(fzL("export.save_photos")) {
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
                                Button(fzL("export.preview_share")) {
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

                    // 1) Hero Full-Width Card: Generate 5.8s Reveal Unboxing Reel + Quiet Paper Audio / Micro-Stamp Toggles
                    let heroCardBg = palette.isDark ? palette.surfaceElevated : palette.primaryButtonBg
                    let heroCardFg = palette.isDark ? palette.primaryText : palette.primaryButtonFg
                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            onTriggerRevealVideoExport?()
                        } label: {
                            HStack(alignment: .center, spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Image(systemName: "film")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(palette.isDark ? palette.copperAccent : heroCardFg)
                                        Text(fzL("export.reel.title"))
                                            .font(FolioType.bodySemibold)
                                            .foregroundStyle(heroCardFg)
                                            .lineLimit(1)
                                    }
                                    Text(fzL("export.reel.sub"))
                                        .font(FolioType.micro)
                                        .foregroundStyle(heroCardFg.opacity(0.76))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.84)
                                }

                                Spacer(minLength: 4)

                                Text(fzL("export.reel.badge"))
                                    .font(FolioType.micro)
                                    .foregroundStyle(palette.heroPinFg)
                                    .padding(.horizontal, 9)
                                    .frame(height: 24)
                                    .background(palette.heroPinBg)
                                    .clipShape(Capsule())
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("dial_export_reveal_video_button")

                        Rectangle()
                            .fill(heroCardFg.opacity(0.14))
                            .frame(height: hairline)
                            .padding(.horizontal, 13)

                        // Quiet toggle strip wired directly to Wave 1 includePaperAudio / includeMicroStamp
                        HStack(spacing: 10) {
                            revealOptionTogglePill(
                                title: revealVideoIncludePaperAudio ? fzL("export.reel.audio_on") : fzL("export.reel.audio_muted"),
                                iconName: revealVideoIncludePaperAudio ? "speaker.wave.2.fill" : "speaker.slash",
                                isOn: revealVideoIncludePaperAudio,
                                foregroundColor: heroCardFg,
                                identifier: "dial_export_video_audio_toggle"
                            ) {
                                revealVideoIncludePaperAudio.toggle()
                            }

                            revealOptionTogglePill(
                                title: revealVideoIncludeMicroStamp ? fzL("export.reel.stamp_on") : fzL("export.reel.stamp_hidden"),
                                iconName: revealVideoIncludeMicroStamp ? "seal.fill" : "seal",
                                isOn: revealVideoIncludeMicroStamp,
                                foregroundColor: heroCardFg,
                                identifier: "dial_export_video_stamp_toggle"
                            ) {
                                revealVideoIncludeMicroStamp.toggle()
                            }

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                    }
                    .background(heroCardBg)
                    .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control + 2, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: FolioRadius.control + 2, style: .continuous)
                            .stroke(palette.isDark ? palette.copperStroke : Color.clear, lineWidth: palette.isDark ? 1.0 : 0)
                    )

                    let isCarousel = (store.snapshot.publishMode == .xiaohongshuCarousel)
                    let pageSubtitle: String = {
                        if isCarousel {
                            if let total = resolvedMultiPageTotal, total > 0 {
                                return fzL("export.tile.pages_sub", total)
                            }
                            return fzL("export.tile.split_sub")
                        }
                        switch store.snapshot.publishMode {
                        case .artboardPoster: return fzL("export.tile.poster_sub")
                        case .momentsGrid: return fzL("export.tile.grid_sub", max(1, store.snapshot.plannedMomentsCells().count))
                        case .longFormZine: return fzL("export.tile.strip_sub")
                        case .xiaohongshuCarousel: return fzL("export.tile.split_sub")
                        }
                    }()

                    // 2) Twin High-Frequency Cards: WeChat Cross-Spread + Xiaohongshu Split Save
                    HStack(spacing: 8) {
                        publishEndpointTile(
                            title: isCarousel ? fzL("export.tile.spread_title") : fzL("export.tile.direct_title"),
                            subtitle: isCarousel ? fzL("export.tile.spread_sub") : fzL("export.tile.direct_sub"),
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
                            title: isCarousel ? fzL("export.tile.split_title") : fzL("export.tile.save_title"),
                            subtitle: pageSubtitle,
                            iconName: isCarousel ? "rectangle.portrait.on.rectangle.portrait" : "arrow.down.to.line.compact",
                            emphasized: false,
                            identifier: "dial_export_save_share_button"
                        ) {
                            onTriggerSaveAndShare()
                        }
                    }

                    // 3) Quiet Compact Dual Row: 4:5 Tabletop Editorial Mockup + A5 Print PDF
                    HStack(spacing: 8) {
                        Button {
                            onTriggerDesktopMockupExport?()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "book.pages.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(palette.copperAccent)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(fzL("export.tile.mockup_title"))
                                        .font(FolioType.micro)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(palette.primaryText)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.80)
                                    Text(fzL("export.tile.mockup_sub"))
                                        .font(.system(size: 10, weight: .regular))
                                        .foregroundStyle(palette.secondaryText)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                }
                                Spacer(minLength: 2)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(palette.secondaryText.opacity(0.70))
                            }
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                            .background(palette.surface.opacity(palette.isDark ? 0.62 : 0.80))
                            .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                                    .stroke(palette.copperStroke.opacity(0.65), lineWidth: hairline)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("dial_export_desktop_mockup_button")

                        Button {
                            onTriggerPrintPDFExport?()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.richtext")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(palette.secondaryText)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(fzL("export.tile.pdf_title"))
                                        .font(FolioType.micro)
                                        .fontWeight(.medium)
                                        .foregroundStyle(palette.primaryText)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.80)
                                    Text(fzL("export.tile.pdf_sub"))
                                        .font(.system(size: 10, weight: .regular))
                                        .foregroundStyle(palette.secondaryText)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                }
                                Spacer(minLength: 2)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(palette.secondaryText.opacity(0.70))
                            }
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                            .background(palette.surface.opacity(palette.isDark ? 0.56 : 0.72))
                            .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                                    .stroke(palette.border.opacity(0.65), lineWidth: hairline)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("dial_export_print_pdf_button")
                    }
                }
                .disabled(isSavingExport)
                .opacity(isSavingExport ? 0.60 : 1.0)
            }

            // Row 2: Three authentic human caption styles (发帖配文 · 极简 / 平实 / 不附文案)
            let captionPresentation = FolioExportCaptionPresentation.resolve(
                style: activeCopyStyle,
                generatedCaption: currentCaption,
                userCustomCaption: draft.customPostCaption
            )

            VStack(alignment: .leading, spacing: 6) {
                let styleCapsulesRow = HStack(spacing: 4) {
                    ForEach(MomentsCopyStyle.allCases) { style in
                        let selected = (activeCopyStyle == style)
                        Button {
                            onSelectCopyStyle(style)
                        } label: {
                            Text(style.label)
                                .font(FolioType.micro)
                                .fontWeight(selected ? .semibold : .regular)
                                .foregroundStyle(selected ? palette.primaryButtonFg : palette.secondaryText)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 9)
                                .frame(minHeight: 24)
                                .background(selected ? palette.primaryButtonBg : palette.ghostButtonBg.opacity(0.65))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("export_copy_style_\(style.rawValue)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }

                let captionActionButtons = HStack(spacing: 10) {
                    Button {
                        if let onEditPostCaption {
                            onEditPostCaption()
                        } else {
                            inlineTextDraft = draft.customPostCaption ?? captionPresentation.displayText
                            withAnimation(reduceMotion ? .none : FolioMotion.snap) {
                                inlineTextSlot = .postCaption
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "pencil")
                                .font(.system(size: 11, weight: .medium))
                            Text(captionPresentation.preservesUserCustomCaption ? fzL("export.caption.edit") : fzL("export.caption.custom"))
                                .font(FolioType.labelSemibold)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(palette.secondaryText)
                        .frame(minHeight: 30)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("export_edit_caption_button")

                    if captionPresentation.showsCopyButton {
                        Button {
                            onCopyCaption()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: copiedCaptionRecently ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 11, weight: .medium))
                                Text(copiedCaptionRecently ? fzL("common.copied") : fzL("common.copy"))
                                    .font(FolioType.labelSemibold)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .foregroundStyle(copiedCaptionRecently ? palette.emeraldText : palette.copperAccent)
                            .frame(minHeight: 30)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("export_copy_caption_button")
                    }
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Text(fzL("export.caption.title"))
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        styleCapsulesRow

                        Spacer(minLength: 4)

                        captionActionButtons
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(fzL("export.caption.title"))
                                .font(FolioType.labelSemibold)
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)

                            Spacer(minLength: 4)

                            captionActionButtons
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            styleCapsulesRow
                        }
                    }
                }

                if captionPresentation.showsNoneCaptionHint {
                    Text(fzL("export.caption.empty_note"))
                        .font(FolioType.micro)
                        .foregroundStyle(palette.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("export_caption_none_hint")
                } else if !captionPresentation.displayText.isEmpty {
                    Button {
                        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : FolioMotion.snap) {
                            isCaptionExpanded.toggle()
                        }
                    } label: {
                        Text(captionPresentation.displayText.replacingOccurrences(of: "\n\n", with: " · ").replacingOccurrences(of: "\n", with: " "))
                            .font(FolioType.micro)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(isCaptionExpanded ? 4 : 1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("export_prepared_caption_preview")
                }
            }
        }
        .padding(.horizontal, FolioChromeLayout.horizontalPadding)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private func revealOptionTogglePill(
        title: String,
        iconName: String,
        isOn: Bool,
        foregroundColor: Color,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: iconName)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(FolioType.micro)
                    .lineLimit(1)
            }
            .foregroundStyle(
                isOn
                    ? foregroundColor.opacity(0.92)
                    : foregroundColor.opacity(0.54)
            )
            .padding(.horizontal, 9)
            .frame(minHeight: 26)
            .background(
                foregroundColor.opacity(isOn ? 0.14 : 0.06)
            )
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityValue(isOn ? fzL("common.on") : fzL("common.off"))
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
            action()
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: iconName)
                        .font(.system(size: 12, weight: .semibold))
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
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(emphasized ? palette.primaryButtonBg : palette.surface.opacity(palette.isDark ? 0.72 : 0.85))
            .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                    .stroke(emphasized ? Color.clear : palette.border.opacity(0.75), lineWidth: hairline)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private var exportUnitLabel: String {
        switch store.snapshot.publishMode {
        case .artboardPoster: return fzL("export.unit.poster")
        case .xiaohongshuCarousel: return fzL("export.unit.zine_page")
        case .momentsGrid: return fzL("export.unit.photo")
        case .longFormZine: return fzL("export.unit.strip")
        }
    }

    private var exportActionTitle: String {
        if store.isReadOnlyDemoSession {
            return fzL("export.cta.sample")
        }
        switch store.snapshot.publishMode {
        case .artboardPoster:
            return fzL("export.cta.poster")
        case .xiaohongshuCarousel:
            if let total = resolvedMultiPageTotal, total > 0 {
                return fzL("export.cta.zine_pages", total)
            }
            return fzL("export.cta.zine_building")
        case .momentsGrid:
            let count = max(1, store.snapshot.plannedMomentsCells().count)
            return fzL("export.cta.grid", count)
        case .longFormZine:
            return fzL("export.cta.strip")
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
                let useHorizontalScroll = dynamicTypeSize >= .accessibility1
                let actionButtonsRow = HStack(spacing: 6) {
                    photoActionButton(
                        title: isPinned ? fzL("dial.photo_bar.unpin") : fzL("dial.photo_bar.pin_hero"),
                        icon: isPinned ? "pin.slash.fill" : "pin.fill",
                        highlighted: isPinned,
                        minItemWidth: useHorizontalScroll ? 68 : nil
                    ) {
                        if isPinned {
                            FolioHaptics.trigger(.detent)
                            store.unpinArtboardHero()
                            onShowToast(fzL("carousel.hero.unpinned_toast"))
                        } else {
                            FolioHaptics.trigger(.detent)
                            store.pinArtboardHero(assetToken: token)
                            onShowToast(fzL("carousel.hero.pinned_toast"))
                        }
                    }
                    .accessibilityIdentifier("photo_context_pin_hero_button")

                    photoActionButton(
                        title: fzL("dial.photo_bar.swap"),
                        icon: "arrow.left.arrow.right",
                        highlighted: isShowingPhotoSwapStrip,
                        minItemWidth: useHorizontalScroll ? 62 : nil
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
                            title: framing.mode == .fitWhole ? fzL("dial.photo_bar.fit_whole") : fzL("dial.photo_bar.framing"),
                            icon: "crop",
                            highlighted: framing.mode != .auto,
                            minItemWidth: useHorizontalScroll ? 58 : nil
                        ) {
                            isShowingPhotoSwapStrip = false
                            withAnimation(reduceMotion ? .none : .easeOut(duration: 0.16)) {
                                isFramingPhoto = true
                            }
                        }
                        .accessibilityIdentifier("photo_context_framing_button")
                    }

                    if usesNativeArtboardFilmDial && store.snapshot.publishMode != .momentsGrid {
                        photoActionButton(
                            title: currentNote.isEmpty ? fzL("dial.photo_bar.note") : fzL("dial.photo_bar.edit_note"),
                            icon: "text.bubble",
                            highlighted: !currentNote.isEmpty,
                            minItemWidth: useHorizontalScroll ? 62 : nil
                        ) {
                            inlineTextDraft = currentNote
                            withAnimation(reduceMotion ? .none : .easeOut(duration: 0.16)) {
                                inlineTextSlot = .photoNote(assetToken: token)
                            }
                        }
                    }

                    photoActionButton(
                        title: fzL("dial.photo_bar.tune"),
                        icon: "slider.horizontal.3",
                        highlighted: false,
                        minItemWidth: useHorizontalScroll ? 58 : nil
                    ) {
                        onOpenDarkroom(token)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        if useHorizontalScroll {
                            ScrollView(.horizontal, showsIndicators: false) {
                                actionButtonsRow
                            }
                        } else {
                            ViewThatFits(in: .horizontal) {
                                actionButtonsRow
                                ScrollView(.horizontal, showsIndicators: false) {
                                    actionButtonsRow
                                }
                            }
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
                        .accessibilityLabel(fzL("dial.photo_bar.exit_a11y"))
                    }

                    if isShowingPhotoSwapStrip && !replacementCandidates.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(replacementCandidates.prefix(12), id: \.assetToken) { candidate in
                                    Button {
                                        onReplacePhoto(token, candidate.assetToken)
                                        isShowingPhotoSwapStrip = false
                                    } label: {
                                        FolioAsyncAssetThumbnailView(
                                            assetToken: candidate.assetToken,
                                            tier: .analysis,
                                            placeholderColor: palette.envelopeSurface
                                        )
                                        .frame(width: 48, height: 48)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                .stroke(palette.border, lineWidth: hairline)
                                        )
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
        // P1-3: Zero redundant instructional prose — restrained 3-pill darkroom framing console only.
        HStack(spacing: 10) {
            framingModeCapsule(
                title: fzL("common.auto"),
                isSelected: framing.mode == .auto,
                identifier: "framing_pill_auto"
            ) {
                store.setPhotoFraming(.auto, forAssetToken: token)
            }

            framingModeCapsule(
                title: fzL("dial.photo_bar.fit_whole_btn"),
                isSelected: framing.mode == .fitWhole,
                identifier: "framing_pill_fit_whole"
            ) {
                store.setPhotoFraming(.fitWhole, forAssetToken: token)
            }

            Button {
                withAnimation(reduceMotion ? .none : .easeOut(duration: 0.16)) {
                    isFramingPhoto = false
                }
            } label: {
                Text(fzL("common.done"))
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(palette.primaryButtonFg)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(palette.primaryButtonBg)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("framing_pill_done")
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
        minItemWidth: CGFloat? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                Text(title)
                    .font(FolioType.micro)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)
            }
            .padding(.horizontal, minItemWidth != nil ? 8 : 3)
            .frame(minWidth: minItemWidth ?? 48, maxWidth: minItemWidth != nil ? nil : .infinity, minHeight: 42)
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
        let primaryUIColor = UIColor(palette.primaryText)
        let placeholderUIColor = UIColor(palette.secondaryText)
        let tintUIColor = UIColor(palette.copperAccent)

        return VStack(alignment: .leading, spacing: 10) {
            if slot == .posterTitle && !suggestedTitles.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestedTitles.prefix(3), id: \.self) { cand in
                            Button {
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
                Button(fzL("common.cancel")) {
                    onCancelInlineText()
                }
                .font(FolioType.label)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(palette.secondaryText)
                .padding(.horizontal, 8)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityIdentifier("inline_text_cancel_button")

                FolioIMESafeTextField(
                    text: $inlineTextDraft,
                    placeholder: slot.placeholder,
                    isFocused: isInlineFieldFocused,
                    commitNonce: externalInlineCommitNonce &+ localInlineCommitNonce,
                    textColor: primaryUIColor,
                    placeholderColor: placeholderUIColor,
                    tintColor: tintUIColor,
                    accessibilityId: "inline_text_input_field",
                    onCommit: { finalText in
                        onCommitInlineText(slot, finalText)
                        inlineTextSlot = nil
                    },
                    onMarkingChanged: { marking in
                        isInlineTextMarkingIME = marking
                    }
                )
                .id(slot.id)
                .padding(.horizontal, 12)
                .frame(
                    minHeight: FolioInlineInputLayoutSpec.minimumSingleLineHeight,
                    maxHeight: FolioInlineInputLayoutSpec.maximumSingleLineHeight
                )
                .fixedSize(horizontal: false, vertical: true)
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
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel(fzL("dial.text.clear_a11y"))
                }

                Button(fzL("common.done")) {
                    // Unified single-source commit via UITextField state machine:
                    // if IME composition (`markedTextRange != nil`) is active, unmarks in-place and keeps focus;
                    // otherwise reads authoritative live text and commits exactly once.
                    localInlineCommitNonce &+= 1
                }
                .font(FolioType.bodySemibold)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(palette.primaryButtonFg)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(palette.primaryButtonBg)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityIdentifier("inline_text_done_button")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .accessibilityIdentifier("inline_text_editor_bar")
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
            let orderedPresets = DarkroomPreset.allCases.filter { $0 != .original }
            await withTaskGroup(of: (DarkroomPreset, UIImage).self) { group in
                for preset in orderedPresets {
                    group.addTask(priority: .userInitiated) {
                        let cg = DarkroomRenderer.shared.renderGradedCGImage(
                            source: baseCG,
                            grade: preset.baseGrade,
                            isMonochrome: preset.isMonochrome
                        )
                        return (preset, UIImage(cgImage: cg))
                    }
                }
                for await (preset, graded) in group {
                    guard !Task.isCancelled, filmThumbLoadKey == key else { break }
                    legacyPresetThumbnails[preset] = graded
                }
            }
            return
        }

        // S2-06: Publish RAW immediately, then render all 6 flagship film LUT thumbnails concurrently via TaskGroup!
        filmThumbnails["raw"] = rawUI
        let allStocks = ArtboardFilmLUT.flagshipStocks
        await withTaskGroup(of: (String, UIImage).self) { group in
            for lut in allStocks {
                group.addTask(priority: .userInitiated) {
                    let previewGrade = ArtboardPhotoGrade(
                        lut: lut,
                        lutIntensity: 0.90,
                        lutStrengthScale: 1.0,
                        proMistBloom: 0.14,
                        agxRollOff: 0.28,
                        halation: lut == .fz03SilverHalide ? 0.30 : nil,
                        halationThreshold: lut == .fz03SilverHalide ? 0.72 : nil,
                        grain: lut == .fz05DarkroomMono ? 0.22 : 0.08
                    )
                    let graded = ArtboardNativeRenderer.shared.applyGrade(
                        previewGrade,
                        to: baseCG,
                        cacheKeyPrefix: "dial_thumb_v1_\(token)_\(targetPx)_\(lut.rawValue)",
                        renderScale: 1.0
                    )
                    return (lut.rawValue, UIImage(cgImage: graded))
                }
            }
            for await (lutKey, gradedUI) in group {
                guard !Task.isCancelled, filmThumbLoadKey == key else { break }
                filmThumbnails[lutKey] = gradedUI
            }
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
        case .daylightEditorial: return "sun.max"
        case .thisMoment: return "sparkles.rectangle.stack"
        case .coverBleed, .atmosphericPlate, .colorField, .cinemaSequence:
            return "rectangle.portrait"
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            FolioSheetHeader(
                title: fzL("dial.more_layouts.title"),
                subtitle: fzL("dial.more_layouts.sub"),
                palette: palette,
                onDismiss: { dismiss() }
            )

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    // Section 1: 3 Tactile Rounded Paper Swatch Cards
                    VStack(alignment: .leading, spacing: 10) {
                        Text(fzL("dial.more_layouts.paper_section"))
                            .font(FolioType.micro)
                            .tracking(FolioType.microTracking)
                            .foregroundStyle(palette.secondaryText)

                        let moods: [(idx: Int, name: String, desc: String, color: Color, isDarkSwatch: Bool)] = [
                            (0, fzL("dial.more_layouts.paper_warm_title"), fzL("dial.more_layouts.paper_warm_sub"), palette.paperSwatchWarm, false),
                            (1, fzL("dial.more_layouts.paper_airy_title"), fzL("dial.more_layouts.paper_airy_sub"), palette.paperSwatchAiry, false),
                            (2, fzL("dial.more_layouts.paper_dark_title"), fzL("dial.more_layouts.paper_dark_sub"), palette.paperSwatchDarkroom, true),
                        ]
                        HStack(spacing: 10) {
                            ForEach(moods, id: \.idx) { mood in
                                let selected = (draft.toneVariantIndex % 3) == mood.idx
                                Button {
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
                            Text(fzL("dial.more_layouts.section"))
                                .font(FolioType.micro)
                                .tracking(FolioType.microTracking)
                                .foregroundStyle(palette.secondaryText)
                            Spacer()
                            Text(fzL("common.style_count", longTailLayouts.count))
                                .font(FolioType.mono)
                                .monospacedDigit()
                                .foregroundStyle(palette.secondaryText)
                        }

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(longTailLayouts) { kind in
                                let selected = (draft.stylePack == nil && draft.layoutKind == kind)
                                Button {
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
                                    Text(fzL("stage.custom_compose.title"))
                                        .font(FolioType.bodySemibold)
                                        .foregroundStyle(palette.primaryText)
                                    Text(fzL("dial.more_layouts.custom_sub"))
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

/// Flicker-free async asset thumbnail view: returns `LocalAssetStore.shared.cachedDisplayUIImage` synchronously
/// on in-memory `cgCache` hit (0 flicker), and decodes on a background `.utility` / `.userInitiated` task on miss.
struct FolioAsyncAssetThumbnailView: View {
    let assetToken: String
    let tier: AssetRenderTier
    let priority: TaskPriority
    let placeholderColor: Color

    @State private var asyncImage: UIImage?

    init(
        assetToken: String,
        tier: AssetRenderTier = .analysis,
        priority: TaskPriority = .utility,
        placeholderColor: Color = Color.gray.opacity(0.16)
    ) {
        self.assetToken = assetToken
        self.tier = tier
        self.priority = priority
        self.placeholderColor = placeholderColor
    }

    var body: some View {
        let resolved = LocalAssetStore.shared.cachedDisplayUIImage(for: assetToken, tier: tier) ?? asyncImage
        Group {
            if let resolved {
                Image(uiImage: resolved)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                Rectangle().fill(placeholderColor)
            }
        }
        .task(id: "\(assetToken)#\(tier.rawValue)") {
            if LocalAssetStore.shared.cachedDisplayUIImage(for: assetToken, tier: tier) != nil {
                return
            }
            let token = assetToken
            let targetTier = tier
            let decoded: UIImage? = await Task.detached(priority: priority) {
                LocalAssetStore.shared.loadDisplayUIImage(for: token, tier: targetTier)
            }.value
            guard !Task.isCancelled else { return }
            asyncImage = decoded
        }
    }
}
#endif
