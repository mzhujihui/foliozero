import ImageIO
import XCTest
@testable import FolioZeroKit

final class OnDevicePhotoAnalyzerTests: XCTestCase {
    func testRealOnDeviceAnalysisOnTwelveBundled35mmSamples() async throws {
        let store = LocalAssetStore.shared
        let tokens = store.allBuiltInSampleTokens()
        XCTAssertEqual(tokens.count, 12)
        XCTAssertEqual(store.builtInCuratedSampleTokens().count, 9)
        XCTAssertEqual(store.builtInCulledSampleTokens().count, 3)

        for token in tokens {
            let url = try XCTUnwrap(store.builtInSampleURL(for: token), "Missing bundled JPG for \(token)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

            // Verify ImageIO downsampling strictly respects tier ceiling
            let analysisImg = try XCTUnwrap(store.loadDownsampledCGImage(for: token, tier: .analysis))
            XCTAssertLessThanOrEqual(max(analysisImg.width, analysisImg.height), AssetRenderTier.analysis.rawValue)

            let displayImg = try XCTUnwrap(store.loadDownsampledCGImage(for: token, tier: .display))
            XCTAssertLessThanOrEqual(max(displayImg.width, displayImg.height), AssetRenderTier.display.rawValue)
        }

        let analyzer = OnDevicePhotoAnalyzer(assetStore: store)
        let batch = await analyzer.analyzeBatch(assetTokens: tokens)

        XCTAssertEqual(batch.frames.count, 12)
        XCTAssertEqual(batch.aggregatedPalette.count, 5)

        for frame in batch.frames {
            XCTAssertTrue(PrivacyFirewall.isValidAssetToken(frame.assetToken))
            XCTAssertGreaterThan(frame.sharpnessScore, 0.0)
            XCTAssertLessThanOrEqual(frame.sharpnessScore, 1.0)
            XCTAssertGreaterThan(frame.aestheticsScore, 0.0)
            XCTAssertLessThanOrEqual(frame.aestheticsScore, 1.0)
            XCTAssertEqual(frame.dominantPalette.count, 5)
            XCTAssertTrue(frame.dominantPalette.allSatisfy(PrivacyFirewall.isValidHexColor))
            XCTAssertGreaterThan(frame.saliencyBox.width, 0)
            XCTAssertGreaterThan(frame.saliencyBox.height, 0)
            XCTAssertFalse(frame.semanticTags.isEmpty)

            // Stage 1: Real CIAreaHistogram toneProfile, saliency subjectCoverage, boolean containsPortrait
            let tone = try XCTUnwrap(frame.toneProfile, "Expected real toneProfile for \(frame.assetToken)")
            XCTAssertGreaterThanOrEqual(tone.highlightRatio, 0.0)
            XCTAssertLessThanOrEqual(tone.highlightRatio, 1.0)
            XCTAssertGreaterThanOrEqual(tone.midtoneRatio, 0.0)
            XCTAssertLessThanOrEqual(tone.midtoneRatio, 1.0)
            XCTAssertGreaterThanOrEqual(tone.shadowRatio, 0.0)
            XCTAssertLessThanOrEqual(tone.shadowRatio, 1.0)
            let toneSum = tone.highlightRatio + tone.midtoneRatio + tone.shadowRatio
            XCTAssertEqual(toneSum, 1.0, accuracy: 0.03)

            let coverage = try XCTUnwrap(frame.subjectCoverage, "Expected subjectCoverage for \(frame.assetToken)")
            XCTAssertGreaterThan(coverage, 0.0)
            XCTAssertLessThanOrEqual(coverage, 1.0)
            XCTAssertNotNil(frame.containsPortrait)
            XCTAssertNil(frame.localCaption, "Default NoOpVisionCaptionProvider should emit nil localCaption")
        }

        // Verify portrait sample is genuinely recognized with face presence -> .portrait
        let portraitFrame = try XCTUnwrap(batch.frames.first(where: { $0.assetToken == BuiltInFixtures.portraitToken }))
        XCTAssertEqual(portraitFrame.containsPortrait, true)
        XCTAssertEqual(portraitFrame.sceneCategory, .portrait)

        // Verify BOTH night samples are genuinely recognized as .nightScene
        let nightFrame1 = try XCTUnwrap(batch.frames.first(where: { $0.assetToken == BuiltInFixtures.nightToken }))
        XCTAssertEqual(nightFrame1.sceneCategory, .nightScene)
        XCTAssertGreaterThan(try XCTUnwrap(nightFrame1.toneProfile?.shadowRatio), 0.35)

        let nightFrame2 = try XCTUnwrap(batch.frames.first(where: { $0.assetToken == BuiltInFixtures.rainWindowToken }))
        XCTAssertEqual(nightFrame2.sceneCategory, .nightScene)
        XCTAssertGreaterThan(try XCTUnwrap(nightFrame2.toneProfile?.shadowRatio), 0.35)

        // Verify motion blur sample has clearly degraded Laplacian sharpness vs sharp hero and is flagged culled
        let blurFrame = try XCTUnwrap(batch.frames.first(where: { $0.assetToken == BuiltInFixtures.cullMotionBlurToken }))
        let heroFrame = try XCTUnwrap(batch.frames.first(where: { $0.assetToken == BuiltInFixtures.heroToken }))
        XCTAssertLessThan(blurFrame.sharpnessScore, heroFrame.sharpnessScore)
        XCTAssertTrue(blurFrame.isCulled, "Motion blur sample must be culled by on-device sharpness gate (sharpness=\(blurFrame.sharpnessScore))")

        // Verify full analyzed 12-frame batch passes PrivacyFirewall with 0 raw bytes
        let outbound = OutboundPrivacyPayload(
            tripId: BuiltInFixtures.tripId,
            userConfirmedAudit: true,
            frames: batch.frames
        )
        let audit = PrivacyFirewall.inspectOutboundPayload(outbound)
        XCTAssertTrue(audit.isAllowed, "Analyzed frames must pass firewall: \(audit.violations)")
        XCTAssertEqual(audit.rawImageBytes, 0)
    }

    func testStableAssetIDsNeverResetOrReuseAcrossMultipleImports() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroAssetStore-\(UUID().uuidString)", isDirectory: true)
        let sampleURL = try XCTUnwrap(LocalAssetStore.shared.builtInSampleURL(for: BuiltInFixtures.heroToken))
        let sampleData = try Data(contentsOf: sampleURL)

        let store1 = LocalAssetStore(baseDirectory: tempDir)
        let token1 = try store1.registerImportedImageData(sampleData, tripId: "roll_alpha")
        let token2 = try store1.registerImportedImageData(sampleData, tripId: "roll_alpha")

        // Simulate app relaunch with same asset directory
        let store2 = LocalAssetStore(baseDirectory: tempDir)
        let token3 = try store2.registerImportedImageData(sampleData, tripId: "roll_alpha")

        XCTAssertEqual(Set([token1, token2, token3]).count, 3)
        XCTAssertTrue(store2.hasAsset(for: token1))
        XCTAssertTrue(store2.hasAsset(for: token2))
        XCTAssertTrue(store2.hasAsset(for: token3))
    }

    func testDarkroomGradingAnd2048pxPosterExport() throws {
        let source = try XCTUnwrap(
            LocalAssetStore.shared.loadDownsampledCGImage(for: BuiltInFixtures.heroToken, tier: .display)
        )
        let graded = DarkroomRenderer.shared.renderGradedCGImage(
            source: source,
            grade: ManualGrade.portraCool
        )
        XCTAssertEqual(graded.width, source.width)
        XCTAssertEqual(graded.height, source.height)

        let exportConfig = DarkroomRenderer.ExportConfiguration(
            title: "午后杉木与斜阳",
            subtitle: "4 张 35mm 胶片精选",
            issueLabel: "ISSUE 04 · KYOTO WALK",
            editorialNote: "清水混凝土切开冷蓝天空，斜阳落进手冲杯沿。",
            paletteHexes: ["#C8A986", "#8C6A4E", "#546D82", "#2A2622", "#D8CEC0"],
            frames: BuiltInFixtures.kyotoFrames(),
            isDarkTheme: true
        )
        let export = try DarkroomRenderer.shared.exportEditorialPoster2048(config: exportConfig)
        XCTAssertEqual(export.pixelWidth, 2048)
        XCTAssertGreaterThan(export.pixelHeight, 2400)
        XCTAssertGreaterThan(export.pngData.count, 50_000)
        XCTAssertTrue(FileManager.default.fileExists(atPath: export.fileURL.path))
    }

    func testInjectedMockVisionCaptionProviderPopulatesSafeLocalCaptionAndDropsPII() async throws {
        struct MockVisionCaptionProvider: VisionCaptionProvider {
            let output: String?
            func caption(for cgImage: CGImage) async -> String? {
                output
            }
        }

        let image = try XCTUnwrap(
            LocalAssetStore.shared.loadDownsampledCGImage(for: BuiltInFixtures.heroToken, tier: .analysis)
        )

        let safeAnalyzer = OnDevicePhotoAnalyzer(
            assetStore: .shared,
            captionProvider: MockVisionCaptionProvider(output: "湿润石板巷与清晨木檐光影")
        )
        let (safeFrame, _) = await safeAnalyzer.analyzeSingle(
            assetToken: BuiltInFixtures.heroToken,
            cgImage: image,
            stopNumber: 1
        )
        XCTAssertEqual(safeFrame.localCaption, "湿润石板巷与清晨木檐光影")

        let outbound = OutboundPrivacyPayload(
            tripId: BuiltInFixtures.tripId,
            userConfirmedAudit: true,
            narrativeAnchor: "京都雨后建筑散步",
            frames: [safeFrame]
        )
        let audit = PrivacyFirewall.inspectOutboundPayload(outbound)
        XCTAssertTrue(audit.isAllowed, "Safe injected caption must pass firewall: \(audit.violations)")

        // Unsafe VLM caption leaking PII must be dropped before attaching to frame
        let unsafeAnalyzer = OnDevicePhotoAnalyzer(
            assetStore: .shared,
            captionProvider: MockVisionCaptionProvider(output: "招牌电话 13800138000 位于 35.0037, 135.7785")
        )
        let (sanitizedFrame, _) = await unsafeAnalyzer.analyzeSingle(
            assetToken: BuiltInFixtures.heroToken,
            cgImage: image,
            stopNumber: 1
        )
        XCTAssertNil(sanitizedFrame.localCaption)
    }

    // MARK: - Batch A Regression Tests (EXIF Time, Utility Auto-Exclusion, Subject-ROI Sharpness)

    func testRealExifCaptureTimeParsingNoFabricationAndChapterSegmentation() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroBatchA-EXIF-\(UUID().uuidString)", isDirectory: true)
        let assetStore = LocalAssetStore(baseDirectory: tempDir)

        let baseCG = try XCTUnwrap(LocalAssetStore.shared.loadDownsampledCGImage(for: BuiltInFixtures.heroToken, tier: .analysis))
        let morningJPEG = try makeJPEGData(from: baseCG, exifDateTimeOriginal: "2026:06:08 08:25:00")
        let afternoonJPEG = try makeJPEGData(from: baseCG, exifDateTimeOriginal: "2026:06:08 14:40:00")
        let noExifJPEG = try makeJPEGData(from: baseCG, exifDateTimeOriginal: nil)

        let morningToken = try assetStore.registerImportedImageData(morningJPEG, tripId: "exif_test")
        let afternoonToken = try assetStore.registerImportedImageData(afternoonJPEG, tripId: "exif_test")
        let noExifToken = try assetStore.registerImportedImageData(noExifJPEG, tripId: "exif_test")

        let analyzer = OnDevicePhotoAnalyzer(assetStore: assetStore)
        let morningRes = await analyzer.analyzeSingleDetailed(
            assetToken: morningToken,
            cgImage: baseCG,
            stopNumber: 1,
            captureDate: assetStore.captureDate(for: morningToken)
        )
        let afternoonRes = await analyzer.analyzeSingleDetailed(
            assetToken: afternoonToken,
            cgImage: baseCG,
            stopNumber: 2,
            captureDate: assetStore.captureDate(for: afternoonToken)
        )
        let noExifRes = await analyzer.analyzeSingleDetailed(
            assetToken: noExifToken,
            cgImage: baseCG,
            stopNumber: 3,
            captureDate: assetStore.captureDate(for: noExifToken)
        )

        // True EXIF dates produce reliable coarse buckets
        XCTAssertTrue(morningRes.metadata.hasReliableCaptureTime)
        XCTAssertEqual(morningRes.frame.capturedTimeBucket, "08:00-09:00")
        XCTAssertEqual(
            FrameLocalMetadata.displayTimeText(for: morningRes.frame, metadata: morningRes.metadata, isBuiltInDemo: false),
            "08:00-09:00"
        )

        XCTAssertTrue(afternoonRes.metadata.hasReliableCaptureTime)
        XCTAssertEqual(afternoonRes.frame.capturedTimeBucket, "14:00-15:00")

        // Missing EXIF must NEVER fabricate a time bucket and must hide time in UI
        XCTAssertFalse(noExifRes.metadata.hasReliableCaptureTime)
        XCTAssertNil(noExifRes.metadata.capturedTimestamp)
        XCTAssertEqual(noExifRes.frame.capturedTimeBucket, OnDevicePhotoAnalyzer.unknownTimeBucket)
        XCTAssertNil(FrameLocalMetadata.displayTimeText(for: noExifRes.frame, metadata: noExifRes.metadata, isBuiltInDemo: false))

        // Outbound schema still passes with "unknown" protocol placeholder
        let audit = PrivacyFirewall.inspectOutboundPayload(
            OutboundPrivacyPayload(tripId: "exif_test", userConfirmedAudit: true, frames: [morningRes.frame, noExifRes.frame])
        )
        XCTAssertTrue(audit.isAllowed, "Unknown time bucket must pass schema: \(audit.violations)")

        // >2h real EXIF gap splits into two real chapters ("清晨", "午后")
        let chapters = OnDevicePhotoAnalyzer.buildRealTimeChapters(
            frames: [morningRes.frame, afternoonRes.frame, noExifRes.frame],
            metadataByToken: [
                morningToken: morningRes.metadata,
                afternoonToken: afternoonRes.metadata,
                noExifToken: noExifRes.metadata,
            ]
        )
        XCTAssertEqual(chapters.count, 2)
        XCTAssertEqual(chapters[0].title, "清晨")
        XCTAssertEqual(chapters[1].title, "午后")
    }

    func testUtilityImageAutoMovesToUnselectedWithPlainReason() async throws {
        struct StubUtilityProvider: ImageAestheticsProvider {
            let utilityWidth: Int
            func evaluate(cgImage: CGImage) async -> (score: Double?, isUtility: Bool)? {
                if cgImage.width == utilityWidth {
                    return (0.25, true)
                }
                return (0.85, false)
            }
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroBatchA-Util-\(UUID().uuidString)", isDirectory: true)
        let assetStore = LocalAssetStore(baseDirectory: tempDir)

        let normalCG = try XCTUnwrap(LocalAssetStore.shared.loadDownsampledCGImage(for: BuiltInFixtures.heroToken, tier: .analysis))
        let utilCG = try makeSolidImageWithSharpCenter(width: 320, height: 480)
        let normalData = try makeJPEGData(from: normalCG, exifDateTimeOriginal: nil)
        let utilData = try makeJPEGData(from: utilCG, exifDateTimeOriginal: nil)

        let normalToken = try assetStore.registerImportedImageData(normalData, tripId: "util_test")
        let utilToken = try assetStore.registerImportedImageData(utilData, tripId: "util_test")

        let analyzer = OnDevicePhotoAnalyzer(
            assetStore: assetStore,
            aestheticsProvider: StubUtilityProvider(utilityWidth: 320)
        )
        let batch = await analyzer.analyzeBatch(assetTokens: [normalToken, utilToken])
        XCTAssertEqual(batch.utilityCount, 1)

        let utilFrame = try XCTUnwrap(batch.frames.first(where: { $0.assetToken == utilToken }))
        XCTAssertTrue(utilFrame.isCulled, "Utility screenshot/document must auto-move to 暂未选中")
        XCTAssertEqual(utilFrame.cullReason, "是截图 / 文档")
        XCTAssertEqual(batch.localMetadataByToken[utilToken]?.isUtility, true)
        XCTAssertEqual(batch.localMetadataByToken[utilToken]?.cullReasonTag, "是截图 / 文档")

        let normalFrame = try XCTUnwrap(batch.frames.first(where: { $0.assetToken == normalToken }))
        XCTAssertFalse(normalFrame.isCulled)
        XCTAssertNotNil(batch.localMetadataByToken[normalToken]?.selectionReason)
    }

    func testSubjectROISharpnessSavesBokehPortraitFromFalseBlurCulling() throws {
        // Create an image with 85% smooth creamy bokeh background and a sharp crisp center subject
        let bokehImage = try makeSolidImageWithSharpCenter(width: 240, height: 240)
        let fullSharpness = OnDevicePhotoAnalyzer.computeLaplacianSharpness(cgImage: bokehImage, roi: nil)
        let subjectBox = SaliencyBox(x: 0.35, y: 0.35, width: 0.30, height: 0.30)
        let roiSharpness = OnDevicePhotoAnalyzer.computeLaplacianSharpness(cgImage: bokehImage, roi: subjectBox)

        XCTAssertGreaterThan(roiSharpness, fullSharpness, "Subject-ROI sharpness must outscore full-frame bokeh average")
        XCTAssertGreaterThan(roiSharpness, 0.50, "Sharp subject with smooth bokeh must never be flagged as blurry")
    }

    // MARK: - Gate 0 Bugfix Regression: Smiling Squint & Group Photo EAR Tolerance

    func testSmilingSquintAndGroupPhotoNotMisclassifiedAsClosedEyes() {
        // 1. Open-mouth laughing lips & wide smile lips are detected cleanly
        let laughingOuterLips: [CGPoint] = [
            CGPoint(x: 0.28, y: 0.34),
            CGPoint(x: 0.50, y: 0.38),
            CGPoint(x: 0.72, y: 0.34),
            CGPoint(x: 0.50, y: 0.20),
        ]
        let laughingInnerLips: [CGPoint] = [
            CGPoint(x: 0.34, y: 0.31),
            CGPoint(x: 0.50, y: 0.34),
            CGPoint(x: 0.66, y: 0.31),
            CGPoint(x: 0.50, y: 0.23),
        ]
        XCTAssertTrue(
            OnDevicePhotoAnalyzer.detectSmile(outerLipPoints: laughingOuterLips, innerLipPoints: laughingInnerLips),
            "Big open-mouth laugh should be detected as smiling"
        )

        let neutralClosedLips: [CGPoint] = [
            CGPoint(x: 0.38, y: 0.28),
            CGPoint(x: 0.50, y: 0.30),
            CGPoint(x: 0.62, y: 0.28),
            CGPoint(x: 0.50, y: 0.26),
        ]
        XCTAssertFalse(
            OnDevicePhotoAnalyzer.detectSmile(outerLipPoints: neutralClosedLips),
            "Neutral relaxed mouth must not be misclassified as smiling"
        )

        // 2. Rotation-invariant EAR handles tilted head without shrinking eye aspect ratio
        let tiltedOpenEye: [CGPoint] = [
            CGPoint(x: 0.20, y: 0.50),
            CGPoint(x: 0.30, y: 0.58),
            CGPoint(x: 0.40, y: 0.60),
            CGPoint(x: 0.32, y: 0.51),
        ]
        let tiltedEAR = OnDevicePhotoAnalyzer.computeEyeAspectRatio(points: tiltedOpenEye) ?? 0
        XCTAssertGreaterThan(tiltedEAR, 0.18, "Tilted open eye should keep EAR above open threshold")

        // 3. Laughing squint (EAR 0.115 with smile) must NEVER be flagged as eyes closed (false)
        let soloLaughingSquint = OnDevicePhotoAnalyzer.evaluateEyesOpenDecision(faceSignals: [
            .init(averageEAR: 0.115, isSmiling: true, faceAreaRatio: 0.08),
        ])
        XCTAssertNotEqual(soloLaughingSquint, false, "Laughing squint portrait must not be marked eyesOpenDetected == false")

        // 4. Natural narrow/almond eyes (EAR 0.125 without smile) must not be falsely flagged closed under relaxed floor (0.105)
        let naturalNarrowEyes = OnDevicePhotoAnalyzer.evaluateEyesOpenDecision(faceSignals: [
            .init(averageEAR: 0.125, isSmiling: false, faceAreaRatio: 0.07),
        ])
        XCTAssertNotEqual(naturalNarrowEyes, false, "Moderate narrow eyes (EAR 0.125) must not be treated as blinked")

        // 5. Group photo where largest foreground friend laughs with squinty eyes (0.10) while 2 friends are open (0.24)
        let groupLaughingDecision = OnDevicePhotoAnalyzer.evaluateEyesOpenDecision(faceSignals: [
            .init(averageEAR: 0.10, isSmiling: true, faceAreaRatio: 0.06),
            .init(averageEAR: 0.24, isSmiling: true, faceAreaRatio: 0.04),
            .init(averageEAR: 0.23, isSmiling: false, faceAreaRatio: 0.035),
        ])
        XCTAssertEqual(groupLaughingDecision, true, "Happy group photo with laughing squint and open companions must remain eyes-open")

        // 6. Small distant face in group shot (area < 0.025 on 512px buffer) must not trigger false closed-eye verdict
        let tinyFaceDecision = OnDevicePhotoAnalyzer.evaluateEyesOpenDecision(faceSignals: [
            .init(averageEAR: 0.09, isSmiling: false, faceAreaRatio: 0.015),
        ])
        XCTAssertNotEqual(tinyFaceDecision, false, "Low-resolution small face landmarks must not falsely cull as closed eyes")

        // 7. Genuine solo non-smiling tight blink (EAR 0.07, large face) still flags closed eyes
        let genuineSoloBlink = OnDevicePhotoAnalyzer.evaluateEyesOpenDecision(faceSignals: [
            .init(averageEAR: 0.07, isSmiling: false, faceAreaRatio: 0.09),
        ])
        XCTAssertEqual(genuineSoloBlink, false, "Clear solo non-smiling blink must still be detected as closed eyes")

        // 8. Standalone multi-person group photo is NEVER auto-culled as "眼睛闭了", even if eyesOpenDetected were false
        let groupFrame = SemanticFrame(
            assetToken: "asset://gate0/group_laugh",
            aspectRatio: 1.33,
            orientation: .landscape,
            aestheticsScore: 0.82,
            sharpnessScore: 0.78,
            sceneCategory: .portrait,
            semanticTags: ["people", "dining_room"],
            dominantPalette: ["#222222", "#888888", "#CCCCCC", "#AA7755", "#EFEFEF"],
            saliencyBox: SaliencyBox(x: 0.1, y: 0.1, width: 0.8, height: 0.8),
            clusterId: "cluster_01",
            relativeStopLabel: "第 01 张 · 人像",
            capturedTimeBucket: "19:00-20:00",
            containsPortrait: true,
            groupScale: .group
        )
        let groupMeta = FrameLocalMetadata(
            hasReliableCaptureTime: true,
            eyesOpenDetected: false,
            detectedFaceCount: 3,
            peopleCountBucket: .smallGroup
        )
        XCTAssertFalse(
            OnDevicePhotoAnalyzer.shouldAutoCullForClosedEyes(frame: groupFrame, metadata: groupMeta, remainingSelectedCount: 4),
            "Unique multi-person group photo must never be auto-culled as 眼睛闭了"
        )

        var soloFrame = groupFrame
        soloFrame.groupScale = .solo
        let soloMeta = FrameLocalMetadata(
            hasReliableCaptureTime: true,
            eyesOpenDetected: false,
            detectedFaceCount: 1,
            peopleCountBucket: .solo
        )
        XCTAssertTrue(
            OnDevicePhotoAnalyzer.shouldAutoCullForClosedEyes(frame: soloFrame, metadata: soloMeta, remainingSelectedCount: 4),
            "Clear solo closed-eye portrait in a multi-photo batch can still be culled"
        )
    }

    // MARK: - Synthetic Image Helpers

    private func makeJPEGData(from cgImage: CGImage, exifDateTimeOriginal: String?) throws -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else {
            throw NSError(domain: "Test", code: 1)
        }
        var props: [CFString: Any] = [:]
        if let exifDateTimeOriginal {
            props[kCGImagePropertyExifDictionary] = [
                kCGImagePropertyExifDateTimeOriginal: exifDateTimeOriginal,
            ]
        }
        CGImageDestinationAddImage(dest, cgImage, props.isEmpty ? nil : (props as CFDictionary))
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "Test", code: 2)
        }
        return data as Data
    }

    private func makeSolidImageWithSharpCenter(width: Int, height: Int) throws -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "Test", code: 3)
        }
        // Smooth uniform bokeh background
        ctx.setFillColor(CGColor(colorSpace: cs, components: [0.42, 0.44, 0.46, 1.0])!)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        // Crisp moderate-contrast subject detail strictly inside center ~6% area (simulating shallow-DOF portrait bokeh)
        let cx0 = Int(Double(width) * 0.40)
        let cx1 = Int(Double(width) * 0.60)
        let cy0 = Int(Double(height) * 0.40)
        let cy1 = Int(Double(height) * 0.60)
        let step = 4
        for y in stride(from: cy0, to: cy1, by: step) {
            for x in stride(from: cx0, to: cx1, by: step) {
                let bright = ((x / step) + (y / step)) % 2 == 0
                let v: CGFloat = bright ? 0.56 : 0.34
                ctx.setFillColor(CGColor(colorSpace: cs, components: [v, v, v, 1.0])!)
                ctx.fill(CGRect(x: x, y: y, width: step, height: step))
            }
        }
        guard let img = ctx.makeImage() else {
            throw NSError(domain: "Test", code: 4)
        }
        return img
    }
}
