import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FolioZeroKit

#if canImport(UIKit)
import UIKit
#endif

/// Zero-popup, zero-simulator, zero-network regression suite locking all 10 deterministic
/// P0 / P1 / P2 findings from the 100x Panoramic Real-Device Audit.
final class Panoramic100xHardeningRegressionTests: XCTestCase {

    // MARK: - Helpers

    private func repoRootURL() -> URL {
        // .../apps/ios/FolioZeroKit/Tests/FolioZeroKitTests/Panoramic100xHardeningRegressionTests.swift
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // FolioZeroKitTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // FolioZeroKit
            .deletingLastPathComponent() // ios
            .deletingLastPathComponent() // apps
            .deletingLastPathComponent() // repo root
    }

    private func makeTempDir(_ prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioZero-100x-\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSolidOrGradientJPEGData(
        width: Int,
        height: Int,
        rgb: (UInt8, UInt8, UInt8) = (210, 88, 42)
    ) throws -> Data {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            let t = Double(y) / Double(max(1, height - 1))
            let r = UInt8(max(0, min(255, Int(Double(rgb.0) * (0.75 + 0.25 * t)))))
            let g = UInt8(max(0, min(255, Int(Double(rgb.1) * (0.75 + 0.25 * t)))))
            let b = UInt8(max(0, min(255, Int(Double(rgb.2) * (0.75 + 0.25 * t)))))
            let rowStart = y * width * 4
            for x in 0..<width {
                let offset = rowStart + x * 4
                pixels[offset] = r
                pixels[offset + 1] = g
                pixels[offset + 2] = b
                pixels[offset + 3] = 255
            }
        }
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cg = ctx.makeImage() else {
            throw XCTSkip("Failed to synthesize test CGImage")
        }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw XCTSkip("Failed to create JPEG destination")
        }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw XCTSkip("Failed to finalize JPEG")
        }
        return out as Data
    }

    private func makeFrame(token: String, index: Int, aspectRatio: Double = 0.75) -> SemanticFrame {
        SemanticFrame(
            assetToken: token,
            aspectRatio: aspectRatio,
            orientation: aspectRatio >= 1.0 ? .landscape : .portrait,
            aestheticsScore: 0.90,
            sharpnessScore: 0.92,
            sceneCategory: .daylight,
            semanticTags: ["daylight", "street"],
            dominantPalette: ["#C8A986", "#4A5A6A"],
            saliencyBox: SaliencyBox(x: 0.2, y: 0.2, width: 0.6, height: 0.6),
            clusterId: "cluster_\(index)",
            isCulled: false,
            relativeStopLabel: "Stop \(index + 1)",
            capturedTimeBucket: "unknown",
            locked: index == 0,
            manualGrade: nil,
            toneProfile: ToneProfile(highlightRatio: 0.24, midtoneRatio: 0.52, shadowRatio: 0.24, keyMood: .balanced),
            containsPortrait: false
        )
    }

    private func sampleMaxNormalizedChroma(of cgImage: CGImage, insetFraction: Double = 0.22) -> Double {
        let w = cgImage.width
        let h = cgImage.height
        guard w > 4, h > 4 else { return 0 }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &rgba,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return 1.0
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        let startX = Int(Double(w) * insetFraction)
        let endX = max(startX + 1, Int(Double(w) * (1.0 - insetFraction)))
        let startY = Int(Double(h) * insetFraction)
        let endY = max(startY + 1, Int(Double(h) * (1.0 - insetFraction)))
        let stepX = max(1, (endX - startX) / 24)
        let stepY = max(1, (endY - startY) / 24)

        var sumChroma: Double = 0
        var count: Int = 0
        var y = startY
        while y < endY {
            var x = startX
            while x < endX {
                let idx = (y * w + x) * 4
                let r = Double(rgba[idx]) / 255.0
                let g = Double(rgba[idx + 1]) / 255.0
                let b = Double(rgba[idx + 2]) / 255.0
                // Skip paper background near pure white/cream/black
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                if lum > 0.06 && lum < 0.90 {
                    sumChroma += (max(r, max(g, b)) - min(r, min(g, b)))
                    count += 1
                }
                x += stepX
            }
            y += stepY
        }
        guard count > 0 else { return 0 }
        return sumChroma / Double(count)
    }

    // MARK: - 1. P0-2: Clean-Room Zero Third-Party Film Trademarks & Zero Dead Cubes

    func testBundleAndSourceCleanroomZeroThirdPartyFilmTrademarks() throws {
        let forbidden = [
            "kodak", "portra", "fuji", "fujifilm", "ilford", "hp5", "kinfolk", "leica", "hasselblad",
        ]

        // 1) Scan all bundled .cube files in Bundle.module
        let bundleRoot = try XCTUnwrap(Bundle.module.resourceURL)
        let enumerator = FileManager.default.enumerator(at: bundleRoot, includingPropertiesForKeys: nil)
        var cubeURLs: [URL] = []
        while let url = enumerator?.nextObject() as? URL {
            if url.pathExtension.lowercased() == "cube" {
                cubeURLs.append(url)
            }
        }
        XCTAssertEqual(
            cubeURLs.count,
            ArtboardFilmLUT.allCases.count,
            "Bundled .cube count (\(cubeURLs.count)) must strictly equal ArtboardFilmLUT.allCases.count (\(ArtboardFilmLUT.allCases.count)) with zero dead LUT files"
        )

        for cubeURL in cubeURLs {
            let fileNameLower = cubeURL.lastPathComponent.lowercased()
            let content = try String(contentsOf: cubeURL, encoding: .utf8)
            let headerLower = content.components(separatedBy: .newlines).prefix(5).joined(separator: "\n").lowercased()
            for term in forbidden {
                XCTAssertFalse(fileNameLower.contains(term), "Bundled LUT filename '\(cubeURL.lastPathComponent)' leaked forbidden trademark '\(term)'")
                XCTAssertFalse(headerLower.contains(term), "Bundled LUT header in '\(cubeURL.lastPathComponent)' leaked forbidden trademark '\(term)'")
            }
        }

        // 2) Scan ArtboardFilmLUT.allCases rawValues & cube filenames
        for lut in ArtboardFilmLUT.allCases {
            let rawLower = lut.rawValue.lowercased()
            let resolvedLower = lut.resolvedCubeFileName.lowercased()
            for term in forbidden {
                XCTAssertFalse(rawLower.contains(term), "ArtboardFilmLUT rawValue '\(lut.rawValue)' leaked forbidden trademark '\(term)'")
                XCTAssertFalse(resolvedLower.contains(term), "ArtboardFilmLUT resolvedCubeFileName '\(lut.resolvedCubeFileName)' leaked forbidden trademark '\(term)'")
            }
            XCTAssertTrue(
                cubeURLs.contains(where: { $0.deletingPathExtension().lastPathComponent == lut.resolvedCubeFileName }),
                "Missing bundled .cube resource for \(lut.rawValue)"
            )
        }

        // 3) Scan spec/*.schema.json
        let specDir = repoRootURL().appendingPathComponent("spec", isDirectory: true)
        let schemaFiles = try FileManager.default.contentsOfDirectory(at: specDir, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasSuffix(".schema.json") }
        XCTAssertFalse(schemaFiles.isEmpty)
        for schemaURL in schemaFiles {
            let text = try String(contentsOf: schemaURL, encoding: .utf8).lowercased()
            for term in forbidden {
                // Avoid matching benign word "portrait" when scanning for "portra"
                if term == "portra" {
                    let scrubbed = text.replacingOccurrences(of: "portrait", with: "")
                    XCTAssertFalse(scrubbed.contains(term), "Schema '\(schemaURL.lastPathComponent)' leaked forbidden trademark '\(term)'")
                } else {
                    XCTAssertFalse(text.contains(term), "Schema '\(schemaURL.lastPathComponent)' leaked forbidden trademark '\(term)'")
                }
            }
        }
    }

    // MARK: - 2. P0-1: InfoPlist Localization Parity (zh-Hans & en, Zero CJK in English)

    func testInfoPlistLocalizationParityAcrossChineseAndEnglish() throws {
        let appDir = repoRootURL().appendingPathComponent("apps/ios/FolioZeroApp", isDirectory: true)
        let infoPlistURL = appDir.appendingPathComponent("Info.plist")
        let zhStringsURL = appDir.appendingPathComponent("zh-Hans.lproj/InfoPlist.strings")
        let enStringsURL = appDir.appendingPathComponent("en.lproj/InfoPlist.strings")
        let pbxprojURL = appDir.appendingPathComponent("FolioZeroApp.xcodeproj/project.pbxproj")

        XCTAssertTrue(FileManager.default.fileExists(atPath: infoPlistURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: zhStringsURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: enStringsURL.path))

        let pbxText = try String(contentsOf: pbxprojURL, encoding: .utf8)
        XCTAssertTrue(pbxText.contains("en.lproj/InfoPlist.strings"), "project.pbxproj must include en.lproj/InfoPlist.strings")
        XCTAssertTrue(pbxText.contains("\ten,\n") || pbxText.contains("\"en\"") || pbxText.contains("\n\t\t\t\ten,\n"), "project.pbxproj knownRegions must include en")

        let zhDict = try XCTUnwrap(NSDictionary(contentsOf: zhStringsURL) as? [String: String])
        let enDict = try XCTUnwrap(NSDictionary(contentsOf: enStringsURL) as? [String: String])

        let requiredKeys = [
            "CFBundleDisplayName",
            "NSPhotoLibraryUsageDescription",
            "NSPhotoLibraryAddUsageDescription",
        ]
        for key in requiredKeys {
            let zhVal = (zhDict[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let enVal = (enDict[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertFalse(zhVal.isEmpty, "zh-Hans InfoPlist.strings missing non-empty \(key)")
            XCTAssertFalse(enVal.isEmpty, "en InfoPlist.strings missing non-empty \(key)")
        }
        XCTAssertEqual(enDict["CFBundleDisplayName"], "FolioZero")

        // Verify en.lproj/InfoPlist.strings contains ZERO CJK characters
        let enRaw = try String(contentsOf: enStringsURL, encoding: .utf8)
        for scalar in enRaw.unicodeScalars {
            let isCJK = (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
                || (0x3000...0x303F).contains(scalar.value)
                || (0xFF00...0xFFEF).contains(scalar.value)
            XCTAssertFalse(isCJK, "en.lproj/InfoPlist.strings must contain zero CJK characters, found '\(scalar)'")
        }
    }

    // MARK: - 3. P0-3: Global Background GPU Gate Blocks All Renderers & Exporters (0 Metal Submissions)

    func testBackgroundGPUGateBlocksAllRenderersAndExportersWhenBackgrounded() async throws {
        let dir = try makeTempDir("gpu-gate")
        defer { try? FileManager.default.removeItem(at: dir) }

        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let imgData = try makeSolidOrGradientJPEGData(width: 600, height: 800, rgb: (180, 120, 90))
        var frames: [SemanticFrame] = []
        for i in 0..<4 {
            let tok = try assetStore.registerImportedImageData(imgData, tripId: "gpu_trip")
            frames.append(makeFrame(token: tok, index: i))
        }
        let snap = FolioSnapshot(
            tripId: "gpu_trip",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            artboardDraft: RealPhotoArtboardDraft(stylePack: .warmCotton, filmLUTOverride: .fz01CleanNeg, filmIntensityScale: 0.9)
        )

        FolioGPUBackgroundGate.shared.simulateBackgroundStateForTesting(true)
        FolioGPUBackgroundGate.shared.resetTestingCounters()
        defer {
            FolioGPUBackgroundGate.shared.simulateBackgroundStateForTesting(nil)
        }

        // 1) Reveal video exporter (blocked BEFORE first 10% buildStoryboardAssets)
        do {
            _ = try await FolioRevealVideoExporter.exportRevealVideo(from: snap, assetStore: assetStore)
            XCTFail("Reveal video export must abort when backgrounded")
        } catch let err as FolioBackgroundGPUError {
            if case .backgroundInterrupted = err { /* expected */ }
        }

        // 2) 300dpi A5 Print PDF exporter
        do {
            _ = try FolioPrintPDFExporter.exportA5PrintPDF(from: snap, assetStore: assetStore)
            XCTFail("Print PDF export must abort when backgrounded")
        } catch is FolioBackgroundGPUError { /* expected */ }

        // 3) Editorial Desktop Mockup exporter
        do {
            _ = try FolioEditorialMockupRenderer.exportDesktopMockup(from: snap, assetStore: assetStore)
            XCTFail("Desktop mockup export must abort when backgrounded")
        } catch is FolioBackgroundGPUError { /* expected */ }

        // 4) 2048px Long Poster exporter
        let plan = DarkroomRenderer.PrintPlan.build(from: snap, isDarkTheme: false)
        let posterConfig = DarkroomRenderer.ExportConfiguration(
            title: "测试长图",
            subtitle: "",
            issueLabel: "NO.001",
            editorialNote: "",
            paletteHexes: snap.palette,
            frames: snap.frames,
            isDarkTheme: false,
            printPlan: plan,
            filmLUT: .fz01CleanNeg,
            filmIntensityScale: 0.9
        )
        do {
            _ = try DarkroomRenderer.shared.exportEditorialPoster2048(config: posterConfig, assetStore: assetStore)
            XCTFail("Long poster export must abort when backgrounded")
        } catch is FolioBackgroundGPUError { /* expected */ }

        // 5) Direct renderer calls fall back cleanly to pure-CPU software CIContext with 0 Metal submissions
        if let rawCG = assetStore.loadDownsampledCGImage(for: frames[0].assetToken, tier: .analysis, cacheResult: false) {
            let graded = DarkroomRenderer.shared.renderGradedCGImage(
                source: rawCG,
                grade: ManualGrade(tempDeltaK: 200, contrast: 0.1, fade: 0.05, grain: 0.08, exposureEv: 0.1),
                filmLUT: .fz01CleanNeg,
                filmIntensityScale: 0.8
            )
            XCTAssertGreaterThan(graded.width, 0)
        }

        XCTAssertEqual(
            FolioGPUBackgroundGate.shared.metalSubmissionCountForTesting,
            0,
            "Zero Metal GPU command submissions may occur while backgrounded"
        )
    }

    // MARK: - 4. P0-4: Streaming Import Progressing 22s Download vs 16s Stalled Timeout & Honest Copy

    func testStreamingImportDistinguishesProgressingLargeDownloadFromStalledTimeout() async throws {
        final class VirtualClock: @unchecked Sendable {
            private let lock = NSLock()
            private var now: TimeInterval = 0
            func read() -> TimeInterval {
                lock.lock()
                defer { lock.unlock() }
                return now
            }
            func advance(by delta: TimeInterval) {
                lock.lock()
                now += delta
                lock.unlock()
            }
        }

        // Part A: 22-second 75MB ProRAW download advancing +15% every 3s must NOT be killed at 15s
        let clockA = VirtualClock()
        let samplePayload = try makeSolidOrGradientJPEGData(width: 240, height: 320)
        let outcomeA = await StreamingImportCoordinator.loadWithProgressStallTimeout(
            stallTimeoutSeconds: 15.0,
            maxTotalTimeoutSeconds: 90.0,
            pollIntervalNanoseconds: 5_000_000,
            clock: { clockA.read() }
        ) { complete in
            let progress = Progress(totalUnitCount: 100)
            Task.detached {
                var elapsed: TimeInterval = 0
                var pct: Int64 = 0
                while elapsed < 22.0 {
                    try? await Task.sleep(nanoseconds: 12_000_000)
                    clockA.advance(by: 3.0)
                    elapsed += 3.0
                    pct = min(100, pct + 15)
                    progress.completedUnitCount = pct
                }
                complete(.data(samplePayload))
            }
            return progress
        }
        if case .data(let received) = outcomeA {
            XCTAssertEqual(received.count, samplePayload.count)
        } else {
            XCTFail("Active 22s download making steady progress every 3s must succeed, got \(outcomeA)")
        }

        // Part B: 16-second stalled download stuck at 0% must abort with .stalledTimeout and cancel Progress
        final class ProgressBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value: Progress?
            func set(_ p: Progress) {
                lock.lock()
                value = p
                lock.unlock()
            }
            var isCancelled: Bool {
                lock.lock()
                defer { lock.unlock() }
                return value?.isCancelled ?? false
            }
        }
        let clockB = VirtualClock()
        let stallProgressBox = ProgressBox()
        let outcomeB = await StreamingImportCoordinator.loadWithProgressStallTimeout(
            stallTimeoutSeconds: 15.0,
            maxTotalTimeoutSeconds: 90.0,
            pollIntervalNanoseconds: 5_000_000,
            clock: { clockB.read() }
        ) { _ in
            let progress = Progress(totalUnitCount: 100)
            stallProgressBox.set(progress)
            Task.detached {
                for _ in 0..<8 {
                    try? await Task.sleep(nanoseconds: 10_000_000)
                    clockB.advance(by: 2.5) // reaches 20s with 0 progress
                }
            }
            return progress
        }
        if case .stalledTimeout = outcomeB {
            XCTAssertTrue(stallProgressBox.isCancelled, "Stalled Progress must be cancelled on stall timeout")
        } else {
            XCTFail("Stalled 0% transfer must return .stalledTimeout, got \(outcomeB)")
        }

        // Part C: UI status banner for .stalledTimeout must NOT mislead online 5G user with "连上网络"
        let dir = try makeTempDir("stall-banner")
        defer { try? FileManager.default.removeItem(at: dir) }
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")

        let store = await MainActor.run {
            SurfaceStore(storageURL: storageURL, assetStore: assetStore, autoLoadBuiltInIfEmpty: false)
        }
        let importTask = await MainActor.run {
            store.startStreamingImport(
                sources: [StreamingImportItemSource(originalIndex: 0) { .stalledTimeout }],
                createNewProject: true
            )
        }
        await importTask.value
        let actualBanner = await MainActor.run { store.statusBanner ?? "" }
        XCTAssertFalse(actualBanner.isEmpty, "Stalled timeout must present clear user feedback")
        XCTAssertFalse(actualBanner.contains("连上网络"), "Stalled timeout copy must NOT blame offline network: '\(actualBanner)'")
    }

    // MARK: - 5. P0-5: Deleting Project During Gallery Quick Share Unlocks Export Busy State

    @MainActor
    func testDeleteProjectDuringGalleryQuickShareUnlocksExportBusyState() throws {
        let dir = try makeTempDir("quick-share-delete")
        defer { try? FileManager.default.removeItem(at: dir) }
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")
        let imgData = try makeSolidOrGradientJPEGData(width: 400, height: 500)

        let store = SurfaceStore(storageURL: storageURL, assetStore: assetStore, autoLoadBuiltInIfEmpty: false)

        let tok1 = try assetStore.registerImportedImageData(imgData, tripId: "p1")
        store.snapshot = FolioSnapshot(tripId: "p1", title: "画刊一", publishMode: .artboardPoster, frames: [makeFrame(token: tok1, index: 0)])
        store.persistToDisk()

        let tok2 = try assetStore.registerImportedImageData(imgData, tripId: "p2")
        store.snapshot = FolioSnapshot(tripId: "p2", title: "画刊二", publishMode: .artboardPoster, frames: [makeFrame(token: tok2, index: 0)])
        store.persistToDisk()

        store.isViewingGalleryWall = true

        let quickShare1 = store.beginGalleryQuickShare(for: "p1")
        XCTAssertNotNil(quickShare1)
        XCTAssertTrue(store.isExportBusy, "beginGalleryQuickShare must mark store.isExportBusy = true")

        // Delete p1 mid-quick-share
        XCTAssertTrue(store.deleteProject(projectId: "p1"))
        XCTAssertFalse(store.isExportBusy, "Deleting the quick-sharing project must unlock store.isExportBusy immediately")
        XCTAssertNil(store.activeGalleryQuickShareRequest)

        // Subsequent quick share on p2 must succeed immediately (zero permanent deadlock)
        let quickShare2 = store.beginGalleryQuickShare(for: "p2")
        XCTAssertNotNil(quickShare2, "Export lock must not stay deadlocked after deleting p1")
        store.cancelGalleryQuickShare()
        XCTAssertFalse(store.isExportBusy)
    }

    // MARK: - 6. P1-1b: Exporters Abort Within 1 Page on Cancellation & Clean Orphan Files

    func testExportersAbortWithinOnePageOnTaskCancellationAndCleanOrphanFiles() async throws {
        let dir = try makeTempDir("cancel-orphan")
        defer { try? FileManager.default.removeItem(at: dir) }
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let imgData = try makeSolidOrGradientJPEGData(width: 600, height: 800, rgb: (160, 120, 95))

        var frames: [SemanticFrame] = []
        for i in 0..<18 {
            let tok = try assetStore.registerImportedImageData(imgData, tripId: "cancel_18p")
            frames.append(makeFrame(token: tok, index: i))
        }
        let pdfSnap = FolioSnapshot(
            tripId: "cancel_18p",
            publishMode: .xiaohongshuCarousel,
            frames: frames,
            artboardDraft: RealPhotoArtboardDraft(stylePack: .warmCotton)
        )

        // Part A: 18-photo A5 Print PDF cancellation after page 1
        let pdfURL = dir.appendingPathComponent("aborted-a5.pdf")
        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            private var value = 0
            func inc() -> Int {
                lock.lock()
                defer { lock.unlock() }
                value += 1
                return value
            }
            var count: Int {
                lock.lock()
                defer { lock.unlock() }
                return value
            }
        }

        final class TaskHolder: @unchecked Sendable {
            private let lock = NSLock()
            private var task: Task<Void, Error>?
            func set(_ t: Task<Void, Error>) {
                lock.lock()
                task = t
                lock.unlock()
            }
            func cancel() {
                lock.lock()
                let t = task
                lock.unlock()
                t?.cancel()
            }
        }

        let pdfRenderedCount = Counter()
        let pdfHolder = TaskHolder()
        let pdfTask = Task.detached(priority: .userInitiated) {
            _ = try FolioPrintPDFExporter.exportA5PrintPDF(
                from: pdfSnap,
                outputURL: pdfURL,
                assetStore: assetStore,
                onPageRendered: { _, _ in
                    let n = pdfRenderedCount.inc()
                    if n == 1 {
                        pdfHolder.cancel()
                    }
                }
            )
        }
        pdfHolder.set(pdfTask)
        do {
            try await pdfTask.value
            XCTFail("Cancelled PDF export must throw CancellationError")
        } catch is CancellationError {
            // expected
        } catch {
            XCTFail("Expected CancellationError from PDF export, got: \(error)")
        }
        XCTAssertLessThanOrEqual(pdfRenderedCount.count, 2, "PDF export must abort within <= 2 rendered pages after cancel")
        XCTAssertFalse(FileManager.default.fileExists(atPath: pdfURL.path), "Aborted PDF export must clean up partial orphan file")

        // Part B: 2048px Long Poster cancellation after block 1
        let zineConfig = DarkroomRenderer.ExportConfiguration(
            title: "取消长图测试",
            subtitle: "",
            issueLabel: "NO.001",
            editorialNote: "",
            paletteHexes: pdfSnap.palette,
            frames: pdfSnap.frames,
            isDarkTheme: false,
            printPlan: nil
        )
        let exportsRoot = FileManager.default.temporaryDirectory.appendingPathComponent("FolioZeroExports", isDirectory: true)
        let beforeFiles = Set((try? FileManager.default.contentsOfDirectory(atPath: exportsRoot.path)) ?? [])

        let blockCount = Counter()
        let posterHolder = TaskHolder()
        let posterTask = Task.detached(priority: .userInitiated) {
            _ = try DarkroomRenderer.shared.exportEditorialPoster2048(
                config: zineConfig,
                assetStore: assetStore,
                onBlockRendered: { _, _ in
                    let n = blockCount.inc()
                    if n == 1 {
                        posterHolder.cancel()
                    }
                }
            )
        }
        posterHolder.set(posterTask)
        do {
            try await posterTask.value
            XCTFail("Cancelled long poster export must throw CancellationError")
        } catch is CancellationError {
            // expected
        } catch {
            XCTFail("Expected CancellationError from long poster export, got: \(error)")
        }
        XCTAssertLessThanOrEqual(blockCount.count, 2)
        let afterFiles = Set((try? FileManager.default.contentsOfDirectory(atPath: exportsRoot.path)) ?? [])
        let leakedFiles = afterFiles.subtracting(beforeFiles).filter { $0.hasPrefix("FolioZero-2048px-") }
        XCTAssertTrue(leakedFiles.isEmpty, "Cancelled long poster export must leave 0 orphan files, found \(leakedFiles)")
    }

    // MARK: - 7. P1-1a: Memory Warning Flushes All Image & Context Caches

    @MainActor
    func testMemoryWarningNotificationFlushesAllImageAndContextCaches() async throws {
        let dir = try makeTempDir("mem-warning")
        defer { try? FileManager.default.removeItem(at: dir) }
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let imgData = try makeSolidOrGradientJPEGData(width: 400, height: 400)
        let tok = try assetStore.registerImportedImageData(imgData, tripId: "mem_trip")

        // 1) Warm up LocalAssetStore cgCache
        let loaded = try XCTUnwrap(assetStore.loadDownsampledCGImage(for: tok, tier: .display, cacheResult: true))
        XCTAssertGreaterThan(assetStore.cachedMemoryByteCountForTesting, 0)

        // 2) Warm up ArtboardNativeRenderer gradedImageCache
        _ = ArtboardNativeRenderer.shared.applyGrade(
            ArtboardPhotoGrade(lut: .fz01CleanNeg, lutIntensity: 0.8),
            to: loaded,
            cacheKeyPrefix: "mem-warning-test"
        )
        XCTAssertTrue(ArtboardNativeRenderer.shared.hasAnyCachedGradedImage)

        // 3) Warm up DeckStageDoubleBuffer & DeckStagePosterCache
        let memSnap = FolioSnapshot(
            tripId: "mem_trip",
            publishMode: .artboardPoster,
            frames: [makeFrame(token: tok, index: 0)],
            artboardDraft: RealPhotoArtboardDraft(stylePack: .warmCotton)
        )
        let sampleOutput = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: memSnap, assetStore: assetStore))
        var deckBuffer = DeckStageDoubleBuffer<CGImage>()
        let gen = deckBuffer.beginBackgroundRender(projectId: "mem_trip", signature: "sig")
        let committed = deckBuffer.commitAtomically(
            projectId: "mem_trip",
            signature: "sig",
            layoutIdentity: "lid",
            fontGeneration: 1,
            generation: gen,
            pack: .warmCotton,
            outputs: [sampleOutput, sampleOutput, sampleOutput],
            images: [0: loaded, 1: loaded, 2: loaded],
            reports: [:],
            audits: [:],
            failedIndices: []
        )
        XCTAssertTrue(committed)
        var posterCache = DeckStagePosterCache<CGImage>()
        posterCache.store(loaded, forPack: .warmCotton, projectId: "mem_trip", signature: "psig", fontGeneration: 1)

        #if canImport(UIKit)
        let uiImg = UIImage(cgImage: loaded)
        FolioMemoryCoverCache.shared.store(
            image: uiImg,
            projectId: "mem_trip",
            layoutIdentity: "lid",
            coverIdentity: "cid",
            resolvedPageCount: 4,
            isLongFormOverflow: false
        )
        XCTAssertGreaterThan(FolioMemoryCoverCache.shared.totalByteCost, 0)
        let stageCache = DeckStageRenderCache()
        let stageGen = stageCache.buffer.beginBackgroundRender(projectId: "mem_trip", signature: "sig")
        _ = stageCache.buffer.commitAtomically(
            projectId: "mem_trip",
            signature: "sig",
            layoutIdentity: "lid",
            fontGeneration: 1,
            generation: stageGen,
            pack: .warmCotton,
            outputs: [sampleOutput, sampleOutput, sampleOutput],
            images: [0: uiImg, 1: uiImg, 2: uiImg],
            reports: [:],
            audits: [:],
            failedIndices: []
        )
        stageCache.posterCache.store(uiImg, forPack: .warmCotton, projectId: "mem_trip", signature: "psig", fontGeneration: 1)
        XCTAssertGreaterThan(stageCache.nonActiveEstimatedMemoryBytes, 0)
        #endif

        let darkroomFlushBefore = DarkroomRenderer.shared.memoryWarningFlushCountForTesting

        // Trigger memory warning
        FolioMemoryPressureCenter.postMemoryWarning()
        deckBuffer.evictImagesForMemoryWarning(keepingActiveIndex: 0)
        posterCache.evictForMemoryWarning()
        // Allow main-queue observer blocks to settle
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(assetStore.cachedMemoryByteCountForTesting, 0, "LocalAssetStore memory cache must flush to 0 bytes")
        XCTAssertFalse(ArtboardNativeRenderer.shared.hasAnyCachedGradedImage, "ArtboardNativeRenderer caches must flush")
        XCTAssertGreaterThan(DarkroomRenderer.shared.memoryWarningFlushCountForTesting, darkroomFlushBefore, "DarkroomRenderer must flush on memory warning")
        XCTAssertNil(deckBuffer.committedImages[1], "Non-active deck page images must be evicted")
        XCTAssertTrue(posterCache.imagesByPack.isEmpty, "Poster fallback cache must be evicted")

        #if canImport(UIKit)
        XCTAssertEqual(FolioMemoryCoverCache.shared.totalByteCost, 0, "FolioMemoryCoverCache must flush to 0 bytes")
        XCTAssertEqual(stageCache.nonActiveEstimatedMemoryBytes, 0, "DeckStageRenderCache non-active bytes must flush to 0")
        #endif
    }

    // MARK: - 8. P1-2: Application Support/FolioZero Root & Metadata Excluded from iCloud Backup

    @MainActor
    func testApplicationSupportRootExcludesAllProjectMetadataFromICloudBackup() throws {
        let rootDir = try makeTempDir("backup-exclusion").appendingPathComponent("FolioZero", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: rootDir.deletingLastPathComponent()) }

        let assetsDir = rootDir.appendingPathComponent("Assets", isDirectory: true)
        let storageURL = rootDir.appendingPathComponent("folio-snapshot.json")
        let assetStore = LocalAssetStore(baseDirectory: assetsDir)
        let imgData = try makeSolidOrGradientJPEGData(width: 300, height: 400)
        let tok = try assetStore.registerImportedImageData(imgData, tripId: "priv_trip")

        let store = SurfaceStore(storageURL: storageURL, assetStore: assetStore, autoLoadBuiltInIfEmpty: false)
        store.snapshot = FolioSnapshot(
            tripId: "priv_trip",
            title: "私密画刊",
            publishMode: .artboardPoster,
            frames: [makeFrame(token: tok, index: 0)],
            artboardDraft: RealPhotoArtboardDraft(
                stylePack: .warmCotton,
                colophonDedication: "献给老朋友的私密献词",
                colophonAuthor: "私人署名"
            )
        )
        store.persistToDisk()

        let indexURL = rootDir.appendingPathComponent("projects-index.json")
        let foliosDir = rootDir.appendingPathComponent("Folios", isDirectory: true)
        let snapURL = try XCTUnwrap(store.snapshotFileURL(forProjectId: "priv_trip"))

        for url in [rootDir, assetsDir, foliosDir, indexURL, snapURL] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "Expected path to exist: \(url.path)")
            let values = try url.resourceValues(forKeys: [.isExcludedFromBackupKey])
            XCTAssertEqual(
                values.isExcludedFromBackup,
                true,
                "Path must be explicitly excluded from iCloud backup: \(url.lastPathComponent)"
            )
        }
    }

    // MARK: - 9. P1-3: 33^3 Film LUT Color Parity Across Poster, Grid, Long-Form Zine & 2-Photo Legacy Carousel

    @MainActor
    func testLongFormZineAndLegacyCarouselApply33CubeFilmLUTParity() throws {
        let dir = try makeTempDir("lut-parity")
        defer { try? FileManager.default.removeItem(at: dir) }
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let storageURL = dir.appendingPathComponent("folio-snapshot.json")

        // Vivid saturated orange-red test photos (normalized chroma ~0.65 before B&W LUT)
        let vividA = try makeSolidOrGradientJPEGData(width: 800, height: 1000, rgb: (235, 92, 40))
        let vividB = try makeSolidOrGradientJPEGData(width: 800, height: 1000, rgb: (40, 145, 225))
        let tokA = try assetStore.registerImportedImageData(vividA, tripId: "lut_parity")
        let tokB = try assetStore.registerImportedImageData(vividB, tripId: "lut_parity")
        let frames = [makeFrame(token: tokA, index: 0), makeFrame(token: tokB, index: 1)]

        let bwDraft = RealPhotoArtboardDraft(
            stylePack: .warmCotton,
            filmLUTOverride: .fz05DarkroomMono,
            filmIntensityScale: 1.0
        )

        func makeSnap(_ mode: PublishMode) -> FolioSnapshot {
            let store = SurfaceStore(storageURL: storageURL, assetStore: assetStore, autoLoadBuiltInIfEmpty: false)
            store.snapshot = FolioSnapshot(
                tripId: "lut_parity_\(mode.rawValue)",
                title: "黑白同色核验",
                publishMode: mode,
                frames: frames,
                monochromeAssets: [], // Intentionally empty: monochrome MUST come from 33^3 film LUT!
                artboardDraft: bwDraft
            )
            store.rebuildEditorialSurfaceFromFrames(narrativeStyle: .editorialClassic)
            return store.snapshot
        }

        // 1) Artboard Poster
        let posterArt = try RealPhotoArtboardEngine.exportArtifactForCurrentPublishMode(from: makeSnap(.artboardPoster), assetStore: assetStore)
        defer { Set(posterArt.fileURLs.map { $0.deletingLastPathComponent() }).forEach { try? FileManager.default.removeItem(at: $0) } }
        let posterCG = try XCTUnwrap(LocalAssetStore.downsampleImage(at: posterArt.fileURLs[0], maxPixelSize: 600))
        XCTAssertLessThan(sampleMaxNormalizedChroma(of: posterCG), 0.03, "Artboard poster must apply 33^3 B&W LUT")

        // 2) Moments Grid
        let gridArt = try RealPhotoArtboardEngine.exportArtifactForCurrentPublishMode(from: makeSnap(.momentsGrid), assetStore: assetStore)
        defer { Set(gridArt.fileURLs.map { $0.deletingLastPathComponent() }).forEach { try? FileManager.default.removeItem(at: $0) } }
        let gridCG = try XCTUnwrap(LocalAssetStore.downsampleImage(at: gridArt.fileURLs[0], maxPixelSize: 600))
        XCTAssertLessThan(sampleMaxNormalizedChroma(of: gridCG), 0.02, "Moments grid must apply 33^3 B&W LUT")

        // 3) Long-Form Zine (2048px export + Wall Cover)
        let zineSnap = makeSnap(.longFormZine)
        let zineArt = try RealPhotoArtboardEngine.exportArtifactForCurrentPublishMode(from: zineSnap, assetStore: assetStore)
        defer { zineArt.fileURLs.forEach { try? FileManager.default.removeItem(at: $0) } }
        let zineCG = try XCTUnwrap(LocalAssetStore.downsampleImage(at: zineArt.fileURLs[0], maxPixelSize: 800))
        XCTAssertLessThan(sampleMaxNormalizedChroma(of: zineCG), 0.03, "Long-form zine export must apply 33^3 B&W LUT")

        let zineCover = FolioWallCoverRenderer.renderCover(for: zineSnap, maxPixelEdge: 600, assetStore: assetStore)
        let zineCoverCG = try XCTUnwrap(zineCover.cgImage)
        XCTAssertLessThan(sampleMaxNormalizedChroma(of: zineCoverCG), 0.03, "Long-form zine wall cover must apply 33^3 B&W LUT")

        // 4) 2-Photo Legacy Carousel (export + Wall Cover)
        var carouselSnap = makeSnap(.xiaohongshuCarousel)
        var d = carouselSnap.resolvedArtboardDraft()
        d.useAsCarouselCover = false
        carouselSnap.artboardDraft = d
        let carouselArt = try RealPhotoArtboardEngine.exportArtifactForCurrentPublishMode(from: carouselSnap, assetStore: assetStore)
        defer { Set(carouselArt.fileURLs.map { $0.deletingLastPathComponent() }).forEach { try? FileManager.default.removeItem(at: $0) } }
        for slideURL in carouselArt.fileURLs {
            let slideCG = try XCTUnwrap(LocalAssetStore.downsampleImage(at: slideURL, maxPixelSize: 600))
            XCTAssertLessThan(sampleMaxNormalizedChroma(of: slideCG), 0.03, "2-photo legacy carousel slide must apply 33^3 B&W LUT")
        }
        let carouselCover = FolioWallCoverRenderer.renderCover(for: carouselSnap, maxPixelEdge: 600, assetStore: assetStore)
        let carouselCoverCG = try XCTUnwrap(carouselCover.cgImage)
        XCTAssertLessThan(sampleMaxNormalizedChroma(of: carouselCoverCG), 0.03, "2-photo legacy carousel wall cover must apply 33^3 B&W LUT")
    }

    // MARK: - 10. P1-4: Ultra-Wide Panorama Preserves >=1600px Short Edge & 1:70 Extreme Strip Decodes

    func testUltraWidePanoramaPreserves300DPIPrintShortEdgeAndExtremeStripDecodes() throws {
        let dir = try makeTempDir("pano-strip")
        defer { try? FileManager.default.removeItem(at: dir) }
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))

        // 1) Synthesize 12000x2600 ultra-wide panorama & 200x14000 (1:70) extreme vertical strip
        let panoURL = dir.appendingPathComponent("panorama-12000x2600.jpg")
        try makeSolidOrGradientJPEGData(width: 12000, height: 2600, rgb: (110, 145, 175)).write(to: panoURL)

        let stripURL = dir.appendingPathComponent("strip-200x14000.jpg")
        try makeSolidOrGradientJPEGData(width: 200, height: 14000, rgb: (95, 130, 115)).write(to: stripURL)

        let stripReg = try assetStore.registerStreamingImageFile(
            at: stripURL,
            tripId: "pano_trip",
            commitRegistryImmediately: true
        )
        let panoReg = try assetStore.registerStreamingImageFile(
            at: panoURL,
            tripId: "pano_trip",
            commitRegistryImmediately: true
        )

        // Assertion 1: 1:70 extreme strip must NOT be falsely rejected by canDecodeAsset
        XCTAssertTrue(
            assetStore.canDecodeAsset(for: stripReg.token),
            "1:70 extreme strip must pass canDecodeAsset instead of collapsing to 0px in a 64px probe"
        )

        // Assertion 2: Panorama working copy preserves >= 1600px short edge for 300dpi print legibility
        let panoDiskURL = try XCTUnwrap(assetStore.fileURL(for: panoReg.token))
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(panoDiskURL as CFURL, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        let diskW = try XCTUnwrap(props[kCGImagePropertyPixelWidth] as? Int)
        let diskH = try XCTUnwrap(props[kCGImagePropertyPixelHeight] as? Int)
        let shortEdge = min(diskW, diskH)
        XCTAssertGreaterThanOrEqual(
            shortEdge,
            1600,
            "Ultra-wide panorama working copy must keep short edge >= 1600px (got \(diskW)x\(diskH))"
        )

        let exportCG = try XCTUnwrap(assetStore.loadDownsampledCGImage(for: panoReg.token, tier: .export, cacheResult: false))
        XCTAssertGreaterThanOrEqual(
            min(exportCG.width, exportCG.height),
            1600,
            "Export-tier load of panorama must retain >= 1600px short edge (got \(exportCG.width)x\(exportCG.height))"
        )

        // Assertion 3: Effective DPI on A5 trim height (210mm = 8.27 in) is >= 190 dpi (vs old 46 dpi mosaic)
        let effectiveDPIOnA5Height = Double(shortEdge) / (210.0 / 25.4)
        XCTAssertGreaterThanOrEqual(effectiveDPIOnA5Height, 180.0)

        let panoSnap = FolioSnapshot(
            tripId: "pano_trip",
            title: "全景印刷测试",
            publishMode: .artboardPoster,
            frames: [makeFrame(token: panoReg.token, index: 0, aspectRatio: Double(diskW) / Double(diskH))],
            artboardDraft: RealPhotoArtboardDraft(stylePack: .silverScope)
        )
        let pdfOut = dir.appendingPathComponent("pano-a5.pdf")
        let pdfResult = try FolioPrintPDFExporter.exportA5PrintPDF(
            from: panoSnap,
            outputURL: pdfOut,
            assetStore: assetStore
        )
        XCTAssertGreaterThan(pdfResult.fileSizeBytes, 10_000)
        XCTAssertEqual(pdfResult.pageCount, 1)
    }

    // MARK: - 11. R2 P1-1 & P1-3: Stage Preview LUT Parity + Background Vision & Video Storyboard Gate

    func testStagePreviewLUTParityAndBackgroundVisionVideoGate() async throws {
        let kitSources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/FolioZeroKit", isDirectory: true)

        // 1. P1-1: Every GradedPhotoView call site in EditorialCanvasView & EditorialCarouselView forwards filmLUT
        for rel in ["UI/EditorialCanvasView.swift", "UI/EditorialCarouselView.swift"] {
            let src = try String(contentsOf: kitSources.appendingPathComponent(rel), encoding: .utf8)
            let calls = src.components(separatedBy: "GradedPhotoView(")
            XCTAssertGreaterThan(calls.count, 1, "Expected GradedPhotoView call sites in \(rel)")
            for segment in calls.dropFirst() {
                let window = String(segment.prefix(650))
                XCTAssertTrue(
                    window.contains("filmLUT:") && window.contains("filmIntensityScale:"),
                    "Every GradedPhotoView call in \(rel) must forward filmLUT & filmIntensityScale for stage/export parity"
                )
            }
        }

        // 2. P1-3: Background gate aborts reveal-video storyboard before Metal work and skips Vision foreground matte
        FolioGPUBackgroundGate.shared.simulateBackgroundStateForTesting(true)
        defer { FolioGPUBackgroundGate.shared.simulateBackgroundStateForTesting(nil) }

        let dir = try makeTempDir("r2-bg-gate")
        defer { try? FileManager.default.removeItem(at: dir) }
        let assetStore = LocalAssetStore(baseDirectory: dir.appendingPathComponent("Assets", isDirectory: true))
        let imgURL = dir.appendingPathComponent("bg_gate.jpg")
        try makeSolidOrGradientJPEGData(width: 900, height: 1200, rgb: (72, 134, 198)).write(to: imgURL)
        let reg = try assetStore.registerStreamingImageFile(at: imgURL, tripId: "bg_gate_trip", commitRegistryImmediately: true)
        let snap = FolioSnapshot(
            tripId: "bg_gate_trip",
            title: "Background Gate Test",
            publishMode: .artboardPoster,
            frames: [makeFrame(token: reg.token, index: 0, aspectRatio: 0.75)],
            artboardDraft: RealPhotoArtboardDraft(stylePack: .warmCotton)
        )

        do {
            _ = try await FolioRevealVideoExporter.exportRevealVideo(
                from: snap,
                outputURL: dir.appendingPathComponent("bg_blocked.mp4"),
                assetStore: assetStore
            )
            XCTFail("Expected reveal video export to abort cleanly while app is backgrounded")
        } catch is FolioBackgroundGPUError {
            // Expected fail-fast background GPU protection
        }

        // Vision segmentation must be gated in background while software CI rendering still produces a valid CGImage
        let out = try XCTUnwrap(RealPhotoArtboardEngine.buildArtboard(from: snap, assetStore: assetStore))
        let (renderedCG, _) = RealPhotoArtboardEngine.render(
            output: out,
            scale: 0.35,
            strict: false,
            assetStore: assetStore
        )
        XCTAssertNotNil(renderedCG, "Software fallback render must still succeed safely when backgrounded")
    }
}
