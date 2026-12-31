import CoreGraphics
import CoreText
import CryptoKit
import Foundation

#if canImport(UIKit)
import UIKit
#endif

// MARK: - Deterministic Output Identity (Zero Random Hasher, Shell-Theme-Agnostic)

/// Stable, deterministic SHA-256 content identity for a FolioZero artifact.
/// Shared identically across layout/deck pagination, page-count persistence, export/save guards,
/// quick-share validation, and bounded memory cover caching.
///
/// Guarantees:
/// - Never uses Swift's process-randomized `Hasher`.
/// - Sorts sets & dictionaries; preserves array ordering.
/// - Decoupled from app shell light/dark preference (`themePreference`), scroll offsets, and `updatedAt`.
/// - Captures asset content hash or on-disk file identity (size + mtime + inode), invalidating immediately
///   when any referenced asset is missing or replaced.
/// - Incorporates `renderVersion` and `ArtboardFontRegistry.fontGeneration` so font loads automatically roll generation.
public struct FolioOutputIdentity: Equatable, Hashable, Sendable {
    public static let currentRenderVersion: String = "wave2-v3"
    public static let defaultCoverEncodingVersion: Int = 1

    public let projectId: String
    public let projectRevision: UInt64
    public let publishMode: PublishMode
    /// Deterministic SHA-256 hex digest for layout, pagination, and export parity.
    public let layoutIdentity: String

    public init(
        projectId: String,
        projectRevision: UInt64,
        publishMode: PublishMode,
        layoutIdentity: String
    ) {
        self.projectId = projectId
        self.projectRevision = projectRevision
        self.publishMode = publishMode
        self.layoutIdentity = layoutIdentity
    }

    /// Derives a cover cache identity by mixing target max pixel edge and encoding version into `layoutIdentity`.
    public func coverIdentity(maxPixelEdge: Int = 600, encodingVersion: Int = defaultCoverEncodingVersion) -> String {
        let raw = "\(layoutIdentity)|cover_px=\(max(64, maxPixelEdge))|enc=\(encodingVersion)"
        return Self.sha256Hex(raw)
    }

    /// Derives a deterministic reveal-video cache identity mixing `layoutIdentity` with video export toggles
    /// (`includeMicroStamp`, `includePaperAudio`, duration, and dimensions) so toggling micro-stamp or sound
    /// immediately invalidates any cached MP4 and never serves a stale video.
    public func revealVideoIdentity(
        configuration: FolioRevealVideoExporter.ExportConfiguration = .standardVertical
    ) -> String {
        let raw = "\(layoutIdentity)|reveal_video_v2|\(configuration.optionsSignature)"
        return Self.sha256Hex(raw)
    }

    public func revealVideoIdentity(
        includeMicroStamp: Bool,
        includePaperAudio: Bool,
        durationSeconds: Double = FolioRevealVideoExporter.ExportConfiguration.standardVertical.durationSeconds
    ) -> String {
        revealVideoIdentity(
            configuration: FolioRevealVideoExporter.ExportConfiguration(
                durationSeconds: durationSeconds,
                includeMicroStamp: includeMicroStamp,
                includePaperAudio: includePaperAudio
            )
        )
    }

    /// Computes the deterministic output identity from an immutable `FolioSnapshot`.
    public static func compute(
        from snapshot: FolioSnapshot,
        modeOverride: PublishMode? = nil,
        assetStore: LocalAssetStore = .shared,
        fontGeneration: Int = ArtboardFontRegistry.fontGeneration,
        renderVersion: String = currentRenderVersion
    ) -> FolioOutputIdentity {
        let mode = modeOverride ?? snapshot.publishMode
        let draft = snapshot.resolvedArtboardDraft()
        let dna = snapshot.computedStyleDNA()

        let orderedFrames = resolvedActiveOrderedFrames(for: snapshot, mode: mode)

        var parts: [String] = []
        parts.reserveCapacity(32 + orderedFrames.count * 2)

        parts.append("rv=\(renderVersion)")
        parts.append("fg=\(fontGeneration)")
        parts.append("lang=\(FolioL10n.currentLanguage().rawValue)")
        parts.append("pid=\(snapshot.tripId)")
        parts.append("rev=\(snapshot.projectRevision)")
        parts.append("mode=\(mode.rawValue)")
        parts.append("arch=\(dna.archetype.rawValue)")
        parts.append("paper=\(dna.paperTheme.themeHash)")
        parts.append("nstyle=\(snapshot.narrativeStyle.rawValue)")
        parts.append("prefArch=\(snapshot.preferredAdaptiveArchetype?.rawValue ?? "")")
        parts.append("pinCover=\(snapshot.userLockedCoverToken ?? "")")
        parts.append("pinClose=\(snapshot.userLockedClosingToken ?? "")")
        parts.append("anchor=\(snapshot.narrativeAnchor ?? "")")

        // Artboard draft properties
        parts.append("layout=\(draft.layoutKind.rawValue)")
        parts.append("pack=\(draft.stylePack?.rawValue ?? "")")
        parts.append("tone=\(draft.toneVariantIndex)")
        parts.append("useCover=\(draft.useAsCarouselCover ? 1 : 0)")
        parts.append("cTitle=\(draft.customTitle ?? "")")
        parts.append("hTitle=\(draft.hideAutoTitle ? 1 : 0)")
        parts.append("cFoot=\(draft.customFootNote ?? "")")
        parts.append("cDed=\(draft.colophonDedication ?? "")")
        parts.append("cAuth=\(draft.colophonAuthor ?? "")")
        parts.append("lut=\(draft.filmLUTOverride?.rawValue ?? "")")
        if let scale = draft.filmIntensityScale {
            parts.append(String(format: "lutS=%.4f", scale))
        } else {
            parts.append("lutS=nil")
        }
        // Include resolved effective 33^3 LUT for Moments Grid & cross-mode parity
        let resolvedFilm = snapshot.resolvedEffectiveFilmSetting()
        parts.append("effLut=\(resolvedFilm.filmLUT.rawValue)|effPct=\(resolvedFilm.intensityPercent)")
        parts.append("qDate=\(draft.isQuartzDateImprintEnabled ? 1 : 0)")
        parts.append("density=\(draft.resolvedLayoutDensity.rawValue)")
        parts.append("vTitle=\(draft.isVerticalTitlePreferred ? 1 : 0)")
        parts.append("issue=\(snapshot.issueNumber ?? 0)")
        parts.append("selToks=\(draft.selectedTokens.joined(separator: ","))")

        // Sorted dictionaries: notes & framing overrides
        let notesJoined = draft.notesByAssetToken
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: ";")
        parts.append("notes=\(notesJoined)")

        let framingJoined = draft.photoFramingByToken
            .filter { $0.value.mode != .auto }
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.signature)" }
            .joined(separator: ";")
        parts.append("framing=\(framingJoined)")

        // Curated AI document / deck stable content fingerprint (JSONEncoder with .sortedKeys -> deterministic bytes)
        if let curatedDoc = snapshot.curatedArtboardDocument {
            parts.append("curDoc=\(stableEncodableDigest(curatedDoc))")
        } else {
            parts.append("curDoc=none")
        }
        if let curatedDeck = snapshot.curatedArtboardDeck {
            parts.append("curDeck=\(stableEncodableDigest(curatedDeck))")
        } else {
            parts.append("curDeck=none")
        }

        // For long-form zine, component tree order & hero title affect layout
        if mode == .longFormZine {
            let rootTitle = snapshot.components[snapshot.rootComponentId]?.props["title"]?.stringValue ?? snapshot.title
            parts.append("zineTitle=\(rootTitle)")
            let sortedCompIds = snapshot.components.keys.sorted()
            parts.append("comps=\(sortedCompIds.joined(separator: ","))")
        }

        // Ordered active photo list: token, grade, mono, capture date, saliency, and asset file fingerprint
        for frame in orderedFrames {
            let token = frame.assetToken
            let mono = snapshot.monochromeAssets.contains(token) ? 1 : 0
            let g = frame.manualGrade ?? .neutral
            let gradeStr = "\(g.tempDeltaK):\(Int((g.contrast * 1000).rounded())):\(Int((g.fade * 1000).rounded())):\(Int((g.grain * 1000).rounded())):\(Int(((g.exposureEv ?? 0) * 1000).rounded()))"
            let meta = snapshot.frameLocalMetadata[token]
            let dateStr: String = {
                if let meta, meta.hasReliableCaptureTime, let ts = meta.capturedTimestamp {
                    return String(Int(ts.rounded()))
                }
                return "none"
            }()
            let fp = assetFingerprint(for: token, assetStore: assetStore)
            let sal = frame.saliencyBox
            let salStr = String(format: "%.3f,%.3f,%.3f,%.3f", sal.x, sal.y, sal.width, sal.height)
            parts.append("f:\(token)|m=\(mono)|g=\(gradeStr)|dt=\(dateStr)|ar=\(String(format: "%.3f", frame.aspectRatio))|sal=\(salStr)|fp=\(fp)")
        }

        let canonical = parts.joined(separator: "\n")
        return FolioOutputIdentity(
            projectId: snapshot.tripId,
            projectRevision: snapshot.projectRevision,
            publishMode: mode,
            layoutIdentity: sha256Hex(canonical)
        )
    }

    /// Single source of truth for the active ordered frames of any publish mode.
    public static func resolvedActiveOrderedFrames(
        for snapshot: FolioSnapshot,
        mode: PublishMode? = nil
    ) -> [SemanticFrame] {
        let targetMode = mode ?? snapshot.publishMode
        switch targetMode {
        case .artboardPoster:
            return RealPhotoArtboardEngine.selectPosterFrames(
                from: snapshot,
                draft: snapshot.resolvedArtboardDraft()
            ).frames
        case .xiaohongshuCarousel:
            return RealPhotoArtboardEngine.resolvedCarouselFrames(for: snapshot)
        case .momentsGrid:
            return snapshot.plannedMomentsCells().map(\.frame)
        case .longFormZine:
            return snapshot.eligibleFrames
        }
    }

    /// Stable fingerprint for an asset token: prefers registered SHA-256 content hash,
    /// otherwise inspects on-disk file identity (size + mtime + inode), or `"missing"` if absent.
    public static func assetFingerprint(for token: String, assetStore: LocalAssetStore = .shared) -> String {
        if let hash = assetStore.contentHash(for: token), !hash.isEmpty {
            // Still confirm the underlying file exists on disk so deleted files immediately invalidate!
            guard assetStore.hasAsset(for: token) else {
                return "missing"
            }
            return "sha:\(hash)"
        }
        guard let url = assetStore.fileURL(for: token) else {
            return "missing"
        }
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            return "missing"
        }
        if let attrs = try? fm.attributesOfItem(atPath: url.path) {
            let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
            let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
            return "file:\(inode):\(size):\(Int((mtime * 1000).rounded()))"
        }
        return "exists:\(url.lastPathComponent)"
    }

    private static func stableEncodableDigest<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value) else {
            return "encode_err"
        }
        return sha256Hex(data)
    }

    public static func sha256Hex(_ string: String) -> String {
        sha256Hex(Data(string.utf8))
    }

    public static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

#if canImport(UIKit)

// MARK: - Bounded In-Memory Cover Cache (12 MiB Budget, Exact Identity Matching)

/// Bounded in-memory cover cache for instant gallery-wall handoff without raw-photo flash or stale covers.
/// Keyed strictly by `(projectId, coverIdentity)` and evicted by real decoded RGBA byte cost.
@MainActor
public final class FolioMemoryCoverCache {
    public static let shared = FolioMemoryCoverCache()

    public struct Entry {
        public let projectId: String
        public let coverIdentity: String
        public let layoutIdentity: String
        public let image: UIImage
        public let byteCost: Int
        public let resolvedPageCount: Int?
        public let isLongFormOverflow: Bool
        public var lastAccessedSequence: UInt64
    }

    public let maxByteBudget: Int
    private var entriesByProject: [String: Entry] = [:]
    private var accessSequence: UInt64 = 0
    private var memoryWarningObservers: [NSObjectProtocol] = []

    public init(maxByteBudget: Int = 12 * 1024 * 1024) {
        self.maxByteBudget = max(1 * 1024 * 1024, maxByteBudget)
        let onMemoryWarning: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evictAll()
            }
            Task {
                await FolioRenderScheduler.shared.pausePrefetch(reason: .memoryWarning)
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                await FolioRenderScheduler.shared.resumePrefetch(reason: .memoryWarning)
            }
        }
        self.memoryWarningObservers.append(
            NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: .main,
                using: onMemoryWarning
            )
        )
        self.memoryWarningObservers.append(
            NotificationCenter.default.addObserver(
                forName: .folioZeroMemoryWarning,
                object: nil,
                queue: .main,
                using: onMemoryWarning
            )
        )
    }

    deinit {
        for obs in memoryWarningObservers {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    /// Trims off-screen entries under soft pressure while preserving currently visible gallery cards.
    public func trimPreserving(projectIds: Set<String>) {
        guard totalByteCost > (maxByteBudget * 3) / 4 else { return }
        for key in Array(entriesByProject.keys) where !projectIds.contains(key) {
            entriesByProject.removeValue(forKey: key)
        }
    }

    public var totalByteCost: Int {
        entriesByProject.values.reduce(0) { $0 + $1.byteCost }
    }

    public var cachedProjectCount: Int {
        entriesByProject.count
    }

    /// Returns cached entry ONLY when `coverIdentity` matches exactly (never serves stale/wrong-mode covers).
    public func entry(forProjectId projectId: String, coverIdentity: String) -> Entry? {
        guard var existing = entriesByProject[projectId],
              existing.coverIdentity == coverIdentity
        else {
            return nil
        }
        accessSequence &+= 1
        existing.lastAccessedSequence = accessSequence
        entriesByProject[projectId] = existing
        return existing
    }

    public func store(
        image: UIImage,
        projectId: String,
        layoutIdentity: String,
        coverIdentity: String,
        resolvedPageCount: Int? = nil,
        isLongFormOverflow: Bool = false
    ) {
        let cost = Self.estimatedByteCost(for: image)
        accessSequence &+= 1
        entriesByProject[projectId] = Entry(
            projectId: projectId,
            coverIdentity: coverIdentity,
            layoutIdentity: layoutIdentity,
            image: image,
            byteCost: cost,
            resolvedPageCount: resolvedPageCount,
            isLongFormOverflow: isLongFormOverflow,
            lastAccessedSequence: accessSequence
        )
        enforceBudget(preservingProjectId: projectId)
    }

    public func invalidate(projectId: String) {
        entriesByProject.removeValue(forKey: projectId)
    }

    public func evictAll() {
        entriesByProject.removeAll()
    }

    private func enforceBudget(preservingProjectId: String) {
        while totalByteCost > maxByteBudget, entriesByProject.count > 1 {
            guard let victim = entriesByProject
                .filter({ $0.key != preservingProjectId })
                .min(by: { $0.value.lastAccessedSequence < $1.value.lastAccessedSequence })?
                .key
            else {
                break
            }
            entriesByProject.removeValue(forKey: victim)
        }
    }

    public static func estimatedByteCost(for image: UIImage) -> Int {
        if let cg = image.cgImage {
            return max(1, cg.bytesPerRow * cg.height)
        }
        let w = Int((image.size.width * image.scale).rounded())
        let h = Int((image.size.height * image.scale).rounded())
        return max(1, w * h * 4)
    }
}
#endif

// MARK: - 4-Mode Wall Cover Renderer (True Form Representation, Head-Only Long-Form Rendering)

public struct FolioWallCoverResult: Sendable {
    public let cgImage: CGImage?
    public let resolvedPageCount: Int?
    public let isLongFormOverflow: Bool
    public let layoutIdentity: String
    public let coverIdentity: String
}

/// Renders true gallery-wall covers (max 600px longest edge, 450×600 for 3:4) for all 4 publish modes:
/// - Artboard Poster: solved artboard paper (strict-first, never promoting unverified placeholder to real output)
/// - Multi-Page Deck: genuine page 1 + real page count (or legacy slide 1 honoring `useAsCarouselCover`)
/// - Moments Grid: small-canvas tile-by-tile composition with exact cells, order, row distribution, saliency crop, grade & paper theme
/// - Long-Form Zine: shared `PrintPlan` head-only rendering (hero + title + top composition; NEVER renders full tall poster first)
public enum FolioWallCoverRenderer {
    public static let coverWidth: Int = 450
    public static let coverHeight: Int = 600

    public static func renderCover(
        for snapshot: FolioSnapshot,
        maxPixelEdge: Int = 600,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) -> FolioWallCoverResult {
        let identity = FolioOutputIdentity.compute(from: snapshot, assetStore: assetStore)
        let coverId = identity.coverIdentity(maxPixelEdge: maxPixelEdge)
        let targetH = max(120, maxPixelEdge)
        let targetW = max(90, Int((Double(targetH) * 0.75).rounded()))

        switch snapshot.publishMode {
        case .artboardPoster:
            guard let output = RealPhotoArtboardEngine.buildArtboard(
                from: snapshot,
                assetStore: assetStore,
                imageProvider: imageProvider
            ) else {
                return FolioWallCoverResult(
                    cgImage: nil,
                    resolvedPageCount: nil,
                    isLongFormOverflow: false,
                    layoutIdentity: identity.layoutIdentity,
                    coverIdentity: coverId
                )
            }
            let scale = min(0.50, Double(targetW) / Double(RealPhotoArtboardEngine.canvasWidth))
            let (strictCG, _) = RealPhotoArtboardEngine.render(
                output: output,
                scale: scale,
                strict: true,
                preferAnalysisTier: true,
                assetStore: assetStore,
                imageProvider: imageProvider
            )
            return FolioWallCoverResult(
                cgImage: strictCG,
                resolvedPageCount: nil,
                isLongFormOverflow: false,
                layoutIdentity: identity.layoutIdentity,
                coverIdentity: coverId
            )

        case .xiaohongshuCarousel:
            let isNativeDeck = (snapshot.curatedArtboardDeck?.pages.isEmpty == false)
                || RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: snapshot)
            let scale = min(0.50, Double(targetW) / Double(RealPhotoArtboardEngine.canvasWidth))
            if isNativeDeck,
               let deckOutputs = RealPhotoArtboardEngine.buildDeckOutputs(
                   from: snapshot,
                   assetStore: assetStore,
                   imageProvider: imageProvider
               ),
               let firstPage = deckOutputs.first
            {
                let (strictCG, _) = RealPhotoArtboardEngine.render(
                    output: firstPage,
                    scale: scale,
                    strict: true,
                    preferAnalysisTier: true,
                    assetStore: assetStore,
                    imageProvider: imageProvider
                )
                return FolioWallCoverResult(
                    cgImage: strictCG,
                    resolvedPageCount: deckOutputs.count,
                    isLongFormOverflow: false,
                    layoutIdentity: identity.layoutIdentity,
                    coverIdentity: coverId
                )
            }
            // Legacy multi-page (<5 photos): honor cover override condition or render genuine slide 1
            let slides = snapshot.plannedCarouselSlides()
            let slideCount = slides.count > 0 ? slides.count : nil
            let useArtboardCover = snapshot.resolvedArtboardDraft().useAsCarouselCover && slides.count >= 2
            if useArtboardCover,
               let output = RealPhotoArtboardEngine.buildArtboard(
                   from: snapshot,
                   assetStore: assetStore,
                   imageProvider: imageProvider
               )
            {
                let (strictCG, _) = RealPhotoArtboardEngine.render(
                    output: output,
                    scale: scale,
                    strict: true,
                    preferAnalysisTier: true,
                    assetStore: assetStore,
                    imageProvider: imageProvider
                )
                return FolioWallCoverResult(
                    cgImage: strictCG,
                    resolvedPageCount: slideCount,
                    isLongFormOverflow: false,
                    layoutIdentity: identity.layoutIdentity,
                    coverIdentity: coverId
                )
            }
            if let firstSlide = slides.first {
                let dna = snapshot.computedStyleDNA()
                let activeFilm = snapshot.resolvedEffectiveFilmSetting()
                let activeFilmLUT: ArtboardFilmLUT? = activeFilm.intensityPercent > 0 ? activeFilm.filmLUT : nil
                let activeFilmScale = Double(activeFilm.intensityPercent) / 100.0
                let cg = renderLegacySlideCover(
                    slide: firstSlide,
                    dna: dna,
                    monochromeAssets: snapshot.monochromeAssets,
                    filmLUT: activeFilmLUT,
                    filmIntensityScale: activeFilmScale,
                    width: targetW,
                    height: targetH,
                    assetStore: assetStore,
                    imageProvider: imageProvider
                )
                return FolioWallCoverResult(
                    cgImage: cg,
                    resolvedPageCount: slideCount,
                    isLongFormOverflow: false,
                    layoutIdentity: identity.layoutIdentity,
                    coverIdentity: coverId
                )
            }
            return FolioWallCoverResult(
                cgImage: nil,
                resolvedPageCount: slideCount,
                isLongFormOverflow: false,
                layoutIdentity: identity.layoutIdentity,
                coverIdentity: coverId
            )

        case .momentsGrid:
            let cg = renderMomentsGridCover(
                from: snapshot,
                width: targetW,
                height: targetH,
                assetStore: assetStore,
                imageProvider: imageProvider
            )
            return FolioWallCoverResult(
                cgImage: cg,
                resolvedPageCount: nil,
                isLongFormOverflow: false,
                layoutIdentity: identity.layoutIdentity,
                coverIdentity: coverId
            )

        case .longFormZine:
            let (cg, isOverflow) = renderLongFormHeadCover(
                from: snapshot,
                width: targetW,
                height: targetH,
                assetStore: assetStore,
                imageProvider: imageProvider
            )
            return FolioWallCoverResult(
                cgImage: cg,
                resolvedPageCount: nil,
                isLongFormOverflow: isOverflow,
                layoutIdentity: identity.layoutIdentity,
                coverIdentity: coverId
            )
        }
    }

    // MARK: - Moments Grid Small-Canvas Cover (450×600, Tile-by-Tile, Solo Keeps Natural Aspect)

    private static func renderMomentsGridCover(
        from snapshot: FolioSnapshot,
        width: Int,
        height: Int,
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) -> CGImage? {
        let cells = snapshot.plannedMomentsCells()
        guard !cells.isEmpty else { return nil }
        let dna = snapshot.computedStyleDNA()
        let paper = dna.paperTheme
        let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let w = CGFloat(width)
        let h = CGFloat(height)
        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1, y: -1)

        // Paper backdrop
        ctx.setFillColor(cgColor(fromHex: paper.canvasHex))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        let pad = (w * 0.085).rounded()
        let contentW = w - pad * 2

        // Subtle header rule + title
        let headerY = pad
        ctx.setFillColor(cgColor(fromHex: paper.borderHex))
        ctx.fill(CGRect(x: pad, y: headerY, width: contentW, height: 1.0))

        let title = resolvedCoverTitle(from: snapshot)
        drawText(
            title,
            in: ctx,
            rect: CGRect(x: pad, y: headerY + 12, width: contentW, height: 32),
            fontSize: 20,
            colorHex: paper.primaryInkHex,
            bold: true
        )

        let gridTop = headerY + 56
        let gridAvailH = h - gridTop - pad - 24
        let activeFilm = snapshot.resolvedEffectiveFilmSetting()
        let activeFilmLUT: ArtboardFilmLUT? = activeFilm.intensityPercent > 0 ? activeFilm.filmLUT : nil
        let activeFilmScale = Double(activeFilm.intensityPercent) / 100.0

        if cells.count == 1, let solo = cells.first {
            guard let graded = loadGradedFrameCG(
                solo.frame,
                isMonochrome: snapshot.monochromeAssets.contains(solo.frame.assetToken),
                filmLUT: activeFilmLUT,
                filmIntensityScale: activeFilmScale,
                assetStore: assetStore,
                imageProvider: imageProvider
            ) else {
                return nil
            }
            let natRatio = CGFloat(graded.width) / max(1, CGFloat(graded.height))
            var drawW = contentW
            var drawH = drawW / max(0.45, min(2.2, natRatio))
            if drawH > gridAvailH {
                drawH = gridAvailH
                drawW = drawH * natRatio
            }
            let rect = CGRect(
                x: pad + (contentW - drawW) * 0.5,
                y: gridTop + (gridAvailH - drawH) * 0.5,
                width: drawW,
                height: drawH
            )
            drawAspectFill(graded, in: ctx, rect: rect, saliencyBox: solo.frame.saliencyBox)
        } else {
            let rows = MomentsGridLayoutSpec.rowDistribution(for: cells.count)
            let maxCols = max(1, rows.map(\.count).max() ?? 1)
            let gap: CGFloat = 6
            let cellSideW = floor((contentW - gap * CGFloat(maxCols - 1)) / CGFloat(maxCols))
            let cellSideH = floor((gridAvailH - gap * CGFloat(max(0, rows.count - 1))) / CGFloat(max(1, rows.count)))
            let side = max(24, min(cellSideW, cellSideH))
            let totalGridH = CGFloat(rows.count) * side + CGFloat(max(0, rows.count - 1)) * gap
            let originY = gridTop + max(0, (gridAvailH - totalGridH) * 0.5)

            for (rIdx, row) in rows.enumerated() {
                let rowW = CGFloat(row.count) * side + CGFloat(max(0, row.count - 1)) * gap
                let rowStartX = pad + (contentW - rowW) * 0.5
                for (cIdx, slotIdx) in row.enumerated() where slotIdx < cells.count {
                    let cell = cells[slotIdx]
                    guard let graded = loadGradedFrameCG(
                        cell.frame,
                        isMonochrome: snapshot.monochromeAssets.contains(cell.frame.assetToken),
                        filmLUT: activeFilmLUT,
                        filmIntensityScale: activeFilmScale,
                        assetStore: assetStore,
                        imageProvider: imageProvider
                    ) else {
                        return nil
                    }
                    let rect = CGRect(
                        x: rowStartX + CGFloat(cIdx) * (side + gap),
                        y: originY + CGFloat(rIdx) * (side + gap),
                        width: side,
                        height: side
                    )
                    drawAspectFill(graded, in: ctx, rect: rect, saliencyBox: cell.frame.saliencyBox)
                }
            }
        }

        // Bottom subtle mode caption
        drawText(
            fzL("grid.identity_label", cells.count),
            in: ctx,
            rect: CGRect(x: pad, y: h - pad - 18, width: contentW, height: 18),
            fontSize: 11,
            colorHex: paper.secondaryInkHex,
            bold: false
        )

        return ctx.makeImage()
    }

    // MARK: - Long-Form Zine Head-Only Cover (Shared PrintPlan, Never Renders Full Tall Poster)

    private static func renderLongFormHeadCover(
        from snapshot: FolioSnapshot,
        width: Int,
        height: Int,
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) -> (CGImage?, Bool) {
        let dna = snapshot.computedStyleDNA()
        let paper = dna.paperTheme
        let plan = DarkroomRenderer.PrintPlan.build(
            from: snapshot,
            isDarkTheme: paper.isDark,
            paperTheme: paper
        )
        var blocksToDraw = plan.blocks
        if blocksToDraw.isEmpty, let firstFrame = snapshot.eligibleFrames.first {
            let heroItem = DarkroomRenderer.PrintFrameItem(
                frame: firstFrame,
                isMonochrome: snapshot.monochromeAssets.contains(firstFrame.assetToken),
                caption: nil,
                metaLabel: "01"
            )
            blocksToDraw.append(.hero(
                frame: heroItem,
                title: resolvedCoverTitle(from: snapshot),
                subtitle: nil,
                issueLabel: fzL("social.count_curated", snapshot.eligibleFrames.count)
            ))
            let rest = Array(snapshot.eligibleFrames.dropFirst().prefix(2)).enumerated().map { idx, f in
                DarkroomRenderer.PrintFrameItem(
                    frame: f,
                    isMonochrome: snapshot.monochromeAssets.contains(f.assetToken),
                    caption: nil,
                    metaLabel: String(format: "%02d", idx + 2)
                )
            }
            if !rest.isEmpty {
                blocksToDraw.append(.split(items: rest, caption: nil, isMinimal: false))
            }
        }
        guard plan.totalEligibleCount > 0, !blocksToDraw.isEmpty else {
            return (nil, false)
        }
        let preflight = DarkroomRenderer.shared.estimateLongPosterPreflight(plan: plan, assetStore: assetStore)
        let isOverflow = preflight.exceedsHardCeiling

        let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (nil, isOverflow)
        }

        let w = CGFloat(width)
        let h = CGFloat(height)
        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1, y: -1)

        ctx.setFillColor(cgColor(fromHex: paper.canvasHex))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        let pad = (w * 0.08).rounded()
        let contentW = w - pad * 2
        var cursorY: CGFloat = pad

        // Top editorial rule matching 2048px PrintPlan header
        ctx.setFillColor(cgColor(fromHex: paper.borderHex))
        ctx.fill(CGRect(x: pad, y: cursorY, width: contentW, height: 1.0))
        cursorY += 16

        // Draw ONLY blocks that intersect the visible head viewport [0...h] (zero full-poster allocation!)
        let activeFilm = snapshot.resolvedEffectiveFilmSetting()
        let activeFilmLUT: ArtboardFilmLUT? = activeFilm.intensityPercent > 0 ? activeFilm.filmLUT : nil
        let activeFilmScale = Double(activeFilm.intensityPercent) / 100.0
        var drewAnyPhoto = false
        for block in blocksToDraw {
            if cursorY >= h - 12 { break }
            switch block {
            case .hero(let item, let title, let subtitle, _):
                guard let graded = loadGradedFrameCG(
                    item.frame,
                    isMonochrome: item.isMonochrome,
                    filmLUT: activeFilmLUT,
                    filmIntensityScale: activeFilmScale,
                    assetStore: assetStore,
                    imageProvider: imageProvider
                ) else {
                    return (nil, isOverflow)
                }
                let natRatio = CGFloat(graded.width) / max(1, CGFloat(graded.height))
                let heightFactor = SaliencyCropGeometry.heroAspectHeightFactor(
                    naturalRatio: natRatio,
                    style: plan.narrativeStyle
                )
                let heroH = min(h * 0.56, max(160, (contentW * heightFactor).rounded()))
                let heroRect = CGRect(x: pad, y: cursorY, width: contentW, height: heroH)
                drawAspectFill(graded, in: ctx, rect: heroRect, saliencyBox: item.frame.saliencyBox)
                drewAnyPhoto = true
                cursorY += heroH + 16

                if !title.isEmpty && cursorY < h - 34 {
                    drawText(
                        title,
                        in: ctx,
                        rect: CGRect(x: pad, y: cursorY, width: contentW, height: 34),
                        fontSize: 22,
                        colorHex: paper.primaryInkHex,
                        bold: true
                    )
                    cursorY += 32
                }
                if let sub = subtitle, !sub.isEmpty, cursorY < h - 22 {
                    drawText(
                        sub,
                        in: ctx,
                        rect: CGRect(x: pad, y: cursorY, width: contentW, height: 22),
                        fontSize: 12,
                        colorHex: paper.secondaryInkHex,
                        bold: false
                    )
                    cursorY += 22
                }
                cursorY += 12

            case .palette(let hexes):
                guard !hexes.isEmpty, cursorY < h - 18 else { continue }
                let count = min(5, hexes.count)
                let gap: CGFloat = 4
                let segW = (contentW - gap * CGFloat(count - 1)) / CGFloat(count)
                for i in 0..<count {
                    ctx.setFillColor(cgColor(fromHex: hexes[i]))
                    ctx.fill(CGRect(x: pad + CGFloat(i) * (segW + gap), y: cursorY, width: segW, height: 8))
                }
                cursorY += 22

            case .split(let items, _, _):
                guard !items.isEmpty, cursorY < h - 40 else { continue }
                let pair = Array(items.prefix(2))
                let gap: CGFloat = 8
                let remainH = max(50, h - cursorY - pad)
                if pair.count == 2 {
                    let leftW = floor((contentW - gap) * 0.58)
                    let rightW = contentW - gap - leftW
                    if let lCG = loadGradedFrameCG(pair[0].frame, isMonochrome: pair[0].isMonochrome, filmLUT: activeFilmLUT, filmIntensityScale: activeFilmScale, assetStore: assetStore, imageProvider: imageProvider) {
                        drawAspectFill(lCG, in: ctx, rect: CGRect(x: pad, y: cursorY, width: leftW, height: remainH), saliencyBox: pair[0].frame.saliencyBox)
                        drewAnyPhoto = true
                    }
                    if let rCG = loadGradedFrameCG(pair[1].frame, isMonochrome: pair[1].isMonochrome, filmLUT: activeFilmLUT, filmIntensityScale: activeFilmScale, assetStore: assetStore, imageProvider: imageProvider) {
                        drawAspectFill(rCG, in: ctx, rect: CGRect(x: pad + leftW + gap, y: cursorY, width: rightW, height: remainH), saliencyBox: pair[1].frame.saliencyBox)
                        drewAnyPhoto = true
                    }
                } else if let solo = pair.first,
                          let sCG = loadGradedFrameCG(solo.frame, isMonochrome: solo.isMonochrome, filmLUT: activeFilmLUT, filmIntensityScale: activeFilmScale, assetStore: assetStore, imageProvider: imageProvider)
                {
                    drawAspectFill(sCG, in: ctx, rect: CGRect(x: pad, y: cursorY, width: contentW, height: remainH), saliencyBox: solo.frame.saliencyBox)
                    drewAnyPhoto = true
                }
                cursorY = h

            case .editorialNote(_, let headline, let body, _):
                guard cursorY < h - 28 else { continue }
                let text = (headline?.isEmpty == false ? headline! : body)
                drawText(
                    text,
                    in: ctx,
                    rect: CGRect(x: pad, y: cursorY, width: contentW, height: 34),
                    fontSize: 13,
                    colorHex: paper.secondaryInkHex,
                    bold: false
                )
                cursorY += 36

            case .divider(let label, _):
                guard cursorY < h - 20 else { continue }
                drawText(
                    label,
                    in: ctx,
                    rect: CGRect(x: pad, y: cursorY, width: contentW, height: 18),
                    fontSize: 11,
                    colorHex: paper.secondaryInkHex,
                    bold: false
                )
                cursorY += 22

            case .contactSheet:
                break
            }
        }

        guard drewAnyPhoto else { return (nil, isOverflow) }
        return (ctx.makeImage(), isOverflow)
    }

    // MARK: - Legacy Multi-Page Slide 1 Cover

    private static func renderLegacySlideCover(
        slide: EditorialCarouselSlide,
        dna: CollectionStyleDNA,
        monochromeAssets: Set<String>,
        filmLUT: ArtboardFilmLUT? = nil,
        filmIntensityScale: Double = 0.0,
        width: Int,
        height: Int,
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) -> CGImage? {
        let spec = EditorialPageSpec.build(for: slide, dna: dna)
        let paper = spec.paperTheme
        let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let size = CGSize(width: CGFloat(width), height: CGFloat(height))
        let scale = size.width / EditorialPageSpec.canonicalSize.width
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setFillColor(cgColor(fromHex: paper.canvasHex))
        ctx.fill(CGRect(origin: .zero, size: size))

        for slot in spec.photoSlots {
            guard let graded = loadGradedFrameCG(
                slot.frame,
                isMonochrome: monochromeAssets.contains(slot.frame.assetToken),
                filmLUT: filmLUT,
                filmIntensityScale: filmIntensityScale,
                assetStore: assetStore,
                imageProvider: imageProvider
            ) else {
                return nil
            }
            let rect = slot.normalizedRect.resolvedRect(in: size)
            drawAspectFill(graded, in: ctx, rect: rect, saliencyBox: slot.frame.saliencyBox)
        }
        for tSlot in spec.textSlots {
            let rect = tSlot.normalizedRect.resolvedRect(in: size)
            let fontSize = max(9.0, CGFloat(tSlot.fontSizeAt1200) * scale)
            let hex = tSlot.usesAccentColor ? paper.accentHex : (tSlot.usesSecondaryColor ? paper.secondaryInkHex : paper.primaryInkHex)
            drawText(tSlot.text, in: ctx, rect: rect, fontSize: fontSize, colorHex: hex, bold: false)
        }
        return ctx.makeImage()
    }

    // MARK: - Private CG Drawing Helpers

    private static func loadGradedFrameCG(
        _ frame: SemanticFrame,
        isMonochrome: Bool,
        filmLUT: ArtboardFilmLUT? = nil,
        filmIntensityScale: Double = 0.0,
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) -> CGImage? {
        let raw: CGImage?
        if let custom = imageProvider {
            raw = custom(frame.assetToken)
        } else {
            raw = assetStore.loadDownsampledCGImage(for: frame.assetToken, tier: .analysis)
        }
        guard let raw else { return nil }
        let hasActiveFilmLUT = (filmLUT != nil && filmIntensityScale > 0.005)
        if frame.manualGrade == nil && !isMonochrome && !hasActiveFilmLUT {
            return raw
        }
        return DarkroomRenderer.shared.renderGradedCGImage(
            source: raw,
            grade: frame.manualGrade,
            isMonochrome: isMonochrome,
            filmLUT: hasActiveFilmLUT ? filmLUT : nil,
            filmIntensityScale: hasActiveFilmLUT ? filmIntensityScale : 0.0,
            cacheKeyPrefix: "wall_cover|\(frame.assetToken)"
        )
    }

    private static func drawAspectFill(
        _ image: CGImage,
        in ctx: CGContext,
        rect: CGRect,
        saliencyBox: SaliencyBox
    ) {
        let drawRect = SaliencyCropGeometry.aspectFillRect(
            imageSize: CGSize(width: image.width, height: image.height),
            targetRect: rect,
            saliencyBox: saliencyBox
        )
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.translateBy(x: 0, y: drawRect.minY + drawRect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: drawRect)
        ctx.restoreGState()
    }

    private static func drawText(
        _ text: String,
        in ctx: CGContext,
        rect: CGRect,
        fontSize: CGFloat,
        colorHex: String,
        bold: Bool
    ) {
        guard !text.isEmpty, rect.width > 4, rect.height > 4 else { return }
        let ctFont: CTFont = {
            if bold {
                let candidate = CTFontCreateWithName("SourceHanSerifSC-Heavy" as CFString, fontSize, nil)
                let resolvedName = CTFontCopyPostScriptName(candidate) as String
                if resolvedName == "SourceHanSerifSC-Heavy" {
                    return candidate
                }
                return CTFontCreateUIFontForLanguage(.system, fontSize, nil)
                    ?? CTFontCreateWithName("Helvetica-Bold" as CFString, fontSize, nil)
            }
            return CTFontCreateUIFontForLanguage(.system, fontSize, nil)
                ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        }()
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): ctFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(fromHex: colorHex),
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let framesetter = CTFramesetterCreateWithAttributedString(attrStr)
        let path = CGMutablePath()
        path.addRect(CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        CTFrameDraw(frame, ctx)
        ctx.restoreGState()
    }

    private static func resolvedCoverTitle(from snapshot: FolioSnapshot) -> String {
        if let custom = snapshot.artboardDraft?.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        if let anchor = snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines), !anchor.isEmpty {
            return anchor
        }
        return snapshot.title.isEmpty ? fzL("store.default.issue_title") : snapshot.title
    }

    private static func cgColor(fromHex hex: String) -> CGColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var intVal: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&intVal)
        let r = CGFloat((intVal & 0xFF0000) >> 16) / 255.0
        let g = CGFloat((intVal & 0x00FF00) >> 8) / 255.0
        let b = CGFloat(intVal & 0x0000FF) / 255.0
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        return CGColor(colorSpace: cs, components: [r, g, b, 1.0]) ?? CGColor(red: r, green: g, blue: b, alpha: 1.0)
    }
}

extension FolioSnapshot {
    /// Resolves the local header title for Moments Grid view, prioritizing local `artboardDraft.customTitle`
    /// so private shelf renames & duplicates stay strictly local without touching outbound `narrativeAnchor`.
    public func resolvedLocalMomentsHeaderTitle(cells: [MomentsGridCell]? = nil) -> String {
        if let custom = artboardDraft?.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty
        {
            return custom
        }
        if let anchor = narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines),
           !anchor.isEmpty
        {
            return anchor
        }
        if isBuiltInDemo {
            return BuiltInFixtures.defaultDemoTitle
        }
        let resolvedCells = cells ?? plannedMomentsCells()
        if let firstDate = resolvedCells.compactMap({ frameLocalMetadata[$0.frame.assetToken]?.capturedDate }).min() {
            let cal = Calendar.current
            let m = cal.component(.month, from: firstDate)
            let d = cal.component(.day, from: firstDate)
            return FolioL10n.monthDay(month: m, day: d)
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.isEmpty || trimmed == "这组照片" || trimmed == "Untitled Issue") ? fzL("store.default.unnamed_roll") : trimmed
    }
}
