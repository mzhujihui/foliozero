import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FolioZeroKit

final class V1Wave2HomeAndExportTests: XCTestCase {
    // MARK: - Helpers

    private func makeSampleRecommendedCard(
        id: String = "rec_roll_1",
        title: String = "河畔散步",
        curatedCount: Int = 6,
        totalClusterCount: Int = 18,
        earliestDate: Date
    ) -> RecommendedAlbumCard {
        let ids = (0..<curatedCount).map { "local_\($0)" }
        let dna = FolioHonestFirstLaunchSample.flagshipSamples[0].makeSnapshot().computedStyleDNA()
        return RecommendedAlbumCard(
            id: id,
            title: title,
            subtitle: "精选 \(curatedCount) 张",
            badgeLabel: "日光画报",
            coverLocalIdentifier: ids[0],
            previewLocalIdentifiers: Array(ids.prefix(4)),
            assetLocalIdentifiers: ids,
            totalClusterPhotoCount: totalClusterCount,
            favoriteCount: 2,
            earliestCreationDate: earliestDate,
            latestCreationDate: earliestDate.addingTimeInterval(1800),
            previewDNA: dna,
            localAvailableSampleCount: curatedCount,
            sampleCount: curatedCount
        )
    }

    // MARK: - 1. Home Hero Honest Routing (Zero-Fabrication Guardrail)

    func testHomeHeroNotDeterminedFallsBackToManualGlassineWithAutoScanLink() {
        let now = Date()
        let fakeCard = makeSampleRecommendedCard(earliestDate: now)
        let state = FolioGalleryHomeHeroState.resolve(
            accessStatus: .notDetermined,
            isFeatureEnabled: false,
            isMaskedInBackground: false,
            isScanning: false,
            cards: [fakeCard],
            emptyStateMessage: nil
        )
        XCTAssertEqual(state, .manualGlassineWelcome(secondaryAction: .requestAutoScan, authorizedEmptyHint: nil))
    }

    func testHomeHeroDeniedFallsBackToManualGlassineWithoutAutoScanLink() {
        let state = FolioGalleryHomeHeroState.resolve(
            accessStatus: .denied,
            isFeatureEnabled: false,
            isMaskedInBackground: false,
            isScanning: false,
            cards: [],
            emptyStateMessage: nil
        )
        XCTAssertEqual(state, .manualGlassineWelcome(secondaryAction: .none, authorizedEmptyHint: nil))
    }

    func testHomeHeroAuthorizedPausedAndLimitedEmptyExposeExplicitRecoveryActions() {
        let paused = FolioGalleryHomeHeroState.resolve(
            accessStatus: .authorized,
            isFeatureEnabled: false,
            isMaskedInBackground: false,
            isScanning: false,
            cards: [],
            emptyStateMessage: nil
        )
        XCTAssertEqual(paused, .manualGlassineWelcome(secondaryAction: .reenableAutoScan, authorizedEmptyHint: nil))

        let limitedEmpty = FolioGalleryHomeHeroState.resolve(
            accessStatus: .limited,
            isFeatureEnabled: true,
            isMaskedInBackground: false,
            isScanning: false,
            cards: [],
            emptyStateMessage: nil
        )
        guard case .manualGlassineWelcome(let secondary, let hint) = limitedEmpty else {
            return XCTFail("Expected manualGlassineWelcome for limited empty state")
        }
        XCTAssertEqual(secondary, .manageLimitedPhotos)
        XCTAssertNotNil(hint)
    }

    func testHomeHeroAuthorizedWithQualifyingRollSurfacesUnsealCard() {
        let now = Date()
        let first = makeSampleRecommendedCard(id: "r1", title: "周六午后", curatedCount: 6, totalClusterCount: 32, earliestDate: now)
        let second = makeSampleRecommendedCard(id: "r2", title: "雨夜电车", curatedCount: 4, totalClusterCount: 4, earliestDate: now.addingTimeInterval(-86400))

        let state = FolioGalleryHomeHeroState.resolve(
            accessStatus: .authorized,
            isFeatureEnabled: true,
            isMaskedInBackground: false,
            isScanning: false,
            cards: [first, second],
            emptyStateMessage: nil
        )

        XCTAssertEqual(state, .unsealRecommendedRoll(primary: first, remainingCount: 1))
        let headlineBurst = FolioGalleryHomeHeroState.unsealHeroHeadline(for: first)
        XCTAssertTrue(headlineBurst.contains("32 张连拍"))
        XCTAssertTrue(headlineBurst.contains("6 张高光"))

        let headlineExact = FolioGalleryHomeHeroState.unsealHeroHeadline(for: second)
        XCTAssertTrue(headlineExact.contains("雨夜电车"))
        XCTAssertTrue(headlineExact.contains("4 张高光"))
        XCTAssertFalse(headlineExact.contains("连拍"))
    }

    func testHomeHeroAuthorizedWithZeroQualifyingRollsFallsBackHonestly() {
        let state = FolioGalleryHomeHeroState.resolve(
            accessStatus: .authorized,
            isFeatureEnabled: true,
            isMaskedInBackground: false,
            isScanning: false,
            cards: [],
            emptyStateMessage: nil
        )
        guard case .manualGlassineWelcome(let secondaryAction, let hint) = state else {
            return XCTFail("Expected manualGlassineWelcome fallback when authorized with 0 rolls")
        }
        XCTAssertEqual(secondaryAction, .none)
        XCTAssertNotNil(hint)
        XCTAssertFalse(hint?.isEmpty ?? true)
    }

    func testHomeHeroAuthorizedMaskedInBackgroundNeverExposesPrivateUnsealCard() {
        let card = makeSampleRecommendedCard(earliestDate: Date())
        let state = FolioGalleryHomeHeroState.resolve(
            accessStatus: .authorized,
            isFeatureEnabled: true,
            isMaskedInBackground: true,
            isScanning: false,
            cards: [card],
            emptyStateMessage: nil
        )
        XCTAssertEqual(state, .manualGlassineWelcome(secondaryAction: .none, authorizedEmptyHint: nil))
    }

    func testUnsealHeroBadgePeriodFormatsTodayYesterdayAndWeekdayAccurately() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let now = cal.date(from: DateComponents(year: 2026, month: 5, day: 16, hour: 19, minute: 30))! // Saturday
        let todayAfternoon = cal.date(from: DateComponents(year: 2026, month: 5, day: 16, hour: 15, minute: 10))!
        let yesterdayEvening = cal.date(from: DateComponents(year: 2026, month: 5, day: 15, hour: 19, minute: 0))!
        let olderDate = cal.date(from: DateComponents(year: 2026, month: 5, day: 2, hour: 9, minute: 15))!

        XCTAssertEqual(
            FolioGalleryHomeHeroState.unsealHeroBadgePeriod(
                for: makeSampleRecommendedCard(earliestDate: todayAfternoon),
                now: now,
                calendar: cal
            ),
            "今天午后"
        )
        XCTAssertEqual(
            FolioGalleryHomeHeroState.unsealHeroBadgePeriod(
                for: makeSampleRecommendedCard(earliestDate: yesterdayEvening),
                now: now,
                calendar: cal
            ),
            "昨天傍晚"
        )
        XCTAssertEqual(
            FolioGalleryHomeHeroState.unsealHeroBadgePeriod(
                for: makeSampleRecommendedCard(earliestDate: olderDate),
                now: now,
                calendar: cal
            ),
            "05.02 清晨"
        )
    }

    // MARK: - 2. Export Panel 3-Tier Caption Presentation & Custom Caption Preservation

    func testExportCaptionThreeTierSwitchingAndCustomCaptionPreservation() {
        let minimal = FolioExportCaptionPresentation.resolve(
            style: .minimal,
            generatedCaption: "周六午后 · 河边散步",
            userCustomCaption: nil
        )
        XCTAssertEqual(minimal.displayText, "周六午后 · 河边散步")
        XCTAssertTrue(minimal.showsCopyButton)
        XCTAssertFalse(minimal.showsNoneCaptionHint)

        let plain = FolioExportCaptionPresentation.resolve(
            style: .atmosphere,
            generatedCaption: "周六午后的河边散步。把顺眼的光影记下来。",
            userCustomCaption: nil
        )
        XCTAssertTrue(plain.showsCopyButton)
        XCTAssertNotEqual(minimal.displayText, plain.displayText)

        let none = FolioExportCaptionPresentation.resolve(
            style: .whitespace,
            generatedCaption: "",
            userCustomCaption: nil
        )
        XCTAssertEqual(none.displayText, "")
        XCTAssertFalse(none.showsCopyButton)
        XCTAssertTrue(none.showsNoneCaptionHint)

        // Switching to "不附文案" must hide copy box without wiping user's custom caption; switching back restores it!
        let noneWithCustom = FolioExportCaptionPresentation.resolve(
            style: .whitespace,
            generatedCaption: "周六午后 · 河边散步",
            userCustomCaption: "记下这一天的风和阳光"
        )
        XCTAssertEqual(noneWithCustom.displayText, "")
        XCTAssertFalse(noneWithCustom.showsCopyButton)
        XCTAssertTrue(noneWithCustom.showsNoneCaptionHint)
        XCTAssertTrue(noneWithCustom.preservesUserCustomCaption)

        let backToMinimal = FolioExportCaptionPresentation.resolve(
            style: .minimal,
            generatedCaption: "周六午后 · 河边散步",
            userCustomCaption: "记下这一天的风和阳光"
        )
        XCTAssertEqual(backToMinimal.displayText, "记下这一天的风和阳光")
        XCTAssertTrue(backToMinimal.showsCopyButton)
        XCTAssertTrue(backToMinimal.preservesUserCustomCaption)
    }

    // MARK: - 3. Reveal Video Toggle Binding Cache Invalidation

    @MainActor
    func testRevealVideoExportBindingInvalidatesOnAudioAndMicroStampToggle() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("fz-wave2-binding-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = SurfaceStore(
            storageURL: tempURL,
            autoLoadBuiltInIfEmpty: true,
            startWithEmptyLandingWhenNoUserProject: false
        )
        let defaultKey = store.revealVideoExportBindingKey(
            configuration: FolioRevealVideoExporter.ExportConfiguration(
                includeMicroStamp: true,
                includePaperAudio: true
            )
        )
        let mutedKey = store.revealVideoExportBindingKey(
            configuration: FolioRevealVideoExporter.ExportConfiguration(
                includeMicroStamp: true,
                includePaperAudio: false
            )
        )
        let noStampKey = store.revealVideoExportBindingKey(
            configuration: FolioRevealVideoExporter.ExportConfiguration(
                includeMicroStamp: false,
                includePaperAudio: true
            )
        )
        let bothOffKey = store.revealVideoExportBindingKey(
            configuration: FolioRevealVideoExporter.ExportConfiguration(
                includeMicroStamp: false,
                includePaperAudio: false
            )
        )

        let keys = [defaultKey, mutedKey, noStampKey, bothOffKey]
        for i in 0..<keys.count {
            for j in (i + 1)..<keys.count {
                XCTAssertNotEqual(keys[i], keys[j], "Every combination of paper audio & micro-stamp toggles must yield a unique cache binding")
            }
        }
    }

    // MARK: - 4. Plain-Language De-Jargon & Official Specimens Integrity

    func testPrimaryControlsDeJargonedAndFourOfficialSpecimensIncludeDaylightPress() {
        XCTAssertEqual(FolioDialTab.style.title, "版式")
        XCTAssertEqual(FolioDialTab.film.title, "胶片")
        XCTAssertEqual(FolioDialTab.text.title, "文字")
        XCTAssertEqual(FolioDialTab.export.title, "导出")
        XCTAssertFalse(FolioDialTab.allCases.map(\.title).contains("刊格"))

        XCTAssertEqual(MomentsCopyStyle.allCases.map(\.label), ["极简", "平实", "不附文案"])

        let samples = FolioHonestFirstLaunchSample.flagshipSamples
        XCTAssertEqual(samples.count, 4)
        XCTAssertTrue(samples.contains(where: { $0.stylePack == .daylightPress && $0.styleTag == "日光画报" }))
        XCTAssertTrue(samples.contains(where: { $0.stylePack == .warmCotton && $0.styleTag == "素棉日刊" }))
        XCTAssertTrue(samples.contains(where: { $0.stylePack == .darkroomNoir && $0.styleTag == "暗房黑刊" }))
        XCTAssertTrue(samples.contains(where: { $0.stylePack == .silverScope && $0.styleTag == "银盐宽幅" }))

        XCTAssertTrue(LocalAssetStore.backupPolicy.excludesWorkingCopiesFromSystemBackup)
        XCTAssertFalse(LocalAssetStore.backupPolicy.plainLanguageExplanation.isEmpty)
    }

    // MARK: - 5. Reveal Video Finale Micro-Stamp Hairline Symmetry

    func testMicroStampHairlineSpansFullLineWidthSymmetricallyAndRightAligned() {
        let rightEdge: CGFloat = 1012.0
        let textTopY: CGFloat = 1822.0
        let lineWidth: CGFloat = 196.0
        let canvasHeight: CGFloat = 1920.0

        let ruleRect = FolioRevealVideoExporter.computeMicroStampRuleRect(
            rightEdge: rightEdge,
            textTopY: textTopY,
            lineWidth: lineWidth,
            canvasHeight: canvasHeight
        )

        XCTAssertEqual(ruleRect.width, lineWidth, accuracy: 1.0, "Copper hairline should span the full No.00X · 零印 width instead of only the trailing two glyphs")
        XCTAssertEqual(ruleRect.maxX, rightEdge, accuracy: 1.0, "Copper hairline right edge must align cleanly with the text right edge")
        XCTAssertEqual(ruleRect.minX, rightEdge - lineWidth, accuracy: 1.0, "Copper hairline left edge must align cleanly with the text left edge")
        XCTAssertEqual(ruleRect.height, 1.5, accuracy: 0.01, "0.75pt hairline at 1080p must remain 1.5px crisp")
    }

    // MARK: - 6. R1 Audit P1-1: Daylight Press Multi-Page Deck Cover & Full-Book Porcelain Paper Texture

    private func makeTestCGImage(width: Int = 900, height: Int = 1200, r: UInt8, g: UInt8, b: UInt8) throws -> CGImage {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let off = (y * width + x) * 4
                pixels[off] = r
                pixels[off + 1] = g
                pixels[off + 2] = b
                pixels[off + 3] = 255
            }
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage())
    }

    func testDaylightPressMultiPageDeckCoverAndInteriorPorcelainTextureConsistency() throws {
        let specs: [(String, Double, SceneCategory, UInt8, UInt8, UInt8)] = [
            ("hero", 0.75, .portrait, 198, 152, 126),
            ("food", 1.33, .indoor, 192, 126, 72),
            ("wide", 1.60, .daylight, 118, 148, 178),
            ("cafe", 0.80, .goldenHour, 184, 156, 122),
            ("park", 1.25, .daylight, 108, 142, 98),
            ("close", 0.75, .portrait, 190, 148, 124),
        ]
        var frames: [SemanticFrame] = []
        var images: [String: CGImage] = [:]
        for (idx, spec) in specs.enumerated() {
            let tok = "asset://r1_daylight_deck/\(spec.0)"
            let w = spec.1 >= 1.0 ? 1200 : 900
            let h = Int((Double(w) / spec.1).rounded())
            images[tok] = try makeTestCGImage(width: w, height: h, r: spec.3, g: spec.4, b: spec.5)
            frames.append(SemanticFrame(
                assetToken: tok,
                aspectRatio: spec.1,
                orientation: spec.1 >= 1.0 ? .landscape : .portrait,
                aestheticsScore: 0.92 - Double(idx) * 0.02,
                sharpnessScore: 0.90,
                sceneCategory: spec.2,
                semanticTags: [spec.0],
                dominantPalette: ["#FAF9F6", "#C89872"],
                saliencyBox: SaliencyBox(x: 0.2, y: 0.18, width: 0.6, height: 0.62),
                clusterId: "c_\(idx)",
                isCulled: false,
                relativeStopLabel: "stop_\(idx)",
                capturedTimeBucket: "afternoon",
                locked: idx == 0,
                containsPortrait: spec.2 == .portrait
            ))
        }

        let snap = FolioSnapshot(
            tripId: "r1_daylight_deck_test",
            title: "白川日光",
            narrativeAnchor: "白川日光",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            artboardDraft: RealPhotoArtboardDraft(
                layoutKind: .daylightEditorial,
                selectedTokens: frames.map(\.assetToken),
                customTitle: "白川日光",
                toneVariantIndex: FolioStylePack.daylightPress.defaultToneVariant,
                stylePack: .daylightPress
            )
        )

        let built = try XCTUnwrap(
            RealPhotoArtboardEngine.buildOfflineNativeDeck(
                from: snap,
                imageProvider: { images[$0] }
            )
        )
        XCTAssertGreaterThanOrEqual(built.pageOutputs.count, 3)

        // Cover must use daylightEditorial layout with hairline masthead rules (never falling back to coverBleed)
        let coverDoc = try XCTUnwrap(built.pageOutputs.first?.document)
        XCTAssertEqual(coverDoc.direction.axes.layout, RealPhotoArtboardLayoutKind.daylightEditorial.rawValue)
        XCTAssertEqual(coverDoc.direction.voice, "日光画报")
        XCTAssertTrue(
            coverDoc.nodes.contains(where: { node in
                if case .line = node { return true }
                return false
            }),
            "Daylight Press multi-page cover must preserve editorial hairline rule nodes"
        )

        // Every light porcelain page in the Daylight Press multi-page deck (cover, interiors, finale, colophon)
        // must carry subtle porcelain fiber + low grain, and NO page in the book may fall back to warm cotton #766348 cast!
        var verifiedLightPorcelainPages = 0
        for (idx, output) in built.pageOutputs.enumerated() {
            let textures: [ArtboardCanvasTexture] = output.document.designSystem.textures ?? []
            if let fiber = textures.first(where: { $0.kind == .paperFiber }) {
                XCTAssertNotEqual(fiber.color, "#766348", "Page \(idx) must never fall back to warm cotton #766348 fiber")
                XCTAssertEqual(fiber.color, "#B6B3AC", "Page \(idx) light paper must use neutral porcelain fiber")
                XCTAssertLessThanOrEqual(fiber.intensity, 0.08, "Page \(idx) porcelain paper fiber must stay ultra-subtle")

                let grainOpt: ArtboardCanvasTexture? = textures.first(where: { $0.kind == .filmGrain })
                let grain = try XCTUnwrap(grainOpt, "Page \(idx) missing filmGrain texture")
                XCTAssertLessThanOrEqual(grain.intensity, 0.06, "Page \(idx) porcelain film grain must stay clean and restrained")
                verifiedLightPorcelainPages += 1
            } else {
                // Dark cinema accent page (if present) must explicitly be a dark cinemaSequence page
                XCTAssertEqual(
                    output.document.direction.axes.layout,
                    RealPhotoArtboardLayoutKind.cinemaSequence.rawValue,
                    "Only dark cinemaSequence accent pages may omit light paperFiber (failed at page \(idx))"
                )
            }
        }
        XCTAssertGreaterThanOrEqual(
            verifiedLightPorcelainPages,
            4,
            "Daylight Press multi-page deck must verify porcelain texture across cover, interiors, finale & colophon"
        )
    }

    // MARK: - 7. R1 Audit P1-2 & Minimal Copy No-Generic-Hashtag & P2-1/P2-3 Regressions

    @MainActor
    func testCustomPostCaptionPersistenceWhitespacePriorityAndCleanMinimalCopy() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("fz-r1-caption-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = SurfaceStore(
            storageURL: tempURL,
            autoLoadBuiltInIfEmpty: true,
            startWithEmptyLandingWhenNoUserProject: false
        )

        // Minimal Xiaohongshu copy must NEVER append generic filler hashtags
        let autoMinimal = SocialCopyGenerator.xiaohongshuCopy(for: store.snapshot, style: .minimal, slideCount: 7)
        XCTAssertTrue(autoMinimal.hashtags.isEmpty, "Minimal caption tier must not append generic hashtags: \(autoMinimal.hashtags)")
        XCTAssertFalse(autoMinimal.fullCopyText.contains("#日常记录"))
        XCTAssertFalse(autoMinimal.fullCopyText.contains("#生活碎片"))

        // Persist user hand-written post caption via store.setCustomPostCaption
        let custom = "在河边吹了半小时晚风"
        store.setCustomPostCaption(custom)
        XCTAssertEqual(store.snapshot.resolvedArtboardDraft().customPostCaption, custom)

        // .whitespace emits empty output across both generator & UI while preserving stored customPostCaption!
        let xhsNone = SocialCopyGenerator.xiaohongshuCopy(for: store.snapshot, style: .whitespace, slideCount: 7)
        XCTAssertEqual(xhsNone.fullCopyText, "")
        XCTAssertEqual(store.snapshot.resolvedArtboardDraft().customPostCaption, custom)

        // Switching back to .minimal or .atmosphere restores the user's hand-written caption untouched
        let xhsMinimalWithCustom = SocialCopyGenerator.xiaohongshuCopy(for: store.snapshot, style: .minimal, slideCount: 7)
        XCTAssertEqual(xhsMinimalWithCustom.fullCopyText, custom)
        let xhsPlainWithCustom = SocialCopyGenerator.xiaohongshuCopy(for: store.snapshot, style: .atmosphere, slideCount: 7)
        XCTAssertEqual(xhsPlainWithCustom.fullCopyText, custom)

        // Clearing customPostCaption restores clean auto-generated minimal copy
        store.setCustomPostCaption(nil)
        XCTAssertNil(store.snapshot.resolvedArtboardDraft().customPostCaption)
        let restoredMinimal = SocialCopyGenerator.xiaohongshuCopy(for: store.snapshot, style: .minimal, slideCount: 7)
        XCTAssertFalse(restoredMinimal.fullCopyText.isEmpty)
        XCTAssertTrue(restoredMinimal.hashtags.isEmpty)
    }

    func testProtocolAliasDaylightEditorialAndLegacyWorkingCopyBackupSelfHeal() throws {
        XCTAssertEqual(
            RealPhotoArtboardLayoutKind.fromProtocolIdentifier("daylightEditorial"),
            .daylightEditorial
        )

        // Simulate a legacy pre-upgrade working file whose per-file isExcludedFromBackup flag was false inside an excluded working dir
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fz-r1-legacy-backup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let assetStore = LocalAssetStore(baseDirectory: tempDir)
        let cg = try makeTestCGImage(width: 120, height: 160, r: 160, g: 150, b: 140)
        let mutableData = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(mutableData, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let reg = try assetStore.registerStreamingImageData(
            mutableData as Data,
            tripId: "legacy_backup_test",
            commitRegistryImmediately: true
        )
        var fileURL = try XCTUnwrap(assetStore.fileURL(for: reg.token))

        // Explicitly clear per-file flag to simulate pre-Wave1 legacy file
        var cleared = URLResourceValues()
        cleared.isExcludedFromBackup = false
        try fileURL.setResourceValues(cleared)

        // Readback must self-heal and confirm backup exclusion via parent directory policy
        XCTAssertTrue(assetStore.isAssetExcludedFromBackup(for: reg.token))
    }

    // MARK: - 9. Privacy Seal Hero Redesign & Cross-Sheet De-Jargon Regression Guards

    @MainActor
    func testPrivacySealPresentationUsesRealPreflightAndHonestTransmissionStates() throws {
        let baseFrames = BuiltInFixtures.kyotoFrames().filter { !$0.isCulled }

        // 1. Empty home (0 frames): real PrivacyFirewall produces INVALID_FRAMES_COUNT,
        //    must NEVER false-positive as a sensitive field violation!
        let emptyPayload = OutboundPrivacyPayload(
            tripId: "empty_home_check",
            userConfirmedAudit: false,
            editorialGoal: nil,
            narrativeAnchor: nil,
            narrativeStyle: .editorialClassic,
            frames: []
        )
        let (_, emptyReport) = PrivacyFirewall.encodeAndInspectOutboundPayload(emptyPayload)
        XCTAssertTrue(emptyReport.isFrameCountOutOfRangeViolation)
        XCTAssertFalse(emptyReport.hasContentPrivacyViolation, "0 frames alone is a count bound, never a sensitive-field violation")

        let offlineEmpty = FolioPrivacySealPresentation.resolve(
            report: emptyReport,
            outboundState: .localPreflight,
            hasPendingRemotePrompt: false,
            isRemoteServerConfigured: false,
            eligibleFrameCount: 0,
            totalFrameCount: 0
        )
        XCTAssertEqual(offlineEmpty.heroCounter, "0 B")
        XCTAssertEqual(offlineEmpty.heroHeadline, "原图不出手机")
        XCTAssertEqual(offlineEmpty.signalLabel, "纯离线暗房 · 断网可用")
        XCTAssertEqual(offlineEmpty.signalTone, .verifiedOffline)
        XCTAssertEqual(offlineEmpty.footerModeLabel, "纯离线暗房")
        XCTAssertNil(offlineEmpty.liveStatusNote)
        XCTAssertFalse(offlineEmpty.showsRemoteDisclosureInDetails)

        // Core 3 promise badges must keep precise wording: "原图零上传" & "工作图不备份"
        XCTAssertEqual(offlineEmpty.pillars.count, 3)
        XCTAssertEqual(offlineEmpty.pillars.map(\.title), ["原图零上传", "零账号", "不改原片"])
        XCTAssertEqual(offlineEmpty.pillars.map(\.caption), ["断网也能做", "免登录即用", "工作图不备份"])
        for pillar in offlineEmpty.pillars {
            XCTAssertLessThanOrEqual(pillar.title.count, 6)
            XCTAssertLessThanOrEqual(pillar.caption.count, 8)
            XCTAssertFalse(pillar.caption.contains("未开启"))
        }

        // 2. Normal photo set (6 frames): real preflight passes cleanly in offline mode
        let normalFrames = Array(baseFrames.prefix(6))
        let normalPayload = OutboundPrivacyPayload(
            tripId: "normal_set_check",
            userConfirmedAudit: false,
            editorialGoal: nil,
            narrativeAnchor: "京都午后",
            narrativeStyle: .editorialClassic,
            frames: normalFrames
        )
        let (_, normalReport) = PrivacyFirewall.encodeAndInspectOutboundPayload(normalPayload)
        XCTAssertFalse(normalReport.hasContentPrivacyViolation)
        let normalSeal = FolioPrivacySealPresentation.resolve(
            report: normalReport,
            outboundState: .localPreflight,
            hasPendingRemotePrompt: false,
            isRemoteServerConfigured: false,
            eligibleFrameCount: normalFrames.count,
            totalFrameCount: normalFrames.count
        )
        XCTAssertEqual(normalSeal.signalTone, .verifiedOffline)
        XCTAssertEqual(normalSeal.footerModeLabel, "纯离线暗房")
        XCTAssertNil(normalSeal.liveStatusNote)

        // 3. Over-60 photo set (65 frames): real PrivacyFirewall produces INVALID_FRAMES_COUNT,
        //    must stay verifiedOffline with local-only count hint (never red sensitive-field alarm!)
        let over60Frames: [SemanticFrame] = (0..<65).map { idx in
            var f = normalFrames[idx % normalFrames.count]
            f.assetToken = "asset://over_sixty/frame_\(idx)"
            return f
        }
        let over60Payload = OutboundPrivacyPayload(
            tripId: "over_sixty_check",
            userConfirmedAudit: false,
            editorialGoal: nil,
            narrativeAnchor: nil,
            narrativeStyle: .editorialClassic,
            frames: over60Frames
        )
        let (_, over60Report) = PrivacyFirewall.encodeAndInspectOutboundPayload(over60Payload)
        XCTAssertTrue(over60Report.isFrameCountOutOfRangeViolation)
        XCTAssertFalse(over60Report.hasContentPrivacyViolation)

        let over60Seal = FolioPrivacySealPresentation.resolve(
            report: over60Report,
            outboundState: .localPreflight,
            hasPendingRemotePrompt: false,
            isRemoteServerConfigured: false,
            eligibleFrameCount: 65,
            totalFrameCount: 65
        )
        XCTAssertEqual(over60Seal.signalTone, .verifiedOffline)
        XCTAssertEqual(over60Seal.footerModeLabel, "纯离线暗房")
        XCTAssertTrue(over60Seal.liveStatusNote?.contains("65") == true)
        XCTAssertFalse(over60Seal.liveStatusNote?.contains("敏感") == true)

        // 4. Real sensitive-field violation (phone number in narrativeAnchor): real preflight MUST block!
        let piiPayload = OutboundPrivacyPayload(
            tripId: "pii_block_check",
            userConfirmedAudit: false,
            editorialGoal: nil,
            narrativeAnchor: "联系 13800138000",
            narrativeStyle: .editorialClassic,
            frames: normalFrames
        )
        let (_, piiReport) = PrivacyFirewall.encodeAndInspectOutboundPayload(piiPayload)
        XCTAssertTrue(piiReport.hasContentPrivacyViolation, "Real PII in narrativeAnchor must trigger contentPrivacyViolations")
        let blockedSeal = FolioPrivacySealPresentation.resolve(
            report: piiReport,
            outboundState: .localPreflight,
            hasPendingRemotePrompt: false,
            isRemoteServerConfigured: false,
            eligibleFrameCount: normalFrames.count,
            totalFrameCount: normalFrames.count
        )
        XCTAssertEqual(blockedSeal.signalTone, .blocked)
        XCTAssertTrue(blockedSeal.liveStatusNote?.contains("敏感") == true)

        // 5. Remote unconfirmed timeout: MUST honestly report unconfirmed delivery, NEVER claim offline or disconnected!
        let timeoutSeal = FolioPrivacySealPresentation.resolve(
            report: normalReport,
            outboundState: .unconfirmedTimeout(host: "example.invalid", reason: "The request timed out."),
            hasPendingRemotePrompt: false,
            isRemoteServerConfigured: true,
            eligibleFrameCount: normalFrames.count,
            totalFrameCount: normalFrames.count
        )
        XCTAssertEqual(timeoutSeal.signalTone, .pendingRemote)
        XCTAssertTrue(timeoutSeal.signalLabel.contains("请求未确认"))
        XCTAssertTrue(timeoutSeal.liveStatusNote?.contains("未收到响应，无法确认送达") == true)
        XCTAssertFalse(timeoutSeal.signalLabel.contains("纯离线"))
        XCTAssertFalse(timeoutSeal.liveStatusNote?.contains("未连通") == true)
        XCTAssertFalse(timeoutSeal.footerModeLabel.contains("纯离线"))
        XCTAssertEqual(timeoutSeal.pillars.first?.title, "原图零上传")
        XCTAssertEqual(timeoutSeal.pillars.first?.caption, "仅发脱敏摘要")

        // 6. Remote server confirmed: header, pillar caption, and footer all honestly reflect sent sanitized summary
        let sentSeal = FolioPrivacySealPresentation.resolve(
            report: normalReport,
            outboundState: .serverConfirmed(host: "example.invalid", sentBytes: 1840, frameCount: 6, at: Date()),
            hasPendingRemotePrompt: false,
            isRemoteServerConfigured: true,
            eligibleFrameCount: normalFrames.count,
            totalFrameCount: normalFrames.count
        )
        XCTAssertTrue(sentSeal.signalLabel.contains("已发脱敏摘要"))
        XCTAssertFalse(sentSeal.signalLabel.contains("纯离线"))
        XCTAssertFalse(sentSeal.footerModeLabel.contains("纯离线"))
        XCTAssertTrue(sentSeal.footerModeLabel.contains("已发脱敏摘要"))
        XCTAssertEqual(sentSeal.pillars.first?.caption, "仅发脱敏摘要")

        // 7. Consent digest preview parity: confirmedOverride: true matches SurfaceStore.grantSessionConsent wireDigest
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("fz-privacy-consent-parity-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = SurfaceStore(
            storageURL: tempURL,
            autoLoadBuiltInIfEmpty: true,
            startWithEmptyLandingWhenNoUserProject: false
        )
        let prompt = "留白更舒展"
        let confirmedPayload = store.buildOutboundPrivacyPayload(editorialGoal: prompt, confirmedOverride: true)
        let (previewWireData, previewReport) = PrivacyFirewall.encodeAndInspectOutboundPayload(confirmedPayload)
        XCTAssertTrue(previewReport.isAllowed)
        let previewDigest = PrivacyFirewall.computeConsentDigest(
            host: store.normalizedServerHost,
            actionId: "curate_stream",
            wireData: try XCTUnwrap(previewWireData)
        )
        let granted = try XCTUnwrap(store.grantSessionConsent(editorialGoal: prompt, actionId: "curate_stream"))
        XCTAssertEqual(granted.wireDigest, previewDigest, "Sheet preview digest must match granted ConsentGrant digest byte-for-byte")
    }

    @MainActor
    func testHealthCheckFailureNeverClaimsSummarySentAndLocalGradingPreservesSessionDispatchHistory() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("fz-privacy-history-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = SurfaceStore(
            storageURL: tempURL,
            autoLoadBuiltInIfEmpty: true,
            startWithEmptyLandingWhenNoUserProject: false
        )

        // Case A: Health check failure BEFORE dispatching any summary must NOT record transmission history
        //         and must NOT misreport as "请求未确认 / 无法确认送达".
        store.setOutboundState(.healthCheckUnreachable(host: "example.invalid", reason: "远端服务未连通，未发送任何摘要"))
        XCTAssertNil(store.sessionRemoteTransmissionHistory, "Health check failure never dispatched any payload")
        let (_, preflightReport) = PrivacyFirewall.encodeAndInspectOutboundPayload(
            store.buildOutboundPrivacyPayload(confirmedOverride: false)
        )
        let healthFailSeal = FolioPrivacySealPresentation.resolve(
            report: preflightReport,
            outboundState: store.outboundState,
            hasPendingRemotePrompt: false,
            isRemoteServerConfigured: true,
            eligibleFrameCount: store.snapshot.eligibleFrames.count,
            totalFrameCount: store.snapshot.frames.count,
            sessionTransmissionHistory: store.sessionRemoteTransmissionHistory
        )
        XCTAssertEqual(healthFailSeal.signalTone, .verifiedOffline)
        XCTAssertFalse(healthFailSeal.signalLabel.contains("请求未确认"))
        XCTAssertFalse(healthFailSeal.liveStatusNote?.contains("无法确认送达") == true)
        XCTAssertTrue(healthFailSeal.liveStatusNote?.contains("尚未发送任何摘要") == true)
        XCTAssertEqual(healthFailSeal.pillars.first?.caption, "断网也能做")

        // Case B: After a real summary is sent (.serverConfirmed), local grading resets outboundState to .localPreflight
        //         via invalidateSessionConsent(), but MUST preserve sessionRemoteTransmissionHistory so Privacy UI
        //         never falsely re-claims "纯离线 / 从未外发"!
        store.setOutboundState(.serverConfirmed(
            host: "example.invalid",
            sentBytes: 2048,
            frameCount: store.snapshot.eligibleFrames.count,
            at: Date()
        ))
        XCTAssertNotNil(store.sessionRemoteTransmissionHistory)
        XCTAssertTrue(store.sessionRemoteTransmissionHistory?.confirmedDelivery == true)

        // Perform local one-tap grading (triggers invalidateSessionConsent() -> resets outboundState to .localPreflight)
        _ = store.applyOneTapStylePreset(.kyotoGold)
        XCTAssertEqual(store.outboundState, .localPreflight)
        XCTAssertNotNil(store.sessionRemoteTransmissionHistory, "Local grading must NOT erase prior session dispatch fact")

        let (_, afterGradeReport) = PrivacyFirewall.encodeAndInspectOutboundPayload(
            store.buildOutboundPrivacyPayload(confirmedOverride: false)
        )
        let postEditSeal = FolioPrivacySealPresentation.resolve(
            report: afterGradeReport,
            outboundState: store.outboundState,
            hasPendingRemotePrompt: false,
            isRemoteServerConfigured: false,
            eligibleFrameCount: store.snapshot.eligibleFrames.count,
            totalFrameCount: store.snapshot.frames.count,
            sessionTransmissionHistory: store.sessionRemoteTransmissionHistory
        )
        XCTAssertFalse(postEditSeal.signalLabel.contains("纯离线"), "Must never revert to pure-offline claim after sending summary in session")
        XCTAssertFalse(postEditSeal.footerModeLabel.contains("纯离线"))
        XCTAssertFalse(postEditSeal.networkBoundarySummary.contains("纯离线模式"))
        XCTAssertTrue(postEditSeal.signalLabel.contains("曾发脱敏摘要"))
        XCTAssertEqual(postEditSeal.pillars.first?.title, "原图零上传")
        XCTAssertEqual(postEditSeal.pillars.first?.caption, "仅发脱敏摘要")
    }

    func testConsumerSheetsDeJargonedAndPrivacyBackupDisclosurePreserved() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let uiDir = packageRoot.appendingPathComponent("Sources/FolioZeroKit/UI", isDirectory: true)
        let sheetFiles = [
            "PrivacyAuditSheetView.swift",
            "PhotoRecommendationViews.swift",
            "HonestFlagshipSampleDetailView.swift",
            "ProjectsAndPoolSheets.swift",
            "FolioGalleryWallView.swift",
            "FolioWorkspaceChromeViews.swift",
            "FolioDialRail.swift",
        ]
        let bannedUIJargon = [
            "取片袋",
            "冲我的照片",
            "进台 ›",
            "待成刊",
            "校样台",
            "还没付印",
            "外部排版须逐次确认",
            "白边印样",
            "接触印样",
        ]

        for name in sheetFiles {
            let source = try String(contentsOf: uiDir.appendingPathComponent(name), encoding: .utf8)
            for term in bannedUIJargon {
                XCTAssertFalse(
                    source.contains(term),
                    "Consumer UI file \(name) must not regress into jargon or confusing privacy copy: \(term)"
                )
            }
        }

        // Honest backup policy disclosure must remain preserved inside the collapsible details section
        let privacySource = try String(
            contentsOf: uiDir.appendingPathComponent("PrivacyAuditSheetView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(privacySource.contains("LocalAssetStore.backupPolicy.plainLanguageExplanation"))
        XCTAssertTrue(privacySource.contains("privacy.section.evidence"))
        XCTAssertEqual(
            FolioL10n.string("privacy.section.evidence", language: .zhHans),
            "离线技术依据与本组明细"
        )
        let zhStringsURL = uiDir
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/zh-Hans.lproj/Localizable.strings")
        let zhStringsSource = try String(contentsOf: zhStringsURL, encoding: .utf8)
        for term in bannedUIJargon {
            XCTAssertFalse(
                zhStringsSource.contains(term),
                "zh-Hans Localizable.strings must not regress into jargon or confusing privacy copy: \(term)"
            )
        }

        // Official sample detail CTA & hint stay plain-language
        XCTAssertFalse(FolioHonestFirstLaunchSample.photoCountRuleHint.contains("付印"))
        for sample in FolioHonestFirstLaunchSample.flagshipSamples {
            XCTAssertFalse(sample.subtitle.contains("清负 01"))
            XCTAssertFalse(sample.subtitle.contains("暖肤 02"))
            XCTAssertFalse(sample.subtitle.contains("银盐 03"))
        }
    }
}
