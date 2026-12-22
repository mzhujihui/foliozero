import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

#if canImport(Metal)
import Metal
#endif

#if canImport(UIKit)
import UIKit
#endif

/// Single-instance Metal-backed CoreImage Darkroom Renderer & 2048px Editorial Poster Exporter.
public final class DarkroomRenderer: @unchecked Sendable {
    public static let shared = DarkroomRenderer()

    public let ciContext: CIContext
    public let usesMetal: Bool

    private init() {
        #if canImport(Metal)
        if let device = MTLCreateSystemDefaultDevice() {
            self.ciContext = CIContext(mtlDevice: device, options: [
                .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any,
                .cacheIntermediates: true,
                .useSoftwareRenderer: false,
            ])
            self.usesMetal = true
            return
        }
        #endif
        self.ciContext = CIContext(options: [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any,
            .cacheIntermediates: true,
        ])
        self.usesMetal = false
    }

    // MARK: - 60fps Real-Time CoreImage Grading Pipeline

    public func renderGradedCGImage(
        source: CGImage,
        grade: ManualGrade?
    ) -> CGImage {
        guard let grade, !grade.isNeutral else {
            return source
        }
        let clamped = GradingEngine.clampGrade(grade)
        var current = CIImage(cgImage: source)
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
            // Neutral 6500K shifted toward cooler (<6500) or warmer (>6500) film palette
            let targetKelvin = max(2500.0, min(11500.0, 6500.0 - Double(clamped.tempDeltaK) * 1.15))
            tempFilter.setValue(current, forKey: kCIInputImageKey)
            tempFilter.setValue(CIVector(x: 6500, y: 0), forKey: "inputNeutral")
            tempFilter.setValue(CIVector(x: CGFloat(targetKelvin), y: 0), forKey: "inputTargetNeutral")
            if let out = tempFilter.outputImage {
                current = out
            }
        }

        // 3. Contrast & restrained film saturation (CIColorControls)
        if abs(clamped.contrast) > 0.001 || clamped.fade > 0.001,
           let colorControls = CIFilter(name: "CIColorControls")
        {
            let contrastVal = 1.0 + clamped.contrast * 0.45
            let saturationVal = max(0.75, 1.0 - clamped.fade * 0.16)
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

        // 5. Organic 35mm Film Grain (CIRandomGenerator + Monochrome + SoftLight)
        if clamped.grain > 0.01,
           let random = CIFilter(name: "CIRandomGenerator")?.outputImage,
           let mono = CIFilter(name: "CIColorMonochrome"),
           let alphaMatrix = CIFilter(name: "CIColorMatrix"),
           let blend = CIFilter(name: "CISoftLightBlendMode")
        {
            let croppedNoise = random.cropped(to: extent)
            mono.setValue(croppedNoise, forKey: kCIInputImageKey)
            mono.setValue(CIColor(red: 0.5, green: 0.5, blue: 0.5), forKey: kCIInputColorKey)
            mono.setValue(1.0, forKey: kCIInputIntensityKey)

            if let grayNoise = mono.outputImage {
                let alpha = CGFloat(min(0.45, clamped.grain * 0.38))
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

        return ciContext.createCGImage(current, from: extent) ?? source
    }

    #if canImport(UIKit)
    public func renderGradedUIImage(
        for assetToken: String,
        grade: ManualGrade?,
        tier: AssetRenderTier = .display,
        assetStore: LocalAssetStore = .shared
    ) -> UIImage? {
        guard let source = assetStore.loadDownsampledCGImage(for: assetToken, tier: tier) else {
            return nil
        }
        let graded = renderGradedCGImage(source: source, grade: grade)
        return UIImage(cgImage: graded)
    }
    #endif

    // MARK: - 2048px Offline Editorial Long-Poster Compositor

    public struct ExportConfiguration: Sendable {
        public let title: String
        public let subtitle: String
        public let issueLabel: String
        public let editorialNote: String
        public let paletteHexes: [String]
        public let frames: [SemanticFrame]
        public let isDarkTheme: Bool

        public init(
            title: String,
            subtitle: String,
            issueLabel: String,
            editorialNote: String,
            paletteHexes: [String],
            frames: [SemanticFrame],
            isDarkTheme: Bool
        ) {
            self.title = title
            self.subtitle = subtitle
            self.issueLabel = issueLabel
            self.editorialNote = editorialNote
            self.paletteHexes = paletteHexes
            self.frames = frames
            self.isDarkTheme = isDarkTheme
        }
    }

    public struct ExportResult: Sendable {
        public let pngData: Data
        public let fileURL: URL
        public let pixelWidth: Int
        public let pixelHeight: Int
    }

    /// Renders a genuine 2048px-wide high-resolution editorial poster using CoreImage + CoreGraphics.
    public func exportEditorialPoster2048(
        config: ExportConfiguration,
        assetStore: LocalAssetStore = .shared
    ) throws -> ExportResult {
        let width = 2048
        let eligible = config.frames.filter { !$0.isCulled }
        let heroFrame = eligible.first
        let secondFrame = eligible.dropFirst().first
        let thirdFrame = eligible.dropFirst(2).first
        let filmFrames = Array(eligible.prefix(4))

        let margin: CGFloat = 96
        let contentWidth = CGFloat(width) - margin * 2
        let headerH: CGFloat = 150
        let heroH: CGFloat = 1280
        let paletteH: CGFloat = 136
        let splitH: CGFloat = (secondFrame != nil || thirdFrame != nil) ? 840 : 0
        let filmStripH: CGFloat = filmFrames.count > 1 ? 380 : 0
        let footerH: CGFloat = 140
        let spacing: CGFloat = 56

        let totalHeight = Int(
            headerH + heroH + spacing + paletteH
            + (splitH > 0 ? spacing + splitH : 0)
            + (filmStripH > 0 ? spacing + filmStripH : 0)
            + footerH
        )

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: totalHeight,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "FolioZero.Export", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate 2048px graphics context"])
        }

        // Flip to top-left origin for crisp editorial layout math
        ctx.translateBy(x: 0, y: CGFloat(totalHeight))
        ctx.scaleBy(x: 1, y: -1)

        // Background color: Darkroom Obsidian (#0A0A0B) or Gallery Warm Paper (#F6F4EF)
        let bgColor = config.isDarkTheme
            ? CGColor(red: 10/255, green: 10/255, blue: 11/255, alpha: 1)
            : CGColor(red: 246/255, green: 244/255, blue: 239/255, alpha: 1)
        let cardColor = config.isDarkTheme
            ? CGColor(red: 20/255, green: 20/255, blue: 22/255, alpha: 1)
            : CGColor(red: 1, green: 1, blue: 1, alpha: 1)
        let strokeColor = config.isDarkTheme
            ? CGColor(red: 1, green: 1, blue: 1, alpha: 0.12)
            : CGColor(red: 229/255, green: 224/255, blue: 214/255, alpha: 1)
        let accentGreen = CGColor(red: 52/255, green: 211/255, blue: 153/255, alpha: 1)

        ctx.setFillColor(bgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: totalHeight))

        // Header hairline & brand bar
        ctx.setFillColor(accentGreen)
        ctx.fillEllipse(in: CGRect(x: margin, y: 66, width: 18, height: 18))
        ctx.setStrokeColor(strokeColor)
        ctx.setLineWidth(2)
        ctx.move(to: CGPoint(x: margin, y: headerH - 24))
        ctx.addLine(to: CGPoint(x: CGFloat(width) - margin, y: headerH - 24))
        ctx.strokePath()

        var cursorY = headerH

        // 1. Hero Spread (2048px export tier + real CoreImage ManualGrade)
        let heroRect = CGRect(x: margin, y: cursorY, width: contentWidth, height: heroH)
        drawRoundedImage(
            in: ctx,
            rect: heroRect,
            radius: 40,
            frame: heroFrame,
            tier: .export,
            assetStore: assetStore,
            fallbackColor: cardColor
        )
        // Bottom vignette gradient over Hero
        if let grad = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(red: 10/255, green: 10/255, blue: 11/255, alpha: 0.0),
                CGColor(red: 10/255, green: 10/255, blue: 11/255, alpha: 0.78),
            ] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: heroRect, cornerWidth: 40, cornerHeight: 40, transform: nil))
            ctx.clip()
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: heroRect.midX, y: heroRect.minY + heroH * 0.45),
                end: CGPoint(x: heroRect.midX, y: heroRect.maxY),
                options: []
            )
            ctx.restoreGState()
        }
        drawExportTypography(
            in: ctx,
            text: config.issueLabel,
            rect: CGRect(x: margin + 56, y: heroRect.maxY - 210, width: contentWidth - 112, height: 42),
            fontSize: 28,
            isSerif: false,
            isBold: true,
            color: CGColor(red: 244/255, green: 242/255, blue: 237/255, alpha: 0.78)
        )
        drawExportTypography(
            in: ctx,
            text: config.title,
            rect: CGRect(x: margin + 56, y: heroRect.maxY - 160, width: contentWidth - 112, height: 84),
            fontSize: 64,
            isSerif: true,
            isBold: false,
            color: CGColor(red: 250/255, green: 248/255, blue: 245/255, alpha: 1.0)
        )
        drawExportTypography(
            in: ctx,
            text: config.subtitle,
            rect: CGRect(x: margin + 56, y: heroRect.maxY - 72, width: contentWidth - 112, height: 44),
            fontSize: 30,
            isSerif: false,
            isBold: false,
            color: CGColor(red: 244/255, green: 242/255, blue: 237/255, alpha: 0.8)
        )

        cursorY += heroH + spacing

        // 2. 5-Color Palette Strip
        let paletteRect = CGRect(x: margin, y: cursorY, width: contentWidth, height: paletteH)
        let palettePath = CGPath(roundedRect: paletteRect, cornerWidth: 28, cornerHeight: 28, transform: nil)
        ctx.setFillColor(cardColor)
        ctx.addPath(palettePath)
        ctx.fillPath()
        ctx.setStrokeColor(strokeColor)
        ctx.setLineWidth(2)
        ctx.addPath(palettePath)
        ctx.strokePath()

        let swatches = config.paletteHexes.isEmpty
            ? ["#C8A986", "#8C6A4E", "#546D82", "#2A2622", "#D8CEC0"]
            : Array(config.paletteHexes.prefix(5))
        for (idx, hex) in swatches.enumerated() {
            let swatchRect = CGRect(x: margin + 44 + CGFloat(idx) * 76, y: cursorY + 40, width: 56, height: 56)
            ctx.setFillColor(Self.cgColor(fromHex: hex))
            ctx.fillEllipse(in: swatchRect)
            ctx.setStrokeColor(strokeColor)
            ctx.setLineWidth(2)
            ctx.strokeEllipse(in: swatchRect)
        }
        drawExportTypography(
            in: ctx,
            text: "CoreImage · 5-Color Palette · 0 KB Raw Upload",
            rect: CGRect(x: margin + 480, y: cursorY + 48, width: contentWidth - 520, height: 42),
            fontSize: 28,
            isSerif: false,
            isBold: false,
            color: config.isDarkTheme
                ? CGColor(red: 142/255, green: 141/255, blue: 146/255, alpha: 1)
                : CGColor(red: 120/255, green: 113/255, blue: 108/255, alpha: 1)
        )

        cursorY += paletteH + spacing

        // 3. Asymmetric Editorial SplitSpread
        if splitH > 0 {
            let leftW = contentWidth * 0.53
            let rightW = contentWidth - leftW - 36
            let leftRect = CGRect(x: margin, y: cursorY, width: leftW, height: splitH)
            drawRoundedImage(
                in: ctx,
                rect: leftRect,
                radius: 32,
                frame: secondFrame,
                tier: .export,
                assetStore: assetStore,
                fallbackColor: cardColor
            )

            let rightTopH: CGFloat = 520
            let rightTopRect = CGRect(x: margin + leftW + 36, y: cursorY, width: rightW, height: rightTopH)
            drawRoundedImage(
                in: ctx,
                rect: rightTopRect,
                radius: 32,
                frame: thirdFrame ?? secondFrame,
                tier: .export,
                assetStore: assetStore,
                fallbackColor: cardColor
            )

            let noteRect = CGRect(
                x: margin + leftW + 36,
                y: cursorY + rightTopH + 36,
                width: rightW,
                height: splitH - rightTopH - 36
            )
            let notePath = CGPath(roundedRect: noteRect, cornerWidth: 28, cornerHeight: 28, transform: nil)
            ctx.setFillColor(cardColor)
            ctx.addPath(notePath)
            ctx.fillPath()
            ctx.setStrokeColor(strokeColor)
            ctx.setLineWidth(2)
            ctx.addPath(notePath)
            ctx.strokePath()

            drawExportTypography(
                in: ctx,
                text: config.editorialNote,
                rect: noteRect.insetBy(dx: 36, dy: 40),
                fontSize: 32,
                isSerif: true,
                isBold: false,
                color: config.isDarkTheme
                    ? CGColor(red: 212/255, green: 209/255, blue: 202/255, alpha: 1)
                    : CGColor(red: 41/255, green: 37/255, blue: 36/255, alpha: 1)
            )

            cursorY += splitH + spacing
        }

        // 4. FilmStrip Contact Sheet
        if filmStripH > 0 {
            let tileGap: CGFloat = 28
            let count = CGFloat(filmFrames.count)
            let tileW = (contentWidth - tileGap * (count - 1)) / count
            for (idx, frame) in filmFrames.enumerated() {
                let tileRect = CGRect(
                    x: margin + CGFloat(idx) * (tileW + tileGap),
                    y: cursorY,
                    width: tileW,
                    height: filmStripH - 64
                )
                drawRoundedImage(
                    in: ctx,
                    rect: tileRect,
                    radius: 24,
                    frame: frame,
                    tier: .display,
                    assetStore: assetStore,
                    fallbackColor: cardColor
                )
            }
            cursorY += filmStripH
        }

        // Footer caption
        drawExportTypography(
            in: ctx,
            text: "FOLIOZERO · 2048PX LOCAL DARKROOM PRINT · 0 BYTES RAW IMAGE TRANSMITTED",
            rect: CGRect(x: margin, y: CGFloat(totalHeight) - 86, width: contentWidth, height: 42),
            fontSize: 26,
            isSerif: false,
            isBold: true,
            color: config.isDarkTheme
                ? CGColor(red: 142/255, green: 141/255, blue: 146/255, alpha: 1)
                : CGColor(red: 120/255, green: 113/255, blue: 108/255, alpha: 1)
        )

        guard let outputCG = ctx.makeImage() else {
            throw NSError(domain: "FolioZero.Export", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to rasterize 2048px poster"])
        }

        let pngData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            pngData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw NSError(domain: "FolioZero.Export", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to create PNG destination"])
        }
        CGImageDestinationAddImage(dest, outputCG, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "FolioZero.Export", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to encode 2048px PNG"])
        }

        let exportDir = FileManager.default.temporaryDirectory.appendingPathComponent("FolioZeroExports", isDirectory: true)
        try? FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        let fileURL = exportDir.appendingPathComponent("FolioZero-Editorial-2048px-\(Int(Date().timeIntervalSince1970)).png")
        let finalData = pngData as Data
        try finalData.write(to: fileURL, options: [.atomic])

        return ExportResult(
            pngData: finalData,
            fileURL: fileURL,
            pixelWidth: width,
            pixelHeight: totalHeight
        )
    }

    private func drawRoundedImage(
        in ctx: CGContext,
        rect: CGRect,
        radius: CGFloat,
        frame: SemanticFrame?,
        tier: AssetRenderTier,
        assetStore: LocalAssetStore,
        fallbackColor: CGColor
    ) {
        ctx.saveGState()
        let clipPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(clipPath)
        ctx.clip()

        if let frame,
           let raw = assetStore.loadDownsampledCGImage(for: frame.assetToken, tier: tier)
        {
            let graded = renderGradedCGImage(source: raw, grade: frame.manualGrade)
            let imgSize = CGSize(width: graded.width, height: graded.height)
            let drawRect = aspectFillRect(imageSize: imgSize, targetRect: rect)

            // Flip local image Y so CGContext draw doesn't invert under our flipped coordinate system
            ctx.saveGState()
            ctx.translateBy(x: 0, y: drawRect.minY + drawRect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(graded, in: drawRect)
            ctx.restoreGState()
        } else {
            ctx.setFillColor(fallbackColor)
            ctx.fill(rect)
        }
        ctx.restoreGState()
    }

    private func aspectFillRect(imageSize: CGSize, targetRect: CGRect) -> CGRect {
        let scaleX = targetRect.width / max(1, imageSize.width)
        let scaleY = targetRect.height / max(1, imageSize.height)
        let scale = max(scaleX, scaleY)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(
            x: targetRect.midX - w / 2,
            y: targetRect.midY - h / 2,
            width: w,
            height: h
        )
    }

    private func drawExportTypography(
        in ctx: CGContext,
        text: String,
        rect: CGRect,
        fontSize: CGFloat,
        isSerif: Bool,
        isBold: Bool,
        color: CGColor
    ) {
        #if canImport(UIKit)
        UIGraphicsPushContext(ctx)
        let font: UIFont
        if isSerif, let desc = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .title1).withDesign(.serif) {
            font = UIFont(descriptor: desc, size: fontSize)
        } else {
            font = isBold ? .systemFont(ofSize: fontSize, weight: .semibold) : .systemFont(ofSize: fontSize, weight: .regular)
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor(cgColor: color),
        ]
        (text as NSString).draw(in: rect, withAttributes: attrs)
        UIGraphicsPopContext()
        #else
        // macOS offscreen CGContext text fallback for `swift test`
        ctx.saveGState()
        ctx.setFillColor(color)
        ctx.fill(CGRect(x: rect.minX, y: rect.minY + rect.height * 0.45, width: min(rect.width, CGFloat(text.count) * fontSize * 0.45), height: 4))
        ctx.restoreGState()
        #endif
    }

    private static func cgColor(fromHex hex: String) -> CGColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let val = UInt64(cleaned, radix: 16) else {
            return CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)
        }
        let r = CGFloat((val & 0xFF0000) >> 16) / 255.0
        let g = CGFloat((val & 0x00FF00) >> 8) / 255.0
        let b = CGFloat(val & 0x0000FF) / 255.0
        return CGColor(red: r, green: g, blue: b, alpha: 1)
    }
}
