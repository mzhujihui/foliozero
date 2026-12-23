import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

/// Dual-mode editorial aesthetics aligned with Gallery Warm Paper (#F6F4EF) & Darkroom Obsidian (#0A0A0B).
public struct DarkroomPalette: Sendable {
    public let isDark: Bool

    public init(isDark: Bool) {
        self.isDark = isDark
    }

    // Paper & Ink
    public var canvas: Color { isDark ? Color(hex: "#0A0A0B") : Color(hex: "#F6F4EF") }
    public var surface: Color { isDark ? Color(hex: "#141416") : Color(hex: "#FFFEFA") }
    public var surfaceElevated: Color { isDark ? Color(hex: "#1C1C20") : Color(hex: "#FFFEFA") }
    public var dockSurface: Color { isDark ? Color(hex: "#1C1C20") : Color(hex: "#FFFEFA") }
    public var darkroomStage: Color { isDark ? Color(hex: "#0A0A0B") : Color(hex: "#101011") }

    // Hairline & Rules
    public var border: Color { isDark ? Color(hex: "#343437") : Color(hex: "#D8D1C6") }
    public var strongBorder: Color { isDark ? Color(hex: "#4A4A4F") : Color(hex: "#BFB6A8") }
    public var filmStripRail: Color { isDark ? Color(hex: "#141416") : Color(hex: "#1E1D1B") }

    // Typography Ink
    public var primaryText: Color { isDark ? Color(hex: "#F4F2ED") : Color(hex: "#1A1918") }
    public var secondaryText: Color { isDark ? Color(hex: "#AAA7A2") : Color(hex: "#665F58") }
    public var bodyText: Color { isDark ? Color(hex: "#E2DFD9") : Color(hex: "#292524") }
    public var brandWord: Color { isDark ? Color(hex: "#F4F2ED") : Color(hex: "#1A1918") }

    // Warm Copper Selection & Low-Saturation Temperature Cues
    public var copperAccent: Color { isDark ? Color(hex: "#F6C383") : Color(hex: "#85480E") }
    public var copperFill: Color { isDark ? Color(hex: "#F6C383").opacity(0.16) : Color(hex: "#85480E").opacity(0.11) }
    public var copperStroke: Color { isDark ? Color(hex: "#F6C383").opacity(0.45) : Color(hex: "#85480E").opacity(0.38) }
    public var coolHint: Color { isDark ? Color(hex: "#89B6DC") : Color(hex: "#3A6B94") }
    public var warmHint: Color { isDark ? Color(hex: "#E5AB73") : Color(hex: "#9A5B25") }

    // Verified Green & Blocking Red (strictly reserved for verified pass / genuine error)
    public var emeraldFill: Color { isDark ? Color(hex: "#6EE7B7").opacity(0.14) : Color(hex: "#046444").opacity(0.09) }
    public var emeraldStroke: Color { isDark ? Color(hex: "#6EE7B7").opacity(0.35) : Color(hex: "#046444").opacity(0.32) }
    public var emeraldText: Color { isDark ? Color(hex: "#6EE7B7") : Color(hex: "#046444") }
    public var emeraldDot: Color { isDark ? Color(hex: "#6EE7B7") : Color(hex: "#046444") }

    public var amberFill: Color { copperFill }
    public var amberStroke: Color { copperStroke }
    public var amberText: Color { copperAccent }
    public var warningAmber: Color { isDark ? Color(hex: "#F6C383") : Color(hex: "#85480E") }
    public var dialCyan: Color { copperAccent }
    public var dialReadout: Color { copperAccent }

    // Buttons
    public var primaryButtonBg: Color { isDark ? Color(hex: "#F4F2ED") : Color(hex: "#1A1918") }
    public var primaryButtonFg: Color { isDark ? Color(hex: "#0A0A0B") : Color(hex: "#F6F4EF") }
    public var ghostButtonBg: Color { isDark ? Color.white.opacity(0.09) : Color(hex: "#E8E3D9") }
    public var ghostButtonFg: Color { isDark ? Color(hex: "#E6E3DD") : Color(hex: "#292524") }

    public var dangerBg: Color { isDark ? Color(hex: "#FCA5A5").opacity(0.14) : Color(hex: "#A32626").opacity(0.09) }
    public var dangerStroke: Color { isDark ? Color(hex: "#FCA5A5").opacity(0.40) : Color(hex: "#A32626").opacity(0.35) }
    public var dangerText: Color { isDark ? Color(hex: "#FCA5A5") : Color(hex: "#A32626") }

    // Tone distribution bar colors (Shadow / Midtone / Highlight)
    public var toneShadow: Color { isDark ? Color(hex: "#4B4B50") : Color(hex: "#282724") }
    public var toneMidtone: Color { isDark ? Color(hex: "#A3A3AB") : Color(hex: "#918B80") }
    public var toneHighlight: Color { isDark ? Color(hex: "#F4F2ED") : Color(hex: "#E7E1D5") }
}

public extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var intVal: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&intVal)
        let r = Double((intVal & 0xFF0000) >> 16) / 255.0
        let g = Double((intVal & 0x00FF00) >> 8) / 255.0
        let b = Double(intVal & 0x0000FF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

/// Editorial layout metrics keyed off safe-area width.
public struct FolioMetrics: Sendable {
    public let containerWidth: CGFloat
    public let horizontalMargin: CGFloat
    public let contentWidth: CGFloat

    public init(containerWidth: CGFloat) {
        let w = max(320, containerWidth)
        self.containerWidth = w
        if w >= 668 {
            // Landscape reading mode: max 620pt measure centered
            let measure: CGFloat = 620
            self.contentWidth = measure
            self.horizontalMargin = (w - measure) * 0.5
        } else {
            let m: CGFloat = w < 375 ? 16 : (w < 420 ? 20 : 24)
            self.horizontalMargin = m
            self.contentWidth = max(280, w - m * 2)
        }
    }
}

/// Real Chinese Songti-preferred typography with Dynamic Type scaling.
public enum FolioFonts {
    #if canImport(UIKit)
    private static let resolvedChineseSerifName: String? = {
        for candidate in ["SongtiSC-Regular", "STSongti-SC-Regular", "STSong"] {
            if UIFont(name: candidate, size: 17) != nil {
                return candidate
            }
        }
        return nil
    }()
    #endif

    public static func coverTitle(wideScreen: Bool) -> Font {
        let size: CGFloat = wideScreen ? 36 : 34
        #if canImport(UIKit)
        if let name = resolvedChineseSerifName {
            return .custom(name, size: size, relativeTo: .largeTitle)
        }
        #endif
        return .system(size: size, weight: .regular, design: .serif)
    }

    public static func chapterTitle() -> Font {
        #if canImport(UIKit)
        if let name = resolvedChineseSerifName {
            return .custom(name, size: 22, relativeTo: .title2)
        }
        #endif
        return .system(size: 22, weight: .regular, design: .serif)
    }

    public static func captionBody() -> Font {
        .system(size: 15, weight: .regular, design: .default)
    }

    public static func action() -> Font {
        .system(size: 15, weight: .semibold, design: .default)
    }

    public static func secondary() -> Font {
        .system(size: 13, weight: .regular, design: .default)
    }

    public static func issueMono() -> Font {
        .system(size: 11, weight: .medium, design: .monospaced)
    }

    public static func indexMono() -> Font {
        .system(size: 12, weight: .medium, design: .monospaced)
    }
}

/// Crisp vector BrandMark mirroring the FolioZero AppIcon silhouette (monochrome, adapts to paper ink).
public struct FolioBrandMark: View {
    public var size: CGFloat = 22
    public var color: Color

    public init(size: CGFloat = 22, color: Color) {
        self.size = size
        self.color = color
    }

    public var body: some View {
        let height = size * 0.80
        Canvas { ctx, sz in
            let strokeW = max(1.6, sz.height * 0.14)
            let corner = sz.height * 0.26
            let outer = CGRect(origin: .zero, size: sz).insetBy(dx: strokeW * 0.5, dy: strokeW * 0.5)
            ctx.stroke(
                Path(roundedRect: outer, cornerRadius: corner),
                with: .color(color),
                lineWidth: strokeW
            )

            let spineW = max(1.0, strokeW * 0.6)
            let spine = CGRect(
                x: sz.width * 0.5 - spineW * 0.5,
                y: strokeW * 0.7,
                width: spineW,
                height: sz.height - strokeW * 1.4
            )
            ctx.fill(Path(spine), with: .color(color.opacity(0.45)))

            let dotD = sz.height * 0.25
            let dot = CGRect(
                x: sz.width * 0.20,
                y: sz.height * 0.30,
                width: dotD,
                height: dotD
            )
            ctx.fill(Path(ellipseIn: dot), with: .color(color))

            let barH = max(1.4, strokeW * 0.75)
            let barX = sz.width * 0.59
            let bar1 = CGRect(x: barX, y: sz.height * 0.34, width: sz.width * 0.23, height: barH)
            let bar2 = CGRect(x: barX, y: sz.height * 0.56, width: sz.width * 0.18, height: barH)
            ctx.fill(Path(roundedRect: bar1, cornerRadius: barH * 0.5), with: .color(color))
            ctx.fill(Path(roundedRect: bar2, cornerRadius: barH * 0.5), with: .color(color))
        }
        .frame(width: size, height: height)
        .accessibilityHidden(true)
    }
}

#if canImport(UIKit)
/// Restrained system haptics helper for discrete UI events (never buzzes on scroll/load).
@MainActor
public enum FolioHaptics {
    public static func selection() {
        let gen = UISelectionFeedbackGenerator()
        gen.selectionChanged()
    }

    public static func lightImpact() {
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.impactOccurred()
    }

    public static func notifySuccess() {
        let gen = UINotificationFeedbackGenerator()
        gen.notificationOccurred(.success)
    }

    public static func notifyError() {
        let gen = UINotificationFeedbackGenerator()
        gen.notificationOccurred(.error)
    }
}

/// Restrained press feedback for editorial photos (0.985 scale or opacity under Reduce Motion).
public struct FolioPhotoPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.985 : 1.0)
            .opacity(reduceMotion && configuration.isPressed ? 0.84 : 1.0)
            .animation(
                reduceMotion
                    ? .easeOut(duration: 0.12)
                    : (configuration.isPressed
                        ? .easeOut(duration: 0.09)
                        : .spring(response: 0.28, dampingFraction: 0.86)),
                value: configuration.isPressed
            )
    }
}

/// Memory-safe CoreImage-graded photo view with saliency-anchored framing, soft dominant-color placeholder,
/// 0.18s smooth fade-in (eliminating black flashes), and stale-frame protection.
public struct GradedPhotoView: View {
    public let assetToken: String
    public let grade: ManualGrade?
    public let isMonochrome: Bool
    public let tier: AssetRenderTier
    public let bypassGrade: Bool
    public let saliencyBox: SaliencyBox?
    public let contentMode: ContentMode
    public let placeholderHex: String?

    @State private var renderedImage: UIImage?
    @State private var renderedToken: String?
    @State private var requestCounter: Int = 0
    @State private var imageOpacity: Double = 0

    public init(
        assetToken: String,
        grade: ManualGrade?,
        isMonochrome: Bool = false,
        tier: AssetRenderTier = .display,
        bypassGrade: Bool = false,
        saliencyBox: SaliencyBox? = nil,
        contentMode: ContentMode = .fill,
        placeholderHex: String? = nil
    ) {
        self.assetToken = assetToken
        self.grade = grade
        self.isMonochrome = isMonochrome
        self.tier = tier
        self.bypassGrade = bypassGrade
        self.saliencyBox = saliencyBox
        self.contentMode = contentMode
        self.placeholderHex = placeholderHex
    }

    private var placeholderColor: Color {
        if let hex = placeholderHex, PrivacyFirewall.isValidHexColor(hex) {
            return Color(hex: hex).opacity(0.20)
        }
        return Color(hex: "#D8D2C8").opacity(0.26)
    }

    private var renderKey: String {
        let g = bypassGrade ? ManualGrade.neutral : (grade ?? .neutral)
        let mono = bypassGrade ? false : isMonochrome
        return "\(assetToken)|\(tier.rawValue)|\(mono)|\(g.tempDeltaK)|\(g.contrast)|\(g.fade)|\(g.grain)|\(g.exposureEv ?? 0)"
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                Rectangle()
                    .fill(placeholderColor)

                if let renderedImage, renderedToken == assetToken {
                    if contentMode == .fill {
                        let offset = SaliencyCropGeometry.unitOffset(
                            imageSize: renderedImage.size,
                            containerSize: geo.size,
                            saliencyBox: saliencyBox
                        )
                        Image(uiImage: renderedImage)
                            .resizable()
                            .scaledToFill()
                            .offset(offset)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                            .opacity(imageOpacity)
                    } else {
                        Image(uiImage: renderedImage)
                            .resizable()
                            .scaledToFit()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .opacity(imageOpacity)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .onChange(of: assetToken) { _, newToken in
            if renderedToken != newToken {
                renderedImage = nil
                renderedToken = nil
                imageOpacity = 0
            }
        }
        .task(id: renderKey) {
            let token = assetToken
            let appliedGrade = bypassGrade ? nil : grade
            let appliedMono = bypassGrade ? false : isMonochrome
            let targetTier = tier
            requestCounter += 1
            let mySeq = requestCounter

            let image: UIImage? = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let img = DarkroomRenderer.shared.renderGradedUIImage(
                        for: token,
                        grade: appliedGrade,
                        isMonochrome: appliedMono,
                        tier: targetTier
                    )
                    continuation.resume(returning: img)
                }
            }

            guard !Task.isCancelled, mySeq == requestCounter, token == assetToken else { return }
            if let image {
                let wasSameToken = (renderedToken == token)
                renderedImage = image
                renderedToken = token
                if wasSameToken {
                    imageOpacity = 1.0
                } else {
                    imageOpacity = 0.0
                    withAnimation(.easeOut(duration: 0.18)) {
                        imageOpacity = 1.0
                    }
                }
            }
        }
    }
}

/// Shared 4-slot strategy thumbnail row reused by Editorial GradeStrategyCard, Moments Grid, and Darkroom StrategySuggestionBar.
public struct StrategyPreviewRow: View {
    public struct Slot: Identifiable {
        public var id: String { frame.assetToken }
        public let frame: SemanticFrame
        public let roleLabel: String
        public let isExcluded: Bool
        public let isNightProtected: Bool
        public let isPortraitProtected: Bool
        public let isReference: Bool
        public let isTarget: Bool
        public let isTargetEnabled: Bool
        public let previewGrade: ManualGrade?
        public let previewMonochrome: Bool
    }

    public let slots: [Slot]
    public let palette: DarkroomPalette
    public let onTapSlot: (Slot) -> Void

    public init(
        slots: [Slot],
        palette: DarkroomPalette,
        onTapSlot: @escaping (Slot) -> Void
    ) {
        self.slots = slots
        self.palette = palette
        self.onTapSlot = onTapSlot
    }

    public var body: some View {
        HStack(spacing: 6) {
            ForEach(slots) { slot in
                let isProtected = slot.isNightProtected || slot.isPortraitProtected
                Button {
                    onTapSlot(slot)
                } label: {
                    VStack(spacing: 4) {
                        ZStack(alignment: .bottomLeading) {
                            GradedPhotoView(
                                assetToken: slot.frame.assetToken,
                                grade: slot.previewGrade,
                                isMonochrome: slot.previewMonochrome,
                                tier: .analysis,
                                saliencyBox: slot.frame.saliencyBox
                            )
                            .frame(height: 64)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .stroke(
                                        isProtected
                                            ? palette.copperAccent
                                            : (slot.isTarget && slot.isTargetEnabled
                                                ? palette.emeraldText.opacity(0.65)
                                                : palette.border),
                                        lineWidth: isProtected ? 1.5 : 0.75
                                    )
                            )
                            .opacity(slot.isTarget && !slot.isTargetEnabled ? 0.55 : 1.0)

                            if slot.isPortraitProtected {
                                HStack(spacing: 2) {
                                    Image(systemName: "person.fill")
                                        .font(.system(size: 8, weight: .semibold))
                                    Text("原样")
                                        .font(.system(size: 9, weight: .semibold))
                                }
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.72))
                                .foregroundStyle(Color(hex: "#F6C383"))
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                .padding(3)
                            } else if slot.isNightProtected {
                                HStack(spacing: 2) {
                                    Image(systemName: "moon.fill")
                                        .font(.system(size: 8, weight: .semibold))
                                    Text("原样")
                                        .font(.system(size: 9, weight: .semibold))
                                }
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.72))
                                .foregroundStyle(Color(hex: "#F6C383"))
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                .padding(3)
                            }
                        }

                        Text(slot.roleLabel)
                            .font(.system(size: 10.5, weight: slot.isReference ? .semibold : .medium))
                            .foregroundStyle(
                                isProtected
                                    ? palette.copperAccent
                                    : (slot.isExcluded ? palette.secondaryText : palette.primaryText)
                            )
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(slot.roleLabel)，\(slot.frame.sceneCategory.displayName)")
            }
        }
    }

    /// Builds up to 4 deduplicated slots in priority order: reference, primary sync target,
    /// portrait skin-tone protected frame, night warm-glow protected frame, then fills remaining slots.
    public static func buildSlots(
        frames: [SemanticFrame],
        plan: GroupGradePlan?,
        referenceToken: String,
        referenceGrade: ManualGrade?,
        referenceMonochrome: Bool,
        monochromeAssets: Set<String>,
        disabledTargetTokens: Set<String> = []
    ) -> [Slot] {
        let frameByToken = Dictionary(uniqueKeysWithValues: frames.map { ($0.assetToken, $0) })
        var ordered: [Slot] = []
        var used = Set<String>()

        func appendUnique(_ slot: Slot) {
            if ordered.count < 4 && used.insert(slot.frame.assetToken).inserted {
                ordered.append(slot)
            }
        }

        // 1. Reference frame always first
        if let ref = frameByToken[referenceToken] {
            appendUnique(Slot(
                frame: ref,
                roleLabel: "当前这张",
                isExcluded: false,
                isNightProtected: false,
                isPortraitProtected: false,
                isReference: true,
                isTarget: false,
                isTargetEnabled: false,
                previewGrade: referenceGrade ?? ref.manualGrade,
                previewMonochrome: referenceMonochrome
            ))
        }

        guard let plan else { return ordered }

        let portraitExcluded = plan.excluded.first(where: { ex in
            ex.reasonCode == .autoExcludedPortrait && !(frameByToken[ex.assetToken]?.isCulled ?? true)
        })
        let nightExcluded = plan.excluded.first(where: { ex in
            ex.reasonCode == .autoExcludedNightScene && !(frameByToken[ex.assetToken]?.isCulled ?? true)
        })
        let hasBothProtected = portraitExcluded != nil && nightExcluded != nil

        // 2. Same-lighting target first; add cross-lighting target if room allows alongside protected samples
        let sameLight = plan.targets.filter { abs($0.dampingFactor - 1.0) < 0.01 }
        let crossLight = plan.targets.filter { abs($0.dampingFactor - 1.0) >= 0.01 }
        let targetSlotsToReserve = hasBothProtected ? 1 : 2
        let preferredTargets = Array((Array(sameLight.prefix(1)) + Array(crossLight.prefix(1))).prefix(targetSlotsToReserve))

        for target in preferredTargets {
            guard let f = frameByToken[target.assetToken] else { continue }
            let enabled = !disabledTargetTokens.contains(target.assetToken)
            let label: String
            if !enabled {
                label = "保持原样"
            } else if abs(target.dampingFactor - 1.0) < 0.01 {
                label = "跟随统一"
            } else {
                label = "柔和跟随"
            }
            appendUnique(Slot(
                frame: f,
                roleLabel: label,
                isExcluded: false,
                isNightProtected: false,
                isPortraitProtected: false,
                isReference: false,
                isTarget: true,
                isTargetEnabled: enabled,
                previewGrade: enabled ? target.appliedGrade : f.manualGrade,
                previewMonochrome: enabled ? referenceMonochrome : monochromeAssets.contains(f.assetToken)
            ))
        }

        // 3. Prioritize portrait skin-tone protected frame
        if let portrait = portraitExcluded, let f = frameByToken[portrait.assetToken] {
            appendUnique(Slot(
                frame: f,
                roleLabel: "人像原样",
                isExcluded: true,
                isNightProtected: false,
                isPortraitProtected: true,
                isReference: false,
                isTarget: false,
                isTargetEnabled: false,
                previewGrade: f.manualGrade,
                previewMonochrome: monochromeAssets.contains(f.assetToken)
            ))
        }

        // 4. Prioritize night warm-glow protected frame
        if let night = nightExcluded, let f = frameByToken[night.assetToken] {
            appendUnique(Slot(
                frame: f,
                roleLabel: "夜景原样",
                isExcluded: true,
                isNightProtected: true,
                isPortraitProtected: false,
                isReference: false,
                isTarget: false,
                isTargetEnabled: false,
                previewGrade: f.manualGrade,
                previewMonochrome: monochromeAssets.contains(f.assetToken)
            ))
        }

        // 5. Fill remaining slots with additional targets or non-culled excluded frames (never duplicates)
        for target in plan.targets where ordered.count < 4 {
            guard let f = frameByToken[target.assetToken] else { continue }
            let enabled = !disabledTargetTokens.contains(target.assetToken)
            appendUnique(Slot(
                frame: f,
                roleLabel: enabled ? "跟随统一" : "保持原样",
                isExcluded: false,
                isNightProtected: false,
                isPortraitProtected: false,
                isReference: false,
                isTarget: true,
                isTargetEnabled: enabled,
                previewGrade: enabled ? target.appliedGrade : f.manualGrade,
                previewMonochrome: enabled ? referenceMonochrome : monochromeAssets.contains(f.assetToken)
            ))
        }
        for ex in plan.excluded where ordered.count < 4 && ex.reasonCode != .culled {
            guard let f = frameByToken[ex.assetToken], !f.isCulled else { continue }
            appendUnique(Slot(
                frame: f,
                roleLabel: ex.reasonCode.shortBadge,
                isExcluded: true,
                isNightProtected: ex.reasonCode == .autoExcludedNightScene,
                isPortraitProtected: ex.reasonCode == .autoExcludedPortrait,
                isReference: false,
                isTarget: false,
                isTargetEnabled: false,
                previewGrade: f.manualGrade,
                previewMonochrome: monochromeAssets.contains(f.assetToken)
            ))
        }

        return ordered
    }
}
#endif
