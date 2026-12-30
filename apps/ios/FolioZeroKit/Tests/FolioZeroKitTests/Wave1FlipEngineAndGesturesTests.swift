import CoreGraphics
import Foundation
import XCTest
@testable import FolioZeroKit

final class Wave1FlipEngineAndGesturesTests: XCTestCase {

    // MARK: 1. Flip Engine Unified Anchor Table, Exact 428pt@3x Spec Arithmetic, Dynamic HUD, 2pt Hysteresis & k±1 Prediction

    func testFlipAnchorTableExactOffsetsDynamicHUDHysteresisAndKPlusMinusOnePrediction() throws {
        // Exact spec verification: 6 pages where pages 3–4 (indices 2 & 3) form a cross-spread, V=428pt, 3x, sufficient height
        let segments: [DeckSeamlessFlipSegment] = [
            .single(pageIndex: 0),
            .single(pageIndex: 1),
            .crossSpread(leftPageIndex: 2, rightPageIndex: 3, assetToken: "asset://spread/2_3"),
            .single(pageIndex: 4),
            .single(pageIndex: 5),
        ]
        // Simulate DeckSeamlessFlipLayout.build math at V=428, H=780, scale=3
        let rawW = min(428.0 - 24.0, 780.0 * 0.75) // 404.0
        let pxW = floor((rawW * 3.0) / 3.0) * 3.0  // 1212.0 -> 404pt
        let pageW = pxW / 3.0                       // 404.0
        let pageH = ((pxW / 3.0) * 4.0) / 3.0
        let layout = DeckSeamlessFlipLayout(
            pageWidth: pageW,
            pageHeight: pageH,
            displayScale: 3.0,
            segments: segments,
            totalPages: 6
        )

        XCTAssertEqual(layout.pageWidth, 404.0, accuracy: 1e-6)
        XCTAssertEqual(layout.leadingMargin(forViewportWidth: 428.0), 12.0, accuracy: 1e-6)

        // 7 anchors total: 01, 02, 03–04 左, 03–04 中, 03–04 右, 05, 06
        let anchors = layout.anchors
        XCTAssertEqual(anchors.count, 7)

        let expectedOffsets: [CGFloat] = [0, 412, 824, 1026, 1228, 1640, 2052]
        let expectedHUDs: [String] = [
            "01 / 06",
            "02 / 06",
            "03–04 / 06 · 左",
            "03–04 / 06 · 跨页",
            "03–04 / 06 · 右",
            "05 / 06",
            "06 / 06",
        ]

        for i in 0..<anchors.count {
            let offset = layout.targetOffsetX(forAnchorIndex: i, viewportWidth: 428.0)
            XCTAssertEqual(offset, expectedOffsets[i], accuracy: 1.0 / 3.0 + 1e-6, "Anchor \(i) offset mismatch")
            XCTAssertEqual(anchors[i].hudReadout(totalPages: 6), expectedHUDs[i], "Anchor \(i) HUD mismatch")

            // Verify scrollViewDidScroll resolution returns exact anchor at its offset
            let resolved = layout.nearestAnchorIndex(forContentOffsetX: offset, viewportWidth: 428.0, currentAnchorIndex: nil, hysteresis: 0)
            XCTAssertEqual(resolved, i, "Scroll offset \(offset) must resolve back to anchor \(i)")
        }

        // Verify 2pt boundary hysteresis: midpoint between anchor 0 (0pt) and anchor 1 (412pt) is 206pt.
        // At 206.5pt (within 2pt hysteresis of current anchor 0), HUD MUST hold at anchor 0 instead of flickering!
        XCTAssertEqual(
            layout.nearestAnchorIndex(forContentOffsetX: 206.5, viewportWidth: 428.0, currentAnchorIndex: 0, hysteresis: 2.0),
            0,
            "Within 2pt hysteresis past boundary, current anchor must not flicker"
        )
        // Past 2pt hysteresis (209pt), HUD cleanly switches to anchor 1
        XCTAssertEqual(
            layout.nearestAnchorIndex(forContentOffsetX: 209.0, viewportWidth: 428.0, currentAnchorIndex: 0, hysteresis: 2.0),
            1,
            "Past 2pt hysteresis boundary, HUD must switch cleanly to anchor 1"
        )

        // Verify k±1 release prediction:
        // Case A: User manually starts near anchor 0 (offset 10pt) and flicks very hard (proposed offset 1640pt -> anchor 5).
        // Single-flick inertia must advance AT MOST k+1 (anchor 1), never flying across 4 pages!
        let clampedFlick = layout.predictedTargetAnchorIndex(
            currentOffsetX: 10.0,
            proposedOffsetX: 1640.0,
            velocityX: 2.5,
            viewportWidth: 428.0
        )
        XCTAssertEqual(clampedFlick, 1, "Single flick from anchor 0 must clamp to at most k+1 (anchor 1)")

        // Case B: User manually drags all the way across 3 anchors (release at offset 1026pt = anchor 3, proposed 1228pt = anchor 4).
        // Prediction MUST preserve manual multi-page drag distance and land on anchor 4 (k+1 = 4), never snapping back!
        let preservedMultiDrag = layout.predictedTargetAnchorIndex(
            currentOffsetX: 1026.0,
            proposedOffsetX: 1228.0,
            velocityX: 0.4,
            viewportWidth: 428.0
        )
        XCTAssertEqual(preservedMultiDrag, 4, "Manual multi-page drag must be preserved and advance cleanly to k+1")

        // Verify initial entry anchor semantics:
        // Ordinary entry from spread left page (index 2) -> .spreadLeft (anchor 2); right page (index 3) -> .spreadRight (anchor 4);
        // Only focusCrossSpread == true lands on .spreadSeam (anchor 3).
        XCTAssertEqual(layout.initialAnchorIndex(forPageIndex: 2, focusCrossSpread: false), 2)
        XCTAssertEqual(layout.initialAnchorIndex(forPageIndex: 3, focusCrossSpread: false), 4)
        XCTAssertEqual(layout.initialAnchorIndex(forPageIndex: 2, focusCrossSpread: true), 3)

        // Verify rotation / viewport resize re-anchors by (pageIndex, position) instead of raw pixels
        let rotatedAnchorIdx = layout.anchorIndex(matchingPageIndex: 2, position: .spreadRight)
        XCTAssertEqual(rotatedAnchorIdx, 4)
    }

    // MARK: 2. Navigation Exit Ownership Chain & Left-Edge / Pull-Down Gesture Thresholds

    func testNavigationExitOwnershipChainAndEdgeAndPullDownPolicies() {
        // Busy task blocks all exit gestures
        XCTAssertEqual(
            FolioGesturePolicy.resolveExitAction(for: FolioNavigationStateSnapshot(
                isViewingGalleryWall: false,
                isBusyOrExportingOrImporting: true,
                hasSelectedPhoto: true
            )),
            .blockedByBusyTask
        )

        // Strict layer peeling order: inline text -> framing -> swap -> photo selection -> dial -> contact sheet -> stage -> gallery
        XCTAssertEqual(
            FolioGesturePolicy.resolveExitAction(for: FolioNavigationStateSnapshot(
                isViewingGalleryWall: false,
                hasInlineTextEditor: true,
                isFramingPhoto: true,
                hasSelectedPhoto: true,
                hasExpandedDialTab: true
            )),
            .commitOrDismissInlineText
        )
        XCTAssertEqual(
            FolioGesturePolicy.resolveExitAction(for: FolioNavigationStateSnapshot(
                isViewingGalleryWall: false,
                isFramingPhoto: true,
                hasSelectedPhoto: true
            )),
            .exitFramingToPhotoTools
        )
        XCTAssertEqual(
            FolioGesturePolicy.resolveExitAction(for: FolioNavigationStateSnapshot(
                isViewingGalleryWall: false,
                isShowingPhotoSwapStrip: true,
                hasSelectedPhoto: true
            )),
            .closePhotoSwapStrip
        )
        XCTAssertEqual(
            FolioGesturePolicy.resolveExitAction(for: FolioNavigationStateSnapshot(
                isViewingGalleryWall: false,
                hasSelectedPhoto: true,
                hasExpandedDialTab: true
            )),
            .clearPhotoSelection
        )
        XCTAssertEqual(
            FolioGesturePolicy.resolveExitAction(for: FolioNavigationStateSnapshot(
                isViewingGalleryWall: false,
                hasExpandedDialTab: true
            )),
            .collapseDialPanel
        )
        XCTAssertEqual(
            FolioGesturePolicy.resolveExitAction(for: FolioNavigationStateSnapshot(
                isViewingGalleryWall: false,
                isShowingContactSheet: true
            )),
            .exitContactSheetToStage
        )
        XCTAssertEqual(
            FolioGesturePolicy.resolveExitAction(for: FolioNavigationStateSnapshot(isViewingGalleryWall: false)),
            .returnToGalleryWall
        )
        XCTAssertEqual(
            FolioGesturePolicy.resolveExitAction(for: FolioNavigationStateSnapshot(isViewingGalleryWall: true)),
            .noneOnRoot
        )

        // Left-edge back enabled ONLY on plain stage
        XCTAssertTrue(FolioGesturePolicy.canEnableStageLeftEdgeBack(for: FolioNavigationStateSnapshot(isViewingGalleryWall: false)))
        XCTAssertFalse(FolioGesturePolicy.canEnableStageLeftEdgeBack(for: FolioNavigationStateSnapshot(isViewingGalleryWall: false, isFramingPhoto: true)))
        XCTAssertFalse(FolioGesturePolicy.canEnableStageLeftEdgeBack(for: FolioNavigationStateSnapshot(isViewingGalleryWall: false, hasExpandedDialTab: true)))
        XCTAssertFalse(FolioGesturePolicy.canEnableStageLeftEdgeBack(for: FolioNavigationStateSnapshot(isViewingGalleryWall: false, hasSelectedPhoto: true)))
        XCTAssertFalse(FolioGesturePolicy.canEnableStageLeftEdgeBack(for: FolioNavigationStateSnapshot(isViewingGalleryWall: false, hasInlineTextEditor: true)))
        XCTAssertFalse(FolioGesturePolicy.canEnableStageLeftEdgeBack(for: FolioNavigationStateSnapshot(isViewingGalleryWall: false, isShowingContactSheet: true)))

        // Physical left edge width capped at 28pt and shrunk to real margin
        XCTAssertEqual(FolioGesturePolicy.resolvedLeftEdgeStripWidth(realLeftMargin: 16), 16)
        XCTAssertEqual(FolioGesturePolicy.resolvedLeftEdgeStripWidth(realLeftMargin: 42), 28)
        XCTAssertEqual(FolioGesturePolicy.resolvedLeftEdgeStripWidth(realLeftMargin: 0), 0)

        // 10pt axis lock (dx > 1.5 * |dy|)
        XCTAssertFalse(FolioGesturePolicy.shouldLockLeftEdgeBackPan(dx: 8, dy: 0))
        XCTAssertTrue(FolioGesturePolicy.shouldLockLeftEdgeBackPan(dx: 12, dy: 4))
        XCTAssertFalse(FolioGesturePolicy.shouldLockLeftEdgeBackPan(dx: 12, dy: 10))
        XCTAssertFalse(FolioGesturePolicy.shouldLockLeftEdgeBackPan(dx: -15, dy: 0))

        // Left-edge commit: > 32% width OR (>= 44pt & v > 850)
        XCTAssertFalse(FolioGesturePolicy.shouldCommitLeftEdgeBack(translationX: 100, velocityX: 300, containerWidth: 428))
        XCTAssertTrue(FolioGesturePolicy.shouldCommitLeftEdgeBack(translationX: 140, velocityX: 100, containerWidth: 428))
        XCTAssertTrue(FolioGesturePolicy.shouldCommitLeftEdgeBack(translationX: 48, velocityX: 900, containerWidth: 428))
        XCTAssertFalse(FolioGesturePolicy.shouldCommitLeftEdgeBack(translationX: 30, velocityX: 1200, containerWidth: 428))

        // Pull-down dismiss: dy > 1.4*|dx|; commit > min(110, 18%H) OR (>=44 & v>900)
        XCTAssertTrue(FolioGesturePolicy.shouldBeginPullDown(dx: 5, dy: 12))
        XCTAssertFalse(FolioGesturePolicy.shouldBeginPullDown(dx: 10, dy: 12))
        XCTAssertFalse(FolioGesturePolicy.shouldBeginPullDown(dx: 0, dy: -20))
        XCTAssertTrue(FolioGesturePolicy.shouldCommitPullDown(translationY: 112, velocityY: 100, availableHeight: 800))
        XCTAssertTrue(FolioGesturePolicy.shouldCommitPullDown(translationY: 46, velocityY: 950, availableHeight: 800))
        XCTAssertFalse(FolioGesturePolicy.shouldCommitPullDown(translationY: 46, velocityY: 500, availableHeight: 800))
    }

    // MARK: 3. Darkroom Dirty Evaluator (Normalized Comparison + Group Intent)

    func testDarkroomDirtyEvaluatorDistinguishesTrueEditsFromDragBackToBaseline() {
        // Unchanged neutral baseline (dragged away and dragged back to 0) -> NOT dirty!
        XCTAssertFalse(DarkroomDirtyStateEvaluator.hasUnsavedChanges(
            baselineGrade: nil,
            baselineMonochrome: false,
            baselineApplyToGroup: false,
            draftGrade: .neutral,
            draftMonochrome: false,
            draftApplyToGroup: false,
            groupHasOtherEligibleTargets: true
        ))

        // Real color change -> dirty!
        XCTAssertTrue(DarkroomDirtyStateEvaluator.hasUnsavedChanges(
            baselineGrade: nil,
            baselineMonochrome: false,
            baselineApplyToGroup: false,
            draftGrade: ManualGrade(tempDeltaK: 150, contrast: 0, fade: 0, grain: 0),
            draftMonochrome: false,
            draftApplyToGroup: false,
            groupHasOtherEligibleTargets: true
        ))

        // Already graded photo, user switches ON apply-to-group with other eligible targets -> dirty!
        let existing = ManualGrade(tempDeltaK: 200, contrast: 0.1, fade: 0, grain: 0)
        XCTAssertTrue(DarkroomDirtyStateEvaluator.hasUnsavedChanges(
            baselineGrade: existing,
            baselineMonochrome: false,
            baselineApplyToGroup: false,
            draftGrade: existing,
            draftMonochrome: false,
            draftApplyToGroup: true,
            groupHasOtherEligibleTargets: true
        ))
    }

    // MARK: 4. Inline Keyboard Input Layout Contract (Prevents UIViewRepresentable Vertical Stretch)

    func testInlineInputLayoutSpecRejectsGreedyVerticalProposalsAndClampsSingleLineHeight() {
        // Reproduces the exact bug: parent VStack proposes ~240pt (with keyboard) or ~420pt (without keyboard)
        // to the single-line UITextField wrapper. Height MUST stay clamped to 44pt, never stretching!
        let withKeyboardSize = FolioInlineInputLayoutSpec.resolvedSize(
            proposedWidth: 236,
            proposedHeight: 240,
            measuredTextHeight: 18
        )
        XCTAssertEqual(withKeyboardSize.width, 236, accuracy: 0.01)
        XCTAssertEqual(withKeyboardSize.height, 44, accuracy: 0.01)

        let withoutKeyboardSize = FolioInlineInputLayoutSpec.resolvedSize(
            proposedWidth: 236,
            proposedHeight: 420,
            measuredTextHeight: 18
        )
        XCTAssertEqual(withoutKeyboardSize.width, 236, accuracy: 0.01)
        XCTAssertEqual(withoutKeyboardSize.height, 44, accuracy: 0.01)

        // Accessibility / large Dynamic Type grows gently up to the 56pt ceiling, never becoming a tall box
        let largeTypeSize = FolioInlineInputLayoutSpec.resolvedSize(
            proposedWidth: 200,
            proposedHeight: 360,
            measuredTextHeight: 32
        )
        XCTAssertEqual(largeTypeSize.height, 50, accuracy: 0.01)

        let extremeTypeSize = FolioInlineInputLayoutSpec.resolvedSize(
            proposedWidth: 200,
            proposedHeight: 360,
            measuredTextHeight: 90
        )
        XCTAssertEqual(extremeTypeSize.height, FolioInlineInputLayoutSpec.maximumSingleLineHeight, accuracy: 0.01)

        // Horizontal flexibility probes (0 / nil / .infinity) must always return finite widths
        let zeroProbe = FolioInlineInputLayoutSpec.resolvedSize(
            proposedWidth: 0,
            proposedHeight: 300,
            measuredTextHeight: 18
        )
        XCTAssertEqual(zeroProbe.width, 0, accuracy: 0.01)
        XCTAssertEqual(zeroProbe.height, 44, accuracy: 0.01)

        let infProbe = FolioInlineInputLayoutSpec.resolvedSize(
            proposedWidth: .infinity,
            proposedHeight: .infinity,
            measuredTextHeight: 18
        )
        XCTAssertTrue(infProbe.width.isFinite && infProbe.width > 1000)
        XCTAssertEqual(infProbe.height, 44, accuracy: 0.01)

        let nilProbe = FolioInlineInputLayoutSpec.resolvedSize(
            proposedWidth: nil,
            proposedHeight: nil,
            measuredTextHeight: 18
        )
        XCTAssertEqual(nilProbe.width, FolioInlineInputLayoutSpec.idealFallbackWidth, accuracy: 0.01)
        XCTAssertEqual(nilProbe.height, 44, accuracy: 0.01)

        // Input-hosting sheets must allow .large expansion for software keyboard + CJK candidate bar
        XCTAssertTrue(FolioInlineInputLayoutSpec.customComposeSheetAllowsLargeDetent)
        XCTAssertTrue(FolioInlineInputLayoutSpec.layoutStyleSheetAllowsLargeDetent)
    }
}
