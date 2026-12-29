import CoreGraphics
import Foundation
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
        XCTAssertEqual(state, .manualGlassineWelcome(showAutoScanLink: true, authorizedEmptyHint: nil))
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
        XCTAssertEqual(state, .manualGlassineWelcome(showAutoScanLink: false, authorizedEmptyHint: nil))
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
        guard case .manualGlassineWelcome(let showAutoScanLink, let hint) = state else {
            return XCTFail("Expected manualGlassineWelcome fallback when authorized with 0 rolls")
        }
        XCTAssertFalse(showAutoScanLink)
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
        XCTAssertEqual(state, .manualGlassineWelcome(showAutoScanLink: false, authorizedEmptyHint: nil))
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
}
