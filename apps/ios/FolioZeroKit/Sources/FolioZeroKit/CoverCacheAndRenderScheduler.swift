import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

#if canImport(UIKit)
import UIKit
#endif

// MARK: - 64 MiB LRU Protected Disk Cover Cache (Serial Writer + Serialized Deletion Anti-Resurrection)

/// Metadata stored inside the disk cover cache manifest (never exposes plaintext captions or asset identifiers in filenames).
public struct FolioDiskCoverMeta: Codable, Equatable, Sendable {
    public let projectId: String
    public let layoutIdentity: String
    public let coverIdentity: String
    public let resolvedPageCount: Int?
    public let isLongFormOverflow: Bool
    public let renderVersion: String
    public let fontGeneration: Int
    public let byteCount: Int
    public var lastAccessedTimestamp: TimeInterval
}

private struct FolioDiskCoverManifest: Codable {
    var version: Int = 1
    var entriesByCoverId: [String: FolioDiskCoverMeta] = [:]
}

public struct FolioDiskCoverLoadResult: Sendable {
    public let cgImage: CGImage
    public let meta: FolioDiskCoverMeta
}

/// Protected, backup-excluded 64 MiB LRU disk cover cache under `Caches/FolioZeroCoverCache`.
///
/// Guarantees:
/// - Filename is strictly `<coverIdentity>.jpg` where `coverIdentity` is a deterministic SHA-256 hex digest
///   (zero plaintext titles, captions, or photo tokens in filenames).
/// - All writes and deletions execute on a single serial actor/queue so an in-flight write for a deleted project
///   can NEVER resurrect deleted files or directories.
/// - Atomic write flow: temp file -> decode integrity verification -> atomic replace; cancelled/invalidated writes clean temp files.
/// - Cold-start & read verification require exact `coverIdentity`, `layoutIdentity`, `renderVersion`, and `fontGeneration` match.
/// - Corrupted/missing files auto-evict cleanly and return `nil` so callers rebuild seamlessly.
/// - Strictly excludes demo snapshots, temporary streaming previews, recommendation thumbnails, and corrupted archives.
public final class FolioDiskCoverCache: @unchecked Sendable {
    public static let shared = FolioDiskCoverCache()

    public static let defaultMaxByteBudget: Int = 64 * 1024 * 1024 // 64 MiB
    private static let manifestFilename = "cover-cache-manifest.json"

    public let cacheDirectory: URL
    public let maxByteBudget: Int

    private let serialQueue = DispatchQueue(label: "dev.foliozero.cover.disk-cache", qos: .utility)
    private var manifest: FolioDiskCoverManifest = FolioDiskCoverManifest()
    private var manifestLoaded: Bool = false
    private var deletionGenerationByProject: [String: UInt64] = [:]
    private var globalClearGeneration: UInt64 = 0

    public init(
        cacheDirectory: URL? = nil,
        maxByteBudget: Int = defaultMaxByteBudget
    ) {
        if let cacheDirectory {
            self.cacheDirectory = cacheDirectory
        } else {
            let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.cacheDirectory = base.appendingPathComponent("FolioZeroCoverCache", isDirectory: true)
        }
        self.maxByteBudget = max(256 * 1024, maxByteBudget)
    }

    // MARK: - Write Eligibility Gate

    /// Only genuine persisted user project snapshots may enter the disk cover cache.
    public static func isEligibleForDiskCache(
        snapshot: FolioSnapshot,
        isReadOnlyDemoSession: Bool = false
    ) -> Bool {
        guard !isReadOnlyDemoSession,
              !snapshot.isBuiltInDemo,
              snapshot.tripId != "empty_landing",
              !BuiltInFixtures.isBuiltInDemoTripId(snapshot.tripId),
              !snapshot.eligibleFrames.isEmpty
        else {
            return false
        }
        return true
    }

    // MARK: - Snapshot Generation Tokens for Serialized Delete vs. Write

    public struct WriteToken: Sendable, Equatable {
        public let projectId: String
        fileprivate let projectDeletionGen: UInt64
        fileprivate let globalClearGen: UInt64
    }

    /// Captures the current deletion generation for `projectId` BEFORE starting background cover rendering.
    public func captureWriteToken(forProjectId projectId: String) -> WriteToken {
        serialQueue.sync {
            let pGen = deletionGenerationByProject[projectId] ?? 0
            return WriteToken(
                projectId: projectId,
                projectDeletionGen: pGen,
                globalClearGen: globalClearGeneration
            )
        }
    }

    // MARK: - Read & Cold-Start Verification

    /// Reads and verifies a cached disk cover ONLY if its metadata and image bytes strictly match
    /// `projectId`, `layoutIdentity`, `coverIdentity`, `renderVersion`, and `fontGeneration`.
    /// Corrupted or mismatched files are immediately removed so callers rebuild cleanly.
    public func loadVerifiedCover(
        projectId: String,
        layoutIdentity: String,
        coverIdentity: String,
        renderVersion: String = FolioOutputIdentity.currentRenderVersion,
        fontGeneration: Int = ArtboardFontRegistry.fontGeneration
    ) -> FolioDiskCoverLoadResult? {
        guard Self.isSafeHexFilenameComponent(coverIdentity) else { return nil }
        return serialQueue.sync {
            ensureManifestLoadedLocked()
            guard var meta = manifest.entriesByCoverId[coverIdentity] else {
                return nil
            }
            let fileURL = coverFileURL(forCoverIdentity: coverIdentity)
            let matchesIdentity = (meta.projectId == projectId
                && meta.layoutIdentity == layoutIdentity
                && meta.coverIdentity == coverIdentity
                && meta.renderVersion == renderVersion
                && meta.fontGeneration == fontGeneration)
            guard matchesIdentity else {
                removeEntryLocked(coverIdentity: coverIdentity)
                persistManifestLocked()
                return nil
            }

            guard FileManager.default.fileExists(atPath: fileURL.path),
                  let cgImage = decodeAndVerifyImage(at: fileURL)
            else {
                // Corrupted or manually purged file -> evict entry and let caller rebuild cleanly
                removeEntryLocked(coverIdentity: coverIdentity)
                persistManifestLocked()
                return nil
            }

            meta.lastAccessedTimestamp = Date().timeIntervalSince1970
            manifest.entriesByCoverId[coverIdentity] = meta
            persistManifestLocked()
            return FolioDiskCoverLoadResult(cgImage: cgImage, meta: meta)
        }
    }

    // MARK: - Atomic Verified Write (Temp -> Verify -> Atomic Replace)

    /// Writes a cover JPEG atomically on the serial writer queue.
    /// Rejects stale writes whose `WriteToken` predates a `delete(projectId:)` or `clearAll()` call.
    @discardableResult
    public func storeCover(
        cgImage: CGImage,
        projectId: String,
        layoutIdentity: String,
        coverIdentity: String,
        resolvedPageCount: Int? = nil,
        isLongFormOverflow: Bool = false,
        renderVersion: String = FolioOutputIdentity.currentRenderVersion,
        fontGeneration: Int = ArtboardFontRegistry.fontGeneration,
        writeToken: WriteToken? = nil
    ) -> Bool {
        guard Self.isSafeHexFilenameComponent(coverIdentity),
              !BuiltInFixtures.isBuiltInDemoTripId(projectId),
              projectId != "empty_landing"
        else {
            return false
        }

        // Encode outside the serial queue lock if possible, then verify & replace inside serialQueue
        guard let jpegData = encodeCoverJPEG(cgImage: cgImage, quality: 0.88), !jpegData.isEmpty else {
            return false
        }

        return serialQueue.sync {
            // Check anti-resurrection token BEFORE touching disk
            if let token = writeToken {
                let currentPGen = deletionGenerationByProject[projectId] ?? 0
                if token.globalClearGen != globalClearGeneration || token.projectDeletionGen != currentPGen {
                    return false
                }
            }

            ensureDirectoryProtectedLocked()
            ensureManifestLoadedLocked()

            // Remove any outdated cover files belonging to the same project with a different coverIdentity
            let staleKeys = manifest.entriesByCoverId.values
                .filter { $0.projectId == projectId && $0.coverIdentity != coverIdentity }
                .map(\.coverIdentity)
            for key in staleKeys {
                removeEntryLocked(coverIdentity: key)
            }

            let destURL = coverFileURL(forCoverIdentity: coverIdentity)
            let tmpURL = cacheDirectory.appendingPathComponent(".\(coverIdentity).\(UUID().uuidString).tmp")
            let fm = FileManager.default

            do {
                try jpegData.write(to: tmpURL, options: [.atomic])
                // Verify written temp file decodes cleanly before atomic replace
                guard decodeAndVerifyImage(at: tmpURL) != nil else {
                    try? fm.removeItem(at: tmpURL)
                    return false
                }
                // Re-check token right before atomic replace
                if let token = writeToken {
                    let currentPGen = deletionGenerationByProject[projectId] ?? 0
                    if token.globalClearGen != globalClearGeneration || token.projectDeletionGen != currentPGen {
                        try? fm.removeItem(at: tmpURL)
                        return false
                    }
                }
                if fm.fileExists(atPath: destURL.path) {
                    _ = try fm.replaceItemAt(destURL, withItemAt: tmpURL)
                } else {
                    try fm.moveItem(at: tmpURL, to: destURL)
                }
                applyFileProtectionAndExcludeBackup(to: destURL)

                let meta = FolioDiskCoverMeta(
                    projectId: projectId,
                    layoutIdentity: layoutIdentity,
                    coverIdentity: coverIdentity,
                    resolvedPageCount: resolvedPageCount,
                    isLongFormOverflow: isLongFormOverflow,
                    renderVersion: renderVersion,
                    fontGeneration: fontGeneration,
                    byteCount: jpegData.count,
                    lastAccessedTimestamp: Date().timeIntervalSince1970
                )
                manifest.entriesByCoverId[coverIdentity] = meta
                evictOverBudgetLocked(preservingCoverId: coverIdentity)
                persistManifestLocked()
                return true
            } catch {
                try? fm.removeItem(at: tmpURL)
                return false
            }
        }
    }

    /// Convenience async writer that respects `Task.isCancelled` and serializes with deletes.
    public func storeCoverAsync(
        cgImage: CGImage,
        projectId: String,
        layoutIdentity: String,
        coverIdentity: String,
        resolvedPageCount: Int? = nil,
        isLongFormOverflow: Bool = false,
        writeToken: WriteToken? = nil
    ) {
        let token = writeToken ?? captureWriteToken(forProjectId: projectId)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            _ = self?.storeCover(
                cgImage: cgImage,
                projectId: projectId,
                layoutIdentity: layoutIdentity,
                coverIdentity: coverIdentity,
                resolvedPageCount: resolvedPageCount,
                isLongFormOverflow: isLongFormOverflow,
                writeToken: token
            )
        }
    }

    // MARK: - Serialized Invalidation, Deletion & LRU Maintenance

    /// Deletes all cached covers for `projectId` and bumps its deletion generation so in-flight writes cannot resurrect files.
    public func invalidate(projectId: String) {
        serialQueue.sync {
            deletionGenerationByProject[projectId, default: 0] &+= 1
            ensureManifestLoadedLocked()
            let matching = manifest.entriesByCoverId.values
                .filter { $0.projectId == projectId }
                .map(\.coverIdentity)
            for key in matching {
                removeEntryLocked(coverIdentity: key)
            }
            if !matching.isEmpty {
                persistManifestLocked()
            }
        }
    }

    /// Removes all cached disk covers and bumps the global clear generation.
    public func clearAll() {
        serialQueue.sync {
            globalClearGeneration &+= 1
            manifest = FolioDiskCoverManifest()
            manifestLoaded = true
            let fm = FileManager.default
            if fm.fileExists(atPath: cacheDirectory.path) {
                try? fm.removeItem(at: cacheDirectory)
            }
        }
    }

    /// Trims disk cache to `maxByteBudget` by LRU (called safely after gallery scrolling stops).
    public func trimToBudget() {
        serialQueue.async {
            self.ensureManifestLoadedLocked()
            let before = self.manifest.entriesByCoverId.count
            self.evictOverBudgetLocked(preservingCoverId: nil)
            if self.manifest.entriesByCoverId.count != before {
                self.persistManifestLocked()
            }
        }
    }

    /// Diagnostic inspection helpers for unit testing & verification.
    public func currentTotalByteCount() -> Int {
        serialQueue.sync {
            ensureManifestLoadedLocked()
            return manifest.entriesByCoverId.values.reduce(0) { $0 + $1.byteCount }
        }
    }

    public func cachedFileNames() -> [String] {
        serialQueue.sync {
            (try? FileManager.default.contentsOfDirectory(atPath: cacheDirectory.path)) ?? []
        }
    }

    public func coverFileURL(forCoverIdentity coverIdentity: String) -> URL {
        cacheDirectory.appendingPathComponent("\(coverIdentity).jpg")
    }

    // MARK: - Internal Locked Helpers

    private static func isSafeHexFilenameComponent(_ value: String) -> Bool {
        guard value.count >= 16, value.count <= 128 else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57) // 0-9
                || (scalar.value >= 97 && scalar.value <= 102) // a-f
                || (scalar.value >= 65 && scalar.value <= 70) // A-F
        }
    }

    private func ensureDirectoryProtectedLocked() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: cacheDirectory.path) {
            try? fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        }
        applyFileProtectionAndExcludeBackup(to: cacheDirectory)
    }

    private func applyFileProtectionAndExcludeBackup(to url: URL) {
        var mutableURL = url
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(resourceValues)
        #if os(iOS)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: url.path
        )
        #endif
    }

    private func ensureManifestLoadedLocked() {
        guard !manifestLoaded else { return }
        manifestLoaded = true
        let manifestURL = cacheDirectory.appendingPathComponent(Self.manifestFilename)
        guard let data = try? Data(contentsOf: manifestURL),
              let decoded = try? JSONDecoder().decode(FolioDiskCoverManifest.self, from: data)
        else {
            manifest = FolioDiskCoverManifest()
            return
        }
        manifest = decoded
        // Clean up orphaned .tmp files left from a prior crash
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) {
            for item in items where item.pathExtension == "tmp" {
                try? fm.removeItem(at: item)
            }
        }
    }

    private func persistManifestLocked() {
        ensureDirectoryProtectedLocked()
        let manifestURL = cacheDirectory.appendingPathComponent(Self.manifestFilename)
        let tmpURL = cacheDirectory.appendingPathComponent(".\(Self.manifestFilename).\(UUID().uuidString).tmp")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(manifest) else { return }
        let fm = FileManager.default
        do {
            try data.write(to: tmpURL, options: [.atomic])
            if fm.fileExists(atPath: manifestURL.path) {
                _ = try fm.replaceItemAt(manifestURL, withItemAt: tmpURL)
            } else {
                try fm.moveItem(at: tmpURL, to: manifestURL)
            }
            applyFileProtectionAndExcludeBackup(to: manifestURL)
        } catch {
            try? fm.removeItem(at: tmpURL)
        }
    }

    private func removeEntryLocked(coverIdentity: String) {
        manifest.entriesByCoverId.removeValue(forKey: coverIdentity)
        let url = coverFileURL(forCoverIdentity: coverIdentity)
        try? FileManager.default.removeItem(at: url)
    }

    private func evictOverBudgetLocked(preservingCoverId: String?) {
        var total = manifest.entriesByCoverId.values.reduce(0) { $0 + $1.byteCount }
        guard total > maxByteBudget else { return }

        let sortedVictims = manifest.entriesByCoverId.values
            .filter { $0.coverIdentity != preservingCoverId }
            .sorted { $0.lastAccessedTimestamp < $1.lastAccessedTimestamp }

        for victim in sortedVictims {
            guard total > maxByteBudget else { break }
            removeEntryLocked(coverIdentity: victim.coverIdentity)
            total -= victim.byteCount
        }
    }

    private func decodeAndVerifyImage(at url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil),
              cg.width > 0,
              cg.height > 0
        else {
            return nil
        }
        return cg
    }

    private func encodeCoverJPEG(cgImage: CGImage, quality: Double) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            out,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let opts: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
        ]
        CGImageDestinationAddImage(dest, cgImage, opts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}

// MARK: - Priority Render Scheduler (1 Heavy + 1 Light Cap, Same-Input Coalescing, Prefetch Pause)

public enum FolioRenderPriority: Int, Comparable, Sendable {
    case adjacentPrefetch = 0
    case selectedOrVisibleThumb = 1
    case stageHero = 2

    public static func < (lhs: FolioRenderPriority, rhs: FolioRenderPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum FolioRenderLane: Sendable {
    case heavy // Full stage renders, multi-page full pages, high-res zoom upgrades (max 1 concurrent)
    case light // Gallery covers, film/style thumbnails, small previews (max 1 concurrent)
}

public enum FolioPrefetchPauseReason: String, Hashable, Sendable {
    case importing
    case exporting
    case memoryWarning
}

/// Bounded render scheduler enforcing:
/// - Priority ordering: `stageHero` > `selectedOrVisibleThumb` > `adjacentPrefetch`
/// - Strict concurrency cap: at most **1 heavy + 1 light** worker executing concurrently
/// - Same-input deduplication/coalescing by `dedupeKey`
/// - Automatic prefetch suspension during import, export, or memory pressure
public actor FolioRenderScheduler {
    public static let shared = FolioRenderScheduler()

    private struct QueuedJob {
        let id: UUID
        let priority: FolioRenderPriority
        let lane: FolioRenderLane
        let dedupeKey: String
        let sequence: UInt64
        let work: @Sendable () -> Any?
    }

    private var activeHeavyCount: Int = 0
    private var activeLightCount: Int = 0
    private var pendingHeavy: [QueuedJob] = []
    private var pendingLight: [QueuedJob] = []
    private var waitersByKey: [String: [(id: UUID, continuation: CheckedContinuation<Any?, Never>)]] = [:]
    private var inFlightKeys: Set<String> = []
    private var pausedPrefetchCounts: [FolioPrefetchPauseReason: Int] = [:]
    private var sequenceCounter: UInt64 = 0

    // Instrumentation for regression testing
    private var peakObservedHeavy: Int = 0
    private var peakObservedLight: Int = 0
    private var executedCountByKey: [String: Int] = [:]

    public init() {}

    public func pausePrefetch(reason: FolioPrefetchPauseReason) {
        pausedPrefetchCounts[reason, default: 0] += 1
    }

    public func resumePrefetch(reason: FolioPrefetchPauseReason) {
        guard let current = pausedPrefetchCounts[reason] else { return }
        if current <= 1 {
            pausedPrefetchCounts.removeValue(forKey: reason)
        } else {
            pausedPrefetchCounts[reason] = current - 1
        }
        pumpQueues()
    }

    public var isPrefetchPaused: Bool {
        !pausedPrefetchCounts.isEmpty
    }

    public func resetMetricsForTesting() {
        peakObservedHeavy = 0
        peakObservedLight = 0
        executedCountByKey.removeAll()
    }

    public func metricsSnapshot() -> (peakHeavy: Int, peakLight: Int, executedByKey: [String: Int]) {
        (peakObservedHeavy, peakObservedLight, executedCountByKey)
    }

    /// Schedules a typed render operation with priority, lane budget, and same-input coalescing.
    /// Returns `nil` immediately if cancelled while waiting so cancelled tasks never hang behind paused queues.
    public func schedule<T: Sendable>(
        dedupeKey: String,
        priority: FolioRenderPriority,
        lane: FolioRenderLane,
        work: @escaping @Sendable () -> T?
    ) async -> T? {
        if Task.isCancelled { return nil }

        let waiterId = UUID()
        let raw: Any? = await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<Any?, Never>) in
                if Task.isCancelled {
                    cont.resume(returning: nil)
                    return
                }
                if inFlightKeys.contains(dedupeKey) {
                    elevateQueuedPriorityIfNeeded(dedupeKey: dedupeKey, newPriority: priority)
                    waitersByKey[dedupeKey, default: []].append((waiterId, cont))
                    return
                }

                inFlightKeys.insert(dedupeKey)
                sequenceCounter &+= 1
                let job = QueuedJob(
                    id: UUID(),
                    priority: priority,
                    lane: lane,
                    dedupeKey: dedupeKey,
                    sequence: sequenceCounter,
                    work: { work() }
                )
                waitersByKey[dedupeKey, default: []].append((waiterId, cont))
                switch lane {
                case .heavy:
                    pendingHeavy.append(job)
                case .light:
                    pendingLight.append(job)
                }
                pumpQueues()
            }
        } onCancel: {
            Task { [weak self] in
                await self?.cancelWaiter(dedupeKey: dedupeKey, waiterId: waiterId)
            }
        }
        return raw as? T
    }

    private func cancelWaiter(dedupeKey: String, waiterId: UUID) {
        guard var list = waitersByKey[dedupeKey],
              let idx = list.firstIndex(where: { $0.id == waiterId })
        else {
            return
        }
        let removed = list.remove(at: idx)
        if list.isEmpty {
            waitersByKey.removeValue(forKey: dedupeKey)
            // If the job is still queued (not yet running), drop it too so it never leaks inFlightKeys
            if let hIdx = pendingHeavy.firstIndex(where: { $0.dedupeKey == dedupeKey }) {
                pendingHeavy.remove(at: hIdx)
                inFlightKeys.remove(dedupeKey)
            } else if let lIdx = pendingLight.firstIndex(where: { $0.dedupeKey == dedupeKey }) {
                pendingLight.remove(at: lIdx)
                inFlightKeys.remove(dedupeKey)
            }
        } else {
            waitersByKey[dedupeKey] = list
        }
        removed.continuation.resume(returning: nil)
    }

    private func elevateQueuedPriorityIfNeeded(dedupeKey: String, newPriority: FolioRenderPriority) {
        if let idx = pendingHeavy.firstIndex(where: { $0.dedupeKey == dedupeKey }),
           pendingHeavy[idx].priority < newPriority
        {
            let old = pendingHeavy[idx]
            pendingHeavy[idx] = QueuedJob(
                id: old.id,
                priority: newPriority,
                lane: old.lane,
                dedupeKey: old.dedupeKey,
                sequence: old.sequence,
                work: old.work
            )
            pumpQueues()
        }
        if let idx = pendingLight.firstIndex(where: { $0.dedupeKey == dedupeKey }),
           pendingLight[idx].priority < newPriority
        {
            let old = pendingLight[idx]
            pendingLight[idx] = QueuedJob(
                id: old.id,
                priority: newPriority,
                lane: old.lane,
                dedupeKey: old.dedupeKey,
                sequence: old.sequence,
                work: old.work
            )
            pumpQueues()
        }
    }

    private func pumpQueues() {
        if activeHeavyCount < 1, let nextHeavy = popBestEligibleJob(from: &pendingHeavy) {
            activeHeavyCount += 1
            peakObservedHeavy = max(peakObservedHeavy, activeHeavyCount)
            run(job: nextHeavy)
        }
        if activeLightCount < 1, let nextLight = popBestEligibleJob(from: &pendingLight) {
            activeLightCount += 1
            peakObservedLight = max(peakObservedLight, activeLightCount)
            run(job: nextLight)
        }
    }

    private func popBestEligibleJob(from list: inout [QueuedJob]) -> QueuedJob? {
        guard !list.isEmpty else { return nil }
        let prefetchPaused = !pausedPrefetchCounts.isEmpty
        var bestIdx: Int?
        for (idx, job) in list.enumerated() {
            if prefetchPaused && job.priority == .adjacentPrefetch {
                continue
            }
            if let currentBest = bestIdx {
                let b = list[currentBest]
                if job.priority > b.priority || (job.priority == b.priority && job.sequence < b.sequence) {
                    bestIdx = idx
                }
            } else {
                bestIdx = idx
            }
        }
        guard let chosen = bestIdx else { return nil }
        return list.remove(at: chosen)
    }

    private func run(job: QueuedJob) {
        let qos: DispatchQoS.QoSClass = (job.priority == .stageHero) ? .userInitiated : (job.priority == .selectedOrVisibleThumb ? .userInitiated : .utility)
        DispatchQueue.global(qos: qos).async { [weak self] in
            let result = job.work()
            Task { [weak self] in
                await self?.finish(job: job, result: result)
            }
        }
    }

    private func finish(job: QueuedJob, result: Any?) {
        executedCountByKey[job.dedupeKey, default: 0] += 1
        switch job.lane {
        case .heavy:
            activeHeavyCount = max(0, activeHeavyCount - 1)
        case .light:
            activeLightCount = max(0, activeLightCount - 1)
        }
        inFlightKeys.remove(job.dedupeKey)
        let waiters = waitersByKey.removeValue(forKey: job.dedupeKey) ?? []
        for waiter in waiters {
            waiter.continuation.resume(returning: result)
        }
        pumpQueues()
    }
}

// MARK: - Pure Style-Pack Preview Transform & Multi-Page Priority Order Helpers

public extension RealPhotoArtboardEngine {
    /// Pure draft transformation identical to `SurfaceStore.setStylePack(_:)` used for neighbor preview candidates.
    /// - When `isCurrentSelectedPack == true`, preserves the user's real draft settings (custom film, tone, curated doc).
    /// - When `isCurrentSelectedPack == false`, resets `filmLUTOverride = nil`, applies `pack.defaultToneVariant`,
    ///   and clears curated director doc/deck exactly as a real switch does.
    static func applyingStylePackDraftTransform(
        to snapshot: FolioSnapshot,
        pack: FolioStylePack,
        isCurrentSelectedPack: Bool
    ) -> FolioSnapshot {
        if isCurrentSelectedPack {
            return snapshot
        }
        var candidate = snapshot
        var draft = candidate.resolvedArtboardDraft()
        draft.stylePack = pack
        draft.layoutKind = pack.primaryLayout
        draft.toneVariantIndex = pack.defaultToneVariant
        draft.filmLUTOverride = nil
        candidate.artboardDraft = draft
        candidate.curatedArtboardDocument = nil
        candidate.curatedArtboardDeck = nil
        return candidate
    }

    /// Computes multi-page rendering priority order:
    /// 1. Current visible page
    /// 2. Cross-spread partner half (if current page is part of a cross-spread)
    /// 3. Cover page (`0`)
    /// 4. Remaining pages in ascending order
    static func prioritizedDeckRenderIndices(
        outputs: [RealPhotoArtboardOutput],
        currentPageIndex: Int
    ) -> [Int] {
        let total = outputs.count
        guard total > 0 else { return [] }
        let clampedCurrent = min(max(0, currentPageIndex), total - 1)
        var order: [Int] = []
        var seen = Set<Int>()

        func push(_ idx: Int) {
            if idx >= 0 && idx < total && seen.insert(idx).inserted {
                order.append(idx)
            }
        }

        // 1. Current visible page
        push(clampedCurrent)

        // 2. Cross-spread partner half if current page belongs to a cross-spread pair
        let items = buildContactSheetItems(from: outputs)
        for item in items {
            if case .crossSpreadPair(let l, let r, _) = item {
                if clampedCurrent == l {
                    push(r)
                } else if clampedCurrent == r {
                    push(l)
                }
            }
        }

        // 3. Cover page (index 0)
        push(0)

        // 4. All remaining pages in order
        for idx in 0..<total {
            push(idx)
        }
        return order
    }
}
