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
}
