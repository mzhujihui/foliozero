import SwiftUI

#if canImport(UIKit)
import UIKit

/// Immutable, read-only snapshot passed into `DeckSeamlessFlipPreviewView`.
/// Reuses the exact `UIImage` instances already rendered in the active generation (zero secondary full-size decode)
/// and holds no `SurfaceStore` reference so flipping can never mutate the draft or append undo entries.
public struct DeckSeamlessFlipSnapshot: Identifiable {
    public let id: UUID
    public let generation: UInt64
    public let outputs: [RealPhotoArtboardOutput]
    public let orderedImages: [UIImage]
    public let initialPageIndex: Int
    public let focusCrossSpreadOnAppear: Bool

    public init?(
        generation: UInt64,
        outputs: [RealPhotoArtboardOutput],
        imagesByIndex: [Int: UIImage],
        initialPageIndex: Int,
        focusCrossSpreadOnAppear: Bool = false
    ) {
        let total = outputs.count
        guard total > 1 else { return nil }
        var ordered: [UIImage] = []
        ordered.reserveCapacity(total)
        for idx in 0..<total {
            guard let img = imagesByIndex[idx] else { return nil }
            ordered.append(img)
        }
        self.id = UUID()
        self.generation = generation
        self.outputs = outputs
        self.orderedImages = ordered
        self.initialPageIndex = min(max(0, initialPageIndex), total - 1)
        self.focusCrossSpreadOnAppear = focusCrossSpreadOnAppear
    }
}

private struct SeamlessFlipScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Dedicated full-screen read-only horizontal flip preview opened from the Contact Sheet.
/// - Zero edit gestures (no vertical page flip, no style-pack horizontal swipe, no pinch, no long-press peek, no framing drag).
/// - Exact 0pt seam between cross-spread left/right halves aligned to integer physical pixel boundaries.
/// - Restrained 8pt breathing gap between non-spread pages.
/// - Explicit close button returns losslessly to the prior page without touching project state or undo history.
public struct DeckSeamlessFlipPreviewView: View {
    public let snapshot: DeckSeamlessFlipSnapshot
    public let palette: DarkroomPalette
    public let onClose: () -> Void

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var readoutText: String = ""
    @State private var didPerformInitialScroll: Bool = false

    #if DEBUG
    static let debugScrollToTargetNotification = Notification.Name("FolioZeroDebugSeamlessFlipScrollToTarget")
    #endif

    public init(
        snapshot: DeckSeamlessFlipSnapshot,
        palette: DarkroomPalette,
        onClose: @escaping () -> Void
    ) {
        self.snapshot = snapshot
        self.palette = palette
        self.onClose = onClose
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var stageBackgroundColor: Color {
        palette.isDark ? palette.studioStageBg : palette.canvas
    }

    public var body: some View {
        VStack(spacing: 0) {
            topBar
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.top, 8)
                .padding(.bottom, 10)

            GeometryReader { stageGeo in
                let stageSize = CGSize(
                    width: max(200, stageGeo.size.width),
                    height: max(220, stageGeo.size.height - 28)
                )
                let layout = DeckSeamlessFlipLayout.build(
                    outputs: snapshot.outputs,
                    viewportSize: stageSize,
                    displayScale: displayScale
                )
                let sideInset = max(16.0, floor((stageGeo.size.width - layout.pageWidth) * 0.5))

                ScrollViewReader { scrollProxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DeckSeamlessFlipLayout.normalPageSpacing) {
                            ForEach(layout.segments) { segment in
                                switch segment {
                                case .single(let pageIdx):
                                    singlePagePlate(pageIdx: pageIdx, layout: layout)
                                        .id("flip_page_\(pageIdx)")

                                case .crossSpread(let leftIdx, let rightIdx, _):
                                    crossSpreadPlate(leftIdx: leftIdx, rightIdx: rightIdx, layout: layout)
                                }
                            }
                        }
                        .padding(.horizontal, sideInset)
                        .frame(minHeight: stageGeo.size.height, alignment: .center)
                        .background(
                            GeometryReader { contentGeo in
                                Color.clear.preference(
                                    key: SeamlessFlipScrollOffsetKey.self,
                                    value: contentGeo.frame(in: .named("seamless_flip_scroll")).minX
                                )
                            }
                        )
                    }
                    .coordinateSpace(name: "seamless_flip_scroll")
                    .onPreferenceChange(SeamlessFlipScrollOffsetKey.self) { minX in
                        let centerContentX = (-minX) + (stageGeo.size.width * 0.5) - sideInset
                        let nextReadout = layout.readoutText(forContentX: centerContentX)
                        if nextReadout != readoutText {
                            readoutText = nextReadout
                        }
                    }
                    .onAppear {
                        guard !didPerformInitialScroll else { return }
                        didPerformInitialScroll = true
                        let targetAnchorId: String
                        if snapshot.focusCrossSpreadOnAppear, let spread = layout.firstCrossSpread {
                            targetAnchorId = "flip_seam_\(spread.leftPageIndex)_\(spread.rightPageIndex)"
                            readoutText = layout.readoutText(forPageIndex: spread.leftPageIndex)
                        } else if let matchingSpread = layout.segments.compactMap({ seg -> (Int, Int)? in
                            if case .crossSpread(let l, let r, _) = seg,
                               l == snapshot.initialPageIndex || r == snapshot.initialPageIndex
                            {
                                return (l, r)
                            }
                            return nil
                        }).first {
                            targetAnchorId = "flip_seam_\(matchingSpread.0)_\(matchingSpread.1)"
                            readoutText = layout.readoutText(forPageIndex: matchingSpread.0)
                        } else {
                            targetAnchorId = "flip_page_\(snapshot.initialPageIndex)"
                            readoutText = layout.readoutText(forPageIndex: snapshot.initialPageIndex)
                        }
                        // Position deterministically on first frame without animating edit state
                        DispatchQueue.main.async {
                            scrollProxy.scrollTo(targetAnchorId, anchor: .center)
                        }
                    }
                    #if DEBUG
                    .onReceive(NotificationCenter.default.publisher(for: Self.debugScrollToTargetNotification)) { note in
                        guard let kind = note.userInfo?["target"] as? String else { return }
                        let anchorId: String? = {
                            switch kind {
                            case "first":
                                return "flip_page_0"
                            case "spread":
                                if let sp = layout.firstCrossSpread {
                                    return "flip_seam_\(sp.leftPageIndex)_\(sp.rightPageIndex)"
                                }
                                return "flip_page_\(min(1, max(0, snapshot.outputs.count - 1)))"
                            case "last":
                                return "flip_page_\(max(0, snapshot.outputs.count - 1))"
                            default:
                                return nil
                            }
                        }()
                        if let anchorId {
                            withAnimation(.easeInOut(duration: 0.85)) {
                                scrollProxy.scrollTo(anchorId, anchor: .center)
                            }
                        }
                    }
                    #endif
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            footerReadOnlyHint
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.bottom, 12)
                .padding(.top, 4)
        }
        .background(stageBackgroundColor.ignoresSafeArea())
        .accessibilityIdentifier("deck_seamless_flip_preview")
    }

    // MARK: - Minimal Top Bar (Page Readout + Explicit Close)

    private var topBar: some View {
        let initialFallback = String(format: "%02d / %02d", snapshot.initialPageIndex + 1, snapshot.outputs.count)
        let displayReadout = readoutText.isEmpty ? initialFallback : readoutText
        let isSpreadActive = displayReadout.contains("跨页")

        return HStack(spacing: 12) {
            HStack(spacing: 6) {
                if isSpreadActive {
                    Circle()
                        .fill(palette.copperAccent)
                        .frame(width: 6, height: 6)
                }
                Text(displayReadout)
                    .font(FolioType.labelMono)
                    .tracking(0.8)
                    .monospacedDigit()
                    .foregroundStyle(isSpreadActive ? palette.copperAccent : palette.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(isSpreadActive ? palette.copperFill : palette.surface.opacity(palette.isDark ? 0.90 : 0.88))
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(isSpreadActive ? palette.copperStroke : palette.border, lineWidth: isSpreadActive ? 1.0 : hairline)
            )
            .accessibilityIdentifier("seamless_flip_page_readout")

            Spacer(minLength: 8)

            Button {
                FolioHaptics.trigger(.detent)
                onClose()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                    Text("关闭")
                        .font(FolioType.labelSemibold)
                        .lineLimit(1)
                }
                .foregroundStyle(palette.primaryText)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(palette.surface.opacity(palette.isDark ? 0.94 : 0.92))
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(palette.border, lineWidth: hairline)
                )
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭只读试翻，返回原页")
            .accessibilityIdentifier("seamless_flip_close_button")
        }
    }

    // MARK: - Single Page & 0pt Seamless Cross-Spread Plates

    private func singlePagePlate(pageIdx: Int, layout: DeckSeamlessFlipLayout) -> some View {
        let img = snapshot.orderedImages[pageIdx]
        return Image(uiImage: img)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fill)
            .frame(width: layout.pageWidth, height: layout.pageHeight)
            .clipped()
            .overlay(
                Rectangle()
                    .stroke(palette.border.opacity(palette.isDark ? 0.25 : 0.65), lineWidth: hairline)
            )
            .shadow(
                color: Color.black.opacity(palette.isDark ? 0.55 : 0.14),
                radius: palette.isDark ? 18 : 12,
                x: 0,
                y: 8
            )
            .accessibilityLabel("第 \(pageIdx + 1) 页")
    }

    /// Two contiguous cross-spread halves stitched with strictly 0pt spacing on integer physical pixel boundaries.
    /// Zero inner divider, zero gutter crease overlay, zero rounded inner seam so the bleed never reveals backdrop.
    private func crossSpreadPlate(leftIdx: Int, rightIdx: Int, layout: DeckSeamlessFlipLayout) -> some View {
        let leftImg = snapshot.orderedImages[leftIdx]
        let rightImg = snapshot.orderedImages[rightIdx]
        let totalW = layout.pageWidth * 2.0

        return HStack(spacing: DeckSeamlessFlipLayout.crossSpreadSeamSpacing) {
            Image(uiImage: leftImg)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: layout.pageWidth, height: layout.pageHeight)
                .clipped()

            Image(uiImage: rightImg)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: layout.pageWidth, height: layout.pageHeight)
                .clipped()
        }
        .frame(width: totalW, height: layout.pageHeight)
        .clipped()
        .overlay(
            Rectangle()
                .stroke(palette.border.opacity(palette.isDark ? 0.25 : 0.65), lineWidth: hairline)
        )
        .overlay(alignment: .center) {
            Color.clear
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .id("flip_seam_\(leftIdx)_\(rightIdx)")
        }
        .shadow(
            color: Color.black.opacity(palette.isDark ? 0.58 : 0.16),
            radius: palette.isDark ? 20 : 14,
            x: 0,
            y: 8
        )
        .accessibilityLabel("第 \(leftIdx + 1) 至 \(rightIdx + 1) 页跨页无缝展示")
        .accessibilityIdentifier("seamless_flip_spread_\(leftIdx)_\(rightIdx)")
    }

    private var footerReadOnlyHint: some View {
        HStack(spacing: 6) {
            Image(systemName: "hand.draw")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.secondaryText)
            Text(dynamicTypeSize >= .accessibility1 ? "横滑只读试翻" : "横滑查看跨页接缝 · 只读预览不改动作品")
                .font(FolioType.micro)
                .tracking(0.4)
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(minHeight: 20)
        .opacity(reduceMotion ? 0.92 : 0.84)
    }
}
#endif
