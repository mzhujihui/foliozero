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
    var errorIds: Set<String> = []
    var cancelledIds: Set<String> = []
    var useStagedLocalProbe: Bool = false
    var onFetchOriginal: (@Sendable (_ localIdentifier: String, _ allowNetwork: Bool) -> Void)?
    var onFetchOriginalAsync: (@Sendable (_ localIdentifier: String, _ allowNetwork: Bool) async -> Void)?
    var fetchDelayNanoseconds: UInt64 = 0
    var probeDelayNanoseconds: UInt64 = 0

    struct OriginalFetchCall: Sendable, Equatable {
        let localIdentifier: String
        let allowNetwork: Bool
    }

    private(set) var fetchCallLimits: [Int] = []
    private(set) var originalFetchCalls: [OriginalFetchCall] = []
    private(set) var stagedFileURLsCreated: [URL] = []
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

    func setCandidates(_ next: [PhotoCandidateAsset]) {
        lock.lock()
        candidates = next
        lock.unlock()
    }

    func resetRecordedCounts() {
        lock.lock()
        fetchCallLimits.removeAll()
        originalFetchCalls.removeAll()
        stagedFileURLsCreated.removeAll()
        lock.unlock()
    }

    func fetchCallCount() -> Int {
        lock.withLock { fetchCallLimits.count }
    }

    func recordedOriginalFetchCalls() -> [OriginalFetchCall] {
        lock.withLock { originalFetchCalls }
    }

    func recordedStagedFileURLs() -> [URL] {
        lock.withLock { stagedFileURLsCreated }
    }

    func probeOriginalForImport(
        localIdentifier: String,
        stagingDirectory: URL
    ) async -> PhotoOriginalProbeOutcome {
        let shouldStage = lock.withLock { useStagedLocalProbe }
        guard shouldStage else {
            let availability = await checkOriginalAvailability(localIdentifier: localIdentifier)
            return PhotoOriginalProbeOutcome(availability: availability)
        }
        let outcome = await probeLocalOriginalAndStage(
            localIdentifier: localIdentifier,
            stagingDirectory: stagingDirectory
        )
        if let url = outcome.stagedFileURL {
            lock.withLock { stagedFileURLsCreated.append(url) }
        }
        return outcome
    }

    func fetchOriginalImageData(
        localIdentifier: String,
        allowNetwork: Bool
    ) async -> PhotoOriginalFetchResult {
        let (isCloud, isError, isCancelled, data, hook, asyncHook, currentStatus): (
            Bool,
            Bool,
            Bool,
            Data?,
            (@Sendable (String, Bool) -> Void)?,
            (@Sendable (String, Bool) async -> Void)?,
            PhotoRecommendationAccessStatus
        ) = lock.withLock {
            originalFetchCalls.append(OriginalFetchCall(localIdentifier: localIdentifier, allowNetwork: allowNetwork))
            return (
                cloudOnlyIds.contains(localIdentifier),
                errorIds.contains(localIdentifier),
                cancelledIds.contains(localIdentifier),
                originalDataById[localIdentifier],
                onFetchOriginal,
                onFetchOriginalAsync,
                status
            )
        }
        hook?(localIdentifier, allowNetwork)
        if let asyncHook {
            await asyncHook(localIdentifier, allowNetwork)
        }
        if !currentStatus.canReadLibrary || isCancelled {
            return PhotoOriginalFetchResult(
                localIdentifier: localIdentifier,
                imageData: nil,
                cancelled: true
            )
        }
        if isError {
            return PhotoOriginalFetchResult(
                localIdentifier: localIdentifier,
                imageData: nil,
                isInCloudOnly: false,
                cancelled: false,
                hasError: true
            )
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

    // MARK: - Helper for Built-In Real Sample JPEG Bytes

    private func loadBuiltInSampleDatas(count: Int) throws -> [Data] {
        let tokens = Array(LocalAssetStore.shared.builtInCuratedSampleTokens().prefix(count))
        XCTAssertEqual(tokens.count, count, "Expected \(count) built-in sample tokens")
        return try tokens.map { token in
            let url = try XCTUnwrap(LocalAssetStore.shared.builtInSampleURL(for: token))
            return try Data(contentsOf: url)
        }
    }

    private func waitUntilAwaitingCloudChoice(
        on controller: PhotoLibraryRecommendationController,
        timeoutNanoseconds: UInt64 = 2_000_000_000
    ) async -> RecommendationImportProgress? {
        let step: UInt64 = 10_000_000
        var waited: UInt64 = 0
        while waited < timeoutNanoseconds {
            if let progress = controller.activeImportProgress, progress.isAwaitingCloudChoice {
                return progress
            }
            try? await Task.sleep(nanoseconds: step)
            waited += step
        }
        return controller.activeImportProgress
    }

    // MARK: 10. Foreground Return Without PhotoLibrary Callback Refreshes A -> B With Valid Cover Thumbnail

    func testForegroundReturnWithoutLibraryCallbackRefreshesFromAToBWithValidCoverThumbnail() async throws {
        let dir = makeTempDir("FgRefreshAtoB")
        let prefs = RecommendationLocalPreferenceStore(fileURL: dir.appendingPathComponent("prefs.json"), defaultEnabled: true)
        let now = Date()

        let groupA = [
            PhotoCandidateAsset(localIdentifier: "A1", creationDate: now.addingTimeInterval(-7200), pixelWidth: 3024, pixelHeight: 4032, isFavorite: true),
            PhotoCandidateAsset(localIdentifier: "A2", creationDate: now.addingTimeInterval(-6900), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "A3", creationDate: now.addingTimeInterval(-6600), pixelWidth: 4032, pixelHeight: 3024),
        ]
        let groupB = [
            PhotoCandidateAsset(localIdentifier: "B1", creationDate: now.addingTimeInterval(-600), pixelWidth: 3024, pixelHeight: 4032, isFavorite: true),
            PhotoCandidateAsset(localIdentifier: "B2", creationDate: now.addingTimeInterval(-420), pixelWidth: 3024, pixelHeight: 4032, isFavorite: true),
            PhotoCandidateAsset(localIdentifier: "B3", creationDate: now.addingTimeInterval(-240), pixelWidth: 4032, pixelHeight: 3024),
            PhotoCandidateAsset(localIdentifier: "B4", creationDate: now.addingTimeInterval(-120), pixelWidth: 3024, pixelHeight: 4032),
        ]

        let provider = MockPhotoRecommendationProvider(status: .authorized, candidates: groupA)
        let controller = PhotoLibraryRecommendationController(
            provider: provider,
            prefStore: prefs,
            foregroundRefreshDebounceNanoseconds: 30_000_000
        )

        // Initial foreground scan loads group A with valid cover thumbnail
        await controller.performRecommendationScan()
        let cardA = try XCTUnwrap(controller.cards.first)
        XCTAssertEqual(cardA.assetLocalIdentifiers, ["A1", "A2", "A3"])
        XCTAssertNotNil(controller.cachedThumbnail(for: cardA.coverLocalIdentifier))

        // Background the app: stale cards AND thumbnails must both be invalidated
        controller.handleSceneBackgrounded()
        XCTAssertTrue(controller.isMaskedInBackground)
        XCTAssertTrue(controller.cards.isEmpty, "Leaving foreground must invalidate stale cards so old cards never show blank covers")
        XCTAssertEqual(controller.cachedThumbnailCount, 0)

        // User shoots new group B while backgrounded; NO PHPhotoLibraryChangeObserver callback fires
        provider.setCandidates(groupB)

        // Return to active foreground -> must NOT display stale card A before refresh completes,
        // and once refresh completes must show fresh group B with a non-nil cover thumbnail
        controller.handleForegroundActive()
        XCTAssertTrue(controller.cards.isEmpty, "Stale card A must not be shown before fresh foreground scan completes")

        await controller.waitForForegroundRefreshIdle()

        XCTAssertEqual(controller.cards.count, 1)
        let cardB = try XCTUnwrap(controller.cards.first)
        XCTAssertEqual(cardB.assetLocalIdentifiers, ["B1", "B2", "B3", "B4"])
        XCTAssertNotEqual(cardB.id, cardA.id)
        XCTAssertNotNil(
            controller.cachedThumbnail(for: cardB.coverLocalIdentifier),
            "Refreshed card B must have a valid cover thumbnail on foreground return"
        )
    }

    // MARK: 11. Permission Downgrade (.authorized -> .limited Where A Is No Longer Visible) Never Shows Stale A

    func testForegroundReturnAfterPermissionDowngradeNeverShowsStaleCardA() async throws {
        let dir = makeTempDir("PermDowngrade")
        let prefs = RecommendationLocalPreferenceStore(fileURL: dir.appendingPathComponent("prefs.json"), defaultEnabled: true)
        let now = Date()

        let groupA = [
            PhotoCandidateAsset(localIdentifier: "FULL_A1", creationDate: now.addingTimeInterval(-3600), pixelWidth: 3024, pixelHeight: 4032, isFavorite: true),
            PhotoCandidateAsset(localIdentifier: "FULL_A2", creationDate: now.addingTimeInterval(-3300), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "FULL_A3", creationDate: now.addingTimeInterval(-3000), pixelWidth: 4032, pixelHeight: 3024),
        ]
        let limitedGroupC = [
            PhotoCandidateAsset(localIdentifier: "LIM_C1", creationDate: now.addingTimeInterval(-900), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "LIM_C2", creationDate: now.addingTimeInterval(-600), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "LIM_C3", creationDate: now.addingTimeInterval(-300), pixelWidth: 4032, pixelHeight: 3024),
        ]

        let provider = MockPhotoRecommendationProvider(status: .authorized, candidates: groupA)
        let controller = PhotoLibraryRecommendationController(
            provider: provider,
            prefStore: prefs,
            foregroundRefreshDebounceNanoseconds: 30_000_000
        )

        await controller.performRecommendationScan()
        XCTAssertEqual(controller.cards.first?.assetLocalIdentifiers, ["FULL_A1", "FULL_A2", "FULL_A3"])

        // 1) Background -> downgrade from .authorized to .limited with 0 visible assets (A no longer accessible)
        controller.handleSceneBackgrounded()
        provider.setStatus(.limited)
        provider.setCandidates([])

        controller.handleForegroundActive()
        XCTAssertEqual(controller.accessStatus, .limited)
        XCTAssertTrue(controller.cards.isEmpty, "Old card A must be absent immediately upon foreground re-entry")

        await controller.waitForForegroundRefreshIdle()
        XCTAssertEqual(controller.accessStatus, .limited)
        XCTAssertTrue(controller.cards.isEmpty, "Downgraded .limited scope without A must NEVER show stale card A")
        XCTAssertEqual(controller.cachedThumbnailCount, 0)

        // 2) Even if status downgrades directly without a background transition, stale cards are purged immediately
        provider.setStatus(.authorized)
        provider.setCandidates(groupA)
        await controller.performRecommendationScan()
        XCTAssertEqual(controller.cards.first?.assetLocalIdentifiers, ["FULL_A1", "FULL_A2", "FULL_A3"])

        provider.setStatus(.limited)
        provider.setCandidates(limitedGroupC)
        controller.handleForegroundActive()
        XCTAssertTrue(controller.cards.isEmpty, "Direct tier downgrade must immediately clear pre-downgrade card A")

        await controller.waitForForegroundRefreshIdle()
        XCTAssertEqual(controller.cards.count, 1)
        let cardC = try XCTUnwrap(controller.cards.first)
        XCTAssertEqual(cardC.assetLocalIdentifiers, ["LIM_C1", "LIM_C2", "LIM_C3"])
        XCTAssertNotNil(controller.cachedThumbnail(for: cardC.coverLocalIdentifier))
    }

    // MARK: 12. Rapid Consecutive Foreground Returns Coalesce Into a Single Bounded Scan

    func testRapidConsecutiveForegroundReturnsCoalesceIntoSingleBoundedScan() async throws {
        let dir = makeTempDir("FgCoalesce")
        let prefs = RecommendationLocalPreferenceStore(fileURL: dir.appendingPathComponent("prefs.json"), defaultEnabled: true)
        let now = Date()

        let group = [
            PhotoCandidateAsset(localIdentifier: "R1", creationDate: now.addingTimeInterval(-1800), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "R2", creationDate: now.addingTimeInterval(-1500), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "R3", creationDate: now.addingTimeInterval(-1200), pixelWidth: 4032, pixelHeight: 3024),
        ]

        let provider = MockPhotoRecommendationProvider(status: .authorized, candidates: group)
        let controller = PhotoLibraryRecommendationController(
            provider: provider,
            prefStore: prefs,
            foregroundRefreshDebounceNanoseconds: 60_000_000
        )

        // Simulate rapid back-to-back foreground / inactive bounces within the debounce window
        controller.handleSceneBackgrounded()
        controller.handleForegroundActive()
        try? await Task.sleep(nanoseconds: 15_000_000)
        controller.handleForegroundActive()
        try? await Task.sleep(nanoseconds: 15_000_000)
        controller.handleSceneBackgrounded()
        controller.handleForegroundActive()
        controller.handleForegroundActive()

        await controller.waitForForegroundRefreshIdle()

        XCTAssertEqual(
            provider.fetchCallCount(),
            1,
            "Rapid consecutive foreground bounces must coalesce into a single bounded scan"
        )
        XCTAssertEqual(controller.cards.count, 1)
        let card = try XCTUnwrap(controller.cards.first)
        XCTAssertNotNil(controller.cachedThumbnail(for: card.coverLocalIdentifier))

        // Repeated view re-appearances while staying active with valid cards & covers must NOT trigger extra full scans
        controller.handleForegroundActive()
        controller.handleForegroundActive()
        controller.handleForegroundActive()
        await controller.waitForForegroundRefreshIdle()

        XCTAssertEqual(
            provider.fetchCallCount(),
            1,
            "Repeated foreground appearances without invalidation must NOT re-scan redundantly"
        )
    }

    // MARK: 13. Public-API Original Probe: All-Local Originals Reuse Staged Bytes With Zero Network

    func testPublicOriginalProbeAllLocalImportsWithoutNetworkAndReusesStagedBytes() async throws {
        let dir = makeTempDir("ProbeAllLocal")
        let prefs = RecommendationLocalPreferenceStore(fileURL: dir.appendingPathComponent("prefs.json"), defaultEnabled: true)
        let now = Date()
        let sampleDatas = try loadBuiltInSampleDatas(count: 3)

        let assets = [
            PhotoCandidateAsset(localIdentifier: "LOC_1", creationDate: now.addingTimeInterval(-2400), pixelWidth: 3024, pixelHeight: 4032, isFavorite: true),
            PhotoCandidateAsset(localIdentifier: "LOC_2", creationDate: now.addingTimeInterval(-2100), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "LOC_3", creationDate: now.addingTimeInterval(-1800), pixelWidth: 4032, pixelHeight: 3024),
        ]

        let provider = MockPhotoRecommendationProvider(
            status: .authorized,
            candidates: assets,
            originalDataById: [
                "LOC_1": sampleDatas[0],
                "LOC_2": sampleDatas[1],
                "LOC_3": sampleDatas[2],
            ]
        )
        provider.useStagedLocalProbe = true

        let controller = PhotoLibraryRecommendationController(provider: provider, prefStore: prefs)
        await controller.performRecommendationScan()
        let card = try XCTUnwrap(controller.cards.first)

        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("snapshot.json"),
            assetStore: assetStore,
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        let ok = await controller.openOrImportRecommendation(card, into: store)
        XCTAssertTrue(ok)
        XCTAssertEqual(store.snapshot.frames.count, 3)
        XCTAssertNil(controller.activeImportProgress)

        let calls = provider.recordedOriginalFetchCalls()
        XCTAssertTrue(calls.allSatisfy { !$0.allowNetwork }, "All-local originals must NEVER request network access")
        XCTAssertEqual(
            calls.count,
            3,
            "Stage 3C must reuse staged local bytes from Stage 3A instead of fetching each original twice"
        )
        for stagedURL in provider.recordedStagedFileURLs() {
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: stagedURL.path),
                "Temporary staged original file must be cleaned up immediately after import"
            )
        }
    }

    // MARK: 14. Public-API Original Probe: Mixed Local + iCloud Assets Never Fetch Network Until User Confirms

    func testPublicOriginalProbeMixedCloudSeparatesCountsAndHonorsUserChoice() async throws {
        let dir = makeTempDir("ProbeMixedCloud")
        let prefs = RecommendationLocalPreferenceStore(fileURL: dir.appendingPathComponent("prefs.json"), defaultEnabled: true)
        let now = Date()
        let sampleDatas = try loadBuiltInSampleDatas(count: 4)

        let assets = [
            PhotoCandidateAsset(localIdentifier: "MIX_L1", creationDate: now.addingTimeInterval(-3600), pixelWidth: 3024, pixelHeight: 4032, isFavorite: true),
            PhotoCandidateAsset(localIdentifier: "MIX_C1", creationDate: now.addingTimeInterval(-3300), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "MIX_L2", creationDate: now.addingTimeInterval(-3000), pixelWidth: 4032, pixelHeight: 3024),
            PhotoCandidateAsset(localIdentifier: "MIX_C2", creationDate: now.addingTimeInterval(-2700), pixelWidth: 3024, pixelHeight: 4032),
        ]

        let provider = MockPhotoRecommendationProvider(
            status: .authorized,
            candidates: assets,
            originalDataById: [
                "MIX_L1": sampleDatas[0],
                "MIX_C1": sampleDatas[1],
                "MIX_L2": sampleDatas[2],
                "MIX_C2": sampleDatas[3],
            ]
        )
        provider.cloudOnlyIds = ["MIX_C1", "MIX_C2"]
        provider.useStagedLocalProbe = true

        let controller = PhotoLibraryRecommendationController(provider: provider, prefStore: prefs)
        await controller.performRecommendationScan()
        let card = try XCTUnwrap(controller.cards.first)

        // Sub-case A: User chooses local-only -> zero network fetches, only the 2 local originals are imported
        let localOnlyStore = SurfaceStore(
            storageURL: dir.appendingPathComponent("snapshot-local-only.json"),
            assetStore: LocalAssetStore(baseDirectory: dir.appendingPathComponent("AssetsLocalOnly", isDirectory: true)),
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )
        let localOnlyTask = Task {
            await controller.openOrImportRecommendation(card, into: localOnlyStore)
        }
        let awaitingA = await waitUntilAwaitingCloudChoice(on: controller)
        XCTAssertEqual(awaitingA?.isAwaitingCloudChoice, true)
        XCTAssertEqual(awaitingA?.localReadyCount, 2)
        XCTAssertEqual(awaitingA?.pendingCloudCount, 2)
        XCTAssertTrue(
            provider.recordedOriginalFetchCalls().allSatisfy { !$0.allowNetwork },
            "Pre-check MUST NOT allow network access before explicit user confirmation"
        )

        controller.resolveCloudImportChoice(.localOnly)
        let okLocalOnly = await localOnlyTask.value
        XCTAssertTrue(okLocalOnly)
        XCTAssertEqual(localOnlyStore.snapshot.frames.count, 2)
        XCTAssertTrue(
            provider.recordedOriginalFetchCalls().allSatisfy { !$0.allowNetwork },
            "Choosing local-only must keep allowNetwork == false for every asset"
        )

        // Sub-case B: User explicitly confirms cloud download -> only cloud-only assets use allowNetwork == true
        provider.resetRecordedCounts()
        controller.clearProjectMapping(projectId: localOnlyStore.snapshot.tripId)
        let cloudStore = SurfaceStore(
            storageURL: dir.appendingPathComponent("snapshot-cloud.json"),
            assetStore: LocalAssetStore(baseDirectory: dir.appendingPathComponent("AssetsCloud", isDirectory: true)),
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )
        let cloudTask = Task {
            await controller.openOrImportRecommendation(card, into: cloudStore)
        }
        let awaitingB = await waitUntilAwaitingCloudChoice(on: controller)
        XCTAssertEqual(awaitingB?.isAwaitingCloudChoice, true)
        XCTAssertEqual(awaitingB?.localReadyCount, 2)
        XCTAssertEqual(awaitingB?.pendingCloudCount, 2)
        XCTAssertTrue(
            provider.recordedOriginalFetchCalls().allSatisfy { !$0.allowNetwork },
            "No network download may start prior to user approval"
        )

        controller.resolveCloudImportChoice(.downloadFromCloud)
        let okCloud = await cloudTask.value
        XCTAssertTrue(okCloud)
        XCTAssertEqual(cloudStore.snapshot.frames.count, 4)

        let networkCalls = provider.recordedOriginalFetchCalls().filter(\.allowNetwork)
        XCTAssertEqual(
            Set(networkCalls.map(\.localIdentifier)),
            ["MIX_C1", "MIX_C2"],
            "Only cloud-only assets should trigger allowNetwork == true after user approval"
        )
        XCTAssertEqual(networkCalls.count, 2)
        for stagedURL in provider.recordedStagedFileURLs() {
            XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))
        }
    }

    // MARK: 15. Public-API Original Probe: All Unavailable / Offline Cloud Categorizes Cleanly Without Crash

    func testPublicOriginalProbeAllUnavailableOrOfflineCloudHandlesCleanlyWithoutCrash() async throws {
        let dir = makeTempDir("ProbeAllUnavailable")
        let prefs = RecommendationLocalPreferenceStore(fileURL: dir.appendingPathComponent("prefs.json"), defaultEnabled: true)
        let now = Date()
        let existingSample = try loadBuiltInSampleDatas(count: 2)

        // Seed store with an existing user project to verify it stays 100% untouched on failure
        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("snapshot.json"),
            assetStore: LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true)),
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )
        await store.importPhotoDataBatch([(existingSample[0], "jpg"), (existingSample[1], "jpg")], createNewProject: true)
        let existingProjectId = store.snapshot.tripId
        let existingFrameCount = store.snapshot.frames.count

        let assets = [
            PhotoCandidateAsset(localIdentifier: "ERR_1", creationDate: now.addingTimeInterval(-3600), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "ERR_2", creationDate: now.addingTimeInterval(-3300), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "ERR_3", creationDate: now.addingTimeInterval(-3000), pixelWidth: 4032, pixelHeight: 3024),
        ]

        // Sub-case A: All assets fail to read (unavailable / error)
        let errorProvider = MockPhotoRecommendationProvider(status: .authorized, candidates: assets)
        errorProvider.errorIds = ["ERR_1", "ERR_2", "ERR_3"]
        errorProvider.useStagedLocalProbe = true

        let errorController = PhotoLibraryRecommendationController(provider: errorProvider, prefStore: prefs)
        await errorController.performRecommendationScan()
        let errorCard = try XCTUnwrap(errorController.cards.first)

        let errorResult = await errorController.openOrImportRecommendation(errorCard, into: store)
        XCTAssertFalse(errorResult)
        XCTAssertNil(errorController.activeImportProgress)
        XCTAssertEqual(store.snapshot.tripId, existingProjectId, "Existing project must remain untouched when all originals are unavailable")
        XCTAssertEqual(store.snapshot.frames.count, existingFrameCount)
        XCTAssertTrue(errorProvider.recordedOriginalFetchCalls().allSatisfy { !$0.allowNetwork })

        // Sub-case B: All assets are iCloud-only (no local copies) and user declines cloud download
        let cloudOnlyProvider = MockPhotoRecommendationProvider(status: .authorized, candidates: assets)
        cloudOnlyProvider.cloudOnlyIds = ["ERR_1", "ERR_2", "ERR_3"]
        cloudOnlyProvider.useStagedLocalProbe = true

        let cloudController = PhotoLibraryRecommendationController(provider: cloudOnlyProvider, prefStore: prefs)
        await cloudController.performRecommendationScan()
        let cloudCard = try XCTUnwrap(cloudController.cards.first)

        let offlineTask = Task {
            await cloudController.openOrImportRecommendation(cloudCard, into: store)
        }
        let awaiting = await waitUntilAwaitingCloudChoice(on: cloudController)
        XCTAssertEqual(awaiting?.isAwaitingCloudChoice, true)
        XCTAssertEqual(awaiting?.localReadyCount, 0)
        XCTAssertEqual(awaiting?.pendingCloudCount, 3)

        cloudController.resolveCloudImportChoice(.localOnly)
        let offlineResult = await offlineTask.value
        XCTAssertFalse(offlineResult)
        XCTAssertNil(cloudController.activeImportProgress)
        XCTAssertEqual(store.snapshot.tripId, existingProjectId)
        XCTAssertEqual(store.snapshot.frames.count, existingFrameCount)
        XCTAssertTrue(cloudOnlyProvider.recordedOriginalFetchCalls().allSatisfy { !$0.allowNetwork })
    }

    // MARK: 16. Public-API Original Probe: Midway Revocation and User Cancellation Abort Safely & Clean State

    func testPublicOriginalProbeMidwayRevocationAndCancellationAbortSafelyAndCleanState() async throws {
        let dir = makeTempDir("ProbeMidwayRevokeCancel")
        let prefs = RecommendationLocalPreferenceStore(fileURL: dir.appendingPathComponent("prefs.json"), defaultEnabled: true)
        let now = Date()
        let sampleDatas = try loadBuiltInSampleDatas(count: 3)

        let assets = [
            PhotoCandidateAsset(localIdentifier: "REV_1", creationDate: now.addingTimeInterval(-3600), pixelWidth: 3024, pixelHeight: 4032, isFavorite: true),
            PhotoCandidateAsset(localIdentifier: "REV_2", creationDate: now.addingTimeInterval(-3300), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "REV_3", creationDate: now.addingTimeInterval(-3000), pixelWidth: 4032, pixelHeight: 3024),
        ]

        // Sub-case A: Permission revoked mid-probe after asset #1 has already been staged to disk
        let revokeProvider = MockPhotoRecommendationProvider(
            status: .authorized,
            candidates: assets,
            originalDataById: [
                "REV_1": sampleDatas[0],
                "REV_2": sampleDatas[1],
                "REV_3": sampleDatas[2],
            ]
        )
        revokeProvider.useStagedLocalProbe = true

        let revokeController = PhotoLibraryRecommendationController(provider: revokeProvider, prefStore: prefs)
        await revokeController.performRecommendationScan()
        let revokeCard = try XCTUnwrap(revokeController.cards.first)

        revokeProvider.onFetchOriginal = { [weak revokeProvider] localId, _ in
            if localId == "REV_2" {
                revokeProvider?.setStatus(.denied)
            }
        }

        let revokeStore = SurfaceStore(
            storageURL: dir.appendingPathComponent("snapshot-revoke.json"),
            assetStore: LocalAssetStore(baseDirectory: dir.appendingPathComponent("AssetsRevoke", isDirectory: true)),
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        let revokeResult = await revokeController.openOrImportRecommendation(revokeCard, into: revokeStore)
        XCTAssertFalse(revokeResult, "Import must safely abort when photo library permission is revoked mid-probe")
        XCTAssertEqual(revokeController.accessStatus, .denied)
        XCTAssertTrue(revokeController.cards.isEmpty, "Revocation during import must purge cached recommendations")
        XCTAssertNil(revokeController.activeImportProgress)
        XCTAssertTrue(revokeStore.projectSummaries.isEmpty, "Aborted import must not create a partial project")
        XCTAssertFalse(revokeProvider.recordedStagedFileURLs().isEmpty, "REV_1 should have been staged before REV_2 revoked")
        for stagedURL in revokeProvider.recordedStagedFileURLs() {
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: stagedURL.path),
                "Staged temporary file must be deleted when import aborts due to revocation"
            )
        }

        // Sub-case B: User cancels while awaiting cloud confirmation after local asset #1 was staged
        let cancelProvider = MockPhotoRecommendationProvider(
            status: .authorized,
            candidates: assets,
            originalDataById: [
                "REV_1": sampleDatas[0],
                "REV_2": sampleDatas[1],
                "REV_3": sampleDatas[2],
            ]
        )
        cancelProvider.cloudOnlyIds = ["REV_2", "REV_3"]
        cancelProvider.useStagedLocalProbe = true

        let cancelController = PhotoLibraryRecommendationController(provider: cancelProvider, prefStore: prefs)
        await cancelController.performRecommendationScan()
        let cancelCard = try XCTUnwrap(cancelController.cards.first)

        let cancelStore = SurfaceStore(
            storageURL: dir.appendingPathComponent("snapshot-cancel.json"),
            assetStore: LocalAssetStore(baseDirectory: dir.appendingPathComponent("AssetsCancel", isDirectory: true)),
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        let cancelTask = Task {
            await cancelController.openOrImportRecommendation(cancelCard, into: cancelStore)
        }
        let awaiting = await waitUntilAwaitingCloudChoice(on: cancelController)
        XCTAssertEqual(awaiting?.isAwaitingCloudChoice, true)
        XCTAssertEqual(awaiting?.localReadyCount, 1)
        XCTAssertEqual(awaiting?.pendingCloudCount, 2)

        cancelController.cancelActiveImport()
        let cancelResult = await cancelTask.value
        XCTAssertFalse(cancelResult)
        XCTAssertNil(cancelController.activeImportProgress)
        XCTAssertTrue(cancelStore.projectSummaries.isEmpty)
        XCTAssertTrue(cancelProvider.recordedOriginalFetchCalls().allSatisfy { !$0.allowNetwork })
        XCTAssertEqual(cancelProvider.recordedStagedFileURLs().count, 1)
        for stagedURL in cancelProvider.recordedStagedFileURLs() {
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: stagedURL.path),
                "Staged temporary file must be deleted when user cancels cloud confirmation"
            )
        }
    }

    // MARK: 17. Astra R1 P0: Cancelling Streaming Download Never Overwrites Another Project Title or Misbinds Cluster

    func testAstraR1_P0_CancelStreamingRecommendationImportNeverWritesTitleOrBindsOtherProject() async throws {
        let dir = makeTempDir("AstraR1P0CancelStreaming")
        let prefs = RecommendationLocalPreferenceStore(fileURL: dir.appendingPathComponent("prefs.json"), defaultEnabled: true)
        let now = Date()
        let sampleDatas = try loadBuiltInSampleDatas(count: 4)

        let store = SurfaceStore(
            storageURL: dir.appendingPathComponent("snapshot.json"),
            assetStore: LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true)),
            autoLoadBuiltInIfEmpty: false,
            startWithEmptyLandingWhenNoUserProject: true
        )

        // Seed Project A and Project B with distinct user titles, then keep Project A active
        await store.importPhotoDataBatch([(sampleDatas[0], "jpg")], createNewProject: true)
        let projectAId = store.snapshot.tripId
        store.setProjectTitle("旧作品甲")

        await store.importPhotoDataBatch([(sampleDatas[1], "jpg")], createNewProject: true)
        let projectBId = store.snapshot.tripId
        store.setProjectTitle("旧作品乙")
        XCTAssertNotEqual(projectAId, projectBId)

        XCTAssertTrue(store.switchToProject(projectId: projectAId))
        XCTAssertEqual(store.snapshot.tripId, projectAId)

        let assets = [
            PhotoCandidateAsset(localIdentifier: "R1_P0_1", creationDate: now.addingTimeInterval(-3600), pixelWidth: 3024, pixelHeight: 4032, isFavorite: true),
            PhotoCandidateAsset(localIdentifier: "R1_P0_2", creationDate: now.addingTimeInterval(-3300), pixelWidth: 3024, pixelHeight: 4032),
            PhotoCandidateAsset(localIdentifier: "R1_P0_3", creationDate: now.addingTimeInterval(-3000), pixelWidth: 4032, pixelHeight: 3024),
        ]

        let provider = MockPhotoRecommendationProvider(
            status: .authorized,
            candidates: assets,
            originalDataById: [
                "R1_P0_1": sampleDatas[0],
                "R1_P0_2": sampleDatas[2],
                "R1_P0_3": sampleDatas[3],
            ]
        )
        provider.cloudOnlyIds = ["R1_P0_1", "R1_P0_2", "R1_P0_3"]
        provider.useStagedLocalProbe = true
        provider.onFetchOriginalAsync = { _, allowNetwork in
            guard allowNetwork else { return }
            // Keep streaming download in-flight briefly until cancellation triggers
            try? await Task.sleep(nanoseconds: 5_000_000_000)
        }

        let controller = PhotoLibraryRecommendationController(provider: provider, prefStore: prefs)
        await controller.performRecommendationScan()
        let card = try XCTUnwrap(controller.cards.first)
        XCTAssertNotEqual(card.title, "旧作品乙")

        // Sub-case A: Only `store.cancelOngoingImport()` is triggered during Phase 3C streaming download,
        // then user opens Project B before the recommendation task unwinds.
        let taskA = Task {
            await controller.openOrImportRecommendation(card, into: store)
        }
        let awaitingA = await waitUntilAwaitingCloudChoice(on: controller)
        XCTAssertEqual(awaitingA?.isAwaitingCloudChoice, true)
        controller.resolveCloudImportChoice(.downloadFromCloud)

        // Wait until Phase 3C enters streaming preview
        var enteredStreamingA = false
        for _ in 0..<200 {
            if store.streamingImportPreview != nil {
                enteredStreamingA = true
                break
            }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertTrue(enteredStreamingA, "Recommendation import should enter Phase 3C streaming preview")

        store.cancelOngoingImport()
        XCTAssertTrue(store.switchToProject(projectId: projectBId))

        let resultA = await taskA.value
        XCTAssertFalse(resultA, "Cancelled streaming recommendation import must return false")
        XCTAssertEqual(store.snapshot.tripId, projectBId)
        XCTAssertEqual(store.snapshot.title, "旧作品乙", "Cancelled recommendation must NEVER overwrite another project's title")
        XCTAssertEqual(store.projectSummaries.first(where: { $0.projectId == projectAId })?.title, "旧作品甲")
        XCTAssertEqual(store.projectSummaries.first(where: { $0.projectId == projectBId })?.title, "旧作品乙")
        XCTAssertNil(prefs.existingProjectId(forClusterId: card.id), "Cancelled recommendation must NEVER bind cluster to another project")

        // Sub-case B: `controller.cancelActiveImport()` cancels Phase 3C streaming task too and leaves Project B intact
        XCTAssertTrue(store.switchToProject(projectId: projectAId))
        let taskB = Task {
            await controller.openOrImportRecommendation(card, into: store)
        }
        let awaitingB = await waitUntilAwaitingCloudChoice(on: controller)
        XCTAssertEqual(awaitingB?.isAwaitingCloudChoice, true)
        controller.resolveCloudImportChoice(.downloadFromCloud)

        var enteredStreamingB = false
        for _ in 0..<200 {
            if store.streamingImportPreview != nil {
                enteredStreamingB = true
                break
            }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertTrue(enteredStreamingB)

        controller.cancelActiveImport()
        store.cancelOngoingImport()
        XCTAssertTrue(store.switchToProject(projectId: projectBId))

        let resultB = await taskB.value
        XCTAssertFalse(resultB)
        XCTAssertEqual(store.snapshot.tripId, projectBId)
        XCTAssertEqual(store.snapshot.title, "旧作品乙")
        XCTAssertNil(prefs.existingProjectId(forClusterId: card.id))

        // Sub-case C: Normal uncancelled import still creates the dedicated new project, sets its title, and binds it cleanly
        provider.onFetchOriginalAsync = nil
        let taskC = Task {
            await controller.openOrImportRecommendation(card, into: store)
        }
        let awaitingC = await waitUntilAwaitingCloudChoice(on: controller)
        XCTAssertEqual(awaitingC?.isAwaitingCloudChoice, true)
        controller.resolveCloudImportChoice(.downloadFromCloud)

        let resultC = await taskC.value
        XCTAssertTrue(resultC, "Uncancelled recommendation import must still succeed")
        let createdProjectId = store.snapshot.tripId
        XCTAssertNotEqual(createdProjectId, projectAId)
        XCTAssertNotEqual(createdProjectId, projectBId)
        XCTAssertEqual(store.snapshot.title, card.title)
        XCTAssertEqual(prefs.existingProjectId(forClusterId: card.id), createdProjectId)
        XCTAssertEqual(store.projectSummaries.first(where: { $0.projectId == projectBId })?.title, "旧作品乙")
    }
}
