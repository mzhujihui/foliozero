import SwiftUI

#if canImport(UIKit)
import UIKit

/// Dynamic A2UI v1.0 Editorial Canvas renderer strictly honoring the 7 whitelisted components.
public struct EditorialCanvasView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let metrics: FolioMetrics
    public let viewportHeight: CGFloat
    public let isComparingOriginal: Bool
    public let disableParallax: Bool
    public let onOpenDarkroom: (String) -> Void
    public let onOpenCullBasket: () -> Void
    public let onScrollToToken: (String) -> Void

    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedSwatchIndex: Int?
    @State private var selectedSwatchHex: String?
    @State private var showAllFramesSheet: Bool = false

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        metrics: FolioMetrics,
        viewportHeight: CGFloat,
        isComparingOriginal: Bool = false,
        disableParallax: Bool = false,
        onOpenDarkroom: @escaping (String) -> Void,
        onOpenCullBasket: @escaping () -> Void = {},
        onScrollToToken: @escaping (String) -> Void = { _ in }
    ) {
        self.store = store
        self.palette = palette
        self.metrics = metrics
        self.viewportHeight = viewportHeight
        self.isComparingOriginal = isComparingOriginal
        self.disableParallax = disableParallax
        self.onOpenDarkroom = onOpenDarkroom
        self.onOpenCullBasket = onOpenCullBasket
        self.onScrollToToken = onScrollToToken
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var matchedTokensForSelectedSwatch: Set<String> {
        guard let hex = selectedSwatchHex?.uppercased() else { return [] }
        let matched = store.snapshot.eligibleFrames.filter { frame in
            frame.dominantPalette.contains { $0.uppercased() == hex }
        }
        return Set(matched.map(\.assetToken))
    }

    public var body: some View {
        let clampedScale = max(1.0, min(1.6, store.snapshot.whitespaceScale))
        let sectionGap = CGFloat(20.0 * clampedScale)

        VStack(alignment: .leading, spacing: sectionGap) {
            if let alert = store.fallbackAlert {
                FallbackErrorCardView(alert: alert, palette: palette) {
                    store.dismissFallbackAlert()
                }
                .padding(.horizontal, metrics.horizontalMargin)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if let root = store.snapshot.components[store.snapshot.rootComponentId],
               !store.snapshot.eligibleFrames.isEmpty
            {
                renderNode(root, sectionGap: sectionGap)
            } else {
                emptyFolioPlaceholder
                    .padding(.horizontal, metrics.horizontalMargin)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(
            reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.34, dampingFraction: 0.86),
            value: store.snapshot.narrativeStyle
        )
        .animation(
            reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.32, dampingFraction: 0.84),
            value: store.fallbackAlert?.id
        )
        .sheet(isPresented: $showAllFramesSheet) {
            AllFramesPickerSheet(
                store: store,
                palette: palette,
                onSelect: { token in
                    showAllFramesSheet = false
                    onOpenDarkroom(token)
                }
            )
            .folioSheetChrome(palette: palette, detents: [.medium, .large])
        }
    }

    private func renderNode(_ node: A2UIComponentNode, sectionGap: CGFloat) -> AnyView {
        guard let name = node.componentName else {
            return AnyView(EmptyView())
        }

        // Runtime host-level double safety net: never render Host Chrome or unknown nodes from A2UI tree
        guard CatalogRegistry.isAllowedEditorialComponent(name) else {
            return AnyView(
                FallbackErrorCardView(
                    alert: FallbackErrorAlert(
                        code: CatalogRegistry.isHostChrome(name)
                            ? "HOST_CHROME_FORBIDDEN_IN_CATALOG:\(name)"
                            : "UNKNOWN_A2UI_COMPONENT:\(name)",
                        title: fzL("canvas.blocked.title"),
                        detail: fzL("canvas.blocked.unknown_component", name)
                    ),
                    palette: palette,
                    onDismiss: {}
                )
                .padding(.horizontal, metrics.horizontalMargin)
            )
        }

        let children = node.childIds.compactMap { store.snapshot.components[$0] }
        let content: AnyView
        switch name {
        case "HeroSpread":
            content = AnyView(heroSpreadView(props: node.props).id(node.id))
        case "PaletteStrip":
            content = AnyView(paletteStripView(props: node.props).id(node.id))
        case "SplitSpread":
            content = AnyView(splitSpreadView(props: node.props).id(node.id))
        case "EditorialNote":
            content = AnyView(editorialNoteView(props: node.props).id(node.id))
        case "SectionDivider":
            content = AnyView(sectionDividerView(props: node.props).id(node.id))
        case "FilmStrip":
            content = AnyView(filmStripView(props: node.props).id(node.id))
        case "GradeStrategyCard":
            content = AnyView(gradeStrategyCardView(props: node.props).id(node.id))
        default:
            content = AnyView(EmptyView())
        }

        if children.isEmpty {
            return content
        }

        return AnyView(
            VStack(alignment: .leading, spacing: sectionGap) {
                content
                ForEach(children) { child in
                    renderNode(child, sectionGap: sectionGap)
                }
            }
        )
    }

    // MARK: - 1. HeroSpread (CoverPlate + IssueLine + TitleBlock, Zero Vignette Clutter)

    private func heroSpreadView(props: [String: JSONValue]) -> some View {
        let token = props["assetToken"]?.stringValue ?? store.snapshot.coverAssetToken ?? ""
        let title = props["title"]?.stringValue ?? store.snapshot.title
        let rawSubtitle = props["subtitle"]?.stringValue
        let creativeSubtitle = filterCreativeSubtitle(rawSubtitle)
        let frame = frameForToken(token)
        let isLocked = frame?.locked ?? store.snapshot.isCoverLocked
        let isMinimal = store.snapshot.narrativeStyle == .minimalWhitespace
        let isArch = store.snapshot.narrativeStyle == .architecturalZine
        let isContact = store.snapshot.narrativeStyle == .cinematicContact
        let isMono = store.isMonochrome(assetToken: token)

        let extraInset: CGFloat = isMinimal ? 16 : 0
        let plateWidth = max(240, metrics.contentWidth - extraInset * 2)
        let heroHeight = computeHeroHeight(
            token: token,
            plateWidth: plateWidth,
            style: store.snapshot.narrativeStyle
        )
        let cornerRadius: CGFloat = (isMinimal || isArch) ? 0 : 2
        let isColorMatched = matchedTokensForSelectedSwatch.contains(token)

        let issueText: String = {
            let count = store.snapshot.eligibleFrames.count
            return store.snapshot.isBuiltInDemo ? fzL("canvas.issue.demo_count", count) : fzL("canvas.issue.curated_count", count)
        }()

        let gradeReadout: String? = {
            if isMono { return fzL("preset.mono") }
            if let g = frame?.manualGrade, !g.isNeutral {
                return g.matchedPreset(isMonochrome: false)?.displayName ?? g.humanTempCue
            }
            return nil
        }()

        let activeFilm = store.resolvedEffectiveFilmSetting()

        return VStack(alignment: .leading, spacing: 0) {
            // CoverPlate: clean photo, zero full-bleed dark vignette, only top-right lock toggle
            ZStack(alignment: .topTrailing) {
                Button {
                    onOpenDarkroom(token)
                } label: {
                    GradedPhotoView(
                        assetToken: token,
                        grade: frame?.manualGrade,
                        isMonochrome: isMono,
                        tier: .display,
                        bypassGrade: isComparingOriginal,
                        saliencyBox: frame?.saliencyBox,
                        placeholderHex: frame?.dominantPalette.first,
                        filmLUT: activeFilm.filmLUT,
                        filmIntensityScale: Double(activeFilm.intensityPercent) / 100.0
                    )
                    .frame(width: plateWidth, height: heroHeight + ((reduceMotion || disableParallax) ? 0 : 16))
                    .visualEffect { content, proxy in
                        if reduceMotion || disableParallax {
                            return content.offset(y: 0).scaleEffect(1.0)
                        }
                        let minY = proxy.frame(in: .named("folio_scroll")).minY
                        // Gentle parallax on upward scroll; subtle rubber-band stretch on pull-down
                        let parallax = max(-8.0, min(8.0, -minY * 0.06))
                        let pullScale = minY > 0 ? min(1.035, 1.0 + minY / 900.0) : 1.0
                        return content
                            .offset(y: minY > 0 ? 0 : parallax)
                            .scaleEffect(pullScale, anchor: .top)
                    }
                    .frame(width: plateWidth, height: heroHeight)
                    .clipped()
                }
                .buttonStyle(FolioPhotoPressStyle())
                .contentShape(Rectangle())
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .accessibilityLabel(photoAccessibilityLabel(frame: frame, index: 1, isCover: true))

                // Top-right pin control as sibling inside ZStack (44x44 hit target)
                Button {
                    FolioHaptics.trigger(.detent)
                    store.toggleCoverLock()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isLocked ? "pin.fill" : "pin")
                            .font(.system(size: 11, weight: .semibold))
                        Text(isLocked ? fzL("canvas.pin.pinned") : fzL("canvas.pin.cover"))
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.58))
                    .foregroundStyle(palette.studioPrimaryInk)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule().stroke(
                            isLocked ? palette.studioCopperInk.opacity(0.75) : Color.white.opacity(0.24),
                            lineWidth: 0.8
                        )
                    )
                    .frame(minWidth: 44, minHeight: 44, alignment: .topTrailing)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 12)
                .padding(.trailing, 12)
                .accessibilityIdentifier("hero_lock_toggle")
                .accessibilityLabel(isLocked ? fzL("canvas.pin.cover_pinned_a11y") : fzL("canvas.pin.cover"))
                .accessibilityHint(fzL("canvas.pin.cover_hint"))
            }
            .frame(width: plateWidth, height: heroHeight)
            .overlay(alignment: .bottom) {
                if isColorMatched, let hex = selectedSwatchHex {
                    Rectangle()
                        .fill(Color(hex: hex))
                        .frame(height: 2.5)
                        .transition(.opacity)
                }
            }
            .overlay {
                if isArch {
                    Rectangle()
                        .stroke(palette.border, lineWidth: hairline)
                        .allowsHitTesting(false)
                }
            }
            .id(token)

            // IssueLine + explicit Darkroom grading CTA on the same 44pt baseline row
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 8) {
                    Text(issueText)
                        .font(FolioFonts.issueMono())
                        .tracking(1.25)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    gradeEntryButton(token: token, gradeReadout: gradeReadout)
                }
                .frame(minHeight: 44)

                VStack(alignment: .leading, spacing: 4) {
                    Text(issueText)
                        .font(FolioFonts.issueMono())
                        .tracking(1.25)
                        .foregroundStyle(palette.secondaryText)
                    gradeEntryButton(token: token, gradeReadout: gradeReadout)
                }
                .padding(.vertical, 6)
            }
            .padding(.top, 4)

            // TitleBlock printed directly onto warm paper / obsidian canvas
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(FolioFonts.coverTitle(wideScreen: metrics.containerWidth >= 420))
                    .tracking(0.3)
                    .foregroundStyle(palette.primaryText)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)

                if let creativeSubtitle {
                    Text(creativeSubtitle)
                        .font(FolioFonts.captionBody())
                        .foregroundStyle(palette.secondaryText)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, isContact ? 2 : 0)
        }
        .padding(.horizontal, metrics.horizontalMargin + extraInset)
    }

    private func gradeEntryButton(token: String, gradeReadout: String?) -> some View {
        Button {
            onOpenDarkroom(token)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "dial.low")
                    .font(.system(size: 13, weight: .semibold))
                Text(fzL("canvas.grade_btn"))
                    .font(FolioFonts.action())
                if let gradeReadout {
                    Text(gradeReadout)
                        .font(FolioFonts.secondary())
                        .foregroundStyle(palette.copperAccent)
                }
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(palette.primaryText)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(gradeReadout.map { fzL("canvas.grade_current_a11y", $0) } ?? fzL("canvas.grade_btn"))
    }

    private func computeHeroHeight(token: String, plateWidth: CGFloat, style: NarrativeStyle) -> CGFloat {
        let natural = LocalAssetStore.shared.pixelDimensions(for: token)
        let ratio = natural.map { $0.width / max(1, $0.height) } ?? 0.75
        let factor = SaliencyCropGeometry.heroAspectHeightFactor(
            naturalRatio: ratio,
            style: style
        )
        let exactHeight = plateWidth * factor
        let maxPortraitHeight = max(320, viewportHeight * 0.54)
        // Banner/landscape and contact styles keep exact 1:1 ratio with 2048px print export;
        // portrait covers cap softly on very short screens while staying aligned on modern iPhones.
        let bounded = (style == .cinematicContact || ratio >= 0.95)
            ? exactHeight
            : min(exactHeight, maxPortraitHeight)
        return max(180, (bounded / 2.0).rounded() * 2.0)
    }

    // MARK: - 2. PaletteStrip (Full-Measure Interactive 5-Color Ink Ribbon)

    private func paletteStripView(props: [String: JSONValue]) -> some View {
        let rawPalette = resolvePaletteColors(props: props)
        let isPlaceholder = rawPalette.isEmpty
        let colors = isPlaceholder
            ? ["#C8A986", "#8C6A4E", "#546D82", "#2A2622", "#D8CEC0"]
            : Array(rawPalette.prefix(5))
        let showAllHex = props["showHexLabels"]?.boolValue ?? false
        let isMinimal = store.snapshot.narrativeStyle == .minimalWhitespace
        let extraInset: CGFloat = isMinimal ? 16 : 0

        let activeHex = selectedSwatchIndex.flatMap { idx in
            colors.indices.contains(idx) ? colors[idx] : nil
        }
        let matchingFrames: [SemanticFrame] = {
            guard let hex = activeHex?.uppercased(), !isPlaceholder else { return [] }
            return store.snapshot.eligibleFrames.filter { frame in
                frame.dominantPalette.contains { $0.uppercased() == hex }
            }
        }()

        return VStack(alignment: .leading, spacing: 6) {
            // 44pt interactive hit band housing the 16pt flat ink swatch segments
            HStack(spacing: 2) {
                ForEach(Array(colors.enumerated()), id: \.offset) { idx, hex in
                    let isSelected = selectedSwatchIndex == idx
                    Button {
                        withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.26, dampingFraction: 0.82)) {
                            if selectedSwatchIndex == idx {
                                selectedSwatchIndex = nil
                                selectedSwatchHex = nil
                            } else {
                                selectedSwatchIndex = idx
                                selectedSwatchHex = hex
                            }
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Rectangle()
                                .fill(Color(hex: hex))
                                .frame(height: isSelected ? 19 : 16)
                                .overlay {
                                    if isSelected {
                                        Rectangle()
                                            .stroke(palette.canvas, lineWidth: 1.5)
                                            .overlay(
                                                Rectangle().stroke(palette.primaryText, lineWidth: 1.0)
                                            )
                                    }
                                }
                                .offset(y: isSelected ? -1.5 : 0)

                            if isSelected {
                                TrianglePointer()
                                    .fill(palette.primaryText)
                                    .frame(width: 7, height: 4)
                            } else {
                                Color.clear.frame(height: 4)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44, alignment: .bottom)
                        .padding(.bottom, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            UIPasteboard.general.string = hex.uppercased()
                            store.setStatusBanner(fzL("canvas.palette.copied", hex.uppercased()))
                        } label: {
                            Label(fzL("canvas.palette.copy", hex.uppercased()), systemImage: "doc.on.doc")
                        }
                    }
                    .accessibilityLabel(fzL("canvas.palette.swatch_a11y", idx + 1, hex.uppercased()))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            // Readout row directly below ink ribbon
            if let activeHex {
                HStack(spacing: 8) {
                    Text(activeHex.uppercased())
                        .font(FolioFonts.indexMono())
                        .foregroundStyle(palette.primaryText)

                    if isPlaceholder {
                        Text(fzL("canvas.palette.sample_tag"))
                            .font(FolioFonts.secondary())
                            .foregroundStyle(palette.secondaryText)
                    } else if !matchingFrames.isEmpty {
                        Text(fzL("canvas.palette.linked_count", matchingFrames.count))
                            .font(FolioFonts.secondary())
                            .foregroundStyle(palette.secondaryText)
                    } else {
                        Text(fzL("canvas.palette.dominant"))
                            .font(FolioFonts.secondary())
                            .foregroundStyle(palette.secondaryText)
                    }

                    Spacer()

                    if let firstMatch = matchingFrames.first {
                        Button(fzL("common.view")) {
                            onScrollToToken(firstMatch.assetToken)
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.copperAccent)
                        .frame(minWidth: 44, minHeight: 32, alignment: .trailing)
                    }
                }
                .transition(.opacity)
            } else {
                HStack(spacing: 8) {
                    Text(isPlaceholder ? fzL("canvas.palette.sample_title") : fzL("canvas.palette.title"))
                        .font(FolioFonts.secondary())
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                    Text(fzL("canvas.palette.hint"))
                        .font(FolioFonts.secondary())
                        .foregroundStyle(palette.secondaryText)
                }
            }

            if showAllHex {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 6)], alignment: .leading, spacing: 4) {
                    ForEach(Array(colors.enumerated()), id: \.offset) { _, hex in
                        Text(hex.uppercased())
                            .font(FolioFonts.issueMono())
                            .foregroundStyle(palette.secondaryText)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, metrics.horizontalMargin + extraInset)
    }

    private func resolvePaletteColors(props: [String: JSONValue]) -> [String] {
        if let path = props["palettePath"]?.stringValue,
           let arr = store.snapshot.dataModel.value(atPointer: path)?.arrayValue
        {
            let hexes = arr.compactMap(\.stringValue).filter(PrivacyFirewall.isValidHexColor)
            if !hexes.isEmpty { return hexes }
        }
        return store.snapshot.palette.filter(PrivacyFirewall.isValidHexColor)
    }

    // MARK: - 3. SplitSpread (Asymmetric 60/40 Paper Layout, Zero Card Boxes)

    private func splitSpreadView(props: [String: JSONValue]) -> some View {
        let rawItems = props["items"]?.arrayValue ?? []
        let resolvedItems: [(token: String, caption: String?)] = rawItems.compactMap { entry in
            guard let tok = entry["assetToken"]?.stringValue,
                  frameForToken(tok)?.isCulled == false
            else { return nil }
            return (tok, entry["caption"]?.stringValue)
        }

        guard !resolvedItems.isEmpty else {
            return AnyView(EmptyView())
        }

        let isMinimal = store.snapshot.narrativeStyle == .minimalWhitespace
            || props["layout"]?.stringValue == "minimal_framed"
        let isArch = store.snapshot.narrativeStyle == .architecturalZine
        let extraInset: CGFloat = isMinimal ? 16 : 0
        let usableWidth = max(240, metrics.contentWidth - extraInset * 2)
        let forceSingleColumn = usableWidth < 336 || dynamicTypeSize > .xxxLarge
        let spreadCaption = filterSpreadCaption(props["caption"]?.stringValue)
        let cornerRadius: CGFloat = (isMinimal || isArch) ? 0 : 2

        // Group items into pairs so extra valid items are never silently dropped
        var pairs: [[(token: String, caption: String?)]] = []
        var idx = 0
        while idx < resolvedItems.count {
            let end = min(resolvedItems.count, idx + 2)
            pairs.append(Array(resolvedItems[idx..<end]))
            idx = end
        }

        return AnyView(
            VStack(alignment: .leading, spacing: 24) {
                ForEach(Array(pairs.enumerated()), id: \.offset) { pairIdx, pair in
                    if pair.count == 1 || forceSingleColumn {
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(Array(pair.enumerated()), id: \.offset) { itemIdx, item in
                                singleColumnSpreadItem(
                                    token: item.token,
                                    caption: (pairIdx == 0 && itemIdx == pair.count - 1 ? spreadCaption : nil) ?? item.caption,
                                    width: usableWidth,
                                    cornerRadius: cornerRadius,
                                    isArch: isArch
                                )
                            }
                        }
                    } else {
                        let leftItem = pair[0]
                        let rightItem = pair[1]
                        let colGap: CGFloat = 12
                        let leftW = floor((usableWidth - colGap) * 0.60)
                        let rightW = usableWidth - colGap - leftW
                        let leftH = (leftW * (4.0 / 3.0)).rounded()
                        let rightH = (rightW * 0.75).rounded()
                        let rightCaption = (pairIdx == 0 ? spreadCaption : nil) ?? rightItem.caption

                        HStack(alignment: .top, spacing: colGap) {
                            // Left vertical plate
                            VStack(alignment: .leading, spacing: 8) {
                                editorialPhotoButton(
                                    token: leftItem.token,
                                    width: leftW,
                                    height: leftH,
                                    cornerRadius: cornerRadius,
                                    isArch: isArch
                                )
                                if let leftCap = cleanPerItemCaption(leftItem.caption, excluding: rightCaption) {
                                    Text(leftCap)
                                        .font(FolioFonts.secondary())
                                        .foregroundStyle(palette.secondaryText)
                                        .lineSpacing(3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .frame(width: leftW, alignment: .leading)

                            // Right plate + direct-on-paper caption & right frame metadata
                            VStack(alignment: .leading, spacing: 12) {
                                editorialPhotoButton(
                                    token: rightItem.token,
                                    width: rightW,
                                    height: rightH,
                                    cornerRadius: cornerRadius,
                                    isArch: isArch
                                )

                                if let rightCaption, !rightCaption.isEmpty {
                                    Text(rightCaption)
                                        .font(FolioFonts.captionBody())
                                        .foregroundStyle(palette.bodyText)
                                        .lineSpacing(5)
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                if let rightMeta = frameIndexMeta(for: rightItem.token) {
                                    Text(rightMeta)
                                        .font(FolioFonts.indexMono())
                                        .foregroundStyle(palette.secondaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                if isArch {
                                    Rectangle()
                                        .fill(palette.border)
                                        .frame(height: hairline)
                                        .padding(.top, 4)
                                }
                            }
                            .frame(width: rightW, alignment: .leading)
                        }
                    }
                }
            }
            .padding(.horizontal, metrics.horizontalMargin + extraInset)
        )
    }

    private func singleColumnSpreadItem(
        token: String,
        caption: String?,
        width: CGFloat,
        cornerRadius: CGFloat,
        isArch: Bool
    ) -> some View {
        let natural = LocalAssetStore.shared.pixelDimensions(for: token)
        let ratio = natural.map { $0.width / max(1, $0.height) } ?? 1.33
        let height = min(width * 1.15, max(180, width / max(0.75, min(1.8, ratio))))
        return VStack(alignment: .leading, spacing: 12) {
            editorialPhotoButton(
                token: token,
                width: width,
                height: height,
                cornerRadius: cornerRadius,
                isArch: isArch
            )
            if let caption, !caption.isEmpty {
                Text(caption)
                    .font(FolioFonts.captionBody())
                    .foregroundStyle(palette.bodyText)
                    .lineSpacing(5)
            }
            if let meta = frameIndexMeta(for: token) {
                Text(meta)
                    .font(FolioFonts.indexMono())
                    .foregroundStyle(palette.secondaryText)
            }
        }
    }

    private func editorialPhotoButton(
        token: String,
        width: CGFloat,
        height: CGFloat,
        cornerRadius: CGFloat,
        isArch: Bool
    ) -> some View {
        let frame = frameForToken(token)
        let idx = frameNumber(for: token)
        let isMatched = matchedTokensForSelectedSwatch.contains(token)
        let activeFilm = store.resolvedEffectiveFilmSetting()

        return Button {
            onOpenDarkroom(token)
        } label: {
            GradedPhotoView(
                assetToken: token,
                grade: frame?.manualGrade,
                isMonochrome: store.isMonochrome(assetToken: token),
                tier: .display,
                bypassGrade: isComparingOriginal,
                saliencyBox: frame?.saliencyBox,
                placeholderHex: frame?.dominantPalette.first,
                filmLUT: activeFilm.filmLUT,
                filmIntensityScale: Double(activeFilm.intensityPercent) / 100.0
            )
            .frame(width: width, height: height)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(alignment: .bottom) {
                if isMatched, let hex = selectedSwatchHex {
                    Rectangle()
                        .fill(Color(hex: hex))
                        .frame(height: 2.5)
                }
            }
            .overlay {
                if isArch {
                    Rectangle()
                        .stroke(palette.border, lineWidth: hairline)
                }
            }
        }
        .buttonStyle(FolioPhotoPressStyle())
        .contentShape(Rectangle())
        .id(token)
        .accessibilityLabel(photoAccessibilityLabel(frame: frame, index: idx, isCover: false))
    }

    // MARK: - 4. EditorialNote (Printed Directly on Paper, No Card Chrome)

    private func editorialNoteView(props: [String: JSONValue]) -> some View {
        let rawKicker = props["kicker"]?.stringValue
        let kicker: String? = (rawKicker?.uppercased() == "MINIMAL EDIT") ? nil : rawKicker
        let headline = props["headline"]?.stringValue
        let body = props["body"]?.stringValue ?? ""
        let centered = props["align"]?.stringValue == "center"
        let maxTextWidth: CGFloat = centered ? min(metrics.contentWidth, 330) : metrics.contentWidth

        return VStack(alignment: centered ? .center : .leading, spacing: 8) {
            if let kicker, !kicker.isEmpty {
                Text(kicker)
                    .font(FolioFonts.secondary())
                    .foregroundStyle(palette.secondaryText)
            }
            if let headline, !headline.isEmpty {
                Text(headline)
                    .font(FolioFonts.chapterTitle())
                    .foregroundStyle(palette.primaryText)
            }
            Text(body)
                .font(FolioFonts.captionBody())
                .foregroundStyle(palette.bodyText)
                .multilineTextAlignment(centered ? .center : .leading)
                .lineSpacing(6)
        }
        .frame(maxWidth: maxTextWidth, alignment: centered ? .center : .leading)
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        .padding(.vertical, 8)
        .padding(.horizontal, metrics.horizontalMargin)
    }

    // MARK: - 5. SectionDivider (Left Chapter + 1px Rule + Right Reliable Time Range)

    private func sectionDividerView(props: [String: JSONValue]) -> some View {
        let rawLabel = props["label"]?.stringValue ?? fzL("canvas.section.highlights")
        let label: String = {
            if rawLabel.contains("接触印相") { return fzL("canvas.section.details") }
            if rawLabel == "01 / 留白序章" { return store.snapshot.isBuiltInDemo ? fzL("canvas.section.dawn_to_night") : fzL("canvas.section.curated") }
            if rawLabel.uppercased().contains("ACT II") { return fzL("canvas.section.rainy_night") }
            return rawLabel
        }()
        let hasReliableTime = store.snapshot.isBuiltInDemo
            || store.snapshot.eligibleFrames.contains { store.snapshot.frameLocalMetadata[$0.assetToken]?.hasReliableCaptureTime == true }
        let rawTime = props["timeBucket"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let timeBucket: String? = (hasReliableTime && rawTime?.isEmpty == false && rawTime?.lowercased() != "unknown") ? rawTime : nil

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(label)
                    .font(FolioFonts.secondary())
                    .tracking(0.8)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: true, vertical: false)

                Rectangle()
                    .fill(palette.border)
                    .frame(height: hairline)

                if let timeBucket, !timeBucket.isEmpty {
                    Text(timeBucket)
                        .font(FolioFonts.issueMono())
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Text(label)
                        .font(FolioFonts.secondary())
                        .tracking(0.8)
                        .foregroundStyle(palette.secondaryText)
                    Rectangle()
                        .fill(palette.border)
                        .frame(height: hairline)
                }
                if let timeBucket, !timeBucket.isEmpty {
                    Text(timeBucket)
                        .font(FolioFonts.issueMono())
                        .foregroundStyle(palette.secondaryText)
                }
            }
        }
        .padding(.top, 8)
        .padding(.horizontal, metrics.horizontalMargin)
    }

    // MARK: - 6. FilmStrip (Horizontal Curated Sequence)

    private func filmStripView(props: [String: JSONValue]) -> some View {
        let rawTitle = props["title"]?.stringValue ?? fzL("canvas.all_photos.title")
        let title = (rawTitle.contains("接触") || rawTitle.contains("印相") || rawTitle.contains("35mm") || rawTitle == "全部照片") ? fzL("canvas.all_photos.title") : rawTitle
        let maxVisible = max(1, props["maxVisible"]?.intValue ?? 12)
        let allEligible = store.snapshot.eligibleFrames
        let visibleFrames = Array(allEligible.prefix(maxVisible))
        let isContact = store.snapshot.narrativeStyle == .cinematicContact
        let frameW: CGFloat = isContact ? 132 : 100
        let frameH: CGFloat = isContact ? 112 : 124

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(FolioFonts.action())
                    .foregroundStyle(palette.primaryText)
                Spacer()
                if allEligible.count > maxVisible {
                    Button(fzL("canvas.all_photos.view_all", allEligible.count)) {
                        showAllFramesSheet = true
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.copperAccent)
                    .frame(minHeight: 36)
                } else {
                    Text(fzL("canvas.all_photos.count_hint", allEligible.count))
                        .font(FolioFonts.indexMono())
                        .foregroundStyle(palette.secondaryText)
                }
            }
            .padding(.horizontal, metrics.horizontalMargin)

            // Horizontal dark 35mm film rail with single-Canvas sprocket perforations
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(spacing: 0) {
                    FilmSprocketRail(railColor: palette.filmStripRail)
                        .frame(height: 10)

                    LazyHStack(spacing: 6) {
                        ForEach(Array(visibleFrames.enumerated()), id: \.element.assetToken) { idx, frame in
                            let isMono = store.isMonochrome(assetToken: frame.assetToken)
                            let isMatched = matchedTokensForSelectedSwatch.contains(frame.assetToken)
                            let activeFilm = store.resolvedEffectiveFilmSetting()

                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .topTrailing) {
                                    Button {
                                        onOpenDarkroom(frame.assetToken)
                                    } label: {
                                        GradedPhotoView(
                                            assetToken: frame.assetToken,
                                            grade: frame.manualGrade,
                                            isMonochrome: isMono,
                                            tier: .display,
                                            bypassGrade: isComparingOriginal,
                                            saliencyBox: frame.saliencyBox,
                                            placeholderHex: frame.dominantPalette.first,
                                            filmLUT: activeFilm.filmLUT,
                                            filmIntensityScale: Double(activeFilm.intensityPercent) / 100.0
                                        )
                                        .frame(width: frameW, height: frameH)
                                        .clipped()
                                        .overlay(alignment: .bottom) {
                                            if isMatched, let hex = selectedSwatchHex {
                                                Rectangle()
                                                    .fill(Color(hex: hex))
                                                    .frame(height: 2.5)
                                            }
                                        }
                                    }
                                    .buttonStyle(FolioPhotoPressStyle())
                                    .contentShape(Rectangle())
                                    .accessibilityLabel(photoAccessibilityLabel(frame: frame, index: idx + 1, isCover: frame.assetToken == store.snapshot.coverAssetToken))

                                    if frame.locked {
                                        Image(systemName: "lock.fill")
                                            .font(.system(size: 9, weight: .bold))
                                            .padding(4)
                                            .background(Color.black.opacity(0.68))
                                            .foregroundStyle(palette.studioCopperInk)
                                            .clipShape(Circle())
                                            .padding(5)
                                            .allowsHitTesting(false)
                                    }
                                }

                                // Outside-photo frame number, scene & visible more menu (zero raw filename tokens)
                                HStack(spacing: 4) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(String(format: "%02d / %02d", idx + 1, allEligible.count))
                                            .font(FolioType.mono)
                                            .foregroundStyle(palette.studioSoftInk)
                                        Text(frame.sceneCategory.displayName)
                                            .font(FolioType.mono)
                                            .foregroundStyle(palette.studioSecondaryInk)
                                    }
                                    Spacer(minLength: 2)
                                    Menu {
                                        Button {
                                            onOpenDarkroom(frame.assetToken)
                                        } label: {
                                            Label(fzL("canvas.grade_btn"), systemImage: "dial.low")
                                        }
                                        Button {
                                            FolioHaptics.trigger(.detent)
                                            store.setFrameLocked(assetToken: frame.assetToken, locked: !frame.locked)
                                        } label: {
                                            Label(frame.locked ? fzL("canvas.menu.unpin") : fzL("canvas.menu.pin_this"), systemImage: frame.locked ? "pin.slash" : "pin")
                                        }
                                        if frame.locked {
                                            Text(fzL("canvas.menu.pinned_protected"))
                                        } else {
                                            Button(role: .destructive) {
                                                store.cullFrame(assetToken: frame.assetToken, reason: fzL("cull.manual_moved"))
                                            } label: {
                                                Label(fzL("canvas.menu.move_aside"), systemImage: "tray.and.arrow.down")
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "ellipsis")
                                            .font(FolioType.label)
                                            .foregroundStyle(palette.studioSecondaryInk)
                                            .frame(width: 32, height: 32)
                                            .contentShape(Rectangle())
                                    }
                                    .accessibilityLabel(fzL("canvas.menu.photo_more_a11y", idx + 1))
                                }
                                .frame(width: frameW)
                                .padding(.bottom, 4)
                            }
                            .id("strip_\(frame.assetToken)")
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, metrics.horizontalMargin)
                    .padding(.vertical, 6)

                    FilmSprocketRail(railColor: palette.filmStripRail)
                        .frame(height: 10)
                }
                .background(palette.filmStripRail)
            }
            .scrollTargetBehavior(.viewAligned)
        }
    }

    // MARK: - 7. GradeStrategyCard (Unified Color Suggestion)

    private func gradeStrategyCardView(props: [String: JSONValue]) -> some View {
        let rawTitle = props["title"]?.stringValue ?? fzL("canvas.sync.title")
        let title = (rawTitle == "色调对齐建议" || rawTitle == "统一颜色") ? fzL("canvas.sync.title") : rawTitle
        let refToken = store.snapshot.gradeStrategy?.referenceAssetToken
            ?? store.snapshot.coverAssetToken
            ?? store.snapshot.eligibleFrames.first?.assetToken
            ?? ""

        guard let plan = store.snapshot.gradeStrategy else {
            return AnyView(
                VStack(alignment: .leading, spacing: 10) {
                    Rectangle().fill(palette.border).frame(height: hairline)
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title)
                                .font(FolioFonts.action())
                                .foregroundStyle(palette.primaryText)
                            Text(fzL("canvas.sync.empty_prompt"))
                                .font(FolioFonts.secondary())
                                .foregroundStyle(palette.secondaryText)
                        }
                        Spacer()
                        if !refToken.isEmpty {
                            Button(fzL("canvas.grade_btn")) {
                                onOpenDarkroom(refToken)
                            }
                            .font(FolioFonts.action())
                            .foregroundStyle(palette.copperAccent)
                            .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, metrics.horizontalMargin)
            )
        }

        let portraitCount = plan.excluded.filter { $0.reasonCode == .autoExcludedPortrait && !(frameForToken($0.assetToken)?.isCulled ?? true) }.count
        let nightCount = plan.excluded.filter { $0.reasonCode == .autoExcludedNightScene && !(frameForToken($0.assetToken)?.isCulled ?? true) }.count
        let explanationDesc: String = {
            var notes: [String] = []
            if portraitCount > 0 { notes.append(fzL("canvas.sync.protect_portrait")) }
            if nightCount > 0 { notes.append(fzL("canvas.sync.protect_night")) }
            if notes.isEmpty {
                return fzL("canvas.sync.can_sync", plan.targets.count)
            }
            return fzL("canvas.sync.tap_thumb_suffix", notes.joined(separator: FolioL10n.isEnglish ? "; " : "；"))
        }()
        let slots = StrategyPreviewRow.buildSlots(
            frames: store.snapshot.frames,
            plan: plan,
            referenceToken: plan.referenceAssetToken,
            referenceGrade: plan.referenceGrade,
            referenceMonochrome: store.isMonochrome(assetToken: plan.referenceAssetToken),
            monochromeAssets: store.snapshot.monochromeAssets
        )

        return AnyView(
            VStack(alignment: .leading, spacing: 12) {
                Rectangle()
                    .fill(palette.border)
                    .frame(height: hairline)

                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(FolioFonts.action())
                        .foregroundStyle(palette.primaryText)
                    Spacer()
                    Text(fzL("canvas.sync.protect_badge"))
                        .font(FolioFonts.secondary())
                        .foregroundStyle(palette.secondaryText)
                }

                Text(
                    plan.targets.isEmpty
                        ? fzL("canvas.sync.none_eligible")
                        : explanationDesc
                )
                .font(FolioFonts.secondary())
                .foregroundStyle(palette.secondaryText)
                .lineSpacing(3)

                StrategyPreviewRow(slots: slots, palette: palette) { slot in
                    onOpenDarkroom(slot.frame.assetToken)
                }

                HStack(spacing: 10) {
                    Button {
                        _ = store.applyGroupGradeStrategy()
                    } label: {
                        Text(plan.targets.isEmpty ? fzL("canvas.sync.none_btn") : fzL("canvas.sync.apply_btn", plan.targets.count))
                            .font(FolioFonts.action())
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                            .background(plan.targets.isEmpty ? palette.ghostButtonBg : palette.primaryButtonBg)
                            .foregroundStyle(plan.targets.isEmpty ? palette.secondaryText : palette.primaryButtonFg)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(plan.targets.isEmpty)

                    if store.canUndoGrade {
                        Button {
                            _ = store.undoLastGradeSync()
                        } label: {
                            Text(fzL("common.undo"))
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
            .padding(.top, 4)
            .padding(.horizontal, metrics.horizontalMargin)
        )
    }

    // MARK: - Empty State (Safe Draft — Never Resets to Built-In Demo)

    private var emptyFolioPlaceholder: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.stack")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(palette.secondaryText)
            Text(fzL("stage.all_hidden_canvas"))
                .font(FolioFonts.action())
                .foregroundStyle(palette.primaryText)
            Text(fzL("stage.all_hidden_sub"))
                .font(FolioFonts.secondary())
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.center)

            if !store.snapshot.culledFrames.isEmpty {
                Button(fzL("stage.restore_photos_count", store.snapshot.culledFrames.count)) {
                    onOpenCullBasket()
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
        .padding(.vertical, 56)
    }

    // MARK: - Helpers

    private func frameForToken(_ token: String) -> SemanticFrame? {
        store.snapshot.frames.first(where: { $0.assetToken == token })
    }

    private func frameNumber(for token: String) -> Int {
        (store.snapshot.eligibleFrames.firstIndex(where: { $0.assetToken == token }) ?? 0) + 1
    }

    private func frameIndexMeta(for token: String) -> String? {
        guard let frame = frameForToken(token) else { return nil }
        let idx = frameNumber(for: token)
        return String(format: "%02d · %@", idx, frame.sceneCategory.displayName)
    }

    private func filterCreativeSubtitle(_ raw: String?) -> String? {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        let technicalMarkers = ["端侧已折叠", "端侧已筛选", "连拍重复", "运动模糊", "已 100% 保留", "极简留白装裱", "建筑画册节奏", "电影分镜序列"]
        if technicalMarkers.contains(where: { text.contains($0) }) {
            return nil
        }
        return text
    }

    private func filterSpreadCaption(_ raw: String?) -> String? {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        if text.contains("原图 0 字节外发") || text.contains("Vision 显著性") {
            return nil
        }
        if !store.snapshot.isBuiltInDemo && (text.contains("清水混凝土") || text.contains("手冲杯沿")) {
            return nil
        }
        return text
    }

    private func cleanPerItemCaption(_ raw: String?, excluding rightCaption: String?) -> String? {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        // Keep left-photo caption concise and avoid repeating technical STOP 02 · 11:15 strings
        if text.uppercased().hasPrefix("STOP ") || text == rightCaption {
            return nil
        }
        return text
    }

    private func photoAccessibilityLabel(frame: SemanticFrame?, index: Int, isCover: Bool) -> String {
        guard let frame else { return fzL("canvas.photo_a11y_fallback") }
        let role = isCover ? fzL("canvas.photo_a11y_cover", index) : fzL("canvas.photo_a11y_item", index)
        let graded: String
        if store.isMonochrome(assetToken: frame.assetToken) {
            graded = fzL("canvas.photo_a11y_mono")
        } else if let g = frame.manualGrade, !g.isNeutral {
            graded = g.matchedPreset(isMonochrome: false)?.displayName ?? fzL("canvas.photo_a11y_tuned")
        } else {
            graded = fzL("common.original")
        }
        return fzL("canvas.photo_a11y_full", role, frame.sceneCategory.displayName, graded)
    }
}

/// Decorative 35mm film sprocket holes rendered in a single Canvas pass.
private struct FilmSprocketRail: View {
    let railColor: Color

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(railColor))
            let holeW: CGFloat = 5
            let holeH: CGFloat = 3
            let pitch: CGFloat = 12
            let y = (size.height - holeH) * 0.5
            var x: CGFloat = 6
            while x + holeW < size.width {
                let rect = CGRect(x: x, y: y, width: holeW, height: holeH)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 0.8), with: .color(Color.white.opacity(0.20)))
                x += pitch
            }
        }
        .accessibilityHidden(true)
    }
}

private struct TrianglePointer: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// Local selector sheet when eligible photos exceed FilmStrip's maxVisible cap.
private struct AllFramesPickerSheet: View {
    @ObservedObject var store: SurfaceStore
    let palette: DarkroomPalette
    let onSelect: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale

    private var hairline: CGFloat { 1.0 / max(1.0, displayScale) }

    var body: some View {
        VStack(spacing: 0) {
            FolioSheetHeader(
                title: fzL("canvas.all_photos.sheet_title", store.snapshot.eligibleFrames.count),
                subtitle: fzL("canvas.all_photos.sheet_sub"),
                palette: palette,
                onDismiss: { dismiss() }
            )

            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 14) {
                    ForEach(Array(store.snapshot.eligibleFrames.enumerated()), id: \.element.assetToken) { idx, frame in
                        Button {
                            onSelect(frame.assetToken)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                let activeFilm = store.resolvedEffectiveFilmSetting()
                                GradedPhotoView(
                                    assetToken: frame.assetToken,
                                    grade: frame.manualGrade,
                                    isMonochrome: store.isMonochrome(assetToken: frame.assetToken),
                                    tier: .analysis,
                                    saliencyBox: frame.saliencyBox,
                                    filmLUT: activeFilm.filmLUT,
                                    filmIntensityScale: Double(activeFilm.intensityPercent) / 100.0
                                )
                                .frame(height: 124)
                                .frame(maxWidth: .infinity)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(palette.border.opacity(0.8), lineWidth: hairline)
                                )

                                Text(String(format: "%02d · %@", idx + 1, frame.sceneCategory.displayName))
                                    .font(FolioType.monoSemibold)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
        }
        .background(palette.canvas.ignoresSafeArea())
    }
}

/// Host Chrome Safety Net rendered deterministically when an invalid/hijacked A2UI payload is blocked.
public struct FallbackErrorCardView: View {
    public let alert: FallbackErrorAlert
    public let palette: DarkroomPalette
    public let onDismiss: () -> Void
    @State private var showCode: Bool = false

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.dangerText)
                Text(fzL("canvas.blocked.title"))
                    .font(FolioFonts.action())
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Button(fzL("common.got_it")) {
                    onDismiss()
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.primaryText)
                .frame(minWidth: 44, minHeight: 36, alignment: .trailing)
            }

            Text(alert.detail)
                .font(FolioFonts.secondary())
                .foregroundStyle(palette.bodyText)
                .lineSpacing(3)

            Button {
                showCode.toggle()
            } label: {
                HStack(spacing: 4) {
                    Text(showCode ? fzL("canvas.error.hide_code") : fzL("canvas.error.show_code"))
                        .font(.system(size: 12, weight: .medium))
                    Image(systemName: showCode ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(palette.secondaryText)
            }
            .buttonStyle(.plain)

            if showCode {
                Text(alert.code)
                    .font(FolioFonts.issueMono())
                    .foregroundStyle(palette.dangerText)
                    .textSelection(.enabled)
            }
        }
        .padding(14)
        .background(palette.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.dangerStroke, lineWidth: 1.0)
        )
        .accessibilityElement(children: .combine)
    }
}
#endif
