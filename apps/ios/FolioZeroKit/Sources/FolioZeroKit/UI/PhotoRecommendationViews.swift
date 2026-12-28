import SwiftUI

#if canImport(UIKit)
import PhotosUI
import UIKit

// MARK: - Preview / QA Provider Using Bundled Real 35mm Samples (Activated ONLY by Explicit Launch Arg)

final class DemoPreviewRecommendationProvider: PhotoLibraryRecommendationProvider, @unchecked Sendable {
    let status: PhotoRecommendationAccessStatus
    private let sampleTokenById: [String: String]
    private let candidates: [PhotoCandidateAsset]

    init(status: PhotoRecommendationAccessStatus) {
        self.status = status
        let now = Date()
        let cal = Calendar.current

        // Cluster 1: 昨夜雨灯与电车 (4张 -> 暗房电影)
        let lastNightBase = cal.date(byAdding: .hour, value: -14, to: now) ?? now.addingTimeInterval(-50400)
        // Cluster 2: 前天清水与斜阳 (3张 -> 极简展板)
        let twoDaysAgoBase = cal.date(byAdding: .day, value: -2, to: now) ?? now.addingTimeInterval(-172800)
        // Cluster 3: 周末京都漫步 (6张 -> 杂志画刊)
        let weekendBase = cal.date(byAdding: .day, value: -4, to: now) ?? now.addingTimeInterval(-345600)

        let pairs: [(id: String, token: String, date: Date, w: Int, h: Int, fav: Bool, depth: Bool)] = [
            // Night cluster (4 photos)
            ("demo-rec-n1", "asset://kyoto_citywalk_01/lantern_rain_night", lastNightBase, 1152, 864, true, false),
            ("demo-rec-n2", "asset://kyoto_citywalk_01/dusk_tram_bridge", lastNightBase.addingTimeInterval(420), 1152, 864, true, false),
            ("demo-rec-n3", "asset://kyoto_citywalk_01/rain_window_bokeh", lastNightBase.addingTimeInterval(960), 864, 1152, false, false),
            ("demo-rec-n4", "asset://kyoto_citywalk_01/matcha_wagashi_counter", lastNightBase.addingTimeInterval(1500), 1152, 864, false, false),
            // Minimal architecture cluster (3 photos)
            ("demo-rec-m1", "asset://kyoto_citywalk_01/museum_concrete_sky", twoDaysAgoBase, 864, 1152, true, false),
            ("demo-rec-m2", "asset://kyoto_citywalk_01/cafe_travertine_sun", twoDaysAgoBase.addingTimeInterval(600), 1152, 864, false, false),
            ("demo-rec-m3", "asset://kyoto_citywalk_01/bamboo_plaster_wall", twoDaysAgoBase.addingTimeInterval(1200), 864, 1152, false, false),
            // Walk cluster (6 photos)
            ("demo-rec-w1", "asset://kyoto_citywalk_01/riverside_portrait", weekendBase, 864, 1152, true, true),
            ("demo-rec-w2", "asset://kyoto_citywalk_01/kyoto_alley_hero", weekendBase.addingTimeInterval(500), 864, 1152, true, false),
            ("demo-rec-w3", "asset://kyoto_citywalk_01/museum_concrete_sky", weekendBase.addingTimeInterval(1100), 864, 1152, false, false),
            ("demo-rec-w4", "asset://kyoto_citywalk_01/cafe_travertine_sun", weekendBase.addingTimeInterval(1800), 1152, 864, false, false),
            ("demo-rec-w5", "asset://kyoto_citywalk_01/bamboo_plaster_wall", weekendBase.addingTimeInterval(2400), 864, 1152, false, false),
            ("demo-rec-w6", "asset://kyoto_citywalk_01/dusk_tram_bridge", weekendBase.addingTimeInterval(3100), 1152, 864, false, false),
        ]

        var map: [String: String] = [:]
        var list: [PhotoCandidateAsset] = []
        let filteredPairs = (status == .limited) ? Array(pairs.prefix(7)) : pairs
        for p in filteredPairs {
            map[p.id] = p.token
            list.append(
                PhotoCandidateAsset(
                    localIdentifier: p.id,
                    creationDate: p.date,
                    pixelWidth: p.w,
                    pixelHeight: p.h,
                    isFavorite: p.fav,
                    isDepthEffect: p.depth
                )
            )
        }
        self.sampleTokenById = map
        self.candidates = list
    }

    func currentAuthorizationStatus() -> PhotoRecommendationAccessStatus { status }
    func requestReadWriteAuthorization() async -> PhotoRecommendationAccessStatus { status }

    func fetchRecentPhotoCandidates(limit: Int, lookbackDays: Int) async -> [PhotoCandidateAsset] {
        guard status.canReadLibrary else { return [] }
        return Array(candidates.prefix(limit))
    }

    func fetchLocalThumbnailProbe(for candidate: PhotoCandidateAsset, targetPixelSize: Int) async -> PhotoThumbnailFetchResult {
        guard let token = sampleTokenById[candidate.localIdentifier],
              let cg = LocalAssetStore.shared.loadDownsampledCGImage(for: token, tier: .analysis)
        else {
            return PhotoThumbnailFetchResult(
                probe: PhotoThumbnailProbe(
                    localIdentifier: candidate.localIdentifier,
                    isLocallyAvailable: false,
                    isDocumentOrUtility: false,
                    sharpnessScore: 0,
                    dominantPaletteHexes: [],
                    averageLuminance: 0.5,
                    isNightLike: false,
                    isPortraitLike: false,
                    aspectRatio: candidate.aspectRatio
                ),
                thumbnailImage: nil
            )
        }
        let probe = ThumbnailAntiSpamAnalyzer.analyze(
            cgImage: cg,
            localIdentifier: candidate.localIdentifier,
            isDepthEffect: candidate.isDepthEffect
        )
        return PhotoThumbnailFetchResult(probe: probe, thumbnailImage: cg)
    }

    func fetchOriginalImageData(localIdentifier: String, allowNetwork: Bool) async -> PhotoOriginalFetchResult {
        guard let token = sampleTokenById[localIdentifier],
              let url = LocalAssetStore.shared.builtInSampleURL(for: token),
              let data = try? Data(contentsOf: url)
        else {
            return PhotoOriginalFetchResult(localIdentifier: localIdentifier, imageData: nil)
        }
        return PhotoOriginalFetchResult(localIdentifier: localIdentifier, imageData: data, fileExtension: "jpg")
    }

    func startObservingLibraryChanges(_ handler: @escaping @Sendable () -> Void) {}
    func stopObservingLibraryChanges() {}
    func presentLimitedLibraryPicker() {}
}

// MARK: - Gentle Opt-In Entry Card (Shown Only When .notDetermined or Paused; Zero Cold-Launch Prompt!)

struct RecommendationOptInBannerCard: View {
    let palette: DarkroomPalette
    let title: String
    let subtitle: String
    let buttonTitle: String
    let hairline: CGFloat
    let onTapAction: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(palette.copperFill)
                    .frame(width: 40, height: 40)
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(palette.copperAccent)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Button {
                FolioHaptics.selection()
                onTapAction()
            } label: {
                Text(buttonTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(palette.primaryButtonBg)
                    .foregroundStyle(palette.primaryButtonFg)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.border, lineWidth: hairline)
        )
    }
}

// MARK: - Transparent Pre-Permission Explainer Sheet (Zero Surprise System Prompt)

struct RecommendationConsentExplainerSheet: View {
    let palette: DarkroomPalette
    let hairline: CGFloat
    let onConfirmAuthorize: () -> Void
    let onChooseManuallyInstead: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            FolioSheetHeader(
                title: "自动发现可冲洗胶卷",
                subtitle: "按时间地点安静成卷，一切只在手机内完成",
                palette: palette,
                onDismiss: { dismiss() }
            )

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.copperFill)
                                .frame(width: 46, height: 46)
                            Image(systemName: "photo.stack.fill")
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(palette.copperAccent)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("从最近的照片里帮你挑几卷？")
                                .font(FolioType.bodySemibold)
                                .foregroundStyle(palette.primaryText)
                            Text("可以开放全部照片，也可以只挑几张给我看")
                                .font(FolioType.label)
                                .foregroundStyle(palette.secondaryText)
                        }
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        explainerRow(
                            icon: "iphone",
                            title: "只在打开时安静整理",
                            detail: "按拍摄节奏自动成卷，跳过截图和票据，不会在后台扫描。"
                        )
                        explainerRow(
                            icon: "checkmark.shield",
                            title: "原图始终留在你手机里",
                            detail: "绝不上传任何原图，也不会改动或删除系统相册里的照片。"
                        )
                        explainerRow(
                            icon: "hand.raised",
                            title: "随时可以关掉",
                            detail: "在「隐私与安心」里点一下就能停用，已做好的作品不受影响。"
                        )
                    }
                    .padding(16)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(palette.border, lineWidth: hairline)
                    )

                    VStack(spacing: 10) {
                        Button {
                            FolioHaptics.trigger(.detent)
                            dismiss()
                            onConfirmAuthorize()
                        } label: {
                            Text("去选允许查看的照片")
                                .font(FolioType.bodySemibold)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(palette.primaryButtonBg)
                                .foregroundStyle(palette.primaryButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            FolioHaptics.trigger(.detent)
                            dismiss()
                            onChooseManuallyInstead()
                        } label: {
                            Text("不用了，我自己挑")
                                .font(FolioType.labelSemibold)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(palette.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.top, 18)
                .padding(.bottom, 24)
            }
        }
        .background(palette.canvas.ignoresSafeArea())
    }

    private func explainerRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(palette.copperFill)
                    .frame(width: 28, height: 28)
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.copperAccent)
            }
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(palette.primaryText)
                Text(detail)
                    .font(FolioType.label)
                    .foregroundStyle(palette.secondaryText)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Recommended Album Carousel Section (Authorized / Limited)

struct RecommendedAlbumCarouselSection: View {
    @ObservedObject var controller: PhotoLibraryRecommendationController
    let palette: DarkroomPalette
    let containerWidth: CGFloat
    let horizontalMargin: CGFloat
    let hairline: CGFloat
    let compact: Bool
    let onSelectCard: (RecommendedAlbumCard) -> Void
    let onManualPickFallback: () -> Void

    var body: some View {
        let cardWidth: CGFloat = compact
            ? min(max(216, containerWidth * 0.64), 252)
            : min(max(246, containerWidth * 0.72), 296)

        VStack(alignment: .leading, spacing: 10) {
            // Section header with honest limited-access scope cue (never nags to grant full access)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(controller.accessStatus == .limited ? "只看你允许的照片" : "为你挑好的图集")
                        .font(compact ? FolioType.labelSemibold : FolioType.bodySemibold)
                        .foregroundStyle(palette.primaryText)
                    if !compact {
                        Text("自动跳过截图和拍糊的 · 点一下就能看效果")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.secondaryText)
                    }
                }

                Spacer(minLength: 4)

                if controller.accessStatus == .limited {
                    Button {
                        FolioHaptics.selection()
                        controller.presentLimitedLibraryPicker()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 11, weight: .semibold))
                            Text("管理可见照片")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(palette.copperAccent)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 30)
                        .background(palette.copperFill)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                } else if controller.isScanning {
                    ProgressView()
                        .controlSize(.small)
                        .tint(palette.secondaryText)
                } else {
                    Button {
                        FolioHaptics.selection()
                        controller.refreshRecommendations()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("刷新推荐图集")
                }
            }
            .padding(.horizontal, horizontalMargin)

            if controller.isMaskedInBackground {
                // Privacy mask while app is transitioning to background / switcher
                HStack(spacing: 10) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 16))
                        .foregroundStyle(palette.secondaryText)
                    Text("已自动遮蔽私人推荐预览")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                }
                .padding(16)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(palette.border, lineWidth: hairline))
                .padding(.horizontal, horizontalMargin)
            } else if controller.isScanning && controller.cards.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(palette.copperAccent)
                    Text("正在翻看最近拍的照片…")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                }
                .padding(16)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(palette.border, lineWidth: hairline))
                .padding(.horizontal, horizontalMargin)
            } else if controller.cards.isEmpty {
                // Quality-first honest empty notice (never pads with screenshots or random scattered shots)
                VStack(alignment: .leading, spacing: 10) {
                    Text(controller.emptyStateMessage ?? "最近没找到适合成组的照片，随时手动选几张")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        Button {
                            FolioHaptics.selection()
                            onManualPickFallback()
                        } label: {
                            Text("手动选几张")
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 12)
                                .frame(minHeight: 34)
                                .background(palette.primaryButtonBg)
                                .foregroundStyle(palette.primaryButtonFg)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        if controller.accessStatus == .limited {
                            Button {
                                FolioHaptics.selection()
                                controller.presentLimitedLibraryPicker()
                            } label: {
                                Text("管理可见照片")
                                    .font(.system(size: 13, weight: .medium))
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 34)
                                    .background(palette.ghostButtonBg)
                                    .foregroundStyle(palette.primaryText)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(palette.border, lineWidth: hairline))
                .padding(.horizontal, horizontalMargin)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(controller.cards) { card in
                            RecommendedAlbumCardView(
                                card: card,
                                coverCGImage: controller.cachedThumbnail(for: card.coverLocalIdentifier),
                                cardWidth: cardWidth,
                                compact: compact,
                                hairline: hairline,
                                onTap: { onSelectCard(card) },
                                onDismissCard: { controller.dismissRecommendationCard(card) }
                            )
                        }
                    }
                    .padding(.horizontal, horizontalMargin)
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

// MARK: - Single Ambient-Tinted Recommended Album Card

struct RecommendedAlbumCardView: View {
    let card: RecommendedAlbumCard
    let coverCGImage: CGImage?
    let cardWidth: CGFloat
    let compact: Bool
    let hairline: CGFloat
    let onTap: () -> Void
    let onDismissCard: () -> Void

    var body: some View {
        let paper = card.previewDNA.paperTheme
        let canvasColor = Color(hex: paper.canvasHex)
        let borderColor = Color(hex: paper.borderHex)
        let primaryInk = Color(hex: paper.primaryInkHex)
        let secondaryInk = Color(hex: paper.secondaryInkHex)
        let accentInk = Color(hex: paper.accentHex)
        let coverHeight: CGFloat = compact ? 124 : 168

        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                if let coverCGImage {
                    let isPortraitImage = coverCGImage.height > coverCGImage.width
                    Image(uiImage: UIImage(cgImage: coverCGImage))
                        .resizable()
                        .scaledToFill()
                        .frame(
                            width: cardWidth,
                            height: coverHeight,
                            alignment: isPortraitImage ? Alignment(horizontal: .center, vertical: .top) : .center
                        )
                        .clipped()
                } else {
                    Rectangle()
                        .fill(Color(hex: paper.surfaceHex))
                        .frame(width: cardWidth, height: coverHeight)
                        .overlay {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 22, weight: .light))
                                .foregroundStyle(secondaryInk.opacity(0.6))
                        }
                }

                // Subtle top scrim for crisp badge legibility
                LinearGradient(
                    colors: [Color.black.opacity(0.36), Color.black.opacity(0.0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 54)

                HStack(alignment: .top, spacing: 6) {
                    HStack(spacing: 4) {
                        Text("✦")
                            .font(FolioType.micro)
                            .foregroundStyle(paper.isDark ? Color(hex: paper.accentHex) : DarkroomPalette(isDark: true).studioCopperInk)
                        Text(card.badgeLabel)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.54))
                    .clipShape(Capsule())

                    Spacer(minLength: 4)

                    Menu {
                        Button(role: .destructive) {
                            FolioHaptics.selection()
                            onDismissCard()
                        } label: {
                            Label("不推荐这组", systemImage: "eye.slash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .frame(width: 28, height: 28)
                            .background(Color.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("更多操作")
                }
                .padding(10)
            }

            // Ambient-tinted editorial paper footer
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 6) {
                    Text(card.title)
                        .font(compact ? FolioType.labelSemibold : FolioType.bodySemibold)
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if card.favoriteCount > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 9))
                            Text("\(card.favoriteCount)")
                                .font(.system(size: 10, weight: .semibold))
                                .monospacedDigit()
                        }
                        .foregroundStyle(accentInk)
                    }
                }

                HStack(alignment: .center, spacing: 6) {
                    Text(card.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text("展开 ›")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accentInk)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, compact ? 9 : 11)
            .frame(width: cardWidth, alignment: .leading)
            .background(canvasColor)
        }
        .frame(width: cardWidth)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(borderColor, lineWidth: max(0.6, hairline))
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {
            FolioHaptics.selection()
            onTap()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("推荐图集 \(card.title)，\(card.badgeLabel)，\(card.subtitle)")
        .accessibilityHint("轻点立即排成作品")
    }
}

// MARK: - Zero-Permission iOS 17 Embedded Inline PhotosPicker Sheet

struct InlineZeroPermissionPickerSheet: View {
    let palette: DarkroomPalette
    let createNewProject: Bool
    let hairline: CGFloat
    let onConfirmItems: ([PhotosPickerItem]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selection: [PhotosPickerItem] = []
    @State private var showDiscardSelectionConfirm: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            FolioSheetHeader(
                title: createNewProject ? "挑几张照片" : "再加几张照片",
                subtitle: "只看你亲手挑出的照片，自动跳过截图",
                palette: palette,
                onDismiss: {
                    if selection.isEmpty {
                        dismiss()
                    } else {
                        showDiscardSelectionConfirm = true
                    }
                }
            )

            // Native iOS 17 embedded inline PhotosPicker (runs out-of-process with ZERO photo library permission)
            PhotosPicker(
                selection: $selection,
                maxSelectionCount: SurfaceStore.maxBatchImportCount,
                selectionBehavior: .continuousAndOrdered,
                matching: .all(of: [.images, .not(.screenshots)]),
                preferredItemEncoding: .compatible,
                photoLibrary: .shared()
            ) {
                EmptyView()
            }
            .photosPickerStyle(.inline)
            .photosPickerDisabledCapabilities([.collectionNavigation])
            .photosPickerAccessoryVisibility(.hidden, edges: .bottom)
            .ignoresSafeArea(.keyboard)

            Rectangle().fill(palette.border).frame(height: hairline)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(selection.isEmpty ? "点选 2–36 张照片" : "已选 \(selection.count) 张")
                        .font(FolioType.bodySemibold)
                        .foregroundStyle(palette.primaryText)
                    Text("原图稳稳留在你手机里，选好马上冲洗")
                        .font(FolioType.micro)
                        .foregroundStyle(palette.secondaryText)
                }
                Spacer()
                Button {
                    guard !selection.isEmpty else { return }
                    FolioHaptics.trigger(.detent)
                    let chosen = selection
                    dismiss()
                    onConfirmItems(chosen)
                } label: {
                    Text(selection.isEmpty ? "请先点选" : "开始冲洗（\(selection.count)）")
                        .font(FolioType.bodySemibold)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 46)
                        .background(selection.isEmpty ? palette.ghostButtonBg : palette.copperFill)
                        .foregroundStyle(selection.isEmpty ? palette.secondaryText : palette.copperAccent)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(selection.isEmpty ? Color.clear : palette.copperAccent, lineWidth: 1.0)
                        )
                }
                .buttonStyle(.plain)
                .disabled(selection.isEmpty)
            }
            .padding(.horizontal, FolioChromeLayout.horizontalPadding)
            .padding(.vertical, 12)
            .background(palette.dockSurface)
        }
        .background(palette.canvas.ignoresSafeArea())
        .interactiveDismissDisabled(!selection.isEmpty)
        .confirmationDialog(
            "已挑选 \(selection.count) 张照片",
            isPresented: $showDiscardSelectionConfirm,
            titleVisibility: .visible
        ) {
            Button("放弃已选并关闭", role: .destructive) {
                selection = []
                dismiss()
            }
            Button("继续挑选", role: .cancel) {}
        }
    }
}

// MARK: - Stage 3 Import Progress & iCloud Choice Overlay

struct RecommendationImportProgressOverlay: View {
    let progress: RecommendationImportProgress
    let onChooseDownloadCloud: () -> Void
    let onChooseLocalOnly: () -> Void
    let onCancel: () -> Void

    var body: some View {
        let studio = DarkroomPalette(isDark: true)
        ZStack {
            Color.black.opacity(0.46).ignoresSafeArea()

            VStack(spacing: 14) {
                if !progress.isAwaitingCloudChoice {
                    ProgressView()
                        .tint(studio.studioPrimaryInk)
                } else {
                    Image(systemName: "icloud.and.arrow.down")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(studio.studioCopperInk)
                }

                Text(progress.cardTitle)
                    .font(FolioType.bodySemibold)
                    .foregroundStyle(studio.studioPrimaryInk)

                Text(progress.message)
                    .font(FolioType.label)
                    .foregroundStyle(studio.studioBodyInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                if progress.isAwaitingCloudChoice {
                    VStack(spacing: 8) {
                        if progress.localReadyCount > 0 {
                            Button {
                                onChooseLocalOnly()
                            } label: {
                                Text("只用本机可用的 \(progress.localReadyCount) 张")
                                    .font(FolioType.labelSemibold)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(studio.studioButtonBg)
                                    .foregroundStyle(studio.studioButtonFg)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            onChooseDownloadCloud()
                        } label: {
                            Text("从 iCloud 下载其余 \(progress.pendingCloudCount) 张")
                                .font(FolioType.labelSemibold)
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(Color.white.opacity(0.14))
                                .foregroundStyle(studio.studioCopperInk)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button("取消") {
                            onCancel()
                        }
                        .font(FolioType.label)
                        .foregroundStyle(studio.studioSecondaryInk)
                        .frame(minHeight: 36)
                    }
                    .padding(.top, 4)
                } else {
                    Button("取消") {
                        onCancel()
                    }
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(studio.studioCopperInk)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 36)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Capsule())
                }
            }
            .padding(22)
            .frame(maxWidth: 310)
            .background(studio.studioOverlaySurface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.75)
            )
        }
    }
}

// MARK: - Dynamic Photo Library Permission & Recommendation Cache Control Card (For PrivacyAuditSheetView)

struct RecommendationPrivacyStatusCardView: View {
    @ObservedObject var controller: PhotoLibraryRecommendationController
    let palette: DarkroomPalette
    let hairline: CGFloat
    @Binding var actionBanner: String?
    let onRequestEnableRecommendation: () -> Void
    let onOpenSettings: () -> Void

    private var statusBadgeText: String {
        if controller.accessStatus.canReadLibrary && !controller.isFeatureEnabled {
            return "已暂停"
        }
        return controller.accessStatus.shortBadgeText
    }

    private var statusDetailText: String {
        switch controller.accessStatus {
        case .notDetermined:
            return "目前没有申请相册读取权限。开启后只在打开 App 时在手机里翻看近期照片，绝不会后台扫描。"
        case .limited:
            if controller.isFeatureEnabled {
                return "目前只在你允许的这几张照片里帮你整理，随时可以增减范围，不用开放整个相册。"
            }
            return "目前是部分照片授权，自动推荐已关掉，临时预览缓存也已清空。"
        case .authorized:
            if controller.isFeatureEnabled {
                return "正在手机里帮你整理最近一起拍的好照片，原图和相册记录都不会上传。"
            }
            return "自动推荐已关掉，临时预览缓存已清空；你已经做好的作品不会受影响。"
        case .denied:
            return "目前没有开启相册读取权限。你随时可以直接手动挑图，也可以去系统设置里打开。"
        case .restricted:
            return "系统限制读取相册，不过你随时可以直接手动挑图，正常整理和保存。"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(palette.copperFill)
                        .frame(width: 30, height: 30)
                    Image(systemName: "film.stack")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.copperAccent)
                }
                Text("最近胶卷推荐与相册权限")
                    .font(FolioType.bodySemibold)
                    .foregroundStyle(palette.primaryText)
                Spacer(minLength: 4)
                Text(statusBadgeText)
                    .font(FolioType.micro)
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(controller.isFeatureEnabled && controller.accessStatus.canReadLibrary ? palette.emeraldFill : palette.ghostButtonBg)
                    .foregroundStyle(controller.isFeatureEnabled && controller.accessStatus.canReadLibrary ? palette.emeraldText : palette.secondaryText)
                    .clipShape(Capsule())
            }

            Text(statusDetailText)
                .font(FolioType.label)
                .foregroundStyle(palette.secondaryText)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            if let actionBanner {
                Text(actionBanner)
                    .font(FolioType.label)
                    .foregroundStyle(palette.emeraldText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.emeraldFill)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            // Action row tailored to exact authorization & toggle state
            VStack(spacing: 8) {
                if controller.accessStatus == .notDetermined {
                    Button {
                        FolioHaptics.trigger(.detent)
                        onRequestEnableRecommendation()
                    } label: {
                        Text("开启最近胶卷推荐")
                            .font(FolioType.labelSemibold)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(palette.copperFill)
                            .foregroundStyle(palette.copperAccent)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(palette.copperStroke, lineWidth: 1.0)
                            )
                    }
                    .buttonStyle(.plain)
                } else if controller.accessStatus == .denied {
                    Button {
                        FolioHaptics.trigger(.detent)
                        onOpenSettings()
                    } label: {
                        Text("去系统设置开启相册读取")
                            .font(FolioType.labelSemibold)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(palette.ghostButtonBg)
                            .foregroundStyle(palette.primaryText)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else if controller.accessStatus.canReadLibrary {
                    if controller.accessStatus == .limited {
                        Button {
                            FolioHaptics.trigger(.detent)
                            controller.presentLimitedLibraryPicker()
                        } label: {
                            Text("管理可见照片")
                                .font(FolioType.labelSemibold)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(palette.ghostButtonBg)
                                .foregroundStyle(palette.primaryText)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    if controller.isFeatureEnabled {
                        Button {
                            FolioHaptics.trigger(.detent)
                            controller.stopRecommendationsAndClearCache()
                            actionBanner = "已停用自动推荐并清空临时缓存，已做好的作品不受影响。"
                        } label: {
                            Text("停止推荐并清除缓存")
                                .font(FolioType.labelSemibold)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(palette.dangerBg)
                                .foregroundStyle(palette.dangerText)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(palette.dangerStroke, lineWidth: hairline)
                                )
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            FolioHaptics.trigger(.detent)
                            actionBanner = nil
                            controller.enableRecommendationsIfAuthorized()
                        } label: {
                            Text("重新开启最近胶卷推荐")
                                .font(FolioType.labelSemibold)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(palette.copperFill)
                                .foregroundStyle(palette.copperAccent)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(palette.copperStroke, lineWidth: 1.0)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(18)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(palette.border, lineWidth: hairline)
        )
    }
}
#endif
