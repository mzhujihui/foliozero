import SwiftUI

#if canImport(UIKit)
import UIKit

/// Wrapper for inline single-line text editing sheet/bar bound to a real-photo artboard text target.
private struct EditableTextSession: Identifiable, Equatable {
    let id = UUID()
    let target: ArtboardEditableTextTarget
    let initialText: String
}

/// Pending photo swap confirmation when the replaced photo carries a user-written bound note.
private struct PendingNoteSwapPrompt: Identifiable, Equatable {
    let id = UUID()
    let oldToken: String
    let newToken: String
    let existingNote: String
}

/// Unified 「画报」 tab stage for user real photos.
/// Features:
/// - 100% offline dynamic 1200x1600 Display P3 artboard built from real photos (zero fake copy)
/// - 3 structurally distinct narratives: 「这一刻」 / 「从头看」 / 「画刊页」
/// - Cooperative light editing: tap photo -> pin hero / swap / darkroom grade / photo-bound note; tap text -> inline edit or clear
/// - 3 zero-jargon "Human Warmth" micro-interactions:
///   1. Hold 「原片」 X-Ray peek layer (artboard fades to 12%, showing 100% un-redrawn originals + framing bounds)
///   2. 0.65s warm-amber face-avoidance breathing halo driven by real solver coordinates + 2.2s gentle pill
///   3. Warm-copper hero pin badge (hidden on export) that stays anchored across narrative switches
public struct RealPhotoArtboardStageView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let metrics: FolioMetrics
    @Binding public var selectedAssetToken: String?
    public let isComparingOriginal: Bool
    public let onOpenFineTune: (String) -> Void
    public let onOpenUnselectedPool: () -> Void
    public let onSwitchToCarousel: () -> Void
    public let onShowToast: (String) -> Void
    public let onRequestArtboardAIDirect: ((String?) -> Void)?

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var renderedImage: UIImage?
    @State private var lastOutput: RealPhotoArtboardOutput?
    @State private var lastReport: ArtboardSolverResult?
    @State private var lastRenderedKey: String?
    @State private var isRendering: Bool = false
    @State private var renderFailedMessage: String?
    @State private var renderTask: Task<Void, Never>?

    // Micro-interaction 1: Hold 「原片」 X-Ray peek
    @State private var isPeekingOriginal: Bool = false

    // Micro-interaction 2: 0.65s warm-amber face-avoidance breathing halo + 2.2s gentle pill
    @State private var faceHaloOpacity: Double = 0
    @State private var faceAvoidBanner: String?
    @State private var faceHaloTask: Task<Void, Never>?
    @State private var lastFaceHaloSignature: String?

    // Micro-interaction 3: Warm-copper pin pulse + "守住了你定的主角" feedback
    @State private var pinPulseScale: CGFloat = 1.0
    @State private var heroGuardBanner: String?
    @State private var heroGuardTask: Task<Void, Never>?

    // Cooperative editing & Free-Form AI Art Director UI state
    @State private var showSwapTray: Bool = false
    @State private var editingTextSession: EditableTextSession?
    @State private var editingDraftText: String = ""
    @State private var pendingNoteSwap: PendingNoteSwapPrompt?
    @State private var showAIDirectorSheet: Bool = false
    @State private var aiPromptDraft: String = ""
    @State private var aiPromptError: String?

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        metrics: FolioMetrics,
        selectedAssetToken: Binding<String?>,
        isComparingOriginal: Bool = false,
        onOpenFineTune: @escaping (String) -> Void,
        onOpenUnselectedPool: @escaping () -> Void,
        onSwitchToCarousel: @escaping () -> Void,
        onShowToast: @escaping (String) -> Void,
        onRequestArtboardAIDirect: ((String?) -> Void)? = nil
    ) {
        self.store = store
        self.palette = palette
        self.metrics = metrics
        _selectedAssetToken = selectedAssetToken
        self.isComparingOriginal = isComparingOriginal
        self.onOpenFineTune = onOpenFineTune
        self.onOpenUnselectedPool = onOpenUnselectedPool
        self.onSwitchToCarousel = onSwitchToCarousel
        self.onShowToast = onShowToast
        self.onRequestArtboardAIDirect = onRequestArtboardAIDirect
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var draft: RealPhotoArtboardDraft {
        store.snapshot.resolvedArtboardDraft()
    }

    private var isXRayActive: Bool {
        isPeekingOriginal || isComparingOriginal
    }

    private var currentOutputSignature: String {
        let framesPart = store.snapshot.eligibleFrames.map { f in
            let g = f.manualGrade ?? .neutral
            let mono = store.snapshot.monochromeAssets.contains(f.assetToken) ? 1 : 0
            return "\(f.assetToken):\(mono):\(g.tempDeltaK):\(Int(g.contrast * 100)):\(Int(g.fade * 100)):\(Int((g.exposureEv ?? 0) * 100))"
        }.joined(separator: ",")
        let curatedPart = store.snapshot.curatedArtboardDocument.map {
            "\($0.id):\($0.direction.title):\($0.designSystem.palette["paper"] ?? ""):\($0.nodes.count)"
        } ?? "offline"
        return "\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|\(store.snapshot.userLockedCoverToken ?? "")|\(curatedPart)|\(draft.draftSignature)|\(framesPart)"
    }

    private var activePhotoRects: [String: CGRect] {
        guard let output = lastOutput, let doc = lastReport?.document ?? lastOutput?.document else {
            return [:]
        }
        return RealPhotoArtboardEngine.photoRectsByToken(in: doc, tokenMap: output.photoNodeTokenMap)
    }

    private var replacementCandidates: [SemanticFrame] {
        let included = Set(lastOutput?.includedTokens ?? [])
        let overflow = store.snapshot.eligibleFrames.filter { !included.contains($0.assetToken) }
        let culled = store.snapshot.culledFrames.filter { LocalAssetStore.shared.hasAsset(for: $0.assetToken) }
        return overflow + culled
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.snapshot.eligibleFrames.isEmpty {
                emptyPosterState
                    .padding(.horizontal, metrics.horizontalMargin)
            } else {
                // 1. Primary 3:4 Freeform Artboard Stage + 3 Zero-Jargon Micro-Interactions
                artboardCanvasCard
                    .padding(.horizontal, metrics.horizontalMargin)

                // 2. 3 Narrative Direction Pills (这一刻 / 从头看 / 画刊页) + 换纸感 + 标题
                narrativeControlsRow
                    .padding(.horizontal, metrics.horizontalMargin)

                // 2.5 Factual 3-Candidate Editorial Title Quick-Switch Bar (zero hallucination, 1-tap switch or custom edit)
                if let candidates = lastOutput?.suggestedTitles, !candidates.isEmpty {
                    titleCandidateSwitchStrip(candidates: candidates)
                        .padding(.horizontal, metrics.horizontalMargin)
                }

                // 3. Cooperative Selected Photo Action Bar OR Compact Active-Photo Strip
                if let tappedToken = selectedAssetToken,
                   let output = lastOutput,
                   output.includedTokens.contains(tappedToken)
                {
                    cooperativePhotoActionCard(for: tappedToken)
                        .padding(.horizontal, metrics.horizontalMargin)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else {
                    activePhotoQuickTray
                        .padding(.horizontal, metrics.horizontalMargin)
                }

                // 4. Gentle hint when >4 photos are in the roll -> link straight into 「多页刊」
                if store.snapshot.eligibleFrames.count > 4 {
                    Button {
                        FolioHaptics.selection()
                        onSwitchToCarousel()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "rectangle.portrait.on.rectangle.portrait")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(palette.copperAccent)
                            Text("已选最出彩 \(lastOutput?.includedTokens.count ?? 4) 张入画 · 全部 \(store.snapshot.eligibleFrames.count) 张可在「多页刊」连看")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.secondaryText)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(palette.surface.opacity(0.85))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(palette.border, lineWidth: hairline)
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, metrics.horizontalMargin)
                }
            }
        }
        .onAppear {
            scheduleRender(triggerHeroGuardFeedback: false)
        }
        .onChange(of: currentOutputSignature) { _, _ in
            scheduleRender(triggerHeroGuardFeedback: false)
        }
        .onChange(of: selectedAssetToken) { _, newVal in
            if newVal == nil {
                showSwapTray = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioZeroArtboardFontsDidUpdate)) { _ in
            ArtboardNativeRenderer.shared.clearCaches()
            lastRenderedKey = nil
            scheduleRender(triggerHeroGuardFeedback: false)
        }
        .sheet(item: $editingTextSession) { session in
            inlineTextEditorSheet(session: session)
                .preferredColorScheme(palette.isDark ? .dark : .light)
                .presentationDetents([.height(230)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showAIDirectorSheet) {
            freeformAIDirectorPromptSheet
                .preferredColorScheme(palette.isDark ? .dark : .light)
                .presentationDetents([.height(340), .medium])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "这张照片上写了旁注，换图后怎么处理？",
            isPresented: Binding(
                get: { pendingNoteSwap != nil },
                set: { if !$0 { pendingNoteSwap = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pending = pendingNoteSwap {
                Button("留给新照片：「\(pending.existingNote)」") {
                    store.replaceArtboardPhoto(oldToken: pending.oldToken, with: pending.newToken, keepNote: true)
                    selectedAssetToken = pending.newToken
                    showSwapTray = false
                    pendingNoteSwap = nil
                    onShowToast("已换好图，并保留了旁注")
                }
                Button("换图并清空这句旁注", role: .destructive) {
                    store.replaceArtboardPhoto(oldToken: pending.oldToken, with: pending.newToken, keepNote: false)
                    selectedAssetToken = pending.newToken
                    showSwapTray = false
                    pendingNoteSwap = nil
                    onShowToast("已换好图")
                }
                Button("取消", role: .cancel) {
                    pendingNoteSwap = nil
                }
            }
        }
    }

    // MARK: - 1. 3:4 Artboard Canvas Card + Three Zero-Jargon Micro-Interactions

    private var artboardCanvasCard: some View {
        let cardW = min(metrics.contentWidth - 20, 342)
        let cardH = (cardW * (4.0 / 3.0)).rounded()
        let canvasW = RealPhotoArtboardEngine.canvasWidth
        let canvasH = RealPhotoArtboardEngine.canvasHeight
        let scaleX = cardW / canvasW
        let scaleY = cardH / canvasH

        return HStack {
            Spacer(minLength: 0)
            ZStack(alignment: .topLeading) {
                // Base rendered Display P3 artboard (fades to 12% during Hold 「原片」 X-Ray peek!)
                Group {
                    if let uiImg = renderedImage {
                        Image(uiImage: uiImg)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fill)
                            .frame(width: cardW, height: cardH)
                            .clipped()
                            .opacity(isXRayActive ? 0.12 : 1.0)
                            .animation(reduceMotion ? .none : .easeOut(duration: 0.20), value: isXRayActive)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.surface)
                            if let failMsg = renderFailedMessage, !isRendering {
                                VStack(spacing: 10) {
                                    Image(systemName: "photo.badge.exclamationmark")
                                        .font(.system(size: 22, weight: .light))
                                        .foregroundStyle(palette.secondaryText)
                                    Text(failMsg)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(palette.secondaryText)
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 20)
                                    Button("重新渲染") {
                                        FolioHaptics.selection()
                                        lastRenderedKey = nil
                                        renderFailedMessage = nil
                                        scheduleRender(triggerHeroGuardFeedback: false)
                                    }
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.copperAccent)
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 32)
                                    .background(palette.copperFill)
                                    .clipShape(Capsule())
                                }
                            } else {
                                VStack(spacing: 10) {
                                    ProgressView()
                                        .tint(palette.copperAccent)
                                    Text("正在读懂画面，为你排一版…")
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(palette.secondaryText)
                                }
                            }
                        }
                        .frame(width: cardW, height: cardH)
                    }
                }

                // Micro-interaction 1: Hold 「原片」 X-Ray Peek Overlay (100% Un-redrawn Originals + Framing Bounds)
                if isXRayActive, let output = lastOutput {
                    ForEach(output.includedTokens, id: \.self) { token in
                        if let rect = activePhotoRects[token] {
                            let viewRect = CGRect(
                                x: rect.minX * scaleX,
                                y: rect.minY * scaleY,
                                width: rect.width * scaleX,
                                height: rect.height * scaleY
                            )
                            ZStack {
                                if let origImg = LocalAssetStore.shared.loadDisplayUIImage(for: token, tier: .display) {
                                    Image(uiImage: origImg)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: viewRect.width, height: viewRect.height)
                                        .clipped()
                                }
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .stroke(Color.white.opacity(0.82), lineWidth: 1.2)
                                    .frame(width: viewRect.width, height: viewRect.height)
                            }
                            .position(x: viewRect.midX, y: viewRect.midY)
                        }
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }

                // Micro-interaction 2: 0.65s Warm-Amber Face-Avoidance Breathing Halo (Real Solver Coordinates Only!)
                if !isXRayActive, faceHaloOpacity > 0.005, let zones = lastReport?.protectedFaceZones, !zones.isEmpty {
                    ForEach(Array(zones.enumerated()), id: \.offset) { _, zone in
                        let r = CGRect(
                            x: zone.canvasRect.minX * scaleX,
                            y: zone.canvasRect.minY * scaleY,
                            width: zone.canvasRect.width * scaleX,
                            height: zone.canvasRect.height * scaleY
                        )
                        RoundedRectangle(cornerRadius: max(6, min(r.width, r.height) * 0.24), style: .continuous)
                            .stroke(Color(hex: "#E5AA58"), lineWidth: 1.25)
                            .background(
                                RoundedRectangle(cornerRadius: max(6, min(r.width, r.height) * 0.24), style: .continuous)
                                    .fill(Color(hex: "#E5AA58").opacity(0.08))
                            )
                            .frame(width: max(18, r.width), height: max(18, r.height))
                            .position(x: r.midX, y: r.midY)
                            .opacity(faceHaloOpacity)
                    }
                    .allowsHitTesting(false)
                }

                // Selected photo warm copper highlight ring
                if !isXRayActive, let sel = selectedAssetToken, let rect = activePhotoRects[sel] {
                    let viewRect = CGRect(
                        x: rect.minX * scaleX,
                        y: rect.minY * scaleY,
                        width: rect.width * scaleX,
                        height: rect.height * scaleY
                    )
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(palette.copperAccent, lineWidth: 2.2)
                        .frame(width: viewRect.width, height: viewRect.height)
                        .position(x: viewRect.midX, y: viewRect.midY)
                        .allowsHitTesting(false)
                }

                // Micro-interaction 3: Restrained Warm-Copper Pin on Pinned Hero (UI Overlay Only, Auto-Hidden on Export!)
                if !isXRayActive,
                   let pinnedToken = store.snapshot.userLockedCoverToken,
                   let heroRect = activePhotoRects[pinnedToken]
                {
                    let vx = heroRect.maxX * scaleX - 13
                    let vy = heroRect.minY * scaleY + 13
                    ZStack {
                        Circle()
                            .fill(Color(hex: "#B56A3B").opacity(0.92))
                            .frame(width: 20, height: 20)
                            .shadow(color: Color.black.opacity(0.28), radius: 3, y: 1.5)
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Color(hex: "#FFF9F2"))
                    }
                    .scaleEffect(pinPulseScale)
                    .position(x: vx, y: vy)
                    .allowsHitTesting(false)
                    .accessibilityLabel("已钉住当主角")
                }

                // Tap gesture layer for cooperative light editing (tap photo or tap editable text)
                Color.clear
                    .contentShape(Rectangle())
                    .frame(width: cardW, height: cardH)
                    .onTapGesture { location in
                        handleCanvasTap(at: location, canvasDisplaySize: CGSize(width: cardW, height: cardH))
                    }

                // Top-right quiet 「原片」 hold-to-peek capsule + top-center X-Ray reassurance pill
                VStack {
                    HStack(alignment: .center, spacing: 6) {
                        if isXRayActive {
                            Text(store.snapshot.hasAnyActiveColorGrade ? "原片零重绘 · 仅轻调光影" : "原片零重绘 · 只做了留白与取景")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Color.black.opacity(0.76))
                                .clipShape(Capsule())
                                .transition(.opacity)
                        }
                        Spacer(minLength: 4)
                        originalPeekPill
                    }
                    .padding(10)

                    Spacer()

                    // Gentle 2.2s bottom micro-feedback pills (zero jargon!)
                    if let guardMsg = heroGuardBanner {
                        microFeedbackPill(text: guardMsg, icon: "pin.fill")
                            .padding(.bottom, 10)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    } else if let faceMsg = faceAvoidBanner {
                        microFeedbackPill(text: faceMsg, icon: "sparkles")
                            .padding(.bottom, 10)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .frame(width: cardW, height: cardH)
            }
            .frame(width: cardW, height: cardH)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(palette.border, lineWidth: hairline)
            )
            .shadow(color: Color.black.opacity(palette.isDark ? 0.42 : 0.12), radius: 16, y: 8)
            Spacer(minLength: 0)
        }
    }

    private var originalPeekPill: some View {
        HStack(spacing: 4) {
            Image(systemName: isPeekingOriginal ? "eye.fill" : "eye")
                .font(.system(size: 10.5, weight: .semibold))
            Text("原片")
                .font(.system(size: 11.5, weight: .semibold))
        }
        .foregroundStyle(isPeekingOriginal ? Color.white : Color.white.opacity(0.92))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isPeekingOriginal ? palette.copperAccent : Color.black.opacity(0.46))
        .clipShape(Capsule())
        .overlay(
            Capsule().stroke(Color.white.opacity(0.20), lineWidth: 0.75)
        )
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !isPeekingOriginal {
                        FolioHaptics.selection()
                        withAnimation(reduceMotion ? .none : .easeOut(duration: 0.16)) {
                            isPeekingOriginal = true
                        }
                    }
                }
                .onEnded { _ in
                    withAnimation(reduceMotion ? .none : .easeOut(duration: 0.22)) {
                        isPeekingOriginal = false
                    }
                }
        )
        .accessibilityLabel("按住透视原片，确认原图零重绘")
    }

    private func microFeedbackPill(text: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Color(hex: "#F2BE78"))
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.74))
        .clipShape(Capsule())
        .allowsHitTesting(false)
    }

    // MARK: - 2. Scene-Adaptive Narrative Direction Strip + Paper Tone / Title Triggers

    private var detectedScene: RealPhotoSceneDetection {
        lastOutput?.detectedScene ?? RealPhotoArtboardEngine.detectScene(from: store.snapshot)
    }

    private var orderedLayoutKinds: [RealPhotoArtboardLayoutKind] {
        let scene = detectedScene
        guard scene.kind != .general else {
            return RealPhotoArtboardLayoutKind.allCases
        }
        let rec = scene.recommendedLayout
        return [rec] + RealPhotoArtboardLayoutKind.allCases.filter { $0 != rec }
    }

    private var narrativeControlsRow: some View {
        let scene = detectedScene
        let curatedDoc = store.snapshot.curatedArtboardDocument
        let isCuratedActive = (curatedDoc != nil)

        return VStack(alignment: .leading, spacing: 6) {
            // Top bar: Free-Form LLM Artboard Composer status & entry (zero preset scene ceiling!)
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.copperAccent)
                if let doc = curatedDoc {
                    Text("AI 现画 · \(doc.direction.concept)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                } else {
                    Text(scene.badgeText ?? "无网离线速排 · 连大模型可按任意构图自由现画")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button {
                    FolioHaptics.selection()
                    aiPromptError = nil
                    showAIDirectorSheet = true
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 10, weight: .semibold))
                        Text(isCuratedActive ? "换个想法重画" : "AI 自由现画")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.copperAccent)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("artboard_ai_freeform_button")
            }
            .padding(.horizontal, 4)

            HStack(spacing: 7) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        // Active Free-Form AI pill when LLM-authored ArtboardDocument is live
                        if let doc = curatedDoc {
                            Button {
                                FolioHaptics.selection()
                                aiPromptError = nil
                                showAIDirectorSheet = true
                            } label: {
                                HStack(spacing: 4) {
                                    Text("✦")
                                        .font(.system(size: 10, weight: .bold))
                                    Text(doc.direction.concept.count > 9 ? "AI 自由版" : doc.direction.concept)
                                        .font(.system(size: 13, weight: .semibold))
                                }
                                .foregroundStyle(palette.primaryButtonFg)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 34)
                                .background(palette.primaryButtonBg)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        // Offline zero-network starter layouts (strictly airplane-mode / instant local fallbacks)
                        ForEach(orderedLayoutKinds) { kind in
                            let isSelected = (!isCuratedActive && draft.layoutKind == kind)
                            let isRecommended = (!isCuratedActive && scene.kind != .general && scene.recommendedLayout == kind)
                            Button {
                                guard !isSelected else { return }
                                FolioHaptics.selection()
                                let hasPinnedHero = (store.snapshot.userLockedCoverToken != nil)
                                withAnimation(reduceMotion ? .none : .spring(response: 0.30, dampingFraction: 0.85)) {
                                    store.setArtboardLayoutKind(kind)
                                }
                                if hasPinnedHero {
                                    triggerHeroGuardPulse()
                                }
                            } label: {
                                HStack(spacing: 3.5) {
                                    if isRecommended {
                                        Text("✦")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(isSelected ? palette.primaryButtonFg : palette.copperAccent)
                                    }
                                    Text(kind.displayTitle)
                                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                        .foregroundStyle(isSelected ? palette.primaryButtonFg : palette.primaryText)
                                }
                                .padding(.horizontal, 12)
                                .frame(minHeight: 34)
                                .background(isSelected ? palette.primaryButtonBg : palette.surface)
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule().stroke(isSelected ? Color.clear : palette.border, lineWidth: hairline)
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("artboard_layout_\(kind.rawValue)")
                        }
                    }
                    .padding(.vertical, 1)
                }

                // Quick paper/ink tone shift (mutates free-form curated palette in-place when active!)
                Button {
                    FolioHaptics.selection()
                    let hasPinnedHero = (store.snapshot.userLockedCoverToken != nil)
                    store.cycleArtboardToneVariant()
                    if hasPinnedHero {
                        triggerHeroGuardPulse()
                    }
                } label: {
                    Image(systemName: "paintpalette")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                        .frame(width: 34, height: 34)
                        .background(palette.surface)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(palette.border, lineWidth: hairline))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换画报纸感配色")

                // Title editor button (manual edit always wins over factual auto-title)
                Button {
                    FolioHaptics.selection()
                    let cur = draft.customTitle ?? store.snapshot.narrativeAnchor ?? lastOutput?.suggestedTitles.first ?? ""
                    editingDraftText = cur
                    editingTextSession = EditableTextSession(target: .posterTitle, initialText: cur)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "character.textbox")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text((draft.customTitle?.isEmpty == false || !draft.hideAutoTitle) ? "改标题" : "写标题")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(palette.copperAccent)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 34)
                    .background(palette.copperFill)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func titleCandidateSwitchStrip(candidates: [String]) -> some View {
        let activeTitle: String? = {
            if let custom = draft.customTitle, !custom.isEmpty { return custom }
            if let anchor = store.snapshot.narrativeAnchor, !anchor.isEmpty { return anchor }
            if draft.hideAutoTitle { return nil }
            return candidates.first
        }()
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Text("标题")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.secondaryText)
                ForEach(candidates, id: \.self) { candidate in
                    let isSelected = (activeTitle == candidate)
                    Button {
                        FolioHaptics.selection()
                        store.setArtboardCustomTitle(candidate)
                    } label: {
                        Text(candidate)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? palette.primaryButtonFg : palette.primaryText)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 28)
                            .background(isSelected ? palette.primaryButtonBg : palette.surface)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().stroke(isSelected ? Color.clear : palette.border, lineWidth: hairline)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private var freeformAIDirectorPromptSheet: some View {
        let inspirationChips: [String] = [
            "滑雪海拔档案 · 右上竖排宋体",
            "Livehouse 演出票根 · 暗调粗黑",
            "展览图录单页 · 大留白不对称",
            "胶片接触印相 · 手帐注脚"
        ]
        return NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("不套固定场景模板——大模型直接用画布原语（18 款字体、横竖排、蒙版、矢量线与实采色卡）现画一版，本机 R1–R4 物理引擎兜底防压脸与对比度。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.secondaryText)
                    .lineSpacing(2)

                TextField("说说想要的感觉（留空则让大模型读懂画面自由发挥）", text: $aiPromptDraft)
                    .font(.system(size: 15))
                    .foregroundStyle(palette.primaryText)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(palette.copperStroke, lineWidth: 1)
                    )
                    .submitLabel(.go)
                    .onSubmit {
                        submitFreeformAIDirectorPrompt()
                    }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(inspirationChips, id: \.self) { chip in
                            Button {
                                FolioHaptics.selection()
                                aiPromptDraft = chip
                                aiPromptError = nil
                            } label: {
                                Text(chip)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.primaryText)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(palette.ghostButtonBg)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if let aiPromptError {
                    Text(aiPromptError)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.dangerText)
                }

                Button {
                    submitFreeformAIDirectorPrompt()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 14, weight: .semibold))
                        Text(aiPromptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "读懂画面 · 自由现画" : "按这个想法现画")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(palette.primaryButtonBg)
                    .foregroundStyle(palette.primaryButtonFg)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)
            }
            .padding(18)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle("AI 自由现画")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showAIDirectorSheet = false }
                        .foregroundStyle(palette.secondaryText)
                }
            }
        }
    }

    private func submitFreeformAIDirectorPrompt() {
        let trimmed = aiPromptDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let errs = PrivacyFirewall.validateSensitiveText(trimmed, fieldLabel: "prompt", maxLength: 160)
            if !errs.isEmpty {
                aiPromptError = "想法限 160 字以内，且请勿输入手机号、邮箱、链接或经纬度"
                FolioHaptics.notifyError()
                return
            }
        }
        aiPromptError = nil
        showAIDirectorSheet = false
        onRequestArtboardAIDirect?(trimmed.isEmpty ? nil : trimmed)
    }

    // MARK: - 3A. Compact Active-Photo Quick Tray (1-Tap Photo Selection + Visual Hero Pin)

    private var activePhotoQuickTray: some View {
        let tokens = lastOutput?.includedTokens ?? RealPhotoArtboardEngine.selectPosterFrames(from: store.snapshot, draft: draft).frames.map(\.assetToken)
        let heroToken = lastOutput?.heroToken ?? store.snapshot.coverAssetToken

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                ForEach(Array(tokens.enumerated()), id: \.element) { idx, token in
                    let isHero = (token == heroToken)
                    let isPinned = (store.snapshot.userLockedCoverToken == token)
                    let hasNote = !(draft.notesByAssetToken[token]?.isEmpty ?? true)
                    Button {
                        FolioHaptics.selection()
                        withAnimation(reduceMotion ? .none : .easeOut(duration: 0.18)) {
                            selectedAssetToken = token
                        }
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Group {
                                if let img = LocalAssetStore.shared.loadDisplayUIImage(for: token, tier: .analysis) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 46, height: 46)
                                        .clipped()
                                } else {
                                    Rectangle()
                                        .fill(palette.surface)
                                        .frame(width: 46, height: 46)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(isHero ? palette.copperAccent : palette.border, lineWidth: isHero ? 1.8 : hairline)
                            )

                            if isPinned {
                                Circle()
                                    .fill(Color(hex: "#B56A3B"))
                                    .frame(width: 15, height: 15)
                                    .overlay(
                                        Image(systemName: "pin.fill")
                                            .font(.system(size: 8, weight: .bold))
                                            .foregroundStyle(Color.white)
                                    )
                                    .offset(x: 4, y: -4)
                            } else if hasNote {
                                Circle()
                                    .fill(palette.primaryButtonBg)
                                    .frame(width: 15, height: 15)
                                    .overlay(
                                        Image(systemName: "quote.opening")
                                            .font(.system(size: 7.5, weight: .bold))
                                            .foregroundStyle(palette.primaryButtonFg)
                                    )
                                    .offset(x: 4, y: -4)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("第 \(idx + 1) 张照片\(isPinned ? "，已钉住当主角" : "")，轻点可钉主角、写旁注或换图")
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 2) {
                    Text("轻点照片或文字")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                    Text("钉主角 · 写旁注 · 换图")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(palette.border, lineWidth: hairline)
            )
        }
    }

    // MARK: - 3B. Cooperative Light-Edit Photo Action Bar

    private func cooperativePhotoActionCard(for token: String) -> some View {
        let isPinned = (store.snapshot.userLockedCoverToken == token)
        let currentNote = draft.notesByAssetToken[token] ?? ""

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(isPinned ? "当前主角照片" : "已选中这张照片")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                if !currentNote.isEmpty {
                    Text("· 「\(currentNote)」")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        selectedAssetToken = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 28, height: 28)
                }
            }

            HStack(spacing: 7) {
                // 1. Pin / Unpin Hero
                Button {
                    if isPinned {
                        FolioHaptics.selection()
                        store.unpinArtboardHero()
                        onShowToast("已松开主角小钉")
                    } else {
                        FolioHaptics.lightImpact()
                        store.pinArtboardHero(assetToken: token)
                        triggerHeroGuardPulse(customMessage: "已钉住 · 换讲法都以它为主角")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isPinned ? "pin.slash.fill" : "pin.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text(isPinned ? "松开主角" : "钉住当主角")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(isPinned ? palette.copperFill : palette.primaryButtonBg)
                    .foregroundStyle(isPinned ? palette.copperAccent : palette.primaryButtonFg)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                // 2. Write / Edit Photo-Bound Note
                Button {
                    FolioHaptics.selection()
                    editingDraftText = currentNote
                    editingTextSession = EditableTextSession(target: .photoNote(assetToken: token), initialText: currentNote)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "text.bubble")
                            .font(.system(size: 11, weight: .semibold))
                        Text(currentNote.isEmpty ? "写旁注" : "改旁注")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(palette.ghostButtonBg)
                    .foregroundStyle(palette.primaryText)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                // 3. Swap Photo
                Button {
                    FolioHaptics.selection()
                    if replacementCandidates.isEmpty {
                        onOpenUnselectedPool()
                    } else {
                        withAnimation(.easeOut(duration: 0.18)) {
                            showSwapTray.toggle()
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 11, weight: .semibold))
                        Text("换一张")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(showSwapTray ? palette.copperFill : palette.ghostButtonBg)
                    .foregroundStyle(showSwapTray ? palette.copperAccent : palette.primaryText)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                // 4. Fine-Tune Darkroom Grade
                Button {
                    FolioHaptics.selection()
                    onOpenFineTune(token)
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 40, height: 38)
                        .background(palette.ghostButtonBg)
                        .foregroundStyle(palette.primaryText)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("细调光影")
            }

            if showSwapTray && !replacementCandidates.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(replacementCandidates, id: \.assetToken) { candidate in
                            Button {
                                FolioHaptics.selection()
                                if let existingNote = draft.notesByAssetToken[token], !existingNote.isEmpty {
                                    pendingNoteSwap = PendingNoteSwapPrompt(
                                        oldToken: token,
                                        newToken: candidate.assetToken,
                                        existingNote: existingNote
                                    )
                                } else {
                                    store.replaceArtboardPhoto(oldToken: token, with: candidate.assetToken, keepNote: false)
                                    selectedAssetToken = candidate.assetToken
                                    showSwapTray = false
                                    onShowToast("已换好照片")
                                }
                            } label: {
                                if let img = LocalAssetStore.shared.loadDisplayUIImage(for: candidate.assetToken, tier: .analysis) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 54, height: 54)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(palette.border, lineWidth: hairline)
                                        )
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .padding(12)
        .background(palette.dockSurface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.copperStroke, lineWidth: hairline)
        )
    }

    // MARK: - Inline Single-Line Text Editor Sheet

    private func inlineTextEditorSheet(session: EditableTextSession) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                TextField(session.target.placeholder, text: $editingDraftText)
                    .font(.system(size: 16))
                    .foregroundStyle(palette.primaryText)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(palette.copperStroke, lineWidth: 1)
                    )
                    .submitLabel(.done)
                    .onSubmit {
                        commitTextEdit(session: session)
                    }

                if session.target == .posterTitle, let candidates = lastOutput?.suggestedTitles, !candidates.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(candidates, id: \.self) { candidate in
                                Button {
                                    FolioHaptics.selection()
                                    editingDraftText = candidate
                                    commitTextEdit(session: session)
                                } label: {
                                    Text(candidate)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(palette.primaryText)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(palette.ghostButtonBg)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                HStack(spacing: 10) {
                    if !session.initialText.isEmpty {
                        Button("清空并收起该行") {
                            editingDraftText = ""
                            commitTextEdit(session: session)
                        }
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(palette.ghostButtonBg)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Button {
                        commitTextEdit(session: session)
                    } label: {
                        Text("保存")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(palette.primaryButtonBg)
                            .foregroundStyle(palette.primaryButtonFg)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
            .padding(18)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(session.target.promptTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { editingTextSession = nil }
                        .foregroundStyle(palette.secondaryText)
                }
            }
        }
    }

    private func commitTextEdit(session: EditableTextSession) {
        let trimmed = editingDraftText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch session.target {
        case .photoNote(let token):
            store.setArtboardNote(trimmed.isEmpty ? nil : trimmed, forAssetToken: token)
            onShowToast(trimmed.isEmpty ? "已收起这句旁注" : "旁注已跟着这张照片存好")
        case .posterTitle:
            store.setArtboardCustomTitle(trimmed.isEmpty ? nil : trimmed)
            onShowToast(trimmed.isEmpty ? "已收起标题" : "标题已更新")
        case .footNote:
            store.setArtboardCustomFootNote(trimmed.isEmpty ? nil : trimmed)
            onShowToast(trimmed.isEmpty ? "已收起落款" : "票根落款已更新")
        }
        editingTextSession = nil
    }

    private var emptyPosterState: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.portrait.inset.filled")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(palette.secondaryText)
            Text("当前画报里的照片都已收起")
                .font(FolioFonts.action())
                .foregroundStyle(palette.primaryText)
            if !store.snapshot.culledFrames.isEmpty {
                Button("找回照片（\(store.snapshot.culledFrames.count)）") {
                    onOpenUnselectedPool()
                }
                .font(FolioFonts.action())
                .padding(.horizontal, 18)
                .frame(minHeight: 42)
                .background(palette.ghostButtonBg)
                .foregroundStyle(palette.primaryText)
                .clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    // MARK: - Interaction & Render Helpers

    private func handleCanvasTap(at location: CGPoint, canvasDisplaySize: CGSize) {
        guard canvasDisplaySize.width > 1, canvasDisplaySize.height > 1,
              let output = lastOutput
        else { return }
        let solvedDoc = lastReport?.document ?? output.document
        let norm = CGPoint(
            x: max(0, min(1, location.x / canvasDisplaySize.width)),
            y: max(0, min(1, location.y / canvasDisplaySize.height))
        )

        // 1. Check editable text hit first
        if let textHit = RealPhotoArtboardEngine.hitTestEditableText(
            atNormalizedPoint: norm,
            in: solvedDoc,
            bindingMap: output.textNodeBindingMap
        ) {
            FolioHaptics.selection()
            editingDraftText = textHit.currentText
            editingTextSession = EditableTextSession(target: textHit.target, initialText: textHit.currentText)
            return
        }

        // 2. Check photo hit
        if let photoToken = RealPhotoArtboardEngine.hitTestPhotoToken(
            atNormalizedPoint: norm,
            in: solvedDoc,
            tokenMap: output.photoNodeTokenMap
        ) {
            FolioHaptics.selection()
            withAnimation(reduceMotion ? .none : .easeOut(duration: 0.18)) {
                selectedAssetToken = (selectedAssetToken == photoToken) ? nil : photoToken
            }
            return
        }

        // 3. Tapped empty margin -> dismiss selection
        if selectedAssetToken != nil {
            withAnimation(.easeOut(duration: 0.16)) {
                selectedAssetToken = nil
            }
        }
    }

    private func scheduleRender(triggerHeroGuardFeedback: Bool) {
        let snap = store.snapshot
        let sig = currentOutputSignature
        guard sig != lastRenderedKey || renderedImage == nil else { return }

        renderTask?.cancel()
        isRendering = true
        renderFailedMessage = nil

        renderTask = Task.detached(priority: .userInitiated) {
            guard let output = RealPhotoArtboardEngine.buildArtboard(from: snap) else {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self.isRendering = false
                    self.renderFailedMessage = "暂时无法生成画报预览，点下方重试或换一张主角"
                }
                return
            }
            var (cgOpt, report) = RealPhotoArtboardEngine.render(
                output: output,
                scale: 0.85,
                strict: true
            )
            // Interactive preview must never spin forever when strict R1 rejects a tight face/pet crop;
            // export path (`exportStrict1200x1600JPEG`) still enforces strict=true.
            if cgOpt == nil {
                let fallback = RealPhotoArtboardEngine.render(
                    output: output,
                    scale: 0.85,
                    strict: false
                )
                cgOpt = fallback.image
                report = fallback.report
            }
            let uiImg = cgOpt.map { UIImage(cgImage: $0) }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self.isRendering = false
                self.lastOutput = output
                self.lastReport = report
                self.lastRenderedKey = sig
                if let uiImg {
                    self.renderedImage = uiImg
                    self.renderFailedMessage = nil
                } else if self.renderedImage == nil {
                    self.renderFailedMessage = "照片预览读取失败，点下方重试"
                }
                if report.protectedFaceCount > 0 && self.lastFaceHaloSignature != sig {
                    self.lastFaceHaloSignature = sig
                    self.triggerFaceAvoidHalo(report: report)
                }
                if triggerHeroGuardFeedback {
                    self.triggerHeroGuardPulse()
                }
            }
        }
    }

    private func triggerFaceAvoidHalo(report: ArtboardSolverResult) {
        let zones = report.protectedFaceZones
        guard !zones.isEmpty else { return }
        let humanCount = zones.filter { $0.kind == .human }.count
        let petCount = zones.filter { $0.kind == .pet }.count

        let message: String
        if humanCount > 0 && petCount > 0 {
            message = "悄悄让开了笑脸和小家伙"
        } else if petCount > 0 {
            message = "悄悄让开了毛孩子的脸"
        } else {
            message = "悄悄让开了 \(humanCount) 张笑脸"
        }

        faceHaloTask?.cancel()
        faceHaloTask = Task { @MainActor in
            withAnimation(.easeIn(duration: reduceMotion ? 0.16 : 0.24)) {
                faceHaloOpacity = 0.72
                faceAvoidBanner = message
            }
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: reduceMotion ? 0.18 : 0.33)) {
                faceHaloOpacity = 0
            }
            try? await Task.sleep(nanoseconds: 1_880_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                faceAvoidBanner = nil
            }
        }
    }

    private func triggerHeroGuardPulse(customMessage: String = "守住了你定的主角") {
        heroGuardTask?.cancel()
        heroGuardTask = Task { @MainActor in
            if !reduceMotion {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.60)) {
                    pinPulseScale = 1.24
                }
            }
            withAnimation(.easeOut(duration: 0.18)) {
                heroGuardBanner = customMessage
            }
            try? await Task.sleep(nanoseconds: 240_000_000)
            guard !Task.isCancelled else { return }
            if !reduceMotion {
                withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                    pinPulseScale = 1.0
                }
            }
            try? await Task.sleep(nanoseconds: 1_750_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                heroGuardBanner = nil
            }
        }
    }
}
#endif
