import CoreGraphics
import XCTest
@testable import FolioZeroKit

final class UXUnsealOverhaulRegressionTests: XCTestCase {
    // MARK: - P0-1: Glassine Unseal Tear-Strip Gesture & Vellum Reveal Curve

    func testUnsealTearStripAxisLockNeverInterceptsVerticalGalleryScroll() {
        // Pure vertical scroll down/up -> strictly rejected
        XCTAssertFalse(FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: 0, velocityY: 420))
        XCTAssertFalse(FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: 0, velocityY: -420))
        // Diagonal gesture below 1.4x horizontal dominance -> rejected
        XCTAssertFalse(FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: 120, velocityY: 110))
        XCTAssertFalse(FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: 140, velocityY: -105))
        // Leftward swipe (paging multi-roll deck to next roll) -> rejected by tear strip
        XCTAssertFalse(FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: -320, velocityY: 10))
        // Clear rightward tear gesture -> accepted
        XCTAssertTrue(FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: 280, velocityY: 40))
        XCTAssertTrue(FolioUnsealTearStripPolicy.shouldBeginTearPan(velocityX: 220, velocityY: -100))
    }

    func testUnsealTearStripProgressNormalizationAndCommitThreshold() {
        XCTAssertEqual(FolioUnsealTearStripPolicy.normalizedProgress(translationX: -20, usableTrackWidth: 200), 0.0, accuracy: 0.0001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.normalizedProgress(translationX: 116, usableTrackWidth: 200), 0.58, accuracy: 0.0001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.normalizedProgress(translationX: 260, usableTrackWidth: 200), 1.0, accuracy: 0.0001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.normalizedProgress(translationX: 50, usableTrackWidth: 0), 1.0, accuracy: 0.0001)

        // Commit requires >= 58% progress OR high-velocity rightward flick (>= 680 pt/s with >= 18% travel)
        XCTAssertFalse(FolioUnsealTearStripPolicy.shouldCommitTear(progress: 0.57, velocityX: 100))
        XCTAssertTrue(FolioUnsealTearStripPolicy.shouldCommitTear(progress: 0.58, velocityX: 0))
        XCTAssertTrue(FolioUnsealTearStripPolicy.shouldCommitTear(progress: 0.25, velocityX: 720))
        XCTAssertFalse(FolioUnsealTearStripPolicy.shouldCommitTear(progress: 0.10, velocityX: 900))
    }

    func testUnsealVellumRevealCurveAndReduceMotionDegradation() {
        XCTAssertEqual(FolioUnsealTearStripPolicy.vellumOpacity(for: 0.0), 0.90, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.vellumOpacity(for: 1.0), 0.12, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.peekImageBlurRadius(for: 0.0, reduceMotion: false), 2.0, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.peekImageBlurRadius(for: 0.5, reduceMotion: false), 1.0, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.peekImageBlurRadius(for: 1.0, reduceMotion: false), 0.0, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.peekImageBlurRadius(for: 0.2, reduceMotion: true), 0.0, accuracy: 0.001)

        XCTAssertEqual(FolioUnsealTearStripPolicy.peekImageScale(for: 0.0, reduceMotion: false), 1.03, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.peekImageScale(for: 1.0, reduceMotion: false), 1.00, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.peekImageScale(for: 0.0, reduceMotion: true), 1.00, accuracy: 0.001)

        XCTAssertEqual(FolioUnsealTearStripPolicy.cardScale(for: 0.50, reduceMotion: false), 1.0, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.cardScale(for: 0.60, reduceMotion: false), 1.008, accuracy: 0.001)
        XCTAssertEqual(FolioUnsealTearStripPolicy.cardScale(for: 0.80, reduceMotion: true), 1.0, accuracy: 0.001)

        XCTAssertEqual(FolioUnsealTearStripPolicy.ratchetBucket(for: 0.0), 0)
        XCTAssertEqual(FolioUnsealTearStripPolicy.ratchetBucket(for: 0.19), 1)
        XCTAssertEqual(FolioUnsealTearStripPolicy.ratchetBucket(for: 0.37), 2)
        XCTAssertEqual(FolioUnsealTearStripPolicy.ratchetBucket(for: 0.55), 3)
    }

    // MARK: - P0-2: Non-Blocking Export Rail (200ms Suppression) & Permanent 4-Endpoint Export Panel

    func testExportPanelNeverHidesRevealVideoOrEndpointsAfterSave() {
        let beforeSave = FolioExportPanelPresentation.resolve(
            hasFailure: false,
            showExportFeedback: false,
            hasSavedCurrentExport: false,
            isReadOnlyDemo: false
        )
        XCTAssertFalse(beforeSave.showsInlineSavedReceipt)
        XCTAssertTrue(beforeSave.showsAllExportEndpoints)

        // Critical P0-2 invariant: after saving to Photos, emerald receipt slides in ABOVE,
        // and ALL 4 export endpoints (including 5.8s Reveal Video) remain permanently visible!
        let afterSave = FolioExportPanelPresentation.resolve(
            hasFailure: false,
            showExportFeedback: true,
            hasSavedCurrentExport: true,
            isReadOnlyDemo: false
        )
        XCTAssertTrue(afterSave.showsInlineSavedReceipt)
        XCTAssertTrue(afterSave.showsAllExportEndpoints)
        XCTAssertFalse(afterSave.showsFailureFallback)

        let failed = FolioExportPanelPresentation.resolve(
            hasFailure: true,
            showExportFeedback: true,
            hasSavedCurrentExport: true,
            isReadOnlyDemo: false
        )
        XCTAssertTrue(failed.showsFailureFallback)
        XCTAssertFalse(failed.showsInlineSavedReceipt)

        let demo = FolioExportPanelPresentation.resolve(
            hasFailure: false,
            showExportFeedback: false,
            hasSavedCurrentExport: false,
            isReadOnlyDemo: true
        )
        XCTAssertTrue(demo.showsReadOnlyDemoCTA)
        XCTAssertFalse(demo.showsAllExportEndpoints)
    }

    func testExportProgressRailSuppressesSub200msFastSaves() {
        XCTAssertEqual(FolioExportPanelPresentation.fastSaveSuppressionDelayNanoseconds, 200_000_000)
        XCTAssertFalse(FolioExportPanelPresentation.shouldShowNonBlockingExportRail(isSavingExport: true, delayElapsed: false))
        XCTAssertTrue(FolioExportPanelPresentation.shouldShowNonBlockingExportRail(isSavingExport: true, delayElapsed: true))
        XCTAssertFalse(FolioExportPanelPresentation.shouldShowNonBlockingExportRail(isSavingExport: false, delayElapsed: true))
    }

    // MARK: - P0-3: VernierRuler Double-Tap Reset & Boundary Haptic Detection

    func testVernierRulerDoubleTapTogglesBetweenDefaultAndZeroAndDetectsBounds() {
        XCTAssertEqual(VernierRulerPolicy.filmDoubleTapTargetPercent(currentPercent: 42, defaultPercent: 85), 85)
        XCTAssertEqual(VernierRulerPolicy.filmDoubleTapTargetPercent(currentPercent: 85, defaultPercent: 85), 0)
        XCTAssertEqual(VernierRulerPolicy.filmDoubleTapTargetPercent(currentPercent: 0, defaultPercent: 85), 85)

        XCTAssertEqual(VernierRulerPolicy.boundaryEdge(rawStep: -0.2, minStep: 0, maxStep: 100), -1)
        XCTAssertEqual(VernierRulerPolicy.boundaryEdge(rawStep: 0.0, minStep: 0, maxStep: 100), -1)
        XCTAssertNil(VernierRulerPolicy.boundaryEdge(rawStep: 50.0, minStep: 0, maxStep: 100))
        XCTAssertEqual(VernierRulerPolicy.boundaryEdge(rawStep: 100.0, minStep: 0, maxStep: 100), 1)
        XCTAssertEqual(VernierRulerPolicy.boundaryEdge(rawStep: 102.5, minStep: 0, maxStep: 100), 1)
    }

    // MARK: - P1-1: Seamless Flip Pinch-Zoom Relay & Scrubber Floating Tooltip

    func testDeckPinchRelayClampsAndCommitsOnlyPastThreshold() {
        XCTAssertEqual(DeckPinchRelayPolicy.clampedLiveScale(0.5), 0.96, accuracy: 0.001)
        XCTAssertEqual(DeckPinchRelayPolicy.clampedLiveScale(1.75), 1.75, accuracy: 0.001)
        XCTAssertEqual(DeckPinchRelayPolicy.clampedLiveScale(5.0), 3.0, accuracy: 0.001)
        XCTAssertEqual(DeckPinchRelayPolicy.clampedLiveScale(.nan), 1.0, accuracy: 0.001)

        XCTAssertFalse(DeckPinchRelayPolicy.shouldCommitToZoomInspection(finalScale: 1.04))
        XCTAssertFalse(DeckPinchRelayPolicy.shouldCommitToZoomInspection(finalScale: 1.08))
        XCTAssertTrue(DeckPinchRelayPolicy.shouldCommitToZoomInspection(finalScale: 1.09))
        XCTAssertTrue(DeckPinchRelayPolicy.shouldCommitToZoomInspection(finalScale: 2.40))
    }

    func testDeckScrubberTooltipFormattingForSingleAndCrossSpreadAnchors() {
        let singleAnchor = DeckSeamlessFlipAnchor(
            index: 1,
            pageIndex: 2,
            pairedRightPageIndex: nil,
            position: .single,
            contentX: 400
        )
        XCTAssertEqual(DeckPinchRelayPolicy.scrubberTooltipText(for: singleAnchor, totalPages: 7), "03 / 07")

        let spreadAnchor = DeckSeamlessFlipAnchor(
            index: 3,
            pageIndex: 3,
            pairedRightPageIndex: 4,
            position: .spreadSeam,
            contentX: 800
        )
        XCTAssertEqual(DeckPinchRelayPolicy.scrubberTooltipText(for: spreadAnchor, totalPages: 7), "04–05 跨页")
    }
}
