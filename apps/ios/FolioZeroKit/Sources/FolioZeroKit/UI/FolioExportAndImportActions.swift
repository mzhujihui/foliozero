import SwiftUI

#if canImport(UIKit)
import CoreTransferable
import Photos
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// File-backed `Transferable` wrapper for `PhotosPickerItem` so 48MP HEIC/ProRAW originals copy to a short-lived
/// temp file and stream straight into `CGImageSourceCreateWithURL` without ever loading raw multi-MB bytes into heap.
private struct ImportedPickerPhotoFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("FolioZeroImportStaging", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let ext = received.file.pathExtension.isEmpty ? "img" : received.file.pathExtension
            let dest = tempDir.appendingPathComponent("\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}

private enum PickerLoadError: Error {
    case timedOut
}

extension FolioZeroRootView {
    // MARK: - Actions: Direct Save Pipeline (Task-Bound, Paper-DNA-Decoupled, Zero Cross-Contamination)

    func openPhotoPicker(
        createNewProject: Bool,
        maxSelectionCount: Int = SurfaceStore.maxBatchImportCount,
        preferredRecipe: FolioSampleStyleRecipe? = nil
    ) {
        guard !isImportInProgress else { return }
        pendingImportCreatesNewProject = createNewProject
        pendingShowcaseRecipeSession.armForPicker(
            createNewProject: createNewProject,
            preferredRecipe: preferredRecipe
        )
        activePhotoPickerMaxSelectionCount = min(SurfaceStore.maxBatchImportCount, max(1, maxSelectionCount))
        showPhotoPicker = true
    }

    /// Captures the official sample's live edition + film recipe and opens zero-permission PhotosPicker (1–18 photos).
    func triggerSampleCloneWithMyPhotos() {
        guard !isImportInProgress, store.isReadOnlyDemoSession || store.snapshot.isBuiltInDemo else { return }
        FolioHapticsEngine.shared.triggerEditionSwitch()
        let captured = FolioSampleStyleRecipe.capture(from: store.snapshot)
        lastOpenedGalleryProjectId = nil
        galleryOrderSnapshotBeforeOpen = nil
        openPhotoPicker(
            createNewProject: true,
            maxSelectionCount: FolioSampleStyleRecipe.maxRecommendedPickerCount,
            preferredRecipe: captured
        )
    }

    func openInlineZeroPermissionPicker(
        createNewProject: Bool,
        preferredRecipe: FolioSampleStyleRecipe? = nil
    ) {
        guard !isImportInProgress else { return }
        pendingImportCreatesNewProject = createNewProject
        pendingShowcaseRecipeSession.armForPicker(
            createNewProject: createNewProject,
            preferredRecipe: preferredRecipe
        )
        showInlinePickerSheet = true
    }

    /// Starts export progress tracking with a 200ms fast-save suppression window so <=200ms saves never flash a loading bar.
    func beginExportProgress(message: String, initialProgress: Double? = nil) {
        exportRailDelayTask?.cancel()
        isSavingExport = true
        exportProgressMessage = message
        exportProgressFraction = initialProgress
        isExportProgressRailVisible = false
        exportRailDelayTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: FolioExportPanelPresentation.fastSaveSuppressionDelayNanoseconds)
            guard !Task.isCancelled, self.isSavingExport else { return }
            withAnimation(self.reduceMotion ? .none : .easeOut(duration: 0.18)) {
                self.isExportProgressRailVisible = true
            }
        }
    }

    func resetExportProgressRailState() {
        exportRailDelayTask?.cancel()
        exportRailDelayTask = nil
        isExportProgressRailVisible = false
        exportProgressFraction = nil
    }

    /// Cancels any active export (reveal video, print PDF, direct share, save to Photos, or gallery quick-share)
    /// and cleanly resets the loading overlay so users can never be trapped on an unresponsive export.
    func cancelOngoingExport(showToast: Bool = false) {
        let hadActive = isSavingExport || activeExportTask != nil || store.activeExportTaskID != nil || store.activeGalleryQuickShareRequest != nil
        activeExportTask?.cancel()
        activeExportTask = nil
        isSavingExport = false
        resetExportProgressRailState()
        shouldAutoShareAfterSave = false
        store.invalidateTransientExportState()
        store.cancelGalleryQuickShare()
        if showToast && hadActive {
            presentToast(fzL("action.export.cancelled"))
        }
    }

    /// Resets export loading UI state ONLY if the given `taskID` is still the active export task
    /// (or if no newer export task / gallery quick-share owns the export pipeline, preventing stuck busy rails after gallery return).
    func finishExportUIStateIfActive(taskID: UUID) {
        store.markExportBusyFinished(forTaskID: taskID)
        if store.activeExportTaskID == taskID
            || (store.activeExportTaskID == nil && store.activeGalleryQuickShareRequest == nil)
        {
            isSavingExport = false
            activeExportTask = nil
            resetExportProgressRailState()
        }
    }

    func cancelOngoingRelayout(showBanner: Bool = false) {
        relayoutGeneration &+= 1
        activeRelayoutTask?.cancel()
        activeRelayoutTask = nil
        isRelayoutRunning = false
        if showBanner {
            store.setStatusBanner(fzL("action.relayout.cancelled"))
        }
    }

    /// Gallery Wall direct share -> uses independent request ID, output identity verification,
    /// still-on-gallery & project-exists checks, and NEVER switches the active project.
    func sharePersistedProjectFromWall(projectId: String) {
        guard !isSavingExport, !isImportInProgress,
              let (request, snap) = store.beginGalleryQuickShare(for: projectId)
        else { return }

        // Long-form overflow: inform user first and let them enter the project to confirm (never silently switch mode!)
        if snap.publishMode == .longFormZine {
            let dna = snap.computedStyleDNA()
            let plan = DarkroomRenderer.PrintPlan.build(
                from: snap,
                isDarkTheme: dna.paperTheme.isDark,
                paperTheme: dna.paperTheme
            )
            let preflight = DarkroomRenderer.shared.estimateLongPosterPreflight(plan: plan)
            if preflight.exceedsHardCeiling {
                store.cancelGalleryQuickShare()
                pendingLongFormOverflowProjectId = projectId
                pendingLongFormOverflowMessage = fzL("stage.overflow.wall_msg")
                showLongFormOverflowAlert = true
                return
            }
        }

        beginExportProgress(message: fzL("action.export.preparing_share"), initialProgress: 0.25)
        activeExportTask?.cancel()
        activeExportTask = Task.detached(priority: .userInitiated) {
            await FolioRenderScheduler.shared.pausePrefetch(reason: .exporting)
            defer {
                Task { await FolioRenderScheduler.shared.resumePrefetch(reason: .exporting) }
            }
            let urls: [URL]? = Task.isCancelled
                ? nil
                : (try? RealPhotoArtboardEngine.exportArtifactForCurrentPublishMode(
                    from: snap,
                    deckShareMode: .spreadMerged
                ).fileURLs)
            await MainActor.run {
                guard self.store.activeGalleryQuickShareRequest == request else { return }
                self.isSavingExport = false
                self.activeExportTask = nil
                self.resetExportProgressRailState()
                guard !Task.isCancelled else {
                    self.store.cancelGalleryQuickShare()
                    return
                }
                guard let urls, !urls.isEmpty else {
                    self.store.cancelGalleryQuickShare()
                    self.presentToast(fzL("action.export.issue_failed"))
                    return
                }
                if self.store.validateGalleryQuickShareCompletion(request: request, fileURLs: urls) {
                    self.sharePayload = SharePayloadItem(fileURLs: urls)
                }
            }
        }
    }

    func cancelAllOngoingImports() {
        photoLoadTask?.cancel()
        photoLoadTask = nil
        recommendationImportTask?.cancel()
        recommendationImportTask = nil
        recommendationController.cancelActiveImport()
        store.cancelOngoingImport()
    }

    func triggerRecommendationImport(_ card: RecommendedAlbumCard) {
        guard !isImportInProgress else { return }
        recommendationImportTask?.cancel()
        recommendationImportTask = Task {
            let ok = await recommendationController.openOrImportRecommendation(card, into: store)
            if ok {
                importReturnGuardUntil = Date().addingTimeInterval(0.40)
                selectedAssetToken = nil
                FolioHaptics.notifySuccess()
            } else if !isImportInProgress {
                unsealResetNonce &+= 1
            }
        }
    }

    /// Directly renders & opens the system share sheet for the current `publishMode` without forcing a Photos write.
    /// Defaults to `.spreadMerged` for multi-page decks so chat/WeChat shares output whole wide cross-spreads instead of half-cut plates.
    func triggerDirectShareForCurrentMode(deckShareMode: DeckShareLayoutMode = .spreadMerged) {
        guard !isSavingExport, !isImportInProgress, !store.snapshot.eligibleFrames.isEmpty else { return }
        let (taskID, binding) = store.beginExportTask(action: .directShare(deckShareMode: deckShareMode))
        beginExportProgress(
            message: deckShareMode == .spreadMerged ? fzL("action.export.merging_spreads") : fzL("action.export.preparing_slides"),
            initialProgress: 0.28
        )
        let snap = store.snapshot

        activeExportTask?.cancel()
        activeExportTask = Task.detached(priority: .userInitiated) {
            await FolioRenderScheduler.shared.pausePrefetch(reason: .exporting)
            defer {
                Task { await FolioRenderScheduler.shared.resumePrefetch(reason: .exporting) }
            }
            do {
                try Task.checkCancellation()
                let artifact = try RealPhotoArtboardEngine.exportArtifactForCurrentPublishMode(
                    from: snap,
                    deckShareMode: deckShareMode
                )
                try Task.checkCancellation()
                let bundle = RenderedExportBundle(
                    id: taskID,
                    binding: binding,
                    fileURLs: artifact.fileURLs,
                    previewThumbURLs: artifact.fileURLs,
                    itemCount: artifact.itemCount,
                    unitLabel: artifact.unitLabel
                )
                await MainActor.run {
                    self.finishExportUIStateIfActive(taskID: taskID)
                    guard self.store.acceptRenderedExportBundle(bundle, forTaskID: taskID),
                          let verified = self.store.validatedShareableFileURLs(deckShareMode: deckShareMode),
                          !verified.isEmpty
                    else { return }
                    let route = FolioExportPreviewRouter.resolveRoute(
                        for: .directShare(deckShareMode: deckShareMode),
                        publishMode: self.store.snapshot.publishMode
                    )
                    if case .previewStage(.wechatSpreadImages) = route {
                        FolioHaptics.trigger(.detent)
                        self.activeExportPreview = FolioExportPreviewPayload.wechatSpreadImages(
                            fileURLs: verified,
                            binding: binding,
                            snapshot: self.store.snapshot
                        )
                    } else {
                        self.sharePayload = SharePayloadItem(fileURLs: verified)
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.finishExportUIStateIfActive(taskID: taskID)
                }
            } catch {
                await MainActor.run {
                    self.finishExportUIStateIfActive(taskID: taskID)
                    self.store.recordExportFailure(
                        forTaskID: taskID,
                        message: error.localizedDescription,
                        clearPendingBundle: true
                    )
                    FolioHaptics.notifyError()
                }
            }
        }
    }

    /// Exports a 5.8s 1080×1920 H.264 (+ optional offline paper-turn AAC audio) reveal MP4 offline,
    /// binding cache strictly to both layout identity and export options (`includeMicroStamp` & `includePaperAudio`).
    func triggerRevealVideoExport() {
        guard !isSavingExport, !isImportInProgress, !store.snapshot.eligibleFrames.isEmpty else { return }
        if Date() < importReturnGuardUntil { return }
        if store.isReadOnlyDemoSession {
            triggerSampleCloneWithMyPhotos()
            return
        }

        let config = currentRevealVideoConfiguration
        let expectedVideoBinding = currentRevealVideoBinding

        // Reuse verified ready MP4 ONLY when project revision, layout identity, AND micro-stamp/audio options all match
        if readyRevealVideoBinding == expectedVideoBinding,
           let cachedURL = readyRevealVideoURL,
           FileManager.default.fileExists(atPath: cachedURL.path)
        {
            let cachedResult = readyRevealVideoResult ?? FolioRevealVideoExporter.ExportResult(
                fileURL: cachedURL,
                width: config.width,
                height: config.height,
                fps: config.fps,
                durationSeconds: config.durationSeconds,
                frameCount: config.totalFrames,
                fileSizeBytes: (try? FileManager.default.attributesOfItem(atPath: cachedURL.path)[.size] as? Int64) ?? 0,
                hasAudioTrack: config.includePaperAudio,
                includeMicroStamp: config.includeMicroStamp,
                includePaperAudio: config.includePaperAudio
            )
            activeExportPreview = FolioExportPreviewPayload.revealVideo(
                result: cachedResult,
                binding: expectedVideoBinding,
                snapshot: store.snapshot
            )
            return
        }

        let (taskID, _) = store.beginExportTask(action: .revealVideo)
        beginExportProgress(message: fzL("action.export.reel_start"), initialProgress: 0.04)
        let snap = store.snapshot

        let bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "FolioZeroRevealVideoExport") {
            Task { @MainActor in
                self.cancelOngoingExport(showToast: false)
            }
        }

        activeExportTask?.cancel()
        activeExportTask = Task.detached(priority: .userInitiated) {
            await FolioRenderScheduler.shared.pausePrefetch(reason: .exporting)
            defer {
                Task { await FolioRenderScheduler.shared.resumePrefetch(reason: .exporting) }
                if bgTaskID != .invalid {
                    Task { @MainActor in
                        UIApplication.shared.endBackgroundTask(bgTaskID)
                    }
                }
            }
            do {
                let result = try await FolioRevealVideoExporter.exportRevealVideo(
                    from: snap,
                    configuration: config,
                    onProgress: { progress in
                        let clamped = min(0.99, max(0.01, progress))
                        let pct = min(99, max(1, Int((clamped * 100.0).rounded())))
                        Task { @MainActor in
                            guard self.store.activeExportTaskID == taskID, self.isSavingExport else { return }
                            self.exportProgressFraction = clamped
                            self.exportProgressMessage = fzL("action.export.reel_pct", pct)
                        }
                    }
                )
                await MainActor.run {
                    self.finishExportUIStateIfActive(taskID: taskID)
                    guard self.store.activeExportTaskID == taskID,
                          expectedVideoBinding == self.currentRevealVideoBinding
                    else { return }
                    self.readyRevealVideoURL = result.fileURL
                    self.readyRevealVideoBinding = expectedVideoBinding
                    self.readyRevealVideoResult = result
                    FolioHaptics.trigger(.shutter)
                    self.activeExportPreview = FolioExportPreviewPayload.revealVideo(
                        result: result,
                        binding: expectedVideoBinding,
                        snapshot: self.store.snapshot
                    )
                    self.scheduleTemporaryDiskBudgetSweep()
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.finishExportUIStateIfActive(taskID: taskID)
                }
            } catch {
                await MainActor.run {
                    self.finishExportUIStateIfActive(taskID: taskID)
                    self.store.recordExportFailure(
                        forTaskID: taskID,
                        message: error.localizedDescription,
                        clearPendingBundle: false
                    )
                    FolioHaptics.notifyError()
                }
            }
        }
    }

    /// Saves the already-rendered 5.8-second reveal MP4 directly into the system Photos library
    /// with per-request + per-binding idempotency so timeout retries never write duplicate videos.
    func triggerSaveReadyRevealVideoToPhotos(retryRequestID: UUID? = nil) {
        let expectedVideoBinding = currentRevealVideoBinding
        guard !isSavingExport,
              readyRevealVideoBinding == expectedVideoBinding,
              let videoURL = readyRevealVideoURL,
              FileManager.default.fileExists(atPath: videoURL.path)
        else {
            triggerRevealVideoExport()
            return
        }

        let saveRequestID = retryRequestID ?? UUID()
        let decision = store.revealVideoSaveDecision(for: expectedVideoBinding, saveRequestID: saveRequestID)
        switch decision {
        case .alreadySavedWithFiles, .alreadySavedRegenerateShareFilesOnly:
            presentToast(fzL("action.export.reel_saved"))
            return
        case .alreadySubmittedPendingConfirmation:
            presentToast(fzL("action.export.reel_saving_dup"))
            return
        case .writeToPhotos:
            break
        }

        let (taskID, _) = store.beginExportTask(action: .saveRevealVideoToPhotos, saveRequestID: saveRequestID)
        beginExportProgress(message: fzL("action.export.reel_saving"), initialProgress: 0.65)

        BatchPhotoKitSaver.saveVideo(
            fileURL: videoURL,
            onDenied: {
                finishExportUIStateIfActive(taskID: taskID)
                store.recordExportPermissionOutcome(forTaskID: taskID, denied: true, restrictedMessage: nil)
                FolioHaptics.notifyError()
            },
            onRestricted: { msg in
                finishExportUIStateIfActive(taskID: taskID)
                store.recordExportPermissionOutcome(forTaskID: taskID, denied: false, restrictedMessage: msg)
                FolioHaptics.notifyError()
            },
            onCommitSubmitted: {
                store.recordRevealVideoCommitStarted(
                    binding: expectedVideoBinding,
                    fileURL: videoURL,
                    requestID: saveRequestID
                )
            },
            onRealPhotoKitOutcome: { outcome in
                switch outcome {
                case .success:
                    let clearedStaleFailure = store.recordRevealVideoCommitSettled(
                        binding: expectedVideoBinding,
                        fileURL: videoURL,
                        requestID: saveRequestID,
                        succeeded: true
                    )
                    if clearedStaleFailure {
                        FolioHaptics.trigger(.shutter)
                        presentToast(fzL("action.export.reel_saved"))
                    }
                case .failure:
                    store.recordRevealVideoCommitSettled(
                        binding: expectedVideoBinding,
                        fileURL: videoURL,
                        requestID: saveRequestID,
                        succeeded: false
                    )
                }
            },
            onComplete: { res in
                finishExportUIStateIfActive(taskID: taskID)
                guard store.activeExportTaskID == taskID,
                      expectedVideoBinding == currentRevealVideoBinding
                else { return }
                switch res {
                case .success:
                    FolioHaptics.trigger(.shutter)
                    presentToast(fzL("action.export.reel_saved"))
                case .failure(let err):
                    store.recordExportFailure(forTaskID: taskID, message: err.localizedDescription, clearPendingBundle: false)
                    FolioHaptics.notifyError()
                }
            }
        )
    }

    /// Exports an offline print-ready A5 PDF (148×210mm TrimBox + 3mm bleed -> 154×216mm MediaBox, 300dpi) and opens native PDFKit darkroom preview.
    func triggerPrintPDFExport() {
        guard !isSavingExport, !isImportInProgress, !store.snapshot.eligibleFrames.isEmpty else { return }
        if Date() < importReturnGuardUntil { return }
        if store.isReadOnlyDemoSession {
            triggerSampleCloneWithMyPhotos()
            return
        }

        let expectedPDFBinding = store.printPDFExportBindingKey()
        if readyPrintPDFBinding == expectedPDFBinding,
           let cached = readyPrintPDFResult,
           FileManager.default.fileExists(atPath: cached.fileURL.path)
        {
            activeExportPreview = FolioExportPreviewPayload.printPDF(
                result: cached,
                binding: expectedPDFBinding,
                snapshot: store.snapshot
            )
            return
        }

        let (taskID, binding) = store.beginExportTask(action: .printPDF)
        beginExportProgress(message: fzL("action.export.pdf_start"), initialProgress: 0.25)
        let snap = store.snapshot

        activeExportTask?.cancel()
        activeExportTask = Task.detached(priority: .userInitiated) {
            await FolioRenderScheduler.shared.pausePrefetch(reason: .exporting)
            defer {
                Task { await FolioRenderScheduler.shared.resumePrefetch(reason: .exporting) }
            }
            do {
                try Task.checkCancellation()
                let result = try FolioPrintPDFExporter.exportA5PrintPDF(from: snap)
                try Task.checkCancellation()
                await MainActor.run {
                    self.finishExportUIStateIfActive(taskID: taskID)
                    guard self.store.activeExportTaskID == taskID,
                          binding == self.store.printPDFExportBindingKey()
                    else { return }
                    self.readyPrintPDFResult = result
                    self.readyPrintPDFBinding = binding
                    FolioHaptics.trigger(.shutter)
                    self.activeExportPreview = FolioExportPreviewPayload.printPDF(
                        result: result,
                        binding: binding,
                        snapshot: self.store.snapshot
                    )
                    self.scheduleTemporaryDiskBudgetSweep()
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.finishExportUIStateIfActive(taskID: taskID)
                }
            } catch {
                await MainActor.run {
                    self.finishExportUIStateIfActive(taskID: taskID)
                    self.store.recordExportFailure(
                        forTaskID: taskID,
                        message: error.localizedDescription,
                        clearPendingBundle: false
                    )
                    FolioHaptics.notifyError()
                }
            }
        }
    }

    /// Exports an offline 4:5 (2048x2560) physical tabletop editorial mockup PNG and opens the unified darkroom preview stage.
    func triggerDesktopMockupExport() {
        guard !isSavingExport, !isImportInProgress, !store.snapshot.eligibleFrames.isEmpty else { return }
        if Date() < importReturnGuardUntil { return }
        if store.isReadOnlyDemoSession {
            triggerSampleCloneWithMyPhotos()
            return
        }

        let expectedMockupBinding = store.desktopMockupExportBindingKey()
        if readyDesktopMockupBinding == expectedMockupBinding,
           let cached = readyDesktopMockupResult,
           FileManager.default.fileExists(atPath: cached.fileURL.path)
        {
            activeExportPreview = FolioExportPreviewPayload.desktopMockup(
                result: cached,
                binding: expectedMockupBinding,
                snapshot: store.snapshot
            )
            return
        }

        let (taskID, binding) = store.beginExportTask(action: .desktopMockup)
        beginExportProgress(message: fzL("action.export.mockup_start"), initialProgress: 0.28)
        let snap = store.snapshot

        activeExportTask?.cancel()
        activeExportTask = Task.detached(priority: .userInitiated) {
            await FolioRenderScheduler.shared.pausePrefetch(reason: .exporting)
            defer {
                Task { await FolioRenderScheduler.shared.resumePrefetch(reason: .exporting) }
            }
            do {
                try Task.checkCancellation()
                let result = try FolioEditorialMockupRenderer.exportDesktopMockup(from: snap)
                try Task.checkCancellation()
                await MainActor.run {
                    self.finishExportUIStateIfActive(taskID: taskID)
                    guard self.store.activeExportTaskID == taskID,
                          binding == self.store.desktopMockupExportBindingKey()
                    else { return }
                    self.readyDesktopMockupResult = result
                    self.readyDesktopMockupBinding = binding
                    FolioHapticsEngine.shared.triggerExportSuccess()
                    self.activeExportPreview = FolioExportPreviewPayload.desktopMockup(
                        result: result,
                        binding: binding,
                        snapshot: self.store.snapshot
                    )
                    self.scheduleTemporaryDiskBudgetSweep()
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.finishExportUIStateIfActive(taskID: taskID)
                }
            } catch {
                await MainActor.run {
                    self.finishExportUIStateIfActive(taskID: taskID)
                    self.store.recordExportFailure(
                        forTaskID: taskID,
                        message: error.localizedDescription,
                        clearPendingBundle: false
                    )
                    FolioHaptics.notifyError()
                }
            }
        }
    }

    func triggerDirectSaveForCurrentMode(forceRepeatWrite: Bool, retryRequestID: UUID? = nil) {
        guard !isSavingExport, !isImportInProgress, !store.snapshot.eligibleFrames.isEmpty else { return }
        let saveRequestID = retryRequestID ?? UUID()
        let decision = store.saveExportDecision(
            forceRepeatWrite: forceRepeatWrite,
            saveRequestID: saveRequestID
        )
        switch decision {
        case .alreadySavedWithFiles:
            showCompletionCard = true
            return
        case .alreadySubmittedPendingConfirmation:
            presentToast(fzL("action.export.saving_dup_hint"))
            return
        case .alreadySavedRegenerateShareFilesOnly:
            // Already saved to Photos, but temp files were purged -> regenerate share files ONLY (0 extra Photos write!)
            let (taskID, binding) = store.beginExportTask(
                action: .saveToPhotos(forceRepeatWrite: forceRepeatWrite),
                saveRequestID: saveRequestID
            )
            beginExportProgress(message: fzL("action.export.rebuilding_share"), initialProgress: 0.40)
            let snap = store.snapshot
            activeExportTask?.cancel()
            activeExportTask = Task.detached(priority: .userInitiated) {
                await FolioRenderScheduler.shared.pausePrefetch(reason: .exporting)
                defer {
                    Task { await FolioRenderScheduler.shared.resumePrefetch(reason: .exporting) }
                }
                do {
                    try Task.checkCancellation()
                    let artifact = try RealPhotoArtboardEngine.exportArtifactForCurrentPublishMode(from: snap)
                    try Task.checkCancellation()
                    let bundle = RenderedExportBundle(
                        id: taskID,
                        binding: binding,
                        fileURLs: artifact.fileURLs,
                        previewThumbURLs: artifact.fileURLs,
                        itemCount: artifact.itemCount,
                        unitLabel: artifact.unitLabel
                    )
                    await MainActor.run {
                        self.finishExportUIStateIfActive(taskID: taskID)
                        guard self.store.acceptRenderedExportBundle(bundle, forTaskID: taskID) else { return }
                        self.store.refreshSavedExportTemporaryFiles(artifact.fileURLs, expectedBinding: binding)
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            self.showCompletionCard = true
                        }
                    }
                } catch is CancellationError {
                    await MainActor.run {
                        self.finishExportUIStateIfActive(taskID: taskID)
                    }
                } catch {
                    await MainActor.run {
                        self.finishExportUIStateIfActive(taskID: taskID)
                        self.store.recordExportFailure(
                            forTaskID: taskID,
                            message: error.localizedDescription,
                            clearPendingBundle: true
                        )
                        FolioHaptics.notifyError()
                    }
                }
            }
            return
        case .writeToPhotos:
            break
        }

        // Immediately clear any prior project's pending share bundle & errors!
        let (taskID, binding) = store.beginExportTask(
            action: .saveToPhotos(forceRepeatWrite: forceRepeatWrite),
            saveRequestID: saveRequestID
        )
        showCompletionCard = false

        let snap = store.snapshot
        let saveMessage: String = {
            switch snap.publishMode {
            case .artboardPoster:
                return fzL("action.export.poster_start")
            case .xiaohongshuCarousel:
                return fzL("action.export.zine_start")
            case .momentsGrid:
                return fzL("action.export.grid_start", snap.plannedMomentsCells().count)
            case .longFormZine:
                return fzL("action.export.strip_start")
            }
        }()
        beginExportProgress(message: saveMessage, initialProgress: 0.30)

        activeExportTask?.cancel()
        activeExportTask = Task.detached(priority: .userInitiated) {
            await FolioRenderScheduler.shared.pausePrefetch(reason: .exporting)
            defer {
                Task { await FolioRenderScheduler.shared.resumePrefetch(reason: .exporting) }
            }
            do {
                try Task.checkCancellation()
                let artifact = try RealPhotoArtboardEngine.exportArtifactForCurrentPublishMode(from: snap)
                try Task.checkCancellation()
                let bundle = RenderedExportBundle(
                    id: taskID,
                    binding: binding,
                    fileURLs: artifact.fileURLs,
                    previewThumbURLs: artifact.fileURLs,
                    itemCount: artifact.itemCount,
                    unitLabel: artifact.unitLabel
                )
                await MainActor.run {
                    self.handleRenderedBundle(
                        bundle,
                        taskID: taskID,
                        forceRepeatWrite: forceRepeatWrite,
                        saveRequestID: saveRequestID
                    )
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.finishExportUIStateIfActive(taskID: taskID)
                }
            } catch {
                await MainActor.run {
                    self.finishExportUIStateIfActive(taskID: taskID)
                    self.store.recordExportFailure(
                        forTaskID: taskID,
                        message: error.localizedDescription,
                        clearPendingBundle: true
                    )
                    FolioHaptics.notifyError()
                }
            }
        }
    }

    /// Validates task ownership, per-request idempotency guard, and on-disk existence before committing to Photos library.
    func handleRenderedBundle(
        _ bundle: RenderedExportBundle,
        taskID: UUID,
        forceRepeatWrite: Bool = false,
        saveRequestID: UUID = UUID()
    ) {
        guard store.acceptRenderedExportBundle(bundle, forTaskID: taskID) else {
            // User switched project / mode / revision while rendering: discard silently
            finishExportUIStateIfActive(taskID: taskID)
            return
        }
        // Double-check Photos commit idempotency right at submission boundary (including per-request guard for "再存一份").
        let liveDecision = store.saveExportDecision(
            forceRepeatWrite: forceRepeatWrite,
            for: bundle.mode,
            saveRequestID: saveRequestID
        )
        switch liveDecision {
        case .alreadySavedWithFiles, .alreadySavedRegenerateShareFilesOnly:
            finishExportUIStateIfActive(taskID: taskID)
            store.refreshSavedExportTemporaryFiles(bundle.fileURLs, expectedBinding: bundle.binding)
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                showCompletionCard = true
            }
            return
        case .alreadySubmittedPendingConfirmation:
            finishExportUIStateIfActive(taskID: taskID)
            presentToast(fzL("action.export.saving_dup"))
            return
        case .writeToPhotos:
            break
        }
        exportProgressMessage = fzL("action.export.saving_photos")
        exportProgressFraction = 0.78

        BatchPhotoKitSaver.save(
            fileURLs: bundle.fileURLs,
            onDenied: {
                finishExportUIStateIfActive(taskID: taskID)
                store.recordExportPermissionOutcome(forTaskID: taskID, denied: true, restrictedMessage: nil)
                showCompletionCard = false
                FolioHaptics.notifyError()
            },
            onRestricted: { msg in
                finishExportUIStateIfActive(taskID: taskID)
                store.recordExportPermissionOutcome(forTaskID: taskID, denied: false, restrictedMessage: msg)
                showCompletionCard = false
                FolioHaptics.notifyError()
            },
            onCommitSubmitted: {
                // Record per-request & per-binding submission boundary right before PhotoKit performChanges.
                store.recordPhotoLibraryCommitStarted(
                    binding: bundle.binding,
                    fileURLs: bundle.fileURLs,
                    expectedCount: bundle.fileURLs.count,
                    requestID: saveRequestID
                )
            },
            onRealPhotoKitOutcome: { outcome in
                // Always reconcile genuine PhotoKit outcome even if the UI task was cancelled or timed out earlier.
                switch outcome {
                case .success(let savedCount):
                    let clearedStaleFailure = store.recordPhotoLibraryCommitSettled(
                        binding: bundle.binding,
                        fileURLs: bundle.fileURLs,
                        savedCount: savedCount,
                        succeeded: true,
                        requestID: saveRequestID
                    )
                    if clearedStaleFailure && bundle.binding == store.currentExportBindingKey {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            showCompletionCard = true
                        }
                        FolioHaptics.trigger(.shutter)
                    }
                case .failure:
                    store.recordPhotoLibraryCommitSettled(
                        binding: bundle.binding,
                        fileURLs: bundle.fileURLs,
                        savedCount: nil,
                        succeeded: false,
                        requestID: saveRequestID
                    )
                }
            },
            onComplete: { res in
                finishExportUIStateIfActive(taskID: taskID)
                guard store.activeExportTaskID == taskID,
                      bundle.binding == store.currentExportBindingKey
                else {
                    return
                }
                switch res {
                case .success(let savedCount):
                    store.markExportSavedToPhotos(
                        mode: bundle.mode,
                        fileURLs: bundle.fileURLs,
                        count: savedCount,
                        expectedBinding: bundle.binding
                    )
                    copiedCaptionRecently = false
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        showCompletionCard = true
                    }
                    FolioHaptics.trigger(.shutter)
                    if shouldAutoShareAfterSave {
                        shouldAutoShareAfterSave = false
                        if let verified = store.validatedSavedPhotosShareFileURLs() {
                            sharePayload = SharePayloadItem(fileURLs: verified)
                        }
                    }
                case .failure(let err):
                    shouldAutoShareAfterSave = false
                    store.recordExportFailure(forTaskID: taskID, message: err.localizedDescription, clearPendingBundle: false)
                    showCompletionCard = false
                    FolioHaptics.notifyError()
                }
            }
        )
    }

    // MARK: - Streaming Photo Picker Loader (Fast First-Frame <=0.5s, Bounded Concurrency <=2, Epoch-Safe)

    func startManualPhotoImport(_ items: [PhotosPickerItem], createNewProject: Bool) {
        let capped = Array(items.prefix(SurfaceStore.maxBatchImportCount))
        guard !capped.isEmpty else { return }

        // Passive read-only check of existing Photos permission — NEVER triggers a new permission prompt!
        let authStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        let canFastProbeLocalLibrary = (authStatus == .authorized || authStatus == .limited)

        let sources: [StreamingImportItemSource] = capped.enumerated().map { idx, item in
            let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
            let fastPreview: (@Sendable () async -> CGImage?)? = {
                guard canFastProbeLocalLibrary,
                      let localId = item.itemIdentifier,
                      !localId.isEmpty
                else {
                    return nil
                }
                return {
                    await Self.fetchFastLocalPreview384(localIdentifier: localId)
                }
            }()
            return StreamingImportItemSource(
                originalIndex: idx,
                fileExtension: ext,
                loadItem: {
                    await Self.loadPickerItemSafely(
                        item,
                        stallTimeoutSeconds: StreamingImportCoordinator.defaultProgressStallTimeoutSeconds,
                        maxTotalTimeoutSeconds: StreamingImportCoordinator.defaultMaxTotalLoadTimeoutSeconds
                    )
                },
                loadFastLocalPreview: fastPreview
            )
        }

        photoLoadTask?.cancel()
        let priorTripId = store.snapshot.tripId
        let preferredRecipe = pendingShowcaseRecipeSession.consumeForImportStart(
            createNewProject: createNewProject
        )
        let task = store.startStreamingImport(
            sources: sources,
            createNewProject: createNewProject
        )
        let startedEpoch = store.currentImportEpoch
        photoLoadTask = Task {
            await FolioRenderScheduler.shared.pausePrefetch(reason: .importing)
            defer {
                Task { await FolioRenderScheduler.shared.resumePrefetch(reason: .importing) }
            }
            await task.value
            await MainActor.run {
                guard store.currentImportEpoch == startedEpoch else { return }
                if let preferredRecipe,
                   FolioPendingSampleRecipeSession.shouldApplyConsumedRecipe(
                       createNewProject: createNewProject,
                       priorTripId: priorTripId,
                       currentTripId: store.snapshot.tripId,
                       isViewingGalleryWall: store.isViewingGalleryWall,
                       isReadOnlyDemoSession: store.isReadOnlyDemoSession,
                       isBuiltInDemo: store.snapshot.isBuiltInDemo
                   )
                {
                    store.applySampleStyleRecipe(preferredRecipe)
                }
                importReturnGuardUntil = Date().addingTimeInterval(0.40)
                selectedAssetToken = nil
            }
        }
    }

    /// Collects all currently active preview, share, and cached ready export file URLs so temporary disk LRU cleanup
    /// NEVER evicts an export directory currently open in Preview Stage or system Share Sheet.
    func currentProtectedTempExportURLs() -> Set<URL> {
        var protected: Set<URL> = []
        if let preview = activeExportPreview {
            protected.formUnion(preview.fileURLs)
        }
        if let share = sharePayload {
            protected.formUnion(share.fileURLs)
        }
        if let videoURL = readyRevealVideoURL {
            protected.insert(videoURL)
        }
        if let pdfURL = readyPrintPDFResult?.fileURL {
            protected.insert(pdfURL)
        }
        if let mockupURL = readyDesktopMockupResult?.fileURL {
            protected.insert(mockupURL)
        }
        if let savedShareURLs = store.validatedSavedPhotosShareFileURLs() {
            protected.formUnion(savedShareURLs)
        }
        if let shareableURLs = store.validatedShareableFileURLs() {
            protected.formUnion(shareableURLs)
        }
        return protected
    }

    /// Stable signature of all active preview/share/ready export URLs used to keep root leases synchronized.
    var protectedTempExportLeaseKey: String {
        let paths = currentProtectedTempExportURLs().map(\.path).sorted()
        return paths.joined(separator: "|")
    }

    /// Syncs the root RAII export lease handle with all currently active preview, share, and cached ready export URLs
    /// so any concurrent background 180MB LRU sweep checks live leases before deleting each directory.
    func syncRootExportLeases() {
        rootExportLease.replace(with: Array(currentProtectedTempExportURLs()))
    }

    /// Asynchronously enforces the 180MB LRU + TTL temporary disk guard across `FolioZeroExports` and `FolioZeroImportStaging`.
    func scheduleTemporaryDiskBudgetSweep() {
        syncRootExportLeases()
        let protectedURLs = currentProtectedTempExportURLs()
        let importing = isImportInProgress
        Task.detached(priority: .background) {
            _ = LocalAssetStore.enforceTemporaryDiskBudget(
                isImportInProgress: importing,
                protectedURLs: protectedURLs
            )
        }
    }

    /// Loads a `PhotosPickerItem` via file-backed streaming (`FileRepresentation`) observing `Progress` advancement
    /// so active 48MP iCloud ProRAW/HEIC downloads are never prematurely killed at 15s, while genuinely stalled transfers
    /// abort after `stallTimeoutSeconds` (default 15s) of zero progress (overall ceiling `maxTotalTimeoutSeconds`, default 90s).
    static func loadPickerItemSafely(
        _ item: PhotosPickerItem,
        stallTimeoutSeconds: TimeInterval = StreamingImportCoordinator.defaultProgressStallTimeoutSeconds,
        maxTotalTimeoutSeconds: TimeInterval = StreamingImportCoordinator.defaultMaxTotalLoadTimeoutSeconds
    ) async -> StreamingImportLoadOutcome {
        let fileOutcome = await StreamingImportCoordinator.loadWithProgressStallTimeout(
            stallTimeoutSeconds: stallTimeoutSeconds,
            maxTotalTimeoutSeconds: maxTotalTimeoutSeconds
        ) { complete in
            item.loadTransferable(type: ImportedPickerPhotoFile.self) { result in
                switch result {
                case .success(let importedFile?):
                    complete(.file(importedFile.url, removeAfterUse: true))
                case .success(nil):
                    complete(.failed)
                case .failure(let error):
                    complete(Self.isCloudOrNetworkPhotoError(error) ? .cloudUnavailable : .failed)
                }
            }
        }

        switch fileOutcome {
        case .file(let url, let removeAfterUse):
            if Task.isCancelled {
                if removeAfterUse {
                    try? FileManager.default.removeItem(at: url)
                }
                return .failed
            }
            return fileOutcome
        case .cloudUnavailable, .stalledTimeout, .timedOut, .data:
            return fileOutcome
        case .failed:
            // Fall through to Data representation only for non-cloud representation mismatches
            return await StreamingImportCoordinator.loadWithProgressStallTimeout(
                stallTimeoutSeconds: stallTimeoutSeconds,
                maxTotalTimeoutSeconds: maxTotalTimeoutSeconds
            ) { complete in
                item.loadTransferable(type: Data.self) { result in
                    switch result {
                    case .success(let data?) where !data.isEmpty:
                        complete(.data(data))
                    case .success:
                        complete(.failed)
                    case .failure(let error):
                        complete(Self.isCloudOrNetworkPhotoError(error) ? .cloudUnavailable : .failed)
                    }
                }
            }
        }
    }

    private static func isCloudOrNetworkPhotoError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain { return true }
        let domainLower = ns.domain.lowercased()
        if domainLower.contains("cloud") || domainLower.contains("photolibrary") || domainLower.contains("phphotos") {
            // PHPhotosError.networkAccessRequired (3164) / cloud-shared download failures
            if ns.code == 3164 || ns.code == 3303 || ns.code == -1009 || ns.code == -1001 {
                return true
            }
        }
        let desc = "\(ns.localizedDescription) \(String(describing: ns.userInfo))".lowercased()
        if desc.contains("icloud") || desc.contains("network") || desc.contains("offline") || desc.contains("cloud") || desc.contains("3164") {
            return true
        }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error {
            return isCloudOrNetworkPhotoError(underlying)
        }
        return false
    }

    /// Passive fast-path 384px local thumbnail fetch using existing read permission only (no iCloud network, no prompt).
    static func fetchFastLocalPreview384(localIdentifier: String) async -> CGImage? {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil)
        guard let asset = assets.firstObject else { return nil }

        let options = PHImageRequestOptions()
        options.deliveryMode = .fastFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        options.isSynchronous = false

        return await withCheckedContinuation { continuation in
            let resumeLock = NSLock()
            var resumed = false
            var requestID: PHImageRequestID = PHInvalidImageRequestID
            let settle: (CGImage?) -> Void = { cg in
                resumeLock.lock()
                defer { resumeLock.unlock() }
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: cg)
            }
            requestID = PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: 384, height: 384),
                contentMode: .aspectFill,
                options: options
            ) { image, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                let hasError = info?[PHImageErrorKey] != nil
                let isCloud = (info?[PHImageResultIsInCloudKey] as? Bool) ?? false
                let cg = image?.cgImage

                if isDegraded && cg == nil && !isCancelled && !hasError && !isCloud {
                    return
                }
                settle((isCancelled || hasError) ? nil : cg)
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4.0) {
                resumeLock.lock()
                let alreadyResumed = resumed
                resumeLock.unlock()
                if !alreadyResumed {
                    if requestID != PHInvalidImageRequestID {
                        PHImageManager.default().cancelImageRequest(requestID)
                    }
                    settle(nil)
                }
            }
        }
    }

    // MARK: - Long-Form Layout Apply

    func applyLayoutStyleSelection() {
        guard !isRelayoutRunning else { return }
        draftError = nil
        let trimmedAnchor = draftAnchor.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAnchor.isEmpty {
            let errs = PrivacyFirewall.validateSensitiveText(trimmedAnchor, fieldLabel: "narrativeAnchor", maxLength: 64)
            if !errs.isEmpty {
                draftError = fzL("action.layout.title_error")
                FolioHaptics.notifyError()
                return
            }
        }

        let effectivePrompt = draftStyle.relayoutKeyword
        let eligibleCount = store.snapshot.eligibleFrames.count
        if store.serverConnected && eligibleCount > 0 && eligibleCount <= 60 && !store.hasValidSessionConsent(editorialGoal: effectivePrompt) {
            showLayoutStyleSheet = false
            pendingRemotePromptForAudit = effectivePrompt
            pendingRemoteAnchorForAudit = (trimmedAnchor != (store.snapshot.narrativeAnchor ?? "")) ? trimmedAnchor : nil
            showPrivacySheet = true
            return
        }

        if trimmedAnchor != (store.snapshot.narrativeAnchor ?? "") {
            _ = store.setNarrativeAnchor(trimmedAnchor.isEmpty ? nil : trimmedAnchor)
        }

        if store.serverConnected && eligibleCount > 0 && eligibleCount <= 60 {
            showLayoutStyleSheet = false
            executeApprovedRemoteRelayout(prompt: effectivePrompt)
        } else {
            let res = store.performOfflineRelayout(prompt: effectivePrompt, preserveLockedCover: true)
            if res.committed {
                showLayoutStyleSheet = false
            } else {
                draftError = store.statusBanner ?? fzL("action.layout.switch_failed")
                FolioHaptics.notifyError()
            }
        }
    }

    func requestArtboardAIDirect(prompt: String?) {
        guard !isRelayoutRunning else { return }
        let eligibleCount = store.snapshot.eligibleFrames.count
        guard eligibleCount > 0 else {
            presentToast(fzL("action.pick_at_least_one"))
            return
        }
        let effectivePrompt = (prompt?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? prompt!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "按画面节奏重新编排版面，严格保留已钉住的主角照片与调色参数"

        // 1. Connected BYOK LLM server -> stream full free-form `foliozero.artboard/1.0` document (with zero-pixel consent audit)
        if store.serverConnected && eligibleCount <= 60 {
            let isRelayout = store.hasActiveVerifiedRemoteSessionForCurrentHost && store.snapshot.curatedArtboardDocument != nil
            let actionId = isRelayout ? "relayout_artboard" : "curate_artboard_stream"
            if store.hasValidSessionConsent(editorialGoal: effectivePrompt, actionId: actionId) {
                executeApprovedRemoteRelayout(prompt: effectivePrompt)
            } else {
                pendingRemotePromptForAudit = effectivePrompt
                pendingRemoteAnchorForAudit = nil
                showPrivacySheet = true
            }
            return
        }

        // 2. Zero-API-key C-end primary path: generate on-device immediately (<1.5s, 0 wire bytes)
        // via Apple Foundation Models when available or deterministic offline editorial director + R1-R4 solver.
        runLocalArtboardDirectorFallback(prompt: effectivePrompt)
    }

    func runLocalArtboardDirectorFallback(prompt: String?) {
        guard !isRelayoutRunning else { return }
        relayoutGeneration &+= 1
        let myGen = relayoutGeneration
        isRelayoutRunning = true
        relayoutStatusMessage = fzL("action.offline.relayout_running")
        activeRelayoutTask?.cancel()
        activeRelayoutTask = Task {
            defer {
                if relayoutGeneration == myGen {
                    isRelayoutRunning = false
                    activeRelayoutTask = nil
                }
            }
            let router = ArtboardDirectorRouter()
            let director = router.selectDirector(preferRemoteBYOK: false)
            do {
                let res = try await store.runArtboardDirector(director, prompt: prompt)
                guard !Task.isCancelled, relayoutGeneration == myGen else { return }
                if res.committed {
                    FolioHaptics.notifySuccess()
                    presentToast(fzL("action.offline.relayout_done"))
                } else {
                    FolioHaptics.notifyError()
                }
            } catch is CancellationError {
                return
            } catch {
                guard relayoutGeneration == myGen else { return }
                store.setStatusBanner(error.localizedDescription)
                FolioHaptics.notifyError()
            }
        }
    }

    func requestArtboardDeckAIDirect(prompt: String?) {
        guard !isRelayoutRunning else { return }
        let eligibleCount = store.snapshot.eligibleFrames.count
        guard eligibleCount > 0 else {
            presentToast(fzL("action.pick_at_least_one"))
            return
        }
        let effectivePrompt = (prompt?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? prompt!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "按这组照片的节奏编排 3:4 多页独立画刊，严格保留第 1 页已钉住的封面与调色参数"

        if store.serverConnected && eligibleCount <= 60 {
            let isRelayout = store.hasActiveVerifiedRemoteSessionForCurrentHost && store.snapshot.curatedArtboardDeck != nil
            let actionId = isRelayout ? "relayout_artboard_deck" : "curate_artboard_deck_stream"
            if store.hasValidSessionConsent(editorialGoal: effectivePrompt, actionId: actionId) {
                executeApprovedRemoteRelayout(prompt: effectivePrompt)
            } else {
                pendingRemotePromptForAudit = effectivePrompt
                pendingRemoteAnchorForAudit = nil
                showPrivacySheet = true
            }
            return
        }

        // Zero-API-key C-end primary path: generate multi-page 3:4 zine deck on-device immediately (<1.5s, 0 wire bytes)
        runLocalArtboardDeckDirectorFallback(prompt: effectivePrompt)
    }

    func runLocalArtboardDeckDirectorFallback(prompt: String?) {
        guard !isRelayoutRunning else { return }
        relayoutGeneration &+= 1
        let myGen = relayoutGeneration
        isRelayoutRunning = true
        relayoutStatusMessage = fzL("action.offline.deck_running")
        activeRelayoutTask?.cancel()
        activeRelayoutTask = Task {
            defer {
                if relayoutGeneration == myGen {
                    isRelayoutRunning = false
                    activeRelayoutTask = nil
                }
            }
            let router = ArtboardDirectorRouter()
            let director = router.selectDeckDirector(preferRemoteBYOK: false)
            do {
                let res = try await store.runArtboardDeckDirector(director, prompt: prompt)
                guard !Task.isCancelled, relayoutGeneration == myGen else { return }
                if res.committed {
                    let pageCount = store.snapshot.curatedArtboardDeck?.pages.count ?? 1
                    FolioHaptics.notifySuccess()
                    presentToast(fzL("action.offline.deck_done", pageCount))
                } else {
                    FolioHaptics.notifyError()
                }
            } catch is CancellationError {
                return
            } catch {
                guard relayoutGeneration == myGen else { return }
                store.setStatusBanner(error.localizedDescription)
                FolioHaptics.notifyError()
            }
        }
    }

    func executeApprovedRemoteRelayout(prompt: String) {
        guard !isRelayoutRunning else { return }
        let eligibleCount = store.snapshot.eligibleFrames.count
        let mode = store.snapshot.publishMode
        let isArtboardMode = (mode == .artboardPoster)
        let isDeckMode = (mode == .xiaohongshuCarousel)
        guard eligibleCount > 0 && eligibleCount <= 60 else {
            store.setOutboundState(.blocked(reasons: ["INVALID_FRAMES_COUNT"]))
            if isArtboardMode {
                runLocalArtboardDirectorFallback(prompt: prompt)
            } else if isDeckMode {
                runLocalArtboardDeckDirectorFallback(prompt: prompt)
            } else {
                _ = store.performOfflineRelayout(prompt: prompt, preserveLockedCover: true)
            }
            return
        }

        if isArtboardMode {
            let isRelayoutAction = store.hasActiveVerifiedRemoteSessionForCurrentHost && store.snapshot.curatedArtboardDocument != nil
            let actionId = isRelayoutAction ? "relayout_artboard" : "curate_artboard_stream"
            guard let grant = store.activeConsentGrant,
                  store.hasValidSessionConsent(editorialGoal: prompt, actionId: actionId)
            else {
                store.setOutboundState(.blocked(reasons: ["CONSENT_DIGEST_MISMATCH"]))
                return
            }

            relayoutGeneration &+= 1
            let myGen = relayoutGeneration
            isRelayoutRunning = true
            relayoutStatusMessage = fzL("stage.relayout.running")
            let host = store.normalizedServerHost
            let baseURL = store.snapshot.serverBaseURL
            let remoteDirector = RemoteAgUiArtboardDirector(client: agUiClient)
            activeRelayoutTask?.cancel()
            activeRelayoutTask = Task {
                defer {
                    if relayoutGeneration == myGen {
                        isRelayoutRunning = false
                        activeRelayoutTask = nil
                    }
                }
                let reachable = await agUiClient.checkHealth(baseURLString: baseURL)
                guard !Task.isCancelled, relayoutGeneration == myGen else { return }
                store.setServerConnected(reachable)
                guard reachable else {
                    store.setOutboundState(.healthCheckUnreachable(host: host, reason: fzL("action.remote.unreachable")))
                    store.setStatusBanner(fzL("action.remote.poster_unavailable"))
                    FolioHaptics.notifyError()
                    return
                }
                relayoutStatusMessage = fzL("action.remote.relayout_running")
                do {
                    let res = try await store.runArtboardDirector(
                        remoteDirector,
                        prompt: prompt,
                        consentGrant: grant,
                        requireConsentGrant: true
                    )
                    guard !Task.isCancelled, relayoutGeneration == myGen else { return }
                    if res.committed {
                        let concept = store.snapshot.curatedArtboardDocument?.direction.concept ?? fzL("action.remote.poster_concept_default")
                        presentToast(fzL("action.remote.poster_done", concept))
                        FolioHaptics.notifySuccess()
                    } else {
                        store.setOutboundState(.blocked(reasons: res.errors))
                        FolioHaptics.notifyError()
                    }
                } catch is CancellationError {
                    return
                } catch let error as AgUiClient.ClientError {
                    guard relayoutGeneration == myGen else { return }
                    switch error {
                    case .privacyFirewallBlocked(let errs):
                        store.setOutboundState(.blocked(reasons: errs))
                    default:
                        store.setOutboundState(.unconfirmedTimeout(host: host, reason: error.localizedDescription))
                    }
                    store.setStatusBanner(fzL("action.remote.poster_timeout"))
                    FolioHaptics.notifyError()
                } catch {
                    guard relayoutGeneration == myGen else { return }
                    store.setOutboundState(.unconfirmedTimeout(host: host, reason: error.localizedDescription))
                    store.setStatusBanner(fzL("action.remote.poster_incomplete"))
                    FolioHaptics.notifyError()
                }
            }
            return
        }

        if isDeckMode {
            let isRelayoutAction = store.hasActiveVerifiedRemoteSessionForCurrentHost && store.snapshot.curatedArtboardDeck != nil
            let actionId = isRelayoutAction ? "relayout_artboard_deck" : "curate_artboard_deck_stream"
            guard let grant = store.activeConsentGrant,
                  store.hasValidSessionConsent(editorialGoal: prompt, actionId: actionId)
            else {
                store.setOutboundState(.blocked(reasons: ["CONSENT_DIGEST_MISMATCH"]))
                return
            }

            relayoutGeneration &+= 1
            let myGen = relayoutGeneration
            isRelayoutRunning = true
            relayoutStatusMessage = fzL("action.remote.deck_running")
            let host = store.normalizedServerHost
            let baseURL = store.snapshot.serverBaseURL
            let remoteDeckDirector = RemoteAgUiArtboardDeckDirector(client: agUiClient)
            activeRelayoutTask?.cancel()
            activeRelayoutTask = Task {
                defer {
                    if relayoutGeneration == myGen {
                        isRelayoutRunning = false
                        activeRelayoutTask = nil
                    }
                }
                let reachable = await agUiClient.checkHealth(baseURLString: baseURL)
                guard !Task.isCancelled, relayoutGeneration == myGen else { return }
                store.setServerConnected(reachable)
                guard reachable else {
                    store.setOutboundState(.healthCheckUnreachable(host: host, reason: fzL("action.remote.unreachable")))
                    store.setStatusBanner(fzL("action.remote.deck_unavailable"))
                    FolioHaptics.notifyError()
                    return
                }
                relayoutStatusMessage = fzL("action.remote.deck_running")
                do {
                    let res = try await store.runArtboardDeckDirector(
                        remoteDeckDirector,
                        prompt: prompt,
                        consentGrant: grant,
                        requireConsentGrant: true
                    )
                    guard !Task.isCancelled, relayoutGeneration == myGen else { return }
                    if res.committed {
                        let pageCount = store.snapshot.curatedArtboardDeck?.pages.count ?? 1
                        presentToast(fzL("action.remote.deck_done", pageCount))
                        FolioHaptics.notifySuccess()
                    } else {
                        store.setOutboundState(.blocked(reasons: res.errors))
                        FolioHaptics.notifyError()
                    }
                } catch is CancellationError {
                    return
                } catch let error as AgUiClient.ClientError {
                    guard relayoutGeneration == myGen else { return }
                    switch error {
                    case .privacyFirewallBlocked(let errs):
                        store.setOutboundState(.blocked(reasons: errs))
                    default:
                        store.setOutboundState(.unconfirmedTimeout(host: host, reason: error.localizedDescription))
                    }
                    store.setStatusBanner(fzL("action.remote.deck_timeout"))
                    FolioHaptics.notifyError()
                } catch {
                    guard relayoutGeneration == myGen else { return }
                    store.setOutboundState(.unconfirmedTimeout(host: host, reason: error.localizedDescription))
                    store.setStatusBanner(fzL("action.remote.deck_incomplete"))
                    FolioHaptics.notifyError()
                }
            }
            return
        }

        let baseRevision = store.currentProjectRevision
        let isRelayoutAction = store.hasActiveVerifiedRemoteSessionForCurrentHost
        let actionId = isRelayoutAction ? "relayout_narrative" : "curate_stream"
        guard let grant = store.activeConsentGrant,
              store.hasValidSessionConsent(editorialGoal: prompt, actionId: actionId)
        else {
            store.setOutboundState(.blocked(reasons: ["CONSENT_DIGEST_MISMATCH"]))
            return
        }

        relayoutGeneration &+= 1
        let myGen = relayoutGeneration
        isRelayoutRunning = true
        relayoutStatusMessage = fzL("stage.relayout.running")
        let baseURL = store.snapshot.serverBaseURL
        let host = store.normalizedServerHost
        store.setOutboundState(.sending(host: host))

        activeRelayoutTask?.cancel()
        activeRelayoutTask = Task {
            defer {
                if relayoutGeneration == myGen {
                    isRelayoutRunning = false
                    activeRelayoutTask = nil
                }
            }
            do {
                var runId = store.hasActiveVerifiedRemoteSessionForCurrentHost ? store.verifiedRemoteRunId : nil
                var totalSentBytes = 0

                if runId == nil {
                    let payload = store.buildOutboundPrivacyPayload(editorialGoal: prompt, confirmedOverride: true)
                    let streamRes = try await agUiClient.streamCurateRun(
                        baseURLString: baseURL,
                        payload: payload,
                        consentGrant: grant,
                        requireConsentGrant: true
                    )
                    guard !Task.isCancelled, relayoutGeneration == myGen else { return }
                    totalSentBytes += streamRes.audit.structuredPayloadBytes
                    let applied = store.applyEventBatchAtomically(
                        streamRes.events,
                        recordUndo: true,
                        persistAfter: true,
                        expectedRevision: baseRevision
                    )
                    guard applied.committed else {
                        store.setOutboundState(.blocked(reasons: applied.errors))
                        FolioHaptics.notifyError()
                        return
                    }
                    runId = streamRes.runId ?? store.snapshot.activeRunId
                    store.markVerifiedRemoteSession(runId: runId, host: host)
                    store.setOutboundState(.serverConfirmed(host: host, sentBytes: totalSentBytes, frameCount: eligibleCount, at: Date()))
                }

                if let runId {
                    let nextExpectedRevision = store.currentProjectRevision
                    let actionResult = try await agUiClient.sendRelayoutActionWithMetrics(
                        baseURLString: baseURL,
                        runId: runId,
                        threadId: store.snapshot.threadId,
                        surfaceId: store.snapshot.surfaceId,
                        prompt: prompt,
                        userConfirmed: true
                    )
                    guard !Task.isCancelled, relayoutGeneration == myGen else { return }
                    totalSentBytes += actionResult.sentBytes
                    let res = store.applyEventBatchAtomically(
                        actionResult.events,
                        recordUndo: true,
                        persistAfter: true,
                        expectedRevision: nextExpectedRevision
                    )
                    if res.committed {
                        store.setOutboundState(.serverConfirmed(
                            host: host,
                            sentBytes: totalSentBytes,
                            frameCount: eligibleCount,
                            at: Date()
                        ))
                        store.setStatusBanner(fzL("action.remote.relayout_host_done", host))
                        FolioHaptics.notifySuccess()
                        return
                    } else {
                        store.setOutboundState(.blocked(reasons: res.errors))
                        FolioHaptics.notifyError()
                        return
                    }
                }
            } catch is CancellationError {
                return
            } catch let error as AgUiClient.ClientError {
                guard relayoutGeneration == myGen else { return }
                switch error {
                case .privacyFirewallBlocked(let errs):
                    store.setOutboundState(.blocked(reasons: errs))
                default:
                    store.setOutboundState(.unconfirmedTimeout(host: host, reason: error.localizedDescription))
                }
                store.setStatusBanner(fzL("action.remote.host_timeout"))
                FolioHaptics.notifyError()
            } catch {
                guard relayoutGeneration == myGen else { return }
                store.setOutboundState(.unconfirmedTimeout(host: host, reason: error.localizedDescription))
                store.setStatusBanner(fzL("action.remote.host_incomplete"))
                FolioHaptics.notifyError()
            }
        }
    }

    // MARK: - Launch Arguments (For 1:1 Simulator Visual QA across All Required Screens)

    func applyLaunchOverridesIfPresent() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        let explicitModeArg: PublishMode? = {
            if args.contains("--folio-mode=carousel") { return .xiaohongshuCarousel }
            if args.contains("--folio-mode=moments") { return .momentsGrid }
            if args.contains("--folio-mode=zine") { return .longFormZine }
            if args.contains("--folio-mode=artboard") { return .artboardPoster }
            return nil
        }()

        let explicitDialArg: FolioDialTab? = {
            if args.contains("--folio-dial=style") { return .style }
            if args.contains("--folio-dial=film") { return .film }
            if args.contains("--folio-dial=text") { return .text }
            if args.contains("--folio-dial=export") { return .export }
            return nil
        }()

        let explicitPackArg: FolioStylePack? = {
            for a in args where a.hasPrefix("--folio-pack=") {
                let raw = String(a.dropFirst("--folio-pack=".count))
                if let matched = FolioStylePack(rawValue: raw) {
                    return matched
                }
                switch raw {
                case "wongKarWaiDarkroom", "darkroom", "silverScope", "silver_scope": return .silverScope
                case "fujiCover", "kinfolkCottonBook", "colorFieldZine", "warmCotton", "warm_cotton": return .warmCotton
                case "daylightPress", "daylight_press", "daylight": return .daylightPress
                case "atmosphericPlate", "darkroomNoir", "darkroom_noir": return .darkroomNoir
                default: break
                }
            }
            return nil
        }()

        let wantsContactSheet = args.contains("--folio-contact-sheet=1")
        let wantsQuartzDate = args.contains("--folio-quartz-date=1")
        let wantsPrivacySheet = args.contains("--folio-sheet=privacy")
        let wantsMoreLayoutsSheet = args.contains("--folio-sheet=more-layouts")
        let wantsDarkroomAfterImport = args.contains("--folio-open-darkroom=1")
        let wantsFramingDrag = args.contains("--folio-framing=drag")
        let wantsFramingFit = args.contains("--folio-framing=fit")
        let wantsPinClosing = args.contains("--folio-pin-closing=1")
        let wantsC2DemoVideo = args.contains("--folio-demo-c2-video=1")
        let wantsD3FilmShot = args.contains("--folio-d3-film-shot=1")
        let wantsD3TrilogyVideo = args.contains("--folio-demo-d3-trilogy=1")
        let wantsWave2DemoVideo = args.contains("--folio-demo-wave2-video=1")
        let wantsDaylightWall = args.contains("--folio-seed-daylight-wall=1")
        let wantsD1LargeRoll = args.contains("--folio-seed-d1-large-roll=1")
        let wantsPoolSheet = args.contains("--folio-sheet=pool")
        let explicitThemePref: FolioThemePreference? = {
            if args.contains("--folio-theme=light") { return .light }
            if args.contains("--folio-theme=dark") { return .dark }
            return nil
        }()
        if let explicitThemePref {
            store.setThemePreference(explicitThemePref)
        }

        if args.contains("--folio-empty-shelf=1") {
            let existingIds = store.projectSummaries.map(\.projectId)
            for pid in existingIds {
                _ = store.deleteProject(projectId: pid)
            }
            store.openGalleryWall()
        }

        if wantsWave2DemoVideo {
            let allSamples = LocalAssetStore.shared.builtInCuratedSampleTokens()
            var deckItems: [(data: Data, fileExtension: String)] = []
            for (idx, token) in Array(allSamples.prefix(6)).enumerated() {
                guard let url = LocalAssetStore.shared.builtInSampleURL(for: token),
                      let d = try? Data(contentsOf: url)
                else { continue }
                if idx == 2,
                   let wideSpread = Self.makeWideLandscapeJPEGData(from: d, targetSize: CGSize(width: 1600, height: 1000))
                {
                    deckItems.append((wideSpread, "jpg"))
                } else {
                    deckItems.append((d, "jpg"))
                }
            }
            if !deckItems.isEmpty {
                Task {
                    await store.importStreamingPhotoBatch(items: deckItems, createNewProject: true)
                    let projId = await MainActor.run { () -> String in
                        store.setPublishMode(.xiaohongshuCarousel)
                        store.setStylePack(.warmCotton)
                        _ = store.setNarrativeAnchor("暖陶午后")
                        store.setStatusBanner(nil)
                        return store.snapshot.tripId
                    }
                    // Wait for real deck build + cover warm before starting visual choreography
                    try? await Task.sleep(nanoseconds: 2_600_000_000)
                    // 1. Start on Gallery Wall showing floating fading shutter + heavy Songti brand wordmark
                    await MainActor.run {
                        exitToGalleryWall()
                    }
                    try? await Task.sleep(nanoseconds: 2_200_000_000)

                    // 2. Open project into Neutral Light Stage
                    await MainActor.run {
                        lastOpenedGalleryProjectId = projId
                        galleryOrderSnapshotBeforeOpen = store.projectSummaries
                        resetStageTransientState()
                        _ = store.switchToProject(projectId: projId)
                    }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)

                    // 3. Demonstrate one-handed left-edge swipe back to Gallery Wall
                    for step in 1...8 {
                        await MainActor.run {
                            withAnimation(.linear(duration: 0.05)) {
                                stageEdgeBackProgress = CGFloat(step) * 0.055
                            }
                        }
                        try? await Task.sleep(nanoseconds: 50_000_000)
                    }
                    await MainActor.run {
                        stageEdgeBackProgress = 0
                        exitToGalleryWall()
                    }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)

                    // 4. Re-enter stage -> open Single-Row Contact Sheet
                    await MainActor.run {
                        lastOpenedGalleryProjectId = projId
                        galleryOrderSnapshotBeforeOpen = store.projectSummaries
                        resetStageTransientState()
                        _ = store.switchToProject(projectId: projId)
                    }
                    try? await Task.sleep(nanoseconds: 1_600_000_000)
                    await MainActor.run {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                            isShowingContactSheet = true
                        }
                    }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)

                    // 5. Open Seamless Flip Preview -> step through Cross-Spread 3 Anchors (Left -> Seam -> Right)
                    await MainActor.run {
                        flipPreviewRequestToken = UUID()
                    }
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    await MainActor.run {
                        NotificationCenter.default.post(
                            name: DeckSeamlessFlipPreviewView.debugScrollToTargetNotification,
                            object: nil,
                            userInfo: ["target": "spreadLeft", "animated": true]
                        )
                    }
                    try? await Task.sleep(nanoseconds: 1_300_000_000)
                    await MainActor.run {
                        NotificationCenter.default.post(
                            name: DeckSeamlessFlipPreviewView.debugScrollToTargetNotification,
                            object: nil,
                            userInfo: ["target": "spreadSeam", "animated": true]
                        )
                    }
                    try? await Task.sleep(nanoseconds: 1_400_000_000)
                    await MainActor.run {
                        NotificationCenter.default.post(
                            name: DeckSeamlessFlipPreviewView.debugScrollToTargetNotification,
                            object: nil,
                            userInfo: ["target": "spreadRight", "animated": true]
                        )
                    }
                    try? await Task.sleep(nanoseconds: 1_300_000_000)

                    // 6. Enter Whole-Spread Panoramic Mode (clearly showing right terracotta "暖陶。" wing)
                    await MainActor.run {
                        NotificationCenter.default.post(
                            name: DeckSeamlessFlipPreviewView.debugScrollToTargetNotification,
                            object: nil,
                            userInfo: ["mode": "panorama"]
                        )
                    }
                    try? await Task.sleep(nanoseconds: 2_100_000_000)

                    // 7. Close Flip Preview cleanly back to Contact Sheet
                    await MainActor.run {
                        NotificationCenter.default.post(
                            name: Notification.Name("FolioZeroDebugToggleSeamlessFlip"),
                            object: nil,
                            userInfo: ["open": false]
                        )
                    }
                }
            }
            return
        }

        if wantsD3FilmShot {
            let allSamples = LocalAssetStore.shared.builtInCuratedSampleTokens()
            let items: [(data: Data, fileExtension: String)] = Array(allSamples.prefix(4)).compactMap { tok in
                guard let url = LocalAssetStore.shared.builtInSampleURL(for: tok),
                      let d = try? Data(contentsOf: url)
                else { return nil }
                return (d, "jpg")
            }
            if !items.isEmpty {
                Task {
                    await store.importStreamingPhotoBatch(items: items, createNewProject: true)
                    await MainActor.run {
                        store.setPublishMode(.artboardPoster)
                        store.setStylePack(explicitPackArg ?? .warmCotton)
                        _ = store.setNarrativeAnchor("晴日街角")
                        store.saveFavoriteFilmSetting(
                            SavedFavoriteFilmSetting(filmLUT: .fz03SilverHalide, intensityPercent: 70)
                        )
                        if let explicitThemePref {
                            store.setThemePreference(explicitThemePref)
                        }
                        store.setStatusBanner(nil)
                        activeDialTab = .film
                    }
                }
            }
            return
        }

        if wantsD3TrilogyVideo {
            let allSamples = LocalAssetStore.shared.builtInCuratedSampleTokens()
            let projectBItems: [(data: Data, fileExtension: String)] = Array(allSamples.dropFirst(4).prefix(4)).compactMap { tok in
                guard let url = LocalAssetStore.shared.builtInSampleURL(for: tok),
                      let d = try? Data(contentsOf: url)
                else { return nil }
                return (d, "jpg")
            }
            let baseTokensA = Array(allSamples.prefix(6))
            var projectAItems: [(data: Data, fileExtension: String)] = []
            for (idx, token) in baseTokensA.enumerated() {
                guard let url = LocalAssetStore.shared.builtInSampleURL(for: token),
                      let data = try? Data(contentsOf: url)
                else { continue }
                if idx == 2, let wideData = Self.makeWideLandscapeJPEGData(from: data, targetSize: CGSize(width: 1600, height: 1000)) {
                    projectAItems.append((wideData, "jpg"))
                } else {
                    projectAItems.append((data, "jpg"))
                }
            }
            if !projectAItems.isEmpty && !projectBItems.isEmpty {
                Task {
                    // Prepare Project B (Kinfolk Cotton Book single poster) in archive first
                    await store.importStreamingPhotoBatch(items: projectBItems, createNewProject: true)
                    let projectBId = await MainActor.run { () -> String in
                        store.setPublishMode(.artboardPoster)
                        store.setStylePack(.warmCotton)
                        _ = store.setNarrativeAnchor("午后微光")
                        store.setStatusBanner(nil)
                        return store.snapshot.tripId
                    }

                    // Prepare Project A (Multi-page deck with seamless cross-spread)
                    await store.importStreamingPhotoBatch(items: projectAItems, createNewProject: true)
                    await MainActor.run {
                        store.clearFavoriteFilmSetting()
                        store.previousFavoriteFilmSettingForUndo = nil
                        store.setPublishMode(.xiaohongshuCarousel)
                        store.setStylePack(.warmCotton)
                        if let first = store.snapshot.eligibleFrames.first {
                            store.pinArtboardHero(assetToken: first.assetToken)
                        }
                        store.setStatusBanner(nil)
                        if let explicitThemePref {
                            store.setThemePreference(explicitThemePref)
                        }
                        isShowingContactSheet = true
                    }

                    // Wait for multi-page deck strict render to settle while Contact Sheet is visible (~2.4s)
                    try? await Task.sleep(nanoseconds: 2_600_000_000)
                    guard !Task.isCancelled else { return }

                    // 2.6–6.0s: Open read-only Seamless Flip Preview -> start on page 1 -> glide across zero-seam cross-spread -> end
                    await MainActor.run {
                        NotificationCenter.default.post(
                            name: Notification.Name("FolioZeroDebugToggleSeamlessFlip"),
                            object: nil,
                            userInfo: ["open": true, "focusSpread": false]
                        )
                    }
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        NotificationCenter.default.post(
                            name: DeckSeamlessFlipPreviewView.debugScrollToTargetNotification,
                            object: nil,
                            userInfo: ["target": "spread"]
                        )
                    }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        NotificationCenter.default.post(
                            name: DeckSeamlessFlipPreviewView.debugScrollToTargetNotification,
                            object: nil,
                            userInfo: ["target": "last"]
                        )
                    }
                    try? await Task.sleep(nanoseconds: 1_100_000_000)
                    guard !Task.isCancelled else { return }

                    // 6.1–9.1s: Close flip -> return to stage -> open Film Dial -> pick Cinema 2383 @ 70% -> save favorite
                    await MainActor.run {
                        NotificationCenter.default.post(
                            name: Notification.Name("FolioZeroDebugToggleSeamlessFlip"),
                            object: nil,
                            userInfo: ["open": false]
                        )
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            isShowingContactSheet = false
                            activeDialTab = .film
                        }
                    }
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        store.setFilmLUTOverride(.fz03SilverHalide)
                        store.setFilmIntensityScale(0.70)
                    }
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        _ = store.saveCurrentFilmAsFavorite()
                    }
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    guard !Task.isCancelled else { return }

                    // 9.1–12.6s: Switch to Project B (Kinfolk poster) -> open Film Dial showing saved favorite -> one-tap Apply!
                    await MainActor.run {
                        _ = store.switchToProject(projectId: projectBId)
                    }
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            activeDialTab = .film
                        }
                    }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        _ = store.applySavedFavoriteFilm()
                    }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard !Task.isCancelled else { return }

                    // 12.6–15.2s: Single-step Undo reverts Project B cleanly back to original Kinfolk tone
                    await MainActor.run {
                        _ = store.undoLastAction()
                    }
                }
            }
            return
        }

        if wantsD1LargeRoll {
            let sampleTokens = LocalAssetStore.shared.builtInCuratedSampleTokens()
            let wantsWallAfter = args.contains("--folio-landing=1")
            Task {
                // Build 50 distinct local JPEG items (unique pixel stamp per item so SHA-256 dedup preserves all 50)
                let baseDatas: [Data] = sampleTokens.compactMap { tok in
                    guard let url = LocalAssetStore.shared.builtInSampleURL(for: tok),
                          let d = try? Data(contentsOf: url)
                    else { return nil }
                    return d
                }
                if baseDatas.isEmpty { return }
                var items: [(data: Data, fileExtension: String)] = []
                items.reserveCapacity(50)
                for idx in 0..<50 {
                    let base = baseDatas[idx % baseDatas.count]
                    let stamped = Self.makeUniqueRollSampleJPEGData(from: base, index: idx) ?? base
                    items.append((stamped, "jpg"))
                }
                await store.importStreamingPhotoBatch(items: items, createNewProject: true)
                await MainActor.run {
                    store.setPublishMode(.xiaohongshuCarousel)
                    store.setStylePack(explicitPackArg ?? .warmCotton)
                    _ = store.setNarrativeAnchor("秋日环城长卷")
                    // Ensure all 50 items are marked eligible & non-culled so exact 50 eligible -> 18 included + 32 replaceable is showcased
                    let baseTime = Date(timeIntervalSince1970: 1_760_000_000)
                    for idx in store.snapshot.frames.indices {
                        store.snapshot.frames[idx].isCulled = false
                        store.snapshot.frames[idx].cullReason = nil
                        store.snapshot.frames[idx].sceneCategory = idx >= 47 ? .nightScene : .daylight
                        let tok = store.snapshot.frames[idx].assetToken
                        var meta = store.snapshot.frameLocalMetadata[tok] ?? FrameLocalMetadata()
                        meta.cullReasonTag = nil
                        meta.hasReliableCaptureTime = true
                        meta.capturedTimestamp = baseTime.addingTimeInterval(Double(idx) * 600.0).timeIntervalSince1970
                        store.snapshot.frameLocalMetadata[tok] = meta
                    }
                    let segOrder = RealPhotoArtboardEngine.selectInitialSegmentedCarouselOrder(
                        eligibleFrames: store.snapshot.eligibleFrames,
                        localMetadata: store.snapshot.frameLocalMetadata
                    )
                    store.snapshot.activeCarouselOrder = segOrder
                    store.snapshot.projectRevision &+= 1
                    store.persistToDisk()
                    store.setStatusBanner(nil)
                    if let explicitThemePref { store.setThemePreference(explicitThemePref) }
                    if wantsWallAfter {
                        store.openGalleryWall()
                    } else if wantsPoolSheet {
                        showUnselectedPoolSheet = true
                    }
                }
            }
            return
        }

        if wantsDaylightWall {
            let allTokens = LocalAssetStore.shared.builtInCuratedSampleTokens()
            let batches: [(tokens: [String], pack: FolioStylePack, mode: PublishMode)] = [
                (Array(allTokens.prefix(4)), .warmCotton, .artboardPoster),
                (Array(allTokens.prefix(6)), .warmCotton, .xiaohongshuCarousel),
                (Array(allTokens.dropFirst(1).prefix(3)), .darkroomNoir, .artboardPoster),
            ]
            Task {
                for batch in batches {
                    let items: [(data: Data, fileExtension: String)] = batch.tokens.compactMap { tok in
                        guard let url = LocalAssetStore.shared.builtInSampleURL(for: tok),
                              let data = try? Data(contentsOf: url)
                        else { return nil }
                        return (data, "jpg")
                    }
                    guard !items.isEmpty else { continue }
                    await store.importStreamingPhotoBatch(items: items, createNewProject: true)
                    await MainActor.run {
                        store.setPublishMode(batch.mode)
                        store.setStylePack(batch.pack)
                        // Simulate daylight no-EXIF photos so Gallery Wall proves zero「夜色 / 墨夜」fallback
                        for idx in store.snapshot.frames.indices {
                            store.snapshot.frames[idx].sceneCategory = .daylight
                            let tok = store.snapshot.frames[idx].assetToken
                            var meta = store.snapshot.frameLocalMetadata[tok] ?? FrameLocalMetadata()
                            meta.hasReliableCaptureTime = false
                            meta.capturedTimestamp = nil
                            store.snapshot.frameLocalMetadata[tok] = meta
                        }
                        store.persistToDisk()
                        store.setStatusBanner(nil)
                    }
                }
                await MainActor.run {
                    if let explicitThemePref { store.setThemePreference(explicitThemePref) }
                    store.openGalleryWall()
                }
            }
            return
        }

        if wantsC2DemoVideo {
            let allSamples = LocalAssetStore.shared.builtInCuratedSampleTokens()
            let baseTokens = Array(allSamples.prefix(6))
            var items: [(data: Data, fileExtension: String)] = []
            for (idx, token) in baseTokens.enumerated() {
                guard let url = LocalAssetStore.shared.builtInSampleURL(for: token),
                      let data = try? Data(contentsOf: url)
                else { continue }
                // Make frame 2 a genuine 16:10 wide landscape (1600x1000) so OfflineArtboardDeckEngine builds a seamless cross-spread!
                if idx == 2, let wideData = Self.makeWideLandscapeJPEGData(from: data, targetSize: CGSize(width: 1600, height: 1000)) {
                    items.append((wideData, "jpg"))
                } else if idx == 0, let wideHeroData = Self.makeWideLandscapeJPEGData(from: data, targetSize: CGSize(width: 1500, height: 1000)) {
                    items.append((wideHeroData, "jpg"))
                } else {
                    items.append((data, "jpg"))
                }
            }
            if !items.isEmpty {
                Task {
                    await store.importStreamingPhotoBatch(items: items, createNewProject: true)
                    await MainActor.run {
                        store.setPublishMode(.xiaohongshuCarousel)
                        store.setStylePack(.warmCotton)
                        if let first = store.snapshot.eligibleFrames.first {
                            store.pinArtboardHero(assetToken: first.assetToken)
                        }
                        store.setStatusBanner(nil)
                        if let explicitThemePref { store.setThemePreference(explicitThemePref) }
                    }

                    // 0.0–2.4s: Stage cover lands cleanly
                    try? await Task.sleep(nanoseconds: 2_400_000_000)
                    guard !Task.isCancelled else { return }

                    // 2.4–4.8s: Select cover photo -> copper frame -> enter framing mode & shift focus left
                    await MainActor.run {
                        if let hero = store.snapshot.coverAssetToken ?? store.snapshot.eligibleFrames.first?.assetToken {
                            withAnimation(.easeOut(duration: 0.22)) {
                                selectedAssetToken = hero
                                isFramingSelectedPhoto = true
                            }
                            store.setPhotoFraming(.customFocus(x: 0.16, y: 0.44), forAssetToken: hero)
                        }
                    }
                    try? await Task.sleep(nanoseconds: 2_300_000_000)
                    guard !Task.isCancelled else { return }

                    // 4.8–7.2s: Toggle「保全图」for uncropped paper-margin framing
                    await MainActor.run {
                        if let hero = selectedAssetToken {
                            store.setPhotoFraming(.fitWhole, forAssetToken: hero)
                        }
                    }
                    try? await Task.sleep(nanoseconds: 2_300_000_000)
                    guard !Task.isCancelled else { return }

                    // 7.2–10.0s: Finish framing -> open Contact Sheet showing full-width paired Cross-Spread + Cover/Closing badges
                    await MainActor.run {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            isFramingSelectedPhoto = false
                            selectedAssetToken = nil
                            isShowingContactSheet = true
                        }
                    }
                    try? await Task.sleep(nanoseconds: 2_600_000_000)
                    guard !Task.isCancelled else { return }

                    // 10.0–12.0s: Pin a chosen interior photo as Closing page (尾页)
                    await MainActor.run {
                        if store.snapshot.eligibleFrames.count >= 5 {
                            let targetClosing = store.snapshot.eligibleFrames[4].assetToken
                            store.setClosingAsset(assetToken: targetClosing)
                        }
                    }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard !Task.isCancelled else { return }

                    // 12.0–13.6s: One-tap Undo reverts closing pin cleanly
                    await MainActor.run {
                        _ = store.undoLastAction()
                    }
                    try? await Task.sleep(nanoseconds: 1_600_000_000)
                    guard !Task.isCancelled else { return }

                    // 13.6–16.0s: Return to stage & open Export dial confirming exact page count parity
                    await MainActor.run {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            isShowingContactSheet = false
                            activeDialTab = .export
                        }
                    }
                }
            }
            return
        }

        for arg in args {
            if arg == "--folio-landing=1" {
                store.openGalleryWall()
            } else if arg == "--folio-seed-wall=1" {
                // Seed 3 authentic local rolls onto the Gallery Wall for dual-mode visual QA
                if store.projectSummaries.count < 3 {
                    let allTokens = LocalAssetStore.shared.builtInCuratedSampleTokens()
                    let batches: [(title: String, tokens: [String], pack: FolioStylePack)] = FolioL10n.isEnglish
                        ? [
                            ("Rainy Night Tram", Array(allTokens.suffix(3)), .silverScope),
                            ("Kyoto Six Frames", Array(allTokens.prefix(6)), .warmCotton),
                            ("Afternoon Sun", Array(allTokens.prefix(4)), .darkroomNoir),
                        ]
                        : [
                            ("雨夜电车", Array(allTokens.suffix(3)), .silverScope),
                            ("京都六帧", Array(allTokens.prefix(6)), .warmCotton),
                            ("午后斜阳", Array(allTokens.prefix(4)), .darkroomNoir),
                        ]
                    Task {
                        for batch in batches {
                            let items: [(data: Data, fileExtension: String)] = batch.tokens.compactMap { tok in
                                guard let url = LocalAssetStore.shared.builtInSampleURL(for: tok),
                                      let data = try? Data(contentsOf: url)
                                else { return nil }
                                return (data, "jpg")
                            }
                            guard !items.isEmpty else { continue }
                            await store.importStreamingPhotoBatch(items: items, createNewProject: true)
                            await MainActor.run {
                                store.setStylePack(batch.pack)
                                _ = store.setNarrativeAnchor(batch.title)
                                store.setStatusBanner(nil)
                            }
                        }
                        await MainActor.run {
                            store.openGalleryWall()
                        }
                    }
                } else {
                    store.openGalleryWall()
                }
            } else if arg == "--folio-showcase=concrete" {
                store.openReadOnlyDemoShowcase(kind: .concreteAndSun)
            } else if arg == "--folio-showcase=cinema" {
                store.openReadOnlyDemoShowcase(kind: .rainyNightCinema)
                if let pack = explicitPackArg {
                    store.setStylePack(pack)
                }
                if wantsQuartzDate {
                    store.setQuartzDateImprintEnabled(true)
                }
                if let dial = explicitDialArg {
                    activeDialTab = dial
                }
            } else if arg == "--folio-showcase=kyoto" {
                store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk)
            } else if arg == "--folio-demo=1" {
                store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk)
            } else if arg == "--folio-real-artboard=1" {
                let targetCount = (explicitModeArg == .xiaohongshuCarousel || wantsContactSheet) ? 6 : 4
                let allSamples = LocalAssetStore.shared.builtInCuratedSampleTokens()
                let sampleTokens: [String] = (explicitPackArg == .silverScope && targetCount == 4)
                    ? Array(allSamples.suffix(3))
                    : Array(allSamples.prefix(targetCount))
                var items: [(data: Data, fileExtension: String)] = []
                for (idx, token) in sampleTokens.enumerated() {
                    guard let url = LocalAssetStore.shared.builtInSampleURL(for: token),
                          let data = try? Data(contentsOf: url)
                    else { continue }
                    if (wantsFramingDrag || wantsFramingFit) && idx == 0,
                       let wideData = Self.makeWideLandscapeJPEGData(from: data, targetSize: CGSize(width: 1600, height: 1000))
                    {
                        items.append((wideData, "jpg"))
                        continue
                    }
                    if (wantsContactSheet || explicitModeArg == .xiaohongshuCarousel) && idx == 2,
                       let wideSpread = Self.makeWideLandscapeJPEGData(from: data, targetSize: CGSize(width: 1600, height: 1000))
                    {
                        items.append((wideSpread, "jpg"))
                        continue
                    }
                    items.append((data, "jpg"))
                }
                if !items.isEmpty {
                    let targetMode: PublishMode = explicitModeArg ?? (targetCount >= 5 ? .xiaohongshuCarousel : .artboardPoster)
                    let targetPack = explicitPackArg ?? .warmCotton
                    Task {
                        await store.importStreamingPhotoBatch(items: items, createNewProject: true)
                        await MainActor.run {
                            store.setPublishMode(targetMode)
                            store.setStylePack(targetPack)
                            if wantsQuartzDate {
                                // Ensure reliable EXIF timestamp on sample frames when testing quartz imprint
                                let sampleDate = Calendar.current.date(from: DateComponents(year: 2026, month: 5, day: 14, hour: 21, minute: 18)) ?? Date()
                                for f in store.snapshot.eligibleFrames {
                                    var m = store.snapshot.frameLocalMetadata[f.assetToken] ?? FrameLocalMetadata()
                                    m.capturedTimestamp = sampleDate.timeIntervalSince1970
                                    m.hasReliableCaptureTime = true
                                    store.snapshot.frameLocalMetadata[f.assetToken] = m
                                }
                                store.setQuartzDateImprintEnabled(true)
                            }
                            if let first = store.snapshot.eligibleFrames.first {
                                store.pinArtboardHero(assetToken: first.assetToken)
                                store.setArtboardNote(FolioL10n.isEnglish ? "After a brief afternoon rain" : "午后刚下过一阵小雨", forAssetToken: first.assetToken)
                            }
                            if wantsPinClosing, store.snapshot.eligibleFrames.count >= 4 {
                                let closingCandidate = store.snapshot.eligibleFrames[store.snapshot.eligibleFrames.count - 2]
                                store.setClosingAsset(assetToken: closingCandidate.assetToken)
                            }
                            if let explicitThemePref {
                                store.setThemePreference(explicitThemePref)
                            }
                            store.setStatusBanner(nil)
                            if wantsContactSheet {
                                isShowingContactSheet = true
                            }
                            if wantsFramingDrag || wantsFramingFit,
                               let targetToken = store.snapshot.coverAssetToken ?? store.snapshot.eligibleFrames.first?.assetToken
                            {
                                selectedAssetToken = targetToken
                                if wantsFramingFit {
                                    store.setPhotoFraming(.fitWhole, forAssetToken: targetToken, recordUndo: false)
                                } else {
                                    store.setPhotoFraming(.customFocus(x: 0.24, y: 0.42), forAssetToken: targetToken, recordUndo: false)
                                }
                                isFramingSelectedPhoto = true
                            }
                            if let dial = explicitDialArg {
                                activeDialTab = dial
                            }
                            if args.contains("--folio-qa-saved-export=1") {
                                Task { @MainActor in
                                    try? await Task.sleep(nanoseconds: 1_800_000_000)
                                    let binding = store.currentExportBindingKey
                                    let count: Int = {
                                        if targetMode == .xiaohongshuCarousel {
                                            if let resolved = resolvedCurrentMultiPageTotal, resolved > 0 {
                                                return resolved
                                            }
                                            return max(5, store.snapshot.eligibleFrames.count)
                                        }
                                        return 1
                                    }()
                                    let dummyURL = FileManager.default.temporaryDirectory.appendingPathComponent("fz-qa-saved.jpg")
                                    if !FileManager.default.fileExists(atPath: dummyURL.path) {
                                        FileManager.default.createFile(atPath: dummyURL.path, contents: Data([0xFF, 0xD8, 0xFF, 0xD9]))
                                    }
                                    store.markExportSavedToPhotos(
                                        mode: targetMode,
                                        fileURLs: [dummyURL],
                                        count: count,
                                        expectedBinding: binding
                                    )
                                    activeDialTab = .export
                                    showCompletionCard = true
                                }
                            }
                            if args.contains("--folio-qa-export-progress=1") {
                                Task { @MainActor in
                                    try? await Task.sleep(nanoseconds: 1_800_000_000)
                                    beginExportProgress(message: fzL("action.export.reel_pct", 64), initialProgress: 0.64)
                                    isExportProgressRailVisible = true
                                }
                            }
                            if let previewModeArg = args.first(where: { $0.hasPrefix("--folio-qa-export-preview=") }) {
                                let previewKind = String(previewModeArg.dropFirst("--folio-qa-export-preview=".count))
                                let followUpAction = args.first(where: { $0.hasPrefix("--folio-qa-preview-action=") })
                                    .map { String($0.dropFirst("--folio-qa-preview-action=".count)) }
                                Task { @MainActor in
                                    for _ in 0..<80 {
                                        if deckStageCache.buffer.projectId == store.snapshot.tripId,
                                           deckStageCache.buffer.hasCommittedDeck,
                                           !deckStageCache.buffer.isRefreshingInBackground
                                        {
                                            break
                                        }
                                        try? await Task.sleep(nanoseconds: 150_000_000)
                                    }
                                    try? await Task.sleep(nanoseconds: 300_000_000)
                                    activeDialTab = .export
                                    try? await Task.sleep(nanoseconds: 300_000_000)
                                    switch previewKind {
                                    case "video":
                                        triggerRevealVideoExport()
                                    case "spread":
                                        handleDialDirectShareTap(deckShareMode: .spreadMerged)
                                    case "pdf":
                                        triggerPrintPDFExport()
                                    case "mockup":
                                        triggerDesktopMockupExport()
                                    default:
                                        break
                                    }
                                    if let followUpAction, !followUpAction.isEmpty {
                                        for _ in 0..<120 {
                                            if activeExportPreview != nil { break }
                                            try? await Task.sleep(nanoseconds: 150_000_000)
                                        }
                                        try? await Task.sleep(nanoseconds: 900_000_000)
                                        NotificationCenter.default.post(
                                            name: FolioExportPreviewStageView.debugActionNotification,
                                            object: nil,
                                            userInfo: ["action": followUpAction]
                                        )
                                    }
                                }
                            }
                            if let blendArg = args.first(where: { $0.hasPrefix("--folio-qa-film-blend=") }),
                               let val = Double(blendArg.dropFirst("--folio-qa-film-blend=".count))
                            {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                                    liveFilmBlendIntensity = min(1.0, max(0.0, val))
                                }
                            }
                            if args.contains("--folio-qa-flip-scrub=1") || args.contains("--folio-qa-flip-zoom=1") {
                                let wantsZoom = args.contains("--folio-qa-flip-zoom=1")
                                Task { @MainActor in
                                    for _ in 0..<80 {
                                        if deckStageCache.buffer.projectId == store.snapshot.tripId,
                                           deckStageCache.buffer.hasCommittedDeck,
                                           !deckStageCache.buffer.isRefreshingInBackground
                                        {
                                            break
                                        }
                                        try? await Task.sleep(nanoseconds: 150_000_000)
                                    }
                                    try? await Task.sleep(nanoseconds: 350_000_000)
                                    NotificationCenter.default.post(
                                        name: Notification.Name("FolioZeroDebugToggleSeamlessFlip"),
                                        object: nil,
                                        userInfo: ["open": true, "focusSpread": true]
                                    )
                                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                                    NotificationCenter.default.post(
                                        name: Notification.Name("FolioZeroDebugSeamlessFlipScrollToTarget"),
                                        object: nil,
                                        userInfo: wantsZoom
                                            ? ["mode": "zoom", "scale": CGFloat(2.1)]
                                            : ["mode": "scrub"]
                                    )
                                }
                            }
                            if wantsPrivacySheet {
                                showPrivacySheet = true
                            } else if wantsMoreLayoutsSheet {
                                showMoreLayoutsSheet = true
                            } else if wantsDarkroomAfterImport,
                                      let token = store.snapshot.coverAssetToken ?? store.snapshot.eligibleFrames.first?.assetToken
                            {
                                fineTuneTarget = FineTuneTargetItem(id: token, applyToGroupByDefault: true)
                            }
                        }
                    }
                }
            } else if arg == "--folio-mode=artboard" {
                if store.isViewingEmptyLanding && !args.contains("--folio-real-artboard=1") {
                    store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk)
                }
                store.setPublishMode(.artboardPoster)
            } else if arg == "--folio-mode=moments" {
                if store.isViewingEmptyLanding && !args.contains("--folio-real-artboard=1") {
                    store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk)
                }
                store.setPublishMode(.momentsGrid)
            } else if arg == "--folio-mode=carousel" {
                if store.isViewingEmptyLanding && !args.contains("--folio-real-artboard=1") {
                    store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk)
                }
                store.setPublishMode(.xiaohongshuCarousel)
            } else if arg == "--folio-mode=zine" {
                if store.isViewingEmptyLanding && !args.contains("--folio-real-artboard=1") {
                    store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk)
                }
                store.setPublishMode(.longFormZine)
            } else if arg == "--folio-theme=dark" {
                store.setThemePreference(.dark)
            } else if arg == "--folio-theme=light" {
                store.setThemePreference(.light)
            } else if arg == "--folio-open-first-project=1" {
                if let firstId = store.projectSummaries.first?.projectId {
                    _ = store.switchToProject(projectId: firstId)
                }
            } else if arg == "--folio-dial=style" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    activeDialTab = .style
                }
            } else if arg == "--folio-dial=film" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    activeDialTab = .film
                }
            } else if arg == "--folio-dial=text" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    activeDialTab = .text
                }
            } else if arg == "--folio-dial=export" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    activeDialTab = .export
                }
            } else if arg == "--folio-select-slot=0" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk) }
                if let firstToken = store.snapshot.plannedMomentsCells().first?.frame.assetToken {
                    selectedAssetToken = firstToken
                }
            } else if arg == "--folio-open-projects=1" {
                showProjectsSheet = true
            } else if arg == "--folio-sheet=cull" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk) }
                showUnselectedPoolSheet = true
            } else if arg == "--folio-sheet=privacy" {
                if !args.contains("--folio-real-artboard=1") {
                    showPrivacySheet = true
                }
            } else if arg == "--folio-sheet=rec-explainer" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    showRecommendationExplainerSheet = true
                }
            } else if arg == "--folio-sheet=honest-sample" {
                if let sample = FolioHonestFirstLaunchSample.flagshipSamples.first {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        activeHonestSampleUsesNativeZoom = false
                        activeHonestSample = sample
                    }
                }
            } else if arg == "--folio-sheet=custom-compose" {
                if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    showCustomComposeSheet = true
                }
            } else if arg == "--folio-streaming-preview=1" {
                let sampleTokens = [
                    "asset://kyoto_citywalk_01/museum_concrete_sky",
                    "asset://kyoto_citywalk_01/kyoto_alley_hero",
                    "asset://kyoto_citywalk_01/cafe_travertine_sun",
                    "asset://kyoto_citywalk_01/riverside_portrait",
                ]
                let slots: [StreamingPreviewSlot] = sampleTokens.enumerated().map { idx, token in
                    StreamingPreviewSlot(
                        index: idx,
                        previewImage: LocalAssetStore.shared.loadDownsampledCGImage(for: token, tier: .analysis),
                        isFromFastLocalThumbnail: true,
                        registeredToken: token
                    )
                }
                store.streamingImportPreview = StreamingImportPreviewState(
                    epoch: 999,
                    totalCount: 50,
                    targetTripId: store.snapshot.tripId,
                    isCreatingNewProject: true,
                    loadedCount: 8,
                    analyzedCount: 0,
                    analyzableTotal: 50,
                    firstArrivedIndex: 0,
                    slots: slots,
                    phase: .loading
                )
            } else if arg == "--folio-sheet=more-layouts" {
                if !args.contains("--folio-real-artboard=1") {
                    if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk) }
                    showMoreLayoutsSheet = true
                }
            } else if arg.hasPrefix("--folio-preview-toast=") {
                let msg = String(arg.dropFirst("--folio-preview-toast=".count))
                if !msg.isEmpty {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                        toastDismissTask?.cancel()
                        toastMessage = msg
                    }
                }
            } else if arg == "--folio-open-darkroom=1" {
                if !args.contains("--folio-real-artboard=1") {
                    if store.isViewingEmptyLanding { store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk) }
                    if let token = store.snapshot.coverAssetToken ?? store.snapshot.eligibleFrames.first?.assetToken {
                        fineTuneTarget = FineTuneTargetItem(id: token, applyToGroupByDefault: true)
                    }
                }
            } else if arg.hasPrefix("--folio-qa-unseal-progress=") {
                if let val = Double(arg.dropFirst("--folio-qa-unseal-progress=".count)) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        NotificationCenter.default.post(
                            name: Notification.Name("FolioZeroDebugDriveUnsealTear"),
                            object: nil,
                            userInfo: ["progress": CGFloat(val)]
                        )
                    }
                }
            } else if arg == "--folio-qa-unseal-hold=1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    NotificationCenter.default.post(
                        name: Notification.Name("FolioZeroDebugDriveUnsealTear"),
                        object: nil,
                        userInfo: ["holdUnsealing": true]
                    )
                }
            } else if arg.hasPrefix("--folio-motion-script=") {
                let scriptName = String(arg.dropFirst("--folio-motion-script=".count))
                if scriptName == "ux_unseal_live" {
                    store.openGalleryWall()
                    Task { @MainActor in
                        for _ in 0..<40 {
                            if !recommendationController.cards.isEmpty { break }
                            try? await Task.sleep(nanoseconds: 150_000_000)
                        }
                        try? await Task.sleep(nanoseconds: 900_000_000)
                        for step in [CGFloat(0.22), CGFloat(0.48), CGFloat(0.66), CGFloat(0.88)] {
                            NotificationCenter.default.post(
                                name: Notification.Name("FolioZeroDebugDriveUnsealTear"),
                                object: nil,
                                userInfo: ["progress": step]
                            )
                            try? await Task.sleep(nanoseconds: 280_000_000)
                        }
                        NotificationCenter.default.post(
                            name: Notification.Name("FolioZeroDebugDriveUnsealTear"),
                            object: nil,
                            userInfo: ["commit": true]
                        )
                        try? await Task.sleep(nanoseconds: 2_200_000_000)
                        activeDialTab = .film
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        for val in [0.0, 0.35, 0.70, 1.0] {
                            liveFilmBlendIntensity = val
                            try? await Task.sleep(nanoseconds: 220_000_000)
                        }
                        liveFilmBlendIntensity = nil
                        store.setFilmIntensityScale(0.85)
                    }
                    continue
                }
                if store.isViewingEmptyLanding || store.isViewingGalleryWall {
                    store.openReadOnlyDemoShowcase(kind: .kyotoFullWalk)
                }
                if scriptName == "inline_footnote_keyboard" {
                    store.setPublishMode(.artboardPoster)
                } else {
                    store.setPublishMode(.xiaohongshuCarousel)
                }
                Task { @MainActor in
                    if scriptName != "inline_footnote_keyboard" {
                        // Deterministically wait until initial cold-start deck finishes rendering before starting choreography
                        for _ in 0..<80 {
                            if deckStageCache.buffer.projectId == store.snapshot.tripId,
                               deckStageCache.buffer.hasCommittedDeck,
                               !deckStageCache.buffer.isRefreshingInBackground
                            {
                                break
                            }
                            try? await Task.sleep(nanoseconds: 150_000_000)
                        }
                    } else {
                        // Deterministically wait until initial artboard poster finishes rendering onto stage
                        // so video recording probe and inline keyboard choreography stay synchronized.
                        for _ in 0..<120 {
                            if !activeIncludedTokens.isEmpty {
                                break
                            }
                            try? await Task.sleep(nanoseconds: 150_000_000)
                        }
                        try? await Task.sleep(nanoseconds: 600_000_000)
                    }
                    if scriptName == "contact_sheet_pin" {
                        isShowingContactSheet = true
                    }
                    // Hold steady baseline briefly so video recorder catches clean pre-transition frames
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    switch scriptName {
                    case "swipe_and_pack":
                        NotificationCenter.default.post(
                            name: Notification.Name("FolioZeroDebugStepDeckPage"),
                            object: nil,
                            userInfo: ["delta": 1]
                        )
                        try? await Task.sleep(nanoseconds: 650_000_000)
                        NotificationCenter.default.post(
                            name: Notification.Name("FolioZeroDebugStepDeckPage"),
                            object: nil,
                            userInfo: ["delta": 1]
                        )
                        try? await Task.sleep(nanoseconds: 650_000_000)
                        store.setStylePack(.darkroomNoir)
                        try? await Task.sleep(nanoseconds: 1_600_000_000)
                        store.setStylePack(.silverScope)
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        NotificationCenter.default.post(
                            name: Notification.Name("FolioZeroDebugStepDeckPage"),
                            object: nil,
                            userInfo: ["delta": -1]
                        )
                    case "contact_sheet_pin":
                        let frames = store.snapshot.eligibleFrames
                        if frames.count >= 4 {
                            store.pinArtboardHero(assetToken: frames[2].assetToken)
                            try? await Task.sleep(nanoseconds: 1_800_000_000)
                            store.setClosingAsset(assetToken: frames[3].assetToken)
                            try? await Task.sleep(nanoseconds: 1_800_000_000)
                            store.unpinArtboardHero()
                        }
                    case "mode_roundtrip":
                        requestPublishModeSwitch(to: .artboardPoster)
                        try? await Task.sleep(nanoseconds: 900_000_000)
                        requestPublishModeSwitch(to: .xiaohongshuCarousel)
                        try? await Task.sleep(nanoseconds: 900_000_000)
                        requestPublishModeSwitch(to: .momentsGrid)
                        try? await Task.sleep(nanoseconds: 900_000_000)
                        requestPublishModeSwitch(to: .xiaohongshuCarousel)
                        try? await Task.sleep(nanoseconds: 900_000_000)
                        requestPublishModeSwitch(to: .longFormZine)
                        try? await Task.sleep(nanoseconds: 900_000_000)
                        requestPublishModeSwitch(to: .xiaohongshuCarousel)
                    case "inline_footnote_keyboard":
                        activeDialTab = .text
                        try? await Task.sleep(nanoseconds: 700_000_000)
                        inlineTextDraft = store.snapshot.resolvedArtboardDraft().customFootNote ?? ""
                        inlineTextSlot = .footNote
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        inlineTextDraft = "京都 · 冬日午后落款"
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        commitInlineDialText(slot: .footNote, rawText: inlineTextDraft)
                        inlineTextSlot = nil
                    default:
                        break
                    }
                }
            }
        }
        #endif
    }

    func presentToast(_ message: String) {
        toastDismissTask?.cancel()
        withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.28, dampingFraction: 0.85)) {
            toastMessage = message
        }
        toastDismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                toastMessage = nil
            }
        }
    }
}

// MARK: - Shared PhotoKit Add-Only Batch Save Helper (Monotonic +1s CreationDate Ordering)

@MainActor
enum BatchPhotoKitSaver {
    private static let writeTimeoutSeconds: TimeInterval = 25.0

    private final class OneShotGate: @unchecked Sendable {
        private let lock = NSLock()
        private var fired = false

        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !fired else { return false }
            fired = true
            return true
        }
    }

    static func save(
        fileURLs: [URL],
        onDenied: @escaping () -> Void,
        onRestricted: @escaping (String) -> Void,
        onCommitSubmitted: (() -> Void)? = nil,
        onRealPhotoKitOutcome: ((Result<Int, Error>) -> Void)? = nil,
        onComplete: @escaping (Result<Int, Error>) -> Void
    ) {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        switch status {
        case .authorized, .limited:
            writeBatch(
                fileURLs: fileURLs,
                onCommitSubmitted: onCommitSubmitted,
                onRealPhotoKitOutcome: onRealPhotoKitOutcome,
                onComplete: onComplete
            )
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { next in
                Task { @MainActor in
                    if next == .authorized || next == .limited {
                        writeBatch(
                            fileURLs: fileURLs,
                            onCommitSubmitted: onCommitSubmitted,
                            onRealPhotoKitOutcome: onRealPhotoKitOutcome,
                            onComplete: onComplete
                        )
                    } else if next == .restricted {
                        onRestricted(fzL("export.perm.restricted_save"))
                    } else {
                        onDenied()
                    }
                }
            }
        case .denied:
            onDenied()
        case .restricted:
            onRestricted(fzL("export.perm.restricted_save"))
        @unknown default:
            onComplete(.failure(NSError(domain: "FolioZero", code: 2, userInfo: [
                NSLocalizedDescriptionKey: fzL("export.perm.cannot_write_below"),
            ])))
        }
    }

    static func writeBatch(
        fileURLs: [URL],
        onCommitSubmitted: (() -> Void)? = nil,
        onRealPhotoKitOutcome: ((Result<Int, Error>) -> Void)? = nil,
        onComplete: @escaping (Result<Int, Error>) -> Void
    ) {
        onCommitSubmitted?()
        let baseDate = Date()
        var createdLocalIds: [String] = []
        let gate = OneShotGate()
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + writeTimeoutSeconds)
        timer.setEventHandler {
            timer.cancel()
            guard gate.claim() else { return }
            Task { @MainActor in
                onComplete(.failure(NSError(domain: "FolioZero", code: 30, userInfo: [
                    NSLocalizedDescriptionKey: fzL("export.perm.timeout_photo"),
                ])))
            }
        }
        timer.resume()

        PHPhotoLibrary.shared().performChanges({
            for (idx, url) in fileURLs.enumerated() {
                let req = PHAssetCreationRequest.forAsset()
                // Increment creationDate by +1s per slide/tile so Photos Recents keeps exact 1 -> N reading order
                req.creationDate = baseDate.addingTimeInterval(Double(idx))
                req.addResource(with: .photo, fileURL: url, options: nil)
                if let placeholderId = req.placeholderForCreatedAsset?.localIdentifier {
                    createdLocalIds.append(placeholderId)
                }
            }
        }) { success, error in
            timer.cancel()
            let capturedIds = createdLocalIds
            let realResult: Result<Int, Error> = success
                ? .success(fileURLs.count)
                : .failure(error ?? NSError(domain: "FolioZero", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: fzL("export.perm.failed_photo"),
                ]))
            let shouldDeliverUICallback = gate.claim()
            Task { @MainActor in
                if success {
                    // Always record self-exported localIdentifiers even if UI timed out or was cancelled!
                    SelfExportLedger.shared.recordExportedAssetIdentifiers(capturedIds)
                }
                onRealPhotoKitOutcome?(realResult)
                if shouldDeliverUICallback {
                    onComplete(realResult)
                }
            }
        }
    }

    static func saveVideo(
        fileURL: URL,
        onDenied: @escaping () -> Void,
        onRestricted: @escaping (String) -> Void,
        onCommitSubmitted: (() -> Void)? = nil,
        onRealPhotoKitOutcome: ((Result<Void, Error>) -> Void)? = nil,
        onComplete: @escaping (Result<Void, Error>) -> Void
    ) {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        switch status {
        case .authorized, .limited:
            writeVideo(
                fileURL: fileURL,
                onCommitSubmitted: onCommitSubmitted,
                onRealPhotoKitOutcome: onRealPhotoKitOutcome,
                onComplete: onComplete
            )
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { next in
                Task { @MainActor in
                    if next == .authorized || next == .limited {
                        writeVideo(
                            fileURL: fileURL,
                            onCommitSubmitted: onCommitSubmitted,
                            onRealPhotoKitOutcome: onRealPhotoKitOutcome,
                            onComplete: onComplete
                        )
                    } else if next == .restricted {
                        onRestricted(fzL("export.perm.restricted_short"))
                    } else {
                        onDenied()
                    }
                }
            }
        case .denied:
            onDenied()
        case .restricted:
            onRestricted(fzL("export.perm.restricted_short"))
        @unknown default:
            onComplete(.failure(NSError(domain: "FolioZero", code: 4, userInfo: [
                NSLocalizedDescriptionKey: fzL("export.perm.cannot_write"),
            ])))
        }
    }

    private static func writeVideo(
        fileURL: URL,
        onCommitSubmitted: (() -> Void)? = nil,
        onRealPhotoKitOutcome: ((Result<Void, Error>) -> Void)? = nil,
        onComplete: @escaping (Result<Void, Error>) -> Void
    ) {
        onCommitSubmitted?()
        var createdLocalIds: [String] = []
        let gate = OneShotGate()
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + writeTimeoutSeconds)
        timer.setEventHandler {
            timer.cancel()
            guard gate.claim() else { return }
            Task { @MainActor in
                onComplete(.failure(NSError(domain: "FolioZero", code: 31, userInfo: [
                    NSLocalizedDescriptionKey: fzL("export.perm.timeout_video"),
                ])))
            }
        }
        timer.resume()

        PHPhotoLibrary.shared().performChanges({
            let req = PHAssetCreationRequest.forAsset()
            req.creationDate = Date()
            req.addResource(with: .video, fileURL: fileURL, options: nil)
            if let placeholderId = req.placeholderForCreatedAsset?.localIdentifier {
                createdLocalIds.append(placeholderId)
            }
        }) { success, error in
            timer.cancel()
            let capturedIds = createdLocalIds
            let realResult: Result<Void, Error> = success
                ? .success(())
                : .failure(error ?? NSError(domain: "FolioZero", code: 5, userInfo: [
                    NSLocalizedDescriptionKey: fzL("export.perm.failed_video"),
                ]))
            let shouldDeliverUICallback = gate.claim()
            Task { @MainActor in
                if success {
                    SelfExportLedger.shared.recordExportedAssetIdentifiers(capturedIds)
                }
                onRealPhotoKitOutcome?(realResult)
                if shouldDeliverUICallback {
                    onComplete(realResult)
                }
            }
        }
    }
}

// MARK: - Lightweight Interactive First-Frame Streaming Preview Overlay

struct StreamingImportPreviewOverlay: View {
    let preview: StreamingImportPreviewState
    let palette: DarkroomPalette
    let onRequestEvictedImage: (Int) -> Void
    let onCancel: () -> Void

    @State var activeSlotIndex: Int?
    @State var inspectedSlotIndex: Int?
    @State var hasAutoFocusedFirstArrived: Bool = false

    var focusedIndex: Int {
        if let active = activeSlotIndex, active >= 0, active < preview.slots.count {
            return active
        }
        if let first = preview.firstArrivedIndex, first >= 0, first < preview.slots.count {
            return first
        }
        return 0
    }

    var body: some View {
        ZStack {
            palette.canvas
                .ignoresSafeArea()

            VStack(spacing: 14) {
                // Header: Live counter ("已读 x/N · 已分析 y/M") + always-responsive Cancel button
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .compact)
                            Text(preview.progressCounterText)
                                .font(.system(size: 14, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)
                        }
                        Text(preview.phase == .analyzing || preview.phase == .finalizing
                            ? fzL("action.import.auto_picking")
                            : fzL("action.import.browse_ready"))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Button(fzL("common.cancel")) {
                        onCancel()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.copperAccent)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(palette.copperFill)
                    .clipShape(Capsule())
                    .accessibilityLabel(fzL("stage.cancel_import_a11y"))
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)

                // Swipeable interactive preview stage (shows first real 384px photo immediately)
                GeometryReader { geo in
                    let cardWidth = min(geo.size.width - 44, 348)
                    let cardHeight = min(geo.size.height - 16, cardWidth * 1.25)
                    let sidePad = max(20, (geo.size.width - cardWidth) * 0.5)

                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 14) {
                            ForEach(preview.slots) { slot in
                                previewSlotCard(slot: slot, width: cardWidth, height: cardHeight)
                                    .id(slot.index)
                                    .onAppear {
                                        if slot.previewImage == nil && slot.registeredToken != nil {
                                            onRequestEvictedImage(slot.index)
                                        }
                                    }
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.horizontal, sidePad)
                        .padding(.vertical, 6)
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition(id: $activeSlotIndex)
                }

                // Bottom slot filmstrip strip for quick tapping in original picker order
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(preview.slots) { slot in
                            let isCurrent = slot.index == focusedIndex
                            Button {
                                activeSlotIndex = slot.index
                            } label: {
                                ZStack {
                                    if let cg = slot.previewImage {
                                        Image(uiImage: UIImage(cgImage: cg))
                                            .resizable()
                                            .scaledToFill()
                                    } else {
                                        Rectangle()
                                            .fill(palette.surface)
                                            .overlay(
                                                Text("\(slot.index + 1)")
                                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                                    .foregroundStyle(palette.secondaryText)
                                            )
                                    }
                                }
                                .frame(width: 48, height: 48)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(isCurrent ? palette.copperAccent : palette.border, lineWidth: isCurrent ? 2 : 0.75)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 18)
                }
                .frame(height: 54)
                .padding(.bottom, 16)
            }

            // Lightweight tap-to-inspect lightbox
            if let inspectIdx = inspectedSlotIndex,
               inspectIdx >= 0, inspectIdx < preview.slots.count,
               let cg = preview.slots[inspectIdx].previewImage
            {
                ZStack(alignment: .topTrailing) {
                    Color.black.opacity(0.92)
                        .ignoresSafeArea()
                        .onTapGesture { inspectedSlotIndex = nil }

                    Image(uiImage: UIImage(cgImage: cg))
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(18)
                        .onTapGesture { inspectedSlotIndex = nil }

                    Button {
                        inspectedSlotIndex = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(Color.white.opacity(0.88))
                            .padding(20)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .onChange(of: preview.firstArrivedIndex) { _, newFirst in
            if !hasAutoFocusedFirstArrived, let idx = newFirst {
                hasAutoFocusedFirstArrived = true
                activeSlotIndex = idx
            }
        }
    }

    func previewSlotCard(slot: StreamingPreviewSlot, width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let cg = slot.previewImage {
                Image(uiImage: UIImage(cgImage: cg))
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        inspectedSlotIndex = slot.index
                    }
            } else {
                VStack(spacing: 10) {
                    if slot.failed {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(palette.secondaryText)
                        Text(fzL("action.import.slot_failed", slot.index + 1))
                            .font(.system(size: 13))
                            .foregroundStyle(palette.secondaryText)
                    } else {
                        FolioDarkroomDevelopingIndicator(color: palette.copperAccent, style: .standard)
                        Text(fzL("action.import.slot_loading", slot.index + 1))
                            .font(.system(size: 13))
                            .foregroundStyle(palette.secondaryText)
                    }
                }
                .frame(width: width, height: height)
                .background(palette.surface)
            }

            HStack(spacing: 6) {
                Text(String(format: "%02d / %02d", slot.index + 1, preview.totalCount))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.white)
                if slot.deduplicated {
                    Text(fzL("action.import.slot_exists"))
                        .font(FolioType.micro)
                        .foregroundStyle(palette.studioCopperInk)
                } else if slot.previewImage != nil {
                    Text(fzL("action.import.slot_tap"))
                        .font(FolioType.micro)
                        .foregroundStyle(Color.white.opacity(0.8))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.black.opacity(0.55))
            .clipShape(Capsule())
            .padding(12)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.border, lineWidth: 0.75)
        )
    }
}

#if DEBUG
private extension FolioZeroRootView {
    /// Center-crops & resamples a bundled sample JPEG into a crisp wide landscape (e.g. 1600x1000)
    /// for simulator QA verification of in-frame focus drag, fit-whole margins, and seamless cross-spread pairs.
    static func makeWideLandscapeJPEGData(from rawData: Data, targetSize: CGSize) -> Data? {
        guard let img = UIImage(data: rawData), let cg = img.cgImage else { return nil }
        let srcW = CGFloat(cg.width)
        let srcH = CGFloat(cg.height)
        guard srcW > 0, srcH > 0 else { return nil }
        let targetAR = targetSize.width / max(1, targetSize.height)
        let cropRect: CGRect
        if srcW / srcH > targetAR {
            let cw = srcH * targetAR
            cropRect = CGRect(x: (srcW - cw) * 0.5, y: 0, width: cw, height: srcH)
        } else {
            let ch = srcW / targetAR
            cropRect = CGRect(x: 0, y: (srcH - ch) * 0.5, width: srcW, height: ch)
        }
        guard let cropped = cg.cropping(to: cropRect.integral) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            UIImage(cgImage: cropped).draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return rendered.jpegData(compressionQuality: 0.92)
    }

    /// Injects a valid JPEG COM marker after SOI so repeated built-in sample frames get distinct SHA-256 content hashes
    /// during simulator 50-photo large-roll QA without re-encoding or adding external assets.
    static func makeUniqueRollSampleJPEGData(from rawData: Data, index: Int) -> Data? {
        guard rawData.count > 2, rawData[0] == 0xFF, rawData[1] == 0xD8 else { return nil }
        let tag = Data(String(format: "FZ-D1-SAMPLE-%03d", index).utf8)
        let length = UInt16(tag.count + 2)
        var out = Data()
        out.reserveCapacity(rawData.count + tag.count + 4)
        out.append(contentsOf: [0xFF, 0xD8, 0xFF, 0xFE, UInt8(length >> 8), UInt8(length & 0xFF)])
        out.append(tag)
        out.append(rawData.dropFirst(2))
        return out
    }
}
#endif
#endif
