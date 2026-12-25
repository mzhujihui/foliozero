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
                .font(FolioFonts.secondary())
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            VStack(spacing: 10) {
                Button {
                    FolioHaptics.selection()
                    _ = store.retryLoadCorruptedArchive()
                } label: {
                    Text("重试读取")
                        .font(.system(size: 15.5, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(palette.primaryButtonBg)
                        .foregroundStyle(palette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    FolioHaptics.selection()
                    openPhotoPicker(createNewProject: true)
                } label: {
                    Text("选照片新建一组")
                        .font(.system(size: 15, weight: .medium))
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

    // MARK: - State ③: Adaptive Main Workspace

    func mainWorkspaceView(metrics: FolioMetrics, viewportHeight: CGFloat) -> some View {
        let chromePalette = workspaceChromePalette
        let paperPalette = DarkroomPalette(isDark: currentDNA.paperTheme.isDark)

        return VStack(spacing: 0) {
            minimalTopBar(metrics: metrics, chromePalette: chromePalette)
                .frame(height: 46)
                .padding(.horizontal, metrics.horizontalMargin)

            // Quiet 3-Showcase Quick-Switch Capsules (replaces warning-style copper demo banner!)
            if store.isReadOnlyDemoSession {
                demoShowcaseQuickSwitchRow(chromePalette: chromePalette)
                    .padding(.horizontal, metrics.horizontalMargin)
                    .padding(.bottom, 6)
            }

            // Primary social trio (画报 · 多页刊 · 九宫格) + quiet secondary 长图 capsule
            quietFormatSegmentedRow(chromePalette: chromePalette)
                .padding(.horizontal, metrics.horizontalMargin)
                .padding(.bottom, 6)

            // Adaptive DNA badge + one-tap "换个感觉 ↻" (hidden in 画报 mode where RealPhotoArtboardStageView owns narrative & paper controls)
            if !store.snapshot.eligibleFrames.isEmpty && store.snapshot.publishMode != .artboardPoster {
                adaptiveDNAShuffleRow(chromePalette: chromePalette)
                    .padding(.horizontal, metrics.horizontalMargin)
                    .padding(.bottom, 6)
            }

            ScrollViewReader { scrollProxy in
                ScrollView(showsIndicators: false) {
                    Group {
                        switch store.snapshot.publishMode {
                        case .artboardPoster:
                            RealPhotoArtboardStageView(
                                store: store,
                                palette: chromePalette,
                                metrics: metrics,
                                selectedAssetToken: $selectedAssetToken,
                                isComparingOriginal: isComparingOriginal,
                                onOpenFineTune: { token in
                                    fineTuneTarget = FineTuneTargetItem(id: token, applyToGroupByDefault: false)
                                },
                                onOpenUnselectedPool: {
                                    showUnselectedPoolSheet = true
                                },
                                onSwitchToCarousel: {
                                    withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.28, dampingFraction: 0.86)) {
                                        store.setPublishMode(.xiaohongshuCarousel)
                                    }
                                },
                                onShowToast: { msg in
                                    presentToast(msg)
                                },
                                onRequestArtboardAIDirect: { prompt in
                                    requestArtboardAIDirect(prompt: prompt)
                                }
                            )
                        case .momentsGrid:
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
                        case .xiaohongshuCarousel:
                            EditorialCarouselView(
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
                                },
                                onRequestArtboardDeckAIDirect: { prompt in
                                    requestArtboardDeckAIDirect(prompt: prompt)
                                }
                            )
                        case .longFormZine:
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
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .padding(.horizontal, 6)

                                if !store.snapshot.eligibleFrames.isEmpty {
                                    OneTapStyleStripView(
                                        store: store,
                                        palette: chromePalette,
                                        onOpenFineTune: {
                                            if let token = store.snapshot.coverAssetToken ?? store.snapshot.eligibleFrames.first?.assetToken {
                                                fineTuneTarget = FineTuneTargetItem(id: token, applyToGroupByDefault: true)
                                            }
                                        }
                                    )
                                    .padding(.horizontal, metrics.horizontalMargin)
                                }
                            }
                        }
                    }
                    .padding(.top, 2)
                    .padding(.bottom, 20)
                }
                // Batch 0: Bind folio_scroll coordinateSpace so parallax works properly!
                .coordinateSpace(name: "folio_scroll")
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    bottomThumbZoneDock(metrics: metrics, chromePalette: chromePalette)
                        .padding(.horizontal, metrics.horizontalMargin)
                        .padding(.top, 8)
                        .padding(.bottom, 8)
                        .background(
                            VStack(spacing: 0) {
                                LinearGradient(
                                    colors: [workspaceCanvasColor.opacity(0), workspaceCanvasColor],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                .frame(height: 12)
                                workspaceCanvasColor
                            }
                            .ignoresSafeArea(edges: .bottom)
                        )
                }
            }
        }
    }

    // MARK: - Minimal Top Bar

    func minimalTopBar(metrics: FolioMetrics, chromePalette: DarkroomPalette) -> some View {
        let unselectedCount = store.snapshot.culledFrames.count
        let topTitle = store.isReadOnlyDemoSession ? "返回首页" : "我的作品"

        return HStack(spacing: 8) {
            if store.isReadOnlyDemoSession {
                Button {
                    FolioHaptics.selection()
                    selectedAssetToken = nil
                    store.exitReadOnlyDemo()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text(store.projectSummaries.isEmpty ? topTitle : "回到我的作品")
                            .font(.system(size: 14.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(chromePalette.primaryText)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    FolioHaptics.selection()
                    selectedAssetToken = nil
                    showProjectsSheet = true
                } label: {
                    HStack(spacing: 6) {
                        FolioBrandMark(size: 19, color: chromePalette.brandWord)
                        Text(topTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(chromePalette.primaryText)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(chromePalette.secondaryText)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换或管理我的作品")
            }

            Spacer(minLength: 8)

            // Hold-to-compare original pill (now works genuinely across Moments, Carousel, AND Long Zine!)
            if store.snapshot.hasAnyActiveColorGrade && selectedAssetToken == nil {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isComparingOriginal ? chromePalette.copperAccent : chromePalette.secondaryText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.01, maximumDistance: 30, pressing: { pressing in
                        if pressing != isComparingOriginal {
                            if pressing { FolioHaptics.selection() }
                            isComparingOriginal = pressing
                        }
                    }, perform: {})
                    .accessibilityLabel("按住对比原图")
            }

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

                if store.snapshot.publishMode == .longFormZine {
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
                            FolioHaptics.selection()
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
                        store.exitReadOnlyDemo()
                    } label: {
                        Label("退出小样", systemImage: "xmark.circle")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(chromePalette.primaryText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("更多选项")
        }
    }

    // MARK: - Quiet 3-Showcase Quick-Switch Capsules (Zero Warning Chrome)

    func demoShowcaseQuickSwitchRow(chromePalette: DarkroomPalette) -> some View {
        HStack(spacing: 6) {
            ForEach(BuiltInFixtures.DemoShowcaseKind.allCases) { kind in
                let isSelected = store.activeDemoShowcaseKind == kind
                Button {
                    guard store.activeDemoShowcaseKind != kind else { return }
                    FolioHaptics.selection()
                    withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.36)) {
                        store.openReadOnlyDemoShowcase(kind: kind)
                    }
                } label: {
                    Text(kind.shortChipTitle)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? chromePalette.primaryButtonFg : chromePalette.secondaryText)
                        .padding(.horizontal, 11)
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background(isSelected ? chromePalette.primaryButtonBg : chromePalette.ghostButtonBg.opacity(0.65))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    // MARK: - Primary Social Trio (画报 · 多页刊 · 九宫格) + Secondary 长图 Capsule

    func quietFormatSegmentedRow(chromePalette: DarkroomPalette) -> some View {
        let primaryModes: [PublishMode] = [.artboardPoster, .xiaohongshuCarousel, .momentsGrid]
        let isZineSelected = store.snapshot.publishMode == .longFormZine

        return HStack(spacing: 6) {
            HStack(spacing: 4) {
                ForEach(primaryModes) { mode in
                    let isSelected = store.snapshot.publishMode == mode
                    let label: String = switch mode {
                    case .artboardPoster: "画报"
                    case .xiaohongshuCarousel: "多页刊"
                    case .momentsGrid: "九宫格"
                    case .longFormZine: "长图"
                    }
                    Button {
                        guard store.snapshot.publishMode != mode else { return }
                        FolioHaptics.selection()
                        withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.28, dampingFraction: 0.86)) {
                            store.setPublishMode(mode)
                        }
                    } label: {
                        Text(label)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? chromePalette.primaryText : chromePalette.secondaryText)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(chromePalette.surface)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(chromePalette.border, lineWidth: hairline)
                                        )
                                        .matchedGeometryEffect(id: "quiet_mode_bg", in: modePillNamespace)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("publish_mode_\(mode.rawValue)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(3)
            .background(chromePalette.ghostButtonBg.opacity(0.75))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            Button {
                guard !isZineSelected else { return }
                FolioHaptics.selection()
                withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.28, dampingFraction: 0.86)) {
                    store.setPublishMode(.longFormZine)
                }
            } label: {
                Text("长图")
                    .font(.system(size: 12.5, weight: isZineSelected ? .semibold : .regular))
                    .foregroundStyle(isZineSelected ? chromePalette.primaryText : chromePalette.secondaryText.opacity(0.88))
                    .padding(.horizontal, 11)
                    .frame(minHeight: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(isZineSelected ? chromePalette.surface : chromePalette.ghostButtonBg.opacity(0.45))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(isZineSelected ? chromePalette.border : Color.clear, lineWidth: hairline)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("publish_mode_\(PublishMode.longFormZine.rawValue)")
            .accessibilityAddTraits(isZineSelected ? .isSelected : [])
        }
    }

    // MARK: - Adaptive DNA Badge + One-Tap "换个感觉 ↻"

    func adaptiveDNAShuffleRow(chromePalette: DarkroomPalette) -> some View {
        let dna = currentDNA
        let isArtboardMode = (store.snapshot.publishMode == .artboardPoster)
        let isOfflineNativeDeck = (store.snapshot.publishMode == .xiaohongshuCarousel)
            && RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: store.snapshot)
        let artboardDraft = store.snapshot.resolvedArtboardDraft()
        let activePack = artboardDraft.stylePack ?? FolioStylePack.inferred(from: artboardDraft.layoutKind)
        let badgeText: String = {
            if isArtboardMode {
                return "\(artboardDraft.layoutKind.displayTitle) · \(artboardDraft.layoutKind.subtitle)"
            }
            if isOfflineNativeDeck {
                return "\(activePack.displayName) · \(activePack.subtitle)"
            }
            return dna.badgeTitle
        }()

        return HStack(spacing: 8) {
            HStack(spacing: 5) {
                Text("✦")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle((isArtboardMode || isOfflineNativeDeck) ? chromePalette.copperAccent : Color(hex: dna.paperTheme.accentHex))
                Text(badgeText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(chromePalette.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Button {
                FolioHaptics.selection()
                withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .easeInOut(duration: 0.36)) {
                    if isArtboardMode || isOfflineNativeDeck {
                        let nextPack = store.cycleStylePack()
                        let hasPin = store.snapshot.userLockedCoverToken != nil
                        presentToast(hasPin ? "换成了「\(nextPack.displayName)」· 守住了你定的主角" : "整本换成了「\(nextPack.displayName)」· \(nextPack.filmLUT.displayName)")
                    } else {
                        let next = store.cycleAdaptiveArchetype()
                        presentToast("换了一种感觉 · \(next.archetype.displayName)")
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text("换个感觉")
                        .font(.system(size: 12, weight: .semibold))
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(chromePalette.copperAccent)
                .padding(.horizontal, 10)
                .frame(minHeight: 28)
                .background(chromePalette.copperFill)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("换个感觉，切换另一种推荐版式")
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
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(chromePalette.primaryText)
                Text("改存 \(preflight.recommendedSlideCount) 页画刊会更清楚")
                    .font(.system(size: 11.5))
                    .foregroundStyle(chromePalette.secondaryText)
            }
            Spacer(minLength: 4)
            Button("切分页") {
                FolioHaptics.selection()
                store.setPublishMode(.xiaohongshuCarousel)
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background(chromePalette.primaryButtonBg)
            .foregroundStyle(chromePalette.primaryButtonFg)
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

    // MARK: - Bottom Thumb-Zone Dock

    func bottomThumbZoneDock(metrics: FolioMetrics, chromePalette: DarkroomPalette) -> some View {
        VStack(spacing: 8) {
            if let toastMessage {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(chromePalette.emeraldText)
                    Text(toastMessage)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(chromePalette.primaryText)
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(chromePalette.dockSurface)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(chromePalette.border, lineWidth: hairline))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let banner = store.statusBanner, selectedAssetToken == nil, !showCompletionCard {
                HStack(spacing: 8) {
                    Text(banner)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(chromePalette.primaryText)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    if store.canUndo, let undoLabel = store.lastUndoActionLabel {
                        Button(undoLabel) {
                            FolioHaptics.selection()
                            _ = store.undoLastAction()
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(chromePalette.copperAccent)
                        .frame(minWidth: 44, minHeight: 36)
                    }
                    Button {
                        store.setStatusBanner(nil)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(chromePalette.secondaryText)
                            .frame(width: 34, height: 34)
                    }
                    .accessibilityLabel("关闭提示")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(chromePalette.dockSurface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(chromePalette.border, lineWidth: hairline)
                )
            }

            if let selectedToken = selectedAssetToken, store.snapshot.publishMode != .artboardPoster {
                InPlaceTileActionDockView(
                    store: store,
                    assetToken: selectedToken,
                    palette: chromePalette,
                    onFineTune: { token in
                        fineTuneTarget = FineTuneTargetItem(id: token, applyToGroupByDefault: false)
                    },
                    onDismiss: {
                        withAnimation(.easeOut(duration: 0.18)) {
                            selectedAssetToken = nil
                        }
                    },
                    onSwapPerformed: { newToken in
                        withAnimation(.easeOut(duration: 0.22)) {
                            selectedAssetToken = newToken
                        }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                if store.exportPermissionDenied
                    || store.exportPermissionRestrictedMessage != nil
                    || store.exportFailureMessage != nil
                {
                    inlineNotSavedFallbackCard(chromePalette: chromePalette)
                }

                if showCompletionCard,
                   let bundle = store.pendingShareBundle,
                   bundle.binding == store.currentExportBindingKey,
                   store.hasAlreadySavedCurrentExport()
                {
                    inlineSavedCompletionCard(bundle: bundle, chromePalette: chromePalette)
                }

                primaryThumbButton(chromePalette: chromePalette)

                HStack(spacing: 16) {
                    Button {
                        FolioHaptics.selection()
                        showPrivacySheet = true
                    } label: {
                        Text("照片稳稳留在你手机里 ›")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(chromePalette.secondaryText)
                            .frame(minHeight: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("privacy_zero_kb_pill")

                    Spacer(minLength: 4)

                    if !store.isReadOnlyDemoSession {
                        Button {
                            FolioHaptics.selection()
                            openPhotoPicker(createNewProject: false)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("加照片")
                                    .font(.system(size: 12.5, weight: .medium))
                            }
                            .foregroundStyle(chromePalette.primaryText)
                            .frame(minHeight: 32)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxWidth: metrics.contentWidth)
    }

    // MARK: - Single 52pt Solid Primary CTA (Honest Deliverable Label)

    var primaryButtonTitle: String {
        if store.isReadOnlyDemoSession {
            return "用我的照片开始"
        }
        if store.snapshot.eligibleFrames.isEmpty {
            return store.snapshot.culledFrames.isEmpty ? "选照片" : "找回照片"
        }
        let alreadySaved = store.hasAlreadySavedCurrentExport()
        switch store.snapshot.publishMode {
        case .artboardPoster:
            return alreadySaved ? "已存 1 张画报 · 查看与分享" : "存到相册 · 高清画报"
        case .momentsGrid:
            let count = currentMomentsCells.count
            return alreadySaved ? "已存 \(count) 张 · 查看与分享" : "保存 \(count) 张 · 发朋友圈"
        case .xiaohongshuCarousel:
            if let deck = store.snapshot.curatedArtboardDeck, !deck.pages.isEmpty {
                return alreadySaved ? "已存 \(deck.pages.count) 页画刊 · 查看与分享" : "保存 \(deck.pages.count) 页画刊"
            }
            if RealPhotoArtboardEngine.shouldUseOfflineNativeDeck(for: store.snapshot) {
                return alreadySaved ? "已存多页画刊 · 查看与分享" : "保存高清多页画刊"
            }
            let slides = currentCarouselSlides
            if slides.count == 1, let first = slides.first, first.kind == .triptychPlate {
                let plateName = first.frames.count == 2 ? "双联展板" : "三联展板"
                return alreadySaved ? "已存 1 张\(plateName) · 查看与分享" : "保存 1 张\(plateName)"
            }
            let suffix = currentDNA.archetype == .cinemaDarkroom ? "页电影画刊" : "页画刊"
            return alreadySaved ? "已存 \(slides.count) \(suffix) · 查看与分享" : "保存 \(slides.count) \(suffix)"
        case .longFormZine:
            if let preflight = longPosterPreflight, preflight.exceedsHardCeiling {
                return "长图过长 · 改存 \(preflight.recommendedSlideCount) 页画刊"
            }
            return alreadySaved ? "已存 1 张长图 · 查看与分享" : "保存 1 张长图"
        }
    }

    func primaryThumbButton(chromePalette: DarkroomPalette) -> some View {
        let alreadySaved = !store.isReadOnlyDemoSession && store.hasAlreadySavedCurrentExport()
        return Button {
            handlePrimaryButtonTap()
        } label: {
            HStack(spacing: 7) {
                if isSavingExport {
                    ProgressView()
                        .controlSize(.small)
                        .tint(chromePalette.primaryButtonFg)
                } else if alreadySaved {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(isSavingExport ? exportProgressMessage : primaryButtonTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(alreadySaved ? chromePalette.emeraldFill : chromePalette.primaryButtonBg)
            .foregroundStyle(alreadySaved ? chromePalette.emeraldText : chromePalette.primaryButtonFg)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(alreadySaved ? chromePalette.emeraldStroke : Color.clear, lineWidth: 1.0)
            )
        }
        .buttonStyle(.plain)
        .disabled(isSavingExport)
        .accessibilityLabel(primaryButtonTitle)
    }

    func handlePrimaryButtonTap() {
        if Date() < importReturnGuardUntil {
            return
        }
        if store.isReadOnlyDemoSession {
            FolioHaptics.selection()
            openPhotoPicker(createNewProject: true)
            return
        }
        if store.snapshot.eligibleFrames.isEmpty {
            FolioHaptics.selection()
            if store.snapshot.culledFrames.isEmpty {
                openPhotoPicker(createNewProject: false)
            } else {
                showUnselectedPoolSheet = true
            }
            return
        }
        // Long poster exceeds hard 24000px ceiling -> switch cleanly to paginated carousel instead of throwing
        if store.snapshot.publishMode == .longFormZine,
           let preflight = longPosterPreflight,
           preflight.exceedsHardCeiling
        {
            FolioHaptics.selection()
            store.setPublishMode(.xiaohongshuCarousel)
            presentToast("改成了 \(preflight.recommendedSlideCount) 页画刊，会更清楚")
            return
        }
        if store.hasAlreadySavedCurrentExport(), store.validatedShareableFileURLs() != nil {
            FolioHaptics.selection()
            withAnimation(.easeOut(duration: 0.2)) {
                showCompletionCard.toggle()
            }
            return
        }
        triggerDirectSaveForCurrentMode(forceRepeatWrite: false)
    }

    // MARK: - Inline Confirmed Save Completion Card

    func inlineSavedCompletionCard(bundle: RenderedExportBundle, chromePalette: DarkroomPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(chromePalette.emeraldText)
                    Text("已存进相册 · \(bundle.itemCount) \(bundle.unitLabel)，可以直接去发啦")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(chromePalette.primaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button("收起") {
                    withAnimation(.easeOut(duration: 0.16)) {
                        showCompletionCard = false
                    }
                }
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(chromePalette.secondaryText)
                .frame(minWidth: 40, minHeight: 32)
            }

            if bundle.previewThumbURLs.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(bundle.previewThumbURLs.enumerated()), id: \.offset) { idx, url in
                            ZStack(alignment: .topLeading) {
                                if let cg = LocalAssetStore.downsampleImage(at: url, maxPixelSize: 120) {
                                    Image(uiImage: UIImage(cgImage: cg))
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 42, height: 42)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                }
                                Text("\(idx + 1)")
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.black.opacity(0.62))
                                    .foregroundStyle(Color.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                    .padding(2)
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(currentPreparedCaption)
                    .font(.system(size: 12.5))
                    .foregroundStyle(chromePalette.bodyText)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Button {
                        FolioHaptics.selection()
                        // Double-verify ownership & on-disk file existence right before sharing
                        if let verifiedURLs = store.validatedShareableFileURLs() {
                            sharePayload = SharePayloadItem(fileURLs: verifiedURLs)
                        } else {
                            presentToast("文件已过期，请重新生成")
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("分享")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(chromePalette.primaryButtonBg)
                        .foregroundStyle(chromePalette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        UIPasteboard.general.string = currentPreparedCaption
                        FolioHaptics.lightImpact()
                        copiedCaptionRecently = true
                        presentToast("配文复制好啦")
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: copiedCaptionRecently ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 12, weight: .semibold))
                            Text(copiedCaptionRecently ? "已复制" : "复制配文")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 42)
                        .background(copiedCaptionRecently ? chromePalette.emeraldFill : chromePalette.ghostButtonBg)
                        .foregroundStyle(copiedCaptionRecently ? chromePalette.emeraldText : chromePalette.primaryText)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    if store.snapshot.publishMode != .xiaohongshuCarousel {
                        Button("换一句") {
                            FolioHaptics.selection()
                            copyStyleIndex = (copyStyleIndex + 1) % MomentsCopyStyle.allCases.count
                            copiedCaptionRecently = false
                        }
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(chromePalette.copperAccent)
                        .frame(minWidth: 44, minHeight: 42)
                    }
                }
            }

            HStack {
                Text("打开微信或小红书，按顺序选刚存好的图")
                    .font(.system(size: 11.5))
                    .foregroundStyle(chromePalette.secondaryText)
                Spacer()
                Button("再存一份") {
                    triggerDirectSaveForCurrentMode(forceRepeatWrite: true)
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(chromePalette.secondaryText)
            }
        }
        .padding(14)
        .background(chromePalette.dockSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(chromePalette.emeraldStroke, lineWidth: 1.0)
        )
    }

    // MARK: - Inline Permission-Denied / Failure Fallback Card (Strictly Guarded Against Stale Cross-Project Sharing!)

    func inlineNotSavedFallbackCard(chromePalette: DarkroomPalette) -> some View {
        let verifiedURLs = store.validatedShareableFileURLs()
        let pendingBundle = (store.pendingShareBundle?.binding == store.currentExportBindingKey) ? store.pendingShareBundle : nil

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(chromePalette.copperAccent)
                Text("未存到系统相册")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(chromePalette.primaryText)
                Spacer()
                Button {
                    store.invalidateTransientExportState()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(chromePalette.secondaryText)
                        .frame(width: 32, height: 32)
                }
            }

            Text(
                store.exportPermissionRestrictedMessage
                    ?? store.exportFailureMessage
                    ?? "还没打开「存到相册」权限，图片已经做好了，可以直接发给朋友，或去设置开启权限。"
            )
            .font(.system(size: 12))
            .foregroundStyle(chromePalette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                // CRITICAL ANTI-CROSS-CONTAMINATION GUARD:
                // Only offer "直接分享成片" when THIS exact export task succeeded and its files exist on disk!
                if let verifiedURLs, let bundle = pendingBundle {
                    Button {
                        FolioHaptics.selection()
                        if let rechecked = store.validatedShareableFileURLs() {
                            sharePayload = SharePayloadItem(fileURLs: rechecked)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.and.arrow.up")
                            Text("直接分享成片（\(bundle.itemCount) \(bundle.unitLabel)）")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(chromePalette.primaryButtonBg)
                        .foregroundStyle(chromePalette.primaryButtonFg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if store.exportPermissionDenied {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    } label: {
                        Text("去设置开启")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 42)
                            .background(chromePalette.ghostButtonBg)
                            .foregroundStyle(chromePalette.primaryText)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(chromePalette.dockSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(chromePalette.copperStroke, lineWidth: 1.0)
        )
    }

    // MARK: - Simplified Layer 3 Long-Form Layout Picker Sheet

    var simplifiedLayoutStyleSheet: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 16) {
                    Text("选一种长图排布（已固定的照片永远保留）")
                        .font(FolioFonts.secondary())
                        .foregroundStyle(palette.secondaryText)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(NarrativeStyle.allCases, id: \.self) { style in
                            let selected = draftStyle == style
                            Button {
                                FolioHaptics.selection()
                                draftStyle = style
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(style.displayName)
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundStyle(selected ? palette.copperAccent : palette.primaryText)
                                    Text(style.layoutHint)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(palette.secondaryText)
                                        .lineLimit(2)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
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
                        .font(.system(size: 14))
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(palette.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(palette.border, lineWidth: hairline)
                        )

                    if let draftError {
                        Text(draftError)
                            .font(.system(size: 12))
                            .foregroundStyle(palette.dangerText)
                    }

                    Spacer()

                    Button {
                        applyLayoutStyleSelection()
                    } label: {
                        Text("应用版式")
                            .font(FolioFonts.action())
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(palette.primaryButtonBg)
                            .foregroundStyle(palette.primaryButtonFg)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isRelayoutRunning)
                }
                .padding(18)
            }
            .navigationTitle("换长图版式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showLayoutStyleSheet = false }
                        .foregroundStyle(palette.secondaryText)
                }
            }
        }
    }

    // MARK: - Busy Overlay

    var busyOverlay: some View {
        ZStack {
            Color.black.opacity(0.42).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .tint(Color(hex: "#F4F2ED"))
                Text(
                    isSavingExport
                        ? exportProgressMessage
                        : (store.busyMessage ?? "正在挑出最清楚的几张…")
                )
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Color(hex: "#F4F2ED"))
                .multilineTextAlignment(.center)

                if store.isBusy && !isSavingExport {
                    Button("取消") {
                        FolioHaptics.selection()
                        photoLoadTask?.cancel()
                        photoLoadTask = nil
                        store.cancelOngoingImport()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: "#F6C383"))
                    .padding(.horizontal, 18)
                    .frame(minHeight: 36)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            .background(Color(hex: "#16171B"))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.75)
            )
        }
    }

}
#endif
