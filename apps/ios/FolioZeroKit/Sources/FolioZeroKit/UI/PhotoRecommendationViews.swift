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
                    .font(.system(size: 11.5))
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
                    .font(.system(size: 12.5, weight: .semibold))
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
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.copperFill)
                                .frame(width: 48, height: 48)
                            Image(systemName: "photo.stack.fill")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(palette.copperAccent)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("让 FolioZero 帮你从近期照片里挑组")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(palette.primaryText)
                            Text("你可以选「允许访问所有照片」或仅「选择部分照片」")
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.secondaryText)
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        explainerRow(
                            icon: "iphone",
                            title: "只在你打开 App 时、纯本机整理",
                            detail: "仅快速读取近期拍摄时间与缩略图，自动避开截图与票据，不跑后台扫描。"
                        )
                        explainerRow(
                            icon: "checkmark.shield",
                            title: "原图与相册标识 0 字节离开手机",
                            detail: "点开某组后只把这一组生成本机工作副本，绝不修改或删除你的原照片。"
                        )
                        explainerRow(
                            icon: "hand.raised",
                            title: "随时可以停止并清除缓存",
                            detail: "随时在「隐私与权限」一键关闭自动推荐，你已经导入的作品不会受影响。"
                        )
                    }
                    .padding(14)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(palette.border, lineWidth: hairline)
                    )

                    Spacer(minLength: 8)

                    VStack(spacing: 10) {
                        Button {
                            FolioHaptics.selection()
                            dismiss()
                            onConfirmAuthorize()
                        } label: {
                            Text("继续，去选可见范围")
                                .font(.system(size: 15.5, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(palette.primaryButtonBg)
                                .foregroundStyle(palette.primaryButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            FolioHaptics.selection()
                            dismiss()
                            onChooseManuallyInstead()
                        } label: {
                            Text("暂不授权，直接页内手动挑图")
                                .font(.system(size: 14, weight: .medium))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(palette.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .navigationTitle("开启本机自动推荐")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(palette.secondaryText)
                }
            }
        }
    }

    private func explainerRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(palette.copperAccent)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Text(detail)
                    .font(.system(size: 12))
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
                        .font(.system(size: compact ? 13.5 : 15, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                    if !compact {
                        Text("纯本机筛选近期成组照片 · 点一下直接成片")
                            .font(.system(size: 11.5))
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
                            .font(.system(size: 12.5, weight: .medium))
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
                    Text("正在本机挑出近期适合成组的照片…")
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
                                .font(.system(size: 12.5, weight: .semibold))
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
                                    .font(.system(size: 12.5, weight: .medium))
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
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Color(hex: paper.isDark ? paper.accentHex : "#F6C383"))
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
                        .font(.system(size: compact ? 14 : 15.5, weight: .semibold))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if card.favoriteCount > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 9))
                            Text("\(card.favoriteCount)")
                                .font(.system(size: 10.5, weight: .semibold))
                                .monospacedDigit()
                        }
                        .foregroundStyle(accentInk)
                    }
                }

                HStack(alignment: .center, spacing: 6) {
                    Text(card.subtitle)
                        .font(.system(size: 11.5))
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

    var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.shield")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.emeraldText)
                        Text("系统页内选图 · 无需相册读取权限，已自动过滤截图")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(palette.surface)

                    Rectangle().fill(palette.border).frame(height: hairline)

                    // Native iOS 17 embedded inline PhotosPicker (runs out-of-process with ZERO photo library permission)
                    PhotosPicker(
                        selection: $selection,
                        maxSelectionCount: SurfaceStore.maxBatchImportCount,
                        selectionBehavior: .continuousAndOrdered,
                        matching: .all(of: [.images, .not(.screenshots)]),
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
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(palette.primaryText)
                            Text("原图不离开本机，选好立刻自动排版")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.secondaryText)
                        }
                        Spacer()
                        Button {
                            guard !selection.isEmpty else { return }
                            FolioHaptics.selection()
                            let chosen = selection
                            dismiss()
                            onConfirmItems(chosen)
                        } label: {
                            Text(selection.isEmpty ? "请先点选" : "生成成片（\(selection.count)）")
                                .font(.system(size: 14.5, weight: .semibold))
                                .padding(.horizontal, 18)
                                .frame(minHeight: 44)
                                .background(selection.isEmpty ? palette.ghostButtonBg : palette.primaryButtonBg)
                                .foregroundStyle(selection.isEmpty ? palette.secondaryText : palette.primaryButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(selection.isEmpty)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(palette.dockSurface)
                }
            }
            .navigationTitle(createNewProject ? "页内直接挑图" : "添加照片到这组")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(palette.secondaryText)
                }
            }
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
        ZStack {
            Color.black.opacity(0.46).ignoresSafeArea()

            VStack(spacing: 14) {
                if !progress.isAwaitingCloudChoice {
                    ProgressView()
                        .tint(Color(hex: "#F4F2ED"))
                } else {
                    Image(systemName: "icloud.and.arrow.down")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(Color(hex: "#F6C383"))
                }

                Text(progress.cardTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(hex: "#F4F2ED"))

                Text(progress.message)
                    .font(.system(size: 13))
                    .foregroundStyle(Color(hex: "#D6D3CD"))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                if progress.isAwaitingCloudChoice {
                    VStack(spacing: 8) {
                        if progress.localReadyCount > 0 {
                            Button {
                                FolioHaptics.selection()
                                onChooseLocalOnly()
                            } label: {
                                Text("只用本机可用的 \(progress.localReadyCount) 张")
                                    .font(.system(size: 14, weight: .semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(Color(hex: "#F4F2ED"))
                                    .foregroundStyle(Color(hex: "#141416"))
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            FolioHaptics.selection()
                            onChooseDownloadCloud()
                        } label: {
                            Text("从 iCloud 下载其余 \(progress.pendingCloudCount) 张")
                                .font(.system(size: 13.5, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(Color.white.opacity(0.14))
                                .foregroundStyle(Color(hex: "#F6C383"))
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button("取消") {
                            FolioHaptics.selection()
                            onCancel()
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color(hex: "#A8A49E"))
                        .frame(minHeight: 36)
                    }
                    .padding(.top, 4)
                } else {
                    Button("取消") {
                        FolioHaptics.selection()
                        onCancel()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: "#F6C383"))
                    .padding(.horizontal, 18)
                    .frame(minHeight: 36)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Capsule())
                }
            }
            .padding(22)
            .frame(maxWidth: 310)
            .background(Color(hex: "#16171B"))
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
            return "当前未向系统申请任何相册读取权限。开启后仅在前台本机扫描近期拍摄时间与缩略图，不注册后台任务。"
        case .limited:
            if controller.isFeatureEnabled {
                return "当前仅在你明确放行的照片范围内做本机推荐，随时可增减可见照片，无需开放全部相册。"
            }
            return "系统为有限范围授权，但应用内自动推荐已停止，推荐缩略图缓存已清空。"
        case .authorized:
            if controller.isFeatureEnabled {
                return "当前已开启前台本机自动推荐：仅在内存计算时间与距离切簇、用完即焚；原图与相册标识绝不上传。"
            }
            return "应用内自动推荐已停止，内存缩略图与推荐缓存已清空；你已导入编辑的作品不受影响。"
        case .denied:
            return "当前未开启相册读取权限。你可以随时免权限使用页内选图器或系统选图器，也可以前往系统设置手动开启。"
        case .restricted:
            return "系统策略限制读取相册，但你仍可随时免权限手动选图并完成本地排版与导出。"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.copperAccent)
                Text("本机自动推荐与相册读取范围")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Spacer(minLength: 4)
                Text(statusBadgeText)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(controller.isFeatureEnabled && controller.accessStatus.canReadLibrary ? palette.emeraldFill : palette.ghostButtonBg)
                    .foregroundStyle(controller.isFeatureEnabled && controller.accessStatus.canReadLibrary ? palette.emeraldText : palette.secondaryText)
                    .clipShape(Capsule())
            }

            Text(statusDetailText)
                .font(.system(size: 12.5))
                .foregroundStyle(palette.secondaryText)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            if let actionBanner {
                Text(actionBanner)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.emeraldText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.emeraldFill)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            // Action row tailored to exact authorization & toggle state
            VStack(spacing: 8) {
                if controller.accessStatus == .notDetermined {
                    Button {
                        FolioHaptics.selection()
                        onRequestEnableRecommendation()
                    } label: {
                        Text("开启本机自动推荐")
                            .font(.system(size: 13.5, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(palette.primaryButtonBg)
                            .foregroundStyle(palette.primaryButtonFg)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else if controller.accessStatus == .denied {
                    Button {
                        FolioHaptics.selection()
                        onOpenSettings()
                    } label: {
                        Text("去系统设置开启相册读取")
                            .font(.system(size: 13.5, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(palette.ghostButtonBg)
                            .foregroundStyle(palette.primaryText)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else if controller.accessStatus.canReadLibrary {
                    if controller.accessStatus == .limited {
                        Button {
                            FolioHaptics.selection()
                            controller.presentLimitedLibraryPicker()
                        } label: {
                            Text("管理可见照片")
                                .font(.system(size: 13.5, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(palette.ghostButtonBg)
                                .foregroundStyle(palette.primaryText)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    if controller.isFeatureEnabled {
                        Button {
                            FolioHaptics.lightImpact()
                            controller.stopRecommendationsAndClearCache()
                            actionBanner = "已停止自动推荐并清空本机推荐缓存，你已导入的作品不受影响。"
                        } label: {
                            Text("停止推荐并清除缓存")
                                .font(.system(size: 13.5, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(palette.dangerText.opacity(palette.isDark ? 0.16 : 0.10))
                                .foregroundStyle(palette.dangerText)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(palette.dangerText.opacity(0.28), lineWidth: hairline)
                                )
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            FolioHaptics.selection()
                            actionBanner = nil
                            controller.enableRecommendationsIfAuthorized()
                        } label: {
                            Text("重新开启本机自动推荐")
                                .font(.system(size: 13.5, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(palette.primaryButtonBg)
                                .foregroundStyle(palette.primaryButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(16)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(palette.border, lineWidth: hairline)
        )
    }
}
#endif
