import CoreGraphics
import CoreImage
import Foundation
import Vision

/// Stage 2 extension seam reserved for future on-device VLM eyes (e.g. FastVLM / MLX).
/// Keeps v1.0 at 0 MB extra model weight while allowing clean runtime injection.
public protocol VisionCaptionProvider: Sendable {
    func caption(for cgImage: CGImage) async -> String?
}

/// Default zero-weight caption provider shipped in v1.0.
public struct NoOpVisionCaptionProvider: VisionCaptionProvider {
    public init() {}

    public func caption(for cgImage: CGImage) async -> String? {
        nil
    }
}

/// Real 100% On-Device Photo Analyzer using Vision + CoreImage + Laplacian variance.
/// Operates exclusively on 512px ImageIO downsampled buffers and produces zero-raw-pixel SemanticFrame records.
public final class OnDevicePhotoAnalyzer: Sendable {
    private let assetStore: LocalAssetStore
    private let captionProvider: any VisionCaptionProvider

    public init(
        assetStore: LocalAssetStore = .shared,
        captionProvider: any VisionCaptionProvider = NoOpVisionCaptionProvider()
    ) {
        self.assetStore = assetStore
        self.captionProvider = captionProvider
    }

    public struct BatchAnalysisResult: Sendable {
        public let frames: [SemanticFrame]
        public let aggregatedPalette: [String]
        public let duplicateCount: Int
        public let blurryCount: Int
    }

    // MARK: - Single & Batch Analysis

    public func analyzeBatch(
        assetTokens: [String],
        startingStopIndex: Int = 1,
        existingFrames: [SemanticFrame] = []
    ) async -> BatchAnalysisResult {
        var rawObservations: [(token: String, cgImage: CGImage, featurePrint: VNFeaturePrintObservation?, frame: SemanticFrame)] = []

        for (offset, token) in assetTokens.enumerated() {
            guard let cgImage = assetStore.loadDownsampledCGImage(for: token, tier: .analysis) else {
                continue
            }
            let stopNumber = startingStopIndex + offset
            let (frame, featurePrint) = await analyzeSingle(
                assetToken: token,
                cgImage: cgImage,
                stopNumber: stopNumber
            )
            rawObservations.append((token, cgImage, featurePrint, frame))
        }

        // Near-duplicate clustering via VNFeaturePrintObservation distance
        var clusterAssignments = Array(repeating: -1, count: rawObservations.count)
        var nextCluster = 1
        let duplicateDistanceThreshold: Float = 0.42

        for i in 0..<rawObservations.count {
            if clusterAssignments[i] == -1 {
                clusterAssignments[i] = nextCluster
                nextCluster += 1
            }
            guard let fpA = rawObservations[i].featurePrint else { continue }
            for j in (i + 1)..<rawObservations.count {
                guard clusterAssignments[j] == -1, let fpB = rawObservations[j].featurePrint else { continue }
                var distance: Float = 1.0
                if (try? fpA.computeDistance(&distance, to: fpB)) != nil, distance < duplicateDistanceThreshold {
                    clusterAssignments[j] = clusterAssignments[i]
                }
            }
        }

        // Group by cluster and keep sharpest/highest aesthetics frame per cluster; mark rest as culled
        var clusterGroups: [Int: [Int]] = [:]
        for (idx, cid) in clusterAssignments.enumerated() {
            clusterGroups[cid, default: []].append(idx)
        }

        var duplicateCount = 0
        var blurryCount = 0
        var finalizedFrames = rawObservations.map(\.frame)

        for (cid, indices) in clusterGroups {
            let clusterLabel = String(format: "cluster_%02d", cid)
            for idx in indices {
                finalizedFrames[idx].clusterId = clusterLabel
            }
            if indices.count > 1 {
                let bestIdx = indices.max { a, b in
                    let scoreA = finalizedFrames[a].aestheticsScore * 0.6 + finalizedFrames[a].sharpnessScore * 0.4
                    let scoreB = finalizedFrames[b].aestheticsScore * 0.6 + finalizedFrames[b].sharpnessScore * 0.4
                    return scoreA < scoreB
                }
                for idx in indices where idx != bestIdx {
                    finalizedFrames[idx].isCulled = true
                    finalizedFrames[idx].cullReason = "端侧连拍重复帧"
                    duplicateCount += 1
                }
            }
        }

        // Blur culling for frames with very low Laplacian sharpness
        for idx in finalizedFrames.indices where !finalizedFrames[idx].isCulled {
            if finalizedFrames[idx].sharpnessScore < 0.22 {
                finalizedFrames[idx].isCulled = true
                finalizedFrames[idx].cullReason = "端侧运动模糊"
                blurryCount += 1
            }
        }

        // Guard against culling every single frame in tiny batches
        if !finalizedFrames.isEmpty && finalizedFrames.allSatisfy(\.isCulled) {
            if let bestIdx = finalizedFrames.indices.max(by: {
                finalizedFrames[$0].aestheticsScore < finalizedFrames[$1].aestheticsScore
            }) {
                finalizedFrames[bestIdx].isCulled = false
                finalizedFrames[bestIdx].cullReason = nil
            }
        }

        let allFrames = existingFrames + finalizedFrames
        let palette = Self.aggregateDominantPalette(from: allFrames.filter { !$0.isCulled })

        return BatchAnalysisResult(
            frames: finalizedFrames,
            aggregatedPalette: palette,
            duplicateCount: duplicateCount,
            blurryCount: blurryCount
        )
    }

    public func analyzeSingle(
        assetToken: String,
        cgImage: CGImage,
        stopNumber: Int = 1
    ) async -> (SemanticFrame, VNFeaturePrintObservation?) {
        let width = Double(cgImage.width)
        let height = Double(cgImage.height)
        let ratio = max(0.2, min(5.0, GradingEngine.roundTo(width / max(1, height), decimals: 2)))
        let orientation: FrameOrientation
        if abs(ratio - 1.0) <= 0.08 {
            orientation = .square
        } else if ratio > 1.0 {
            orientation = .landscape
        } else {
            orientation = .portrait
        }

        // 1. Laplacian sharpness variance
        let sharpness = Self.computeLaplacianSharpness(cgImage: cgImage)

        // 2. Color stats & 5-color quantized dominant palette via CoreImage/bitmap sampling
        let colorStats = Self.analyzeColorAndPalette(cgImage: cgImage)

        // 2.5 Real CoreImage CIAreaHistogram 3-band tone profile (shadow / midtone / highlight + keyMood)
        let toneProfile = Self.computeToneProfile(cgImage: cgImage)

        // 3. Vision requests: Saliency, Image Classification, Feature Print, Face Presence, Signage OCR
        let visionOutput = Self.runCoreVisionRequests(cgImage: cgImage)

        // 3.5 Foreground subject coverage ratio derived from saliency bounding box area
        let subjectCoverage = min(
            1.0,
            max(0.0, GradingEngine.roundTo(visionOutput.saliencyBox.width * visionOutput.saliencyBox.height, decimals: 2))
        )

        // 4. Scene category classification (combining Vision semantic labels + face presence + luminance/warmth metrics)
        let sceneCategory = Self.inferSceneCategory(
            tags: visionOutput.tags,
            containsPortrait: visionOutput.containsPortrait,
            averageLuminance: colorStats.averageLuminance,
            warmthRatio: colorStats.warmthRatio,
            darkPixelFraction: colorStats.darkPixelFraction
        )

        // 5. iOS 18+ / macOS 15+ CalculateImageAestheticsScoresRequest with graceful fallback
        let aesthetics = await Self.computeAestheticsScore(
            cgImage: cgImage,
            sharpness: sharpness,
            colorStats: colorStats,
            saliency: visionOutput.saliencyBox
        )

        // 6. Stage 2 optional local VLM caption seam (audited by PrivacyFirewall before attaching)
        let rawLocalCaption = await captionProvider.caption(for: cgImage)
        let safeLocalCaption = Self.sanitizeLocalCaption(rawLocalCaption)

        let tags = visionOutput.tags.isEmpty
            ? Self.fallbackTags(for: sceneCategory, orientation: orientation)
            : Array(visionOutput.tags.prefix(6))

        let timeBucket = Self.defaultTimeBucket(for: sceneCategory, stopNumber: stopNumber)
        let stopLabel = String(format: "Stop %02d · %@", stopNumber, Self.stopDescriptor(for: sceneCategory))

        let frame = SemanticFrame(
            assetToken: assetToken,
            aspectRatio: ratio,
            orientation: orientation,
            aestheticsScore: GradingEngine.roundTo(aesthetics, decimals: 2),
            sharpnessScore: GradingEngine.roundTo(sharpness, decimals: 2),
            sceneCategory: sceneCategory,
            semanticTags: tags,
            dominantPalette: colorStats.palette,
            saliencyBox: visionOutput.saliencyBox,
            clusterId: String(format: "cluster_%02d", stopNumber),
            isCulled: false,
            cullReason: nil,
            relativeStopLabel: stopLabel,
            capturedTimeBucket: timeBucket,
            locked: false,
            manualGrade: nil,
            toneProfile: toneProfile,
            subjectCoverage: subjectCoverage,
            containsPortrait: visionOutput.containsPortrait,
            ambientKeywords: visionOutput.ambientKeywords.isEmpty ? nil : visionOutput.ambientKeywords,
            localCaption: safeLocalCaption
        )

        return (frame, visionOutput.featurePrint)
    }

    // MARK: - Laplacian Sharpness Score

    public static func computeLaplacianSharpness(cgImage: CGImage) -> Double {
        let sampleWidth = min(192, max(24, cgImage.width))
        let sampleHeight = min(192, max(24, cgImage.height))
        var gray = [UInt8](repeating: 0, count: sampleWidth * sampleHeight)

        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &gray,
            width: sampleWidth,
            height: sampleHeight,
            bitsPerComponent: 8,
            bytesPerRow: sampleWidth,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return 0.65
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))

        var sum: Double = 0
        var sumSq: Double = 0
        var count: Double = 0

        for y in 1..<(sampleHeight - 1) {
            let row = y * sampleWidth
            for x in 1..<(sampleWidth - 1) {
                let center = Double(gray[row + x])
                let lap = -4.0 * center
                    + Double(gray[row + x - 1])
                    + Double(gray[row + x + 1])
                    + Double(gray[row - sampleWidth + x])
                    + Double(gray[row + sampleWidth + x])
                sum += lap
                sumSq += lap * lap
                count += 1
            }
        }

        guard count > 0 else { return 0.5 }
        let mean = sum / count
        let variance = max(0, (sumSq / count) - (mean * mean))
        // Smooth asymptotic mapping into [0, 1] tuned for 35mm film grain + crisp optics
        let normalized = 1.0 - exp(-variance / 420.0)
        return min(0.99, max(0.05, normalized))
    }

    // MARK: - Core Vision Requests (Saliency + Classification + FeaturePrint + Face Presence + Signage OCR)

    private struct VisionAnalysisOutput {
        var saliencyBox: SaliencyBox
        var tags: [String]
        var featurePrint: VNFeaturePrintObservation?
        var containsPortrait: Bool
        var ambientKeywords: [String]
    }

    private static func runCoreVisionRequests(cgImage: CGImage) -> VisionAnalysisOutput {
        let saliencyReq = VNGenerateAttentionBasedSaliencyImageRequest()
        let classifyReq = VNClassifyImageRequest()
        let featureReq = VNGenerateImageFeaturePrintRequest()
        let faceReq = VNDetectFaceRectanglesRequest()
        let textReq = VNRecognizeTextRequest()
        textReq.recognitionLevel = .fast
        textReq.usesLanguageCorrection = false

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([saliencyReq, classifyReq, featureReq, faceReq, textReq])
        } catch {
            // Try individual requests so one unsupported model on simulator doesn't fail the others
            try? handler.perform([saliencyReq])
            try? handler.perform([classifyReq])
            try? handler.perform([featureReq])
            try? handler.perform([faceReq])
            try? handler.perform([textReq])
        }

        let saliencyBox: SaliencyBox
        if let obs = saliencyReq.results?.first, let salientObj = obs.salientObjects?.first {
            let rect = salientObj.boundingBox
            // Convert Vision lower-left origin to normalized top-left SaliencyBox
            let x = min(max(Double(rect.origin.x), 0.0), 0.95)
            let y = min(max(Double(1.0 - rect.origin.y - rect.size.height), 0.0), 0.95)
            let w = min(max(Double(rect.size.width), 0.05), 1.0 - x)
            let h = min(max(Double(rect.size.height), 0.05), 1.0 - y)
            saliencyBox = SaliencyBox(
                x: GradingEngine.roundTo(x, decimals: 2),
                y: GradingEngine.roundTo(y, decimals: 2),
                width: GradingEngine.roundTo(w, decimals: 2),
                height: GradingEngine.roundTo(h, decimals: 2)
            )
        } else {
            saliencyBox = SaliencyBox(x: 0.18, y: 0.16, width: 0.64, height: 0.68)
        }

        let tags: [String] = (classifyReq.results ?? [])
            .filter { $0.confidence >= 0.18 }
            .prefix(8)
            .map { observation in
                observation.identifier
                    .lowercased()
                    .replacingOccurrences(of: " ", with: "_")
                    .prefix(32)
            }
            .map(String.init)
            .filter { !$0.isEmpty }

        let featurePrint = featureReq.results?.first

        // Strictly extract boolean presence only; face bounding boxes and landmarks are discarded immediately.
        let containsPortrait = !(faceReq.results ?? []).isEmpty

        // Extract public signage text and immediately pass through PrivacyFirewall PII sanitizer (max 4 short words).
        let rawSignageStrings: [String] = (textReq.results ?? [])
            .compactMap { observation in
                guard let top = observation.topCandidates(1).first, top.confidence >= 0.45 else {
                    return nil
                }
                return top.string
            }
        let ambientKeywords = PrivacyFirewall.sanitizeAmbientKeywords(rawSignageStrings, maxCount: 4)

        return VisionAnalysisOutput(
            saliencyBox: saliencyBox,
            tags: tags,
            featurePrint: featurePrint,
            containsPortrait: containsPortrait,
            ambientKeywords: ambientKeywords
        )
    }

    // MARK: - Real CoreImage CIAreaHistogram Tone Profile (Stage 1)

    public static func computeToneProfile(cgImage: CGImage) -> ToneProfile {
        let bins = 64
        let ciImage = CIImage(cgImage: cgImage)
        var shadowWeight: Double = 0
        var midtoneWeight: Double = 0
        var highlightWeight: Double = 0

        if let histFilter = CIFilter(name: "CIAreaHistogram") {
            histFilter.setValue(ciImage, forKey: kCIInputImageKey)
            histFilter.setValue(CIVector(cgRect: ciImage.extent), forKey: kCIInputExtentKey)
            histFilter.setValue(bins, forKey: "inputCount")
            histFilter.setValue(1.0, forKey: "inputScale")

            if let output = histFilter.outputImage {
                var rawBins = [Float](repeating: 0, count: bins * 4)
                let colorSpace = CGColorSpaceCreateDeviceRGB()
                DarkroomRenderer.shared.ciContext.render(
                    output,
                    toBitmap: &rawBins,
                    rowBytes: bins * 4 * MemoryLayout<Float>.size,
                    bounds: CGRect(x: 0, y: 0, width: bins, height: 1),
                    format: .RGBAf,
                    colorSpace: colorSpace
                )

                for i in 0..<bins {
                    let base = i * 4
                    let r = max(0, Double(rawBins[base]))
                    let g = max(0, Double(rawBins[base + 1]))
                    let b = max(0, Double(rawBins[base + 2]))
                    let lumBinWeight = 0.2126 * r + 0.7152 * g + 0.0722 * b
                    if i < 21 {
                        shadowWeight += lumBinWeight
                    } else if i < 43 {
                        midtoneWeight += lumBinWeight
                    } else {
                        highlightWeight += lumBinWeight
                    }
                }
            }
        }

        var total = shadowWeight + midtoneWeight + highlightWeight

        // Fallback to direct bitmap luminance histogram only if CIAreaHistogram returned zero mass
        if total <= 1e-6 {
            let size = 48
            var gray = [UInt8](repeating: 0, count: size * size)
            if let ctx = CGContext(
                data: &gray,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) {
                ctx.interpolationQuality = .low
                ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))
                for px in gray {
                    if px < 85 {
                        shadowWeight += 1
                    } else if px < 170 {
                        midtoneWeight += 1
                    } else {
                        highlightWeight += 1
                    }
                }
                total = shadowWeight + midtoneWeight + highlightWeight
            }
        }

        guard total > 0 else {
            return ToneProfile(highlightRatio: 0.33, midtoneRatio: 0.34, shadowRatio: 0.33, keyMood: .balanced)
        }

        let rawShadow = min(1.0, max(0.0, shadowWeight / total))
        let rawHighlight = min(1.0, max(0.0, highlightWeight / total))
        let shadowRatio = GradingEngine.roundTo(rawShadow, decimals: 2)
        let highlightRatio = GradingEngine.roundTo(rawHighlight, decimals: 2)
        let midtoneRatio = GradingEngine.roundTo(max(0.0, min(1.0, 1.0 - shadowRatio - highlightRatio)), decimals: 2)

        let keyMood: ToneKeyMood
        if highlightRatio >= 0.48 && shadowRatio <= 0.25 {
            keyMood = .highKey
        } else if shadowRatio >= 0.48 && highlightRatio <= 0.25 {
            keyMood = .lowKey
        } else if highlightRatio >= 0.28 && shadowRatio >= 0.28 && midtoneRatio <= 0.44 {
            keyMood = .highContrast
        } else {
            keyMood = .balanced
        }

        return ToneProfile(
            highlightRatio: highlightRatio,
            midtoneRatio: midtoneRatio,
            shadowRatio: shadowRatio,
            keyMood: keyMood
        )
    }

    private static func sanitizeLocalCaption(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let clipped = String(trimmed.prefix(80))
        if PrivacyFirewall.containsForbiddenBinary(clipped)
            || PrivacyFirewall.containsForbiddenGPS(clipped)
            || PrivacyFirewall.containsForbiddenPII(clipped)
        {
            return nil
        }
        return clipped
    }

    // MARK: - iOS 18+ CalculateImageAestheticsScoresRequest with Graceful Fallback

    private static func computeAestheticsScore(
        cgImage: CGImage,
        sharpness: Double,
        colorStats: ColorStatistics,
        saliency: SaliencyBox
    ) async -> Double {
        if #available(iOS 18.0, macOS 15.0, *) {
            do {
                let request = CalculateImageAestheticsScoresRequest()
                let observation = try await request.perform(on: cgImage)
                if observation.isUtility {
                    return min(0.45, max(0.15, Double((observation.overallScore + 1.0) * 0.25)))
                }
                // Map overallScore (-1...1) into [0.15, 0.98]
                let mapped = Double((observation.overallScore + 1.0) / 2.0)
                return min(0.98, max(0.15, mapped))
            } catch {
                // Simulator or restricted runtime fallback below
            }
        }

        // Deterministic photographic aesthetics fallback (iOS 17 or simulator without ANE model)
        let contrastScore = min(1.0, colorStats.luminanceStdDev / 0.26)
        let exposureBalance = max(0.2, 1.0 - abs(colorStats.averageLuminance - 0.46) * 1.4)
        let compositionBalance = (saliency.width >= 0.22 && saliency.width <= 0.85) ? 0.9 : 0.72
        let composite = sharpness * 0.42 + contrastScore * 0.24 + exposureBalance * 0.18 + compositionBalance * 0.16
        return min(0.96, max(0.32, composite))
    }

    // MARK: - CoreImage & Quantized 5-Color Dominant Palette Extraction

    private struct ColorStatistics {
        let palette: [String]
        let averageLuminance: Double
        let luminanceStdDev: Double
        let warmthRatio: Double
        let darkPixelFraction: Double
    }

    private static func analyzeColorAndPalette(cgImage: CGImage) -> ColorStatistics {
        let size = 48
        var rgba = [UInt8](repeating: 0, count: size * size * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: &rgba,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return ColorStatistics(
                palette: ["#2D3236", "#7A848C", "#C9B99F", "#8C6A4E", "#E8E3DA"],
                averageLuminance: 0.45,
                luminanceStdDev: 0.2,
                warmthRatio: 1.0,
                darkPixelFraction: 0.2
            )
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        // Also query CoreImage CIAreaAverage to verify pipeline parity
        let ciImage = CIImage(cgImage: cgImage)
        var ciAvgR: Double = 0
        var ciAvgG: Double = 0
        var ciAvgB: Double = 0
        if let avgFilter = CIFilter(name: "CIAreaAverage") {
            avgFilter.setValue(ciImage, forKey: kCIInputImageKey)
            avgFilter.setValue(CIVector(cgRect: ciImage.extent), forKey: kCIInputExtentKey)
            if let output = avgFilter.outputImage {
                var pixel = [UInt8](repeating: 0, count: 4)
                DarkroomRenderer.shared.ciContext.render(
                    output,
                    toBitmap: &pixel,
                    rowBytes: 4,
                    bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                    format: .RGBA8,
                    colorSpace: colorSpace
                )
                ciAvgR = Double(pixel[0]) / 255.0
                ciAvgG = Double(pixel[1]) / 255.0
                ciAvgB = Double(pixel[2]) / 255.0
            }
        }

        // Quantize RGB into 3D color buckets (6x6x6) for deterministic 5-color palette
        struct Bucket {
            var rSum: Double = 0
            var gSum: Double = 0
            var bSum: Double = 0
            var count: Int = 0
        }

        var buckets: [Int: Bucket] = [:]
        var lumSum: Double = 0
        var lumSqSum: Double = 0
        var darkCount = 0
        let totalPixels = size * size

        for i in 0..<totalPixels {
            let offset = i * 4
            let r = Double(rgba[offset]) / 255.0
            let g = Double(rgba[offset + 1]) / 255.0
            let b = Double(rgba[offset + 2]) / 255.0

            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            lumSum += lum
            lumSqSum += lum * lum
            if lum < 0.22 { darkCount += 1 }

            let rb = min(5, Int(r * 6.0))
            let gb = min(5, Int(g * 6.0))
            let bb = min(5, Int(b * 6.0))
            let key = (rb * 36) + (gb * 6) + bb
            var bucket = buckets[key] ?? Bucket()
            bucket.rSum += r
            bucket.gSum += g
            bucket.bSum += b
            bucket.count += 1
            buckets[key] = bucket
        }

        let sortedBuckets = buckets.values.sorted { $0.count > $1.count }
        var chosenRGB: [(Double, Double, Double)] = []
        for bucket in sortedBuckets {
            let rgb = (
                bucket.rSum / Double(bucket.count),
                bucket.gSum / Double(bucket.count),
                bucket.bSum / Double(bucket.count)
            )
            let isDistinct = chosenRGB.allSatisfy { existing in
                let dr = existing.0 - rgb.0
                let dg = existing.1 - rgb.1
                let db = existing.2 - rgb.2
                return sqrt(dr * dr + dg * dg + db * db) > 0.16
            }
            if isDistinct {
                chosenRGB.append(rgb)
                if chosenRGB.count == 5 { break }
            }
        }

        // Fill up to 5 swatches if image is very monochromatic
        if chosenRGB.count < 5 {
            for bucket in sortedBuckets where chosenRGB.count < 5 {
                let rgb = (
                    bucket.rSum / Double(bucket.count),
                    bucket.gSum / Double(bucket.count),
                    bucket.bSum / Double(bucket.count)
                )
                let hex = Self.rgbToHex(rgb.0, rgb.1, rgb.2)
                if !chosenRGB.map({ Self.rgbToHex($0.0, $0.1, $0.2) }).contains(hex) {
                    chosenRGB.append(rgb)
                }
            }
        }
        while chosenRGB.count < 5 {
            chosenRGB.append((ciAvgR, ciAvgG, ciAvgB))
        }

        let palette = chosenRGB.prefix(5).map { Self.rgbToHex($0.0, $0.1, $0.2) }
        let avgLum = lumSum / Double(totalPixels)
        let variance = max(0, (lumSqSum / Double(totalPixels)) - (avgLum * avgLum))
        let warmth = (ciAvgR + 0.04) / (ciAvgB + 0.04)
        let darkFraction = Double(darkCount) / Double(totalPixels)

        return ColorStatistics(
            palette: palette,
            averageLuminance: avgLum,
            luminanceStdDev: sqrt(variance),
            warmthRatio: warmth,
            darkPixelFraction: darkFraction
        )
    }

    public static func aggregateDominantPalette(from frames: [SemanticFrame]) -> [String] {
        var result: [String] = []
        for slot in 0..<5 {
            for frame in frames {
                if slot < frame.dominantPalette.count {
                    let hex = frame.dominantPalette[slot]
                    if !result.contains(hex) {
                        result.append(hex)
                        if result.count == 5 { return result }
                    }
                }
            }
        }
        if result.isEmpty {
            return ["#C8A986", "#8C6A4E", "#546D82", "#2A2622", "#D8CEC0"]
        }
        return result
    }

    // MARK: - Scene Classification Heuristics

    private static func inferSceneCategory(
        tags: [String],
        containsPortrait: Bool,
        averageLuminance: Double,
        warmthRatio: Double,
        darkPixelFraction: Double
    ) -> SceneCategory {
        let joined = tags.joined(separator: " ")

        if containsPortrait || joined.contains("portrait") || joined.contains("people") || joined.contains("person") || joined.contains("face") || joined.contains("human") {
            return .portrait
        }
        if averageLuminance < 0.34 || darkPixelFraction > 0.45 || joined.contains("night") || joined.contains("lantern") || joined.contains("neon") || joined.contains("bokeh") {
            return .nightScene
        }
        if (warmthRatio > 1.24 && averageLuminance >= 0.30 && averageLuminance <= 0.68)
            || joined.contains("sunset") || joined.contains("sunrise") || joined.contains("coffee") || joined.contains("cafe")
        {
            return .goldenHour
        }
        if joined.contains("indoor") || joined.contains("room") || joined.contains("interior") {
            return .indoor
        }
        return .daylight
    }

    private static func fallbackTags(for scene: SceneCategory, orientation: FrameOrientation) -> [String] {
        switch scene {
        case .daylight: return ["daylight", orientation.rawValue, "editorial_frame"]
        case .goldenHour: return ["golden_hour", "warm_light", orientation.rawValue]
        case .nightScene: return ["night_scene", "ambient_glow", orientation.rawValue]
        case .indoor: return ["indoor", "interior_light", orientation.rawValue]
        case .portrait: return ["portrait", "natural_skin", orientation.rawValue]
        }
    }

    private static func defaultTimeBucket(for scene: SceneCategory, stopNumber: Int) -> String {
        switch scene {
        case .daylight: return stopNumber <= 1 ? "08:00-09:00" : "11:00-12:00"
        case .goldenHour: return "16:30-17:30"
        case .nightScene: return "20:00-21:00"
        case .indoor: return "14:00-15:00"
        case .portrait: return "15:00-16:00"
        }
    }

    private static func stopDescriptor(for scene: SceneCategory) -> String {
        switch scene {
        case .daylight: return "Daylight Walk"
        case .goldenHour: return "Golden Hour Light"
        case .nightScene: return "Night Lantern Glow"
        case .indoor: return "Interior Stillness"
        case .portrait: return "Portrait Study"
        }
    }

    private static func rgbToHex(_ r: Double, _ g: Double, _ b: Double) -> String {
        let ri = min(255, max(0, Int((r * 255.0).rounded())))
        let gi = min(255, max(0, Int((g * 255.0).rounded())))
        let bi = min(255, max(0, Int((b * 255.0).rounded())))
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }
}
