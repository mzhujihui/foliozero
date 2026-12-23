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
        return trimmed.isEmpty ? "这组照片" : trimmed
    }

    /// Gentle, non-destructive neatness suggestion for uneven WeChat Moments counts (5 / 7 / 8).
    private var tidyGridSuggestion: (targetCount: Int, label: String)? {
        switch cells.count {
        case 5:
            let canFillTo6 = extraAvailableCount > 0
            return canFillTo6
                ? (6, "排成 4 或 6 张更整齐 · 一键整理")
                : (4, "排成 4 张更整齐 · 一键整理")
        case 7:
            return (6, "排成 6 或 9 张更整齐 · 一键整理")
        case 8:
            let canFillTo9 = extraAvailableCount > 0
            return canFillTo9
                ? (9, "排成 6 或 9 张更整齐 · 一键整理")
                : (6, "排成 6 张更整齐 · 一键整理")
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
                        FolioHaptics.selection()
                        onOpenUnselectedPool()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.copperAccent)
                            Text(suggestion.label)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(palette.secondaryText)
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

                OneTapStyleStripView(
                    store: store,
                    palette: palette,
                    onOpenFineTune: {
                        let target = selectedAssetToken
                            ?? store.snapshot.coverAssetToken
                            ?? cells.first?.frame.assetToken
                        if let target {
                            onOpenFineTune(target)
                        }
                    }
                )
            }
        }
        .padding(.horizontal, metrics.horizontalMargin)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Quiet Compact Header

    private var compactHeaderRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(headerTitle)
                .font(FolioFonts.chapterTitle())
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)

            Text("· \(cells.count) 张")
                .font(FolioFonts.secondary())
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)

            Spacer(minLength: 4)

            if isComparingOriginal {
                Text("原图")
                    .font(.system(size: 11.5, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(palette.copperFill)
                    .foregroundStyle(palette.copperAccent)
                    .clipShape(Capsule())
            }
        }
    }

    // MARK: - Clean Borderless Adaptive 1–9 Grid (Natural Ratio for 1 Photo, Zero Outer Chrome)

    private var adaptiveGridPlate: some View {
        let rows = MomentsGridLayoutSpec.rowDistribution(for: cells.count)
        let gap: CGFloat = 5
        let plateWidth = max(240, metrics.contentWidth)
        let maxCols = max(1, rows.map(\.count).max() ?? 1)
        let tileSide = floor((plateWidth - gap * CGFloat(maxCols - 1)) / CGFloat(maxCols))

        return Group {
            if cells.count == 1, let solo = cells.first {
                soloNaturalPlate(cell: solo, maxWidth: plateWidth)
            } else {
                VStack(alignment: .leading, spacing: gap) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, rowIndices in
                        HStack(spacing: gap) {
                            ForEach(rowIndices, id: \.self) { slotIdx in
                                if slotIdx < cells.count {
                                    gridTile(cell: cells[slotIdx], side: tileSide)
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
    }

    /// 1 photo renders at its authentic aspect ratio (never forcefully square-cropped).
    private func soloNaturalPlate(cell: MomentsGridCell, maxWidth: CGFloat) -> some View {
        let frame = cell.frame
        let isMono = store.isMonochrome(assetToken: frame.assetToken)
        let isSelected = (selectedAssetToken == frame.assetToken)
        let naturalRatio = max(0.65, min(1.85, CGFloat(frame.aspectRatio)))
        let height = min(maxWidth * 1.25, max(190, (maxWidth / naturalRatio).rounded()))

        return Button {
            FolioHaptics.selection()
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
                placeholderHex: frame.dominantPalette.first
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

    private func gridTile(cell: MomentsGridCell, side: CGFloat) -> some View {
        let frame = cell.frame
        let isMono = store.isMonochrome(assetToken: frame.assetToken)
        let isSelected = (selectedAssetToken == frame.assetToken)
        let hasActiveSelection = (selectedAssetToken != nil)

        return Button {
            FolioHaptics.selection()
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
                    placeholderHex: frame.dominantPalette.first
                )
                .frame(width: side, height: side)
                .clipped()

                // Quiet pin indicator ONLY when selected or explicitly user-pinned
                if isSelected || (frame.locked && store.snapshot.userLockedCoverToken == frame.assetToken) {
                    Circle()
                        .fill(palette.copperAccent)
                        .frame(width: 7, height: 7)
                        .overlay(Circle().stroke(palette.surface, lineWidth: 1.5))
                        .padding(6)
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            // Pure borderless photo in idle state; copper frame appears ONLY on active selection
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .stroke(isSelected ? palette.copperAccent : Color.clear, lineWidth: isSelected ? 2.0 : 0)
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
                saliencyBox: frame.saliencyBox,
                placeholderHex: frame.dominantPalette.first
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
            FolioHaptics.lightImpact()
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
            FolioHaptics.selection()
            onOpenUnselectedPool()
        } label: {
            HStack(spacing: 4) {
                Text("本次 \(cells.count) 张 · 另有 \(extraAvailableCount) 张可换")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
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
                    FolioHaptics.selection()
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
