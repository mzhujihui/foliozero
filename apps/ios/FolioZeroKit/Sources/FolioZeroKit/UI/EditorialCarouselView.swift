import SwiftUI

#if canImport(UIKit)
import UIKit

/// Format ②: Clean 3:4 Editorial Carousel Studio.
/// Shares the exact same selected member set & one-tap style strip as the Moments Grid,
/// with smooth horizontal paging and in-place photo selection (no forced full-screen jump).
public struct EditorialCarouselView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let metrics: FolioMetrics
    @Binding public var selectedAssetToken: String?
    public let isComparingOriginal: Bool
    public let onOpenFineTune: (String) -> Void
    public let onOpenUnselectedPool: () -> Void
    public let onShowToast: (String) -> Void

    @Environment(\.displayScale) private var displayScale
    @State private var activeSlideIndex: Int? = 0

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

    private var slides: [EditorialCarouselSlide] {
        store.snapshot.plannedCarouselSlides()
    }

    private var extraAvailableCount: Int {
        let activeTokens = Set(slides.flatMap { $0.frames.map(\.assetToken) })
        let overflowEligible = store.snapshot.eligibleFrames.filter { !activeTokens.contains($0.assetToken) }.count
        return overflowEligible + store.snapshot.culledFrames.count
    }

    private var currentDisplayPage: Int {
        let idx = activeSlideIndex ?? 0
        return min(max(1, idx + 1), max(1, slides.count))
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let alert = store.fallbackAlert {
                FallbackErrorCardView(alert: alert, palette: palette) {
                    store.dismissFallbackAlert()
                }
                .padding(.horizontal, metrics.horizontalMargin)
            }

            if slides.isEmpty {
                emptyState
                    .padding(.horizontal, metrics.horizontalMargin)
            } else {
                carouselHeader
                    .padding(.horizontal, metrics.horizontalMargin)

                carouselDeck

                pageIndicatorRow
                    .padding(.horizontal, metrics.horizontalMargin)

                if extraAvailableCount > 0 {
                    Button {
                        FolioHaptics.selection()
                        onOpenUnselectedPool()
                    } label: {
                        HStack(spacing: 4) {
                            Text("共 \(slides.count) 页 · 另有 \(extraAvailableCount) 张可换")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.secondaryText)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(palette.secondaryText)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 30)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, metrics.horizontalMargin)
                }

                OneTapStyleStripView(
                    store: store,
                    palette: palette,
                    onOpenFineTune: {
                        let target = selectedAssetToken
                            ?? slides[min(max(0, activeSlideIndex ?? 0), max(0, slides.count - 1))].frames.first?.assetToken
                            ?? store.snapshot.coverAssetToken
                        if let target {
                            onOpenFineTune(target)
                        }
                    }
                )
                .padding(.horizontal, metrics.horizontalMargin)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Quiet Header

    private var carouselHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("3:4 轮播")
                .font(FolioFonts.chapterTitle())
                .foregroundStyle(palette.primaryText)

            Text("· \(slides.count) 页")
                .font(FolioFonts.secondary())
                .foregroundStyle(palette.secondaryText)

            Spacer(minLength: 8)

            if isComparingOriginal {
                Text("原图")
                    .font(.system(size: 11.5, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(palette.copperFill)
                    .foregroundStyle(palette.copperAccent)
                    .clipShape(Capsule())
            } else {
                Text(String(format: "%02d / %02d", currentDisplayPage, max(1, slides.count)))
                    .font(FolioFonts.indexMono())
                    .monospacedDigit()
                    .foregroundStyle(palette.secondaryText)
            }
        }
    }

    // MARK: - Smooth 3:4 Paging Deck

    private var carouselDeck: some View {
        let cardWidth = min(metrics.contentWidth - 16, 312)
        let cardHeight = (cardWidth * (4.0 / 3.0)).rounded()
        let sidePad = max(metrics.horizontalMargin, (metrics.containerWidth - cardWidth) * 0.5)

        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 14) {
                ForEach(Array(slides.enumerated()), id: \.element.id) { idx, slide in
                    slideCard(slide: slide, width: cardWidth, height: cardHeight)
                        .id(idx)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, sidePad)
            .padding(.vertical, 4)
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $activeSlideIndex)
    }

    private func slideCard(slide: EditorialCarouselSlide, width: CGFloat, height: CGFloat) -> some View {
        let pad: CGFloat = 16
        let innerW = width - pad * 2

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Text(String(format: "%02d / %02d", slide.pageIndex, slide.totalPages))
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.bottom, 6)

            Rectangle().fill(palette.border).frame(height: hairline)
                .padding(.bottom, 10)

            switch slide.kind {
            case .cover:
                coverSlideBody(slide: slide, innerW: innerW, cardH: height)
            case .singlePlate:
                singlePlateBody(slide: slide, innerW: innerW, cardH: height)
            case .diptych:
                diptychSlideBody(slide: slide, innerW: innerW, cardH: height)
            }

            Spacer(minLength: 6)

            Rectangle().fill(palette.border).frame(height: hairline)
                .padding(.bottom, 6)

            HStack(spacing: 8) {
                HStack(spacing: 2.5) {
                    ForEach(Array(slide.paletteHexes.prefix(5).enumerated()), id: \.offset) { _, hex in
                        Rectangle()
                            .fill(Color(hex: hex))
                            .frame(width: 14, height: 5)
                    }
                }
                Spacer()
                if let sub = slide.subtitle, !sub.isEmpty {
                    Text(sub)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
            }
        }
        .padding(pad)
        .frame(width: width, height: height, alignment: .topLeading)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(palette.border, lineWidth: hairline)
        )
        .shadow(color: Color.black.opacity(palette.isDark ? 0.32 : 0.08), radius: 10, y: 4)
    }

    private func coverSlideBody(slide: EditorialCarouselSlide, innerW: CGFloat, cardH: CGFloat) -> some View {
        let photoH = (cardH * 0.56).rounded()
        return VStack(alignment: .leading, spacing: 8) {
            if let hero = slide.frames.first {
                slidePhotoButton(frame: hero, width: innerW, height: photoH)
            }

            Text(slide.issueLabel)
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .tracking(1.1)
                .foregroundStyle(palette.secondaryText)
                .padding(.top, 2)

            Text(slide.title)
                .font(FolioFonts.chapterTitle())
                .foregroundStyle(palette.primaryText)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func singlePlateBody(slide: EditorialCarouselSlide, innerW: CGFloat, cardH: CGFloat) -> some View {
        let inset: CGFloat = 8
        let plateW = innerW - inset * 2
        let photoH = (cardH * 0.56).rounded()

        return VStack(alignment: .leading, spacing: 8) {
            if let frame = slide.frames.first {
                slidePhotoButton(frame: frame, width: plateW, height: photoH)
                    .padding(.horizontal, inset)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(slide.title)
                    .font(.system(size: 15, weight: .medium, design: .serif))
                    .foregroundStyle(palette.primaryText)
                Text(slide.caption)
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.secondaryText)
                    .lineSpacing(2)
                    .lineLimit(2)
            }
            .padding(.horizontal, inset)
        }
    }

    private func diptychSlideBody(slide: EditorialCarouselSlide, innerW: CGFloat, cardH: CGFloat) -> some View {
        let photoH = (cardH * 0.29).rounded()
        return VStack(alignment: .leading, spacing: 7) {
            if slide.frames.count >= 2 {
                slidePhotoButton(frame: slide.frames[0], width: innerW, height: photoH)
                slidePhotoButton(frame: slide.frames[1], width: innerW, height: photoH)
            }

            Text(slide.caption)
                .font(.system(size: 11.5))
                .foregroundStyle(palette.bodyText)
                .lineSpacing(2)
                .lineLimit(2)
                .padding(.top, 2)
        }
    }

    private func slidePhotoButton(frame: SemanticFrame, width: CGFloat, height: CGFloat) -> some View {
        let isSelected = (selectedAssetToken == frame.assetToken)
        return Button {
            FolioHaptics.selection()
            withAnimation(.easeOut(duration: 0.2)) {
                selectedAssetToken = isSelected ? nil : frame.assetToken
            }
        } label: {
            GradedPhotoView(
                assetToken: frame.assetToken,
                grade: frame.manualGrade,
                isMonochrome: store.isMonochrome(assetToken: frame.assetToken),
                tier: .display,
                bypassGrade: isComparingOriginal,
                saliencyBox: frame.saliencyBox
            )
            .frame(width: width, height: height)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .stroke(isSelected ? palette.copperAccent : Color.clear, lineWidth: isSelected ? 2 : 0)
            )
        }
        .buttonStyle(FolioPhotoPressStyle())
        .accessibilityLabel("\(frame.sceneCategory.displayName)，轻点可换图或调整")
    }

    private var pageIndicatorRow: some View {
        HStack(spacing: 6) {
            Spacer()
            ForEach(0..<slides.count, id: \.self) { idx in
                let isCurrent = idx == (activeSlideIndex ?? 0)
                Capsule()
                    .fill(isCurrent ? palette.copperAccent : palette.border)
                    .frame(width: isCurrent ? 18 : 6, height: 4)
                    .animation(.easeOut(duration: 0.18), value: activeSlideIndex)
            }
            Spacer()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.portrait.on.rectangle.portrait")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(palette.secondaryText)
            Text("当前画布里的照片都已收起")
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
}
#endif
