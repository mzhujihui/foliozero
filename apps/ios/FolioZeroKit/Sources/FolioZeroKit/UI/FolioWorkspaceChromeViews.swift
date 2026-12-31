import SwiftUI

#if canImport(UIKit)
import Photos
import PhotosUI
import UIKit

extension FolioZeroRootView {
    // MARK: - State ②: Corrupted Archive Safe Recovery (Preserves Disk File Untouched)

    func corruptedArchiveRecoveryView(message: String, metrics: FolioMetrics) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "doc.badge.exclamationmark")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(palette.copperAccent)
            Text(fzL("stage.corrupted.title"))
                .font(FolioFonts.chapterTitle())
                .foregroundStyle(palette.primaryText)
            Text(message)
                .font(FolioType.label)
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            VStack(spacing: 10) {
                Button {
                    _ = store.retryLoadCorruptedArchive()
                } label: {
                    Text(fzL("stage.corrupted.retry"))
                        .font(FolioType.bodySemibold)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(palette.copperFill)
                        .foregroundStyle(palette.copperAccent)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(palette.copperAccent, lineWidth: 1.0)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    openPhotoPicker(createNewProject: true)
                } label: {
                    Text(fzL("stage.corrupted.new"))
                        .font(FolioType.body)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(palette.ghostButtonBg)
                        .foregroundStyle(palette.primaryText)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, metrics.horizontalMargin)
            Spacer()
        }
    }

    // MARK: - State ③: Full-Screen Gallery Stage + Brushed-Aluminum 4-Tab Darkroom Dial Rail

    func mainWorkspaceView(metrics: FolioMetrics, viewportHeight: CGFloat) -> some View {
        let chromePalette = workspaceChromePalette
        let paperPalette = DarkroomPalette(isDark: currentDNA.paperTheme.isDark)
        let navState = currentNavigationSnapshot
        let canUseLeftEdgeBack = FolioGesturePolicy.canEnableStageLeftEdgeBack(for: navState)
        let leftEdgeStripWidth: CGFloat = {
            switch store.snapshot.publishMode {
            case .artboardPoster, .xiaohongshuCarousel:
                return FolioGesturePolicy.resolvedLeftEdgeStripWidth(realLeftMargin: 16)
            case .momentsGrid, .longFormZine:
                return FolioGesturePolicy.resolvedLeftEdgeStripWidth(realLeftMargin: metrics.horizontalMargin)
            }
        }()
        let stageIdentityToken = "\(store.snapshot.tripId)|r\(store.snapshot.projectRevision)|\(store.snapshot.publishMode.rawValue)"

        return ZStack(alignment: .leading) {
            VStack(spacing: 0) {
                if isShowingContactSheet && store.snapshot.publishMode == .xiaohongshuCarousel {
                    contactSheetUnifiedTopBar(chromePalette: chromePalette, viewportHeight: viewportHeight)
                        .frame(height: FolioChromeLayout.topBarHeight)
                        .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                        .disabled(isImportInProgress)
                        .opacity(isImportInProgress ? 0.42 : 1.0)
                } else {
                    minimalTopBar(metrics: metrics, chromePalette: chromePalette)
                        .frame(height: FolioChromeLayout.topBarHeight)
                        .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                }

                // Conditionally remove demo bar in Contact Sheet or during active streaming import!
                if store.isReadOnlyDemoSession && !isShowingContactSheet && !isImportInProgress {
                    demoShowcaseQuickSwitchRow(chromePalette: chromePalette)
                        .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                        .padding(.bottom, 6)
                }

                // Full-bleed Gallery Stage (Poster & Multi-Page Zine occupy exact remaining stage height with zero scroll clipping)
                Group {
                    if store.streamingImportPreview != nil || store.snapshot.publishMode == .artboardPoster {
                        GeometryReader { stageGeo in
                            RealPhotoArtboardStageView(
                                store: store,
                                deckStageCache: deckStageCache,
                                palette: chromePalette,
                                availableSize: stageGeo.size,
                                selectedAssetToken: $selectedAssetToken,
                                isFramingPhoto: $isFramingSelectedPhoto,
                                highlightedTextTarget: highlightedTextTarget,
                                isComparingOriginal: isComparingOriginal,
                                isFilmDialActive: activeDialTab == .film,
                                liveFilmBlendIntensity: liveFilmBlendIntensity,
                                suppressAmbientGlow: activeDialTab == .film,
                                isDialExpanded: activeDialTab != nil || selectedAssetToken != nil || inlineTextSlot != nil,
                                shutterBounce: exportShutterBounce,
                                hideFooterIndicator: activeDialTab == .export || inlineTextSlot != nil,
                                onTapEditableText: { target, currentText in
                                    handleStageTextTap(target: target, currentText: currentText)
                                },
                                onTapEmptyWall: {
                                    dismissActiveStageOverlay()
                                },
                                onOpenUnselectedPool: {
                                    showUnselectedPoolSheet = true
                                },
                                onUpdateSuggestedTitles: { titles in
                                    activeSuggestedTitles = titles
                                },
                                onUpdatePackThumbnails: { map in
                                    cachedPackThumbnails = map
                                },
                                onUpdateIncludedTokens: { tokens in
                                    activeIncludedTokens = tokens
                                },
                                onCancelStreamingImport: {
                                    cancelAllOngoingImports()
                                }
                            )
                        }
                    } else {
                    switch store.snapshot.publishMode {
                    case .artboardPoster:
                        EmptyView()

                    case .xiaohongshuCarousel:
                        GeometryReader { stageGeo in
                            EditorialCarouselView(
                                store: store,
                                deckStageCache: deckStageCache,
                                palette: chromePalette,
                                metrics: metrics,
                                availableSize: stageGeo.size,
                                selectedAssetToken: $selectedAssetToken,
                                isFramingPhoto: $isFramingSelectedPhoto,
                                showContactSheet: $isShowingContactSheet,
                                flipPreviewRequestToken: $flipPreviewRequestToken,
                                jumpToPageRequest: $jumpToDeckPageRequest,
                                isComparingOriginal: isComparingOriginal,
                                isFilmDialActive: activeDialTab == .film,
                                liveFilmBlendIntensity: liveFilmBlendIntensity,
                                suppressAmbientGlow: activeDialTab == .film,
                                leftEdgeExclusionWidth: leftEdgeStripWidth,
                                isInlineTextActive: inlineTextSlot != nil,
                                shutterBounce: exportShutterBounce,
                                hideFooterIndicator: activeDialTab == .export || inlineTextSlot != nil,
                                onOpenFineTune: { token in
                                    fineTuneTarget = FineTuneTargetItem(id: token, applyToGroupByDefault: true)
                                },
                                onOpenUnselectedPool: {
                                    showUnselectedPoolSheet = true
                                },
                                onTapEmptyWall: {
                                    dismissActiveStageOverlay()
                                },
                                onTapEditableText: { target, currentText in
                                    handleStageTextTap(target: target, currentText: currentText)
                                },
                                onShowToast: { msg in
                                    presentToast(msg)
                                },
                                onPageCounterChanged: { page, total in
                                    activeMultiPageIndex = page
                                    activeMultiPageTotal = total
                                },
                                onFlipEntryStateChanged: { state in
                                    deckFlipEntryState = state
                                },
                                onUpdateSuggestedTitles: { titles in
                                    activeSuggestedTitles = titles
                                },
                                onUpdatePackThumbnails: { map in
                                    cachedPackThumbnails = map
                                },
                                onRequestArtboardDeckAIDirect: { prompt in
                                    requestArtboardDeckAIDirect(prompt: prompt)
                                },
                                onRequestShareWholeBook: { req in
                                    handleWholeBookShareRequest(req)
                                }
                            )
                        }

                    case .momentsGrid:
                        ScrollView(showsIndicators: false) {
                            MomentsGridView(
                                store: store,
                                palette: chromePalette,
                                metrics: metrics,
                                selectedAssetToken: $selectedAssetToken,
                                isComparingOriginal: isComparingOriginal,
                                onOpenFineTune: { token in
                                    fineTuneTarget = FineTuneTargetItem(id: token, applyToGroupByDefault: true)
                                },
                                onOpenUnselectedPool: {
                                    showUnselectedPoolSheet = true
                                },
                                onShowToast: { msg in
                                    presentToast(msg)
                                }
                            )
                            .padding(.top, 4)
                            .padding(.bottom, 16)
                        }

                    case .longFormZine:
                        ScrollViewReader { scrollProxy in
                            ScrollView(showsIndicators: false) {
                                VStack(spacing: 14) {
                                    if let preflight = longPosterPreflight, preflight.exceedsHardCeiling {
                                        longPosterOverflowWarningCard(preflight: preflight, chromePalette: chromePalette)
                                            .padding(.horizontal, metrics.horizontalMargin)
                                    }

                                    EditorialCanvasView(
                                        store: store,
                                        palette: paperPalette,
                                        metrics: metrics,
                                        viewportHeight: viewportHeight,
                                        isComparingOriginal: isComparingOriginal,
                                        disableParallax: false,
                                        onOpenDarkroom: { token in
                                            selectedAssetToken = token
                                        },
                                        onOpenCullBasket: {
                                            showUnselectedPoolSheet = true
                                        },
                                        onScrollToToken: { token in
                                            withAnimation(.easeOut(duration: 0.25)) {
                                                scrollProxy.scrollTo(token, anchor: .center)
                                            }
                                        }
                                    )
                                    .padding(.vertical, 12)
                                    .background(Color(hex: currentDNA.paperTheme.canvasHex))
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    .padding(.horizontal, 6)
                                }
                                .padding(.top, 4)
                                .padding(.bottom, 16)
                            }
                            .coordinateSpace(name: "folio_scroll")
                            .contentShape(Rectangle())
                            .onTapGesture {
                                dismissActiveStageOverlay()
                            }
                        }
                    }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: isShowingContactSheet ? contactSheetPullDownY : 0)

                // Conditionally remove bottom Dial Rail while in Contact Sheet (reclaims full height & a11y focus!)
                // Retain toast / undo banner above Contact Sheet or docked darkroom console
                VStack(spacing: 8) {
                    if let toastMessage {
                        // Editorial darkroom receipt-strip toast (warm darkroom strip + Developing Copper dot + crisp mono copy)
                        HStack(spacing: 8) {
                            Circle()
                                .fill(chromePalette.studioCopperInk)
                                .frame(width: 4.5, height: 4.5)
                            Text(toastMessage)
                                .font(FolioType.monoSemibold)
                                .tracking(0.4)
                                .foregroundStyle(chromePalette.studioPrimaryInk)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(chromePalette.studioDeckSurface.opacity(0.95))
                        .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                                .stroke(chromePalette.studioCopperInk.opacity(0.32), lineWidth: hairline)
                        )
                        .shadow(
                            color: Color.black.opacity(chromePalette.isDark ? 0.42 : 0.14),
                            radius: 8,
                            x: 0,
                            y: 3
                        )
                        .padding(.horizontal, 20)
                        .padding(.bottom, isShowingContactSheet ? 8 : 2)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .accessibilityIdentifier("folio_darkroom_receipt_toast")
                    } else if let banner = store.statusBanner,
                              !banner.isEmpty,
                              inlineTextSlot == nil,
                              activeDialTab == nil
                    {
                        HStack(spacing: 10) {
                            Text(banner)
                                .font(FolioType.label)
                                .foregroundStyle(chromePalette.primaryText)
                                .lineLimit(2)
                            Spacer(minLength: 4)
                            if store.canUndo, !isImportInProgress, let undoLabel = store.lastUndoActionLabel {
                                Button(undoLabel) {
                                    guard !isImportInProgress else { return }
                                    _ = store.undoLastAction()
                                }
                                .font(FolioType.labelSemibold)
                                .foregroundStyle(chromePalette.copperAccent)
                                .padding(.horizontal, 8)
                                .frame(minHeight: 30)
                            }
                            Button {
                                store.setStatusBanner(nil)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(chromePalette.secondaryText)
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 8)
                        .padding(.vertical, 6)
                        .background(chromePalette.dockSurface)
                        .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                                .stroke(chromePalette.border, lineWidth: hairline)
                        )
                        .shadow(
                            color: Color.black.opacity(chromePalette.isDark ? 0.34 : 0.08),
                            radius: 8,
                            x: 0,
                            y: 3
                        )
                        .padding(.horizontal, 20)
                        .padding(.bottom, isShowingContactSheet ? 8 : 0)
                        .transition(.opacity)
                    }

                    if !isShowingContactSheet {
                        if FolioSampleCloneHookPolicy.shouldShowWorkspaceClonePill(
                            isReadOnlyDemoSession: store.isReadOnlyDemoSession,
                            isBuiltInDemo: store.snapshot.isBuiltInDemo,
                            isShowingContactSheet: isShowingContactSheet,
                            isImportInProgress: isImportInProgress,
                            hasExpandedDialTab: activeDialTab != nil,
                            isFramingPhoto: isFramingSelectedPhoto,
                            hasSelectedPhoto: selectedAssetToken != nil,
                            hasInlineTextEditor: inlineTextSlot != nil
                        ) {
                            sampleCloneActionPill(chromePalette: chromePalette, containerWidth: metrics.containerWidth)
                                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                                .padding(.bottom, 2)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }

                        FolioDialRail(
                            store: store,
                            palette: chromePalette,
                            activeTab: $activeDialTab,
                            selectedPhotoToken: $selectedAssetToken,
                            isFramingPhoto: $isFramingSelectedPhoto,
                            isShowingPhotoSwapStrip: $isShowingPhotoSwapStrip,
                            inlineTextSlot: $inlineTextSlot,
                            inlineTextDraft: $inlineTextDraft,
                            externalInlineCommitNonce: inlineTextCommitNonce,
                            suggestedTitles: activeSuggestedTitles,
                            packThumbnails: cachedPackThumbnails,
                            replacementCandidates: currentReplacementCandidates,
                            currentCaption: currentPreparedCaption,
                            activeCopyStyle: activeCopyStyle,
                            resolvedMultiPageTotal: resolvedCurrentMultiPageTotal,
                            containerWidth: metrics.containerWidth,
                            isSavingExport: isSavingExport,
                            exportProgressMessage: exportProgressMessage,
                            hasSavedCurrentExport: !store.isReadOnlyDemoSession && store.hasAlreadySavedCurrentExport(),
                            copiedCaptionRecently: copiedCaptionRecently,
                            showExportFeedback: showCompletionCard,
                            isImportLocked: isImportInProgress,
                            onSelectStylePack: { pack in
                                store.setStylePack(pack)
                            },
                            onOpenMoreLayouts: {
                                showCustomComposeSheet = true
                            },
                            onOpenLongFormLayoutSheet: {
                                draftStyle = store.snapshot.narrativeStyle
                                draftAnchor = store.snapshot.narrativeAnchor ?? ""
                                draftError = nil
                                showLayoutStyleSheet = true
                            },
                            onOpenDarkroom: { token in
                                fineTuneTarget = FineTuneTargetItem(
                                    id: token,
                                    applyToGroupByDefault: store.snapshot.publishMode != .artboardPoster
                                )
                            },
                            onReplacePhoto: { oldToken, newToken in
                                handleDialPhotoSwap(oldToken: oldToken, newToken: newToken)
                            },
                            onCommitInlineText: { slot, text in
                                commitInlineDialText(slot: slot, rawText: text)
                            },
                            onCancelInlineText: {
                                cancelInlineDialText()
                            },
                            onTriggerSaveAndShare: {
                                handleDialSaveToPhotosTap()
                            },
                            onTriggerDirectShare: {
                                handleDialDirectShareTap(deckShareMode: .spreadMerged)
                            },
                            onTriggerDirectShareWithMode: { mode in
                                handleDialDirectShareTap(deckShareMode: mode)
                            },
                            onTriggerRevealVideoExport: {
                                triggerRevealVideoExport()
                            },
                            onTriggerSaveRevealVideoToPhotos: {
                                triggerSaveReadyRevealVideoToPhotos()
                            },
                            onTriggerPrintPDFExport: {
                                triggerPrintPDFExport()
                            },
                            onTriggerDesktopMockupExport: {
                                triggerDesktopMockupExport()
                            },
                            readyRevealVideoURL: (readyRevealVideoBinding == currentRevealVideoBinding) ? readyRevealVideoURL : nil,
                            revealVideoIncludePaperAudio: $revealVideoIncludePaperAudio,
                            revealVideoIncludeMicroStamp: $revealVideoIncludeMicroStamp,
                            onTriggerRepeatSave: {
                                shouldAutoShareAfterSave = false
                                triggerShutterAndSave(forceRepeatWrite: true, retryRequestID: nil)
                            },
                            onRetryExport: {
                                let actionToRetry = store.lastFailedExportAction
                                let retryRequestID = store.lastFailedSaveRequestID
                                store.invalidateTransientExportState()
                                handleRetryExportAction(actionToRetry, retryRequestID: retryRequestID)
                            },
                            onOpenShareSheet: {
                                let targetDeckShareMode: DeckShareLayoutMode = {
                                    if case .directShare(let mode) = store.lastFailedExportAction {
                                        return mode
                                    }
                                    return .carouselSplit
                                }()
                                if let verifiedURLs = store.validatedShareableFileURLs(deckShareMode: targetDeckShareMode) {
                                    sharePayload = SharePayloadItem(fileURLs: verifiedURLs)
                                } else {
                                    presentToast(fzL("stage.updated_resave"))
                                }
                            },
                            onOpenSavedReceiptShareSheet: {
                                if let verifiedURLs = store.validatedSavedPhotosShareFileURLs() {
                                    sharePayload = SharePayloadItem(fileURLs: verifiedURLs)
                                } else {
                                    presentToast(fzL("stage.updated_resave"))
                                }
                            },
                            onCopyCaption: {
                                UIPasteboard.general.string = currentPreparedCaption
                                copiedCaptionRecently = true
                                presentToast(fzL("stage.caption_copied"))
                            },
                            onEditPostCaption: {
                                let existingCustom = store.snapshot.resolvedArtboardDraft().customPostCaption?
                                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                                let initialDraft = !existingCustom.isEmpty ? existingCustom : currentPreparedCaption
                                inlineTextOriginProjectId = store.snapshot.tripId
                                inlineTextOriginValue = existingCustom
                                inlineTextDraft = initialDraft
                                withAnimation(reduceMotion ? .easeOut(duration: 0.14) : FolioMotion.snap) {
                                    inlineTextSlot = .postCaption
                                }
                            },
                            onSelectCopyStyle: { style in
                                if let idx = MomentsCopyStyle.allCases.firstIndex(of: style) {
                                    copyStyleIndex = idx
                                }
                                copiedCaptionRecently = false
                            },
                            onOpenPrivacy: {
                                showPrivacySheet = true
                            },
                            onOpenSystemSettings: {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    openURL(url)
                                }
                            },
                            onOpenUnselectedPool: {
                                showUnselectedPoolSheet = true
                            },
                            onShowToast: { msg in
                                presentToast(msg)
                            },
                            onLiveFilmIntensityChange: { intensity in
                                liveFilmBlendIntensity = intensity
                            },
                            onOriginalComparePressingChanged: { pressing in
                                isComparingOriginal = pressing
                            }
                        )
                    }
                }
                .padding(.top, isShowingContactSheet ? 0 : 2)
            }
            .offset(x: stageEdgeBackProgress * metrics.containerWidth * 0.42)
            .scaleEffect(max(0.95, 1.0 - stageEdgeBackProgress * 0.05))

            // Localized UIKit single-finger pan strip strictly within real left whitespace (max 28pt, never over photos/paper/controls)
            if canUseLeftEdgeBack && leftEdgeStripWidth > 0 {
                FolioLeftEdgeBackPanStrip(
                    isEnabled: canUseLeftEdgeBack,
                    containerWidth: metrics.containerWidth,
                    identityToken: stageIdentityToken,
                    onProgressChanged: { progress in
                        stageEdgeBackProgress = progress
                    },
                    onCancelled: {
                        withAnimation(.easeOut(duration: FolioGesturePolicy.edgeSpringBackDuration)) {
                            stageEdgeBackProgress = 0
                        }
                    },
                    onCommit: {
                        FolioHaptics.trigger(.detent)
                        stageEdgeBackProgress = 0
                        exitToGalleryWall()
                    }
                )
                .frame(width: leftEdgeStripWidth)
                .padding(.top, FolioChromeLayout.topBarHeight + 8)
                .padding(.bottom, 76)
                .frame(maxHeight: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            }
        }
        .accessibilityAction(.escape) {
            performUnifiedExitStep()
        }
    }

    // MARK: - Stage / Dial Coordination Helpers

    private var currentReplacementCandidates: [SemanticFrame] {
        let activeTokens: Set<String>
        switch store.snapshot.publishMode {
        case .artboardPoster:
            if !activeIncludedTokens.isEmpty {
                activeTokens = Set(activeIncludedTokens)
            } else {
                activeTokens = Set(RealPhotoArtboardEngine.selectPosterFrames(
                    from: store.snapshot,
                    draft: store.snapshot.resolvedArtboardDraft()
                ).frames.map(\.assetToken))
            }
        case .xiaohongshuCarousel:
            activeTokens = RealPhotoArtboardEngine.activeCarouselTokens(for: store.snapshot)
        case .momentsGrid:
            activeTokens = Set(store.snapshot.plannedMomentsCells().map(\.frame.assetToken))
        case .longFormZine:
            activeTokens = Set(store.snapshot.eligibleFrames.map(\.assetToken))
        }
        let overflow = store.snapshot.eligibleFrames.filter { !activeTokens.contains($0.assetToken) }
        let culled = store.snapshot.culledFrames.filter { LocalAssetStore.shared.hasAsset(for: $0.assetToken) }
        return overflow + culled
    }

    /// Single safe convergence entry for toolbar/canvas-tap/back-button inline text commit.
    /// Delegates to `FolioIMESafeTextField` so active IME composition unmarks in-place without closing or losing characters.
    private func requestSafeInlineTextCommit() {
        guard inlineTextSlot != nil else { return }
        inlineTextCommitNonce &+= 1
    }

    private func performUnifiedExitStep() {
        switch FolioGesturePolicy.resolveExitAction(for: currentNavigationSnapshot) {
        case .blockedByBusyTask:
            presentToast(fzL("stage.export.cancel_hint"))
            return
        case .noneOnRoot:
            return
        case .commitOrDismissInlineText:
            requestSafeInlineTextCommit()
        case .exitFramingToPhotoTools:
            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.88)) {
                isFramingSelectedPhoto = false
            }
        case .closePhotoSwapStrip:
            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.88)) {
                isShowingPhotoSwapStrip = false
            }
        case .clearPhotoSelection:
            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.88)) {
                selectedAssetToken = nil
            }
        case .collapseDialPanel:
            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.88)) {
                activeDialTab = nil
                highlightedTextTarget = nil
            }
        case .exitContactSheetToStage:
            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.30, dampingFraction: 0.86)) {
                isShowingContactSheet = false
            }
        case .returnToGalleryWall:
            exitToGalleryWall()
        }
    }

    private func dismissActiveStageOverlay() {
        switch FolioGesturePolicy.resolveExitAction(for: currentNavigationSnapshot) {
        case .commitOrDismissInlineText:
            requestSafeInlineTextCommit()
        case .exitFramingToPhotoTools:
            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.88)) {
                isFramingSelectedPhoto = false
            }
        case .closePhotoSwapStrip:
            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.88)) {
                isShowingPhotoSwapStrip = false
            }
        case .clearPhotoSelection:
            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.88)) {
                selectedAssetToken = nil
            }
        case .collapseDialPanel:
            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.88)) {
                highlightedTextTarget = nil
                activeDialTab = nil
            }
        case .blockedByBusyTask:
            presentToast(fzL("stage.export.cancel_hint"))
        case .exitContactSheetToStage, .returnToGalleryWall, .noneOnRoot:
            break
        }
    }

    private func handleStageTextTap(target: ArtboardEditableTextTarget, currentText: String) {
        _ = currentText
        let draft = store.snapshot.resolvedArtboardDraft()
        let authoritativeDraft = FolioStageTextDraftResolver.resolveInitialDraft(
            for: target,
            draft: draft,
            narrativeAnchor: store.snapshot.narrativeAnchor
        )
        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.30, dampingFraction: 0.86)) {
            highlightedTextTarget = target
            activeDialTab = .text
            inlineTextOriginProjectId = store.snapshot.tripId
            inlineTextOriginValue = authoritativeDraft
            inlineTextDraft = authoritativeDraft
            switch target {
            case .posterTitle:
                inlineTextSlot = nil
            case .photoNote(let token):
                inlineTextSlot = .photoNote(assetToken: token)
            case .footNote:
                inlineTextSlot = .footNote
            case .colophonDedication:
                inlineTextSlot = .colophonDedication
            case .colophonAuthor:
                inlineTextSlot = .colophonAuthor
            }
        }
    }

    private func handleDialPhotoSwap(oldToken: String, newToken: String) {
        let draft = store.snapshot.resolvedArtboardDraft()
        if store.snapshot.publishMode == .artboardPoster {
            if let existingNote = draft.notesByAssetToken[oldToken], !existingNote.isEmpty {
                pendingNoteSwap = PendingNoteSwapPrompt(
                    oldToken: oldToken,
                    newToken: newToken,
                    existingNote: existingNote
                )
            } else {
                store.replaceArtboardPhoto(oldToken: oldToken, with: newToken, keepNote: false)
                selectedAssetToken = newToken
                presentToast(fzL("stage.photo_swapped"))
            }
        } else {
            if store.swapFrameInGrid(replacing: oldToken, with: newToken) {
                selectedAssetToken = newToken
                presentToast(fzL("stage.photo_swapped"))
            }
        }
    }

    func commitInlineDialText(slot: FolioInlineTextSlot, rawText: String) {
        // Guard against cross-project write if project switched while editing
        if !inlineTextOriginProjectId.isEmpty && inlineTextOriginProjectId != store.snapshot.tripId {
            highlightedTextTarget = nil
            inlineTextOriginProjectId = ""
            return
        }
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let originalTrimmed = inlineTextOriginValue.trimmingCharacters(in: .whitespacesAndNewlines)
        highlightedTextTarget = nil
        inlineTextOriginProjectId = ""
        guard trimmed != originalTrimmed || !inlineTextOriginValue.isEmpty && trimmed.isEmpty else {
            return
        }
        switch slot {
        case .posterTitle:
            store.setArtboardCustomTitle(trimmed.isEmpty ? nil : trimmed)
            presentToast(trimmed.isEmpty ? fzL("stage.toast.title_hidden") : fzL("stage.toast.title_updated"))
        case .photoNote(let token):
            store.setArtboardNote(trimmed.isEmpty ? nil : trimmed, forAssetToken: token)
            presentToast(trimmed.isEmpty ? fzL("stage.toast.note_hidden") : fzL("stage.toast.note_updated"))
        case .footNote:
            store.setArtboardCustomFootNote(trimmed.isEmpty ? nil : trimmed)
            presentToast(trimmed.isEmpty ? fzL("stage.toast.footnote_hidden") : fzL("stage.toast.footnote_updated"))
        case .postCaption:
            store.setCustomPostCaption(trimmed.isEmpty ? nil : trimmed)
            copiedCaptionRecently = false
            if !trimmed.isEmpty && activeCopyStyle == .whitespace {
                copyStyleIndex = 0
            }
            presentToast(trimmed.isEmpty ? fzL("stage.toast.caption_auto") : fzL("stage.toast.caption_saved"))
        case .colophonDedication:
            store.setArtboardColophonDedication(trimmed.isEmpty ? nil : trimmed)
            presentToast(trimmed.isEmpty ? fzL("stage.toast.dedication_hidden") : fzL("stage.toast.dedication_updated"))
        case .colophonAuthor:
            store.setArtboardColophonAuthor(trimmed.isEmpty ? nil : trimmed)
            presentToast(trimmed.isEmpty ? fzL("stage.toast.author_cleared") : fzL("stage.toast.author_updated"))
        }
    }

    private func cancelInlineDialText() {
        inlineTextDraft = inlineTextOriginValue
        inlineTextSlot = nil
        highlightedTextTarget = nil
        inlineTextOriginProjectId = ""
    }

    private func handleRetryExportAction(_ action: ExportActionKind?, retryRequestID: UUID? = nil) {
        // Never fall back to saving image plates when `action` is missing (e.g. cleared by a late settlement).
        guard let dispatch = ExportSessionGuard.resolveRetryDispatch(
            failedAction: action,
            failedRequestID: retryRequestID
        ) else {
            return
        }
        switch dispatch.action {
        case .directShare(let deckShareMode):
            handleDialDirectShareTap(deckShareMode: deckShareMode)
        case .saveToPhotos(let forceRepeat):
            if forceRepeat {
                shouldAutoShareAfterSave = false
                triggerShutterAndSave(forceRepeatWrite: true, retryRequestID: dispatch.requestID)
            } else {
                handleDialSaveToPhotosTap(retryRequestID: dispatch.requestID)
            }
        case .revealVideo:
            triggerRevealVideoExport()
        case .saveRevealVideoToPhotos:
            triggerSaveReadyRevealVideoToPhotos(retryRequestID: dispatch.requestID)
        case .saveSpreadImagesToPhotos:
            handleDialDirectShareTap(deckShareMode: .spreadMerged)
        case .printPDF:
            triggerPrintPDFExport()
        case .desktopMockup, .saveDesktopMockupToPhotos:
            triggerDesktopMockupExport()
        }
    }

    private func handleDialSaveToPhotosTap(retryRequestID: UUID? = nil) {
        guard !isImportInProgress else { return }
        if Date() < importReturnGuardUntil { return }
        if store.isReadOnlyDemoSession {
            triggerSampleCloneWithMyPhotos()
            return
        }
        if store.snapshot.eligibleFrames.isEmpty {
            if store.snapshot.culledFrames.isEmpty {
                openPhotoPicker(createNewProject: false)
            } else {
                showUnselectedPoolSheet = true
            }
            return
        }
        // Long-form overflow: inform user first and let them confirm switching to multi-page (never silently switch!)
        if store.snapshot.publishMode == .longFormZine,
           let preflight = longPosterPreflight,
           preflight.exceedsHardCeiling
        {
            pendingLongFormOverflowProjectId = nil
            pendingLongFormOverflowMessage = fzL("stage.overflow.save_msg", store.snapshot.eligibleFrames.count)
            showLongFormOverflowAlert = true
            return
        }
        shouldAutoShareAfterSave = false
        triggerShutterAndSave(forceRepeatWrite: false, retryRequestID: retryRequestID)
    }

    func handleDialDirectShareTap(deckShareMode: DeckShareLayoutMode = .spreadMerged) {
        guard !isImportInProgress else { return }
        if Date() < importReturnGuardUntil { return }
        if store.isReadOnlyDemoSession {
            triggerSampleCloneWithMyPhotos()
            return
        }
        if store.snapshot.publishMode == .longFormZine,
           let preflight = longPosterPreflight,
           preflight.exceedsHardCeiling
        {
            pendingLongFormOverflowProjectId = nil
            pendingLongFormOverflowMessage = fzL("stage.overflow.share_msg", store.snapshot.eligibleFrames.count)
            showLongFormOverflowAlert = true
            return
        }
        // Strictly match cached share files by exact `deckShareMode` / `artifactKind` so per-page saves
        // (.carouselSplit) and WeChat merged spreads (.spreadMerged) NEVER cross-contaminate.
        if let verified = store.validatedShareableFileURLs(deckShareMode: deckShareMode),
           !verified.isEmpty
        {
            let route = FolioExportPreviewRouter.resolveRoute(
                for: .directShare(deckShareMode: deckShareMode),
                publishMode: store.snapshot.publishMode
            )
            if case .previewStage(.wechatSpreadImages) = route {
                activeExportPreview = FolioExportPreviewPayload.wechatSpreadImages(
                    fileURLs: verified,
                    binding: store.spreadImagesExportBindingKey(),
                    snapshot: store.snapshot
                )
            } else {
                sharePayload = SharePayloadItem(fileURLs: verified)
            }
            return
        }
        triggerDirectShareForCurrentMode(deckShareMode: deckShareMode)
    }

    private func triggerShutterAndSave(forceRepeatWrite: Bool, retryRequestID: UUID? = nil) {
        guard !isImportInProgress else { return }
        // Wave 2 restrained haptics: visual press only on tap; mechanical `.shutter` fires ONCE only when Photos write genuinely succeeds!
        if !reduceMotion {
            exportShutterBounce = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 140_000_000)
                exportShutterBounce = false
            }
        }
        triggerDirectSaveForCurrentMode(forceRepeatWrite: forceRepeatWrite, retryRequestID: retryRequestID)
    }

    // MARK: - Strict 3-Item Stage Top Bar (`‹ 画廊 | 形态菜单 ▾ | ⋯`) & Single-Row Contact Sheet Top Bar (`‹ 舞台 | 印样 · N 页 | 试翻`)

    func contactSheetUnifiedTopBar(chromePalette: DarkroomPalette, viewportHeight: CGFloat) -> some View {
        // Keep Contact Sheet header steady with front-buffer count during double-buffered background updates,
        // while `resolvedCurrentMultiPageTotal` remains strictly identity-verified for Export & Caption.
        let frontBufferFallback = (deckStageCache.buffer.projectId == store.snapshot.tripId && deckStageCache.buffer.hasCommittedDeck)
            ? deckStageCache.buffer.committedPageCount
            : nil
        let total = resolvedCurrentMultiPageTotal ?? frontBufferFallback
        let titleText = total.map { fzL("stage.overview_pages", $0) } ?? fzL("stage.overview_building")

        return ZStack {
            // Center title area doubles as pull-down handle returning to stage
            Text(titleText)
                .font(FolioType.labelMono)
                .tracking(0.8)
                .monospacedDigit()
                .foregroundStyle(chromePalette.primaryText)
                .frame(minWidth: 110, minHeight: 44)
                .background(
                    FolioPullDownPanSurface(
                        isEnabled: true,
                        availableHeight: viewportHeight,
                        onOffsetChanged: { dy in
                            contactSheetPullDownY = dy
                        },
                        onCancelled: {
                            withAnimation(.easeOut(duration: 0.22)) {
                                contactSheetPullDownY = 0
                            }
                        },
                        onCommit: {
                            FolioHaptics.trigger(.detent)
                            contactSheetPullDownY = 0
                            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : FolioMotion.page) {
                                isShowingContactSheet = false
                            }
                        }
                    )
                )
                .accessibilityIdentifier("contact_sheet_topbar_title")

            HStack(spacing: 8) {
                Button {
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : FolioMotion.page) {
                        isShowingContactSheet = false
                    }
                } label: {
                    FolioTopBarBackCapsule(title: fzL("common.back"), palette: chromePalette)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(fzL("stage.back_multi_a11y"))
                .accessibilityIdentifier("contact_sheet_close_button")

                Spacer(minLength: 8)

                // Right: Fixed-width Flip Preview slot (zero horizontal shift during double-buffered background updates)
                Group {
                    switch deckFlipEntryState {
                    case .hidden, .blockedByFraming:
                        Color.clear
                    case .preparing:
                        HStack(spacing: 4) {
                            Circle()
                                .fill(chromePalette.copperAccent.opacity(0.75))
                                .frame(width: 4.5, height: 4.5)
                            Image(systemName: "book.pages")
                                .font(.system(size: 13, weight: .medium))
                            Text(fzL("stage.flip_cta"))
                                .font(FolioType.labelSemibold)
                                .lineLimit(1)
                        }
                        .foregroundStyle(chromePalette.secondaryText.opacity(0.55))
                        .accessibilityIdentifier("contact_sheet_flip_preview_button")
                    case .refreshing:
                        HStack(spacing: 4) {
                            Circle()
                                .fill(chromePalette.copperAccent)
                                .frame(width: 4.5, height: 4.5)
                            Image(systemName: "book.pages")
                                .font(.system(size: 13, weight: .medium))
                            Text(fzL("stage.flip_cta"))
                                .font(FolioType.labelSemibold)
                                .lineLimit(1)
                        }
                        .foregroundStyle(chromePalette.copperAccent.opacity(0.48))
                        .accessibilityLabel(fzL("stage.flip_updating_a11y"))
                        .accessibilityIdentifier("contact_sheet_flip_preview_button")
                    case .attention(let firstBad):
                        Button {
                            jumpToDeckPageRequest = firstBad
                        } label: {
                            Text(fzL("common.page_index", firstBad + 1))
                                .font(FolioType.labelSemibold)
                                .foregroundStyle(chromePalette.dangerText)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("contact_sheet_flip_preview_button")
                    case .ready:
                        Button {
                            flipPreviewRequestToken = UUID()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "book.pages")
                                    .font(.system(size: 13, weight: .medium))
                                Text(fzL("stage.flip_cta"))
                                    .font(FolioType.labelSemibold)
                                    .lineLimit(1)
                            }
                            .foregroundStyle(chromePalette.copperAccent)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(fzL("stage.flip_open_a11y"))
                        .accessibilityIdentifier("contact_sheet_flip_preview_button")
                    }
                }
                .frame(width: 74, height: 44, alignment: .trailing)
            }
        }
    }

    func requestPublishModeSwitch(to targetMode: PublishMode) {
        let currentMode = store.snapshot.publishMode
        guard targetMode != currentMode else { return }
        let decision = FolioPublishModeSwitchPolicy.evaluateSwitch(
            to: targetMode,
            currentMode: currentMode,
            eligiblePhotoCount: store.snapshot.eligibleFrames.count,
            hasCuratedDeck: store.snapshot.curatedArtboardDeck != nil
        )
        switch decision {
        case .allow:
            FolioHapticsEngine.shared.triggerPublishModeSwitch()
            withAnimation(reduceMotion ? .easeOut(duration: 0.14) : FolioMotion.snap) {
                store.setPublishMode(targetMode)
            }
        case .blockedWithHint(let hint):
            presentToast(hint)
        }
    }

    func minimalTopBar(metrics: FolioMetrics, chromePalette: DarkroomPalette) -> some View {
        let unselectedCount = store.snapshot.culledFrames.count
        let mode = store.snapshot.publishMode
        let modeDisabled = isFramingSelectedPhoto || inlineTextSlot != nil || isImportInProgress
        let visibleBarModes = FolioPublishModeSwitchPolicy.visibleTopBarModes(for: mode)
        let eligibleCount = store.snapshot.eligibleFrames.count
        let hasCuratedDeck = store.snapshot.curatedArtboardDeck != nil
        let isCompactWidth = metrics.containerWidth < 385
        let sideSlotMinWidth: CGFloat = isCompactWidth ? 44 : 54
        let segmentHorizontalPad: CGFloat = visibleBarModes.count > 3 ? (isCompactWidth ? 6 : 8) : (isCompactWidth ? 8 : 10)

        return HStack(spacing: 6) {
            // Left: Framing mode -> "完成构图"; Plain stage -> `‹ 书架`
            Group {
                if isFramingSelectedPhoto {
                    Button {
                        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.88)) {
                            isFramingSelectedPhoto = false
                        }
                    } label: {
                        Text(fzL("stage.finish_framing"))
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(chromePalette.copperAccent)
                            .padding(.horizontal, 13)
                            .frame(height: 34)
                            .background(chromePalette.copperFill)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(chromePalette.copperStroke, lineWidth: 1.0))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(fzL("stage.finish_framing_a11y"))
                    .accessibilityIdentifier("stage_topbar_finish_framing")
                } else {
                    Button {
                        guard !isImportInProgress else { return }
                        if inlineTextSlot != nil {
                            requestSafeInlineTextCommit()
                            return
                        }
                        exitToGalleryWall()
                    } label: {
                        FolioTopBarBackCapsule(title: fzL("stage.back_shelf"), palette: chromePalette)
                    }
                    .buttonStyle(.plain)
                    .disabled(isImportInProgress)
                    .opacity(isImportInProgress ? 0.42 : 1.0)
                    .accessibilityLabel(fzL("stage.back_shelf_a11y"))
                    .accessibilityIdentifier("stage_topbar_gallery_back")
                }
            }
            .frame(minWidth: isFramingSelectedPhoto ? nil : sideSlotMinWidth, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)

            // Center: Q2 Scheme A direct-touch darkroom segmented scale bar,
            // gracefully folding to a compact darkroom menu via ViewThatFits on 375pt 4-segment / large Dynamic Type!
            if !isFramingSelectedPhoto {
                ViewThatFits(in: .horizontal) {
                    // Option 1 (Preferred): Horizontal darkroom segmented scale bar
                    HStack(spacing: 0) {
                        ForEach(Array(visibleBarModes.enumerated()), id: \.element.id) { idx, candidateMode in
                            let isSelected = (candidateMode == mode)
                            let isBelowThreshold = FolioPublishModeSwitchPolicy.isModeBelowThreshold(
                                candidateMode,
                                currentMode: mode,
                                eligiblePhotoCount: eligibleCount,
                                hasCuratedDeck: hasCuratedDeck
                            )

                            if idx > 0 {
                                Rectangle()
                                    .fill(chromePalette.border.opacity(chromePalette.isDark ? 0.55 : 0.65))
                                    .frame(width: hairline, height: 12)
                                    .allowsHitTesting(false)
                            }

                            Button {
                                requestPublishModeSwitch(to: candidateMode)
                            } label: {
                                ZStack(alignment: .bottom) {
                                    Text(candidateMode.shortTitle)
                                        .font(isSelected ? FolioType.labelSemibold : FolioType.label)
                                        .foregroundStyle(
                                            isSelected
                                                ? chromePalette.primaryText
                                                : (isBelowThreshold
                                                    ? chromePalette.secondaryText.opacity(0.54)
                                                    : chromePalette.secondaryText)
                                        )
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, segmentHorizontalPad)
                                        .frame(height: 30)

                                    if isSelected {
                                        Group {
                                            if reduceMotion {
                                                Capsule()
                                                    .fill(chromePalette.copperAccent)
                                                    .frame(width: 18, height: 2)
                                                    .padding(.bottom, 2)
                                            } else {
                                                Capsule()
                                                    .fill(chromePalette.copperAccent)
                                                    .frame(width: 18, height: 2)
                                                    .padding(.bottom, 2)
                                                    .matchedGeometryEffect(id: "stage_mode_underline", in: modePillNamespace)
                                            }
                                        }
                                    }
                                }
                                .background(
                                    Group {
                                        if isSelected {
                                            RoundedRectangle(cornerRadius: FolioRadius.control - 2, style: .continuous)
                                                .fill(chromePalette.isDark ? chromePalette.surfaceElevated : chromePalette.surface)
                                        }
                                    }
                                )
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(
                                isSelected
                                    ? fzL("stage.mode_current_a11y", candidateMode.shortTitle)
                                    : fzL("stage.mode_switch_a11y", candidateMode.shortTitle)
                            )
                            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                            .accessibilityIdentifier("stage_mode_segment_\(candidateMode.rawValue)")
                        }
                    }
                    .padding(.horizontal, 3)
                    .frame(height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                            .fill(chromePalette.isDark ? chromePalette.surface : chromePalette.dockSurface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                            .stroke(chromePalette.border.opacity(chromePalette.isDark ? 0.90 : 0.85), lineWidth: hairline)
                    )
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityIdentifier("stage_topbar_mode_segmented_bar")

                    // Option 2 (Fallback for narrow 375pt 4-segment or large Dynamic Type): Compact darkroom menu
                    Menu {
                        ForEach(orderedPublishModes) { candidateMode in
                            Button {
                                requestPublishModeSwitch(to: candidateMode)
                            } label: {
                                if candidateMode == mode {
                                    Label(candidateMode.shortTitle, systemImage: "checkmark")
                                } else {
                                    Text(candidateMode.shortTitle)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(chromePalette.copperAccent)
                                .frame(width: 4.5, height: 4.5)
                            Text(mode.shortTitle)
                                .font(FolioType.labelSemibold)
                                .foregroundStyle(chromePalette.primaryText)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(chromePalette.secondaryText)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                                .fill(chromePalette.isDark ? chromePalette.surface : chromePalette.dockSurface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                                .stroke(chromePalette.border.opacity(chromePalette.isDark ? 0.90 : 0.85), lineWidth: hairline)
                        )
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(fzL("stage.mode_menu_a11y", mode.shortTitle))
                    .accessibilityIdentifier("stage_topbar_mode_compact_menu")
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .disabled(modeDisabled)
                .opacity(modeDisabled ? 0.42 : 1.0)
            } else {
                Spacer(minLength: 4)
            }

            // Right: Tactile `⋯` menu (holds low-frequency 长图 mode + photo & appearance controls)
            Menu {
                Button {
                    openPhotoPicker(createNewProject: false)
                } label: {
                    Label(fzL("stage.menu.add_photos"), systemImage: "photo.badge.plus")
                }

                Button {
                    openPhotoPicker(createNewProject: true)
                } label: {
                    Label(fzL("stage.menu.new_project"), systemImage: "plus.rectangle.on.folder")
                }

                Divider()

                Button {
                    guard !isImportInProgress else { return }
                    showUnselectedPoolSheet = true
                } label: {
                    Label(
                        unselectedCount > 0 ? fzL("stage.menu.pool_count", unselectedCount) : fzL("stage.menu.pool"),
                        systemImage: "photo.stack"
                    )
                }

                Button {
                    requestPublishModeSwitch(to: .longFormZine)
                } label: {
                    if mode == .longFormZine {
                        Label(fzL("mode.strip"), systemImage: "checkmark")
                    } else {
                        Label(fzL("mode.strip"), systemImage: "doc.richtext")
                    }
                }

                if mode == .longFormZine {
                    Button {
                        draftStyle = store.snapshot.narrativeStyle
                        draftAnchor = store.snapshot.narrativeAnchor ?? ""
                        draftError = nil
                        showLayoutStyleSheet = true
                    } label: {
                        Label(fzL("stage.menu.long_layout"), systemImage: "rectangle.grid.1x2")
                    }
                }

                Divider()

                Menu(fzL("common.appearance"), systemImage: "circle.lefthalf.filled") {
                    ForEach(FolioThemePreference.allCases, id: \.self) { pref in
                        Button {
                            store.setThemePreference(pref)
                        } label: {
                            if store.snapshot.themePreference == pref {
                                Label(pref.label, systemImage: "checkmark")
                            } else {
                                Text(pref.label)
                            }
                        }
                    }
                }

                if !store.savedSceneStylePreferences.isEmpty {
                    Button {
                        store.clearSavedStylePreferences()
                    } label: {
                        Label(fzL("gallery.menu.reset_style"), systemImage: "arrow.counterclockwise")
                    }
                }

                Button {
                    showPrivacySheet = true
                } label: {
                    Label(fzL("gallery.menu.privacy"), systemImage: "checkmark.shield")
                }

                if !store.isReadOnlyDemoSession {
                    Button {
                        store.openReadOnlyDemoShowcase(kind: .concreteAndSun)
                    } label: {
                        Label(fzL("gallery.menu.samples"), systemImage: "sparkles.rectangle.stack")
                    }
                } else {
                    Button {
                        exitToGalleryWall()
                    } label: {
                        Label(fzL("stage.menu.exit_sample"), systemImage: "xmark.circle")
                    }
                }
            } label: {
                FolioTopBarCircleGlyph(
                    systemName: "ellipsis",
                    palette: chromePalette,
                    iconSize: 15,
                    iconWeight: .semibold,
                    hitAlignment: .trailing
                )
            }
            .frame(minWidth: isFramingSelectedPhoto ? 44 : sideSlotMinWidth, alignment: .trailing)
            .disabled(isFramingSelectedPhoto || inlineTextSlot != nil || isImportInProgress)
            .opacity(isImportInProgress ? 0.42 : 1.0)
            .accessibilityLabel(fzL("common.more_options"))
            .accessibilityIdentifier("stage_topbar_more_menu")
        }
    }

    // MARK: - Official Sample Restrained "用我的照片拍同款" Conversion Pill (Sample-Only, Never in User Workspaces)

    func sampleCloneActionPill(chromePalette: DarkroomPalette, containerWidth: CGFloat) -> some View {
        let recipe = FolioSampleStyleRecipe.capture(from: store.snapshot)
        let isCompactWidth = containerWidth < 385

        return Button {
            triggerSampleCloneWithMyPhotos()
        } label: {
            HStack(spacing: isCompactWidth ? 5 : 8) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: isCompactWidth ? 12 : 13, weight: .semibold))
                    .foregroundStyle(chromePalette.copperAccent)

                Text(fzL("sample.clone_pill"))
                    .font(isCompactWidth ? .system(size: 12, weight: .semibold) : FolioType.labelSemibold)
                    .foregroundStyle(chromePalette.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)

                Rectangle()
                    .fill(chromePalette.copperStroke.opacity(0.65))
                    .frame(width: hairline, height: 12)

                Text(recipe.compactBadgeText)
                    .font(isCompactWidth ? .system(size: 11, weight: .medium, design: .monospaced) : FolioType.mono)
                    .foregroundStyle(chromePalette.copperAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .padding(.horizontal, isCompactWidth ? 10 : 15)
            .frame(minHeight: 38)
            .background(
                Capsule(style: .continuous)
                    .fill(chromePalette.isDark ? chromePalette.surfaceElevated.opacity(0.96) : chromePalette.dockSurface.opacity(0.98))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(chromePalette.copperStroke, lineWidth: 1.0)
            )
            .shadow(
                color: Color.black.opacity(chromePalette.isDark ? 0.42 : 0.10),
                radius: 10,
                x: 0,
                y: 4
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(fzL("sample.clone_pill_a11y", recipe.compactBadgeText))
        .accessibilityIdentifier("sample_workspace_clone_pill")
    }

    // MARK: - Quiet 3-Showcase Quick-Switch Capsules

    func demoShowcaseQuickSwitchRow(chromePalette: DarkroomPalette) -> some View {
        HStack(spacing: 6) {
            ForEach(BuiltInFixtures.DemoShowcaseKind.allCases) { kind in
                let isSelected = store.activeDemoShowcaseKind == kind
                Button {
                    guard !isImportInProgress, store.activeDemoShowcaseKind != kind else { return }
                    withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.30)) {
                        store.openReadOnlyDemoShowcase(kind: kind)
                    }
                } label: {
                    Text(kind.shortChipTitle)
                        .font(FolioType.micro)
                        .foregroundStyle(isSelected ? chromePalette.copperAccent : chromePalette.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.70)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(isSelected ? chromePalette.copperFill : chromePalette.ghostButtonBg.opacity(0.6))
                        .clipShape(Capsule())
                }
                .disabled(isImportInProgress)
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    // MARK: - Long Poster Preflight Overflow Warning

    func longPosterOverflowWarningCard(
        preflight: DarkroomRenderer.LongPosterPreflight,
        chromePalette: DarkroomPalette
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(chromePalette.copperAccent)
            VStack(alignment: .leading, spacing: 2) {
                Text(fzL("stage.overflow.banner_title"))
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(chromePalette.primaryText)
                Text(fzL("stage.overflow.banner_sub", preflight.recommendedSlideCount))
                    .font(FolioType.micro)
                    .foregroundStyle(chromePalette.secondaryText)
            }
            Spacer(minLength: 4)
            Button(fzL("stage.overflow.switch_cta")) {
                store.setPublishMode(.xiaohongshuCarousel)
            }
            .font(FolioType.labelSemibold)
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background(chromePalette.copperFill)
            .foregroundStyle(chromePalette.copperAccent)
            .clipShape(Capsule())
        }
        .padding(12)
        .background(chromePalette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(chromePalette.copperStroke, lineWidth: hairline)
        )
    }

    // MARK: - Clean Plain-Language Custom Compose Sheet (Zero Internal Jargon)

    var customComposePromptSheet: some View {
        let inspirationChips: [String] = [
            fzL("stage.custom_compose.chip_noir"),
            fzL("stage.custom_compose.chip_cotton"),
            fzL("stage.custom_compose.chip_daylight"),
            fzL("stage.custom_compose.chip_silver"),
        ]
        let hasCustomComposeDraft = !customComposePromptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(spacing: 0) {
            FolioSheetHeader(
                title: fzL("stage.custom_compose.title"),
                subtitle: fzL("stage.custom_compose.sub"),
                palette: palette,
                onDismiss: {
                    if hasCustomComposeDraft {
                        showDiscardCustomComposeConfirm = true
                    } else {
                        showCustomComposeSheet = false
                    }
                }
            )

            ScrollViewReader { scrollProxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .trailing, spacing: 4) {
                            FolioIMESafeTextField(
                                text: $customComposePromptDraft,
                                placeholder: fzL("stage.custom_compose.placeholder"),
                                isFocused: isCustomComposeFieldFocused,
                                textColor: UIColor(palette.primaryText),
                                placeholderColor: UIColor(palette.secondaryText),
                                tintColor: UIColor(palette.copperAccent),
                                accessibilityId: "custom_compose_prompt_field",
                                onCommit: { committed in
                                    customComposePromptDraft = committed
                                    submitCustomComposePrompt()
                                }
                            )
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(minHeight: 48)
                            .background(palette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(
                                        isCustomComposeFieldFocused ? palette.copperAccent : palette.copperStroke,
                                        lineWidth: isCustomComposeFieldFocused ? 1.2 : 1.0
                                    )
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                isCustomComposeFieldFocused = true
                            }

                            Text("\(customComposePromptDraft.count)/160")
                                .font(FolioType.micro)
                                .foregroundStyle(customComposePromptDraft.count > 160 ? palette.dangerText : palette.secondaryText)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text(fzL("stage.custom_compose.inspirations"))
                                .font(FolioType.micro)
                                .tracking(FolioType.microTracking)
                                .foregroundStyle(palette.secondaryText)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(inspirationChips, id: \.self) { chip in
                                        Button {
                                            customComposePromptDraft = chip
                                            customComposePromptError = nil
                                        } label: {
                                            Text(chip)
                                                .font(FolioType.label)
                                                .foregroundStyle(palette.primaryText)
                                                .padding(.horizontal, 12)
                                                .frame(minHeight: 34)
                                                .background(palette.surface)
                                                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                                                        .stroke(palette.border, lineWidth: hairline)
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.trailing, 18)
                            }
                            .folioHorizontalEdgeFade(trailing: 22)
                        }

                        if let customComposePromptError {
                            Text(customComposePromptError)
                                .font(FolioType.label)
                                .foregroundStyle(palette.dangerText)
                        }

                        Button {
                            submitCustomComposePrompt()
                        } label: {
                            Text(customComposePromptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fzL("stage.custom_compose.cta_auto") : fzL("stage.custom_compose.cta_prompt"))
                                .font(FolioType.bodySemibold)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(palette.copperFill)
                                .foregroundStyle(palette.copperAccent)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(palette.copperAccent, lineWidth: 1.0)
                                )
                        }
                        .buttonStyle(.plain)
                        .id("custom_compose_submit_anchor")
                    }
                    .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: isCustomComposeFieldFocused) { _, focused in
                    guard focused else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                        withAnimation(reduceMotion ? .none : .easeOut(duration: 0.2)) {
                            scrollProxy.scrollTo("custom_compose_submit_anchor", anchor: .bottom)
                        }
                    }
                }
            }
        }
        .background(palette.canvas.ignoresSafeArea())
        .interactiveDismissDisabled(hasCustomComposeDraft)
        .confirmationDialog(
            fzL("stage.custom_compose.discard_title"),
            isPresented: $showDiscardCustomComposeConfirm,
            titleVisibility: .visible
        ) {
            Button(fzL("stage.custom_compose.discard_confirm"), role: .destructive) {
                customComposePromptDraft = ""
                customComposePromptError = nil
                showCustomComposeSheet = false
            }
            Button(fzL("stage.custom_compose.discard_keep"), role: .cancel) {}
        }
    }

    private func submitCustomComposePrompt() {
        let trimmed = customComposePromptDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let errs = PrivacyFirewall.validateSensitiveText(trimmed, fieldLabel: "prompt", maxLength: 160)
            if !errs.isEmpty {
                customComposePromptError = fzL("stage.custom_compose.error_pii")
                FolioHaptics.notifyError()
                return
            }
        }
        customComposePromptError = nil
        showCustomComposeSheet = false
        if store.snapshot.publishMode == .xiaohongshuCarousel {
            requestArtboardDeckAIDirect(prompt: trimmed.isEmpty ? nil : trimmed)
        } else {
            requestArtboardAIDirect(prompt: trimmed.isEmpty ? nil : trimmed)
        }
    }

    // MARK: - Simplified Layer 3 Long-Form Layout Picker Sheet

    var simplifiedLayoutStyleSheet: some View {
        VStack(spacing: 0) {
            FolioSheetHeader(
                title: fzL("stage.long_layout.title"),
                subtitle: fzL("stage.long_layout.sub"),
                palette: palette,
                onDismiss: { showLayoutStyleSheet = false }
            )

            ScrollViewReader { scrollProxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(NarrativeStyle.allCases, id: \.self) { style in
                                let selected = draftStyle == style
                                Button {
                                    draftStyle = style
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text(style.displayName)
                                                .font(FolioType.bodySemibold)
                                                .foregroundStyle(selected ? palette.copperAccent : palette.primaryText)
                                            Spacer(minLength: 4)
                                            if selected {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.system(size: 14, weight: .semibold))
                                                    .foregroundStyle(palette.copperAccent)
                                            }
                                        }
                                        Text(style.layoutHint)
                                            .font(FolioType.micro)
                                            .foregroundStyle(palette.secondaryText)
                                            .lineLimit(2)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
                                    .padding(12)
                                    .background(selected ? palette.copperFill : palette.surface)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(selected ? palette.copperAccent : palette.border, lineWidth: selected ? 1.2 : hairline)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        VStack(alignment: .trailing, spacing: 4) {
                            FolioIMESafeTextField(
                                text: $draftAnchor,
                                placeholder: fzL("stage.long_layout.anchor_placeholder"),
                                isFocused: isLayoutAnchorFieldFocused,
                                textColor: UIColor(palette.primaryText),
                                placeholderColor: UIColor(palette.secondaryText),
                                tintColor: UIColor(palette.copperAccent),
                                accessibilityId: "layout_style_title_field",
                                onCommit: { committed in
                                    draftAnchor = committed
                                    isLayoutAnchorFieldFocused = false
                                }
                            )
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(minHeight: 46)
                            .background(palette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(
                                        isLayoutAnchorFieldFocused ? palette.copperAccent : palette.border,
                                        lineWidth: isLayoutAnchorFieldFocused ? 1.2 : hairline
                                    )
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                isLayoutAnchorFieldFocused = true
                            }

                            Text("\(draftAnchor.count)/32")
                                .font(FolioType.micro)
                                .foregroundStyle(draftAnchor.count > 32 ? palette.dangerText : palette.secondaryText)
                        }

                        if let draftError {
                            Text(draftError)
                                .font(FolioType.label)
                                .foregroundStyle(palette.dangerText)
                        }

                        Button {
                            applyLayoutStyleSelection()
                        } label: {
                            Text(fzL("stage.long_layout.apply"))
                                .font(FolioType.bodySemibold)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(palette.copperFill)
                                .foregroundStyle(palette.copperAccent)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(palette.copperAccent, lineWidth: 1.0)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(isRelayoutRunning)
                        .id("layout_style_submit_anchor")
                    }
                    .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: isLayoutAnchorFieldFocused) { _, focused in
                    guard focused else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                        withAnimation(reduceMotion ? .none : .easeOut(duration: 0.2)) {
                            scrollProxy.scrollTo("layout_style_submit_anchor", anchor: .bottom)
                        }
                    }
                }
            }
        }
        .background(palette.canvas.ignoresSafeArea())
    }

    // MARK: - P0-2 Non-Blocking Bottom Developing Progress Micro-Rail (Eliminates 38% Fullscreen Black Blocker)

    func nonBlockingExportProgressRail(metrics: FolioMetrics) -> some View {
        let studio = DarkroomPalette(isDark: true)
        let message = isSavingExport
            ? exportProgressMessage
            : (store.busyMessage ?? fzL("stage.busy.default"))
        let progressFrac = isSavingExport ? exportProgressFraction : nil

        return VStack {
            Spacer(minLength: 0)

            VStack(spacing: 0) {
                // Top 2pt real-time copper linear progress hairline
                GeometryReader { barGeo in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(studio.studioCopperInk.opacity(0.20))
                        let fillFrac: CGFloat = {
                            if let p = progressFrac {
                                return CGFloat(min(1.0, max(0.06, p)))
                            }
                            return 0.36
                        }()
                        Rectangle()
                            .fill(studio.studioCopperInk)
                            .frame(width: max(18, barGeo.size.width * fillFrac))
                            .animation(reduceMotion ? .none : .easeOut(duration: 0.16), value: progressFrac)
                    }
                }
                .frame(height: 2)

                HStack(spacing: 10) {
                    FolioDarkroomDevelopingIndicator(color: studio.studioCopperInk, style: .compact)

                    Text(message)
                        .font(FolioType.mono)
                        .monospacedDigit()
                        .foregroundStyle(studio.studioPrimaryInk)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    if isSavingExport {
                        Button(fzL("common.cancel")) {
                            cancelOngoingExport(showToast: true)
                        }
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(studio.studioCopperInk)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("busy_overlay_cancel_export_button")
                    } else if store.isBusy {
                        Button(fzL("common.cancel")) {
                            cancelAllOngoingImports()
                        }
                        .font(FolioType.labelSemibold)
                        .foregroundStyle(studio.studioCopperInk)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .background(studio.studioOverlaySurface.opacity(0.96))
            .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.32), radius: 12, x: 0, y: 4)
            .padding(.horizontal, metrics.horizontalMargin)
            .padding(.bottom, activeDialTab != nil ? 86 : 74)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityIdentifier("non_blocking_export_progress_rail")
    }
}
#endif
