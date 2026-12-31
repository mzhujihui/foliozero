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
            return RealPhotoArtboardEngine.activeCarouselTokens(for: store.snapshot)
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
        VStack(spacing: 0) {
            FolioSheetHeader(
                title: fzL("pool.title"),
                subtitle: fzL("pool.sub"),
                palette: palette,
                onDismiss: { dismiss() }
            )

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    if overflowEligible.isEmpty && culledFrames.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(palette.secondaryText)
                            Text(fzL("pool.all_placed"))
                                .font(FolioType.bodySemibold)
                                .foregroundStyle(palette.primaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 56)
                    }

                    if !overflowEligible.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(fzL("pool.other_available"))
                                    .font(FolioType.micro)
                                    .tracking(FolioType.microTracking)
                                    .foregroundStyle(palette.secondaryText)
                                Spacer()
                                Text(fzL("pool.used_available", activeGridTokens.count, overflowEligible.count))
                                    .font(FolioType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.secondaryText)
                            }
                            Text(
                                store.snapshot.publishMode == .xiaohongshuCarousel
                                    ? fzL("pool.hint_cover")
                                    : fzL("pool.hint_hero")
                            )
                            .font(FolioType.label)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.90)

                            photoGrid(frames: overflowEligible, isCulledSection: false)
                        }
                    }

                    if !culledFrames.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(fzL("pool.culled_section"))
                                    .font(FolioType.micro)
                                    .tracking(FolioType.microTracking)
                                    .foregroundStyle(palette.secondaryText)
                                Spacer()
                                Text(fzL("common.photo_count_padded", culledFrames.count))
                                    .font(FolioType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.secondaryText)
                            }

                            photoGrid(frames: culledFrames, isCulledSection: true)
                        }
                    }

                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.shield")
                            .font(.system(size: 11, weight: .medium))
                        Text(fzL("pool.safe_note"))
                            .font(FolioType.micro)
                    }
                    .foregroundStyle(palette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 6)
                }
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
        }
        .background(palette.canvas.ignoresSafeArea())
    }

    private func photoGrid(frames: [SemanticFrame], isCulledSection: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 14) {
            ForEach(frames) { frame in
                let hasLocalFile = LocalAssetStore.shared.hasAsset(for: frame.assetToken)
                let meta = store.snapshot.frameLocalMetadata[frame.assetToken]
                let reason = isCulledSection
                    ? FrameLocalMetadata.plainCullReason(for: frame, metadata: meta)
                    : (meta?.selectionReason ?? frame.sceneCategory.displayName)

                VStack(alignment: .leading, spacing: 7) {
                    if hasLocalFile {
                        GradedPhotoView(
                            assetToken: frame.assetToken,
                            grade: frame.manualGrade,
                            isMonochrome: store.isMonochrome(assetToken: frame.assetToken),
                            tier: .analysis,
                            saliencyBox: frame.saliencyBox
                        )
                        .frame(height: 116)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(palette.border.opacity(0.8), lineWidth: hairline)
                        )
                    } else {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.ghostButtonBg)
                            .frame(height: 116)
                            .overlay {
                                VStack(spacing: 4) {
                                    Image(systemName: "photo.badge.exclamationmark")
                                        .font(.system(size: 18))
                                        .foregroundStyle(palette.secondaryText)
                                    Text(fzL("pool.missing_raw"))
                                        .font(FolioType.micro)
                                        .foregroundStyle(palette.secondaryText)
                                }
                            }
                    }

                    Text(reason)
                        .font(FolioType.micro)
                        .foregroundStyle(palette.bodyText)
                        .lineLimit(1)

                    if !hasLocalFile {
                        Button(fzL("pool.repick")) {
                            dismiss()
                            onRequestRepickPhotos()
                        }
                        .font(FolioType.labelSemibold)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(palette.ghostButtonBg)
                        .foregroundStyle(palette.primaryText)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    } else if isCulledSection {
                        Button(fzL("pool.restore")) {
                            _ = store.restoreCulledFrame(assetToken: frame.assetToken)
                        }
                        .font(FolioType.labelSemibold)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(palette.copperFill)
                        .foregroundStyle(palette.copperAccent)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(palette.copperStroke, lineWidth: 1.0)
                        )
                    } else {
                        Button(store.snapshot.publishMode == .xiaohongshuCarousel ? fzL("pool.swap_cover") : fzL("pool.swap_hero")) {
                            if let target = store.snapshot.userLockedCoverToken
                                ?? store.snapshot.coverAssetToken
                                ?? store.snapshot.plannedMomentsCells().first?.frame.assetToken
                            {
                                _ = store.swapFrameInGrid(replacing: target, with: frame.assetToken)
                            }
                        }
                        .font(FolioType.labelSemibold)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(palette.surface)
                        .foregroundStyle(palette.primaryText)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(palette.border, lineWidth: hairline)
                        )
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
    @State private var pendingDeleteProject: FolioProjectSummary?
    @State private var pendingRenameProject: FolioProjectSummary?
    @State private var renameDraftText: String = ""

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
        f.dateFormat = "MM.dd"
        return f
    }()

    public var body: some View {
        VStack(spacing: 0) {
            FolioSheetHeader(
                title: fzL("projects.title"),
                subtitle: fzL("projects.sub"),
                palette: palette,
                onDismiss: { dismiss() }
            )

            ScrollViewReader { scrollProxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    // Primary actions: Create New Roll / Append to Current
                    HStack(spacing: 10) {
                        Button {
                            dismiss()
                            onCreateNewProject()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "plus.rectangle.on.folder")
                                    .font(.system(size: 14, weight: .semibold))
                                Text(fzL("projects.new_issue"))
                                    .font(FolioType.bodySemibold)
                            }
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(palette.primaryButtonBg)
                            .foregroundStyle(palette.primaryButtonFg)
                            .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        if !store.isViewingEmptyLanding && !store.isReadOnlyDemoSession && !store.snapshot.frames.isEmpty {
                            Button {
                                dismiss()
                                onAppendToCurrentProject()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "photo.badge.plus")
                                        .font(.system(size: 14, weight: .medium))
                                    Text(fzL("projects.add_to_current"))
                                        .font(FolioType.bodySemibold)
                                }
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(palette.surface)
                                .foregroundStyle(palette.primaryText)
                                .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
                                        .stroke(palette.border, lineWidth: hairline)
                                )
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
                        HStack {
                            Text(fzL("projects.drafts_section"))
                                .font(FolioType.micro)
                                .tracking(FolioType.microTracking)
                                .foregroundStyle(palette.secondaryText)
                            Spacer()
                            Text(fzL("common.issue_count", store.projectSummaries.count))
                                .font(FolioType.mono)
                                .monospacedDigit()
                                .foregroundStyle(palette.secondaryText)
                        }

                        if store.projectSummaries.isEmpty {
                            VStack(spacing: 8) {
                                Text(fzL("projects.empty_title"))
                                    .font(FolioType.bodySemibold)
                                    .foregroundStyle(palette.primaryText)
                                Text(fzL("projects.empty_sub"))
                                    .font(FolioType.label)
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.90)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                            .padding(.horizontal, 16)
                            .background(palette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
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
                        Text(fzL("projects.samples_section"))
                            .font(FolioType.micro)
                            .tracking(FolioType.microTracking)
                            .foregroundStyle(palette.secondaryText)

                        Button {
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
                                        Text(fzL("projects.kyoto_sample"))
                                            .font(FolioType.bodySemibold)
                                            .foregroundStyle(palette.primaryText)
                                        Text(fzL("projects.sample_badge"))
                                            .font(FolioType.micro)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(palette.copperFill)
                                            .foregroundStyle(palette.copperAccent)
                                            .clipShape(Capsule())
                                    }
                                    Text(fzL("projects.sample_sub"))
                                        .font(FolioType.label)
                                        .foregroundStyle(palette.secondaryText)
                                        .lineLimit(1)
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
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(
                                        store.isReadOnlyDemoSession ? palette.copperAccent : palette.border,
                                        lineWidth: store.isReadOnlyDemoSession ? 1.2 : hairline
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .id("projects_sheet_bottom_anchor")
                }
                .padding(.horizontal, FolioChromeLayout.horizontalPadding)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
            #if DEBUG
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("--folio-projects-scroll=bottom") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        scrollProxy.scrollTo("projects_sheet_bottom_anchor", anchor: .bottom)
                    }
                }
            }
            #endif
            }
        }
        .background(palette.canvas.ignoresSafeArea())
        .confirmationDialog(
            fzL("gallery.delete.title"),
            isPresented: Binding(
                get: { pendingDeleteProject != nil },
                set: { if !$0 { pendingDeleteProject = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = pendingDeleteProject {
                Button(fzL("gallery.delete.confirm", target.title), role: .destructive) {
                    _ = store.deleteProject(projectId: target.projectId)
                    pendingDeleteProject = nil
                }
                Button(fzL("common.cancel"), role: .cancel) {
                    pendingDeleteProject = nil
                }
            }
        } message: {
            Text(fzL("gallery.delete.message"))
        }
        .alert(
            fzL("gallery.rename.title"),
            isPresented: Binding(
                get: { pendingRenameProject != nil },
                set: { if !$0 { pendingRenameProject = nil } }
            )
        ) {
            TextField(fzL("gallery.rename.placeholder"), text: $renameDraftText)
            Button(fzL("common.cancel"), role: .cancel) {
                pendingRenameProject = nil
            }
            Button(fzL("common.save")) {
                if let target = pendingRenameProject {
                    let trimmed = renameDraftText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        _ = store.renameProject(projectId: target.projectId, newTitle: trimmed)
                    }
                }
                pendingRenameProject = nil
            }
        } message: {
            Text(fzL("gallery.rename.message", renameDraftText.count))
        }
    }

    private func projectRow(_ project: FolioProjectSummary) -> some View {
        let isCurrent = !store.isReadOnlyDemoSession && !store.isViewingEmptyLanding && store.snapshot.tripId == project.projectId

        return HStack(spacing: 12) {
            Button {
                _ = store.switchToProject(projectId: project.projectId)
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    if let token = project.coverAssetToken, LocalAssetStore.shared.hasAsset(for: token) {
                        GradedPhotoView(assetToken: token, grade: nil, tier: .analysis)
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: FolioRadius.plate, style: .continuous)
                            .fill(palette.ghostButtonBg)
                            .frame(width: 56, height: 56)
                            .overlay {
                                Image(systemName: "photo.on.rectangle")
                                    .foregroundStyle(palette.secondaryText)
                            }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            if let issueTag = project.formattedIssueNumber {
                                Text(issueTag)
                                    .font(FolioType.monoSemibold)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.copperAccent)
                                    .lineLimit(1)
                                Text("·")
                                    .font(FolioType.mono)
                                    .foregroundStyle(palette.secondaryText.opacity(0.65))
                            }
                            Text(Self.dateFormatter.string(from: project.updatedAt))
                                .font(FolioType.mono)
                                .monospacedDigit()
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                        }

                        Text(project.title)
                            .font(FolioType.bodySemibold)
                            .foregroundStyle(palette.primaryText)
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
                Button {
                    renameDraftText = project.title
                    pendingRenameProject = project
                } label: {
                    Label(fzL("gallery.card.rename"), systemImage: "pencil")
                }

                Button {
                    _ = store.duplicateProject(projectId: project.projectId)
                    FolioHaptics.trigger(.detent)
                } label: {
                    Label(fzL("gallery.card.duplicate"), systemImage: "plus.square.on.square")
                }

                Divider()

                Button(role: .destructive) {
                    pendingDeleteProject = project
                } label: {
                    Label(fzL("projects.delete_record"), systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.secondaryText)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(fzL("common.more_actions"))
        }
        .contextMenu {
            Button {
                renameDraftText = project.title
                pendingRenameProject = project
            } label: {
                Label(fzL("gallery.card.rename"), systemImage: "pencil")
            }

            Button {
                _ = store.duplicateProject(projectId: project.projectId)
                FolioHaptics.trigger(.detent)
            } label: {
                Label(fzL("gallery.card.duplicate"), systemImage: "plus.square.on.square")
            }

            Divider()

            Button(role: .destructive) {
                pendingDeleteProject = project
            } label: {
                Label(fzL("projects.delete_record"), systemImage: "trash")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 10)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FolioRadius.control, style: .continuous)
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
                title: fzL("projects.try_banner.title"),
                subtitle: fzL("projects.try_banner.sub"),
                buttonTitle: fzL("projects.try_banner.cta"),
                hairline: hairline,
                onTapAction: onRequestEnable
            )
        }
    }
}
#endif
