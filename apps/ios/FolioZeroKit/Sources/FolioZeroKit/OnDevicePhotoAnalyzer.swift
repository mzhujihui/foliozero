import CoreGraphics
import CoreImage
import CoreML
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

/// Evaluates image aesthetics and utility (screenshot/document/QR) status on-device.
/// Allows deterministic test injection while defaulting to Apple's iOS 18+ CalculateImageAestheticsScoresRequest.
public protocol ImageAestheticsProvider: Sendable {
    func evaluate(cgImage: CGImage) async -> (score: Double?, isUtility: Bool)?
}

/// Default on-device aesthetics provider using iOS 18+ / macOS 15+ CalculateImageAestheticsScoresRequest.
public struct SystemImageAestheticsProvider: ImageAestheticsProvider {
    public init() {}

    public func evaluate(cgImage: CGImage) async -> (score: Double?, isUtility: Bool)? {
        if #available(iOS 18.0, macOS 15.0, *) {
            do {
                let request = CalculateImageAestheticsScoresRequest()
                let observation = try await request.perform(on: cgImage)
                if observation.isUtility {
                    let utilityScore = min(0.45, max(0.15, Double((observation.overallScore + 1.0) * 0.25)))
                    return (utilityScore, true)
                }
                let mapped = Double((observation.overallScore + 1.0) / 2.0)
                return (min(0.98, max(0.15, mapped)), false)
            } catch {
                return nil
            }
        }
        return nil
    }
}

/// Real 100% On-Device Photo Analyzer using Vision + CoreImage + Subject-ROI Laplacian variance + EXIF ImageIO.
/// Operates exclusively on 512px ImageIO downsampled buffers and produces zero-raw-pixel SemanticFrame records.
public final class OnDevicePhotoAnalyzer: Sendable {
    private let assetStore: LocalAssetStore
    private let captionProvider: any VisionCaptionProvider
    private let aestheticsProvider: any ImageAestheticsProvider

    public init(
        assetStore: LocalAssetStore = .shared,
        captionProvider: any VisionCaptionProvider = NoOpVisionCaptionProvider(),
        aestheticsProvider: any ImageAestheticsProvider = SystemImageAestheticsProvider()
    ) {
        self.assetStore = assetStore
        self.captionProvider = captionProvider
        self.aestheticsProvider = aestheticsProvider
    }

    public struct BatchAnalysisResult: Sendable {
        public let frames: [SemanticFrame]
        public let localMetadataByToken: [String: FrameLocalMetadata]
        public let aggregatedPalette: [String]
        public let duplicateCount: Int
        public let blurryCount: Int
        public let utilityCount: Int
        public let failedDecodeCount: Int
    }

    /// Neutral protocol-compliant placeholder when true EXIF capture time is unavailable.
    /// Never displayed in consumer UI or exports.
    public static let unknownTimeBucket = "unknown"

    /// Minimum face bounding-box area ratio (or max edge ratio) required to classify a frame as a primary portrait.
    /// Distant passersby with tiny background faces remain street/daylight scenes.
    public static let primaryPortraitAreaThreshold: Double = 0.018
    public static let primaryPortraitEdgeThreshold: Double = 0.12

    // MARK: - Single & Batch Analysis

    public func analyzeBatch(
        assetTokens: [String],
        startingStopIndex: Int = 1,
        existingFrames: [SemanticFrame] = [],
        onProgress: (@Sendable (_ completed: Int, _ total: Int, _ latestToken: String) -> Void)? = nil
    ) async -> BatchAnalysisResult {
        struct RawEntry {
            let token: String
            let featurePrint: VNFeaturePrintObservation?
            var frame: SemanticFrame
            var metadata: FrameLocalMetadata
        }

        var rawEntries: [RawEntry] = []
        var failedDecodeCount = 0
        let totalCount = assetTokens.count
        var processedCount = 0
        var lastProgressEmitTime: CFAbsoluteTime = 0

        for (offset, token) in assetTokens.enumerated() {
            if Task.isCancelled { break }
            let stopNumber = startingStopIndex + offset
            let captureDate = assetStore.captureDate(for: token)
            // Release each 512px CGImage immediately after analysis (bypass permanent display cache for batch scans)
            let cgImage: CGImage? = autoreleasepool {
                assetStore.loadDownsampledCGImage(for: token, tier: .analysis, cacheResult: false)
            }
            guard let cgImage else {
                failedDecodeCount += 1
                processedCount += 1
                if let onProgress {
                    let now = CFAbsoluteTimeGetCurrent()
                    if processedCount == 1 || processedCount == totalCount || (now - lastProgressEmitTime) >= 0.10 {
                        lastProgressEmitTime = now
                        onProgress(processedCount, totalCount, token)
                    }
                }
                continue
            }
            let analyzed = await analyzeSingleDetailed(
                assetToken: token,
                cgImage: cgImage,
                stopNumber: stopNumber,
                captureDate: captureDate
            )
            rawEntries.append(RawEntry(
                token: token,
                featurePrint: analyzed.featurePrint,
                frame: analyzed.frame,
                metadata: analyzed.metadata
            ))
            processedCount += 1
            if let onProgress {
                let now = CFAbsoluteTimeGetCurrent()
                if processedCount == 1 || processedCount == totalCount || (now - lastProgressEmitTime) >= 0.10 {
                    lastProgressEmitTime = now
                    onProgress(processedCount, totalCount, token)
                }
            }
        }

        if Task.isCancelled {
            return BatchAnalysisResult(
                frames: [],
                localMetadataByToken: [:],
                aggregatedPalette: Self.aggregateDominantPalette(from: existingFrames.filter { !$0.isCulled }),
                duplicateCount: 0,
                blurryCount: 0,
                utilityCount: 0,
                failedDecodeCount: failedDecodeCount
            )
        }

        // Near-duplicate clustering via VNFeaturePrintObservation distance
        var clusterAssignments = Array(repeating: -1, count: rawEntries.count)
        var nextCluster = 1
        let duplicateDistanceThreshold: Float = 0.42

        for i in 0..<rawEntries.count {
            if clusterAssignments[i] == -1 {
                clusterAssignments[i] = nextCluster
                nextCluster += 1
            }
            guard let fpA = rawEntries[i].featurePrint else { continue }
            for j in (i + 1)..<rawEntries.count {
                guard clusterAssignments[j] == -1, let fpB = rawEntries[j].featurePrint else { continue }
                var distance: Float = 1.0
                if (try? fpA.computeDistance(&distance, to: fpB)) != nil, distance < duplicateDistanceThreshold {
                    clusterAssignments[j] = clusterAssignments[i]
                }
            }
        }

        var clusterGroups: [Int: [Int]] = [:]
        for (idx, cid) in clusterAssignments.enumerated() {
            clusterGroups[cid, default: []].append(idx)
        }

        var duplicateCount = 0
        var blurryCount = 0
        var utilityCount = 0

        // 1. Utility images (screenshots / documents / QR) go straight to "暂未选中" with clear reason
        for idx in rawEntries.indices where rawEntries[idx].metadata.isUtility {
            rawEntries[idx].frame.isCulled = true
            rawEntries[idx].frame.cullReason = fzL("cull.screenshot")
            rawEntries[idx].metadata.cullReasonTag = fzL("cull.screenshot")
            utilityCount += 1
        }

        // 2. Cluster dedup: pick best expression / face quality + sharpness + aesthetics per cluster
        for (cid, indices) in clusterGroups {
            let clusterLabel = String(format: "cluster_%02d", cid)
            for idx in indices {
                rawEntries[idx].frame.clusterId = clusterLabel
            }

            let nonUtilityIndices = indices.filter { !rawEntries[$0].metadata.isUtility }
            guard nonUtilityIndices.count > 1 else { continue }

            let bestIdx = nonUtilityIndices.max { a, b in
                Self.clusterCandidateScore(frame: rawEntries[a].frame, metadata: rawEntries[a].metadata)
                    < Self.clusterCandidateScore(frame: rawEntries[b].frame, metadata: rawEntries[b].metadata)
            }

            for idx in nonUtilityIndices where idx != bestIdx {
                rawEntries[idx].frame.isCulled = true
                if rawEntries[idx].metadata.eyesOpenDetected == false {
                    rawEntries[idx].frame.cullReason = fzL("cull.eyes_closed")
                    rawEntries[idx].metadata.cullReasonTag = fzL("cull.eyes_closed")
                } else {
                    rawEntries[idx].frame.cullReason = fzL("cull.duplicate")
                    rawEntries[idx].metadata.cullReasonTag = fzL("cull.duplicate")
                }
                duplicateCount += 1
            }

            if let bestIdx {
                let bestSharpness = rawEntries[bestIdx].frame.sharpnessScore
                let bestHasSharpEdge = nonUtilityIndices.allSatisfy { idx in
                    idx == bestIdx || bestSharpness >= rawEntries[idx].frame.sharpnessScore + 0.03
                }
                if rawEntries[bestIdx].frame.containsPortrait == true,
                   rawEntries[bestIdx].metadata.eyesOpenDetected == true
                {
                    rawEntries[bestIdx].metadata.selectionReason = fzL("select.eyes_open")
                } else if bestHasSharpEdge {
                    rawEntries[bestIdx].metadata.selectionReason = fzL("select.sharpest")
                }
            }
        }

        // 3. Subject-ROI blur culling for remaining frames with very low sharpness
        for idx in rawEntries.indices where !rawEntries[idx].frame.isCulled {
            if rawEntries[idx].frame.sharpnessScore < 0.22 {
                rawEntries[idx].frame.isCulled = true
                rawEntries[idx].frame.cullReason = fzL("cull.blurry")
                rawEntries[idx].metadata.cullReasonTag = fzL("cull.blurry")
                blurryCount += 1
            } else if Self.shouldAutoCullForClosedEyes(
                frame: rawEntries[idx].frame,
                metadata: rawEntries[idx].metadata,
                remainingSelectedCount: rawEntries.filter({ !$0.frame.isCulled }).count
            ) {
                rawEntries[idx].frame.isCulled = true
                rawEntries[idx].frame.cullReason = fzL("cull.eyes_closed")
                rawEntries[idx].metadata.cullReasonTag = fzL("cull.eyes_closed")
            }
        }

        // 4. Guard against culling every single non-utility frame in tiny batches.
        // Utility images (screenshots / documents / QR) MUST NEVER be rescued into curated output.
        if !rawEntries.isEmpty && rawEntries.allSatisfy({ $0.frame.isCulled }) {
            let nonUtilityIndices = rawEntries.indices.filter { !rawEntries[$0].metadata.isUtility }
            if !nonUtilityIndices.isEmpty,
               let bestIdx = nonUtilityIndices.max(by: {
                   Self.clusterCandidateScore(frame: rawEntries[$0].frame, metadata: rawEntries[$0].metadata)
                       < Self.clusterCandidateScore(frame: rawEntries[$1].frame, metadata: rawEntries[$1].metadata)
               })
            {
                rawEntries[bestIdx].frame.isCulled = false
                rawEntries[bestIdx].frame.cullReason = nil
                rawEntries[bestIdx].metadata.cullReasonTag = nil
            }
        }

        // 5. Assign truthful plain-language selection reasons for remaining selected frames
        let clusterCounts = Dictionary(grouping: rawEntries, by: { $0.frame.clusterId }).mapValues(\.count)
        for idx in rawEntries.indices where !rawEntries[idx].frame.isCulled {
            if rawEntries[idx].metadata.selectionReason != nil { continue }
            let frame = rawEntries[idx].frame
            let meta = rawEntries[idx].metadata
            if frame.containsPortrait == true && meta.eyesOpenDetected == true {
                rawEntries[idx].metadata.selectionReason = fzL("select.eyes_open")
            } else if (meta.primaryFaceAreaRatio ?? 0) >= 0.05 || (frame.subjectCoverage ?? 0) >= 0.28 {
                rawEntries[idx].metadata.selectionReason = fzL("select.larger_subject")
            } else if (clusterCounts[frame.clusterId] ?? 1) == 1 {
                rawEntries[idx].metadata.selectionReason = fzL("select.only_in_moment")
            } else {
                rawEntries[idx].metadata.selectionReason = fzL("select.sharpest")
            }
        }

        let finalizedFrames = rawEntries.map(\.frame)
        let metadataMap = Dictionary(uniqueKeysWithValues: rawEntries.map { ($0.token, $0.metadata) })
        let allFrames = existingFrames + finalizedFrames
        let palette = Self.aggregateDominantPalette(from: allFrames.filter { !$0.isCulled })

        return BatchAnalysisResult(
            frames: finalizedFrames,
            localMetadataByToken: metadataMap,
            aggregatedPalette: palette,
            duplicateCount: duplicateCount,
            blurryCount: blurryCount,
            utilityCount: utilityCount,
            failedDecodeCount: failedDecodeCount
        )
    }

    public func analyzeSingle(
        assetToken: String,
        cgImage: CGImage,
        stopNumber: Int = 1,
        captureDate: Date? = nil
    ) async -> (SemanticFrame, VNFeaturePrintObservation?) {
        let resolvedDate = captureDate ?? assetStore.captureDate(for: assetToken)
        let result = await analyzeSingleDetailed(
            assetToken: assetToken,
            cgImage: cgImage,
            stopNumber: stopNumber,
            captureDate: resolvedDate
        )
        return (result.frame, result.featurePrint)
    }

    public func analyzeSingleDetailed(
        assetToken: String,
        cgImage: CGImage,
        stopNumber: Int = 1,
        captureDate: Date? = nil
    ) async -> (frame: SemanticFrame, metadata: FrameLocalMetadata, featurePrint: VNFeaturePrintObservation?) {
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

        // 1. Vision requests first so saliencyBox & face quality/landmarks guide sharpness & portrait checks
        let visionOutput = Self.runCoreVisionRequests(cgImage: cgImage)

        // 2. Subject-ROI Laplacian sharpness (saves shallow-DOF bokeh portraits from false blur culling)
        let sharpness = Self.computeLaplacianSharpness(cgImage: cgImage, roi: visionOutput.saliencyBox)

        // 3. Color stats & 5-color quantized dominant palette via CoreImage/bitmap sampling
        let colorStats = Self.analyzeColorAndPalette(cgImage: cgImage)

        // 3.5 Real CoreImage CIAreaHistogram 3-band tone profile
        let toneProfile = Self.computeToneProfile(cgImage: cgImage)

        // 3.6 Foreground subject coverage ratio derived from saliency bounding box area
        let subjectCoverage = min(
            1.0,
            max(0.0, GradingEngine.roundTo(visionOutput.saliencyBox.width * visionOutput.saliencyBox.height, decimals: 2))
        )

        // 3.7 Top headroom ratio, calm 8-zone negative-space detection & 3D magazine-cover person-matte readiness
        let headroomRatio = Self.computeHeadroomRatio(
            saliencyBox: visionOutput.saliencyBox,
            protectedBoxes: visionOutput.detectedFaceBoxes
        )
        let negativeSpaceZones = Self.computeNegativeSpaceZones(
            cgImage: cgImage,
            saliencyBox: visionOutput.saliencyBox,
            protectedBoxes: visionOutput.detectedFaceBoxes
        )
        let hasUpperNegativeSpace = negativeSpaceZones.contains { zone in
            zone == .topLeft || zone == .topCenter || zone == .topRight
        }
        let containsPet = visionOutput.containsPet
        let groupScale = SubjectGroupScale(faceCount: visionOutput.detectedFaceCount)
        let boundaryHaloRisk = Self.estimateBoundaryHaloRisk(
            cgImage: cgImage,
            saliencyBox: visionOutput.saliencyBox
        )
        let hasForegroundCutoutSubject = visionOutput.containsPrimaryPortrait
            || containsPet
            || (subjectCoverage >= 0.14 && subjectCoverage <= 0.74 && sharpness >= 0.42)
        let supportsPersonMatte = hasForegroundCutoutSubject
            && sharpness >= 0.36
            && subjectCoverage >= 0.08
            && subjectCoverage <= 0.88
            && headroomRatio >= 0.12
            && hasUpperNegativeSpace
            && boundaryHaloRisk <= 0.58

        // 4. Scene category classification (distinguishing primary portraits, dark trays/coats, and true night scenes)
        let sceneCategory = Self.inferSceneCategory(
            tags: visionOutput.tags,
            containsPrimaryPortrait: visionOutput.containsPrimaryPortrait,
            averageLuminance: colorStats.averageLuminance,
            warmthRatio: colorStats.warmthRatio,
            darkPixelFraction: colorStats.darkPixelFraction,
            toneProfile: toneProfile,
            containsPet: containsPet,
            captureDate: captureDate
        )

        // 5. Aesthetics + utility (screenshot/document/QR) evaluation
        let (aesthetics, isUtility) = await computeAestheticsAndUtility(
            cgImage: cgImage,
            sharpness: sharpness,
            colorStats: colorStats,
            saliency: visionOutput.saliencyBox,
            textLineCount: visionOutput.rawTextLineCount,
            tags: visionOutput.tags
        )

        // 6. Stage 2 optional local VLM caption seam (audited by PrivacyFirewall before attaching)
        let rawLocalCaption = await captionProvider.caption(for: cgImage)
        let safeLocalCaption = Self.sanitizeLocalCaption(rawLocalCaption)

        let tags = visionOutput.tags.isEmpty
            ? Self.fallbackTags(for: sceneCategory, orientation: orientation)
            : Array(visionOutput.tags.prefix(12))

        // 7. Real EXIF capture time only — NEVER fabricate a time bucket from scene category
        let hasReliableCaptureTime = (captureDate != nil)
        let timeBucket: String = captureDate.map { Self.coarseTimeBucket(from: $0) } ?? Self.unknownTimeBucket
        let stopLabel = fzL("select.stop_label", stopNumber, sceneCategory.displayName)
        let peopleBucket = PeopleCountBucket(faceCount: visionOutput.detectedFaceCount)

        let sceneBrief = FrameSceneBrief(
            assetToken: assetToken,
            topLabels: visionOutput.classifiedTags,
            peopleCountBucket: peopleBucket,
            detectedFaceCount: visionOutput.detectedFaceCount,
            ocrKeywords: visionOutput.ambientKeywords,
            capturedTimeBucket: hasReliableCaptureTime ? timeBucket : nil,
            sceneCategory: sceneCategory,
            aspectRatio: ratio,
            orientation: orientation
        )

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
            isCulled: isUtility,
            cullReason: isUtility ? fzL("cull.screenshot") : nil,
            relativeStopLabel: stopLabel,
            capturedTimeBucket: timeBucket,
            locked: false,
            manualGrade: nil,
            toneProfile: toneProfile,
            subjectCoverage: subjectCoverage,
            containsPortrait: visionOutput.containsPrimaryPortrait,
            ambientKeywords: visionOutput.ambientKeywords.isEmpty ? nil : visionOutput.ambientKeywords,
            localCaption: safeLocalCaption,
            negativeSpaceZones: negativeSpaceZones.isEmpty ? nil : negativeSpaceZones,
            supportsPersonMatte: supportsPersonMatte,
            containsPet: containsPet,
            groupScale: groupScale,
            headroomRatio: headroomRatio
        )

        let optics = assetStore.authenticCameraOptics(for: assetToken)
        let metadata = FrameLocalMetadata(
            capturedTimestamp: captureDate?.timeIntervalSince1970,
            hasReliableCaptureTime: hasReliableCaptureTime,
            isUtility: isUtility,
            faceCaptureQuality: visionOutput.faceCaptureQuality,
            primaryFaceAreaRatio: visionOutput.primaryFaceAreaRatio,
            eyesOpenDetected: visionOutput.eyesOpenDetected,
            selectionReason: nil,
            cullReasonTag: isUtility ? fzL("cull.screenshot") : nil,
            classifiedTags: visionOutput.classifiedTags,
            detectedFaceCount: visionOutput.detectedFaceCount,
            peopleCountBucket: peopleBucket,
            sceneBrief: sceneBrief,
            detectedFaceBoxes: visionOutput.detectedFaceBoxes.isEmpty ? nil : visionOutput.detectedFaceBoxes,
            exifFocalLengthMm: optics.focalLengthMm,
            exifAperture: optics.aperture
        )

        return (frame, metadata, visionOutput.featurePrint)
    }

    /// Aggregates per-frame L1 SceneBriefs into a reusable collection-level L1 SceneBrief (local-only, zero raw pixels).
    public static func buildCollectionSceneBrief(
        frames: [SemanticFrame],
        metadataByToken: [String: FrameLocalMetadata]
    ) -> CollectionSceneBrief {
        let eligible = frames.filter { !$0.isCulled }
        let targetFrames = eligible.isEmpty ? frames : eligible

        var labelScoreSum: [String: Double] = [:]
        var labelHitCount: [String: Int] = [:]
        var peopleDist: [String: Int] = [:]
        var maxFaceCount = 0
        var ocrSeen = Set<String>()
        var ocrList: [String] = []
        var timeSeen = Set<String>()
        var timeList: [String] = []
        var frameBriefs: [FrameSceneBrief] = []

        for frame in targetFrames {
            let meta = metadataByToken[frame.assetToken]
            let brief: FrameSceneBrief = {
                if let existing = meta?.sceneBrief {
                    return existing
                }
                let fallbackClassified = meta?.classifiedTags ?? frame.semanticTags.prefix(15).map {
                    ClassifiedSceneTag(identifier: $0, confidence: 0.5)
                }
                let faceCount = meta?.detectedFaceCount ?? ((frame.containsPortrait == true) ? 1 : 0)
                let bucket = meta?.peopleCountBucket ?? PeopleCountBucket(faceCount: faceCount)
                let reliableTime = (meta?.hasReliableCaptureTime == true && frame.capturedTimeBucket != Self.unknownTimeBucket)
                    ? frame.capturedTimeBucket
                    : nil
                return FrameSceneBrief(
                    assetToken: frame.assetToken,
                    topLabels: fallbackClassified,
                    peopleCountBucket: bucket,
                    detectedFaceCount: faceCount,
                    ocrKeywords: frame.ambientKeywords ?? [],
                    capturedTimeBucket: reliableTime,
                    sceneCategory: frame.sceneCategory,
                    aspectRatio: frame.aspectRatio,
                    orientation: frame.orientation
                )
            }()

            frameBriefs.append(brief)
            for tag in brief.topLabels {
                labelScoreSum[tag.identifier, default: 0] += tag.confidence
                labelHitCount[tag.identifier, default: 0] += 1
            }
            peopleDist[brief.peopleCountBucket.rawValue, default: 0] += 1
            if brief.detectedFaceCount > maxFaceCount {
                maxFaceCount = brief.detectedFaceCount
            }
            for kw in brief.ocrKeywords {
                let key = kw.lowercased()
                if ocrSeen.insert(key).inserted {
                    ocrList.append(kw)
                }
            }
            if let tb = brief.capturedTimeBucket, !tb.isEmpty, timeSeen.insert(tb).inserted {
                timeList.append(tb)
            }
        }

        let denom = Double(max(1, frameBriefs.count))
        let topAggregated: [ClassifiedSceneTag] = labelScoreSum
            .map { id, totalConf in
                let hits = labelHitCount[id] ?? 1
                // Balance peak relevance and cross-frame consistency
                let avgHitConf = totalConf / Double(max(1, hits))
                let prevalence = Double(hits) / denom
                let weighted = min(1.0, avgHitConf * 0.65 + prevalence * 0.35)
                return ClassifiedSceneTag(
                    identifier: id,
                    confidence: GradingEngine.roundTo(weighted, decimals: 3)
                )
            }
            .sorted { a, b in
                if abs(a.confidence - b.confidence) > 0.0005 {
                    return a.confidence > b.confidence
                }
                return a.identifier < b.identifier
            }
            .prefix(15)
            .map { $0 }

        return CollectionSceneBrief(
            frameCount: frameBriefs.count,
            topAggregatedLabels: topAggregated,
            peopleDistribution: peopleDist,
            maxPeopleBucket: PeopleCountBucket(faceCount: maxFaceCount),
            ocrKeywords: Array(ocrList.prefix(16)),
            timeBuckets: timeList,
            frames: frameBriefs
        )
    }

    private static func clusterCandidateScore(frame: SemanticFrame, metadata: FrameLocalMetadata) -> Double {
        var score = frame.aestheticsScore * 0.50 + frame.sharpnessScore * 0.35
        if let fq = metadata.faceCaptureQuality {
            score = frame.aestheticsScore * 0.42 + frame.sharpnessScore * 0.30 + fq * 0.28
        }
        if metadata.eyesOpenDetected == false {
            score -= 0.35
        } else if metadata.eyesOpenDetected == true {
            score += 0.06
        }
        return score
    }

    // MARK: - Real EXIF Time Coarse Bucketing & Chapter Segmentation

    public static func coarseTimeBucket(from date: Date, calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: date)
        let nextHour = (hour + 1) % 24
        return String(format: "%02d:00-%02d:00", hour, nextHour)
    }

    /// Segments frames into natural chapters using real EXIF timestamps (>2 hours gap or cross-day).
    /// Returns empty when no reliable EXIF timestamps exist (never fabricates chapters).
    public static func buildRealTimeChapters(
        frames: [SemanticFrame],
        metadataByToken: [String: FrameLocalMetadata],
        calendar: Calendar = .current
    ) -> [PhotoTimeChapter] {
        let dated: [(frame: SemanticFrame, date: Date)] = frames.compactMap { frame in
            guard let date = metadataByToken[frame.assetToken]?.capturedDate else { return nil }
            return (frame, date)
        }.sorted { $0.date < $1.date }

        guard !dated.isEmpty else { return [] }

        let allSameDay: Bool = {
            guard let first = dated.first?.date, let last = dated.last?.date else { return true }
            return calendar.isDate(first, inSameDayAs: last)
        }()

        var groups: [[(frame: SemanticFrame, date: Date)]] = []
        let gapThreshold: TimeInterval = 2 * 3600 // 2 hours

        for item in dated {
            if let lastGroup = groups.last, let prev = lastGroup.last {
                let gap = item.date.timeIntervalSince(prev.date)
                let sameDay = calendar.isDate(prev.date, inSameDayAs: item.date)
                if gap > gapThreshold || !sameDay {
                    groups.append([item])
                } else {
                    groups[groups.count - 1].append(item)
                }
            } else {
                groups.append([item])
            }
        }

        return groups.enumerated().map { idx, group in
            let start = group.first!.date
            let end = group.last!.date
            let dayPart = timeOfDayTitle(for: start, calendar: calendar)
            let title: String
            if allSameDay {
                title = dayPart
            } else {
                let month = calendar.component(.month, from: start)
                let day = calendar.component(.day, from: start)
                title = fzL("time.date_period", FolioL10n.monthDay(month: month, day: day), dayPart)
            }
            let startBucket = coarseTimeBucket(from: start, calendar: calendar)
            let endBucket = coarseTimeBucket(from: end, calendar: calendar)
            let rangeText = startBucket == endBucket ? startBucket : "\(startBucket.prefix(5))-\(endBucket.suffix(5))"
            return PhotoTimeChapter(
                index: idx + 1,
                title: title,
                timeRangeText: rangeText,
                assetTokens: group.map(\.frame.assetToken)
            )
        }
    }

    private static func timeOfDayTitle(for date: Date, calendar: Calendar) -> String {
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 5..<9: return fzL("time.dawn")
        case 9..<12: return fzL("time.morning")
        case 12..<14: return fzL("time.noon")
        case 14..<17: return fzL("time.afternoon")
        case 17..<20: return fzL("time.dusk")
        default: return fzL("time.night")
        }
    }

    // MARK: - Subject-ROI Laplacian Sharpness Score

    public static func computeLaplacianSharpness(cgImage: CGImage, roi: SaliencyBox? = nil) -> Double {
        let fullScore = computeLaplacianVarianceScore(cgImage: cgImage)
        guard let roi,
              roi.width >= 0.15, roi.height >= 0.15,
              roi.width * roi.height >= 0.04,
              roi.width * roi.height < 0.92
        else {
            return fullScore
        }

        let imgW = CGFloat(cgImage.width)
        let imgH = CGFloat(cgImage.height)
        let cropRect = CGRect(
            x: max(0, floor(CGFloat(roi.x) * imgW)),
            y: max(0, floor(CGFloat(roi.y) * imgH)),
            width: max(24, ceil(CGFloat(roi.width) * imgW)),
            height: max(24, ceil(CGFloat(roi.height) * imgH))
        ).intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

        guard cropRect.width >= 24, cropRect.height >= 24,
              let cropped = cgImage.cropping(to: cropRect)
        else {
            return fullScore
        }

        let roiScore = computeLaplacianVarianceScore(cgImage: cropped)
        // Prefer the sharper subject region so shallow-DOF portrait bokeh is never misflagged as motion blur,
        // while uniformly blurred frames remain low in both ROI and full-frame metrics.
        return max(roiScore, fullScore * 0.85)
    }

    private static func computeLaplacianVarianceScore(cgImage: CGImage) -> Double {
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
        let normalized = 1.0 - exp(-variance / 420.0)
        return min(0.99, max(0.05, normalized))
    }

    // MARK: - Core Vision Requests (Saliency + Classification + FeaturePrint + Face Quality/Landmarks + Signage OCR)

    private struct VisionAnalysisOutput {
        var saliencyBox: SaliencyBox
        var tags: [String]
        var classifiedTags: [ClassifiedSceneTag]
        var detectedFaceCount: Int
        var detectedFaceBoxes: [ArtboardFaceBox]
        var featurePrint: VNFeaturePrintObservation?
        var containsPrimaryPortrait: Bool
        var containsPet: Bool
        var primaryFaceAreaRatio: Double?
        var faceCaptureQuality: Double?
        var eyesOpenDetected: Bool?
        var ambientKeywords: [String]
        var rawTextLineCount: Int
    }

    private static func runCoreVisionRequests(cgImage: CGImage) -> VisionAnalysisOutput {
        let saliencyReq = VNGenerateAttentionBasedSaliencyImageRequest()
        let classifyReq = VNClassifyImageRequest()
        let featureReq = VNGenerateImageFeaturePrintRequest()
        let faceQualityReq = VNDetectFaceCaptureQualityRequest()
        let animalReq = VNRecognizeAnimalsRequest()
        let textReq = VNRecognizeTextRequest()
        textReq.recognitionLevel = .fast
        textReq.usesLanguageCorrection = false

        let cpuOnlyDevice: MLComputeDevice? = {
            guard !FolioGPUBackgroundGate.shared.canSubmitMetalWork else { return nil }
            return MLComputeDevice.allComputeDevices.first { device in
                if case .cpu = device { return true }
                return false
            }
        }()
        if let cpuOnlyDevice {
            for req: VNRequest in [saliencyReq, classifyReq, featureReq, faceQualityReq, animalReq, textReq] {
                req.setComputeDevice(cpuOnlyDevice, for: .main)
            }
        }

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([saliencyReq, classifyReq, featureReq, faceQualityReq, animalReq, textReq])
        } catch {
            try? handler.perform([saliencyReq])
            try? handler.perform([classifyReq])
            try? handler.perform([featureReq])
            try? handler.perform([faceQualityReq])
            try? handler.perform([animalReq])
            try? handler.perform([textReq])
        }

        // Fallback to plain face rectangle detection if capture quality request returned empty on an older simulator
        var faceObservations: [VNFaceObservation] = faceQualityReq.results ?? []
        if faceObservations.isEmpty {
            let fallbackFaceReq = VNDetectFaceRectanglesRequest()
            if let cpuOnlyDevice {
                fallbackFaceReq.setComputeDevice(cpuOnlyDevice, for: .main)
            }
            try? handler.perform([fallbackFaceReq])
            faceObservations = fallbackFaceReq.results ?? []
        }

        let saliencyBox: SaliencyBox
        if let obs = saliencyReq.results?.first, let salientObj = obs.salientObjects?.first {
            let rect = salientObj.boundingBox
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

        let animalResults = animalReq.results ?? []

        // Preserve top-15 high-confidence real labels from Apple's 1,303-class VNClassifyImageRequest taxonomy,
        // and backfill explicit Dog/Cat species from VNRecognizeAnimalsRequest or distributed breed probabilities.
        let baseClassifiedTags: [ClassifiedSceneTag] = (classifyReq.results ?? [])
            .filter { $0.confidence >= 0.15 }
            .sorted { $0.confidence > $1.confidence }
            .compactMap { observation -> ClassifiedSceneTag? in
                let normalized = String(
                    observation.identifier
                        .lowercased()
                        .replacingOccurrences(of: " ", with: "_")
                        .prefix(32)
                )
                guard !normalized.isEmpty else { return nil }
                return ClassifiedSceneTag(
                    identifier: normalized,
                    confidence: GradingEngine.roundTo(Double(observation.confidence), decimals: 3)
                )
            }

        let classifiedTags = Self.mergeAnimalSpeciesTags(
            baseTags: baseClassifiedTags,
            animalObservations: animalResults,
            allClassifications: classifyReq.results ?? []
        )

        let tags: [String] = classifiedTags.map(\.identifier)

        let featurePrint = featureReq.results?.first

        // Evaluate primary portrait vs tiny distant passerby; face boxes & landmarks are discarded immediately after ratios.
        var maxAreaRatio: Double = 0
        var maxEdgeRatio: Double = 0
        var primaryQuality: Double?
        for face in faceObservations {
            let w = Double(face.boundingBox.width)
            let h = Double(face.boundingBox.height)
            let area = w * h
            if area > maxAreaRatio {
                maxAreaRatio = area
                maxEdgeRatio = max(w, h)
                if let q = face.faceCaptureQuality {
                    primaryQuality = min(1.0, max(0.0, Double(q)))
                }
            }
        }
        let containsPrimaryPortrait = !faceObservations.isEmpty
            && (maxAreaRatio >= primaryPortraitAreaThreshold || maxEdgeRatio >= primaryPortraitEdgeThreshold)

        // Optional 0 MB on-device eye-openness check for primary portraits (landmarks discarded immediately).
        // Evaluates all major faces with smile-squint and group-photo awareness so laughing group shots are never misculled.
        var eyesOpenDetected: Bool? = nil
        if containsPrimaryPortrait {
            let landmarksReq = VNDetectFaceLandmarksRequest()
            if (try? handler.perform([landmarksReq])) != nil {
                let majorLandmarkFaces = (landmarksReq.results ?? []).filter { face in
                    let w = Double(face.boundingBox.width)
                    let h = Double(face.boundingBox.height)
                    return (w * h) >= primaryPortraitAreaThreshold * 0.5 || max(w, h) >= primaryPortraitEdgeThreshold * 0.8
                }
                let targetFaces: [VNFaceObservation] = majorLandmarkFaces.isEmpty
                    ? Array((landmarksReq.results ?? []).prefix(1))
                    : majorLandmarkFaces
                let signals: [FaceEyeSmileSignal] = targetFaces.compactMap { face in
                    guard let landmarks = face.landmarks else { return nil }
                    let area = Double(face.boundingBox.width * face.boundingBox.height)
                    return Self.extractFaceEyeSmileSignal(from: landmarks, faceAreaRatio: area)
                }
                eyesOpenDetected = Self.evaluateEyesOpenDecision(faceSignals: signals)
            }
        }

        let rawSignageStrings: [String] = (textReq.results ?? [])
            .compactMap { observation in
                guard let top = observation.topCandidates(1).first, top.confidence >= 0.45 else {
                    return nil
                }
                return top.string
            }
        let ambientKeywords = PrivacyFirewall.sanitizeAmbientKeywords(rawSignageStrings, maxCount: 4)

        // Build reusable local-only top-left normalized face/pet boxes clamped strictly inside [0, 1] x [0, 1]
        // (Vision may extrapolate boundingBox beyond [0, 1] for partially visible edge faces).
        func clampedNormalizedBox(_ bb: CGRect) -> [Double]? {
            let x0 = max(0.0, min(1.0, Double(bb.origin.x)))
            let x1 = max(x0, min(1.0, Double(bb.origin.x + bb.size.width)))
            let rawTopY = Double(1.0 - bb.origin.y - bb.size.height)
            let y0 = max(0.0, min(1.0, rawTopY))
            let y1 = max(y0, min(1.0, rawTopY + Double(bb.size.height)))
            let w = x1 - x0
            let h = y1 - y0
            guard w >= 0.01 && h >= 0.01 else { return nil }
            return [
                GradingEngine.roundTo(x0, decimals: 4),
                GradingEngine.roundTo(y0, decimals: 4),
                GradingEngine.roundTo(w, decimals: 4),
                GradingEngine.roundTo(h, decimals: 4),
            ]
        }

        var detectedFaceBoxes: [ArtboardFaceBox] = []
        for face in faceObservations {
            guard let box = clampedNormalizedBox(face.boundingBox) else { continue }
            let isMinor = box[2] < 0.06 && box[3] < 0.06
            detectedFaceBoxes.append(ArtboardFaceBox(
                box: box,
                kind: .human,
                minor: isMinor ? true : nil,
                note: "Vision face"
            ))
        }
        for animal in animalResults {
            guard let box = clampedNormalizedBox(animal.boundingBox) else { continue }
            detectedFaceBoxes.append(ArtboardFaceBox(
                box: box,
                kind: .pet,
                minor: nil,
                note: "Vision pet"
            ))
        }
        let petKeywords: Set<String> = ["dog", "cat", "pet", "puppy", "kitten", "canine", "feline", "corgi", "retriever"]
        let containsPet = !animalResults.isEmpty || tags.contains(where: { tag in
            petKeywords.contains(tag) || petKeywords.contains(where: { tag.contains($0) })
        })

        return VisionAnalysisOutput(
            saliencyBox: saliencyBox,
            tags: tags,
            classifiedTags: classifiedTags,
            detectedFaceCount: faceObservations.count,
            detectedFaceBoxes: detectedFaceBoxes,
            featurePrint: featurePrint,
            containsPrimaryPortrait: containsPrimaryPortrait,
            containsPet: containsPet,
            primaryFaceAreaRatio: maxAreaRatio > 0 ? GradingEngine.roundTo(maxAreaRatio, decimals: 3) : nil,
            faceCaptureQuality: primaryQuality.map { GradingEngine.roundTo($0, decimals: 2) },
            eyesOpenDetected: eyesOpenDetected,
            ambientKeywords: ambientKeywords,
            rawTextLineCount: rawSignageStrings.count
        )
    }

    /// Estimates edge halo risk [0, 1] along the upper and lateral perimeter of the salient subject
    /// so backlit hair clutter or busy foliage edges never trigger ugly sticker cutouts.
    public static func estimateBoundaryHaloRisk(
        cgImage: CGImage,
        saliencyBox: SaliencyBox
    ) -> Double {
        let gridN = 48
        var gray = [UInt8](repeating: 0, count: gridN * gridN)
        let cs = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &gray,
            width: gridN,
            height: gridN,
            bitsPerComponent: 8,
            bytesPerRow: gridN,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return 1.0
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: gridN, height: gridN))

        let x0 = max(1, min(gridN - 2, Int((saliencyBox.x * Double(gridN)).rounded())))
        let x1 = max(x0, min(gridN - 2, Int(((saliencyBox.x + saliencyBox.width) * Double(gridN)).rounded())))
        let y0 = max(1, min(gridN - 2, Int((saliencyBox.y * Double(gridN)).rounded())))
        let y1 = max(y0, min(gridN - 2, Int(((saliencyBox.y + saliencyBox.height * 0.65) * Double(gridN)).rounded())))

        var gradSum = 0.0
        var samples = 0.0
        func sampleAt(_ px: Int, _ py: Int) {
            let v = Double(gray[py * gridN + px])
            let gx = abs(Double(gray[py * gridN + px + 1]) - Double(gray[py * gridN + px - 1])) * 0.5
            let gy = abs(Double(gray[(py + 1) * gridN + px]) - Double(gray[(py - 1) * gridN + px])) * 0.5
            let local = (gx + gy) * 0.5
            let extremeHighlightPenalty = v >= 242 ? 22.0 : 0.0
            gradSum += local + extremeHighlightPenalty
            samples += 1.0
        }
        for px in x0...x1 { sampleAt(px, y0) }
        if y1 > y0 {
            for py in y0...y1 {
                sampleAt(x0, py)
                sampleAt(x1, py)
            }
        }
        guard samples > 0 else { return 0.0 }
        return GradingEngine.roundTo(min(1.0, max(0.0, (gradSum / samples) / 108.0)), decimals: 2)
    }

    /// Computes normalized empty clearance [0, 1] above the primary subject and crown-adjusted face/pet boxes.
    /// Prevents 3-layer magazine-cover `matte: "person"` titles from colliding with subjects whose head touches the top edge.
    public static func computeHeadroomRatio(
        saliencyBox: SaliencyBox,
        protectedBoxes: [ArtboardFaceBox] = []
    ) -> Double {
        var minTop = max(0.0, min(1.0, saliencyBox.y))
        for fb in protectedBoxes where fb.box.count == 4 {
            let crownLift = (fb.kind == .human) ? 0.42 : 0.12
            let adjustedTop = max(0.0, fb.box[1] - fb.box[3] * crownLift)
            minTop = min(minTop, adjustedTop)
        }
        return GradingEngine.roundTo(max(0.0, min(1.0, minTop)), decimals: 2)
    }

    /// Evaluates the 8 outer 3x3 compositional quadrants on a 48x48 grayscale downsample,
    /// returning up to 4 calm, low-gradient negative-space zones free of faces/pets (including hair crowns) and primary subject mass.
    public static func computeNegativeSpaceZones(
        cgImage: CGImage,
        saliencyBox: SaliencyBox,
        protectedBoxes: [ArtboardFaceBox] = []
    ) -> [NegativeSpaceZone] {
        let gridN = 48
        var gray = [UInt8](repeating: 0, count: gridN * gridN)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &gray,
            width: gridN,
            height: gridN,
            bitsPerComponent: 8,
            bytesPerRow: gridN,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return []
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: gridN, height: gridN))

        let salRect = CGRect(
            x: saliencyBox.x,
            y: saliencyBox.y,
            width: saliencyBox.width,
            height: saliencyBox.height
        )
        let faceRects: [CGRect] = protectedBoxes.compactMap { fb in
            guard fb.box.count == 4 else { return nil }
            let crownLift = (fb.kind == .human) ? fb.box[3] * 0.42 : fb.box[3] * 0.12
            let adjY = max(0.0, fb.box[1] - crownLift)
            let adjH = min(1.0 - adjY, fb.box[3] + (fb.box[1] - adjY))
            return CGRect(x: fb.box[0], y: adjY, width: fb.box[2], height: adjH)
        }

        let zoneDefs: [(zone: NegativeSpaceZone, col: Int, row: Int)] = [
            (.topLeft, 0, 0),
            (.topCenter, 1, 0),
            (.topRight, 2, 0),
            (.middleLeft, 0, 1),
            (.middleRight, 2, 1),
            (.bottomLeft, 0, 2),
            (.bottomCenter, 1, 2),
            (.bottomRight, 2, 2),
        ]

        let cellSpan = gridN / 3
        var candidates: [(zone: NegativeSpaceZone, roughness: Double)] = []

        for def in zoneDefs {
            let zoneNormRect = CGRect(
                x: Double(def.col) / 3.0,
                y: Double(def.row) / 3.0,
                width: 1.0 / 3.0,
                height: 1.0 / 3.0
            )
            let zoneArea = Double(zoneNormRect.width * zoneNormRect.height)

            // Never mark a quadrant as negative space if it overlaps any face or pet box
            let hitsProtectedFace = faceRects.contains { fRect in
                let inter = zoneNormRect.intersection(fRect)
                guard !inter.isNull && !inter.isEmpty else { return false }
                return Double(inter.width * inter.height) / max(0.0001, zoneArea) > 0.06
            }
            if hitsProtectedFace { continue }

            // Reject quadrants heavily occupied by primary saliency mass
            let salInter = zoneNormRect.intersection(salRect)
            let salOverlapRatio = (!salInter.isNull && !salInter.isEmpty)
                ? Double(salInter.width * salInter.height) / max(0.0001, zoneArea)
                : 0.0
            if salOverlapRatio > 0.62 { continue }

            let x0 = def.col * cellSpan
            let y0 = def.row * cellSpan
            var gradSum: Double = 0
            var lumSum: Double = 0
            var lumSqSum: Double = 0
            var samples: Double = 0

            for py in y0..<(y0 + cellSpan - 1) {
                let rowOff = py * gridN
                let nextRowOff = (py + 1) * gridN
                for px in x0..<(x0 + cellSpan - 1) {
                    let v = Double(gray[rowOff + px])
                    let dx = abs(Double(gray[rowOff + px + 1]) - v)
                    let dy = abs(Double(gray[nextRowOff + px]) - v)
                    gradSum += (dx + dy) * 0.5
                    lumSum += v
                    lumSqSum += v * v
                    samples += 1
                }
            }
            guard samples > 0 else { continue }
            let meanGrad = gradSum / samples
            let meanLum = lumSum / samples
            let stdLum = sqrt(max(0, (lumSqSum / samples) - (meanLum * meanLum)))
            let roughness = meanGrad * 0.7 + stdLum * 0.3 + salOverlapRatio * 18.0
            if meanGrad <= 22.0 && stdLum <= 46.0 {
                candidates.append((def.zone, roughness))
            }
        }

        return candidates
            .sorted { $0.roughness < $1.roughness }
            .prefix(4)
            .map(\.zone)
    }

    /// Transient on-device summary of a face's eye openness & smile cues; landmark coordinates are discarded immediately.
    struct FaceEyeSmileSignal: Sendable, Equatable {
        let averageEAR: Double
        let isSmiling: Bool
        let faceAreaRatio: Double
    }

    static let openEyesEARThreshold: Double = 0.18
    /// Stricter closed-eye floor (relaxed from 0.14 -> 0.105) so almond/smiling eyes are not misflagged as blinked.
    static let strictClosedEyesEARThreshold: Double = 0.105
    /// Below ~16%×16% face area on a 512px analysis buffer, eye height is only 2–3px and unreliable for closed-eye culling.
    static let minReliableFaceAreaForClosedCheck: Double = 0.025

    /// Standalone non-duplicate closed-eye culling only applies to solo portraits with high-confidence closed eyes,
    /// never auto-hiding unique multi-person group photos.
    static func shouldAutoCullForClosedEyes(
        frame: SemanticFrame,
        metadata: FrameLocalMetadata,
        remainingSelectedCount: Int
    ) -> Bool {
        guard remainingSelectedCount > 1 else { return false }
        guard frame.containsPortrait == true else { return false }
        guard metadata.eyesOpenDetected == false else { return false }
        if (metadata.detectedFaceCount ?? 0) >= 2 || frame.groupScale == .duoTrio || frame.groupScale == .group {
            return false
        }
        return true
    }

    /// Rotation-invariant Eye Aspect Ratio (EAR) from eye contour points.
    static func computeEyeAspectRatio(points: [CGPoint]) -> Double? {
        guard points.count >= 4,
              let leftMost = points.min(by: { $0.x < $1.x }),
              let rightMost = points.max(by: { $0.x < $1.x })
        else { return nil }
        let dx = Double(rightMost.x - leftMost.x)
        let dy = Double(rightMost.y - leftMost.y)
        let eyeWidth = hypot(dx, dy)
        guard eyeWidth > 0.001 else { return nil }
        let nx = -dy / eyeWidth
        let ny = dx / eyeWidth
        var minProj = Double.greatestFiniteMagnitude
        var maxProj = -Double.greatestFiniteMagnitude
        for pt in points {
            let proj = Double(pt.x - leftMost.x) * nx + Double(pt.y - leftMost.y) * ny
            minProj = min(minProj, proj)
            maxProj = max(maxProj, proj)
        }
        return max(0.0, (maxProj - minProj) / eyeWidth)
    }

    /// Detects wide smiles, upturned mouth corners, or open-mouth laughs from normalized face-box lip landmarks (bottom-left origin).
    static func detectSmile(outerLipPoints: [CGPoint], innerLipPoints: [CGPoint] = []) -> Bool {
        guard outerLipPoints.count >= 4,
              let leftCorner = outerLipPoints.min(by: { $0.x < $1.x }),
              let rightCorner = outerLipPoints.max(by: { $0.x < $1.x })
        else { return false }

        let ys = outerLipPoints.map { Double($0.y) }
        guard let minY = ys.min(), let maxY = ys.max() else { return false }

        let mouthWidth = Double(rightCorner.x - leftCorner.x)
        let mouthHeight = maxY - minY
        guard mouthWidth > 0.01 else { return false }

        let cornerY = Double(leftCorner.y + rightCorner.y) * 0.5
        let midY = (minY + maxY) * 0.5

        // 1. Wide horizontal smile without drooping corners
        if mouthWidth >= 0.36 && cornerY >= minY + mouthHeight * 0.42 {
            return true
        }
        // 2. Open-mouth laugh from inner or outer lip opening
        if innerLipPoints.count >= 4 {
            let innerYs = innerLipPoints.map { Double($0.y) }
            if let iMinY = innerYs.min(), let iMaxY = innerYs.max() {
                let innerOpenRatio = (iMaxY - iMinY) / mouthWidth
                if innerOpenRatio >= 0.14 && mouthWidth >= 0.30 {
                    return true
                }
            }
        }
        if (mouthHeight / mouthWidth) >= 0.34 && mouthWidth >= 0.32 {
            return true
        }
        // 3. Clearly upturned smile corners
        if mouthWidth >= 0.32 && (cornerY - midY) / mouthWidth >= 0.03 {
            return true
        }
        return false
    }

    private static func extractFaceEyeSmileSignal(
        from landmarks: VNFaceLandmarks2D,
        faceAreaRatio: Double
    ) -> FaceEyeSmileSignal? {
        let ears = [
            landmarks.leftEye.flatMap { computeEyeAspectRatio(points: $0.normalizedPoints) },
            landmarks.rightEye.flatMap { computeEyeAspectRatio(points: $0.normalizedPoints) },
        ].compactMap { $0 }
        guard !ears.isEmpty else { return nil }
        let avgEAR = ears.reduce(0, +) / Double(ears.count)
        let smiling = detectSmile(
            outerLipPoints: landmarks.outerLips?.normalizedPoints ?? [],
            innerLipPoints: landmarks.innerLips?.normalizedPoints ?? []
        )
        return FaceEyeSmileSignal(averageEAR: avgEAR, isSmiling: smiling, faceAreaRatio: faceAreaRatio)
    }

    /// Evaluates eye-openness across one or more faces with smiling-squint and group-photo protection.
    /// Returns `true` when eyes are clearly open, `false` only on high-confidence non-smiling blinks,
    /// and `nil` (neutral, never auto-culled) for laughing squints, ambiguous narrow eyes, or mixed group shots.
    static func evaluateEyesOpenDecision(faceSignals: [FaceEyeSmileSignal]) -> Bool? {
        guard !faceSignals.isEmpty else { return nil }

        enum FaceEyeState {
            case open
            case smilingSquint
            case closed
            case uncertain
        }

        let states: [FaceEyeState] = faceSignals.map { signal in
            if signal.averageEAR >= openEyesEARThreshold {
                return .open
            }
            if signal.isSmiling {
                return .smilingSquint
            }
            if signal.faceAreaRatio >= minReliableFaceAreaForClosedCheck
                && signal.averageEAR <= strictClosedEyesEARThreshold
            {
                return .closed
            }
            return .uncertain
        }

        if states.count == 1 {
            switch states[0] {
            case .open: return true
            case .closed: return false
            case .smilingSquint, .uncertain: return nil
            }
        }

        // Group photo (2+ faces): never classify a happy/squinting or partially open group shot as "眼睛闭了".
        let openCount = states.filter { $0 == .open }.count
        let smilingSquintCount = states.filter { $0 == .smilingSquint }.count
        let closedCount = states.filter { $0 == .closed }.count

        if closedCount == 0 && openCount > 0 && (openCount + smilingSquintCount) * 2 >= states.count {
            return true
        }
        if closedCount == states.count {
            return false
        }
        return nil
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
                DarkroomRenderer.shared.renderToBitmap(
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

    // MARK: - iOS 18+ CalculateImageAestheticsScoresRequest with Utility Detection & Fallback

    private func computeAestheticsAndUtility(
        cgImage: CGImage,
        sharpness: Double,
        colorStats: ColorStatistics,
        saliency: SaliencyBox,
        textLineCount: Int,
        tags: [String]
    ) async -> (score: Double, isUtility: Bool) {
        if let provided = await aestheticsProvider.evaluate(cgImage: cgImage) {
            if let score = provided.score {
                return (score, provided.isUtility)
            }
            if provided.isUtility {
                return (0.25, true)
            }
        }

        // Heuristic fallback for screenshots / documents / QR codes when ANE aesthetics model is unavailable
        let joinedTags = tags.joined(separator: " ")
        let hasUtilityTag = joinedTags.contains("screenshot")
            || joinedTags.contains("document")
            || joinedTags.contains("receipt")
            || joinedTags.contains("barcode")
            || joinedTags.contains("qr")
            || joinedTags.contains("text")
        let looksLikeDocument = (textLineCount >= 6 && colorStats.averageLuminance >= 0.78 && colorStats.luminanceStdDev <= 0.24)
            || (hasUtilityTag && textLineCount >= 4)

        if looksLikeDocument {
            return (0.28, true)
        }

        let contrastScore = min(1.0, colorStats.luminanceStdDev / 0.26)
        let exposureBalance = max(0.2, 1.0 - abs(colorStats.averageLuminance - 0.46) * 1.4)
        let compositionBalance = (saliency.width >= 0.22 && saliency.width <= 0.85) ? 0.9 : 0.72
        let composite = sharpness * 0.42 + contrastScore * 0.24 + exposureBalance * 0.18 + compositionBalance * 0.16
        return (min(0.96, max(0.32, composite)), false)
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
                DarkroomRenderer.shared.renderToBitmap(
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

    // MARK: - Scene Classification Heuristics (Aligned with Real 1,303-Class Apple Vision Taxonomy)

    /// Real Apple VNClassifyImageRequest identifiers that reliably indicate night lighting.
    private static let realNightTaxonomyTags: Set<String> = [
        "night_sky", "lantern", "fireworks", "sparkler",
    ]

    /// Real Apple VNClassifyImageRequest identifiers that reliably indicate indoor spaces.
    private static let realIndoorTaxonomyTags: Set<String> = [
        "dining_room", "living_room", "bedroom", "bathroom", "kitchen",
        "restaurant", "museum", "aquarium", "office", "classroom",
        "library", "auditorium", "bar", "bakery", "lobby", "hallway",
        "gym", "studio", "grocery_store", "shop", "store",
    ]

    /// Daytime tabletop, cafe, food, pet, and greenery tags where a dark local surface (black tray, dark fur)
    /// must not trigger a false `.nightScene` label unless the entire frame is genuinely pitch-dark.
    private static let daytimeSubjectExemptionTags: Set<String> = [
        "coffee", "drink", "cup", "mug", "espresso", "latte", "cappuccino", "tea",
        "milkshake", "drinking_glass", "straw_drinking", "tableware", "utensil", "spoon",
        "fork", "plate", "dish", "bowl", "food", "dessert", "cake", "pastry", "bread",
        "breakfast", "lunch", "brunch", "cafe", "bakery", "grass", "lawn", "park",
        "meadow", "daytime", "sunlight", "dog", "cat", "pet", "puppy", "kitten",
    ]

    private static let nonAnimalDogFalsePositives: Set<String> = [
        "hot_dog", "hotdog", "corn_dog", "chili_dog", "prairie_dog",
    ]

    private static let canineBreedSubstrings: [String] = [
        "terrier", "retriever", "spaniel", "poodle", "hound", "bulldog", "beagle",
        "chihuahua", "corgi", "husky", "pug", "schnauzer", "shepherd", "shiba",
        "dachshund", "maltese", "pomeranian", "yorkshire", "collie", "samoyed",
    ]

    public static func mergeAnimalSpeciesTags(
        baseTags: [ClassifiedSceneTag],
        animalObservations: [VNRecognizedObjectObservation],
        allClassifications: [VNClassificationObservation]
    ) -> [ClassifiedSceneTag] {
        var byId: [String: Double] = [:]
        for tag in baseTags {
            byId[tag.identifier] = max(byId[tag.identifier] ?? 0, tag.confidence)
        }

        var injectedOrder: [String] = []
        func upsertSpecies(_ id: String, confidence: Double) {
            let clamped = GradingEngine.roundTo(min(1.0, max(0.20, confidence)), decimals: 3)
            if byId[id] == nil {
                injectedOrder.append(id)
            }
            byId[id] = max(byId[id] ?? 0, clamped)
        }

        for obs in animalObservations {
            for label in obs.labels {
                let lower = label.identifier.lowercased()
                let conf = Double(label.confidence)
                if lower == "dog" {
                    upsertSpecies("dog", confidence: conf)
                    upsertSpecies("pet", confidence: max(0.20, conf * 0.95))
                } else if lower == "cat" {
                    upsertSpecies("cat", confidence: conf)
                    upsertSpecies("pet", confidence: max(0.20, conf * 0.95))
                }
            }
        }

        if byId["dog"] == nil && byId["cat"] == nil {
            var canineSum: Double = 0
            var felineSum: Double = 0
            for obs in allClassifications where obs.confidence >= 0.012 {
                let id = obs.identifier.lowercased().replacingOccurrences(of: " ", with: "_")
                guard !nonAnimalDogFalsePositives.contains(id) else { continue }
                let c = Double(obs.confidence)
                if id == "dog" || id == "puppy" || id == "canine" || id.hasSuffix("_dog") || id.hasPrefix("dog_")
                    || canineBreedSubstrings.contains(where: { id.contains($0) })
                {
                    canineSum += c
                } else if id == "cat" || id == "kitten" || id == "feline" || id == "tabby"
                    || id.hasSuffix("_cat") || id.hasPrefix("cat_")
                {
                    felineSum += c
                }
            }
            if canineSum >= 0.22 && canineSum > felineSum * 1.35 {
                upsertSpecies("dog", confidence: min(0.92, canineSum))
                upsertSpecies("pet", confidence: min(0.88, max(0.20, canineSum * 0.92)))
            } else if felineSum >= 0.22 && felineSum > canineSum * 1.35 {
                upsertSpecies("cat", confidence: min(0.92, felineSum))
                upsertSpecies("pet", confidence: min(0.88, max(0.20, felineSum * 0.92)))
            }
        }

        var merged: [ClassifiedSceneTag] = []
        var emitted: Set<String> = []
        for id in injectedOrder {
            if let conf = byId[id], emitted.insert(id).inserted {
                merged.append(ClassifiedSceneTag(identifier: id, confidence: conf))
            }
        }
        for tag in baseTags {
            if let conf = byId[tag.identifier], emitted.insert(tag.identifier).inserted {
                merged.append(ClassifiedSceneTag(identifier: tag.identifier, confidence: conf))
            }
        }
        return Array(merged.prefix(15))
    }

    /// Explicit bright-daylight sunlight cues (never `blue_sky`, which Vision also emits on cool-blue night bokeh).
    private static let sunlitOutdoorExemptionTags: Set<String> = [
        "sunlight", "sunshine", "daytime",
    ]

    public static func inferSceneCategory(
        tags: [String],
        containsPrimaryPortrait: Bool,
        averageLuminance: Double,
        warmthRatio: Double,
        darkPixelFraction: Double,
        toneProfile: ToneProfile? = nil,
        containsPet: Bool = false,
        captureDate: Date? = nil
    ) -> SceneCategory {
        let normalizedTagSet = Set(tags.map { $0.lowercased().replacingOccurrences(of: " ", with: "_") })

        // 1. Primary portraits rely strictly on real face detection (area/edge thresholds), never dead "portrait" tag strings.
        if containsPrimaryPortrait {
            return .portrait
        }

        // 2. Night scenes: explicit night taxonomy always wins (except contradicted by bright midday EXIF + bright exposure).
        // For daytime EXIF hours (07:00–17:59), tabletop/cafe/pet subjects, or bright-sunlight cues,
        // require genuine global pitch darkness rather than dark shadow regions.
        let exifHour: Int? = captureDate.map { Calendar(identifier: .gregorian).component(.hour, from: $0) }
        let isDaytimeExif = exifHour.map { $0 >= 7 && $0 < 18 } ?? false
        let highlightRatio = toneProfile?.highlightRatio ?? 0.10

        if !normalizedTagSet.isDisjoint(with: realNightTaxonomyTags) && !(isDaytimeExif && averageLuminance >= 0.36) {
            return .nightScene
        }
        let hasDaytimeOrTabletopContext = isDaytimeExif
            || containsPet
            || !normalizedTagSet.isDisjoint(with: daytimeSubjectExemptionTags)
            || !normalizedTagSet.isDisjoint(with: realIndoorTaxonomyTags)
            || !normalizedTagSet.isDisjoint(with: sunlitOutdoorExemptionTags)
        if hasDaytimeOrTabletopContext {
            if averageLuminance < 0.16 && darkPixelFraction > 0.78 && highlightRatio < 0.05 {
                return .nightScene
            }
        } else {
            let hasBrightDaylightHighlights = (highlightRatio >= 0.18 && averageLuminance >= 0.28)
            let isWarmSunlitContrast = (warmthRatio >= 1.18 && averageLuminance >= 0.28 && highlightRatio >= 0.12)
            if !hasBrightDaylightHighlights && !isWarmSunlitContrast {
                if (averageLuminance <= 0.25 && darkPixelFraction >= 0.50)
                    || (averageLuminance < 0.32 && darkPixelFraction >= 0.45 && highlightRatio < 0.14)
                {
                    return .nightScene
                }
            }
        }

        // 3. Golden hour: genuine warm optical lighting only (never misclassifying `coffee` or dead `sunset`/`cafe` tags).
        if warmthRatio > 1.24 && averageLuminance >= 0.30 && averageLuminance <= 0.68 {
            return .goldenHour
        }

        // 4. Indoor scenes: match real Apple Vision indoor identifiers (e.g. `dining_room`, `restaurant`, `museum`).
        if !normalizedTagSet.isDisjoint(with: realIndoorTaxonomyTags)
            || normalizedTagSet.contains(where: { $0.hasSuffix("_room") })
        {
            return .indoor
        }

        return .daylight
    }

    public static func fallbackTags(for scene: SceneCategory, orientation: FrameOrientation) -> [String] {
        let shapeTag: String
        switch orientation {
        case .portrait: shapeTag = "vertical_frame"
        case .landscape: shapeTag = "horizontal_frame"
        case .square: shapeTag = "square_frame"
        }
        switch scene {
        case .daylight: return ["daylight", shapeTag, "editorial_frame"]
        case .goldenHour: return ["golden_hour", "warm_light", shapeTag]
        case .nightScene: return ["night_scene", "ambient_glow", shapeTag]
        case .indoor: return ["indoor", "interior_light", shapeTag]
        case .portrait: return ["portrait", "natural_skin", shapeTag]
        }
    }

    private static func rgbToHex(_ r: Double, _ g: Double, _ b: Double) -> String {
        let ri = min(255, max(0, Int((r * 255.0).rounded())))
        let gi = min(255, max(0, Int((g * 255.0).rounded())))
        let bi = min(255, max(0, Int((b * 255.0).rounded())))
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }
}
