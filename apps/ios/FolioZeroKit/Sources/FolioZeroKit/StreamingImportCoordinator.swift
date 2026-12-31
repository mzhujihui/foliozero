import CoreGraphics
import Foundation

/// Coordinates bounded-concurrency photo import (`<= 100` items, `<= 2` concurrent decoders,
/// `<= 9` retained 384px previews) with epoch cancellation and unreferenced orphan asset rollback.
public enum StreamingImportCoordinator {
    public static let maxBatchCount = 100
    public static let maxConcurrentItems = 2
    public static let maxRetainedPreviewImages = 9
}

// MARK: - Streaming First-Frame Preview Models

/// Lightweight per-slot state for interactive streaming preview while full batch registration & analysis run in background.
public struct StreamingPreviewSlot: Identifiable, Sendable {
    public let index: Int
    public var id: Int { index }
    public var previewImage: CGImage?
    public var isFromFastLocalThumbnail: Bool
    public var registeredToken: String?
    public var deduplicated: Bool
    public var failed: Bool

    public init(
        index: Int,
        previewImage: CGImage? = nil,
        isFromFastLocalThumbnail: Bool = false,
        registeredToken: String? = nil,
        deduplicated: Bool = false,
        failed: Bool = false
    ) {
        self.index = index
        self.previewImage = previewImage
        self.isFromFastLocalThumbnail = isFromFastLocalThumbnail
        self.registeredToken = registeredToken
        self.deduplicated = deduplicated
        self.failed = failed
    }
}

/// Interactive temporary preview state shown during manual photo import without modifying the formal snapshot.
public struct StreamingImportPreviewState: Sendable {
    public enum Phase: String, Sendable, Equatable {
        case loading
        case analyzing
        case finalizing
    }

    public let epoch: UInt64
    public let totalCount: Int
    public let targetTripId: String
    public let isCreatingNewProject: Bool
    public var loadedCount: Int
    public var analyzedCount: Int
    public var analyzableTotal: Int
    public var failedCount: Int
    public var deduplicatedCount: Int
    public var firstArrivedIndex: Int?
    public var slots: [StreamingPreviewSlot]
    public var phase: Phase

    public init(
        epoch: UInt64,
        totalCount: Int,
        targetTripId: String,
        isCreatingNewProject: Bool,
        loadedCount: Int = 0,
        analyzedCount: Int = 0,
        analyzableTotal: Int = 0,
        failedCount: Int = 0,
        deduplicatedCount: Int = 0,
        firstArrivedIndex: Int? = nil,
        slots: [StreamingPreviewSlot],
        phase: Phase = .loading
    ) {
        self.epoch = epoch
        self.totalCount = totalCount
        self.targetTripId = targetTripId
        self.isCreatingNewProject = isCreatingNewProject
        self.loadedCount = loadedCount
        self.analyzedCount = analyzedCount
        self.analyzableTotal = analyzableTotal
        self.failedCount = failedCount
        self.deduplicatedCount = deduplicatedCount
        self.firstArrivedIndex = firstArrivedIndex
        self.slots = slots
        self.phase = phase
    }

    /// Plain-language live counter.
    public var progressCounterText: String {
        let m = analyzableTotal > 0 ? analyzableTotal : totalCount
        if analyzedCount > 0 {
            return fzL("import.progress.analyzing", loadedCount, totalCount, analyzedCount, m)
        }
        return fzL("import.progress.loading", loadedCount, totalCount)
    }

    public var hasAnyPreviewImage: Bool {
        slots.contains { $0.previewImage != nil }
    }

    /// Fastest arrived 384px first-frame preview image for immediate <=0.5s darkroom developing on stage.
    public var firstAvailablePreviewImage: CGImage? {
        if let first = firstArrivedIndex,
           let slot = slots.first(where: { $0.index == first }),
           let img = slot.previewImage
        {
            return img
        }
        return slots.first(where: { $0.previewImage != nil })?.previewImage
    }

    /// Up to 4 currently available 384px streaming preview images in original picker order.
    public var availablePreviewImages: [CGImage] {
        Array(slots.compactMap(\.previewImage).prefix(4))
    }
}

/// Result of loading a single photo item from PhotosPicker or PhotoLibrary without retaining full-res buffers unnecessarily.
public enum StreamingImportLoadOutcome: Sendable {
    case data(Data)
    case file(URL, removeAfterUse: Bool)
    case cloudUnavailable
    case stalledTimeout
    case timedOut
    case failed
}

public extension StreamingImportCoordinator {
    static let defaultProgressStallTimeoutSeconds: TimeInterval = 15.0
    static let defaultMaxTotalLoadTimeoutSeconds: TimeInterval = 90.0

    /// Observes an `NSItemProvider`/`PhotosPickerItem` `Progress` and only aborts with `.stalledTimeout`
    /// if `Progress` makes zero advancement for `stallTimeoutSeconds` (default 15s) or exceeds `maxTotalTimeoutSeconds` (default 90s).
    /// Active large 48MP iCloud downloads that steadily advance beyond 15s are NEVER killed prematurely.
    static func loadWithProgressStallTimeout(
        stallTimeoutSeconds: TimeInterval = defaultProgressStallTimeoutSeconds,
        maxTotalTimeoutSeconds: TimeInterval = defaultMaxTotalLoadTimeoutSeconds,
        pollIntervalNanoseconds: UInt64 = 200_000_000,
        clock: (@Sendable () -> TimeInterval)? = nil,
        startOperation: @escaping @Sendable (@escaping @Sendable (StreamingImportLoadOutcome) -> Void) -> Progress
    ) async -> StreamingImportLoadOutcome {
        final class StateBox: @unchecked Sendable {
            private let lock = NSLock()
            private var continuation: CheckedContinuation<StreamingImportLoadOutcome, Never>?
            private var finished = false
            private var pendingOutcome: StreamingImportLoadOutcome?
            private var progress: Progress?

            var isFinished: Bool {
                lock.lock()
                defer { lock.unlock() }
                return finished
            }

            func setProgress(_ p: Progress) {
                lock.lock()
                progress = p
                let alreadyDone = finished
                lock.unlock()
                if alreadyDone {
                    p.cancel()
                }
            }

            func attach(_ cont: CheckedContinuation<StreamingImportLoadOutcome, Never>) {
                lock.lock()
                if finished, let outcome = pendingOutcome {
                    pendingOutcome = nil
                    lock.unlock()
                    cont.resume(returning: outcome)
                } else {
                    continuation = cont
                    lock.unlock()
                }
            }

            func finish(with outcome: StreamingImportLoadOutcome) {
                lock.lock()
                guard !finished else {
                    lock.unlock()
                    return
                }
                finished = true
                let cont = continuation
                continuation = nil
                if cont == nil {
                    pendingOutcome = outcome
                }
                lock.unlock()
                cont?.resume(returning: outcome)
            }

            func cancelProgress() {
                lock.lock()
                let p = progress
                lock.unlock()
                p?.cancel()
            }
        }

        let box = StateBox()
        let safeStall = max(0.05, stallTimeoutSeconds)
        let safeCeiling = max(safeStall, maxTotalTimeoutSeconds)
        let nowFn: @Sendable () -> TimeInterval = clock ?? { CFAbsoluteTimeGetCurrent() }

        return await withTaskCancellationHandler {
            let progress = startOperation { outcome in
                box.finish(with: outcome)
            }
            box.setProgress(progress)

            let watchdog = Task.detached(priority: .utility) {
                let startTime = nowFn()
                var lastAdvanceTime = startTime
                var lastFraction = progress.fractionCompleted
                var lastCompleted = progress.completedUnitCount

                while !Task.isCancelled && !box.isFinished {
                    try? await Task.sleep(nanoseconds: pollIntervalNanoseconds)
                    if Task.isCancelled || box.isFinished { break }

                    let now = nowFn()
                    let curFraction = progress.fractionCompleted
                    let curCompleted = progress.completedUnitCount
                    if curFraction > lastFraction + 1e-6 || curCompleted > lastCompleted {
                        lastFraction = curFraction
                        lastCompleted = curCompleted
                        lastAdvanceTime = now
                    } else if (now - lastAdvanceTime) >= safeStall || (now - startTime) >= safeCeiling {
                        progress.cancel()
                        box.finish(with: .stalledTimeout)
                        break
                    }
                }
            }

            defer { watchdog.cancel() }

            return await withCheckedContinuation { cont in
                box.attach(cont)
            }
        } onCancel: {
            box.cancelProgress()
            box.finish(with: .failed)
        }
    }
}

/// Asynchronous photo item source passed to `SurfaceStore.startStreamingImport`.
/// Decouples PhotosPickerItem (UIKit) from testable core streaming logic while preserving original array index.
public struct StreamingImportItemSource: Sendable {
    public let originalIndex: Int
    public let fileExtension: String
    public let loadItem: @Sendable () async -> StreamingImportLoadOutcome
    public let loadFastLocalPreview: (@Sendable () async -> CGImage?)?

    public init(
        originalIndex: Int,
        fileExtension: String = "jpg",
        loadData: @escaping @Sendable () async -> Data?,
        loadFastLocalPreview: (@Sendable () async -> CGImage?)? = nil
    ) {
        self.originalIndex = originalIndex
        self.fileExtension = fileExtension
        self.loadItem = {
            if let data = await loadData(), !data.isEmpty {
                return .data(data)
            }
            return .failed
        }
        self.loadFastLocalPreview = loadFastLocalPreview
    }

    public init(
        originalIndex: Int,
        fileExtension: String = "jpg",
        loadItem: @escaping @Sendable () async -> StreamingImportLoadOutcome,
        loadFastLocalPreview: (@Sendable () async -> CGImage?)? = nil
    ) {
        self.originalIndex = originalIndex
        self.fileExtension = fileExtension
        self.loadItem = loadItem
        self.loadFastLocalPreview = loadFastLocalPreview
    }
}

/// Non-MainActor single serial registration writer guarding LocalAssetStore writes, dedup & batch rollbacks.
actor StreamingRegistrationWriter {
    let assetStore: LocalAssetStore

    init(assetStore: LocalAssetStore) {
        self.assetStore = assetStore
    }

    func register(
        data: Data,
        tripId: String,
        previewMaxPixelSize: Int,
        onPreviewReady: (@Sendable (CGImage) -> Void)?
    ) throws -> StreamingRegistrationResult {
        try assetStore.registerStreamingImageData(
            data,
            tripId: tripId,
            deduplicateByContentHash: true,
            commitRegistryImmediately: false,
            previewMaxPixelSize: previewMaxPixelSize,
            onPreviewReady: onPreviewReady
        )
    }

    func registerFile(
        at url: URL,
        tripId: String,
        previewMaxPixelSize: Int,
        onPreviewReady: (@Sendable (CGImage) -> Void)?
    ) throws -> StreamingRegistrationResult {
        try assetStore.registerStreamingImageFile(
            at: url,
            tripId: tripId,
            deduplicateByContentHash: true,
            commitRegistryImmediately: false,
            previewMaxPixelSize: previewMaxPixelSize,
            onPreviewReady: onPreviewReady
        )
    }

    func commitRegistry() throws {
        try assetStore.commitRegistry()
    }

    func removeRegisteredAssets(_ tokens: [String], commitRegistry: Bool) {
        assetStore.removeRegisteredAssets(for: tokens, commitRegistry: commitRegistry)
    }

    func prewarmDisplayImage(for token: String) {
        _ = assetStore.loadDownsampledCGImage(for: token, tier: .display, cacheResult: true)
    }

    func loadPreviewImage(for token: String, maxPixelSize: Int) -> CGImage? {
        guard let url = assetStore.fileURL(for: token) else { return nil }
        return LocalAssetStore.downsampleImage(at: url, maxPixelSize: maxPixelSize)
    }
}


@MainActor
extension SurfaceStore {
    // MARK: - Streaming Photo Import Pipeline (Up to 100 Photos, SHA-256 Dedup, Atomic Batch Registry, Cancellable)

    public func setBusyState(_ busy: Bool, message: String? = nil) {
        isBusy = busy
        busyMessage = busy ? message : nil
    }

    /// Cancels any ongoing photo import; late results from previous epochs are silently discarded
    /// and any newly created unreferenced assets from that batch are rolled back in one atomic commit.
    public func cancelOngoingImport() {
        importEpoch &+= 1
        activeImportTask?.cancel()
        activeImportTask = nil
        streamingImportPreview = nil
        latestImportedPreviewSeed = nil
        isBusy = false
        busyMessage = nil
        statusBanner = fzL("import.cancelled")
    }

    /// Loads an evicted preview slot on demand from its registered working copy (for large batches > 9 items).
    public func loadOnDemandPreviewImage(forSlotIndex index: Int) async -> CGImage? {
        guard let preview = streamingImportPreview,
              index >= 0, index < preview.slots.count
        else {
            return nil
        }
        if let cached = preview.slots[index].previewImage {
            return cached
        }
        guard let token = preview.slots[index].registeredToken else { return nil }
        let expectedEpoch = preview.epoch
        let img = await registrationWriter.loadPreviewImage(for: token, maxPixelSize: 384)
        if let img, streamingImportPreview?.epoch == expectedEpoch {
            applyPreviewImage(img, at: index, epoch: expectedEpoch, isFastLocalThumbnail: false, focusIndex: index)
        }
        return img
    }

    public func importPhotoDataBatch(
        _ items: [(data: Data, fileExtension: String)],
        createNewProject: Bool = false,
        externalFailedCount: Int = 0
    ) async {
        await importStreamingPhotoBatch(
            items: items,
            createNewProject: createNewProject,
            externalFailedCount: externalFailedCount
        )
    }

    /// Streams up to 100 photos through the off-main-actor serial registration writer with SHA-256 deduplication,
    /// immediate 384px first-frame previews, and a single atomic asset-registry commit.
    public func importStreamingPhotoBatch(
        items: [(data: Data, fileExtension: String)],
        createNewProject: Bool = false,
        externalFailedCount: Int = 0
    ) async {
        guard !items.isEmpty else { return }
        let sources = items.prefix(Self.maxBatchImportCount).enumerated().map { idx, item in
            let dataCopy = item.data
            return StreamingImportItemSource(
                originalIndex: idx,
                fileExtension: item.fileExtension,
                loadData: { dataCopy }
            )
        }
        let task = startStreamingImport(
            sources: sources,
            createNewProject: createNewProject,
            externalFailedCount: externalFailedCount
        )
        await task.value
    }

    /// Starts a bounded-concurrency (max 2 in-flight) streaming photo import with immediate interactive preview,
    /// epoch binding before the first read, off-main-actor serial asset registration, and atomic rollback on cancel.
    @discardableResult
    public func startStreamingImport(
        sources: [StreamingImportItemSource],
        createNewProject: Bool = false,
        externalFailedCount: Int = 0,
        onPreviewEmitted: (@Sendable (_ index: Int, _ image: CGImage) -> Void)? = nil
    ) -> Task<Void, Never> {
        let cappedSources = Array(sources.prefix(Self.maxBatchImportCount))
        guard !cappedSources.isEmpty else {
            return Task {}
        }

        // Advance epoch and bind activeImportTask BEFORE reading the very first photo!
        importEpoch &+= 1
        let myEpoch = importEpoch
        let previousImportTask = lastImportTask ?? activeImportTask
        activeImportTask?.cancel()
        previousImportTask?.cancel()

        let shouldStartFreshProject = createNewProject
            || isViewingEmptyLanding
            || isReadOnlyDemoSession
            || snapshot.isBuiltInDemo
            || corruptedArchiveError != nil
            || snapshot.frames.isEmpty

        let targetTripId: String
        if shouldStartFreshProject {
            if projectSummaries.isEmpty && !createNewProject {
                targetTripId = "local_roll_01"
            } else {
                let ts = Int(Date().timeIntervalSince1970)
                let suffix = String(UUID().uuidString.prefix(4)).lowercased()
                targetTripId = "roll_\(ts)_\(suffix)"
            }
        } else {
            targetTripId = snapshot.tripId
        }

        let initialSlots = cappedSources.map { StreamingPreviewSlot(index: $0.originalIndex) }
        streamingImportPreview = StreamingImportPreviewState(
            epoch: myEpoch,
            totalCount: cappedSources.count,
            targetTripId: targetTripId,
            isCreatingNewProject: shouldStartFreshProject,
            slots: initialSlots,
            phase: .loading
        )
        isBusy = true
        busyMessage = fzL("import.progress.loading", 0, cappedSources.count)

        let writer = self.registrationWriter
        let analyzerRef = self.analyzer

        let task = Task { [weak self] in
            // Strictly serialize against any previous import task AND its rollback cleanup
            // before starting a single registration, preventing dedup-then-delete races on re-selected photos.
            if let previousImportTask {
                await previousImportTask.value
            }
            if let self, let priorCleanup = self.pendingImportCleanupTask {
                await priorCleanup.value
            }

            guard let self else { return }
            defer {
                self.activeImportReferencedTokensByEpoch.removeValue(forKey: myEpoch)
                if self.lastImportTaskEpoch == myEpoch {
                    self.lastImportTask = nil
                }
            }

            guard !Task.isCancelled, self.importEpoch == myEpoch else {
                self.finishImportSessionIfCurrent(epoch: myEpoch)
                return
            }

            if !shouldStartFreshProject && self.snapshot.tripId != targetTripId {
                self.finishImportSessionIfCurrent(epoch: myEpoch)
                return
            }

            let existingNonBuiltIn = shouldStartFreshProject ? [] : self.snapshot.frames
            let existingTokenSet = Set(existingNonBuiltIn.map(\.assetToken))

            struct SlotOutcome: Sendable {
                let originalIndex: Int
                let result: StreamingRegistrationResult?
                let failed: Bool
                let cloudUnavailable: Bool
                let stalledTimeout: Bool

                init(
                    originalIndex: Int,
                    result: StreamingRegistrationResult?,
                    failed: Bool,
                    cloudUnavailable: Bool,
                    stalledTimeout: Bool = false
                ) {
                    self.originalIndex = originalIndex
                    self.result = result
                    self.failed = failed
                    self.cloudUnavailable = cloudUnavailable
                    self.stalledTimeout = stalledTimeout
                }
            }

            var outcomesByIndex: [Int: SlotOutcome] = [:]
            var newlyCreatedTokens: [String] = []
            var newlyCreatedSet = Set<String>()
            var loadedSoFar = 0
            var failedCount = externalFailedCount
            var cloudUnavailableCount = 0
            var stalledTimeoutCount = 0

            // Sliding window of AT MOST 2 in-flight items (file/data transfer + serial background registration).
            // Temporary files and Data buffers are released immediately as each item finishes registering.
            await withTaskGroup(of: SlotOutcome.self) { group in
                var nextSourcePos = 0

                func enqueueNext() {
                    guard nextSourcePos < cappedSources.count, !Task.isCancelled else { return }
                    let source = cappedSources[nextSourcePos]
                    nextSourcePos += 1
                    group.addTask {
                        if Task.isCancelled {
                            return SlotOutcome(originalIndex: source.originalIndex, result: nil, failed: false, cloudUnavailable: false)
                        }

                        // Optional zero-prompt fast local 384px thumbnail race (only when existing permission + itemIdentifier)
                        var fastPreviewTask: Task<Void, Never>?
                        if let fastLoader = source.loadFastLocalPreview {
                            let deliverFastPreview: @Sendable (CGImage) -> Void = { [weak self] cg in
                                Task { @MainActor [weak self] in
                                    self?.applyPreviewImage(
                                        cg,
                                        at: source.originalIndex,
                                        epoch: myEpoch,
                                        isFastLocalThumbnail: true
                                    )
                                }
                            }
                            fastPreviewTask = Task {
                                guard let cg = await fastLoader(), !Task.isCancelled else { return }
                                deliverFastPreview(cg)
                            }
                        }

                        let loadOutcome = await source.loadItem()
                        if Task.isCancelled {
                            if case .file(let tempURL, let shouldRemove) = loadOutcome, shouldRemove {
                                try? FileManager.default.removeItem(at: tempURL)
                            }
                            fastPreviewTask?.cancel()
                            return SlotOutcome(originalIndex: source.originalIndex, result: nil, failed: false, cloudUnavailable: false)
                        }

                        let previewCallback: @Sendable (CGImage) -> Void = { [weak self] previewCG in
                            onPreviewEmitted?(source.originalIndex, previewCG)
                            Task { @MainActor [weak self] in
                                self?.applyPreviewImage(
                                    previewCG,
                                    at: source.originalIndex,
                                    epoch: myEpoch,
                                    isFastLocalThumbnail: false
                                )
                            }
                        }

                        switch loadOutcome {
                        case .data(let data):
                            guard !data.isEmpty else {
                                fastPreviewTask?.cancel()
                                return SlotOutcome(originalIndex: source.originalIndex, result: nil, failed: true, cloudUnavailable: false)
                            }
                            do {
                                let reg = try await writer.register(
                                    data: data,
                                    tripId: targetTripId,
                                    previewMaxPixelSize: 384,
                                    onPreviewReady: previewCallback
                                )
                                fastPreviewTask?.cancel()
                                return SlotOutcome(originalIndex: source.originalIndex, result: reg, failed: false, cloudUnavailable: false)
                            } catch {
                                fastPreviewTask?.cancel()
                                return SlotOutcome(originalIndex: source.originalIndex, result: nil, failed: true, cloudUnavailable: false)
                            }

                        case .file(let fileURL, let removeAfterUse):
                            defer {
                                if removeAfterUse {
                                    try? FileManager.default.removeItem(at: fileURL)
                                }
                            }
                            do {
                                let reg = try await writer.registerFile(
                                    at: fileURL,
                                    tripId: targetTripId,
                                    previewMaxPixelSize: 384,
                                    onPreviewReady: previewCallback
                                )
                                fastPreviewTask?.cancel()
                                return SlotOutcome(originalIndex: source.originalIndex, result: reg, failed: false, cloudUnavailable: false)
                            } catch {
                                fastPreviewTask?.cancel()
                                return SlotOutcome(originalIndex: source.originalIndex, result: nil, failed: true, cloudUnavailable: false)
                            }

                        case .cloudUnavailable:
                            fastPreviewTask?.cancel()
                            return SlotOutcome(originalIndex: source.originalIndex, result: nil, failed: true, cloudUnavailable: true, stalledTimeout: false)

                        case .stalledTimeout, .timedOut:
                            fastPreviewTask?.cancel()
                            return SlotOutcome(originalIndex: source.originalIndex, result: nil, failed: true, cloudUnavailable: false, stalledTimeout: true)

                        case .failed:
                            fastPreviewTask?.cancel()
                            return SlotOutcome(originalIndex: source.originalIndex, result: nil, failed: true, cloudUnavailable: false, stalledTimeout: false)
                        }
                    }
                }

                let initialWindow = min(Self.maxConcurrentImportItems, cappedSources.count)
                for _ in 0..<initialWindow {
                    enqueueNext()
                }

                while let outcome = await group.next() {
                    // Always track newly created tokens even if cancellation arrived mid-item so nothing leaks on disk!
                    if let reg = outcome.result,
                       !reg.deduplicated,
                       !existingTokenSet.contains(reg.token),
                       newlyCreatedSet.insert(reg.token).inserted
                    {
                        newlyCreatedTokens.append(reg.token)
                    }

                    if Task.isCancelled || self.importEpoch != myEpoch {
                        group.cancelAll()
                        continue
                    }

                    outcomesByIndex[outcome.originalIndex] = outcome
                    if outcome.failed {
                        failedCount += 1
                        if outcome.cloudUnavailable {
                            cloudUnavailableCount += 1
                        } else if outcome.stalledTimeout {
                            stalledTimeoutCount += 1
                        }
                    } else if let reg = outcome.result {
                        loadedSoFar += 1
                        self.activeImportReferencedTokensByEpoch[myEpoch, default: []].insert(reg.token)
                        self.bumpArchiveMutationGeneration()
                        self.bumpAssetReferenceMutationGeneration()
                    }

                    self.recordSlotRegistrationProgress(
                        slotIndex: outcome.originalIndex,
                        result: outcome.result,
                        failed: outcome.failed,
                        loadedCount: loadedSoFar,
                        failedCount: failedCount,
                        epoch: myEpoch
                    )

                    enqueueNext()
                }
            }

            guard !Task.isCancelled, self.importEpoch == myEpoch else {
                await self.rollbackUnreferencedAssets(newlyCreatedTokens, epoch: myEpoch)
                self.finishImportSessionIfCurrent(epoch: myEpoch)
                return
            }

            // Reconstruct token list strictly in ORIGINAL picker array order; duplicates keep earliest position.
            var newTokens: [String] = []
            var seenBatchTokens = Set<String>()
            var deduplicatedCount = 0

            for source in cappedSources {
                guard let outcome = outcomesByIndex[source.originalIndex],
                      let reg = outcome.result
                else {
                    continue
                }
                if existingTokenSet.contains(reg.token) || !seenBatchTokens.insert(reg.token).inserted {
                    deduplicatedCount += 1
                } else {
                    newTokens.append(reg.token)
                }
            }

            if !newTokens.isEmpty {
                do {
                    try await writer.commitRegistry()
                } catch {
                    await self.rollbackUnreferencedAssets(newlyCreatedTokens, epoch: myEpoch)
                    if self.importEpoch == myEpoch {
                        self.statusBanner = fzL("import.save_record_failed")
                    }
                    self.finishImportSessionIfCurrent(epoch: myEpoch)
                    return
                }
            }

            guard !Task.isCancelled, self.importEpoch == myEpoch else {
                await self.rollbackUnreferencedAssets(newlyCreatedTokens, epoch: myEpoch)
                self.finishImportSessionIfCurrent(epoch: myEpoch)
                return
            }

            guard !newTokens.isEmpty else {
                if self.importEpoch == myEpoch {
                    if deduplicatedCount > 0 && failedCount == 0 {
                        self.statusBanner = fzL("import.all_duplicates", deduplicatedCount)
                    } else if cloudUnavailableCount > 0 && stalledTimeoutCount > 0 {
                        self.statusBanner = fzL("import.cloud_and_timeout", cloudUnavailableCount, stalledTimeoutCount)
                    } else if cloudUnavailableCount > 0 {
                        self.statusBanner = fzL("import.cloud_only", cloudUnavailableCount)
                    } else if stalledTimeoutCount > 0 {
                        self.statusBanner = fzL("import.timeout_only", stalledTimeoutCount)
                    } else {
                        self.statusBanner = fzL("import.all_failed", cappedSources.count + externalFailedCount)
                    }
                }
                self.finishImportSessionIfCurrent(epoch: myEpoch)
                return
            }

            self.transitionPreviewToAnalyzing(analyzableTotal: newTokens.count, deduplicatedCount: deduplicatedCount, epoch: myEpoch)

            let startingStop = existingNonBuiltIn.count + 1
            let analysis = await analyzerRef.analyzeBatch(
                assetTokens: newTokens,
                startingStopIndex: existingNonBuiltIn.isEmpty ? 1 : startingStop,
                existingFrames: existingNonBuiltIn,
                onProgress: { [weak self] completed, total, _ in
                    Task { @MainActor [weak self] in
                        self?.updateAnalysisProgress(completed: completed, total: total, epoch: myEpoch)
                    }
                }
            )

            guard !Task.isCancelled, self.importEpoch == myEpoch else {
                await self.rollbackUnreferencedAssets(newlyCreatedTokens, epoch: myEpoch)
                self.finishImportSessionIfCurrent(epoch: myEpoch)
                return
            }

            // Target-project consistency check for append mode (never commit into a switched/deleted project)
            if !shouldStartFreshProject && self.snapshot.tripId != targetTripId {
                await self.rollbackUnreferencedAssets(newlyCreatedTokens, epoch: myEpoch)
                self.finishImportSessionIfCurrent(epoch: myEpoch)
                return
            }

            // Batch-remove only newly created tokens that unexpectedly failed downstream decoding
            let decodedTokens = Set(analysis.frames.map(\.assetToken))
            let failedDownstreamTokens = newTokens.filter { !decodedTokens.contains($0) }
            failedCount += failedDownstreamTokens.count
            let failedNewTokensToDelete = failedDownstreamTokens.filter { newlyCreatedSet.contains($0) }
            if !failedNewTokensToDelete.isEmpty {
                await self.rollbackUnreferencedAssets(failedNewTokensToDelete, epoch: myEpoch)
            }

            // Critical invariant: if ALL imports fail to decode, keep the original work 100% intact
            guard !analysis.frames.isEmpty else {
                let remainingNew = newlyCreatedTokens.filter { !failedNewTokensToDelete.contains($0) }
                await self.rollbackUnreferencedAssets(remainingNew, epoch: myEpoch)
                if self.importEpoch == myEpoch {
                    self.statusBanner = fzL("import.all_failed", cappedSources.count + externalFailedCount)
                }
                self.finishImportSessionIfCurrent(epoch: myEpoch)
                return
            }

            // Pre-warm the cover/first eligible frame's display image before dismissing preview to avoid blank flash
            if let prewarmToken = analysis.frames.first(where: { !$0.isCulled })?.assetToken ?? analysis.frames.first?.assetToken {
                await writer.prewarmDisplayImage(for: prewarmToken)
            }

            guard !Task.isCancelled, self.importEpoch == myEpoch else {
                await self.rollbackUnreferencedAssets(newlyCreatedTokens, epoch: myEpoch)
                self.finishImportSessionIfCurrent(epoch: myEpoch)
                return
            }

            if !shouldStartFreshProject && self.snapshot.tripId != targetTripId {
                await self.rollbackUnreferencedAssets(newlyCreatedTokens, epoch: myEpoch)
                self.finishImportSessionIfCurrent(epoch: myEpoch)
                return
            }

            if !shouldStartFreshProject {
                self.pushUndoSnapshot(kind: .importBatch, label: fzL("undo.add_photos"))
            } else {
                self.undoStack.removeAll()
            }
            self.gradeUndoStack.removeAll()
            self.invalidateRemoteSession()
            self.corruptedArchiveError = nil
            self.corruptedArchiveURL = nil

            var importedSceneDetection: RealPhotoSceneDetection? = nil
            if shouldStartFreshProject {
                let eligibleImported = analysis.frames.filter { !$0.isCulled }
                let initialPalette = OnDevicePhotoAnalyzer.aggregateDominantPalette(from: eligibleImported)
                let eligibleCount = eligibleImported.count
                let sceneDetection = RealPhotoArtboardEngine.detectScene(
                    frames: eligibleImported,
                    localMetadata: analysis.localMetadataByToken
                )
                importedSceneDetection = sceneDetection
                let initialPublishMode: PublishMode = eligibleCount >= RealPhotoArtboardEngine.offlineDeckMinPhotoCount
                    ? .xiaohongshuCarousel
                    : .artboardPoster
                // Preserve cohesive series identity across consecutive issues: never force-rotate style packs!
                // Each issue uses the collection's own dominant pigment (`initialPalette`) as its period accent color.
                let initialStylePack = FolioStylePack.inferred(from: sceneDetection.recommendedLayout)
                let initialLayoutKind = initialStylePack.primaryLayout
                let nextIssueNumber: Int?
                do {
                    nextIssueNumber = try self.allocateNextIssueNumber()
                } catch {
                    nextIssueNumber = nil
                    self.statusBanner = error.localizedDescription
                }
                let initialCarouselOrder: [String] = {
                    guard eligibleImported.count > RealPhotoArtboardEngine.offlineDeckMaxPhotoCount else {
                        return []
                    }
                    return RealPhotoArtboardEngine.selectInitialSegmentedCarouselOrder(
                        eligibleFrames: eligibleImported,
                        localMetadata: analysis.localMetadataByToken
                    )
                }()
                let newSnap = FolioSnapshot(
                    tripId: targetTripId,
                    threadId: "thread_\(targetTripId)",
                    surfaceId: "surf_\(targetTripId)",
                    title: fzL("store.default.issue_title"),
                    narrativeAnchor: nil,
                    narrativeStyle: .editorialClassic,
                    publishMode: initialPublishMode,
                    frames: analysis.frames,
                    palette: initialPalette,
                    themePreference: self.snapshot.themePreference,
                    serverBaseURL: self.snapshot.serverBaseURL,
                    userLockedCoverToken: nil,
                    frameLocalMetadata: analysis.localMetadataByToken,
                    projectRevision: 1,
                    activeCarouselOrder: initialCarouselOrder,
                    artboardDraft: RealPhotoArtboardDraft(
                        layoutKind: initialLayoutKind,
                        useAsCarouselCover: eligibleCount >= RealPhotoArtboardEngine.offlineDeckMinPhotoCount,
                        toneVariantIndex: initialStylePack.defaultToneVariant,
                        stylePack: initialStylePack,
                        colophonAuthor: Self.savedDefaultColophonAuthor()
                    ),
                    issueNumber: nextIssueNumber
                )
                self.snapshot = newSnap
                self.isViewingEmptyLanding = false
                self.isViewingGalleryWall = false
                self.isReadOnlyDemoSession = false
            } else {
                // Preserve all existing user decisions: locked cover, manual grades, culled frames, Moments & Carousel orders.
                let priorMomentsOrder = self.snapshot.activeMomentsOrder.isEmpty
                    ? self.snapshot.plannedMomentsCells().map(\.frame.assetToken)
                    : self.snapshot.activeMomentsOrder
                let priorCarouselOrder = self.snapshot.activeCarouselOrder

                self.snapshot.frames.append(contentsOf: analysis.frames)
                for (token, meta) in analysis.localMetadataByToken {
                    self.snapshot.frameLocalMetadata[token] = meta
                }
                self.snapshot.activeMomentsOrder = priorMomentsOrder
                self.snapshot.activeCarouselOrder = priorCarouselOrder
                self.snapshot.projectRevision &+= 1
            }
            self.invalidateTransientExportState()

            self.snapshot.palette = OnDevicePhotoAnalyzer.aggregateDominantPalette(from: self.snapshot.eligibleFrames)
            self.rebuildEditorialSurfaceFromFrames(narrativeStyle: self.snapshot.narrativeStyle)
            self.persistToDisk()

            let decodedCount = analysis.frames.count
            let folded = analysis.duplicateCount + analysis.blurryCount + analysis.utilityCount
            let otherFailedCount = max(0, failedCount - cloudUnavailableCount - stalledTimeoutCount)
            var parts: [String] = [fzL("import.done.loaded", decodedCount)]
            if folded > 0 { parts.append(fzL("import.done.folded", folded)) }
            if deduplicatedCount > 0 { parts.append(fzL("import.done.dup", deduplicatedCount)) }
            if cloudUnavailableCount > 0 {
                parts.append(fzL("import.done.cloud", cloudUnavailableCount))
            }
            if stalledTimeoutCount > 0 {
                parts.append(fzL("import.done.timeout", stalledTimeoutCount))
            }
            if otherFailedCount > 0 { parts.append(fzL("import.done.failed", otherFailedCount)) }
            if let sceneBadge = importedSceneDetection?.badgeText, cloudUnavailableCount == 0, stalledTimeoutCount == 0 {
                parts.append(sceneBadge)
            } else if folded == 0 && deduplicatedCount == 0 && failedCount == 0 {
                parts.append(fzL("import.done.ready"))
            }
            self.statusBanner = parts.joined(separator: " · ")

            self.finishImportSessionIfCurrent(epoch: myEpoch)
        }

        activeImportTask = task
        lastImportTask = task
        lastImportTaskEpoch = myEpoch
        return task
    }

    /// Collects every asset token still referenced by the current snapshot, persisted project snapshots,
    /// or any other active import epoch so rollback cleanup can never delete live working copies.
    func collectProtectedAssetTokens(excludingEpoch excludedEpoch: UInt64) -> Set<String> {
        var protected = Set(snapshot.frames.map(\.assetToken))

        if let preview = streamingImportPreview, preview.epoch != excludedEpoch {
            for slot in preview.slots {
                if let token = slot.registeredToken {
                    protected.insert(token)
                }
            }
        }

        for (epoch, tokens) in activeImportReferencedTokensByEpoch where epoch != excludedEpoch {
            protected.formUnion(tokens)
        }

        for summary in projectSummaries where summary.projectId != snapshot.tripId {
            if let snapURL = snapshotFileURL(forProjectId: summary.projectId),
               let persisted = Self.loadFromDisk(url: snapURL)
            {
                protected.formUnion(persisted.frames.map(\.assetToken))
            }
        }

        return protected
    }

    /// Filters out any token still referenced by active imports or project snapshots, then removes
    /// only genuine orphan working copies in one atomic registry commit while awaiting completion.
    func rollbackUnreferencedAssets(_ tokens: [String], epoch: UInt64) async {
        guard !tokens.isEmpty else { return }
        let protected = collectProtectedAssetTokens(excludingEpoch: epoch)
        let safeTokensToDelete = tokens.filter { token in
            !protected.contains(token) && !token.hasPrefix("asset://\(LocalAssetStore.builtInTripId)/")
        }
        guard !safeTokensToDelete.isEmpty else { return }

        let priorCleanup = pendingImportCleanupTask
        let writer = registrationWriter
        let cleanupTask = Task {
            if let priorCleanup {
                await priorCleanup.value
            }
            await writer.removeRegisteredAssets(safeTokensToDelete, commitRegistry: true)
        }
        pendingImportCleanupTask = cleanupTask
        await cleanupTask.value
    }

    /// Waits for any in-flight cancelled import and its rollback cleanup (helpful in deterministic tests).
    public func waitForPendingImportCleanup() async {
        if let task = lastImportTask {
            await task.value
        }
        if let cleanup = pendingImportCleanupTask {
            await cleanup.value
        }
    }

    func applyPreviewImage(
        _ image: CGImage,
        at originalIndex: Int,
        epoch: UInt64,
        isFastLocalThumbnail: Bool,
        focusIndex: Int? = nil
    ) {
        guard epoch == importEpoch, var preview = streamingImportPreview, preview.epoch == epoch else { return }
        guard let pos = preview.slots.firstIndex(where: { $0.index == originalIndex }) else { return }

        // A late fast local thumbnail MUST NEVER overwrite a real 2048->384 working preview
        if isFastLocalThumbnail && preview.slots[pos].previewImage != nil && !preview.slots[pos].isFromFastLocalThumbnail {
            return
        }

        preview.slots[pos].previewImage = image
        preview.slots[pos].isFromFastLocalThumbnail = isFastLocalThumbnail
        if preview.firstArrivedIndex == nil {
            preview.firstArrivedIndex = originalIndex
        }

        // Enforce memory ceiling of maxRetainedPreviewImages (9) by evicting furthest already-registered slots
        let retainedPositions = preview.slots.indices.filter { preview.slots[$0].previewImage != nil }
        if retainedPositions.count > Self.maxRetainedPreviewImages {
            let anchor = focusIndex ?? pos
            let evictable = retainedPositions
                .filter { $0 != pos && preview.slots[$0].registeredToken != nil }
                .sorted { abs($0 - anchor) > abs($1 - anchor) }
            let excess = retainedPositions.count - Self.maxRetainedPreviewImages
            for idx in evictable.prefix(excess) {
                preview.slots[idx].previewImage = nil
            }
        }

        streamingImportPreview = preview
    }

    func recordSlotRegistrationProgress(
        slotIndex: Int,
        result: StreamingRegistrationResult?,
        failed: Bool,
        loadedCount: Int,
        failedCount: Int,
        epoch: UInt64
    ) {
        guard epoch == importEpoch, var preview = streamingImportPreview, preview.epoch == epoch else { return }
        if let pos = preview.slots.firstIndex(where: { $0.index == slotIndex }) {
            preview.slots[pos].registeredToken = result?.token
            preview.slots[pos].deduplicated = result?.deduplicated ?? false
            preview.slots[pos].failed = failed
        }
        preview.loadedCount = loadedCount
        preview.failedCount = failedCount
        streamingImportPreview = preview
        busyMessage = preview.progressCounterText
    }

    func transitionPreviewToAnalyzing(analyzableTotal: Int, deduplicatedCount: Int, epoch: UInt64) {
        guard epoch == importEpoch, var preview = streamingImportPreview, preview.epoch == epoch else { return }
        preview.phase = .analyzing
        preview.analyzableTotal = analyzableTotal
        preview.deduplicatedCount = deduplicatedCount
        streamingImportPreview = preview
        busyMessage = preview.progressCounterText
    }

    func updateAnalysisProgress(completed: Int, total: Int, epoch: UInt64) {
        guard epoch == importEpoch, var preview = streamingImportPreview, preview.epoch == epoch else { return }
        preview.analyzedCount = completed
        preview.analyzableTotal = total
        if completed >= total {
            preview.phase = .finalizing
        }
        streamingImportPreview = preview
        busyMessage = preview.progressCounterText
    }

    func finishImportSessionIfCurrent(epoch: UInt64) {
        guard epoch == importEpoch else { return }
        // Carry the arrived 384px first-frame seed across the handoff so the stage transitions seamlessly with zero blank flash.
        if let seed = streamingImportPreview?.firstAvailablePreviewImage {
            latestImportedPreviewSeed = seed
        }
        activeImportTask = nil
        streamingImportPreview = nil
        isBusy = false
        busyMessage = nil
    }

    /// Clears the transient imported first-frame seed once the stage finishes its HD cross-dissolve.
    public func clearImportedPreviewSeed() {
        latestImportedPreviewSeed = nil
    }

}
