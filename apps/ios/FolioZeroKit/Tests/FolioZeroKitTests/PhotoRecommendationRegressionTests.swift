import CoreGraphics
import Foundation
import XCTest
@testable import FolioZeroKit

// MARK: - Deterministic Mock Provider for Pure-Swift macOS SwiftPM Tests

final class MockPhotoRecommendationProvider: PhotoLibraryRecommendationProvider, @unchecked Sendable {
    private let lock = NSLock()
    var status: PhotoRecommendationAccessStatus
    var requestedStatusAfterPrompt: PhotoRecommendationAccessStatus
    var candidates: [PhotoCandidateAsset]
    var probesById: [String: PhotoThumbnailProbe]
    var originalDataById: [String: Data]
    var cloudOnlyIds: Set<String> = []
    var fetchDelayNanoseconds: UInt64 = 0
    var probeDelayNanoseconds: UInt64 = 0

    private(set) var fetchCallLimits: [Int] = []
    private(set) var requestAuthorizationCallCount: Int = 0
    private(set) var observingCount: Int = 0
    private(set) var limitedPickerPresentCount: Int = 0
    private var changeHandler: (@Sendable () -> Void)?

    init(
        status: PhotoRecommendationAccessStatus,
        requestedStatusAfterPrompt: PhotoRecommendationAccessStatus = .authorized,
        candidates: [PhotoCandidateAsset] = [],
        probesById: [String: PhotoThumbnailProbe] = [:],
        originalDataById: [String: Data] = [:]
    ) {
        self.status = status
        self.requestedStatusAfterPrompt = requestedStatusAfterPrompt
        self.candidates = candidates
        self.probesById = probesById
        self.originalDataById = originalDataById
    }

    func currentAuthorizationStatus() -> PhotoRecommendationAccessStatus {
        lock.lock()
        defer { lock.unlock() }
        return status
    }

    func setStatus(_ next: PhotoRecommendationAccessStatus) {
        lock.lock()
        status = next
        lock.unlock()
    }

    func requestReadWriteAuthorization() async -> PhotoRecommendationAccessStatus {
        lock.withLock {
            requestAuthorizationCallCount += 1
            status = requestedStatusAfterPrompt
            return status
        }
    }

    func fetchRecentPhotoCandidates(limit: Int, lookbackDays: Int) async -> [PhotoCandidateAsset] {
        _ = lookbackDays
        let (delay, snapshot): (UInt64, [PhotoCandidateAsset]) = lock.withLock {
            fetchCallLimits.append(limit)
            return (fetchDelayNanoseconds, Array(candidates.prefix(limit)))
        }
        if delay > 0 {
            try? await Task.sleep(nanoseconds: delay)
        }
        return snapshot
    }

    func fetchLocalThumbnailProbe(
        for candidate: PhotoCandidateAsset,
        targetPixelSize: Int
    ) async -> PhotoThumbnailFetchResult {
        _ = targetPixelSize
        let (delay, customProbe): (UInt64, PhotoThumbnailProbe?) = lock.withLock {
            (probeDelayNanoseconds, probesById[candidate.localIdentifier])
        }
        if delay > 0 {
            try? await Task.sleep(nanoseconds: delay)
        }
        let probe = customProbe ?? PhotoThumbnailProbe(
            localIdentifier: candidate.localIdentifier,
            isLocallyAvailable: true,
            isDocumentOrUtility: false,
            sharpnessScore: 0.78,
            dominantPaletteHexes: ["#C8A986", "#546D82"],
            averageLuminance: 0.54,
            isNightLike: false,
            isPortraitLike: candidate.isDepthEffect,
            aspectRatio: candidate.aspectRatio
        )
        let cg: CGImage? = probe.isLocallyAvailable ? Self.makeSolidCGImage(width: 64, height: 64) : nil
        return PhotoThumbnailFetchResult(probe: probe, thumbnailImage: cg)
    }

    func fetchOriginalImageData(
        localIdentifier: String,
        allowNetwork: Bool
    ) async -> PhotoOriginalFetchResult {
        let (isCloud, data): (Bool, Data?) = lock.withLock {
            (cloudOnlyIds.contains(localIdentifier), originalDataById[localIdentifier])
        }
        if isCloud && !allowNetwork {
            return PhotoOriginalFetchResult(
                localIdentifier: localIdentifier,
                imageData: nil,
                isInCloudOnly: true
            )
        }
        return PhotoOriginalFetchResult(
            localIdentifier: localIdentifier,
            imageData: data,
            fileExtension: "jpg",
            isInCloudOnly: false
        )
    }

    func startObservingLibraryChanges(_ handler: @escaping @Sendable () -> Void) {
        lock.lock()
        changeHandler = handler
        observingCount += 1
        lock.unlock()
    }

    func stopObservingLibraryChanges() {
        lock.lock()
        changeHandler = nil
        observingCount = max(0, observingCount - 1)
        lock.unlock()
    }

    func presentLimitedLibraryPicker() {
        lock.lock()
        limitedPickerPresentCount += 1
        lock.unlock()
    }

    static func makeSolidCGImage(width: Int, height: Int, r: UInt8 = 180, g: UInt8 = 150, b: UInt8 = 120) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for i in 0..<(width * height) {
            bytes[i * 4] = r
            bytes[i * 4 + 1] = g
            bytes[i * 4 + 2] = b
            bytes[i * 4 + 3] = 255
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        return ctx.makeImage()
    }
}

// MARK: - Batch 2 Automated Regression Suite

@MainActor
final class PhotoRecommendationRegressionTests: XCTestCase {
    private var fixedCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600) ?? .current
        return cal
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        let comps = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return fixedCalendar.date(from: comps)!
    }

    private func makeTempDir(_ label: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroBatch2-\(label)-\(UUID().uuidString)", isDirectory: true)
    }

    // MARK: 1. Multi-Day Clustering, >2.5h Gap Split, >2km Ephemeral Distance Split & Coordinate Stripping

    func testMultiDayEventSplittingAndEphemeralLocationDistanceSplit() {
        let now = date(2026, 12, 23, 18, 0)
        // Event A: Dec 22 afternoon (3 photos at same spot)
        let eventA = [
            PhotoCandidateAsset(localIdentifier: "A1", creationDate: date(2026, 12, 22, 14, 0), pixelWidth: 3024, pixelHeight: 4032, latitude: 35.0116, longitude: 135.7681),
            PhotoCandidateAsset(localIdentifier: "A2", creationDate: date(2026, 12, 22, 14, 20), pixelWidth: 3024, pixelHeight: 4032, latitude: 35.0120, longitude: 135.7685),
            PhotoCandidateAsset(localIdentifier: "A3", creationDate: date(2026, 12, 22, 14, 45), pixelWidth: 4032, pixelHeight: 3024, latitude: 35.0122, longitude: 135.7688),
        ]
        // Event B: Same day within 1h, BUT 5km away (>2km) -> MUST split into its own cluster!
        let eventB = [
            PhotoCandidateAsset(localIdentifier: "B1", creationDate: date(2026, 12, 22, 15, 30), pixelWidth: 4032, pixelHeight: 3024, latitude: 35.0566, longitude: 135.7681),
            PhotoCandidateAsset(localIdentifier: "B2", creationDate: date(2026, 12, 22, 15, 50), pixelWidth: 4032, pixelHeight: 3024, latitude: 35.0570, longitude: 135.7682),
            PhotoCandidateAsset(localIdentifier: "B3", creationDate: date(2026, 12, 22, 16, 10), pixelWidth: 4032, pixelHeight: 3024, latitude: 35.0572, longitude: 135.7684),
        ]
        // Event C: Next day morning (>2.5h and next calendar day)
        let eventC = [
            PhotoCandidateAsset(localIdentifier: "C1", creationDate: date(2026, 12, 23, 9, 10), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "C2", creationDate: date(2026, 12, 23, 9, 25), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "C3", creationDate: date(2026, 12, 23, 9, 40), pixelWidth: 3024, pixelHeight: 4032),
        ]

        let clusters = PhotoRecommendationClusterer.stage1BuildCandidateClusters(
            from: eventA + eventB + eventC,
            now: now,
            calendar: fixedCalendar
        )

        XCTAssertEqual(clusters.count, 3, "Must cleanly split into 3 distinct clusters across >2km distance and different days")
        // Verify ephemeral GPS coordinates are stripped immediately after Stage 1
        for cluster in clusters {
            for asset in cluster.assets {
                XCTAssertNil(asset.latitude, "Ephemeral latitude must be discarded immediately after Stage 1")
                XCTAssertNil(asset.longitude, "Ephemeral longitude must be discarded immediately after Stage 1")
            }
        }
    }

    // MARK: 2. Midnight Continuous Night Shoot (22:00-02:00) Exemption

    func testMidnightContinuousNightShootStaysInSingleCluster() {
        let now = date(2026, 12, 23, 10, 0)
        let nightShoot = [
            PhotoCandidateAsset(localIdentifier: "N1", creationDate: date(2026, 12, 22, 23, 15), pixelWidth: 4032, pixelHeight: 3024),
            PhotoCandidateAsset(localIdentifier: "N2", creationDate: date(2026, 12, 22, 23, 50), pixelWidth: 4032, pixelHeight: 3024),
            PhotoCandidateAsset(localIdentifier: "N3", creationDate: date(2026, 12, 23, 0, 25), pixelWidth: 4032, pixelHeight: 3024),
            PhotoCandidateAsset(localIdentifier: "N4", creationDate: date(2026, 12, 23, 1, 10), pixelWidth: 4032, pixelHeight: 3024),
        ]

        let clusters = PhotoRecommendationClusterer.stage1BuildCandidateClusters(
            from: nightShoot,
            now: now,
            calendar: fixedCalendar
        )

        XCTAssertEqual(clusters.count, 1, "Continuous 23:15 -> 01:10 late-night shoot must NOT split at midnight")
        XCTAssertEqual(clusters.first?.assets.count, 4)
    }

    // MARK: 3. Spam & Self-Export Filtering (100% Exclusion of Screenshots, Long Strips, Small Icons, Non-Rep Bursts, Missing Dates, Self-Exports)

    func testHardMetadataFiltersExcludeScreenshotsLongStripsSmallImagesBurstsMissingDatesAndSelfExports() {
        let now = date(2026, 12, 23, 18, 0)
        let base = date(2026, 12, 23, 14, 0)

        let dir = makeTempDir("SelfExport")
        let ledger = SelfExportLedger(fileURL: dir.appendingPathComponent("ledger.json"))
        ledger.recordExportedAssetIdentifiers(["SELF_EXPORT_1", "SELF_EXPORT_2"])

        let mixed: [PhotoCandidateAsset] = [
            // Screenshots -> rejected
            PhotoCandidateAsset(localIdentifier: "SS1", creationDate: base, pixelWidth: 1179, pixelHeight: 2556, isScreenshot: true),
            PhotoCandidateAsset(localIdentifier: "SS2", creationDate: base.addingTimeInterval(30), pixelWidth: 1179, pixelHeight: 2556, isScreenshot: true),
            // Hidden -> rejected
            PhotoCandidateAsset(localIdentifier: "HID1", creationDate: base.addingTimeInterval(60), pixelWidth: 3024, pixelHeight: 4032, isHidden: true),
            // Extreme long chat strip (ratio < 0.38) -> rejected
            PhotoCandidateAsset(localIdentifier: "LONG1", creationDate: base.addingTimeInterval(90), pixelWidth: 800, pixelHeight: 3200),
            // Extreme wide banner (ratio > 2.6) -> rejected
            PhotoCandidateAsset(localIdentifier: "WIDE1", creationDate: base.addingTimeInterval(120), pixelWidth: 3600, pixelHeight: 1000),
            // Low-pixel sticker/QR (<600px) -> rejected
            PhotoCandidateAsset(localIdentifier: "TINY1", creationDate: base.addingTimeInterval(150), pixelWidth: 480, pixelHeight: 480),
            // Missing reliable creation date -> rejected
            PhotoCandidateAsset(localIdentifier: "NODATE1", creationDate: nil, pixelWidth: 3024, pixelHeight: 4032),
            // Self-exported collages recorded in SelfExportLedger -> rejected
            PhotoCandidateAsset(localIdentifier: "SELF_EXPORT_1", creationDate: base.addingTimeInterval(180), pixelWidth: 1080, pixelHeight: 1080),
            PhotoCandidateAsset(localIdentifier: "SELF_EXPORT_2", creationDate: base.addingTimeInterval(181), pixelWidth: 1200, pixelHeight: 1600),
            // Burst of 4 frames: only 1 representative survives -> collapses to 1 frame (NOT enough alone!)
            PhotoCandidateAsset(localIdentifier: "BURST_REP", creationDate: base.addingTimeInterval(240), pixelWidth: 3024, pixelHeight: 4032, burstIdentifier: "B001", representsBurst: true),
            PhotoCandidateAsset(localIdentifier: "BURST_2", creationDate: base.addingTimeInterval(241), pixelWidth: 3024, pixelHeight: 4032, burstIdentifier: "B001", representsBurst: false),
            PhotoCandidateAsset(localIdentifier: "BURST_3", creationDate: base.addingTimeInterval(242), pixelWidth: 3024, pixelHeight: 4032, burstIdentifier: "B001", representsBurst: false),
            // Two additional clean shots -> total 3 independent frames with BURST_REP
            PhotoCandidateAsset(localIdentifier: "CLEAN_2", creationDate: base.addingTimeInterval(400), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "CLEAN_3", creationDate: base.addingTimeInterval(600), pixelWidth: 4032, pixelHeight: 3024),
        ]

        let clusters = PhotoRecommendationClusterer.stage1BuildCandidateClusters(
            from: mixed,
            selfExportedIds: ledger.allExportedIdentifiers(),
            now: now,
            calendar: fixedCalendar
        )

        XCTAssertEqual(clusters.count, 1)
        let survivingIds = clusters[0].assets.map(\.localIdentifier)
        XCTAssertEqual(survivingIds, ["BURST_REP", "CLEAN_2", "CLEAN_3"])
    }

    // MARK: 4. All-Screenshots / Sparse Library Returns 0 Recommendations + Dismissed List Works

    func testAllScreenshotsSparseLibraryAndDismissedList() {
        let now = date(2026, 12, 23, 18, 0)
        let screenshotsOnly = (0..<12).map { i in
            PhotoCandidateAsset(
                localIdentifier: "S\(i)",
                creationDate: now.addingTimeInterval(Double(-i * 120)),
                pixelWidth: 1179,
                pixelHeight: 2556,
                isScreenshot: true
            )
        }
        XCTAssertTrue(
            PhotoRecommendationClusterer.stage1BuildCandidateClusters(from: screenshotsOnly, now: now, calendar: fixedCalendar).isEmpty,
            "All-screenshot library MUST return 0 clusters"
        )

        // Single burst collapsing to 1 independent shot -> 0 clusters
        let singleBurstOnly = (0..<6).map { i in
            PhotoCandidateAsset(
                localIdentifier: "BB\(i)",
                creationDate: now.addingTimeInterval(Double(-i)),
                pixelWidth: 3024,
                pixelHeight: 4032,
                burstIdentifier: "SAME_BURST",
                representsBurst: i == 0
            )
        }
        XCTAssertTrue(
            PhotoRecommendationClusterer.stage1BuildCandidateClusters(from: singleBurstOnly, now: now, calendar: fixedCalendar).isEmpty,
            "Single burst collapsing to 1 photo must NEVER be recommended"
        )

        // Scattered shots months apart (1 per month) -> 0 clusters (never pads random months together)
        let scattered = [
            PhotoCandidateAsset(localIdentifier: "M1", creationDate: date(2026, 10, 5, 12, 0), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "M2", creationDate: date(2026, 11, 12, 15, 0), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "M3", creationDate: date(2026, 12, 20, 10, 0), pixelWidth: 3024, pixelHeight: 4032),
        ]
        XCTAssertTrue(
            PhotoRecommendationClusterer.stage1BuildCandidateClusters(from: scattered, now: now, calendar: fixedCalendar).isEmpty,
            "Scattered single photos across months must return 0 clusters"
        )

        // Dismissed cluster list exclusion
        let validGroup = [
            PhotoCandidateAsset(localIdentifier: "V1", creationDate: date(2026, 12, 23, 10, 0), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "V2", creationDate: date(2026, 12, 23, 10, 15), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "V3", creationDate: date(2026, 12, 23, 10, 30), pixelWidth: 3024, pixelHeight: 4032),
        ]
        let firstPass = PhotoRecommendationClusterer.stage1BuildCandidateClusters(from: validGroup, now: now, calendar: fixedCalendar)
        XCTAssertEqual(firstPass.count, 1)
        let clusterId = firstPass[0].clusterId

        let secondPass = PhotoRecommendationClusterer.stage1BuildCandidateClusters(
            from: validGroup,
            dismissedClusterIds: [clusterId],
            now: now,
            calendar: fixedCalendar
        )
        XCTAssertTrue(secondPass.isEmpty, "Dismissed cluster ID must be excluded on subsequent scans")
    }

    // MARK: 5. Stage 2 Rejects >30% Document/PPT Clusters & Accepts Crisp Diptych

    func testStage2RejectsHighDocumentUtilityClusterAndAcceptsCleanDiptych() {
        let now = date(2026, 12, 23, 18, 0)
        let pptAssets = [
            PhotoCandidateAsset(localIdentifier: "P1", creationDate: date(2026, 12, 23, 11, 0), pixelWidth: 4032, pixelHeight: 3024),
            PhotoCandidateAsset(localIdentifier: "P2", creationDate: date(2026, 12, 23, 11, 5), pixelWidth: 4032, pixelHeight: 3024),
            PhotoCandidateAsset(localIdentifier: "P3", creationDate: date(2026, 12, 23, 11, 10), pixelWidth: 4032, pixelHeight: 3024),
            PhotoCandidateAsset(localIdentifier: "P4", creationDate: date(2026, 12, 23, 11, 15), pixelWidth: 4032, pixelHeight: 3024),
        ]
        let pptCluster = PhotoRecommendationClusterer.stage1BuildCandidateClusters(from: pptAssets, now: now, calendar: fixedCalendar)[0]
        // 2 of 4 probes are documents (50% > 30%) -> rejected!
        let pptProbes = [
            PhotoThumbnailProbe(localIdentifier: "P1", isLocallyAvailable: true, isDocumentOrUtility: true, sharpnessScore: 0.8, dominantPaletteHexes: ["#FFFFFF"], averageLuminance: 0.92, isNightLike: false, isPortraitLike: false, aspectRatio: 1.33),
            PhotoThumbnailProbe(localIdentifier: "P2", isLocallyAvailable: true, isDocumentOrUtility: true, sharpnessScore: 0.8, dominantPaletteHexes: ["#FFFFFF"], averageLuminance: 0.91, isNightLike: false, isPortraitLike: false, aspectRatio: 1.33),
            PhotoThumbnailProbe(localIdentifier: "P3", isLocallyAvailable: true, isDocumentOrUtility: false, sharpnessScore: 0.7, dominantPaletteHexes: ["#445566"], averageLuminance: 0.5, isNightLike: false, isPortraitLike: false, aspectRatio: 1.33),
            PhotoThumbnailProbe(localIdentifier: "P4", isLocallyAvailable: true, isDocumentOrUtility: false, sharpnessScore: 0.7, dominantPaletteHexes: ["#665544"], averageLuminance: 0.5, isNightLike: false, isPortraitLike: false, aspectRatio: 1.33),
        ]
        XCTAssertNil(
            PhotoRecommendationClusterer.stage2VerifyAndBuildCard(cluster: pptCluster, probes: pptProbes, now: now, calendar: fixedCalendar),
            "Cluster with >30% whiteboard/PPT/receipt images must be rejected in Stage 2"
        )

        // Exactly 2 crisp matching-aspect photos within 20 min -> accepted diptych
        let diptychAssets = [
            PhotoCandidateAsset(localIdentifier: "D1", creationDate: date(2026, 12, 23, 16, 0), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "D2", creationDate: date(2026, 12, 23, 16, 15), pixelWidth: 3024, pixelHeight: 4032),
        ]
        let diptychClusters = PhotoRecommendationClusterer.stage1BuildCandidateClusters(from: diptychAssets, now: now, calendar: fixedCalendar)
        XCTAssertEqual(diptychClusters.count, 1)
        let diptychProbes = diptychAssets.map {
            PhotoThumbnailProbe(localIdentifier: $0.localIdentifier, isLocallyAvailable: true, isDocumentOrUtility: false, sharpnessScore: 0.82, dominantPaletteHexes: ["#A3B1C6"], averageLuminance: 0.68, isNightLike: false, isPortraitLike: false, aspectRatio: 0.75)
        }
        let card = PhotoRecommendationClusterer.stage2VerifyAndBuildCard(cluster: diptychClusters[0], probes: diptychProbes, now: now, calendar: fixedCalendar)
        XCTAssertNotNil(card)
        XCTAssertEqual(card?.previewDNA.archetype, .galleryTriptychPlate)
    }

    // MARK: 6. Permission State Machine: .notDetermined Never Scans; .limited Only Scans Visible; Revoke/Stop Clears Cache While Keeping Imported Projects

    func testPermissionStateMachineZeroColdReadLimitedScopeRevokeCleanupAndProjectPreservation() async throws {
        let dir = makeTempDir("StateMachine")
        let prefs = RecommendationLocalPreferenceStore(fileURL: dir.appendingPathComponent("prefs.json"), defaultEnabled: false)
        let ledger = SelfExportLedger(fileURL: dir.appendingPathComponent("ledger.json"))
        let now = Date()

        let distinctTokens = Array(LocalAssetStore.shared.builtInCuratedSampleTokens().prefix(3))
        let sampleDatas = try distinctTokens.map { token -> Data in
            let url = try XCTUnwrap(LocalAssetStore.shared.builtInSampleURL(for: token))
            return try Data(contentsOf: url)
        }

        let assets = [
            PhotoCandidateAsset(localIdentifier: "E9B4C2D1-1234-5678-9ABC-DEF012345678/L0/001", creationDate: now.addingTimeInterval(-3600), pixelWidth: 3024, pixelHeight: 4032, isFavorite: true),
            PhotoCandidateAsset(localIdentifier: "E9B4C2D1-1234-5678-9ABC-DEF012345678/L0/002", creationDate: now.addingTimeInterval(-3200), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "E9B4C2D1-1234-5678-9ABC-DEF012345678/L0/003", creationDate: now.addingTimeInterval(-2800), pixelWidth: 4032, pixelHeight: 3024),
        ]

        // 1) Start in .notDetermined -> MUST NEVER prompt or read library on cold launch!
        let provider = MockPhotoRecommendationProvider(
            status: .notDetermined,
            requestedStatusAfterPrompt: .limited,
            candidates: assets,
            originalDataById: [
                assets[0].localIdentifier: sampleDatas[0],
                assets[1].localIdentifier: sampleDatas[1],
                assets[2].localIdentifier: sampleDatas[2],
            ]
        )

        let controller = PhotoLibraryRecommendationController(
            provider: provider,
            selfExportLedger: ledger,
            prefStore: prefs
        )
        controller.handleForegroundActive()
        await controller.performRecommendationScan()

        XCTAssertEqual(controller.accessStatus, .notDetermined)
        XCTAssertEqual(provider.requestAuthorizationCallCount, 0, "Cold launch MUST NEVER trigger authorization alert")
        XCTAssertTrue(provider.fetchCallLimits.isEmpty, "Unauthorized state MUST NEVER read photo library")
        XCTAssertTrue(controller.cards.isEmpty)

        // 2) User explicitly taps opt-in -> .limited -> scans only allowed visible photos
        let grantedStatus = await controller.requestAuthorizationAndEnable()
        XCTAssertEqual(grantedStatus, .limited)
        XCTAssertEqual(provider.requestAuthorizationCallCount, 1)
        XCTAssertEqual(provider.fetchCallLimits, [300], "Stage 1 must cap initial fetch at 300")
        XCTAssertEqual(controller.cards.count, 1)
        XCTAssertGreaterThan(controller.cachedThumbnailCount, 0)

        // 3) User clicks recommended card -> imports into an isolated SurfaceStore project
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("folio-snapshot.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )
        let card = try XCTUnwrap(controller.cards.first)
        let imported = await controller.openOrImportRecommendation(card, into: store)
        XCTAssertTrue(imported)
        XCTAssertEqual(store.projectSummaries.count, 1)
        XCTAssertEqual(store.snapshot.title, card.title, "Recommendation card title should write to snapshot.title")
        XCTAssertNil(store.snapshot.narrativeAnchor, "Recommendation card MUST NOT overwrite narrativeAnchor or hijack 3 factual title candidates")
        XCTAssertEqual(store.snapshot.frames.count, 3)
        XCTAssertGreaterThanOrEqual(store.snapshot.eligibleFrames.count, 2)

        // 4) Privacy Firewall check: OutboundPrivacyPayload MUST NOT contain any PHAsset.localIdentifier!
        let outbound = store.buildOutboundPrivacyPayload(confirmedOverride: true)
        let (encodedData, report) = PrivacyFirewall.encodeAndInspectOutboundPayload(outbound)
        XCTAssertTrue(report.isAllowed, "Imported project outbound payload must pass PrivacyFirewall: \(report.violations)")
        let rawJSON = String(data: try XCTUnwrap(encodedData), encoding: .utf8) ?? ""
        for a in assets {
            XCTAssertFalse(rawJSON.contains(a.localIdentifier), "PHAsset.localIdentifier MUST NEVER leak into OutboundPrivacyPayload")
        }

        // 5) User stops recommendations & clears cache -> cards & thumbnails cleared IMMEDIATELY (<100ms),
        //    AND user's already-imported project in SurfaceStore remains 100% intact!
        let startClear = Date()
        controller.stopRecommendationsAndClearCache()
        let elapsedMs = Date().timeIntervalSince(startClear) * 1000.0
        XCTAssertLessThan(elapsedMs, 100.0)
        XCTAssertFalse(controller.isFeatureEnabled)
        XCTAssertTrue(controller.cards.isEmpty)
        XCTAssertEqual(controller.cachedThumbnailCount, 0)
        XCTAssertEqual(provider.observingCount, 0, "Observer must be unregistered on stop")
        XCTAssertEqual(store.projectSummaries.count, 1, "Stopping recommendations MUST preserve user's imported projects")
        XCTAssertEqual(store.snapshot.frames.count, 3)
        XCTAssertGreaterThanOrEqual(store.snapshot.eligibleFrames.count, 2)

        // 6) Background masking clears volatile thumbnails immediately
        controller.enableRecommendationsIfAuthorized(triggerScan: false)
        await controller.performRecommendationScan()
        XCTAssertEqual(controller.cards.count, 1)
        XCTAssertGreaterThan(controller.cachedThumbnailCount, 0)
        controller.handleSceneBackgrounded()
        XCTAssertTrue(controller.isMaskedInBackground)
        XCTAssertEqual(controller.cachedThumbnailCount, 0, "Backgrounding must immediately release in-memory private thumbnails")

        // 7) External OS permission revocation wipes recommendations immediately on foreground return
        provider.setStatus(.denied)
        controller.handleForegroundActive()
        XCTAssertEqual(controller.accessStatus, .denied)
        XCTAssertTrue(controller.cards.isEmpty)
        XCTAssertEqual(controller.cachedThumbnailCount, 0)
    }

    // MARK: 7. Stale Async Callback Dropped After Revoke / Stop

    func testStaleAsyncScanCallbackIsDroppedAfterStopOrRevoke() async {
        let dir = makeTempDir("StaleCallback")
        let prefs = RecommendationLocalPreferenceStore(fileURL: dir.appendingPathComponent("prefs.json"), defaultEnabled: true)
        let now = Date()
        let assets = [
            PhotoCandidateAsset(localIdentifier: "S1", creationDate: now.addingTimeInterval(-3600), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "S2", creationDate: now.addingTimeInterval(-3300), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "S3", creationDate: now.addingTimeInterval(-3000), pixelWidth: 3024, pixelHeight: 4032),
        ]
        let provider = MockPhotoRecommendationProvider(status: .authorized, candidates: assets)
        provider.fetchDelayNanoseconds = 150_000_000 // 150ms slow fetch

        let controller = PhotoLibraryRecommendationController(provider: provider, prefStore: prefs)
        let scanTask = Task {
            await controller.performRecommendationScan()
        }
        // Let scan start, then immediately stop recommendations & revoke before fetch finishes
        try? await Task.sleep(nanoseconds: 30_000_000)
        provider.setStatus(.denied)
        controller.stopRecommendationsAndClearCache()

        await scanTask.value

        XCTAssertTrue(controller.cards.isEmpty, "Late callback from superseded scan generation MUST be dropped")
        XCTAssertEqual(controller.cachedThumbnailCount, 0)
        XCTAssertFalse(controller.isScanning)
    }

    // MARK: 8. PrivacyFirewall Explicitly Rejects PHAsset.localIdentifier Smuggling

    func testPrivacyFirewallBlocksPHAssetLocalIdentifierInPayloadAndTextFields() {
        let phId = "E9B4C2D1-1234-5678-9ABC-DEF012345678/L0/001"

        // 1) Smuggling PHAsset.localIdentifier in narrativeAnchor
        let anchorErrors = PrivacyFirewall.validateSensitiveText(phId, fieldLabel: "narrativeAnchor", maxLength: 64)
        XCTAssertTrue(anchorErrors.contains("FORBIDDEN_PII_OR_RAW_OCR:narrativeAnchor"))

        // 2) Smuggling PHAsset.localIdentifier in assetToken or extra localIdentifier key
        let smuggledJSON = """
        {
          "tripId": "kyoto_citywalk_01",
          "userConfirmedAudit": true,
          "localIdentifier": "\(phId)",
          "frames": [
            {
              "assetToken": "\(phId)",
              "aspectRatio": 0.75,
              "orientation": "portrait",
              "aestheticsScore": 0.85,
              "sharpnessScore": 0.9,
              "sceneCategory": "daylight",
              "semanticTags": ["street"],
              "dominantPalette": ["#C8A986"],
              "saliencyBox": {"x": 0.2, "y": 0.2, "width": 0.6, "height": 0.6},
              "clusterId": "c1",
              "isCulled": false,
              "relativeStopLabel": "Stop 01",
              "capturedTimeBucket": "09:00-09:30",
              "locked": false
            }
          ]
        }
        """
        let report = PrivacyFirewall.inspectRawJSONData(Data(smuggledJSON.utf8))
        XCTAssertFalse(report.isAllowed)
        XCTAssertTrue(report.violations.contains("FORBIDDEN_PII_OR_RAW_OCR:localIdentifier"))
        XCTAssertTrue(report.violations.contains("INVALID_ASSET_TOKEN:\(phId)"))
    }

    // MARK: 9. Bounded Pagination (300 -> 600 -> 900 Max) When Recent 300 Are All Screenshots

    func testBoundedPaginationExpandsUpTo900WhenFirst300AreScreenshots() async {
        let dir = makeTempDir("Pagination")
        let prefs = RecommendationLocalPreferenceStore(fileURL: dir.appendingPathComponent("prefs.json"), defaultEnabled: true)
        let now = Date()

        // First 300 are screenshots; items 300..302 are a clean 3-photo cluster!
        var candidates: [PhotoCandidateAsset] = (0..<300).map { i in
            PhotoCandidateAsset(
                localIdentifier: "SS_\(i)",
                creationDate: now.addingTimeInterval(Double(-i * 60)),
                pixelWidth: 1179,
                pixelHeight: 2556,
                isScreenshot: true
            )
        }
        let cleanBase = now.addingTimeInterval(-3600 * 48)
        candidates.append(contentsOf: [
            PhotoCandidateAsset(localIdentifier: "DEEP_1", creationDate: cleanBase, pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "DEEP_2", creationDate: cleanBase.addingTimeInterval(300), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "DEEP_3", creationDate: cleanBase.addingTimeInterval(600), pixelWidth: 4032, pixelHeight: 3024),
        ])

        let provider = MockPhotoRecommendationProvider(status: .authorized, candidates: candidates)
        let controller = PhotoLibraryRecommendationController(provider: provider, prefStore: prefs)
        await controller.performRecommendationScan()

        XCTAssertEqual(provider.fetchCallLimits, [300, 600], "Must expand from 300 to 600 only when first 300 yielded 0 clusters")
        XCTAssertEqual(controller.cards.count, 1)
        XCTAssertEqual(controller.cards[0].assetLocalIdentifiers, ["DEEP_1", "DEEP_2", "DEEP_3"])
    }
}
