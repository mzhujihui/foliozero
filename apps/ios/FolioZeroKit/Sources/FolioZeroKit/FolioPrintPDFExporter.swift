import CoreGraphics
import Foundation
import ImageIO
import PDFKit

/// Pure on-device offline print-ready A5 PDF exporter (148×210mm TrimBox + 3mm full bleed -> 154×216mm MediaBox, 300dpi).
/// Embeds cover, interior pages (with seamless cross-spread spine bleed continuity), and colophon at 300dpi without any network call.
public enum FolioPrintPDFExporter {
    /// Standard PDF point scale (72 points per inch = 72 / 25.4 points per millimeter).
    public static let pointsPerMillimeter: CGFloat = 72.0 / 25.4
    /// Standard print resolution (300 dots per inch).
    public static let printDPI: CGFloat = 300.0

    public static let trimWidthMm: CGFloat = 148.0
    public static let trimHeightMm: CGFloat = 210.0
    public static let bleedMm: CGFloat = 3.0
    public static let mediaWidthMm: CGFloat = trimWidthMm + bleedMm * 2.0   // 154.0 mm
    public static let mediaHeightMm: CGFloat = trimHeightMm + bleedMm * 2.0 // 216.0 mm

    public static var mediaBoxPoints: CGRect {
        CGRect(
            x: 0,
            y: 0,
            width: mediaWidthMm * pointsPerMillimeter,
            height: mediaHeightMm * pointsPerMillimeter
        )
    }

    public static var trimBoxPoints: CGRect {
        let bleedPt = bleedMm * pointsPerMillimeter
        return CGRect(
            x: bleedPt,
            y: bleedPt,
            width: trimWidthMm * pointsPerMillimeter,
            height: trimHeightMm * pointsPerMillimeter
        )
    }

    public static var bleedBoxPoints: CGRect {
        mediaBoxPoints
    }

    /// 300dpi full-bleed pixel canvas dimensions (1819 × 2551 px).
    public static var pagePixelWidth: Int {
        Int((mediaWidthMm / 25.4 * printDPI).rounded())
    }

    public static var pagePixelHeight: Int {
        Int((mediaHeightMm / 25.4 * printDPI).rounded())
    }

    public struct ExportResult: Sendable, Equatable {
        public let fileURL: URL
        public let pageCount: Int
        public let mediaBoxPoints: CGRect
        public let trimBoxPoints: CGRect
        public let pagePixelWidth: Int
        public let pagePixelHeight: Int
        public let fileSizeBytes: Int64
        /// 1-based page numbers of any restrained blank paper liner pages inserted for verso/recto cross-spread alignment.
        public let insertedLinerPageNumbers: [Int]
        /// 1-based starting (left/verso) page numbers of every cross-spread pair in the emitted PDF (always even: 2, 4, 6...).
        public let crossSpreadStartPageNumbers: [Int]

        public init(
            fileURL: URL,
            pageCount: Int,
            mediaBoxPoints: CGRect,
            trimBoxPoints: CGRect,
            pagePixelWidth: Int,
            pagePixelHeight: Int,
            fileSizeBytes: Int64,
            insertedLinerPageNumbers: [Int] = [],
            crossSpreadStartPageNumbers: [Int] = []
        ) {
            self.fileURL = fileURL
            self.pageCount = pageCount
            self.mediaBoxPoints = mediaBoxPoints
            self.trimBoxPoints = trimBoxPoints
            self.pagePixelWidth = pagePixelWidth
            self.pagePixelHeight = pagePixelHeight
            self.fileSizeBytes = fileSizeBytes
            self.insertedLinerPageNumbers = insertedLinerPageNumbers
            self.crossSpreadStartPageNumbers = crossSpreadStartPageNumbers
        }
    }

    public enum ExportError: LocalizedError, Sendable {
        case noRenderablePages
        case contextCreationFailed
        case missingPhotoAsset(Int)
        case pageRenderFailed(Int)
        case verificationFailed(String)

        public var errorDescription: String? {
            switch self {
            case .noRenderablePages:
                return "当前作品没有可排印的页面，请确认照片已就绪。"
            case .contextCreationFailed:
                return "无法创建 A5 印刷 PDF 文档上下文，请重试。"
            case .missingPhotoAsset(let pageNumber):
                return "第 \(pageNumber) 页存在缺失或无法解码的原图，已中止导出 A5 印刷 PDF。"
            case .pageRenderFailed(let pageNumber):
                return "第 \(pageNumber) 页在 300dpi 严格排版时渲染失败，已中止导出。"
            case .verificationFailed(let reason):
                return "A5 印刷 PDF 写盘回读校验失败：\(reason)"
            }
        }
    }

    enum ImpositionPageEntry: Equatable {
        case editorial(outputIndex: Int, spreadPartnerOutputIndex: Int?, isLeftSpread: Bool)
        case paperLiner(backgroundHex: String?)
    }

    struct ImpositionPlan: Equatable {
        let entries: [ImpositionPageEntry]
        let insertedLinerPageNumbers: [Int]
        let crossSpreadStartPageNumbers: [Int]
    }

    // MARK: - Public Entry Point

    /// Generates a print-ready A5 (148×210mm + 3mm bleed, 300dpi) PDF completely offline.
    public static func exportA5PrintPDF(
        from snapshot: FolioSnapshot,
        outputURL: URL? = nil,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) throws -> ExportResult {
        _ = ArtboardFontRegistry.ensureBundledFontsRegistered()

        let pageOutputs = try resolvePrintableOutputs(
            from: snapshot,
            assetStore: assetStore,
            imageProvider: imageProvider
        )
        let issueSlug = (snapshot.issueNumber.map { String(format: "no%03d", $0) }) ?? "edition"
        let issueText = snapshot.formattedIssueNumber
        let titleText: String = {
            let custom = snapshot.resolvedArtboardDraft().customTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !custom.isEmpty { return custom }
            let anchor = snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !anchor.isEmpty { return anchor }
            return snapshot.title.isEmpty ? "FolioZero Print Edition" : snapshot.title
        }()

        return try exportA5PrintPDF(
            fromOutputs: pageOutputs,
            titleText: titleText,
            issueText: issueText,
            issueSlug: issueSlug,
            outputURL: outputURL,
            assetStore: assetStore,
            imageProvider: imageProvider
        )
    }

    /// Plans pre-press codex imposition so every cross-spread pair opens on facing verso (even) + recto (odd) pages.
    /// Inserts a restrained matching paper liner page whenever a cross-spread would otherwise start on an odd page.
    static func planImposition(from pageOutputs: [RealPhotoArtboardOutput]) -> ImpositionPlan {
        let items = RealPhotoArtboardEngine.buildContactSheetItems(from: pageOutputs)
        let defaultPaperHex = pageOutputs.first?.document.designSystem.palette["bg"]
            ?? pageOutputs.first?.document.designSystem.palette["paper"]

        var entries: [ImpositionPageEntry] = []
        var insertedLiners: [Int] = []
        var spreadStarts: [Int] = []

        for item in items {
            switch item {
            case .singlePage(let pageIdx, _, _, _):
                entries.append(.editorial(outputIndex: pageIdx, spreadPartnerOutputIndex: nil, isLeftSpread: false))

            case .crossSpreadPair(let leftIdx, let rightIdx, _):
                let nextPageNumber = entries.count + 1 // 1-based PDF page number
                if nextPageNumber % 2 == 1 {
                    let spreadPaperHex = pageOutputs[leftIdx].document.designSystem.palette["bg"]
                        ?? pageOutputs[leftIdx].document.designSystem.palette["paper"]
                        ?? defaultPaperHex
                    entries.append(.paperLiner(backgroundHex: spreadPaperHex))
                    insertedLiners.append(entries.count)
                }
                let leftPageNumber = entries.count + 1
                spreadStarts.append(leftPageNumber)
                entries.append(.editorial(outputIndex: leftIdx, spreadPartnerOutputIndex: rightIdx, isLeftSpread: true))
                entries.append(.editorial(outputIndex: rightIdx, spreadPartnerOutputIndex: leftIdx, isLeftSpread: false))
            }
        }

        return ImpositionPlan(
            entries: entries,
            insertedLinerPageNumbers: insertedLiners,
            crossSpreadStartPageNumbers: spreadStarts
        )
    }

    /// Core pre-press imposition, strict 300dpi rendering, and post-write PDFDocument verification pipeline.
    static func exportA5PrintPDF(
        fromOutputs pageOutputs: [RealPhotoArtboardOutput],
        titleText: String,
        issueText: String,
        issueSlug: String,
        outputURL: URL? = nil,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) throws -> ExportResult {
        _ = ArtboardFontRegistry.ensureBundledFontsRegistered()
        guard !pageOutputs.isEmpty else {
            throw ExportError.noRenderablePages
        }

        let plan = planImposition(from: pageOutputs)
        guard !plan.entries.isEmpty else {
            throw ExportError.noRenderablePages
        }

        let destinationURL: URL
        let createdTempDir: URL?
        if let outputURL {
            try FileManager.default.createDirectory(
                at: outputURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: outputURL.path) {
                try FileManager.default.removeItem(at: outputURL)
            }
            destinationURL = outputURL
            createdTempDir = nil
        } else {
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("FolioZeroExports", isDirectory: true)
                .appendingPathComponent("PrintPDF-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            destinationURL = dir.appendingPathComponent("foliozero-a5-bleed-\(issueSlug).pdf")
            createdTempDir = dir
        }

        func cleanupArtifacts() {
            try? FileManager.default.removeItem(at: destinationURL)
            if let createdTempDir {
                try? FileManager.default.removeItem(at: createdTempDir)
            }
        }

        var mediaBox = mediaBoxPoints
        let auxiliaryInfo: [CFString: Any] = [
            kCGPDFContextTitle: "\(titleText) (\(issueText))",
            kCGPDFContextAuthor: "FolioZero",
            kCGPDFContextCreator: "FolioZero On-Device Print Engine (300dpi A5 + 3mm Bleed)",
            kCGPDFContextSubject: "A5 148x210mm TrimBox / 154x216mm MediaBox (+3mm Bleed) · 0 Bytes Off-Device",
        ]

        guard let pdfContext = CGContext(
            destinationURL as CFURL,
            mediaBox: &mediaBox,
            auxiliaryInfo as CFDictionary
        ) else {
            cleanupArtifacts()
            throw ExportError.contextCreationFailed
        }

        // Render & write each imposed page inside an autoreleasepool to keep peak memory bounded at 300dpi.
        // For paired cross-spreads, temporarily hold left+right raw CGImages only while emitting the pair.
        var cachedPairImage: [Int: CGImage] = [:]
        let renderScale = 1.52 // 1200 * 1.52 = 1824 px wide (>= 1819 px @ 300dpi)
        var pdfClosed = false

        do {
            for (pdfIdx, entry) in plan.entries.enumerated() {
                let pageNumber = pdfIdx + 1

                let plateCG: CGImage = try autoreleasepool {
                    switch entry {
                    case .paperLiner(let bgHex):
                        guard let linerCG = composePaperLiner300DPIPlate(backgroundHex: bgHex) else {
                            throw ExportError.pageRenderFailed(pageNumber)
                        }
                        return linerCG

                    case .editorial(let outputIdx, let partnerOutputIdx, let isLeftSpread):
                        let output = pageOutputs[outputIdx]
                        let rawPage: CGImage
                        if let existing = cachedPairImage[outputIdx] {
                            rawPage = existing
                        } else {
                            let cg = try renderPageCGImageStrict(
                                output: output,
                                pageNumber: pageNumber,
                                scale: renderScale,
                                assetStore: assetStore,
                                imageProvider: imageProvider
                            )
                            rawPage = cg
                            if partnerOutputIdx != nil && isLeftSpread {
                                cachedPairImage[outputIdx] = cg
                            }
                        }

                        // Fetch partner page image if this page belongs to a cross-spread pair so 3mm spine bleed is pixel-true
                        var partnerRawCG: CGImage?
                        if let partnerIdx = partnerOutputIdx {
                            if let cached = cachedPairImage[partnerIdx] {
                                partnerRawCG = cached
                            } else if partnerIdx < pageOutputs.count {
                                let partnerPageNum = isLeftSpread ? (pageNumber + 1) : max(1, pageNumber - 1)
                                let renderedPartner = try renderPageCGImageStrict(
                                    output: pageOutputs[partnerIdx],
                                    pageNumber: partnerPageNum,
                                    scale: renderScale,
                                    assetStore: assetStore,
                                    imageProvider: imageProvider
                                )
                                cachedPairImage[partnerIdx] = renderedPartner
                                partnerRawCG = renderedPartner
                            }
                        }

                        let bgHex = output.document.designSystem.palette["bg"]
                            ?? output.document.designSystem.palette["paper"]
                        guard let composed = composeA5FullBleed300DPIPlate(
                            pageImage: rawPage,
                            backgroundHex: bgHex,
                            spreadInfo: partnerOutputIdx != nil
                                ? (isLeft: isLeftSpread, partnerImage: partnerRawCG)
                                : nil
                        ) else {
                            throw ExportError.pageRenderFailed(pageNumber)
                        }

                        // Release paired cache immediately once right page completes
                        if let partnerIdx = partnerOutputIdx, !isLeftSpread {
                            cachedPairImage.removeValue(forKey: partnerIdx)
                            cachedPairImage.removeValue(forKey: outputIdx)
                        }

                        return composed
                    }
                }

                var pageMediaBox = mediaBoxPoints
                var pageBleedBox = bleedBoxPoints
                var pageTrimBox = trimBoxPoints
                let pageInfo: [CFString: Any] = [
                    kCGPDFContextMediaBox: Data(bytes: &pageMediaBox, count: MemoryLayout<CGRect>.size),
                    kCGPDFContextBleedBox: Data(bytes: &pageBleedBox, count: MemoryLayout<CGRect>.size),
                    kCGPDFContextTrimBox: Data(bytes: &pageTrimBox, count: MemoryLayout<CGRect>.size),
                ]

                pdfContext.beginPDFPage(pageInfo as CFDictionary)
                pdfContext.interpolationQuality = .high
                pdfContext.draw(plateCG, in: mediaBoxPoints)
                pdfContext.endPDFPage()
            }

            pdfContext.closePDF()
            pdfClosed = true
        } catch {
            if !pdfClosed {
                pdfContext.closePDF()
            }
            cleanupArtifacts()
            throw error
        }

        // Post-write readback verification via PDFKit: guarantee document opens cleanly and matches exact page count
        let expectedPageCount = plan.entries.count
        guard let verifiedPDF = PDFDocument(url: destinationURL) else {
            cleanupArtifacts()
            throw ExportError.verificationFailed("生成的 PDF 文件无法被 PDFKit 正常读取")
        }
        guard verifiedPDF.pageCount == expectedPageCount else {
            let actualCount = verifiedPDF.pageCount
            cleanupArtifacts()
            throw ExportError.verificationFailed("预期 \(expectedPageCount) 页，回读得到 \(actualCount) 页")
        }
        for pageIndex in 0..<expectedPageCount {
            guard verifiedPDF.page(at: pageIndex) != nil else {
                cleanupArtifacts()
                throw ExportError.verificationFailed("第 \(pageIndex + 1) 页回读损坏")
            }
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: destinationURL.path)
        let sizeBytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        guard sizeBytes > 0 else {
            cleanupArtifacts()
            throw ExportError.verificationFailed("PDF 文件大小为 0 字节")
        }

        return ExportResult(
            fileURL: destinationURL,
            pageCount: expectedPageCount,
            mediaBoxPoints: mediaBoxPoints,
            trimBoxPoints: trimBoxPoints,
            pagePixelWidth: pagePixelWidth,
            pagePixelHeight: pagePixelHeight,
            fileSizeBytes: sizeBytes,
            insertedLinerPageNumbers: plan.insertedLinerPageNumbers,
            crossSpreadStartPageNumbers: plan.crossSpreadStartPageNumbers
        )
    }

    // MARK: - Printable Page Resolution

    static func resolvePrintableOutputs(
        from snapshot: FolioSnapshot,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) throws -> [RealPhotoArtboardOutput] {
        let resolved = RealPhotoArtboardEngine.resolvePublishScopedOutputs(
            from: snapshot,
            assetStore: assetStore,
            imageProvider: imageProvider
        )
        guard !resolved.outputs.isEmpty else {
            throw ExportError.noRenderablePages
        }
        return resolved.outputs
    }

    private static func renderPageCGImageStrict(
        output: RealPhotoArtboardOutput,
        pageNumber: Int,
        scale: Double,
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) throws -> CGImage {
        let missingPhoto = hasMissingOrUndecodablePhoto(
            in: output.document.nodes,
            assetStore: assetStore,
            imageProvider: imageProvider
        )
        if missingPhoto {
            throw ExportError.missingPhotoAsset(pageNumber)
        }

        let (cg, report) = RealPhotoArtboardEngine.render(
            output: output,
            scale: scale,
            strict: true,
            assetStore: assetStore,
            imageProvider: imageProvider
        )
        guard let cg else {
            throw ExportError.missingPhotoAsset(pageNumber)
        }
        guard report.unresolvedViolations.isEmpty else {
            throw ExportError.pageRenderFailed(pageNumber)
        }
        return cg
    }

    private static func hasMissingOrUndecodablePhoto(
        in nodes: [ArtboardNode],
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) -> Bool {
        for node in nodes {
            switch node {
            case .photo(let photoNode):
                if let customProvider = imageProvider {
                    if customProvider(photoNode.asset) == nil {
                        return true
                    }
                } else if assetStore.loadDownsampledCGImage(for: photoNode.asset, tier: .export) == nil {
                    return true
                }
            case .group(let groupNode):
                if hasMissingOrUndecodablePhoto(in: groupNode.children, assetStore: assetStore, imageProvider: imageProvider) {
                    return true
                }
            default:
                break
            }
        }
        return false
    }

    /// Composes a restrained blank archival paper liner plate (1819×2551 px @ 300dpi) matching the book's paper stock
    /// so double-sided printing aligns every cross-spread onto facing verso (even) + recto (odd) pages.
    private static func composePaperLiner300DPIPlate(backgroundHex: String?) -> CGImage? {
        let totalW = pagePixelWidth
        let totalH = pagePixelHeight
        let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: totalW,
            height: totalH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let paperColor: CGColor = {
            if let hex = backgroundHex {
                let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                if cleaned.count == 6, let val = UInt64(cleaned, radix: 16) {
                    let r = CGFloat((val & 0xFF0000) >> 16) / 255.0
                    let g = CGFloat((val & 0x00FF00) >> 8) / 255.0
                    let b = CGFloat(val & 0x0000FF) / 255.0
                    if let c = CGColor(colorSpace: colorSpace, components: [r, g, b, 1.0]) {
                        return c
                    }
                }
            }
            return CGColor(colorSpace: colorSpace, components: [0.953, 0.941, 0.914, 1.0])
                ?? CGColor(gray: 0.95, alpha: 1.0)
        }()

        ctx.setFillColor(paperColor)
        ctx.fill(CGRect(x: 0, y: 0, width: totalW, height: totalH))

        // Subtle deterministic cotton-paper tooth texture (restrained, ~1.8% opacity)
        let srgb = CGColorSpaceCreateDeviceRGB()
        let comps = paperColor.converted(to: srgb, intent: .defaultIntent, options: nil)?.components ?? [0.95, 0.94, 0.91, 1.0]
        let luminance = 0.2126 * comps[0] + 0.7152 * comps[1] + 0.0722 * comps[2]
        let isDarkPaper = luminance < 0.35
        let grainColor = isDarkPaper
            ? (CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.022]) ?? CGColor(gray: 1.0, alpha: 0.022))
            : (CGColor(colorSpace: colorSpace, components: [0.18, 0.16, 0.14, 0.018]) ?? CGColor(gray: 0.15, alpha: 0.018))
        ctx.setFillColor(grainColor)

        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        let dotCount = 2400
        for _ in 0..<dotCount {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let x = CGFloat((seed >> 33) % UInt64(totalW))
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let y = CGFloat((seed >> 33) % UInt64(totalH))
            let sz: CGFloat = ((seed & 3) == 0) ? 3.0 : 2.0
            ctx.fill(CGRect(x: x, y: y, width: sz, height: sz))
        }

        return ctx.makeImage()
    }

    // MARK: - 300dpi A5 Full-Bleed Plate Composer (1819 × 2551 px)

    /// Composes a 3:4 rendered editorial page onto an exact 154×216mm @ 300dpi (1819×2551px) plate:
    /// - Fills entire MediaBox with authentic paper background color (zero white gaps in 3mm bleed).
    /// - Places the 3:4 page centered vertically within the 148×210mm TrimBox so all typography & margins stay safely inside TrimBox.
    /// - Extends outer edge pixels seamlessly across the 3mm outer bleed zone.
    /// - For paired cross-spread pages, fills the 3mm spine bleed with real adjacent pixels from the opposite spread page!
    private static func composeA5FullBleed300DPIPlate(
        pageImage: CGImage,
        backgroundHex: String?,
        spreadInfo: (isLeft: Bool, partnerImage: CGImage?)?
    ) -> CGImage? {
        let totalW = pagePixelWidth
        let totalH = pagePixelHeight
        let bleedPx = (bleedMm / 25.4 * printDPI).rounded() // 35 px
        let trimW = CGFloat(totalW) - bleedPx * 2.0        // 1749 px
        let trimH = CGFloat(totalH) - bleedPx * 2.0        // 2481 px

        let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: totalW,
            height: totalH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high

        // 1. Fill full 154×216mm MediaBox with authentic page paper background color (zero white gaps in 3mm bleed)
        let paperCGColor = resolvePaperColor(hex: backgroundHex, fallbackImage: pageImage, colorSpace: colorSpace)
        ctx.setFillColor(paperCGColor)
        ctx.fill(CGRect(x: 0, y: 0, width: totalW, height: totalH))

        // 2. Detect full-bleed edge-to-edge photographic plates (no paper margin on top/bottom) vs editorial paper-margin pages
        let isFullBleedPhotoPlate = (spreadInfo == nil) && isFullBleedEdgeToEdgePlate(pageImage: pageImage, paperColor: paperCGColor)
        if isFullBleedPhotoPlate {
            // Scale cleanly to fill full 154×216mm MediaBox (+3mm bleed) with real photo pixels and zero edge smearing
            let srcW = CGFloat(pageImage.width)
            let srcH = CGFloat(pageImage.height)
            let scale = max(CGFloat(totalW) / max(1, srcW), CGFloat(totalH) / max(1, srcH))
            let drawW = (srcW * scale).rounded()
            let drawH = (srcH * scale).rounded()
            let drawX = ((CGFloat(totalW) - drawW) * 0.5).rounded()
            let drawY = ((CGFloat(totalH) - drawH) * 0.5).rounded()
            ctx.draw(pageImage, in: CGRect(x: drawX, y: drawY, width: drawW, height: drawH))
            return ctx.makeImage()
        }

        // 3. Editorial paper-margin page or Cross-Spread page:
        // Fit 3:4 page across TrimBox width (148mm = 1749px -> height ~2332px, centered cleanly inside 2481px TrimBox)
        let imgAspect = CGFloat(pageImage.width) / max(1.0, CGFloat(pageImage.height))
        let targetW = trimW
        let targetH = min(trimH, (targetW / max(0.25, imgAspect)).rounded())
        let targetX = bleedPx
        let targetY = ((CGFloat(totalH) - targetH) * 0.5).rounded()
        let contentRect = CGRect(x: targetX, y: targetY, width: targetW, height: targetH)

        // 4. Fill 3mm left/right bleeds:
        //    - Cross-spread spine edge inherits real adjacent 3mm pixels from opposite spread page;
        //    - Outer vertical edge extends the outermost 4px color strip across the 3mm bleed (e.g. terracotta color-field wings).
        let outerStripPx = max(2, min(6, pageImage.width / 300))
        if let spread = spreadInfo {
            if !spread.isLeft {
                // Right cross-spread page: spine bleed on left from Left page, outer bleed on right from own right edge
                if let leftPartner = spread.partnerImage {
                    let partnerBleedSrcW = max(1, Int((CGFloat(leftPartner.width) * (bleedPx / targetW)).rounded()))
                    let cropRect = CGRect(
                        x: max(0, leftPartner.width - partnerBleedSrcW),
                        y: 0,
                        width: min(leftPartner.width, partnerBleedSrcW),
                        height: leftPartner.height
                    )
                    if let slice = leftPartner.cropping(to: cropRect) {
                        ctx.draw(slice, in: CGRect(x: 0, y: targetY, width: bleedPx, height: targetH))
                    }
                }
                if let rightOuter = pageImage.cropping(to: CGRect(x: max(0, pageImage.width - outerStripPx), y: 0, width: outerStripPx, height: pageImage.height)) {
                    ctx.draw(rightOuter, in: CGRect(x: contentRect.maxX, y: targetY, width: CGFloat(totalW) - contentRect.maxX, height: targetH))
                }
            } else {
                // Left cross-spread page: outer bleed on left from own left edge, spine bleed on right from Right page
                if let leftOuter = pageImage.cropping(to: CGRect(x: 0, y: 0, width: outerStripPx, height: pageImage.height)) {
                    ctx.draw(leftOuter, in: CGRect(x: 0, y: targetY, width: bleedPx, height: targetH))
                }
                if let rightPartner = spread.partnerImage {
                    let partnerBleedSrcW = max(1, Int((CGFloat(rightPartner.width) * (bleedPx / targetW)).rounded()))
                    let cropRect = CGRect(
                        x: 0,
                        y: 0,
                        width: min(rightPartner.width, partnerBleedSrcW),
                        height: rightPartner.height
                    )
                    if let slice = rightPartner.cropping(to: cropRect) {
                        ctx.draw(slice, in: CGRect(x: contentRect.maxX, y: targetY, width: CGFloat(totalW) - contentRect.maxX, height: targetH))
                    }
                }
            }
        }

        // 5. Draw primary crisp 300dpi page image inside the TrimBox
        ctx.draw(pageImage, in: contentRect)

        return ctx.makeImage()
    }

    /// Samples a thin top & bottom scanline strip of the rendered page; returns true only when edge pixels
    /// diverge significantly from the flat paper color (indicating a genuine full-bleed photographic plate).
    private static func isFullBleedEdgeToEdgePlate(pageImage: CGImage, paperColor: CGColor) -> Bool {
        let sampleW = 48
        let sampleH = 48
        let srgb = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: sampleW * sampleH * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: sampleW,
            height: sampleH,
            bitsPerComponent: 8,
            bytesPerRow: sampleW * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return false
        }
        ctx.interpolationQuality = .low
        ctx.draw(pageImage, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))

        let convertedPaper = paperColor.converted(to: srgb, intent: .defaultIntent, options: nil)
        let comps = convertedPaper?.components ?? [0.95, 0.94, 0.91, 1.0]
        let pr = (comps.count >= 3 ? comps[0] : comps[0]) * 255.0
        let pg = (comps.count >= 3 ? comps[1] : comps[0]) * 255.0
        let pb = (comps.count >= 3 ? comps[2] : comps[0]) * 255.0

        func rowHasPhotoDetail(row: Int) -> Bool {
            var diffCount = 0
            for x in 2..<(sampleW - 2) {
                let off = (row * sampleW + x) * 4
                let dr = abs(CGFloat(pixels[off]) - pr)
                let dg = abs(CGFloat(pixels[off + 1]) - pg)
                let db = abs(CGFloat(pixels[off + 2]) - pb)
                if max(dr, max(dg, db)) > 26 {
                    diffCount += 1
                }
            }
            return Double(diffCount) / Double(sampleW - 4) > 0.55
        }

        return rowHasPhotoDetail(row: 0) && rowHasPhotoDetail(row: sampleH - 1)
    }

    private static func resolvePaperColor(
        hex: String?,
        fallbackImage: CGImage,
        colorSpace: CGColorSpace
    ) -> CGColor {
        if let hex {
            let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            if cleaned.count == 6, let val = UInt64(cleaned, radix: 16) {
                let r = CGFloat((val & 0xFF0000) >> 16) / 255.0
                let g = CGFloat((val & 0x00FF00) >> 8) / 255.0
                let b = CGFloat(val & 0x0000FF) / 255.0
                if let c = CGColor(colorSpace: colorSpace, components: [r, g, b, 1.0]) {
                    return c
                }
            }
        }

        // Fallback: sample top-left 1×1 pixel of the page image
        var pixel = [UInt8](repeating: 243, count: 4)
        let srgb = CGColorSpaceCreateDeviceRGB()
        if let sampleCtx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            sampleCtx.draw(fallbackImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return CGColor(
            colorSpace: colorSpace,
            components: [
                CGFloat(pixel[0]) / 255.0,
                CGFloat(pixel[1]) / 255.0,
                CGFloat(pixel[2]) / 255.0,
                1.0,
            ]
        ) ?? CGColor(gray: 0.95, alpha: 1.0)
    }
}
