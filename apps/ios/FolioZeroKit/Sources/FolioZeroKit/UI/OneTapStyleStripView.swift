import SwiftUI

#if canImport(UIKit)
import UIKit

/// Main-canvas 5-capsule one-tap whole-group style strip (`原图 / 清透 / 暖阳 / 柔雾 / 黑白` + `细调`).
/// Each capsule renders a genuine 26×26 live preview thumbnail of the active cover photo.
public struct OneTapStyleStripView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let onOpenFineTune: () -> Void
    public let onAfterApplyPreset: (DarkroomPreset) -> Void

    @Environment(\.displayScale) private var displayScale
    @State private var thumbnails: [DarkroomPreset: UIImage] = [:]
    @State private var loadedForToken: String?

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        onOpenFineTune: @escaping () -> Void,
        onAfterApplyPreset: @escaping (DarkroomPreset) -> Void = { _ in }
    ) {
        self.store = store
        self.palette = palette
        self.onOpenFineTune = onOpenFineTune
        self.onAfterApplyPreset = onAfterApplyPreset
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var referenceToken: String? {
        store.snapshot.coverAssetToken ?? store.snapshot.eligibleFrames.first?.assetToken
    }

    private var activePreset: DarkroomPreset {
        store.snapshot.activeOneTapPreset
    }

    private var recommendedPreset: DarkroomPreset? {
        store.recommendedPresetForCurrentRoll()
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DarkroomPreset.allCases) { preset in
                    styleCapsule(preset: preset)
                }

                Rectangle()
                    .fill(palette.border)
                    .frame(width: hairline, height: 24)
                    .padding(.horizontal, 2)

                Button {
                    FolioHaptics.selection()
                    onOpenFineTune()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 12, weight: .semibold))
                        Text("细调")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 40)
                    .background(palette.surface)
                    .foregroundStyle(palette.primaryText)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(palette.border, lineWidth: hairline))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("细调单张或整组颜色")
            }
            .padding(.vertical, 2)
        }
        .task(id: referenceToken) {
            await loadPreviewThumbnails()
        }
    }

    private func styleCapsule(preset: DarkroomPreset) -> some View {
        let isSelected = activePreset == preset
        let isRecommended = (recommendedPreset == preset) && !isSelected

        return Button {
            FolioHaptics.selection()
            _ = store.applyOneTapStylePreset(preset)
            onAfterApplyPreset(preset)
        } label: {
            HStack(spacing: 6) {
                Group {
                    if let thumb = thumbnails[preset] {
                        Image(uiImage: thumb)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Rectangle()
                            .fill(palette.ghostButtonBg)
                    }
                }
                .frame(width: 26, height: 26)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 3) {
                        Text(preset.displayName)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? palette.copperAccent : palette.primaryText)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        if isRecommended {
                            Circle()
                                .fill(palette.copperAccent)
                                .frame(width: 4.5, height: 4.5)
                        }
                    }
                }
            }
            .padding(.leading, 6)
            .padding(.trailing, 11)
            .frame(minHeight: 40)
            .background(isSelected ? palette.copperFill : palette.surface)
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(
                    isSelected ? palette.copperAccent : palette.border,
                    lineWidth: isSelected ? 1.2 : hairline
                )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            isRecommended
                ? "套用\(preset.displayName)风格，上次常用"
                : "套用\(preset.displayName)风格"
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func loadPreviewThumbnails() async {
        guard let token = referenceToken else {
            thumbnails = [:]
            loadedForToken = nil
            return
        }
        if loadedForToken == token && thumbnails.count == DarkroomPreset.allCases.count {
            return
        }
        let generated: [DarkroomPreset: UIImage] = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                guard let url = LocalAssetStore.shared.fileURL(for: token),
                      let baseCG = LocalAssetStore.downsampleImage(at: url, maxPixelSize: 120)
                else {
                    continuation.resume(returning: [:])
                    return
                }
                var map: [DarkroomPreset: UIImage] = [:]
                for preset in DarkroomPreset.allCases {
                    let cg = preset == .original
                        ? baseCG
                        : DarkroomRenderer.shared.renderGradedCGImage(
                            source: baseCG,
                            grade: preset.baseGrade,
                            isMonochrome: preset.isMonochrome
                        )
                    map[preset] = UIImage(cgImage: cg)
                }
                continuation.resume(returning: map)
            }
        }
        guard !Task.isCancelled, token == referenceToken else { return }
        thumbnails = generated
        loadedForToken = token
    }
}

/// Lightweight bottom in-place photo action drawer triggered on tapping any photo in the grid or carousel.
/// Keeps the user on the main canvas (no full-screen jump):
/// Row 1: Set as Hero / Fine-Tune This Photo / Fold Away (with gentle unlock prompt when pinned) / Done
/// Row 2: Horizontal strip of same-group replacement candidates (hidden automatically when none exist).
public struct InPlaceTileActionDockView: View {
    @ObservedObject public var store: SurfaceStore
    public let assetToken: String
    public let palette: DarkroomPalette
    public let onFineTune: (String) -> Void
    public let onDismiss: () -> Void
    public let onSwapPerformed: (String) -> Void

    @Environment(\.displayScale) private var displayScale
    @State private var showLockedNotice: Bool = false

    public init(
        store: SurfaceStore,
        assetToken: String,
        palette: DarkroomPalette,
        onFineTune: @escaping (String) -> Void,
        onDismiss: @escaping () -> Void,
        onSwapPerformed: @escaping (String) -> Void
    ) {
        self.store = store
        self.assetToken = assetToken
        self.palette = palette
        self.onFineTune = onFineTune
        self.onDismiss = onDismiss
        self.onSwapPerformed = onSwapPerformed
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var frame: SemanticFrame? {
        store.snapshot.frames.first(where: { $0.assetToken == assetToken })
    }

    private var isHero: Bool {
        store.snapshot.coverAssetToken == assetToken
    }

    private var isLocked: Bool {
        frame?.locked == true || store.snapshot.lockedAssets[assetToken]?.locked == true
    }

    /// Replacement candidates computed strictly against the CURRENT publish mode's active members
    /// (so a photo displayed on slide 10 of Carousel is never wrongly offered as an unselected replacement).
    private var replacementCandidates: [SemanticFrame] {
        let activeTokens: Set<String> = switch store.snapshot.publishMode {
        case .artboardPoster:
            Set(RealPhotoArtboardEngine.selectPosterFrames(
                from: store.snapshot,
                draft: store.snapshot.resolvedArtboardDraft()
            ).frames.map(\.assetToken))
        case .momentsGrid:
            Set(store.snapshot.plannedMomentsCells().map(\.frame.assetToken))
        case .xiaohongshuCarousel:
            Set(store.snapshot.plannedCarouselSlides().flatMap { $0.frames.map(\.assetToken) })
        case .longFormZine:
            Set(store.snapshot.eligibleFrames.map(\.assetToken))
        }
        let overflowEligible = store.snapshot.eligibleFrames.filter { !activeTokens.contains($0.assetToken) }
        let unselected = store.snapshot.culledFrames.filter { LocalAssetStore.shared.hasAsset(for: $0.assetToken) }
        let combined = overflowEligible + unselected
        let targetCluster = frame?.clusterId
        return combined.sorted { a, b in
            let aSame = (a.clusterId == targetCluster)
            let bSame = (b.clusterId == targetCluster)
            if aSame != bSame { return aSame }
            return a.aestheticsScore > b.aestheticsScore
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Row 1: Single-hand core actions
            HStack(spacing: 8) {
                actionChip(
                    title: isHero ? "已设主图" : "设为主图",
                    icon: isHero ? "star.fill" : "star",
                    highlighted: isHero
                ) {
                    FolioHaptics.lightImpact()
                    if isHero {
                        store.setFrameLocked(assetToken: assetToken, locked: !isLocked, isCover: true)
                    } else {
                        store.setCoverAsset(assetToken: assetToken)
                    }
                    showLockedNotice = false
                }

                actionChip(title: "微调这张", icon: "slider.horizontal.3", highlighted: false) {
                    FolioHaptics.selection()
                    onFineTune(assetToken)
                }

                actionChip(title: "先收起", icon: "eye.slash", highlighted: false) {
                    if isLocked {
                        FolioHaptics.selection()
                        withAnimation(.easeOut(duration: 0.16)) {
                            showLockedNotice = true
                        }
                    } else {
                        FolioHaptics.lightImpact()
                        store.cullFrame(assetToken: assetToken, reason: "先收起")
                        onDismiss()
                    }
                }

                Spacer(minLength: 4)

                Button("完成") {
                    FolioHaptics.selection()
                    onDismiss()
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.copperAccent)
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            }

            if showLockedNotice && isLocked {
                HStack(spacing: 8) {
                    Text("这张已固定，先取消固定才可收起")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                    Button("取消固定") {
                        FolioHaptics.selection()
                        store.setFrameLocked(assetToken: assetToken, locked: false, isCover: isHero)
                        showLockedNotice = false
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.copperAccent)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(palette.copperFill)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            // Row 2: In-place candidate replacement strip (only shown when replacements exist)
            let candidates = replacementCandidates
            if !candidates.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("点一张原地替换")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(candidates.prefix(12)) { cand in
                                let meta = store.snapshot.frameLocalMetadata[cand.assetToken]
                                let reason: String = {
                                    if cand.clusterId == frame?.clusterId {
                                        return "同组替补"
                                    }
                                    if cand.isCulled {
                                        return shortReasonTag(FrameLocalMetadata.plainCullReason(for: cand, metadata: meta))
                                    }
                                    return shortReasonTag(meta?.selectionReason ?? cand.sceneCategory.displayName)
                                }()

                                Button {
                                    FolioHaptics.lightImpact()
                                    if store.swapFrameInGrid(replacing: assetToken, with: cand.assetToken) {
                                        onSwapPerformed(cand.assetToken)
                                    }
                                } label: {
                                    VStack(spacing: 4) {
                                        GradedPhotoView(
                                            assetToken: cand.assetToken,
                                            grade: cand.manualGrade,
                                            isMonochrome: store.isMonochrome(assetToken: cand.assetToken),
                                            tier: .analysis,
                                            saliencyBox: cand.saliencyBox
                                        )
                                        .frame(width: 54, height: 54)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .stroke(palette.border, lineWidth: hairline)
                                        )

                                        Text(reason)
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(palette.secondaryText)
                                            .lineLimit(1)
                                            .frame(width: 56)
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("换成这张，\(reason)")
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(palette.dockSurface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(palette.border, lineWidth: hairline)
        )
        .shadow(color: Color.black.opacity(palette.isDark ? 0.28 : 0.10), radius: 14, y: 5)
    }

    private func actionChip(
        title: String,
        icon: String,
        highlighted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 38)
            .background(highlighted ? palette.copperFill : palette.ghostButtonBg)
            .foregroundStyle(highlighted ? palette.copperAccent : palette.primaryText)
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(highlighted ? palette.copperStroke : Color.clear, lineWidth: hairline)
            )
        }
        .buttonStyle(.plain)
    }

    private func shortReasonTag(_ raw: String) -> String {
        if raw.contains("很像") { return "相似" }
        if raw.contains("截图") || raw.contains("文档") { return "截图" }
        if raw.contains("闭") { return "闭眼" }
        if raw.contains("糊") { return "微糊" }
        if raw.contains("替换") { return "已换下" }
        if raw.contains("收起") { return "已收起" }
        if raw.contains("清楚") { return "更清楚" }
        if raw.contains("睁") { return "睁眼" }
        return String(raw.prefix(4))
    }
}
#endif
