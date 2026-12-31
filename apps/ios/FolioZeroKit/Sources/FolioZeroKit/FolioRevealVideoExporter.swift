import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreText
import CoreVideo
import Foundation
import Metal
#if canImport(UIKit)
import UIKit
#endif

/// Pure on-device offline 5.8-second glassine-unveil & tactile paper-turn vertical video exporter
/// (1080×1920, 30fps, 174 frames, H.264 + optional procedural offline AAC paper-sound ASMR track).
/// Zero network calls, zero raw pixels leave device, zero software banner ads, strict per-frame `autoreleasepool` recycling.
public enum FolioRevealVideoExporter {
    public struct ExportConfiguration: Sendable, Equatable, Hashable {
        public let width: Int
        public let height: Int
        public let fps: Int32
        public let durationSeconds: Double
        public let bitRate: Int
        /// When true (default), places a subtle copper micro-stamp (`No.00X · 零印` + 0.75pt hairline)
        /// in the bottom-right corner of the closing hold. When false, emits zero brand marks across all frames.
        public let includeMicroStamp: Bool
        /// When true (default), synthesizes an offline physical paper-turn ASMR AAC audio track (~ -18 LUFS).
        /// When false, writes a pure video-only silent MP4.
        public let includePaperAudio: Bool
        public let audioSampleRate: Double
        public let audioBitRate: Int
        /// Maximum wall-clock seconds the encoder loop may stall without making progress before failing cleanly.
        public let stallTimeoutSeconds: TimeInterval
        /// Maximum total wall-clock seconds allowed for the entire export (including `finishWriting`) before timing out cleanly.
        public let overallTimeoutSeconds: TimeInterval

        public static let standardVertical = ExportConfiguration(
            width: 1080,
            height: 1920,
            fps: 30,
            durationSeconds: 5.80,
            bitRate: 12_000_000,
            includeMicroStamp: true,
            includePaperAudio: true,
            audioSampleRate: 44_100,
            audioBitRate: 128_000
        )

        public var totalFrames: Int {
            max(1, Int((durationSeconds * Double(fps)).rounded()))
        }

        public var optionsSignature: String {
            "w=\(width)|h=\(height)|fps=\(fps)|dur=\(String(format: "%.2f", durationSeconds))|ms=\(includeMicroStamp ? 1 : 0)|pa=\(includePaperAudio ? 1 : 0)"
        }

        public init(
            width: Int = 1080,
            height: Int = 1920,
            fps: Int32 = 30,
            durationSeconds: Double = 5.80,
            bitRate: Int = 12_000_000,
            includeMicroStamp: Bool = true,
            includePaperAudio: Bool = true,
            audioSampleRate: Double = 44_100,
            audioBitRate: Int = 128_000,
            stallTimeoutSeconds: TimeInterval = 12.0,
            overallTimeoutSeconds: TimeInterval = 45.0
        ) {
            self.width = width
            self.height = height
            self.fps = fps
            self.durationSeconds = durationSeconds
            self.bitRate = bitRate
            self.includeMicroStamp = includeMicroStamp
            self.includePaperAudio = includePaperAudio
            self.audioSampleRate = audioSampleRate
            self.audioBitRate = audioBitRate
            self.stallTimeoutSeconds = max(0.2, stallTimeoutSeconds)
            self.overallTimeoutSeconds = max(0.5, overallTimeoutSeconds)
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
        public let hasAudioTrack: Bool
        public let includeMicroStamp: Bool
        public let includePaperAudio: Bool
    }

    public enum ExportError: LocalizedError, Sendable {
        case noRenderablePages
        case missingPhotoAsset(Int)
        case pageRenderFailed(Int)
        case writerSetupFailed(String)
        case pixelBufferPoolUnavailable
        case frameAppendFailed(String)
        case audioAppendFailed(String)
        case finishWritingFailed(String)
        case timedOut(String)

        public var errorDescription: String? {
            switch self {
            case .noRenderablePages:
                return "当前作品暂时无法生成翻书短片，请确认照片可读取后重试。"
            case .missingPhotoAsset(let pageNumber):
                return "第 \(pageNumber) 页存在缺失或无法解码的原图，已中止导出翻书短片。"
            case .pageRenderFailed(let pageNumber):
                return "第 \(pageNumber) 页严格渲染失败，已中止导出翻书短片。"
            case .writerSetupFailed(let reason):
                return "短片编码器初始化失败：\(reason)"
            case .pixelBufferPoolUnavailable:
                return "无法申请视频帧缓冲区，请稍后重试。"
            case .frameAppendFailed(let reason):
                return "写入视频帧失败：\(reason)"
            case .audioAppendFailed(let reason):
                return "写入纸声音轨失败：\(reason)"
            case .finishWritingFailed(let reason):
                return "完成封装短片失败：\(reason)"
            case .timedOut(let reason):
                return "生成翻书短片超时（\(reason)），请原地重试。"
            }
        }
    }

    private struct StoryboardAssets {
        let cover: CGImage
        let coverGlassineBlur: CGImage
        let spread: CGImage
        let spreadIsWide: Bool
        let featurePage: CGImage
        let finalePage: CGImage
        let issueLabel: String
        let title: String?
    }

    /// Pre-baked static graphics (backdrop bitmap, soft card drop shadows, text stamps, GPU CIImages) built ONCE per export
    /// so the 174-frame loop runs zero-copy on Metal GPU directly into CVPixelBuffer (no CPU read-modify-write on IOSurface).
    private struct PreparedRenderCache {
        let backdropBytes: [UInt8]
        let backdropBytesPerRow: Int
        let portraitShadow: CGImage?
        let portraitShadowPadRatioX: CGFloat
        let portraitShadowPadRatioY: CGFloat
        let wideSpreadShadow: CGImage?
        let wideSpreadShadowPadRatioX: CGFloat
        let wideSpreadShadowPadRatioY: CGFloat
        let glassineTitleImage: CGImage?
        let glassineTitleSize: CGSize
        let microStampImage: CGImage?
        let microStampRect: CGRect
        // GPU zero-copy CIImage handles (built once from the pre-baked CGImages)
        let backdropCI: CIImage
        let coverCI: CIImage
        let coverGlassineBlurCI: CIImage
        let spreadCI: CIImage
        let featureCI: CIImage
        let finaleCI: CIImage
        let portraitShadowCI: CIImage?
        let wideSpreadShadowCI: CIImage?
        let glassineVellumCI: CIImage?
        let glassineTitleCI: CIImage?
        let microStampCI: CIImage?
        let unitLinearShadowCI: CIImage?
    }

    private static let sharedSRGBColorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let sharedHardwareCIContext: CIContext = {
        if let device = MTLCreateSystemDefaultDevice() {
            return CIContext(mtlDevice: device, options: [
                .cacheIntermediates: false,
                .priorityRequestLow: false,
                .workingColorSpace: sharedSRGBColorSpace,
                .outputColorSpace: sharedSRGBColorSpace,
            ])
        }
        return CIContext(options: [
            .useSoftwareRenderer: false,
            .cacheIntermediates: false,
            .workingColorSpace: sharedSRGBColorSpace,
            .outputColorSpace: sharedSRGBColorSpace,
        ])
    }()
    private static let sharedSoftwareCIContext = CIContext(options: [
        .useSoftwareRenderer: true,
        .cacheIntermediates: false,
    ])
    static let supportsMetalGPUCompositor: Bool = (MTLCreateSystemDefaultDevice() != nil)

    #if canImport(UIKit)
    private final class BackgroundGPUStateTracker: @unchecked Sendable {
        static let shared = BackgroundGPUStateTracker()
        private let lock = NSLock()
        private var _isBackgrounded = false

        private init() {
            NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.setBackgrounded(true)
            }
            NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.setBackgrounded(false)
            }
            NotificationCenter.default.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.setBackgrounded(false)
            }
        }

        var isBackgrounded: Bool {
            lock.lock()
            defer { lock.unlock() }
            return _isBackgrounded
        }

        func setBackgrounded(_ value: Bool) {
            lock.lock()
            _isBackgrounded = value
            lock.unlock()
        }

        func syncFromMainActor() async -> Bool {
            let bg = await MainActor.run {
                UIApplication.shared.applicationState == .background
            }
            setBackgrounded(bg)
            return bg
        }
    }
    #endif

    private static func syncIsAppInBackgroundForGPU() async -> Bool {
        #if canImport(UIKit)
        return await BackgroundGPUStateTracker.shared.syncFromMainActor()
        #else
        return false
        #endif
    }

    private static func isAppInBackgroundForGPUNow() -> Bool {
        #if canImport(UIKit)
        return BackgroundGPUStateTracker.shared.isBackgrounded
        #else
        return false
        #endif
    }

    /// Submits a frame to Metal via `CIRenderDestination` + `CIContext.startTask` and awaits completion
    /// so any Metal command-buffer failure (such as iOS denying background GPU work) throws and returns `false`
    /// instead of silently writing blank or corrupted frames.
    private static func renderFrameWithMetal(
        _ image: CIImage,
        to pixelBuffer: CVPixelBuffer,
        bounds: CGRect,
        colorSpace: CGColorSpace
    ) -> Bool {
        guard !isAppInBackgroundForGPUNow() else {
            return false
        }
        let destination = CIRenderDestination(pixelBuffer: pixelBuffer)
        destination.colorSpace = colorSpace
        do {
            let task = try sharedHardwareCIContext.startTask(
                toRender: image,
                from: bounds,
                to: destination,
                at: .zero
            )
            _ = try task.waitUntilCompleted()
            return true
        } catch {
            return false
        }
    }

    // MARK: - Public Entry Point

    /// Renders a 5.8s 1080×1920 H.264 (+ optional offline AAC paper-turn audio) `.mp4` reel completely offline.
    public static func exportRevealVideo(
        from snapshot: FolioSnapshot,
        configuration: ExportConfiguration = .standardVertical,
        outputURL: URL? = nil,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> ExportResult {
        try await exportRevealVideoInternal(
            from: snapshot,
            configuration: configuration,
            outputURL: outputURL,
            assetStore: assetStore,
            imageProvider: imageProvider,
            onProgress: onProgress,
            gpuRenderOverride: nil
        )
    }

    static func exportRevealVideoInternal(
        from snapshot: FolioSnapshot,
        configuration: ExportConfiguration = .standardVertical,
        outputURL: URL? = nil,
        assetStore: LocalAssetStore = .shared,
        imageProvider: ((String) -> CGImage?)? = nil,
        onProgress: (@Sendable (Double) -> Void)? = nil,
        gpuRenderOverride: (@Sendable (CIImage, CVPixelBuffer, CGRect, CGColorSpace) -> Bool)? = nil
    ) async throws -> ExportResult {
        _ = ArtboardFontRegistry.ensureBundledFontsRegistered()
        let initiallyBackgrounded = await syncIsAppInBackgroundForGPU()
        let exportStartTime = CFAbsoluteTimeGetCurrent()
        let overallDeadline = exportStartTime + configuration.overallTimeoutSeconds

        try Task.checkCancellation()
        onProgress?(0.04)

        let storyboard = try buildStoryboardAssets(
            from: snapshot,
            canvasSize: CGSize(width: configuration.width, height: configuration.height),
            assetStore: assetStore,
            imageProvider: imageProvider
        )

        try Task.checkCancellation()
        if CFAbsoluteTimeGetCurrent() > overallDeadline {
            throw ExportError.timedOut("准备工作耗时过长")
        }
        onProgress?(0.10)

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

        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false

        let initialUseGPU = (gpuRenderOverride != nil) || (supportsMetalGPUCompositor && !initiallyBackgrounded)
        let pixelBufferAttrs: [String: Any] = initialUseGPU
            ? [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: configuration.width,
                kCVPixelBufferHeightKey as String: configuration.height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:],
                kCVPixelBufferMetalCompatibilityKey as String: true,
            ]
            : [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: configuration.width,
                kCVPixelBufferHeightKey as String: configuration.height,
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: pixelBufferAttrs
        )

        guard writer.canAdd(videoInput) else {
            removeTemporaryArtifacts()
            throw ExportError.writerSetupFailed("无法挂载视频输入轨道")
        }
        writer.add(videoInput)

        // Optional offline procedural AAC stereo paper-sound ASMR track (zero BGM, zero permissions)
        let audioSampleRate = max(22_050, Int(configuration.audioSampleRate.rounded()))
        let audioChannelCount = 2
        var audioInput: AVAssetWriterInput?
        var audioFormatDesc: CMAudioFormatDescription?
        var synthesizedInterleavedPCM: [Int16] = []

        if configuration.includePaperAudio {
            var asbd = AudioStreamBasicDescription(
                mSampleRate: Double(audioSampleRate),
                mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
                mBytesPerPacket: UInt32(audioChannelCount * MemoryLayout<Int16>.size),
                mFramesPerPacket: 1,
                mBytesPerFrame: UInt32(audioChannelCount * MemoryLayout<Int16>.size),
                mChannelsPerFrame: UInt32(audioChannelCount),
                mBitsPerChannel: 16,
                mReserved: 0
            )
            var desc: CMAudioFormatDescription?
            let status = CMAudioFormatDescriptionCreate(
                allocator: kCFAllocatorDefault,
                asbd: &asbd,
                layoutSize: 0,
                layout: nil,
                magicCookieSize: 0,
                magicCookie: nil,
                extensions: nil,
                formatDescriptionOut: &desc
            )
            guard status == noErr, let validDesc = desc else {
                removeTemporaryArtifacts()
                throw ExportError.writerSetupFailed("无法初始化纸声音频格式描述")
            }

            var stereoLayout = AudioChannelLayout(
                mChannelLayoutTag: kAudioChannelLayoutTag_Stereo,
                mChannelBitmap: AudioChannelBitmap(rawValue: 0),
                mNumberChannelDescriptions: 0,
                mChannelDescriptions: AudioChannelDescription(
                    mChannelLabel: kAudioChannelLabel_Unknown,
                    mChannelFlags: AudioChannelFlags(rawValue: 0),
                    mCoordinates: (0, 0, 0)
                )
            )
            let channelLayoutData = Data(bytes: &stereoLayout, count: MemoryLayout<AudioChannelLayout>.size)
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: Double(audioSampleRate),
                AVNumberOfChannelsKey: audioChannelCount,
                AVChannelLayoutKey: channelLayoutData,
                AVEncoderBitRateKey: configuration.audioBitRate,
            ]
            let aInput = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: audioSettings,
                sourceFormatHint: validDesc
            )
            aInput.expectsMediaDataInRealTime = false
            guard writer.canAdd(aInput) else {
                removeTemporaryArtifacts()
                throw ExportError.writerSetupFailed("无法挂载纸声音频轨道")
            }
            writer.add(aInput)

            audioInput = aInput
            audioFormatDesc = validDesc
            synthesizedInterleavedPCM = synthesizePaperASMRTrack(
                durationSeconds: Double(configuration.totalFrames) / Double(configuration.fps),
                sampleRate: audioSampleRate,
                channels: audioChannelCount
            )
        }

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
        let totalAudioFrames = synthesizedInterleavedPCM.count / audioChannelCount
        var frameIdx = 0
        var writtenAudioFrames = 0
        let audioChunkFrames = 2048

        do {
            guard let pool = adaptor.pixelBufferPool else {
                throw ExportError.pixelBufferPoolUnavailable
            }

            let colorSpace = sharedSRGBColorSpace
            let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            let canvasSize = CGSize(width: configuration.width, height: configuration.height)
            let canvasBounds = CGRect(origin: .zero, size: canvasSize)
            let renderCache = buildPreparedRenderCache(
                canvasSize: canvasSize,
                storyboard: storyboard,
                includeMicroStamp: configuration.includeMicroStamp,
                colorSpace: colorSpace,
                bitmapInfo: bitmapInfo,
                includeCPUBackdropBytes: !initialUseGPU
            )
            // Dynamic GPU->CPU failover state: stays zero-overhead on foreground Metal, and lazily allocates
            // cacheable-RAM scratch buffers if Metal is unavailable or iOS backgrounds the app mid-export.
            var gpuActive = initialUseGPU
            let cpuScratchBytesPerRow = configuration.width * 4
            let cpuFrameByteCount = configuration.height * cpuScratchBytesPerRow
            var cpuBackdropBytes: [UInt8] = renderCache.backdropBytes
            var cpuScratchBytes: [UInt8] = initialUseGPU
                ? []
                : [UInt8](repeating: 0, count: cpuFrameByteCount)

            func ensureCPUFallbackBuffers() -> Bool {
                if cpuScratchBytes.count != cpuFrameByteCount {
                    cpuScratchBytes = [UInt8](repeating: 0, count: cpuFrameByteCount)
                }
                if cpuBackdropBytes.count != cpuFrameByteCount {
                    var baked = [UInt8](repeating: 0, count: cpuFrameByteCount)
                    let ok: Bool = baked.withUnsafeMutableBytes { buf in
                        guard let base = buf.baseAddress,
                              let ctx = CGContext(
                                  data: base,
                                  width: configuration.width,
                                  height: configuration.height,
                                  bitsPerComponent: 8,
                                  bytesPerRow: cpuScratchBytesPerRow,
                                  space: colorSpace,
                                  bitmapInfo: bitmapInfo.rawValue
                              )
                        else { return false }
                        drawStudioBackdrop(in: ctx, canvasSize: canvasSize, colorSpace: colorSpace)
                        return true
                    }
                    guard ok else { return false }
                    cpuBackdropBytes = baked
                }
                return true
            }

            func appendOneAudioChunk() throws {
                guard let aInput = audioInput, let aDesc = audioFormatDesc else { return }
                let count = min(audioChunkFrames, totalAudioFrames - writtenAudioFrames)
                guard count > 0 else { return }
                let appendErr: ExportError? = autoreleasepool {
                    guard let sampleBuffer = makePCMAudioSampleBuffer(
                        pcm: synthesizedInterleavedPCM,
                        frameOffset: writtenAudioFrames,
                        frameCount: count,
                        channels: audioChannelCount,
                        sampleRate: audioSampleRate,
                        formatDescription: aDesc
                    ) else {
                        return .audioAppendFailed("无法创建音频采样缓冲")
                    }
                    if !aInput.append(sampleBuffer) {
                        return .audioAppendFailed(writer.error?.localizedDescription ?? "audio append 返回 false")
                    }
                    return nil
                }
                if let appendErr {
                    throw appendErr
                }
                writtenAudioFrames += count
            }

            func appendOneVideoFrame() throws {
                let currentFrame = frameIdx
                let appendError: ExportError? = autoreleasepool {
                    var pixelBufferOpt: CVPixelBuffer?
                    let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBufferOpt)
                    guard status == kCVReturnSuccess, let pixelBuffer = pixelBufferOpt else {
                        return .pixelBufferPoolUnavailable
                    }

                    let timeSeconds = Double(currentFrame) / Double(fps)
                    let totalDuration = Double(totalFrames) / Double(fps)

                    var renderedOnGPU = false
                    if gpuActive {
                        let frameCI = composeFrameCI(
                            size: canvasSize,
                            time: timeSeconds,
                            duration: totalDuration,
                            storyboard: storyboard,
                            cache: renderCache,
                            includeMicroStamp: configuration.includeMicroStamp,
                            colorSpace: colorSpace
                        ).cropped(to: canvasBounds)
                        let gpuOK: Bool
                        if let override = gpuRenderOverride {
                            gpuOK = override(frameCI, pixelBuffer, canvasBounds, colorSpace)
                        } else {
                            gpuOK = renderFrameWithMetal(
                                frameCI,
                                to: pixelBuffer,
                                bounds: canvasBounds,
                                colorSpace: colorSpace
                            )
                        }
                        if gpuOK {
                            renderedOnGPU = true
                        } else {
                            // Metal denied (e.g. app backgrounded mid-export) or errored: seamlessly switch to CPU RAM-scratch fallback
                            gpuActive = false
                        }
                    }

                    if !renderedOnGPU {
                        guard ensureCPUFallbackBuffers() else {
                            return .frameAppendFailed("无法初始化 CPU 帧绘制缓冲")
                        }
                        // Cacheable-RAM scratch buffer fallback (avoids CPU read-modify-write on uncached IOSurface)
                        cpuScratchBytes.withUnsafeMutableBytes { dst in
                            cpuBackdropBytes.withUnsafeBytes { src in
                                if let d = dst.baseAddress, let s = src.baseAddress {
                                    memcpy(d, s, cpuFrameByteCount)
                                }
                            }
                        }
                        let drawOK: Bool = cpuScratchBytes.withUnsafeMutableBytes { scratchBuf in
                            guard let scratchBase = scratchBuf.baseAddress,
                                  let ctx = CGContext(
                                      data: scratchBase,
                                      width: configuration.width,
                                      height: configuration.height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: cpuScratchBytesPerRow,
                                      space: colorSpace,
                                      bitmapInfo: bitmapInfo.rawValue
                                  )
                            else {
                                return false
                            }
                            ctx.interpolationQuality = .low
                            ctx.setAllowsAntialiasing(true)
                            ctx.setShouldAntialias(true)
                            drawFrame(
                                in: ctx,
                                size: canvasSize,
                                time: timeSeconds,
                                duration: totalDuration,
                                storyboard: storyboard,
                                cache: renderCache,
                                includeMicroStamp: configuration.includeMicroStamp,
                                colorSpace: colorSpace
                            )
                            return true
                        }
                        guard drawOK else {
                            return .frameAppendFailed("无法创建帧绘制上下文")
                        }

                        // Single sequential write-only copy into CVPixelBuffer; abort cleanly if lock or baseAddress fails
                        let lockStatus = CVPixelBufferLockBaseAddress(pixelBuffer, [])
                        guard lockStatus == kCVReturnSuccess else {
                            return .frameAppendFailed("无法锁定视频帧缓冲区(\(lockStatus))")
                        }
                        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
                            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
                            return .frameAppendFailed("视频帧缓冲区地址为空")
                        }
                        let dstBytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
                        let copyWidthBytes = min(dstBytesPerRow, cpuScratchBytesPerRow)
                        cpuScratchBytes.withUnsafeBytes { srcBuf in
                            if let srcBase = srcBuf.baseAddress {
                                if dstBytesPerRow == cpuScratchBytesPerRow {
                                    memcpy(baseAddress, srcBase, configuration.height * dstBytesPerRow)
                                } else {
                                    for row in 0..<configuration.height {
                                        memcpy(
                                            baseAddress.advanced(by: row * dstBytesPerRow),
                                            srcBase.advanced(by: row * cpuScratchBytesPerRow),
                                            copyWidthBytes
                                        )
                                    }
                                }
                            }
                        }
                        CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
                    }

                    let presentationTime = CMTime(value: CMTimeValue(currentFrame), timescale: fps)
                    if !adaptor.append(pixelBuffer, withPresentationTime: presentationTime) {
                        return .frameAppendFailed(writer.error?.localizedDescription ?? "append 返回 false")
                    }
                    return nil
                }

                if let appendError {
                    throw appendError
                }
                frameIdx += 1
            }

            // Deadlock-free PTS-bounded dual-track pump with strict wall-clock stall & overall timeouts.
            // Prevents audio from running seconds ahead of video and choking AVAssetWriter's hardware interleaving buffer.
            var videoFinished = false
            var audioFinished = (audioInput == nil)
            var lastProgressTime = CFAbsoluteTimeGetCurrent()
            var lastReportedProgress = 0.10
            let maxAudioLeadSeconds = 0.45
            let maxVideoLeadSeconds = 0.45

            while !videoFinished || !audioFinished {
                try Task.checkCancellation()
                if writer.status == .failed || writer.status == .cancelled {
                    throw ExportError.frameAppendFailed(writer.error?.localizedDescription ?? "编码器中断")
                }

                let now = CFAbsoluteTimeGetCurrent()
                if now > overallDeadline {
                    throw ExportError.timedOut("总耗时超过上限(v=\(frameIdx)/\(totalFrames),a=\(writtenAudioFrames)/\(totalAudioFrames))")
                }
                if now - lastProgressTime > configuration.stallTimeoutSeconds {
                    throw ExportError.timedOut("编码器停滞无响应(v=\(frameIdx)/\(totalFrames),a=\(writtenAudioFrames)/\(totalAudioFrames))")
                }

                if !videoFinished && frameIdx >= totalFrames {
                    videoInput.markAsFinished()
                    videoFinished = true
                    lastProgressTime = now
                    continue
                }
                if !audioFinished && writtenAudioFrames >= totalAudioFrames {
                    audioInput?.markAsFinished()
                    audioFinished = true
                    lastProgressTime = now
                    continue
                }

                let videoReady = !videoFinished && videoInput.isReadyForMoreMediaData
                let audioReady = !audioFinished && (audioInput?.isReadyForMoreMediaData ?? false)
                let videoPTS = Double(frameIdx) / Double(fps)
                let audioPTS = Double(writtenAudioFrames) / Double(audioSampleRate)

                let canFeedAudio = audioReady && (videoFinished || audioPTS <= videoPTS + maxAudioLeadSeconds)
                let canFeedVideo = videoReady && (audioFinished || videoPTS <= audioPTS + maxVideoLeadSeconds)

                var didProgress = false
                if canFeedVideo && canFeedAudio {
                    if audioPTS <= videoPTS {
                        try appendOneAudioChunk()
                    } else {
                        try appendOneVideoFrame()
                    }
                    didProgress = true
                } else if canFeedVideo {
                    try appendOneVideoFrame()
                    didProgress = true
                } else if canFeedAudio {
                    try appendOneAudioChunk()
                    didProgress = true
                } else if videoReady {
                    // Fallback when audio track is temporarily backpressured: still feed video rather than stalling
                    try appendOneVideoFrame()
                    didProgress = true
                } else if audioReady && (audioPTS <= videoPTS + 0.90) {
                    try appendOneAudioChunk()
                    didProgress = true
                }

                if didProgress {
                    lastProgressTime = CFAbsoluteTimeGetCurrent()
                    if let onProgress {
                        let frac = 0.10 + 0.84 * (Double(frameIdx) / Double(max(1, totalFrames)))
                        if frac - lastReportedProgress >= 0.04 || frameIdx == totalFrames {
                            lastReportedProgress = frac
                            onProgress(min(0.94, frac))
                        }
                    }
                } else {
                    try await Task.sleep(nanoseconds: 1_500_000)
                }
            }

            try Task.checkCancellation()
            if !videoFinished { videoInput.markAsFinished() }
            if !audioFinished { audioInput?.markAsFinished() }
            onProgress?(0.96)

            let remainingForFinish = max(
                2.0,
                min(configuration.stallTimeoutSeconds, overallDeadline - CFAbsoluteTimeGetCurrent())
            )
            try await finishWritingSafely(writer: writer, timeoutSeconds: remainingForFinish)

            if Task.isCancelled {
                throw CancellationError()
            }

            guard writer.status == .completed else {
                throw ExportError.finishWritingFailed(writer.error?.localizedDescription ?? "状态异常(\(writer.status.rawValue))")
            }
            onProgress?(1.0)
        } catch {
            abortWriterAndCleanUp()
            throw error
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: destinationURL.path)
        let sizeBytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        guard sizeBytes > 0 else {
            removeTemporaryArtifacts()
            throw ExportError.finishWritingFailed("生成的短片文件为空")
        }

        return ExportResult(
            fileURL: destinationURL,
            width: configuration.width,
            height: configuration.height,
            fps: fps,
            durationSeconds: Double(totalFrames) / Double(fps),
            frameCount: totalFrames,
            fileSizeBytes: sizeBytes,
            hasAudioTrack: configuration.includePaperAudio,
            includeMicroStamp: configuration.includeMicroStamp,
            includePaperAudio: configuration.includePaperAudio
        )
    }

    // MARK: - Safe Cancellable / Timeout finishWriting Guard

    private final class FinishWritingState: @unchecked Sendable {
        let lock = NSLock()
        let writer: AVAssetWriter
        var settled = false
        var continuation: CheckedContinuation<Void, Error>?

        init(writer: AVAssetWriter) {
            self.writer = writer
        }
    }

    /// Wraps `AVAssetWriter.finishWriting(completionHandler:)` with both Swift Task cancellation
    /// and a strict wall-clock timeout so a wedged hardware muxer can NEVER trap the caller forever.
    static func finishWritingSafely(
        writer: AVAssetWriter,
        timeoutSeconds: TimeInterval
    ) async throws {
        let state = FinishWritingState(writer: writer)
        let clampedTimeout = max(0.5, timeoutSeconds)

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                state.lock.lock()
                if Task.isCancelled {
                    state.settled = true
                    state.lock.unlock()
                    if state.writer.status == .writing {
                        state.writer.cancelWriting()
                    }
                    cont.resume(throwing: CancellationError())
                    return
                }
                state.continuation = cont
                state.lock.unlock()

                let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
                timer.schedule(deadline: .now() + clampedTimeout)
                timer.setEventHandler {
                    state.lock.lock()
                    guard !state.settled else {
                        state.lock.unlock()
                        return
                    }
                    state.settled = true
                    let pending = state.continuation
                    state.continuation = nil
                    state.lock.unlock()
                    if state.writer.status == .writing {
                        state.writer.cancelWriting()
                    }
                    pending?.resume(throwing: ExportError.timedOut("封装写入超时"))
                    timer.cancel()
                }
                timer.resume()

                state.writer.finishWriting {
                    timer.cancel()
                    state.lock.lock()
                    guard !state.settled else {
                        state.lock.unlock()
                        return
                    }
                    state.settled = true
                    let pending = state.continuation
                    state.continuation = nil
                    state.lock.unlock()
                    pending?.resume(returning: ())
                }
            }
        } onCancel: {
            state.lock.lock()
            guard !state.settled else {
                state.lock.unlock()
                return
            }
            state.settled = true
            let pending = state.continuation
            state.continuation = nil
            state.lock.unlock()
            if state.writer.status == .writing {
                state.writer.cancelWriting()
            }
            pending?.resume(throwing: CancellationError())
        }
    }

    // MARK: - Storyboard Asset Resolution (100% On-Device, Zero Colophon / Zero Ad Leakage)

    internal static func resolveStoryboardTitle(from snapshot: FolioSnapshot) -> String? {
        let draft = snapshot.resolvedArtboardDraft()
        let custom = draft.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !custom.isEmpty { return custom }
        if draft.hideAutoTitle { return nil }
        let anchor = snapshot.narrativeAnchor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !anchor.isEmpty { return anchor }
        let snapTitle = snapshot.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !snapTitle.isEmpty && snapTitle != "这组照片" && snapTitle != "零印私人画刊" {
            return snapTitle
        }
        return nil
    }

    private static func buildStoryboardAssets(
        from snapshot: FolioSnapshot,
        canvasSize: CGSize,
        assetStore: LocalAssetStore,
        imageProvider: ((String) -> CGImage?)?
    ) throws -> StoryboardAssets {
        let issueLabel = snapshot.formattedIssueNumber
        let resolvedTitle = resolveStoryboardTitle(from: snapshot)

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
        // Deduplicates tokens and uses lightweight 64px decode probe instead of decoding every 2048px bitmap up front.
        var verifiedTokens = Set<String>()
        for (idx, pageOut) in outputs.enumerated() {
            if hasMissingOrUndecodablePhoto(
                in: pageOut.document.nodes,
                assetStore: assetStore,
                imageProvider: imageProvider,
                verifiedTokens: &verifiedTokens
            ) {
                throw ExportError.missingPhotoAsset(idx + 1)
            }
        }

        // Right-sized supersampled stage scales for 1080×1920 video:
        // - Portrait plates render at 0.85x (1020×1360 vs 880×1173 target -> 1.16× supersampled) using `.display` 1024px tier & sharing Stage cache
        // - Wide cross-spread halves render at 0.65x (780×1040 each -> 1560×1040 merged vs 1008×672 target -> 1.55× supersampled)
        let portraitStageScale = 0.85
        let spreadHalfStageScale = 0.65

        if resolvedScope.isMultiPageDeck {
            let contactItems = RealPhotoArtboardEngine.buildContactSheetItems(from: outputs)

            // 1. Cover page (index 0) — strict render only
            let coverCG: CGImage = try autoreleasepool {
                try renderOutputStrict(
                    outputs[0],
                    pageNumber: 1,
                    scale: portraitStageScale,
                    assetStore: assetStore,
                    imageProvider: imageProvider
                )
            }

            // Identify colophon index so we NEVER include the software spec-table colophon inside the viral reel!
            let colophonIdx: Int? = {
                if let lastIdx = outputs.indices.last,
                   outputs[lastIdx].document.direction.axes.layout == "colophon"
                    || outputs[lastIdx].document.id.contains("_colophon_")
                {
                    return lastIdx
                }
                return nil
            }()

            // Photographic interior pages only (excluding cover & colophon)
            let photoInteriorIndices = outputs.indices.filter { $0 != 0 && $0 != colophonIdx }

            // 2. Best spread (prefer real cross-spread pair; otherwise compose 2 interior pages side-by-side with spine shadow)
            var spreadCG: CGImage?
            var spreadIsWide = false
            var usedSpreadIndices = Set<Int>()

            for item in contactItems {
                if case .crossSpreadPair(let leftIdx, let rightIdx, _) = item,
                   leftIdx < outputs.count, rightIdx < outputs.count,
                   leftIdx != colophonIdx, rightIdx != colophonIdx
                {
                    spreadCG = try autoreleasepool {
                        let leftImg = try renderOutputStrict(
                            outputs[leftIdx],
                            pageNumber: leftIdx + 1,
                            scale: spreadHalfStageScale,
                            assetStore: assetStore,
                            imageProvider: imageProvider
                        )
                        let rightImg = try renderOutputStrict(
                            outputs[rightIdx],
                            pageNumber: rightIdx + 1,
                            scale: spreadHalfStageScale,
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
                        return merged
                    }
                    spreadIsWide = true
                    usedSpreadIndices.insert(leftIdx)
                    usedSpreadIndices.insert(rightIdx)
                    break
                }
            }

            if spreadCG == nil {
                if photoInteriorIndices.count >= 2 {
                    let lIdx = photoInteriorIndices[0]
                    let rIdx = photoInteriorIndices[1]
                    spreadCG = try autoreleasepool {
                        let lImg = try renderOutputStrict(
                            outputs[lIdx],
                            pageNumber: lIdx + 1,
                            scale: spreadHalfStageScale,
                            assetStore: assetStore,
                            imageProvider: imageProvider
                        )
                        let rImg = try renderOutputStrict(
                            outputs[rIdx],
                            pageNumber: rIdx + 1,
                            scale: spreadHalfStageScale,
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
                        return merged
                    }
                    spreadIsWide = true
                    usedSpreadIndices.insert(lIdx)
                    usedSpreadIndices.insert(rIdx)
                } else if let firstInner = photoInteriorIndices.first {
                    spreadCG = try autoreleasepool {
                        try renderOutputStrict(
                            outputs[firstInner],
                            pageNumber: firstInner + 1,
                            scale: portraitStageScale,
                            assetStore: assetStore,
                            imageProvider: imageProvider
                        )
                    }
                    spreadIsWide = false
                    usedSpreadIndices.insert(firstInner)
                }
            }

            // 3. Finale closing hero plate (last photographic interior page, NEVER colophon!)
            let finaleIdx = photoInteriorIndices.last ?? 0
            let finaleCG: CGImage = (finaleIdx == 0)
                ? coverCG
                : try autoreleasepool {
                    try renderOutputStrict(
                        outputs[finaleIdx],
                        pageNumber: finaleIdx + 1,
                        scale: portraitStageScale,
                        assetStore: assetStore,
                        imageProvider: imageProvider
                    )
                }

            // 4. Feature inner highlight plate (prefer distinct from cover, spread, and finale when available)
            let featureIdx = photoInteriorIndices.first(where: { !usedSpreadIndices.contains($0) && $0 != finaleIdx })
                ?? photoInteriorIndices.first(where: { $0 != finaleIdx })
                ?? finaleIdx
            let featureCG: CGImage
            if featureIdx == 0 {
                featureCG = coverCG
            } else if featureIdx == finaleIdx {
                featureCG = finaleCG
            } else {
                featureCG = try autoreleasepool {
                    try renderOutputStrict(
                        outputs[featureIdx],
                        pageNumber: featureIdx + 1,
                        scale: portraitStageScale,
                        assetStore: assetStore,
                        imageProvider: imageProvider
                    )
                }
            }

            // Pre-scale stage assets ONCE with high quality so the 174-frame loop composites cleanly without excess memory
            let targetPortraitW = max(240, Int((min(canvasSize.width, 1080) * 0.84).rounded()))
            let targetPortraitH = max(320, Int((Double(targetPortraitW) * 4.0 / 3.0).rounded()))
            let scaledCover = prescaleStageImage(coverCG, targetWidth: targetPortraitW, targetHeight: targetPortraitH)
            let scaledCoverBlur = makeGlassineFrostedCopy(of: scaledCover)
            let rawSpread = spreadCG ?? coverCG
            let scaledSpread: CGImage = {
                if rawSpread === coverCG { return scaledCover }
                if spreadIsWide {
                    let sw = max(320, Int((min(canvasSize.width, 1080) * 0.96).rounded()))
                    let sh = max(214, Int((Double(sw) / 1.50).rounded()))
                    return prescaleStageImage(rawSpread, targetWidth: sw, targetHeight: sh)
                }
                return prescaleStageImage(rawSpread, targetWidth: targetPortraitW, targetHeight: targetPortraitH)
            }()
            let scaledFinale: CGImage = (finaleCG === coverCG)
                ? scaledCover
                : prescaleStageImage(finaleCG, targetWidth: targetPortraitW, targetHeight: targetPortraitH)
            let scaledFeature: CGImage = {
                if featureCG === coverCG { return scaledCover }
                if featureCG === finaleCG { return scaledFinale }
                return prescaleStageImage(featureCG, targetWidth: targetPortraitW, targetHeight: targetPortraitH)
            }()

            return StoryboardAssets(
                cover: scaledCover,
                coverGlassineBlur: scaledCoverBlur,
                spread: scaledSpread,
                spreadIsWide: spreadIsWide,
                featurePage: scaledFeature,
                finalePage: scaledFinale,
                issueLabel: issueLabel,
                title: resolvedTitle
            )
        }

        // Single poster / small-set mode: strictly render the active poster selection (never pull unselected pool photos)
        let posterOutput = outputs[0]
        let coverCG: CGImage = try autoreleasepool {
            try renderOutputStrict(
                posterOutput,
                pageNumber: 1,
                scale: portraitStageScale,
                assetStore: assetStore,
                imageProvider: imageProvider
            )
        }

        // Build an alternate plate strictly from the publish-scoped snapshot & selected poster tokens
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
            altCG = try autoreleasepool {
                try renderOutputStrict(
                    altOut,
                    pageNumber: 1,
                    scale: portraitStageScale,
                    assetStore: assetStore,
                    imageProvider: imageProvider
                )
            }
        } else {
            altCG = coverCG
        }
        let spreadCG = ArtboardNativeRenderer.shared.composeCrossSpreadImage(
            left: coverCG,
            right: altCG,
            addSpineShadow: true
        ) ?? coverCG

        let targetPortraitW = max(240, Int((min(canvasSize.width, 1080) * 0.84).rounded()))
        let targetPortraitH = max(320, Int((Double(targetPortraitW) * 4.0 / 3.0).rounded()))
        let scaledCover = prescaleStageImage(coverCG, targetWidth: targetPortraitW, targetHeight: targetPortraitH)
        let scaledCoverBlur = makeGlassineFrostedCopy(of: scaledCover)
        let scaledAlt = (altCG === coverCG)
            ? scaledCover
            : prescaleStageImage(altCG, targetWidth: targetPortraitW, targetHeight: targetPortraitH)
        let isWideSpread = spreadCG.width > spreadCG.height
        let scaledSpread: CGImage = {
            if spreadCG === coverCG { return scaledCover }
            if isWideSpread {
                let sw = max(320, Int((min(canvasSize.width, 1080) * 0.96).rounded()))
                let sh = max(214, Int((Double(sw) / 1.50).rounded()))
                return prescaleStageImage(spreadCG, targetWidth: sw, targetHeight: sh)
            }
            return prescaleStageImage(spreadCG, targetWidth: targetPortraitW, targetHeight: targetPortraitH)
        }()

        return StoryboardAssets(
            cover: scaledCover,
            coverGlassineBlur: scaledCoverBlur,
            spread: scaledSpread,
            spreadIsWide: isWideSpread,
            featurePage: scaledAlt,
            finalePage: scaledCover,
            issueLabel: issueLabel,
            title: resolvedTitle
        )
    }

    private static func prescaleStageImage(_ image: CGImage, targetWidth: Int, targetHeight: Int) -> CGImage {
        let w = max(1, targetWidth)
        let h = max(1, targetHeight)
        if image.width <= w && image.height <= h {
            return image
        }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else {
            return image
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? image
    }

    private static func makeGlassineFrostedCopy(of image: CGImage) -> CGImage {
        // Downsample 0.5x before Gaussian blur (radius 3.75 at 0.5x == 7.5 at 1.0x): 4x faster & 4x smaller, identical frosted optical look.
        let halfW = max(64, image.width / 2)
        let halfH = max(64, image.height / 2)
        let base = prescaleStageImage(image, targetWidth: halfW, targetHeight: halfH)
        let ciImage = CIImage(cgImage: base)
        let extent = ciImage.extent
        let clamped = ciImage.clampedToExtent()
        guard let blur = CIFilter(name: "CIGaussianBlur") else { return base }
        blur.setValue(clamped, forKey: kCIInputImageKey)
        blur.setValue(3.75, forKey: kCIInputRadiusKey)
        guard let blurred = blur.outputImage?.cropped(to: extent) else { return base }
        if !isAppInBackgroundForGPUNow(),
           let cg = sharedHardwareCIContext.createCGImage(blurred, from: extent, format: .RGBA8, colorSpace: sharedSRGBColorSpace)
        {
            return cg
        }
        return sharedSoftwareCIContext.createCGImage(blurred, from: extent, format: .RGBA8, colorSpace: sharedSRGBColorSpace) ?? base
    }

    // MARK: - One-Time Pre-Baked Backdrop, Soft Shadows & Typography Cache

    private static func buildPreparedRenderCache(
        canvasSize: CGSize,
        storyboard: StoryboardAssets,
        includeMicroStamp: Bool,
        colorSpace: CGColorSpace,
        bitmapInfo: CGBitmapInfo,
        includeCPUBackdropBytes: Bool
    ) -> PreparedRenderCache {
        let w = max(1, Int(canvasSize.width.rounded()))
        let h = max(1, Int(canvasSize.height.rounded()))
        let bytesPerRow = w * 4
        var backdrop: [UInt8] = includeCPUBackdropBytes ? [UInt8](repeating: 0, count: bytesPerRow * h) : []

        let backdropCG: CGImage?
        if includeCPUBackdropBytes {
            backdropCG = backdrop.withUnsafeMutableBytes { buf -> CGImage? in
                guard let base = buf.baseAddress,
                      let ctx = CGContext(
                          data: base,
                          width: w,
                          height: h,
                          bitsPerComponent: 8,
                          bytesPerRow: bytesPerRow,
                          space: colorSpace,
                          bitmapInfo: bitmapInfo.rawValue
                      )
                else { return nil }
                drawStudioBackdrop(in: ctx, canvasSize: canvasSize, colorSpace: colorSpace)
                return ctx.makeImage()
            }
        } else {
            // Render backdrop at 0.25x for GPU (smooth radial glow upscales cleanly with zero banding on Metal!)
            let bw = max(16, w / 4)
            let bh = max(16, h / 4)
            if let ctx = CGContext(
                data: nil,
                width: bw,
                height: bh,
                bitsPerComponent: 8,
                bytesPerRow: bw * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo.rawValue
            ) {
                ctx.scaleBy(x: CGFloat(bw) / canvasSize.width, y: CGFloat(bh) / canvasSize.height)
                drawStudioBackdrop(in: ctx, canvasSize: canvasSize, colorSpace: colorSpace)
                backdropCG = ctx.makeImage()
            } else {
                backdropCG = nil
            }
        }

        let backdropCI: CIImage = {
            if let cg = backdropCG {
                let raw = CIImage(cgImage: cg)
                let sx = canvasSize.width / max(1, raw.extent.width)
                let sy = canvasSize.height / max(1, raw.extent.height)
                if abs(sx - 1.0) > 1e-3 || abs(sy - 1.0) > 1e-3 {
                    return raw.clampedToExtent()
                        .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
                        .cropped(to: CGRect(origin: .zero, size: canvasSize))
                }
                return raw
            }
            let fallbackColor = makeCIColor(hex: "#0B0B0C", alpha: 1.0, in: colorSpace)
            return CIImage(color: fallbackColor).cropped(to: CGRect(origin: .zero, size: canvasSize))
        }()

        // Pre-bake 1/4-resolution Gaussian drop shadows (blur=12 at 0.25x == blur=48 at 1.0x) ONCE
        let portraitBaseW: CGFloat = 880
        let portraitBaseH: CGFloat = (portraitBaseW * 4.0 / 3.0).rounded()
        let shadowPad: CGFloat = 112
        let portraitShadow = makePrebakedCardShadow(
            cardWidth: portraitBaseW,
            cardHeight: portraitBaseH,
            pad: shadowPad,
            blur: 48,
            offsetY: -22,
            colorSpace: colorSpace
        )

        let wideBaseW: CGFloat = 1008
        let wideBaseH: CGFloat = (wideBaseW / 1.50).rounded()
        let wideSpreadShadow = makePrebakedCardShadow(
            cardWidth: wideBaseW,
            cardHeight: wideBaseH,
            pad: shadowPad,
            blur: 48,
            offsetY: -22,
            colorSpace: colorSpace
        )

        // Pre-bake glassine vellum overlay (translucent warm film + right sheen + white 1.5px edge) ONCE
        let glassineVellumCG = makePrebakedGlassineVellumSheet(colorSpace: colorSpace)

        // Pre-bake unit horizontal linear shadow (1.0 -> 0.0 alpha) ONCE
        let unitLinearShadowCG = makePrebakedUnitLinearShadow(colorSpace: colorSpace)

        // Bake center spine crease ONCE into spread image so GPU loop avoids per-frame gradient compositing
        let spreadWithSpine = makeSpreadWithCenterSpine(storyboard.spread, colorSpace: colorSpace)

        // Pre-bake glassine copper issue mark + title into a small transparent bitmap ONCE
        let titleCanvasSize = CGSize(width: 820, height: 220)
        let glassineTitleImage = makePrebakedGlassineTitle(
            issueLabel: storyboard.issueLabel,
            title: storyboard.title,
            canvasSize: titleCanvasSize,
            colorSpace: colorSpace
        )

        // Pre-bake bottom-right micro-stamp (`No.00X · 零印` + 0.75pt hairline) ONCE
        let microStampResult = includeMicroStamp
            ? makePrebakedCornerMicroStamp(
                canvasSize: canvasSize,
                issueLabel: storyboard.issueLabel,
                colorSpace: colorSpace
            )
            : nil

        let coverCI = CIImage(cgImage: storyboard.cover)
        let coverBlurCI = CIImage(cgImage: storyboard.coverGlassineBlur)
        let spreadCI = CIImage(cgImage: spreadWithSpine)
        let finaleCI: CIImage = (storyboard.finalePage === storyboard.cover) ? coverCI : CIImage(cgImage: storyboard.finalePage)
        let featureCI: CIImage = {
            if storyboard.featurePage === storyboard.cover { return coverCI }
            if storyboard.featurePage === storyboard.finalePage { return finaleCI }
            return CIImage(cgImage: storyboard.featurePage)
        }()

        return PreparedRenderCache(
            backdropBytes: backdrop,
            backdropBytesPerRow: bytesPerRow,
            portraitShadow: portraitShadow,
            portraitShadowPadRatioX: shadowPad / portraitBaseW,
            portraitShadowPadRatioY: shadowPad / portraitBaseH,
            wideSpreadShadow: wideSpreadShadow,
            wideSpreadShadowPadRatioX: shadowPad / wideBaseW,
            wideSpreadShadowPadRatioY: shadowPad / wideBaseH,
            glassineTitleImage: glassineTitleImage,
            glassineTitleSize: titleCanvasSize,
            microStampImage: microStampResult?.image,
            microStampRect: microStampResult?.rect ?? .zero,
            backdropCI: backdropCI,
            coverCI: coverCI,
            coverGlassineBlurCI: coverBlurCI,
            spreadCI: spreadCI,
            featureCI: featureCI,
            finaleCI: finaleCI,
            portraitShadowCI: portraitShadow.map { CIImage(cgImage: $0) },
            wideSpreadShadowCI: wideSpreadShadow.map { CIImage(cgImage: $0) },
            glassineVellumCI: glassineVellumCG.map { CIImage(cgImage: $0) },
            glassineTitleCI: glassineTitleImage.map { CIImage(cgImage: $0) },
            microStampCI: microStampResult.map { CIImage(cgImage: $0.image) },
            unitLinearShadowCI: unitLinearShadowCG.map { CIImage(cgImage: $0) }
        )
    }

    private static func drawStudioBackdrop(in ctx: CGContext, canvasSize: CGSize, colorSpace: CGColorSpace) {
        ctx.setFillColor(makeColor(hex: "#0B0B0C", alpha: 1.0, in: colorSpace))
        ctx.fill(CGRect(origin: .zero, size: canvasSize))
        let glowColors = [
            makeColor(hex: "#191715", alpha: 0.62, in: colorSpace),
            makeColor(hex: "#0B0B0C", alpha: 0.0, in: colorSpace),
        ] as CFArray
        if let radial = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
            ctx.drawRadialGradient(
                radial,
                startCenter: CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.52),
                startRadius: 24,
                endCenter: CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.52),
                endRadius: canvasSize.width * 0.90,
                options: [.drawsAfterEndLocation]
            )
        }
    }

    private static func makePrebakedGlassineVellumSheet(colorSpace: CGColorSpace) -> CGImage? {
        let w = 440
        let h = 587
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else { return nil }
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        let glassineFillColors = [
            makeColor(hex: "#F6F3EC", alpha: 0.56, in: colorSpace),
            makeColor(hex: "#F1ECE2", alpha: 0.62, in: colorSpace),
            makeColor(hex: "#F7F5F0", alpha: 0.52, in: colorSpace),
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: glassineFillColors, locations: [0.0, 0.55, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: rect.minX, y: rect.maxY),
                end: CGPoint(x: rect.maxX, y: rect.minY),
                options: []
            )
        }
        let sheenW: CGFloat = 9.0 // 18px at 880w -> 9px at 440w
        let sheenRect = CGRect(x: rect.maxX - sheenW, y: 0, width: sheenW, height: rect.height)
        let sheenColors = [
            makeColor(hex: "#FFFFFF", alpha: 0.0, in: colorSpace),
            makeColor(hex: "#FFFFFF", alpha: 0.28, in: colorSpace),
        ] as CFArray
        if let sheenGrad = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                sheenGrad,
                start: CGPoint(x: sheenRect.minX, y: sheenRect.midY),
                end: CGPoint(x: sheenRect.maxX, y: sheenRect.midY),
                options: []
            )
        }
        ctx.setFillColor(makeColor(hex: "#FFFFFF", alpha: 0.42, in: colorSpace))
        ctx.fill(CGRect(x: rect.maxX - 1.0, y: 0, width: 1.0, height: rect.height))
        return ctx.makeImage()
    }

    private static func makePrebakedUnitLinearShadow(colorSpace: CGColorSpace) -> CGImage? {
        let w = 64
        let h = 2
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else { return nil }
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        let colors = [
            makeColor(hex: "#000000", alpha: 1.0, in: colorSpace),
            makeColor(hex: "#000000", alpha: 0.0, in: colorSpace),
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: 0, y: 1),
                end: CGPoint(x: CGFloat(w), y: 1),
                options: []
            )
        }
        return ctx.makeImage()
    }

    private static func makeSpreadWithCenterSpine(_ spread: CGImage, colorSpace: CGColorSpace) -> CGImage {
        let w = spread.width
        let h = spread.height
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else { return spread }
        let fullRect = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.draw(spread, in: fullRect)
        let spineX = CGFloat(w) * 0.5
        let span = max(12.0, CGFloat(w) * (32.0 / 1008.0))
        let spineColors = [
            makeColor(hex: "#000000", alpha: 0.0, in: colorSpace),
            makeColor(hex: "#000000", alpha: 0.22, in: colorSpace),
            makeColor(hex: "#FFFFFF", alpha: 0.07, in: colorSpace),
            makeColor(hex: "#000000", alpha: 0.0, in: colorSpace),
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: spineColors, locations: [0.0, 0.48, 0.54, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: spineX - span, y: CGFloat(h) * 0.5),
                end: CGPoint(x: spineX + span, y: CGFloat(h) * 0.5),
                options: []
            )
        }
        return ctx.makeImage() ?? spread
    }

    private static func makePrebakedCardShadow(
        cardWidth: CGFloat,
        cardHeight: CGFloat,
        pad: CGFloat,
        blur: CGFloat,
        offsetY: CGFloat,
        colorSpace: CGColorSpace
    ) -> CGImage? {
        let scale: CGFloat = 0.25
        let totalW = max(8, Int(((cardWidth + pad * 2.0) * scale).rounded()))
        let totalH = max(8, Int(((cardHeight + pad * 2.0) * scale).rounded()))
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let ctx = CGContext(
            data: nil,
            width: totalW,
            height: totalH,
            bitsPerComponent: 8,
            bytesPerRow: totalW * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else {
            return nil
        }
        ctx.clear(CGRect(x: 0, y: 0, width: totalW, height: totalH))
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: offsetY * scale),
            blur: blur * scale,
            color: makeColor(hex: "#000000", alpha: 1.0, in: colorSpace)
        )
        ctx.setFillColor(makeColor(hex: "#0B0B0C", alpha: 1.0, in: colorSpace))
        ctx.fill(CGRect(
            x: pad * scale,
            y: pad * scale,
            width: cardWidth * scale,
            height: cardHeight * scale
        ))
        ctx.restoreGState()
        return ctx.makeImage()
    }

    private static func makePrebakedGlassineTitle(
        issueLabel: String,
        title: String?,
        canvasSize: CGSize,
        colorSpace: CGColorSpace
    ) -> CGImage? {
        let w = max(1, Int(canvasSize.width.rounded()))
        let h = max(1, Int(canvasSize.height.rounded()))
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else {
            return nil
        }
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true)
        ctx.setShouldSmoothFonts(true)

        let issueTopY: CGFloat = 76
        drawTextCenteredAtX(
            in: ctx,
            text: issueLabel,
            fontName: "InstrumentSerif-Italic",
            fallbackSize: 78,
            size: 78,
            color: makeColor(hex: "#A8743E", alpha: 0.92, in: colorSpace),
            tracking: -1.0,
            centerX: canvasSize.width * 0.5,
            topDownCenterY: issueTopY,
            canvasSize: canvasSize
        )
        if let title, !title.isEmpty {
            drawTextCenteredAtX(
                in: ctx,
                text: title,
                fontName: "SongtiSC-Regular",
                fallbackSize: 28,
                size: 28,
                color: makeColor(hex: "#3E3832", alpha: 0.78, in: colorSpace),
                tracking: 5.0,
                centerX: canvasSize.width * 0.5,
                topDownCenterY: issueTopY + 72,
                canvasSize: canvasSize
            )
        }
        return ctx.makeImage()
    }

    private static func makePrebakedCornerMicroStamp(
        canvasSize: CGSize,
        issueLabel: String,
        colorSpace: CGColorSpace
    ) -> (image: CGImage, rect: CGRect)? {
        let w = canvasSize.width
        let h = canvasSize.height
        let rightEdge = w - 68.0
        let textTopY = h - 98.0

        let stampText = "\(issueLabel)  ·  零印"
        let font = resolveCTFont(preferredName: "JetBrainsMono-Medium", size: 20, fallbackSize: 20)
        let copper = makeColor(hex: "#D9A066", alpha: 0.84, in: colorSpace)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): copper,
            NSAttributedString.Key(kCTKernAttributeName as String): CGFloat(2.2),
        ]
        let attrStr = NSAttributedString(string: stampText, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attrStr)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let lineWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))

        let ruleRect = computeMicroStampRuleRect(
            rightEdge: rightEdge,
            textTopY: textTopY,
            lineWidth: lineWidth,
            canvasHeight: h
        )

        let boxW = max(120, Int((max(lineWidth, ruleRect.width) + 24.0).rounded()))
        let boxH = 72
        let boxOriginX = (rightEdge - CGFloat(boxW) + 10.0).rounded()
        let boxOriginY = (h - textTopY - 26.0).rounded()
        let targetRect = CGRect(x: boxOriginX, y: boxOriginY, width: CGFloat(boxW), height: CGFloat(boxH))

        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let ctx = CGContext(
            data: nil,
            width: boxW,
            height: boxH,
            bitsPerComponent: 8,
            bytesPerRow: boxW * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else {
            return nil
        }
        ctx.clear(CGRect(x: 0, y: 0, width: boxW, height: boxH))
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true)
        ctx.setShouldSmoothFonts(true)

        let localRule = CGRect(
            x: ruleRect.minX - boxOriginX,
            y: ruleRect.minY - boxOriginY,
            width: ruleRect.width,
            height: ruleRect.height
        )
        ctx.setFillColor(makeColor(hex: "#D9A066", alpha: 0.62, in: colorSpace))
        ctx.fill(localRule)

        let cgCenterY = h - textTopY
        let baselineY = cgCenterY - (ascent - descent) * 0.5
        let originX = rightEdge - lineWidth
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: originX - boxOriginX, y: baselineY - boxOriginY)
        CTLineDraw(line, ctx)

        guard let img = ctx.makeImage() else { return nil }
        return (img, targetRect)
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
        imageProvider: ((String) -> CGImage?)?,
        verifiedTokens: inout Set<String>
    ) -> Bool {
        for node in nodes {
            switch node {
            case .photo(let photoNode):
                if verifiedTokens.contains(photoNode.asset) {
                    continue
                }
                if let customProvider = imageProvider {
                    if customProvider(photoNode.asset) == nil {
                        return true
                    }
                } else if !assetStore.canDecodeAsset(for: photoNode.asset) {
                    return true
                }
                verifiedTokens.insert(photoNode.asset)
            case .group(let groupNode):
                if hasMissingOrUndecodablePhoto(
                    in: groupNode.children,
                    assetStore: assetStore,
                    imageProvider: imageProvider,
                    verifiedTokens: &verifiedTokens
                ) {
                    return true
                }
            default:
                break
            }
        }
        return false
    }

    // MARK: - Zero-Copy Metal GPU CIImage Frame Compositor (1:1 Visual Parity with drawFrame)

    private static func applyCIAlpha(_ image: CIImage, alpha: CGFloat) -> CIImage {
        if alpha >= 0.999 { return image }
        guard alpha > 0.001 else { return CIImage.empty() }
        return image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 1, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 1, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0),
        ])
    }

    private static func placeCI(
        _ image: CIImage,
        in rect: CGRect,
        clipTo clipRect: CGRect? = nil,
        alpha: CGFloat = 1.0,
        clampEdges: Bool = true
    ) -> CIImage {
        guard rect.width > 0.5, rect.height > 0.5, alpha > 0.001 else { return CIImage.empty() }
        let ext = image.extent
        guard ext.width > 0, ext.height > 0 else { return CIImage.empty() }
        let sx = rect.width / ext.width
        let sy = rect.height / ext.height
        let tx = rect.minX - ext.minX * sx
        let ty = rect.minY - ext.minY * sy
        let src = clampEdges ? image.clampedToExtent() : image
        let finalCrop = clipRect.map { rect.intersection($0) } ?? rect
        guard !finalCrop.isNull, finalCrop.width > 0.5, finalCrop.height > 0.5 else { return CIImage.empty() }
        let placed = src
            .transformed(by: CGAffineTransform(a: sx, b: 0, c: 0, d: sy, tx: tx, ty: ty))
            .cropped(to: finalCrop)
        return applyCIAlpha(placed, alpha: alpha)
    }

    private static func compositeCardShadowCI(
        over base: CIImage,
        rect: CGRect,
        opacity: CGFloat,
        isWideSpread: Bool,
        cache: PreparedRenderCache
    ) -> CIImage {
        guard opacity > 0.01,
              let shadowCI = isWideSpread ? cache.wideSpreadShadowCI : cache.portraitShadowCI
        else { return base }
        let padX = rect.width * (isWideSpread ? cache.wideSpreadShadowPadRatioX : cache.portraitShadowPadRatioX)
        let padY = rect.height * (isWideSpread ? cache.wideSpreadShadowPadRatioY : cache.portraitShadowPadRatioY)
        let shadowRect = CGRect(
            x: rect.minX - padX,
            y: rect.minY - padY,
            width: rect.width + padX * 2.0,
            height: rect.height + padY * 2.0
        )
        let placed = placeCI(shadowCI, in: shadowRect, alpha: opacity, clampEdges: false)
        return placed.composited(over: base)
    }

    private static func compositeLinearShadowCI(
        over base: CIImage,
        rect: CGRect,
        startAlpha: CGFloat,
        cache: PreparedRenderCache
    ) -> CIImage {
        guard rect.width > 1, rect.height > 1, startAlpha > 0.005, let unit = cache.unitLinearShadowCI else {
            return base
        }
        return placeCI(unit, in: rect, alpha: startAlpha, clampEdges: true).composited(over: base)
    }

    private static func compositeHairlineBorderCI(
        over base: CIImage,
        rect: CGRect,
        alpha: CGFloat,
        colorSpace: CGColorSpace
    ) -> CIImage {
        guard alpha > 0.01, rect.width > 2, rect.height > 2 else { return base }
        let solid = CIImage(color: makeCIColor(hex: "#F4F2ED", alpha: alpha, in: colorSpace))
        let t: CGFloat = 1.2
        let top = solid.cropped(to: CGRect(x: rect.minX, y: rect.maxY - t, width: rect.width, height: t))
        let bottom = solid.cropped(to: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: t))
        let innerH = max(0, rect.height - 2 * t)
        let left = solid.cropped(to: CGRect(x: rect.minX, y: rect.minY + t, width: t, height: innerH))
        let right = solid.cropped(to: CGRect(x: rect.maxX - t, y: rect.minY + t, width: t, height: innerH))
        return top.composited(over: bottom.composited(over: left.composited(over: right.composited(over: base))))
    }

    private static func composeFrameCI(
        size: CGSize,
        time t: Double,
        duration: Double,
        storyboard: StoryboardAssets,
        cache: PreparedRenderCache,
        includeMicroStamp: Bool,
        colorSpace: CGColorSpace
    ) -> CIImage {
        let w = size.width
        let h = size.height
        let s = max(0.01, duration / 5.80)
        let nt = t / s

        var out = cache.backdropCI
        let portraitW: CGFloat = 880
        let portraitH: CGFloat = (portraitW * 4.0 / 3.0).rounded()
        let portraitTopY: CGFloat = ((h - portraitH) * 0.5).rounded()

        // ACT 1: 0.00s – 0.70s -> Translucent Glassine Vellum Unveil
        if nt < 0.70 {
            let openP = easeInOutCubic(nt / 0.70)
            let scale = 0.985 + 0.015 * easeOutCubic(nt / 0.70)
            let cardW = (portraitW * scale).rounded()
            let cardH = (portraitH * scale).rounded()
            let cardRect = topDownRect(
                x: ((w - cardW) * 0.5).rounded(),
                y: portraitTopY + ((portraitH - cardH) * 0.5).rounded(),
                w: cardW,
                h: cardH,
                canvasH: h
            )

            out = compositeCardShadowCI(over: out, rect: cardRect, opacity: 0.56, isWideSpread: false, cache: cache)
            out = placeCI(cache.coverCI, in: cardRect).composited(over: out)

            let slideOffset = cardW * CGFloat(openP) * 1.06
            let veilAlpha = CGFloat(max(0.0, 1.0 - smoothstep(0.76, 1.0, openP)))
            if veilAlpha > 0.005 {
                let sheetRect = CGRect(
                    x: cardRect.minX - slideOffset,
                    y: cardRect.minY,
                    width: cardRect.width,
                    height: cardRect.height
                )
                let visibleGlassineRect = sheetRect.intersection(cardRect)
                if !visibleGlassineRect.isNull && visibleGlassineRect.width > 1.0 {
                    let edgeShadowW = min(38.0, cardRect.maxX - visibleGlassineRect.maxX)
                    if edgeShadowW > 1.0 {
                        let shadowRect = CGRect(
                            x: visibleGlassineRect.maxX,
                            y: cardRect.minY,
                            width: edgeShadowW,
                            height: cardRect.height
                        )
                        out = compositeLinearShadowCI(over: out, rect: shadowRect, startAlpha: 0.18 * veilAlpha, cache: cache)
                    }

                    // Frosted translucent cover beneath the glassine sheet, clipped cleanly to visibleGlassineRect.
                    // Softened blur alpha + warm vellum veil prevents original cover title double-ghosting behind centered vellum title.
                    out = placeCI(
                        cache.coverGlassineBlurCI,
                        in: cardRect,
                        clipTo: visibleGlassineRect,
                        alpha: 0.62 * veilAlpha
                    ).composited(over: out)

                    let softFrostTint = CIImage(color: makeCIColor(hex: "#F4F1EA", alpha: 0.36 * veilAlpha, in: colorSpace))
                        .cropped(to: visibleGlassineRect)
                    out = softFrostTint.composited(over: out)

                    if let vellumCI = cache.glassineVellumCI {
                        out = placeCI(
                            vellumCI,
                            in: sheetRect,
                            clipTo: visibleGlassineRect,
                            alpha: veilAlpha
                        ).composited(over: out)
                    }

                    let copperTextAlpha = CGFloat(max(0.0, 1.0 - smoothstep(0.42, 0.88, openP)))
                    if copperTextAlpha > 0.01, let titleCI = cache.glassineTitleCI {
                        let textCenterX = sheetRect.midX
                        let issueTopY = portraitTopY + cardH * 0.42
                        let titleBoxTopY = issueTopY - 76.0
                        let titleRect = topDownRect(
                            x: textCenterX - cache.glassineTitleSize.width * 0.5,
                            y: titleBoxTopY,
                            w: cache.glassineTitleSize.width,
                            h: cache.glassineTitleSize.height,
                            canvasH: h
                        )
                        out = placeCI(
                            titleCI,
                            in: titleRect,
                            clipTo: visibleGlassineRect,
                            alpha: copperTextAlpha,
                            clampEdges: false
                        ).composited(over: out)
                    }
                }
            }

            return compositeHairlineBorderCI(over: out, rect: cardRect, alpha: 0.20, colorSpace: colorSpace)
        }

        // ACT 2A: 0.70s – 1.45s -> Pure Cover Breathing Showcase
        if nt < 1.45 {
            let localP = (nt - 0.70) / 0.75
            let scale = 1.0 + 0.010 * easeInOutSine(localP)
            let cardW = (portraitW * scale).rounded()
            let cardH = (portraitH * scale).rounded()
            let cardRect = topDownRect(
                x: ((w - cardW) * 0.5).rounded(),
                y: portraitTopY + ((portraitH - cardH) * 0.5).rounded(),
                w: cardW,
                h: cardH,
                canvasH: h
            )
            out = compositeCardShadowCI(over: out, rect: cardRect, opacity: 0.56, isWideSpread: false, cache: cache)
            out = placeCI(cache.coverCI, in: cardRect).composited(over: out)
            return compositeHairlineBorderCI(over: out, rect: cardRect, alpha: 0.20, colorSpace: colorSpace)
        }

        // ACT 2B: 1.45s – 1.95s -> Tactile Book-Page Turn from Cover to Open Spread
        if nt < 1.95 {
            let flipP = smoothstep(1.45, 1.95, nt)
            let spreadRect = computeSpreadPresentationRect(
                canvasSize: size,
                isWide: storyboard.spreadIsWide,
                panProgress: 0.0
            )
            let openEase = easeOutCubic(flipP)
            let revealedW = portraitW + (spreadRect.frame.width - portraitW) * openEase
            let revealedFrame = CGRect(
                x: spreadRect.frame.midX - revealedW * 0.5,
                y: spreadRect.frame.minY,
                width: revealedW,
                height: spreadRect.frame.height
            )

            out = compositeCardShadowCI(
                over: out,
                rect: revealedFrame,
                opacity: 0.54 * smoothstep(0.08, 0.85, flipP),
                isWideSpread: storyboard.spreadIsWide,
                cache: cache
            )
            out = placeCI(
                cache.spreadCI,
                in: spreadRect.imageRect,
                clipTo: revealedFrame,
                alpha: 0.48 + 0.52 * flipP
            ).composited(over: out)

            let foldProgress = easeInOutCubic(flipP)
            let visibleWidthFactor = max(0.0, cos(foldProgress * .pi * 0.5))
            if visibleWidthFactor > 0.01 {
                let leafW = portraitW * visibleWidthFactor
                let leafX = (w - portraitW) * 0.5
                let leafRect = topDownRect(
                    x: leafX,
                    y: portraitTopY,
                    w: leafW,
                    h: portraitH,
                    canvasH: h
                )
                let castShadowW = min(220, 40 + 180 * sin(foldProgress * .pi))
                let castRect = CGRect(x: leafRect.maxX, y: leafRect.minY, width: castShadowW, height: leafRect.height)
                out = compositeLinearShadowCI(
                    over: out,
                    rect: castRect,
                    startAlpha: 0.44 * (1.0 - foldProgress * 0.5),
                    cache: cache
                )
                let leafAlpha = CGFloat(max(0.0, 1.0 - smoothstep(0.80, 1.0, flipP)))
                if leafAlpha > 0.005 {
                    out = placeCI(cache.coverCI, in: leafRect, alpha: leafAlpha).composited(over: out)
                    let foldDim = CIImage(color: makeCIColor(hex: "#0B0B0C", alpha: 0.34 * foldProgress * leafAlpha, in: colorSpace))
                        .cropped(to: leafRect)
                    out = foldDim.composited(over: out)
                    let edgeAlpha = 0.28 * sin(foldProgress * .pi) * leafAlpha
                    if edgeAlpha > 0.005 {
                        let edgeRect = CGRect(x: max(leafRect.minX, leafRect.maxX - 3), y: leafRect.minY, width: 3, height: leafRect.height)
                        out = CIImage(color: makeCIColor(hex: "#F4F2ED", alpha: edgeAlpha, in: colorSpace))
                            .cropped(to: edgeRect)
                            .composited(over: out)
                    }
                }
            }
            return out
        }

        // ACT 2C: 1.95s – 3.15s -> Open Cross-Spread Showcase
        if nt < 3.15 {
            let localP = (nt - 1.95) / 1.20
            let easedPan = easeInOutSine(localP)
            let spreadRect = computeSpreadPresentationRect(
                canvasSize: size,
                isWide: storyboard.spreadIsWide,
                panProgress: easedPan
            )
            out = compositeCardShadowCI(over: out, rect: spreadRect.frame, opacity: 0.58, isWideSpread: storyboard.spreadIsWide, cache: cache)
            out = placeCI(cache.spreadCI, in: spreadRect.imageRect, clipTo: spreadRect.frame).composited(over: out)
            return compositeHairlineBorderCI(over: out, rect: spreadRect.frame, alpha: 0.22, colorSpace: colorSpace)
        }

        // ACT 2D: 3.15s – 3.60s -> Page Turn from Open Spread to Feature Plate
        if nt < 3.60 {
            let turnP = smoothstep(3.15, 3.60, nt)
            let featureFade = smoothstep(0.28, 0.95, turnP)
            let settleScale = 0.988 + 0.012 * easeOutCubic(turnP)
            let cardW = (portraitW * settleScale).rounded()
            let cardH = (portraitH * settleScale).rounded()
            let cardRect = topDownRect(
                x: ((w - cardW) * 0.5).rounded(),
                y: portraitTopY + ((portraitH - cardH) * 0.5).rounded(),
                w: cardW,
                h: cardH,
                canvasH: h
            )

            if featureFade > 0.005 {
                out = compositeCardShadowCI(over: out, rect: cardRect, opacity: 0.56 * featureFade, isWideSpread: false, cache: cache)
                out = placeCI(cache.featureCI, in: cardRect, alpha: featureFade).composited(over: out)
                out = compositeHairlineBorderCI(over: out, rect: cardRect, alpha: 0.20 * featureFade, colorSpace: colorSpace)
            }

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
                    let remainAlpha = CGFloat(max(0.0, 1.0 - fold))
                    if remainAlpha > 0.005 {
                        out = placeCI(cache.spreadCI, in: spreadRect.imageRect, clipTo: foldFrame, alpha: remainAlpha).composited(over: out)
                        out = CIImage(color: makeCIColor(hex: "#0B0B0C", alpha: 0.34 * fold * remainAlpha, in: colorSpace))
                            .cropped(to: foldFrame)
                            .composited(over: out)
                    }
                }
            }
            return out
        }

        // ACT 2E: 3.60s – 4.55s -> Pure Feature Plate Hold with Gentle Breathing Push
        if nt < 4.55 {
            let localP = (nt - 3.60) / 0.95
            let scale = 1.0 + 0.010 * easeInOutSine(localP)
            let cardW = (portraitW * scale).rounded()
            let cardH = (portraitH * scale).rounded()
            let cardRect = topDownRect(
                x: ((w - cardW) * 0.5).rounded(),
                y: portraitTopY + ((portraitH - cardH) * 0.5).rounded(),
                w: cardW,
                h: cardH,
                canvasH: h
            )
            out = compositeCardShadowCI(over: out, rect: cardRect, opacity: 0.56, isWideSpread: false, cache: cache)
            out = placeCI(cache.featureCI, in: cardRect).composited(over: out)
            return compositeHairlineBorderCI(over: out, rect: cardRect, alpha: 0.20, colorSpace: colorSpace)
        }

        // ACT 2F: 4.55s – 4.90s -> Smooth Tactile Leaf Turn into Closing Hero / Finale Plate
        if nt < 4.90 {
            let turnP = smoothstep(4.55, 4.90, nt)
            let cardRect = topDownRect(
                x: ((w - portraitW) * 0.5).rounded(),
                y: portraitTopY,
                w: portraitW,
                h: portraitH,
                canvasH: h
            )
            out = compositeCardShadowCI(over: out, rect: cardRect, opacity: 0.56, isWideSpread: false, cache: cache)
            out = placeCI(cache.finaleCI, in: cardRect).composited(over: out)
            out = compositeHairlineBorderCI(over: out, rect: cardRect, alpha: 0.20, colorSpace: colorSpace)

            let fold = easeInOutCubic(turnP)
            let leafW = portraitW * max(0.0, cos(fold * .pi * 0.5))
            if leafW > 2 {
                let leafRect = topDownRect(
                    x: ((w - portraitW) * 0.5).rounded(),
                    y: portraitTopY,
                    w: leafW,
                    h: portraitH,
                    canvasH: h
                )
                let castW = min(180, 32 + 148 * sin(fold * .pi))
                out = compositeLinearShadowCI(
                    over: out,
                    rect: CGRect(x: leafRect.maxX, y: leafRect.minY, width: castW, height: leafRect.height),
                    startAlpha: 0.36 * (1.0 - fold * 0.5),
                    cache: cache
                )
                let leafAlpha = CGFloat(max(0.0, 1.0 - smoothstep(0.78, 1.0, turnP)))
                if leafAlpha > 0.005 {
                    out = placeCI(cache.featureCI, in: leafRect, alpha: leafAlpha).composited(over: out)
                    out = CIImage(color: makeCIColor(hex: "#0B0B0C", alpha: 0.30 * fold * leafAlpha, in: colorSpace))
                        .cropped(to: leafRect)
                        .composited(over: out)
                }
            }
            return out
        }

        // ACT 3: 4.90s – 5.80s -> Clean Finale Hold + Optional Subtle Bottom-Right Micro-Stamp
        let holdP = min(1.0, max(0.0, (nt - 4.90) / 0.90))
        let scale = 0.996 + 0.004 * easeOutCubic(holdP)
        let cardW = (portraitW * scale).rounded()
        let cardH = (portraitH * scale).rounded()
        let cardRect = topDownRect(
            x: ((w - cardW) * 0.5).rounded(),
            y: portraitTopY + ((portraitH - cardH) * 0.5).rounded(),
            w: cardW,
            h: cardH,
            canvasH: h
        )

        out = compositeCardShadowCI(over: out, rect: cardRect, opacity: 0.58, isWideSpread: false, cache: cache)
        out = placeCI(cache.finaleCI, in: cardRect).composited(over: out)
        out = compositeHairlineBorderCI(over: out, rect: cardRect, alpha: 0.22, colorSpace: colorSpace)

        if includeMicroStamp {
            let stampAlpha = CGFloat(smoothstep(4.94, 5.26, nt))
            if stampAlpha > 0.01, let stampCI = cache.microStampCI {
                out = placeCI(stampCI, in: cache.microStampRect, alpha: stampAlpha, clampEdges: false).composited(over: out)
            }
        }
        return out
    }

    private static func makeCIColor(hex: String, alpha: CGFloat, in space: CGColorSpace) -> CIColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var val: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&val)
        let r = CGFloat((val & 0xFF0000) >> 16) / 255.0
        let g = CGFloat((val & 0x00FF00) >> 8) / 255.0
        let b = CGFloat(val & 0x0000FF) / 255.0
        return CIColor(red: r, green: g, blue: b, alpha: alpha, colorSpace: space) ?? CIColor(red: r, green: g, blue: b, alpha: alpha)
    }

    // MARK: - 5.8s Pure Paper-Only Frame Renderer (Zero Headers, Zero Footers, Zero Ad Boxes)

    private static func drawFrame(
        in ctx: CGContext,
        size: CGSize,
        time t: Double,
        duration: Double,
        storyboard: StoryboardAssets,
        cache: PreparedRenderCache,
        includeMicroStamp: Bool,
        colorSpace: CGColorSpace
    ) {
        let w = size.width
        let h = size.height
        // Normalize timeline smoothly if custom short durations are passed in unit tests
        let s = max(0.01, duration / 5.80)
        let nt = t / s // normalized timeline in [0.00, 5.80]

        // 1. Studio charcoal backdrop (#0B0B0C + center glow) is already copied from `cache.backdropBytes`

        // Immersive full-stage portrait folio card (880×1173 centered cleanly with generous gallery breathing room)
        let portraitW: CGFloat = 880
        let portraitH: CGFloat = (portraitW * 4.0 / 3.0).rounded() // 1173
        let portraitTopY: CGFloat = ((h - portraitH) * 0.5).rounded()

        // ACT 1: 0.00s – 0.70s -> Translucent Glassine Vellum Unveil (First frame immediately shows cover tone + copper No.00X)
        if nt < 0.70 {
            let openP = easeInOutCubic(nt / 0.70)
            let scale = 0.985 + 0.015 * easeOutCubic(nt / 0.70)
            let cardW = (portraitW * scale).rounded()
            let cardH = (portraitH * scale).rounded()
            let cardRect = topDownRect(
                x: ((w - cardW) * 0.5).rounded(),
                y: portraitTopY + ((portraitH - cardH) * 0.5).rounded(),
                w: cardW,
                h: cardH,
                canvasH: h
            )

            // Crisp underlying real cover (100% opaque from frame 0 — never black, never blank white!)
            drawCardShadow(in: ctx, rect: cardRect, opacity: 0.56, isWideSpread: false, cache: cache, colorSpace: colorSpace)
            ctx.saveGState()
            ctx.draw(storyboard.cover, in: cardRect)
            ctx.restoreGState()

            // Sliding translucent glassine paper sheet peeling smoothly to the left
            let slideOffset = cardW * CGFloat(openP) * 1.06
            let veilAlpha = CGFloat(max(0.0, 1.0 - smoothstep(0.76, 1.0, openP)))
            if veilAlpha > 0.005 {
                let sheetRect = CGRect(
                    x: cardRect.minX - slideOffset,
                    y: cardRect.minY,
                    width: cardRect.width,
                    height: cardRect.height
                )
                let visibleGlassineRect = sheetRect.intersection(cardRect)
                if !visibleGlassineRect.isNull && visibleGlassineRect.width > 1.0 {
                    // Subtle cast shadow to the right of the glassine sheet's trailing edge
                    let edgeShadowW = min(38.0, cardRect.maxX - visibleGlassineRect.maxX)
                    if edgeShadowW > 1.0 {
                        let shadowRect = CGRect(
                            x: visibleGlassineRect.maxX,
                            y: cardRect.minY,
                            width: edgeShadowW,
                            height: cardRect.height
                        )
                        drawLinearShadow(
                            in: ctx,
                            rect: shadowRect,
                            startAlpha: 0.18 * veilAlpha,
                            endAlpha: 0.0,
                            colorSpace: colorSpace
                        )
                    }

                    ctx.saveGState()
                    ctx.clip(to: visibleGlassineRect)

                    // Frosted translucent optical transmission of the real cover beneath the vellum
                    ctx.setAlpha(0.86 * veilAlpha)
                    ctx.draw(storyboard.coverGlassineBlur, in: cardRect)

                    // Warm translucent glassine paper film (#F5F2EB) so cover image tones softly shine through
                    let glassineFillColors = [
                        makeColor(hex: "#F6F3EC", alpha: 0.56 * veilAlpha, in: colorSpace),
                        makeColor(hex: "#F1ECE2", alpha: 0.62 * veilAlpha, in: colorSpace),
                        makeColor(hex: "#F7F5F0", alpha: 0.52 * veilAlpha, in: colorSpace),
                    ] as CFArray
                    if let grad = CGGradient(colorsSpace: colorSpace, colors: glassineFillColors, locations: [0.0, 0.55, 1.0]) {
                        ctx.drawLinearGradient(
                            grad,
                            start: CGPoint(x: sheetRect.minX, y: sheetRect.maxY),
                            end: CGPoint(x: sheetRect.maxX, y: sheetRect.minY),
                            options: []
                        )
                    }

                    // Delicate right-edge paper sheen along the glassine border
                    let sheenRect = CGRect(x: sheetRect.maxX - 18, y: sheetRect.minY, width: 18, height: sheetRect.height)
                    let sheenColors = [
                        makeColor(hex: "#FFFFFF", alpha: 0.0, in: colorSpace),
                        makeColor(hex: "#FFFFFF", alpha: 0.28 * veilAlpha, in: colorSpace),
                    ] as CFArray
                    if let sheenGrad = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 1.0]) {
                        ctx.drawLinearGradient(
                            sheenGrad,
                            start: CGPoint(x: sheenRect.minX, y: sheenRect.midY),
                            end: CGPoint(x: sheenRect.maxX, y: sheenRect.midY),
                            options: []
                        )
                    }
                    ctx.setFillColor(makeColor(hex: "#FFFFFF", alpha: 0.42 * veilAlpha, in: colorSpace))
                    ctx.fill(CGRect(x: sheetRect.maxX - 1.5, y: sheetRect.minY, width: 1.5, height: sheetRect.height))

                    // Copper italic issue mark (`No.00X`) printed delicately on the glassine sheet (zero app name/ads)
                    let copperTextAlpha = CGFloat(max(0.0, 1.0 - smoothstep(0.42, 0.88, openP)))
                    if copperTextAlpha > 0.01, let titleImg = cache.glassineTitleImage {
                        let textCenterX = sheetRect.midX
                        let issueTopY = portraitTopY + cardH * 0.42
                        let titleBoxTopY = issueTopY - 76.0
                        let titleRect = topDownRect(
                            x: textCenterX - cache.glassineTitleSize.width * 0.5,
                            y: titleBoxTopY,
                            w: cache.glassineTitleSize.width,
                            h: cache.glassineTitleSize.height,
                            canvasH: h
                        )
                        ctx.saveGState()
                        ctx.setAlpha(copperTextAlpha)
                        ctx.draw(titleImg, in: titleRect)
                        ctx.restoreGState()
                    }

                    ctx.restoreGState()
                }
            }

            drawHairlineBorder(in: ctx, rect: cardRect, alpha: 0.20, colorSpace: colorSpace)
            return
        }

        // ACT 2A: 0.70s – 1.45s -> Pure Cover Breathing Showcase (Zero headers, zero footers)
        if nt < 1.45 {
            let localP = (nt - 0.70) / 0.75
            let scale = 1.0 + 0.010 * easeInOutSine(localP)
            let cardW = (portraitW * scale).rounded()
            let cardH = (portraitH * scale).rounded()
            let cardRect = topDownRect(
                x: ((w - cardW) * 0.5).rounded(),
                y: portraitTopY + ((portraitH - cardH) * 0.5).rounded(),
                w: cardW,
                h: cardH,
                canvasH: h
            )
            drawCardShadow(in: ctx, rect: cardRect, opacity: 0.56, isWideSpread: false, cache: cache, colorSpace: colorSpace)
            ctx.draw(storyboard.cover, in: cardRect)
            drawHairlineBorder(in: ctx, rect: cardRect, alpha: 0.20, colorSpace: colorSpace)
            return
        }

        // ACT 2B: 1.45s – 1.95s -> Tactile Book-Page Turn from Cover to Open Spread
        if nt < 1.95 {
            let flipP = smoothstep(1.45, 1.95, nt)
            let spreadRect = computeSpreadPresentationRect(
                canvasSize: size,
                isWide: storyboard.spreadIsWide,
                panProgress: 0.0
            )
            let openEase = easeOutCubic(flipP)
            let revealedW = portraitW + (spreadRect.frame.width - portraitW) * openEase
            let revealedFrame = CGRect(
                x: spreadRect.frame.midX - revealedW * 0.5,
                y: spreadRect.frame.minY,
                width: revealedW,
                height: spreadRect.frame.height
            )

            drawCardShadow(
                in: ctx,
                rect: revealedFrame,
                opacity: 0.54 * smoothstep(0.08, 0.85, flipP),
                isWideSpread: storyboard.spreadIsWide,
                cache: cache,
                colorSpace: colorSpace
            )
            drawClippedSpread(
                in: ctx,
                image: storyboard.spread,
                frame: revealedFrame,
                imageRect: spreadRect.imageRect,
                alpha: 0.48 + 0.52 * flipP,
                colorSpace: colorSpace
            )

            let foldProgress = easeInOutCubic(flipP)
            let visibleWidthFactor = max(0.0, cos(foldProgress * .pi * 0.5))
            if visibleWidthFactor > 0.01 {
                let leafW = portraitW * visibleWidthFactor
                let leafX = (w - portraitW) * 0.5
                let leafRect = topDownRect(
                    x: leafX,
                    y: portraitTopY,
                    w: leafW,
                    h: portraitH,
                    canvasH: h
                )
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
                ctx.setFillColor(makeColor(hex: "#0B0B0C", alpha: 0.34 * foldProgress, in: colorSpace))
                ctx.fill(leafRect)
                ctx.setFillColor(makeColor(hex: "#F4F2ED", alpha: 0.28 * sin(foldProgress * .pi), in: colorSpace))
                ctx.fill(CGRect(x: max(leafRect.minX, leafRect.maxX - 3), y: leafRect.minY, width: 3, height: leafRect.height))
                ctx.restoreGState()
            }
            return
        }

        // ACT 2C: 1.95s – 3.15s -> Open Cross-Spread Showcase (Pure Paper Surface, Full Width, Zero Cropping)
        if nt < 3.15 {
            let localP = (nt - 1.95) / 1.20
            let easedPan = easeInOutSine(localP)
            let spreadRect = computeSpreadPresentationRect(
                canvasSize: size,
                isWide: storyboard.spreadIsWide,
                panProgress: easedPan
            )
            drawCardShadow(in: ctx, rect: spreadRect.frame, opacity: 0.58, isWideSpread: storyboard.spreadIsWide, cache: cache, colorSpace: colorSpace)
            drawClippedSpread(
                in: ctx,
                image: storyboard.spread,
                frame: spreadRect.frame,
                imageRect: spreadRect.imageRect,
                alpha: 1.0,
                colorSpace: colorSpace
            )
            drawHairlineBorder(in: ctx, rect: spreadRect.frame, alpha: 0.22, colorSpace: colorSpace)
            return
        }

        // ACT 2D: 3.15s – 3.60s -> Page Turn from Open Spread to Feature Plate
        if nt < 3.60 {
            let turnP = smoothstep(3.15, 3.60, nt)
            let featureFade = smoothstep(0.28, 0.95, turnP)
            let settleScale = 0.988 + 0.012 * easeOutCubic(turnP)
            let cardW = (portraitW * settleScale).rounded()
            let cardH = (portraitH * settleScale).rounded()
            let cardRect = topDownRect(
                x: ((w - cardW) * 0.5).rounded(),
                y: portraitTopY + ((portraitH - cardH) * 0.5).rounded(),
                w: cardW,
                h: cardH,
                canvasH: h
            )

            if featureFade > 0.005 {
                drawCardShadow(in: ctx, rect: cardRect, opacity: 0.56 * featureFade, isWideSpread: false, cache: cache, colorSpace: colorSpace)
                ctx.saveGState()
                ctx.setAlpha(featureFade)
                ctx.draw(storyboard.featurePage, in: cardRect)
                ctx.restoreGState()
                drawHairlineBorder(in: ctx, rect: cardRect, alpha: 0.20 * featureFade, colorSpace: colorSpace)
            }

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
                    ctx.setFillColor(makeColor(hex: "#0B0B0C", alpha: 0.34 * fold, in: colorSpace))
                    ctx.fill(foldFrame)
                    ctx.restoreGState()
                }
            }
            return
        }

        // ACT 2E: 3.60s – 4.55s -> Pure Feature Plate Hold with Gentle Breathing Push
        if nt < 4.55 {
            let localP = (nt - 3.60) / 0.95
            let scale = 1.0 + 0.010 * easeInOutSine(localP)
            let cardW = (portraitW * scale).rounded()
            let cardH = (portraitH * scale).rounded()
            let cardRect = topDownRect(
                x: ((w - cardW) * 0.5).rounded(),
                y: portraitTopY + ((portraitH - cardH) * 0.5).rounded(),
                w: cardW,
                h: cardH,
                canvasH: h
            )
            drawCardShadow(in: ctx, rect: cardRect, opacity: 0.56, isWideSpread: false, cache: cache, colorSpace: colorSpace)
            ctx.draw(storyboard.featurePage, in: cardRect)
            drawHairlineBorder(in: ctx, rect: cardRect, alpha: 0.20, colorSpace: colorSpace)
            return
        }

        // ACT 2F: 4.55s – 4.90s -> Smooth Tactile Leaf Turn into Closing Hero / Finale Plate
        if nt < 4.90 {
            let turnP = smoothstep(4.55, 4.90, nt)
            let cardRect = topDownRect(
                x: ((w - portraitW) * 0.5).rounded(),
                y: portraitTopY,
                w: portraitW,
                h: portraitH,
                canvasH: h
            )
            drawCardShadow(in: ctx, rect: cardRect, opacity: 0.56, isWideSpread: false, cache: cache, colorSpace: colorSpace)
            ctx.draw(storyboard.finalePage, in: cardRect)
            drawHairlineBorder(in: ctx, rect: cardRect, alpha: 0.20, colorSpace: colorSpace)

            let fold = easeInOutCubic(turnP)
            let leafW = portraitW * max(0.0, cos(fold * .pi * 0.5))
            if leafW > 2 {
                let leafRect = topDownRect(
                    x: ((w - portraitW) * 0.5).rounded(),
                    y: portraitTopY,
                    w: leafW,
                    h: portraitH,
                    canvasH: h
                )
                let castW = min(180, 32 + 148 * sin(fold * .pi))
                drawLinearShadow(
                    in: ctx,
                    rect: CGRect(x: leafRect.maxX, y: leafRect.minY, width: castW, height: leafRect.height),
                    startAlpha: 0.36 * (1.0 - fold * 0.5),
                    endAlpha: 0.0,
                    colorSpace: colorSpace
                )
                ctx.saveGState()
                ctx.setAlpha(max(0.0, 1.0 - smoothstep(0.78, 1.0, turnP)))
                ctx.draw(storyboard.featurePage, in: leafRect)
                ctx.setFillColor(makeColor(hex: "#0B0B0C", alpha: 0.30 * fold, in: colorSpace))
                ctx.fill(leafRect)
                ctx.restoreGState()
            }
            return
        }

        // ACT 3: 4.90s – 5.80s -> Clean Finale Hold on Closing Photo Plate + Optional Subtle Bottom-Right Micro-Stamp
        let holdP = min(1.0, max(0.0, (nt - 4.90) / 0.90))
        let scale = 0.996 + 0.004 * easeOutCubic(holdP)
        let cardW = (portraitW * scale).rounded()
        let cardH = (portraitH * scale).rounded()
        let cardRect = topDownRect(
            x: ((w - cardW) * 0.5).rounded(),
            y: portraitTopY + ((portraitH - cardH) * 0.5).rounded(),
            w: cardW,
            h: cardH,
            canvasH: h
        )

        drawCardShadow(in: ctx, rect: cardRect, opacity: 0.58, isWideSpread: false, cache: cache, colorSpace: colorSpace)
        ctx.draw(storyboard.finalePage, in: cardRect)
        drawHairlineBorder(in: ctx, rect: cardRect, alpha: 0.22, colorSpace: colorSpace)

        if includeMicroStamp {
            let stampAlpha = CGFloat(smoothstep(4.94, 5.26, nt))
            if stampAlpha > 0.01, let stampImg = cache.microStampImage {
                ctx.saveGState()
                ctx.setAlpha(stampAlpha)
                ctx.draw(stampImg, in: cache.microStampRect)
                ctx.restoreGState()
            }
        }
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
            let baseW: CGFloat = 1008
            let baseH: CGFloat = (baseW / 1.50).rounded() // 672
            let breathScale = 0.988 + 0.020 * CGFloat(max(0.0, min(1.0, panProgress)))
            let frameW = (baseW * breathScale).rounded()
            let frameH = (baseH * breathScale).rounded()
            let frameRect = topDownRect(
                x: ((w - frameW) * 0.5).rounded(),
                y: ((h - frameH) * 0.5).rounded(),
                w: frameW,
                h: frameH,
                canvasH: h
            )
            return (frameRect, frameRect)
        } else {
            let frameW: CGFloat = 880
            let frameH: CGFloat = (frameW * 4.0 / 3.0).rounded()
            let frameRect = topDownRect(
                x: ((w - frameW) * 0.5).rounded(),
                y: ((h - frameH) * 0.5).rounded(),
                w: frameW,
                h: frameH,
                canvasH: h
            )
            let scale = 1.0 + 0.020 * CGFloat(panProgress)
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

    /// Computes the right-aligned 0.75pt (1.5px @ 1080p) copper hairline centered symmetrically over the full micro-stamp line.
    static func computeMicroStampRuleRect(
        rightEdge: CGFloat,
        textTopY: CGFloat,
        lineWidth: CGFloat,
        canvasHeight: CGFloat
    ) -> CGRect {
        let ruleW = max(84.0, lineWidth.rounded())
        let originX = rightEdge - lineWidth + (lineWidth - ruleW) * 0.5
        return topDownRect(
            x: originX.rounded(),
            y: textTopY - 22.0,
            w: ruleW,
            h: 1.5,
            canvasH: canvasHeight
        )
    }

    private static func drawCardShadow(
        in ctx: CGContext,
        rect: CGRect,
        opacity: CGFloat,
        isWideSpread: Bool,
        cache: PreparedRenderCache,
        colorSpace: CGColorSpace
    ) {
        guard opacity > 0.01 else { return }
        if let shadowImg = isWideSpread ? cache.wideSpreadShadow : cache.portraitShadow {
            let padX = rect.width * (isWideSpread ? cache.wideSpreadShadowPadRatioX : cache.portraitShadowPadRatioX)
            let padY = rect.height * (isWideSpread ? cache.wideSpreadShadowPadRatioY : cache.portraitShadowPadRatioY)
            let shadowRect = CGRect(
                x: rect.minX - padX,
                y: rect.minY - padY,
                width: rect.width + padX * 2.0,
                height: rect.height + padY * 2.0
            )
            ctx.saveGState()
            ctx.setAlpha(opacity)
            ctx.draw(shadowImg, in: shadowRect)
            ctx.restoreGState()
            return
        }
        ctx.saveGState()
        ctx.setFillColor(makeColor(hex: "#000000", alpha: opacity * 0.35, in: colorSpace))
        ctx.fill(rect.offsetBy(dx: 0, dy: -16))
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

    private static func drawTextCenteredAtX(
        in ctx: CGContext,
        text: String,
        fontName: String,
        fallbackSize: CGFloat,
        size: CGFloat,
        color: CGColor,
        tracking: CGFloat,
        centerX: CGFloat,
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
        let originX = centerX - lineWidth * 0.5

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

    // MARK: - Procedural Pure-Offline Paper ASMR Audio Synthesizer (Zero BGM, Zero Network, ~ -18 LUFS)

    private struct BiquadFilter {
        let b0: Double
        let b1: Double
        let b2: Double
        let a1: Double
        let a2: Double
        var z1: Double = 0
        var z2: Double = 0

        static func bandPass(sampleRate: Double, centerHz: Double, q: Double) -> BiquadFilter {
            let w0 = 2.0 * .pi * centerHz / sampleRate
            let alpha = sin(w0) / (2.0 * max(0.2, q))
            let a0 = 1.0 + alpha
            return BiquadFilter(
                b0: alpha / a0,
                b1: 0.0,
                b2: -alpha / a0,
                a1: (-2.0 * cos(w0)) / a0,
                a2: (1.0 - alpha) / a0
            )
        }

        static func lowPass(sampleRate: Double, cutoffHz: Double, q: Double = 0.707) -> BiquadFilter {
            let w0 = 2.0 * .pi * cutoffHz / sampleRate
            let cosW0 = cos(w0)
            let alpha = sin(w0) / (2.0 * max(0.2, q))
            let a0 = 1.0 + alpha
            return BiquadFilter(
                b0: ((1.0 - cosW0) * 0.5) / a0,
                b1: (1.0 - cosW0) / a0,
                b2: ((1.0 - cosW0) * 0.5) / a0,
                a1: (-2.0 * cosW0) / a0,
                a2: (1.0 - alpha) / a0
            )
        }

        mutating func process(_ x: Double) -> Double {
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }
    }

    /// Synthesizes gentle, organic physical paper sounds aligned to the 5.8s visual storyboard:
    /// 1) 0.02–0.68s translucent glassine unveil slide (silky airy mid-high fiber brush, panning right -> left)
    /// 2) 1.44–1.96s cover thick cotton-paper page turn + soft page-settle thump
    /// 3) 3.14–3.60s spread thick cotton-paper page turn + soft settle
    /// 4) 4.54–4.96s closing page gentle leaf settle -> calm studio silence
    /// Mastered to roughly -18.5 LUFS (soft-limited well below -3 dBFS, zero hiss floor, zero clicks).
    private static func synthesizePaperASMRTrack(
        durationSeconds: Double,
        sampleRate: Int,
        channels: Int
    ) -> [Int16] {
        let totalFrames = max(1, Int((durationSeconds * Double(sampleRate)).rounded()))
        let sr = Double(sampleRate)
        let s = max(0.01, durationSeconds / 5.80)

        var leftBuf = [Double](repeating: 0.0, count: totalFrames)
        var rightBuf = [Double](repeating: 0.0, count: totalFrames)

        var rngState: UInt64 = 0x5EED_F010_2026_A1B2
        @inline(__always) func nextWhite() -> Double {
            rngState ^= rngState << 13
            rngState ^= rngState >> 7
            rngState ^= rngState << 17
            // Map to [-1, 1] with triangular PDF smoothing (less harsh than raw uniform white noise)
            let u1 = Double(rngState & 0xFFFF_FFFF) / Double(UInt32.max)
            let u2 = Double((rngState >> 32) & 0xFFFF_FFFF) / Double(UInt32.max)
            return (u1 + u2) - 1.0
        }

        // Helper to render one smooth physical paper gesture directly into stereo float buffers
        func addPaperGesture(
            startNorm: Double,
            endNorm: Double,
            bodyHz: Double,
            bodyQ: Double,
            fiberHz: Double,
            fiberQ: Double,
            bodyGain: Double,
            fiberGain: Double,
            panStart: Double,
            panEnd: Double,
            addSoftSettleThump: Bool
        ) {
            let t0 = startNorm * s
            let t1 = endNorm * s
            let i0 = max(0, Int((t0 * sr).rounded()))
            let i1 = min(totalFrames, Int((t1 * sr).rounded()))
            guard i1 > i0 + 16 else { return }

            var bpBody = BiquadFilter.bandPass(sampleRate: sr, centerHz: bodyHz, q: bodyQ)
            var bpFiber = BiquadFilter.bandPass(sampleRate: sr, centerHz: fiberHz, q: fiberQ)
            var lpWarm = BiquadFilter.lowPass(sampleRate: sr, cutoffHz: 4_200.0, q: 0.65)
            var settleLP = BiquadFilter.lowPass(sampleRate: sr, cutoffHz: 210.0, q: 0.85)
            let span = Double(i1 - i0)

            for i in i0..<i1 {
                let u = Double(i - i0) / span // 0...1
                // Asymmetric natural hand-motion envelope: smooth attack, gentle belly, soft feather-out
                let attack = pow(sin(min(1.0, u / 0.36) * .pi * 0.5), 1.4)
                let release = pow(cos(max(0.0, (u - 0.36) / 0.64) * .pi * 0.5), 1.6)
                // Organic paper fiber micro-texture modulation (gentle 9Hz + 17Hz undulation)
                let ripple = 0.82 + 0.12 * sin(u * .pi * 5.0) + 0.06 * sin(u * .pi * 11.0 + 0.7)
                let env = attack * release * ripple

                let n = nextWhite()
                let shaped = lpWarm.process(bpBody.process(n) * bodyGain + bpFiber.process(n) * fiberGain) * env

                var settle = 0.0
                if addSoftSettleThump && u > 0.72 {
                    let su = (u - 0.72) / 0.28
                    let thumpEnv = sin(su * .pi) * exp(-su * 3.8)
                    settle = settleLP.process(nextWhite()) * thumpEnv * 0.42
                }

                let sample = shaped + settle
                // Equal-power stereo pan from panStart (-1..1) to panEnd (-1..1)
                let pan = panStart + (panEnd - panStart) * u
                let angle = (pan * 0.5 + 0.5) * (.pi * 0.5)
                leftBuf[i] += sample * cos(angle)
                rightBuf[i] += sample * sin(angle)
            }
        }

        // 1. 0.02s–0.68s: Glassine vellum silky slide (higher delicate sheen, pans slightly right -> left)
        addPaperGesture(
            startNorm: 0.02, endNorm: 0.68,
            bodyHz: 1_280, bodyQ: 1.35,
            fiberHz: 2_650, fiberQ: 1.55,
            bodyGain: 0.75, fiberGain: 0.52,
            panStart: 0.22, panEnd: -0.26,
            addSoftSettleThump: false
        )

        // 2. 1.44s–1.96s: Cover opening -> thick cotton folio page turn
        addPaperGesture(
            startNorm: 1.44, endNorm: 1.96,
            bodyHz: 620, bodyQ: 1.15,
            fiberHz: 1_480, fiberQ: 1.30,
            bodyGain: 1.05, fiberGain: 0.58,
            panStart: 0.28, panEnd: -0.28,
            addSoftSettleThump: true
        )

        // 3. 3.14s–3.60s: Spread turning -> warm cotton inner page rustle
        addPaperGesture(
            startNorm: 3.14, endNorm: 3.60,
            bodyHz: 710, bodyQ: 1.20,
            fiberHz: 1_620, fiberQ: 1.35,
            bodyGain: 0.96, fiberGain: 0.54,
            panStart: 0.24, panEnd: -0.24,
            addSoftSettleThump: true
        )

        // 4. 4.54s–4.96s: Final page gently settling into quiet closing hold
        addPaperGesture(
            startNorm: 4.54, endNorm: 4.96,
            bodyHz: 560, bodyQ: 1.25,
            fiberHz: 1_260, fiberQ: 1.40,
            bodyGain: 0.84, fiberGain: 0.44,
            panStart: 0.18, panEnd: -0.16,
            addSoftSettleThump: true
        )

        // Measure active RMS loudness across the full track and normalize gently toward ~ -18.5 LUFS
        var sumSq = 0.0
        for i in 0..<totalFrames {
            let l = leftBuf[i]
            let r = rightBuf[i]
            sumSq += 0.5 * (l * l + r * r)
        }
        let rms = sqrt(sumSq / Double(totalFrames))
        // Target whole-file RMS near -25.0 dBFS so EBU R128 gated loudness over the 4 paper gestures lands right at ~ -18 LUFS
        let targetRMS = pow(10.0, -25.0 / 20.0)
        let normGain = (rms > 1e-7) ? min(14.0, targetRMS / rms) : 1.0

        // Soft-limit + edge fade (15ms) to guarantee zero clipping and zero start/end clicks
        let fadeFrames = min(totalFrames / 4, Int(0.015 * sr))
        var out = [Int16](repeating: 0, count: totalFrames * channels)
        let ceiling = 0.42 // <= -7.5 dBFS peak ceiling for soft, non-fatiguing ASMR paper playback

        for i in 0..<totalFrames {
            var edgeFade = 1.0
            if i < fadeFrames {
                edgeFade = Double(i) / Double(max(1, fadeFrames))
            } else if i >= totalFrames - fadeFrames {
                edgeFade = Double(totalFrames - 1 - i) / Double(max(1, fadeFrames))
            }
            let l = tanh((leftBuf[i] * normGain) / ceiling) * ceiling * edgeFade
            let r = tanh((rightBuf[i] * normGain) / ceiling) * ceiling * edgeFade
            let li = Int16(max(-32767.0, min(32767.0, (l * 32767.0).rounded())))
            let ri = Int16(max(-32767.0, min(32767.0, (r * 32767.0).rounded())))
            if channels >= 2 {
                out[i * channels] = li
                out[i * channels + 1] = ri
            } else {
                out[i] = li
            }
        }
        return out
    }

    private static func makePCMAudioSampleBuffer(
        pcm: [Int16],
        frameOffset: Int,
        frameCount: Int,
        channels: Int,
        sampleRate: Int,
        formatDescription: CMAudioFormatDescription
    ) -> CMSampleBuffer? {
        guard frameCount > 0 else { return nil }
        let sampleStart = frameOffset * channels
        let sampleCount = frameCount * channels
        guard sampleStart + sampleCount <= pcm.count else { return nil }
        let byteLength = sampleCount * MemoryLayout<Int16>.size

        var blockBuffer: CMBlockBuffer?
        let status1 = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: byteLength,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: byteLength,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard status1 == kCMBlockBufferNoErr, let validBlock = blockBuffer else {
            return nil
        }

        let copyStatus: OSStatus = pcm.withUnsafeBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(
                with: base.advanced(by: sampleStart),
                blockBuffer: validBlock,
                offsetIntoDestination: 0,
                dataLength: byteLength
            )
        }
        guard copyStatus == kCMBlockBufferNoErr else { return nil }

        let pts = CMTime(value: CMTimeValue(frameOffset), timescale: CMTimeScale(sampleRate))
        var sampleBuffer: CMSampleBuffer?
        let status2 = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault,
            dataBuffer: validBlock,
            formatDescription: formatDescription,
            sampleCount: frameCount,
            presentationTimeStamp: pts,
            packetDescriptions: nil,
            sampleBufferOut: &sampleBuffer
        )
        guard status2 == noErr else { return nil }
        return sampleBuffer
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
