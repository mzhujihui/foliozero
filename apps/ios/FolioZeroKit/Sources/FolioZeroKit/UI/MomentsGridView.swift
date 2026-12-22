import SwiftUI

#if canImport(UIKit)
import UIKit

/// Format ①: Clean 1–9 Adaptive Grid Studio.
/// - Zero black corner badges on photos (only subtle 1.2pt warm copper frame on hero or active selection).
/// - Adaptive natural rows for 1–9 photos (1 large, 2 side-by-side, 3 row, 4 2×2, 5 3+2, 6 3+3, 7 3+3+1, 8 3+3+2, 9 3×3).
/// - Tap any photo -> selects in-place and reveals lightweight bottom action/swap drawer (never jumps full-screen).
/// - Long-press drag -> reorders tiles directly and persists `activeMomentsOrder`.
/// - Below grid: quiet unselected-pool link (if any) + 5 live-thumbnail one-tap style capsules.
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
            return "京都雨后散步"
        }
        if let firstDate = store.snapshot.frames.compactMap({ store.snapshot.frameLocalMetadata[$0.assetToken]?.capturedDate }).min() {
            let cal = Calendar.current
            let m = cal.component(.month, from: firstDate)
            let d = cal.component(.day, from: firstDate)
            return "\(m)月\(d)日"
        }
        let trimmed = store.snapshot.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "这组照片" : trimmed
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

    // MARK: - Adaptive 1–9 Natural Grid Plate (Zero Empty Boxes, Zero Corner Badges)

    private var adaptiveGridPlate: some View {
        let rows = MomentsGridLayoutSpec.rowDistribution(for: cells.count)
        let innerPad: CGFloat = 6
        let gap: CGFloat = 4
        let plateInnerWidth = max(240, metrics.contentWidth - innerPad * 2)
        let maxCols = max(1, rows.map(\.count).max() ?? 1)
        let tileSide: CGFloat = {
            if cells.count == 1 {
                return floor(min(plateInnerWidth, 340))
            }
            return floor((plateInnerWidth - gap * CGFloat(maxCols - 1)) / CGFloat(maxCols))
        }()

        return VStack(alignment: .leading, spacing: gap) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, rowIndices in
                HStack(spacing: gap) {
                    ForEach(rowIndices, id: \.self) { slotIdx in
                        if slotIdx < cells.count {
                            let cell = cells[slotIdx]
                            gridTile(cell: cell, side: tileSide)
                        }
                    }
                    if rowIndices.count < maxCols && cells.count > 1 {
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(innerPad)
        .frame(maxWidth: .infinity, alignment: cells.count == 1 ? .center : .leading)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.border, lineWidth: hairline)
        )
    }

    private func gridTile(cell: MomentsGridCell, side: CGFloat) -> some View {
        let frame = cell.frame
        let isMono = store.isMonochrome(assetToken: frame.assetToken)
        let isSelected = (selectedAssetToken == frame.assetToken)
        let hasActiveSelection = (selectedAssetToken != nil)

        return Button {
            FolioHaptics.selection()
            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.26, dampingFraction: 0.86)) {
                if selectedAssetToken == frame.assetToken {
                    selectedAssetToken = nil
                } else {
                    selectedAssetToken = frame.assetToken
                }
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                GradedPhotoView(
                    assetToken: frame.assetToken,
                    grade: frame.manualGrade,
                    isMonochrome: isMono,
                    tier: .display,
                    bypassGrade: isComparingOriginal,
                    saliencyBox: frame.saliencyBox
                )
                .frame(width: side, height: side)
                .clipped()

                // Quiet minimal pin dot ONLY when explicitly selected or user-pinned (never black pill badge)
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
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .stroke(
                        isSelected
                            ? palette.copperAccent
                            : (cell.isCenterHero ? palette.copperAccent.opacity(0.75) : Color.clear),
                        lineWidth: isSelected ? 2.0 : (cell.isCenterHero ? 1.2 : 0)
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
                saliencyBox: frame.saliencyBox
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

    // MARK: - Safe Empty Draft State (Never Overwrites with Kyoto Demo!)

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
