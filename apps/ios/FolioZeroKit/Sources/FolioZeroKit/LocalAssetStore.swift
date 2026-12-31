import CoreGraphics
import CryptoKit
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

#if canImport(UIKit)
import UIKit
#endif

/// Image resolution tier strictly enforced via ImageIO downsampling to prevent 48MP OOM.
public enum AssetRenderTier: Int, Sendable {
    case analysis = 512
    case display = 1024
    case export = 2048
}

/// Errors thrown by LocalAssetStore when image decoding, working-copy writing, or atomic registry persistence fails.
public enum AssetStoreError: Error, LocalizedError, Equatable {
    case decodeFailed
    case workingCopyEncodingFailed
    case registryPersistenceFailed(String)

    public var errorDescription: String? {
        switch self {
        case .decodeFailed:
            return fzL("local_store.error.decode")
        case .workingCopyEncodingFailed:
            return fzL("local_store.error.working_copy")
        case .registryPersistenceFailed(let detail):
            return fzL("local_store.error.registry", detail)
        }
    }
}

/// Result of registering a single photo in streaming mode.
public struct StreamingRegistrationResult: Sendable, Equatable {
    public let token: String
    public let deduplicated: Bool
    public let contentHash: String

    public init(token: String, deduplicated: Bool, contentHash: String) {
        self.token = token
        self.deduplicated = deduplicated
        self.contentHash = contentHash
    }
}

/// Explicit system backup boundary policy for local 2048px working-copy assets.
/// Aligns iOS iCloud/device backup behavior transparently with FolioZero's "0 bytes off-device" privacy promise.
public struct LocalAssetBackupPolicy: Sendable, Equatable {
    public let excludesWorkingCopiesFromSystemBackup: Bool
    public let shortBadge: String
    public let headline: String
    public let plainLanguageExplanation: String

    public static var current: LocalAssetBackupPolicy {
        LocalAssetBackupPolicy(
            excludesWorkingCopiesFromSystemBackup: true,
            shortBadge: fzL("privacy.backup.badge"),
            headline: fzL("privacy.backup.headline"),
            plainLanguageExplanation: fzL("privacy.backup.explanation")
        )
    }
}

/// Manages local-only photo assets, stable opaque asset:// tokens, and memory-safe ImageIO downsampling.
/// Raw bytes never leave this local store and working copies are explicitly excluded from system cloud backup.
public final class LocalAssetStore: @unchecked Sendable {
    public static let shared = LocalAssetStore()

    /// Explicit, inspectable system backup policy surfaced to the Privacy Audit sheet.
    public static var backupPolicy: LocalAssetBackupPolicy { .current }

    public static let builtInTripId = "kyoto_citywalk_01"

    /// Built-in 12 clean-room 35mm film samples bundled in FolioZeroKit's Bundle.module
    /// (9 curated frames for full 3x3 Moments grid + 3 authentic culled frames).
    public static let builtInSampleMap: [String: String] = [
        "asset://kyoto_citywalk_01/kyoto_alley_hero": "kyoto-alley-hero",
        "asset://kyoto_citywalk_01/museum_concrete_sky": "museum-concrete-sky",
        "asset://kyoto_citywalk_01/cafe_travertine_sun": "cafe-travertine-sun",
        "asset://kyoto_citywalk_01/riverside_portrait": "riverside-portrait",
        "asset://kyoto_citywalk_01/matcha_wagashi_counter": "matcha-wagashi-counter",
        "asset://kyoto_citywalk_01/bamboo_plaster_wall": "bamboo-plaster-wall",
        "asset://kyoto_citywalk_01/dusk_tram_bridge": "dusk-tram-bridge",
        "asset://kyoto_citywalk_01/lantern_rain_night": "lantern-rain-night",
        "asset://kyoto_citywalk_01/rain_window_bokeh": "rain-window-bokeh",
        "asset://kyoto_citywalk_01/cull_cafe_motion_blur": "cull-cafe-motion-blur",
        "asset://kyoto_citywalk_01/cull_alley_burst_dup": "cull-alley-burst-dup",
        "asset://kyoto_citywalk_01/cull_museum_burst_dup": "cull-museum-burst-dup",
    ]

    private let lock = NSLock()
    private let baseDirectory: URL
    private let counterFileURL: URL
    private var nextSequenceNumber: Int = 1
    private var tokenToFileURL: [String: URL] = [:]
    private var sha256ToToken: [String: String] = [:]
    private var captureTimestamps: [String: TimeInterval] = [:]
    private var registryDirty: Bool = false
    private var _registryWriteCount: Int = 0
    private let cacheKeysLock = NSLock()
    private var trackedCacheKeys: Set<String> = []
    private var memoryWarningObservers: [NSObjectProtocol] = []
    private struct FileStamp: Equatable {
        let size: UInt64
        let mtimeSec: Int64
        let mtimeNsec: Int64
        let inode: UInt64
    }

    private final class CachedCGImageEntry: NSObject {
        let image: CGImage
        let path: String
        let stamp: FileStamp

        init(image: CGImage, path: String, stamp: FileStamp) {
            self.image = image
            self.path = path
            self.stamp = stamp
        }

        func matches(path: String, stamp: FileStamp) -> Bool {
            self.path == path && self.stamp == stamp
        }
    }

    private let cgCache: NSCache<NSString, CachedCGImageEntry> = {
        let cache = NSCache<NSString, CachedCGImageEntry>()
        cache.countLimit = 64
        cache.totalCostLimit = 64 * 1024 * 1024 // 64 MB ceiling
        return cache
    }()

    private static let allRenderTiers: [AssetRenderTier] = [.analysis, .display, .export]

    private func invalidateCachedImages(for assetTokens: [String]) {
        cacheKeysLock.lock()
        for token in assetTokens {
            for tier in Self.allRenderTiers {
                let key = "\(token)#\(tier.rawValue)"
                trackedCacheKeys.remove(key)
                cgCache.removeObject(forKey: key as NSString)
            }
        }
        cacheKeysLock.unlock()
    }

    private static func fileStamp(for url: URL) -> FileStamp? {
        var st = stat()
        guard stat(url.path, &st) == 0, st.st_size > 0 else {
            return nil
        }
        return FileStamp(
            size: UInt64(st.st_size),
            mtimeSec: Int64(st.st_mtimespec.tv_sec),
            mtimeNsec: Int64(st.st_mtimespec.tv_nsec),
            inode: UInt64(st.st_ino)
        )
    }

    /// Fast O(1) header + trailer integrity check catching truncated JPEGs (missing EOI `FF D9`)
    /// and truncated PNGs (missing `IEND` chunk) that ImageIO can otherwise partially decode as half-gray frames.
    private static func hasCompleteImageContainer(at url: URL, fileSize: UInt64) -> Bool {
        guard fileSize >= 12 else { return false }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }

        guard let head = try? handle.read(upToCount: 8), head.count >= 8 else { return false }
        let h = [UInt8](head)

        // JPEG: SOI = FF D8 -> must contain EOI (FF D9) in tail window
        if h[0] == 0xFF && h[1] == 0xD8 {
            let tailLen = min(UInt64(64), fileSize)
            do {
                try handle.seek(toOffset: fileSize - tailLen)
                guard let tail = try handle.read(upToCount: Int(tailLen)), tail.count >= 2 else {
                    return false
                }
                let bytes = [UInt8](tail)
                for idx in 0..<(bytes.count - 1) {
                    if bytes[idx] == 0xFF && bytes[idx + 1] == 0xD9 {
                        return true
                    }
                }
                return false
            } catch {
                return false
            }
        }

        // PNG: 89 50 4E 47 0D 0A 1A 0A -> must contain IEND chunk marker (49 45 4E 44) in tail window
        if h[0] == 0x89 && h[1] == 0x50 && h[2] == 0x4E && h[3] == 0x47
            && h[4] == 0x0D && h[5] == 0x0A && h[6] == 0x1A && h[7] == 0x0A
        {
            let tailLen = min(UInt64(64), fileSize)
            do {
                try handle.seek(toOffset: fileSize - tailLen)
                guard let tail = try handle.read(upToCount: Int(tailLen)), tail.count >= 12 else {
                    return false
                }
                let bytes = [UInt8](tail)
                for idx in 0..<(bytes.count - 7) {
                    if bytes[idx] == 0x49 && bytes[idx + 1] == 0x45
                        && bytes[idx + 2] == 0x4E && bytes[idx + 3] == 0x44
                    {
                        return true
                    }
                }
                return false
            } catch {
                return false
            }
        }

        // Other formats (HEIC, TIFF, WebP, etc.): rely on strict ImageIO status & pixel verification
        return true
    }

    /// Exposed for automated regression tests verifying O(1) batch atomic registry writes instead of O(n^2).
    public var registryWriteCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _registryWriteCount
    }

    public init(baseDirectory: URL? = nil) {
        if let dir = baseDirectory {
            self.baseDirectory = dir
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.baseDirectory = appSupport.appendingPathComponent("FolioZero/Assets", isDirectory: true)
        }
        self.counterFileURL = self.baseDirectory.appendingPathComponent("asset-registry.json")
        try? FileManager.default.createDirectory(at: self.baseDirectory, withIntermediateDirectories: true)
        if self.baseDirectory.lastPathComponent == "Assets" {
            Self.applyBackupExclusionPolicy(to: self.baseDirectory.deletingLastPathComponent())
        }
        Self.applyBackupExclusionPolicy(to: self.baseDirectory)
        loadRegistryFromDisk()
        registerMemoryWarningObservers()
    }

    deinit {
        for observer in memoryWarningObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func registerMemoryWarningObservers() {
        #if canImport(UIKit)
        memoryWarningObservers.append(
            NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.clearMemoryCache()
            }
        )
        #endif
        memoryWarningObservers.append(
            NotificationCenter.default.addObserver(
                forName: .folioZeroMemoryWarning,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.clearMemoryCache()
            }
        )
    }

    /// Inspection helper for regression tests verifying memory-warning eviction.
    public var cachedMemoryByteCountForTesting: Int {
        cacheKeysLock.lock()
        let keys = trackedCacheKeys
        cacheKeysLock.unlock()
        var total = 0
        for key in keys {
            if let entry = cgCache.object(forKey: key as NSString) {
                total += entry.image.bytesPerRow * entry.image.height
            }
        }
        return total
    }

    /// Applies `NSURLIsExcludedFromBackupKey = true` explicitly to the local working-asset directory or file.
    @discardableResult
    public static func applyBackupExclusionPolicy(to url: URL) -> Bool {
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = backupPolicy.excludesWorkingCopiesFromSystemBackup
        do {
            try mutableURL.setResourceValues(values)
            return true
        } catch {
            return false
        }
    }

    /// Live readback of whether the local working-copy directory is marked `isExcludedFromBackup`.
    public var isWorkingDirectoryExcludedFromBackup: Bool {
        let values = try? baseDirectory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        return values?.isExcludedFromBackup ?? false
    }

    /// Live readback of whether a specific registered working-copy file is marked `isExcludedFromBackup`.
    /// Self-heals legacy pre-upgrade working files residing inside an excluded working directory.
    public func isAssetExcludedFromBackup(for assetToken: String) -> Bool {
        lock.lock()
        let url = tokenToFileURL[assetToken]
        lock.unlock()
        guard let url else { return false }
        let values = try? url.resourceValues(forKeys: [.isExcludedFromBackupKey])
        if values?.isExcludedFromBackup == true {
            return true
        }
        if Self.backupPolicy.excludesWorkingCopiesFromSystemBackup && isWorkingDirectoryExcludedFromBackup {
            _ = Self.applyBackupExclusionPolicy(to: url)
            let refreshed = try? url.resourceValues(forKeys: [.isExcludedFromBackupKey])
            return refreshed?.isExcludedFromBackup ?? true
        }
        return false
    }

    // MARK: - Built-in Sample Resolution

    public func builtInSampleURL(for assetToken: String) -> URL? {
        guard let resourceName = Self.builtInSampleMap[assetToken] else { return nil }
        return Bundle.module.url(forResource: resourceName, withExtension: "jpg")
    }

    public func builtInCuratedSampleTokens() -> [String] {
        [
            "asset://kyoto_citywalk_01/kyoto_alley_hero",
            "asset://kyoto_citywalk_01/museum_concrete_sky",
            "asset://kyoto_citywalk_01/cafe_travertine_sun",
            "asset://kyoto_citywalk_01/riverside_portrait",
            "asset://kyoto_citywalk_01/matcha_wagashi_counter",
            "asset://kyoto_citywalk_01/bamboo_plaster_wall",
            "asset://kyoto_citywalk_01/dusk_tram_bridge",
            "asset://kyoto_citywalk_01/lantern_rain_night",
            "asset://kyoto_citywalk_01/rain_window_bokeh",
        ]
    }

    public func builtInCulledSampleTokens() -> [String] {
        [
            "asset://kyoto_citywalk_01/cull_cafe_motion_blur",
            "asset://kyoto_citywalk_01/cull_alley_burst_dup",
            "asset://kyoto_citywalk_01/cull_museum_burst_dup",
        ]
    }

    public func allBuiltInSampleTokens() -> [String] {
        builtInCuratedSampleTokens() + builtInCulledSampleTokens()
    }

    // MARK: - Stable Streaming Asset Registration (SHA-256 Dedup + 2048px Display P3 Working Copy + Atomic Batch Registry)

    public static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Streams file contents in 256 KB chunks to compute SHA-256 without loading 48MP originals into heap memory.
    public static func sha256Hex(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk: Data? = autoreleasepool {
                try? handle.read(upToCount: 256 * 1024)
            }
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Local-only authentic EXIF optical readout (35mm focal length & aperture; never fabricated or sent outbound).
    public struct AuthenticCameraOptics: Sendable, Equatable {
        public let focalLengthMm: Double?
        public let aperture: Double?

        public var isEmpty: Bool { focalLengthMm == nil && aperture == nil }

        public init(focalLengthMm: Double?, aperture: Double?) {
            self.focalLengthMm = focalLengthMm
            self.aperture = aperture
        }
    }

    private static func extractCameraOptics(from source: CGImageSource) -> AuthenticCameraOptics {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        else {
            return AuthenticCameraOptics(focalLengthMm: nil, aperture: nil)
        }
        let fl35 = (exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? NSNumber)?.doubleValue
        let flRaw = (exif[kCGImagePropertyExifFocalLength] as? NSNumber)?.doubleValue
        let focal: Double? = {
            if let v = fl35, v >= 8 && v <= 1200 { return v }
            if let v = flRaw, v >= 8 && v <= 1200 { return v }
            return nil
        }()
        let fNum = (exif[kCGImagePropertyExifFNumber] as? NSNumber)?.doubleValue
        let aperture: Double? = (fNum.map { $0 >= 0.7 && $0 <= 64.0 } == true) ? fNum : nil
        return AuthenticCameraOptics(focalLengthMm: focal, aperture: aperture)
    }

    public static func extractCameraOptics(from url: URL) -> AuthenticCameraOptics {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return AuthenticCameraOptics(focalLengthMm: nil, aperture: nil)
        }
        return extractCameraOptics(from: source)
    }

    public static func extractCameraOptics(from data: Data) -> AuthenticCameraOptics {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return AuthenticCameraOptics(focalLengthMm: nil, aperture: nil)
        }
        return extractCameraOptics(from: source)
    }

    public func authenticCameraOptics(for assetToken: String) -> AuthenticCameraOptics {
        guard let url = fileURL(for: assetToken) else {
            return AuthenticCameraOptics(focalLengthMm: nil, aperture: nil)
        }
        return Self.extractCameraOptics(from: url)
    }

    /// Extracts authentic EXIF DateTimeOriginal directly from an image file URL via ImageIO without full decode.
    private static func extractCaptureDate(fromFileAt url: URL) -> Date? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let raw = exif[kCGImagePropertyExifDateTimeOriginal] as? String
        else {
            return nil
        }
        let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String
        return parseExifDateString(raw, offset: offset)
    }

    /// Streams an imported photo file directly from disk via `CGImageSourceCreateWithURL` into a <=2048px
    /// Display P3 JPEG working copy, avoiding full-resolution `Data` allocation for 48MP HEIC/ProRAW photos.
    public func registerStreamingImageFile(
        at sourceURL: URL,
        tripId: String = "local_roll_01",
        deduplicateByContentHash: Bool = true,
        commitRegistryImmediately: Bool = false,
        maxWorkingPixelSize: Int = AssetRenderTier.export.rawValue,
        previewMaxPixelSize: Int = 384,
        onPreviewReady: (@Sendable (CGImage) -> Void)? = nil
    ) throws -> StreamingRegistrationResult {
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw AssetStoreError.decodeFailed
        }
        let safeTrip = sanitizeIdentifier(tripId, fallback: "local_roll_01")
        let contentHash = try Self.sha256Hex(ofFileAt: sourceURL)
        let dedupKey = "\(safeTrip)|\(contentHash)"

        if deduplicateByContentHash {
            lock.lock()
            let existing: (token: String, url: URL)? = {
                if let existingToken = sha256ToToken[dedupKey],
                   let existingURL = tokenToFileURL[existingToken],
                   FileManager.default.fileExists(atPath: existingURL.path)
                {
                    return (existingToken, existingURL)
                }
                return nil
            }()
            lock.unlock()

            if let existing {
                if let onPreviewReady,
                   let thumb = Self.downsampleImage(at: existing.url, maxPixelSize: previewMaxPixelSize)
                {
                    onPreviewReady(thumb)
                }
                return StreamingRegistrationResult(
                    token: existing.token,
                    deduplicated: true,
                    contentHash: contentHash
                )
            }
        }

        let exifDate = Self.extractCaptureDate(fromFileAt: sourceURL)
        let exifOptics = Self.extractCameraOptics(from: sourceURL)

        let workingBytes: Data = try autoreleasepool {
            guard let workingCG = Self.downsampleImage(at: sourceURL, maxPixelSize: maxWorkingPixelSize) else {
                throw AssetStoreError.decodeFailed
            }
            if let onPreviewReady,
               let previewCG = Self.scaleDownCGImage(workingCG, maxPixelSize: previewMaxPixelSize)
            {
                onPreviewReady(previewCG)
            }
            return try Self.encodeDisplayP3WorkingJPEG(from: workingCG, captureDate: exifDate, optics: exifOptics)
        }

        return try finalizeWorkingCopyRegistration(
            workingBytes: workingBytes,
            safeTrip: safeTrip,
            contentHash: contentHash,
            dedupKey: dedupKey,
            exifDate: exifDate,
            deduplicateByContentHash: deduplicateByContentHash,
            commitRegistryImmediately: commitRegistryImmediately
        )
    }

    private func finalizeWorkingCopyRegistration(
        workingBytes: Data,
        safeTrip: String,
        contentHash: String,
        dedupKey: String,
        exifDate: Date?,
        deduplicateByContentHash: Bool,
        commitRegistryImmediately: Bool
    ) throws -> StreamingRegistrationResult {
        lock.lock()
        if deduplicateByContentHash,
           let existingToken = sha256ToToken[dedupKey],
           let existingURL = tokenToFileURL[existingToken],
           FileManager.default.fileExists(atPath: existingURL.path)
        {
            lock.unlock()
            return StreamingRegistrationResult(
                token: existingToken,
                deduplicated: true,
                contentHash: contentHash
            )
        }
        let seq = nextSequenceNumber
        nextSequenceNumber += 1
        let frameId = String(format: "frame_%04d", seq)
        let token = "asset://\(safeTrip)/\(frameId)"
        let fileURL = baseDirectory.appendingPathComponent("\(safeTrip)_\(frameId).jpg")
        lock.unlock()

        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        Self.applyBackupExclusionPolicy(to: baseDirectory)
        try workingBytes.write(to: fileURL, options: [.atomic])
        Self.applyBackupExclusionPolicy(to: fileURL)

        lock.lock()
        if deduplicateByContentHash,
           let existingToken = sha256ToToken[dedupKey],
           let existingURL = tokenToFileURL[existingToken],
           FileManager.default.fileExists(atPath: existingURL.path)
        {
            lock.unlock()
            try? FileManager.default.removeItem(at: fileURL)
            return StreamingRegistrationResult(
                token: existingToken,
                deduplicated: true,
                contentHash: contentHash
            )
        }

        tokenToFileURL[token] = fileURL
        sha256ToToken[dedupKey] = token
        if let exifDate {
            captureTimestamps[token] = exifDate.timeIntervalSince1970
        }
        registryDirty = true
        invalidateCachedImages(for: [token])
        do {
            if commitRegistryImmediately {
                try saveRegistryToDiskLocked()
            }
            lock.unlock()
        } catch {
            lock.unlock()
            throw error
        }

        return StreamingRegistrationResult(
            token: token,
            deduplicated: false,
            contentHash: contentHash
        )
    }

    /// Summary of temporary disk cleanup across `FolioZeroExports` and `FolioZeroImportStaging`.
    public struct TemporaryDiskCleanupReport: Equatable, Sendable {
        public let removedExportEntries: Int
        public let removedStagingEntries: Int
        public let remainingExportBytes: Int64

        public init(
            removedExportEntries: Int,
            removedStagingEntries: Int,
            remainingExportBytes: Int64
        ) {
            self.removedExportEntries = removedExportEntries
            self.removedStagingEntries = removedStagingEntries
            self.remainingExportBytes = remainingExportBytes
        }
    }

    public static let defaultExportTempMaxAge: TimeInterval = 6 * 3600
    public static let defaultExportTempMaxBytes: Int64 = 180 * 1024 * 1024
    public static let defaultImportStagingMaxAge: TimeInterval = 30 * 60
    public static let defaultExportRecentWriteGraceInterval: TimeInterval = 60

    private static let exportLeaseLock = NSLock()
    private static var activeExportLeaseCounts: [String: Int] = [:]

    /// Canonical filesystem path representation shared by export leases and temporary disk cleanup.
    public static func normalizedExportLeasePath(for url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// Retains a ref-counted lease protecting the given export file/directory URLs from background TTL/LRU cleanup.
    public static func retainExportLease(for urls: [URL]) {
        guard !urls.isEmpty else { return }
        let paths = urls.map { normalizedExportLeasePath(for: $0) }
        exportLeaseLock.lock()
        for path in paths {
            activeExportLeaseCounts[path, default: 0] += 1
        }
        exportLeaseLock.unlock()
    }

    public static func retainExportLease(for url: URL) {
        retainExportLease(for: [url])
    }

    /// Releases a previously retained export lease; the path becomes eligible for LRU cleanup once refcount hits 0.
    public static func releaseExportLease(for urls: [URL]) {
        guard !urls.isEmpty else { return }
        let paths = urls.map { normalizedExportLeasePath(for: $0) }
        exportLeaseLock.lock()
        for path in paths {
            guard let current = activeExportLeaseCounts[path] else { continue }
            if current <= 1 {
                activeExportLeaseCounts.removeValue(forKey: path)
            } else {
                activeExportLeaseCounts[path] = current - 1
            }
        }
        exportLeaseLock.unlock()
    }

    public static func releaseExportLease(for url: URL) {
        releaseExportLease(for: [url])
    }

    /// Snapshot of all currently leased export paths (checked dynamically before each eviction).
    public static func activeLeasedExportPaths() -> Set<String> {
        exportLeaseLock.lock()
        let snapshot = Set(activeExportLeaseCounts.keys)
        exportLeaseLock.unlock()
        return snapshot
    }

    /// Test-only helper to guarantee clean lease state between isolated test cases.
    internal static func resetExportLeasesForTesting() {
        exportLeaseLock.lock()
        activeExportLeaseCounts.removeAll()
        exportLeaseLock.unlock()
    }

    /// Leak-safe RAII lease holder for UI stages/root containers: automatically releases all retained export URLs on `deinit`.
    public final class FolioExportLeaseHandle: @unchecked Sendable {
        private let lock = NSLock()
        private var leasedURLsByPath: [String: URL] = [:]

        public init() {}

        public func retain(_ urls: [URL]) {
            guard !urls.isEmpty else { return }
            var newlyAdded: [URL] = []
            lock.lock()
            for url in urls {
                let path = LocalAssetStore.normalizedExportLeasePath(for: url)
                if leasedURLsByPath[path] == nil {
                    leasedURLsByPath[path] = url
                    newlyAdded.append(url)
                }
            }
            lock.unlock()
            if !newlyAdded.isEmpty {
                LocalAssetStore.retainExportLease(for: newlyAdded)
            }
        }

        public func replace(with urls: [URL]) {
            var nextByPath: [String: URL] = [:]
            for url in urls {
                nextByPath[LocalAssetStore.normalizedExportLeasePath(for: url)] = url
            }
            var toRetain: [URL] = []
            var toRelease: [URL] = []
            lock.lock()
            for (path, url) in nextByPath where leasedURLsByPath[path] == nil {
                toRetain.append(url)
            }
            for (path, url) in leasedURLsByPath where nextByPath[path] == nil {
                toRelease.append(url)
            }
            leasedURLsByPath = nextByPath
            lock.unlock()
            if !toRetain.isEmpty {
                LocalAssetStore.retainExportLease(for: toRetain)
            }
            if !toRelease.isEmpty {
                LocalAssetStore.releaseExportLease(for: toRelease)
            }
        }

        public func releaseAll() {
            lock.lock()
            let existing = Array(leasedURLsByPath.values)
            leasedURLsByPath.removeAll()
            lock.unlock()
            if !existing.isEmpty {
                LocalAssetStore.releaseExportLease(for: existing)
            }
        }

        deinit {
            releaseAll()
        }
    }

    /// Removes temporary export folders/files older than `olderThan` (default 6h) and/or exceeding `maxTotalBytes`
    /// (mtime LRU eviction) under `tmp/FolioZeroExports` while protecting active `protectedURLs`, live leases,
    /// and recently written directories within `recentWriteGraceInterval`.
    /// Returns the number of removed items.
    @discardableResult
    public static func cleanupStaleExportTempDirectories(
        olderThan age: TimeInterval = defaultExportTempMaxAge,
        baseDirectory: URL? = nil,
        maxTotalBytes: Int64? = nil,
        protectedURLs: Set<URL> = [],
        recentWriteGraceInterval: TimeInterval = defaultExportRecentWriteGraceInterval,
        now: Date = Date()
    ) -> Int {
        let root = baseDirectory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroExports", isDirectory: true)
        return cleanupTempDirectory(
            root: root,
            olderThan: age,
            maxTotalBytes: maxTotalBytes,
            protectedURLs: protectedURLs,
            recentWriteGraceInterval: recentWriteGraceInterval,
            now: now
        ).removedCount
    }

    /// Unified temporary disk guard managing `tmp/FolioZeroExports` (6h TTL + 180MB mtime LRU with live lease & 60s write-grace protection)
    /// and `tmp/FolioZeroImportStaging` (>30min orphan cleanup when not actively importing).
    @discardableResult
    public static func enforceTemporaryDiskBudget(
        exportsDirectory: URL? = nil,
        stagingDirectory: URL? = nil,
        exportMaxAge: TimeInterval = defaultExportTempMaxAge,
        exportMaxTotalBytes: Int64 = defaultExportTempMaxBytes,
        stagingMaxAge: TimeInterval = defaultImportStagingMaxAge,
        exportRecentWriteGraceInterval: TimeInterval = defaultExportRecentWriteGraceInterval,
        isImportInProgress: Bool = false,
        protectedURLs: Set<URL> = [],
        now: Date = Date()
    ) -> TemporaryDiskCleanupReport {
        let exportsRoot = exportsDirectory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroExports", isDirectory: true)
        let stagingRoot = stagingDirectory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZeroImportStaging", isDirectory: true)

        let exportSweep = cleanupTempDirectory(
            root: exportsRoot,
            olderThan: exportMaxAge,
            maxTotalBytes: max(0, exportMaxTotalBytes),
            protectedURLs: protectedURLs,
            recentWriteGraceInterval: max(0, exportRecentWriteGraceInterval),
            now: now
        )

        let stagingRemoved: Int
        if isImportInProgress {
            stagingRemoved = 0
        } else {
            stagingRemoved = cleanupTempDirectory(
                root: stagingRoot,
                olderThan: stagingMaxAge,
                maxTotalBytes: nil,
                protectedURLs: protectedURLs,
                recentWriteGraceInterval: 0,
                now: now
            ).removedCount
        }

        return TemporaryDiskCleanupReport(
            removedExportEntries: exportSweep.removedCount,
            removedStagingEntries: stagingRemoved,
            remainingExportBytes: exportSweep.remainingBytes
        )
    }

    /// Atomically verifies under `exportLeaseLock` that `itemURL` is neither statically protected nor leased
    /// and satisfies either the TTL `cutoff` or the `recentWriteGraceInterval` before executing `removeItem`,
    /// eliminating any TOCTOU race window between lease inspection and disk deletion.
    private static func atomicEvictIfUnprotected(
        itemURL: URL,
        fallbackStamp: Date,
        requireOlderThan cutoff: Date?,
        recentWriteGraceInterval: TimeInterval,
        staticProtectedPaths: [String],
        now: Date,
        fileManager fm: FileManager
    ) -> Bool {
        let itemPath = normalizedExportLeasePath(for: itemURL)
        if staticProtectedPaths.contains(where: { $0 == itemPath || $0.hasPrefix(itemPath + "/") }) {
            return false
        }
        exportLeaseLock.lock()
        defer { exportLeaseLock.unlock() }

        if activeExportLeaseCounts.keys.contains(where: { $0 == itemPath || $0.hasPrefix(itemPath + "/") }) {
            return false
        }
        let values = try? itemURL.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey])
        let latestStamp = values?.contentModificationDate ?? values?.creationDate ?? fallbackStamp
        if let cutoff {
            guard latestStamp < cutoff else { return false }
        } else if recentWriteGraceInterval > 0 {
            guard now.timeIntervalSince(latestStamp) >= recentWriteGraceInterval else { return false }
        }
        do {
            try fm.removeItem(at: itemURL)
            return true
        } catch {
            return false
        }
    }

    private static func cleanupTempDirectory(
        root: URL,
        olderThan age: TimeInterval,
        maxTotalBytes: Int64?,
        protectedURLs: Set<URL>,
        recentWriteGraceInterval: TimeInterval,
        now: Date
    ) -> (removedCount: Int, remainingBytes: Int64) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey, .creationDateKey, .fileSizeKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return (0, 0)
        }

        let staticProtectedPaths: [String] = protectedURLs.map { normalizedExportLeasePath(for: $0) }
        func isStaticProtected(_ itemURL: URL) -> Bool {
            let itemPath = normalizedExportLeasePath(for: itemURL)
            return staticProtectedPaths.contains(where: { $0 == itemPath || $0.hasPrefix(itemPath + "/") })
        }

        struct TempEntry {
            let url: URL
            let stamp: Date
            let byteSize: Int64
            let staticProtected: Bool
        }

        let cutoff = now.addingTimeInterval(-max(0, age))
        var removedCount = 0
        var surviving: [TempEntry] = []
        var totalSurvivingBytes: Int64 = 0

        for itemURL in entries {
            let values = try? itemURL.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey])
            let stamp = values?.contentModificationDate ?? values?.creationDate ?? .distantFuture
            let staticProtected = isStaticProtected(itemURL)
            if !staticProtected && stamp < cutoff {
                if atomicEvictIfUnprotected(
                    itemURL: itemURL,
                    fallbackStamp: stamp,
                    requireOlderThan: cutoff,
                    recentWriteGraceInterval: 0,
                    staticProtectedPaths: staticProtectedPaths,
                    now: now,
                    fileManager: fm
                ) {
                    removedCount += 1
                    continue
                }
            }
            let size = directoryOrFileByteSize(at: itemURL, fileManager: fm)
            surviving.append(TempEntry(url: itemURL, stamp: stamp, byteSize: size, staticProtected: staticProtected))
            totalSurvivingBytes += size
        }

        if let maxTotalBytes, totalSurvivingBytes > maxTotalBytes {
            let evictable = surviving
                .filter { !$0.staticProtected }
                .sorted { $0.stamp < $1.stamp }
            for entry in evictable {
                guard totalSurvivingBytes > maxTotalBytes else { break }
                if atomicEvictIfUnprotected(
                    itemURL: entry.url,
                    fallbackStamp: entry.stamp,
                    requireOlderThan: nil,
                    recentWriteGraceInterval: recentWriteGraceInterval,
                    staticProtectedPaths: staticProtectedPaths,
                    now: now,
                    fileManager: fm
                ) {
                    removedCount += 1
                    totalSurvivingBytes = max(0, totalSurvivingBytes - entry.byteSize)
                }
            }
        }

        return (removedCount, totalSurvivingBytes)
    }

    private static func directoryOrFileByteSize(at url: URL, fileManager: FileManager) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .isDirectoryKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return 0 }
        if values.isDirectory == true {
            var sum: Int64 = 0
            if let enumerator = fileManager.enumerator(
                at: url,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) {
                for case let childURL as URL in enumerator {
                    if let childVals = try? childURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                       childVals.isRegularFile == true,
                       let size = childVals.fileSize
                    {
                        sum += Int64(size)
                    }
                }
            }
            return sum
        }
        return Int64(values.fileSize ?? 0)
    }

    /// Streams a single imported photo to disk as a <=2048px Display P3 JPEG working copy,
    /// deduplicating by SHA-256 content hash within the target project scope.
    /// Set `commitRegistryImmediately = false` during batch imports and call `commitRegistry()` once at the end.
    /// When `onPreviewReady` is supplied, emits a <=`previewMaxPixelSize` (default 384px) CGImage directly from
    /// the oriented 2048px working bitmap BEFORE JPEG encoding starts, cutting first-frame display latency dramatically.
    public func registerStreamingImageData(
        _ data: Data,
        tripId: String = "local_roll_01",
        deduplicateByContentHash: Bool = true,
        commitRegistryImmediately: Bool = false,
        maxWorkingPixelSize: Int = AssetRenderTier.export.rawValue,
        previewMaxPixelSize: Int = 384,
        onPreviewReady: (@Sendable (CGImage) -> Void)? = nil
    ) throws -> StreamingRegistrationResult {
        guard !data.isEmpty else {
            throw AssetStoreError.decodeFailed
        }
        let safeTrip = sanitizeIdentifier(tripId, fallback: "local_roll_01")
        let contentHash = Self.sha256Hex(of: data)
        let dedupKey = "\(safeTrip)|\(contentHash)"

        if deduplicateByContentHash {
            lock.lock()
            let existing: (token: String, url: URL)? = {
                if let existingToken = sha256ToToken[dedupKey],
                   let existingURL = tokenToFileURL[existingToken],
                   FileManager.default.fileExists(atPath: existingURL.path)
                {
                    return (existingToken, existingURL)
                }
                return nil
            }()
            lock.unlock()

            if let existing {
                if let onPreviewReady,
                   let thumb = Self.downsampleImage(at: existing.url, maxPixelSize: previewMaxPixelSize)
                {
                    onPreviewReady(thumb)
                }
                return StreamingRegistrationResult(
                    token: existing.token,
                    deduplicated: true,
                    contentHash: contentHash
                )
            }
        }

        // Extract authentic EXIF capture date & optics before transcoding working copy
        let exifDate = Self.extractCaptureDate(from: data)
        let exifOptics = Self.extractCameraOptics(from: data)

        // Downsample -> immediately emit 384px preview from oriented workingCG -> re-encode 2048px Display P3 JPEG
        let workingBytes: Data = try autoreleasepool {
            guard let workingCG = Self.downsampleImage(data: data, maxPixelSize: maxWorkingPixelSize) else {
                throw AssetStoreError.decodeFailed
            }
            if let onPreviewReady,
               let previewCG = Self.scaleDownCGImage(workingCG, maxPixelSize: previewMaxPixelSize)
            {
                onPreviewReady(previewCG)
            }
            return try Self.encodeDisplayP3WorkingJPEG(from: workingCG, captureDate: exifDate, optics: exifOptics)
        }

        lock.lock()
        // Re-check dedup inside registration lock to guarantee no duplicate insertion even under concurrent callers
        if deduplicateByContentHash,
           let existingToken = sha256ToToken[dedupKey],
           let existingURL = tokenToFileURL[existingToken],
           FileManager.default.fileExists(atPath: existingURL.path)
        {
            lock.unlock()
            return StreamingRegistrationResult(
                token: existingToken,
                deduplicated: true,
                contentHash: contentHash
            )
        }
        let seq = nextSequenceNumber
        nextSequenceNumber += 1
        let frameId = String(format: "frame_%04d", seq)
        let token = "asset://\(safeTrip)/\(frameId)"
        let fileURL = baseDirectory.appendingPathComponent("\(safeTrip)_\(frameId).jpg")
        lock.unlock()

        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        Self.applyBackupExclusionPolicy(to: baseDirectory)
        try workingBytes.write(to: fileURL, options: [.atomic])
        Self.applyBackupExclusionPolicy(to: fileURL)

        var duplicateFileToDelete: URL?
        lock.lock()
        if deduplicateByContentHash,
           let existingToken = sha256ToToken[dedupKey],
           let existingURL = tokenToFileURL[existingToken],
           FileManager.default.fileExists(atPath: existingURL.path)
        {
            lock.unlock()
            duplicateFileToDelete = fileURL
            if let duplicateFileToDelete {
                try? FileManager.default.removeItem(at: duplicateFileToDelete)
            }
            return StreamingRegistrationResult(
                token: existingToken,
                deduplicated: true,
                contentHash: contentHash
            )
        }

        tokenToFileURL[token] = fileURL
        sha256ToToken[dedupKey] = token
        if let exifDate {
            captureTimestamps[token] = exifDate.timeIntervalSince1970
        }
        registryDirty = true
        invalidateCachedImages(for: [token])
        do {
            if commitRegistryImmediately {
                try saveRegistryToDiskLocked()
            }
            lock.unlock()
        } catch {
            lock.unlock()
            throw error
        }

        return StreamingRegistrationResult(
            token: token,
            deduplicated: false,
            contentHash: contentHash
        )
    }

    /// Atomically commits pending registry changes once for an entire batch (tmp file -> atomic replace).
    /// Throws on disk failure instead of swallowing errors.
    public func commitRegistry() throws {
        lock.lock()
        defer { lock.unlock() }
        guard registryDirty else { return }
        try saveRegistryToDiskLocked()
    }

    public func registerImportedImageData(
        _ data: Data,
        tripId: String = "local_roll_01",
        fileExtension: String = "jpg"
    ) throws -> String {
        _ = fileExtension
        let result = try registerStreamingImageData(
            data,
            tripId: tripId,
            deduplicateByContentHash: false,
            commitRegistryImmediately: true
        )
        return result.token
    }

    public func fileURL(for assetToken: String) -> URL? {
        if let builtIn = builtInSampleURL(for: assetToken) {
            return builtIn
        }
        lock.lock()
        defer { lock.unlock() }
        if let url = tokenToFileURL[assetToken], FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        return nil
    }

    public func hasAsset(for assetToken: String) -> Bool {
        fileURL(for: assetToken) != nil
    }

    /// Returns the registered SHA-256 content hash for an imported token when available (for render cache isolation).
    public func contentHash(for assetToken: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        for (dedupKey, token) in sha256ToToken where token == assetToken {
            if let sep = dedupKey.lastIndex(of: "|") {
                return String(dedupKey[dedupKey.index(after: sep)...])
            }
        }
        return nil
    }

    /// Returns an authentic EXIF DateTimeOriginal timestamp only (never falls back to file modification time).
    public func authenticCaptureDate(for assetToken: String) -> Date? {
        guard let url = fileURL(for: assetToken),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let raw = exif[kCGImagePropertyExifDateTimeOriginal] as? String
        else {
            return nil
        }
        let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String
        return Self.parseExifDateString(raw, offset: offset)
    }

    public func removeRegisteredAsset(for assetToken: String) {
        removeRegisteredAssets(for: [assetToken], commitRegistry: true)
    }

    /// Removes a batch of registered assets in a single lock acquisition and commits the registry at most once,
    /// avoiding O(n^2) disk rewrites during import cancellation or project deletion.
    public func removeRegisteredAssets(for assetTokens: [String], commitRegistry: Bool = true) {
        let tokenSet = Set(assetTokens)
        guard !tokenSet.isEmpty else { return }

        var urlsToDelete: [URL] = []
        lock.lock()
        for token in tokenSet {
            if let url = tokenToFileURL.removeValue(forKey: token) {
                urlsToDelete.append(url)
            }
            captureTimestamps.removeValue(forKey: token)
        }
        if !urlsToDelete.isEmpty {
            sha256ToToken = sha256ToToken.filter { !tokenSet.contains($0.value) }
            registryDirty = true
            if commitRegistry {
                try? saveRegistryToDiskLocked()
            }
        }
        lock.unlock()

        invalidateCachedImages(for: Array(tokenSet))

        for url in urlsToDelete {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Scales an already-decoded, orientation-normalized CGImage down to `maxPixelSize` for instant preview display.
    public static func scaleDownCGImage(_ image: CGImage, maxPixelSize: Int) -> CGImage? {
        let srcW = image.width
        let srcH = image.height
        guard srcW > 0, srcH > 0, maxPixelSize > 0 else { return nil }
        let longest = max(srcW, srcH)
        if longest <= maxPixelSize {
            return image
        }
        let scale = CGFloat(maxPixelSize) / CGFloat(longest)
        let dstW = max(1, Int((CGFloat(srcW) * scale).rounded()))
        let dstH = max(1, Int((CGFloat(srcH) * scale).rounded()))
        let colorSpace = image.colorSpace ?? CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        return ctx.makeImage()
    }

    /// Encodes a downsampled CGImage into a high-quality Display P3 JPEG working copy, preserving authentic EXIF date & optics.
    private static func encodeDisplayP3WorkingJPEG(
        from image: CGImage,
        captureDate: Date?,
        optics: AuthenticCameraOptics = AuthenticCameraOptics(focalLengthMm: nil, aperture: nil)
    ) throws -> Data {
        let p3ColorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let outputImage: CGImage
        if image.colorSpace?.name == CGColorSpace.displayP3 {
            outputImage = image
        } else if let ctx = CGContext(
            data: nil,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: p3ColorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) {
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            outputImage = ctx.makeImage() ?? image
        } else {
            outputImage = image
        }

        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw AssetStoreError.workingCopyEncodingFailed
        }

        var props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.88,
        ]
        var exifDict: [CFString: Any] = [:]
        if let captureDate {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone.current
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
            exifDict[kCGImagePropertyExifDateTimeOriginal] = formatter.string(from: captureDate)
        }
        if let fl = optics.focalLengthMm {
            exifDict[kCGImagePropertyExifFocalLenIn35mmFilm] = Int(fl.rounded())
        }
        if let ap = optics.aperture {
            exifDict[kCGImagePropertyExifFNumber] = ap
        }
        if !exifDict.isEmpty {
            props[kCGImagePropertyExifDictionary] = exifDict
        }

        CGImageDestinationAddImage(dest, outputImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw AssetStoreError.workingCopyEncodingFailed
        }
        return mutableData as Data
    }

    /// Validates that raw image bytes can genuinely be decoded by ImageIO before committing registration.
    public static func canDecodeImageData(_ data: Data) -> Bool {
        guard !data.isEmpty else { return false }
        return downsampleImage(data: data, maxPixelSize: 64) != nil
    }

    /// Extracts true capture date from ImageIO EXIF (DateTimeOriginal / DateTimeDigitized / TIFF DateTime).
    /// Returns nil when EXIF date metadata is absent or malformed (never fabricates a date).
    public func captureDate(for assetToken: String) -> Date? {
        lock.lock()
        if let cached = captureTimestamps[assetToken] {
            lock.unlock()
            return Date(timeIntervalSince1970: cached)
        }
        lock.unlock()
        guard let url = fileURL(for: assetToken) else { return nil }
        return Self.extractCaptureDate(from: url)
    }

    public static func extractCaptureDate(from url: URL) -> Date? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return extractCaptureDate(from: source)
    }

    public static func extractCaptureDate(from data: Data) -> Date? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return extractCaptureDate(from: source)
    }

    private static func extractCaptureDate(from source: CGImageSource) -> Date? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return nil
        }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]

        let candidates: [(raw: String?, offset: String?)] = [
            (
                exif?[kCGImagePropertyExifDateTimeOriginal] as? String,
                exif?[kCGImagePropertyExifOffsetTimeOriginal] as? String
            ),
            (
                exif?[kCGImagePropertyExifDateTimeDigitized] as? String,
                exif?[kCGImagePropertyExifOffsetTimeDigitized] as? String
            ),
            (
                tiff?[kCGImagePropertyTIFFDateTime] as? String,
                exif?[kCGImagePropertyExifOffsetTime] as? String
            ),
        ]

        for entry in candidates {
            if let raw = entry.raw, let parsed = parseExifDateString(raw, offset: entry.offset) {
                return parsed
            }
        }
        return nil
    }

    public static func parseExifDateString(_ raw: String, offset: String? = nil) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("0000") else { return nil }

        let tz: TimeZone = {
            if let offset = offset?.trimmingCharacters(in: .whitespacesAndNewlines),
               let parsedTZ = parseTimeZoneOffset(offset)
            {
                return parsedTZ
            }
            return TimeZone.current
        }()

        let formats = [
            "yyyy:MM:dd HH:mm:ss",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy:MM:dd HH:mm:ss.SSS",
        ]
        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = tz
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) {
                return date
            }
        }
        return nil
    }

    private static func parseTimeZoneOffset(_ offset: String) -> TimeZone? {
        if offset == "Z" || offset == "z" { return TimeZone(secondsFromGMT: 0) }
        guard offset.count == 6 else { return nil }
        let sign: Int
        if offset.hasPrefix("+") {
            sign = 1
        } else if offset.hasPrefix("-") {
            sign = -1
        } else {
            return nil
        }
        let parts = offset.dropFirst().split(separator: ":")
        guard parts.count == 2,
              let hours = Int(parts[0]),
              let minutes = Int(parts[1]),
              hours >= 0, hours <= 14,
              minutes >= 0, minutes < 60
        else {
            return nil
        }
        return TimeZone(secondsFromGMT: sign * (hours * 3600 + minutes * 60))
    }

    public func pixelDimensions(for assetToken: String) -> CGSize? {
        guard let url = fileURL(for: assetToken),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = props[kCGImagePropertyPixelHeight] as? CGFloat,
              width > 0, height > 0
        else {
            return nil
        }

        // Account for EXIF orientation 5...8 swapping width and height
        if let orientation = props[kCGImagePropertyOrientation] as? UInt32,
           (5...8).contains(orientation)
        {
            return CGSize(width: height, height: width)
        }
        return CGSize(width: width, height: height)
    }

    // MARK: - ImageIO Downsampling Pipeline (512px / 1024px / 2048px)

    public func loadDownsampledCGImage(
        for assetToken: String,
        tier: AssetRenderTier,
        cacheResult: Bool = true
    ) -> CGImage? {
        guard let url = fileURL(for: assetToken),
              let currentStamp = Self.fileStamp(for: url)
        else {
            invalidateCachedImages(for: [assetToken])
            return nil
        }

        let cacheKey = "\(assetToken)#\(tier.rawValue)" as NSString
        if cacheResult,
           let cached = cgCache.object(forKey: cacheKey),
           cached.matches(path: url.path, stamp: currentStamp)
        {
            return cached.image
        }

        guard Self.hasCompleteImageContainer(at: url, fileSize: currentStamp.size),
              let image = Self.downsampleImage(at: url, maxPixelSize: tier.rawValue)
        else {
            invalidateCachedImages(for: [assetToken])
            return nil
        }

        if cacheResult {
            let estimatedCost = image.bytesPerRow * image.height
            cgCache.setObject(
                CachedCGImageEntry(image: image, path: url.path, stamp: currentStamp),
                forKey: cacheKey,
                cost: estimatedCost
            )
            cacheKeysLock.lock()
            trackedCacheKeys.insert(cacheKey as String)
            cacheKeysLock.unlock()
        }
        return image
    }

    /// Computes dynamic working/export maxPixelSize so ultra-wide or ultra-tall panoramas (aspect > 2.2)
    /// preserve a print-grade >= 1600px short edge (capped by <= 12MP total pixel area & <= 8192px long edge),
    /// while normal aspect ratios stay bounded at `baseMaxPixelSize` (2048px) and extreme strips never collapse to 0px.
    public static func resolvedWorkingMaxPixelSize(
        width: CGFloat,
        height: CGFloat,
        baseMaxPixelSize: Int
    ) -> Int {
        let longSide = max(1, max(width, height))
        let shortSide = max(1, min(width, height))
        let aspectRatio = longSide / shortSide

        // Never allow short side to round to 0px on extreme strips (e.g. 1:70 screenshots)
        let minSafeLongEdge = min(Int(ceil(longSide)), min(8192, Int(ceil(2.0 * aspectRatio))))
        var target = max(baseMaxPixelSize, minSafeLongEdge)

        if baseMaxPixelSize >= AssetRenderTier.export.rawValue && aspectRatio > 2.2 {
            let desiredShortEdge = min(shortSide, 1600.0)
            let longForPrintShortEdge = Int(ceil(desiredShortEdge * aspectRatio))
            let areaCapLongEdge = Int(floor(sqrt(12_000_000.0 * aspectRatio)))
            let dynamicLong = min(8192, min(Int(ceil(longSide)), min(longForPrintShortEdge, areaCapLongEdge)))
            target = max(target, dynamicLong)
        }
        return max(1, min(Int(ceil(longSide)), target))
    }

    /// Lightweight integrity check verifying an asset exists on disk, has a valid unmodified file stamp,
    /// has a complete image container, and decodes real pixel data cleanly (aspect-safe ImageIO probe)
    /// without allocating a full 2048px bitmap into heap.
    public func canDecodeAsset(for assetToken: String) -> Bool {
        guard let url = fileURL(for: assetToken),
              let currentStamp = Self.fileStamp(for: url)
        else {
            invalidateCachedImages(for: [assetToken])
            return false
        }

        for tier in [AssetRenderTier.display, .export, .analysis] {
            let cacheKey = "\(assetToken)#\(tier.rawValue)" as NSString
            if let cached = cgCache.object(forKey: cacheKey),
               cached.matches(path: url.path, stamp: currentStamp)
            {
                return true
            }
        }

        guard Self.hasCompleteImageContainer(at: url, fileSize: currentStamp.size) else {
            invalidateCachedImages(for: [assetToken])
            return false
        }

        return autoreleasepool {
            let sourceOptions: [CFString: Any] = [
                kCGImageSourceShouldCache: false,
            ]
            guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary),
                  CGImageSourceGetCount(source) > 0,
                  CGImageSourceGetStatus(source) == .statusComplete,
                  CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
                  let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let pxW = props[kCGImagePropertyPixelWidth] as? CGFloat,
                  let pxH = props[kCGImagePropertyPixelHeight] as? CGFloat,
                  pxW > 0, pxH > 0
            else {
                invalidateCachedImages(for: [assetToken])
                return false
            }

            let longSide = max(pxW, pxH)
            let shortSide = max(1, min(pxW, pxH))
            let aspectRatio = longSide / shortSide
            let probeMaxPixel = min(Int(ceil(longSide)), min(4096, max(64, Int(ceil(4.0 * aspectRatio)))))

            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: probeMaxPixel,
            ]
            guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary),
                  thumb.width > 0, thumb.height > 0,
                  CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
            else {
                invalidateCachedImages(for: [assetToken])
                return false
            }
            return true
        }
    }

    private static func effectiveDownsamplePixelSize(for source: CGImageSource, requestedMaxPixelSize: Int) -> Int {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let pxW = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let pxH = props[kCGImagePropertyPixelHeight] as? CGFloat,
              pxW > 0, pxH > 0
        else {
            return requestedMaxPixelSize
        }
        return resolvedWorkingMaxPixelSize(width: pxW, height: pxH, baseMaxPixelSize: requestedMaxPixelSize)
    }

    public static func downsampleImage(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard let stamp = fileStamp(for: url),
              hasCompleteImageContainer(at: url, fileSize: stamp.size)
        else {
            return nil
        }
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              CGImageSourceGetStatus(source) == .statusComplete,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
        else {
            return nil
        }
        let effectiveMax = effectiveDownsamplePixelSize(for: source, requestedMaxPixelSize: maxPixelSize)
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: effectiveMax,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary),
              image.width > 0, image.height > 0,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
        else {
            return nil
        }
        return image
    }

    public static func downsampleImage(data: Data, maxPixelSize: Int) -> CGImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let effectiveMax = effectiveDownsamplePixelSize(for: source, requestedMaxPixelSize: maxPixelSize)
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: effectiveMax,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
    }

    #if canImport(UIKit)
    /// Pure in-memory `cgCache` lookup (zero disk I/O, zero ImageIO decode) for flicker-free synchronous SwiftUI cell rendering.
    public func cachedDisplayUIImage(for assetToken: String, tier: AssetRenderTier = .display) -> UIImage? {
        let cacheKey = "\(assetToken)#\(tier.rawValue)" as NSString
        guard let cached = cgCache.object(forKey: cacheKey) else { return nil }
        return UIImage(cgImage: cached.image)
    }

    public func loadDisplayUIImage(for assetToken: String, tier: AssetRenderTier = .display) -> UIImage? {
        guard let cg = loadDownsampledCGImage(for: assetToken, tier: tier) else { return nil }
        return UIImage(cgImage: cg)
    }
    #endif

    public func clearCache() {
        clearMemoryCache()
    }

    public func clearMemoryCache() {
        cgCache.removeAllObjects()
        cacheKeysLock.lock()
        trackedCacheKeys.removeAll()
        cacheKeysLock.unlock()
    }

    // MARK: - Persistence of Stable Token Registry (Atomic Tmp-Then-Replace, Throws on Failure)

    private struct RegistryFile: Codable {
        var nextSequenceNumber: Int
        var entries: [String: String] // token -> filename
        var sha256Entries: [String: String]? // "tripId|sha256" -> token
        var captureTimestamps: [String: TimeInterval]? // token -> unix timestamp
    }

    private func loadRegistryFromDisk() {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: counterFileURL),
              let decoded = try? JSONDecoder().decode(RegistryFile.self, from: data)
        else {
            return
        }
        nextSequenceNumber = max(1, decoded.nextSequenceNumber)
        for (token, fileName) in decoded.entries {
            let url = baseDirectory.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: url.path) {
                tokenToFileURL[token] = url
            }
        }
        if let hashes = decoded.sha256Entries {
            for (dedupKey, token) in hashes where tokenToFileURL[token] != nil {
                sha256ToToken[dedupKey] = token
            }
        }
        if let timestamps = decoded.captureTimestamps {
            for (token, ts) in timestamps where tokenToFileURL[token] != nil {
                captureTimestamps[token] = ts
            }
        }
    }

    private func saveRegistryToDiskLocked() throws {
        let entries = tokenToFileURL.mapValues { $0.lastPathComponent }
        let file = RegistryFile(
            nextSequenceNumber: nextSequenceNumber,
            entries: entries,
            sha256Entries: sha256ToToken,
            captureTimestamps: captureTimestamps
        )
        do {
            try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
            Self.applyBackupExclusionPolicy(to: baseDirectory)
            let data = try JSONEncoder().encode(file)
            let tmpURL = baseDirectory.appendingPathComponent("asset-registry.\(UUID().uuidString).tmp")
            try data.write(to: tmpURL, options: [.atomic])
            if FileManager.default.fileExists(atPath: counterFileURL.path) {
                _ = try FileManager.default.replaceItemAt(counterFileURL, withItemAt: tmpURL)
            } else {
                try FileManager.default.moveItem(at: tmpURL, to: counterFileURL)
            }
            Self.applyBackupExclusionPolicy(to: counterFileURL)
            registryDirty = false
            _registryWriteCount += 1
        } catch {
            throw AssetStoreError.registryPersistenceFailed(error.localizedDescription)
        }
    }

    private func sanitizeIdentifier(_ input: String, fallback: String) -> String {
        let lowered = input.lowercased()
        let allowed = lowered.filter { ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") || $0 == "_" || $0 == "-" }
        if allowed.count >= 3 && allowed.count <= 40 {
            return allowed
        }
        return fallback
    }
}
