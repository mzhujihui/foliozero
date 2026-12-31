import CoreGraphics
import CryptoKit
import Foundation
import ImageIO

#if canImport(Photos)
import Photos
#endif

#if canImport(UIKit)
import PhotosUI
import UIKit
#endif

// MARK: - Three-Tier Progressive Photo Library Authorization Status

/// Exact four-state + restricted mapping of PHPhotoLibrary.authorizationStatus(for: .readWrite).
/// Pure Swift so macOS SwiftPM tests can exercise every transition deterministically without UIKit.
public enum PhotoRecommendationAccessStatus: String, Sendable, Equatable, CaseIterable {
    case notDetermined
    case limited
    case authorized
    case denied
    case restricted

    public var canReadLibrary: Bool {
        self == .authorized || self == .limited
    }

    public var shortPrivacyHeadline: String {
        switch self {
        case .notDetermined:
            return fzL("rec.banner.not_determined")
        case .limited:
            return fzL("rec.banner.limited")
        case .authorized:
            return fzL("rec.banner.authorized")
        case .denied:
            return fzL("rec.banner.denied")
        case .restricted:
            return fzL("rec.banner.restricted")
        }
    }

    public var shortBadgeText: String {
        switch self {
        case .notDetermined: return fzL("rec.status.not_determined")
        case .limited: return fzL("rec.status.limited")
        case .authorized: return fzL("rec.status.authorized_rec")
        case .denied: return fzL("rec.status.not_determined")
        case .restricted: return fzL("rec.status.restricted")
        }
    }
}

// MARK: - Pure-Data Stage 1 Metadata Candidate (In-Memory Only, Never Codable / Never Persisted)

/// Pure-Swift metadata snapshot for Stage 1 zero-pixel-decode clustering.
/// Intentionally NOT Codable: raw latitude/longitude are used ONLY in memory to split clusters >2km apart
/// and are discarded immediately after Stage 1. Neither coordinates nor localIdentifier ever enter OutboundPrivacyPayload.
public struct PhotoCandidateAsset: Sendable, Equatable {
    public let localIdentifier: String
    public let creationDate: Date?
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let isScreenshot: Bool
    public let isHidden: Bool
    public let burstIdentifier: String?
    public let representsBurst: Bool
    public let isFavorite: Bool
    public let isDepthEffect: Bool
    /// Ephemeral in-memory coordinates for Stage 1 Haversine distance splitting (>2km). Never stored or sent.
    public let latitude: Double?
    public let longitude: Double?

    public init(
        localIdentifier: String,
        creationDate: Date?,
        pixelWidth: Int,
        pixelHeight: Int,
        isScreenshot: Bool = false,
        isHidden: Bool = false,
        burstIdentifier: String? = nil,
        representsBurst: Bool = true,
        isFavorite: Bool = false,
        isDepthEffect: Bool = false,
        latitude: Double? = nil,
        longitude: Double? = nil
    ) {
        self.localIdentifier = localIdentifier
        self.creationDate = creationDate
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.isScreenshot = isScreenshot
        self.isHidden = isHidden
        self.burstIdentifier = burstIdentifier
        self.representsBurst = representsBurst
        self.isFavorite = isFavorite
        self.isDepthEffect = isDepthEffect
        self.latitude = latitude
        self.longitude = longitude
    }

    public var aspectRatio: Double {
        guard pixelHeight > 0 else { return 1.0 }
        return Double(pixelWidth) / Double(pixelHeight)
    }

    public var isStandardCameraAspect: Bool {
        let r = max(aspectRatio, 1.0 / max(0.01, aspectRatio))
        // Matches 1:1, 4:3, 3:2, 16:9 native camera ratios with small tolerance
        return abs(r - 1.0) < 0.08
            || abs(r - 1.333) < 0.08
            || abs(r - 1.5) < 0.08
            || abs(r - 1.778) < 0.08
    }
}

// MARK: - Stage 2 Lightweight Thumbnail Probe (256-360px, No Network)

public struct PhotoThumbnailProbe: Sendable, Equatable {
    public let localIdentifier: String
    public let isLocallyAvailable: Bool
    public let isDocumentOrUtility: Bool
    public let sharpnessScore: Double
    public let dominantPaletteHexes: [String]
    public let averageLuminance: Double
    public let isNightLike: Bool
    public let isPortraitLike: Bool
    public let aspectRatio: Double

    public init(
        localIdentifier: String,
        isLocallyAvailable: Bool,
        isDocumentOrUtility: Bool,
        sharpnessScore: Double,
        dominantPaletteHexes: [String],
        averageLuminance: Double,
        isNightLike: Bool,
        isPortraitLike: Bool,
        aspectRatio: Double
    ) {
        self.localIdentifier = localIdentifier
        self.isLocallyAvailable = isLocallyAvailable
        self.isDocumentOrUtility = isDocumentOrUtility
        self.sharpnessScore = sharpnessScore
        self.dominantPaletteHexes = dominantPaletteHexes
        self.averageLuminance = averageLuminance
        self.isNightLike = isNightLike
        self.isPortraitLike = isPortraitLike
        self.aspectRatio = aspectRatio
    }
}

public struct PhotoThumbnailFetchResult: @unchecked Sendable {
    public let probe: PhotoThumbnailProbe
    public let thumbnailImage: CGImage?

    public init(probe: PhotoThumbnailProbe, thumbnailImage: CGImage?) {
        self.probe = probe
        self.thumbnailImage = thumbnailImage
    }
}

// MARK: - Stage 3 Original Export Fetch Result

public struct PhotoOriginalFetchResult: Sendable {
    public let localIdentifier: String
    public let imageData: Data?
    public let fileExtension: String
    public let isInCloudOnly: Bool
    public let cancelled: Bool
    public let hasError: Bool

    public init(
        localIdentifier: String,
        imageData: Data?,
        fileExtension: String = "jpg",
        isInCloudOnly: Bool = false,
        cancelled: Bool = false,
        hasError: Bool = false
    ) {
        self.localIdentifier = localIdentifier
        self.imageData = imageData
        self.fileExtension = fileExtension
        self.isInCloudOnly = isInCloudOnly
        self.cancelled = cancelled
        self.hasError = hasError
    }
}

// MARK: - Recommended Album Card (In-Memory Only, Never Enters OutboundPrivacyPayload)

public struct RecommendedAlbumCard: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let badgeLabel: String
    public let coverLocalIdentifier: String
    public let previewLocalIdentifiers: [String]
    public let assetLocalIdentifiers: [String]
    public let totalClusterPhotoCount: Int
    public let favoriteCount: Int
    public let earliestCreationDate: Date
    public let latestCreationDate: Date
    public let previewDNA: CollectionStyleDNA
    public let localAvailableSampleCount: Int
    public let sampleCount: Int

    public init(
        id: String,
        title: String,
        subtitle: String,
        badgeLabel: String,
        coverLocalIdentifier: String,
        previewLocalIdentifiers: [String],
        assetLocalIdentifiers: [String],
        totalClusterPhotoCount: Int,
        favoriteCount: Int,
        earliestCreationDate: Date,
        latestCreationDate: Date,
        previewDNA: CollectionStyleDNA,
        localAvailableSampleCount: Int,
        sampleCount: Int
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.badgeLabel = badgeLabel
        self.coverLocalIdentifier = coverLocalIdentifier
        self.previewLocalIdentifiers = previewLocalIdentifiers
        self.assetLocalIdentifiers = assetLocalIdentifiers
        self.totalClusterPhotoCount = totalClusterPhotoCount
        self.favoriteCount = favoriteCount
        self.earliestCreationDate = earliestCreationDate
        self.latestCreationDate = latestCreationDate
        self.previewDNA = previewDNA
        self.localAvailableSampleCount = localAvailableSampleCount
        self.sampleCount = sampleCount
    }

    /// Compact single-line plain-Chinese film canister readout (e.g. `6 张 · 17:20`).
    public func compactFilmCanisterMeta(calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.hour, .minute], from: earliestCreationDate)
        let hh = comps.hour ?? 0
        let mm = comps.minute ?? 0
        return fzL("rec.meta.count_time", totalClusterPhotoCount, hh, mm)
    }

    /// 35mm film-strip edge code printed along the lower perforation track (e.g. `ROLL 01 · 12.28 · 06 EXP`).
    public func filmStripEdgeCode(rollNumber: Int, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.month, .day], from: earliestCreationDate)
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        return String(format: "ROLL %02d · %02d.%02d · %02d EXP", max(1, rollNumber), month, day, max(1, totalClusterPhotoCount))
    }
}

// MARK: - Stage 3 Import Progress & Cloud Choice State

public struct RecommendationImportProgress: Sendable, Equatable {
    public let cardId: String
    public let cardTitle: String
    public let currentIndex: Int
    public let totalCount: Int
    public let message: String
    public let localReadyCount: Int
    public let pendingCloudCount: Int
    public let isAwaitingCloudChoice: Bool

    public init(
        cardId: String,
        cardTitle: String,
        currentIndex: Int,
        totalCount: Int,
        message: String,
        localReadyCount: Int = 0,
        pendingCloudCount: Int = 0,
        isAwaitingCloudChoice: Bool = false
    ) {
        self.cardId = cardId
        self.cardTitle = cardTitle
        self.currentIndex = currentIndex
        self.totalCount = totalCount
        self.message = message
        self.localReadyCount = localReadyCount
        self.pendingCloudCount = pendingCloudCount
        self.isAwaitingCloudChoice = isAwaitingCloudChoice
    }
}

// MARK: - Local Self-Export Ledger & Dismissed Recommendation Store

/// Tracks PHAsset localIdentifiers created by FolioZero itself so exported collages/grids
/// are NEVER recommended right back to the user as raw shoots. Local-only, never transmitted.
public final class SelfExportLedger: @unchecked Sendable {
    public static let shared = SelfExportLedger()

    private let lock = NSLock()
    private let fileURL: URL
    private var exportedIds: Set<String> = []
    private static let maxStoredEntries = 500

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = appSupport
                .appendingPathComponent("FolioZero", isDirectory: true)
                .appendingPathComponent("self-export-ledger.json")
        }
        loadFromDisk()
    }

    public func recordExportedAssetIdentifiers(_ ids: [String]) {
        let cleaned = ids.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return }
        lock.lock()
        for id in cleaned {
            exportedIds.insert(id)
        }
        if exportedIds.count > Self.maxStoredEntries {
            exportedIds = Set(Array(exportedIds).prefix(Self.maxStoredEntries))
        }
        let snapshot = Array(exportedIds).sorted()
        lock.unlock()
        persist(snapshot)
    }

    public func allExportedIdentifiers() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return exportedIds
    }

    public func contains(_ localIdentifier: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return exportedIds.contains(localIdentifier)
    }

    public func clear() {
        lock.lock()
        exportedIds.removeAll()
        lock.unlock()
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String].self, from: data)
        else {
            return
        }
        lock.lock()
        exportedIds = Set(decoded)
        lock.unlock()
    }

    private func persist(_ list: [String]) {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(list)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            // Best-effort local persistence
        }
    }
}

/// Persists locally dismissed recommendation cluster IDs ("不推荐这组") and card->project mappings.
/// Never modifies or touches the system photo library.
public final class RecommendationLocalPreferenceStore: @unchecked Sendable {
    public static let shared = RecommendationLocalPreferenceStore()

    private struct DiskPayload: Codable {
        var featureEnabled: Bool
        var dismissedClusterIds: [String]
        var importedProjectByClusterId: [String: String]
    }

    private let lock = NSLock()
    private let fileURL: URL
    private var payload: DiskPayload

    public init(fileURL: URL? = nil, defaultEnabled: Bool = false) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = appSupport
                .appendingPathComponent("FolioZero", isDirectory: true)
                .appendingPathComponent("recommendation-prefs.json")
        }
        self.payload = DiskPayload(
            featureEnabled: defaultEnabled,
            dismissedClusterIds: [],
            importedProjectByClusterId: [:]
        )
        loadFromDisk()
    }

    public var isFeatureEnabled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return payload.featureEnabled
    }

    public func setFeatureEnabled(_ enabled: Bool) {
        lock.lock()
        payload.featureEnabled = enabled
        let copy = payload
        lock.unlock()
        persist(copy)
    }

    public func dismissedClusterIds() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return Set(payload.dismissedClusterIds)
    }

    public func dismissCluster(id: String) {
        guard !id.isEmpty else { return }
        lock.lock()
        if !payload.dismissedClusterIds.contains(id) {
            payload.dismissedClusterIds.append(id)
            if payload.dismissedClusterIds.count > 200 {
                payload.dismissedClusterIds.removeFirst(payload.dismissedClusterIds.count - 200)
            }
        }
        let copy = payload
        lock.unlock()
        persist(copy)
    }

    public func recordImportedProject(clusterId: String, projectId: String) {
        guard !clusterId.isEmpty, !projectId.isEmpty else { return }
        lock.lock()
        payload.importedProjectByClusterId[clusterId] = projectId
        let copy = payload
        lock.unlock()
        persist(copy)
    }

    public func existingProjectId(forClusterId clusterId: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return payload.importedProjectByClusterId[clusterId]
    }

    public func removeProjectMapping(projectId: String) {
        lock.lock()
        payload.importedProjectByClusterId = payload.importedProjectByClusterId.filter { $0.value != projectId }
        let copy = payload
        lock.unlock()
        persist(copy)
    }

    public func clearRecommendationCache(keepImportedProjects: Bool = true) {
        lock.lock()
        payload.dismissedClusterIds.removeAll()
        if !keepImportedProjects {
            payload.importedProjectByClusterId.removeAll()
        }
        let copy = payload
        lock.unlock()
        persist(copy)
    }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(DiskPayload.self, from: data)
        else {
            return
        }
        lock.lock()
        payload = decoded
        lock.unlock()
    }

    private func persist(_ snapshot: DiskPayload) {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            // Best-effort local persistence
        }
    }
}

// MARK: - Provider Protocol (Cross-Platform Abstraction for macOS SwiftPM Tests & iOS PhotoKit)

public enum PhotoOriginalAvailability: Sendable, Equatable {
    case localReady
    case cloudOnly
    case unavailable
    case cancelled
}

/// Result of Stage 3A local-only original probing.
/// When a local original is already retrieved via Apple's public non-network API,
/// it may be staged to a temporary file so Stage 3C reuses those bytes without
/// a redundant PhotoKit read or hoarding full originals in RAM.
public struct PhotoOriginalProbeOutcome: Sendable, Equatable {
    public let availability: PhotoOriginalAvailability
    public let stagedFileURL: URL?
    public let fileExtension: String

    public init(
        availability: PhotoOriginalAvailability,
        stagedFileURL: URL? = nil,
        fileExtension: String = "jpg"
    ) {
        self.availability = availability
        self.stagedFileURL = stagedFileURL
        self.fileExtension = fileExtension
    }
}

public protocol PhotoLibraryRecommendationProvider: AnyObject, Sendable {
    func currentAuthorizationStatus() -> PhotoRecommendationAccessStatus
    func requestReadWriteAuthorization() async -> PhotoRecommendationAccessStatus
    /// Fetches recent image metadata sorted newest-first, capped at `limit` (Stage 1 starts at 300, expands up to 900 only when needed).
    func fetchRecentPhotoCandidates(limit: Int, lookbackDays: Int) async -> [PhotoCandidateAsset]
    /// Fetches a local-only 256-360px thumbnail and anti-spam probe (isNetworkAccessAllowed = false).
    func fetchLocalThumbnailProbe(
        for candidate: PhotoCandidateAsset,
        targetPixelSize: Int
    ) async -> PhotoThumbnailFetchResult
    /// Lightweight availability check (zero full-image buffer retention) to separate local originals vs iCloud-only assets.
    func checkOriginalAvailability(localIdentifier: String) async -> PhotoOriginalAvailability
    /// Probes local original availability and optionally stages already-read local bytes to disk for Stage 3C reuse.
    func probeOriginalForImport(
        localIdentifier: String,
        stagingDirectory: URL
    ) async -> PhotoOriginalProbeOutcome
    /// Fetches original image bytes for Stage 3 import. `allowNetwork` is false during fast local pre-check.
    func fetchOriginalImageData(
        localIdentifier: String,
        allowNetwork: Bool
    ) async -> PhotoOriginalFetchResult
    func startObservingLibraryChanges(_ handler: @escaping @Sendable () -> Void)
    func stopObservingLibraryChanges()
    func presentLimitedLibraryPicker()
}

public extension PhotoLibraryRecommendationProvider {
    func checkOriginalAvailability(localIdentifier: String) async -> PhotoOriginalAvailability {
        let res = await fetchOriginalImageData(localIdentifier: localIdentifier, allowNetwork: false)
        if res.cancelled { return .cancelled }
        if let data = res.imageData, !data.isEmpty { return .localReady }
        if res.isInCloudOnly { return .cloudOnly }
        return .unavailable
    }

    func probeOriginalForImport(
        localIdentifier: String,
        stagingDirectory: URL
    ) async -> PhotoOriginalProbeOutcome {
        let availability = await checkOriginalAvailability(localIdentifier: localIdentifier)
        return PhotoOriginalProbeOutcome(availability: availability)
    }

    /// Public-API local-only probe that writes fetched compressed bytes directly to a temporary staging file
    /// (zero pixel decoding, zero RAM retention across batch items) so Stage 3C can reuse the staged file.
    func probeLocalOriginalAndStage(
        localIdentifier: String,
        stagingDirectory: URL
    ) async -> PhotoOriginalProbeOutcome {
        let res = await fetchOriginalImageData(localIdentifier: localIdentifier, allowNetwork: false)
        if res.cancelled {
            return PhotoOriginalProbeOutcome(availability: .cancelled)
        }
        if let data = res.imageData, !data.isEmpty {
            let safeExt = res.fileExtension.isEmpty ? "jpg" : res.fileExtension
            do {
                try FileManager.default.createDirectory(
                    at: stagingDirectory,
                    withIntermediateDirectories: true
                )
                let stagedURL = stagingDirectory.appendingPathComponent("\(UUID().uuidString).\(safeExt)")
                try data.write(to: stagedURL, options: [.atomic])
                return PhotoOriginalProbeOutcome(
                    availability: .localReady,
                    stagedFileURL: stagedURL,
                    fileExtension: safeExt
                )
            } catch {
                return PhotoOriginalProbeOutcome(
                    availability: .localReady,
                    stagedFileURL: nil,
                    fileExtension: safeExt
                )
            }
        }
        if res.isInCloudOnly {
            return PhotoOriginalProbeOutcome(availability: .cloudOnly)
        }
        return PhotoOriginalProbeOutcome(availability: .unavailable)
    }
}

// MARK: - Stage 1 & Stage 2 Pure-Swift Clustering, Anti-Spam & DNA Prediction Engine

public struct Stage1ClusterCandidate: Sendable, Equatable {
    public let clusterId: String
    /// Ordered chronologically (earliest -> latest) with burst duplicates collapsed.
    /// Notice: NO GPS coordinates are retained past Stage 1!
    public let assets: [PhotoCandidateAsset]
    public let earliestDate: Date
    public let latestDate: Date
    public let favoriteCount: Int
    public let qualityScore: Double

    public var isDiptychCandidate: Bool {
        assets.count == 2
    }
}

public enum PhotoRecommendationClusterer {
    public static let initialFetchLimit: Int = 300
    public static let maxExpandedFetchLimit: Int = 900
    public static let fetchPageStep: Int = 300
    public static let defaultLookbackDays: Int = 90
    public static let maxRecommendedCards: Int = 3
    public static let maxImportSelectionCount: Int = 36
    public static let defaultCuratedImportCap: Int = 24

    public static let maxGapSeconds: TimeInterval = 2.5 * 3600 // 2.5 hours
    public static let maxLocationDistanceMeters: Double = 2000.0 // 2.0 km (in-memory only!)
    public static let minPixelDimension: Int = 600
    public static let maxAspectRatio: Double = 2.6
    public static let minAspectRatio: Double = 0.38
    public static let maxDocumentUtilityRatio: Double = 0.30

    // MARK: Stage 1 — Pure Metadata Filtering & Spatio-Temporal Event Clustering (0 Pixel Decodes)

    public static func stage1BuildCandidateClusters(
        from rawCandidates: [PhotoCandidateAsset],
        selfExportedIds: Set<String> = [],
        dismissedClusterIds: Set<String> = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [Stage1ClusterCandidate] {
        // 1. Hard metadata spam filter + collapse burst duplicates
        var seenIds = Set<String>()
        var seenBurstIds = Set<String>()
        var eligible: [PhotoCandidateAsset] = []
        eligible.reserveCapacity(rawCandidates.count)

        for item in rawCandidates {
            guard !item.localIdentifier.isEmpty,
                  seenIds.insert(item.localIdentifier).inserted
            else { continue }

            // Hard exclusions
            guard !item.isScreenshot,
                  !item.isHidden,
                  !selfExportedIds.contains(item.localIdentifier),
                  item.pixelWidth >= minPixelDimension,
                  item.pixelHeight >= minPixelDimension
            else { continue }

            let ratio = item.aspectRatio
            guard ratio >= minAspectRatio, ratio <= maxAspectRatio else { continue }

            // Photos without reliable creationDate never participate in automatic timeline story clustering
            guard item.creationDate != nil else { continue }

            // Burst collapsing: keep only representative frame (or at most one frame per burstIdentifier)
            if let burstId = item.burstIdentifier, !burstId.isEmpty {
                guard item.representsBurst else { continue }
                guard seenBurstIds.insert(burstId).inserted else { continue }
            }

            eligible.append(item)
        }

        guard eligible.count >= 2 else { return [] }

        // Sort chronologically ascending for clean forward-splitting
        eligible.sort { lhs, rhs in
            let lDate = lhs.creationDate ?? .distantPast
            let rDate = rhs.creationDate ?? .distantPast
            if lDate != rDate { return lDate < rDate }
            return lhs.localIdentifier < rhs.localIdentifier
        }

        // 2. Time + in-memory distance splitting
        var rawGroups: [[PhotoCandidateAsset]] = []
        var currentGroup: [PhotoCandidateAsset] = [eligible[0]]

        for idx in 1..<eligible.count {
            let prev = eligible[idx - 1]
            let curr = eligible[idx]
            if shouldSplitCluster(between: prev, and: curr, calendar: calendar) {
                rawGroups.append(currentGroup)
                currentGroup = [curr]
            } else {
                currentGroup.append(curr)
            }
        }
        if !currentGroup.isEmpty {
            rawGroups.append(currentGroup)
        }

        // 3. Candidate qualification & deterministic quality ranking
        var qualified: [Stage1ClusterCandidate] = []
        for group in rawGroups {
            guard group.count >= 2 else { continue }
            if group.count == 2 {
                // Exactly 2 frames: allowed ONLY when close in time (<= 45 min) and aspect-matched for a diptych
                guard qualifiesForDiptychStage1(group[0], group[1]) else { continue }
            }

            guard let earliest = group.first?.creationDate,
                  let latest = group.last?.creationDate
            else { continue }

            let clusterId = stableClusterSignature(for: group, earliest: earliest, latest: latest)
            if dismissedClusterIds.contains(clusterId) { continue }

            // Strip ephemeral GPS coordinates immediately upon leaving Stage 1
            let sanitizedAssets = group.map { asset in
                PhotoCandidateAsset(
                    localIdentifier: asset.localIdentifier,
                    creationDate: asset.creationDate,
                    pixelWidth: asset.pixelWidth,
                    pixelHeight: asset.pixelHeight,
                    isScreenshot: false,
                    isHidden: false,
                    burstIdentifier: asset.burstIdentifier,
                    representsBurst: asset.representsBurst,
                    isFavorite: asset.isFavorite,
                    isDepthEffect: asset.isDepthEffect,
                    latitude: nil,
                    longitude: nil
                )
            }

            let favCount = sanitizedAssets.filter(\.isFavorite).count
            let score = computeStage1Score(
                assets: sanitizedAssets,
                latestDate: latest,
                favoriteCount: favCount,
                now: now
            )

            qualified.append(
                Stage1ClusterCandidate(
                    clusterId: clusterId,
                    assets: sanitizedAssets,
                    earliestDate: earliest,
                    latestDate: latest,
                    favoriteCount: favCount,
                    qualityScore: score
                )
            )
        }

        qualified.sort { lhs, rhs in
            if abs(lhs.qualityScore - rhs.qualityScore) > 0.0001 {
                return lhs.qualityScore > rhs.qualityScore
            }
            if lhs.latestDate != rhs.latestDate {
                return lhs.latestDate > rhs.latestDate
            }
            return lhs.clusterId < rhs.clusterId
        }

        return qualified
    }

    /// Splits two consecutive assets when:
    /// - Time delta > 2.5 hours, OR
    /// - Crosses calendar day (EXCEPT continuous late-night shoots 22:00..02:00 within 2.5h), OR
    /// - Both have ephemeral in-memory coordinates > 2.0 km apart.
    public static func shouldSplitCluster(
        between earlier: PhotoCandidateAsset,
        and later: PhotoCandidateAsset,
        calendar: Calendar = .current
    ) -> Bool {
        guard let d1 = earlier.creationDate, let d2 = later.creationDate else {
            return true
        }
        let gap = abs(d2.timeIntervalSince(d1))
        if gap > maxGapSeconds {
            return true
        }

        // Cross-day rule with 22:00 - 02:00 late-night shoot exemption
        if !calendar.isDate(d1, inSameDayAs: d2) {
            let earlierHour = calendar.component(.hour, from: d1)
            let laterHour = calendar.component(.hour, from: d2)
            let nextDayOfEarlier = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: d1))
            let isConsecutiveDay = nextDayOfEarlier.map { calendar.isDate($0, inSameDayAs: d2) } ?? false
            let isContinuousNightShoot = isConsecutiveDay && earlierHour >= 22 && laterHour < 2
            if !isContinuousNightShoot {
                return true
            }
        }

        // Ephemeral in-memory location split (>2km)
        if let lat1 = earlier.latitude, let lon1 = earlier.longitude,
           let lat2 = later.latitude, let lon2 = later.longitude
        {
            let meters = haversineMeters(lat1: lat1, lon1: lon1, lat2: lat2, lon2: lon2)
            if meters > maxLocationDistanceMeters {
                return true
            }
        }

        return false
    }

    private static func qualifiesForDiptychStage1(_ a: PhotoCandidateAsset, _ b: PhotoCandidateAsset) -> Bool {
        guard let d1 = a.creationDate, let d2 = b.creationDate else { return false }
        let gap = abs(d2.timeIntervalSince(d1))
        guard gap <= 45 * 60 else { return false }
        let rA = a.aspectRatio
        let rB = b.aspectRatio
        let sameOrientation = (rA >= 1.0 && rB >= 1.0) || (rA < 1.0 && rB < 1.0)
        let ratioSimilarity = max(rA, rB) / max(0.01, min(rA, rB))
        return sameOrientation && ratioSimilarity <= 1.25
    }

    /// Standard spherical Haversine distance in meters. Used transiently in memory only.
    public static func haversineMeters(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let earthRadius = 6_371_000.0
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let rLat1 = lat1 * .pi / 180.0
        let rLat2 = lat2 * .pi / 180.0
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(rLat1) * cos(rLat2) * sin(dLon / 2) * sin(dLon / 2)
        let c = 2 * atan2(sqrt(a), sqrt(max(0, 1 - a)))
        return earthRadius * c
    }

    private static func computeStage1Score(
        assets: [PhotoCandidateAsset],
        latestDate: Date,
        favoriteCount: Int,
        now: Date
    ) -> Double {
        let count = assets.count
        // Sweet spot count curve (3..24 photos scores highest; 2-photo diptychs slightly lower unless recent/favorite)
        let countScore: Double = {
            if count == 2 { return 0.55 }
            let clamped = min(Double(count), 24.0)
            return 0.72 + (log2(clamped) / log2(24.0)) * 0.45
        }()

        // Recency decay over 90 days
        let ageDays = max(0, now.timeIntervalSince(latestDate) / 86_400.0)
        let recencyScore = exp(-ageDays / 21.0) * 0.65

        // Favorites & native camera aspect bonus
        let favBonus = min(0.35, Double(favoriteCount) * 0.12)
        let cameraRatio = Double(assets.filter(\.isStandardCameraAspect).count) / Double(max(1, count))
        let cameraBonus = cameraRatio * 0.22
        let depthBonus = assets.contains(where: \.isDepthEffect) ? 0.06 : 0.0

        return countScore + recencyScore + favBonus + cameraBonus + depthBonus
    }

    public static func stableClusterSignature(
        for assets: [PhotoCandidateAsset],
        earliest: Date,
        latest: Date
    ) -> String {
        let ids = assets.map(\.localIdentifier).sorted().prefix(8).joined(separator: ",")
        let raw = "\(Int(earliest.timeIntervalSince1970))|\(Int(latest.timeIntervalSince1970))|\(assets.count)|\(ids)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return "rec_" + digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Selects 3-6 evenly distributed representative assets (favoring favorites + head/mid/tail) for Stage 2 thumbnail probing.
    public static func selectProbeSample(from cluster: Stage1ClusterCandidate) -> [PhotoCandidateAsset] {
        let assets = cluster.assets
        if assets.count <= 6 {
            return assets
        }
        let targetCount = 6
        var pickedIndices: [Int] = []
        let step = Double(assets.count - 1) / Double(targetCount - 1)
        for i in 0..<targetCount {
            let idx = min(assets.count - 1, max(0, Int((Double(i) * step).rounded())))
            if !pickedIndices.contains(idx) {
                pickedIndices.append(idx)
            }
        }
        // Swap in up to 2 favorites if not yet included
        let favIndices = assets.enumerated().compactMap { $0.element.isFavorite ? $0.offset : nil }
        for favIdx in favIndices.prefix(2) where !pickedIndices.contains(favIdx) {
            if pickedIndices.count < targetCount {
                pickedIndices.append(favIdx)
            } else if pickedIndices.count >= 3 {
                pickedIndices[pickedIndices.count - 2] = favIdx
            }
        }
        pickedIndices.sort()
        return pickedIndices.map { assets[$0] }
    }

    /// Selects up to `cap` (15-36) curated identifiers when clicking a large cluster for Stage 3 import.
    public static func selectCuratedImportIdentifiers(
        from assets: [PhotoCandidateAsset],
        coverId: String,
        cap: Int = defaultCuratedImportCap
    ) -> [String] {
        guard assets.count > cap else {
            return assets.map(\.localIdentifier)
        }
        var selected: [PhotoCandidateAsset] = []
        var usedIds = Set<String>()

        if let cover = assets.first(where: { $0.localIdentifier == coverId }) {
            selected.append(cover)
            usedIds.insert(cover.localIdentifier)
        }
        for fav in assets where fav.isFavorite && !usedIds.contains(fav.localIdentifier) {
            selected.append(fav)
            usedIds.insert(fav.localIdentifier)
            if selected.count >= cap / 2 { break }
        }
        let remaining = assets.filter { !usedIds.contains($0.localIdentifier) }
        let slotsLeft = max(0, cap - selected.count)
        if slotsLeft > 0 && !remaining.isEmpty {
            if remaining.count <= slotsLeft {
                selected.append(contentsOf: remaining)
            } else {
                let step = Double(remaining.count - 1) / Double(max(1, slotsLeft - 1))
                for i in 0..<slotsLeft {
                    let idx = min(remaining.count - 1, max(0, Int((Double(i) * step).rounded())))
                    let item = remaining[idx]
                    if usedIds.insert(item.localIdentifier).inserted {
                        selected.append(item)
                    }
                }
            }
        }
        // Restore chronological order
        let chosenSet = Set(selected.map(\.localIdentifier))
        return assets.filter { chosenSet.contains($0.localIdentifier) }.map(\.localIdentifier)
    }

    // MARK: Stage 2 — Anti-Spam Verification, Best Cover Selection & Style DNA Prediction

    public static func stage2VerifyAndBuildCard(
        cluster: Stage1ClusterCandidate,
        probes: [PhotoThumbnailProbe],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> RecommendedAlbumCard? {
        guard !probes.isEmpty else { return nil }

        let localProbes = probes.filter(\.isLocallyAvailable)
        // Must have at least one locally available thumbnail so we never render an empty/broken cover card
        guard !localProbes.isEmpty else { return nil }

        let utilityCount = localProbes.filter(\.isDocumentOrUtility).count
        let utilityRatio = Double(utilityCount) / Double(localProbes.count)

        if cluster.isDiptychCandidate {
            // Strict diptych gate: both photos must be non-document and crisp (>= 0.35)
            guard localProbes.count >= 2,
                  utilityCount == 0,
                  localProbes.allSatisfy({ $0.sharpnessScore >= 0.35 })
            else {
                return nil
            }
        } else {
            // Drop PPT / receipt / whiteboard clusters (>30% document/utility ratio)
            guard utilityRatio <= maxDocumentUtilityRatio else {
                return nil
            }
            let nonUtilityLocal = localProbes.filter { !$0.isDocumentOrUtility }
            guard !nonUtilityLocal.isEmpty else { return nil }
        }

        let favSet = Set(cluster.assets.filter(\.isFavorite).map(\.localIdentifier))
        let cleanLocalProbes = localProbes.filter { !$0.isDocumentOrUtility }
        let rankedCovers = cleanLocalProbes.sorted { lhs, rhs in
            let lScore = lhs.sharpnessScore + (favSet.contains(lhs.localIdentifier) ? 0.18 : 0.0)
            let rScore = rhs.sharpnessScore + (favSet.contains(rhs.localIdentifier) ? 0.18 : 0.0)
            if abs(lScore - rScore) > 0.001 { return lScore > rScore }
            return lhs.localIdentifier < rhs.localIdentifier
        }
        guard let bestCover = rankedCovers.first else { return nil }

        // Build lightweight synthetic SemanticFrames from Stage 2 probes to reuse CollectionAtmosphereEngine 1:1
        var syntheticFrames: [SemanticFrame] = []
        let paletteHexes: [String] = {
            var unique: [String] = []
            for p in cleanLocalProbes {
                for hex in p.dominantPaletteHexes where PrivacyFirewall.isValidHexColor(hex) {
                    if !unique.contains(hex) { unique.append(hex) }
                    if unique.count >= 5 { break }
                }
                if unique.count >= 5 { break }
            }
            return unique.isEmpty ? ["#C8A986", "#8C6A4E", "#546D82"] : unique
        }()

        let targetSyntheticCount = min(cluster.assets.count, 12)
        for i in 0..<targetSyntheticCount {
            let probe = cleanLocalProbes[i % cleanLocalProbes.count]
            let orient: FrameOrientation = probe.aspectRatio > 1.06 ? .landscape : (probe.aspectRatio < 0.94 ? .portrait : .square)
            let scene: SceneCategory = probe.isNightLike ? .nightScene : (probe.isPortraitLike ? .portrait : .daylight)
            let mood: ToneKeyMood = probe.isNightLike ? .lowKey : (probe.averageLuminance > 0.66 ? .highKey : .balanced)
            syntheticFrames.append(
                SemanticFrame(
                    assetToken: "asset://preview_cluster/frame_\(i)",
                    aspectRatio: probe.aspectRatio,
                    orientation: orient,
                    aestheticsScore: min(0.95, max(0.55, probe.sharpnessScore)),
                    sharpnessScore: probe.sharpnessScore,
                    sceneCategory: scene,
                    semanticTags: [scene.rawValue],
                    dominantPalette: probe.dominantPaletteHexes.isEmpty ? paletteHexes : probe.dominantPaletteHexes,
                    saliencyBox: SaliencyBox(x: 0.15, y: 0.15, width: 0.70, height: 0.70),
                    clusterId: "c1",
                    isCulled: false,
                    cullReason: nil,
                    relativeStopLabel: "Stop \(i + 1)",
                    capturedTimeBucket: "12:00-13:00",
                    locked: i == 0,
                    toneProfile: ToneProfile(
                        highlightRatio: probe.averageLuminance > 0.65 ? 0.55 : 0.20,
                        midtoneRatio: 0.45,
                        shadowRatio: probe.isNightLike ? 0.60 : 0.20,
                        keyMood: mood
                    ),
                    subjectCoverage: 0.45,
                    containsPortrait: probe.isPortraitLike
                )
            )
        }

        let dna = CollectionAtmosphereEngine.analyze(
            frames: syntheticFrames,
            localMetadata: [:],
            paletteHexes: paletteHexes,
            isBuiltInDemo: false
        )

        let avgClusterLuminance: Double? = {
            guard !localProbes.isEmpty else { return nil }
            let sum = localProbes.reduce(0.0) { $0 + $1.averageLuminance }
            return sum / Double(localProbes.count)
        }()
        let title = honestDateTitle(
            earliest: cluster.earliestDate,
            latest: cluster.latestDate,
            now: now,
            calendar: calendar,
            averageLuminance: avgClusterLuminance
        )
        let curatedIds = selectCuratedImportIdentifiers(
            from: cluster.assets,
            coverId: bestCover.localIdentifier,
            cap: defaultCuratedImportCap
        )
        let timeRange = formatTimeRange(earliest: cluster.earliestDate, latest: cluster.latestDate, calendar: calendar)
        let subtitle: String = {
            if cluster.assets.count > curatedIds.count {
                return fzL("rec.meta.candidates", cluster.assets.count, curatedIds.count, timeRange)
            }
            return fzL("rec.meta.simple", cluster.assets.count, timeRange)
        }()
        let badgeLabel = fzL("rec.meta.badge", dna.archetype.displayName, curatedIds.count)

        var previewIds = [bestCover.localIdentifier]
        for p in rankedCovers.dropFirst() where previewIds.count < 6 {
            previewIds.append(p.localIdentifier)
        }

        return RecommendedAlbumCard(
            id: cluster.clusterId,
            title: title,
            subtitle: subtitle,
            badgeLabel: badgeLabel,
            coverLocalIdentifier: bestCover.localIdentifier,
            previewLocalIdentifiers: previewIds,
            assetLocalIdentifiers: curatedIds,
            totalClusterPhotoCount: cluster.assets.count,
            favoriteCount: cluster.favoriteCount,
            earliestCreationDate: cluster.earliestDate,
            latestCreationDate: cluster.latestDate,
            previewDNA: dna,
            localAvailableSampleCount: localProbes.count,
            sampleCount: probes.count
        )
    }

    /// Generates an honest time/date-based cluster title (never fabricates unverified place names,
    /// and guards bright daytime photos from being mislabeled as "夜色" when EXIF/clock timestamps drift).
    public static func honestDateTitle(
        earliest: Date,
        latest: Date,
        now: Date = Date(),
        calendar: Calendar = .current,
        averageLuminance: Double? = nil
    ) -> String {
        let hour = calendar.component(.hour, from: earliest)
        let isVisuallyBrightDaytime = (averageLuminance ?? 0.0) >= 0.50
        let period: String = {
            switch hour {
            case 5..<11: return fzL("time.dawn")
            case 11..<14: return fzL("time.noon")
            case 14..<17: return fzL("time.afternoon")
            case 17..<20: return fzL("time.dusk")
            default: return isVisuallyBrightDaytime ? fzL("time.notes") : fzL("deck.domain.night.short")
            }
        }()

        if calendar.isDate(latest, inSameDayAs: now) {
            return fzL("time.today_period", period)
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(latest, inSameDayAs: yesterday)
        {
            return fzL("time.yesterday_period", period)
        }
        let daysAgo = calendar.dateComponents([.day], from: calendar.startOfDay(for: latest), to: calendar.startOfDay(for: now)).day ?? 99
        if daysAgo >= 2 && daysAgo <= 6 {
            let weekday = calendar.component(.weekday, from: latest)
            let dayName = FolioL10n.weekday(weekday) ?? fzL("time.recent")
            return FolioL10n.isEnglish ? "\(dayName) · \(period)" : "\(dayName)\(period)"
        }
        let m = calendar.component(.month, from: latest)
        let d = calendar.component(.day, from: latest)
        return fzL("time.date_period", FolioL10n.monthDay(month: m, day: d), period)
    }

    private static func formatTimeRange(earliest: Date, latest: Date, calendar: Calendar) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = "HH:mm"
        let s = f.string(from: earliest)
        let e = f.string(from: latest)
        return s == e ? s : "\(s)–\(e)"
    }
}

// MARK: - Lightweight CoreGraphics Thumbnail Anti-Spam & Mood Analyzer (Zero Network, macOS & iOS)

public enum ThumbnailAntiSpamAnalyzer {
    public static func analyze(
        cgImage: CGImage,
        localIdentifier: String,
        isDepthEffect: Bool = false
    ) -> PhotoThumbnailProbe {
        let sampleW = min(96, max(16, cgImage.width))
        let sampleH = min(96, max(16, cgImage.height))
        var rgba = [UInt8](repeating: 0, count: sampleW * sampleH * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: &rgba,
            width: sampleW,
            height: sampleH,
            bitsPerComponent: 8,
            bytesPerRow: sampleW * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return PhotoThumbnailProbe(
                localIdentifier: localIdentifier,
                isLocallyAvailable: true,
                isDocumentOrUtility: false,
                sharpnessScore: 0.60,
                dominantPaletteHexes: ["#C8A986", "#546D82"],
                averageLuminance: 0.50,
                isNightLike: false,
                isPortraitLike: isDepthEffect,
                aspectRatio: Double(cgImage.width) / Double(max(1, cgImage.height))
            )
        }

        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))

        let pixelCount = sampleW * sampleH
        var lumSum: Double = 0
        var whitePaperPixels = 0
        var darkPixels = 0
        var lowSatPixels = 0
        var gray = [Double](repeating: 0, count: pixelCount)
        var hueBuckets: [(r: Double, g: Double, b: Double, count: Int)] = Array(
            repeating: (0, 0, 0, 0),
            count: 12
        )

        for i in 0..<pixelCount {
            let offset = i * 4
            let r = Double(rgba[offset]) / 255.0
            let g = Double(rgba[offset + 1]) / 255.0
            let b = Double(rgba[offset + 2]) / 255.0
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            gray[i] = lum
            lumSum += lum

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let sat = maxC > 0.001 ? (maxC - minC) / maxC : 0.0

            if lum > 0.86 && sat < 0.10 {
                whitePaperPixels += 1
            }
            if lum < 0.20 {
                darkPixels += 1
            }
            if sat < 0.12 {
                lowSatPixels += 1
            }

            if sat > 0.14 && lum > 0.12 && lum < 0.90 {
                let h = hueFromRGB(r: r, g: g, b: b, maxC: maxC, minC: minC)
                let bucket = min(11, max(0, Int((h / 360.0) * 12.0)))
                hueBuckets[bucket].r += r
                hueBuckets[bucket].g += g
                hueBuckets[bucket].b += b
                hueBuckets[bucket].count += 1
            }
        }

        // Compute Laplacian sharpness & high-contrast ink-on-white edge ratio
        var lapSum: Double = 0
        var lapSqSum: Double = 0
        var edgePixels = 0
        var innerCount = 0

        for y in 1..<(sampleH - 1) {
            let row = y * sampleW
            for x in 1..<(sampleW - 1) {
                let c = gray[row + x]
                let lap = -4.0 * c
                    + gray[row + x - 1]
                    + gray[row + x + 1]
                    + gray[row - sampleW + x]
                    + gray[row + sampleW + x]
                lapSum += lap
                lapSqSum += lap * lap
                if abs(lap) > 0.22 {
                    edgePixels += 1
                }
                innerCount += 1
            }
        }

        let avgLum = lumSum / Double(max(1, pixelCount))
        let whiteRatio = Double(whitePaperPixels) / Double(max(1, pixelCount))
        let darkRatio = Double(darkPixels) / Double(max(1, pixelCount))
        let lowSatRatio = Double(lowSatPixels) / Double(max(1, pixelCount))
        let edgeRatio = Double(edgePixels) / Double(max(1, innerCount))

        let lapMean = lapSum / Double(max(1, innerCount))
        let lapVar = max(0, (lapSqSum / Double(max(1, innerCount))) - lapMean * lapMean)
        let sharpness = min(0.99, max(0.08, 1.0 - exp(-lapVar * 160.0)))

        // Document / PPT / receipt / QR heuristic:
        // High white paper background (>62%) with low overall saturation (>78%) or crisp high-contrast ink lines
        let isDoc = (whiteRatio > 0.62 && lowSatRatio > 0.72)
            || (whiteRatio > 0.52 && lowSatRatio > 0.78 && edgeRatio > 0.04)

        let isNight = (avgLum < 0.34 && darkRatio > 0.34)
            || (avgLum < 0.39 && darkRatio > 0.44)

        let topColors = hueBuckets
            .filter { $0.count > 0 }
            .sorted { $0.count > $1.count }
            .prefix(3)
            .map { bucket -> String in
                let d = Double(bucket.count)
                let r = min(255, max(0, Int((bucket.r / d) * 255.0)))
                let g = min(255, max(0, Int((bucket.g / d) * 255.0)))
                let b = min(255, max(0, Int((bucket.b / d) * 255.0)))
                return String(format: "#%02X%02X%02X", r, g, b)
            }

        let palette: [String] = topColors.isEmpty
            ? (isNight ? ["#1B263B", "#E0A458", "#2B3A55"] : ["#C8C2B8", "#8C7D6B", "#5C6B73"])
            : topColors

        let aspect = Double(cgImage.width) / Double(max(1, cgImage.height))
        let portraitLike = isDepthEffect || (aspect < 0.85 && !isNight && !isDoc)

        return PhotoThumbnailProbe(
            localIdentifier: localIdentifier,
            isLocallyAvailable: true,
            isDocumentOrUtility: isDoc,
            sharpnessScore: sharpness,
            dominantPaletteHexes: palette,
            averageLuminance: avgLum,
            isNightLike: isNight,
            isPortraitLike: portraitLike,
            aspectRatio: aspect
        )
    }

    private static func hueFromRGB(r: Double, g: Double, b: Double, maxC: Double, minC: Double) -> Double {
        let delta = maxC - minC
        guard delta > 0.0001 else { return 0 }
        var hue: Double
        if maxC == r {
            hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
        } else if maxC == g {
            hue = ((b - r) / delta) + 2.0
        } else {
            hue = ((r - g) / delta) + 4.0
        }
        hue *= 60.0
        if hue < 0 { hue += 360.0 }
        return hue
    }
}

// MARK: - Three-Tier Permission State Machine & Recommendation Controller

@MainActor
public final class PhotoLibraryRecommendationController: ObservableObject {
    @Published public private(set) var accessStatus: PhotoRecommendationAccessStatus
    @Published public private(set) var isFeatureEnabled: Bool
    @Published public private(set) var cards: [RecommendedAlbumCard] = []
    @Published public private(set) var isScanning: Bool = false
    @Published public private(set) var isMaskedInBackground: Bool = false
    @Published public private(set) var emptyStateMessage: String?
    @Published public private(set) var activeImportProgress: RecommendationImportProgress?

    /// In-memory-only thumbnail cache for recommended cards. Cleared immediately on revoke, disable, or backgrounding.
    private var thumbnailCache: [String: CGImage] = [:]

    private let provider: PhotoLibraryRecommendationProvider
    private let selfExportLedger: SelfExportLedger
    private let prefStore: RecommendationLocalPreferenceStore

    private var scanGeneration: UInt64 = 0
    private var permissionGeneration: UInt64 = 0
    private var importGeneration: UInt64 = 0

    private var activeScanTask: Task<Void, Never>?
    private var activeScanTaskToken: UUID?
    private var pendingForegroundRefreshTask: Task<Void, Never>?
    private var pendingForegroundRefreshToken: UUID?
    private var activeImportTask: Task<Void, Never>?
    private var cloudChoiceContinuation: CheckedContinuation<CloudImportDecision, Never>?
    private var isObservingChanges: Bool = false
    private var hasValidatedCurrentForegroundSession: Bool = false
    private var activeScanStartStatus: PhotoRecommendationAccessStatus?
    private let foregroundRefreshDebounceNanoseconds: UInt64

    public enum CloudImportDecision: Sendable {
        case downloadFromCloud
        case localOnly
        case cancel
    }

    public init(
        provider: PhotoLibraryRecommendationProvider? = nil,
        selfExportLedger: SelfExportLedger = .shared,
        prefStore: RecommendationLocalPreferenceStore = .shared,
        foregroundRefreshDebounceNanoseconds: UInt64 = 150_000_000
    ) {
        let resolvedProvider: PhotoLibraryRecommendationProvider
        if let provider {
            resolvedProvider = provider
        } else {
            #if canImport(Photos)
            resolvedProvider = SystemPhotoLibraryRecommendationProvider()
            #else
            resolvedProvider = UnsupportedPhotoLibraryRecommendationProvider()
            #endif
        }
        self.provider = resolvedProvider
        self.selfExportLedger = selfExportLedger
        self.prefStore = prefStore
        self.foregroundRefreshDebounceNanoseconds = foregroundRefreshDebounceNanoseconds

        // Read current status passively WITHOUT EVER prompting on cold start!
        let initialStatus = resolvedProvider.currentAuthorizationStatus()
        self.accessStatus = initialStatus
        self.isFeatureEnabled = initialStatus.canReadLibrary && prefStore.isFeatureEnabled
    }

    /// Exposes cached in-memory thumbnail count for automated privacy/revocation regression tests.
    public var cachedThumbnailCount: Int {
        thumbnailCache.count
    }

    public func cachedThumbnail(for localIdentifier: String) -> CGImage? {
        guard !isMaskedInBackground, isFeatureEnabled, accessStatus.canReadLibrary else {
            return nil
        }
        return thumbnailCache[localIdentifier]
    }

    private var hasMissingCoverThumbnail: Bool {
        cards.contains { thumbnailCache[$0.coverLocalIdentifier] == nil }
    }

    /// Awaits any coalesced foreground refresh and active scan task until idle (used by deterministic tests).
    internal func waitForForegroundRefreshIdle() async {
        while pendingForegroundRefreshTask != nil || activeScanTask != nil {
            if let pending = pendingForegroundRefreshTask {
                await pending.value
            }
            if let scan = activeScanTask {
                await scan.value
            }
        }
    }

    // MARK: - Lifecycle & Foreground/Background Privacy Masking

    /// Called on app appear / return to active foreground. NEVER prompts for authorization.
    public func handleForegroundActive() {
        let wasMasked = isMaskedInBackground
        isMaskedInBackground = false
        let previousStatus = accessStatus
        let freshStatus = provider.currentAuthorizationStatus()
        let statusChanged = (freshStatus != previousStatus)
        accessStatus = freshStatus

        if !freshStatus.canReadLibrary {
            // Permission revoked or denied externally: immediately purge all cached recommendations & thumbnails
            if previousStatus.canReadLibrary || !cards.isEmpty || !thumbnailCache.isEmpty || statusChanged {
                permissionGeneration &+= 1
                purgeInMemoryRecommendations(disablePreference: false)
            }
            hasValidatedCurrentForegroundSession = false
            stopObservingLibraryIfNeeded()
            return
        }

        if statusChanged {
            // Authorization tier changed (e.g. .authorized -> .limited downgrade):
            // invalidate any previously scanned cards before re-validating visible assets.
            permissionGeneration &+= 1
            invalidateRecommendationsForRevalidation()
        } else if wasMasked {
            // Returning from background/inactive: never show pre-background stale cards or blank covers.
            hasValidatedCurrentForegroundSession = false
            if !cards.isEmpty || hasMissingCoverThumbnail {
                cards = []
                thumbnailCache.removeAll()
                emptyStateMessage = nil
            }
        }

        guard isFeatureEnabled else { return }
        startObservingLibraryIfNeeded()

        let needsRefresh = !hasValidatedCurrentForegroundSession || hasMissingCoverThumbnail
        guard needsRefresh else { return }

        // If a scan for the current authorization status is already in flight and no fresh invalidation happened,
        // let it finish instead of cancelling and rescanning redundantly.
        if isScanning && activeScanStartStatus == freshStatus && !statusChanged && !wasMasked {
            return
        }
        scheduleCoalescedForegroundRefresh()
    }

    /// Masks private recommendation cards & invalidates stale recommendations + volatile thumbnails when leaving foreground.
    public func handleSceneBackgrounded() {
        isMaskedInBackground = true
        hasValidatedCurrentForegroundSession = false
        // Cancel any in-flight scan or coalesced foreground refresh so background CPU/memory stays 0
        scanGeneration &+= 1
        pendingForegroundRefreshTask?.cancel()
        pendingForegroundRefreshTask = nil
        pendingForegroundRefreshToken = nil
        activeScanTask?.cancel()
        activeScanTask = nil
        activeScanTaskToken = nil
        activeScanStartStatus = nil
        isScanning = false
        cards = []
        thumbnailCache.removeAll()
        emptyStateMessage = nil
    }

    private func invalidateRecommendationsForRevalidation() {
        hasValidatedCurrentForegroundSession = false
        scanGeneration &+= 1
        pendingForegroundRefreshTask?.cancel()
        pendingForegroundRefreshTask = nil
        pendingForegroundRefreshToken = nil
        activeScanTask?.cancel()
        activeScanTask = nil
        activeScanTaskToken = nil
        activeScanStartStatus = nil
        isScanning = false
        cards = []
        thumbnailCache.removeAll()
        emptyStateMessage = nil
    }

    private func scheduleCoalescedForegroundRefresh() {
        pendingForegroundRefreshTask?.cancel()
        let debounceNanos = foregroundRefreshDebounceNanoseconds
        let myPermGen = permissionGeneration
        let token = UUID()
        pendingForegroundRefreshToken = token
        pendingForegroundRefreshTask = Task { [weak self] in
            if debounceNanos > 0 {
                try? await Task.sleep(nanoseconds: debounceNanos)
            }
            guard let self else { return }
            if self.pendingForegroundRefreshToken == token {
                self.pendingForegroundRefreshTask = nil
                self.pendingForegroundRefreshToken = nil
            }
            guard !Task.isCancelled,
                  !self.isMaskedInBackground,
                  self.isFeatureEnabled,
                  myPermGen == self.permissionGeneration
            else {
                return
            }
            self.refreshRecommendations()
        }
    }

    // MARK: - Explicit User-Initiated Authorization (Never Called on Cold Launch)

    /// Triggered ONLY after the user explicitly taps "让我从最近照片里帮你挑一组" and confirms the transparent explainer.
    @discardableResult
    public func requestAuthorizationAndEnable() async -> PhotoRecommendationAccessStatus {
        let status = await provider.requestReadWriteAuthorization()
        permissionGeneration &+= 1
        accessStatus = status

        if status.canReadLibrary {
            isFeatureEnabled = true
            prefStore.setFeatureEnabled(true)
            startObservingLibraryIfNeeded()
            await performRecommendationScan()
        } else {
            isFeatureEnabled = false
            prefStore.setFeatureEnabled(false)
            purgeInMemoryRecommendations(disablePreference: false)
            stopObservingLibraryIfNeeded()
        }
        return status
    }

    /// Re-enables local recommendations when authorization is already granted (.authorized / .limited).
    public func enableRecommendationsIfAuthorized(triggerScan: Bool = true) {
        let freshStatus = provider.currentAuthorizationStatus()
        accessStatus = freshStatus
        guard freshStatus.canReadLibrary else { return }
        isFeatureEnabled = true
        prefStore.setFeatureEnabled(true)
        startObservingLibraryIfNeeded()
        if triggerScan {
            refreshRecommendations()
        }
    }

    /// Stops recommendations, unregisters PhotoKit observer, cancels tasks, and wipes all in-memory thumbnails & caches within <100ms.
    /// Does NOT touch any user projects already imported into SurfaceStore!
    public func stopRecommendationsAndClearCache() {
        permissionGeneration &+= 1
        scanGeneration &+= 1
        importGeneration &+= 1
        isFeatureEnabled = false
        prefStore.setFeatureEnabled(false)
        prefStore.clearRecommendationCache(keepImportedProjects: true)
        stopObservingLibraryIfNeeded()
        cancelActiveImport()
        purgeInMemoryRecommendations(disablePreference: false)
    }

    public func presentLimitedLibraryPicker() {
        guard accessStatus == .limited else { return }
        provider.presentLimitedLibraryPicker()
    }

    public func dismissRecommendationCard(_ card: RecommendedAlbumCard) {
        prefStore.dismissCluster(id: card.id)
        cards.removeAll { $0.id == card.id }
        for id in card.previewLocalIdentifiers {
            thumbnailCache.removeValue(forKey: id)
        }
        if cards.isEmpty {
            emptyStateMessage = fzL("rec.strip.empty_group")
        }
    }

    public func clearProjectMapping(projectId: String) {
        prefStore.removeProjectMapping(projectId: projectId)
    }

    // MARK: - Stage 1 + Stage 2 Foreground Scan (Bounded 300 -> Max 900, Concurrency 2, Zero Network)

    public func refreshRecommendations() {
        pendingForegroundRefreshTask?.cancel()
        pendingForegroundRefreshTask = nil
        pendingForegroundRefreshToken = nil
        activeScanTask?.cancel()
        let token = UUID()
        activeScanTaskToken = token
        activeScanTask = Task { [weak self] in
            await self?.performRecommendationScan()
            guard let self, self.activeScanTaskToken == token else { return }
            self.activeScanTask = nil
            self.activeScanTaskToken = nil
        }
    }

    public func performRecommendationScan() async {
        pendingForegroundRefreshTask?.cancel()
        pendingForegroundRefreshTask = nil
        pendingForegroundRefreshToken = nil

        let freshStatus = provider.currentAuthorizationStatus()
        accessStatus = freshStatus

        guard freshStatus.canReadLibrary, isFeatureEnabled, !isMaskedInBackground else {
            if !freshStatus.canReadLibrary || !isFeatureEnabled {
                purgeInMemoryRecommendations(disablePreference: false)
            }
            return
        }

        scanGeneration &+= 1
        let myScanGen = scanGeneration
        let myPermGen = permissionGeneration
        let startStatus = freshStatus
        activeScanStartStatus = startStatus
        isScanning = true
        emptyStateMessage = nil

        defer {
            if myScanGen == scanGeneration {
                isScanning = false
                activeScanStartStatus = nil
            }
        }

        let exportedIds = selfExportLedger.allExportedIdentifiers()
        let dismissedIds = prefStore.dismissedClusterIds()
        let now = Date()

        // Bounded pagination: start with 300 recent metadata entries; expand by +300 up to 900 ONLY if no qualified cluster found
        var currentLimit = PhotoRecommendationClusterer.initialFetchLimit
        var stage1Clusters: [Stage1ClusterCandidate] = []
        var totalFetchedRawCount = 0

        while currentLimit <= PhotoRecommendationClusterer.maxExpandedFetchLimit {
            guard !Task.isCancelled, myScanGen == scanGeneration, myPermGen == permissionGeneration else {
                if myScanGen == scanGeneration { isScanning = false }
                return
            }
            let raw = await provider.fetchRecentPhotoCandidates(
                limit: currentLimit,
                lookbackDays: PhotoRecommendationClusterer.defaultLookbackDays
            )
            guard !Task.isCancelled, myScanGen == scanGeneration, myPermGen == permissionGeneration else {
                if myScanGen == scanGeneration { isScanning = false }
                return
            }

            totalFetchedRawCount = raw.count
            stage1Clusters = PhotoRecommendationClusterer.stage1BuildCandidateClusters(
                from: raw,
                selfExportedIds: exportedIds,
                dismissedClusterIds: dismissedIds,
                now: now
            )

            // Stop paging immediately once we have candidates OR library returned fewer items than requested limit
            if !stage1Clusters.isEmpty || raw.count < currentLimit {
                break
            }
            currentLimit += PhotoRecommendationClusterer.fetchPageStep
        }

        guard !Task.isCancelled, myScanGen == scanGeneration, myPermGen == permissionGeneration else {
            if myScanGen == scanGeneration { isScanning = false }
            return
        }

        // Stage 2: Verify Top candidate clusters (up to 6 evaluated until 3 pass anti-spam) with 256-360px local thumbnails, concurrency = 2
        var verifiedCards: [RecommendedAlbumCard] = []
        var newThumbCache: [String: CGImage] = [:]

        for candidateCluster in stage1Clusters.prefix(6) {
            guard !Task.isCancelled, myScanGen == scanGeneration, myPermGen == permissionGeneration else {
                if myScanGen == scanGeneration { isScanning = false }
                return
            }
            if verifiedCards.count >= PhotoRecommendationClusterer.maxRecommendedCards {
                break
            }

            let sampleAssets = PhotoRecommendationClusterer.selectProbeSample(from: candidateCluster)
            let results = await fetchProbesConcurrently(assets: sampleAssets, maxConcurrency: 2, targetPixelSize: 320)

            guard !Task.isCancelled, myScanGen == scanGeneration, myPermGen == permissionGeneration else {
                if myScanGen == scanGeneration { isScanning = false }
                return
            }

            let probes = results.map(\.probe)
            if let card = PhotoRecommendationClusterer.stage2VerifyAndBuildCard(
                cluster: candidateCluster,
                probes: probes,
                now: now
            ) {
                verifiedCards.append(card)
                for res in results {
                    if let img = res.thumbnailImage {
                        newThumbCache[res.probe.localIdentifier] = img
                    }
                }
            }
        }

        // Final staleness & permission check before mutating published state
        let postStatus = provider.currentAuthorizationStatus()
        guard !Task.isCancelled,
              myScanGen == scanGeneration,
              myPermGen == permissionGeneration,
              isFeatureEnabled,
              !isMaskedInBackground,
              postStatus.canReadLibrary
        else {
            return
        }

        if postStatus != startStatus {
            // Authorization tier changed mid-scan (e.g. .authorized -> .limited downgrade):
            // discard results scanned under the previous tier and re-validate cleanly.
            accessStatus = postStatus
            permissionGeneration &+= 1
            invalidateRecommendationsForRevalidation()
            scheduleCoalescedForegroundRefresh()
            return
        }

        accessStatus = postStatus
        cards = verifiedCards
        thumbnailCache = newThumbCache
        hasValidatedCurrentForegroundSession = true
        isScanning = false
        activeScanStartStatus = nil

        if verifiedCards.isEmpty {
            if postStatus == .limited && totalFetchedRawCount == 0 {
                emptyStateMessage = fzL("rec.strip.empty_limited")
            } else {
                emptyStateMessage = fzL("rec.strip.empty_group")
            }
        } else {
            emptyStateMessage = nil
        }
    }

    private func fetchProbesConcurrently(
        assets: [PhotoCandidateAsset],
        maxConcurrency: Int,
        targetPixelSize: Int
    ) async -> [PhotoThumbnailFetchResult] {
        guard !assets.isEmpty else { return [] }
        let providerRef = provider
        var results: [PhotoThumbnailFetchResult] = []
        results.reserveCapacity(assets.count)

        await withTaskGroup(of: PhotoThumbnailFetchResult.self) { group in
            var nextIndex = 0
            let initialBatch = min(maxConcurrency, assets.count)
            for _ in 0..<initialBatch {
                let asset = assets[nextIndex]
                nextIndex += 1
                group.addTask {
                    await providerRef.fetchLocalThumbnailProbe(for: asset, targetPixelSize: targetPixelSize)
                }
            }

            while let result = await group.next() {
                results.append(result)
                if nextIndex < assets.count && !Task.isCancelled {
                    let asset = assets[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        await providerRef.fetchLocalThumbnailProbe(for: asset, targetPixelSize: targetPixelSize)
                    }
                }
            }
        }
        return results
    }

    // MARK: - Stage 3 On-Demand Streaming Import into Independent SurfaceStore Project (Full Rollback on Cancel/Revoke/Fail)

    public func resolveCloudImportChoice(_ decision: CloudImportDecision) {
        let cont = cloudChoiceContinuation
        cloudChoiceContinuation = nil
        cont?.resume(returning: decision)
    }

    public func cancelActiveImport() {
        importGeneration &+= 1
        activeImportTask?.cancel()
        activeImportTask = nil
        resolveCloudImportChoice(.cancel)
        activeImportProgress = nil
    }

    /// Click a recommended album card -> either reopen its existing imported project OR stream originals into a new project.
    public func openOrImportRecommendation(
        _ card: RecommendedAlbumCard,
        into store: SurfaceStore
    ) async -> Bool {
        // Re-check if already imported and still present in user's projects
        if let existingId = prefStore.existingProjectId(forClusterId: card.id),
           store.projectSummaries.contains(where: { $0.projectId == existingId })
        {
            if store.switchToProject(projectId: existingId) {
                store.setStatusBanner(fzL("rec.open_done"))
                return true
            }
        }

        let currentStatus = provider.currentAuthorizationStatus()
        accessStatus = currentStatus
        guard currentStatus.canReadLibrary, isFeatureEnabled else {
            purgeInMemoryRecommendations(disablePreference: false)
            return false
        }

        importGeneration &+= 1
        let myImportGen = importGeneration
        let myPermGen = permissionGeneration
        let targetIds = Array(card.assetLocalIdentifiers.prefix(PhotoRecommendationClusterer.maxImportSelectionCount))
        guard !targetIds.isEmpty else { return false }

        let probeStagingDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroImportStaging", isDirectory: true)
            .appendingPathComponent("rec-probe-\(UUID().uuidString)", isDirectory: true)
        var stagedFilesByAssetId: [String: (url: URL, fileExtension: String)] = [:]
        var handedOffStagedURLs: Set<URL> = []

        let cleanupUnclaimedStagingFiles: () -> Void = {
            for (_, staged) in stagedFilesByAssetId where !handedOffStagedURLs.contains(staged.url) {
                try? FileManager.default.removeItem(at: staged.url)
            }
            if handedOffStagedURLs.isEmpty {
                try? FileManager.default.removeItem(at: probeStagingDir)
            }
        }

        let handleRevokedDuringImport: (PhotoRecommendationAccessStatus) -> Void = { revokedStatus in
            self.accessStatus = revokedStatus
            self.permissionGeneration &+= 1
            self.purgeInMemoryRecommendations(disablePreference: false)
            self.stopObservingLibraryIfNeeded()
        }

        activeImportProgress = RecommendationImportProgress(
            cardId: card.id,
            cardTitle: card.title,
            currentIndex: 0,
            totalCount: targetIds.count,
            message: fzL("rec.icloud.checking")
        )

        defer {
            cleanupUnclaimedStagingFiles()
            if myImportGen == importGeneration {
                activeImportProgress = nil
            }
        }

        // Phase 3A: Public-API local-only availability pass (0 network, 0 retained raw image bytes in RAM)
        // to separate local originals vs iCloud-only assets while optionally staging already-read local bytes to disk.
        var localReadyIds: [String] = []
        var cloudOnlyIds: [String] = []
        var unavailableCount = 0

        for (idx, assetId) in targetIds.enumerated() {
            let liveStatus = provider.currentAuthorizationStatus()
            if !liveStatus.canReadLibrary {
                handleRevokedDuringImport(liveStatus)
                return false
            }
            guard !Task.isCancelled,
                  myImportGen == importGeneration,
                  myPermGen == permissionGeneration
            else {
                return false
            }

            activeImportProgress = RecommendationImportProgress(
                cardId: card.id,
                cardTitle: card.title,
                currentIndex: idx + 1,
                totalCount: targetIds.count,
                message: fzL("rec.icloud.checking_progress", idx + 1, targetIds.count),
                localReadyCount: localReadyIds.count,
                pendingCloudCount: cloudOnlyIds.count
            )

            let probeOutcome = await provider.probeOriginalForImport(
                localIdentifier: assetId,
                stagingDirectory: probeStagingDir
            )
            let postProbeStatus = provider.currentAuthorizationStatus()
            if !postProbeStatus.canReadLibrary {
                if let stagedURL = probeOutcome.stagedFileURL {
                    try? FileManager.default.removeItem(at: stagedURL)
                }
                handleRevokedDuringImport(postProbeStatus)
                return false
            }
            switch probeOutcome.availability {
            case .cancelled:
                if let stagedURL = probeOutcome.stagedFileURL {
                    try? FileManager.default.removeItem(at: stagedURL)
                }
                return false
            case .localReady:
                localReadyIds.append(assetId)
                if let stagedURL = probeOutcome.stagedFileURL {
                    stagedFilesByAssetId[assetId] = (stagedURL, probeOutcome.fileExtension)
                }
            case .cloudOnly:
                cloudOnlyIds.append(assetId)
            case .unavailable:
                unavailableCount += 1
            }
        }

        let preChoiceStatus = provider.currentAuthorizationStatus()
        if !preChoiceStatus.canReadLibrary {
            handleRevokedDuringImport(preChoiceStatus)
            return false
        }
        guard !Task.isCancelled,
              myImportGen == importGeneration,
              myPermGen == permissionGeneration
        else {
            return false
        }

        // Phase 3B: If some originals are only in iCloud, ask the user explicitly before touching network
        var allowCloudDownload = false
        if !cloudOnlyIds.isEmpty {
            activeImportProgress = RecommendationImportProgress(
                cardId: card.id,
                cardTitle: card.title,
                currentIndex: localReadyIds.count,
                totalCount: targetIds.count,
                message: localReadyIds.isEmpty
                    ? fzL("rec.icloud.all_cloud", cloudOnlyIds.count)
                    : fzL("rec.icloud.partial_cloud", localReadyIds.count, cloudOnlyIds.count),
                localReadyCount: localReadyIds.count,
                pendingCloudCount: cloudOnlyIds.count,
                isAwaitingCloudChoice: true
            )

            let decision: CloudImportDecision = await withTaskCancellationHandler {
                await withCheckedContinuation { cont in
                    if Task.isCancelled || myImportGen != self.importGeneration || myPermGen != self.permissionGeneration {
                        cont.resume(returning: .cancel)
                        return
                    }
                    self.cloudChoiceContinuation = cont
                }
            } onCancel: {
                Task { @MainActor [weak self] in
                    self?.resolveCloudImportChoice(.cancel)
                }
            }

            let postChoiceStatus = provider.currentAuthorizationStatus()
            if !postChoiceStatus.canReadLibrary {
                handleRevokedDuringImport(postChoiceStatus)
                return false
            }
            guard !Task.isCancelled,
                  myImportGen == importGeneration,
                  myPermGen == permissionGeneration
            else {
                return false
            }

            switch decision {
            case .cancel:
                return false
            case .localOnly:
                allowCloudDownload = false
            case .downloadFromCloud:
                allowCloudDownload = true
            }
        }

        let preStreamStatus = provider.currentAuthorizationStatus()
        if !preStreamStatus.canReadLibrary {
            handleRevokedDuringImport(preStreamStatus)
            return false
        }
        guard !Task.isCancelled,
              myImportGen == importGeneration,
              myPermGen == permissionGeneration
        else {
            return false
        }

        // Preserve original card photo order while tagging each item with whether network fetch is allowed
        let localReadySet = Set(localReadyIds)
        let cloudOnlySet = Set(cloudOnlyIds)
        var scheduledTargets: [(localIdentifier: String, allowNetwork: Bool)] = []
        scheduledTargets.reserveCapacity(localReadyIds.count + (allowCloudDownload ? cloudOnlyIds.count : 0))
        for assetId in targetIds {
            if localReadySet.contains(assetId) {
                scheduledTargets.append((assetId, false))
            } else if allowCloudDownload && cloudOnlySet.contains(assetId) {
                scheduledTargets.append((assetId, true))
            }
        }

        guard !scheduledTargets.isEmpty else {
            store.setStatusBanner(fzL("rec.open_failed"))
            return false
        }

        // Dismiss modal progress overlay so SurfaceStore's streaming first-frame developing stage is visible immediately.
        if myImportGen == importGeneration {
            activeImportProgress = nil
        }

        // Phase 3C: True bounded-concurrency streaming import (<= 2 concurrent originals in flight).
        // Local originals already staged during Phase 3A are reused directly via `.file(..., removeAfterUse: true)`
        // without re-reading from PhotoKit or hoarding raw buffers in RAM.
        let providerRef = self.provider
        let streamingSources: [StreamingImportItemSource] = scheduledTargets.enumerated().map { idx, target in
            let cachedThumb = self.cachedThumbnail(for: target.localIdentifier)
            let fastPreview: (@Sendable () async -> CGImage?)? = cachedThumb.map { thumb in
                { @Sendable in thumb }
            }
            if let staged = stagedFilesByAssetId[target.localIdentifier] {
                handedOffStagedURLs.insert(staged.url)
                let stagedURL = staged.url
                return StreamingImportItemSource(
                    originalIndex: idx,
                    fileExtension: staged.fileExtension,
                    loadItem: {
                        guard !Task.isCancelled,
                              providerRef.currentAuthorizationStatus().canReadLibrary
                        else {
                            try? FileManager.default.removeItem(at: stagedURL)
                            return .failed
                        }
                        return .file(stagedURL, removeAfterUse: true)
                    },
                    loadFastLocalPreview: fastPreview
                )
            }
            return StreamingImportItemSource(
                originalIndex: idx,
                fileExtension: "jpg",
                loadItem: {
                    guard !Task.isCancelled,
                          providerRef.currentAuthorizationStatus().canReadLibrary
                    else {
                        return .failed
                    }
                    let res = await providerRef.fetchOriginalImageData(
                        localIdentifier: target.localIdentifier,
                        allowNetwork: target.allowNetwork
                    )
                    if res.cancelled {
                        return .failed
                    }
                    if let data = res.imageData, !data.isEmpty {
                        return .data(data)
                    }
                    if res.isInCloudOnly {
                        return .cloudUnavailable
                    }
                    return .failed
                },
                loadFastLocalPreview: fastPreview
            )
        }

        let importTask = store.startStreamingImport(
            sources: streamingSources,
            createNewProject: true,
            externalFailedCount: unavailableCount
        )
        let expectedImportEpoch = store.currentImportEpoch
        let expectedTargetTripId = store.streamingImportPreview?.targetTripId
        activeImportTask = importTask
        await withTaskCancellationHandler {
            await importTask.value
        } onCancel: {
            Task { @MainActor [weak store] in
                guard let store, store.currentImportEpoch == expectedImportEpoch else { return }
                store.cancelOngoingImport()
            }
        }
        if myImportGen == importGeneration {
            activeImportTask = nil
        }
        try? FileManager.default.removeItem(at: probeStagingDir)

        guard !Task.isCancelled,
              myImportGen == importGeneration,
              myPermGen == permissionGeneration,
              store.currentImportEpoch == expectedImportEpoch,
              let targetTripId = expectedTargetTripId,
              !targetTripId.isEmpty,
              !store.isViewingEmptyLanding,
              !store.isReadOnlyDemoSession,
              store.snapshot.tripId == targetTripId
        else {
            return false
        }

        // Write recommended cluster name ONLY to project list title (`snapshot.title`),
        // never hijacking `narrativeAnchor` so the 3 factual artboard title candidates (OCR / color mark / EXIF) remain intact!
        store.setProjectTitle(card.title)
        prefStore.recordImportedProject(clusterId: card.id, projectId: targetTripId)
        if card.totalClusterPhotoCount > targetIds.count {
            store.setStatusBanner(fzL("rec.curated_done", card.totalClusterPhotoCount, store.snapshot.frames.count))
        }
        return true
    }

    // MARK: - Helpers

    private func purgeInMemoryRecommendations(disablePreference: Bool) {
        hasValidatedCurrentForegroundSession = false
        pendingForegroundRefreshTask?.cancel()
        pendingForegroundRefreshTask = nil
        pendingForegroundRefreshToken = nil
        activeScanTask?.cancel()
        activeScanTask = nil
        activeScanTaskToken = nil
        activeScanStartStatus = nil
        isScanning = false
        cards = []
        thumbnailCache.removeAll()
        emptyStateMessage = nil
        if disablePreference {
            isFeatureEnabled = false
            prefStore.setFeatureEnabled(false)
        }
    }

    private func startObservingLibraryIfNeeded() {
        guard !isObservingChanges else { return }
        isObservingChanges = true
        provider.startObservingLibraryChanges { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isFeatureEnabled else { return }
                self.hasValidatedCurrentForegroundSession = false
                guard !self.isMaskedInBackground else { return }
                let freshStatus = self.provider.currentAuthorizationStatus()
                if freshStatus != self.accessStatus || !freshStatus.canReadLibrary {
                    self.handleForegroundActive()
                } else {
                    self.scheduleCoalescedForegroundRefresh()
                }
            }
        }
    }

    private func stopObservingLibraryIfNeeded() {
        guard isObservingChanges else { return }
        isObservingChanges = false
        provider.stopObservingLibraryChanges()
    }
}

// MARK: - Fallback Provider for Platforms Without Photos

public final class UnsupportedPhotoLibraryRecommendationProvider: PhotoLibraryRecommendationProvider, @unchecked Sendable {
    public init() {}
    public func currentAuthorizationStatus() -> PhotoRecommendationAccessStatus { .restricted }
    public func requestReadWriteAuthorization() async -> PhotoRecommendationAccessStatus { .restricted }
    public func fetchRecentPhotoCandidates(limit: Int, lookbackDays: Int) async -> [PhotoCandidateAsset] { [] }
    public func fetchLocalThumbnailProbe(for candidate: PhotoCandidateAsset, targetPixelSize: Int) async -> PhotoThumbnailFetchResult {
        PhotoThumbnailFetchResult(
            probe: PhotoThumbnailProbe(
                localIdentifier: candidate.localIdentifier,
                isLocallyAvailable: false,
                isDocumentOrUtility: false,
                sharpnessScore: 0,
                dominantPaletteHexes: [],
                averageLuminance: 0.5,
                isNightLike: false,
                isPortraitLike: false,
                aspectRatio: candidate.aspectRatio
            ),
            thumbnailImage: nil
        )
    }
    public func fetchOriginalImageData(localIdentifier: String, allowNetwork: Bool) async -> PhotoOriginalFetchResult {
        PhotoOriginalFetchResult(localIdentifier: localIdentifier, imageData: nil)
    }
    public func startObservingLibraryChanges(_ handler: @escaping @Sendable () -> Void) {}
    public func stopObservingLibraryChanges() {}
    public func presentLimitedLibraryPicker() {}
}

// MARK: - Native PhotoKit Provider (iOS / macOS with Photos)

#if canImport(Photos)
public final class SystemPhotoLibraryRecommendationProvider: NSObject, PhotoLibraryRecommendationProvider, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    private let imageManager = PHCachingImageManager()
    private let lock = NSLock()
    private var changeHandler: (@Sendable () -> Void)?
    private var observing = false

    public override init() {
        super.init()
    }

    deinit {
        stopObservingLibraryChanges()
    }

    public func currentAuthorizationStatus() -> PhotoRecommendationAccessStatus {
        Self.mapStatus(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    public func requestReadWriteAuthorization() async -> PhotoRecommendationAccessStatus {
        let raw = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return Self.mapStatus(raw)
    }

    public func fetchRecentPhotoCandidates(limit: Int, lookbackDays: Int) async -> [PhotoCandidateAsset] {
        guard currentAuthorizationStatus().canReadLibrary else { return [] }
        return await Task.detached(priority: .userInitiated) {
            let options = PHFetchOptions()
            options.fetchLimit = max(1, limit)
            options.includeHiddenAssets = false
            options.includeAllBurstAssets = false
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

            let cutoffDate = Date().addingTimeInterval(-Double(max(1, lookbackDays)) * 86_400.0)
            // Exclude screenshots at query level when possible so fetchLimit=300 is not wasted on screenshots
            options.predicate = NSPredicate(
                format: "mediaType == %d AND creationDate >= %@ AND (mediaSubtypes & %d) == 0",
                PHAssetMediaType.image.rawValue,
                cutoffDate as NSDate,
                PHAssetMediaSubtype.photoScreenshot.rawValue
            )

            let result = PHAsset.fetchAssets(with: .image, options: options)
            var candidates: [PhotoCandidateAsset] = []
            candidates.reserveCapacity(result.count)

            result.enumerateObjects { asset, _, _ in
                let coord = asset.location?.coordinate
                candidates.append(
                    PhotoCandidateAsset(
                        localIdentifier: asset.localIdentifier,
                        creationDate: asset.creationDate,
                        pixelWidth: asset.pixelWidth,
                        pixelHeight: asset.pixelHeight,
                        isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                        isHidden: asset.isHidden,
                        burstIdentifier: asset.burstIdentifier,
                        representsBurst: asset.representsBurst,
                        isFavorite: asset.isFavorite,
                        isDepthEffect: asset.mediaSubtypes.contains(.photoDepthEffect),
                        latitude: coord?.latitude,
                        longitude: coord?.longitude
                    )
                )
            }
            return candidates
        }.value
    }

    public func fetchLocalThumbnailProbe(
        for candidate: PhotoCandidateAsset,
        targetPixelSize: Int
    ) async -> PhotoThumbnailFetchResult {
        guard currentAuthorizationStatus().canReadLibrary else {
            return Self.unavailableProbe(for: candidate)
        }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [candidate.localIdentifier], options: nil)
        guard let asset = assets.firstObject else {
            return Self.unavailableProbe(for: candidate)
        }

        let targetSize = CGSize(width: targetPixelSize, height: targetPixelSize)
        let options = PHImageRequestOptions()
        options.deliveryMode = .fastFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false // Stage 2 strictly forbids iCloud network fetches!
        options.isSynchronous = false

        let cgImage: CGImage? = await withCheckedContinuation { continuation in
            var resumed = false
            let resumeLock = NSLock()
            var requestID: PHImageRequestID = PHInvalidImageRequestID
            let settle: (CGImage?) -> Void = { cg in
                resumeLock.lock()
                defer { resumeLock.unlock() }
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: cg)
            }
            requestID = imageManager.requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: .aspectFill,
                options: options
            ) { image, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                let hasError = info?[PHImageErrorKey] != nil
                let isCloud = (info?[PHImageResultIsInCloudKey] as? Bool) ?? false

                // If degraded callback arrives without being final, only settle if it's final or failed/cloud
                #if canImport(UIKit)
                let extractedCG = image?.cgImage
                #elseif canImport(AppKit)
                let extractedCG = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
                #else
                let extractedCG: CGImage? = nil
                #endif

                if isDegraded && extractedCG == nil && !isCancelled && !hasError && !isCloud {
                    return
                }
                settle((isCancelled || hasError) ? nil : extractedCG)
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4.0) { [imageManager] in
                resumeLock.lock()
                let alreadyResumed = resumed
                resumeLock.unlock()
                if !alreadyResumed {
                    if requestID != PHInvalidImageRequestID {
                        imageManager.cancelImageRequest(requestID)
                    }
                    settle(nil)
                }
            }
        }

        guard let cgImage else {
            return Self.unavailableProbe(for: candidate)
        }

        let probe = ThumbnailAntiSpamAnalyzer.analyze(
            cgImage: cgImage,
            localIdentifier: candidate.localIdentifier,
            isDepthEffect: candidate.isDepthEffect
        )
        return PhotoThumbnailFetchResult(probe: probe, thumbnailImage: cgImage)
    }

    public func checkOriginalAvailability(localIdentifier: String) async -> PhotoOriginalAvailability {
        guard !Task.isCancelled, currentAuthorizationStatus().canReadLibrary else {
            return .cancelled
        }
        // Strictly public PhotoKit API (isNetworkAccessAllowed = false); never uses private KVC keys.
        let probe = await fetchOriginalImageData(localIdentifier: localIdentifier, allowNetwork: false)
        if probe.cancelled { return .cancelled }
        if let data = probe.imageData, !data.isEmpty { return .localReady }
        if probe.isInCloudOnly { return .cloudOnly }
        return .unavailable
    }

    public func probeOriginalForImport(
        localIdentifier: String,
        stagingDirectory: URL
    ) async -> PhotoOriginalProbeOutcome {
        guard !Task.isCancelled, currentAuthorizationStatus().canReadLibrary else {
            return PhotoOriginalProbeOutcome(availability: .cancelled)
        }
        return await probeLocalOriginalAndStage(
            localIdentifier: localIdentifier,
            stagingDirectory: stagingDirectory
        )
    }

    public func fetchOriginalImageData(
        localIdentifier: String,
        allowNetwork: Bool
    ) async -> PhotoOriginalFetchResult {
        guard !Task.isCancelled, currentAuthorizationStatus().canReadLibrary else {
            return PhotoOriginalFetchResult(localIdentifier: localIdentifier, imageData: nil, cancelled: true)
        }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil)
        guard let asset = assets.firstObject else {
            return PhotoOriginalFetchResult(localIdentifier: localIdentifier, imageData: nil)
        }

        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.version = .current
        options.isNetworkAccessAllowed = allowNetwork
        options.isSynchronous = false

        final class RequestState: @unchecked Sendable {
            let lock = NSLock()
            var resumed = false
            var requestID: PHImageRequestID = PHInvalidImageRequestID
            var continuation: CheckedContinuation<PhotoOriginalFetchResult, Never>?
        }

        let state = RequestState()
        let imageManagerRef = self.imageManager
        let timeoutSeconds: TimeInterval = allowNetwork ? 30.0 : 12.0

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                state.lock.lock()
                if Task.isCancelled {
                    state.resumed = true
                    state.lock.unlock()
                    continuation.resume(
                        returning: PhotoOriginalFetchResult(
                            localIdentifier: localIdentifier,
                            imageData: nil,
                            cancelled: true
                        )
                    )
                    return
                }
                state.continuation = continuation
                state.lock.unlock()

                let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
                timer.schedule(deadline: .now() + timeoutSeconds)
                timer.setEventHandler {
                    timer.cancel()
                    state.lock.lock()
                    guard !state.resumed else {
                        state.lock.unlock()
                        return
                    }
                    state.resumed = true
                    let reqID = state.requestID
                    let cont = state.continuation
                    state.continuation = nil
                    state.lock.unlock()
                    if reqID != PHInvalidImageRequestID {
                        imageManagerRef.cancelImageRequest(reqID)
                    }
                    cont?.resume(
                        returning: PhotoOriginalFetchResult(
                            localIdentifier: localIdentifier,
                            imageData: nil,
                            isInCloudOnly: allowNetwork,
                            cancelled: false,
                            hasError: true
                        )
                    )
                }
                timer.resume()

                let reqID = imageManagerRef.requestImageDataAndOrientation(for: asset, options: options) { data, dataUTI, _, info in
                    timer.cancel()
                    state.lock.lock()
                    guard !state.resumed else {
                        state.lock.unlock()
                        return
                    }
                    state.resumed = true
                    let cont = state.continuation
                    state.continuation = nil
                    state.lock.unlock()

                    let cancelledFlag = (info?[PHImageCancelledKey] as? Bool) ?? false
                    let inCloudFlag = (info?[PHImageResultIsInCloudKey] as? Bool) ?? false
                    let error = info?[PHImageErrorKey] as? NSError
                    let isCancelledError = (error?.domain == NSCocoaErrorDomain && error?.code == NSUserCancelledError)
                        || (error?.domain == PHPhotosErrorDomain && error?.code == PHPhotosError.userCancelled.rawValue)
                    let cancelled = cancelledFlag || isCancelledError
                    let isNetworkRequiredError = (error?.domain == PHPhotosErrorDomain
                        && error?.code == PHPhotosError.networkAccessRequired.rawValue)

                    let usableData: Data? = (!cancelled && error == nil && (data?.isEmpty == false)) ? data : nil
                    let isCloudOnly = (usableData == nil) && !cancelled && (inCloudFlag || isNetworkRequiredError)
                    let ext: String = {
                        if let uti = dataUTI?.lowercased() {
                            if uti.contains("heic") || uti.contains("heif") { return "heic" }
                            if uti.contains("png") { return "png" }
                        }
                        return "jpg"
                    }()

                    cont?.resume(
                        returning: PhotoOriginalFetchResult(
                            localIdentifier: localIdentifier,
                            imageData: usableData,
                            fileExtension: ext,
                            isInCloudOnly: isCloudOnly,
                            cancelled: cancelled,
                            hasError: error != nil && !cancelled && !isCloudOnly
                        )
                    )
                }

                state.lock.lock()
                state.requestID = reqID
                let shouldCancelNow = state.resumed
                state.lock.unlock()
                if shouldCancelNow && reqID != PHInvalidImageRequestID {
                    timer.cancel()
                    imageManagerRef.cancelImageRequest(reqID)
                }
            }
        } onCancel: {
            state.lock.lock()
            let reqID = state.requestID
            let cont: CheckedContinuation<PhotoOriginalFetchResult, Never>?
            if !state.resumed {
                state.resumed = true
                cont = state.continuation
                state.continuation = nil
            } else {
                cont = nil
            }
            state.lock.unlock()
            if reqID != PHInvalidImageRequestID {
                imageManagerRef.cancelImageRequest(reqID)
            }
            cont?.resume(
                returning: PhotoOriginalFetchResult(
                    localIdentifier: localIdentifier,
                    imageData: nil,
                    cancelled: true
                )
            )
        }
    }

    public func startObservingLibraryChanges(_ handler: @escaping @Sendable () -> Void) {
        lock.lock()
        changeHandler = handler
        let shouldRegister = !observing
        observing = true
        lock.unlock()
        if shouldRegister {
            PHPhotoLibrary.shared().register(self)
        }
    }

    public func stopObservingLibraryChanges() {
        lock.lock()
        changeHandler = nil
        let shouldUnregister = observing
        observing = false
        lock.unlock()
        if shouldUnregister {
            PHPhotoLibrary.shared().unregisterChangeObserver(self)
        }
    }

    public func photoLibraryDidChange(_ changeInstance: PHChange) {
        lock.lock()
        let handler = changeHandler
        lock.unlock()
        handler?()
    }

    public func presentLimitedLibraryPicker() {
        #if canImport(UIKit)
        Task { @MainActor in
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }),
                  let rootVC = scene.windows.first(where: \.isKeyWindow)?.rootViewController
            else {
                return
            }
            var presenter = rootVC
            while let presented = presenter.presentedViewController {
                presenter = presented
            }
            PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: presenter)
        }
        #endif
    }

    private static func mapStatus(_ status: PHAuthorizationStatus) -> PhotoRecommendationAccessStatus {
        switch status {
        case .notDetermined: return .notDetermined
        case .limited: return .limited
        case .authorized: return .authorized
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .denied
        }
    }

    private static func unavailableProbe(for candidate: PhotoCandidateAsset) -> PhotoThumbnailFetchResult {
        PhotoThumbnailFetchResult(
            probe: PhotoThumbnailProbe(
                localIdentifier: candidate.localIdentifier,
                isLocallyAvailable: false,
                isDocumentOrUtility: false,
                sharpnessScore: 0,
                dominantPaletteHexes: [],
                averageLuminance: 0.5,
                isNightLike: false,
                isPortraitLike: false,
                aspectRatio: candidate.aspectRatio
            ),
            thumbnailImage: nil
        )
    }
}
#endif
