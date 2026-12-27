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
            Text("上次的草稿暂时打不开")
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
                    Text("重试读取")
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
                    Text("选照片新建一组")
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

        return VStack(spacing: 0) {
            minimalTopBar(metrics: metrics, chromePalette: chromePalette)
                .frame(height: FolioChromeLayout.topBarHeight)
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)

            if store.isReadOnlyDemoSession {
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
                            palette: chromePalette,
                            availableSize: stageGeo.size,
                            selectedAssetToken: $selectedAssetToken,
                            isFramingPhoto: $isFramingSelectedPhoto,
                            highlightedTextTarget: highlightedTextTarget,
                            isComparingOriginal: isComparingOriginal,
                            shutterBounce: exportShutterBounce,
                            hideFooterIndicator: activeDialTab == .export,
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
                            palette: chromePalette,
                            metrics: metrics,
                            availableSize: stageGeo.size,
                            selectedAssetToken: $selectedAssetToken,
                            isFramingPhoto: $isFramingSelectedPhoto,
                            showContactSheet: $isShowingContactSheet,
                            isComparingOriginal: isComparingOriginal,
                            shutterBounce: exportShutterBounce,
                            hideFooterIndicator: activeDialTab == .export,
                            onOpenFineTune: { token in
                                fineTuneTarget = FineTuneTargetItem(id: token, applyToGroupByDefault: true)
                            },
                            onOpenUnselectedPool: {
                                showUnselectedPoolSheet = true
                            },
                            onTapEmptyWall: {
                                dismissActiveStageOverlay()
                            },
                            onShowToast: { msg in
                                presentToast(msg)
                            },
                            onPageCounterChanged: { page, total in
                                activeMultiPageIndex = page
                                activeMultiPageTotal = total
                            },
                            onUpdateSuggestedTitles: { titles in
                                activeSuggestedTitles = titles
                            },
                            onUpdatePackThumbnails: { map in
                                cachedPackThumbnails = map
                            },
                            onRequestArtboardDeckAIDirect: { prompt in
                                requestArtboardDeckAIDirect(prompt: prompt)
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
                    }
                }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Floating Feedback (toast / undo banner) + Sole Brushed-Aluminum 4-Tab Dial Rail
            VStack(spacing: 8) {
                if let toastMessage {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(chromePalette.emeraldText)
                        Text(toastMessage)
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(chromePalette.primaryText)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(chromePalette.dockSurface)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(chromePalette.border, lineWidth: hairline))
                    .shadow(
                        color: Color.black.opacity(chromePalette.isDark ? 0.38 : 0.10),
                        radius: 10,
                        x: 0,
                        y: 4
                    )
                    .padding(.horizontal, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if let banner = store.statusBanner,
                          !banner.isEmpty,
                          inlineTextSlot == nil
                {
                    HStack(spacing: 10) {
                        Text(banner)
                            .font(FolioType.label)
                            .foregroundStyle(chromePalette.primaryText)
                            .lineLimit(2)
                        Spacer(minLength: 4)
                        if store.canUndo, let undoLabel = store.lastUndoActionLabel {
                            Button(undoLabel) {
                                _ = store.undoLastAction()
                            }
                            .font(FolioType.labelSemibold)
                            .foregroundStyle(chromePalette.copperAccent)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 30)
                            .background(chromePalette.copperFill)
                            .clipShape(Capsule())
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
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(chromePalette.border, lineWidth: hairline))
                    .shadow(
                        color: Color.black.opacity(chromePalette.isDark ? 0.34 : 0.08),
                        radius: 8,
                        x: 0,
                        y: 3
                    )
                    .padding(.horizontal, 8)
                    .transition(.opacity)
                }

                FolioDialRail(
                    store: store,
                    palette: chromePalette,
                    activeTab: $activeDialTab,
                    selectedPhotoToken: $selectedAssetToken,
                    isFramingPhoto: $isFramingSelectedPhoto,
                    inlineTextSlot: $inlineTextSlot,
                    inlineTextDraft: $inlineTextDraft,
                    suggestedTitles: activeSuggestedTitles,
                    packThumbnails: cachedPackThumbnails,
                    replacementCandidates: currentReplacementCandidates,
                    currentCaption: currentPreparedCaption,
                    activeCopyStyle: activeCopyStyle,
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
                        showMoreLayoutsSheet = true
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
                    onTriggerSaveAndShare: {
                        handleDialSaveToPhotosTap()
                    },
                    onTriggerDirectShare: {
                        handleDialDirectShareTap()
                    },
                    onTriggerRepeatSave: {
                        shouldAutoShareAfterSave = false
                        triggerShutterAndSave(forceRepeatWrite: true)
                    },
                    onRetryExport: {
                        store.invalidateTransientExportState()
                        handleDialSaveToPhotosTap()
                    },
                    onOpenShareSheet: {
                        if let verifiedURLs = store.validatedShareableFileURLs() {
                            sharePayload = SharePayloadItem(fileURLs: verifiedURLs)
                        } else {
                            presentToast("成片已更新，请重新保存")
                        }
                    },
                    onCopyCaption: {
                        UIPasteboard.general.string = currentPreparedCaption
                        FolioHaptics.trigger(.detent)
                        copiedCaptionRecently = true
                        presentToast("配文已复制")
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
                    }
                )
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .padding(.bottom, 6)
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

    private func dismissActiveStageOverlay() {
        guard selectedAssetToken != nil || isFramingSelectedPhoto || highlightedTextTarget != nil || inlineTextSlot != nil || activeDialTab != nil else {
            return
        }
        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.30, dampingFraction: 0.86)) {
            selectedAssetToken = nil
            isFramingSelectedPhoto = false
            highlightedTextTarget = nil
            inlineTextSlot = nil
            activeDialTab = nil
        }
    }

    private func handleStageTextTap(target: ArtboardEditableTextTarget, currentText: String) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.30, dampingFraction: 0.86)) {
            highlightedTextTarget = target
            activeDialTab = .text
            switch target {
            case .posterTitle:
                inlineTextSlot = nil
                inlineTextDraft = currentText
            case .photoNote(let token):
                inlineTextDraft = currentText
                inlineTextSlot = .photoNote(assetToken: token)
            case .footNote:
                inlineTextDraft = currentText
                inlineTextSlot = .footNote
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
                presentToast("已换好照片")
            }
        } else {
            if store.swapFrameInGrid(replacing: oldToken, with: newToken) {
                selectedAssetToken = newToken
                presentToast("已换好照片")
            }
        }
    }

    private func commitInlineDialText(slot: FolioInlineTextSlot, rawText: String) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch slot {
        case .posterTitle:
            store.setArtboardCustomTitle(trimmed.isEmpty ? nil : trimmed)
            presentToast(trimmed.isEmpty ? "已收起标题" : "标题已更新")
        case .photoNote(let token):
            store.setArtboardNote(trimmed.isEmpty ? nil : trimmed, forAssetToken: token)
            presentToast(trimmed.isEmpty ? "已收起旁注" : "旁注已更新")
        case .footNote:
            store.setArtboardCustomFootNote(trimmed.isEmpty ? nil : trimmed)
            presentToast(trimmed.isEmpty ? "已收起落款" : "落款已更新")
        }
        highlightedTextTarget = nil
    }

    private func handleDialSaveToPhotosTap() {
        guard !isImportInProgress else { return }
        if Date() < importReturnGuardUntil { return }
        if store.isReadOnlyDemoSession {
            openPhotoPicker(createNewProject: true)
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
        if store.snapshot.publishMode == .longFormZine,
           let preflight = longPosterPreflight,
           preflight.exceedsHardCeiling
        {
            store.setPublishMode(.xiaohongshuCarousel)
            presentToast("已切至 \(preflight.recommendedSlideCount) 页多页刊以保清晰")
            return
        }
        shouldAutoShareAfterSave = false
        triggerShutterAndSave(forceRepeatWrite: false)
    }

    private func handleDialDirectShareTap() {
        guard !isImportInProgress else { return }
        if Date() < importReturnGuardUntil { return }
        if store.isReadOnlyDemoSession {
            openPhotoPicker(createNewProject: true)
            return
        }
        if let verified = store.validatedShareableFileURLs(), !verified.isEmpty {
            sharePayload = SharePayloadItem(fileURLs: verified)
            return
        }
        triggerDirectShareForCurrentMode()
    }

    private func triggerShutterAndSave(forceRepeatWrite: Bool) {
        guard !isImportInProgress else { return }
        FolioHaptics.trigger(.shutter)
        if !reduceMotion {
            exportShutterBounce = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 140_000_000)
                exportShutterBounce = false
            }
        }
        triggerDirectSaveForCurrentMode(forceRepeatWrite: forceRepeatWrite)
    }

    // MARK: - Minimal 52pt Symmetrical Top Bar (`‹ 画廊 | 流派 X / 5 or 第 1 / 4 页 | ⋯`)

    private var isMultiPageContactSheetCapable: Bool {
        store.snapshot.publishMode == .xiaohongshuCarousel
            && (resolvedCurrentMultiPageTotal ?? 0) > 1
    }

    private var topBarCenterReadoutText: String {
        switch store.snapshot.publishMode {
        case .artboardPoster:
            let spec = RealPhotoArtboardEngine.resolveEffectiveArtboardLayout(for: store.snapshot)
            if spec.isFlagshipPrimaryLayout {
                let pack = spec.stylePack ?? FolioStylePack.inferred(from: spec.layoutKind)
                let idx = (FolioStylePack.allCases.firstIndex(of: pack) ?? 0) + 1
                return "流派 \(idx) / \(FolioStylePack.allCases.count)"
            }
            return "版式 · \(spec.layoutKind.displayTitle)"
        case .xiaohongshuCarousel:
            if let total = resolvedCurrentMultiPageTotal, total > 0 {
                let cur = min(max(1, activeMultiPageIndex), total)
                return "第 \(cur) / \(total) 页"
            }
            return "多页画刊"
        case .momentsGrid:
            return "九宫格 · \(max(1, currentMomentsCells.count)) 张"
        case .longFormZine:
            return "长图 · \(max(1, store.snapshot.eligibleFrames.count)) 张"
        }
    }

    func minimalTopBar(metrics: FolioMetrics, chromePalette: DarkroomPalette) -> some View {
        let unselectedCount = store.snapshot.culledFrames.count
        let mode = store.snapshot.publishMode
        let canToggleContactSheet = isMultiPageContactSheetCapable

        return ZStack {
            // Center: Strictly optically centered monospaced readout (interactive pill vs quiet readout)
            Button {
                FolioHaptics.trigger(.detent)
                if canToggleContactSheet {
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.86)) {
                        isShowingContactSheet.toggle()
                    }
                } else if mode == .artboardPoster {
                    withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.32, dampingFraction: 0.86)) {
                        activeDialTab = (activeDialTab == .style) ? nil : .style
                    }
                } else {
                    withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.32, dampingFraction: 0.86)) {
                        activeDialTab = (activeDialTab == .export) ? nil : .export
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(topBarCenterReadoutText)
                        .font(FolioType.labelMono)
                        .tracking(1.0)
                        .monospacedDigit()
                        .foregroundStyle(isShowingContactSheet ? chromePalette.copperAccent : chromePalette.primaryText)

                    if canToggleContactSheet {
                        Image(systemName: isShowingContactSheet ? "rectangle.portrait" : "square.grid.2x2")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isShowingContactSheet ? chromePalette.copperAccent : chromePalette.secondaryText)
                    }
                }
                .padding(.horizontal, canToggleContactSheet ? 14 : 10)
                .frame(height: 34)
                .background(
                    canToggleContactSheet
                        ? (isShowingContactSheet ? chromePalette.copperFill : chromePalette.surface.opacity(chromePalette.isDark ? 0.90 : 0.86))
                        : Color.clear
                )
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(
                            canToggleContactSheet
                                ? (isShowingContactSheet ? chromePalette.copperStroke : chromePalette.border.opacity(0.85))
                                : Color.clear,
                            lineWidth: isShowingContactSheet ? 1.0 : hairline
                        )
                )
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(canToggleContactSheet ? "页码 \(topBarCenterReadoutText)，轻点切换整本印样总览" : "当前流派序位 \(topBarCenterReadoutText)")
            .accessibilityIdentifier("stage_topbar_page_counter")

            HStack(spacing: 8) {
                // Left: Sculpted `‹ 画廊` capsule returns directly to Gallery Wall Home
                Button {
                    FolioHaptics.trigger(.detent)
                    selectedAssetToken = nil
                    isShowingContactSheet = false
                    activeDialTab = nil
                    store.openGalleryWall()
                } label: {
                    FolioTopBarBackCapsule(title: "画廊", palette: chromePalette)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回作品画廊墙")
                .accessibilityIdentifier("stage_topbar_gallery_back")

                Spacer(minLength: 8)

                // Right: Tactile 36pt circular `⋯` menu balanced against left back capsule
                Menu {
                    Button {
                        openPhotoPicker(createNewProject: false)
                    } label: {
                        Label("加照片到这组", systemImage: "photo.badge.plus")
                    }

                    Button {
                        openPhotoPicker(createNewProject: true)
                    } label: {
                        Label("新建一组照片", systemImage: "plus.rectangle.on.folder")
                    }

                    Divider()

                    Button {
                        showUnselectedPoolSheet = true
                    } label: {
                        Label(
                            unselectedCount > 0 ? "备选照片（\(unselectedCount)）" : "备选照片",
                            systemImage: "photo.stack"
                        )
                    }

                    if mode == .longFormZine {
                        Button {
                            draftStyle = store.snapshot.narrativeStyle
                            draftAnchor = store.snapshot.narrativeAnchor ?? ""
                            draftError = nil
                            showLayoutStyleSheet = true
                        } label: {
                            Label("换长图版式", systemImage: "rectangle.grid.1x2")
                        }
                    }

                    Divider()

                    Menu("外观") {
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
                            Label("重置常用风格", systemImage: "arrow.counterclockwise")
                        }
                    }

                    Button {
                        showPrivacySheet = true
                    } label: {
                        Label("隐私与安心", systemImage: "checkmark.shield")
                    }

                    if !store.isReadOnlyDemoSession {
                        Button {
                            store.openReadOnlyDemoShowcase(kind: .concreteAndSun)
                        } label: {
                            Label("翻翻 3 组小样", systemImage: "sparkles.rectangle.stack")
                        }
                    } else {
                        Button {
                            store.openGalleryWall()
                        } label: {
                            Label("退出小样", systemImage: "xmark.circle")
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
                .accessibilityLabel("更多选项")
                .accessibilityIdentifier("stage_topbar_more_menu")
            }
        }
    }

    // MARK: - Quiet 3-Showcase Quick-Switch Capsules

    func demoShowcaseQuickSwitchRow(chromePalette: DarkroomPalette) -> some View {
        HStack(spacing: 6) {
            ForEach(BuiltInFixtures.DemoShowcaseKind.allCases) { kind in
                let isSelected = store.activeDemoShowcaseKind == kind
                Button {
                    guard store.activeDemoShowcaseKind != kind else { return }
                    FolioHaptics.trigger(.detent)
                    withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.30)) {
                        store.openReadOnlyDemoShowcase(kind: kind)
                    }
                } label: {
                    Text(kind.shortChipTitle)
                        .font(FolioType.micro)
                        .foregroundStyle(isSelected ? chromePalette.copperAccent : chromePalette.secondaryText)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(isSelected ? chromePalette.copperFill : chromePalette.ghostButtonBg.opacity(0.6))
                        .clipShape(Capsule())
                }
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
                Text("照片比较多，做成长图可能会有点糊")
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(chromePalette.primaryText)
                Text("改存 \(preflight.recommendedSlideCount) 页多页刊会更清楚")
                    .font(FolioType.micro)
                    .foregroundStyle(chromePalette.secondaryText)
            }
            Spacer(minLength: 4)
            Button("切多页刊") {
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
            "高对比暗房电影感 · 极简竖排标题",
            "画廊大留白单页 · 不对称构图",
            "胶片接触印样 · 时间注脚",
            "轻盈日系画册 · 暖棉纸质感",
        ]
        return VStack(spacing: 0) {
            FolioSheetHeader(
                title: "自由构图重排",
                subtitle: "写下想要的氛围，保留已钉住的主角",
                palette: palette,
                onDismiss: { showCustomComposeSheet = false }
            )

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    TextField("描述想要的画面感觉（留空则自动读图编排）", text: $customComposePromptDraft)
                        .font(FolioType.body)
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                        .background(palette.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(palette.copperStroke, lineWidth: 1.0)
                        )
                        .submitLabel(.go)
                        .onSubmit {
                            submitCustomComposePrompt()
                        }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("灵感方向")
                            .font(FolioType.micro)
                            .tracking(FolioType.microTracking)
                            .foregroundStyle(palette.secondaryText)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(inspirationChips, id: \.self) { chip in
                                    Button {
                                        FolioHaptics.trigger(.detent)
                                        customComposePromptDraft = chip
                                        customComposePromptError = nil
                                    } label: {
                                        Text(chip)
                                            .font(FolioType.label)
                                            .foregroundStyle(palette.primaryText)
                                            .padding(.horizontal, 12)
                                            .frame(minHeight: 34)
                                            .background(palette.surface)
                                            .clipShape(Capsule())
                                            .overlay(
                                                Capsule()
                                                    .stroke(palette.border, lineWidth: hairline)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if let customComposePromptError {
                        Text(customComposePromptError)
                            .font(FolioType.label)
                            .foregroundStyle(palette.dangerText)
                    }

                    Button {
                        FolioHaptics.trigger(.detent)
                        submitCustomComposePrompt()
                    } label: {
                        Text(customComposePromptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "自动读图重新编排" : "按这个想法重排")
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
                }
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
        }
        .background(palette.canvas.ignoresSafeArea())
    }

    private func submitCustomComposePrompt() {
        let trimmed = customComposePromptDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let errs = PrivacyFirewall.validateSensitiveText(trimmed, fieldLabel: "prompt", maxLength: 160)
            if !errs.isEmpty {
                customComposePromptError = "想法限 160 字以内，且请勿输入手机号、邮箱、链接或经纬度"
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
                title: "换长图版式",
                subtitle: "已固定的照片永远保留",
                palette: palette,
                onDismiss: { showLayoutStyleSheet = false }
            )

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(NarrativeStyle.allCases, id: \.self) { style in
                            let selected = draftStyle == style
                            Button {
                                FolioHaptics.trigger(.detent)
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

                    TextField("标题（选填，不填按拍摄时间命名）", text: $draftAnchor)
                        .font(FolioType.body)
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 46)
                        .background(palette.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(palette.border, lineWidth: hairline)
                        )

                    if let draftError {
                        Text(draftError)
                            .font(FolioType.label)
                            .foregroundStyle(palette.dangerText)
                    }

                    Button {
                        FolioHaptics.trigger(.detent)
                        applyLayoutStyleSelection()
                    } label: {
                        Text("应用版式")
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
                }
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
        }
        .background(palette.canvas.ignoresSafeArea())
    }

    // MARK: - Busy Overlay

    var busyOverlay: some View {
        ZStack {
            Color.black.opacity(0.42).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .tint(palette.studioPrimaryInk)
                Text(
                    isSavingExport
                        ? exportProgressMessage
                        : (store.busyMessage ?? "正在挑出最清楚的几张…")
                )
                .font(FolioType.label)
                .foregroundStyle(palette.studioPrimaryInk)
                .multilineTextAlignment(.center)

                if store.isBusy && !isSavingExport {
                    Button("取消") {
                        photoLoadTask?.cancel()
                        photoLoadTask = nil
                        store.cancelOngoingImport()
                    }
                    .font(FolioType.labelSemibold)
                    .foregroundStyle(palette.studioCopperInk)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 36)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            .background(palette.studioOverlaySurface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.75)
            )
        }
    }
}
#endif
