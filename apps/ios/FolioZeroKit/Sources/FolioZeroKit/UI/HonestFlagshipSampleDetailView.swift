import SwiftUI

#if canImport(UIKit)
import UIKit

/// Engine-rendered first-launch flagship sample detail view (100% reproducible on user photos).
public struct HonestFlagshipSampleDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale

    public let sample: FolioHonestFirstLaunchSample
    public let palette: DarkroomPalette
    public let useNativeZoomTransition: Bool
    public let onUseThisStyle: (FolioHonestFirstLaunchSample, FirstLaunchSampleEntry) -> Void

    @State private var renderedImage: UIImage?
    @State private var isLoading: Bool = false
    @State private var loadFailed: Bool = false
    @State private var retryNonce: Int = 0
    @State private var pullDownOffsetY: CGFloat = 0

    public init(
        sample: FolioHonestFirstLaunchSample,
        palette: DarkroomPalette,
        useNativeZoomTransition: Bool = false,
        onUseThisStyle: @escaping (FolioHonestFirstLaunchSample, FirstLaunchSampleEntry) -> Void
    ) {
        self.sample = sample
        self.palette = palette
        self.useNativeZoomTransition = useNativeZoomTransition
        self.onUseThisStyle = onUseThisStyle
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    public var body: some View {
        GeometryReader { rootGeo in
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Button {
                        dismiss()
                    } label: {
                        FolioTopBarCircleGlyph(
                            systemName: "chevron.down",
                            palette: palette,
                            iconSize: 14,
                            iconWeight: .semibold,
                            hitAlignment: .leading
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(fzL("sample.back_a11y"))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(sample.styleTag)
                            .font(FolioType.micro)
                            .foregroundStyle(palette.copperAccent)
                        Text(sample.title)
                            .font(FolioType.bodySemibold)
                            .foregroundStyle(palette.primaryText)
                    }

                    Spacer(minLength: 8)
                }
                .frame(height: FolioChromeLayout.topBarHeight)
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)

                GeometryReader { geo in
                    let availW = max(160, geo.size.width - 36)
                    let availH = max(200, geo.size.height - 12)
                    let fitW = min(availW, availH * 0.75)
                    let fitH = fitW / 0.75

                    ZStack {
                        if let renderedImage {
                            Image(uiImage: renderedImage)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(width: fitW, height: fitH)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .shadow(
                                    color: Color.black.opacity(palette.isDark ? 0.54 : 0.16),
                                    radius: 22,
                                    x: 0,
                                    y: 12
                                )
                        } else if loadFailed {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(palette.surface)
                                .frame(width: fitW, height: fitH)
                                .overlay(
                                    VStack(spacing: 12) {
                                        Image(systemName: "photo.badge.exclamationmark")
                                            .font(.system(size: 24, weight: .light))
                                            .foregroundStyle(palette.secondaryText)
                                        Text(fzL("sample.load_failed"))
                                            .font(FolioType.label)
                                            .foregroundStyle(palette.secondaryText)
                                        Button(fzL("sample.regenerate")) {
                                            loadFailed = false
                                            retryNonce &+= 1
                                        }
                                        .font(FolioType.labelSemibold)
                                        .foregroundStyle(palette.copperAccent)
                                        .padding(.horizontal, 16)
                                        .frame(minHeight: 36)
                                        .background(palette.copperFill)
                                        .clipShape(Capsule())
                                    }
                                )
                        } else {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(palette.surface)
                                .frame(width: fitW, height: fitH)
                                .overlay(
                                    VStack(spacing: 10) {
                                        FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .standard)
                                        Text(fzL("sample.rendering"))
                                            .font(FolioType.mono)
                                            .foregroundStyle(palette.secondaryText)
                                    }
                                )
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .background(
                        FolioPullDownPanSurface(
                            isEnabled: !useNativeZoomTransition,
                            availableHeight: rootGeo.size.height,
                            onOffsetChanged: { dy in
                                pullDownOffsetY = dy
                            },
                            onCancelled: {
                                withAnimation(.easeOut(duration: 0.22)) {
                                    pullDownOffsetY = 0
                                }
                            },
                            onCommit: {
                                dismiss()
                            }
                        )
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: 10) {
                    Text(sample.subtitle)
                        .font(FolioType.label)
                        .foregroundStyle(palette.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(FolioHonestFirstLaunchSample.photoCountRuleHint)
                        .font(FolioType.micro)
                        .foregroundStyle(palette.secondaryText.opacity(0.86))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)

                    Button {
                        // Record intent only; root view opens picker in fullScreenCover onDismiss to avoid modal collision!
                        onUseThisStyle(sample, .sampleDetailSheet)
                        dismiss()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 14, weight: .semibold))
                            Text(fzL("sample.shoot_with_style", sample.styleTag))
                                .font(FolioType.bodySemibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(palette.primaryButtonBg)
                        .foregroundStyle(palette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("honest_sample_detail_use_button")
                }
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.top, 10)
                .padding(.bottom, 18)
            }
            .offset(y: pullDownOffsetY)
            .scaleEffect(max(0.92, 1.0 - (pullDownOffsetY / max(600, rootGeo.size.height)) * 0.08))
            .background(
                palette.canvas
                    .opacity(max(0.35, 1.0 - Double(pullDownOffsetY) / Double(max(240, rootGeo.size.height * 0.65))))
                    .ignoresSafeArea()
            )
        }
        .accessibilityAction(.escape) {
            dismiss()
        }
        .preferredColorScheme(palette.isDark ? .dark : .light)
        .task(id: "\(sample.id)_\(retryNonce)") {
            guard renderedImage == nil, !isLoading else { return }
            isLoading = true
            loadFailed = false
            defer { isLoading = false }
            let snap = sample.makeSnapshot()
            let img: UIImage? = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard !Task.isCancelled else { return nil }
                guard let output = RealPhotoArtboardEngine.buildArtboard(from: snap) else { return nil }
                let (cg, _) = RealPhotoArtboardEngine.render(output: output, scale: 0.85, strict: false)
                return cg.map { UIImage(cgImage: $0) }
            }.value
            guard !Task.isCancelled else { return }
            renderedImage = img
            loadFailed = (img == nil)
        }
    }
}
#endif
