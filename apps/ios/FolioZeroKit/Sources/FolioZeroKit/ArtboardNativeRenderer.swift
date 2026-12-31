import CoreGraphics
import CoreImage
import CoreText
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

#if canImport(UIKit)
import UIKit
#endif

/// Whole-page render cache key binding project identity, revision, document, scale, and asset/parameter signature.
public struct ArtboardRenderCacheKey: Hashable, Sendable {
    public let projectId: String
    public let projectRevision: UInt64
    public let documentId: String
    public let scaleBucket: Int
    public let contentSignature: String

    public init(
        projectId: String,
        projectRevision: UInt64,
        documentId: String,
        scale: Double,
        contentSignature: String
    ) {
        self.projectId = projectId
        self.projectRevision = projectRevision
        self.documentId = documentId
        self.scaleBucket = Int((scale * 1000).rounded())
        self.contentSignature = contentSignature
    }

    public var namespaceString: String {
        "\(projectId)#r\(projectRevision)#\(documentId)#s\(scaleBucket)#\(contentSignature)"
    }
}

/// Pure native Core Graphics + Core Text + Core Image Display P3 renderer for FolioZero Scheme C ArtboardDocument.
public final class ArtboardNativeRenderer: @unchecked Sendable {
    public static let shared = ArtboardNativeRenderer()

    private let ciContext: CIContext
    private let softwareCIContext: CIContext
    private let p3ColorSpace: CGColorSpace
    private let cacheLock = NSLock()
    private let gradedImageCache = NSCache<NSString, CGImage>()
    private let matteMaskCache = NSCache<NSString, CGImage>()
    private var matteQualityCache: [String: ForegroundMaskQuality] = [:]
    private var matteNegativeCache: Set<String> = []
    private var textureTileCache: [String: CGImage] = [:]
    private var trackedGradedKeys: Set<String> = []
    private var memoryWarningObservers: [NSObjectProtocol] = []

    public init() {
        _ = ArtboardFontRegistry.ensureBundledFontsRegistered()
        let p3 = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        self.p3ColorSpace = p3
        self.ciContext = CIContext(options: [
            .workingColorSpace: p3,
            .outputColorSpace: p3,
            .useSoftwareRenderer: false,
        ])
        self.softwareCIContext = CIContext(options: [
            .workingColorSpace: p3,
            .outputColorSpace: p3,
            .useSoftwareRenderer: true,
        ])
        // Bounded memory footprint (~80 MB graded plates, ~32 MB matte masks) with automatic OS eviction under pressure.
        self.gradedImageCache.totalCostLimit = 80 * 1024 * 1024
        self.gradedImageCache.countLimit = 24
        self.matteMaskCache.totalCostLimit = 32 * 1024 * 1024
        self.matteMaskCache.countLimit = 16

        #if canImport(UIKit)
        self.memoryWarningObservers.append(
            NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.handleMemoryWarning()
            }
        )
        #endif
        self.memoryWarningObservers.append(
            NotificationCenter.default.addObserver(
                forName: .folioZeroMemoryWarning,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.handleMemoryWarning()
            }
        )
    }

    deinit {
        for observer in memoryWarningObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private static func estimatedByteCost(for image: CGImage) -> Int {
        max(1, image.bytesPerRow * image.height)
    }

    /// Evicts all volatile GPU/CPU image caches upon OS memory pressure.
    public func handleMemoryWarning() {
        clearCaches()
    }

    /// Inspection helper for regression tests verifying cache population and memory-warning eviction.
    public var hasAnyCachedGradedImage: Bool {
        cacheLock.lock()
        let keys = trackedGradedKeys
        cacheLock.unlock()
        for k in keys {
            if gradedImageCache.object(forKey: k as NSString) != nil {
                return true
            }
        }
        return false
    }

    private func makeCGImage(_ ciImage: CIImage, from rect: CGRect, format: CIFormat? = nil, colorSpace: CGColorSpace? = nil) -> CGImage? {
        if FolioGPUBackgroundGate.shared.canSubmitMetalWork {
            FolioGPUBackgroundGate.shared.recordMetalSubmission()
            if let fmt = format {
                if let gpu = ciContext.createCGImage(ciImage, from: rect, format: fmt, colorSpace: colorSpace) {
                    return gpu
                }
                return softwareCIContext.createCGImage(ciImage, from: rect, format: fmt, colorSpace: colorSpace)
            }
            if let gpu = ciContext.createCGImage(ciImage, from: rect) {
                return gpu
            }
            return softwareCIContext.createCGImage(ciImage, from: rect)
        }
        // Non-active / backgrounded: strictly use pure-CPU software CIContext with 0 Metal GPU submissions.
        if let fmt = format {
            return softwareCIContext.createCGImage(ciImage, from: rect, format: fmt, colorSpace: colorSpace)
        }
        return softwareCIContext.createCGImage(ciImage, from: rect)
    }

    public func clearCaches() {
        gradedImageCache.removeAllObjects()
        matteMaskCache.removeAllObjects()
        ciContext.clearCaches()
        softwareCIContext.clearCaches()
        cacheLock.lock()
        trackedGradedKeys.removeAll()
        matteQualityCache.removeAll()
        matteNegativeCache.removeAll()
        textureTileCache.removeAll()
        cacheLock.unlock()
    }

    // MARK: - Public Rendering Entry Points

    /// Runs R1-R4 solver first and renders the solved ArtboardDocument into a Display P3 CGImage.
    /// Set `allowPlaceholderFallback = false` for personal real-photo renders & exports so missing or undecodable photos
    /// NEVER silently degrade to placeholder graphics or bundled samples.
    public func solveAndRender(
        document: ArtboardDocument,
        assets: [String: ArtboardAssetMeta],
        imageProvider: ((String) -> CGImage?)? = nil,
        bindContext: ArtboardBindContext = .empty,
        scale: Double = 1.0,
        allowPlaceholderFallback: Bool = true,
        allowAutoBadge: Bool = true,
        cacheNamespace: String? = nil
    ) -> (image: CGImage?, report: ArtboardSolverResult) {
        let report = ArtboardConstraintSolver.solve(
            document: document,
            assets: assets,
            imageProvider: imageProvider,
            bindContext: bindContext,
            initialExportScale: max(0.9, scale),
            allowPlaceholderFallback: allowPlaceholderFallback,
            allowAutoBadge: allowAutoBadge
        )
        if !allowPlaceholderFallback && report.unresolvedViolations.contains(where: { $0.rule == .R1 }) {
            return (nil, report)
        }
        let effectiveScale = scale < 0.9 ? scale : report.exportScale
        let image = render(
            document: report.document,
            assets: assets,
            photoCrops: report.photoCrops,
            imageProvider: imageProvider,
            bindContext: bindContext,
            scale: effectiveScale,
            allowPlaceholderFallback: allowPlaceholderFallback,
            cacheNamespace: cacheNamespace
        )
        return (image, report)
    }

    /// Renders an ArtboardDocument directly to a Display P3 CGImage (1200x1600 at scale=1.0).
    /// In strict mode (`allowPlaceholderFallback == false`), aborts and returns `nil` if any referenced photo
    /// is missing or fails to decode instead of drawing placeholder boxes.
    public func render(
        document doc: ArtboardDocument,
        assets: [String: ArtboardAssetMeta],
        photoCrops: [String: CGRect] = [:],
        imageProvider: ((String) -> CGImage?)? = nil,
        bindContext: ArtboardBindContext = .empty,
        scale: Double = 1.0,
        allowPlaceholderFallback: Bool = true,
        cacheNamespace: String? = nil
    ) -> CGImage? {
        _ = ArtboardFontRegistry.ensureBundledFontsRegistered()
        let safeScale = max(0.15, min(2.0, scale))
        let pixelW = max(1, Int((doc.canvas.width * safeScale).rounded()))
        let pixelH = max(1, Int((doc.canvas.height * safeScale).rounded()))

        let state = RenderContext(
            doc: doc,
            assets: assets,
            photoCrops: photoCrops,
            imageProvider: imageProvider,
            bindContext: bindContext,
            scale: CGFloat(safeScale),
            allowPlaceholderFallback: allowPlaceholderFallback,
            cacheNamespace: cacheNamespace ?? doc.id
        )

        // Strict pre-flight: verify every photo node has real decoded pixels before allocating or returning output.
        if !allowPlaceholderFallback {
            if !verifyAllPhotoNodesDecodable(nodes: doc.nodes, state: state) {
                return nil
            }
        }

        guard let ctx = CGContext(
            data: nil,
            width: pixelW,
            height: pixelH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: p3ColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldSmoothFonts(true)
        ctx.interpolationQuality = .high

        // Flip to Artboard top-left origin (y downward) in unit coordinates (0..1200, 0..height)
        ctx.translateBy(x: 0, y: CGFloat(pixelH))
        ctx.scaleBy(x: CGFloat(safeScale), y: -CGFloat(safeScale))

        let canvasRect = CGRect(x: 0, y: 0, width: doc.canvas.width, height: doc.canvas.height)

        // 1. Canvas background
        fillPath(
            CGPath(rect: canvasRect, transform: nil),
            in: ctx,
            paint: doc.canvas.background,
            bbox: canvasRect,
            fillRule: .winding,
            state: state,
            currentColor: nil
        )

        // 2. Canvas under-textures
        renderCanvasTextures(layer: .under, in: ctx, canvasRect: canvasRect, state: state)

        // 3. Render document node tree in z-order
        for (idx, node) in doc.nodes.enumerated() {
            renderNode(node, path: [idx], in: ctx, state: state, currentColor: nil)
        }

        // 4. Canvas over-textures (automatically punching out all photo windows per R1)
        renderCanvasTextures(layer: .over, in: ctx, canvasRect: canvasRect, state: state)

        if !allowPlaceholderFallback && state.tracker.missingAssetEncountered {
            return nil
        }

        return ctx.makeImage()
    }

    /// Encodes a rendered Display P3 CGImage as high-quality JPEG preserving Display P3 ICC profile.
    public func exportDisplayP3JPEGData(from cgImage: CGImage, quality: Double = 0.92) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: max(0.5, min(1.0, quality)),
        ]
        CGImageDestinationAddImage(dest, cgImage, opts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    /// Composes multiple rendered CGImages into an evenly tiled contact sheet (Display P3).
    public func composeContactSheet(
        images: [CGImage],
        columns: Int,
        tileWidth: Int = 450,
        tileHeight: Int = 600,
        gap: Int = 24,
        backgroundHex: String = "#1C1B1A"
    ) -> CGImage? {
        guard !images.isEmpty, columns > 0 else { return nil }
        let rows = (images.count + columns - 1) / columns
        let totalW = gap + columns * (tileWidth + gap)
        let totalH = gap + rows * (tileHeight + gap)

        guard let ctx = CGContext(
            data: nil,
            width: totalW,
            height: totalH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: p3ColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let bg = (ArtboardColor.parse(backgroundHex) ?? .black).cgColor
        ctx.setFillColor(bg)
        ctx.fill(CGRect(x: 0, y: 0, width: totalW, height: totalH))
        ctx.interpolationQuality = .high

        for (index, img) in images.enumerated() {
            let col = index % columns
            let row = index / columns
            let x = gap + col * (tileWidth + gap)
            // Unflipped CGContext: row 0 is at the top
            let y = totalH - gap - (row + 1) * tileHeight - row * gap
            ctx.draw(img, in: CGRect(x: x, y: y, width: tileWidth, height: tileHeight))
        }
        return ctx.makeImage()
    }

    /// Seamlessly merges a cross-spread left and right page (typically 1200×1600 each) into one wide horizontal
    /// spread image (2400×1600 Display P3) for WeChat / chat sharing without splitting the photo in half.
    /// Optionally overlays a subtle book-spine fold shadow along the center gutter when pages do not already carry one.
    public func composeCrossSpreadImage(
        left: CGImage,
        right: CGImage,
        addSpineShadow: Bool = false
    ) -> CGImage? {
        let totalW = left.width + right.width
        let totalH = max(left.height, right.height)
        guard totalW > 0, totalH > 0 else { return nil }

        guard let ctx = CGContext(
            data: nil,
            width: totalW,
            height: totalH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: p3ColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        ctx.draw(left, in: CGRect(x: 0, y: 0, width: left.width, height: totalH))
        ctx.draw(right, in: CGRect(x: left.width, y: 0, width: right.width, height: totalH))

        if addSpineShadow {
            let seamX = CGFloat(left.width)
            let span = max(24.0, CGFloat(totalW) * 0.022)
            let colors: [CGColor] = [
                CGColor(colorSpace: p3ColorSpace, components: [0, 0, 0, 0.0])!,
                CGColor(colorSpace: p3ColorSpace, components: [0, 0, 0, 0.07])!,
                CGColor(colorSpace: p3ColorSpace, components: [0, 0, 0, 0.16])!,
                CGColor(colorSpace: p3ColorSpace, components: [1, 1, 1, 0.06])!,
                CGColor(colorSpace: p3ColorSpace, components: [0, 0, 0, 0.07])!,
                CGColor(colorSpace: p3ColorSpace, components: [0, 0, 0, 0.0])!,
            ]
            let locations: [CGFloat] = [0.0, 0.36, 0.495, 0.515, 0.68, 1.0]
            if let grad = CGGradient(colorsSpace: p3ColorSpace, colors: colors as CFArray, locations: locations) {
                ctx.saveGState()
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: seamX - span, y: 0),
                    end: CGPoint(x: seamX + span, y: 0),
                    options: []
                )
                ctx.restoreGState()
            }
        }
        return ctx.makeImage()
    }

    /// Detects dead-black letterbox borders or circular fisheye black corners on an image in normalized 0...1 top-left coordinates.
    /// Returns a safe inset rect strictly inside real photographic pixels when genuine black framing/vignette corners are found,
    /// or `nil` for normal full-frame photos (including authentic dark night photos, which are guarded by luminance variance).
    public static func detectBlackBorderSafeInset(in cgImage: CGImage) -> CGRect? {
        let n = 64
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var rgba = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(
            data: &rgba,
            width: n,
            height: n,
            bitsPerComponent: 8,
            bytesPerRow: n * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: n, height: n))

        var lum = [Double](repeating: 0, count: n * n)
        for i in 0..<(n * n) {
            let off = i * 4
            lum[i] = (0.2126 * Double(rgba[off]) + 0.7152 * Double(rgba[off + 1]) + 0.0722 * Double(rgba[off + 2])) / 255.0
        }

        // Compute center luminance (inner 50% box) so naturally pitch-black night scenes are never falsely trimmed
        var centerSum = 0.0
        var centerCount = 0
        for y in (n / 4)..<(3 * n / 4) {
            for x in (n / 4)..<(3 * n / 4) {
                centerSum += lum[y * n + x]
                centerCount += 1
            }
        }
        let centerMean = centerCount > 0 ? centerSum / Double(centerCount) : 0.0
        guard centerMean >= 0.085 else { return nil }

        let blackThresh = 0.032
        let maxTrim = Int(Double(n) * 0.20)

        func rowIsBlack(_ y: Int) -> Bool {
            var dark = 0
            for x in 0..<n where lum[y * n + x] < blackThresh { dark += 1 }
            return Double(dark) / Double(n) >= 0.86
        }
        func colIsBlack(_ x: Int) -> Bool {
            var dark = 0
            for y in 0..<n where lum[y * n + x] < blackThresh { dark += 1 }
            return Double(dark) / Double(n) >= 0.86
        }

        var top = 0
        while top < maxTrim && rowIsBlack(top) { top += 1 }
        var bottom = 0
        while bottom < maxTrim && rowIsBlack(n - 1 - bottom) { bottom += 1 }
        var left = 0
        while left < maxTrim && colIsBlack(left) { left += 1 }
        var right = 0
        while right < maxTrim && colIsBlack(n - 1 - right) { right += 1 }

        // Also detect circular/diagonal fisheye black corner arcs (all 4 corners dark while center/edges are bright)
        let cornerSize = 8
        func cornerTriangleBlackRatio(xCorner: Int, yCorner: Int, dx: Int, dy: Int) -> Double {
            var dark = 0
            var total = 0
            for i in 0..<cornerSize {
                for j in 0..<(cornerSize - i) {
                    let x = xCorner + dx * i
                    let y = yCorner + dy * j
                    if lum[y * n + x] < 0.055 { dark += 1 }
                    total += 1
                }
            }
            return total > 0 ? Double(dark) / Double(total) : 0.0
        }
        let cTL = cornerTriangleBlackRatio(xCorner: 0, yCorner: 0, dx: 1, dy: 1)
        let cTR = cornerTriangleBlackRatio(xCorner: n - 1, yCorner: 0, dx: -1, dy: 1)
        let cBL = cornerTriangleBlackRatio(xCorner: 0, yCorner: n - 1, dx: 1, dy: -1)
        let cBR = cornerTriangleBlackRatio(xCorner: n - 1, yCorner: n - 1, dx: -1, dy: -1)
        let edgeMidMean = (
            lum[2 * n + n / 2] + lum[(n - 3) * n + n / 2] +
            lum[(n / 2) * n + 2] + lum[(n / 2) * n + (n - 3)]
        ) * 0.25
        let fisheyeCorners = (
            cTL >= 0.60 && cTR >= 0.60 && cBL >= 0.60 && cBR >= 0.60 &&
            centerMean >= 0.12 && edgeMidMean >= 0.08
        )

        if fisheyeCorners {
            // Compute exact horizontal & vertical safe insets so all 4 corners of the cropped rect land cleanly inside bright pixels
            let maxFisheyeX = Int(Double(n) * 0.16)
            let maxFisheyeY = Int(Double(n) * 0.14)
            var insetX = max(4, max(left, right))
            var insetY = max(2, max(top, bottom))
            while insetX < maxFisheyeX {
                let pTL = lum[insetY * n + insetX]
                let pTR = lum[insetY * n + (n - 1 - insetX)]
                let pBL = lum[(n - 1 - insetY) * n + insetX]
                let pBR = lum[(n - 1 - insetY) * n + (n - 1 - insetX)]
                if min(min(pTL, pTR), min(pBL, pBR)) >= 0.065 {
                    break
                }
                insetX += 1
                if insetY < maxFisheyeY && insetX % 2 == 0 {
                    insetY += 1
                }
            }
            // Add 1 sample pixel safety margin against curved feathering
            left = max(left, min(maxFisheyeX, insetX + 1))
            right = max(right, min(maxFisheyeX, insetX + 1))
            top = max(top, min(maxFisheyeY, insetY + 1))
            bottom = max(bottom, min(maxFisheyeY, insetY + 1))
        }

        // Ignore 1px edge noise; require meaningful black border (>= 2/64 ≈ 3.1%)
        let totalTrim = top + bottom + left + right
        guard totalTrim >= 2 else { return nil }
        if top < 2 && bottom < 2 && left < 2 && right < 2 { return nil }

        // Add 1-sample safety margin on trimmed edges to clear compression halo
        let padTop = top >= 2 ? min(maxTrim, top + 1) : 0
        let padBottom = bottom >= 2 ? min(maxTrim, bottom + 1) : 0
        let padLeft = left >= 2 ? min(maxTrim, left + 1) : 0
        let padRight = right >= 2 ? min(maxTrim, right + 1) : 0

        let nx = Double(padLeft) / Double(n)
        let ny = Double(padTop) / Double(n)
        let nw = max(0.55, 1.0 - Double(padLeft + padRight) / Double(n))
        let nh = max(0.55, 1.0 - Double(padTop + padBottom) / Double(n))
        return CGRect(x: nx, y: ny, width: nw, height: nh)
    }

    // MARK: - Internal Render Context

    private final class RenderFailureTracker {
        var missingAssetEncountered = false
    }

    private struct RenderContext {
        let doc: ArtboardDocument
        let assets: [String: ArtboardAssetMeta]
        let photoCrops: [String: CGRect]
        let imageProvider: ((String) -> CGImage?)?
        let bindContext: ArtboardBindContext
        let scale: CGFloat
        let allowPlaceholderFallback: Bool
        let cacheNamespace: String
        let tracker = RenderFailureTracker()
    }

    private func verifyAllPhotoNodesDecodable(nodes: [ArtboardNode], state: RenderContext) -> Bool {
        for node in nodes {
            switch node {
            case .group(let g):
                if !verifyAllPhotoNodesDecodable(nodes: g.children, state: state) {
                    return false
                }
            case .photo(let p):
                guard let asset = state.assets[p.asset],
                      let img = resolvePhotoImage(for: asset, state: state),
                      img.width > 0, img.height > 0
                else {
                    return false
                }
            default:
                break
            }
        }
        return true
    }

    private func resolvePhotoImage(for asset: ArtboardAssetMeta, state: RenderContext) -> CGImage? {
        if let provider = state.imageProvider {
            if let provided = provider(asset.file) {
                return provided
            }
            if !state.allowPlaceholderFallback {
                return nil
            }
        }
        return ArtboardBuiltInLibrary.loadCGImage(for: asset.file)
    }

    /// Computes a fast deterministic pixel-content + dimension fingerprint for a CGImage
    /// so reusing the same asset file/slot identifier with different image pixels NEVER hits stale cache entries.
    public static func imageContentFingerprint(for image: CGImage) -> String {
        var hasher = SHA256()
        let header: [UInt64] = [
            UInt64(image.width),
            UInt64(image.height),
            UInt64(image.bitsPerComponent),
            UInt64(image.bitsPerPixel),
            UInt64(image.bytesPerRow),
            UInt64(image.bitmapInfo.rawValue),
        ]
        header.withUnsafeBytes { hasher.update(bufferPointer: $0) }
        if let csName = image.colorSpace?.name as String? {
            hasher.update(data: Data(csName.utf8))
        }

        if let cfData = image.dataProvider?.data {
            let totalBytes = CFDataGetLength(cfData)
            if let basePtr = CFDataGetBytePtr(cfData), totalBytes > 0 {
                if totalBytes <= 65_536 {
                    hasher.update(bufferPointer: UnsafeRawBufferPointer(start: basePtr, count: totalBytes))
                } else {
                    // Hash 64 evenly strided 1024-byte slices across the whole buffer + exact center row
                    let sampleSize = 1024
                    let sampleCount = 64
                    let maxStart = max(0, totalBytes - sampleSize)
                    for i in 0..<sampleCount {
                        let offset = (maxStart * i) / max(1, sampleCount - 1)
                        let len = min(sampleSize, totalBytes - offset)
                        hasher.update(bufferPointer: UnsafeRawBufferPointer(start: basePtr.advanced(by: offset), count: len))
                    }
                    let centerRowOffset = (image.height / 2) * image.bytesPerRow
                    if centerRowOffset < totalBytes {
                        let len = min(image.bytesPerRow, totalBytes - centerRowOffset)
                        hasher.update(bufferPointer: UnsafeRawBufferPointer(start: basePtr.advanced(by: centerRowOffset), count: len))
                    }
                }
            }
        } else {
            // Fallback for synthetic/lazy CGImages without accessible dataProvider bytes
            let thumbSide = 16
            var buf = [UInt8](repeating: 0, count: thumbSide * thumbSide * 4)
            let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            if let ctx = CGContext(
                data: &buf,
                width: thumbSide,
                height: thumbSide,
                bitsPerComponent: 8,
                bytesPerRow: thumbSide * 4,
                space: srgb,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) {
                ctx.interpolationQuality = .low
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: thumbSide, height: thumbSide))
                buf.withUnsafeBytes { hasher.update(bufferPointer: $0) }
            }
        }

        let digest = hasher.finalize()
        let hex = digest.prefix(16).map { String(format: "%02x", $0) }.joined()
        return "\(hex)_\(image.width)x\(image.height)"
    }

    // MARK: - Node Dispatch

    private func renderNode(
        _ node: ArtboardNode,
        path: [Int],
        in ctx: CGContext,
        state: RenderContext,
        currentColor: String?
    ) {
        let opacity = node.opacity
        guard opacity > 0.001 else { return }

        ctx.saveGState()
        defer { ctx.restoreGState() }

        let blend = node.blend
        if blend != .normal {
            ctx.setBlendMode(blend.cgBlendMode)
        }

        switch node {
        case .group(let g):
            let tx = CGFloat(g.x ?? 0)
            let ty = CGFloat(g.y ?? 0)
            let rad = CGFloat((g.rotate ?? 0) * .pi / 180.0)
            let sc = CGFloat(g.scale ?? 1.0)
            ctx.translateBy(x: tx, y: ty)
            if abs(rad) > 1e-6 { ctx.rotate(by: rad) }
            if abs(sc - 1.0) > 1e-6 { ctx.scaleBy(x: sc, y: sc) }

            let needsLayer = opacity < 0.999 || g.shadow != nil
            if let sh = g.shadow {
                applyShadow(sh, in: ctx, state: state, currentColor: currentColor)
            }
            if needsLayer {
                ctx.setAlpha(CGFloat(opacity))
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            }
            if let clipD = g.clip, let parsed = try? ArtboardSVGPathParser.parse(clipD) {
                ctx.addPath(parsed.cgPath)
                ctx.clip()
            }
            for (cIdx, child) in g.children.enumerated() {
                renderNode(child, path: path + [cIdx], in: ctx, state: state, currentColor: currentColor)
            }
            if needsLayer {
                ctx.endTransparencyLayer()
            }

        case .use(let u):
            guard let sym = state.doc.designSystem.symbols?[u.symbol] else { return }
            let rad = CGFloat((u.rotate ?? 0) * .pi / 180.0)
            let sc = CGFloat(u.scale ?? 1.0)
            ctx.translateBy(x: CGFloat(u.x), y: CGFloat(u.y))
            if abs(rad) > 1e-6 { ctx.rotate(by: rad) }
            if abs(sc - 1.0) > 1e-6 { ctx.scaleBy(x: sc, y: sc) }
            let needsLayer = opacity < 0.999
            if needsLayer {
                ctx.setAlpha(CGFloat(opacity))
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            }
            renderNode(sym, path: [], in: ctx, state: state, currentColor: u.color ?? currentColor)
            if needsLayer {
                ctx.endTransparencyLayer()
            }

        case .rect(let r):
            applyLeafOpacityAndRotate(node: node, opacity: opacity, in: ctx)
            let rect = CGRect(x: r.x, y: r.y, width: r.w, height: r.h)
            if let rid = r.id, rid.hasPrefix("colophon::ex_libris_stamp") {
                drawExLibrisCopperStamp(
                    in: rect,
                    strokePaint: r.stroke ?? "copper",
                    in: ctx,
                    state: state,
                    currentColor: currentColor
                )
                return
            }
            let radius = min(CGFloat(r.r ?? 0), min(rect.width, rect.height) * 0.5)
            let cgPath = radius > 0.1
                ? CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
                : CGPath(rect: rect, transform: nil)
            drawShape(
                path: cgPath,
                bbox: rect,
                fill: r.fill,
                stroke: r.stroke,
                strokeWidth: r.strokeWidth,
                dash: r.dash,
                cap: nil,
                join: nil,
                fillRule: .winding,
                shadow: r.shadow,
                texture: r.texture,
                in: ctx,
                state: state,
                currentColor: currentColor
            )

        case .ellipse(let e):
            applyLeafOpacityAndRotate(node: node, opacity: opacity, in: ctx)
            let rect = CGRect(x: e.cx - e.rx, y: e.cy - e.ry, width: e.rx * 2, height: e.ry * 2)
            let cgPath = CGPath(ellipseIn: rect, transform: nil)
            drawShape(
                path: cgPath,
                bbox: rect,
                fill: e.fill,
                stroke: e.stroke,
                strokeWidth: e.strokeWidth,
                dash: e.dash,
                cap: nil,
                join: nil,
                fillRule: .winding,
                shadow: e.shadow,
                texture: nil,
                in: ctx,
                state: state,
                currentColor: currentColor
            )

        case .line(let l):
            applyLeafOpacityAndRotate(node: node, opacity: opacity, in: ctx)
            let cgPath = CGMutablePath()
            cgPath.move(to: CGPoint(x: l.x1, y: l.y1))
            cgPath.addLine(to: CGPoint(x: l.x2, y: l.y2))
            strokePath(
                cgPath,
                in: ctx,
                paint: l.stroke,
                strokeWidth: l.strokeWidth ?? 1,
                dash: l.dash,
                cap: l.cap,
                join: nil,
                state: state,
                currentColor: currentColor
            )

        case .path(let p):
            applyLeafOpacityAndRotate(node: node, opacity: opacity, in: ctx)
            guard let parsed = try? ArtboardSVGPathParser.parse(p.d) else { return }
            let bbox = parsed.cgPath.boundingBoxOfPath
            drawShape(
                path: parsed.cgPath,
                bbox: bbox,
                fill: p.fill,
                stroke: p.stroke,
                strokeWidth: p.strokeWidth,
                dash: p.dash,
                cap: p.cap,
                join: p.join,
                fillRule: (p.fillRule ?? .nonzero).cgFillRule,
                shadow: p.shadow,
                texture: p.texture,
                in: ctx,
                state: state,
                currentColor: currentColor
            )

        case .text(let t):
            applyLeafOpacityAndRotate(node: node, opacity: opacity, in: ctx)
            renderTextNode(t, in: ctx, state: state, currentColor: currentColor)

        case .photo(let p):
            applyLeafOpacityAndRotate(node: node, opacity: 1.0, in: ctx)
            renderPhotoNode(p, path: path, in: ctx, state: state)
        }
    }

    private func applyLeafOpacityAndRotate(node: ArtboardNode, opacity: Double, in ctx: CGContext) {
        if opacity < 0.999 {
            ctx.setAlpha(CGFloat(opacity))
        }
        let deg = node.rotate
        if abs(deg) > 1e-6 {
            let box: CGRect
            if case .text(let t) = node {
                box = CGRect(x: t.x, y: t.y, width: t.w, height: t.h)
            } else {
                box = ArtboardConstraintSolver.leafLocalBBox(for: node)
            }
            ctx.translateBy(x: box.midX, y: box.midY)
            ctx.rotate(by: CGFloat(deg * .pi / 180.0))
            ctx.translateBy(x: -box.midX, y: -box.midY)
        }
    }

    // MARK: - Shape Drawing (Fill, Gradient, Texture, Shadow, Stroke)

    private func drawShape(
        path: CGPath,
        bbox: CGRect,
        fill: String?,
        stroke: String?,
        strokeWidth: Double?,
        dash: [Double]?,
        cap: ArtboardLineCap?,
        join: ArtboardLineJoin?,
        fillRule: CGPathFillRule,
        shadow: ArtboardShadow?,
        texture: ArtboardTexture?,
        in ctx: CGContext,
        state: RenderContext,
        currentColor: String?
    ) {
        let hasFill = (fill != nil && fill != "none")
        let hasStroke = (stroke != nil && stroke != "none")

        if hasFill {
            ctx.saveGState()
            if let sh = shadow {
                applyShadow(sh, in: ctx, state: state, currentColor: currentColor)
            }
            fillPath(path, in: ctx, paint: fill, bbox: bbox, fillRule: fillRule, state: state, currentColor: currentColor)
            ctx.restoreGState()
        }

        if let tex = texture {
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip(using: fillRule)
            ctx.setBlendMode(.multiply)
            drawTexture(tex, in: bbox, context: ctx, state: state)
            ctx.restoreGState()
        }

        if hasStroke {
            ctx.saveGState()
            if !hasFill, let sh = shadow {
                applyShadow(sh, in: ctx, state: state, currentColor: currentColor)
            }
            strokePath(
                path,
                in: ctx,
                paint: stroke,
                strokeWidth: strokeWidth ?? 1,
                dash: dash,
                cap: cap,
                join: join,
                state: state,
                currentColor: currentColor
            )
            ctx.restoreGState()
        }
    }

    private func applyShadow(
        _ shadow: ArtboardShadow,
        in ctx: CGContext,
        state: RenderContext,
        currentColor: String?
    ) {
        let baseCol = state.doc.designSystem.resolveSolidColor(
            shadow.color ?? "#000000",
            currentColor: currentColor,
            fallback: .black
        )
        let alpha = shadow.opacity ?? 0.3
        let shColor = baseCol.withAlpha(baseCol.a * alpha).cgColor
        // CGContext shadow offset is in device space (y upward), whereas Artboard dy is downward.
        let offset = CGSize(
            width: CGFloat(shadow.dx ?? 0) * state.scale,
            height: CGFloat(-shadow.dy) * state.scale
        )
        ctx.setShadow(offset: offset, blur: CGFloat(shadow.blur) * state.scale, color: shColor)
    }

    private func fillPath(
        _ path: CGPath,
        in ctx: CGContext,
        paint: String?,
        bbox: CGRect,
        fillRule: CGPathFillRule,
        state: RenderContext,
        currentColor: String?
    ) {
        switch state.doc.designSystem.resolvePaint(paint, currentColor: currentColor) {
        case .none:
            return
        case .solid(let color):
            ctx.setFillColor(color.cgColor)
            ctx.addPath(path)
            ctx.fillPath(using: fillRule)
        case .gradient(let grad):
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip(using: fillRule)
            let colors: [CGColor] = grad.stops.map { stop in
                let c = state.doc.designSystem.resolveSolidColor(stop.color, currentColor: currentColor)
                return c.withAlpha(c.a * (stop.opacity ?? 1.0)).cgColor
            }
            let locations: [CGFloat] = grad.stops.map { CGFloat($0.offset) }
            if let cgGrad = CGGradient(
                colorsSpace: p3ColorSpace,
                colors: colors as CFArray,
                locations: locations
            ) {
                let start = CGPoint(
                    x: bbox.minX + CGFloat(grad.x1) * bbox.width,
                    y: bbox.minY + CGFloat(grad.y1) * bbox.height
                )
                let end = CGPoint(
                    x: bbox.minX + CGFloat(grad.x2) * bbox.width,
                    y: bbox.minY + CGFloat(grad.y2) * bbox.height
                )
                ctx.drawLinearGradient(
                    cgGrad,
                    start: start,
                    end: end,
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
            ctx.restoreGState()
        }
    }

    private func strokePath(
        _ path: CGPath,
        in ctx: CGContext,
        paint: String?,
        strokeWidth: Double,
        dash: [Double]?,
        cap: ArtboardLineCap?,
        join: ArtboardLineJoin?,
        state: RenderContext,
        currentColor: String?
    ) {
        let resolved = state.doc.designSystem.resolvePaint(paint, currentColor: currentColor)
        guard resolved != .none else { return }
        let color: ArtboardColor
        switch resolved {
        case .solid(let c): color = c
        case .gradient(let g):
            color = state.doc.designSystem.resolveSolidColor(g.stops.first?.color, currentColor: currentColor)
        case .none: return
        }

        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(CGFloat(strokeWidth))
        if let cap { ctx.setLineCap(cap.cgLineCap) }
        if let join { ctx.setLineJoin(join.cgLineJoin) }
        if let dash, dash.count >= 2 {
            let lengths = dash.map { CGFloat($0) }
            ctx.setLineDash(phase: 0, lengths: lengths)
        }
        ctx.addPath(path)
        ctx.strokePath()
    }

    // MARK: - Text Rendering (Horizontal Core Text + Exact Columnar Vertical-RL)

    private func renderTextNode(
        _ node: ArtboardTextNode,
        in ctx: CGContext,
        state: RenderContext,
        currentColor: String?
    ) {
        let displayText = state.bindContext.resolveText(for: node)
        guard !displayText.isEmpty else { return }

        let style = state.doc.resolveTextStyle(for: node)
        var didFallback = false
        let font = ArtboardFontRegistry.makeCTFont(style: style, didFallback: &didFallback)
        let fgColor = state.doc.designSystem.resolveSolidColor(style.fill, currentColor: currentColor)

        if node.writingMode == .verticalRL {
            renderVerticalText(node, text: displayText, style: style, font: font, fgColor: fgColor, in: ctx, state: state, currentColor: currentColor)
        } else {
            renderHorizontalText(node, text: displayText, style: style, font: font, fgColor: fgColor, in: ctx, state: state, currentColor: currentColor)
        }
    }

    private func renderHorizontalText(
        _ node: ArtboardTextNode,
        text: String,
        style: ArtboardResolvedTextStyle,
        font: CTFont,
        fgColor: ArtboardColor,
        in ctx: CGContext,
        state: RenderContext,
        currentColor: String?
    ) {
        let align = node.align ?? .start
        let vAlign = node.vAlign ?? .top
        let box = CGRect(x: node.x, y: node.y, width: node.w, height: node.h)

        let lineHeightPx = CGFloat(style.size * style.lineHeight)
        let isExplicitSingleLine = !text.contains("\n") && box.height < lineHeightPx * 1.85

        // Build lines via CTFramesetter; for single-line boxes that barely clip due to metric delta, avoid spurious wrap
        var effectiveKern = CGFloat(style.letterSpacing)
        var layoutWidth = max(1, box.width)

        func buildLines(width: CGFloat, kern: CGFloat, strokeSpec: (CGColor, CGFloat)? = nil) -> [CTLine] {
            var s = style
            s.letterSpacing = Double(kern)
            let baseAttr = NSMutableAttributedString(
                attributedString: ArtboardConstraintSolver.makeHorizontalAttributedString(
                    text: text,
                    font: font,
                    style: s,
                    align: align,
                    color: fgColor.cgColor
                )
            )
            if let (stColor, stWidth) = strokeSpec {
                // Positive strokeWidth % in Core Text draws outline only (we draw 2x width under fill)
                let pct = (stWidth * 2.0) / max(1, CGFloat(style.size)) * 100.0
                let fullRange = NSRange(location: 0, length: baseAttr.length)
                baseAttr.addAttribute(NSAttributedString.Key(kCTStrokeColorAttributeName as String), value: stColor, range: fullRange)
                baseAttr.addAttribute(NSAttributedString.Key(kCTStrokeWidthAttributeName as String), value: pct, range: fullRange)
            }
            let framesetter = CTFramesetterCreateWithAttributedString(baseAttr)
            let pathRect = CGRect(x: 0, y: 0, width: width, height: 100_000)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: baseAttr.length), CGPath(rect: pathRect, transform: nil), nil)
            return CTFrameGetLines(frame) as? [CTLine] ?? []
        }

        var lines = buildLines(width: layoutWidth, kern: effectiveKern)
        if isExplicitSingleLine && lines.count > 1 {
            // Check single-line natural width; widen layout slightly or compress kern slightly so titles don't orphan 1 char
            let singleLine = buildLines(width: 20_000, kern: effectiveKern)
            if let first = singleLine.first {
                let natW = CGFloat(CTLineGetTypographicBounds(first, nil, nil, nil))
                if natW <= box.width * 1.12 {
                    layoutWidth = natW + 4
                    lines = singleLine
                } else if effectiveKern > 0 {
                    effectiveKern *= 0.65
                    let retry = buildLines(width: box.width + 6, kern: effectiveKern)
                    if retry.count == 1 {
                        layoutWidth = box.width + 6
                        lines = retry
                    }
                }
            }
        }
        guard !lines.isEmpty else { return }

        let totalHeight = CGFloat(lines.count) * lineHeightPx
        let startY: CGFloat
        switch vAlign {
        case .top: startY = box.minY
        case .middle: startY = box.minY + (box.height - totalHeight) * 0.5
        case .bottom: startY = box.maxY - totalHeight
        }

        // Compute exact horizontal placement and tight visual bounding box (for pillBadge)
        var linePositions: [(line: CTLine, x: CGFloat, baselineY: CGFloat, width: CGFloat)] = []
        var unionMinX = CGFloat.greatestFiniteMagnitude
        var unionMaxX = -CGFloat.greatestFiniteMagnitude
        var unionMinY = CGFloat.greatestFiniteMagnitude
        var unionMaxY = -CGFloat.greatestFiniteMagnitude

        let fontAscent = CTFontGetAscent(font)
        let fontDescent = CTFontGetDescent(font)
        let fontContentH = fontAscent + fontDescent

        for (idx, line) in lines.enumerated() {
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            var lineW = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
            // Subtract trailing whitespace width so right/center alignment feels visually centered
            let trailingWS = CGFloat(CTLineGetTrailingWhitespaceWidth(line))
            if trailingWS > 0 && trailingWS < lineW {
                lineW -= trailingWS
            }
            // Also trim trailing kern added by kCTKernAttributeName after the final glyph
            if effectiveKern > 0 && lineW > effectiveKern {
                lineW -= effectiveKern
            }

            let lineX: CGFloat
            switch align {
            case .start, .justify:
                lineX = box.minX
            case .center:
                lineX = box.minX + (box.width - lineW) * 0.5
            case .end:
                lineX = box.maxX - lineW
            }

            let lineTop = startY + CGFloat(idx) * lineHeightPx
            let halfLeading = (lineHeightPx - fontContentH) * 0.5
            let baselineY = lineTop + halfLeading + fontAscent

            linePositions.append((line, lineX, baselineY, lineW))
            unionMinX = min(unionMinX, lineX)
            unionMaxX = max(unionMaxX, lineX + lineW)
            unionMinY = min(unionMinY, lineTop)
            unionMaxY = max(unionMaxY, lineTop + lineHeightPx)
        }

        // Draw pillBadge behind measured text if present
        if let badge = node.badge, unionMaxX > unionMinX {
            let padX = CGFloat(badge.padX ?? 16)
            let padY = CGFloat(badge.padY ?? 8)
            let badgeRect = CGRect(
                x: unionMinX - padX,
                y: unionMinY - padY,
                width: (unionMaxX - unionMinX) + padX * 2,
                height: (unionMaxY - unionMinY) + padY * 2
            )
            let r = min(CGFloat(badge.radius ?? 999), min(badgeRect.width, badgeRect.height) * 0.5)
            let badgePath = CGPath(roundedRect: badgeRect, cornerWidth: r, cornerHeight: r, transform: nil)
            fillPath(badgePath, in: ctx, paint: badge.fill, bbox: badgeRect, fillRule: .winding, state: state, currentColor: currentColor)
            if let bs = badge.stroke, bs != "none" {
                strokePath(
                    badgePath,
                    in: ctx,
                    paint: bs,
                    strokeWidth: badge.strokeWidth ?? 2,
                    dash: nil,
                    cap: nil,
                    join: nil,
                    state: state,
                    currentColor: currentColor
                )
            }
        }

        // Draw outer text stroke pass first (e.g. comic SFX)
        if let textStroke = node.stroke {
            let stCol = state.doc.designSystem.resolveSolidColor(textStroke.color, currentColor: currentColor).cgColor
            let strokeLines = buildLines(width: layoutWidth, kern: effectiveKern, strokeSpec: (stCol, CGFloat(textStroke.width)))
            ctx.saveGState()
            ctx.setLineJoin(.round)
            ctx.setLineCap(.round)
            if let sh = node.shadow {
                applyShadow(sh, in: ctx, state: state, currentColor: currentColor)
            }
            for (idx, pos) in linePositions.enumerated() where idx < strokeLines.count {
                drawCTLineFlipped(strokeLines[idx], at: CGPoint(x: pos.x, y: pos.baselineY), in: ctx)
            }
            ctx.restoreGState()
        }

        // Draw text fill pass
        ctx.saveGState()
        if node.stroke == nil, let sh = node.shadow {
            applyShadow(sh, in: ctx, state: state, currentColor: currentColor)
        }
        for pos in linePositions {
            drawCTLineFlipped(pos.line, at: CGPoint(x: pos.x, y: pos.baselineY), in: ctx)
        }
        ctx.restoreGState()
    }

    private func drawCTLineFlipped(_ line: CTLine, at baselineOrigin: CGPoint, in ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: baselineOrigin.x, y: baselineOrigin.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    /// Exact right-to-left columnar vertical Chinese typesetting (zero overlap, clean punctuation).
    private func renderVerticalText(
        _ node: ArtboardTextNode,
        text: String,
        style: ArtboardResolvedTextStyle,
        font: CTFont,
        fgColor: ArtboardColor,
        in ctx: CGContext,
        state: RenderContext,
        currentColor: String?
    ) {
        let box = CGRect(x: node.x, y: node.y, width: node.w, height: node.h)
        let fontSize = CGFloat(style.size)
        let letterSpacing = CGFloat(style.letterSpacing)
        let lineHeight = CGFloat(style.lineHeight)
        let cols = ArtboardConstraintSolver.layoutVerticalColumns(
            text: text,
            fontSize: fontSize,
            letterSpacing: letterSpacing,
            lineHeight: lineHeight,
            maxHeight: box.height
        )
        guard !cols.isEmpty else { return }

        let colStep = fontSize * max(lineHeight, 1.15)
        let charStep = max(fontSize * 0.85, fontSize + letterSpacing)
        let align = node.align ?? .start

        // Compute rightmost column center X
        let totalColsW = CGFloat(cols.count - 1) * colStep + fontSize
        let firstColCenterX: CGFloat
        if cols.count == 1 && align == .center {
            firstColCenterX = box.midX
        } else if totalColsW < box.width {
            // In CSS vertical-rl with justify-content:flex-end, columns hug the right edge of the box
            firstColCenterX = box.maxX - fontSize * 0.55
        } else {
            firstColCenterX = box.maxX - fontSize * 0.5
        }

        let fontAscent = CTFontGetAscent(font)
        let fontDescent = CTFontGetDescent(font)
        let rotatePunctuation = Set("—…（）()「」『』《》〈〉【】[]-–")
        let cornerPunctuation = Set("，。、；：")

        func drawPass(strokeSpec: (CGColor, CGFloat)?) {
            for (colIdx, col) in cols.enumerated() {
                let colCenterX = firstColCenterX - CGFloat(colIdx) * colStep
                let colStartY: CGFloat
                switch align {
                case .center:
                    colStartY = box.minY + max(0, (box.height - col.height) * 0.5)
                case .end:
                    colStartY = box.maxY - col.height
                default:
                    colStartY = box.minY
                }

                for (rowIdx, ch) in col.characters.enumerated() {
                    let cellCenterY = colStartY + CGFloat(rowIdx) * charStep + fontSize * 0.5
                    let chStr = String(ch)
                    var attrs: [NSAttributedString.Key: Any] = [
                        NSAttributedString.Key(kCTFontAttributeName as String): font,
                        NSAttributedString.Key(kCTForegroundColorAttributeName as String): fgColor.cgColor,
                    ]
                    if let (stCol, stW) = strokeSpec {
                        let pct = (stW * 2.0) / max(1, fontSize) * 100.0
                        attrs[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = stCol
                        attrs[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = pct
                    }
                    let line = CTLineCreateWithAttributedString(NSAttributedString(string: chStr, attributes: attrs))
                    let glyphW = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))

                    let isAsciiLatin = ch.isASCII && (ch.isLetter || ch.isNumber)
                    let shouldRotate90 = isAsciiLatin || rotatePunctuation.contains(ch)

                    ctx.saveGState()
                    if shouldRotate90 {
                        ctx.translateBy(x: colCenterX, y: cellCenterY)
                        ctx.rotate(by: .pi * 0.5)
                        ctx.scaleBy(x: 1, y: -1)
                        let bx = -glyphW * 0.5
                        let by = -(fontAscent - fontDescent) * 0.5
                        ctx.textMatrix = .identity
                        ctx.textPosition = CGPoint(x: bx, y: by)
                        CTLineDraw(line, ctx)
                    } else {
                        var ox = colCenterX - glyphW * 0.5
                        var oy = cellCenterY + (fontAscent - fontDescent) * 0.5
                        if cornerPunctuation.contains(ch) {
                            ox += fontSize * 0.28
                            oy -= fontSize * 0.28
                        }
                        ctx.translateBy(x: ox, y: oy)
                        ctx.scaleBy(x: 1, y: -1)
                        ctx.textMatrix = .identity
                        ctx.textPosition = .zero
                        CTLineDraw(line, ctx)
                    }
                    ctx.restoreGState()
                }
            }
        }

        if let textStroke = node.stroke {
            let stCol = state.doc.designSystem.resolveSolidColor(textStroke.color, currentColor: currentColor).cgColor
            ctx.saveGState()
            ctx.setLineJoin(.round)
            if let sh = node.shadow { applyShadow(sh, in: ctx, state: state, currentColor: currentColor) }
            drawPass(strokeSpec: (stCol, CGFloat(textStroke.width)))
            ctx.restoreGState()
        }

        ctx.saveGState()
        if node.stroke == nil, let sh = node.shadow {
            applyShadow(sh, in: ctx, state: state, currentColor: currentColor)
        }
        drawPass(strokeSpec: nil)
        ctx.restoreGState()
    }

    // MARK: - Photo Rendering (5 Masks + Bounded Core Image Grade + Optional Person Matte)

    private func renderPhotoNode(
        _ node: ArtboardPhotoNode,
        path: [Int],
        in ctx: CGContext,
        state: RenderContext
    ) {
        let (win, mask) = ArtboardMaskGeometry.photoWindow(for: node)
        let windowPath = ArtboardMaskGeometry.windowCGPath(for: node)
        let outerRect = CGRect(x: node.x, y: node.y, width: node.w, height: node.h)

        // Handle matte == .person / .subject foreground overlay (magazine masthead occlusion with haloRisk guard)
        if let matteMode = node.matte, matteMode != .none {
            renderForegroundMatteOverlay(node, mode: matteMode, path: path, win: win, windowPath: windowPath, in: ctx, state: state)
            return
        }

        // 1. Frame / shadow layer depending on mask shape
        switch mask.shape {
        case .polaroid:
            ctx.saveGState()
            if let sh = node.shadow { applyShadow(sh, in: ctx, state: state, currentColor: nil) }
            let framePath = CGPath(rect: outerRect, transform: nil)
            fillPath(framePath, in: ctx, paint: mask.frameFill, bbox: outerRect, fillRule: .winding, state: state, currentColor: nil)
            ctx.restoreGState()
            // Subtle inner photo well tint
            ctx.saveGState()
            ctx.setFillColor(ArtboardColor.black.withAlpha(0.06).cgColor)
            ctx.fill(win)
            ctx.restoreGState()

        case .stampNotch:
            ctx.saveGState()
            if let sh = node.shadow { applyShadow(sh, in: ctx, state: state, currentColor: nil) }
            let stampPath = ArtboardMaskGeometry.stampFrameEvenOddCGPath(for: node)
            fillPath(stampPath, in: ctx, paint: mask.frameFill, bbox: outerRect, fillRule: .evenOdd, state: state, currentColor: nil)
            ctx.restoreGState()

        default:
            if let sh = node.shadow {
                ctx.saveGState()
                applyShadow(sh, in: ctx, state: state, currentColor: nil)
                ctx.setFillColor(ArtboardColor.black.withAlpha(0.9).cgColor)
                ctx.addPath(windowPath)
                ctx.fillPath()
                ctx.restoreGState()
            }
        }

        // 2. Draw cropped, graded photo clipped to windowPath
        ctx.saveGState()
        ctx.addPath(windowPath)
        ctx.clip()

        if let asset = state.assets[node.asset],
           let rawImage = resolvePhotoImage(for: asset, state: state)
        {
            let pathKey = path.map(String.init).joined(separator: ".")
            var crop = state.photoCrops[pathKey]
                ?? (node.id.flatMap { state.photoCrops[$0] })
                ?? ArtboardConstraintSolver.computeCropRect(photo: node, asset: asset).crop
            // Guard against fisheye circular black corners or letterbox black borders leaking into printed slots
            if node.cropIntent != .fitWhole,
               let safeNorm = Self.detectBlackBorderSafeInset(in: rawImage)
            {
                let pw = max(1.0, Double(asset.cgPixelSize.width))
                let ph = max(1.0, Double(asset.cgPixelSize.height))
                let safeRect = CGRect(
                    x: safeNorm.minX * pw,
                    y: safeNorm.minY * ph,
                    width: safeNorm.width * pw,
                    height: safeNorm.height * ph
                )
                let targetAspect = max(0.05, Double(crop.width / max(1, crop.height)))
                // Map existing crop proportionally into safeRect so cross-spread left/right halves meet seamlessly at the gutter
                let mappedX = Double(safeRect.minX) + (Double(crop.minX) / pw) * Double(safeRect.width)
                let mappedY = Double(safeRect.minY) + (Double(crop.minY) / ph) * Double(safeRect.height)
                let mappedW = (Double(crop.width) / pw) * Double(safeRect.width)
                let mappedH = (Double(crop.height) / ph) * Double(safeRect.height)
                var cw = mappedW
                var ch = cw / targetAspect
                if ch > mappedH {
                    ch = mappedH
                    cw = ch * targetAspect
                }
                if cw >= 32 && ch >= 32 {
                    let cx = min(max(mappedX + (mappedW - cw) * 0.5, Double(safeRect.minX)), Double(safeRect.maxX) - cw)
                    let cy = min(max(mappedY + (mappedH - ch) * 0.5, Double(safeRect.minY)), Double(safeRect.maxY) - ch)
                    crop = CGRect(x: cx, y: cy, width: cw, height: ch)
                }
            }
            let cropSig = "\(Int(crop.minX.rounded())),\(Int(crop.minY.rounded())),\(Int(crop.width.rounded())),\(Int(crop.height.rounded()))"
            let contentFP = Self.imageContentFingerprint(for: rawImage)
            let cachePrefix = "\(state.cacheNamespace)|\(asset.file)|\(contentFP)|\(cropSig)"
            let graded = applyGrade(node.grade, to: rawImage, cacheKeyPrefix: cachePrefix, renderScale: Double(state.scale))

            let PW = asset.cgPixelSize.width
            let PH = asset.cgPixelSize.height
            let isFitWhole = (node.cropIntent == .fitWhole)
            let activeWin = ArtboardConstraintSolver.resolvedPhotoDrawWindow(photo: node, asset: asset, window: win)
            if isFitWhole {
                // Clean archival paper margin backing inside the slot when showing the entire uncropped photo
                let paperBackdrop = state.doc.designSystem.resolveSolidColor(
                    "paper",
                    currentColor: nil,
                    fallback: ArtboardColor(space: .displayP3, r: 0.96, g: 0.945, b: 0.92, a: 1.0)
                )
                ctx.setFillColor(paperBackdrop.cgColor)
                ctx.fill(win)
            }
            let s = activeWin.width / max(1, crop.width)
            let drawRect = isFitWhole
                ? activeWin
                : CGRect(
                    x: win.minX - crop.minX * s,
                    y: win.minY - crop.minY * s,
                    width: PW * s,
                    height: PH * s
                )

            // Phase 2A: Darkroom Optical Package (Face-safe Corner Light Leak via CIScreenBlendMode + 35mm Film Gate + Authentic EXIF Quartz Date)
            let filmGateStrength = max(0.0, min(1.0, node.grade?.filmGate ?? 0.0))
            let cornerLeakStrength = max(0.0, min(1.0, node.grade?.cornerLightLeak ?? 0.0))
            let quartzTextTrimmed = node.grade?.quartzDateText?.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasQuartzDate = (quartzTextTrimmed?.isEmpty == false)
            let opticalSeed = node.grade?.cornerLightLeakSeed ?? Self.deterministicSeed(from: "\(asset.file)|\(contentFP)")

            let needsCornerAnalysis = (cornerLeakStrength > 1e-4) || hasQuartzDate
            let safeCorners = needsCornerAnalysis
                ? Self.resolveSafeOpticalCorners(
                    faces: asset.faces,
                    sourcePixelSize: asset.cgPixelSize,
                    cropRect: crop,
                    seed: opticalSeed
                )
                : nil

            if cornerLeakStrength > 1e-4, let safeCorners {
                let effectiveLeak = cornerLeakStrength * safeCorners.lightLeakAttenuation
                if effectiveLeak > 1e-4,
                   let croppedVisible = cropCGImage(graded, toPixelRect: crop, assetPixelSize: asset.cgPixelSize),
                   let leaked = applyCornerLightLeak(
                       to: croppedVisible,
                       corner: safeCorners.lightLeakCorner,
                       intensity: effectiveLeak,
                       seed: opticalSeed,
                       cacheKey: "\(cachePrefix)|leak|\(safeCorners.lightLeakCorner.rawValue)|\(String(format: "%.2f", effectiveLeak))|\(opticalSeed)"
                   )
                {
                    drawImageFlipped(leaked, in: activeWin, context: ctx)
                } else {
                    drawImageFlipped(graded, in: drawRect, context: ctx)
                }
            } else {
                drawImageFlipped(graded, in: drawRect, context: ctx)
            }

            if isFitWhole {
                // Subtle hairline framing edge around the uncropped print on its paper margin
                let hairlineCol = state.doc.designSystem.resolveSolidColor(
                    "ink",
                    currentColor: nil,
                    fallback: .black
                ).withAlpha(0.12)
                ctx.setStrokeColor(hairlineCol.cgColor)
                ctx.setLineWidth(1.0)
                ctx.stroke(activeWin)
            }

            var gateInset: CGFloat = 0
            if filmGateStrength > 1e-4 {
                let frameOrdinal = (path.last ?? 0) + 1
                gateInset = drawFilmGateOverlay(
                    in: ctx,
                    windowRect: activeWin,
                    intensity: filmGateStrength,
                    seed: opticalSeed,
                    frameOrdinal: frameOrdinal
                )
            }

            if hasQuartzDate, let quartzText = quartzTextTrimmed, let qCorner = safeCorners?.quartzDateCorner {
                drawQuartzDateImprint(
                    text: quartzText,
                    in: ctx,
                    windowRect: activeWin,
                    corner: qCorner,
                    gateInset: gateInset,
                    scale: state.scale
                )
            }
        } else if !state.allowPlaceholderFallback {
            state.tracker.missingAssetEncountered = true
            ctx.restoreGState()
            return
        } else {
            // Safe degraded placeholder for built-in showcase missing asset
            ctx.setFillColor(ArtboardColor(space: .displayP3, r: 0.88, g: 0.86, b: 0.82).cgColor)
            ctx.fill(win)
            ctx.setStrokeColor(ArtboardColor(space: .displayP3, r: 0.65, g: 0.62, b: 0.58).cgColor)
            ctx.setLineWidth(2)
            ctx.move(to: CGPoint(x: win.minX, y: win.minY))
            ctx.addLine(to: CGPoint(x: win.maxX, y: win.maxY))
            ctx.move(to: CGPoint(x: win.maxX, y: win.minY))
            ctx.addLine(to: CGPoint(x: win.minX, y: win.maxY))
            ctx.strokePath()
        }

        ctx.restoreGState()

        // 3. Optional stroke around window shape, or subtle 0.5pt archival recessed-print deboss edge on non-bleed mounted prints
        if let st = node.stroke, st != "none" {
            strokePath(
                windowPath,
                in: ctx,
                paint: st,
                strokeWidth: node.strokeWidth ?? 2,
                dash: nil,
                cap: nil,
                join: nil,
                state: state,
                currentColor: nil
            )
        } else if node.matte == nil || node.matte == ArtboardMatteMode.none {
            let canvasW = CGFloat(state.doc.canvas.width)
            let canvasH = CGFloat(state.doc.canvas.height)
            let isNonBleedMountedPrint = win.minX >= 24.0
                && win.minY >= 24.0
                && (canvasW - win.maxX) >= 24.0
                && (canvasH - win.maxY) >= 24.0
            if isNonBleedMountedPrint {
                let paperCol = state.doc.designSystem.resolveSolidColor(
                    "paper",
                    currentColor: nil,
                    fallback: ArtboardColor(space: .displayP3, r: 0.96, g: 0.95, b: 0.92, a: 1.0)
                )
                let paperLuma = 0.299 * paperCol.r + 0.587 * paperCol.g + 0.114 * paperCol.b
                let debossColor = paperLuma < 0.35
                    ? ArtboardColor(space: .displayP3, r: 1.0, g: 1.0, b: 1.0, a: 0.065)
                    : ArtboardColor(space: .displayP3, r: 0.0, g: 0.0, b: 0.0, a: 0.055)
                ctx.saveGState()
                ctx.addPath(windowPath)
                ctx.setStrokeColor(debossColor.cgColor)
                ctx.setLineWidth(0.5)
                ctx.strokePath()
                ctx.restoreGState()
            }
        }
    }

    public struct ForegroundMaskQuality: Sendable, Equatable {
        public let haloRisk: Double
        public let coverage: Double
        public let featherRatio: Double
        public let upperBandCoverage: Double
        public let lowerBandCoverage: Double

        public init(
            haloRisk: Double,
            coverage: Double,
            featherRatio: Double,
            upperBandCoverage: Double,
            lowerBandCoverage: Double
        ) {
            self.haloRisk = haloRisk
            self.coverage = coverage
            self.featherRatio = featherRatio
            self.upperBandCoverage = upperBandCoverage
            self.lowerBandCoverage = lowerBandCoverage
        }

        public var isCleanForCutout: Bool {
            coverage >= 0.045 && coverage <= 0.88 && haloRisk <= 0.42
        }

        /// Phase 2A strict gate for On-Device Subject Relight:
        /// balanced subject proportion (`8%–78%`) and `haloRisk <= 0.42` so relight never creates sticker halos
        /// or darkens an already full-frame close-up.
        public var isEligibleForSubjectRelight: Bool {
            coverage >= 0.08 && coverage <= 0.78 && haloRisk <= 0.42
        }
    }

    /// Corner identifier in Artboard top-left coordinates for face-safe optical light leaks & quartz dates.
    public enum OpticalCorner: String, Sendable, Equatable, CaseIterable {
        case topLeft
        case topRight
        case bottomLeft
        case bottomRight
    }

    public struct SafeOpticalCornerResolution: Sendable, Equatable {
        public let lightLeakCorner: OpticalCorner
        public let lightLeakAttenuation: Double
        public let quartzDateCorner: OpticalCorner?
        public let faceOccupiedCorners: Set<OpticalCorner>

        public init(
            lightLeakCorner: OpticalCorner,
            lightLeakAttenuation: Double,
            quartzDateCorner: OpticalCorner?,
            faceOccupiedCorners: Set<OpticalCorner>
        ) {
            self.lightLeakCorner = lightLeakCorner
            self.lightLeakAttenuation = lightLeakAttenuation
            self.quartzDateCorner = quartzDateCorner
            self.faceOccupiedCorners = faceOccupiedCorners
        }
    }

    /// Computes wide feather radius (`max(10, extent.width * 0.015)`) for subject relight alpha mask to guarantee zero hard sticker edges.
    public static func subjectRelightFeatherRadius(forExtentWidth width: CGFloat) -> CGFloat {
        max(10.0, width * 0.015)
    }

    /// Applies On-Device Subject Relight (+0.12 EV highlight-safe subject lift; -0.14 EV & -10% background desaturation)
    /// using a wide-feathered Vision mask, strictly gated by `quality.isEligibleForSubjectRelight`.
    public static func applySubjectRelightToCIImage(
        _ ci: CIImage,
        mask: CGImage,
        quality: ForegroundMaskQuality,
        amount: Double
    ) -> (image: CIImage, applied: Bool) {
        let clampedAmount = max(0.0, min(1.0, amount))
        guard clampedAmount > 1e-4, quality.isEligibleForSubjectRelight else {
            return (ci, false)
        }

        let extent = ci.extent
        guard extent.width >= 4, extent.height >= 4 else { return (ci, false) }

        // 1. Scale & wide-feather the alpha mask (radius = max(10, extent.width * 0.015)) to eliminate any hard edges
        var ciMask = CIImage(cgImage: mask)
        let sx = extent.width / max(1, ciMask.extent.width)
        let sy = extent.height / max(1, ciMask.extent.height)
        ciMask = ciMask.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
        let featherRadius = subjectRelightFeatherRadius(forExtentWidth: extent.width)
        if let blur = CIFilter(name: "CIGaussianBlur") {
            blur.setValue(ciMask.clampedToExtent(), forKey: kCIInputImageKey)
            blur.setValue(featherRadius, forKey: kCIInputRadiusKey)
            if let feathered = blur.outputImage?.cropped(to: extent) {
                ciMask = feathered
            }
        }

        // 2. Subject branch: gentle +0.12 EV lift with strict highlight shoulder clamp (never blows out highlights/skin)
        var subjectCI = ci
        if let expFilter = CIFilter(name: "CIExposureAdjust") {
            expFilter.setValue(subjectCI, forKey: kCIInputImageKey)
            expFilter.setValue(0.12 * clampedAmount, forKey: kCIInputEVKey)
            if let out = expFilter.outputImage { subjectCI = out }
        }
        if let highlightClamp = CIFilter(name: "CIToneCurve") {
            highlightClamp.setValue(subjectCI, forKey: kCIInputImageKey)
            highlightClamp.setValue(CIVector(x: 0.0, y: 0.0), forKey: "inputPoint0")
            highlightClamp.setValue(CIVector(x: 0.25, y: 0.25), forKey: "inputPoint1")
            highlightClamp.setValue(CIVector(x: 0.50, y: 0.50), forKey: "inputPoint2")
            highlightClamp.setValue(CIVector(x: 0.78, y: 0.79), forKey: "inputPoint3")
            highlightClamp.setValue(CIVector(x: 1.0, y: 0.985), forKey: "inputPoint4")
            if let out = highlightClamp.outputImage { subjectCI = out }
        }

        // 3. Background branch: subtle -0.14 EV dimming & -10% clutter desaturation so the subject pops naturally
        var backgroundCI = ci
        if let bgExp = CIFilter(name: "CIExposureAdjust") {
            bgExp.setValue(backgroundCI, forKey: kCIInputImageKey)
            bgExp.setValue(-0.14 * clampedAmount, forKey: kCIInputEVKey)
            if let out = bgExp.outputImage { backgroundCI = out }
        }
        if let bgSat = CIFilter(name: "CIColorControls") {
            bgSat.setValue(backgroundCI, forKey: kCIInputImageKey)
            bgSat.setValue(1.0 - 0.10 * clampedAmount, forKey: kCIInputSaturationKey)
            bgSat.setValue(1.0, forKey: kCIInputContrastKey)
            if let out = bgSat.outputImage { backgroundCI = out }
        }

        guard let blend = CIFilter(name: "CIBlendWithMask") else {
            return (ci, false)
        }
        blend.setValue(subjectCI, forKey: kCIInputImageKey)
        blend.setValue(backgroundCI, forKey: kCIInputBackgroundImageKey)
        blend.setValue(ciMask, forKey: kCIInputMaskImageKey)
        guard let blended = blend.outputImage?.cropped(to: extent) else {
            return (ci, false)
        }
        return (blended, true)
    }

    /// Resolves face-safe corners for procedural corner light leak (deterministic by photo hash seed)
    /// and quartz date imprint (defaults to bottom-right, falls back to bottom-left, or skips if both overlap faces).
    public static func resolveSafeOpticalCorners(
        faces: [ArtboardFaceBox],
        sourcePixelSize: CGSize,
        cropRect: CGRect,
        seed: Int
    ) -> SafeOpticalCornerResolution {
        let srcW = max(1.0, Double(sourcePixelSize.width))
        let srcH = max(1.0, Double(sourcePixelSize.height))
        let cropW = max(1.0, Double(cropRect.width))
        let cropH = max(1.0, Double(cropRect.height))

        // Project every face box into visible cropped window normalized space [0, 1] x [0, 1] (top-left origin)
        var visibleFaces: [CGRect] = []
        for f in faces {
            let r = f.normalizedRect
            let fx0 = Double(r.minX) * srcW
            let fy0 = Double(r.minY) * srcH
            let fx1 = Double(r.maxX) * srcW
            let fy1 = Double(r.maxY) * srcH

            let nx0 = (fx0 - Double(cropRect.minX)) / cropW
            let ny0 = (fy0 - Double(cropRect.minY)) / cropH
            let nx1 = (fx1 - Double(cropRect.minX)) / cropW
            let ny1 = (fy1 - Double(cropRect.minY)) / cropH

            let clipped = CGRect(x: nx0, y: ny0, width: max(0, nx1 - nx0), height: max(0, ny1 - ny0))
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            if !clipped.isNull, clipped.width > 0.01, clipped.height > 0.01 {
                visibleFaces.append(clipped.insetBy(dx: -0.05, dy: -0.05))
            }
        }

        let cornerZones: [(OpticalCorner, CGRect, CGPoint)] = [
            (.topLeft, CGRect(x: 0.0, y: 0.0, width: 0.48, height: 0.48), CGPoint(x: 0.0, y: 0.0)),
            (.topRight, CGRect(x: 0.52, y: 0.0, width: 0.48, height: 0.48), CGPoint(x: 1.0, y: 0.0)),
            (.bottomLeft, CGRect(x: 0.0, y: 0.52, width: 0.48, height: 0.48), CGPoint(x: 0.0, y: 1.0)),
            (.bottomRight, CGRect(x: 0.52, y: 0.52, width: 0.48, height: 0.48), CGPoint(x: 1.0, y: 1.0)),
        ]

        var occupied = Set<OpticalCorner>()
        for (corner, zone, _) in cornerZones {
            if visibleFaces.contains(where: { $0.intersects(zone) }) {
                occupied.insert(corner)
            }
        }

        let safeLeakCorners = OpticalCorner.allCases.filter { !occupied.contains($0) }
        let chosenLeakCorner: OpticalCorner
        let leakAttenuation: Double
        if !safeLeakCorners.isEmpty {
            let idx = abs(seed) % safeLeakCorners.count
            chosenLeakCorner = safeLeakCorners[idx]
            leakAttenuation = 1.0
        } else {
            // All 4 quadrants contain faces (tight group close-up): pick corner furthest from nearest face and attenuate strongly
            var bestCorner: OpticalCorner = .bottomLeft
            var bestDist: Double = -1
            for (corner, _, pt) in cornerZones {
                let minD = visibleFaces.map { f in
                    hypot(Double(f.midX - pt.x), Double(f.midY - pt.y))
                }.min() ?? 0
                if minD > bestDist {
                    bestDist = minD
                    bestCorner = corner
                }
            }
            chosenLeakCorner = bestCorner
            leakAttenuation = 0.30
        }

        // Quartz date imprint prefers bottom-right safe strip, falls back to bottom-left, or skips if both touch faces
        let bottomRightStrip = CGRect(x: 0.62, y: 0.80, width: 0.38, height: 0.20)
        let bottomLeftStrip = CGRect(x: 0.0, y: 0.80, width: 0.38, height: 0.20)
        let quartzCorner: OpticalCorner?
        if !visibleFaces.contains(where: { $0.intersects(bottomRightStrip) }) {
            quartzCorner = .bottomRight
        } else if !visibleFaces.contains(where: { $0.intersects(bottomLeftStrip) }) {
            quartzCorner = .bottomLeft
        } else {
            quartzCorner = nil
        }

        return SafeOpticalCornerResolution(
            lightLeakCorner: chosenLeakCorner,
            lightLeakAttenuation: leakAttenuation,
            quartzDateCorner: quartzCorner,
            faceOccupiedCorners: occupied
        )
    }

    private static func deterministicSeed(from text: String) -> Int {
        var h: UInt64 = 14695981039346656037
        for b in text.utf8 {
            h ^= UInt64(b)
            h = h &* 1099511628211
        }
        return Int(h & 0x7FFF_FFFF)
    }

    private func cropCGImage(_ image: CGImage, toPixelRect crop: CGRect, assetPixelSize: CGSize) -> CGImage? {
        guard image.width > 0, image.height > 0, assetPixelSize.width > 0, assetPixelSize.height > 0 else {
            return nil
        }
        let sx = CGFloat(image.width) / assetPixelSize.width
        let sy = CGFloat(image.height) / assetPixelSize.height
        let pxRect = CGRect(
            x: max(0, min(CGFloat(image.width - 1), (crop.minX * sx).rounded(.down))),
            y: max(0, min(CGFloat(image.height - 1), (crop.minY * sy).rounded(.down))),
            width: max(1, (crop.width * sx).rounded()),
            height: max(1, (crop.height * sy).rounded())
        ).intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !pxRect.isNull, pxRect.width >= 2, pxRect.height >= 2 else { return nil }
        return image.cropping(to: pxRect)
    }

    /// Generates an organic large-feather warm-amber corner light burn and composites it via `CIScreenBlendMode`.
    private func applyCornerLightLeak(
        to image: CGImage,
        corner: OpticalCorner,
        intensity: Double,
        seed: Int,
        cacheKey: String
    ) -> CGImage? {
        if let cached = gradedImageCache.object(forKey: cacheKey as NSString) {
            return cached
        }

        let clampedIntensity = max(0.0, min(0.32, intensity))
        guard clampedIntensity > 1e-4 else { return image }

        let ci = CIImage(cgImage: image)
        let extent = ci.extent
        let minSide = min(extent.width, extent.height)
        guard minSide >= 16 else { return image }

        // Deterministic slight organic offset near the chosen corner (mapped from Artboard top-left -> CI bottom-left)
        let jitterA = CGFloat((abs(seed) % 100)) / 100.0
        let jitterB = CGFloat((abs(seed / 97) % 100)) / 100.0
        let insetX = extent.width * (0.02 + 0.05 * jitterA)
        let insetY = extent.height * (0.02 + 0.05 * jitterB)

        let center: CGPoint
        switch corner {
        case .topLeft:
            center = CGPoint(x: extent.minX + insetX, y: extent.maxY - insetY)
        case .topRight:
            center = CGPoint(x: extent.maxX - insetX, y: extent.maxY - insetY)
        case .bottomLeft:
            center = CGPoint(x: extent.minX + insetX, y: extent.minY + insetY)
        case .bottomRight:
            center = CGPoint(x: extent.maxX - insetX, y: extent.minY + insetY)
        }

        // Dual-layer soft warm-amber light burn (outer deep emulsion amber + inner subtle warm gold)
        let outerRadius = minSide * (0.46 + 0.10 * jitterA)
        let innerRadius = minSide * (0.20 + 0.05 * jitterB)

        guard let outerGrad = CIFilter(name: "CIRadialGradient"),
              let innerGrad = CIFilter(name: "CIRadialGradient"),
              let addLeaks = CIFilter(name: "CIAdditionCompositing"),
              let screen = CIFilter(name: "CIScreenBlendMode")
        else {
            return image
        }

        let outerAlpha = CGFloat(clampedIntensity * 0.85)
        outerGrad.setValue(CIVector(x: center.x, y: center.y), forKey: "inputCenter")
        outerGrad.setValue(0.0, forKey: "inputRadius0")
        outerGrad.setValue(outerRadius, forKey: "inputRadius1")
        outerGrad.setValue(CIColor(red: 0.96, green: 0.34, blue: 0.06, alpha: outerAlpha), forKey: "inputColor0")
        outerGrad.setValue(CIColor(red: 0.96, green: 0.34, blue: 0.06, alpha: 0.0), forKey: "inputColor1")

        let innerShiftX = (corner == .topLeft || corner == .bottomLeft) ? minSide * 0.04 : -minSide * 0.04
        let innerShiftY = (corner == .topLeft || corner == .topRight) ? -minSide * 0.03 : minSide * 0.03
        let innerAlpha = CGFloat(clampedIntensity * 0.58)
        innerGrad.setValue(CIVector(x: center.x + innerShiftX, y: center.y + innerShiftY), forKey: "inputCenter")
        innerGrad.setValue(0.0, forKey: "inputRadius0")
        innerGrad.setValue(innerRadius, forKey: "inputRadius1")
        innerGrad.setValue(CIColor(red: 1.0, green: 0.64, blue: 0.22, alpha: innerAlpha), forKey: "inputColor0")
        innerGrad.setValue(CIColor(red: 1.0, green: 0.64, blue: 0.22, alpha: 0.0), forKey: "inputColor1")

        guard let gOuter = outerGrad.outputImage?.cropped(to: extent),
              let gInner = innerGrad.outputImage?.cropped(to: extent)
        else {
            return image
        }

        addLeaks.setValue(gInner, forKey: kCIInputImageKey)
        addLeaks.setValue(gOuter, forKey: kCIInputBackgroundImageKey)
        guard var combinedLeak = addLeaks.outputImage?.cropped(to: extent) else {
            return image
        }

        // Wide feather polish so the light burn feels purely optical and never bands
        if let blur = CIFilter(name: "CIGaussianBlur") {
            let blurR = max(12.0, minSide * 0.06)
            blur.setValue(combinedLeak.clampedToExtent(), forKey: kCIInputImageKey)
            blur.setValue(blurR, forKey: kCIInputRadiusKey)
            if let blurred = blur.outputImage?.cropped(to: extent) {
                combinedLeak = blurred
            }
        }

        screen.setValue(combinedLeak, forKey: kCIInputImageKey)
        screen.setValue(ci, forKey: kCIInputBackgroundImageKey)
        guard let blended = screen.outputImage?.cropped(to: extent),
              let outCG = makeCGImage(blended, from: extent, format: .RGBA8, colorSpace: p3ColorSpace)
        else {
            return image
        }

        gradedImageCache.setObject(outCG, forKey: cacheKey as NSString, cost: Self.estimatedByteCost(for: outCG))
        cacheLock.lock()
        if trackedGradedKeys.count >= 64 { trackedGradedKeys.removeAll() }
        trackedGradedKeys.insert(cacheKey)
        cacheLock.unlock()
        return outCG
    }

    /// Draws an authentic 35mm overscan film gate black border with subtle organic filed edges,
    /// soft optical inner corner radii, and restrained amber darkroom edge marking.
    /// Returns the effective inner gate inset so quartz date imprints sit cleanly inside the aperture.
    @discardableResult
    private func drawFilmGateOverlay(
        in ctx: CGContext,
        windowRect win: CGRect,
        intensity: Double,
        seed: Int,
        frameOrdinal: Int
    ) -> CGFloat {
        let minSide = min(win.width, win.height)
        guard minSide >= 64 else { return 0 }

        let baseBorder = max(5.0, min(11.0, minSide * 0.0155)) * CGFloat(max(0.5, min(1.0, intensity)))
        let innerRect = win.insetBy(dx: baseBorder, dy: baseBorder)
        guard innerRect.width > 24, innerRect.height > 24 else { return 0 }

        let cornerR = max(4.0, min(12.0, baseBorder * 0.96))
        var rng = ArtboardMaskGeometry.XorShift32(seed: seed &+ 3535)
        let jitterAmp = min(1.15, baseBorder * 0.13)

        // Construct organic hand-filed 35mm aperture cutout path (outer rect minus slightly irregular rounded aperture)
        let aperture = CGMutablePath()
        let x0 = innerRect.minX
        let x1 = innerRect.maxX
        let y0 = innerRect.minY
        let y1 = innerRect.maxY
        let stepsH = max(6, Int((innerRect.width / 110.0).rounded()))
        let stepsV = max(6, Int((innerRect.height / 110.0).rounded()))

        func jitter() -> CGFloat {
            CGFloat((rng.nextUnit() - 0.5) * 2.0) * jitterAmp
        }

        aperture.move(to: CGPoint(x: x0 + cornerR, y: y0))
        // Top edge (left -> right)
        for i in 1..<stepsH {
            let t = CGFloat(i) / CGFloat(stepsH)
            let px = x0 + cornerR + (innerRect.width - cornerR * 2) * t
            aperture.addLine(to: CGPoint(x: px, y: y0 + jitter()))
        }
        aperture.addLine(to: CGPoint(x: x1 - cornerR, y: y0))
        aperture.addQuadCurve(to: CGPoint(x: x1, y: y0 + cornerR), control: CGPoint(x: x1, y: y0))
        // Right edge (top -> bottom)
        for i in 1..<stepsV {
            let t = CGFloat(i) / CGFloat(stepsV)
            let py = y0 + cornerR + (innerRect.height - cornerR * 2) * t
            aperture.addLine(to: CGPoint(x: x1 + jitter(), y: py))
        }
        aperture.addLine(to: CGPoint(x: x1, y: y1 - cornerR))
        aperture.addQuadCurve(to: CGPoint(x: x1 - cornerR, y: y1), control: CGPoint(x: x1, y: y1))
        // Bottom edge (right -> left)
        for i in 1..<stepsH {
            let t = CGFloat(i) / CGFloat(stepsH)
            let px = x1 - cornerR - (innerRect.width - cornerR * 2) * t
            aperture.addLine(to: CGPoint(x: px, y: y1 + jitter()))
        }
        aperture.addLine(to: CGPoint(x: x0 + cornerR, y: y1))
        aperture.addQuadCurve(to: CGPoint(x: x0, y: y1 - cornerR), control: CGPoint(x: x0, y: y1))
        // Left edge (bottom -> top)
        for i in 1..<stepsV {
            let t = CGFloat(i) / CGFloat(stepsV)
            let py = y1 - cornerR - (innerRect.height - cornerR * 2) * t
            aperture.addLine(to: CGPoint(x: x0 + jitter(), y: py))
        }
        aperture.addLine(to: CGPoint(x: x0, y: y0 + cornerR))
        aperture.addQuadCurve(to: CGPoint(x: x0 + cornerR, y: y0), control: CGPoint(x: x0, y: y0))
        aperture.closeSubpath()

        let gateMask = CGMutablePath()
        gateMask.addRect(win.insetBy(dx: -1, dy: -1))
        gateMask.addPath(aperture)

        ctx.saveGState()
        // Pure matte darkroom black frame outside the 35mm gate aperture
        let gateColor = ArtboardColor(space: .displayP3, r: 0.032, g: 0.030, b: 0.032, a: 0.96).cgColor
        ctx.setFillColor(gateColor)
        ctx.addPath(gateMask)
        ctx.fillPath(using: .evenOdd)

        // Optical soft inner lip shadow (1.4px) so the metal gate edge breathes organically into the emulsion
        ctx.setStrokeColor(ArtboardColor(space: .displayP3, r: 0.02, g: 0.02, b: 0.02, a: 0.42).cgColor)
        ctx.setLineWidth(1.5)
        ctx.addPath(aperture)
        ctx.strokePath()

        // Ultra-restrained 0.8px warm darkroom rebate hairline along outer gate boundary so the 35mm gate separates cleanly on charcoal backdrops
        ctx.setStrokeColor(ArtboardColor(space: .displayP3, r: 0.94, g: 0.86, b: 0.74, a: 0.14).cgColor)
        ctx.setLineWidth(0.9)
        ctx.stroke(win.insetBy(dx: 0.5, dy: 0.5))

        // Restrained amber edge code tucked inside the top black rebate on larger plates (zero fake sprockets!)
        if minSide >= 220 && baseBorder >= 6.5 {
            let codeNum = 11 + (abs(seed) % 24) + frameOrdinal
            let edgeMark = String(format: "2383   %02dA", codeNum)
            let fontSize = max(5.8, min(7.6, baseBorder * 0.70))
            let style = ArtboardResolvedTextStyle(
                family: .JetBrainsMono,
                weight: .medium,
                italic: false,
                size: Double(fontSize),
                letterSpacing: 1.4,
                lineHeight: 1.0,
                fill: "#D97A2B"
            )
            var fb = false
            let font = ArtboardFontRegistry.makeCTFont(style: style, didFallback: &fb)
            let amberColor = ArtboardColor(space: .displayP3, r: 0.86, g: 0.48, b: 0.16, a: 0.46).cgColor
            let attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): amberColor,
                NSAttributedString.Key(kCTKernAttributeName as String): CGFloat(1.3),
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: edgeMark, attributes: attrs))
            let ascent = CTFontGetAscent(font)
            let descent = CTFontGetDescent(font)
            let baselineY = win.minY + (baseBorder + ascent - descent) * 0.5
            let markX = win.minX + baseBorder + cornerR + 8.0
            drawCTLineFlipped(line, at: CGPoint(x: markX, y: baselineY), in: ctx)
        }
        ctx.restoreGState()

        return baseBorder
    }

    /// Renders a restrained classic 90s glowing warm-amber quartz date imprint (e.g. `’26  5 14`)
    /// strictly bound to authentic EXIF capture dates, placed inside a verified face-safe bottom corner.
    private func drawQuartzDateImprint(
        text: String,
        in ctx: CGContext,
        windowRect win: CGRect,
        corner: OpticalCorner,
        gateInset: CGFloat,
        scale: CGFloat
    ) {
        let minSide = min(win.width, win.height)
        guard minSide >= 160 else { return }

        let fontSize = max(13.0, min(22.0, minSide * 0.031))
        let style = ArtboardResolvedTextStyle(
            family: .JetBrainsMono,
            weight: .bold,
            italic: false,
            size: Double(fontSize),
            letterSpacing: 1.1,
            lineHeight: 1.0,
            fill: "#FF8424"
        )
        var fb = false
        let font = ArtboardFontRegistry.makeCTFont(style: style, didFallback: &fb)

        let cushionColor = ArtboardColor(space: .displayP3, r: 0.16, g: 0.03, b: 0.0, a: 0.50).cgColor
        let haloColor = ArtboardColor(space: .displayP3, r: 1.0, g: 0.24, b: 0.04, a: 0.80).cgColor
        let coreColor = ArtboardColor(space: .displayP3, r: 1.0, g: 0.58, b: 0.20, a: 0.96).cgColor

        let cushionAttrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cushionColor,
            NSAttributedString.Key(kCTKernAttributeName as String): CGFloat(1.1),
        ]
        let haloAttrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): haloColor,
            NSAttributedString.Key(kCTKernAttributeName as String): CGFloat(1.1),
        ]
        let coreAttrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): coreColor,
            NSAttributedString.Key(kCTKernAttributeName as String): CGFloat(1.1),
        ]
        let cushionLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: cushionAttrs))
        let haloLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: haloAttrs))
        let coreLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: coreAttrs))

        let lineW = CGFloat(CTLineGetTypographicBounds(coreLine, nil, nil, nil))
        let descent = CTFontGetDescent(font)
        let padX = gateInset + max(24.0, win.width * 0.052)
        let padY = gateInset + max(18.0, win.height * 0.048)

        let drawX: CGFloat = (corner == .bottomLeft || corner == .topLeft)
            ? (win.minX + padX)
            : (win.maxX - padX - lineW)
        let baselineY = win.maxY - padY - descent

        ctx.saveGState()
        // Pass 1: Subtle warm-umber optical legibility cushion so digits remain crisp even over bright sunlit surfaces
        ctx.setShadow(
            offset: .zero,
            blur: 3.5 * scale,
            color: ArtboardColor(space: .displayP3, r: 0.14, g: 0.02, b: 0.0, a: 0.58).cgColor
        )
        drawCTLineFlipped(cushionLine, at: CGPoint(x: drawX, y: baselineY), in: ctx)

        // Pass 2: Classic 90s red-orange emulsion halation bleed around LED quartz segments
        ctx.setShadow(
            offset: .zero,
            blur: 6.5 * scale,
            color: ArtboardColor(space: .displayP3, r: 1.0, g: 0.24, b: 0.04, a: 0.78).cgColor
        )
        drawCTLineFlipped(haloLine, at: CGPoint(x: drawX, y: baselineY), in: ctx)

        // Pass 3: Crisp glowing amber-orange quartz digits
        ctx.setShadow(
            offset: .zero,
            blur: 1.8 * scale,
            color: ArtboardColor(space: .displayP3, r: 1.0, g: 0.48, b: 0.12, a: 0.68).cgColor
        )
        drawCTLineFlipped(coreLine, at: CGPoint(x: drawX, y: baselineY), in: ctx)
        ctx.restoreGState()
    }

    /// Renders a tactile vector Letterpress Ex-Libris Copper Stamp (44×44pt physical scale, 88×88px on 1200×1600 canvas)
    /// adaptive to each of the 4 flagship Style Packs (warm copper / daylight gold / darkroom silver-copper / cool platinum).
    private func drawExLibrisCopperStamp(
        in rect: CGRect,
        strokePaint: String,
        in ctx: CGContext,
        state: RenderContext,
        currentColor: String?
    ) {
        let resolvedHex = state.doc.designSystem.palette[strokePaint] ?? currentColor ?? strokePaint
        let baseColor = ArtboardColor.parse(resolvedHex)
            ?? ArtboardColor(space: .displayP3, r: 0.65, g: 0.34, b: 0.21, a: 1.0)
        let stampInk = ArtboardColor(space: baseColor.space, r: baseColor.r, g: baseColor.g, b: baseColor.b, a: 0.88).cgColor
        let stampSoft = ArtboardColor(space: baseColor.space, r: baseColor.r, g: baseColor.g, b: baseColor.b, a: 0.55).cgColor
        let stampWash = ArtboardColor(space: baseColor.space, r: baseColor.r, g: baseColor.g, b: baseColor.b, a: 0.055).cgColor

        ctx.saveGState()
        defer { ctx.restoreGState() }

        let side = min(rect.width, rect.height)
        let box = CGRect(
            x: rect.midX - side * 0.5,
            y: rect.midY - side * 0.5,
            width: side,
            height: side
        )

        // Subtle warm letterpress ink wash inside seal (4-5% translucent so paper texture breathes through)
        let outerR = max(4.0, side * 0.08)
        let outerPath = CGPath(roundedRect: box, cornerWidth: outerR, cornerHeight: outerR, transform: nil)
        ctx.setFillColor(stampWash)
        ctx.addPath(outerPath)
        ctx.fillPath()

        // Double-hairline outer & inner seal frame
        ctx.setStrokeColor(stampInk)
        ctx.setLineWidth(max(1.4, side * 0.022))
        ctx.addPath(outerPath)
        ctx.strokePath()

        let inset = max(4.5, side * 0.072)
        let innerBox = box.insetBy(dx: inset, dy: inset)
        let innerR = max(2.0, outerR * 0.55)
        let innerPath = CGPath(roundedRect: innerBox, cornerWidth: innerR, cornerHeight: innerR, transform: nil)
        ctx.setStrokeColor(stampSoft)
        ctx.setLineWidth(max(0.8, side * 0.011))
        ctx.addPath(innerPath)
        ctx.strokePath()

        // Fine corner registration ticks (classical bookplate ex-libris detail)
        let tick = max(3.5, side * 0.055)
        ctx.setStrokeColor(stampInk)
        ctx.setLineWidth(max(0.9, side * 0.012))
        let corners: [(CGPoint, CGPoint, CGPoint)] = [
            (CGPoint(x: innerBox.minX + tick, y: innerBox.minY), CGPoint(x: innerBox.minX, y: innerBox.minY), CGPoint(x: innerBox.minX, y: innerBox.minY + tick)),
            (CGPoint(x: innerBox.maxX - tick, y: innerBox.minY), CGPoint(x: innerBox.maxX, y: innerBox.minY), CGPoint(x: innerBox.maxX, y: innerBox.minY + tick)),
            (CGPoint(x: innerBox.minX + tick, y: innerBox.maxY), CGPoint(x: innerBox.minX, y: innerBox.maxY), CGPoint(x: innerBox.minX, y: innerBox.maxY - tick)),
            (CGPoint(x: innerBox.maxX - tick, y: innerBox.maxY), CGPoint(x: innerBox.maxX, y: innerBox.maxY), CGPoint(x: innerBox.maxX, y: innerBox.maxY - tick)),
        ]
        for (p0, p1, p2) in corners {
            ctx.beginPath()
            ctx.move(to: p0)
            ctx.addLine(to: p1)
            ctx.addLine(to: p2)
            ctx.strokePath()
        }

        // Upper calligraphic seal characters: 「零印」 in crisp SongtiSC
        let hanSize = max(14.0, side * 0.27)
        let hanStyle = ArtboardResolvedTextStyle(
            family: .SongtiSC,
            weight: .semibold,
            italic: false,
            size: Double(hanSize),
            letterSpacing: Double(side * 0.04),
            lineHeight: 1.0,
            fill: resolvedHex
        )
        var fb1 = false
        let hanFont = ArtboardFontRegistry.makeCTFont(style: hanStyle, didFallback: &fb1)
        let hanAttrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): hanFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): stampInk,
            NSAttributedString.Key(kCTKernAttributeName as String): side * 0.04,
        ]
        let hanLine = CTLineCreateWithAttributedString(NSAttributedString(string: "零印", attributes: hanAttrs))
        var hAsc: CGFloat = 0, hDesc: CGFloat = 0, hLead: CGFloat = 0
        let hanW = CGFloat(CTLineGetTypographicBounds(hanLine, &hAsc, &hDesc, &hLead))
        let hanX = box.midX - hanW * 0.5
        let hanBaselineY = innerBox.minY + innerBox.height * 0.44 + (hAsc - hDesc) * 0.26
        drawCTLineFlipped(hanLine, at: CGPoint(x: hanX, y: hanBaselineY), in: ctx)

        // Center micro hairline rule separating Chinese chop & Latin ex-libris mark
        let midRuleY = innerBox.minY + innerBox.height * 0.62
        ctx.setStrokeColor(stampSoft)
        ctx.setLineWidth(max(0.75, side * 0.01))
        ctx.beginPath()
        ctx.move(to: CGPoint(x: innerBox.minX + innerBox.width * 0.20, y: midRuleY))
        ctx.addLine(to: CGPoint(x: innerBox.maxX - innerBox.width * 0.20, y: midRuleY))
        ctx.strokePath()

        // Lower micro Latin engraving: "EX LIBRIS"
        let latinSize = max(7.0, side * 0.105)
        let latinStyle = ArtboardResolvedTextStyle(
            family: .JetBrainsMono,
            weight: .medium,
            italic: false,
            size: Double(latinSize),
            letterSpacing: Double(side * 0.018),
            lineHeight: 1.0,
            fill: resolvedHex
        )
        var fb2 = false
        let latinFont = ArtboardFontRegistry.makeCTFont(style: latinStyle, didFallback: &fb2)
        let latinAttrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): latinFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): stampInk,
            NSAttributedString.Key(kCTKernAttributeName as String): side * 0.018,
        ]
        let latinLine = CTLineCreateWithAttributedString(NSAttributedString(string: "EX LIBRIS", attributes: latinAttrs))
        var lAsc: CGFloat = 0, lDesc: CGFloat = 0, lLead: CGFloat = 0
        let latinW = CGFloat(CTLineGetTypographicBounds(latinLine, &lAsc, &lDesc, &lLead))
        let latinX = box.midX - latinW * 0.5
        let latinBaselineY = innerBox.minY + innerBox.height * 0.82 + (lAsc - lDesc) * 0.24
        drawCTLineFlipped(latinLine, at: CGPoint(x: latinX, y: latinBaselineY), in: ctx)
    }

    /// Evaluates alpha-transition feathering, upper/lower-band presence, and boundary background contrast to block ugly sticker halos.
    public static func evaluateMaskHaloRisk(mask: CGImage, source: CGImage) -> ForegroundMaskQuality {
        let n = 64
        let grayCS = CGColorSpaceCreateDeviceGray()
        var maskBuf = [UInt8](repeating: 0, count: n * n)
        var srcBuf = [UInt8](repeating: 0, count: n * n)
        guard let mCtx = CGContext(
            data: &maskBuf,
            width: n,
            height: n,
            bitsPerComponent: 8,
            bytesPerRow: n,
            space: grayCS,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ), let sCtx = CGContext(
            data: &srcBuf,
            width: n,
            height: n,
            bitsPerComponent: 8,
            bytesPerRow: n,
            space: grayCS,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return ForegroundMaskQuality(haloRisk: 1.0, coverage: 0.0, featherRatio: 1.0, upperBandCoverage: 0.0, lowerBandCoverage: 0.0)
        }
        mCtx.interpolationQuality = .low
        sCtx.interpolationQuality = .low
        mCtx.draw(mask, in: CGRect(x: 0, y: 0, width: n, height: n))
        sCtx.draw(source, in: CGRect(x: 0, y: 0, width: n, height: n))

        var fgCount = 0
        var featherCount = 0
        var upperFgCount = 0
        var upperTotalCount = 0
        var lowerFgCount = 0
        var lowerTotalCount = 0
        var boundaryGradSum = 0.0
        var boundaryCount = 0.0

        let upperMinY = Int(Double(n) * 0.06)
        let upperMaxY = Int(Double(n) * 0.44)
        let lowerMinY = Int(Double(n) * 0.72)
        let lowerMaxY = Int(Double(n) * 0.96)

        for y in 1..<(n - 1) {
            let row = y * n
            let inUpper = (y >= upperMinY && y <= upperMaxY)
            let inLower = (y >= lowerMinY && y <= lowerMaxY)
            for x in 1..<(n - 1) {
                let a = Int(maskBuf[row + x])
                if inUpper {
                    upperTotalCount += 1
                    if a >= 96 { upperFgCount += 1 }
                }
                if inLower {
                    lowerTotalCount += 1
                    if a >= 96 { lowerFgCount += 1 }
                }
                if a >= 96 { fgCount += 1 }
                if a >= 24 && a <= 230 {
                    featherCount += 1
                }
                let aRight = Int(maskBuf[row + x + 1])
                let aDown = Int(maskBuf[(y + 1) * n + x])
                if abs(a - aRight) >= 36 || abs(a - aDown) >= 36 || (a >= 24 && a <= 230) {
                    let v = Double(srcBuf[row + x])
                    let gx = abs(Double(srcBuf[row + x + 1]) - v)
                    let gy = abs(Double(srcBuf[(y + 1) * n + x]) - v)
                    boundaryGradSum += (gx + gy) * 0.5
                    boundaryCount += 1.0
                }
            }
        }

        let totalInner = Double((n - 2) * (n - 2))
        let coverage = Double(fgCount) / max(1.0, totalInner)
        let upperBandCoverage = Double(upperFgCount) / max(1.0, Double(upperTotalCount))
        let lowerBandCoverage = Double(lowerFgCount) / max(1.0, Double(lowerTotalCount))
        let featherRatio = Double(featherCount) / max(1.0, Double(fgCount))
        let meanBoundaryGrad = boundaryCount > 0 ? (boundaryGradSum / boundaryCount) / 255.0 : 0.0
        let haloRisk = min(1.0, max(0.0, featherRatio * 0.48 + meanBoundaryGrad * 0.80))
        return ForegroundMaskQuality(
            haloRisk: haloRisk,
            coverage: coverage,
            featherRatio: featherRatio,
            upperBandCoverage: upperBandCoverage,
            lowerBandCoverage: lowerBandCoverage
        )
    }

    public struct ForegroundOcclusionMetrics: Sendable, Equatable {
        public let overallOcclusion: Double
        public let maxCharacterOcclusion: Double
        public let characterOcclusions: [Double]

        public init(
            overallOcclusion: Double,
            maxCharacterOcclusion: Double,
            characterOcclusions: [Double]
        ) {
            self.overallOcclusion = overallOcclusion
            self.maxCharacterOcclusion = maxCharacterOcclusion
            self.characterOcclusions = characterOcclusions
        }
    }

    /// Measures exact foreground-alpha occlusion fraction (`0.0...1.0`) both across the whole title box
    /// and per readable character cell, guarding against any single glyph being covered >36% and becoming illegible.
    /// When `titleText` and `textStyle` are supplied, computes true CoreText proportional glyph horizontal spans
    /// via `CTLineGetOffsetForStringIndex` (accurately reflecting narrow glyphs like `I` vs wide glyphs like `W`/CJK);
    /// otherwise falls back to `characterCount` equal horizontal slices.
    public static func measureForegroundAlphaOcclusionMetrics(
        mask: CGImage,
        sourcePixelSize: CGSize,
        cropRect: CGRect,
        photoWindowRect: CGRect,
        titleBoxInCanvas: CGRect,
        characterCount: Int,
        titleText: String? = nil,
        textStyle: ArtboardResolvedTextStyle? = nil
    ) -> ForegroundOcclusionMetrics {
        let inter = titleBoxInCanvas.intersection(photoWindowRect)
        guard !inter.isNull, inter.width >= 2, inter.height >= 2 else {
            return ForegroundOcclusionMetrics(overallOcclusion: 0.0, maxCharacterOcclusion: 0.0, characterOcclusions: [])
        }
        guard photoWindowRect.width >= 1, cropRect.width >= 1,
              sourcePixelSize.width >= 1, sourcePixelSize.height >= 1,
              titleBoxInCanvas.width >= 2, titleBoxInCanvas.height >= 2
        else {
            return ForegroundOcclusionMetrics(overallOcclusion: 0.0, maxCharacterOcclusion: 0.0, characterOcclusions: [])
        }

        let s = Double(photoWindowRect.width) / Double(cropRect.width)
        let gridW = 128
        let gridH = 128
        let grayCS = CGColorSpaceCreateDeviceGray()
        var maskBuf = [UInt8](repeating: 0, count: gridW * gridH)
        guard let mCtx = CGContext(
            data: &maskBuf,
            width: gridW,
            height: gridH,
            bitsPerComponent: 8,
            bytesPerRow: gridW,
            space: grayCS,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return ForegroundOcclusionMetrics(overallOcclusion: 0.0, maxCharacterOcclusion: 0.0, characterOcclusions: [])
        }
        mCtx.interpolationQuality = .low
        mCtx.draw(mask, in: CGRect(x: 0, y: 0, width: gridW, height: gridH))

        func measureBox(_ box: CGRect) -> Double {
            let subInter = box.intersection(photoWindowRect)
            guard !subInter.isNull, subInter.width >= 1, subInter.height >= 1 else { return 0.0 }
            let srcX0 = Double(cropRect.minX) + Double(subInter.minX - photoWindowRect.minX) / s
            let srcY0 = Double(cropRect.minY) + Double(subInter.minY - photoWindowRect.minY) / s
            let srcX1 = Double(cropRect.minX) + Double(subInter.maxX - photoWindowRect.minX) / s
            let srcY1 = Double(cropRect.minY) + Double(subInter.maxY - photoWindowRect.minY) / s

            let nx0 = max(0.0, min(1.0, srcX0 / Double(sourcePixelSize.width)))
            let ny0 = max(0.0, min(1.0, srcY0 / Double(sourcePixelSize.height)))
            let nx1 = max(nx0, min(1.0, srcX1 / Double(sourcePixelSize.width)))
            let ny1 = max(ny0, min(1.0, srcY1 / Double(sourcePixelSize.height)))
            guard nx1 > nx0 + 1e-4, ny1 > ny0 + 1e-4 else { return 0.0 }

            let x0 = max(0, min(gridW - 1, Int((nx0 * Double(gridW)).rounded(.down))))
            let x1 = max(x0 + 1, min(gridW, Int((nx1 * Double(gridW)).rounded(.up))))
            let y0 = max(0, min(gridH - 1, Int((ny0 * Double(gridH)).rounded(.down))))
            let y1 = max(y0 + 1, min(gridH, Int((ny1 * Double(gridH)).rounded(.up))))

            var covered = 0
            var total = 0
            for y in y0..<y1 {
                let row = y * gridW
                for x in x0..<x1 {
                    if maskBuf[row + x] >= 96 {
                        covered += 1
                    }
                    total += 1
                }
            }
            guard total > 0 else { return 0.0 }
            let interFrac = Double(subInter.width * subInter.height) / max(1.0, Double(box.width * box.height))
            return (Double(covered) / Double(total)) * interFrac
        }

        let overall = measureBox(titleBoxInCanvas)
        let glyphBoxes: [CGRect] = {
            if let text = titleText, !text.isEmpty, let style = textStyle {
                let computed = computeProportionalGlyphBoxes(
                    text: text,
                    style: style,
                    in: titleBoxInCanvas
                )
                if !computed.isEmpty {
                    return computed
                }
            }
            let nChars = max(1, min(24, characterCount))
            let cellW = titleBoxInCanvas.width / CGFloat(nChars)
            return (0..<nChars).map { idx in
                CGRect(
                    x: titleBoxInCanvas.minX + cellW * CGFloat(idx),
                    y: titleBoxInCanvas.minY,
                    width: cellW,
                    height: titleBoxInCanvas.height
                )
            }
        }()

        var perChar: [Double] = []
        perChar.reserveCapacity(glyphBoxes.count)
        var maxChar = 0.0
        for cellRect in glyphBoxes {
            let cOcc = measureBox(cellRect)
            perChar.append(cOcc)
            if cOcc > maxChar { maxChar = cOcc }
        }
        return ForegroundOcclusionMetrics(
            overallOcclusion: overall,
            maxCharacterOcclusion: maxChar,
            characterOcclusions: perChar
        )
    }

    /// Computes proportional horizontal bounding rectangles for each readable glyph in `text`
    /// using CoreText `CTLineGetOffsetForStringIndex`, mapped accurately into `titleBoxInCanvas`.
    public static func computeProportionalGlyphBoxes(
        text: String,
        style: ArtboardResolvedTextStyle,
        in titleBoxInCanvas: CGRect
    ) -> [CGRect] {
        guard !text.isEmpty, titleBoxInCanvas.width >= 2, titleBoxInCanvas.height >= 2 else {
            return []
        }
        var didFallback = false
        let font = ArtboardFontRegistry.makeCTFont(style: style, didFallback: &didFallback)
        let attrStr = ArtboardConstraintSolver.makeHorizontalAttributedString(
            text: text,
            font: font,
            style: style,
            align: .start,
            color: ArtboardColor.black.cgColor
        )
        let line = CTLineCreateWithAttributedString(attrStr)
        let lineWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        guard lineWidth > 1.0 else { return [] }

        let scaleX: CGFloat
        let originX: CGFloat
        if lineWidth <= titleBoxInCanvas.width {
            scaleX = 1.0
            originX = titleBoxInCanvas.minX + (titleBoxInCanvas.width - lineWidth) * 0.5
        } else {
            scaleX = titleBoxInCanvas.width / lineWidth
            originX = titleBoxInCanvas.minX
        }

        let utf16 = text.utf16
        var boxes: [CGRect] = []
        var idx = text.startIndex
        while idx < text.endIndex {
            let nextIdx = text.index(after: idx)
            let ch = text[idx]
            let isReadable = !ch.isWhitespace && ch != "·" && ch != "•" && ch != "。" && ch != "."
            if isReadable {
                let startUTF16 = utf16.distance(from: utf16.startIndex, to: idx.samePosition(in: utf16) ?? utf16.startIndex)
                let endUTF16 = utf16.distance(from: utf16.startIndex, to: nextIdx.samePosition(in: utf16) ?? utf16.endIndex)
                let x0 = CTLineGetOffsetForStringIndex(line, startUTF16, nil)
                let x1 = CTLineGetOffsetForStringIndex(line, endUTF16, nil)
                let minGlyphX = min(x0, x1)
                let maxGlyphX = max(x0, x1)
                let mappedX = originX + minGlyphX * scaleX
                let mappedW = max(2.0, (maxGlyphX - minGlyphX) * scaleX)
                boxes.append(CGRect(
                    x: mappedX,
                    y: titleBoxInCanvas.minY,
                    width: mappedW,
                    height: titleBoxInCanvas.height
                ))
            }
            idx = nextIdx
        }
        return boxes
    }

    /// Re-verifies a high-resolution (e.g. 896px) foreground matte mask against all 3 mask-dependent 2.5D depth-cover
    /// guardrails (`haloRisk <= 0.42`, overall title occlusion `4%...20%`, max single-glyph occlusion `<= 36%`)
    /// so HD / A5 300dpi exports never blindly trust the 512px preview mask.
    public static func verifyHighResMatteGuardrails(
        mask: CGImage,
        haloRisk: Double,
        sourcePixelSize: CGSize,
        cropRect: CGRect,
        photoWindowRect: CGRect,
        titleBoxInCanvas: CGRect,
        titleText: String,
        textStyle: ArtboardResolvedTextStyle
    ) -> Bool {
        guard haloRisk <= 0.42 else { return false }
        let readableCount = max(
            1,
            titleText.filter { !$0.isWhitespace && $0 != "·" && $0 != "•" && $0 != "。" && $0 != "." }.count
        )
        let metrics = measureForegroundAlphaOcclusionMetrics(
            mask: mask,
            sourcePixelSize: sourcePixelSize,
            cropRect: cropRect,
            photoWindowRect: photoWindowRect,
            titleBoxInCanvas: titleBoxInCanvas,
            characterCount: readableCount,
            titleText: titleText,
            textStyle: textStyle
        )
        guard metrics.overallOcclusion >= 0.04 && metrics.overallOcclusion <= 0.20 else {
            return false
        }
        guard metrics.maxCharacterOcclusion <= 0.36 else {
            return false
        }
        return true
    }

    /// Measures exact foreground-alpha occlusion fraction (`0.0...1.0`) over a title bounding box in canvas coordinates.
    /// Maps `titleBoxInCanvas` back through the photo's exact cover-crop transform into the segmentation `mask`
    /// so depth-matte placement can enforce the strict `4%–20%` readable 2.5D overlap window.
    public static func measureForegroundAlphaOcclusion(
        mask: CGImage,
        sourcePixelSize: CGSize,
        cropRect: CGRect,
        photoWindowRect: CGRect,
        titleBoxInCanvas: CGRect
    ) -> Double {
        measureForegroundAlphaOcclusionMetrics(
            mask: mask,
            sourcePixelSize: sourcePixelSize,
            cropRect: cropRect,
            photoWindowRect: photoWindowRect,
            titleBoxInCanvas: titleBoxInCanvas,
            characterCount: 1
        ).overallOcclusion
    }

    /// Pre-flight check used by the artboard layout engine so 2.5D magazine depth-matte only triggers when
    /// Vision actually produces a clean, halo-free (`haloRisk <= 0.42`) foreground cutout overlapping the masthead zone.
    /// The verified mask is cached and reused 1:1 during rendering with zero duplicate Vision cost.
    public func checkForegroundMatteAvailability(
        for image: CGImage,
        preferredMode: ArtboardMatteMode,
        maxVisionSide: Int = 512
    ) -> (isAvailable: Bool, resolvedMode: ArtboardMatteMode, quality: ForegroundMaskQuality?, mask: CGImage?) {
        let contentFP = Self.imageContentFingerprint(for: image)
        let resTag = maxVisionSide > 512 ? "|hd\(maxVisionSide)" : ""
        let key = "\(contentFP)|\(preferredMode.rawValue)\(resTag)"
        if let result = computeOrFetchForegroundMask(for: image, mode: preferredMode, key: key, maxVisionSide: maxVisionSide) {
            return (true, result.resolvedMode, result.quality, result.mask)
        }
        return (false, preferredMode, nil, nil)
    }

    private static let cubeLock = NSLock()
    private static var cubeCache: [ArtboardFilmLUT: (dimension: Int, data: Data)] = [:]

    /// Loads and caches a bundled `33^3` `.cube` 3D LUT into premultiplied RGBA Float32 cube data for `CIColorCubeWithColorSpace`.
    public static func loadBundledCubeLUTData(_ lut: ArtboardFilmLUT) -> (dimension: Int, data: Data)? {
        cubeLock.lock()
        if let cached = cubeCache[lut] {
            cubeLock.unlock()
            return cached
        }
        cubeLock.unlock()

        let bundles: [Bundle] = [Bundle.module, Bundle.main]
        let fileBase = lut.resolvedCubeFileName
        var foundURL: URL?
        for b in bundles {
            if let u = b.url(forResource: fileBase, withExtension: "cube", subdirectory: "LUTs")
                ?? b.url(forResource: fileBase, withExtension: "cube")
                ?? b.url(forResource: lut.rawValue, withExtension: "cube", subdirectory: "LUTs")
                ?? b.url(forResource: lut.rawValue, withExtension: "cube")
            {
                foundURL = u
                break
            }
        }
        guard let url = foundURL,
              let content = try? String(contentsOf: url, encoding: .utf8)
        else {
            return nil
        }

        var dim = 0
        var floats: [Float] = []
        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("TITLE") || line.hasPrefix("DOMAIN_") {
                continue
            }
            if line.hasPrefix("LUT_3D_SIZE") {
                let parts = line.split(whereSeparator: \.isWhitespace)
                if parts.count >= 2, let n = Int(parts[1]), n >= 2 && n <= 65 {
                    dim = n
                    floats.reserveCapacity(n * n * n * 4)
                }
                continue
            }
            let parts = line.split(whereSeparator: \.isWhitespace)
            if parts.count >= 3,
               let r = Float(parts[0]),
               let g = Float(parts[1]),
               let b = Float(parts[2])
            {
                floats.append(min(1.0, max(0.0, r)))
                floats.append(min(1.0, max(0.0, g)))
                floats.append(min(1.0, max(0.0, b)))
                floats.append(1.0)
            }
        }
        guard dim >= 2, floats.count == dim * dim * dim * 4 else {
            return nil
        }
        let data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
        let entry = (dimension: dim, data: data)
        cubeLock.lock()
        cubeCache[lut] = entry
        cubeLock.unlock()
        return entry
    }

    private static func findTextNode(withId targetId: String, in nodes: [ArtboardNode]) -> ArtboardTextNode? {
        for n in nodes {
            switch n {
            case .text(let t):
                if t.id == targetId { return t }
            case .group(let g):
                if let found = findTextNode(withId: targetId, in: g.children) {
                    return found
                }
            default:
                break
            }
        }
        return nil
    }

    private func renderForegroundMatteOverlay(
        _ node: ArtboardPhotoNode,
        mode: ArtboardMatteMode,
        path: [Int],
        win: CGRect,
        windowPath: CGPath,
        in ctx: CGContext,
        state: RenderContext
    ) {
        guard let asset = state.assets[node.asset],
              let rawImage = resolvePhotoImage(for: asset, state: state)
        else {
            if !state.allowPlaceholderFallback {
                state.tracker.missingAssetEncountered = true
            }
            return
        }

        let isHighResExport = state.scale >= 1.2
        let targetVisionSide = isHighResExport ? 896 : 512
        let contentFP = Self.imageContentFingerprint(for: rawImage)
        let resTag = targetVisionSide > 512 ? "|hd\(targetVisionSide)" : ""
        let matteCacheKey = "\(contentFP)|\(mode.rawValue)\(resTag)"
        let gradeKey = "\(state.cacheNamespace)|\(asset.file)|\(contentFP)|\(mode.rawValue)"
        guard let maskResult = computeOrFetchForegroundMask(
            for: rawImage,
            mode: mode,
            key: matteCacheKey,
            maxVisionSide: targetVisionSide
        ) else {
            return
        }
        let maskCG = maskResult.mask

        let pathKey = path.map(String.init).joined(separator: ".")
        let crop = state.photoCrops[pathKey]
            ?? (node.id.flatMap { state.photoCrops[$0] })
            ?? ArtboardConstraintSolver.computeCropRect(photo: node, asset: asset).crop

        // HD / A5 300dpi export guardrail re-verification: never blindly trust the 512px preview mask.
        // Re-check overall occlusion (4%–20%), max per-glyph occlusion (<=36%), and haloRisk (<=0.42) on the 896px mask;
        // if the HD mask fails any guardrail, gracefully skip `hero::matte_fg` so the title remains cleanly legible in front.
        if isHighResExport {
            guard maskResult.quality.haloRisk <= 0.42 else { return }
            if let titleNode = Self.findTextNode(withId: "poster::title", in: state.doc.nodes) {
                let displayText = state.bindContext.resolveText(for: titleNode)
                if !displayText.isEmpty {
                    let resolvedStyle = state.doc.resolveTextStyle(for: titleNode)
                    let align = titleNode.align ?? .center
                    var fb = false
                    let measured = ArtboardConstraintSolver.measureText(
                        text: displayText,
                        style: resolvedStyle,
                        boxSize: CGSize(width: titleNode.w, height: titleNode.h),
                        writingMode: titleNode.writingMode ?? .horizontalTB,
                        align: align,
                        fontFallbackOut: &fb
                    )
                    let tightW = max(resolvedStyle.size * 1.4, min(titleNode.w, Double(measured.neededSize.width) + 12.0))
                    let tightH = max(resolvedStyle.size * 0.80, min(titleNode.h, Double(measured.neededSize.height)))
                    let tightX: Double
                    switch align {
                    case .center:
                        tightX = titleNode.x + (titleNode.w - tightW) * 0.5
                    case .end:
                        tightX = titleNode.x + titleNode.w - tightW
                    default:
                        tightX = titleNode.x
                    }
                    let tightBox = CGRect(
                        x: tightX,
                        y: titleNode.y + (titleNode.h - tightH) * 0.5,
                        width: tightW,
                        height: tightH
                    )
                    guard Self.verifyHighResMatteGuardrails(
                        mask: maskCG,
                        haloRisk: maskResult.quality.haloRisk,
                        sourcePixelSize: asset.cgPixelSize,
                        cropRect: crop,
                        photoWindowRect: win,
                        titleBoxInCanvas: tightBox,
                        titleText: displayText,
                        textStyle: resolvedStyle
                    ) else {
                        return
                    }
                }
            }
        }

        let graded = applyGrade(node.grade, to: rawImage, cacheKeyPrefix: gradeKey, renderScale: Double(state.scale))
        let ciPhoto = CIImage(cgImage: graded)
        var ciMask = CIImage(cgImage: maskCG)
        let sx = ciPhoto.extent.width / max(1, ciMask.extent.width)
        let sy = ciPhoto.extent.height / max(1, ciMask.extent.height)
        ciMask = ciMask.transformed(by: CGAffineTransform(scaleX: sx, y: sy))

        // Subpixel matte edge polish: gently erode background fringe + soft feather to eliminate sticker halos,
        // scaling radii proportionally for high-DPI / A5 300dpi PDF output (896px mask).
        let polishScale = max(1.0, min(2.0, Double(state.scale)))
        if let erode = CIFilter(name: "CIMorphologyMinimum") {
            erode.setValue(ciMask, forKey: kCIInputImageKey)
            erode.setValue(0.75 * polishScale, forKey: kCIInputRadiusKey)
            if let eroded = erode.outputImage {
                ciMask = eroded.cropped(to: ciPhoto.extent)
            }
        }
        if let blur = CIFilter(name: "CIGaussianBlur") {
            blur.setValue(ciMask, forKey: kCIInputImageKey)
            blur.setValue(0.80 * polishScale, forKey: kCIInputRadiusKey)
            if let blurred = blur.outputImage {
                ciMask = blurred.cropped(to: ciPhoto.extent)
            }
        }

        let clearBG = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: ciPhoto.extent)
        guard let blendFilter = CIFilter(name: "CIBlendWithMask") else { return }
        blendFilter.setValue(ciPhoto, forKey: kCIInputImageKey)
        blendFilter.setValue(clearBG, forKey: kCIInputBackgroundImageKey)
        blendFilter.setValue(ciMask, forKey: kCIInputMaskImageKey)
        guard let outCI = blendFilter.outputImage,
              let mattedCG = makeCGImage(outCI, from: ciPhoto.extent, format: .RGBA8, colorSpace: p3ColorSpace)
        else { return }

        let PW = asset.cgPixelSize.width
        let PH = asset.cgPixelSize.height
        let s = win.width / max(1, crop.width)
        let drawRect = CGRect(
            x: win.minX - crop.minX * s,
            y: win.minY - crop.minY * s,
            width: PW * s,
            height: PH * s
        )

        ctx.saveGState()
        ctx.addPath(windowPath)
        ctx.clip()
        drawImageFlipped(mattedCG, in: drawRect, context: ctx)
        ctx.restoreGState()
    }

    private func computeOrFetchForegroundMask(
        for image: CGImage,
        mode: ArtboardMatteMode,
        key: String,
        maxVisionSide: Int = 512
    ) -> (mask: CGImage, resolvedMode: ArtboardMatteMode, quality: ForegroundMaskQuality)? {
        if let cached = matteMaskCache.object(forKey: key as NSString) {
            cacheLock.lock()
            let cachedQuality = matteQualityCache[key]
            cacheLock.unlock()
            let q = cachedQuality ?? Self.evaluateMaskHaloRisk(mask: cached, source: image)
            if cachedQuality == nil {
                cacheLock.lock()
                matteQualityCache[key] = q
                cacheLock.unlock()
            }
            return (cached, mode, q)
        }
        cacheLock.lock()
        if matteNegativeCache.contains(key) {
            cacheLock.unlock()
            return nil
        }
        cacheLock.unlock()

        // Never submit Vision Metal/ANE segmentation while app is backgrounded/inactive;
        // skip matteNegativeCache insertion so foreground re-renders still produce the 2.5D cutout.
        guard FolioGPUBackgroundGate.shared.canSubmitMetalWork else {
            return nil
        }

        // Downsample large working images to <= targetSide (512px stage preview / 896px print & HD export)
        // before Vision segmentation to preserve zero-lag stage feel while delivering razor-sharp 300dpi edges.
        let clampedTargetSide = max(256, min(1024, maxVisionSide))
        let visionInput: CGImage = {
            let maxSide = max(image.width, image.height)
            guard maxSide > clampedTargetSide + 64 else { return image }
            let scale = CGFloat(clampedTargetSide) / CGFloat(maxSide)
            let ci = CIImage(cgImage: image).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            return makeCGImage(ci, from: ci.extent, format: .RGBA8, colorSpace: p3ColorSpace) ?? image
        }()

        let handler = VNImageRequestHandler(cgImage: visionInput, orientation: .up, options: [:])
        var candidateMask: CGImage?
        var resolvedMode = mode
        var resolvedQuality: ForegroundMaskQuality?

        // 1. Dedicated person segmentation when mode == .person
        if mode == .person {
            let personReq = VNGeneratePersonSegmentationRequest()
            personReq.qualityLevel = clampedTargetSide >= 800 ? .accurate : .balanced
            personReq.outputPixelFormat = kCVPixelFormatType_OneComponent8
            if (try? handler.perform([personReq])) != nil,
               let pixelBuffer = personReq.results?.first?.pixelBuffer
            {
                let ciMask = CIImage(cvPixelBuffer: pixelBuffer)
                if let cg = makeCGImage(ciMask, from: ciMask.extent) {
                    let q = Self.evaluateMaskHaloRisk(mask: cg, source: visionInput)
                    if q.isCleanForCutout {
                        candidateMask = cg
                        resolvedMode = .person
                        resolvedQuality = q
                    }
                }
            }
        }

        // 2. iOS 17+ / macOS 14+ arbitrary foreground subject mask (architecture, portraits, pets, coffee cups, objects)
        if candidateMask == nil {
            let subjectReq = VNGenerateForegroundInstanceMaskRequest()
            if (try? handler.perform([subjectReq])) != nil,
               let obs = subjectReq.results?.first,
               !obs.allInstances.isEmpty,
               let pixelBuffer = try? obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler)
            {
                let ciMask = CIImage(cvPixelBuffer: pixelBuffer)
                if let cg = makeCGImage(ciMask, from: ciMask.extent) {
                    let q = Self.evaluateMaskHaloRisk(mask: cg, source: visionInput)
                    if q.isCleanForCutout {
                        candidateMask = cg
                        resolvedMode = .subject
                        resolvedQuality = q
                    }
                }
            }
        }

        guard let validMask = candidateMask, let quality = resolvedQuality else {
            cacheLock.lock()
            if matteNegativeCache.count >= 64 { matteNegativeCache.removeAll() }
            matteNegativeCache.insert(key)
            cacheLock.unlock()
            return nil
        }
        let maskCost = Self.estimatedByteCost(for: validMask)
        matteMaskCache.setObject(validMask, forKey: key as NSString, cost: maskCost)
        cacheLock.lock()
        if matteQualityCache.count >= 32 { matteQualityCache.removeAll() }
        matteQualityCache[key] = quality
        if resolvedMode != mode {
            let resTag = clampedTargetSide > 512 ? "|hd\(clampedTargetSide)" : ""
            let altKey = "\(Self.imageContentFingerprint(for: image))|\(resolvedMode.rawValue)\(resTag)"
            matteMaskCache.setObject(validMask, forKey: altKey as NSString, cost: maskCost)
            matteQualityCache[altKey] = quality
        }
        cacheLock.unlock()
        return (validMask, resolvedMode, quality)
    }

    private func foregroundSegmentationMask(
        for image: CGImage,
        mode: ArtboardMatteMode,
        key: String,
        maxVisionSide: Int = 512
    ) -> CGImage? {
        computeOrFetchForegroundMask(for: image, mode: mode, key: key, maxVisionSide: maxVisionSide)?.mask
    }

    private func drawImageFlipped(_ image: CGImage, in rect: CGRect, context ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        ctx.restoreGState()
    }

    public func applyGrade(
        _ grade: ArtboardPhotoGrade?,
        to image: CGImage,
        cacheKeyPrefix: String,
        renderScale: Double = 1.0
    ) -> CGImage {
        guard let g = grade else { return image }
        let exp = max(-0.65, min(0.65, g.exposure ?? 0))
        let temp = max(-1000, min(1000, g.temperature ?? 0))
        let tint = max(-20, min(20, g.tint ?? 0))
        let sat = max(0, min(1.35, g.saturation ?? 1))
        let con = max(0.85, min(1.25, g.contrast ?? 1))
        let fade = max(0, min(0.25, g.fade ?? 0))
        let lut = g.lut
        let baseLutMix = max(0.0, min(1.0, g.lutIntensity ?? (lut != nil ? 0.86 : 0.0)))
        let strengthScale = max(0.0, min(1.0, g.lutStrengthScale ?? 1.0))
        let lutMix = max(0.0, min(1.0, baseLutMix * strengthScale))
        let proMistBloom = max(0.0, min(1.0, g.proMistBloom ?? (lut != nil ? 0.22 * strengthScale : 0.0)))
        let agx = max(0.0, min(1.0, g.agxRollOff ?? (lut != nil ? 0.36 : 0.0)))
        let shadowLift = max(0.0, min(1.0, g.shadowLift ?? 0.0))
        let highlightProtect = max(0.0, min(1.0, g.highlightProtect ?? 0.0))
        let halation = max(0.0, min(1.0, g.halation ?? 0.0))
        let halationThreshold = max(0.60, min(0.90, g.halationThreshold ?? 0.78))
        let vignette = max(0.0, min(0.30, g.vignette ?? 0.0))
        let grain = max(0.0, min(1.0, g.grain ?? 0.0))
        let blurRadius = max(0.0, min(140.0, g.atmosphericBlurRadius ?? 0.0))
        let relightAmount = max(0.0, min(1.0, g.subjectRelight ?? 0.0))
        let relightMode = g.subjectRelightMode ?? .subject

        if abs(exp) < 1e-4 && abs(temp) < 1 && abs(tint) < 0.1 &&
            abs(sat - 1) < 1e-4 && abs(con - 1) < 1e-4 && abs(fade) < 1e-4 &&
            (lut == nil || lutMix < 1e-4) && proMistBloom < 1e-4 && agx < 1e-4 &&
            shadowLift < 1e-4 && highlightProtect < 1e-4 &&
            halation < 1e-4 && vignette < 1e-4 && grain < 1e-4 && blurRadius < 1e-4 &&
            relightAmount < 1e-4
        {
            return image
        }

        let lutTag = lut?.resolvedCubeFileName ?? "none"
        let relightTag = relightAmount > 1e-4 ? "\(relightMode.rawValue):\(String(format: "%.2f", relightAmount))" : "off"
        let contentFP = Self.imageContentFingerprint(for: image)
        let scopedPrefix = cacheKeyPrefix.contains(contentFP) ? cacheKeyPrefix : "\(cacheKeyPrefix)|\(contentFP)"
        let key = "\(scopedPrefix)|\(String(format: "%.2f", exp))|\(Int(temp.rounded()))|\(String(format: "%.1f", tint))|\(String(format: "%.2f", sat))|\(String(format: "%.2f", con))|\(String(format: "%.2f", fade))|\(lutTag)|\(String(format: "%.2f", lutMix))|\(String(format: "%.2f", proMistBloom))|\(String(format: "%.2f", agx))|\(String(format: "%.2f", shadowLift))|\(String(format: "%.2f", highlightProtect))|\(String(format: "%.2f", halation))|\(String(format: "%.2f", halationThreshold))|\(String(format: "%.2f", vignette))|\(String(format: "%.2f", grain))|\(Int(blurRadius.rounded()))|\(relightTag)"
        if let cached = gradedImageCache.object(forKey: key as NSString) {
            return cached
        }

        var ci = CIImage(cgImage: image)
        let extent = ci.extent

        // Special fast path: Atmospheric Color-Bleed Gaussian Backdrop (for 「弥散光影集」悬浮相纸)
        // Applies adaptive chroma/saturation damping so vivid warm-yellow/red scenes settle into refined
        // gallery atmosphere instead of blowing out into neon yellow.
        if blurRadius > 1.0 {
            let scaledBlur = max(12.0, blurRadius * Double(extent.width / 1200.0))
            let chromaStats = Self.sampleAtmosphericChromaStats(of: image)
            let dampedSat = Self.atmosphericDampedSaturation(stats: chromaStats)
            let dampedBrightness: Double = chromaStats.meanLuminance > 0.62 ? -0.10 : -0.06
            let dampedContrast: Double = chromaStats.p80Saturation > 0.48 ? 1.01 : 1.05

            var bg = ci.clampedToExtent()
            if let blur = CIFilter(name: "CIGaussianBlur") {
                blur.setValue(bg, forKey: kCIInputImageKey)
                blur.setValue(scaledBlur, forKey: kCIInputRadiusKey)
                if let out = blur.outputImage { bg = out }
            }
            bg = bg.cropped(to: extent)
            if let cc = CIFilter(name: "CIColorControls") {
                cc.setValue(bg, forKey: kCIInputImageKey)
                cc.setValue(dampedSat, forKey: kCIInputSaturationKey)
                cc.setValue(dampedBrightness, forKey: kCIInputBrightnessKey)
                cc.setValue(dampedContrast, forKey: kCIInputContrastKey)
                if let out = cc.outputImage { bg = out }
            }
            // Gentle warm-neutral gallery veil clamps residual neon peaks into tactile matte paper atmosphere
            let veilAlpha: CGFloat = chromaStats.p80Saturation > 0.45 || chromaStats.warmNeonShare > 0.25 ? 0.18 : 0.08
            let veilColor = chromaStats.meanLuminance > 0.50
                ? CIColor(red: 0.90, green: 0.87, blue: 0.83, alpha: veilAlpha)
                : CIColor(red: 0.14, green: 0.13, blue: 0.12, alpha: veilAlpha)
            if let comp = CIFilter(name: "CISourceOverCompositing") {
                let veil = CIImage(color: veilColor).cropped(to: extent)
                comp.setValue(veil, forKey: kCIInputImageKey)
                comp.setValue(bg, forKey: kCIInputBackgroundImageKey)
                if let out = comp.outputImage?.cropped(to: extent) {
                    bg = out
                }
            }
            // Subtle anti-banding micro grain (0.08) so smooth gradient halos never band on 8-bit displays
            if let grainTile = silverHalideSoftLightTile(intensity: 0.14, seed: 83),
               let tileFilter = CIFilter(name: "CIAffineTile"),
               let softLight = CIFilter(name: "CISoftLightBlendMode")
            {
                let grainScale = CGFloat(max(0.5, min(2.0, Double(extent.width) / 1200.0)))
                tileFilter.setValue(CIImage(cgImage: grainTile), forKey: kCIInputImageKey)
                if let tiled = tileFilter.outputImage?
                    .transformed(by: CGAffineTransform(scaleX: grainScale, y: grainScale))
                    .cropped(to: extent)
                {
                    softLight.setValue(tiled, forKey: kCIInputImageKey)
                    softLight.setValue(bg, forKey: kCIInputBackgroundImageKey)
                    if let smooth = softLight.outputImage?.cropped(to: extent) {
                        bg = smooth
                    }
                }
            }
            if let outCG = makeCGImage(bg, from: extent, format: .RGBA8, colorSpace: p3ColorSpace) {
                gradedImageCache.setObject(outCG, forKey: key as NSString, cost: Self.estimatedByteCost(for: outCG))
                cacheLock.lock()
                if trackedGradedKeys.count >= 64 { trackedGradedKeys.removeAll() }
                trackedGradedKeys.insert(key)
                cacheLock.unlock()
                return outCG
            }
        }

        // 0. Pre-LUT Rescue: Dynamic shadow recovery & highlight shield (lifts backlit faces & crushed night shadows BEFORE LUT)
        if shadowLift > 1e-4 || highlightProtect > 1e-4 {
            if let hs = CIFilter(name: "CIHighlightShadowAdjust") {
                hs.setValue(ci, forKey: kCIInputImageKey)
                hs.setValue(min(1.0, shadowLift * 0.92), forKey: "inputShadowAmount")
                hs.setValue(max(0.45, 1.0 - highlightProtect * 0.45), forKey: "inputHighlightAmount")
                if let out = hs.outputImage { ci = out }
            }
            // Gentle dark-toe film lift for extreme shadow-crushed frames (e.g. concert/night scenes)
            if shadowLift >= 0.25, let tc = CIFilter(name: "CIToneCurve") {
                let toeLift = min(0.068, 0.014 + 0.054 * shadowLift)
                let q1Lift = min(0.36, 0.25 + 0.085 * shadowLift)
                tc.setValue(ci, forKey: kCIInputImageKey)
                tc.setValue(CIVector(x: 0.0, y: CGFloat(toeLift)), forKey: "inputPoint0")
                tc.setValue(CIVector(x: 0.25, y: CGFloat(q1Lift)), forKey: "inputPoint1")
                tc.setValue(CIVector(x: 0.50, y: CGFloat(0.50 + 0.025 * shadowLift)), forKey: "inputPoint2")
                tc.setValue(CIVector(x: 0.75, y: 0.76), forKey: "inputPoint3")
                tc.setValue(CIVector(x: 1.0, y: 1.0), forKey: "inputPoint4")
                if let out = tc.outputImage { ci = out }
            }
        }

        if abs(exp) > 1e-4, let f = CIFilter(name: "CIExposureAdjust") {
            f.setValue(ci, forKey: kCIInputImageKey)
            f.setValue(exp, forKey: kCIInputEVKey)
            if let out = f.outputImage { ci = out }
        }

        if abs(temp) > 1 || abs(tint) > 0.1, let f = CIFilter(name: "CITemperatureAndTint") {
            f.setValue(ci, forKey: kCIInputImageKey)
            f.setValue(CIVector(x: 6500, y: 0), forKey: "inputNeutral")
            f.setValue(CIVector(x: 6500 - CGFloat(temp), y: CGFloat(-tint)), forKey: "inputTargetNeutral")
            if let out = f.outputImage { ci = out }
        }

        if abs(sat - 1) > 1e-4 || abs(con - 1) > 1e-4, let f = CIFilter(name: "CIColorControls") {
            f.setValue(ci, forKey: kCIInputImageKey)
            f.setValue(sat, forKey: kCIInputSaturationKey)
            f.setValue(con, forKey: kCIInputContrastKey)
            if let out = f.outputImage { ci = out }
        }

        // 0.35. Phase 2A On-Device Vision Subject Relight (reuses cached person/foreground mask, wide-feathered + haloRisk <= 0.45)
        if relightAmount > 1e-4 {
            let contentFP = Self.imageContentFingerprint(for: image)
            let matteKey = "\(contentFP)|\(relightMode.rawValue)"
            if let maskInfo = computeOrFetchForegroundMask(for: image, mode: relightMode, key: matteKey) {
                let relit = Self.applySubjectRelightToCIImage(
                    ci,
                    mask: maskInfo.mask,
                    quality: maskInfo.quality,
                    amount: relightAmount
                )
                if relit.applied {
                    ci = relit.image
                }
            }
        }

        // 0.5. Pre-LUT Optical Pro-Mist Bloom (dual-scale soft highlight mist washes away harsh smartphone digital sharpening)
        if proMistBloom > 1e-4,
           let extract = CIFilter(name: "CIColorMatrix"),
           let clamp = CIFilter(name: "CIColorClamp"),
           let blurNear = CIFilter(name: "CIGaussianBlur"),
           let blurFar = CIFilter(name: "CIGaussianBlur"),
           let mixScales = CIFilter(name: "CIDissolveTransition"),
           let softLight = CIFilter(name: "CISoftLightBlendMode"),
           let bloomDissolve = CIFilter(name: "CIDissolveTransition")
        {
            let thresh: CGFloat = 0.56
            let gain: CGFloat = 1.0 / (1.0 - thresh)
            extract.setValue(ci, forKey: kCIInputImageKey)
            extract.setValue(CIVector(x: gain, y: 0, z: 0, w: 0), forKey: "inputRVector")
            extract.setValue(CIVector(x: 0, y: gain, z: 0, w: 0), forKey: "inputGVector")
            extract.setValue(CIVector(x: 0, y: 0, z: gain, w: 0), forKey: "inputBVector")
            extract.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
            extract.setValue(CIVector(x: -thresh * gain, y: -thresh * gain, z: -thresh * gain, w: 0), forKey: "inputBiasVector")
            if let hi = extract.outputImage {
                clamp.setValue(hi, forKey: kCIInputImageKey)
                clamp.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputMinComponents")
                clamp.setValue(CIVector(x: 1, y: 1, z: 1, w: 1), forKey: "inputMaxComponents")
                if let clamped = clamp.outputImage {
                    let r1 = max(3.0, extent.width * 0.0045)
                    let r2 = max(14.0, extent.width * 0.024)
                    let padded = clamped.clampedToExtent()
                    blurNear.setValue(padded, forKey: kCIInputImageKey)
                    blurNear.setValue(r1, forKey: kCIInputRadiusKey)
                    blurFar.setValue(padded, forKey: kCIInputImageKey)
                    blurFar.setValue(r2, forKey: kCIInputRadiusKey)
                    if let g1 = blurNear.outputImage?.cropped(to: extent),
                       let g2 = blurFar.outputImage?.cropped(to: extent)
                    {
                        // 0.65 near-field micro-bloom + 0.35 far-field atmospheric mist
                        mixScales.setValue(g1, forKey: kCIInputImageKey)
                        mixScales.setValue(g2, forKey: kCIInputTargetImageKey)
                        mixScales.setValue(0.35, forKey: kCIInputTimeKey)
                        if let combinedBloom = mixScales.outputImage?.cropped(to: extent) {
                            softLight.setValue(combinedBloom, forKey: kCIInputImageKey)
                            softLight.setValue(ci, forKey: kCIInputBackgroundImageKey)
                            if let bloomed = softLight.outputImage?.cropped(to: extent) {
                                bloomDissolve.setValue(ci, forKey: kCIInputImageKey)
                                bloomDissolve.setValue(bloomed, forKey: kCIInputTargetImageKey)
                                bloomDissolve.setValue(min(0.45, proMistBloom), forKey: kCIInputTimeKey)
                                if let mixed = bloomDissolve.outputImage?.cropped(to: extent) {
                                    ci = mixed
                                }
                            }
                        }
                    }
                }
            }
        }

        // 1. Unified 33^3 Display-P3 3D Film LUT (5 flagship high-character stocks + legacy aliases)
        if let activeLUT = lut, lutMix > 1e-4,
           let cube = Self.loadBundledCubeLUTData(activeLUT),
           let cubeFilter = CIFilter(name: "CIColorCubeWithColorSpace")
        {
            cubeFilter.setValue(ci, forKey: kCIInputImageKey)
            cubeFilter.setValue(cube.dimension, forKey: "inputCubeDimension")
            cubeFilter.setValue(cube.data, forKey: "inputCubeData")
            cubeFilter.setValue(p3ColorSpace, forKey: "inputColorSpace")
            if let lutOut = cubeFilter.outputImage {
                if lutMix >= 0.999 {
                    ci = lutOut
                } else if let blend = CIFilter(name: "CIDissolveTransition") {
                    blend.setValue(ci, forKey: kCIInputImageKey)
                    blend.setValue(lutOut, forKey: kCIInputTargetImageKey)
                    blend.setValue(lutMix, forKey: kCIInputTimeKey)
                    if let mixed = blend.outputImage?.cropped(to: extent) {
                        ci = mixed
                    }
                }
            }
        }

        // 2. Post-LUT Film Halation (warm red-orange emulsion bloom around bright speculars/neon; threshold 0.72 in darkroom)
        if halation > 1e-4,
           let extract = CIFilter(name: "CIColorMatrix"),
           let clamp = CIFilter(name: "CIColorClamp"),
           let blur = CIFilter(name: "CIGaussianBlur"),
           let tintFilter = CIFilter(name: "CIColorMatrix"),
           let screen = CIFilter(name: "CIScreenBlendMode")
        {
            let thresh = CGFloat(halationThreshold)
            let gain: CGFloat = 1.0 / max(0.05, 1.0 - thresh)
            extract.setValue(ci, forKey: kCIInputImageKey)
            extract.setValue(CIVector(x: gain, y: 0, z: 0, w: 0), forKey: "inputRVector")
            extract.setValue(CIVector(x: 0, y: gain, z: 0, w: 0), forKey: "inputGVector")
            extract.setValue(CIVector(x: 0, y: 0, z: gain, w: 0), forKey: "inputBVector")
            extract.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
            extract.setValue(CIVector(x: -thresh * gain, y: -thresh * gain, z: -thresh * gain, w: 0), forKey: "inputBiasVector")
            if let hi = extract.outputImage {
                clamp.setValue(hi, forKey: kCIInputImageKey)
                clamp.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputMinComponents")
                clamp.setValue(CIVector(x: 1, y: 1, z: 1, w: 1), forKey: "inputMaxComponents")
                if let clamped = clamp.outputImage {
                    let radiusFactor: CGFloat = (halationThreshold <= 0.74) ? 0.014 : 0.0095
                    let maxR: CGFloat = (halationThreshold <= 0.74) ? 24.0 : 15.0
                    let blurRadiusVal = max(5.0, min(maxR, extent.width * radiusFactor))
                    blur.setValue(clamped.clampedToExtent(), forKey: kCIInputImageKey)
                    blur.setValue(blurRadiusVal, forKey: kCIInputRadiusKey)
                    if let glow = blur.outputImage?.cropped(to: extent) {
                        let mixA = CGFloat(halation * 0.62)
                        tintFilter.setValue(glow, forKey: kCIInputImageKey)
                        tintFilter.setValue(CIVector(x: 1.0 * mixA, y: 0, z: 0, w: 0), forKey: "inputRVector")
                        tintFilter.setValue(CIVector(x: 0, y: 0.30 * mixA, z: 0, w: 0), forKey: "inputGVector")
                        tintFilter.setValue(CIVector(x: 0, y: 0, z: 0.10 * mixA, w: 0), forKey: "inputBVector")
                        tintFilter.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
                        if let warmGlow = tintFilter.outputImage {
                            screen.setValue(warmGlow, forKey: kCIInputImageKey)
                            screen.setValue(ci, forKey: kCIInputBackgroundImageKey)
                            if let blended = screen.outputImage?.cropped(to: extent) {
                                ci = blended
                            }
                        }
                    }
                }
            }
        }

        // 3. Post-LUT AgX pure extreme-highlight shoulder protection (ONLY Y > 0.85; NEVER dulls mid-highlights!)
        if agx > 1e-4, let tc = CIFilter(name: "CIToneCurve") {
            tc.setValue(ci, forKey: kCIInputImageKey)
            tc.setValue(CIVector(x: 0.0, y: 0.0), forKey: "inputPoint0")
            tc.setValue(CIVector(x: 0.25, y: 0.25), forKey: "inputPoint1")
            tc.setValue(CIVector(x: 0.50, y: 0.50), forKey: "inputPoint2")
            tc.setValue(CIVector(x: 0.85, y: 0.85), forKey: "inputPoint3")
            tc.setValue(CIVector(x: 1.0, y: CGFloat(1.0 - 0.042 * agx)), forKey: "inputPoint4")
            if let out = tc.outputImage { ci = out }
        }

        // 4. Aspect-Aware Elliptical Optical Vignette (conforms to any panoramic/2.35:1 aspect ratio;
        // eliminates CIVignette's circular short-edge cutoff that caused black fisheye corners on wide frames!)
        if vignette > 1e-4,
           let radial = CIFilter(name: "CIRadialGradient"),
           let multiply = CIFilter(name: "CIMultiplyBlendMode")
        {
            let edgeFactor = CGFloat(max(0.76, 1.0 - vignette * 0.58))
            radial.setValue(CIVector(x: 0.5, y: 0.5), forKey: "inputCenter")
            radial.setValue(0.36, forKey: "inputRadius0")
            radial.setValue(0.78, forKey: "inputRadius1")
            radial.setValue(CIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0), forKey: "inputColor0")
            radial.setValue(CIColor(red: edgeFactor, green: edgeFactor, blue: edgeFactor, alpha: 1.0), forKey: "inputColor1")
            if let unitGrad = radial.outputImage {
                let ellipseTransform = CGAffineTransform(translationX: extent.minX, y: extent.minY)
                    .scaledBy(x: max(1, extent.width), y: max(1, extent.height))
                let vignetteMask = unitGrad.transformed(by: ellipseTransform).cropped(to: extent)
                multiply.setValue(vignetteMask, forKey: kCIInputImageKey)
                multiply.setValue(ci, forKey: kCIInputBackgroundImageKey)
                if let out = multiply.outputImage?.cropped(to: extent) {
                    ci = out
                }
            }
        }

        // 5. Luminance-Weighted Clumped Silver Halide Grain scaled proportionally to image resolution
        // so 0.85x preview and 1.0x 1200x1600 export exhibit identical physical grain size!
        if grain > 1e-4,
           let grainTile = silverHalideSoftLightTile(intensity: grain, seed: 41),
           let tileFilter = CIFilter(name: "CIAffineTile"),
           let softLight = CIFilter(name: "CISoftLightBlendMode")
        {
            let normalizedGrainScale = CGFloat(max(0.55, min(2.4, Double(extent.width) / 1200.0)))
            tileFilter.setValue(CIImage(cgImage: grainTile), forKey: kCIInputImageKey)
            if let tiled = tileFilter.outputImage?
                .transformed(by: CGAffineTransform(scaleX: normalizedGrainScale, y: normalizedGrainScale))
                .cropped(to: extent)
            {
                softLight.setValue(tiled, forKey: kCIInputImageKey)
                softLight.setValue(ci, forKey: kCIInputBackgroundImageKey)
                if let grainy = softLight.outputImage?.cropped(to: extent) {
                    ci = grainy
                }
            }
        }

        if fade > 1e-4, let f = CIFilter(name: "CIColorMatrix") {
            let slope = CGFloat(1.0 - fade)
            let bias = CGFloat(fade * 0.90)
            f.setValue(ci, forKey: kCIInputImageKey)
            f.setValue(CIVector(x: slope, y: 0, z: 0, w: 0), forKey: "inputRVector")
            f.setValue(CIVector(x: 0, y: slope, z: 0, w: 0), forKey: "inputGVector")
            f.setValue(CIVector(x: 0, y: 0, z: slope, w: 0), forKey: "inputBVector")
            f.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
            f.setValue(CIVector(x: bias, y: bias, z: bias, w: 0), forKey: "inputBiasVector")
            if let out = f.outputImage { ci = out }
        }

        if let outCG = makeCGImage(ci, from: extent, format: .RGBA8, colorSpace: p3ColorSpace)
            ?? applyGradeSoftwareP3(
                image: image,
                exp: exp,
                temp: temp,
                tint: tint,
                sat: sat,
                con: con,
                fade: fade,
                lut: lut,
                lutMix: lutMix,
                agx: agx,
                shadowLift: shadowLift,
                highlightProtect: highlightProtect,
                vignette: vignette,
                grain: grain
            )
        {
            gradedImageCache.setObject(outCG, forKey: key as NSString, cost: Self.estimatedByteCost(for: outCG))
            cacheLock.lock()
            if trackedGradedKeys.count >= 64 { trackedGradedKeys.removeAll() }
            trackedGradedKeys.insert(key)
            cacheLock.unlock()
            return outCG
        }
        return image
    }

    /// Deterministic Display-P3 CPU fallback (Pre-LUT shadow/highlight rescue + trilinear 33^3 .cube LUT
    /// + post-LUT AgX shoulder roll-off + vignette + luminance-weighted grain)
    /// used in headless CI / background iOS extensions where Metal Core Image shader compilation is unavailable.
    private struct AtmosphericChromaStats {
        let meanSaturation: Double
        let p80Saturation: Double
        let meanLuminance: Double
        let warmNeonShare: Double
    }

    private static func sampleAtmosphericChromaStats(of image: CGImage) -> AtmosphericChromaStats {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return AtmosphericChromaStats(meanSaturation: 0.35, p80Saturation: 0.45, meanLuminance: 0.50, warmNeonShare: 0.0)
        }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))

        let total = side * side
        var sats: [Double] = []
        sats.reserveCapacity(total)
        var lumSum = 0.0
        var warmNeonCount = 0

        for i in 0..<total {
            let r = Double(pixels[i * 4]) / 255.0
            let g = Double(pixels[i * 4 + 1]) / 255.0
            let b = Double(pixels[i * 4 + 2]) / 255.0
            let mx = max(r, g, b)
            let mn = min(r, g, b)
            let delta = mx - mn
            let sat = mx > 1e-4 ? (delta / mx) : 0.0
            sats.append(sat)
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            lumSum += lum

            // Detect vivid warm yellow / amber / crimson hues prone to neon blowout under blur boost
            if sat >= 0.42 && delta >= 0.16 && mx >= 0.35 {
                var hue: Double = 0
                if mx == r {
                    hue = 60.0 * (((g - b) / delta).truncatingRemainder(dividingBy: 6.0))
                } else if mx == g {
                    hue = 60.0 * (((b - r) / delta) + 2.0)
                } else {
                    hue = 60.0 * (((r - g) / delta) + 4.0)
                }
                if hue < 0 { hue += 360.0 }
                if hue <= 72.0 || hue >= 338.0 {
                    warmNeonCount += 1
                }
            }
        }
        sats.sort()
        let meanSat = sats.reduce(0, +) / Double(total)
        let p80Sat = sats[min(total - 1, (total * 4) / 5)]
        return AtmosphericChromaStats(
            meanSaturation: meanSat,
            p80Saturation: p80Sat,
            meanLuminance: lumSum / Double(total),
            warmNeonShare: Double(warmNeonCount) / Double(total)
        )
    }

    /// Computes adaptive saturation multiplier keeping diffused backgrounds in a calm, warm gallery range.
    private static func atmosphericDampedSaturation(stats: AtmosphericChromaStats) -> Double {
        var target: Double
        if stats.p80Saturation < 0.22 {
            target = 1.08
        } else if stats.p80Saturation < 0.38 {
            target = 0.94
        } else if stats.p80Saturation < 0.55 {
            target = 0.76
        } else {
            target = 0.58
        }
        // Extra damping on intense warm yellows/reds (e.g. indoor warm tungsten restaurant scenes like D05)
        if stats.warmNeonShare > 0.22 {
            let penalty = min(0.20, (stats.warmNeonShare - 0.22) * 0.42)
            target = max(0.46, target - penalty)
        }
        return target
    }

    private func applyGradeSoftwareP3(
        image: CGImage,
        exp: Double,
        temp: Double,
        tint: Double,
        sat: Double,
        con: Double,
        fade: Double,
        lut: ArtboardFilmLUT?,
        lutMix: Double,
        agx: Double,
        shadowLift: Double = 0,
        highlightProtect: Double = 0,
        vignette: Double = 0,
        grain: Double = 0
    ) -> CGImage? {
        let w = image.width
        let h = image.height
        guard w > 0, h > 0 else { return nil }
        let totalPixels = w * h
        var pixels = [UInt8](repeating: 0, count: totalPixels * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: p3ColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

        let expMul = Float(pow(2.0, exp))
        let hasExp = abs(exp) > 1e-4
        let hasSatCon = abs(sat - 1.0) > 1e-4 || abs(con - 1.0) > 1e-4
        let satF = Float(sat)
        let conF = Float(con)
        let hasWB = abs(temp) > 1.0 || abs(tint) > 0.1
        let tempShift = Float(temp / 1000.0) * 0.055
        let tintShift = Float(tint / 20.0) * 0.028
        let agxF = Float(agx)
        let hasAgX = agxF > 1e-4
        let fadeF = Float(fade)
        let hasFade = fadeF > 1e-4
        let shadowF = Float(shadowLift)
        let hasShadow = shadowF > 1e-4
        let hiProtF = Float(highlightProtect)
        let hasHiProt = hiProtF > 1e-4
        let vigF = Float(vignette)
        let hasVig = vigF > 1e-4
        let grainF = Float(grain)
        let hasGrain = grainF > 1e-4
        let lutEntry = (lut != nil && lutMix > 1e-4) ? Self.loadBundledCubeLUTData(lut!) : nil
        let mixF = Float(lutMix)
        let invW = 1.0 / Float(max(1, w - 1))
        let invH = 1.0 / Float(max(1, h - 1))

        func processBuffer(_ cubePtr: UnsafePointer<Float>?, _ dim: Int) {
            let maxIdx = Float(max(1, dim - 1))
            let strideG = dim * 4
            let strideB = dim * dim * 4
            let inv255: Float = 1.0 / 255.0
            var rng = ArtboardMaskGeometry.XorShift32(seed: 4109)

            pixels.withUnsafeMutableBufferPointer { buf in
                guard let base = buf.baseAddress else { return }
                var offset = 0
                let end = totalPixels * 4
                var pxIndex = 0
                while offset < end {
                    let a = base[offset &+ 3]
                    if a == 0 {
                        offset &+= 4
                        pxIndex &+= 1
                        continue
                    }
                    let invA: Float = a == 255 ? inv255 : (1.0 / Float(a))
                    var r = Float(base[offset]) * invA
                    var g = Float(base[offset &+ 1]) * invA
                    var b = Float(base[offset &+ 2]) * invA

                    if hasShadow {
                        let yLum: Float = 0.229 * r + 0.692 * g + 0.079 * b
                        let darkWeight = (1.0 - yLum) * (1.0 - yLum)
                        let boost = shadowF * 0.26 * darkWeight
                        let toe = shadowF >= 0.25 ? (0.014 + 0.048 * shadowF) * darkWeight : 0
                        r = min(1.0, r + boost * (0.25 + r) + toe)
                        g = min(1.0, g + boost * (0.25 + g) + toe)
                        b = min(1.0, b + boost * (0.25 + b) + toe)
                    }
                    if hasHiProt {
                        @inline(__always) func protectHi(_ c: Float) -> Float {
                            if c <= 0.65 { return c }
                            let t = (c - 0.65) / 0.35
                            return c - hiProtF * 0.14 * t * t
                        }
                        r = protectHi(r); g = protectHi(g); b = protectHi(b)
                    }
                    if hasExp {
                        r *= expMul; g *= expMul; b *= expMul
                    }
                    if hasWB {
                        r += tempShift
                        b -= tempShift
                        g -= tintShift
                    }
                    if hasSatCon {
                        let y: Float = 0.229 * r + 0.692 * g + 0.079 * b
                        r = y + (r - y) * satF
                        g = y + (g - y) * satF
                        b = y + (b - y) * satF
                        r = 0.5 + (r - 0.5) * conF
                        g = 0.5 + (g - 0.5) * conF
                        b = 0.5 + (b - 0.5) * conF
                    }

                    r = min(1.0, max(0.0, r))
                    g = min(1.0, max(0.0, g))
                    b = min(1.0, max(0.0, b))

                    if let cp = cubePtr, dim >= 2 {
                        let rf = r * maxIdx
                        let gf = g * maxIdx
                        let bf = b * maxIdx
                        let r0 = min(dim - 2, max(0, Int(rf)))
                        let g0 = min(dim - 2, max(0, Int(gf)))
                        let b0 = min(dim - 2, max(0, Int(bf)))
                        let dr = rf - Float(r0)
                        let dg = gf - Float(g0)
                        let db = bf - Float(b0)

                        let i000 = b0 * strideB + g0 * strideG + r0 * 4
                        let i100 = i000 + 4
                        let i010 = i000 + strideG
                        let i110 = i010 + 4
                        let i001 = i000 + strideB
                        let i101 = i001 + 4
                        let i011 = i001 + strideG
                        let i111 = i011 + 4

                        let w000 = (1 - dr) * (1 - dg) * (1 - db)
                        let w100 = dr * (1 - dg) * (1 - db)
                        let w010 = (1 - dr) * dg * (1 - db)
                        let w110 = dr * dg * (1 - db)
                        let w001 = (1 - dr) * (1 - dg) * db
                        let w101 = dr * (1 - dg) * db
                        let w011 = (1 - dr) * dg * db
                        let w111 = dr * dg * db

                        let lr = cp[i000] * w000 + cp[i100] * w100 + cp[i010] * w010 + cp[i110] * w110
                            + cp[i001] * w001 + cp[i101] * w101 + cp[i011] * w011 + cp[i111] * w111
                        let lg = cp[i000 + 1] * w000 + cp[i100 + 1] * w100 + cp[i010 + 1] * w010 + cp[i110 + 1] * w110
                            + cp[i001 + 1] * w001 + cp[i101 + 1] * w101 + cp[i011 + 1] * w011 + cp[i111 + 1] * w111
                        let lb = cp[i000 + 2] * w000 + cp[i100 + 2] * w100 + cp[i010 + 2] * w010 + cp[i110 + 2] * w110
                            + cp[i001 + 2] * w001 + cp[i101 + 2] * w101 + cp[i011 + 2] * w011 + cp[i111 + 2] * w111

                        r = r + (lr - r) * mixF
                        g = g + (lg - g) * mixF
                        b = b + (lb - b) * mixF
                    }

                    if hasAgX {
                        @inline(__always) func roll(_ cIn: Float) -> Float {
                            var c = cIn
                            if c > 0.85 {
                                let t = (c - 0.85) / 0.15
                                c -= agxF * 0.042 * t * t
                            }
                            return min(1.0, max(0.0, c))
                        }
                        r = roll(r)
                        g = roll(g)
                        b = roll(b)
                    }

                    if hasVig {
                        let px = Float(pxIndex % w) * invW - 0.5
                        let py = Float(pxIndex / w) * invH - 0.5
                        let dist2 = (px * px + py * py) * 2.0
                        let atten = max(0.84, 1.0 - vigF * dist2)
                        r *= atten; g *= atten; b *= atten
                    }

                    if hasGrain {
                        let yLum = 0.229 * r + 0.692 * g + 0.079 * b
                        let weight = 4.0 * yLum * (1.0 - yLum)
                        let noise = Float(rng.nextUnit() - 0.5) * grainF * 0.14 * weight
                        r = min(1.0, max(0.0, r + noise))
                        g = min(1.0, max(0.0, g + noise))
                        b = min(1.0, max(0.0, b + noise))
                    }

                    if hasFade {
                        let slope = 1.0 - fadeF
                        let bias = fadeF * 0.90
                        r = r * slope + bias
                        g = g * slope + bias
                        b = b * slope + bias
                    }

                    let scaleA = Float(a)
                    base[offset] = UInt8(min(255, max(0, Int((r * scaleA).rounded()))))
                    base[offset &+ 1] = UInt8(min(255, max(0, Int((g * scaleA).rounded()))))
                    base[offset &+ 2] = UInt8(min(255, max(0, Int((b * scaleA).rounded()))))
                    offset &+= 4
                    pxIndex &+= 1
                }
            }
        }

        if let entry = lutEntry {
            entry.data.withUnsafeBytes { raw in
                let ptr = raw.bindMemory(to: Float.self).baseAddress
                processBuffer(ptr, entry.dimension)
            }
        } else {
            processBuffer(nil, 0)
        }
        return ctx.makeImage()
    }

    /// Generates a deterministic 256x256 Gaussian-clumped dual-scale organic silver halide grain tile
    /// (radius ~0.75px dye-cloud convolution + 12% subtle chroma micro-jitter) centered at 0.5 for `.softLight`.
    private func silverHalideSoftLightTile(intensity: Double, seed: Int) -> CGImage? {
        let clamped = max(0.0, min(1.0, intensity))
        let key = "silverClumpedV2|\(String(format: "%.2f", clamped))|\(seed)"
        cacheLock.lock()
        if let cached = textureTileCache[key] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let size = 256
        var rawLuma = [Double](repeating: 0, count: size * size)
        var rawChromaR = [Double](repeating: 0, count: size * size)
        var rawChromaB = [Double](repeating: 0, count: size * size)
        var rng = ArtboardMaskGeometry.XorShift32(seed: seed + 7919)

        for i in 0..<(size * size) {
            rawLuma[i] = (rng.nextUnit() + rng.nextUnit()) * 0.5 - 0.5
            rawChromaR[i] = (rng.nextUnit() - 0.5)
            rawChromaB[i] = (rng.nextUnit() - 0.5)
        }

        // 3x3 wrap-around Gaussian kernel (approximating radius = 0.75px dye-cloud clumping)
        // blended 70% clumped grain + 30% crisp micro-grain for dual-scale 35mm texture.
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let amp = clamped * 48.0
        let chromaRatio = 0.12

        for y in 0..<size {
            let ym1 = (y == 0 ? size - 1 : y - 1) * size
            let y0 = y * size
            let yp1 = (y == size - 1 ? 0 : y + 1) * size
            for x in 0..<size {
                let xm1 = (x == 0 ? size - 1 : x - 1)
                let xp1 = (x == size - 1 ? 0 : x + 1)
                let c = rawLuma[y0 + x]
                let clumped = (
                    rawLuma[ym1 + xm1] + 2.0 * rawLuma[ym1 + x] + rawLuma[ym1 + xp1] +
                    2.0 * rawLuma[y0 + xm1] + 4.0 * c + 2.0 * rawLuma[y0 + xp1] +
                    rawLuma[yp1 + xm1] + 2.0 * rawLuma[yp1 + x] + rawLuma[yp1 + xp1]
                ) / 16.0
                let dual = clumped * 0.72 + c * 0.28
                let baseDelta = dual * amp * 2.25
                let dr = rawChromaR[y0 + x] * amp * chromaRatio
                let db = rawChromaB[y0 + x] * amp * chromaRatio
                let dg = -(dr + db) * 0.35

                let idx = (y0 + x) * 4
                pixels[idx] = UInt8(max(0, min(255, Int((128.0 + baseDelta + dr).rounded()))))
                pixels[idx + 1] = UInt8(max(0, min(255, Int((128.0 + baseDelta + dg).rounded()))))
                pixels[idx + 2] = UInt8(max(0, min(255, Int((128.0 + baseDelta + db).rounded()))))
                pixels[idx + 3] = 255
            }
        }

        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: p3ColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let tile = ctx.makeImage() else {
            return nil
        }

        cacheLock.lock()
        textureTileCache[key] = tile
        cacheLock.unlock()
        return tile
    }

    // MARK: - Deterministic Procedural Textures (paperFiber, newsprint, filmGrain, halftone, linen)

    private func renderCanvasTextures(
        layer: ArtboardTextureLayer,
        in ctx: CGContext,
        canvasRect: CGRect,
        state: RenderContext
    ) {
        let textures = (state.doc.designSystem.textures ?? []).filter { $0.layer == layer }
        guard !textures.isEmpty else { return }

        if layer == .over {
            // Non-grain textures (paperFiber/linen/newsprint/halftone) punch out photo windows so paper stays off photos.
            let nonGrain = textures.filter { $0.kind != .filmGrain }
            if !nonGrain.isEmpty {
                ctx.saveGState()
                let maskPath = CGMutablePath()
                maskPath.addRect(canvasRect)
                appendAllPhotoWindows(nodes: state.doc.nodes, parentTransform: .identity, to: maskPath)
                ctx.addPath(maskPath)
                ctx.clip(using: .evenOdd)
                ctx.setBlendMode(.multiply)
                for tex in nonGrain {
                    drawTexture(tex.asNodeTexture, in: canvasRect, context: ctx, state: state)
                }
                ctx.restoreGState()
            }

            // Real silver-halide `filmGrain` is UNBOUND from photo-window punch-out:
            // it lands naturally onto photo pixels with SoftLight luminance weighting while keeping paper clean!
            let grainTextures = textures.filter { $0.kind == .filmGrain }
            if !grainTextures.isEmpty {
                let photoWindows = CGMutablePath()
                appendAllPhotoWindows(nodes: state.doc.nodes, parentTransform: .identity, to: photoWindows)
                if !photoWindows.isEmpty {
                    ctx.saveGState()
                    ctx.addPath(photoWindows)
                    ctx.clip()
                    ctx.setBlendMode(.softLight)
                    for tex in grainTextures {
                        if let tile = silverHalideSoftLightTile(intensity: tex.intensity, seed: tex.seed ?? 17) {
                            let tileW = CGFloat(tile.width)
                            let tileH = CGFloat(tile.height)
                            var y = canvasRect.minY
                            while y < canvasRect.maxY {
                                var x = canvasRect.minX
                                while x < canvasRect.maxX {
                                    ctx.draw(tile, in: CGRect(x: x, y: y, width: tileW, height: tileH))
                                    x += tileW
                                }
                                y += tileH
                            }
                        }
                    }
                    ctx.restoreGState()
                }
            }
            return
        }

        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setBlendMode(.multiply)
        for tex in textures {
            drawTexture(tex.asNodeTexture, in: canvasRect, context: ctx, state: state)
        }
    }

    private func appendAllPhotoWindows(
        nodes: [ArtboardNode],
        parentTransform: CGAffineTransform,
        to path: CGMutablePath
    ) {
        for node in nodes {
            switch node {
            case .group(let g):
                let local = CGAffineTransform.identity
                    .translatedBy(x: CGFloat(g.x ?? 0), y: CGFloat(g.y ?? 0))
                    .rotated(by: CGFloat((g.rotate ?? 0) * .pi / 180.0))
                    .scaledBy(x: CGFloat(g.scale ?? 1.0), y: CGFloat(g.scale ?? 1.0))
                appendAllPhotoWindows(nodes: g.children, parentTransform: local.concatenating(parentTransform), to: path)
            case .photo(let p):
                if p.role == .decor && (p.grade?.atmosphericBlurRadius ?? 0) > 1.0 {
                    continue
                }
                var t = parentTransform
                if let deg = p.rotate, abs(deg) > 1e-6 {
                    let cx = CGFloat(p.x + p.w * 0.5)
                    let cy = CGFloat(p.y + p.h * 0.5)
                    let rot = CGAffineTransform.identity
                        .translatedBy(x: cx, y: cy)
                        .rotated(by: CGFloat(deg * .pi / 180.0))
                        .translatedBy(x: -cx, y: -cy)
                    t = rot.concatenating(t)
                }
                let winPath = ArtboardMaskGeometry.windowCGPath(for: p)
                path.addPath(winPath, transform: t)
            default:
                break
            }
        }
    }

    private func drawTexture(
        _ texture: ArtboardTexture,
        in rect: CGRect,
        context ctx: CGContext,
        state: RenderContext
    ) {
        let intensity = max(0, min(1, texture.intensity))
        guard intensity > 0.005 else { return }

        let defaultHex: String
        switch texture.kind {
        case .paperFiber: defaultHex = "#6B5A3E"
        case .newsprint: defaultHex = "#3A3222"
        case .filmGrain: defaultHex = "#000000"
        case .halftone: defaultHex = "#1A1A1A"
        case .linen: defaultHex = "#5A4C38"
        }
        let tintColor = state.doc.designSystem.resolveSolidColor(texture.color ?? defaultHex)

        switch texture.kind {
        case .linen:
            let step = max(3.0, CGFloat(texture.scale ?? 5.0))
            ctx.saveGState()
            ctx.setStrokeColor(tintColor.withAlpha(intensity * 0.35).cgColor)
            ctx.setLineWidth(0.8)
            var x = floor(rect.minX / step) * step
            while x <= rect.maxX {
                ctx.move(to: CGPoint(x: x, y: rect.minY))
                ctx.addLine(to: CGPoint(x: x, y: rect.maxY))
                x += step
            }
            var y = floor(rect.minY / step) * step
            while y <= rect.maxY {
                ctx.move(to: CGPoint(x: rect.minX, y: y))
                ctx.addLine(to: CGPoint(x: rect.maxX, y: y))
                y += step
            }
            ctx.strokePath()
            ctx.restoreGState()

        case .halftone:
            let step = max(4.0, CGFloat(texture.scale ?? 8.0))
            let radius = step * 0.28
            ctx.saveGState()
            ctx.setFillColor(tintColor.withAlpha(intensity * 0.75).cgColor)
            // 45-degree rotated dot screen grid covering rect
            let diag = hypot(rect.width, rect.height)
            let cx = rect.midX
            let cy = rect.midY
            ctx.translateBy(x: cx, y: cy)
            ctx.rotate(by: .pi * 0.25)
            let half = diag * 0.55
            var gx = -half
            while gx <= half {
                var gy = -half
                while gy <= half {
                    ctx.addEllipse(in: CGRect(x: gx - radius, y: gy - radius, width: radius * 2, height: radius * 2))
                    gy += step
                }
                gx += step
            }
            ctx.fillPath()
            ctx.restoreGState()

        case .paperFiber, .newsprint, .filmGrain:
            let seed = texture.seed ?? 3
            guard let tile = proceduralNoiseTile(kind: texture.kind, color: tintColor, intensity: intensity, seed: seed) else {
                return
            }
            let tileW = CGFloat(tile.width)
            let tileH = CGFloat(tile.height)
            ctx.saveGState()
            var y = rect.minY
            while y < rect.maxY {
                var x = rect.minX
                while x < rect.maxX {
                    ctx.draw(tile, in: CGRect(x: x, y: y, width: tileW, height: tileH))
                    x += tileW
                }
                y += tileH
            }
            ctx.restoreGState()
        }
    }

    /// Generates a deterministic 256x256 RGBA tile for paperFiber / newsprint / filmGrain.
    private func proceduralNoiseTile(
        kind: ArtboardTextureKind,
        color: ArtboardColor,
        intensity: Double,
        seed: Int
    ) -> CGImage? {
        let key = "\(kind.rawValue)|\(color.cssString)|\(String(format: "%.2f", intensity))|\(seed)"
        cacheLock.lock()
        if let cached = textureTileCache[key] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let size = 256
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        var rng = ArtboardMaskGeometry.XorShift32(seed: seed + 1337)

        let rU8 = UInt8(max(0, min(255, (color.r * 255).rounded())))
        let gU8 = UInt8(max(0, min(255, (color.g * 255).rounded())))
        let bU8 = UInt8(max(0, min(255, (color.b * 255).rounded())))

        switch kind {
        case .filmGrain:
            let maxA = intensity * 0.24
            for i in 0..<(size * size) {
                let v = rng.nextUnit()
                let a = UInt8(max(0, min(255, (v * maxA * 255).rounded())))
                let idx = i * 4
                pixels[idx] = UInt8((Int(rU8) * Int(a)) / 255)
                pixels[idx + 1] = UInt8((Int(gU8) * Int(a)) / 255)
                pixels[idx + 2] = UInt8((Int(bU8) * Int(a)) / 255)
                pixels[idx + 3] = a
            }

        case .paperFiber:
            // Fine-art archival warm cotton paper: dual-axis woven fibers + subtle low-frequency felt tooth
            // Subtle enough to stay luminous and clean, yet genuinely tactile at 1:1 inspection.
            let gN = 32
            var tooth = [Double](repeating: 0, count: gN * gN)
            for i in 0..<tooth.count { tooth[i] = rng.nextUnit() }
            let baseA = intensity * 0.24
            for y in 0..<size {
                let rowBias = rng.nextUnit()
                var hStreak = rng.nextUnit()
                let fy = Double(y) / Double(size) * Double(gN)
                let y0 = Int(fy) % gN
                let y1 = (y0 + 1) % gN
                let ty = fy - floor(fy)
                for x in 0..<size {
                    if x % 9 == 0 { hStreak = rng.nextUnit() }
                    let fx = Double(x) / Double(size) * Double(gN)
                    let x0 = Int(fx) % gN
                    let x1 = (x0 + 1) % gN
                    let tx = fx - floor(fx)
                    let t00 = tooth[y0 * gN + x0]
                    let t10 = tooth[y0 * gN + x1]
                    let t01 = tooth[y1 * gN + x0]
                    let t11 = tooth[y1 * gN + x1]
                    let felt = (t00 * (1 - tx) + t10 * tx) * (1 - ty) + (t01 * (1 - tx) + t11 * tx) * ty
                    let fine = rng.nextUnit()
                    let val = 0.36 * hStreak + 0.30 * felt + 0.16 * rowBias + 0.18 * fine
                    let speck = (fine > 0.992) ? 0.22 : 0.0
                    let alphaF = max(0, (val - 0.30) * baseA * 2.1 + speck * baseA)
                    let a = UInt8(max(0, min(255, (alphaF * 255).rounded())))
                    let idx = (y * size + x) * 4
                    pixels[idx] = UInt8((Int(rU8) * Int(a)) / 255)
                    pixels[idx + 1] = UInt8((Int(gU8) * Int(a)) / 255)
                    pixels[idx + 2] = UInt8((Int(bU8) * Int(a)) / 255)
                    pixels[idx + 3] = a
                }
            }

        case .newsprint:
            // Two-scale blotches (16x16 low-freq grid bilinearly interpolated) + fine grain
            let gN = 16
            var coarse = [Double](repeating: 0, count: gN * gN)
            for i in 0..<coarse.count { coarse[i] = rng.nextUnit() }
            let scaleA = intensity * 0.22
            for y in 0..<size {
                let fy = Double(y) / Double(size) * Double(gN)
                let y0 = Int(fy) % gN
                let y1 = (y0 + 1) % gN
                let ty = fy - floor(fy)
                for x in 0..<size {
                    let fx = Double(x) / Double(size) * Double(gN)
                    let x0 = Int(fx) % gN
                    let x1 = (x0 + 1) % gN
                    let tx = fx - floor(fx)
                    let c00 = coarse[y0 * gN + x0]
                    let c10 = coarse[y0 * gN + x1]
                    let c01 = coarse[y1 * gN + x0]
                    let c11 = coarse[y1 * gN + x1]
                    let blotch = (c00 * (1 - tx) + c10 * tx) * (1 - ty) + (c01 * (1 - tx) + c11 * tx) * ty
                    let grain = rng.nextUnit()
                    let combined = max(0, (0.65 * blotch + 0.35 * grain) - 0.30)
                    let a = UInt8(max(0, min(255, (combined * scaleA * 1.8 * 255).rounded())))
                    let idx = (y * size + x) * 4
                    pixels[idx] = UInt8((Int(rU8) * Int(a)) / 255)
                    pixels[idx + 1] = UInt8((Int(gU8) * Int(a)) / 255)
                    pixels[idx + 2] = UInt8((Int(bU8) * Int(a)) / 255)
                    pixels[idx + 3] = a
                }
            }

        default:
            return nil
        }

        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: p3ColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let tile = ctx.makeImage() else {
            return nil
        }

        cacheLock.lock()
        textureTileCache[key] = tile
        cacheLock.unlock()
        return tile
    }
}
