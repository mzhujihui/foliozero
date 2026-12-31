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

        // Fixed authentic day/night clock anchors (never drift with midnight Date() so daytime portraits are never labeled "夜色"!)
        let yesterdayDay = cal.date(byAdding: .day, value: -1, to: now) ?? now.addingTimeInterval(-86400)
        let twoDaysAgoDay = cal.date(byAdding: .day, value: -2, to: now) ?? now.addingTimeInterval(-172800)
        let fourDaysAgoDay = cal.date(byAdding: .day, value: -4, to: now) ?? now.addingTimeInterval(-345600)

        // Cluster 1: 昨夜雨灯与电车 (4张 -> 暗房电影, 固定 21:15)
        let lastNightBase = cal.date(bySettingHour: 21, minute: 15, second: 0, of: yesterdayDay) ?? yesterdayDay
        // Cluster 2: 前天清水与斜阳 (3张 -> 极简展板, 固定 15:20)
        let twoDaysAgoBase = cal.date(bySettingHour: 15, minute: 20, second: 0, of: twoDaysAgoDay) ?? twoDaysAgoDay
        // Cluster 3: 周末京都漫步 (6张 -> 杂志画刊, 固定 14:30 白昼)
        let weekendBase = cal.date(bySettingHour: 14, minute: 30, second: 0, of: fourDaysAgoDay) ?? fourDaysAgoDay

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

// MARK: - Unified 35mm Film Strip & Darkroom Film-Tongue Components

/// Physical 35mm sprocket perforation track shared by Film Tongue Entry, Scanning Strip, and Roll Cards.
struct Folio35mmSprocketTrack: View {
    let color: Color
    var holeCount: Int = 11

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<holeCount, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(color)
                    .frame(width: 8, height: 3.5)
                if idx < holeCount - 1 {
                    Spacer(minLength: 4)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Reusable 35mm film-tongue preview bar (used inside the Darkroom Envelope explainer and Gallery Wall entry).
struct Folio35mmPreviewFilmStrip: View {
    let palette: DarkroomPalette
    let leftCode: String
    let rightCode: String
    var sampleTokens: [String] = [
        "asset://kyoto_citywalk_01/kyoto_alley_hero",
        "asset://kyoto_citywalk_01/riverside_portrait",
        "asset://kyoto_citywalk_01/lantern_rain_night",
        "asset://kyoto_citywalk_01/cafe_travertine_sun",
    ]
    var latentOnly: Bool = false

    private var latentPalette: [Color] {
        [palette.filmLatentA, palette.filmLatentB, palette.filmLatentC, palette.filmLatentD]
    }

    var body: some View {
        VStack(spacing: 5) {
            Folio35mmSprocketTrack(color: palette.filmSprocket, holeCount: 12)

            HStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { idx in
                    ZStack(alignment: .bottomLeading) {
                        if !latentOnly,
                           idx < sampleTokens.count,
                           let cg = LocalAssetStore.shared.loadDownsampledCGImage(for: sampleTokens[idx], tier: .analysis)
                        {
                            FolioBalancedCropThumbnail(cgImage: cg)
                        } else {
                            LinearGradient(
                                colors: [
                                    latentPalette[idx % latentPalette.count],
                                    palette.filmStockBase,
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .aspectRatio(4.0 / 3.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
                    )
                }
            }

            HStack {
                Text(leftCode)
                    .font(FolioType.monoSemibold)
                    .tracking(0.8)
                    .foregroundStyle(palette.studioCopperInk)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(rightCode)
                    .font(FolioType.mono)
                    .tracking(0.8)
                    .foregroundStyle(palette.studioCopperInk.opacity(0.82))
                    .lineLimit(1)
            }

            Folio35mmSprocketTrack(color: palette.filmSprocket, holeCount: 12)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(palette.filmStockBase)
        .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate + 2, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FolioRadius.plate + 2, style: .continuous)
                .stroke(palette.filmStockBorder, lineWidth: 0.75)
        )
    }
}

/// Portrait-safe balanced framing for 35mm roll thumbnails (anchors portraits around upper-third golden zone instead of `.top`, eliminating chin clipping!).
struct FolioBalancedCropThumbnail: View {
    let cgImage: CGImage

    var body: some View {
        let isPortrait = cgImage.height > cgImage.width
        GeometryReader { geo in
            Image(uiImage: UIImage(cgImage: cgImage))
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: geo.size.width, height: geo.size.height, alignment: isPortrait ? Alignment(horizontal: .center, vertical: .center) : .center)
                .offset(y: isPortrait ? geo.size.height * 0.08 : 0)
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
        }
    }
}

/// Exposed 35mm film-tongue entry shown on Gallery Wall & Projects sheet when library access is `.notDetermined`.
struct Folio35mmFilmTongueEntryView: View {
    let palette: DarkroomPalette
    let headline: String
    let edgeLeftCode: String
    let edgeRightCode: String
    let onTap: () -> Void

    init(
        palette: DarkroomPalette,
        headline: String = fzL("rec.card.enable_headline"),
        edgeLeftCode: String = fzL("rec.card.edge_left"),
        edgeRightCode: String = fzL("rec.card.edge_right"),
        onTap: @escaping () -> Void
    ) {
        self.palette = palette
        self.headline = headline
        self.edgeLeftCode = edgeLeftCode
        self.edgeRightCode = edgeRightCode
        self.onTap = onTap
    }

    var body: some View {
        Button {
            onTap()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Folio35mmSprocketTrack(color: palette.filmSprocket, holeCount: 13)

                HStack(spacing: 10) {
                    // Latent 35mm frames peeking out on the left
                    HStack(spacing: 3) {
                        ForEach(0..<3, id: \.self) { idx in
                            let tone: Color = [palette.filmLatentA, palette.filmLatentB, palette.filmLatentC][idx]
                            ZStack(alignment: .bottomLeading) {
                                LinearGradient(
                                    colors: [tone, palette.filmStockBase],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                Text(String(format: "%02dA", idx + 1))
                                    .font(FolioType.mono)
                                    .foregroundStyle(palette.studioCopperInk.opacity(0.70))
                                    .padding(.leading, 3)
                                    .padding(.bottom, 2)
                            }
                            .frame(width: 34, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                                    .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
                            )
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(edgeLeftCode)
                            .font(FolioType.monoSemibold)
                            .tracking(0.8)
                            .foregroundStyle(palette.studioCopperInk)
                            .lineLimit(1)
                        Text(headline)
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.studioPrimaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.88)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.studioCopperInk)
                }

                Folio35mmSprocketTrack(color: palette.filmSprocket, holeCount: 13)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.filmStockBase)
            .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate + 2, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FolioRadius.plate + 2, style: .continuous)
                    .stroke(palette.filmStockBorder, lineWidth: 0.75)
            )
            .folioPrintShadow(isDark: palette.isDark)
        }
        .buttonStyle(FolioPhotoPressStyle())
    }
}

/// 35mm empty film-strip progressive frame-by-frame developing animation replacing system spinner while scanning.
struct Folio35mmScanningStripView: View {
    let palette: DarkroomPalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var litFrameIndex: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Folio35mmSprocketTrack(color: palette.filmSprocket, holeCount: 12)

            HStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { idx in
                    let isRevealed = reduceMotion ? true : (idx <= litFrameIndex)
                    let baseColor = [palette.filmLatentA, palette.filmLatentB, palette.filmLatentC, palette.filmLatentD][idx]
                    RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                        .fill(baseColor.opacity(isRevealed ? 0.85 : 0.22))
                        .saturation(isRevealed ? 1.0 : 0.1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .overlay(
                            RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                                .stroke(Color.white.opacity(isRevealed ? 0.16 : 0.06), lineWidth: 0.5)
                        )
                }
            }
            .animation(reduceMotion ? .none : .easeOut(duration: 0.35), value: litFrameIndex)

            HStack {
                Text(fzL("rec.card.scanning"))
                    .font(FolioType.monoSemibold)
                    .tracking(0.6)
                    .foregroundStyle(palette.studioCopperInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
                FolioDarkroomDevelopingIndicator(color: palette.studioCopperInk, style: .compact)
            }

            Folio35mmSprocketTrack(color: palette.filmSprocket, holeCount: 12)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(palette.filmStockBase)
        .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate + 2, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FolioRadius.plate + 2, style: .continuous)
                .stroke(palette.filmStockBorder, lineWidth: 0.75)
        )
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 340_000_000)
                guard !Task.isCancelled else { break }
                litFrameIndex = (litFrameIndex + 1) % 4
            }
        }
    }
}

/// Unified physical 35mm negative strip card used identically on Gallery Wall & Projects sheet.
/// Displays 4–6 real photos with sprockets & copper edge code (`ROLL 01 · 12.28 · 06 EXP`), zero white flash in Dark Mode, zero social badges.
struct Folio35mmRollCardView: View {
    let card: RecommendedAlbumCard
    let rollNumber: Int
    let thumbnails: [CGImage]
    let palette: DarkroomPalette
    let stripWidth: CGFloat
    let onTap: () -> Void
    let onDismissCard: () -> Void

    private var frameCount: Int {
        max(4, min(6, max(thumbnails.count, min(card.totalClusterPhotoCount, 6))))
    }

    var body: some View {
        let edgeCode = card.filmStripEdgeCode(rollNumber: rollNumber)
        let frameHeight: CGFloat = stripWidth >= 290 ? 64 : 56

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(card.title)
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(palette.studioPrimaryInk)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text(card.compactFilmCanisterMeta())
                    .font(FolioType.mono)
                    .monospacedDigit()
                    .foregroundStyle(palette.studioSecondaryInk)
                    .lineLimit(1)

                Menu {
                    Button(role: .destructive) {
                        onDismissCard()
                    } label: {
                        Label(fzL("rec.card.dismiss"), systemImage: "eye.slash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.studioSecondaryInk)
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(fzL("common.more_actions"))
            }

            Folio35mmSprocketTrack(color: palette.filmSprocket, holeCount: stripWidth >= 290 ? 12 : 10)

            // 4–6 real frames laid horizontally inside physical 35mm film gates
            HStack(spacing: 4) {
                ForEach(0..<frameCount, id: \.self) { idx in
                    Group {
                        if idx < thumbnails.count {
                            FolioBalancedCropThumbnail(cgImage: thumbnails[idx])
                        } else {
                            let tone = [palette.filmLatentA, palette.filmLatentB, palette.filmLatentC, palette.filmLatentD][idx % 4]
                            Rectangle()
                                .fill(tone.opacity(0.45))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: frameHeight)
                    .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
                    )
                }
            }

            HStack(spacing: 6) {
                Text(edgeCode)
                    .font(FolioType.monoSemibold)
                    .tracking(0.6)
                    .monospacedDigit()
                    .foregroundStyle(palette.studioCopperInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)

                Spacer(minLength: 4)

                Text(fzL("rec.card.open"))
                    .font(FolioType.mono)
                    .foregroundStyle(palette.studioCopperInk.opacity(0.86))
                    .lineLimit(1)
            }

            Folio35mmSprocketTrack(color: palette.filmSprocket, holeCount: stripWidth >= 290 ? 12 : 10)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(width: stripWidth, alignment: .leading)
        .background(palette.filmStockBase)
        .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate + 2, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FolioRadius.plate + 2, style: .continuous)
                .stroke(palette.filmStockBorder, lineWidth: 0.75)
        )
        .folioPrintShadow(isDark: palette.isDark)
        .contentShape(Rectangle())
        .onTapGesture {
            FolioHaptics.trigger(.detent)
            onTap()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(fzL("rec.card.a11y", card.title, edgeCode))
        .accessibilityHint(fzL("rec.card.hint"))
    }
}

// MARK: - Gentle Opt-In Entry Wrapper (Delegates Directly to 35mm Film Tongue)

struct RecommendationOptInBannerCard: View {
    let palette: DarkroomPalette
    let title: String
    let subtitle: String
    let buttonTitle: String
    let hairline: CGFloat
    let onTapAction: () -> Void

    var body: some View {
        Folio35mmFilmTongueEntryView(
            palette: palette,
            headline: fzL("rec.card.enable_headline"),
            onTap: onTapAction
        )
    }
}

// MARK: - Darkroom Film Envelope Pre-Permission Sheet (Adaptive Content Height, Zero Clipping, Zero Preachy White Cards)

struct RecommendationConsentExplainerSheet: View {
    let palette: DarkroomPalette
    let hairline: CGFloat
    let onConfirmAuthorize: () -> Void
    let onChooseManuallyInstead: () -> Void
    var onMeasuredHeight: ((CGFloat) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [palette.envelopeInnerSurface, palette.envelopeSurface],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            FolioPaperGrainOverlay(palette: palette)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    // Eyebrow kicker + quiet frameless close button
                    HStack(alignment: .center, spacing: 8) {
                        Text(fzL("rec.sheet.kicker"))
                            .font(FolioType.monoSemibold)
                            .tracking(1.0)
                            .foregroundStyle(palette.copperAccent)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(palette.secondaryText)
                                .frame(width: 36, height: 36, alignment: .trailing)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(fzL("common.close"))
                        .accessibilityIdentifier("folio_sheet_close_button")
                    }

                    // Songti editorial headline + concise 1-line lead
                    VStack(alignment: .leading, spacing: 6) {
                        Text(fzL("rec.sheet.headline"))
                            .font(FolioType.editorialTitle)
                            .foregroundStyle(palette.primaryText)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(fzL("rec.sheet.sub"))
                            .font(FolioType.label)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.90)
                    }

                    // Tangible 35mm preview strip with sprockets & copper edge code (matches 4 displayed frames)
                    Folio35mmPreviewFilmStrip(
                        palette: palette,
                        leftCode: "ROLL 01 · 12.28",
                        rightCode: "04 EXP"
                    )

                    // Processing-slip monospaced checklist (3 crisp lines, high breathing room)
                    VStack(spacing: 10) {
                        Rectangle()
                            .fill(palette.copperStroke.opacity(0.55))
                            .frame(height: hairline)

                        slipCheckRow(left: fzL("rec.sheet.row1_l"), right: fzL("rec.sheet.row1_r"))
                        slipCheckRow(left: fzL("rec.sheet.row2_l"), right: fzL("rec.sheet.row2_r"))
                        slipCheckRow(left: fzL("rec.sheet.row3_l"), right: fzL("rec.sheet.row3_r"))

                        Rectangle()
                            .fill(palette.copperStroke.opacity(0.55))
                            .frame(height: hairline)
                    }
                    .padding(.vertical, 4)

                    // Full-width shutter CTA + minimal secondary text link
                    VStack(spacing: 6) {
                        Button {
                            dismiss()
                            onConfirmAuthorize()
                        } label: {
                            Text(fzL("rec.sheet.enable_cta"))
                                .font(FolioType.bodySemibold)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(palette.primaryButtonBg)
                                .foregroundStyle(palette.primaryButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("rec_explainer_primary_cta")

                        Button {
                            dismiss()
                            onChooseManuallyInstead()
                        } label: {
                            Text(fzL("rec.sheet.manual_cta"))
                                .font(FolioType.label)
                                .foregroundStyle(palette.secondaryText)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("rec_explainer_manual_fallback")
                    }
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.top, 20)
                .padding(.bottom, 22)
                .folioMeasureSheetHeight { height in
                    onMeasuredHeight?(height)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .accessibilityIdentifier("rec_explainer_envelope_sheet")
    }

    private func slipCheckRow(left: String, right: String) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("☑")
                    .font(FolioType.labelMono)
                    .foregroundStyle(palette.copperAccent)
                Text(left)
                    .font(FolioType.labelMono)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(right)
                .font(FolioType.mono)
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Unified 35mm Recommended Film Rolls Strip (Shared by Gallery Wall & Projects Sheet)

struct RecommendedAlbumCarouselSection: View {
    @ObservedObject var controller: PhotoLibraryRecommendationController
    let palette: DarkroomPalette
    let containerWidth: CGFloat
    let horizontalMargin: CGFloat
    let hairline: CGFloat
    let compact: Bool
    let onSelectCard: (RecommendedAlbumCard) -> Void
    let onManualPickFallback: () -> Void

    private func thumbnails(for card: RecommendedAlbumCard) -> [CGImage] {
        var result: [CGImage] = []
        var seen = Set<String>()
        let orderedIds = [card.coverLocalIdentifier] + card.previewLocalIdentifiers + card.assetLocalIdentifiers
        for id in orderedIds where seen.insert(id).inserted {
            if let cg = controller.cachedThumbnail(for: id) {
                result.append(cg)
                if result.count >= 6 { break }
            }
        }
        return result
    }

    var body: some View {
        let stripWidth: CGFloat = compact
            ? min(max(264, containerWidth * 0.78), 312)
            : min(max(288, containerWidth * 0.80), 336)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(
                    controller.accessStatus == .limited
                        ? fzL("rec.strip.limited_count", controller.cards.count)
                        : (controller.cards.isEmpty ? fzL("rec.strip.recent_empty") : fzL("rec.strip.recent_count", controller.cards.count))
                )
                .font(FolioType.monoSemibold)
                .tracking(0.8)
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)

                Rectangle()
                    .fill(palette.border.opacity(0.6))
                    .frame(height: hairline)

                if controller.accessStatus == .limited {
                    Button {
                        controller.presentLimitedLibraryPicker()
                    } label: {
                        Text(fzL("gallery.roll.manage_short"))
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(palette.copperAccent)
                            .frame(minHeight: 30)
                    }
                    .buttonStyle(.plain)
                } else if controller.isScanning {
                    FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .compact)
                } else {
                    Button {
                        controller.refreshRecommendations()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(fzL("rec.strip.refresh_a11y"))
                }
            }
            .padding(.horizontal, horizontalMargin)

            if controller.isMaskedInBackground {
                HStack(spacing: 10) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                    Text(fzL("rec.strip.masked"))
                        .font(FolioType.label)
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous).stroke(palette.border, lineWidth: hairline))
                .padding(.horizontal, horizontalMargin)
            } else if controller.isScanning && controller.cards.isEmpty {
                Folio35mmScanningStripView(palette: palette)
                    .padding(.horizontal, horizontalMargin)
            } else if controller.cards.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(controller.emptyStateMessage ?? fzL("rec.strip.empty"))
                        .font(FolioType.label)
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 12) {
                        Button {
                            onManualPickFallback()
                        } label: {
                            Text(fzL("rec.strip.pick_manual"))
                                .font(FolioType.labelSemibold)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 34)
                                .background(palette.primaryButtonBg)
                                .foregroundStyle(palette.primaryButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        if controller.accessStatus == .limited {
                            Button {
                                controller.presentLimitedLibraryPicker()
                            } label: {
                                Text(fzL("gallery.empty.manage_visible"))
                                    .font(FolioType.labelSemibold)
                                    .foregroundStyle(palette.copperAccent)
                                    .frame(minHeight: 34)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous).stroke(palette.border, lineWidth: hairline))
                .padding(.horizontal, horizontalMargin)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(controller.cards.enumerated()), id: \.element.id) { idx, card in
                            Folio35mmRollCardView(
                                card: card,
                                rollNumber: idx + 1,
                                thumbnails: thumbnails(for: card),
                                palette: palette,
                                stripWidth: stripWidth,
                                onTap: { onSelectCard(card) },
                                onDismissCard: { controller.dismissRecommendationCard(card) }
                            )
                        }
                    }
                    .padding(.horizontal, horizontalMargin)
                    .padding(.vertical, 4)
                }
                .folioHorizontalEdgeFade(trailing: horizontalMargin == 0 ? 18 : 12)
            }
        }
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
                title: createNewProject ? fzL("rec.picker.title_new") : fzL("rec.picker.title_add"),
                subtitle: fzL("rec.picker.sub"),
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
                matching: .images,
                preferredItemEncoding: .current,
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
                    Text(selection.isEmpty ? fzL("rec.picker.prompt_range") : fzL("rec.picker.selected_count", selection.count))
                        .font(FolioType.bodySemibold)
                        .foregroundStyle(palette.primaryText)
                    Text(fzL("rec.picker.privacy_note"))
                        .font(FolioType.micro)
                        .foregroundStyle(palette.secondaryText)
                }
                Spacer()
                Button {
                    guard !selection.isEmpty else { return }
                    let chosen = selection
                    dismiss()
                    onConfirmItems(chosen)
                } label: {
                    Text(selection.isEmpty ? fzL("rec.picker.select_first") : fzL("rec.picker.create_count", selection.count))
                        .font(FolioType.bodySemibold)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 46)
                        .background(selection.isEmpty ? palette.ghostButtonBg : palette.primaryButtonBg)
                        .foregroundStyle(selection.isEmpty ? palette.secondaryText : palette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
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
            fzL("rec.picker.discard_title", selection.count),
            isPresented: $showDiscardSelectionConfirm,
            titleVisibility: .visible
        ) {
            Button(fzL("rec.picker.discard_confirm"), role: .destructive) {
                selection = []
                dismiss()
            }
            Button(fzL("rec.picker.discard_keep"), role: .cancel) {}
        }
    }
}

// MARK: - Stage 3 Non-Blocking Import Micro-Tray & Docked iCloud Choice Tray (Eliminates 46% Black Modal Blocker!)

struct RecommendationImportProgressOverlay: View {
    let progress: RecommendationImportProgress
    let onChooseDownloadCloud: () -> Void
    let onChooseLocalOnly: () -> Void
    let onCancel: () -> Void

    var body: some View {
        let studio = DarkroomPalette(isDark: true)
        if progress.isAwaitingCloudChoice {
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.28)
                    .ignoresSafeArea()
                    .onTapGesture { onCancel() }

                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Text(fzL("rec.icloud.kicker"))
                            .font(FolioType.monoSemibold)
                            .tracking(1.1)
                            .foregroundStyle(studio.studioCopperInk)
                        Spacer()
                        Button(fzL("common.cancel")) { onCancel() }
                            .font(FolioType.label)
                            .foregroundStyle(studio.studioSecondaryInk)
                    }

                    Text(progress.cardTitle)
                        .font(FolioType.editorialTitle)
                        .foregroundStyle(studio.studioPrimaryInk)

                    Text(progress.message)
                        .font(FolioType.label)
                        .foregroundStyle(studio.studioBodyInk)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(spacing: 8) {
                        if progress.localReadyCount > 0 {
                            Button {
                                onChooseLocalOnly()
                            } label: {
                                Text(fzL("rec.icloud.use_local", progress.localReadyCount))
                                    .font(FolioType.bodySemibold)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(studio.studioButtonBg)
                                    .foregroundStyle(studio.studioButtonFg)
                                    .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            onChooseDownloadCloud()
                        } label: {
                            Text(fzL("rec.icloud.download_rest", progress.pendingCloudCount))
                                .font(FolioType.labelSemibold)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Color.white.opacity(0.10))
                                .foregroundStyle(studio.studioCopperInk)
                                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                                        .stroke(studio.studioCopperInk.opacity(0.45), lineWidth: 0.75)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.top, 18)
                .padding(.bottom, 22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(studio.studioOverlaySurface)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: FolioRadius.sheet,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: FolioRadius.sheet,
                        style: .continuous
                    )
                )
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Color.white.opacity(0.14))
                        .frame(height: 0.5)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        } else {
            // Subtle bottom developing micro-rail instead of blocking 46% black modal!
            VStack {
                Spacer()
                HStack(spacing: 10) {
                    FolioDarkroomDevelopingIndicator(color: studio.studioCopperInk, style: .compact)
                    Text("\(progress.cardTitle) · \(progress.message)")
                        .font(FolioType.mono)
                        .monospacedDigit()
                        .foregroundStyle(studio.studioPrimaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Button(fzL("common.cancel")) {
                        onCancel()
                    }
                    .font(FolioType.label)
                    .foregroundStyle(studio.studioCopperInk)
                    .frame(minHeight: 32)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(studio.studioOverlaySurface.opacity(0.95))
                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 0.5)
                )
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.bottom, 28)
            }
            .transition(.opacity)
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
        switch controller.accessStatus {
        case .notDetermined:
            return fzL("rec.status.not_determined")
        case .denied:
            return fzL("rec.status.denied")
        case .restricted:
            return fzL("rec.status.restricted")
        case .limited:
            return controller.isFeatureEnabled ? fzL("rec.status.limited") : fzL("rec.status.limited_paused")
        case .authorized:
            return controller.isFeatureEnabled ? fzL("rec.status.authorized") : fzL("rec.status.paused")
        }
    }

    private var statusDetailText: String {
        switch controller.accessStatus {
        case .notDetermined:
            return fzL("rec.settings.desc.not_determined")
        case .limited:
            return controller.isFeatureEnabled
                ? fzL("rec.settings.desc.limited_on")
                : fzL("rec.settings.desc.limited_off")
        case .authorized:
            return controller.isFeatureEnabled
                ? fzL("rec.settings.desc.auth_on")
                : fzL("rec.settings.desc.auth_off")
        case .denied:
            return fzL("rec.settings.desc.denied")
        case .restricted:
            return fzL("rec.settings.desc.restricted")
        }
    }

    var body: some View {
        let isActive = controller.isFeatureEnabled && controller.accessStatus.canReadLibrary

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "film.stack")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(palette.copperAccent)
                Text(fzL("rec.settings.title"))
                    .font(FolioType.bodySemibold)
                    .foregroundStyle(palette.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text(statusBadgeText)
                    .font(FolioType.monoSemibold)
                    .foregroundStyle(isActive ? palette.emeraldText : palette.secondaryText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(isActive ? palette.emeraldFill : palette.ghostButtonBg)
                    .clipShape(Capsule())
            }

            Text(statusDetailText)
                .font(FolioType.label)
                .foregroundStyle(palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            if let actionBanner {
                Text(actionBanner)
                    .font(FolioType.micro)
                    .foregroundStyle(palette.emeraldText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.emeraldFill)
                    .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
            }

            // Compact action controls tailored to exact authorization & toggle state
            if controller.accessStatus == .notDetermined {
                Button {
                    onRequestEnableRecommendation()
                } label: {
                    Text(fzL("rec.sheet.enable_cta"))
                        .font(FolioType.labelSemibold)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(palette.primaryButtonBg)
                        .foregroundStyle(palette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                }
                .buttonStyle(.plain)
            } else if controller.accessStatus == .denied {
                Button {
                    onOpenSettings()
                } label: {
                    Text(fzL("common.open_system_settings"))
                        .font(FolioType.labelSemibold)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(palette.ghostButtonBg)
                        .foregroundStyle(palette.primaryText)
                        .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                }
                .buttonStyle(.plain)
            } else if controller.accessStatus.canReadLibrary {
                HStack(spacing: 8) {
                    if controller.accessStatus == .limited {
                        Button {
                            controller.presentLimitedLibraryPicker()
                        } label: {
                            Text(fzL("gallery.menu.manage_visible"))
                                .font(FolioType.labelSemibold)
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(palette.ghostButtonBg)
                                .foregroundStyle(palette.primaryText)
                                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    if controller.isFeatureEnabled {
                        Button {
                            controller.stopRecommendationsAndClearCache()
                            actionBanner = fzL("rec.settings.paused_banner")
                        } label: {
                            Text(controller.accessStatus == .limited ? fzL("rec.settings.pause_short") : fzL("rec.settings.pause_full"))
                                .font(FolioType.labelSemibold)
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(palette.dangerBg)
                                .foregroundStyle(palette.dangerText)
                                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                                        .stroke(palette.dangerStroke, lineWidth: hairline)
                                )
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            actionBanner = nil
                            controller.enableRecommendationsIfAuthorized()
                        } label: {
                            Text(fzL("rec.settings.resume"))
                                .font(FolioType.labelSemibold)
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(palette.primaryButtonBg)
                                .foregroundStyle(palette.primaryButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(16)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.border, lineWidth: hairline)
        )
        .accessibilityIdentifier("privacy_photo_scan_card")
    }
}
#endif
