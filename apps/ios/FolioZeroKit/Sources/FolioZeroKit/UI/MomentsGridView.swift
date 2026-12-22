import SwiftUI

#if canImport(UIKit)
import CoreHaptics
import UIKit

/// Format ①: Curated 3×3 Grid Studio ("九宫格").
/// Uses the single frozen `store.snapshot.plannedMomentsCells()` across preview, copy, and export,
/// surfaces explainable editorial margin-note reasons, and lets users swap any tile in one tap.
public struct MomentsGridView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let metrics: FolioMetrics
    public let onOpenDarkroom: (String) -> Void
    public let onOpenCullBasket: () -> Void
    public let onShowToast: (String) -> Void

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var copyStyle: MomentsCopyStyle = .minimal
    @State private var copiedRecently: Bool = false
    @State private var swapTargetCell: MomentsGridCell?

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        metrics: FolioMetrics,
        onOpenDarkroom: @escaping (String) -> Void,
        onOpenCullBasket: @escaping () -> Void,
        onShowToast: @escaping (String) -> Void
    ) {
        self.store = store
        self.palette = palette
        self.metrics = metrics
        self.onOpenDarkroom = onOpenDarkroom
        self.onOpenCullBasket = onOpenCullBasket
        self.onShowToast = onShowToast
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var cells: [MomentsGridCell] {
        store.snapshot.plannedMomentsCells()
    }

    private var currentCaption: String {
        // Strictly derived from the SAME frozen grid selection shown on screen & exported
        SocialCopyGenerator.momentsCaption(
            style: copyStyle,
            narrativeAnchor: store.snapshot.narrativeAnchor,
            title: store.snapshot.title,
            frames: cells.map(\.frame),
            localMetadata: store.snapshot.frameLocalMetadata,
            isBuiltInDemo: store.snapshot.isBuiltInDemo
        )
    }

    /// Replacement candidates: frames not currently in the 9-grid (overflow eligible + unselected pool).
    private var replacementCandidates: [SemanticFrame] {
        let activeTokens = Set(cells.map(\.frame.assetToken))
        let overflowEligible = store.snapshot.eligibleFrames.filter { !activeTokens.contains($0.assetToken) }
        let unselected = store.snapshot.culledFrames.filter { LocalAssetStore.shared.hasAsset(for: $0.assetToken) }
        return overflowEligible + unselected
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let alert = store.fallbackAlert {
                FallbackErrorCardView(alert: alert, palette: palette) {
                    store.dismissFallbackAlert()
                }
            }

            headerRow

            if cells.isEmpty {
                emptyState
            } else {
                nineGridPlate
                selectionReasonsRibbon
                momentsCopyCard
                gradeSyncBriefCard
            }
        }
        .padding(.horizontal, metrics.horizontalMargin)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $swapTargetCell) { target in
            SwapGridCandidateSheet(
                store: store,
                targetCell: target,
                candidates: replacementCandidates,
                palette: palette,
                onPick: { newToken in
                    let ok = store.swapFrameInGrid(replacing: target.frame.assetToken, with: newToken)
                    swapTargetCell = nil
                    if ok {
                        FolioHaptics.lightImpact()
                    }
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Editorial Masthead Row

    private var headerRow: some View {
        let total = store.snapshot.frames.count
        let culledCount = store.snapshot.culledFrames.count
        let activeTitle: String = {
            if let anchor = store.snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines),
               !anchor.isEmpty
            {
                return anchor
            }
            return store.snapshot.title
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text("从 \(total) 张里挑出 \(cells.count) 张")
                    .font(FolioFonts.secondary())
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if culledCount > 0 {
                    Button {
                        FolioHaptics.selection()
                        onOpenCullBasket()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "tray")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("暂未选中 \(culledCount)")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(palette.copperFill)
                        .foregroundStyle(palette.copperAccent)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(palette.copperStroke, lineWidth: hairline))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查看暂未选中的 \(culledCount) 张照片")
                }
            }

            HStack(alignment: .firstTextBaseline) {
                Text(activeTitle)
                    .font(FolioFonts.chapterTitle())
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Text("点照片调颜色 · 长按换一张")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
            }
        }
    }

    // MARK: - 3×3 Curated Grid (Center Hero + Saliency Anchored)

    private var nineGridPlate: some View {
        let gap: CGFloat = 4
        let columns = Array(repeating: GridItem(.flexible(), spacing: gap), count: 3)
        let tileSide = floor((metrics.contentWidth - gap * 2) / 3.0)

        return VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: columns, spacing: gap) {
                ForEach(cells) { cell in
                    gridTile(cell: cell, side: tileSide)
                }
            }
            .padding(6)
            .background(palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(palette.border, lineWidth: hairline)
            )

            // Quiet visual-balance footer legend
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.copperAccent)
                    Text("封面居中")
                }

                let portraitCount = cells.filter(\.isPortraitProtected).count
                let nightCount = cells.filter(\.isNightProtected).count
                if portraitCount > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "person.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.copperAccent)
                        Text("人像保持原样")
                    }
                }
                if nightCount > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "moon.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.copperAccent)
                        Text("夜景保持原样")
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(palette.secondaryText)
        }
    }

    private func gridTile(cell: MomentsGridCell, side: CGFloat) -> some View {
        let frame = cell.frame
        let isMono = store.isMonochrome(assetToken: frame.assetToken)
        let canSwap = !replacementCandidates.isEmpty

        return Button {
            FolioHaptics.selection()
            onOpenDarkroom(frame.assetToken)
        } label: {
            ZStack {
                GradedPhotoView(
                    assetToken: frame.assetToken,
                    grade: frame.manualGrade,
                    isMonochrome: isMono,
                    tier: .display,
                    saliencyBox: frame.saliencyBox
                )
                .frame(width: side, height: side)
                .clipped()

                // Restrained corner micro-markers (never cover subject center)
                VStack {
                    HStack {
                        Spacer()
                        if cell.isCenterHero {
                            HStack(spacing: 3) {
                                Image(systemName: frame.locked ? "pin.fill" : "star.fill")
                                    .font(.system(size: 8.5, weight: .bold))
                                Text("封面")
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.64))
                            .foregroundStyle(Color(hex: "#F6C383"))
                            .clipShape(Capsule())
                            .padding(5)
                        }
                    }
                    Spacer()
                    HStack {
                        Spacer()
                        if cell.isPortraitProtected {
                            Image(systemName: "person.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .padding(4.5)
                                .background(Color.black.opacity(0.60))
                                .foregroundStyle(Color(hex: "#F6C383"))
                                .clipShape(Circle())
                                .padding(5)
                        } else if cell.isNightProtected {
                            Image(systemName: "moon.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .padding(4.5)
                                .background(Color.black.opacity(0.60))
                                .foregroundStyle(Color(hex: "#F6C383"))
                                .clipShape(Circle())
                                .padding(5)
                        }
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .stroke(
                        cell.isCenterHero ? palette.copperAccent.opacity(0.75) : Color.clear,
                        lineWidth: cell.isCenterHero ? 1.2 : 0
                    )
            )
        }
        .buttonStyle(FolioPhotoPressStyle())
        .contextMenu {
            Button {
                onOpenDarkroom(frame.assetToken)
            } label: {
                Label("调颜色", systemImage: "dial.low")
            }

            if canSwap {
                Button {
                    FolioHaptics.selection()
                    swapTargetCell = cell
                } label: {
                    Label("换一张", systemImage: "arrow.triangle.2.circlepath")
                }
            }

            if !cell.isCenterHero {
                Button {
                    FolioHaptics.lightImpact()
                    store.setCoverAsset(assetToken: frame.assetToken)
                } label: {
                    Label("设为封面", systemImage: "star")
                }
            }

            Button {
                FolioHaptics.lightImpact()
                store.setFrameLocked(assetToken: frame.assetToken, locked: !frame.locked, isCover: cell.isCenterHero)
            } label: {
                Label(frame.locked ? "取消钉住" : "钉住这张", systemImage: frame.locked ? "pin.slash" : "pin")
            }

            if !frame.locked {
                Button(role: .destructive) {
                    store.cullFrame(assetToken: frame.assetToken, reason: "手动移至暂未选中")
                } label: {
                    Label("放到暂未选中", systemImage: "tray.and.arrow.down")
                }
            }
        }
        .accessibilityLabel(tileAccessibilityLabel(cell: cell))
    }

    private func tileAccessibilityLabel(cell: MomentsGridCell) -> String {
        var parts = [
            "九宫格第 \(cell.slotIndex + 1) 格",
            cell.frame.sceneCategory.displayName,
        ]
        if cell.isCenterHero { parts.append("封面") }
        if let reason = cell.selectionReason, !reason.isEmpty {
            parts.append("入选理由：\(reason)")
        }
        parts.append("点按调颜色")
        return parts.joined(separator: "，")
    }

    // MARK: - Editorial Margin-Note Reasons Strip ("挑得有理由")

    @ViewBuilder
    private var selectionReasonsRibbon: some View {
        let annotated = cells.compactMap { cell -> (index: Int, reason: String, cell: MomentsGridCell)? in
            guard let reason = cell.selectionReason, !reason.isEmpty else { return nil }
            return (cell.slotIndex + 1, reason, cell)
        }
        if !annotated.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("为什么挑这 \(cells.count) 张")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                    if !replacementCandidates.isEmpty {
                        Button("换一张") {
                            FolioHaptics.selection()
                            swapTargetCell = cells.first(where: { !$0.isCenterHero }) ?? cells.first
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.copperAccent)
                        .buttonStyle(.plain)
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(annotated, id: \.cell.id) { item in
                            Button {
                                FolioHaptics.selection()
                                if !replacementCandidates.isEmpty {
                                    swapTargetCell = item.cell
                                } else {
                                    onOpenDarkroom(item.cell.frame.assetToken)
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Text(String(format: "%02d", item.index))
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(palette.copperAccent)
                                    Text(item.reason)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(palette.bodyText)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(palette.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(palette.border, lineWidth: hairline)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Restrained 3-Tone Copy Strip

    private var momentsCopyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(MomentsCopyStyle.allCases) { style in
                        let selected = copyStyle == style
                        Button {
                            FolioHaptics.selection()
                            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.18)) {
                                copyStyle = style
                                copiedRecently = false
                            }
                        } label: {
                            Text(style.label)
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .padding(.horizontal, 9)
                                .frame(minHeight: 30)
                                .background(selected ? palette.copperFill : Color.clear)
                                .foregroundStyle(selected ? palette.copperAccent : palette.secondaryText)
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule().stroke(selected ? palette.copperStroke : Color.clear, lineWidth: hairline)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 4)

                Button {
                    copyMomentsCaption()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copiedRecently ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold))
                        Text(copiedRecently ? "已复制" : "复制")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .padding(.horizontal, 11)
                    .frame(minHeight: 32)
                    .background(copiedRecently ? palette.emeraldFill : palette.ghostButtonBg)
                    .foregroundStyle(copiedRecently ? palette.emeraldText : palette.primaryText)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("复制配文")
            }

            Text(currentCaption)
                .font(FolioFonts.captionBody())
                .foregroundStyle(palette.bodyText)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    copyMomentsCaption()
                }
        }
        .padding(14)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.border, lineWidth: hairline)
        )
    }

    private func copyMomentsCaption() {
        UIPasteboard.general.string = currentCaption
        triggerCopyHaptic()
        copiedRecently = true
        onShowToast("已复制配文（\(copyStyle.label)）")
    }

    private func triggerCopyHaptic() {
        if CHHapticEngine.capabilitiesForHardware().supportsHaptics,
           let engine = try? CHHapticEngine()
        {
            do {
                try engine.start()
                let event = CHHapticEvent(
                    eventType: .hapticTransient,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.42),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.72),
                    ],
                    relativeTime: 0
                )
                let pattern = try CHHapticPattern(events: [event], parameters: [])
                let player = try engine.makePlayer(with: pattern)
                try player.start(atTime: 0)
                return
            } catch {
                // Fall back to UIKit light impact
            }
        }
        FolioHaptics.lightImpact()
    }

    // MARK: - Unified Color Card (Plain Explanation for Portrait & Night Protection)

    @ViewBuilder
    private var gradeSyncBriefCard: some View {
        if let plan = store.snapshot.gradeStrategy {
            let frameMap = Dictionary(uniqueKeysWithValues: store.snapshot.frames.map { ($0.assetToken, $0) })
            let portraitCount = plan.excluded.filter {
                $0.reasonCode == .autoExcludedPortrait && !(frameMap[$0.assetToken]?.isCulled ?? true)
            }.count
            let nightCount = plan.excluded.filter {
                $0.reasonCode == .autoExcludedNightScene && !(frameMap[$0.assetToken]?.isCulled ?? true)
            }.count
            let slots = StrategyPreviewRow.buildSlots(
                frames: store.snapshot.frames,
                plan: plan,
                referenceToken: plan.referenceAssetToken,
                referenceGrade: plan.referenceGrade,
                referenceMonochrome: store.isMonochrome(assetToken: plan.referenceAssetToken),
                monochromeAssets: store.snapshot.monochromeAssets
            )
            let styleCue = plan.referenceGrade.matchedPreset(
                isMonochrome: store.isMonochrome(assetToken: plan.referenceAssetToken)
            )?.displayName ?? plan.referenceGrade.humanTempCue

            VStack(alignment: .leading, spacing: 12) {
                Rectangle().fill(palette.border).frame(height: hairline)

                HStack(alignment: .firstTextBaseline) {
                    Text("统一这组颜色")
                        .font(FolioFonts.action())
                        .foregroundStyle(palette.primaryText)
                    Spacer()
                    Text(styleCue)
                        .font(FolioFonts.secondary())
                        .foregroundStyle(palette.copperAccent)
                }

                let explanationText: String = {
                    var notes: [String] = []
                    if portraitCount > 0 { notes.append("有人像的照片先保持原样，避免肤色变奇怪") }
                    if nightCount > 0 { notes.append("夜景照片先保持原样，保留原本灯光") }
                    if notes.isEmpty {
                        return "可把 \(plan.targets.count) 张光线接近的照片统一到同样色调。"
                    }
                    return notes.joined(separator: "；") + "。点缩略图可单独微调。"
                }()

                Text(explanationText)
                    .font(FolioFonts.secondary())
                    .foregroundStyle(palette.secondaryText)
                    .lineSpacing(3)

                StrategyPreviewRow(slots: slots, palette: palette) { slot in
                    FolioHaptics.selection()
                    onOpenDarkroom(slot.frame.assetToken)
                }

                HStack(spacing: 10) {
                    Button {
                        FolioHaptics.lightImpact()
                        _ = store.applyGroupGradeStrategy()
                    } label: {
                        Text(plan.targets.isEmpty ? "没有可统一的照片" : "统一颜色（\(plan.targets.count) 张）")
                            .font(FolioFonts.action())
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(plan.targets.isEmpty ? palette.ghostButtonBg : palette.primaryButtonBg)
                            .foregroundStyle(plan.targets.isEmpty ? palette.secondaryText : palette.primaryButtonFg)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(plan.targets.isEmpty)

                    if store.canUndoGrade {
                        Button {
                            FolioHaptics.selection()
                            _ = store.undoLastGradeSync()
                        } label: {
                            Text("撤回")
                                .font(FolioFonts.action())
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(palette.ghostButtonBg)
                                .foregroundStyle(palette.ghostButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
            }
            .padding(.top, 2)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.grid.3x3")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(palette.secondaryText)
            Text("当前没有选中的照片")
                .font(FolioFonts.action())
                .foregroundStyle(palette.primaryText)
            Button("从暂未选中放回") {
                onOpenCullBasket()
            }
            .font(FolioFonts.action())
            .padding(.horizontal, 18)
            .frame(minHeight: 42)
            .background(palette.primaryButtonBg)
            .foregroundStyle(palette.primaryButtonFg)
            .clipShape(Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

// MARK: - One-Tap Grid Tile Replacement Sheet ("换一张")

private struct SwapGridCandidateSheet: View {
    @ObservedObject var store: SurfaceStore
    let targetCell: MomentsGridCell
    let candidates: [SemanticFrame]
    let palette: DarkroomPalette
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("挑一张替换第 \(targetCell.slotIndex + 1) 格（原照片会移到暂未选中，可随时放回）")
                            .font(FolioFonts.secondary())
                            .foregroundStyle(palette.secondaryText)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 12) {
                            ForEach(candidates) { frame in
                                let meta = store.snapshot.frameLocalMetadata[frame.assetToken]
                                let reason = frame.isCulled
                                    ? FrameLocalMetadata.plainCullReason(for: frame, metadata: meta)
                                    : (meta?.selectionReason ?? frame.sceneCategory.displayName)
                                Button {
                                    onPick(frame.assetToken)
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        GradedPhotoView(
                                            assetToken: frame.assetToken,
                                            grade: frame.manualGrade,
                                            isMonochrome: store.isMonochrome(assetToken: frame.assetToken),
                                            tier: .analysis,
                                            saliencyBox: frame.saliencyBox
                                        )
                                        .frame(height: 118)
                                        .frame(maxWidth: .infinity)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                                        Text(reason)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(palette.primaryText)
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Text("都还在你的相册里，FolioZero 不会删除任何照片")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 8)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("换一张")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(palette.secondaryText)
                }
            }
        }
    }
}
#endif
