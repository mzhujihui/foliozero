import SwiftUI

#if canImport(UIKit)
import UIKit

/// Format ①: Clean 1–9 Breathing Moments Grid Studio.
/// - Clean borderless photography (zero permanent copper outline on hero, zero redundant outer card chrome).
/// - 1 photo renders at its authentic natural aspect ratio (never forced square crop).
/// - 5 / 7 / 8 photos show a gentle single-line suggestion ("排成 4 / 6 / 9 张更整齐 · 一键整理") without silently deleting photos.
/// - Tap any photo -> selects in-place and reveals lightweight bottom action/swap drawer.
/// - Long-press drag -> reorders tiles directly and persists `activeMomentsOrder` independently from Carousel.
public struct MomentsGridView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let metrics: FolioMetrics
    @Binding public var selectedAssetToken: String?
    public let isComparingOriginal: Bool
    public let onOpenFineTune: (String) -> Void
    public let onOpenUnselectedPool: () -> Void
    public let onShowToast: (String) -> Void

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draggedAssetToken: String?

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        metrics: FolioMetrics,
        selectedAssetToken: Binding<String?>,
        isComparingOriginal: Bool = false,
        onOpenFineTune: @escaping (String) -> Void,
        onOpenUnselectedPool: @escaping () -> Void,
        onShowToast: @escaping (String) -> Void
    ) {
        self.store = store
        self.palette = palette
        self.metrics = metrics
        _selectedAssetToken = selectedAssetToken
        self.isComparingOriginal = isComparingOriginal
        self.onOpenFineTune = onOpenFineTune
        self.onOpenUnselectedPool = onOpenUnselectedPool
        self.onShowToast = onShowToast
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var dna: CollectionStyleDNA {
        store.snapshot.computedStyleDNA()
    }

    private var paper: AmbientPaperTheme {
        dna.paperTheme
    }

    private var cells: [MomentsGridCell] {
        store.snapshot.plannedMomentsCells()
    }

    private var extraAvailableCount: Int {
        let activeTokens = Set(cells.map(\.frame.assetToken))
        let overflowEligible = store.snapshot.eligibleFrames.filter { !activeTokens.contains($0.assetToken) }.count
        let culledCount = store.snapshot.culledFrames.count
        return overflowEligible + culledCount
    }

    private var headerTitle: String {
        if let anchor = store.snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines),
           !anchor.isEmpty
        {
            return anchor
        }
        if store.snapshot.isBuiltInDemo {
            return BuiltInFixtures.defaultDemoTitle
        }
        // Derive date strictly from active grid cells (never from culled photos)
        if let firstDate = cells.compactMap({ store.snapshot.frameLocalMetadata[$0.frame.assetToken]?.capturedDate }).min() {
            let cal = Calendar.current
            let m = cal.component(.month, from: firstDate)
            let d = cal.component(.day, from: firstDate)
            return "\(m)月\(d)日"
        }
        let trimmed = store.snapshot.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.isEmpty || trimmed == "这组照片") ? "未命名卷" : trimmed
    }

    /// Gentle, non-destructive neatness suggestion for uneven WeChat Moments counts (5 / 7 / 8).
    private var tidyGridSuggestion: (targetCount: Int, label: String)? {
        switch cells.count {
        case 5:
            let canFillTo6 = extraAvailableCount > 0
            return canFillTo6
                ? (6, "排成 4 或 6 张更整齐 · 去备选调整")
                : (4, "排成 4 张更整齐 · 去备选调整")
        case 7:
            return (6, "排成 6 或 9 张更整齐 · 去备选调整")
        case 8:
            let canFillTo9 = extraAvailableCount > 0
            return canFillTo9
                ? (9, "排成 6 或 9 张更整齐 · 去备选调整")
                : (6, "排成 6 张更整齐 · 去备选调整")
        default:
            return nil
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let alert = store.fallbackAlert {
                FallbackErrorCardView(alert: alert, palette: palette) {
                    store.dismissFallbackAlert()
                }
            }

            if cells.isEmpty {
                emptyDraftState
            } else {
                compactHeaderRow
                adaptiveGridPlate

                if let suggestion = tidyGridSuggestion {
                    Button {
                        onOpenUnselectedPool()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.copperAccent)
                            Text(suggestion.label)
                                .font(FolioType.label)
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.secondaryText)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(palette.surface.opacity(0.65))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if extraAvailableCount > 0 {
                    extraCandidatesHintRow
                }
            }
        }
        .padding(.horizontal, metrics.horizontalMargin)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .onTapGesture {
            if selectedAssetToken != nil {
                selectedAssetToken = nil
            }
        }
    }

    // MARK: - Quiet Compact Header (Follows Workspace Chrome Palette for High Contrast in Light & Dark Modes)

    private var compactHeaderRow: some View {
        let style = dna.archetype.frameStyle
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(headerTitle)
                .font(
                    style == .polaroidCard || style == .cinemaLetterbox
                        ? .system(size: 18, weight: .semibold, design: .monospaced)
                        : FolioFonts.chapterTitle()
                )
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)

            Text("· \(cells.count) 张")
                .font(FolioFonts.secondary())
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)

            Spacer(minLength: 4)

            if isComparingOriginal {
                Text("原图")
                    .font(FolioType.micro)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(palette.copperAccent.opacity(0.16))
                    .foregroundStyle(palette.copperAccent)
                    .clipShape(Capsule())
            }
        }
    }

    // MARK: - Ambient Mood-Styled Adaptive 1–9 Grid (Distinct Paper, Framing & Rhythm per Visual Feel)

    private var adaptiveGridPlate: some View {
        let style = dna.archetype.frameStyle
        let rows = MomentsGridLayoutSpec.rowDistribution(for: cells.count)
        let plateMetrics = MomentsGridLayoutSpec.plateMetrics(
            contentWidth: Double(metrics.contentWidth),
            photoCount: cells.count,
            frameStyle: style
        )
        let matPadding = CGFloat(plateMetrics.matPadding)
        let gap = CGFloat(plateMetrics.gap)
        let plateWidth = CGFloat(plateMetrics.plateWidth)
        let maxCols = plateMetrics.maxColumns
        let outerTileSide = CGFloat(plateMetrics.outerTileSide)
        let tileInset = CGFloat(plateMetrics.tileInset)
        let photoSide = CGFloat(plateMetrics.photoSide)
        let outerCornerRadius: CGFloat = (style == .newsprintRule || style == .galleryMat) ? 2 : 10

        return VStack(alignment: .leading, spacing: style == .newsprintRule ? 8 : 10) {
            if style == .newsprintRule {
                VStack(spacing: 2.5) {
                    Rectangle().fill(Color(hex: paper.primaryInkHex)).frame(height: 1.5)
                    Rectangle().fill(Color(hex: paper.primaryInkHex)).frame(height: hairline)
                }
            }

            Group {
                if cells.count == 1, let solo = cells.first {
                    soloNaturalPlate(cell: solo, maxWidth: plateWidth)
                } else {
                    VStack(alignment: .leading, spacing: gap) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, rowIndices in
                            HStack(spacing: gap) {
                                ForEach(rowIndices, id: \.self) { slotIdx in
                                    if slotIdx < cells.count {
                                        gridTile(
                                            cell: cells[slotIdx],
                                            outerSide: outerTileSide,
                                            photoSide: photoSide,
                                            tileInset: tileInset
                                        )
                                    }
                                }
                                if rowIndices.count < maxCols {
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if style == .polaroidCard || style == .newsprintRule || style == .cinemaLetterbox || style == .walnutDarkroom {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color(hex: paper.accentHex))
                        .frame(width: 6, height: 6)
                    Text(dna.archetype.displayName)
                        .font(style == .polaroidCard || style == .cinemaLetterbox ? FolioType.monoSemibold : FolioType.micro)
                        .foregroundStyle(Color(hex: paper.secondaryInkHex))
                    Spacer(minLength: 4)
                    HStack(spacing: 3) {
                        ForEach(Array(dna.primaryPaletteHexes.prefix(4).enumerated()), id: \.offset) { _, hex in
                            Rectangle()
                                .fill(Color(hex: hex))
                                .frame(width: 10, height: 4)
                        }
                    }
                }
                .padding(.top, style == .polaroidCard ? 6 : 2)
            }
        }
        .padding(.horizontal, matPadding)
        .padding(.top, matPadding)
        .padding(.bottom, style == .polaroidCard ? matPadding + 10 : matPadding)
        .background(Color(hex: paper.canvasHex))
        .clipShape(RoundedRectangle(cornerRadius: outerCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: outerCornerRadius, style: .continuous)
                .stroke(Color(hex: paper.borderHex), lineWidth: style == .galleryMat || style == .celadonJournal ? 1.0 : hairline)
        )
    }

    /// 1 photo renders at its authentic aspect ratio (never forcefully square-cropped).
    private func soloNaturalPlate(cell: MomentsGridCell, maxWidth: CGFloat) -> some View {
        let frame = cell.frame
        let isMono = store.isMonochrome(assetToken: frame.assetToken)
        let activeFilm = store.resolvedEffectiveFilmSetting()
        let isSelected = (selectedAssetToken == frame.assetToken)
        let naturalRatio = max(0.65, min(1.85, CGFloat(frame.aspectRatio)))
        let height = min(maxWidth * 1.25, max(190, (maxWidth / naturalRatio).rounded()))

        return Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.26, dampingFraction: 0.86)) {
                selectedAssetToken = isSelected ? nil : frame.assetToken
            }
        } label: {
            GradedPhotoView(
                assetToken: frame.assetToken,
                grade: frame.manualGrade,
                isMonochrome: isMono,
                tier: .display,
                bypassGrade: isComparingOriginal,
                saliencyBox: frame.saliencyBox,
                placeholderHex: frame.dominantPalette.first,
                filmLUT: activeFilm.filmLUT,
                filmIntensityScale: Double(activeFilm.intensityPercent) / 100.0
            )
            .frame(width: maxWidth, height: height)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(isSelected ? palette.copperAccent : Color.clear, lineWidth: isSelected ? 2.0 : 0)
            )
        }
        .buttonStyle(FolioPhotoPressStyle())
        .accessibilityLabel(tileAccessibilityLabel(cell: cell, isSelected: isSelected))
    }

    private func gridTile(
        cell: MomentsGridCell,
        outerSide: CGFloat,
        photoSide: CGFloat,
        tileInset: CGFloat
    ) -> some View {
        let frame = cell.frame
        let isMono = store.isMonochrome(assetToken: frame.assetToken)
        let activeFilm = store.resolvedEffectiveFilmSetting()
        let isSelected = (selectedAssetToken == frame.assetToken)
        let hasActiveSelection = (selectedAssetToken != nil)

        let style = dna.archetype.frameStyle
        let tileRadius: CGFloat = switch style {
        case .newsprintRule, .galleryMat: 0
        case .polaroidCard: 2
        case .celadonJournal: 6
        case .clean, .cinemaLetterbox, .walnutDarkroom: 3
        }
        let accentColor = Color(hex: paper.accentHex)

        return Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.26, dampingFraction: 0.86)) {
                selectedAssetToken = isSelected ? nil : frame.assetToken
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                GradedPhotoView(
                    assetToken: frame.assetToken,
                    grade: frame.manualGrade,
                    isMonochrome: isMono,
                    tier: .display,
                    bypassGrade: isComparingOriginal,
                    saliencyBox: frame.saliencyBox,
                    placeholderHex: frame.dominantPalette.first,
                    filmLUT: activeFilm.filmLUT,
                    filmIntensityScale: Double(activeFilm.intensityPercent) / 100.0
                )
                .frame(width: photoSide, height: photoSide)
                .clipped()

                // Quiet pin indicator ONLY when selected or explicitly user-pinned
                if isSelected || (frame.locked && store.snapshot.userLockedCoverToken == frame.assetToken) {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 7, height: 7)
                        .overlay(Circle().stroke(Color(hex: paper.surfaceHex), lineWidth: 1.5))
                        .padding(6)
                }
            }
            .frame(width: photoSide, height: photoSide)
            .padding(tileInset)
            .frame(width: outerSide, height: outerSide)
            .background(style == .polaroidCard ? Color(hex: paper.surfaceHex) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: tileRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                    .stroke(
                        isSelected ? accentColor : (style == .polaroidCard || style == .newsprintRule ? Color(hex: paper.borderHex) : Color.clear),
                        lineWidth: isSelected ? 2.0 : (style == .polaroidCard || style == .newsprintRule ? hairline : 0)
                    )
            )
            .opacity(hasActiveSelection && !isSelected ? 0.72 : 1.0)
        }
        .buttonStyle(FolioPhotoPressStyle())
        .draggable(frame.assetToken) {
            GradedPhotoView(
                assetToken: frame.assetToken,
                grade: frame.manualGrade,
                isMonochrome: isMono,
                tier: .analysis,
                bypassGrade: isComparingOriginal,
                saliencyBox: frame.saliencyBox,
                placeholderHex: frame.dominantPalette.first,
                filmLUT: activeFilm.filmLUT,
                filmIntensityScale: Double(activeFilm.intensityPercent) / 100.0
            )
            .frame(width: 72, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .onAppear { draggedAssetToken = frame.assetToken }
        }
        .dropDestination(for: String.self) { droppedTokens, _ in
            guard let sourceToken = droppedTokens.first ?? draggedAssetToken,
                  sourceToken != frame.assetToken,
                  let fromIdx = cells.firstIndex(where: { $0.frame.assetToken == sourceToken }),
                  let toIdx = cells.firstIndex(where: { $0.frame.assetToken == frame.assetToken })
            else {
                return false
            }
            FolioHaptics.trigger(.detent)
            draggedAssetToken = nil
            return store.swapMomentsGridSlots(fromIndex: fromIdx, toIndex: toIdx)
        }
        .accessibilityLabel(tileAccessibilityLabel(cell: cell, isSelected: isSelected))
    }

    private func tileAccessibilityLabel(cell: MomentsGridCell, isSelected: Bool) -> String {
        var parts = [
            "第 \(cell.slotIndex + 1) 张",
            cell.frame.sceneCategory.displayName,
        ]
        if cell.isCenterHero { parts.append("主图") }
        if isSelected { parts.append("已选中") }
        parts.append("轻点可换图或调整")
        return parts.joined(separator: "，")
    }

    // MARK: - Quiet Single-Line Extra Candidates Link

    private var extraCandidatesHintRow: some View {
        Button {
            onOpenUnselectedPool()
        } label: {
            HStack(spacing: 4) {
                Text("本次 \(cells.count) 张 · 另有 \(extraAvailableCount) 张可换")
                    .font(FolioType.label)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.secondaryText)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("查看另外 \(extraAvailableCount) 张备选照片")
    }

    // MARK: - Safe Empty Draft State

    private var emptyDraftState: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(palette.secondaryText)
            Text("当前画布里的照片都已收起")
                .font(FolioFonts.action())
                .foregroundStyle(palette.primaryText)
            Text("草稿已安全保留，随时可以从备选里找回，原图都在你的相册里。")
                .font(FolioFonts.secondary())
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)

            if !store.snapshot.culledFrames.isEmpty {
                Button("找回照片（\(store.snapshot.culledFrames.count)）") {
                    onOpenUnselectedPool()
                }
                .font(FolioFonts.action())
                .padding(.horizontal, 20)
                .frame(minHeight: 44)
                .background(palette.ghostButtonBg)
                .foregroundStyle(palette.primaryText)
                .clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
    }
}
#endif
