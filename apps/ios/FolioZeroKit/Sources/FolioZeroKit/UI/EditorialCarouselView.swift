import SwiftUI

#if canImport(UIKit)
import CoreHaptics
import UIKit

/// Format ②: Xiaohongshu 3:4 Editorial Carousel Studio ("小红书 · 3:4 轮播").
/// Smooth horizontal paging 3:4 magazine cards (serif cover + framed single plates + diptychs +
/// 5-color palette corner mark + page indicator) paired with restrained copy-to-clipboard strip.
public struct EditorialCarouselView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let metrics: FolioMetrics
    public let onOpenDarkroom: (String) -> Void
    public let onOpenCullBasket: () -> Void
    public let onShowToast: (String) -> Void

    @Environment(\.displayScale) private var displayScale
    @State private var activeSlideIndex: Int? = 0
    @State private var copiedRecently: Bool = false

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

    private var slides: [EditorialCarouselSlide] {
        EditorialCarouselPlanner.planSlides(
            frames: store.snapshot.frames,
            coverAssetToken: store.snapshot.coverAssetToken,
            title: store.snapshot.title,
            narrativeAnchor: store.snapshot.narrativeAnchor,
            paletteHexes: store.snapshot.palette
        )
    }

    private var postCopy: XiaohongshuPostCopy {
        SocialCopyGenerator.xiaohongshuCopy(
            narrativeAnchor: store.snapshot.narrativeAnchor,
            title: store.snapshot.title,
            frames: store.snapshot.frames,
            slideCount: max(1, slides.count)
        )
    }

    private var currentDisplayPage: Int {
        let idx = activeSlideIndex ?? 0
        return min(max(1, idx + 1), max(1, slides.count))
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let alert = store.fallbackAlert {
                FallbackErrorCardView(alert: alert, palette: palette) {
                    store.dismissFallbackAlert()
                }
                .padding(.horizontal, metrics.horizontalMargin)
            }

            carouselHeader
                .padding(.horizontal, metrics.horizontalMargin)

            if slides.isEmpty {
                emptyState
                    .padding(.horizontal, metrics.horizontalMargin)
            } else {
                carouselDeck
                pageIndicatorRow
                    .padding(.horizontal, metrics.horizontalMargin)
                xiaohongshuCopyCard
                    .padding(.horizontal, metrics.horizontalMargin)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Header

    private var carouselHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("EDITORIAL 3:4  /  \(slides.count) SLIDES")
                    .font(FolioFonts.issueMono())
                    .tracking(1.3)
                    .foregroundStyle(palette.secondaryText)
                Text("小红书 · 电影感杂志轮播")
                    .font(FolioFonts.chapterTitle())
                    .foregroundStyle(palette.primaryText)
            }

            Spacer(minLength: 8)

            Text(String(format: "%02d / %02d", currentDisplayPage, max(1, slides.count)))
                .font(FolioFonts.indexMono())
                .monospacedDigit()
                .foregroundStyle(palette.copperAccent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(palette.copperFill)
                .clipShape(Capsule())
        }
    }

    // MARK: - Smooth 3:4 Paging Deck

    private var carouselDeck: some View {
        let cardWidth = min(metrics.contentWidth - 12, 344)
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
        let pad: CGFloat = 18
        let innerW = width - pad * 2

        return VStack(alignment: .leading, spacing: 0) {
            // Card top masthead
            HStack {
                HStack(spacing: 5) {
                    FolioBrandMark(size: 13, color: palette.primaryText)
                    Text("FOLIOZERO")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(1.8)
                        .foregroundStyle(palette.primaryText)
                }
                Spacer()
                Text(String(format: "%02d / %02d", slide.pageIndex, slide.totalPages))
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.bottom, 8)

            Rectangle().fill(palette.border).frame(height: hairline)
                .padding(.bottom, 12)

            switch slide.kind {
            case .cover:
                coverSlideBody(slide: slide, innerW: innerW, cardH: height)
            case .singlePlate:
                singlePlateBody(slide: slide, innerW: innerW, cardH: height)
            case .diptych:
                diptychSlideBody(slide: slide, innerW: innerW, cardH: height)
            }

            Spacer(minLength: 8)

            // Bottom 5-color palette corner badge + issue/time stamp
            Rectangle().fill(palette.border).frame(height: hairline)
                .padding(.bottom, 8)

            HStack(spacing: 8) {
                HStack(spacing: 2.5) {
                    ForEach(Array(slide.paletteHexes.prefix(5).enumerated()), id: \.offset) { _, hex in
                        Rectangle()
                            .fill(Color(hex: hex))
                            .frame(width: 15, height: 6)
                    }
                }
                Spacer()
                Text(slide.subtitle ?? slide.issueLabel)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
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
        .shadow(color: Color.black.opacity(palette.isDark ? 0.34 : 0.08), radius: 12, y: 5)
    }

    private func coverSlideBody(slide: EditorialCarouselSlide, innerW: CGFloat, cardH: CGFloat) -> some View {
        let photoH = (cardH * 0.57).rounded()
        return VStack(alignment: .leading, spacing: 10) {
            if let hero = slide.frames.first {
                slidePhotoButton(frame: hero, width: innerW, height: photoH)
            }

            Text(slide.issueLabel)
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .tracking(1.3)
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
        let inset: CGFloat = 10
        let plateW = innerW - inset * 2
        let photoH = (cardH * 0.56).rounded()

        return VStack(alignment: .leading, spacing: 10) {
            if let frame = slide.frames.first {
                slidePhotoButton(frame: frame, width: plateW, height: photoH)
                    .padding(.horizontal, inset)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(slide.title)
                    .font(.system(size: 16, weight: .medium, design: .serif))
                    .foregroundStyle(palette.primaryText)
                Text(slide.caption)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.secondaryText)
                    .lineSpacing(3)
                    .lineLimit(2)
            }
            .padding(.horizontal, inset)
        }
    }

    private func diptychSlideBody(slide: EditorialCarouselSlide, innerW: CGFloat, cardH: CGFloat) -> some View {
        let photoH = (cardH * 0.29).rounded()
        return VStack(alignment: .leading, spacing: 8) {
            if slide.frames.count >= 2 {
                slidePhotoButton(frame: slide.frames[0], width: innerW, height: photoH)
                slidePhotoButton(frame: slide.frames[1], width: innerW, height: photoH)
            }

            Text(slide.caption)
                .font(.system(size: 12))
                .foregroundStyle(palette.bodyText)
                .lineSpacing(3)
                .lineLimit(2)
                .padding(.top, 4)
        }
    }

    private func slidePhotoButton(frame: SemanticFrame, width: CGFloat, height: CGFloat) -> some View {
        Button {
            FolioHaptics.selection()
            onOpenDarkroom(frame.assetToken)
        } label: {
            GradedPhotoView(
                assetToken: frame.assetToken,
                grade: frame.manualGrade,
                isMonochrome: store.isMonochrome(assetToken: frame.assetToken),
                tier: .display,
                saliencyBox: frame.saliencyBox
            )
            .frame(width: width, height: height)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
        }
        .buttonStyle(FolioPhotoPressStyle())
        .accessibilityLabel("\(frame.sceneCategory.displayName)，点按进入暗房调色")
    }

    // MARK: - Page Indicator Dots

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

    // MARK: - Restrained Xiaohongshu Title + Body + Tags Copy Card

    private var xiaohongshuCopyCard: some View {
        let copy = postCopy
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("小红书配文")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Button {
                    copyXiaohongshuPost(copy)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copiedRecently ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold))
                        Text(copiedRecently ? "已复制全文" : "一键复制")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(copiedRecently ? palette.emeraldFill : palette.ghostButtonBg)
                    .foregroundStyle(copiedRecently ? palette.emeraldText : palette.primaryText)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("复制小红书标题正文与标签")
            }

            Text(copy.title)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(palette.primaryText)
                .fixedSize(horizontal: false, vertical: true)

            Text(copy.body)
                .font(.system(size: 13.5))
                .foregroundStyle(palette.bodyText)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(copy.hashtags, id: \.self) { tag in
                        Text(tag)
                            .font(.system(size: 11.5, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(palette.ghostButtonBg)
                            .foregroundStyle(palette.secondaryText)
                            .clipShape(Capsule())
                    }
                }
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

    private func copyXiaohongshuPost(_ copy: XiaohongshuPostCopy) {
        UIPasteboard.general.string = copy.fullCopyText
        if CHHapticEngine.capabilitiesForHardware().supportsHaptics,
           let engine = try? CHHapticEngine()
        {
            do {
                try engine.start()
                let ev = CHHapticEvent(
                    eventType: .hapticTransient,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.42),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.72),
                    ],
                    relativeTime: 0
                )
                let pat = try CHHapticPattern(events: [ev], parameters: [])
                let player = try engine.makePlayer(with: pat)
                try player.start(atTime: 0)
            } catch {
                FolioHaptics.lightImpact()
            }
        } else {
            FolioHaptics.lightImpact()
        }
        copiedRecently = true
        onShowToast("已复制小红书标题、正文与标签")
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.portrait.on.rectangle.portrait")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(palette.secondaryText)
            Text("当前没有可生成 3:4 轮播的照片")
                .font(FolioFonts.action())
                .foregroundStyle(palette.primaryText)
            Button("从废片篮恢复") {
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
#endif
