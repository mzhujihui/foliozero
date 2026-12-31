import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

#if canImport(Metal)
import Metal
#endif

#if canImport(UIKit)
import UIKit
#endif

/// Shared saliency-anchored aspect-fill geometry used identically by screen canvas and 2048px print export.
public enum SaliencyCropGeometry {
    /// Computes the draw rect (in top-left origin coordinates) for aspect-filling `imageSize` into `targetRect`,
    /// anchored around `saliencyBox` center without leaving empty margins.
    public static func aspectFillRect(
        imageSize: CGSize,
        targetRect: CGRect,
        saliencyBox: SaliencyBox?
    ) -> CGRect {
        let imgW = max(1, imageSize.width)
        let imgH = max(1, imageSize.height)
        let scale = max(targetRect.width / imgW, targetRect.height / imgH)
        let scaledW = imgW * scale
        let scaledH = imgH * scale

        let anchorX: CGFloat
        let anchorY: CGFloat
        if let box = saliencyBox,
           box.width > 0, box.height > 0,
           box.x.isFinite, box.y.isFinite, box.width.isFinite, box.height.isFinite
        {
            anchorX = CGFloat(min(1, max(0, box.x + box.width * 0.5)))
            anchorY = CGFloat(min(1, max(0, box.y + box.height * 0.5)))
        } else {
            anchorX = 0.5
            anchorY = 0.5
        }

        let rawOffsetX = targetRect.width * 0.5 - anchorX * scaledW
        let rawOffsetY = targetRect.height * 0.5 - anchorY * scaledH
        let clampedOffsetX = min(0, max(targetRect.width - scaledW, rawOffsetX))
        let clampedOffsetY = min(0, max(targetRect.height - scaledH, rawOffsetY))

        return CGRect(
            x: targetRect.minX + clampedOffsetX,
            y: targetRect.minY + clampedOffsetY,
            width: scaledW,
            height: scaledH
        )
    }

    /// Computes normalized top-left-origin offset fraction (0...1) for SwiftUI alignment positioning.
    public static func unitOffset(
        imageSize: CGSize,
        containerSize: CGSize,
        saliencyBox: SaliencyBox?
    ) -> CGSize {
        guard containerSize.width > 0, containerSize.height > 0 else { return .zero }
        let target = CGRect(origin: .zero, size: containerSize)
        let draw = aspectFillRect(imageSize: imageSize, targetRect: target, saliencyBox: saliencyBox)
        let centerOffsetX = draw.midX - target.midX
        let centerOffsetY = draw.midY - target.midY
        return CGSize(width: centerOffsetX, height: centerOffsetY)
    }

    /// Unified hero cover height-to-width ratio shared 1:1 between EditorialCanvasView and
    /// DarkroomRenderer.exportEditorialPoster2048 so landscape/banner and contact layouts match exactly.
    public static func heroAspectHeightFactor(
        naturalRatio: CGFloat,
        style: NarrativeStyle
    ) -> CGFloat {
        let safeRatio = max(0.35, min(3.0, naturalRatio))
        if style == .cinematicContact {
            // Unified 16:11 cinematic contact header ratio across screen & 2048px export
            return 0.6875
        }
        if safeRatio < 0.95 {
            // Portrait hero: blueprint 1:1.105 (1800 x 1990)
            return 1.105
        }
        // Landscape / banner hero: preserve natural aspect ratio clamped to [1.25, 1.85]
        let clampedRatio = max(1.25, min(1.85, safeRatio))
        return 1.0 / clampedRatio
    }
}

/// Single-instance Metal-backed CoreImage Darkroom Renderer & 2048px Editorial Poster Compositor.
public final class DarkroomRenderer: @unchecked Sendable {
    public static let shared = DarkroomRenderer()

    public enum ExportError: Error, LocalizedError, Equatable {
        case noEligibleFrames
        case missingAsset(String)
        case canvasTooTall(Int)
        case contextAllocationFailed
        case pngEncodingFailed

        public var errorDescription: String? {
            switch self {
            case .noEligibleFrames:
                return fzL("renderer.error.no_frames")
            case .missingAsset(let token):
                return fzL("renderer.error.missing_file", token)
            case .canvasTooTall(let height):
                return fzL("renderer.error.too_tall", height)
            case .contextAllocationFailed:
                return fzL("renderer.error.canvas")
            case .pngEncodingFailed:
                return fzL("renderer.error.encode")
            }
        }
    }

    public static let displayP3ColorSpace: CGColorSpace = {
        CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
    }()

    public let ciContext: CIContext
    private let softwareCIContext: CIContext
    public let usesMetal: Bool
    private let grainBaseTile: CIImage?
    private let exportLock = NSLock()
    private var memoryWarningObservers: [NSObjectProtocol] = []
    private let statsLock = NSLock()
    private var _memoryWarningFlushCount: Int = 0

    private init() {
        let p3 = Self.displayP3ColorSpace
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) as Any
        self.softwareCIContext = CIContext(options: [
            .workingColorSpace: srgb,
            .outputColorSpace: p3,
            .cacheIntermediates: false,
            .useSoftwareRenderer: true,
        ])
        #if canImport(Metal)
        if let device = MTLCreateSystemDefaultDevice() {
            self.ciContext = CIContext(mtlDevice: device, options: [
                .workingColorSpace: srgb,
                .outputColorSpace: p3,
                .cacheIntermediates: true,
                .useSoftwareRenderer: false,
            ])
            self.usesMetal = true
        } else {
            self.ciContext = CIContext(options: [
                .workingColorSpace: srgb,
                .outputColorSpace: p3,
                .cacheIntermediates: true,
            ])
            self.usesMetal = false
        }
        #else
        self.ciContext = CIContext(options: [
            .workingColorSpace: srgb,
            .outputColorSpace: p3,
            .cacheIntermediates: true,
        ])
        self.usesMetal = false
        #endif

        // Pre-bake a single deterministic monochrome grain tile on software CIContext (safe even before foreground active)
        // so sliders never flicker across frames and grain scale stays consistent across 512 / 1024 / 2048 render tiers.
        if let random = CIFilter(name: "CIRandomGenerator")?.outputImage,
           let mono = CIFilter(name: "CIColorMonochrome")
        {
            let tileRect = CGRect(x: 0, y: 0, width: 512, height: 512)
            mono.setValue(random.cropped(to: tileRect), forKey: kCIInputImageKey)
            mono.setValue(CIColor(red: 0.5, green: 0.5, blue: 0.5), forKey: kCIInputColorKey)
            mono.setValue(1.0, forKey: kCIInputIntensityKey)
            if let gray = mono.outputImage,
               let tileCG = softwareCIContext.createCGImage(gray, from: tileRect)
            {
                self.grainBaseTile = CIImage(cgImage: tileCG)
            } else {
                self.grainBaseTile = nil
            }
        } else {
            self.grainBaseTile = nil
        }

        #if canImport(UIKit)
        self.memoryWarningObservers.append(
            NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.clearMemoryCaches()
            }
        )
        #endif
        self.memoryWarningObservers.append(
            NotificationCenter.default.addObserver(
                forName: .folioZeroMemoryWarning,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.clearMemoryCaches()
            }
        )
    }

    deinit {
        for observer in memoryWarningObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public var memoryWarningFlushCountForTesting: Int {
        statsLock.lock()
        defer { statsLock.unlock() }
        return _memoryWarningFlushCount
    }

    /// Releases CoreImage intermediate buffers on OS memory pressure.
    public func clearMemoryCaches() {
        ciContext.clearCaches()
        softwareCIContext.clearCaches()
        statsLock.lock()
        _memoryWarningFlushCount &+= 1
        statsLock.unlock()
    }

    /// Background-safe bitmap render helper (used by OnDevicePhotoAnalyzer histogram/average queries).
    public func renderToBitmap(
        _ image: CIImage,
        toBitmap data: UnsafeMutableRawPointer,
        rowBytes: Int,
        bounds: CGRect,
        format: CIFormat,
        colorSpace: CGColorSpace?
    ) {
        if FolioGPUBackgroundGate.shared.canSubmitMetalWork {
            if usesMetal {
                FolioGPUBackgroundGate.shared.recordMetalSubmission()
            }
            ciContext.render(image, toBitmap: data, rowBytes: rowBytes, bounds: bounds, format: format, colorSpace: colorSpace)
        } else {
            softwareCIContext.render(image, toBitmap: data, rowBytes: rowBytes, bounds: bounds, format: format, colorSpace: colorSpace)
        }
    }

    private func makeGradedCGImage(_ image: CIImage, from extent: CGRect) -> CGImage? {
        if FolioGPUBackgroundGate.shared.canSubmitMetalWork {
            if usesMetal {
                FolioGPUBackgroundGate.shared.recordMetalSubmission()
            }
            if let gpu = ciContext.createCGImage(
                image,
                from: extent,
                format: .RGBA8,
                colorSpace: Self.displayP3ColorSpace
            ) {
                return gpu
            }
        }
        return softwareCIContext.createCGImage(
            image,
            from: extent,
            format: .RGBA8,
            colorSpace: Self.displayP3ColorSpace
        )
    }

    // MARK: - Real-Time CoreImage Grading Pipeline

    public func renderGradedCGImage(
        source: CGImage,
        grade: ManualGrade?,
        isMonochrome: Bool = false,
        filmLUT: ArtboardFilmLUT? = nil,
        filmIntensityScale: Double = 1.0,
        cacheKeyPrefix: String = "darkroom_moments"
    ) -> CGImage {
        let clampedScale = max(0.0, min(1.0, filmIntensityScale))
        // W2-3: Apply unified 33^3 Display-P3 film LUT via ArtboardNativeRenderer so Poster, Multi-Page Deck & Moments Grid share identical color science!
        var base = source
        if let filmLUT, clampedScale > 0.001, !isMonochrome || filmLUT == .fz05DarkroomMono {
            let stock = RealPhotoArtboardEngine.filmStock(for: filmLUT, isDarkroom: false)
            // `clampedScale` is already the resolved effective LUT mix (`0.0...1.0`) matching Poster & Multi-Page Deck,
            // so pass it once as `lutIntensity` with `lutStrengthScale = 1.0` (never double-multiply by `stock.intensity`).
            let opticalScale = stock.intensity > 1e-4 ? min(1.25, clampedScale / stock.intensity) : clampedScale
            let artboardGrade = ArtboardPhotoGrade(
                lut: filmLUT,
                lutIntensity: clampedScale,
                lutStrengthScale: 1.0,
                proMistBloom: stock.proMistBloom * opticalScale,
                agxRollOff: stock.agxRollOff
            )
            let contentFP = ArtboardNativeRenderer.imageContentFingerprint(for: source)
            base = ArtboardNativeRenderer.shared.applyGrade(
                artboardGrade,
                to: source,
                cacheKeyPrefix: "\(cacheKeyPrefix)|\(contentFP)|\(filmLUT.rawValue)|\(Int((clampedScale * 100).rounded()))"
            )
        }
        let hasGrade = grade.map { !$0.isNeutral } ?? false
        guard hasGrade || isMonochrome else {
            return base
        }
        let clamped = grade.map { GradingEngine.clampGrade($0) } ?? .neutral
        var current = CIImage(cgImage: base)
        let extent = current.extent

        // 1. Exposure adjustment (optional)
        if let ev = clamped.exposureEv, abs(ev) > 0.001,
           let expFilter = CIFilter(name: "CIExposureAdjust")
        {
            expFilter.setValue(current, forKey: kCIInputImageKey)
            expFilter.setValue(ev, forKey: kCIInputEVKey)
            if let out = expFilter.outputImage {
                current = out
            }
        }

        // 2. White Balance Temperature (CITemperatureAndTint)
        if clamped.tempDeltaK != 0,
           let tempFilter = CIFilter(name: "CITemperatureAndTint")
        {
            let targetKelvin = max(2500.0, min(11500.0, 6500.0 - Double(clamped.tempDeltaK) * 1.15))
            tempFilter.setValue(current, forKey: kCIInputImageKey)
            tempFilter.setValue(CIVector(x: 6500, y: 0), forKey: "inputNeutral")
            tempFilter.setValue(CIVector(x: CGFloat(targetKelvin), y: 0), forKey: "inputTargetNeutral")
            if let out = tempFilter.outputImage {
                current = out
            }
        }

        // 3. Contrast & saturation (or full Silver Mono desaturation before grain)
        if abs(clamped.contrast) > 0.001 || clamped.fade > 0.001 || isMonochrome,
           let colorControls = CIFilter(name: "CIColorControls")
        {
            let contrastVal = 1.0 + clamped.contrast * 0.45
            let saturationVal = isMonochrome ? 0.0 : max(0.75, 1.0 - clamped.fade * 0.16)
            colorControls.setValue(current, forKey: kCIInputImageKey)
            colorControls.setValue(contrastVal, forKey: kCIInputContrastKey)
            colorControls.setValue(saturationVal, forKey: kCIInputSaturationKey)
            if let out = colorControls.outputImage {
                current = out
            }
        }

        // 4. Matte Film Fade (shadow black-point lift via CIToneCurve)
        if clamped.fade > 0.001,
           let toneCurve = CIFilter(name: "CIToneCurve")
        {
            let lift = CGFloat(clamped.fade * 0.14)
            toneCurve.setValue(current, forKey: kCIInputImageKey)
            toneCurve.setValue(CIVector(x: 0.0, y: lift), forKey: "inputPoint0")
            toneCurve.setValue(CIVector(x: 0.25, y: 0.25 + lift * 0.45), forKey: "inputPoint1")
            toneCurve.setValue(CIVector(x: 0.5, y: 0.5), forKey: "inputPoint2")
            toneCurve.setValue(CIVector(x: 0.75, y: 0.75 - lift * 0.1), forKey: "inputPoint3")
            toneCurve.setValue(CIVector(x: 1.0, y: 1.0 - lift * 0.15), forKey: "inputPoint4")
            if let out = toneCurve.outputImage {
                current = out
            }
        }

        // 5. Organic 35mm Film Grain (first non-zero 1% step genuinely takes effect; resolution-proportional & flicker-free)
        if clamped.grain > 0.001,
           let alphaMatrix = CIFilter(name: "CIColorMatrix"),
           let blend = CIFilter(name: "CISoftLightBlendMode")
        {
            let noiseImage: CIImage?
            if let baseTile = grainBaseTile {
                let scaleFactor = max(0.5, extent.width / 1024.0)
                let tiled = baseTile
                    .applyingFilter("CIAffineTile")
                    .transformed(by: CGAffineTransform(scaleX: scaleFactor, y: scaleFactor))
                    .cropped(to: extent)
                noiseImage = tiled
            } else if let random = CIFilter(name: "CIRandomGenerator")?.outputImage,
                      let mono = CIFilter(name: "CIColorMonochrome")
            {
                mono.setValue(random.cropped(to: extent), forKey: kCIInputImageKey)
                mono.setValue(CIColor(red: 0.5, green: 0.5, blue: 0.5), forKey: kCIInputColorKey)
                mono.setValue(1.0, forKey: kCIInputIntensityKey)
                noiseImage = mono.outputImage
            } else {
                noiseImage = nil
            }

            if let grayNoise = noiseImage {
                let alpha = CGFloat(min(0.45, max(0.015, clamped.grain * 0.38)))
                alphaMatrix.setValue(grayNoise, forKey: kCIInputImageKey)
                alphaMatrix.setValue(CIVector(x: 0, y: 0, z: 0, w: alpha), forKey: "inputAVector")
                if let subtleNoise = alphaMatrix.outputImage {
                    blend.setValue(subtleNoise, forKey: kCIInputImageKey)
                    blend.setValue(current, forKey: kCIInputBackgroundImageKey)
                    if let out = blend.outputImage {
                        current = out.cropped(to: extent)
                    }
                }
            }
        }

        return makeGradedCGImage(current, from: extent) ?? source
    }

    #if canImport(UIKit)
    public func renderGradedUIImage(
        for assetToken: String,
        grade: ManualGrade?,
        isMonochrome: Bool = false,
        tier: AssetRenderTier = .display,
        filmLUT: ArtboardFilmLUT? = nil,
        filmIntensityScale: Double = 1.0,
        assetStore: LocalAssetStore = .shared
    ) -> UIImage? {
        guard let source = assetStore.loadDownsampledCGImage(for: assetToken, tier: tier) else {
            return nil
        }
        let graded = renderGradedCGImage(
            source: source,
            grade: grade,
            isMonochrome: isMonochrome,
            filmLUT: filmLUT,
            filmIntensityScale: filmIntensityScale,
            cacheKeyPrefix: "moments_ui|\(assetToken)|\(tier.rawValue)"
        )
        return UIImage(cgImage: graded)
    }
    #endif

    // MARK: - Lightweight Read-Only PrintPlan (Single Source of Truth Between Canvas & Print)

    public struct PrintFrameItem: Sendable, Equatable {
        public let frame: SemanticFrame
        public let isMonochrome: Bool
        public let caption: String?
        public let metaLabel: String?

        public init(
            frame: SemanticFrame,
            isMonochrome: Bool = false,
            caption: String? = nil,
            metaLabel: String? = nil
        ) {
            self.frame = frame
            self.isMonochrome = isMonochrome
            self.caption = caption
            self.metaLabel = metaLabel
        }
    }

    public enum PrintBlock: Sendable, Equatable {
        case hero(frame: PrintFrameItem, title: String, subtitle: String?, issueLabel: String)
        case palette(hexes: [String])
        case editorialNote(kicker: String?, headline: String?, body: String, centered: Bool)
        case split(items: [PrintFrameItem], caption: String?, isMinimal: Bool)
        case divider(label: String, timeBucket: String?)
        case contactSheet(frames: [PrintFrameItem], maxVisible: Int)
    }

    public struct PrintPlan: Sendable, Equatable {
        public let issueLabel: String
        public let narrativeStyle: NarrativeStyle
        public let isDarkTheme: Bool
        public let paperTheme: AmbientPaperTheme
        public let blocks: [PrintBlock]
        public let includedFrameCount: Int
        public let totalEligibleCount: Int

        public init(
            issueLabel: String,
            narrativeStyle: NarrativeStyle,
            isDarkTheme: Bool,
            paperTheme: AmbientPaperTheme? = nil,
            blocks: [PrintBlock],
            includedFrameCount: Int,
            totalEligibleCount: Int
        ) {
            self.issueLabel = issueLabel
            self.narrativeStyle = narrativeStyle
            let resolvedPaper = paperTheme ?? (isDarkTheme ? .deepIndigoDarkroom : .warmRicePaper)
            self.paperTheme = resolvedPaper
            self.isDarkTheme = resolvedPaper.isDark
            self.blocks = blocks
            self.includedFrameCount = includedFrameCount
            self.totalEligibleCount = totalEligibleCount
        }

        /// Returns all visible text strings that will be drawn onto the 2048px poster export.
        /// Used by tests to verify zero brand watermarks, zero forbidden jargon, and zero leaked fake times.
        public var renderedTextFragments: [String] {
            var texts: [String] = []
            for block in blocks {
                switch block {
                case .hero(_, let title, let subtitle, _):
                    if !title.isEmpty { texts.append(title) }
                    if let subtitle, !subtitle.isEmpty { texts.append(subtitle) }
                case .editorialNote(let kicker, let headline, let body, _):
                    if let kicker, !kicker.isEmpty { texts.append(kicker) }
                    if let headline, !headline.isEmpty { texts.append(headline) }
                    if !body.isEmpty { texts.append(body) }
                case .split(let items, let caption, _):
                    if let caption, !caption.isEmpty { texts.append(caption) }
                    for item in items {
                        if let c = item.caption, !c.isEmpty { texts.append(c) }
                        if let m = item.metaLabel, !m.isEmpty { texts.append(m) }
                    }
                case .divider(let label, let timeBucket):
                    if !label.isEmpty { texts.append(label) }
                    if let timeBucket, !timeBucket.isEmpty { texts.append(timeBucket) }
                case .contactSheet(let frames, _):
                    for (idx, item) in frames.enumerated() {
                        texts.append(String(format: "%02d · %@", idx + 1, item.frame.sceneCategory.displayName))
                    }
                case .palette:
                    break
                }
            }
            return texts
        }

        /// Resolves the validated A2UI component tree in exact visual order against the committed snapshot.
        /// Paper theme is strictly derived from CollectionStyleDNA (decoupled from device dark/light mode).
        public static func build(
            from snapshot: FolioSnapshot,
            isDarkTheme: Bool = false,
            paperTheme: AmbientPaperTheme? = nil
        ) -> PrintPlan {
            let resolvedPaper = paperTheme ?? snapshot.computedStyleDNA().paperTheme
            let eligible = snapshot.eligibleFrames
            let frameMap = Dictionary(uniqueKeysWithValues: eligible.map { ($0.assetToken, $0) })
            let indexMap = Dictionary(uniqueKeysWithValues: eligible.enumerated().map { ($0.element.assetToken, $0.offset + 1) })
            let mono = snapshot.monochromeAssets
            let hasAnyReliableTime = snapshot.isBuiltInDemo
                || eligible.contains { snapshot.frameLocalMetadata[$0.assetToken]?.hasReliableCaptureTime == true }

            var blocks: [PrintBlock] = []
            var visited = Set<String>()
            var uniqueTokens = Set<String>()
            var resolvedIssueLabel = fzL("social.count_curated", eligible.count)

            func makeItem(_ token: String, caption: String? = nil) -> PrintFrameItem? {
                guard let frame = frameMap[token] else { return nil }
                uniqueTokens.insert(token)
                let idx = indexMap[token] ?? 1
                let meta = String(format: "%02d · %@", idx, frame.sceneCategory.displayName)
                let cleanCap = sanitizeItemCaptionForPrint(
                    caption,
                    frame: frame,
                    metadata: snapshot.frameLocalMetadata[token],
                    isDemo: snapshot.isBuiltInDemo
                )
                return PrintFrameItem(
                    frame: frame,
                    isMonochrome: mono.contains(token),
                    caption: cleanCap,
                    metaLabel: meta
                )
            }

            func traverse(_ nodeId: String) {
                guard visited.insert(nodeId).inserted,
                      let node = snapshot.components[nodeId],
                      let name = node.componentName,
                      CatalogRegistry.isAllowedEditorialComponent(name)
                else {
                    return
                }

                switch name {
                case "HeroSpread":
                    let token = node.props["assetToken"]?.stringValue ?? snapshot.coverAssetToken ?? eligible.first?.assetToken ?? ""
                    let rawTitle = node.props["title"]?.stringValue ?? snapshot.title
                    let title = sanitizeTitleForPrint(rawTitle, eligibleCount: eligible.count, isDemo: snapshot.isBuiltInDemo)
                    let rawSubtitle = node.props["subtitle"]?.stringValue
                    let cleanSubtitle = sanitizeSubtitleForPrint(rawSubtitle)
                    let issue = fzL("social.count_curated", eligible.count)
                    resolvedIssueLabel = issue
                    if let item = makeItem(token) {
                        blocks.append(.hero(frame: item, title: title, subtitle: cleanSubtitle, issueLabel: issue))
                    }

                case "PaletteStrip":
                    let hexes = resolvePalette(props: node.props, snapshot: snapshot)
                    if !hexes.isEmpty {
                        blocks.append(.palette(hexes: Array(hexes.prefix(5))))
                    }

                case "EditorialNote":
                    let body = node.props["body"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let isInstructionalNoise = body.contains("放大页边距，减少多余装饰")
                        || body.contains("收起多余文字、放大四周留白")
                    if !body.isEmpty && !isInstructionalNoise {
                        let rawKicker = node.props["kicker"]?.stringValue
                        let cleanKicker = sanitizeKickerForPrint(rawKicker)
                        blocks.append(.editorialNote(
                            kicker: cleanKicker,
                            headline: node.props["headline"]?.stringValue,
                            body: body,
                            centered: node.props["align"]?.stringValue == "center"
                        ))
                    }

                case "SplitSpread":
                    let rawItems = node.props["items"]?.arrayValue ?? []
                    var resolvedItems: [PrintFrameItem] = []
                    for raw in rawItems {
                        if let token = raw["assetToken"]?.stringValue,
                           let item = makeItem(token, caption: raw["caption"]?.stringValue)
                        {
                            resolvedItems.append(item)
                        }
                    }
                    if !resolvedItems.isEmpty {
                        let cap = sanitizeCaptionForPrint(node.props["caption"]?.stringValue, isDemo: snapshot.isBuiltInDemo)
                        let isMinimal = node.props["layout"]?.stringValue == "minimal_framed"
                            || snapshot.narrativeStyle == .minimalWhitespace
                        blocks.append(.split(items: resolvedItems, caption: cap, isMinimal: isMinimal))
                    }

                case "SectionDivider":
                    let rawLabel = node.props["label"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let cleanLabel = sanitizeDividerLabelForPrint(rawLabel, isDemo: snapshot.isBuiltInDemo)
                    let rawTime = node.props["timeBucket"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let cleanTime: String? = {
                        guard hasAnyReliableTime, let rawTime, !rawTime.isEmpty, rawTime.lowercased() != "unknown" else {
                            return nil
                        }
                        return rawTime
                    }()
                    if !cleanLabel.isEmpty {
                        blocks.append(.divider(label: cleanLabel, timeBucket: cleanTime))
                    }

                case "FilmStrip":
                    if eligible.count > 1 {
                        let maxVisible = max(1, min(12, node.props["maxVisible"]?.intValue ?? 12))
                        let stripItems = eligible.prefix(maxVisible).compactMap { makeItem($0.assetToken) }
                        if stripItems.count > 1 {
                            blocks.append(.contactSheet(frames: stripItems, maxVisible: maxVisible))
                        }
                    }

                case "GradeStrategyCard":
                    // Interactive grading strategy card never prints on the gallery poster.
                    break

                default:
                    break
                }

                for childId in node.childIds {
                    traverse(childId)
                }
            }

            if snapshot.components[snapshot.rootComponentId] != nil {
                traverse(snapshot.rootComponentId)
            }

            return PrintPlan(
                issueLabel: resolvedIssueLabel,
                narrativeStyle: snapshot.narrativeStyle,
                isDarkTheme: resolvedPaper.isDark,
                paperTheme: resolvedPaper,
                blocks: blocks,
                includedFrameCount: uniqueTokens.count,
                totalEligibleCount: eligible.count
            )
        }

        private static func resolvePalette(props: [String: JSONValue], snapshot: FolioSnapshot) -> [String] {
            if let path = props["palettePath"]?.stringValue,
               let arr = snapshot.dataModel.value(atPointer: path)?.arrayValue
            {
                let hexes = arr.compactMap(\.stringValue).filter(PrivacyFirewall.isValidHexColor)
                if !hexes.isEmpty { return hexes }
            }
            return snapshot.palette.filter(PrivacyFirewall.isValidHexColor)
        }

        private static func sanitizeTitleForPrint(_ raw: String, eligibleCount: Int, isDemo: Bool) -> String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return isDemo ? BuiltInFixtures.defaultDemoTitle : fzL("store.default.issue_title") }
            if trimmed == "35mm 接触印相" {
                return isDemo ? BuiltInFixtures.defaultDemoTitle : fzL("social.group_curated", eligibleCount)
            }
            if !isDemo && (trimmed == "午后杉木与斜阳" || trimmed == BuiltInFixtures.defaultDemoTitle || trimmed == "精选摄影集") {
                return fzL("store.default.issue_title")
            }
            return trimmed
        }

        private static func sanitizeKickerForPrint(_ raw: String?) -> String? {
            guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                return nil
            }
            if text.uppercased() == "MINIMAL EDIT" { return nil }
            return text
        }

        private static func sanitizeDividerLabelForPrint(_ raw: String, isDemo: Bool) -> String {
            if raw.contains("接触印相") { return fzL("canvas.section.details") }
            if raw == "01 / 留白序章" { return isDemo ? fzL("canvas.section.dawn_to_night") : fzL("canvas.section.curated") }
            if raw.uppercased().contains("ACT II") { return fzL("canvas.section.rainy_night") }
            return raw
        }

        private static func sanitizeSubtitleForPrint(_ raw: String?) -> String? {
            guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                return nil
            }
            let technicalMarkers = ["端侧已折叠", "端侧已筛选", "连拍重复", "运动模糊", "已 100% 保留", "零像素外发", "35mm", "胶片精选"]
            if technicalMarkers.contains(where: { text.contains($0) }) {
                return nil
            }
            return text
        }

        private static func sanitizeItemCaptionForPrint(
            _ raw: String?,
            frame: SemanticFrame,
            metadata: FrameLocalMetadata?,
            isDemo: Bool
        ) -> String? {
            guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                return nil
            }
            if text.lowercased().contains("unknown") {
                return frame.sceneCategory.displayName
            }
            if !isDemo && metadata?.hasReliableCaptureTime != true && text.contains("·") && text.contains(":") {
                return frame.sceneCategory.displayName
            }
            return text
        }

        private static func sanitizeCaptionForPrint(_ raw: String?, isDemo: Bool) -> String? {
            guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                return nil
            }
            if text.contains("原图 0 字节外发") || text.contains("Vision 显著性") {
                return nil
            }
            if !isDemo && (text.contains("清水混凝土") || text.contains("手冲杯沿")) {
                return nil
            }
            return text
        }
    }

    // MARK: - 2048px Offline Editorial Long-Poster Compositor

    public struct ExportConfiguration: Sendable {
        public let title: String
        public let subtitle: String
        public let issueLabel: String
        public let editorialNote: String
        public let paletteHexes: [String]
        public let frames: [SemanticFrame]
        public let isDarkTheme: Bool
        public let printPlan: PrintPlan?
        public let filmLUT: ArtboardFilmLUT?
        public let filmIntensityScale: Double

        public init(
            title: String,
            subtitle: String,
            issueLabel: String,
            editorialNote: String,
            paletteHexes: [String],
            frames: [SemanticFrame],
            isDarkTheme: Bool,
            printPlan: PrintPlan? = nil,
            filmLUT: ArtboardFilmLUT? = nil,
            filmIntensityScale: Double = 1.0
        ) {
            self.title = title
            self.subtitle = subtitle
            self.issueLabel = issueLabel
            self.editorialNote = editorialNote
            self.paletteHexes = paletteHexes
            self.frames = frames
            self.isDarkTheme = isDarkTheme
            self.printPlan = printPlan
            self.filmLUT = filmLUT
            self.filmIntensityScale = filmIntensityScale
        }
    }

    public struct ExportResult: Sendable {
        public let pngData: Data
        public let fileURL: URL
        public let pixelWidth: Int
        public let pixelHeight: Int
        public let includedFrameCount: Int
        public let totalEligibleCount: Int

        public init(
            pngData: Data,
            fileURL: URL,
            pixelWidth: Int,
            pixelHeight: Int,
            includedFrameCount: Int = 0,
            totalEligibleCount: Int = 0
        ) {
            self.pngData = pngData
            self.fileURL = fileURL
            self.pixelWidth = pixelWidth
            self.pixelHeight = pixelHeight
            self.includedFrameCount = includedFrameCount
            self.totalEligibleCount = totalEligibleCount
        }
    }

    /// Preflight height estimate for 2048px long posters so UI can warn or recommend pagination before allocating RAM.
    public struct LongPosterPreflight: Sendable, Equatable {
        public let estimatedRawHeight: Int
        public let safeHeightCeiling: Int
        public let hardHeightCeiling: Int
        public let willDownscale: Bool
        public let exceedsHardCeiling: Bool
        public let recommendedSlideCount: Int

        public init(
            estimatedRawHeight: Int,
            safeHeightCeiling: Int = 14_000,
            hardHeightCeiling: Int = 24_000,
            recommendedSlideCount: Int
        ) {
            self.estimatedRawHeight = estimatedRawHeight
            self.safeHeightCeiling = safeHeightCeiling
            self.hardHeightCeiling = hardHeightCeiling
            self.willDownscale = estimatedRawHeight > safeHeightCeiling && estimatedRawHeight <= hardHeightCeiling
            self.exceedsHardCeiling = estimatedRawHeight > hardHeightCeiling
            self.recommendedSlideCount = min(EditorialCarouselPlanner.maxSlideCount, max(1, recommendedSlideCount))
        }
    }

    public func estimateLongPosterPreflight(
        plan: PrintPlan,
        assetStore: LocalAssetStore = .shared
    ) -> LongPosterPreflight {
        let contentWidth: CGFloat = 1800
        var cursorY: CGFloat = 172
        for block in plan.blocks {
            switch block {
            case .hero(let item, _, let subtitle, _):
                let naturalSize = assetStore.pixelDimensions(for: item.frame.assetToken) ?? CGSize(width: 864, height: 1152)
                let naturalRatio = naturalSize.width / max(1, naturalSize.height)
                let heightFactor = SaliencyCropGeometry.heroAspectHeightFactor(
                    naturalRatio: naturalRatio,
                    style: plan.narrativeStyle
                )
                cursorY += evenPixel(contentWidth * heightFactor) + 72 + 154
                if let subtitle, !subtitle.isEmpty { cursorY += 86 }
                cursorY += 64
            case .palette:
                cursorY += 48 + 120
            case .editorialNote(let kicker, let headline, _, _):
                cursorY += 24 + (kicker == nil ? 0 : 60) + (headline == nil ? 0 : 110) + 144 + 104
            case .split(let items, _, let isMinimal):
                let inset: CGFloat = isMinimal ? 64 : 0
                let usableW = contentWidth - inset * 2
                let gap: CGFloat = 40
                let leftW = floor((usableW - gap) * 0.60)
                let leftH = evenPixel(leftW * (4.0 / 3.0))
                let pairCount = items.count / 2
                let remainder = items.count % 2
                cursorY += CGFloat(pairCount) * (leftH + 104)
                if remainder == 1 {
                    cursorY += evenPixel(usableW * 0.66) + 180
                }
            case .divider:
                cursorY += 54 + 48
            case .contactSheet(let frames, _):
                let rows = max(1, Int(ceil(Double(frames.count) / 4.0)))
                cursorY += CGFloat(rows) * 448 + CGFloat(max(0, rows - 1)) * 32 + 96
            }
        }
        let rawTotalHeight = Int(ceil(cursorY + 48 + 128))
        let recSlides = max(1, min(EditorialCarouselPlanner.maxSlideCount, Int(ceil(Double(plan.totalEligibleCount) * 0.65))))
        return LongPosterPreflight(
            estimatedRawHeight: rawTotalHeight,
            recommendedSlideCount: recSlides
        )
    }

    /// Renders a genuine 2048px-wide museum-grade editorial long poster with Core Text two-pass typography.
    public func exportEditorialPoster2048(
        config: ExportConfiguration,
        assetStore: LocalAssetStore = .shared,
        onBlockRendered: ((Int, Int) -> Void)? = nil
    ) throws -> ExportResult {
        try Task.checkCancellation()
        try FolioGPUBackgroundGate.shared.requireForegroundForMetalExport(stage: fzL("gpu.stage.strip"))

        exportLock.lock()
        defer { exportLock.unlock() }

        try Task.checkCancellation()
        try FolioGPUBackgroundGate.shared.requireForegroundForMetalExport(stage: fzL("gpu.stage.strip"))

        let plan = config.printPlan ?? fallbackPrintPlan(from: config)
        guard plan.totalEligibleCount > 0, !plan.blocks.isEmpty else {
            throw ExportError.noEligibleFrames
        }

        // Pre-validate every referenced image exists before allocating bitmap canvas.
        for token in referencedTokens(in: plan) {
            guard assetStore.hasAsset(for: token) else {
                throw ExportError.missingAsset(token)
            }
        }

        let width: CGFloat = 2048
        let margin: CGFloat = 124
        let contentWidth: CGFloat = 1800 // 2048 - 124 * 2
        let paper = plan.paperTheme

        // Paper & ink strictly derived from CollectionStyleDNA.paperTheme (decoupled from device dark/light mode)
        let bgColor = Self.cgColor(fromHex: paper.canvasHex)
        let primaryInk = Self.cgColor(fromHex: paper.primaryInkHex)
        let secondaryInk = Self.cgColor(fromHex: paper.secondaryInkHex)
        let hairlineInk = Self.cgColor(fromHex: paper.borderHex)

        // MARK: Pass 1 - Measure every layout block with real Core Text glyph metrics
        struct MeasuredHero {
            let imageRect: CGRect
            let titleAttr: NSAttributedString
            let titleRect: CGRect
            let subtitleAttr: NSAttributedString?
            let subtitleRect: CGRect?
            let frame: PrintFrameItem
        }

        struct MeasuredSplitPair {
            let leftRect: CGRect
            let leftItem: PrintFrameItem
            let rightRect: CGRect?
            let rightItem: PrintFrameItem?
            let captionAttr: NSAttributedString?
            let captionRect: CGRect?
            let metaAttr: NSAttributedString?
            let metaRect: CGRect?
        }

        struct MeasuredNote {
            let kickerAttr: NSAttributedString?
            let kickerRect: CGRect?
            let headlineAttr: NSAttributedString?
            let headlineRect: CGRect?
            let bodyAttr: NSAttributedString
            let bodyRect: CGRect
        }

        struct MeasuredDivider {
            let y: CGFloat
            let labelAttr: NSAttributedString
            let labelWidth: CGFloat
            let timeAttr: NSAttributedString?
            let timeWidth: CGFloat
        }

        struct MeasuredContactSheet {
            let originY: CGFloat
            let rows: [[PrintFrameItem]]
            let cellWidth: CGFloat
            let imageHeight: CGFloat
            let rowHeight: CGFloat
            let gap: CGFloat
            let rowSpacing: CGFloat
        }

        enum LayoutDrawOp {
            case hero(MeasuredHero)
            case palette(rect: CGRect, hexes: [String])
            case note(MeasuredNote)
            case splitPairs([MeasuredSplitPair])
            case divider(MeasuredDivider)
            case contactSheet(MeasuredContactSheet)
        }

        var drawOps: [LayoutDrawOp] = []
        var cursorY: CGFloat = 172 // Clean top margin (112) + subtle 2px hairline (124) + breathing room (48) -> zero brand watermark

        for block in plan.blocks {
            switch block {
            case .hero(let item, let title, let subtitle, _):
                let naturalSize = assetStore.pixelDimensions(for: item.frame.assetToken) ?? CGSize(width: 864, height: 1152)
                let naturalRatio = naturalSize.width / max(1, naturalSize.height)
                let heightFactor = SaliencyCropGeometry.heroAspectHeightFactor(
                    naturalRatio: naturalRatio,
                    style: plan.narrativeStyle
                )
                let heroH: CGFloat = evenPixel(contentWidth * heightFactor)

                let imageRect = CGRect(x: margin, y: cursorY, width: contentWidth, height: heroH)
                cursorY += heroH + 72

                // Title measurement: try 116px first; shrink down to 96px if >2 lines, then wrap naturally.
                var titleSize: CGFloat = 116
                var titleAttr = makeEditorialAttributedString(
                    title,
                    fontSize: titleSize,
                    lineHeight: 154,
                    tracking: 1.0,
                    color: primaryInk,
                    style: .chineseSerifPreferred
                )
                var measuredTitleH = measureTextHeight(titleAttr, width: contentWidth)
                if measuredTitleH > 165 {
                    titleSize = 96
                    titleAttr = makeEditorialAttributedString(
                        title,
                        fontSize: titleSize,
                        lineHeight: 128,
                        tracking: 0.8,
                        color: primaryInk,
                        style: .chineseSerifPreferred
                    )
                    measuredTitleH = measureTextHeight(titleAttr, width: contentWidth)
                }
                let finalTitleH = ceil(max(titleSize == 116 ? 154 : 128, measuredTitleH))
                let titleRect = CGRect(x: margin, y: cursorY, width: contentWidth, height: finalTitleH)
                cursorY += finalTitleH

                var subAttr: NSAttributedString?
                var subRect: CGRect?
                if let subtitle, !subtitle.isEmpty {
                    let attr = makeEditorialAttributedString(
                        subtitle,
                        fontSize: 42,
                        lineHeight: 62,
                        tracking: 0.4,
                        color: secondaryInk,
                        style: .body
                    )
                    let subH = ceil(measureTextHeight(attr, width: contentWidth))
                    cursorY += 24
                    subRect = CGRect(x: margin, y: cursorY, width: contentWidth, height: subH)
                    subAttr = attr
                    cursorY += subH
                }

                drawOps.append(.hero(MeasuredHero(
                    imageRect: imageRect,
                    titleAttr: titleAttr,
                    titleRect: titleRect,
                    subtitleAttr: subAttr,
                    subtitleRect: subRect,
                    frame: item
                )))
                cursorY += 64

            case .palette(let hexes):
                let rect = CGRect(x: margin, y: cursorY, width: contentWidth, height: 48)
                drawOps.append(.palette(rect: rect, hexes: hexes))
                cursorY += 48 + 120

            case .editorialNote(let kicker, let headline, let body, let centered):
                let noteWidth: CGFloat = centered ? 1280 : contentWidth
                let noteX = centered ? margin + (contentWidth - noteWidth) * 0.5 : margin
                let alignment: CTTextAlignment = centered ? .center : .left
                cursorY += 24

                var kickerAttr: NSAttributedString?
                var kickerRect: CGRect?
                if let kicker, !kicker.isEmpty {
                    let attr = makeEditorialAttributedString(
                        kicker.uppercased(),
                        fontSize: 28,
                        lineHeight: 40,
                        tracking: 3.0,
                        color: secondaryInk,
                        style: .monospaced,
                        alignment: alignment
                    )
                    let h = ceil(measureTextHeight(attr, width: noteWidth))
                    kickerRect = CGRect(x: noteX, y: cursorY, width: noteWidth, height: h)
                    kickerAttr = attr
                    cursorY += h + 20
                }

                var headlineAttr: NSAttributedString?
                var headlineRect: CGRect?
                if let headline, !headline.isEmpty {
                    let attr = makeEditorialAttributedString(
                        headline,
                        fontSize: 64,
                        lineHeight: 86,
                        tracking: 0.6,
                        color: primaryInk,
                        style: .chineseSerifPreferred,
                        alignment: alignment
                    )
                    let h = ceil(measureTextHeight(attr, width: noteWidth))
                    headlineRect = CGRect(x: noteX, y: cursorY, width: noteWidth, height: h)
                    headlineAttr = attr
                    cursorY += h + 24
                }

                let bodyAttr = makeEditorialAttributedString(
                    body,
                    fontSize: 44,
                    lineHeight: 72,
                    tracking: 0.4,
                    color: primaryInk,
                    style: .body,
                    alignment: alignment
                )
                let bodyH = ceil(measureTextHeight(bodyAttr, width: noteWidth))
                let bodyRect = CGRect(x: noteX, y: cursorY, width: noteWidth, height: bodyH)
                cursorY += bodyH + 104

                drawOps.append(.note(MeasuredNote(
                    kickerAttr: kickerAttr,
                    kickerRect: kickerRect,
                    headlineAttr: headlineAttr,
                    headlineRect: headlineRect,
                    bodyAttr: bodyAttr,
                    bodyRect: bodyRect
                )))

            case .split(let items, let caption, let isMinimal):
                let inset: CGFloat = isMinimal ? 64 : 0
                let usableX = margin + inset
                let usableW = contentWidth - inset * 2
                var pairs: [MeasuredSplitPair] = []
                var idx = 0
                while idx < items.count {
                    let leftItem = items[idx]
                    let rightItem = (idx + 1 < items.count) ? items[idx + 1] : nil
                    let isFirstPair = idx == 0

                    if let rightItem {
                        let gap: CGFloat = 40
                        let leftW = floor((usableW - gap) * 0.60) // 1056 for 1800
                        let rightW = usableW - gap - leftW // 704 for 1800
                        let leftH: CGFloat = evenPixel(leftW * (4.0 / 3.0)) // 1408 for 1056
                        let rightH: CGFloat = evenPixel(rightW * 0.75) // 528 for 704

                        let leftRect = CGRect(x: usableX, y: cursorY, width: leftW, height: leftH)
                        let rightRect = CGRect(x: usableX + leftW + gap, y: cursorY, width: rightW, height: rightH)

                        var rightCursorY = cursorY + rightH
                        var capAttr: NSAttributedString?
                        var capRect: CGRect?
                        let resolvedCaption = (isFirstPair ? caption : nil) ?? rightItem.caption
                        if let text = resolvedCaption?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                            let attr = makeEditorialAttributedString(
                                text,
                                fontSize: 48,
                                lineHeight: 74,
                                tracking: 0.4,
                                color: primaryInk,
                                style: .body
                            )
                            let h = ceil(measureTextHeight(attr, width: rightW))
                            rightCursorY += 56
                            capRect = CGRect(x: rightRect.minX, y: rightCursorY, width: rightW, height: h)
                            capAttr = attr
                            rightCursorY += h
                        }

                        var metaAttr: NSAttributedString?
                        var metaRect: CGRect?
                        if let meta = rightItem.metaLabel {
                            let attr = makeEditorialAttributedString(
                                meta.uppercased(),
                                fontSize: 30,
                                lineHeight: 42,
                                tracking: 1.5,
                                color: secondaryInk,
                                style: .monospaced
                            )
                            let h = ceil(measureTextHeight(attr, width: rightW))
                            rightCursorY += 32
                            metaRect = CGRect(x: rightRect.minX, y: rightCursorY, width: rightW, height: h)
                            metaAttr = attr
                            rightCursorY += h
                        }

                        let blockH = max(leftH, rightCursorY - cursorY)
                        pairs.append(MeasuredSplitPair(
                            leftRect: leftRect,
                            leftItem: leftItem,
                            rightRect: rightRect,
                            rightItem: rightItem,
                            captionAttr: capAttr,
                            captionRect: capRect,
                            metaAttr: metaAttr,
                            metaRect: metaRect
                        ))
                        cursorY += blockH + 104
                        idx += 2
                    } else {
                        // Single secondary frame spans full width cleanly without duplicating
                        let singleH: CGFloat = evenPixel(usableW * 0.66)
                        let singleRect = CGRect(x: usableX, y: cursorY, width: usableW, height: singleH)
                        var bottomY = cursorY + singleH
                        var capAttr: NSAttributedString?
                        var capRect: CGRect?
                        if let text = (leftItem.caption ?? caption)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                            let attr = makeEditorialAttributedString(
                                text,
                                fontSize: 46,
                                lineHeight: 70,
                                tracking: 0.4,
                                color: primaryInk,
                                style: .body
                            )
                            let h = ceil(measureTextHeight(attr, width: usableW))
                            bottomY += 40
                            capRect = CGRect(x: usableX, y: bottomY, width: usableW, height: h)
                            capAttr = attr
                            bottomY += h
                        }
                        pairs.append(MeasuredSplitPair(
                            leftRect: singleRect,
                            leftItem: leftItem,
                            rightRect: nil,
                            rightItem: nil,
                            captionAttr: capAttr,
                            captionRect: capRect,
                            metaAttr: nil,
                            metaRect: nil
                        ))
                        cursorY = bottomY + 104
                        idx += 1
                    }
                }
                drawOps.append(.splitPairs(pairs))

            case .divider(let label, let timeBucket):
                let labelAttr = makeEditorialAttributedString(
                    label.uppercased(),
                    fontSize: 34,
                    lineHeight: 54,
                    tracking: 2.4,
                    color: secondaryInk,
                    style: .monospaced
                )
                let labelW = ceil(measureSingleLineWidth(labelAttr))
                var timeAttr: NSAttributedString?
                var timeW: CGFloat = 0
                if let timeBucket, !timeBucket.isEmpty {
                    let attr = makeEditorialAttributedString(
                        timeBucket,
                        fontSize: 30,
                        lineHeight: 54,
                        tracking: 1.4,
                        color: secondaryInk,
                        style: .monospaced
                    )
                    timeAttr = attr
                    timeW = ceil(measureSingleLineWidth(attr))
                }
                drawOps.append(.divider(MeasuredDivider(
                    y: cursorY,
                    labelAttr: labelAttr,
                    labelWidth: labelW,
                    timeAttr: timeAttr,
                    timeWidth: timeW
                )))
                cursorY += 54 + 48

            case .contactSheet(let frames, _):
                let gap: CGFloat = 24
                let cols = 4
                let cellW = (contentWidth - gap * CGFloat(cols - 1)) / CGFloat(cols) // 432
                let imageH: CGFloat = 376
                let rowH: CGFloat = 448
                let rowSpacing: CGFloat = 32

                var rows: [[PrintFrameItem]] = []
                var offset = 0
                while offset < frames.count {
                    let end = min(frames.count, offset + cols)
                    rows.append(Array(frames[offset..<end]))
                    offset = end
                }

                drawOps.append(.contactSheet(MeasuredContactSheet(
                    originY: cursorY,
                    rows: rows,
                    cellWidth: cellW,
                    imageHeight: imageH,
                    rowHeight: rowH,
                    gap: gap,
                    rowSpacing: rowSpacing
                )))
                let totalSheetH = CGFloat(rows.count) * rowH + CGFloat(max(0, rows.count - 1)) * rowSpacing
                cursorY += totalSheetH + 96
            }
        }

        let footerY = cursorY
        let rawTotalHeight = Int(ceil(footerY + 48 + 128))
        let hardHeightCeiling = 24_000
        let safeHeightCeiling = 14_000
        if rawTotalHeight > hardHeightCeiling {
            throw ExportError.canvasTooTall(rawTotalHeight)
        }
        // Safe proportional downscale when a tall poster exceeds 14000px (never silently drops pages)
        let canvasScale: CGFloat = rawTotalHeight > safeHeightCeiling
            ? CGFloat(safeHeightCeiling) / CGFloat(rawTotalHeight)
            : 1.0
        let outputWidth = max(1024, Int((width * canvasScale).rounded()))
        let totalHeight = max(1024, Int((CGFloat(rawTotalHeight) * canvasScale).rounded()))

        // MARK: Pass 2 - Render crisp Display P3 8-bit 2048px PNG
        let colorSpace = Self.displayP3ColorSpace
        guard let ctx = CGContext(
                  data: nil,
                  width: outputWidth,
                  height: totalHeight,
                  bitsPerComponent: 8,
                  bytesPerRow: outputWidth * 4,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            throw ExportError.contextAllocationFailed
        }

        // Top-left coordinate system for layout geometry (scaled proportionally if > safeHeightCeiling)
        ctx.translateBy(x: 0, y: CGFloat(totalHeight))
        ctx.scaleBy(x: canvasScale, y: -canvasScale)

        ctx.setFillColor(bgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: CGFloat(rawTotalHeight)))

        // Clean minimal top rule with generous breathing room (zero brand or English watermark)
        ctx.setFillColor(hairlineInk)
        ctx.fill(CGRect(x: margin, y: 124, width: contentWidth, height: 2))

        // Execute measured layout ops
        let totalOps = drawOps.count
        for (opIdx, op) in drawOps.enumerated() {
            try Task.checkCancellation()
            try FolioGPUBackgroundGate.shared.requireForegroundForMetalExport(stage: fzL("gpu.stage.strip"))
            switch op {
            case .hero(let hero):
                try drawPrintImage(
                    in: ctx,
                    rect: hero.imageRect,
                    item: hero.frame,
                    tier: .export,
                    assetStore: assetStore,
                    filmLUT: config.filmLUT,
                    filmIntensityScale: config.filmIntensityScale,
                    cacheResult: false
                )
                drawCoreText(hero.titleAttr, in: ctx, rect: hero.titleRect)
                if let subAttr = hero.subtitleAttr, let subRect = hero.subtitleRect {
                    drawCoreText(subAttr, in: ctx, rect: subRect)
                }

            case .palette(let rect, let hexes):
                let count = max(1, hexes.count)
                let gap: CGFloat = 10
                let segW = (rect.width - gap * CGFloat(count - 1)) / CGFloat(count)
                for (i, hex) in hexes.enumerated() {
                    let segRect = CGRect(
                        x: rect.minX + CGFloat(i) * (segW + gap),
                        y: rect.minY,
                        width: segW,
                        height: rect.height
                    )
                    ctx.setFillColor(Self.cgColor(fromHex: hex))
                    ctx.fill(segRect)
                }

            case .note(let note):
                if let a = note.kickerAttr, let r = note.kickerRect {
                    drawCoreText(a, in: ctx, rect: r)
                }
                if let a = note.headlineAttr, let r = note.headlineRect {
                    drawCoreText(a, in: ctx, rect: r)
                }
                drawCoreText(note.bodyAttr, in: ctx, rect: note.bodyRect)

            case .splitPairs(let pairs):
                for pair in pairs {
                    try Task.checkCancellation()
                    try FolioGPUBackgroundGate.shared.requireForegroundForMetalExport(stage: fzL("gpu.stage.strip"))
                    try drawPrintImage(
                        in: ctx,
                        rect: pair.leftRect,
                        item: pair.leftItem,
                        tier: .export,
                        assetStore: assetStore,
                        filmLUT: config.filmLUT,
                        filmIntensityScale: config.filmIntensityScale,
                        cacheResult: false
                    )
                    if let rightRect = pair.rightRect, let rightItem = pair.rightItem {
                        try Task.checkCancellation()
                        try drawPrintImage(
                            in: ctx,
                            rect: rightRect,
                            item: rightItem,
                            tier: .export,
                            assetStore: assetStore,
                            filmLUT: config.filmLUT,
                            filmIntensityScale: config.filmIntensityScale,
                            cacheResult: false
                        )
                    }
                    if let capAttr = pair.captionAttr, let capRect = pair.captionRect {
                        drawCoreText(capAttr, in: ctx, rect: capRect)
                    }
                    if let metaAttr = pair.metaAttr, let metaRect = pair.metaRect {
                        drawCoreText(metaAttr, in: ctx, rect: metaRect)
                    }
                }

            case .divider(let div):
                drawCoreText(div.labelAttr, in: ctx, rect: CGRect(x: margin, y: div.y, width: min(contentWidth, div.labelWidth + 16), height: 54))
                let lineStart = margin + min(contentWidth - 120, div.labelWidth + 32)
                let lineEnd = margin + contentWidth - (div.timeWidth > 0 ? div.timeWidth + 32 : 0)
                if lineEnd > lineStart + 24 {
                    ctx.setFillColor(hairlineInk)
                    ctx.fill(CGRect(x: lineStart, y: div.y + 24, width: lineEnd - lineStart, height: 2))
                }
                if let timeAttr = div.timeAttr, div.timeWidth > 0 {
                    drawCoreText(
                        timeAttr,
                        in: ctx,
                        rect: CGRect(x: margin + contentWidth - div.timeWidth - 4, y: div.y + 2, width: div.timeWidth + 8, height: 54)
                    )
                }

            case .contactSheet(let sheet):
                var frameSeq = 1
                for (rowIdx, row) in sheet.rows.enumerated() {
                    let rowY = sheet.originY + CGFloat(rowIdx) * (sheet.rowHeight + sheet.rowSpacing)
                    for (colIdx, item) in row.enumerated() {
                        try Task.checkCancellation()
                        try FolioGPUBackgroundGate.shared.requireForegroundForMetalExport(stage: fzL("gpu.stage.strip"))
                        let cellX = margin + CGFloat(colIdx) * (sheet.cellWidth + sheet.gap)
                        let imgRect = CGRect(x: cellX, y: rowY, width: sheet.cellWidth, height: sheet.imageHeight)
                        try drawPrintImage(
                            in: ctx,
                            rect: imgRect,
                            item: item,
                            tier: .display,
                            assetStore: assetStore,
                            filmLUT: config.filmLUT,
                            filmIntensityScale: config.filmIntensityScale,
                            cacheResult: false
                        )

                        let numLabel = String(format: "%02d · %@", frameSeq, item.frame.sceneCategory.displayName)
                        let numAttr = makeEditorialAttributedString(
                            numLabel,
                            fontSize: 26,
                            lineHeight: 38,
                            tracking: 1.2,
                            color: secondaryInk,
                            style: .monospaced
                        )
                        drawCoreText(numAttr, in: ctx, rect: CGRect(x: cellX, y: rowY + sheet.imageHeight + 18, width: sheet.cellWidth, height: 42))
                        frameSeq += 1
                    }
                }
            }
            onBlockRendered?(opIdx + 1, totalOps)
        }

        try Task.checkCancellation()
        // Clean editorial closing rule + quiet whitespace margin (zero watermark, zero Darkroom / FRAMES text)
        ctx.setFillColor(hairlineInk)
        ctx.fill(CGRect(x: margin, y: footerY - 28, width: contentWidth, height: 2))

        guard let outputCG = ctx.makeImage() else {
            throw ExportError.contextAllocationFailed
        }

        try Task.checkCancellation()
        let encodedData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            encodedData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw ExportError.pngEncodingFailed
        }
        let jpegProps: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.93,
        ]
        CGImageDestinationAddImage(dest, outputCG, jpegProps as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw ExportError.pngEncodingFailed
        }

        try Task.checkCancellation()
        let exportDir = FileManager.default.temporaryDirectory.appendingPathComponent("FolioZeroExports", isDirectory: true)
        try? FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        let fileURL = exportDir.appendingPathComponent("FolioZero-2048px-\(UUID().uuidString).jpg")
        let finalData = encodedData as Data
        do {
            try Task.checkCancellation()
            try finalData.write(to: fileURL, options: [.atomic])
            if Task.isCancelled {
                try? FileManager.default.removeItem(at: fileURL)
                throw CancellationError()
            }
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            throw error
        }

        return ExportResult(
            pngData: finalData,
            fileURL: fileURL,
            pixelWidth: outputWidth,
            pixelHeight: totalHeight,
            includedFrameCount: plan.includedFrameCount,
            totalEligibleCount: plan.totalEligibleCount
        )
    }

    // MARK: - Moments Adaptive Grid Batch Export (1080x1080 Display P3 Saliency-Cropped Squares, Page-by-Page Disk Flush)

    public struct BatchRenderedTile: Sendable, Identifiable {
        public let id: String
        public let index: Int
        public let assetToken: String
        public let fileURL: URL
        public let fileByteCount: Int
        public let pixelWidth: Int
        public let pixelHeight: Int
        public let title: String
        public let colorSpaceName: String

        /// On-demand file read so batch exports never hold 9–18 full image buffers in RAM simultaneously.
        public var pngData: Data {
            (try? Data(contentsOf: fileURL)) ?? Data()
        }

        public init(
            id: String,
            index: Int,
            assetToken: String,
            fileURL: URL,
            fileByteCount: Int,
            pixelWidth: Int,
            pixelHeight: Int,
            title: String,
            colorSpaceName: String = (CGColorSpace.displayP3 as String)
        ) {
            self.id = id
            self.index = index
            self.assetToken = assetToken
            self.fileURL = fileURL
            self.fileByteCount = fileByteCount
            self.pixelWidth = pixelWidth
            self.pixelHeight = pixelHeight
            self.title = title
            self.colorSpaceName = colorSpaceName
        }

        public init(
            id: String,
            index: Int,
            assetToken: String,
            fileURL: URL,
            pngData: Data,
            pixelWidth: Int,
            pixelHeight: Int,
            title: String
        ) {
            self.id = id
            self.index = index
            self.assetToken = assetToken
            self.fileURL = fileURL
            self.fileByteCount = pngData.count
            self.pixelWidth = pixelWidth
            self.pixelHeight = pixelHeight
            self.title = title
            self.colorSpaceName = CGColorSpace.displayP3 as String
        }
    }

    public struct MomentsGridExportResult: Sendable {
        public let tiles: [BatchRenderedTile]
        public let compositeFileURL: URL
        public let compositeByteCount: Int
        public let tilePixelSize: Int
        public let isDarkTheme: Bool

        public var compositePngData: Data {
            (try? Data(contentsOf: compositeFileURL)) ?? Data()
        }

        public var allFileURLs: [URL] {
            tiles.map(\.fileURL)
        }
    }

    public func exportMomentsGridBatch(
        cells: [MomentsGridCell],
        monochromeAssets: Set<String> = [],
        isDarkTheme: Bool = false,
        paperTheme: AmbientPaperTheme? = nil,
        preserveNaturalAspectForSingle: Bool = false,
        tilePixelSize: Int = 1080,
        filmLUT: ArtboardFilmLUT? = nil,
        filmIntensityScale: Double = 1.0,
        assetStore: LocalAssetStore = .shared
    ) throws -> MomentsGridExportResult {
        try Task.checkCancellation()
        try FolioGPUBackgroundGate.shared.requireForegroundForMetalExport(stage: fzL("gpu.stage.grid"))

        exportLock.lock()
        defer { exportLock.unlock() }

        guard !cells.isEmpty else {
            throw ExportError.noEligibleFrames
        }
        for cell in cells {
            guard assetStore.hasAsset(for: cell.frame.assetToken) else {
                throw ExportError.missingAsset(cell.frame.assetToken)
            }
        }

        let exportDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroExports", isDirectory: true)
            .appendingPathComponent("Moments-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)

        let colorSpace = Self.displayP3ColorSpace
        let limitedCells = Array(cells.prefix(9))
        let resolvedPaper = paperTheme ?? (isDarkTheme ? .deepIndigoDarkroom : .warmRicePaper)
        var tiles: [BatchRenderedTile] = []

        do {
        // Render and flush each tile page-by-page immediately to disk in Display P3 JPEG (0 multi-page bitmap retention)
        for (idx, cell) in limitedCells.enumerated() {
            try Task.checkCancellation()
            try FolioGPUBackgroundGate.shared.requireForegroundForMetalExport(stage: fzL("gpu.stage.grid"))
            var writtenByteCount = 0
            var writtenURL: URL?
            var outW = tilePixelSize
            var outH = tilePixelSize
            var caughtError: Error?

            autoreleasepool {
                do {
                    guard let raw = assetStore.loadDownsampledCGImage(for: cell.frame.assetToken, tier: .export, cacheResult: false) else {
                        caughtError = ExportError.missingAsset(cell.frame.assetToken)
                        return
                    }
                    let graded = renderGradedCGImage(
                        source: raw,
                        grade: cell.frame.manualGrade,
                        isMonochrome: monochromeAssets.contains(cell.frame.assetToken),
                        filmLUT: filmLUT,
                        filmIntensityScale: filmIntensityScale,
                        cacheKeyPrefix: "moments_exp|\(cell.frame.assetToken)"
                    )
                    if limitedCells.count == 1 && preserveNaturalAspectForSingle {
                        let naturalRatio = CGFloat(graded.width) / max(1, CGFloat(graded.height))
                        let maxEdge = CGFloat(max(tilePixelSize, 1440))
                        if naturalRatio >= 1.0 {
                            outW = Int(maxEdge)
                            outH = max(480, Int((maxEdge / naturalRatio).rounded()))
                        } else {
                            outH = Int(maxEdge)
                            outW = max(480, Int((maxEdge * naturalRatio).rounded()))
                        }
                    }
                    guard let tileCtx = CGContext(
                        data: nil,
                        width: outW,
                        height: outH,
                        bitsPerComponent: 8,
                        bytesPerRow: outW * 4,
                        space: colorSpace,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                    ) else {
                        caughtError = ExportError.contextAllocationFailed
                        return
                    }
                    tileCtx.translateBy(x: 0, y: CGFloat(outH))
                    tileCtx.scaleBy(x: 1, y: -1)

                    let rect = CGRect(x: 0, y: 0, width: outW, height: outH)
                    let drawRect = SaliencyCropGeometry.aspectFillRect(
                        imageSize: CGSize(width: graded.width, height: graded.height),
                        targetRect: rect,
                        saliencyBox: cell.frame.saliencyBox
                    )
                    tileCtx.saveGState()
                    tileCtx.clip(to: rect)
                    tileCtx.translateBy(x: 0, y: drawRect.minY + drawRect.maxY)
                    tileCtx.scaleBy(x: 1, y: -1)
                    tileCtx.draw(graded, in: drawRect)
                    tileCtx.restoreGState()

                    guard let squareCG = tileCtx.makeImage() else {
                        caughtError = ExportError.contextAllocationFailed
                        return
                    }
                    let data = try encodeDisplayP3JPEGData(from: squareCG, quality: 0.92)
                    let fileName = String(format: "FolioZero-Grid-%02d.jpg", idx + 1)
                    let url = exportDir.appendingPathComponent(fileName)
                    try data.write(to: url, options: [.atomic])
                    writtenURL = url
                    writtenByteCount = data.count
                } catch {
                    caughtError = error
                }
            }

            if let caughtError { throw caughtError }
            guard let url = writtenURL else { throw ExportError.contextAllocationFailed }

            let roleSuffix = cell.isCenterHero ? " · \(fzL("grid.role.hero"))" : (cell.isPortraitProtected ? " · \(fzL("exclusion.portrait"))" : (cell.isNightProtected ? " · \(fzL("exclusion.night"))" : ""))
            tiles.append(BatchRenderedTile(
                id: "\(idx)_\(cell.frame.assetToken)",
                index: idx + 1,
                assetToken: cell.frame.assetToken,
                fileURL: url,
                fileByteCount: writtenByteCount,
                pixelWidth: outW,
                pixelHeight: outH,
                title: String(format: "%02d / %02d%@", idx + 1, limitedCells.count, roleSuffix)
            ))
        }

        // Compose lightweight overview board by reading downsampled tiles one by one (never keeping 9 full CGImages in RAM)
        let compositeSize = 1440
        let pad: CGFloat = 42
        let gap: CGFloat = 16
        let rows = MomentsGridLayoutSpec.rowDistribution(for: tiles.count)
        let maxCols = max(1, rows.map(\.count).max() ?? 1)
        let cellW = (CGFloat(compositeSize) - pad * 2 - gap * CGFloat(maxCols - 1)) / CGFloat(maxCols)
        let rowCount = CGFloat(max(1, rows.count))
        let rowGaps = CGFloat(max(0, rows.count - 1)) * gap
        let rawCompositeH: CGFloat = pad * 2 + rowCount * cellW + rowGaps
        let compositeH = Int(ceil(rawCompositeH))

        let compURL = exportDir.appendingPathComponent("FolioZero-Grid-Preview.jpg")
        var compBytes = 0
        var compError: Error?
        autoreleasepool {
            do {
                guard let compCtx = CGContext(
                    data: nil,
                    width: compositeSize,
                    height: compositeH,
                    bitsPerComponent: 8,
                    bytesPerRow: compositeSize * 4,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else {
                    compError = ExportError.contextAllocationFailed
                    return
                }
                compCtx.translateBy(x: 0, y: CGFloat(compositeH))
                compCtx.scaleBy(x: 1, y: -1)
                let bgColor = Self.cgColor(fromHex: resolvedPaper.canvasHex)
                compCtx.setFillColor(bgColor)
                compCtx.fill(CGRect(x: 0, y: 0, width: compositeSize, height: compositeH))

                for (rowIdx, row) in rows.enumerated() {
                    for (colIdx, slotIdx) in row.enumerated() where slotIdx < tiles.count {
                        let tileURL = tiles[slotIdx].fileURL
                        if let thumbCG = LocalAssetStore.downsampleImage(at: tileURL, maxPixelSize: Int(ceil(cellW))) {
                            let rect = CGRect(
                                x: pad + CGFloat(colIdx) * (cellW + gap),
                                y: pad + CGFloat(rowIdx) * (cellW + gap),
                                width: cellW,
                                height: cellW
                            )
                            compCtx.saveGState()
                            compCtx.translateBy(x: 0, y: rect.minY + rect.maxY)
                            compCtx.scaleBy(x: 1, y: -1)
                            compCtx.draw(thumbCG, in: rect)
                            compCtx.restoreGState()
                        }
                    }
                }

                guard let compCG = compCtx.makeImage() else {
                    compError = ExportError.contextAllocationFailed
                    return
                }
                let compData = try encodeDisplayP3JPEGData(from: compCG, quality: 0.90)
                try compData.write(to: compURL, options: [.atomic])
                compBytes = compData.count
            } catch {
                compError = error
            }
        }
        if let compError { throw compError }

        return MomentsGridExportResult(
            tiles: tiles,
            compositeFileURL: compURL,
            compositeByteCount: compBytes,
            tilePixelSize: tilePixelSize,
            isDarkTheme: isDarkTheme
        )
        } catch {
            try? FileManager.default.removeItem(at: exportDir)
            throw error
        }
    }

    // MARK: - Editorial 3:4 Carousel Batch Export (1200x1600 Display P3 Magazine Cards, Page-by-Page Flush)

    public struct CarouselExportResult: Sendable {
        public let slides: [BatchRenderedTile]
        public let pixelWidth: Int
        public let pixelHeight: Int
        public let isDarkTheme: Bool

        public var allFileURLs: [URL] {
            slides.map(\.fileURL)
        }
    }

    // MARK: - Fileless Single-Page EditorialPageSpec Renderer & Strict Legacy Multi-Page Audit

    public struct LegacyCarouselStrictResult: Sendable {
        public let imagesByIndex: [Int: CGImage]
        public let pageAudits: [Int: DeckPageRenderAudit]
        public let totalPages: Int

        public var allStrictPassed: Bool {
            totalPages >= 2
                && imagesByIndex.count == totalPages
                && (0..<totalPages).allSatisfy { pageAudits[$0]?.isStrictVerified == true }
        }

        public var firstAttentionPageIndex: Int? {
            (0..<totalPages).first { pageAudits[$0]?.needsAttention == true }
        }
    }

    /// Renders a single `EditorialPageSpec` directly to an in-memory `CGImage` without writing any files to disk.
    /// Shares 100% of the exact layout, typography, frame backdrop, and photo drawing logic with `exportEditorialCarouselBatch`.
    public func renderEditorialPageSpecImage(
        spec: EditorialPageSpec,
        monochromeAssets: Set<String> = [],
        scale: CGFloat = 1.0,
        tier: AssetRenderTier = .display,
        filmLUT: ArtboardFilmLUT? = nil,
        filmIntensityScale: Double = 1.0,
        assetStore: LocalAssetStore = .shared
    ) throws -> CGImage {
        let clampedScale = max(0.25, min(1.0, scale))
        let cardW = max(120, Int((EditorialPageSpec.canonicalSize.width * clampedScale).rounded()))
        let cardH = max(160, Int((EditorialPageSpec.canonicalSize.height * clampedScale).rounded()))
        let canvasSize = EditorialPageSpec.canonicalSize

        for slot in spec.photoSlots {
            guard assetStore.hasAsset(for: slot.frame.assetToken) else {
                throw ExportError.missingAsset(slot.frame.assetToken)
            }
        }

        let paper = spec.paperTheme
        let bgColor = Self.cgColor(fromHex: paper.canvasHex)
        let primaryInk = Self.cgColor(fromHex: paper.primaryInkHex)
        let secondaryInk = Self.cgColor(fromHex: paper.secondaryInkHex)
        let accentInk = Self.cgColor(fromHex: paper.accentHex)
        let borderCG = Self.cgColor(fromHex: paper.borderHex)
        let surfaceCG = Self.cgColor(fromHex: paper.surfaceHex)

        guard let ctx = CGContext(
            data: nil,
            width: cardW,
            height: cardH,
            bitsPerComponent: 8,
            bytesPerRow: cardW * 4,
            space: Self.displayP3ColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw ExportError.contextAllocationFailed
        }

        ctx.translateBy(x: 0, y: CGFloat(cardH))
        ctx.scaleBy(x: CGFloat(cardW) / canvasSize.width, y: -(CGFloat(cardH) / canvasSize.height))

        ctx.setFillColor(bgColor)
        ctx.fill(CGRect(origin: .zero, size: canvasSize))

        switch spec.frameStyle {
        case .polaroidCard:
            let cardRect = CGRect(
                x: canvasSize.width * 0.065,
                y: canvasSize.height * 0.06,
                width: canvasSize.width * 0.87,
                height: canvasSize.height * 0.895
            )
            ctx.setFillColor(surfaceCG)
            ctx.fill(cardRect)
            ctx.setStrokeColor(borderCG)
            ctx.setLineWidth(2.0)
            ctx.stroke(cardRect)
        case .newsprintRule:
            let topRuleY = canvasSize.height * 0.165
            let bottomRuleY = canvasSize.height * 0.85
            ctx.setStrokeColor(primaryInk)
            ctx.setLineWidth(3.0)
            ctx.move(to: CGPoint(x: canvasSize.width * 0.065, y: topRuleY))
            ctx.addLine(to: CGPoint(x: canvasSize.width * 0.935, y: topRuleY))
            ctx.strokePath()
            ctx.setLineWidth(1.5)
            ctx.move(to: CGPoint(x: canvasSize.width * 0.065, y: topRuleY + 7))
            ctx.addLine(to: CGPoint(x: canvasSize.width * 0.935, y: topRuleY + 7))
            ctx.strokePath()
            ctx.move(to: CGPoint(x: canvasSize.width * 0.065, y: bottomRuleY))
            ctx.addLine(to: CGPoint(x: canvasSize.width * 0.935, y: bottomRuleY))
            ctx.strokePath()
        case .celadonJournal, .galleryMat, .walnutDarkroom:
            let insetRect = CGRect(
                x: canvasSize.width * 0.032,
                y: canvasSize.height * 0.025,
                width: canvasSize.width * 0.936,
                height: canvasSize.height * 0.95
            )
            ctx.setStrokeColor(borderCG)
            ctx.setLineWidth(1.5)
            ctx.stroke(insetRect)
        case .clean, .cinemaLetterbox:
            break
        }

        for slot in spec.photoSlots {
            let pixelRect = slot.normalizedRect.resolvedRect(in: canvasSize)
            let item = PrintFrameItem(
                frame: slot.frame,
                isMonochrome: monochromeAssets.contains(slot.frame.assetToken)
            )
            try drawPrintImage(
                in: ctx,
                rect: pixelRect,
                item: item,
                tier: tier,
                assetStore: assetStore,
                contentFit: slot.contentFit,
                filmLUT: filmLUT,
                filmIntensityScale: filmIntensityScale,
                cacheResult: false
            )
        }

        for textSlot in spec.textSlots where !textSlot.text.isEmpty {
            let pixelRect = textSlot.normalizedRect.resolvedRect(in: canvasSize)
            let ink: CGColor = textSlot.usesAccentColor
                ? accentInk
                : (textSlot.usesSecondaryColor ? secondaryInk : primaryInk)
            let fontStyle: PrintFontStyle = textSlot.isMonospaced
                ? .monospaced
                : (textSlot.isSerif ? .chineseSerifPreferred : .body)
            let align: CTTextAlignment = switch textSlot.alignment {
            case .leading: .left
            case .center: .center
            case .trailing: .right
            }
            let attr = makeEditorialAttributedString(
                textSlot.text,
                fontSize: CGFloat(textSlot.fontSizeAt1200),
                lineHeight: CGFloat(textSlot.lineHeightAt1200),
                tracking: CGFloat(textSlot.trackingAt1200),
                color: ink,
                style: fontStyle,
                alignment: align
            )
            drawCoreText(attr, in: ctx, rect: pixelRect)
        }

        if let bar = spec.paletteBar, !bar.hexes.isEmpty {
            let barRect = bar.normalizedRect.resolvedRect(in: canvasSize)
            let count = min(5, bar.hexes.count)
            let gap: CGFloat = 6
            let segW = (barRect.width - gap * CGFloat(max(0, count - 1))) / CGFloat(max(1, count))
            for (i, hex) in bar.hexes.prefix(5).enumerated() {
                let segRect = CGRect(
                    x: barRect.minX + CGFloat(i) * (segW + gap),
                    y: barRect.minY,
                    width: segW,
                    height: barRect.height
                )
                ctx.setFillColor(Self.cgColor(fromHex: hex))
                ctx.fill(segRect)
            }
        }

        guard let cardCG = ctx.makeImage() else {
            throw ExportError.contextAllocationFailed
        }
        return cardCG
    }

    /// Fileless strict verification & in-memory rendering for genuine multi-slide legacy `EditorialPageSpec` decks (2+ slides).
    /// Honors `useAsCarouselCover` on page 0, validates every asset strictly, and NEVER fabricates cross-spread semantics.
    public func renderLegacyCarouselPagesStrict(
        for snapshot: FolioSnapshot,
        scale: CGFloat = 0.78,
        assetStore: LocalAssetStore = .shared
    ) -> LegacyCarouselStrictResult {
        let slides = snapshot.plannedCarouselSlides()
        guard slides.count >= 2 else {
            return LegacyCarouselStrictResult(imagesByIndex: [:], pageAudits: [:], totalPages: slides.count)
        }

        let dna = snapshot.computedStyleDNA()
        let useArtboardCover = snapshot.resolvedArtboardDraft().useAsCarouselCover && !snapshot.eligibleFrames.isEmpty
        var images: [Int: CGImage] = [:]
        var audits: [Int: DeckPageRenderAudit] = [:]

        for (idx, slide) in slides.enumerated() {
            if idx == 0 && useArtboardCover {
                if let artOut = RealPhotoArtboardEngine.buildArtboard(from: snapshot, assetStore: assetStore) {
                    let (strictCG, strictReport) = RealPhotoArtboardEngine.render(
                        output: artOut,
                        scale: Double(scale),
                        strict: true,
                        assetStore: assetStore
                    )
                    let audit = DeckPageRenderAudit.evaluate(
                        pageIndex: 0,
                        strictImage: strictCG,
                        strictReport: strictReport,
                        fallbackImage: nil
                    )
                    audits[0] = audit
                    if let strictCG, audit.isStrictVerified {
                        images[0] = strictCG
                        continue
                    }
                    continue
                }
            }

            let spec = EditorialPageSpec.build(for: slide, dna: dna)
            var rendered: CGImage?
            var missing = false
            autoreleasepool {
                do {
                    rendered = try renderEditorialPageSpecImage(
                        spec: spec,
                        monochromeAssets: snapshot.monochromeAssets,
                        scale: scale,
                        tier: .display,
                        assetStore: assetStore
                    )
                } catch ExportError.missingAsset {
                    missing = true
                } catch {
                    missing = false
                }
            }
            if let rendered {
                images[idx] = rendered
                audits[idx] = DeckPageRenderAudit(
                    pageIndex: idx,
                    strictPassed: true,
                    fallbackUsed: false,
                    missingImage: false,
                    unresolvedCount: 0,
                    hasRenderedImage: true
                )
            } else {
                audits[idx] = DeckPageRenderAudit(
                    pageIndex: idx,
                    strictPassed: false,
                    fallbackUsed: false,
                    missingImage: missing,
                    unresolvedCount: 1,
                    hasRenderedImage: false
                )
            }
        }

        return LegacyCarouselStrictResult(
            imagesByIndex: images,
            pageAudits: audits,
            totalPages: slides.count
        )
    }

    public func exportEditorialCarouselBatch(
        slides: [EditorialCarouselSlide],
        monochromeAssets: Set<String> = [],
        isDarkTheme: Bool = false,
        styleDNA: CollectionStyleDNA? = nil,
        coverOverrideCGImage: CGImage? = nil,
        filmLUT: ArtboardFilmLUT? = nil,
        filmIntensityScale: Double = 1.0,
        assetStore: LocalAssetStore = .shared
    ) throws -> CarouselExportResult {
        try Task.checkCancellation()
        try FolioGPUBackgroundGate.shared.requireForegroundForMetalExport(stage: fzL("gpu.stage.zine"))

        exportLock.lock()
        defer { exportLock.unlock() }

        guard !slides.isEmpty else {
            throw ExportError.noEligibleFrames
        }
        for slide in slides {
            for frame in slide.frames {
                guard assetStore.hasAsset(for: frame.assetToken) else {
                    throw ExportError.missingAsset(frame.assetToken)
                }
            }
        }

        let cardW = Int(EditorialPageSpec.canonicalSize.width) // 1200
        let cardH = Int(EditorialPageSpec.canonicalSize.height) // 1600

        let resolvedDNA: CollectionStyleDNA = styleDNA ?? {
            let allFrames = slides.flatMap(\.frames)
            let inferred = CollectionAtmosphereEngine.analyze(frames: allFrames)
            let paper: AmbientPaperTheme = isDarkTheme ? .deepIndigoDarkroom : inferred.paperTheme
            return CollectionStyleDNA(
                archetype: inferred.archetype,
                paperTheme: paper,
                recommendedPublishMode: inferred.recommendedPublishMode,
                shuffleVariants: inferred.shuffleVariants,
                badgeTitle: inferred.badgeTitle,
                badgeSubtitle: inferred.badgeSubtitle,
                primaryPaletteHexes: inferred.primaryPaletteHexes
            )
        }()

        let paper = resolvedDNA.paperTheme

        let exportDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroExports", isDirectory: true)
            .appendingPathComponent("Carousel-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)

        var renderedSlides: [BatchRenderedTile] = []

        do {
        // Render each 3:4 slide from the SAME EditorialPageSpec shared with SwiftUI preview & fileless flip,
        // flush Display P3 JPEG immediately, and release bitmap inside autoreleasepool.
        for (slideIdx, slide) in slides.enumerated() {
            try Task.checkCancellation()
            try FolioGPUBackgroundGate.shared.requireForegroundForMetalExport(stage: fzL("gpu.stage.zine"))
            if slideIdx == 0, let overrideCG = coverOverrideCGImage {
                let fileName = String(format: "FolioZero-Carousel-3x4-%02d.jpg", slide.pageIndex)
                let fileURL = exportDir.appendingPathComponent(fileName)
                guard let jpegData = ArtboardNativeRenderer.shared.exportDisplayP3JPEGData(from: overrideCG, quality: 0.92) else {
                    throw ExportError.contextAllocationFailed
                }
                try jpegData.write(to: fileURL, options: [.atomic])
                renderedSlides.append(BatchRenderedTile(
                    id: slide.id,
                    index: slide.pageIndex,
                    assetToken: slide.frames.first?.assetToken ?? slide.id,
                    fileURL: fileURL,
                    fileByteCount: jpegData.count,
                    pixelWidth: overrideCG.width,
                    pixelHeight: overrideCG.height,
                    title: String(format: "%02d / %02d · %@", slide.pageIndex, slide.totalPages, slide.title)
                ))
                continue
            }
            let spec = EditorialPageSpec.build(for: slide, dna: resolvedDNA)
            var writtenURL: URL?
            var writtenBytes = 0
            var caughtError: Error?

            autoreleasepool {
                do {
                    let cardCG = try renderEditorialPageSpecImage(
                        spec: spec,
                        monochromeAssets: monochromeAssets,
                        scale: 1.0,
                        tier: .export,
                        filmLUT: filmLUT,
                        filmIntensityScale: filmIntensityScale,
                        assetStore: assetStore
                    )
                    let jpegData = try encodeDisplayP3JPEGData(from: cardCG, quality: 0.92)
                    let fileName = String(format: "FolioZero-Carousel-3x4-%02d.jpg", slide.pageIndex)
                    let url = exportDir.appendingPathComponent(fileName)
                    try jpegData.write(to: url, options: [.atomic])
                    writtenURL = url
                    writtenBytes = jpegData.count
                } catch {
                    caughtError = error
                }
            }

            if let caughtError { throw caughtError }
            guard let url = writtenURL else { throw ExportError.contextAllocationFailed }

            renderedSlides.append(BatchRenderedTile(
                id: slide.id,
                index: slide.pageIndex,
                assetToken: slide.frames.first?.assetToken ?? slide.id,
                fileURL: url,
                fileByteCount: writtenBytes,
                pixelWidth: cardW,
                pixelHeight: cardH,
                title: String(format: "%02d / %02d · %@", slide.pageIndex, slide.totalPages, slide.title)
            ))
        }

        return CarouselExportResult(
            slides: renderedSlides,
            pixelWidth: cardW,
            pixelHeight: cardH,
            isDarkTheme: paper.isDark
        )
        } catch {
            try? FileManager.default.removeItem(at: exportDir)
            throw error
        }
    }

    private func encodeDisplayP3JPEGData(from cgImage: CGImage, quality: Double = 0.92) throws -> Data {
        let jpegData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            jpegData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw ExportError.pngEncodingFailed
        }
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
        ]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw ExportError.pngEncodingFailed
        }
        return jpegData as Data
    }

    private func encodePNGData(from cgImage: CGImage) throws -> Data {
        let pngData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            pngData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw ExportError.pngEncodingFailed
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw ExportError.pngEncodingFailed
        }
        return pngData as Data
    }

    // MARK: - Helpers

    private func fallbackPrintPlan(from config: ExportConfiguration) -> PrintPlan {
        let eligible = config.frames.filter { !$0.isCulled }
        guard let hero = eligible.first else {
            return PrintPlan(
                issueLabel: config.issueLabel,
                narrativeStyle: .editorialClassic,
                isDarkTheme: config.isDarkTheme,
                blocks: [],
                includedFrameCount: 0,
                totalEligibleCount: 0
            )
        }
        var blocks: [PrintBlock] = []
        blocks.append(.hero(
            frame: PrintFrameItem(frame: hero, metaLabel: "01 · \(hero.sceneCategory.displayName)"),
            title: config.title,
            subtitle: config.subtitle.isEmpty ? nil : config.subtitle,
            issueLabel: config.issueLabel
        ))
        let swatches = config.paletteHexes.isEmpty
            ? ["#C8A986", "#8C6A4E", "#546D82", "#2A2622", "#D8CEC0"]
            : Array(config.paletteHexes.prefix(5))
        blocks.append(.palette(hexes: swatches))

        let secondary = Array(eligible.dropFirst().prefix(2)).enumerated().map { idx, f in
            PrintFrameItem(frame: f, metaLabel: String(format: "%02d · %@", idx + 2, f.sceneCategory.displayName))
        }
        if !secondary.isEmpty {
            blocks.append(.split(items: secondary, caption: config.editorialNote, isMinimal: false))
        }
        if eligible.count > 1 {
            let strip = eligible.prefix(12).enumerated().map { idx, f in
                PrintFrameItem(frame: f, metaLabel: String(format: "%02d · %@", idx + 1, f.sceneCategory.displayName))
            }
            blocks.append(.contactSheet(frames: strip, maxVisible: 12))
        }
        return PrintPlan(
            issueLabel: config.issueLabel,
            narrativeStyle: .editorialClassic,
            isDarkTheme: config.isDarkTheme,
            blocks: blocks,
            includedFrameCount: min(eligible.count, 12),
            totalEligibleCount: eligible.count
        )
    }

    private func referencedTokens(in plan: PrintPlan) -> [String] {
        var tokens: [String] = []
        var seen = Set<String>()
        func add(_ t: String) {
            if seen.insert(t).inserted { tokens.append(t) }
        }
        for block in plan.blocks {
            switch block {
            case .hero(let item, _, _, _):
                add(item.frame.assetToken)
            case .split(let items, _, _):
                for item in items { add(item.frame.assetToken) }
            case .contactSheet(let items, _):
                for item in items { add(item.frame.assetToken) }
            case .palette, .editorialNote, .divider:
                break
            }
        }
        return tokens
    }

    private func drawPrintImage(
        in ctx: CGContext,
        rect: CGRect,
        item: PrintFrameItem,
        tier: AssetRenderTier,
        assetStore: LocalAssetStore,
        contentFit: SlotContentFit = .aspectFillSaliency,
        filmLUT: ArtboardFilmLUT? = nil,
        filmIntensityScale: Double = 1.0,
        cacheResult: Bool = false
    ) throws {
        var missingToken: String?
        autoreleasepool {
            guard let raw = assetStore.loadDownsampledCGImage(
                for: item.frame.assetToken,
                tier: tier,
                cacheResult: cacheResult
            ) else {
                missingToken = item.frame.assetToken
                return
            }
            let graded = renderGradedCGImage(
                source: raw,
                grade: item.frame.manualGrade,
                isMonochrome: item.isMonochrome,
                filmLUT: filmLUT,
                filmIntensityScale: filmIntensityScale,
                cacheKeyPrefix: "darkroom_print|\(item.frame.assetToken)"
            )
            let imgSize = CGSize(width: graded.width, height: graded.height)
            let drawRect: CGRect
            switch contentFit {
            case .aspectFillSaliency:
                drawRect = SaliencyCropGeometry.aspectFillRect(
                    imageSize: imgSize,
                    targetRect: rect,
                    saliencyBox: item.frame.saliencyBox
                )
            case .aspectFitNatural:
                let scale = min(rect.width / max(1, imgSize.width), rect.height / max(1, imgSize.height))
                let w = imgSize.width * scale
                let h = imgSize.height * scale
                drawRect = CGRect(
                    x: rect.minX + (rect.width - w) * 0.5,
                    y: rect.minY + (rect.height - h) * 0.5,
                    width: w,
                    height: h
                )
            }

            ctx.saveGState()
            ctx.clip(to: rect)
            // Single local vertical flip to cancel top-left canvas flip
            ctx.translateBy(x: 0, y: drawRect.minY + drawRect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(graded, in: drawRect)
            ctx.restoreGState()
        }
        if let missingToken {
            throw ExportError.missingAsset(missingToken)
        }
    }

    // MARK: - Core Text Two-Pass Measurement & Rendering (iOS + macOS Unified)

    private enum PrintFontStyle {
        case chineseSerifPreferred
        case semibold
        case body
        case monospaced
    }

    private func resolveCTFont(size: CGFloat, style: PrintFontStyle) -> CTFont {
        switch style {
        case .chineseSerifPreferred:
            let candidates = ["SongtiSC-Regular", "STSongti-SC-Regular", "STSong", "PingFangSC-Regular"]
            for name in candidates {
                let font = CTFontCreateWithName(name as CFString, size, nil)
                let actual = CTFontCopyPostScriptName(font) as String
                if actual.lowercased().contains(name.lowercased().prefix(6)) {
                    return font
                }
            }
            return CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        case .semibold:
            let base = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)
                ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
            return base
        case .body:
            return CTFontCreateUIFontForLanguage(.system, size, nil)
                ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        case .monospaced:
            let desc = CTFontDescriptorCreateWithAttributes([
                kCTFontNameAttribute: "Menlo-Regular",
            ] as CFDictionary)
            return CTFontCreateWithFontDescriptor(desc, size, nil)
        }
    }

    private func makeEditorialAttributedString(
        _ text: String,
        fontSize: CGFloat,
        lineHeight: CGFloat,
        tracking: CGFloat,
        color: CGColor,
        style: PrintFontStyle,
        alignment: CTTextAlignment = .left
    ) -> NSAttributedString {
        let font = resolveCTFont(size: fontSize, style: style)
        var align = alignment
        var minLineH = lineHeight
        var maxLineH = lineHeight
        var lineBreak = CTLineBreakMode.byWordWrapping
        let paragraphStyle: CTParagraphStyle = withUnsafeBytes(of: &align) { alignPtr in
            withUnsafeBytes(of: &minLineH) { minPtr in
                withUnsafeBytes(of: &maxLineH) { maxPtr in
                    withUnsafeBytes(of: &lineBreak) { breakPtr in
                        let settings: [CTParagraphStyleSetting] = [
                            CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: alignPtr.baseAddress!),
                            CTParagraphStyleSetting(spec: .minimumLineHeight, valueSize: MemoryLayout<CGFloat>.size, value: minPtr.baseAddress!),
                            CTParagraphStyleSetting(spec: .maximumLineHeight, valueSize: MemoryLayout<CGFloat>.size, value: maxPtr.baseAddress!),
                            CTParagraphStyleSetting(spec: .lineBreakMode, valueSize: MemoryLayout<CTLineBreakMode>.size, value: breakPtr.baseAddress!),
                        ]
                        return CTParagraphStyleCreate(settings, settings.count)
                    }
                }
            }
        }
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            NSAttributedString.Key(kCTKernAttributeName as String): tracking,
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): paragraphStyle,
        ]
        return NSAttributedString(string: text, attributes: attrs)
    }

    private func measureTextHeight(_ attr: NSAttributedString, width: CGFloat) -> CGFloat {
        let framesetter = CTFramesetterCreateWithAttributedString(attr)
        let constraint = CGSize(width: max(1, width), height: CGFloat.greatestFiniteMagnitude)
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter,
            CFRange(location: 0, length: attr.length),
            nil,
            constraint,
            nil
        )
        return suggested.height
    }

    private func measureSingleLineWidth(_ attr: NSAttributedString) -> CGFloat {
        let line = CTLineCreateWithAttributedString(attr)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    private func drawCoreText(_ attr: NSAttributedString, in ctx: CGContext, rect: CGRect) {
        let framesetter = CTFramesetterCreateWithAttributedString(attr)
        ctx.saveGState()
        // Flip locally back to Core Text's native bottom-up text coordinates inside `rect`
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        let path = CGPath(rect: CGRect(x: 0, y: 0, width: rect.width, height: rect.height + 8), transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attr.length), path, nil)
        CTFrameDraw(frame, ctx)
        ctx.restoreGState()
    }

    private func evenPixel(_ value: CGFloat) -> CGFloat {
        let rounded = Int(value.rounded())
        return CGFloat(rounded % 2 == 0 ? rounded : rounded + 1)
    }

    private func srgbColor(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, a: CGFloat = 1.0) -> CGColor {
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return CGColor(colorSpace: cs, components: [r / 255.0, g / 255.0, b / 255.0, a])
            ?? CGColor(red: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
    }

    private static func cgColor(fromHex hex: String) -> CGColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let val = UInt64(cleaned, radix: 16) else {
            return CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)
        }
        let r = CGFloat((val & 0xFF0000) >> 16) / 255.0
        let g = CGFloat((val & 0x00FF00) >> 8) / 255.0
        let b = CGFloat(val & 0x0000FF) / 255.0
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return CGColor(colorSpace: cs, components: [r, g, b, 1.0]) ?? CGColor(red: r, green: g, blue: b, alpha: 1)
    }
}
