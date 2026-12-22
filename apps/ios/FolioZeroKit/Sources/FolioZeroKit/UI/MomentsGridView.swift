import SwiftUI

#if canImport(UIKit)
import CoreHaptics
import UIKit

/// Format ①: WeChat Moments 3×3 Grid Studio ("朋友圈 · 九宫格").
/// Keeps 100x Kinfolk/Halide paper & obsidian aesthetics: zero clutter, C-slot center anchor,
/// saliency-cropped 1:1 tiles, restrained 3-tone copy bar, and one-tap group grading with
/// explicit portrait + dual night protection.
public struct MomentsGridView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let metrics: FolioMetrics
    public let onOpenDarkroom: (String) -> Void
    public let onOpenCullBasket: () -> Void
    public let onShowToast: (String) -> Void

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var copyStyle: MomentsCopyStyle = .minimal
    @State private var copiedRecently: Bool = false

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        metrics: FolioMetrics,
        onOpenDarkroom: @escaping (String) -> Void,
        onOpenCullBasket: @escaping () -> Void,
        onShowToast: @escaping (String) -> Void
    ) {
        self.store = store
        self.palette = palette
        self.metrics = metrics
        self.onOpenDarkroom = onOpenDarkroom
        self.onOpenCullBasket = onOpenCullBasket
        self.onShowToast = onShowToast
    }

    private var hairline: CGFloat {
        1.0 / max(1.0, displayScale)
    }

    private var cells: [MomentsGridCell] {
        MomentsGridPlanner.planGrid(
            frames: store.snapshot.frames,
            coverAssetToken: store.snapshot.coverAssetToken
        )
    }

    private var currentCaption: String {
        SocialCopyGenerator.momentsCaption(
            style: copyStyle,
            narrativeAnchor: store.snapshot.narrativeAnchor,
            title: store.snapshot.title,
            frames: store.snapshot.frames
        )
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let alert = store.fallbackAlert {
                FallbackErrorCardView(alert: alert, palette: palette) {
                    store.dismissFallbackAlert()
                }
            }

            headerRow

            if cells.isEmpty {
                emptyState
            } else {
                nineGridPlate
                momentsCopyCard
                gradeSyncBriefCard
            }
        }
        .padding(.horizontal, metrics.horizontalMargin)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Editorial Masthead Row

    private var headerRow: some View {
        let total = store.snapshot.frames.count
        let eligibleCount = store.snapshot.eligibleFrames.count
        let culledCount = store.snapshot.culledFrames.count
        let activeTitle = store.snapshot.narrativeAnchor?.isEmpty == false
            ? (store.snapshot.narrativeAnchor ?? store.snapshot.title)
            : store.snapshot.title

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text("MOMENTS 3×3  /  \(min(9, eligibleCount)) FRAMES")
                    .font(FolioFonts.issueMono())
                    .tracking(1.3)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if culledCount > 0 {
                    Button {
                        FolioHaptics.selection()
                        onOpenCullBasket()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "tray")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("已筛 \(culledCount) 废片 / 共 \(total) 张")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(palette.copperFill)
                        .foregroundStyle(palette.copperAccent)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(palette.copperStroke, lineWidth: hairline))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查看本地废片篮，当前折叠 \(culledCount) 张废片")
                }
            }

            HStack(alignment: .firstTextBaseline) {
                Text(activeTitle)
                    .font(FolioFonts.chapterTitle())
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Text("点任意格进暗房")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.secondaryText)
            }
        }
    }

    // MARK: - 3×3 Curated Moments Grid (C-Slot Center + Saliency Anchored)

    private var nineGridPlate: some View {
        let gap: CGFloat = 4
        let columns = Array(repeating: GridItem(.flexible(), spacing: gap), count: 3)
        let tileSide = floor((metrics.contentWidth - gap * 2) / 3.0)

        return VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: columns, spacing: gap) {
                ForEach(cells) { cell in
                    gridTile(cell: cell, side: tileSide)
                }
            }
            .padding(6)
            .background(palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(palette.border, lineWidth: hairline)
            )

            // Quiet visual-balance footer legend
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.copperAccent)
                    Text("C位主图居中")
                }

                let portraitCount = cells.filter(\.isPortraitProtected).count
                let nightCount = cells.filter(\.isNightProtected).count
                if portraitCount > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "person.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.copperAccent)
                        Text("\(portraitCount) 人像护色")
                    }
                }
                if nightCount > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "moon.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.copperAccent)
                        Text("\(nightCount) 夜景护光")
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(palette.secondaryText)
        }
    }

    private func gridTile(cell: MomentsGridCell, side: CGFloat) -> some View {
        let frame = cell.frame
        let isMono = store.isMonochrome(assetToken: frame.assetToken)

        return Button {
            FolioHaptics.selection()
            onOpenDarkroom(frame.assetToken)
        } label: {
            ZStack {
                GradedPhotoView(
                    assetToken: frame.assetToken,
                    grade: frame.manualGrade,
                    isMonochrome: isMono,
                    tier: .display,
                    saliencyBox: frame.saliencyBox
                )
                .frame(width: side, height: side)
                .clipped()

                // Restrained corner micro-markers (never cover subject center)
                VStack {
                    HStack {
                        Spacer()
                        if cell.isCenterHero {
                            HStack(spacing: 3) {
                                Image(systemName: frame.locked ? "lock.fill" : "star.fill")
                                    .font(.system(size: 8.5, weight: .bold))
                                Text("C位")
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.64))
                            .foregroundStyle(Color(hex: "#F6C383"))
                            .clipShape(Capsule())
                            .padding(5)
                        }
                    }
                    Spacer()
                    HStack {
                        Spacer()
                        if cell.isPortraitProtected {
                            Image(systemName: "person.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .padding(4.5)
                                .background(Color.black.opacity(0.60))
                                .foregroundStyle(Color(hex: "#F6C383"))
                                .clipShape(Circle())
                                .padding(5)
                        } else if cell.isNightProtected {
                            Image(systemName: "moon.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .padding(4.5)
                                .background(Color.black.opacity(0.60))
                                .foregroundStyle(Color(hex: "#F6C383"))
                                .clipShape(Circle())
                                .padding(5)
                        }
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .stroke(
                        cell.isCenterHero ? palette.copperAccent.opacity(0.75) : Color.clear,
                        lineWidth: cell.isCenterHero ? 1.2 : 0
                    )
            )
        }
        .buttonStyle(FolioPhotoPressStyle())
        .contextMenu {
            Button {
                onOpenDarkroom(frame.assetToken)
            } label: {
                Label("在暗房调色", systemImage: "dial.low")
            }

            if !cell.isCenterHero {
                Button {
                    FolioHaptics.lightImpact()
                    store.setCoverAsset(assetToken: frame.assetToken)
                } label: {
                    Label("设为 C 位封面", systemImage: "star")
                }
            }

            Button {
                FolioHaptics.lightImpact()
                store.setFrameLocked(assetToken: frame.assetToken, locked: !frame.locked, isCover: cell.isCenterHero)
            } label: {
                Label(frame.locked ? "解除锁定" : "锁定参数", systemImage: frame.locked ? "lock.open" : "lock")
            }

            if !frame.locked {
                Button(role: .destructive) {
                    store.cullFrame(assetToken: frame.assetToken, reason: "手动移入废片篮")
                } label: {
                    Label("移入废片篮（原图保留）", systemImage: "tray.and.arrow.down")
                }
            }
        }
        .accessibilityLabel("九宫格第 \(cell.slotIndex + 1) 格，\(frame.sceneCategory.displayName)\(cell.isCenterHero ? "，C位主图" : "")，点按进入暗房调色")
    }

    // MARK: - Restrained 3-Tone Moments Copy Strip

    private var momentsCopyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(MomentsCopyStyle.allCases) { style in
                        let selected = copyStyle == style
                        Button {
                            FolioHaptics.selection()
                            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.18)) {
                                copyStyle = style
                                copiedRecently = false
                            }
                        } label: {
                            Text(style.label)
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .padding(.horizontal, 9)
                                .frame(minHeight: 30)
                                .background(selected ? palette.copperFill : Color.clear)
                                .foregroundStyle(selected ? palette.copperAccent : palette.secondaryText)
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule().stroke(selected ? palette.copperStroke : Color.clear, lineWidth: hairline)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 4)

                Button {
                    copyMomentsCaption()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copiedRecently ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold))
                        Text(copiedRecently ? "已复制" : "复制")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .padding(.horizontal, 11)
                    .frame(minHeight: 32)
                    .background(copiedRecently ? palette.emeraldFill : palette.ghostButtonBg)
                    .foregroundStyle(copiedRecently ? palette.emeraldText : palette.primaryText)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("复制朋友圈配文")
            }

            Text(currentCaption)
                .font(FolioFonts.captionBody())
                .foregroundStyle(palette.bodyText)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    copyMomentsCaption()
                }
        }
        .padding(14)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.border, lineWidth: hairline)
        )
    }

    private func copyMomentsCaption() {
        UIPasteboard.general.string = currentCaption
        triggerCopyHaptic()
        copiedRecently = true
        onShowToast("已复制朋友圈配文（\(copyStyle.label)）")
    }

    private func triggerCopyHaptic() {
        if CHHapticEngine.capabilitiesForHardware().supportsHaptics,
           let engine = try? CHHapticEngine()
        {
            do {
                try engine.start()
                let event = CHHapticEvent(
                    eventType: .hapticTransient,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.42),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.72),
                    ],
                    relativeTime: 0
                )
                let pattern = try CHHapticPattern(events: [event], parameters: [])
                let player = try engine.makePlayer(with: pattern)
                try player.start(atTime: 0)
                return
            } catch {
                // Fall back to UIKit light impact
            }
        }
        FolioHaptics.lightImpact()
    }

    // MARK: - Group Grading Card (Explicit Portrait + Dual Night Protection)

    @ViewBuilder
    private var gradeSyncBriefCard: some View {
        if let plan = store.snapshot.gradeStrategy {
            let frameMap = Dictionary(uniqueKeysWithValues: store.snapshot.frames.map { ($0.assetToken, $0) })
            let portraitCount = plan.excluded.filter {
                $0.reasonCode == .autoExcludedPortrait && !(frameMap[$0.assetToken]?.isCulled ?? true)
            }.count
            let nightCount = plan.excluded.filter {
                $0.reasonCode == .autoExcludedNightScene && !(frameMap[$0.assetToken]?.isCulled ?? true)
            }.count
            let slots = StrategyPreviewRow.buildSlots(
                frames: store.snapshot.frames,
                plan: plan,
                referenceToken: plan.referenceAssetToken,
                referenceGrade: plan.referenceGrade,
                referenceMonochrome: store.isMonochrome(assetToken: plan.referenceAssetToken),
                monochromeAssets: store.snapshot.monochromeAssets
            )

            VStack(alignment: .leading, spacing: 12) {
                Rectangle().fill(palette.border).frame(height: hairline)

                HStack(alignment: .firstTextBaseline) {
                    Text("九宫格色温同步")
                        .font(FolioFonts.action())
                        .foregroundStyle(palette.primaryText)
                    Spacer()
                    Text(plan.referenceGrade.formattedTemp)
                        .font(FolioFonts.issueMono())
                        .foregroundStyle(palette.copperAccent)
                }

                let protectionText: String = {
                    var items: [String] = []
                    if portraitCount > 0 { items.append("\(portraitCount) 张人像肤色") }
                    if nightCount > 0 { items.append("\(nightCount) 张夜景暖光") }
                    return items.isEmpty ? "。" : "，同时自动保护 \(items.joined(separator: " + "))。"
                }()

                Text("主图同步至 \(plan.targets.count) 张日景/黄昏照\(protectionText)")
                    .font(FolioFonts.secondary())
                    .foregroundStyle(palette.secondaryText)
                    .lineSpacing(3)

                StrategyPreviewRow(slots: slots, palette: palette) { slot in
                    FolioHaptics.selection()
                    onOpenDarkroom(slot.frame.assetToken)
                }

                HStack(spacing: 10) {
                    Button {
                        FolioHaptics.lightImpact()
                        _ = store.applyGroupGradeStrategy()
                    } label: {
                        Text(plan.targets.isEmpty ? "无可同步照片" : "同步 \(plan.targets.count) 张日景色调")
                            .font(FolioFonts.action())
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(plan.targets.isEmpty ? palette.ghostButtonBg : palette.primaryButtonBg)
                            .foregroundStyle(plan.targets.isEmpty ? palette.secondaryText : palette.primaryButtonFg)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(plan.targets.isEmpty)

                    if store.canUndoGrade {
                        Button {
                            FolioHaptics.selection()
                            _ = store.undoLastGradeSync()
                        } label: {
                            Text("撤销")
                                .font(FolioFonts.action())
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(palette.ghostButtonBg)
                                .foregroundStyle(palette.ghostButtonFg)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
            }
            .padding(.top, 2)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.grid.3x3")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(palette.secondaryText)
            Text("当前没有可排入九宫格的照片")
                .font(FolioFonts.action())
                .foregroundStyle(palette.primaryText)
            Button("从废片篮恢复") {
                onOpenCullBasket()
            }
            .font(FolioFonts.action())
            .padding(.horizontal, 18)
            .frame(minHeight: 42)
            .background(palette.primaryButtonBg)
            .foregroundStyle(palette.primaryButtonFg)
            .clipShape(Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}
#endif
