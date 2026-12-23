import SwiftUI

#if canImport(UIKit)
import UIKit

/// Clean consumer-facing "备选照片" drawer decoupled from Privacy settings.
/// Lets users browse unselected/overflow photos and restore any photo back into the set with one tap.
public struct UnselectedPoolSheetView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let onRequestRepickPhotos: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        onRequestRepickPhotos: @escaping () -> Void
    ) {
        self.store = store
        self.palette = palette
        self.onRequestRepickPhotos = onRequestRepickPhotos
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var activeGridTokens: Set<String> {
        switch store.snapshot.publishMode {
        case .artboardPoster:
            return Set(RealPhotoArtboardEngine.selectPosterFrames(
                from: store.snapshot,
                draft: store.snapshot.resolvedArtboardDraft()
            ).frames.map(\.assetToken))
        case .momentsGrid:
            return Set(store.snapshot.plannedMomentsCells().map(\.frame.assetToken))
        case .xiaohongshuCarousel:
            return Set(store.snapshot.plannedCarouselSlides().flatMap { $0.frames.map(\.assetToken) })
        case .longFormZine:
            return Set(store.snapshot.eligibleFrames.map(\.assetToken))
        }
    }

    private var overflowEligible: [SemanticFrame] {
        store.snapshot.eligibleFrames.filter { !activeGridTokens.contains($0.assetToken) }
    }

    private var culledFrames: [SemanticFrame] {
        store.snapshot.culledFrames
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        if overflowEligible.isEmpty && culledFrames.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "checkmark.circle")
                                    .font(.system(size: 28, weight: .light))
                                    .foregroundStyle(palette.secondaryText)
                                Text("当前所有照片都已放进画布里")
                                    .font(FolioFonts.action())
                                    .foregroundStyle(palette.primaryText)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 56)
                        }

                        if !overflowEligible.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("其余可用照片（\(overflowEligible.count) 张）")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.secondaryText)
                                Text("当前预览展示前 \(activeGridTokens.count) 张；点击任意一张可换进主图位置，或在主画布轻点某格原地替换。")
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.secondaryText)

                                photoGrid(frames: overflowEligible, isCulledSection: false)
                            }
                        }

                        if !culledFrames.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("已收起的备选（\(culledFrames.count) 张）")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.secondaryText)

                                photoGrid(frames: culledFrames, isCulledSection: true)
                            }
                        }

                        Text("所有原图都安安静静留在你的相册里，不会修改或删除任何一张。")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 8)
                    }
                    .padding(18)
                }
            }
            .navigationTitle("备选照片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .font(FolioFonts.action())
                    .foregroundStyle(palette.primaryText)
                }
            }
        }
    }

    private func photoGrid(frames: [SemanticFrame], isCulledSection: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 14) {
            ForEach(frames) { frame in
                let hasLocalFile = LocalAssetStore.shared.hasAsset(for: frame.assetToken)
                let meta = store.snapshot.frameLocalMetadata[frame.assetToken]
                let reason = isCulledSection
                    ? FrameLocalMetadata.plainCullReason(for: frame, metadata: meta)
                    : (meta?.selectionReason ?? frame.sceneCategory.displayName)

                VStack(alignment: .leading, spacing: 6) {
                    if hasLocalFile {
                        GradedPhotoView(
                            assetToken: frame.assetToken,
                            grade: frame.manualGrade,
                            isMonochrome: store.isMonochrome(assetToken: frame.assetToken),
                            tier: .analysis,
                            saliencyBox: frame.saliencyBox
                        )
                        .frame(height: 112)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(palette.ghostButtonBg)
                            .frame(height: 112)
                            .overlay {
                                VStack(spacing: 4) {
                                    Image(systemName: "photo.badge.exclamationmark")
                                        .font(.system(size: 18))
                                        .foregroundStyle(palette.secondaryText)
                                    Text("缺少原件")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.secondaryText)
                                }
                            }
                    }

                    Text(reason)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.bodyText)
                        .lineLimit(1)

                    if !hasLocalFile {
                        Button("重新选原片") {
                            dismiss()
                            onRequestRepickPhotos()
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(palette.ghostButtonBg)
                        .foregroundStyle(palette.primaryText)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else if isCulledSection {
                        Button("放回这组") {
                            FolioHaptics.lightImpact()
                            _ = store.restoreCulledFrame(assetToken: frame.assetToken)
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(palette.copperFill)
                        .foregroundStyle(palette.copperAccent)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(palette.copperStroke, lineWidth: hairline)
                        )
                    } else {
                        Button("换入主图") {
                            FolioHaptics.lightImpact()
                            if let target = store.snapshot.coverAssetToken ?? store.snapshot.plannedMomentsCells().first?.frame.assetToken {
                                _ = store.swapFrameInGrid(replacing: target, with: frame.assetToken)
                            }
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(palette.ghostButtonBg)
                        .foregroundStyle(palette.primaryText)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
    }
}

/// Clean multi-project switcher ("我的作品") with independent read-only Kyoto sample always separated at the bottom.
public struct ProjectsLibrarySheetView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let onCreateNewProject: () -> Void
    public let onAppendToCurrentProject: () -> Void
    public let recommendationController: PhotoLibraryRecommendationController?
    public let onSelectRecommendation: ((RecommendedAlbumCard) -> Void)?
    public let onRequestEnableRecommendation: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        onCreateNewProject: @escaping () -> Void,
        onAppendToCurrentProject: @escaping () -> Void,
        recommendationController: PhotoLibraryRecommendationController? = nil,
        onSelectRecommendation: ((RecommendedAlbumCard) -> Void)? = nil,
        onRequestEnableRecommendation: (() -> Void)? = nil
    ) {
        self.store = store
        self.palette = palette
        self.onCreateNewProject = onCreateNewProject
        self.onAppendToCurrentProject = onAppendToCurrentProject
        self.recommendationController = recommendationController
        self.onSelectRecommendation = onSelectRecommendation
        self.onRequestEnableRecommendation = onRequestEnableRecommendation
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M月d日 HH:mm"
        return f
    }()

    public var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        // Primary actions: Create New Roll / Append to Current
                        HStack(spacing: 10) {
                            Button {
                                FolioHaptics.selection()
                                dismiss()
                                onCreateNewProject()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "plus.rectangle.on.folder")
                                        .font(.system(size: 14, weight: .semibold))
                                    Text("新建一组")
                                        .font(FolioFonts.action())
                                }
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(palette.primaryButtonBg)
                                .foregroundStyle(palette.primaryButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            if !store.isViewingEmptyLanding && !store.isReadOnlyDemoSession && !store.snapshot.frames.isEmpty {
                                Button {
                                    FolioHaptics.selection()
                                    dismiss()
                                    onAppendToCurrentProject()
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "photo.badge.plus")
                                            .font(.system(size: 14, weight: .medium))
                                        Text("给当前加照片")
                                            .font(FolioFonts.action())
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(palette.ghostButtonBg)
                                    .foregroundStyle(palette.primaryText)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // Top row recommendation strip for returning users inside "我的作品"
                        if let recController = recommendationController {
                            projectsRecommendationTopRow(controller: recController)
                        }

                        // User projects list
                        VStack(alignment: .leading, spacing: 10) {
                            Text("我的作品（\(store.projectSummaries.count)）")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.secondaryText)

                            if store.projectSummaries.isEmpty {
                                VStack(spacing: 8) {
                                    Text("还没有保存的作品")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(palette.primaryText)
                                    Text("点上面的「新建一组」，挑几张最近喜欢的照片就行。")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(palette.secondaryText)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 28)
                                .padding(.horizontal, 16)
                                .background(palette.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(palette.border, lineWidth: hairline)
                                )
                            } else {
                                ForEach(store.projectSummaries) { project in
                                    projectRow(project)
                                }
                            }
                        }

                        Rectangle().fill(palette.border).frame(height: hairline)

                        // Independent read-only sample always separated at bottom
                        VStack(alignment: .leading, spacing: 10) {
                            Text("翻翻小样")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.secondaryText)

                            Button {
                                FolioHaptics.selection()
                                store.openReadOnlyDemoShowcase()
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    GradedPhotoView(
                                        assetToken: BuiltInFixtures.heroToken,
                                        grade: nil,
                                        tier: .analysis
                                    )
                                    .frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text("京都散步小样")
                                                .font(.system(size: 15, weight: .semibold))
                                                .foregroundStyle(palette.primaryText)
                                            Text("样刊")
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(palette.copperFill)
                                                .foregroundStyle(palette.copperAccent)
                                                .clipShape(Capsule())
                                        }
                                        Text("12 张样片 · 随便试试效果，不会动你的照片")
                                            .font(.system(size: 12))
                                            .foregroundStyle(palette.secondaryText)
                                    }

                                    Spacer()

                                    if store.isReadOnlyDemoSession {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(palette.copperAccent)
                                    }
                                }
                                .padding(12)
                                .background(palette.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(
                                            store.isReadOnlyDemoSession ? palette.copperAccent : palette.border,
                                            lineWidth: store.isReadOnlyDemoSession ? 1.2 : hairline
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("我的作品")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") {
                        dismiss()
                    }
                    .font(FolioFonts.action())
                    .foregroundStyle(palette.primaryText)
                }
            }
        }
    }

    private func projectRow(_ project: FolioProjectSummary) -> some View {
        let isCurrent = !store.isReadOnlyDemoSession && !store.isViewingEmptyLanding && store.snapshot.tripId == project.projectId

        return HStack(spacing: 12) {
            Button {
                FolioHaptics.selection()
                _ = store.switchToProject(projectId: project.projectId)
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    if let token = project.coverAssetToken, LocalAssetStore.shared.hasAsset(for: token) {
                        GradedPhotoView(assetToken: token, grade: nil, tier: .analysis)
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.ghostButtonBg)
                            .frame(width: 56, height: 56)
                            .overlay {
                                Image(systemName: "photo.on.rectangle")
                                    .foregroundStyle(palette.secondaryText)
                            }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)
                        Text("共 \(project.totalPhotoCount) 张 · 选中 \(project.selectedPhotoCount) 张 · \(Self.dateFormatter.string(from: project.updatedAt))")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    if isCurrent {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.copperAccent)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button(role: .destructive) {
                    FolioHaptics.lightImpact()
                    _ = store.deleteProject(projectId: project.projectId)
                } label: {
                    Label("删除这组记录", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.secondaryText)
                    .frame(width: 34, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("更多操作")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 10)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isCurrent ? palette.copperAccent : palette.border, lineWidth: isCurrent ? 1.2 : hairline)
        )
    }

    @ViewBuilder
    private func projectsRecommendationTopRow(controller: PhotoLibraryRecommendationController) -> some View {
        ProjectsRecommendationStripContainer(
            controller: controller,
            palette: palette,
            hairline: hairline,
            onSelectCard: { card in
                dismiss()
                onSelectRecommendation?(card)
            },
            onRequestEnable: {
                dismiss()
                onRequestEnableRecommendation?()
            },
            onManualPick: {
                dismiss()
                onCreateNewProject()
            }
        )
    }
}

private struct ProjectsRecommendationStripContainer: View {
    @ObservedObject var controller: PhotoLibraryRecommendationController
    let palette: DarkroomPalette
    let hairline: CGFloat
    let onSelectCard: (RecommendedAlbumCard) -> Void
    let onRequestEnable: () -> Void
    let onManualPick: () -> Void

    var body: some View {
        if controller.accessStatus.canReadLibrary && controller.isFeatureEnabled {
            RecommendedAlbumCarouselSection(
                controller: controller,
                palette: palette,
                containerWidth: 360,
                horizontalMargin: 0,
                hairline: hairline,
                compact: true,
                onSelectCard: onSelectCard,
                onManualPickFallback: onManualPick
            )
        } else if controller.accessStatus == .notDetermined {
            RecommendationOptInBannerCard(
                palette: palette,
                title: "帮你从最近的照片里理一理",
                subtitle: "自动跳过截图和拍糊的，原图稳稳留在相册里",
                buttonTitle: "试试看",
                hairline: hairline,
                onTapAction: onRequestEnable
            )
        }
    }
}

/// Real system UIActivityViewController bridge bound to exported files, reporting genuine completion vs cancel.
/// Fixes the empty-callback Share bug when Photos Add-Only permission is denied.
public struct SystemShareSheetView: UIViewControllerRepresentable {
    public let activityItems: [Any]
    public let onComplete: (Bool) -> Void

    public init(activityItems: [Any], onComplete: @escaping (Bool) -> Void = { _ in }) {
        self.activityItems = activityItems
        self.onComplete = onComplete
    }

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
        vc.completionWithItemsHandler = { _, completed, _, _ in
            onComplete(completed)
        }
        return vc
    }

    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif
