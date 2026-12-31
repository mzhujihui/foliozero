import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Editorial Physical Magazine Tabletop Mockup Renderer (Pure On-Device CoreGraphics)

/// Desk material automatically matched to the active FolioZero edition (zero external texture assets).
public enum FolioEditorialDeskSurface: String, Equatable, Sendable, CaseIterable {
    /// Warm daylight natural linen paper tabletop (auto-paired with 素棉日刊 / 日光画报).
    case warmLinen
    /// Deep charcoal acid-free darkroom matboard (auto-paired with 暗房黑刊 / 银盐宽幅).
    case darkroomCharcoal

    public static func resolved(for stylePack: FolioStylePack, isDarkPaper: Bool) -> FolioEditorialDeskSurface {
        switch stylePack {
        case .warmCotton, .daylightPress:
            return isDarkPaper ? .darkroomCharcoal : .warmLinen
        case .darkroomNoir, .silverScope:
            return .darkroomCharcoal
        }
    }

    public var displayName: String {
        switch self {
        case .warmLinen: return fzL("mockup.desk.warm_linen")
        case .darkroomCharcoal: return fzL("mockup.desk.darkroom_charcoal")
        }
    }
}

/// Physical editorial object presentation rendered onto the 4:5 (2048×2560) tabletop scene.
public enum FolioEditorialMockupPresentation: String, Equatable, Sendable {
    /// Open double-page magazine spread with page stack edges, gutter fold shadow, and gentle page arch light.
    case openMagazineSpread
    /// Three-panel accordion / gatefold zine booklet with valley & mountain fold light geometry.
    case triptychAccordionSpread
    /// Thick archival mounted editorial print plate centered on the tabletop.
    case mountedEditorialPlate

    public var displayName: String {
        switch self {
        case .openMagazineSpread: return fzL("mockup.form.open_spread")
        case .triptychAccordionSpread: return fzL("mockup.form.triptych")
        case .mountedEditorialPlate: return fzL("mockup.form.mounted_plate")
        }
    }
}

/// Pure on-device CoreGraphics renderer producing 2048×2560 (4:5 Xiaohongshu golden ratio)
/// tactile tabletop editorial mockup PNGs from real `ArtboardNativeRenderer` outputs.
/// - 0 external textures, 0 permissions, 0 bytes off-device.
/// - Writes into `FolioZeroExports/DesktopMockup-<UUID>/` managed by the 180MB LRU disk budget guard.
public enum FolioEditorialMockupRenderer {
    public static let outputWidth: Int = 2048
    public static let outputHeight: Int = 2560

    public struct ExportConfiguration: Equatable, Sendable {
        public let deskSurfaceOverride: FolioEditorialDeskSurface?
        public let presentationOverride: FolioEditorialMockupPresentation?

        public init(
            deskSurfaceOverride: FolioEditorialDeskSurface? = nil,
            presentationOverride: FolioEditorialMockupPresentation? = nil
        ) {
            self.deskSurfaceOverride = deskSurfaceOverride
            self.presentationOverride = presentationOverride
        }

        public static let automatic = ExportConfiguration()
    }

    public struct ExportResult: Equatable, Sendable {
        public let fileURL: URL
        public let width: Int
        public let height: Int
        public let deskSurface: FolioEditorialDeskSurface
        public let presentation: FolioEditorialMockupPresentation
        public let fileSizeBytes: Int64

        public init(
            fileURL: URL,
            width: Int,
            height: Int,
            deskSurface: FolioEditorialDeskSurface,
            presentation: FolioEditorialMockupPresentation,
            fileSizeBytes: Int64
        ) {
            self.fileURL = fileURL
            self.width = width
            self.height = height
            self.deskSurface = deskSurface
            self.presentation = presentation
            self.fileSizeBytes = fileSizeBytes
        }
    }

    public enum ExportError: LocalizedError, Sendable {
        case noRenderablePages
        case pageRenderFailed
        case contextAllocationFailed
        case pngEncodingFailed

        public var errorDescription: String? {
            switch self {
            case .noRenderablePages:
                return fzL("mockup.error.no_pages")
            case .pageRenderFailed:
                return fzL("mockup.error.page_render")
            case .contextAllocationFailed:
                return fzL("mockup.error.canvas")
            case .pngEncodingFailed:
                return fzL("mockup.error.save")
            }
        }
    }

    // MARK: - Public Entry Points

    /// Renders a real `FolioSnapshot` into a 2048×2560 (4:5) tabletop editorial mockup PNG on disk.
    public static func exportDesktopMockup(
        from snapshot: FolioSnapshot,
        configuration: ExportConfiguration = .automatic,
        outputURL: URL? = nil,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) throws -> ExportResult {
        _ = ArtboardFontRegistry.ensureBundledFontsRegistered()
        try Task.checkCancellation()
        try FolioGPUBackgroundGate.shared.requireForegroundForMetalExport(stage: fzL("gpu.stage.mockup"))

        let resolvedScope = RealPhotoArtboardEngine.resolvePublishScopedOutputs(
            from: snapshot,
            assetStore: assetStore,
            imageProvider: imageProvider
        )
        let outputs = resolvedScope.outputs
        guard !outputs.isEmpty else {
            throw ExportError.noRenderablePages
        }

        let draft = snapshot.resolvedArtboardDraft()
        let stylePack = draft.stylePack ?? FolioStylePack.inferred(from: draft.layoutKind)
        let firstBgHex = outputs.first?.document.designSystem.palette["bg"]
            ?? outputs.first?.document.designSystem.palette["paper"]
            ?? ""
        let isDarkPaper = stylePack.isDarkBackdrop || isHexDark(firstBgHex)
        let deskSurface = configuration.deskSurfaceOverride
            ?? FolioEditorialDeskSurface.resolved(for: stylePack, isDarkPaper: isDarkPaper)

        let selected = selectOutputsAndPresentation(
            from: outputs,
            publishMode: snapshot.publishMode,
            presentationOverride: configuration.presentationOverride
        )

        var renderedPages: [CGImage] = []
        renderedPages.reserveCapacity(selected.outputs.count)
        for out in selected.outputs {
            try Task.checkCancellation()
            try FolioGPUBackgroundGate.shared.requireForegroundForMetalExport(stage: fzL("gpu.stage.mockup"))
            let pageCG: CGImage? = autoreleasepool {
                let (cg, _) = RealPhotoArtboardEngine.render(
                    output: out,
                    scale: 1.0,
                    strict: false,
                    assetStore: assetStore,
                    imageProvider: imageProvider
                )
                return cg
            }
            guard let pageCG else {
                throw ExportError.pageRenderFailed
            }
            renderedPages.append(pageCG)
        }

        try Task.checkCancellation()
        let pageIsDark = isDarkPaper
        guard let composedCG = renderMockupCGImage(
            pageImages: renderedPages,
            presentation: selected.presentation,
            deskSurface: deskSurface,
            isDarkPages: pageIsDark
        ) else {
            throw ExportError.contextAllocationFailed
        }

        try Task.checkCancellation()
        let destinationURL: URL
        let createdExportDir: URL?
        if let outputURL {
            try FileManager.default.createDirectory(
                at: outputURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: outputURL.path) {
                try FileManager.default.removeItem(at: outputURL)
            }
            destinationURL = outputURL
            createdExportDir = nil
        } else {
            let exportDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("FolioZeroExports", isDirectory: true)
                .appendingPathComponent("DesktopMockup-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
            let issueSlug = (snapshot.issueNumber.map { String(format: "no%03d", $0) }) ?? "edition"
            destinationURL = exportDir.appendingPathComponent("foliozero-mockup-\(issueSlug).png")
            createdExportDir = exportDir
        }

        do {
            try Task.checkCancellation()
            let pngData = try encodeDisplayP3PNG(cgImage: composedCG)
            try Task.checkCancellation()
            try pngData.write(to: destinationURL, options: [.atomic])

            return ExportResult(
                fileURL: destinationURL,
                width: composedCG.width,
                height: composedCG.height,
                deskSurface: deskSurface,
                presentation: selected.presentation,
                fileSizeBytes: Int64(pngData.count)
            )
        } catch {
            try? FileManager.default.removeItem(at: destinationURL)
            if let createdExportDir {
                try? FileManager.default.removeItem(at: createdExportDir)
            }
            throw error
        }
    }

    /// Low-level deterministic CoreGraphics composition usable directly by tests or custom pipelines.
    public static func renderMockupCGImage(
        pageImages: [CGImage],
        presentation: FolioEditorialMockupPresentation,
        deskSurface: FolioEditorialDeskSurface,
        isDarkPages: Bool
    ) -> CGImage? {
        guard !pageImages.isEmpty else { return nil }

        let width = outputWidth
        let height = outputHeight
        let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)

        let canvas = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))

        // 1. Editorial tabletop environment (warm linen paper or darkroom charcoal matboard + micro fiber + window light)
        drawDeskEnvironment(in: ctx, canvas: canvas, surface: deskSurface, colorSpace: colorSpace)

        // 2. Physical publication object on the tabletop
        switch presentation {
        case .openMagazineSpread:
            let left = pageImages[0]
            let right = pageImages.count > 1 ? pageImages[1] : pageImages[0]
            drawOpenMagazineSpread(
                in: ctx,
                canvas: canvas,
                leftPage: left,
                rightPage: right,
                deskSurface: deskSurface,
                isDarkPages: isDarkPages,
                colorSpace: colorSpace
            )

        case .triptychAccordionSpread:
            let p0 = pageImages[0]
            let p1 = pageImages.count > 1 ? pageImages[1] : p0
            let p2 = pageImages.count > 2 ? pageImages[2] : p1
            drawTriptychAccordionSpread(
                in: ctx,
                canvas: canvas,
                pages: [p0, p1, p2],
                deskSurface: deskSurface,
                isDarkPages: isDarkPages,
                colorSpace: colorSpace
            )

        case .mountedEditorialPlate:
            drawMountedEditorialPlate(
                in: ctx,
                canvas: canvas,
                plate: pageImages[0],
                deskSurface: deskSurface,
                isDarkPages: isDarkPages,
                colorSpace: colorSpace
            )
        }

        // 3. Subtle unifying optical window-light bloom & gentle tabletop vignette
        drawAmbientTabletopLightFinish(in: ctx, canvas: canvas, surface: deskSurface, colorSpace: colorSpace)

        return ctx.makeImage()
    }

    // MARK: - Presentation & Spread Selection

    /// Strips private keepsake `colophon` pages before selecting social mockup plates so personal dedications
    /// never leak onto public tabletop mockups and genuine 3-photo decks (3 photo pages + 1 colophon) trigger triptych mode.
    static func filterEditorialPhotoPages(from outputs: [RealPhotoArtboardOutput]) -> [RealPhotoArtboardOutput] {
        let photoPages = outputs.filter {
            $0.document.direction.axes.layout != "colophon"
                && !$0.document.id.contains("_colophon_")
        }
        return photoPages.isEmpty ? outputs : photoPages
    }

    static func selectOutputsAndPresentation(
        from outputs: [RealPhotoArtboardOutput],
        publishMode: PublishMode,
        presentationOverride: FolioEditorialMockupPresentation?
    ) -> (presentation: FolioEditorialMockupPresentation, outputs: [RealPhotoArtboardOutput]) {
        let photoPages = filterEditorialPhotoPages(from: outputs)

        if let override = presentationOverride {
            switch override {
            case .mountedEditorialPlate:
                return (.mountedEditorialPlate, [photoPages[0]])
            case .triptychAccordionSpread:
                if photoPages.count >= 3 {
                    return (.triptychAccordionSpread, Array(photoPages.prefix(3)))
                }
                return (.triptychAccordionSpread, photoPages)
            case .openMagazineSpread:
                let pair = bestSpreadPair(from: photoPages)
                return (.openMagazineSpread, pair)
            }
        }

        if publishMode == .artboardPoster || photoPages.count == 1 {
            return (.mountedEditorialPlate, [photoPages[0]])
        }
        if photoPages.count == 3 {
            // Check if there is a true cross-spread pair; if not, 3-photo zines look extraordinary as a 3-panel accordion!
            let items = RealPhotoArtboardEngine.buildContactSheetItems(from: photoPages)
            let hasCrossSpread = items.contains {
                if case .crossSpreadPair = $0 { return true }
                return false
            }
            if !hasCrossSpread {
                return (.triptychAccordionSpread, photoPages)
            }
        }
        return (.openMagazineSpread, bestSpreadPair(from: photoPages))
    }

    private static func bestSpreadPair(from outputs: [RealPhotoArtboardOutput]) -> [RealPhotoArtboardOutput] {
        guard outputs.count >= 2 else { return outputs }
        let items = RealPhotoArtboardEngine.buildContactSheetItems(from: outputs)
        // Prefer the first true cross-spread pair so the center gutter bridges a real magazine spread!
        for item in items {
            if case .crossSpreadPair(let leftIdx, let rightIdx, _) = item,
               leftIdx < outputs.count, rightIdx < outputs.count
            {
                return [outputs[leftIdx], outputs[rightIdx]]
            }
        }
        // Next prefer interior facing spread (pages 2-3) if deck has >= 4 pages, else cover + page 2
        if outputs.count >= 4 {
            return [outputs[1], outputs[2]]
        }
        return [outputs[0], outputs[1]]
    }

    // MARK: - 1. Tabletop Surface (Warm Linen Paper / Darkroom Charcoal Matboard)

    private static func drawDeskEnvironment(
        in ctx: CGContext,
        canvas: CGRect,
        surface: FolioEditorialDeskSurface,
        colorSpace: CGColorSpace
    ) {
        // CoreGraphics origin is bottom-left: top-left is (0, height), bottom-right is (width, 0)
        let topLeft = CGPoint(x: 0, y: canvas.height)
        let bottomRight = CGPoint(x: canvas.width, y: 0)

        let colors: [CGColor]
        let locations: [CGFloat] = [0.0, 0.52, 1.0]
        switch surface {
        case .warmLinen:
            colors = [
                makeColor(colorSpace, 0.926, 0.902, 0.858, 1.0),
                makeColor(colorSpace, 0.880, 0.848, 0.796, 1.0),
                makeColor(colorSpace, 0.814, 0.778, 0.720, 1.0),
            ]
        case .darkroomCharcoal:
            colors = [
                makeColor(colorSpace, 0.148, 0.141, 0.133, 1.0),
                makeColor(colorSpace, 0.104, 0.100, 0.095, 1.0),
                makeColor(colorSpace, 0.068, 0.066, 0.064, 1.0),
            ]
        }

        if let grad = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: locations) {
            ctx.drawLinearGradient(grad, start: topLeft, end: bottomRight, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }

        // Procedural organic linen / darkroom matboard micro-fiber grain (zero external asset files)
        if let textureCG = generateProceduralPaperGrainTexture(surface: surface) {
            ctx.saveGState()
            ctx.setAlpha(surface == .warmLinen ? 0.24 : 0.28)
            ctx.setBlendMode(.softLight)
            ctx.draw(textureCG, in: canvas)
            ctx.restoreGState()
        }

        // Soft natural oblique window daylight cast across top-left toward lower-right (zero hard polygon edges)
        ctx.saveGState()
        let zeroLight = makeColor(colorSpace, 1.0, 0.985, 0.95, 0.0)
        let primaryGlow: CGColor = (surface == .warmLinen)
            ? makeColor(colorSpace, 1.0, 0.988, 0.955, 0.24)
            : makeColor(colorSpace, 0.98, 0.935, 0.865, 0.095)
        let midGlow: CGColor = (surface == .warmLinen)
            ? makeColor(colorSpace, 1.0, 0.985, 0.95, 0.09)
            : makeColor(colorSpace, 0.98, 0.935, 0.865, 0.035)
        if let beamGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [primaryGlow, midGlow, zeroLight] as CFArray,
            locations: [0.0, 0.44, 1.0]
        ) {
            ctx.drawRadialGradient(
                beamGrad,
                startCenter: CGPoint(x: canvas.width * 0.04, y: canvas.height * 0.96),
                startRadius: 0,
                endCenter: CGPoint(x: canvas.width * 0.48, y: canvas.height * 0.56),
                endRadius: canvas.width * 1.05,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        // Secondary soft oblique sunlight shaft using pure smooth cosine-like linear falloff (no clipped hard lines)
        let shaftPeak: CGColor = (surface == .warmLinen)
            ? makeColor(colorSpace, 1.0, 0.992, 0.965, 0.085)
            : makeColor(colorSpace, 0.98, 0.94, 0.88, 0.036)
        if let shaftGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [zeroLight, shaftPeak, zeroLight] as CFArray,
            locations: [0.0, 0.48, 1.0]
        ) {
            ctx.drawLinearGradient(
                shaftGrad,
                start: CGPoint(x: canvas.width * 0.0, y: canvas.height * 0.45),
                end: CGPoint(x: canvas.width * 0.65, y: canvas.height * 1.0),
                options: []
            )
        }
        ctx.restoreGState()
    }

    private static func generateProceduralPaperGrainTexture(surface: FolioEditorialDeskSurface) -> CGImage? {
        let texW = 512
        let texH = 640
        var pixels = [UInt8](repeating: 128, count: texW * texH * 4)

        var seed: UInt64 = (surface == .warmLinen) ? 0x5F3759DF1029A8B7 : 0x2A8E41C79D03F5E1
        @inline(__always)
        func nextRand() -> UInt32 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return UInt32(truncatingIfNeeded: seed >> 33)
        }

        // Precompute subtle warp & weft linen thread offsets for organic weave feel
        var rowBias = [Int](repeating: 0, count: texH)
        var colBias = [Int](repeating: 0, count: texW)
        for y in 0..<texH {
            rowBias[y] = Int(nextRand() % 11) - 5
        }
        for x in 0..<texW {
            colBias[x] = Int(nextRand() % 11) - 5
        }

        for y in 0..<texH {
            let rThread = (surface == .warmLinen) ? ((y % 3 == 0 ? 4 : -2) + rowBias[y]) : (rowBias[y] / 2)
            for x in 0..<texW {
                let cThread = (surface == .warmLinen) ? ((x % 4 == 0 ? 3 : -1) + colBias[x]) : (colBias[x] / 2)
                let micro = Int(nextRand() % 29) - 14
                let combined: Int
                if surface == .warmLinen {
                    combined = 128 + rThread + cThread + micro
                } else {
                    // Darkroom acid-free cotton matboard: finer isotropic stipple grain
                    combined = 128 + (rThread + cThread) / 2 + Int(Double(micro) * 1.15)
                }
                let v = UInt8(min(255, max(0, combined)))
                let idx = (y * texW + x) * 4
                pixels[idx] = v
                pixels[idx + 1] = v
                pixels[idx + 2] = v
                pixels[idx + 3] = 255
            }
        }

        let data = Data(pixels)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: texW,
            height: texH,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: texW * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    // MARK: - 2A. Open Double-Page Magazine Spread

    private static func drawOpenMagazineSpread(
        in ctx: CGContext,
        canvas: CGRect,
        leftPage: CGImage,
        rightPage: CGImage,
        deskSurface: FolioEditorialDeskSurface,
        isDarkPages: Bool,
        colorSpace: CGColorSpace
    ) {
        // 3:4 page proportion -> 3:2 open spread centered with slight upward optical balance
        let singlePageW: CGFloat = 904
        let singlePageH: CGFloat = 1205
        let spreadW = singlePageW * 2.0
        let spreadX = (canvas.width - spreadW) * 0.5
        // CoreGraphics Y=0 is bottom; placing center at 51.5% height puts visual weight slightly above geometric middle
        let spreadY = (canvas.height - singlePageH) * 0.515

        let spreadRect = CGRect(x: spreadX, y: spreadY, width: spreadW, height: singlePageH)
        let leftRect = CGRect(x: spreadX, y: spreadY, width: singlePageW, height: singlePageH)
        let rightRect = CGRect(x: spreadX + singlePageW, y: spreadY, width: singlePageW, height: singlePageH)
        let spineX = spreadRect.midX

        // A. Dual-layer soft tabletop drop shadow strictly tucked inside cover footprint (zero exposed dark top edge)
        let shadowFootprint = CGRect(
            x: spreadRect.minX - 12,
            y: spreadRect.minY - 12,
            width: spreadRect.width + 24,
            height: spreadRect.height + 10
        )
        drawDualLayerTabletopShadow(
            in: ctx,
            rect: shadowFootprint,
            deskSurface: deskSurface,
            colorSpace: colorSpace,
            includeSpinePinch: true
        )

        // B. Realistic layered page stack edges (left, right, and bottom edge thickness)
        drawMagazinePageStackEdges(
            in: ctx,
            spreadRect: spreadRect,
            isDarkPages: isDarkPages,
            colorSpace: colorSpace
        )

        // C. Draw crisp high-resolution left & right pages clipped to clean editorial trim
        ctx.saveGState()
        let trimPath = CGPath(roundedRect: spreadRect, cornerWidth: 2.0, cornerHeight: 2.0, transform: nil)
        ctx.addPath(trimPath)
        ctx.clip()

        // Base paper fill under pages so zero hairline gap ever appears at the spine
        let paperFill = isDarkPages
            ? makeColor(colorSpace, 0.08, 0.08, 0.085, 1.0)
            : makeColor(colorSpace, 0.96, 0.95, 0.92, 1.0)
        ctx.setFillColor(paperFill)
        ctx.fill(spreadRect)

        drawImageAspectFill(leftPage, in: leftRect, ctx: ctx)
        drawImageAspectFill(rightPage, in: rightRect, ctx: ctx)

        // D. Authentic center gutter fold shadow + gentle right-page arch illumination
        drawGutterFoldAndArchLighting(
            in: ctx,
            spreadRect: spreadRect,
            spineX: spineX,
            isDarkPages: isDarkPages,
            colorSpace: colorSpace
        )

        // E. Delicate oblique paper sheen across the entire open spread (unifies printed ink with tabletop daylight)
        let sheenStart = CGPoint(x: spreadRect.minX, y: spreadRect.maxY)
        let sheenEnd = CGPoint(x: spreadRect.maxX, y: spreadRect.minY)
        let sheenHigh = makeColor(colorSpace, 1.0, 0.99, 0.96, isDarkPages ? 0.045 : 0.065)
        let sheenMid = makeColor(colorSpace, 1.0, 1.0, 1.0, 0.0)
        let sheenLow = makeColor(colorSpace, 0.08, 0.06, 0.04, isDarkPages ? 0.07 : 0.035)
        if let sheenGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [sheenHigh, sheenMid, sheenLow] as CFArray,
            locations: [0.0, 0.55, 1.0]
        ) {
            ctx.drawLinearGradient(sheenGrad, start: sheenStart, end: sheenEnd, options: [])
        }
        ctx.restoreGState()

        // F. Ultra-fine physical paper rim highlight along top & left cut edges
        ctx.saveGState()
        let rimColor = isDarkPages
            ? makeColor(colorSpace, 1.0, 0.97, 0.92, 0.14)
            : makeColor(colorSpace, 1.0, 0.995, 0.985, 0.65)
        ctx.setStrokeColor(rimColor)
        ctx.setLineWidth(1.5)
        ctx.move(to: CGPoint(x: spreadRect.minX, y: spreadRect.minY))
        ctx.addLine(to: CGPoint(x: spreadRect.minX, y: spreadRect.maxY))
        ctx.addLine(to: CGPoint(x: spreadRect.maxX, y: spreadRect.maxY))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func drawMagazinePageStackEdges(
        in ctx: CGContext,
        spreadRect: CGRect,
        isDarkPages: Bool,
        colorSpace: CGColorSpace
    ) {
        let layerCount = 6
        let maxSideOffset: CGFloat = 15.0
        let maxBottomOffset: CGFloat = 13.0

        // Back hard-cardboard / heavy cover lip extending subtly along sides and bottom (flush at top)
        let coverLipRect = CGRect(
            x: spreadRect.minX - maxSideOffset - 3.0,
            y: spreadRect.minY - maxBottomOffset - 2.5,
            width: spreadRect.width + (maxSideOffset + 3.0) * 2.0,
            height: spreadRect.height + maxBottomOffset + 2.5
        )
        let coverColor = isDarkPages
            ? makeColor(colorSpace, 0.14, 0.135, 0.13, 1.0)
            : makeColor(colorSpace, 0.85, 0.82, 0.77, 1.0)
        ctx.saveGState()
        ctx.setFillColor(coverColor)
        ctx.addPath(CGPath(roundedRect: coverLipRect, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()

        // Individual stepped paper sheets from bottom-most up to the open top spread
        for i in stride(from: layerCount, through: 1, by: -1) {
            let t = CGFloat(i) / CGFloat(layerCount)
            let sideExpand = maxSideOffset * t
            let bottomDrop = maxBottomOffset * t
            let sheetRect = CGRect(
                x: spreadRect.minX - sideExpand,
                y: spreadRect.minY - bottomDrop,
                width: spreadRect.width + sideExpand * 2.0,
                height: spreadRect.height + bottomDrop
            )
            let shade = 1.0 - t * 0.14
            let sheetFill: CGColor
            let edgeLine: CGColor
            if isDarkPages {
                sheetFill = makeColor(colorSpace, 0.19 * shade, 0.185 * shade, 0.18 * shade, 1.0)
                edgeLine = makeColor(colorSpace, 0.04, 0.04, 0.04, 0.65)
            } else {
                sheetFill = makeColor(colorSpace, 0.945 * shade, 0.925 * shade, 0.885 * shade, 1.0)
                edgeLine = makeColor(colorSpace, 0.64, 0.60, 0.54, 0.36)
            }
            ctx.saveGState()
            let p = CGPath(roundedRect: sheetRect, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil)
            ctx.addPath(p)
            ctx.setFillColor(sheetFill)
            ctx.fillPath()
            ctx.addPath(p)
            ctx.setStrokeColor(edgeLine)
            ctx.setLineWidth(1.0)
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    private static func drawGutterFoldAndArchLighting(
        in ctx: CGContext,
        spreadRect: CGRect,
        spineX: CGFloat,
        isDarkPages: Bool,
        colorSpace: CGColorSpace
    ) {
        let pageW = spreadRect.width * 0.5

        // 1. Left-page gutter valley shadow (wider, soft falloff toward spine because light comes from top-left)
        let leftShadowW = pageW * 0.15
        let leftValleyRect = CGRect(
            x: spineX - leftShadowW,
            y: spreadRect.minY,
            width: leftShadowW,
            height: spreadRect.height
        )
        let leftDarkAlpha: CGFloat = isDarkPages ? 0.58 : 0.34
        let leftMidAlpha: CGFloat = isDarkPages ? 0.22 : 0.11
        if let leftGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                makeColor(colorSpace, 0.05, 0.04, 0.03, 0.0),
                makeColor(colorSpace, 0.05, 0.04, 0.03, leftMidAlpha),
                makeColor(colorSpace, 0.03, 0.025, 0.02, leftDarkAlpha),
            ] as CFArray,
            locations: [0.0, 0.62, 1.0]
        ) {
            ctx.saveGState()
            ctx.clip(to: leftValleyRect)
            ctx.drawLinearGradient(
                leftGrad,
                start: CGPoint(x: leftValleyRect.minX, y: spreadRect.midY),
                end: CGPoint(x: leftValleyRect.maxX, y: spreadRect.midY),
                options: []
            )
            ctx.restoreGState()
        }

        // 2. Right-page immediate crease shadow + natural curved arch highlight
        let rightZoneW = pageW * 0.22
        let rightZoneRect = CGRect(
            x: spineX,
            y: spreadRect.minY,
            width: rightZoneW,
            height: spreadRect.height
        )
        let rightCreaseAlpha: CGFloat = isDarkPages ? 0.52 : 0.28
        let rightArchGlow: CGFloat = isDarkPages ? 0.075 : 0.11
        if let rightGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                makeColor(colorSpace, 0.03, 0.025, 0.02, rightCreaseAlpha),
                makeColor(colorSpace, 0.05, 0.04, 0.03, rightCreaseAlpha * 0.32),
                makeColor(colorSpace, 1.0, 0.99, 0.96, 0.0),
                makeColor(colorSpace, 1.0, 0.99, 0.96, rightArchGlow),
                makeColor(colorSpace, 1.0, 0.99, 0.96, 0.0),
            ] as CFArray,
            locations: [0.0, 0.16, 0.34, 0.62, 1.0]
        ) {
            ctx.saveGState()
            ctx.clip(to: rightZoneRect)
            ctx.drawLinearGradient(
                rightGrad,
                start: CGPoint(x: rightZoneRect.minX, y: spreadRect.midY),
                end: CGPoint(x: rightZoneRect.maxX, y: spreadRect.midY),
                options: []
            )
            ctx.restoreGState()
        }

        // 3. Subtle left-page arch highlight near the left outer curve (5-stop smooth cosine falloff, zero banding on dark paper)
        let leftArchRect = CGRect(
            x: spreadRect.minX + pageW * 0.12,
            y: spreadRect.minY,
            width: pageW * 0.52,
            height: spreadRect.height
        )
        let archPeak: CGFloat = isDarkPages ? 0.048 : 0.072
        if let archGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                makeColor(colorSpace, 1.0, 0.99, 0.96, 0.0),
                makeColor(colorSpace, 1.0, 0.99, 0.96, archPeak * 0.48),
                makeColor(colorSpace, 1.0, 0.99, 0.96, archPeak),
                makeColor(colorSpace, 1.0, 0.99, 0.96, archPeak * 0.48),
                makeColor(colorSpace, 1.0, 0.99, 0.96, 0.0),
            ] as CFArray,
            locations: [0.0, 0.24, 0.50, 0.76, 1.0]
        ) {
            ctx.saveGState()
            ctx.clip(to: leftArchRect)
            ctx.drawLinearGradient(
                archGrad,
                start: CGPoint(x: leftArchRect.minX, y: spreadRect.midY),
                end: CGPoint(x: leftArchRect.maxX, y: spreadRect.midY),
                options: []
            )
            ctx.restoreGState()
        }

        // 4. Crisp 2.5px center binding stitch / crease hairline
        ctx.saveGState()
        ctx.setFillColor(makeColor(colorSpace, 0.02, 0.018, 0.015, isDarkPages ? 0.72 : 0.36))
        ctx.fill(CGRect(x: spineX - 1.25, y: spreadRect.minY, width: 2.5, height: spreadRect.height))
        ctx.restoreGState()
    }

    // MARK: - 2B. Three-Panel Accordion / Triptych Zine Spread

    private static func drawTriptychAccordionSpread(
        in ctx: CGContext,
        canvas: CGRect,
        pages: [CGImage],
        deskSurface: FolioEditorialDeskSurface,
        isDarkPages: Bool,
        colorSpace: CGColorSpace
    ) {
        let panelW: CGFloat = 616
        let panelH: CGFloat = 821 // 3:4 aspect ratio
        let totalW = panelW * 3.0
        let startX = (canvas.width - totalW) * 0.5
        let startY = (canvas.height - panelH) * 0.515
        let fullRect = CGRect(x: startX, y: startY, width: totalW, height: panelH)

        // A. Dual-layer soft shadow tucked cleanly inside accordion booklet footprint (zero dark top rim)
        drawDualLayerTabletopShadow(
            in: ctx,
            rect: fullRect.insetBy(dx: 2, dy: 2),
            deskSurface: deskSurface,
            colorSpace: colorSpace,
            includeSpinePinch: false
        )

        // B. Subtle card thickness along bottom & right edge of heavy folded art stock
        let edgeDepth: CGFloat = 6.5
        let stockEdgeRect = CGRect(
            x: fullRect.minX + 2.0,
            y: fullRect.minY - edgeDepth,
            width: fullRect.width + 3.0,
            height: fullRect.height + edgeDepth
        )
        ctx.saveGState()
        ctx.setFillColor(
            isDarkPages
                ? makeColor(colorSpace, 0.17, 0.165, 0.16, 1.0)
                : makeColor(colorSpace, 0.87, 0.84, 0.79, 1.0)
        )
        ctx.addPath(CGPath(roundedRect: stockEdgeRect, cornerWidth: 2.0, cornerHeight: 2.0, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()

        // C. Draw 3 seamless accordion panels
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: fullRect, cornerWidth: 2.0, cornerHeight: 2.0, transform: nil))
        ctx.clip()

        for idx in 0..<3 {
            let panelRect = CGRect(
                x: startX + CGFloat(idx) * panelW,
                y: startY,
                width: panelW,
                height: panelH
            )
            drawImageAspectFill(pages[min(idx, pages.count - 1)], in: panelRect, ctx: ctx)

            // Accordion facet lighting: panel 0 catches daylight, panel 1 tilts gently away (subtle shade), panel 2 catches daylight again
            if idx == 1 {
                let shadeAlpha: CGFloat = isDarkPages ? 0.11 : 0.065
                ctx.setFillColor(makeColor(colorSpace, 0.06, 0.05, 0.04, shadeAlpha))
                ctx.fill(panelRect)
            } else if idx == 0 {
                let glowAlpha: CGFloat = isDarkPages ? 0.035 : 0.045
                ctx.setFillColor(makeColor(colorSpace, 1.0, 0.99, 0.96, glowAlpha))
                ctx.fill(panelRect)
            }
        }

        // D. Two authentic fold creases: Fold 1 (valley fold) & Fold 2 (mountain peak fold)
        let fold1X = startX + panelW
        let fold2X = startX + panelW * 2.0

        // Valley fold at fold1X
        let valleyRect = CGRect(x: fold1X - 42, y: startY, width: 84, height: panelH)
        if let vGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                makeColor(colorSpace, 0.04, 0.03, 0.02, 0.0),
                makeColor(colorSpace, 0.03, 0.025, 0.02, isDarkPages ? 0.40 : 0.24),
                makeColor(colorSpace, 0.03, 0.025, 0.02, isDarkPages ? 0.18 : 0.10),
                makeColor(colorSpace, 0.04, 0.03, 0.02, 0.0),
            ] as CFArray,
            locations: [0.0, 0.48, 0.56, 1.0]
        ) {
            ctx.saveGState()
            ctx.clip(to: valleyRect)
            ctx.drawLinearGradient(
                vGrad,
                start: CGPoint(x: valleyRect.minX, y: fullRect.midY),
                end: CGPoint(x: valleyRect.maxX, y: fullRect.midY),
                options: []
            )
            ctx.restoreGState()
        }

        // Mountain fold at fold2X (crisp sunlit ridge + soft right falloff)
        let ridgeRect = CGRect(x: fold2X - 24, y: startY, width: 68, height: panelH)
        if let mGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                makeColor(colorSpace, 0.04, 0.03, 0.02, 0.0),
                makeColor(colorSpace, 0.04, 0.03, 0.02, isDarkPages ? 0.16 : 0.09),
                makeColor(colorSpace, 1.0, 0.99, 0.96, isDarkPages ? 0.16 : 0.22),
                makeColor(colorSpace, 1.0, 0.99, 0.96, 0.0),
            ] as CFArray,
            locations: [0.0, 0.30, 0.38, 1.0]
        ) {
            ctx.saveGState()
            ctx.clip(to: ridgeRect)
            ctx.drawLinearGradient(
                mGrad,
                start: CGPoint(x: ridgeRect.minX, y: fullRect.midY),
                end: CGPoint(x: ridgeRect.maxX, y: fullRect.midY),
                options: []
            )
            ctx.restoreGState()
        }

        // Fine crease lines
        ctx.setFillColor(makeColor(colorSpace, 0.02, 0.02, 0.02, isDarkPages ? 0.55 : 0.24))
        ctx.fill(CGRect(x: fold1X - 1.0, y: startY, width: 2.0, height: panelH))
        ctx.setFillColor(makeColor(colorSpace, 1.0, 0.99, 0.96, isDarkPages ? 0.18 : 0.35))
        ctx.fill(CGRect(x: fold2X - 0.75, y: startY, width: 1.5, height: panelH))

        ctx.restoreGState()

        // Top/left crisp edge rim
        ctx.saveGState()
        ctx.setStrokeColor(
            isDarkPages
                ? makeColor(colorSpace, 1.0, 0.97, 0.92, 0.14)
                : makeColor(colorSpace, 1.0, 0.995, 0.985, 0.62)
        )
        ctx.setLineWidth(1.5)
        ctx.move(to: CGPoint(x: fullRect.minX, y: fullRect.minY))
        ctx.addLine(to: CGPoint(x: fullRect.minX, y: fullRect.maxY))
        ctx.addLine(to: CGPoint(x: fullRect.maxX, y: fullRect.maxY))
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: - 2C. Thick Archival Mounted Single Editorial Plate

    private static func drawMountedEditorialPlate(
        in ctx: CGContext,
        canvas: CGRect,
        plate: CGImage,
        deskSurface: FolioEditorialDeskSurface,
        isDarkPages: Bool,
        colorSpace: CGColorSpace
    ) {
        let plateW: CGFloat = 1488
        let plateH: CGFloat = 1984 // exact 3:4
        let plateX = (canvas.width - plateW) * 0.5
        let plateY = (canvas.height - plateH) * 0.51
        let plateRect = CGRect(x: plateX, y: plateY, width: plateW, height: plateH)

        // A. Dual-layer soft daylight drop shadow tucked cleanly beneath the plate
        drawDualLayerTabletopShadow(
            in: ctx,
            rect: plateRect.insetBy(dx: 2, dy: 2),
            deskSurface: deskSurface,
            colorSpace: colorSpace,
            includeSpinePinch: false
        )

        // B. 3-ply archival cotton board bevel edge (right & bottom paper core thickness)
        let bevel: CGFloat = 6.0
        let boardRect = CGRect(
            x: plateRect.minX + 1.0,
            y: plateRect.minY - bevel,
            width: plateRect.width + bevel,
            height: plateRect.height + bevel
        )
        ctx.saveGState()
        ctx.setFillColor(
            isDarkPages
                ? makeColor(colorSpace, 0.20, 0.195, 0.19, 1.0)
                : makeColor(colorSpace, 0.86, 0.83, 0.78, 1.0)
        )
        ctx.addPath(CGPath(roundedRect: boardRect, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()

        // C. Crisp full-resolution editorial plate
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: plateRect, cornerWidth: 2.0, cornerHeight: 2.0, transform: nil))
        ctx.clip()

        drawImageAspectFill(plate, in: plateRect, ctx: ctx)

        // Subtle oblique daylight sheen so the print sits naturally in the tabletop scene
        if let sheenGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                makeColor(colorSpace, 1.0, 0.99, 0.96, isDarkPages ? 0.045 : 0.06),
                makeColor(colorSpace, 1.0, 1.0, 1.0, 0.0),
                makeColor(colorSpace, 0.06, 0.05, 0.04, isDarkPages ? 0.065 : 0.03),
            ] as CFArray,
            locations: [0.0, 0.52, 1.0]
        ) {
            ctx.drawLinearGradient(
                sheenGrad,
                start: CGPoint(x: plateRect.minX, y: plateRect.maxY),
                end: CGPoint(x: plateRect.maxX, y: plateRect.minY),
                options: []
            )
        }
        ctx.restoreGState()

        // D. Crisp cut-paper highlight along sunlit top & left edges
        ctx.saveGState()
        ctx.setStrokeColor(
            isDarkPages
                ? makeColor(colorSpace, 1.0, 0.97, 0.92, 0.16)
                : makeColor(colorSpace, 1.0, 0.995, 0.985, 0.72)
        )
        ctx.setLineWidth(1.5)
        ctx.move(to: CGPoint(x: plateRect.minX, y: plateRect.minY))
        ctx.addLine(to: CGPoint(x: plateRect.minX, y: plateRect.maxY))
        ctx.addLine(to: CGPoint(x: plateRect.maxX, y: plateRect.maxY))
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: - Dual-Layer Soft Physical Shadows & Ambient Finish

    private static func drawDualLayerTabletopShadow(
        in ctx: CGContext,
        rect: CGRect,
        deskSurface: FolioEditorialDeskSurface,
        colorSpace: CGColorSpace,
        includeSpinePinch: Bool
    ) {
        let shadowColorAmbient: CGColor
        let shadowColorContact: CGColor
        switch deskSurface {
        case .warmLinen:
            // Warm umber-tinted shadow (never muddy dead black on warm linen!)
            shadowColorAmbient = makeColor(colorSpace, 0.18, 0.14, 0.10, 0.24)
            shadowColorContact = makeColor(colorSpace, 0.14, 0.11, 0.08, 0.28)
        case .darkroomCharcoal:
            shadowColorAmbient = makeColor(colorSpace, 0.0, 0.0, 0.0, 0.56)
            shadowColorContact = makeColor(colorSpace, 0.0, 0.0, 0.0, 0.68)
        }

        // Layer 1: Wide diffused oblique window shadow (offset right & down -> in CG coords: +x, -y)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 28, height: -46), blur: 86, color: shadowColorAmbient)
        ctx.setFillColor(makeColor(colorSpace, 0.08, 0.07, 0.06, 0.95))
        ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: 8, dy: 8), cornerWidth: 4, cornerHeight: 4, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()

        // Layer 2: Tight contact shadow right beneath the book/card base
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 7, height: -14), blur: 22, color: shadowColorContact)
        ctx.setFillColor(makeColor(colorSpace, 0.08, 0.07, 0.06, 0.95))
        ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: 2, dy: 2), cornerWidth: 3, cornerHeight: 3, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()

        // Optional subtle dark wedge under the central spine lift of an open magazine
        if includeSpinePinch {
            let spineShadowRect = CGRect(x: rect.midX - 44, y: rect.minY - 20, width: 88, height: 24)
            if let sGrad = CGGradient(
                colorsSpace: colorSpace,
                colors: [
                    makeColor(colorSpace, 0.06, 0.05, 0.04, deskSurface == .warmLinen ? 0.24 : 0.45),
                    makeColor(colorSpace, 0.06, 0.05, 0.04, 0.0),
                ] as CFArray,
                locations: [0.0, 1.0]
            ) {
                ctx.saveGState()
                ctx.drawRadialGradient(
                    sGrad,
                    startCenter: CGPoint(x: rect.midX, y: rect.minY - 2),
                    startRadius: 4,
                    endCenter: CGPoint(x: rect.midX, y: rect.minY - 12),
                    endRadius: 56,
                    options: []
                )
                ctx.restoreGState()
            }
            _ = spineShadowRect
        }
    }

    private static func drawAmbientTabletopLightFinish(
        in ctx: CGContext,
        canvas: CGRect,
        surface: FolioEditorialDeskSurface,
        colorSpace: CGColorSpace
    ) {
        // Ultra-subtle edge vignette keeping focus centered on the physical magazine
        let center = CGPoint(x: canvas.midX, y: canvas.midY * 1.02)
        let inner = makeColor(colorSpace, 0.0, 0.0, 0.0, 0.0)
        let outer = makeColor(
            colorSpace,
            surface == .warmLinen ? 0.14 : 0.0,
            surface == .warmLinen ? 0.11 : 0.0,
            surface == .warmLinen ? 0.08 : 0.0,
            surface == .warmLinen ? 0.10 : 0.24
        )
        if let vig = CGGradient(
            colorsSpace: colorSpace,
            colors: [inner, inner, outer] as CFArray,
            locations: [0.0, 0.68, 1.0]
        ) {
            ctx.saveGState()
            ctx.drawRadialGradient(
                vig,
                startCenter: center,
                startRadius: canvas.width * 0.28,
                endCenter: center,
                endRadius: canvas.height * 0.72,
                options: [.drawsAfterEndLocation]
            )
            ctx.restoreGState()
        }
    }

    // MARK: - Helpers

    private static func drawImageAspectFill(_ image: CGImage, in targetRect: CGRect, ctx: CGContext) {
        let imgW = CGFloat(max(1, image.width))
        let imgH = CGFloat(max(1, image.height))
        let scale = max(targetRect.width / imgW, targetRect.height / imgH)
        let drawW = imgW * scale
        let drawH = imgH * scale
        let drawRect = CGRect(
            x: targetRect.midX - drawW * 0.5,
            y: targetRect.midY - drawH * 0.5,
            width: drawW,
            height: drawH
        )
        ctx.saveGState()
        ctx.clip(to: targetRect)
        ctx.draw(image, in: drawRect)
        ctx.restoreGState()
    }

    private static func makeColor(_ space: CGColorSpace, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> CGColor {
        let comps: [CGFloat] = [r, g, b, a]
        return CGColor(colorSpace: space, components: comps) ?? CGColor(red: r, green: g, blue: b, alpha: a)
    }

    private static func isHexDark(_ hex: String) -> Bool {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return false }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return luma < 0.35
    }

    private static func encodeDisplayP3PNG(cgImage: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data as CFMutableData,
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
        return data as Data
    }
}
