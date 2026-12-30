import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

/// Dual-mode editorial aesthetics aligned with Paper Day (#F3F0E9) & Gallery Night (#0B0B0C).
public struct DarkroomPalette: Sendable {
    public let isDark: Bool

    public init(isDark: Bool) {
        self.isDark = isDark
    }

    // Paper & Gallery Wall (warm cotton paper #F3F0E9 on Gallery Wall; near-neutral #F5F5F3 on Light Stage for accurate color judging!)
    public var canvas: Color { isDark ? Color(hex: "#0B0B0C") : Color(hex: "#F3F0E9") }
    public var stageCanvas: Color { isDark ? Color(hex: "#0B0B0C") : Color(hex: "#F5F5F3") }
    public var surface: Color { isDark ? Color(hex: "#141416") : Color(hex: "#FFFEFA") }
    public var surfaceElevated: Color { isDark ? Color(hex: "#1C1C20") : Color(hex: "#FFFEFA") }
    public var dockSurface: Color { isDark ? Color(hex: "#18181B") : Color(hex: "#FAF8F3") }
    public var darkroomStage: Color { isDark ? Color(hex: "#0B0B0C") : Color(hex: "#101011") }

    // Bottom Dial Rail: warm cotton frosted console (#F4EFE6) in Light Mode; deep charcoal metal in Dark Mode
    public var dialAluminumTint: Color { isDark ? Color(hex: "#131315").opacity(0.92) : Color(hex: "#F4EFE6").opacity(0.94) }
    public var dialTopHighlight: Color { isDark ? Color.white.opacity(0.18) : Color.white.opacity(0.86) }
    public var dialHairline: Color { isDark ? Color.white.opacity(0.10) : Color(hex: "#1A1918").opacity(0.08) }

    // 35mm Film Strip & Darkroom Envelope Materials (Consistent physical film stock in both Light & Dark modes)
    public var envelopeSurface: Color { isDark ? Color(hex: "#141312") : Color(hex: "#EFE9DC") }
    public var envelopeInnerSurface: Color { isDark ? Color(hex: "#1C1B19") : Color(hex: "#F7F3EB") }
    public var filmStockBase: Color { Color(hex: "#141312") }
    public var filmStockBorder: Color { isDark ? Color(hex: "#D9A066").opacity(0.32) : Color(hex: "#1A1918").opacity(0.22) }
    public var filmSprocket: Color { Color(hex: "#F3F0E9").opacity(0.26) }
    public var filmLatentA: Color { Color(hex: "#4B3B2E") }
    public var filmLatentB: Color { Color(hex: "#2E3A44") }
    public var filmLatentC: Color { Color(hex: "#6B472E") }
    public var filmLatentD: Color { Color(hex: "#394136") }
    public var paperGrainDot: Color { isDark ? Color.white.opacity(0.036) : Color(hex: "#1A1918").opacity(0.032) }

    // Fixed Darkroom / Fullscreen Overlay Tokens (used by DarkroomGradingDeck, ExportPreviewStage, busy/import overlays & photo badges)
    public var studioStageBg: Color { Color(hex: "#0B0B0C") }
    public var previewStageBg: Color { Color(hex: "#121110") }
    public var studioInspectBg: Color { Color(hex: "#0D0D0F") }
    public var studioDeckSurface: Color { Color(hex: "#121214") }
    public var studioOverlaySurface: Color { Color(hex: "#16171B") }
    public var studioDeckHairline: Color { Color(hex: "#2C2C30") }
    public var studioPrimaryInk: Color { Color(hex: "#F4F2ED") }
    public var studioBodyInk: Color { Color(hex: "#D6D3CD") }
    public var studioSoftInk: Color { Color(hex: "#E6E3DD") }
    public var studioSecondaryInk: Color { Color(hex: "#9E9B95") }
    public var studioCopperInk: Color { Color(hex: "#D9A066") }
    public var studioButtonBg: Color { Color(hex: "#F4F2ED") }
    public var studioButtonFg: Color { Color(hex: "#141416") }

    // Stage Micro-Interaction Semantic Tokens
    public var heroPinBg: Color { Color(hex: "#B56A3B") }
    public var heroPinFg: Color { Color(hex: "#FFF9F2") }
    public var faceHaloStroke: Color { Color(hex: "#E5AA58") }
    public var placeholderNeutral: Color { Color(hex: "#D8D2C8") }

    // Hairline & Rules
    public var border: Color { isDark ? Color(hex: "#323236") : Color(hex: "#D8D1C6") }
    public var strongBorder: Color { isDark ? Color(hex: "#4A4A4F") : Color(hex: "#BFB6A8") }
    public var filmStripRail: Color { isDark ? Color(hex: "#141416") : Color(hex: "#1E1D1B") }

    // Typography Ink
    public var primaryText: Color { isDark ? Color(hex: "#F4F2ED") : Color(hex: "#1A1918") }
    public var secondaryText: Color { isDark ? Color(hex: "#A8A49E") : Color(hex: "#665F58") }
    public var bodyText: Color { isDark ? Color(hex: "#E2DFD9") : Color(hex: "#292524") }
    public var brandWord: Color { isDark ? Color(hex: "#F4F2ED") : Color(hex: "#1A1918") }

    // Sole Accent: Developing Copper (Copper #D9A066 dark / #8A4E1A light)
    public var copperAccent: Color { isDark ? Color(hex: "#D9A066") : Color(hex: "#8A4E1A") }
    public var copperFill: Color { isDark ? Color(hex: "#D9A066").opacity(0.16) : Color(hex: "#8A4E1A").opacity(0.11) }
    public var copperStroke: Color { isDark ? Color(hex: "#D9A066").opacity(0.45) : Color(hex: "#8A4E1A").opacity(0.38) }
    public var coolHint: Color { isDark ? Color(hex: "#89B6DC") : Color(hex: "#3A6B94") }
    public var warmHint: Color { isDark ? Color(hex: "#E5AB73") : Color(hex: "#9A5B25") }
    public var studioCoolHint: Color { Color(hex: "#89B6DC") }
    public var studioWarmHint: Color { Color(hex: "#E5AB73") }

    // Fixer Green & Blocking Red (strictly reserved for verified pass / genuine error)
    public var emeraldFill: Color { isDark ? Color(hex: "#6EE7B7").opacity(0.14) : Color(hex: "#046444").opacity(0.09) }
    public var emeraldStroke: Color { isDark ? Color(hex: "#6EE7B7").opacity(0.35) : Color(hex: "#046444").opacity(0.32) }
    public var emeraldText: Color { isDark ? Color(hex: "#6EE7B7") : Color(hex: "#046444") }
    public var emeraldDot: Color { isDark ? Color(hex: "#6EE7B7") : Color(hex: "#046444") }

    public var amberFill: Color { copperFill }
    public var amberStroke: Color { copperStroke }
    public var amberText: Color { copperAccent }
    public var warningAmber: Color { copperAccent }
    public var dialCyan: Color { copperAccent }
    public var dialReadout: Color { copperAccent }

    // Buttons
    public var primaryButtonBg: Color { isDark ? Color(hex: "#F4F2ED") : Color(hex: "#1A1918") }
    public var primaryButtonFg: Color { isDark ? Color(hex: "#0B0B0C") : Color(hex: "#F3F0E9") }
    public var ghostButtonBg: Color { isDark ? Color.white.opacity(0.09) : Color(hex: "#E6E1D7") }
    public var ghostButtonFg: Color { isDark ? Color(hex: "#E6E3DD") : Color(hex: "#292524") }

    public var dangerBg: Color { isDark ? Color(hex: "#FCA5A5").opacity(0.14) : Color(hex: "#A32626").opacity(0.09) }
    public var dangerStroke: Color { isDark ? Color(hex: "#FCA5A5").opacity(0.40) : Color(hex: "#A32626").opacity(0.35) }
    public var dangerText: Color { isDark ? Color(hex: "#FCA5A5") : Color(hex: "#A32626") }

    // Tone distribution bar colors (Shadow / Midtone / Highlight)
    public var toneShadow: Color { isDark ? Color(hex: "#4B4B50") : Color(hex: "#282724") }
    public var toneMidtone: Color { isDark ? Color(hex: "#A3A3AB") : Color(hex: "#918B80") }
    public var toneHighlight: Color { isDark ? Color(hex: "#F4F2ED") : Color(hex: "#E7E1D5") }

    // Paper tone swatch chips (for non-blind paper mood picker)
    public var paperSwatchWarm: Color { Color(hex: "#F4EFE6") }
    public var paperSwatchAiry: Color { Color(hex: "#FAF9F6") }
    public var paperSwatchDarkroom: Color { Color(hex: "#161618") }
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

/// Canonical 3-tier corner radius tokens (eliminates ad-hoc radius drift across views).
/// Capsules are reserved strictly for lightweight HUD readouts.
public enum FolioRadius {
    /// Print plates, 35mm frames, and editorial cover cards.
    public static let plate: CGFloat = 2
    /// Controls, primary actions, cards, and segmented containers.
    public static let control: CGFloat = 10
    /// Modal sheets and docked darkroom console top shoulders.
    public static let sheet: CGFloat = 26
}

/// Canonical 3-tier spring motion tokens.
public enum FolioMotion {
    /// Crisp mechanical detent: toggles, underlines, quick switches.
    public static let snap: Animation = .spring(response: 0.24, dampingFraction: 0.88)
    /// Tactile panel settle: console expansion, cards, subtle reveals.
    public static let settle: Animation = .spring(response: 0.32, dampingFraction: 0.86)
    /// Full-stage transitions: gallery shelf <-> proof stage, sheet glides.
    public static let page: Animation = .spring(response: 0.38, dampingFraction: 0.88)
}

/// 6-tier FolioZero Design System Type Scale (strictly eliminates 0.5pt fractional drift)
/// with 3 unified typographic voices:
/// 1. Editorial Songti Serif: titles, sheet headers, brand & publication names
/// 2. Restrained Sans: interface controls and concise labels
/// 3. Sharp Monospaced Numerals: all counters, page indices, film edge codes & readouts (zero SF Pro Rounded)
public enum FolioType {
    public static let heroSealSize: CGFloat = 52
    public static let displaySize: CGFloat = 34
    public static let titleSize: CGFloat = 20
    public static let bodySize: CGFloat = 15
    public static let labelSize: CGFloat = 13
    public static let monoSize: CGFloat = 11
    public static let microSize: CGFloat = 10

    #if canImport(UIKit)
    private static func resolveAvailableFontName(from candidates: [String], size: CGFloat) -> String? {
        _ = ArtboardFontRegistry.ensureBundledFontsRegistered()
        for candidate in candidates {
            if UIFont(name: candidate, size: size) != nil {
                return candidate
            }
        }
        return nil
    }

    private static var resolvedDisplaySerifName: String? {
        resolveAvailableFontName(
            from: ["SourceHanSerifSC-Heavy", "SongtiSC-Regular", "STSongti-SC-Regular", "STSong"],
            size: 17
        )
    }

    /// Resolves Songti dynamically (never permanently caching `nil` during cold-launch on-demand font download)
    /// and guarantees immediate fallback to bundled `SourceHanSerifSC-Heavy` so Light & Dark mode titles are 100% Songti.
    private static var resolvedEditorialSerifName: String? {
        resolveAvailableFontName(
            from: ["SongtiSC-Bold", "STSongti-SC-Bold", "SongtiSC-Regular", "STSongti-SC-Regular", "STSong", "SourceHanSerifSC-Heavy"],
            size: 20
        )
    }

    private static var resolvedBrandHeavySerifName: String? {
        resolveAvailableFontName(
            from: ["SourceHanSerifSC-Heavy", "SongtiSC-Black", "SongtiSC-Bold", "STSongti-SC-Bold"],
            size: 22
        )
    }

    private static let resolvedSharpMonoName: String? = {
        _ = ArtboardFontRegistry.ensureBundledFontsRegistered()
        for candidate in ["JetBrainsMono-Medium", "JetBrainsMono-Regular"] {
            if UIFont(name: candidate, size: 13) != nil {
                return candidate
            }
        }
        return nil
    }()

    private static let resolvedSharpMonoBoldName: String? = {
        _ = ArtboardFontRegistry.ensureBundledFontsRegistered()
        for candidate in ["JetBrainsMono-Bold", "JetBrainsMono-Medium"] {
            if UIFont(name: candidate, size: 13) != nil {
                return candidate
            }
        }
        return nil
    }()
    #endif

    /// Brand-only heavy Songti wordmark (`零印`), gracefully falling back to system serif if font missing.
    public static var brandWordmark: Font {
        #if canImport(UIKit)
        if let name = resolvedBrandHeavySerifName {
            return .custom(name, size: 22, relativeTo: .title2)
        }
        #endif
        return .system(.title2, design: .serif, weight: .bold)
    }

    public static var display: Font {
        #if canImport(UIKit)
        if let name = resolvedDisplaySerifName {
            return .custom(name, size: displaySize, relativeTo: .largeTitle)
        }
        #endif
        return .system(.largeTitle, design: .serif, weight: .regular)
    }

    /// Editorial Songti title used by sheet headers, publication headings, and section heroes.
    public static var editorialTitle: Font {
        #if canImport(UIKit)
        if let name = resolvedEditorialSerifName {
            return .custom(name, size: titleSize, relativeTo: .title3)
        }
        #endif
        return .system(.title3, design: .serif, weight: .semibold)
    }

    /// Secondary Songti subheading (17pt) for cards and publication callouts.
    public static var editorialSubhead: Font {
        #if canImport(UIKit)
        if let name = resolvedEditorialSerifName {
            return .custom(name, size: 17, relativeTo: .headline)
        }
        #endif
        return .system(.headline, design: .serif, weight: .semibold)
    }

    public static var title: Font {
        editorialTitle
    }

    public static var body: Font {
        .system(.subheadline, design: .default, weight: .regular)
    }

    public static var bodySemibold: Font {
        .system(.subheadline, design: .default, weight: .semibold)
    }

    public static var label: Font {
        .system(.footnote, design: .default, weight: .medium)
    }

    public static var labelSemibold: Font {
        .system(.footnote, design: .default, weight: .semibold)
    }

    public static var labelMono: Font {
        #if canImport(UIKit)
        if let name = resolvedSharpMonoBoldName {
            return .custom(name, size: labelSize, relativeTo: .footnote)
        }
        #endif
        return .system(.footnote, design: .monospaced, weight: .semibold)
    }

    /// Monumental sharp monospaced numeral for the 0 B darkroom privacy seal hero.
    public static var heroSealMono: Font {
        #if canImport(UIKit)
        if let name = resolvedSharpMonoBoldName {
            return .custom(name, size: heroSealSize, relativeTo: .largeTitle)
        }
        #endif
        return .system(size: heroSealSize, weight: .bold, design: .monospaced)
    }

    /// Sharp monospaced hero numeral (e.g. privacy seal `0` bytes — strictly replaces SF Pro Rounded).
    public static var displayMono: Font {
        #if canImport(UIKit)
        if let name = resolvedSharpMonoBoldName {
            return .custom(name, size: displaySize, relativeTo: .largeTitle)
        }
        #endif
        return .system(.largeTitle, design: .monospaced, weight: .semibold)
    }

    public static var mono: Font {
        #if canImport(UIKit)
        if let name = resolvedSharpMonoName {
            return .custom(name, size: monoSize, relativeTo: .caption2)
        }
        #endif
        return .system(.caption2, design: .monospaced, weight: .medium)
    }

    public static var monoSemibold: Font {
        #if canImport(UIKit)
        if let name = resolvedSharpMonoBoldName {
            return .custom(name, size: monoSize, relativeTo: .caption2)
        }
        #endif
        return .system(.caption2, design: .monospaced, weight: .semibold)
    }

    public static var micro: Font {
        .system(.caption2, design: .default, weight: .semibold)
    }

    public static let microTracking: CGFloat = 1.2
}

/// Real Chinese Songti-preferred typography mapped onto the 6-tier `FolioType` scale.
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
        _ = wideScreen
        return FolioType.display
    }

    public static func chapterTitle() -> Font {
        #if canImport(UIKit)
        if let name = resolvedChineseSerifName {
            return .custom(name, size: FolioType.titleSize, relativeTo: .title2)
        }
        #endif
        return FolioType.title
    }

    public static func captionBody() -> Font {
        FolioType.body
    }

    public static func action() -> Font {
        FolioType.bodySemibold
    }

    public static func secondary() -> Font {
        FolioType.label
    }

    public static func issueMono() -> Font {
        FolioType.mono
    }

    public static func indexMono() -> Font {
        FolioType.monoSemibold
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

/// 4-grade semantic haptics replacing indiscriminate click buzzing across the app.
public enum FolioHapticGrade: Equatable, Sendable {
    /// Mechanical dial tick (CoreHaptics transient 0.35 / 0.60 with major & zero emphasis).
    case ratchet(isZero: Bool = false, isMajor: Bool = false)
    /// Soft physical settle (style-pack page snap, film stock lock, photo pin).
    case detent
    /// Dual-stage mechanical shutter (rigid 0.8 + 80ms + soft 0.4 on export save).
    case shutter
    /// Silent — ordinary button taps emit zero haptics.
    case none
}

#if canImport(UIKit)
import CoreHaptics

/// Shared pre-warmed CoreHaptics ratchet engine reused by VernierRuler & DarkroomGradingDeckView.
@MainActor
public final class FolioRatchetHapticsEngine {
    public static let shared = FolioRatchetHapticsEngine()

    private var engine: CHHapticEngine?
    private var normalPlayer: CHHapticPatternPlayer?
    private var majorPlayer: CHHapticPatternPlayer?
    private var zeroPlayer: CHHapticPatternPlayer?
    private let fallbackSelection = UISelectionFeedbackGenerator()
    private var lastTickStep: Int?
    private var lastNormalFireTime: CFTimeInterval = 0
    private var needsRestart = false

    public init() {
        fallbackSelection.prepare()
    }

    public func prepare() {
        fallbackSelection.prepare()
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        if engine == nil {
            buildEngine()
        } else if needsRestart {
            try? engine?.start()
            needsRestart = false
            rebuildPlayers()
        }
    }

    private func buildEngine() {
        guard let eng = try? CHHapticEngine() else { return }
        eng.playsHapticsOnly = true
        eng.isAutoShutdownEnabled = true
        eng.stoppedHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.needsRestart = true
            }
        }
        eng.resetHandler = { [weak self] in
            Task { @MainActor [weak self] in
                self?.needsRestart = true
                self?.prepare()
            }
        }
        do {
            try eng.start()
            self.engine = eng
            self.needsRestart = false
            rebuildPlayers()
        } catch {
            self.engine = nil
        }
    }

    private func rebuildPlayers() {
        guard let engine else { return }
        normalPlayer = makeTransientPlayer(engine: engine, intensity: 0.35, sharpness: 0.60)
        majorPlayer = makeTransientPlayer(engine: engine, intensity: 0.50, sharpness: 0.72)
        zeroPlayer = makeTransientPlayer(engine: engine, intensity: 0.65, sharpness: 0.85)
    }

    private func makeTransientPlayer(engine: CHHapticEngine, intensity: Float, sharpness: Float) -> CHHapticPatternPlayer? {
        let p1 = CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity)
        let p2 = CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
        let ev = CHHapticEvent(eventType: .hapticTransient, parameters: [p1, p2], relativeTime: 0)
        guard let pattern = try? CHHapticPattern(events: [ev], parameters: []) else { return nil }
        return try? engine.makePlayer(with: pattern)
    }

    public func beginDrag(atStep step: Int) {
        prepare()
        lastTickStep = step
    }

    public func tick(step: Int, isZero: Bool, isMajor: Bool) {
        guard step != lastTickStep else { return }
        lastTickStep = step
        fireImmediate(isZero: isZero, isMajor: isMajor)
    }

    public func fireImmediate(isZero: Bool, isMajor: Bool) {
        let now = CACurrentMediaTime()
        if !isZero && !isMajor && (now - lastNormalFireTime) < 0.04 {
            return
        }
        if !isZero && !isMajor {
            lastNormalFireTime = now
        }

        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            fallbackSelection.selectionChanged()
            return
        }

        if engine == nil || needsRestart {
            prepare()
        }

        let targetPlayer = isZero ? zeroPlayer : (isMajor ? majorPlayer : normalPlayer)
        if let player = targetPlayer {
            do {
                try player.start(atTime: 0)
                return
            } catch {
                needsRestart = true
            }
        }
        fallbackSelection.selectionChanged()
    }

    public func endDrag() {
        lastTickStep = nil
    }

    public func stop() {
        lastTickStep = nil
        engine?.stop(completionHandler: nil)
        needsRestart = true
    }
}

/// Restrained 4-grade semantic haptics helper (ordinary taps stay silent).
@MainActor
public enum FolioHaptics {
    public static func trigger(_ grade: FolioHapticGrade) {
        switch grade {
        case .ratchet(let isZero, let isMajor):
            FolioRatchetHapticsEngine.shared.fireImmediate(isZero: isZero, isMajor: isMajor)
        case .detent:
            let gen = UIImpactFeedbackGenerator(style: .light)
            gen.impactOccurred()
        case .shutter:
            let rigid = UIImpactFeedbackGenerator(style: .rigid)
            rigid.prepare()
            rigid.impactOccurred(intensity: 0.8)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 80_000_000)
                let soft = UIImpactFeedbackGenerator(style: .soft)
                soft.impactOccurred(intensity: 0.4)
            }
        case .none:
            break
        }
    }

    public static func selection() {
        // Restrained physical haptics: ordinary selection ticks stay silent.
        trigger(.none)
    }

    public static func lightImpact() {
        trigger(.detent)
    }

    public static func notifySuccess() {
        trigger(.shutter)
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
    public let filmLUT: ArtboardFilmLUT?
    public let filmIntensityScale: Double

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
        placeholderHex: String? = nil,
        filmLUT: ArtboardFilmLUT? = nil,
        filmIntensityScale: Double = 1.0
    ) {
        self.assetToken = assetToken
        self.grade = grade
        self.isMonochrome = isMonochrome
        self.tier = tier
        self.bypassGrade = bypassGrade
        self.saliencyBox = saliencyBox
        self.contentMode = contentMode
        self.placeholderHex = placeholderHex
        self.filmLUT = filmLUT
        self.filmIntensityScale = filmIntensityScale
    }

    private var placeholderColor: Color {
        if let hex = placeholderHex, PrivacyFirewall.isValidHexColor(hex) {
            return Color(hex: hex).opacity(0.20)
        }
        return DarkroomPalette(isDark: false).placeholderNeutral.opacity(0.26)
    }

    private var renderKey: String {
        let g = bypassGrade ? ManualGrade.neutral : (grade ?? .neutral)
        let mono = bypassGrade ? false : isMonochrome
        let lutTag = bypassGrade ? "none" : (filmLUT?.rawValue ?? "none")
        let lutPct = bypassGrade ? 0 : Int((max(0.0, min(1.0, filmIntensityScale)) * 100.0).rounded())
        return "\(assetToken)|\(tier.rawValue)|\(mono)|\(lutTag)|\(lutPct)|\(g.tempDeltaK)|\(g.contrast)|\(g.fade)|\(g.grain)|\(g.exposureEv ?? 0)"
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
            let appliedLUT = bypassGrade ? nil : filmLUT
            let appliedLUTScale = bypassGrade ? 0.0 : filmIntensityScale
            let targetTier = tier
            requestCounter += 1
            let mySeq = requestCounter

            let image: UIImage? = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let img = DarkroomRenderer.shared.renderGradedUIImage(
                        for: token,
                        grade: appliedGrade,
                        isMonochrome: appliedMono,
                        tier: targetTier,
                        filmLUT: appliedLUT,
                        filmIntensityScale: appliedLUTScale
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
                                .foregroundStyle(palette.studioCopperInk)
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
                                .foregroundStyle(palette.studioCopperInk)
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                .padding(3)
                            }
                        }

                        Text(slot.roleLabel)
                            .font(FolioType.micro)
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

// MARK: - Unified App-Wide Top Bar & Secondary Sheet Chrome (Phase 2C Precision Spec)

/// Canonical top-bar & sheet chrome constants shared across Gallery Wall, Full-Screen Stage,
/// Darkroom Grading Deck, and every secondary sheet.
public enum FolioChromeLayout {
    public static let topBarHeight: CGFloat = 52
    public static let horizontalPadding: CGFloat = 20
    public static let sheetCornerRadius: CGFloat = FolioRadius.sheet
    public static let topBarCircleSize: CGFloat = 36
    public static let sheetCloseCircleSize: CGFloat = 32
}

// MARK: - 3-Layer Physical Material & Darkroom Developing Components

/// Subtle 2% deterministic paper-fiber grain overlay (Layer 1: Paper). Zero disk IO, non-interactive.
public struct FolioPaperGrainOverlay: View {
    public let palette: DarkroomPalette

    public init(palette: DarkroomPalette) {
        self.palette = palette
    }

    public var body: some View {
        Canvas { ctx, size in
            guard size.width > 1, size.height > 1 else { return }
            let dotColor = palette.paperGrainDot
            var state: UInt64 = 0x517CC1B727220A95
            for _ in 0..<180 {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                let rx = Double((state >> 16) & 0xFFFF) / 65535.0
                state = state &* 6364136223846793005 &+ 1442695040888963407
                let ry = Double((state >> 16) & 0xFFFF) / 65535.0
                let d: CGFloat = (state & 1 == 0) ? 1.0 : 1.5
                let rect = CGRect(x: rx * size.width, y: ry * size.height, width: d, height: d)
                ctx.fill(Path(rect), with: .color(dotColor))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Lightweight darkroom film-developing waiting indicator replacing generic system `ProgressView()` spinners.
public struct FolioDarkroomDevelopingIndicator: View {
    public enum Style {
        case compact
        case standard
    }

    public let color: Color
    public var style: Style = .standard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: Int = 0

    public init(color: Color, style: Style = .standard) {
        self.color = color
        self.style = style
    }

    private var frameSize: CGSize {
        switch style {
        case .compact: return CGSize(width: 4, height: 6)
        case .standard: return CGSize(width: 6, height: 9)
        }
    }

    private var spacing: CGFloat {
        style == .compact ? 2.5 : 3.5
    }

    public var body: some View {
        HStack(spacing: spacing) {
            ForEach(0..<3, id: \.self) { idx in
                let active = reduceMotion ? (idx == 1) : (phase == idx)
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(color.opacity(active ? 0.96 : 0.26))
                    .frame(width: frameSize.width, height: frameSize.height)
                    .scaleEffect(y: active ? 1.12 : 0.88)
            }
        }
        .animation(reduceMotion ? .none : .easeInOut(duration: 0.28), value: phase)
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 280_000_000)
                guard !Task.isCancelled else { break }
                phase = (phase + 1) % 3
            }
        }
        .accessibilityHidden(true)
    }
}

/// Soft trailing (and optional leading) alpha fade mask so horizontal scroll strips never hard-clip mid-character.
public struct FolioHorizontalEdgeFade: ViewModifier {
    public var leadingFade: CGFloat
    public var trailingFade: CGFloat

    public init(leadingFade: CGFloat = 0, trailingFade: CGFloat = 20) {
        self.leadingFade = leadingFade
        self.trailingFade = trailingFade
    }

    public func body(content: Content) -> some View {
        content.mask(
            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let leadFrac = min(0.18, leadingFade / w)
                let trailFrac = min(0.18, trailingFade / w)
                LinearGradient(
                    stops: [
                        .init(color: leadFrac > 0 ? .clear : .black, location: 0),
                        .init(color: .black, location: leadFrac),
                        .init(color: .black, location: max(leadFrac, 1 - trailFrac)),
                        .init(color: trailFrac > 0 ? .clear : .black, location: 1),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
        )
    }
}

/// Measured content-height preference key for adaptive-height bottom sheets (zero `.medium` clipping!).
private struct FolioSheetHeightPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 1 {
            value = next
        }
    }
}

public extension View {
    /// Two-layer physical print shadow (Layer 2: crisp contact shadow + soft ambient lift).
    func folioPrintShadow(isDark: Bool) -> some View {
        self
            .shadow(
                color: Color.black.opacity(isDark ? 0.42 : 0.08),
                radius: 2.5,
                x: 0,
                y: 1.5
            )
            .shadow(
                color: Color.black.opacity(isDark ? 0.36 : 0.11),
                radius: 14,
                x: 0,
                y: 8
            )
    }

    /// Soft edge gradient fade for horizontal strips so labels/chips never shear mid-character.
    func folioHorizontalEdgeFade(leading: CGFloat = 0, trailing: CGFloat = 20) -> some View {
        modifier(FolioHorizontalEdgeFade(leadingFade: leading, trailingFade: trailing))
    }

    /// Reports intrinsic height upward for self-sizing editorial sheets.
    func folioMeasureSheetHeight(_ onHeightChange: @escaping (CGFloat) -> Void) -> some View {
        background(
            GeometryReader { geo in
                Color.clear
                    .preference(key: FolioSheetHeightPreferenceKey.self, value: geo.size.height)
            }
        )
        .onPreferenceChange(FolioSheetHeightPreferenceKey.self, perform: onHeightChange)
    }
}

/// Restrained frameless top-bar action glyph (`⋯`, info, close) inside a >=44x44pt hit target (zero heavy bordered circle).
public struct FolioTopBarCircleGlyph: View {
    public let systemName: String
    public let palette: DarkroomPalette
    public var iconSize: CGFloat = 17
    public var iconWeight: Font.Weight = .medium
    public var iconColor: Color? = nil
    public var hitAlignment: Alignment = .center

    public init(
        systemName: String,
        palette: DarkroomPalette,
        iconSize: CGFloat = 17,
        iconWeight: Font.Weight = .medium,
        iconColor: Color? = nil,
        hitAlignment: Alignment = .center
    ) {
        self.systemName = systemName
        self.palette = palette
        self.iconSize = iconSize
        self.iconWeight = iconWeight
        self.iconColor = iconColor
        self.hitAlignment = hitAlignment
    }

    public var body: some View {
        Image(systemName: systemName)
            .font(.system(size: iconSize, weight: iconWeight))
            .foregroundStyle(iconColor ?? palette.primaryText)
            .frame(width: 44, height: 44, alignment: hitAlignment)
            .contentShape(Rectangle())
    }
}

/// Frameless high-contrast editorial back action (`‹ 书架`) with >=44x44pt hit target (zero bordered white capsule).
public struct FolioTopBarBackCapsule: View {
    public let title: String
    public let palette: DarkroomPalette

    public init(title: String = "书架", palette: DarkroomPalette) {
        self.title = title
        self.palette = palette
    }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "chevron.backward")
                .font(.system(size: 14, weight: .semibold))
            Text(title)
                .font(FolioType.bodySemibold)
                .lineLimit(1)
        }
        .foregroundStyle(palette.primaryText)
        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Unified publication-style sheet header:
/// Songti editorial title + monospaced subtitle + borderless lightweight close button (`×`).
public struct FolioSheetHeader: View {
    public let title: String
    public var subtitle: String? = nil
    public var eyebrow: String? = nil
    public let palette: DarkroomPalette
    public var showDivider: Bool = false
    public let onDismiss: () -> Void
    @Environment(\.displayScale) private var displayScale

    public init(
        title: String,
        subtitle: String? = nil,
        eyebrow: String? = nil,
        palette: DarkroomPalette,
        showDivider: Bool = false,
        onDismiss: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.eyebrow = eyebrow
        self.palette = palette
        self.showDivider = showDivider
        self.onDismiss = onDismiss
    }

    private var hairline: CGFloat { 1.0 / max(1.0, displayScale) }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    if let eyebrow, !eyebrow.isEmpty {
                        Text(eyebrow)
                            .font(FolioType.monoSemibold)
                            .tracking(1.2)
                            .foregroundStyle(palette.copperAccent)
                            .lineLimit(1)
                    }
                    Text(title)
                        .font(FolioType.editorialTitle)
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(FolioType.mono)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
                .accessibilityIdentifier("folio_sheet_close_button")
            }
            .padding(.horizontal, FolioChromeLayout.horizontalPadding)
            .padding(.top, 18)
            .padding(.bottom, 10)
            .frame(minHeight: FolioChromeLayout.topBarHeight + 12)

            if showDivider {
                Rectangle()
                    .fill(palette.border.opacity(0.45))
                    .frame(height: hairline)
            }
        }
        .background(palette.canvas)
    }
}

public extension View {
    /// Applies unified Paper Day / Gallery Night sheet presentation chrome across every secondary sheet.
    func folioSheetChrome(
        palette: DarkroomPalette,
        detents: Set<PresentationDetent>,
        backgroundColor: Color? = nil
    ) -> some View {
        self
            .presentationDetents(detents)
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(FolioChromeLayout.sheetCornerRadius)
            .presentationBackground(backgroundColor ?? palette.canvas)
    }
}
#endif
