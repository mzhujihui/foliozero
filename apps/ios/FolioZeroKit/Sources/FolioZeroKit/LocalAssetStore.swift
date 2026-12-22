import CoreGraphics
import Foundation
import ImageIO

#if canImport(UIKit)
import UIKit
#endif

/// Image resolution tier strictly enforced via ImageIO downsampling to prevent 48MP OOM.
public enum AssetRenderTier: Int, Sendable {
    case analysis = 512
    case display = 1024
    case export = 2048
}

/// Manages local-only photo assets, stable opaque asset:// tokens, and memory-safe ImageIO downsampling.
/// Raw bytes never leave this local store.
public final class LocalAssetStore: @unchecked Sendable {
    public static let shared = LocalAssetStore()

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
    private let cgCache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 64
        cache.totalCostLimit = 96 * 1024 * 1024 // 96 MB ceiling
        return cache
    }()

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
        loadRegistryFromDisk()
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

    // MARK: - Stable Asset Registration (Appending never resets or reuses old IDs)

    public func registerImportedImageData(
        _ data: Data,
        tripId: String = "local_roll_01",
        fileExtension: String = "jpg"
    ) throws -> String {
        let safeTrip = sanitizeIdentifier(tripId, fallback: "local_roll_01")
        let safeExt = fileExtension.lowercased().filter { $0.isLetter || $0.isNumber }
        let ext = safeExt.isEmpty ? "jpg" : safeExt

        lock.lock()
        let seq = nextSequenceNumber
        nextSequenceNumber += 1
        let frameId = String(format: "frame_%04d", seq)
        let token = "asset://\(safeTrip)/\(frameId)"
        let fileURL = baseDirectory.appendingPathComponent("\(safeTrip)_\(frameId).\(ext)")
        lock.unlock()

        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: [.atomic])

        lock.lock()
        tokenToFileURL[token] = fileURL
        saveRegistryToDiskLocked()
        lock.unlock()

        return token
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
        tier: AssetRenderTier
    ) -> CGImage? {
        let cacheKey = "\(assetToken)#\(tier.rawValue)" as NSString
        if let cached = cgCache.object(forKey: cacheKey) {
            return cached
        }
        guard let url = fileURL(for: assetToken) else {
            return nil
        }
        guard let image = Self.downsampleImage(at: url, maxPixelSize: tier.rawValue) else {
            return nil
        }
        let estimatedCost = image.bytesPerRow * image.height
        cgCache.setObject(image, forKey: cacheKey, cost: estimatedCost)
        return image
    }

    public static func downsampleImage(at url: URL, maxPixelSize: Int) -> CGImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
    }

    public static func downsampleImage(data: Data, maxPixelSize: Int) -> CGImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
    }

    #if canImport(UIKit)
    public func loadDisplayUIImage(for assetToken: String, tier: AssetRenderTier = .display) -> UIImage? {
        guard let cg = loadDownsampledCGImage(for: assetToken, tier: tier) else { return nil }
        return UIImage(cgImage: cg)
    }
    #endif

    public func clearCache() {
        cgCache.removeAllObjects()
    }

    // MARK: - Persistence of Stable Token Registry

    private struct RegistryFile: Codable {
        var nextSequenceNumber: Int
        var entries: [String: String] // token -> filename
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
    }

    private func saveRegistryToDiskLocked() {
        let entries = tokenToFileURL.mapValues { $0.lastPathComponent }
        let file = RegistryFile(nextSequenceNumber: nextSequenceNumber, entries: entries)
        if let data = try? JSONEncoder().encode(file) {
            try? data.write(to: counterFileURL, options: [.atomic])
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
