import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreText
import CoreVideo
import Foundation

/// Pure on-device offline 4-second darkroom reveal & book-flip vertical video exporter (1080×1920, 30fps, H.264 `.mp4`).
/// Zero network calls, zero raw pixels leave device, strict per-frame `autoreleasepool` memory recycling.
public enum FolioRevealVideoExporter {
    public struct ExportConfiguration: Sendable, Equatable {
        public let width: Int
        public let height: Int
        public let fps: Int32
        public let durationSeconds: Double
        public let bitRate: Int

        public static let standardVertical = ExportConfiguration(
            width: 1080,
            height: 1920,
            fps: 30,
            durationSeconds: 4.20,
            bitRate: 12_000_000
        )

        public var totalFrames: Int {
            max(1, Int((durationSeconds * Double(fps)).rounded()))
        }

        public init(
            width: Int = 1080,
            height: Int = 1920,
            fps: Int32 = 30,
            durationSeconds: Double = 4.20,
            bitRate: Int = 12_000_000
        ) {
            self.width = width
            self.height = height
            self.fps = fps
            self.durationSeconds = durationSeconds
            self.bitRate = bitRate
        }
    }

    public struct ExportResult: Sendable, Equatable {
        public let fileURL: URL
        public let width: Int
        public let height: Int
        public let fps: Int32
        public let durationSeconds: Double
        public let frameCount: Int
        public let fileSizeBytes: Int64
    }

    public enum ExportError: LocalizedError, Sendable {
        case noRenderablePages
        case missingPhotoAsset(Int)
        case pageRenderFailed(Int)
        case writerSetupFailed(String)
        case pixelBufferPoolUnavailable
        case frameAppendFailed(String)
        case finishWritingFailed(String)

        public var errorDescription: String? {
            switch self {
            case .noRenderablePages:
                return "当前作品暂时无法生成短视频画面，请确认照片可读取后重试。"
            case .missingPhotoAsset(let pageNumber):
                return "第 \(pageNumber) 页存在缺失或无法解码的原图，已中止导出 4 秒短片。"
            case .pageRenderFailed(let pageNumber):
                return "第 \(pageNumber) 页严格渲染失败，已中止导出 4 秒短片。"
            case .writerSetupFailed(let reason):
                return "短视频编码器初始化失败：\(reason)"
            case .pixelBufferPoolUnavailable:
                return "无法申请视频帧缓冲区，请稍后重试。"
            case .frameAppendFailed(let reason):
                return "写入视频帧失败：\(reason)"
            case .finishWritingFailed(let reason):
                return "完成封装短视频失败：\(reason)"
            }
        }
    }

    private struct StoryboardAssets {
        let cover: CGImage
        let spread: CGImage
        let spreadIsWide: Bool
        let spreadLabel: String
        let featurePage: CGImage
        let featureLabel: String
        let colophonPage: CGImage?
        let issueLabel: String
        let editionLabel: String
        let title: String
    }

    // MARK: - Public Entry Point

    /// Renders a 4.2s 1080×1920 H.264 `.mp4` darkroom reveal & book-flip reel completely offline.
    public static func exportRevealVideo(
        from snapshot: FolioSnapshot,
        configuration: ExportConfiguration = .standardVertical,
        outputURL: URL? = nil,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil
    ) async throws -> ExportResult {
        _ = ArtboardFontRegistry.ensureBundledFontsRegistered()

        try Task.checkCancellation()

        let storyboard = try buildStoryboardAssets(
            from: snapshot,
            assetStore: assetStore,
            imageProvider: imageProvider
        )

        try Task.checkCancellation()

        let destinationURL: URL
        let createdTempDir: URL?
        if let outputURL {
            try FileManager.default.createDirectory(
                at: outputURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: outputURL.path) {
                try FileManager.default.removeItem(at: outputURL)
            }
            destinationURL = outputURL
            createdTempDir = nil
        } else {
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("FolioZeroExports", isDirectory: true)
                .appendingPathComponent("RevealVideo-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let issueSlug = (snapshot.issueNumber.map { String(format: "no%03d", $0) }) ?? "edition"
            destinationURL = dir.appendingPathComponent("foliozero-reveal-\(issueSlug).mp4")
            createdTempDir = dir
        }

        func removeTemporaryArtifacts() {
            try? FileManager.default.removeItem(at: destinationURL)
            if let createdTempDir {
                try? FileManager.default.removeItem(at: createdTempDir)
            }
        }

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: destinationURL, fileType: .mp4)
        } catch {
            removeTemporaryArtifacts()
            throw ExportError.writerSetupFailed(error.localizedDescription)
        }

        func abortWriterAndCleanUp() {
            if writer.status == .writing {
                writer.cancelWriting()
            }
            removeTemporaryArtifacts()
        }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: configuration.width,
            AVVideoHeightKey: configuration.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: configuration.bitRate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: Int(configuration.fps),
                AVVideoExpectedSourceFrameRateKey: Int(configuration.fps),
            ],
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ]

        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        writerInput.expectsMediaDataInRealTime = false

        let pixelBufferAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: configuration.width,
            kCVPixelBufferHeightKey as String: configuration.height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: pixelBufferAttrs
        )

        guard writer.canAdd(writerInput) else {
            removeTemporaryArtifacts()
            throw ExportError.writerSetupFailed("无法挂载视频输入轨道")
        }
        writer.add(writerInput)

        guard !Task.isCancelled else {
            removeTemporaryArtifacts()
            throw CancellationError()
        }

        guard writer.startWriting() else {
            removeTemporaryArtifacts()
            throw ExportError.writerSetupFailed(writer.error?.localizedDescription ?? "无法开始写入")
        }
        writer.startSession(atSourceTime: .zero)

        let totalFrames = configuration.totalFrames
        let fps = configuration.fps

        do {
            guard let pool = adaptor.pixelBufferPool else {
                throw ExportError.pixelBufferPoolUnavailable
            }

            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)

            for frameIdx in 0..<totalFrames {
                try Task.checkCancellation()

                var waitSpins = 0
                while !writerInput.isReadyForMoreMediaData {
                    try Task.checkCancellation()
                    if writer.status == .failed || writer.status == .cancelled {
                        throw ExportError.frameAppendFailed(writer.error?.localizedDescription ?? "编码器中断")
                    }
                    waitSpins += 1
                    if waitSpins > 2500 {
                        throw ExportError.frameAppendFailed("视频编码器等待超时")
                    }
                    try await Task.sleep(nanoseconds: 4_000_000)
                }

                try Task.checkCancellation()

                let appendError: ExportError? = autoreleasepool {
                    var pixelBufferOpt: CVPixelBuffer?
                    let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBufferOpt)
                    guard status == kCVReturnSuccess, let pixelBuffer = pixelBufferOpt else {
                        return .pixelBufferPoolUnavailable
                    }

                    CVPixelBufferLockBaseAddress(pixelBuffer, [])
                    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

                    guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
                        return .frameAppendFailed("帧缓冲区地址为空")
                    }

                    let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
                    guard let ctx = CGContext(
                        data: baseAddress,
                        width: configuration.width,
                        height: configuration.height,
                        bitsPerComponent: 8,
                        bytesPerRow: bytesPerRow,
                        space: colorSpace,
                        bitmapInfo: bitmapInfo.rawValue
                    ) else {
                        return .frameAppendFailed("无法创建帧绘制上下文")
                    }

                    ctx.interpolationQuality = .high
                    ctx.setAllowsAntialiasing(true)
                    ctx.setShouldAntialias(true)
                    ctx.setAllowsFontSmoothing(true)
                    ctx.setShouldSmoothFonts(true)

                    let timeSeconds = Double(frameIdx) / Double(fps)
                    drawFrame(
                        in: ctx,
                        size: CGSize(width: configuration.width, height: configuration.height),
                        time: timeSeconds,
                        duration: configuration.durationSeconds,
                        storyboard: storyboard,
                        colorSpace: colorSpace
                    )

                    let presentationTime = CMTime(value: CMTimeValue(frameIdx), timescale: fps)
                    if !adaptor.append(pixelBuffer, withPresentationTime: presentationTime) {
                        return .frameAppendFailed(writer.error?.localizedDescription ?? "append 返回 false")
                    }
                    return nil
                }

                if let appendError {
                    throw appendError
                }
            }

            try Task.checkCancellation()
            writerInput.markAsFinished()
            await writer.finishWriting()

            if Task.isCancelled {
                throw CancellationError()
            }

            guard writer.status == .completed else {
                throw ExportError.finishWritingFailed(writer.error?.localizedDescription ?? "状态异常(\(writer.status.rawValue))")
            }
        } catch {
            abortWriterAndCleanUp()
            throw error
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: destinationURL.path)
        let sizeBytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        guard sizeBytes > 0 else {
            removeTemporaryArtifacts()
            throw ExportError.finishWritingFailed("生成的短视频文件为空")
        }

        return ExportResult(
            fileURL: destinationURL,
            width: configuration.width,
            height: configuration.height,
            fps: fps,
            durationSeconds: Double(totalFrames) / Double(fps),
            frameCount: totalFrames,
            fileSizeBytes: sizeBytes
        )
    }

    // MARK: - Storyboard Asset Resolution (100% On-Device)

    private static func buildStoryboardAssets(
        from snapshot: FolioSnapshot,
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) throws -> StoryboardAssets {
        let draft = snapshot.resolvedArtboardDraft()
        let pack = draft.stylePack ?? FolioStylePack.inferred(from: draft.layoutKind)
        let issueLabel = snapshot.formattedIssueNumber
        let resolvedTitle: String = {
            let custom = draft.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !custom.isEmpty { return custom }
            let anchor = snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !anchor.isEmpty { return anchor }
            let snapTitle = snapshot.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return snapTitle.isEmpty ? "零印私人画刊" : snapTitle
        }()

        // Strictly respect current publishMode & active selection (single-poster mode never pulls unselected pool photos)
        let resolvedScope = RealPhotoArtboardEngine.resolvePublishScopedOutputs(
            from: snapshot,
            assetStore: assetStore,
            imageProvider: imageProvider
        )
        let outputs = resolvedScope.outputs
        guard !outputs.isEmpty else {
            throw ExportError.noRenderablePages
        }

        // Pre-verify every photo referenced across the active pages is readable & decodable (never draw X placeholder!)
        for (idx, pageOut) in outputs.enumerated() {
            if hasMissingOrUndecodablePhoto(
                in: pageOut.document.nodes,
                assetStore: assetStore,
                imageProvider: imageProvider
            ) {
                throw ExportError.missingPhotoAsset(idx + 1)
            }
        }

        if resolvedScope.isMultiPageDeck {
            let contactItems = RealPhotoArtboardEngine.buildContactSheetItems(from: outputs)

            // 1. Cover page (index 0) — strict render only
            let coverCG = try renderOutputStrict(
                outputs[0],
                pageNumber: 1,
                scale: 1.0,
                assetStore: assetStore,
                imageProvider: imageProvider
            )

            // 2. Colophon page (last page if colophon) — strict render if present
            var colophonCG: CGImage?
            var colophonIdx: Int?
            if let lastIdx = outputs.indices.last,
               outputs[lastIdx].document.direction.axes.layout == "colophon"
                || outputs[lastIdx].document.id.contains("_colophon_")
            {
                colophonIdx = lastIdx
                colophonCG = try renderOutputStrict(
                    outputs[lastIdx],
                    pageNumber: lastIdx + 1,
                    scale: 1.0,
                    assetStore: assetStore,
                    imageProvider: imageProvider
                )
            }

            // 3. Best spread (prefer real cross-spread pair; otherwise compose 2 interior pages side-by-side with spine shadow)
            var spreadCG: CGImage?
            var spreadIsWide = false
            var spreadLabel = "SPREAD · 02–03"
            var usedSpreadIndices = Set<Int>()

            for item in contactItems {
                if case .crossSpreadPair(let leftIdx, let rightIdx, _) = item,
                   leftIdx < outputs.count, rightIdx < outputs.count
                {
                    let leftImg = try renderOutputStrict(
                        outputs[leftIdx],
                        pageNumber: leftIdx + 1,
                        scale: 1.0,
                        assetStore: assetStore,
                        imageProvider: imageProvider
                    )
                    let rightImg = try renderOutputStrict(
                        outputs[rightIdx],
                        pageNumber: rightIdx + 1,
                        scale: 1.0,
                        assetStore: assetStore,
                        imageProvider: imageProvider
                    )
                    guard let merged = ArtboardNativeRenderer.shared.composeCrossSpreadImage(
                        left: leftImg,
                        right: rightImg,
                        addSpineShadow: true
                    ) else {
                        throw ExportError.pageRenderFailed(leftIdx + 1)
                    }
                    spreadCG = merged
                    spreadIsWide = true
                    spreadLabel = String(format: "SPREAD · %02d–%02d", leftIdx + 1, rightIdx + 1)
                    usedSpreadIndices.insert(leftIdx)
                    usedSpreadIndices.insert(rightIdx)
                    break
                }
            }

            let nonCoverNonColophonIndices = outputs.indices.filter { $0 != 0 && $0 != colophonIdx }
            if spreadCG == nil {
                if nonCoverNonColophonIndices.count >= 2 {
                    let lIdx = nonCoverNonColophonIndices[0]
                    let rIdx = nonCoverNonColophonIndices[1]
                    let lImg = try renderOutputStrict(
                        outputs[lIdx],
                        pageNumber: lIdx + 1,
                        scale: 1.0,
                        assetStore: assetStore,
                        imageProvider: imageProvider
                    )
                    let rImg = try renderOutputStrict(
                        outputs[rIdx],
                        pageNumber: rIdx + 1,
                        scale: 1.0,
                        assetStore: assetStore,
                        imageProvider: imageProvider
                    )
                    guard let merged = ArtboardNativeRenderer.shared.composeCrossSpreadImage(
                        left: lImg,
                        right: rImg,
                        addSpineShadow: true
                    ) else {
                        throw ExportError.pageRenderFailed(lIdx + 1)
                    }
                    spreadCG = merged
                    spreadIsWide = true
                    spreadLabel = String(format: "SPREAD · %02d–%02d", lIdx + 1, rIdx + 1)
                    usedSpreadIndices.insert(lIdx)
                    usedSpreadIndices.insert(rIdx)
                } else if let firstInner = nonCoverNonColophonIndices.first {
                    let img = try renderOutputStrict(
                        outputs[firstInner],
                        pageNumber: firstInner + 1,
                        scale: 1.0,
                        assetStore: assetStore,
                        imageProvider: imageProvider
                    )
                    spreadCG = img
                    spreadIsWide = false
                    spreadLabel = String(format: "PAGE · %02d", firstInner + 1)
                    usedSpreadIndices.insert(firstInner)
                }
            }

            // 4. Feature highlight page (distinct from cover & spread if possible)
            let featureIdx = nonCoverNonColophonIndices.last(where: { !usedSpreadIndices.contains($0) })
                ?? nonCoverNonColophonIndices.last
                ?? 0
            let featureCG: CGImage
            if featureIdx == 0 {
                featureCG = coverCG
            } else {
                featureCG = try renderOutputStrict(
                    outputs[featureIdx],
                    pageNumber: featureIdx + 1,
                    scale: 1.0,
                    assetStore: assetStore,
                    imageProvider: imageProvider
                )
            }
            let featureLabel = String(format: "PAGE · %02d / %02d", featureIdx + 1, outputs.count)

            return StoryboardAssets(
                cover: coverCG,
                spread: spreadCG ?? coverCG,
                spreadIsWide: spreadIsWide,
                spreadLabel: spreadLabel,
                featurePage: featureCG,
                featureLabel: featureLabel,
                colophonPage: colophonCG,
                issueLabel: issueLabel,
                editionLabel: pack.displayName,
                title: resolvedTitle
            )
        }

        // Single poster / small-set mode: strictly render the active poster selection (never pull unselected pool photos)
        let posterOutput = outputs[0]
        let coverCG = try renderOutputStrict(
            posterOutput,
            pageNumber: 1,
            scale: 1.0,
            assetStore: assetStore,
            imageProvider: imageProvider
        )

        // Build an alternate plate strictly from the publish-scoped snapshot & selected poster tokens
        // (never from the unscoped full snapshot, so <=4 eligible photos cannot backfill unselected pool frames)
        let altSnapshot: FolioSnapshot = {
            var copy = resolvedScope.scopedSnapshot
            copy.curatedArtboardDeck = nil
            var d = copy.resolvedArtboardDraft()
            d.toneVariantIndex = (d.toneVariantIndex + 1) % 3
            let allowedSet = Set(posterOutput.includedTokens)
            if !allowedSet.isEmpty {
                if let curated = copy.curatedArtboardDocument,
                   !photoAssetTokens(in: curated.nodes).isSubset(of: allowedSet)
                {
                    copy.curatedArtboardDocument = nil
                }
                if copy.curatedArtboardDocument == nil {
                    let filteredFrames = copy.frames.filter { allowedSet.contains($0.assetToken) }
                    if !filteredFrames.isEmpty {
                        copy.frames = filteredFrames
                    }
                    d.selectedTokens = posterOutput.includedTokens
                    if let lockedCover = copy.userLockedCoverToken, !allowedSet.contains(lockedCover) {
                        copy.userLockedCoverToken = nil
                    }
                    if let lockedClosing = copy.userLockedClosingToken, !allowedSet.contains(lockedClosing) {
                        copy.userLockedClosingToken = nil
                    }
                }
            }
            copy.artboardDraft = d
            return copy
        }()
        let altCG: CGImage
        if let altOut = RealPhotoArtboardEngine.buildArtboard(from: altSnapshot, assetStore: assetStore, imageProvider: imageProvider) {
            altCG = try renderOutputStrict(
                altOut,
                pageNumber: 1,
                scale: 1.0,
                assetStore: assetStore,
                imageProvider: imageProvider
            )
        } else {
            altCG = coverCG
        }
        let spreadCG = ArtboardNativeRenderer.shared.composeCrossSpreadImage(
            left: coverCG,
            right: altCG,
            addSpineShadow: true
        ) ?? coverCG

        return StoryboardAssets(
            cover: coverCG,
            spread: spreadCG,
            spreadIsWide: spreadCG.width > spreadCG.height,
            spreadLabel: "SPREAD · 01–02",
            featurePage: altCG,
            featureLabel: "EDITION · \(pack.displayName)",
            colophonPage: nil,
            issueLabel: issueLabel,
            editionLabel: pack.displayName,
            title: resolvedTitle
        )
    }

    private static func renderOutputStrict(
        _ output: RealPhotoArtboardOutput,
        pageNumber: Int,
        scale: Double,
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) throws -> CGImage {
        let (cg, report) = RealPhotoArtboardEngine.render(
            output: output,
            scale: scale,
            strict: true,
            assetStore: assetStore,
            imageProvider: imageProvider
        )
        guard let cg else {
            throw ExportError.missingPhotoAsset(pageNumber)
        }
        guard report.unresolvedViolations.isEmpty else {
            throw ExportError.pageRenderFailed(pageNumber)
        }
        return cg
    }

    private static func photoAssetTokens(in nodes: [ArtboardNode]) -> Set<String> {
        var tokens = Set<String>()
        for node in nodes {
            switch node {
            case .photo(let photoNode):
                tokens.insert(photoNode.asset)
            case .group(let groupNode):
                tokens.formUnion(photoAssetTokens(in: groupNode.children))
            default:
                break
            }
        }
        return tokens
    }

    private static func hasMissingOrUndecodablePhoto(
        in nodes: [ArtboardNode],
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) -> Bool {
        for node in nodes {
            switch node {
            case .photo(let photoNode):
                if let customProvider = imageProvider {
                    if customProvider(photoNode.asset) == nil {
                        return true
                    }
                } else if assetStore.loadDownsampledCGImage(for: photoNode.asset, tier: .export) == nil {
                    return true
                }
            case .group(let groupNode):
                if hasMissingOrUndecodablePhoto(in: groupNode.children, assetStore: assetStore, imageProvider: imageProvider) {
                    return true
                }
            default:
                break
            }
        }
        return false
    }

    // MARK: - Editorial 3-Act Frame Renderer (1080×1920, Restrained Darkroom Rhythm)

    private static func drawFrame(
        in ctx: CGContext,
        size: CGSize,
        time t: Double,
        duration: Double,
        storyboard: StoryboardAssets,
        colorSpace: CGColorSpace
    ) {
        let w = size.width
        let h = size.height

        // 1. Matte darkroom backdrop (#0B0B0C) with subtle warm darkroom studio vignette
        let bgColor = makeColor(hex: "#0B0B0C", alpha: 1.0, in: colorSpace)
        ctx.setFillColor(bgColor)
        ctx.fill(CGRect(origin: .zero, size: size))

        let glowColors = [
            makeColor(hex: "#191614", alpha: 0.72, in: colorSpace),
            makeColor(hex: "#0B0B0C", alpha: 0.0, in: colorSpace),
        ] as CFArray
        if let radial = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
            ctx.drawRadialGradient(
                radial,
                startCenter: CGPoint(x: w * 0.5, y: h * 0.54),
                startRadius: 20,
                endCenter: CGPoint(x: w * 0.5, y: h * 0.54),
                endRadius: w * 0.88,
                options: [.drawsAfterEndLocation]
            )
        }

        // Top subtle archival header (fades in smoothly 0.00s -> 0.30s, stays restrained throughout)
        let headerAlpha = smoothstep(0.0, 0.30, t)
        drawTopHeader(
            in: ctx,
            canvasSize: size,
            issueLabel: storyboard.issueLabel,
            editionLabel: storyboard.editionLabel,
            alpha: headerAlpha,
            colorSpace: colorSpace
        )

        // Subtle footer rule & progress filament
        let progress = max(0.0, min(1.0, t / max(0.1, duration)))
        drawFooterFilament(
            in: ctx,
            canvasSize: size,
            progress: progress,
            alpha: headerAlpha,
            colorSpace: colorSpace
        )

        // Stage card metrics (portrait 3:4 card centered in safe zone)
        let portraitCardW: CGFloat = 820
        let portraitCardH: CGFloat = portraitCardW * 4.0 / 3.0 // 1093.33
        let portraitCardOriginY: CGFloat = (h - portraitCardH) * 0.5 - 12 // slightly below visual center in top-down coords

        // Act 1: 0.00s – 1.04s -> Darkroom developing reveal of the Cover
        if t < 1.04 {
            let developT = smoothstep(0.05, 0.92, t)
            let scale = 0.955 + 0.045 * easeOutCubic(min(1.0, t / 1.04))
            let cardW = portraitCardW * scale
            let cardH = portraitCardH * scale
            let cardRect = topDownRect(
                x: (w - cardW) * 0.5,
                y: portraitCardOriginY + (portraitCardH - cardH) * 0.5,
                w: cardW,
                h: cardH,
                canvasH: h
            )

            // Darkroom chemical bath glow underneath card as it emerges
            let paperBaseAlpha = 0.25 + 0.75 * developT
            drawCardShadow(in: ctx, rect: cardRect, opacity: 0.55 * paperBaseAlpha, colorSpace: colorSpace)

            // Subtle darkroom warm-copper paper tray before image fully develops
            ctx.saveGState()
            ctx.setFillColor(makeColor(hex: "#161412", alpha: paperBaseAlpha, in: colorSpace))
            ctx.fill(cardRect)
            ctx.restoreGState()

            // Cover emerging smoothly from darkroom tray (never pure black at 0.3s)
            let imageAlpha = 0.24 + 0.76 * developT
            ctx.saveGState()
            ctx.setAlpha(imageAlpha)
            ctx.draw(storyboard.cover, in: cardRect)
            // Subtle warm copper developing veil fading away as chemical development settles
            let veilAlpha = (1.0 - developT) * 0.34
            if veilAlpha > 0.005 {
                ctx.setBlendMode(.multiply)
                ctx.setFillColor(makeColor(hex: "#C5986B", alpha: veilAlpha, in: colorSpace))
                ctx.fill(cardRect)
            }
            ctx.restoreGState()

            drawHairlineBorder(in: ctx, rect: cardRect, alpha: 0.22 * paperBaseAlpha, colorSpace: colorSpace)
            drawStageCaption(
                in: ctx,
                canvasSize: size,
                text: "COVER  ·  \(storyboard.issueLabel)",
                alpha: smoothstep(0.18, 0.55, t),
                colorSpace: colorSpace
            )
            return
        }

        // Act 2A: 1.04s – 1.54s -> Tactile Book Flip from Cover to Open Spread
        if t < 1.54 {
            let flipP = smoothstep(1.04, 1.54, t)
            let spreadRect = computeSpreadPresentationRect(
                canvasSize: size,
                isWide: storyboard.spreadIsWide,
                panProgress: 0.0
            )
            // Expand open spread smoothly from portrait book width to full open-spread width as cover folds open
            let openEase = easeOutCubic(flipP)
            let revealedW = portraitCardW + (spreadRect.frame.width - portraitCardW) * openEase
            let revealedFrame = CGRect(
                x: spreadRect.frame.midX - revealedW * 0.5,
                y: spreadRect.frame.minY,
                width: revealedW,
                height: spreadRect.frame.height
            )

            // Underlying open spread emerging smoothly as cover lifts
            drawCardShadow(in: ctx, rect: revealedFrame, opacity: 0.52 * smoothstep(0.10, 0.85, flipP), colorSpace: colorSpace)
            drawClippedSpread(
                in: ctx,
                image: storyboard.spread,
                frame: revealedFrame,
                imageRect: spreadRect.imageRect,
                alpha: 0.45 + 0.55 * flipP,
                colorSpace: colorSpace
            )

            // Turning cover leaf folding toward left book spine
            let foldProgress = easeInOutCubic(flipP)
            let visibleWidthFactor = max(0.0, cos(foldProgress * .pi * 0.5))
            if visibleWidthFactor > 0.01 {
                let leafW = portraitCardW * visibleWidthFactor
                let leafX = (w - portraitCardW) * 0.5
                let leafRect = topDownRect(
                    x: leafX,
                    y: portraitCardOriginY,
                    w: leafW,
                    h: portraitCardH,
                    canvasH: h
                )

                // Cast dynamic soft page-turn shadow to the right of the turning edge
                let castShadowW = min(220, 40 + 180 * sin(foldProgress * .pi))
                let castRect = CGRect(x: leafRect.maxX, y: leafRect.minY, width: castShadowW, height: leafRect.height)
                drawLinearShadow(
                    in: ctx,
                    rect: castRect,
                    startAlpha: 0.44 * (1.0 - foldProgress * 0.5),
                    endAlpha: 0.0,
                    colorSpace: colorSpace
                )

                ctx.saveGState()
                ctx.setAlpha(max(0.0, 1.0 - smoothstep(0.80, 1.0, flipP)))
                ctx.draw(storyboard.cover, in: leafRect)
                // Darken turning cover slightly as angle increases away from studio light
                ctx.setFillColor(makeColor(hex: "#0B0B0C", alpha: 0.36 * foldProgress, in: colorSpace))
                ctx.fill(leafRect)
                // Fine warm edge highlight along the turning paper edge
                ctx.setFillColor(makeColor(hex: "#F4F2ED", alpha: 0.28 * sin(foldProgress * .pi), in: colorSpace))
                ctx.fill(CGRect(x: max(leafRect.minX, leafRect.maxX - 3), y: leafRect.minY, width: 3, height: leafRect.height))
                ctx.restoreGState()
            }

            drawStageCaption(
                in: ctx,
                canvasSize: size,
                text: storyboard.spreadLabel,
                alpha: smoothstep(0.20, 0.90, flipP),
                colorSpace: colorSpace
            )
            return
        }

        // Act 2B: 1.54s – 2.48s -> Open Cross-Spread Showcase with Calm Breathing Push & Spine Shadow (Zero Edge Cropping)
        if t < 2.48 {
            let localP = (t - 1.54) / (2.48 - 1.54)
            let easedPan = easeInOutSine(localP)
            let spreadRect = computeSpreadPresentationRect(
                canvasSize: size,
                isWide: storyboard.spreadIsWide,
                panProgress: easedPan
            )

            drawCardShadow(in: ctx, rect: spreadRect.frame, opacity: 0.58, colorSpace: colorSpace)
            drawClippedSpread(
                in: ctx,
                image: storyboard.spread,
                frame: spreadRect.frame,
                imageRect: spreadRect.imageRect,
                alpha: 1.0,
                colorSpace: colorSpace
            )
            drawHairlineBorder(in: ctx, rect: spreadRect.frame, alpha: 0.24, colorSpace: colorSpace)

            drawStageCaption(
                in: ctx,
                canvasSize: size,
                text: storyboard.spreadLabel,
                alpha: 1.0,
                colorSpace: colorSpace
            )
            return
        }

        // Act 2C: 2.48s – 3.04s -> Clean Page Turn to Feature Inner Plate
        if t < 3.04 {
            let localT = t - 2.48
            let turnP = smoothstep(0.0, 0.28, localT)
            let settleScale = 0.985 + 0.015 * easeOutCubic(min(1.0, localT / 0.56))
            let cardW = portraitCardW * settleScale
            let cardH = portraitCardH * settleScale
            let cardRect = topDownRect(
                x: (w - cardW) * 0.5,
                y: portraitCardOriginY + (portraitCardH - cardH) * 0.5,
                w: cardW,
                h: cardH,
                canvasH: h
            )

            drawCardShadow(in: ctx, rect: cardRect, opacity: 0.56 * (0.45 + 0.55 * turnP), colorSpace: colorSpace)
            ctx.saveGState()
            ctx.setAlpha(0.25 + 0.75 * turnP)
            ctx.draw(storyboard.featurePage, in: cardRect)
            ctx.restoreGState()
            drawHairlineBorder(in: ctx, rect: cardRect, alpha: 0.22 * turnP, colorSpace: colorSpace)

            // Outgoing spread folding cleanly out on left spine during first 0.28s
            if turnP < 0.99 {
                let fold = easeInOutCubic(turnP)
                let spreadRect = computeSpreadPresentationRect(
                    canvasSize: size,
                    isWide: storyboard.spreadIsWide,
                    panProgress: 1.0
                )
                let remainingW = spreadRect.frame.width * max(0.0, cos(fold * .pi * 0.5))
                if remainingW > 2 {
                    let foldFrame = CGRect(
                        x: spreadRect.frame.minX,
                        y: spreadRect.frame.minY,
                        width: remainingW,
                        height: spreadRect.frame.height
                    )
                    ctx.saveGState()
                    ctx.setAlpha(1.0 - fold)
                    ctx.clip(to: foldFrame)
                    ctx.draw(storyboard.spread, in: spreadRect.imageRect)
                    ctx.setFillColor(makeColor(hex: "#0B0B0C", alpha: 0.35 * fold, in: colorSpace))
                    ctx.fill(foldFrame)
                    ctx.restoreGState()
                }
            }

            drawStageCaption(
                in: ctx,
                canvasSize: size,
                text: storyboard.featureLabel,
                alpha: smoothstep(0.10, 0.30, localT),
                colorSpace: colorSpace
            )
            return
        }

        // Act 3A: 3.04s – 3.16s -> Crisp Darkroom Dip-to-Black Transition (Zero Ghosted Double-Text Overlap)
        if t < 3.16 {
            let dipP = (t - 3.04) / 0.12
            if dipP < 0.5 {
                let fadeOut = 1.0 - (dipP * 2.0)
                let prevRect = topDownRect(
                    x: (w - portraitCardW) * 0.5,
                    y: portraitCardOriginY,
                    w: portraitCardW,
                    h: portraitCardH,
                    canvasH: h
                )
                ctx.saveGState()
                ctx.setAlpha(fadeOut)
                ctx.draw(storyboard.featurePage, in: prevRect)
                ctx.restoreGState()
            } else {
                let fadeIn = (dipP - 0.5) * 2.0
                drawFinaleColophonAct(
                    in: ctx,
                    canvasSize: size,
                    storyboard: storyboard,
                    alpha: fadeIn,
                    colorSpace: colorSpace
                )
            }
            return
        }

        // Act 3B: 3.16s – 4.20s -> Colophon & Developing Copper Zero-Byte Seal Steady Finale (1.04s crystal-clear hold)
        drawFinaleColophonAct(
            in: ctx,
            canvasSize: size,
            storyboard: storyboard,
            alpha: 1.0,
            colorSpace: colorSpace
        )
    }

    // MARK: - Sub-Drawing Primitives

    private static func computeSpreadPresentationRect(
        canvasSize: CGSize,
        isWide: Bool,
        panProgress: Double
    ) -> (frame: CGRect, imageRect: CGRect) {
        let w = canvasSize.width
        let h = canvasSize.height

        if isWide {
            // Exact 3:2 aspect ratio matching 2400×1600 spreads with subtle breathing scale (zero edge/folio clipping)
            let baseW: CGFloat = 984
            let baseH: CGFloat = baseW / 1.50 // 656
            let breathScale = 0.985 + 0.025 * CGFloat(max(0.0, min(1.0, panProgress)))
            let frameW = (baseW * breathScale).rounded()
            let frameH = (baseH * breathScale).rounded()
            let frameRect = topDownRect(
                x: (w - frameW) * 0.5,
                y: (h - frameH) * 0.5 - 8,
                w: frameW,
                h: frameH,
                canvasH: h
            )
            return (frameRect, frameRect)
        } else {
            let frameW: CGFloat = 820
            let frameH: CGFloat = frameW * 4.0 / 3.0
            let frameRect = topDownRect(
                x: (w - frameW) * 0.5,
                y: (h - frameH) * 0.5 - 12,
                w: frameW,
                h: frameH,
                canvasH: h
            )
            let scale = 1.0 + 0.025 * CGFloat(panProgress)
            let drawW = frameW * scale
            let drawH = frameH * scale
            let imageRect = CGRect(
                x: frameRect.midX - drawW * 0.5,
                y: frameRect.midY - drawH * 0.5,
                width: drawW,
                height: drawH
            )
            return (frameRect, imageRect)
        }
    }

    private static func drawClippedSpread(
        in ctx: CGContext,
        image: CGImage,
        frame: CGRect,
        imageRect: CGRect,
        alpha: CGFloat,
        colorSpace: CGColorSpace
    ) {
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.clip(to: frame)
        ctx.draw(image, in: imageRect)

        // Reinforce delicate center spine crease inside the open spread
        let spineX = imageRect.midX
        let span: CGFloat = 32
        let spineColors = [
            makeColor(hex: "#000000", alpha: 0.0, in: colorSpace),
            makeColor(hex: "#000000", alpha: 0.22, in: colorSpace),
            makeColor(hex: "#FFFFFF", alpha: 0.07, in: colorSpace),
            makeColor(hex: "#000000", alpha: 0.0, in: colorSpace),
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: spineColors, locations: [0.0, 0.48, 0.54, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: spineX - span, y: frame.midY),
                end: CGPoint(x: spineX + span, y: frame.midY),
                options: []
            )
        }
        ctx.restoreGState()
    }

    private static func drawFinaleColophonAct(
        in ctx: CGContext,
        canvasSize: CGSize,
        storyboard: StoryboardAssets,
        alpha: CGFloat,
        colorSpace: CGColorSpace
    ) {
        let w = canvasSize.width
        let h = canvasSize.height

        ctx.saveGState()
        ctx.setAlpha(alpha)

        if let colophonCG = storyboard.colophonPage {
            // Render the authentic Colophon page card prominently in the upper-center gallery zone
            let cardW: CGFloat = 710
            let cardH: CGFloat = cardW * 4.0 / 3.0 // 946.67
            let cardTopY: CGFloat = 310
            let cardRect = topDownRect(
                x: (w - cardW) * 0.5,
                y: cardTopY,
                w: cardW,
                h: cardH,
                canvasH: h
            )
            drawCardShadow(in: ctx, rect: cardRect, opacity: 0.56, colorSpace: colorSpace)
            ctx.draw(colophonCG, in: cardRect)
            drawHairlineBorder(in: ctx, rect: cardRect, alpha: 0.30, colorSpace: colorSpace)

            // Developing Copper Zero-Byte Seal Box anchored crisply below the colophon card
            drawCopperSealBox(
                in: ctx,
                canvasSize: canvasSize,
                topY: cardTopY + cardH + 64,
                colorSpace: colorSpace
            )
        } else {
            // Editorial Darkroom Typography Finale when no standalone colophon plate exists
            let copper = makeColor(hex: "#D9A066", alpha: 1.0, in: colorSpace)
            let ink = makeColor(hex: "#F4F2ED", alpha: 1.0, in: colorSpace)
            let muted = makeColor(hex: "#A8A49E", alpha: 1.0, in: colorSpace)

            drawCenteredText(
                in: ctx,
                text: storyboard.issueLabel,
                fontName: "InstrumentSerif-Italic",
                fallbackSize: 132,
                size: 132,
                color: ink,
                tracking: -1.5,
                topDownCenterY: 640,
                canvasSize: canvasSize
            )

            drawCenteredText(
                in: ctx,
                text: storyboard.title,
                fontName: "SourceHanSerifSC-Heavy",
                fallbackSize: 44,
                size: 44,
                color: ink,
                tracking: 5.0,
                topDownCenterY: 790,
                canvasSize: canvasSize
            )

            drawCenteredText(
                in: ctx,
                text: "\(storyboard.editionLabel)  ·  本机暗房离线冲洗",
                fontName: "PingFangSC-Regular",
                fallbackSize: 24,
                size: 24,
                color: muted,
                tracking: 3.0,
                topDownCenterY: 868,
                canvasSize: canvasSize
            )

            // Hairline copper divider
            let ruleRect = topDownRect(x: w * 0.5 - 120, y: 954, w: 240, h: 1.5, canvasH: h)
            ctx.setFillColor(copper)
            ctx.fill(ruleRect)

            drawCopperSealBox(
                in: ctx,
                canvasSize: canvasSize,
                topY: 1030,
                colorSpace: colorSpace
            )
        }

        ctx.restoreGState()
    }

    private static func drawCopperSealBox(
        in ctx: CGContext,
        canvasSize: CGSize,
        topY: CGFloat,
        colorSpace: CGColorSpace
    ) {
        let w = canvasSize.width
        let h = canvasSize.height
        let boxW: CGFloat = 820
        let boxH: CGFloat = 158
        let rect = topDownRect(x: (w - boxW) * 0.5, y: topY, w: boxW, h: boxH, canvasH: h)

        let copper = makeColor(hex: "#D9A066", alpha: 1.0, in: colorSpace)
        let copperSoft = makeColor(hex: "#D9A066", alpha: 0.10, in: colorSpace)
        let muted = makeColor(hex: "#B5AFA6", alpha: 0.92, in: colorSpace)

        ctx.saveGState()
        ctx.setFillColor(copperSoft)
        ctx.fill(rect)
        ctx.setStrokeColor(copper)
        ctx.setLineWidth(1.8)
        ctx.stroke(rect)
        // Inner fine framing rule for press-edition feel
        ctx.setStrokeColor(makeColor(hex: "#D9A066", alpha: 0.35, in: colorSpace))
        ctx.setLineWidth(0.9)
        ctx.stroke(rect.insetBy(dx: 7, dy: 7))
        ctx.restoreGState()

        drawCenteredText(
            in: ctx,
            text: "本刊原图 0 字节离机印制 · FolioZero",
            fontName: "SourceHanSerifSC-Heavy",
            fallbackSize: 30,
            size: 30,
            color: copper,
            tracking: 2.2,
            topDownCenterY: topY + 58,
            canvasSize: canvasSize
        )

        drawCenteredText(
            in: ctx,
            text: "ZERO BYTES OFF-DEVICE  ·  PRINTED LOCALLY",
            fontName: "JetBrainsMono-Medium",
            fallbackSize: 16,
            size: 16,
            color: muted,
            tracking: 3.2,
            topDownCenterY: topY + 110,
            canvasSize: canvasSize
        )
    }

    private static func drawTopHeader(
        in ctx: CGContext,
        canvasSize: CGSize,
        issueLabel: String,
        editionLabel: String,
        alpha: CGFloat,
        colorSpace: CGColorSpace
    ) {
        guard alpha > 0.01 else { return }
        let w = canvasSize.width
        let h = canvasSize.height
        let copper = makeColor(hex: "#D9A066", alpha: alpha, in: colorSpace)
        let muted = makeColor(hex: "#9E9B95", alpha: 0.85 * alpha, in: colorSpace)

        drawCenteredText(
            in: ctx,
            text: "零 · 印   FOLIOZERO   ·   \(issueLabel.uppercased())",
            fontName: "JetBrainsMono-Medium",
            fallbackSize: 21,
            size: 21,
            color: copper,
            tracking: 3.8,
            topDownCenterY: 164,
            canvasSize: canvasSize
        )

        drawCenteredText(
            in: ctx,
            text: editionLabel,
            fontName: "PingFangSC-Regular",
            fallbackSize: 20,
            size: 20,
            color: muted,
            tracking: 4.5,
            topDownCenterY: 208,
            canvasSize: canvasSize
        )

        let ruleRect = topDownRect(x: w * 0.5 - 160, y: 244, w: 320, h: 1.0, canvasH: h)
        ctx.saveGState()
        ctx.setFillColor(makeColor(hex: "#D9A066", alpha: 0.32 * alpha, in: colorSpace))
        ctx.fill(ruleRect)
        ctx.restoreGState()
    }

    private static func drawStageCaption(
        in ctx: CGContext,
        canvasSize: CGSize,
        text: String,
        alpha: CGFloat,
        colorSpace: CGColorSpace
    ) {
        guard alpha > 0.01 else { return }
        let color = makeColor(hex: "#A8A49E", alpha: 0.86 * alpha, in: colorSpace)
        drawCenteredText(
            in: ctx,
            text: text,
            fontName: "JetBrainsMono-Medium",
            fallbackSize: 19,
            size: 19,
            color: color,
            tracking: 3.4,
            topDownCenterY: 1628,
            canvasSize: canvasSize
        )
    }

    private static func drawFooterFilament(
        in ctx: CGContext,
        canvasSize: CGSize,
        progress: Double,
        alpha: CGFloat,
        colorSpace: CGColorSpace
    ) {
        guard alpha > 0.01 else { return }
        let w = canvasSize.width
        let h = canvasSize.height
        let trackW: CGFloat = 460
        let trackX = (w - trackW) * 0.5
        let trackY: CGFloat = 1712

        ctx.saveGState()
        ctx.setFillColor(makeColor(hex: "#2C2C30", alpha: 0.72 * alpha, in: colorSpace))
        ctx.fill(topDownRect(x: trackX, y: trackY, w: trackW, h: 2.0, canvasH: h))

        let activeW = trackW * CGFloat(max(0.0, min(1.0, progress)))
        ctx.setFillColor(makeColor(hex: "#D9A066", alpha: 0.88 * alpha, in: colorSpace))
        ctx.fill(topDownRect(x: trackX, y: trackY, w: activeW, h: 2.0, canvasH: h))
        ctx.restoreGState()

        drawCenteredText(
            in: ctx,
            text: "DARKROOM PRINT  ·  0 BYTES OFF-DEVICE",
            fontName: "JetBrainsMono-Regular",
            fallbackSize: 15,
            size: 15,
            color: makeColor(hex: "#7E7A74", alpha: 0.85 * alpha, in: colorSpace),
            tracking: 3.0,
            topDownCenterY: 1756,
            canvasSize: canvasSize
        )
    }

    private static func drawCardShadow(
        in ctx: CGContext,
        rect: CGRect,
        opacity: CGFloat,
        colorSpace: CGColorSpace
    ) {
        guard opacity > 0.01 else { return }
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -22),
            blur: 48,
            color: makeColor(hex: "#000000", alpha: opacity, in: colorSpace)
        )
        ctx.setFillColor(makeColor(hex: "#0B0B0C", alpha: 1.0, in: colorSpace))
        ctx.fill(rect)
        ctx.restoreGState()
    }

    private static func drawHairlineBorder(
        in ctx: CGContext,
        rect: CGRect,
        alpha: CGFloat,
        colorSpace: CGColorSpace
    ) {
        guard alpha > 0.01 else { return }
        ctx.saveGState()
        ctx.setStrokeColor(makeColor(hex: "#F4F2ED", alpha: alpha, in: colorSpace))
        ctx.setLineWidth(1.2)
        ctx.stroke(rect)
        ctx.restoreGState()
    }

    private static func drawLinearShadow(
        in ctx: CGContext,
        rect: CGRect,
        startAlpha: CGFloat,
        endAlpha: CGFloat,
        colorSpace: CGColorSpace
    ) {
        guard rect.width > 1, rect.height > 1 else { return }
        let colors = [
            makeColor(hex: "#000000", alpha: startAlpha, in: colorSpace),
            makeColor(hex: "#000000", alpha: endAlpha, in: colorSpace),
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
            ctx.saveGState()
            ctx.clip(to: rect)
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: rect.minX, y: rect.midY),
                end: CGPoint(x: rect.maxX, y: rect.midY),
                options: []
            )
            ctx.restoreGState()
        }
    }

    private static func drawCenteredText(
        in ctx: CGContext,
        text: String,
        fontName: String,
        fallbackSize: CGFloat,
        size: CGFloat,
        color: CGColor,
        tracking: CGFloat,
        topDownCenterY: CGFloat,
        canvasSize: CGSize
    ) {
        let ctFont = resolveCTFont(preferredName: fontName, size: size, fallbackSize: fallbackSize)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): ctFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            NSAttributedString.Key(kCTKernAttributeName as String): tracking,
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attrStr)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let lineWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))

        let cgCenterY = canvasSize.height - topDownCenterY
        let baselineY = cgCenterY - (ascent - descent) * 0.5
        let originX = (canvasSize.width - lineWidth) * 0.5

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: originX, y: baselineY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func resolveCTFont(preferredName: String, size: CGFloat, fallbackSize: CGFloat) -> CTFont {
        let candidate = CTFontCreateWithName(preferredName as CFString, size, nil)
        let actualName = CTFontCopyPostScriptName(candidate) as String
        if actualName == preferredName || !actualName.isEmpty {
            return candidate
        }
        return CTFontCreateUIFontForLanguage(.system, fallbackSize, nil)
            ?? CTFontCreateWithName("HelveticaNeue" as CFString, fallbackSize, nil)
    }

    // MARK: - Math & Color Helpers

    private static func topDownRect(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, canvasH: CGFloat) -> CGRect {
        CGRect(x: x, y: canvasH - y - h, width: w, height: h)
    }

    private static func makeColor(hex: String, alpha: CGFloat, in space: CGColorSpace) -> CGColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var val: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&val)
        let r = CGFloat((val & 0xFF0000) >> 16) / 255.0
        let g = CGFloat((val & 0x00FF00) >> 8) / 255.0
        let b = CGFloat(val & 0x0000FF) / 255.0
        return CGColor(colorSpace: space, components: [r, g, b, alpha]) ?? CGColor(gray: 0, alpha: alpha)
    }

    private static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        guard edge1 > edge0 else { return x >= edge1 ? 1.0 : 0.0 }
        let t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
        return t * t * (3.0 - 2.0 * t)
    }

    private static func easeOutCubic(_ x: Double) -> Double {
        let t = max(0.0, min(1.0, x))
        let inv = 1.0 - t
        return 1.0 - inv * inv * inv
    }

    private static func easeInOutCubic(_ x: Double) -> Double {
        let t = max(0.0, min(1.0, x))
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    private static func easeInOutSine(_ x: Double) -> Double {
        let t = max(0.0, min(1.0, x))
        return -(cos(.pi * t) - 1.0) / 2.0
    }
}
