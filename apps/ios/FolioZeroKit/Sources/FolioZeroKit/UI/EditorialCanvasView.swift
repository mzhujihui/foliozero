import SwiftUI

#if canImport(UIKit)
/// Dynamic A2UI v1.0 Editorial Canvas renderer strictly honoring the 7 whitelisted components.
public struct EditorialCanvasView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let onOpenDarkroom: (String) -> Void

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        onOpenDarkroom: @escaping (String) -> Void
    ) {
        self.store = store
        self.palette = palette
        self.onOpenDarkroom = onOpenDarkroom
    }

    public var body: some View {
        let spacing = CGFloat(14.0 * max(1.0, min(1.8, store.snapshot.whitespaceScale)))
        VStack(alignment: .leading, spacing: spacing) {
            if let alert = store.fallbackAlert {
                FallbackErrorCardView(alert: alert, palette: palette) {
                    store.dismissFallbackAlert()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if let root = store.snapshot.components[store.snapshot.rootComponentId] {
                renderNode(root)
            } else {
                emptyFolioPlaceholder
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: store.snapshot.narrativeStyle)
        .animation(.spring(response: 0.34, dampingFraction: 0.84), value: store.fallbackAlert?.id)
    }

    private func renderNode(_ node: A2UIComponentNode) -> AnyView {
        guard let name = node.componentName else {
            return AnyView(EmptyView())
        }

        // Runtime host-level double safety net: never render Host Chrome or unknown nodes from A2UI tree
        guard CatalogRegistry.isAllowedEditorialComponent(name) else {
            return AnyView(
                FallbackErrorCardView(
                    alert: FallbackErrorAlert(
                        code: CatalogRegistry.isHostChrome(name)
                            ? "HOST_CHROME_FORBIDDEN_IN_CATALOG:\(name)"
                            : "UNKNOWN_A2UI_COMPONENT:\(name)",
                        title: "已阻断非法组件渲染",
                        detail: "组件 \(name) 不在 A2UI 杂志积木白名单内。"
                    ),
                    palette: palette,
                    onDismiss: {}
                )
            )
        }

        let children = node.childIds.compactMap { store.snapshot.components[$0] }
        let sectionGap = CGFloat(14.0 * max(1.0, min(1.8, store.snapshot.whitespaceScale)))

        let content: AnyView
        switch name {
        case "HeroSpread":
            content = AnyView(heroSpreadView(props: node.props))
        case "PaletteStrip":
            content = AnyView(paletteStripView(props: node.props))
        case "SplitSpread":
            content = AnyView(splitSpreadView(props: node.props))
        case "EditorialNote":
            content = AnyView(editorialNoteView(props: node.props))
        case "SectionDivider":
            content = AnyView(sectionDividerView(props: node.props))
        case "FilmStrip":
            content = AnyView(filmStripView(props: node.props))
        case "GradeStrategyCard":
            content = AnyView(gradeStrategyCardView(props: node.props))
        default:
            content = AnyView(EmptyView())
        }

        if children.isEmpty {
            return content
        }
        return AnyView(
            VStack(alignment: .leading, spacing: sectionGap) {
                content
                ForEach(children) { child in
                    renderNode(child)
                }
            }
        )
    }

    // MARK: - 1. HeroSpread (Full-Bleed Editorial Cover + Frosted Lock Toggle)

    private func heroSpreadView(props: [String: JSONValue]) -> some View {
        let token = props["assetToken"]?.stringValue ?? store.snapshot.coverAssetToken ?? ""
        let title = props["title"]?.stringValue ?? store.snapshot.title
        let subtitle = props["subtitle"]?.stringValue
        let issueLabel = props["issueLabel"]?.stringValue ?? "ISSUE 04 · ZERO-PIXEL FOLIO"
        let frame = frameForToken(token)
        let isLocked = frame?.locked ?? store.snapshot.isCoverLocked
        let isMinimal = store.snapshot.narrativeStyle == .minimalWhitespace
        let heroHeight: CGFloat = isMinimal ? 390 : 352

        return ZStack(alignment: .bottomLeading) {
            GradedPhotoView(
                assetToken: token,
                grade: frame?.manualGrade,
                tier: .display
            )
            .frame(maxWidth: .infinity)
            .frame(height: heroHeight)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture {
                onOpenDarkroom(token)
            }

            // Editorial vignette gradient (top subtle + bottom atmospheric darkroom fade)
            LinearGradient(
                stops: [
                    .init(color: Color(hex: "#0A0A0B").opacity(0.28), location: 0.0),
                    .init(color: .clear, location: 0.36),
                    .init(color: Color(hex: "#0A0A0B").opacity(0.84), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    if let grade = frame?.manualGrade, !grade.isNeutral {
                        Button {
                            onOpenDarkroom(token)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "dial.medium")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(grade.formattedTemp)
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial.opacity(0.75))
                            .background(Color.black.opacity(0.42))
                            .foregroundStyle(Color(hex: "#7DD3FC"))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.75))
                        }
                    }

                    Spacer()

                    Button {
                        store.toggleCoverLock()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isLocked ? "lock.fill" : "lock.open")
                                .font(.system(size: 10, weight: .semibold))
                            Text(isLocked ? "已锁定封面" : "锁定封面")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial)
                        .background(Color(hex: "#0A0A0B").opacity(0.48))
                        .foregroundStyle(Color(hex: "#F4F2ED"))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule().stroke(
                                isLocked ? Color(hex: "#F6C383").opacity(0.55) : Color.white.opacity(0.22),
                                lineWidth: 0.85
                            )
                        )
                    }
                    .accessibilityIdentifier("hero_lock_toggle")
                }

                Spacer()

                VStack(alignment: .leading, spacing: 4) {
                    Text(issueLabel)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .tracking(1.6)
                        .foregroundStyle(Color(hex: "#F4F2ED").opacity(0.74))

                    Text(title)
                        .font(.system(size: 27, weight: .regular, design: .serif))
                        .tracking(0.5)
                        .foregroundStyle(Color(hex: "#FAF8F5"))
                        .lineLimit(2)

                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(Color(hex: "#F4F2ED").opacity(0.78))
                            .lineLimit(2)
                    }
                }
                .allowsHitTesting(false)
            }
            .padding(16)
        }
        .frame(height: heroHeight)
        .clipShape(RoundedRectangle(cornerRadius: isMinimal ? 12 : 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: isMinimal ? 12 : 22, style: .continuous)
                .stroke(palette.border, lineWidth: 0.75)
        )
        .padding(.horizontal, isMinimal ? 8 : 0)
    }

    // MARK: - 2. PaletteStrip (5-Color CoreImage Dominant Swatches)

    private func paletteStripView(props: [String: JSONValue]) -> some View {
        let title = props["title"]?.stringValue ?? "CoreImage · 5-Color Palette"
        let showHex = props["showHexLabels"]?.boolValue ?? false
        let colors = store.snapshot.palette.isEmpty
            ? ["#C8A986", "#8C6A4E", "#546D82", "#2A2622", "#D8CEC0"]
            : Array(store.snapshot.palette.prefix(5))

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    ForEach(colors, id: \.self) { hex in
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 20, height: 20)
                            .overlay(
                                Circle().stroke(Color.white.opacity(palette.isDark ? 0.22 : 0.45), lineWidth: 0.8)
                            )
                            .shadow(color: .black.opacity(palette.isDark ? 0.25 : 0.08), radius: 2, y: 1)
                    }
                }
                Spacer()
                Text(title)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
            }

            if showHex {
                HStack(spacing: 8) {
                    ForEach(colors, id: \.self) { hex in
                        Text(hex)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(palette.secondaryText)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.border, lineWidth: 0.75)
        )
    }

    // MARK: - 3. SplitSpread (Asymmetric Editorial Two-Column + Kinfolk Note Card)

    private func splitSpreadView(props: [String: JSONValue]) -> some View {
        let items = props["items"]?.arrayValue ?? []
        let firstToken = items.first?["assetToken"]?.stringValue ?? store.snapshot.eligibleFrames.dropFirst().first?.assetToken ?? ""
        let secondToken = items.dropFirst().first?["assetToken"]?.stringValue ?? store.snapshot.eligibleFrames.dropFirst(2).first?.assetToken ?? firstToken
        let caption = props["caption"]?.stringValue ?? "清水混凝土切开冷蓝天空，斜阳落进手冲杯沿。"
        let stopMeta = items.first?["caption"]?.stringValue ?? "STOP 02 · 15:42 · 5200K"
        let isMinimal = store.snapshot.narrativeStyle == .minimalWhitespace
        let colGap: CGFloat = isMinimal ? 14 : 10
        let spreadHeight: CGFloat = isMinimal ? 268 : 238

        return GeometryReader { geo in
            let leftWidth = max(120, (geo.size.width - colGap) * 0.53)
            let rightWidth = max(110, geo.size.width - leftWidth - colGap)

            HStack(alignment: .top, spacing: colGap) {
                // Left architectural vertical frame
                GradedPhotoView(
                    assetToken: firstToken,
                    grade: frameForToken(firstToken)?.manualGrade,
                    tier: .display
                )
                .frame(width: leftWidth, height: spreadHeight)
                .clipShape(RoundedRectangle(cornerRadius: isMinimal ? 10 : 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: isMinimal ? 10 : 16, style: .continuous)
                        .stroke(palette.border, lineWidth: 0.75)
                )
                .onTapGesture {
                    if !firstToken.isEmpty { onOpenDarkroom(firstToken) }
                }

                // Right column: top warm coffee photo + bottom Kinfolk minimalist caption card
                VStack(spacing: colGap) {
                    GradedPhotoView(
                        assetToken: secondToken,
                        grade: frameForToken(secondToken)?.manualGrade,
                        tier: .display
                    )
                    .frame(width: rightWidth, height: spreadHeight * 0.58)
                    .clipShape(RoundedRectangle(cornerRadius: isMinimal ? 10 : 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: isMinimal ? 10 : 16, style: .continuous)
                            .stroke(palette.border, lineWidth: 0.75)
                    )
                    .onTapGesture {
                        if !secondToken.isEmpty { onOpenDarkroom(secondToken) }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(caption)
                            .font(.system(size: 11.5, weight: .regular, design: isMinimal ? .serif : .default))
                            .foregroundStyle(palette.bodyText)
                            .lineSpacing(3)
                            .lineLimit(3)
                        Spacer(minLength: 2)
                        Text(stopMeta.uppercased())
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                    }
                    .padding(11)
                    .frame(width: rightWidth, height: spreadHeight * 0.42 - colGap, alignment: .topLeading)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(palette.border, lineWidth: 0.75)
                    )
                }
            }
        }
        .frame(height: spreadHeight)
        .padding(.horizontal, isMinimal ? 8 : 0)
    }

    // MARK: - 4. EditorialNote

    private func editorialNoteView(props: [String: JSONValue]) -> some View {
        let kicker = props["kicker"]?.stringValue
        let headline = props["headline"]?.stringValue
        let body = props["body"]?.stringValue ?? ""
        let centered = props["align"]?.stringValue == "center"

        return VStack(alignment: centered ? .center : .leading, spacing: 6) {
            if let kicker, !kicker.isEmpty {
                Text(kicker)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .tracking(1.6)
                    .foregroundStyle(palette.secondaryText)
            }
            if let headline, !headline.isEmpty {
                Text(headline)
                    .font(.system(size: 19, weight: .regular, design: .serif))
                    .foregroundStyle(palette.primaryText)
            }
            Text(body)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(palette.bodyText)
                .multilineTextAlignment(centered ? .center : .leading)
                .lineSpacing(4)
        }
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        .padding(16)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(palette.border, lineWidth: 0.75)
        )
    }

    // MARK: - 5. SectionDivider

    private func sectionDividerView(props: [String: JSONValue]) -> some View {
        let label = props["label"]?.stringValue ?? "CHAPTER"
        let timeBucket = props["timeBucket"]?.stringValue

        return HStack(spacing: 10) {
            Rectangle()
                .fill(palette.border)
                .frame(height: 0.75)
                .frame(width: 24)
            Text(label)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(1.5)
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
            Rectangle()
                .fill(palette.border)
                .frame(height: 0.75)
            if let timeBucket, !timeBucket.isEmpty {
                Text(timeBucket)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.secondaryText.opacity(0.8))
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - 6. FilmStrip (Horizontal Contact Sheet)

    private func filmStripView(props: [String: JSONValue]) -> some View {
        let title = props["title"]?.stringValue ?? "精选接触印相序列"
        let maxVisible = props["maxVisible"]?.intValue ?? 12
        let frames = Array(store.snapshot.eligibleFrames.prefix(maxVisible))

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text("\(frames.count) FRAMES · TAP TO GRADE")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.secondaryText)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(frames) { frame in
                        VStack(alignment: .leading, spacing: 5) {
                            ZStack(alignment: .topTrailing) {
                                GradedPhotoView(
                                    assetToken: frame.assetToken,
                                    grade: frame.manualGrade,
                                    tier: .display
                                )
                                .frame(width: 106, height: 132)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(
                                            frame.sceneCategory == .nightScene
                                                ? palette.warningAmber.opacity(0.65)
                                                : palette.border,
                                            lineWidth: frame.sceneCategory == .nightScene ? 1.2 : 0.75
                                        )
                                )

                                HStack(spacing: 4) {
                                    if frame.locked {
                                        Image(systemName: "lock.fill")
                                            .font(.system(size: 9, weight: .bold))
                                            .padding(4)
                                            .background(Color.black.opacity(0.68))
                                            .foregroundStyle(Color(hex: "#F6C383"))
                                            .clipShape(Circle())
                                    }
                                    Text(frame.sceneCategory.displayName)
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(Color.black.opacity(0.70))
                                        .foregroundStyle(
                                            frame.sceneCategory == .nightScene
                                                ? palette.warningAmber
                                                : Color(hex: "#F4F2ED")
                                        )
                                        .clipShape(Capsule())
                                }
                                .padding(6)
                            }
                            .onTapGesture {
                                onOpenDarkroom(frame.assetToken)
                            }
                            .contextMenu {
                                Button {
                                    onOpenDarkroom(frame.assetToken)
                                } label: {
                                    Label("在暗房台调色", systemImage: "dial.medium")
                                }
                                Button {
                                    store.setFrameLocked(assetToken: frame.assetToken, locked: !frame.locked)
                                } label: {
                                    Label(frame.locked ? "解除锁定" : "锁定该照片", systemImage: frame.locked ? "lock.open" : "lock")
                                }
                                if !frame.locked {
                                    Button(role: .destructive) {
                                        store.cullFrame(assetToken: frame.assetToken)
                                    } label: {
                                        Label("移入本地废片篮", systemImage: "tray.and.arrow.down")
                                    }
                                }
                            }

                            HStack(spacing: 4) {
                                Text(shortTokenLabel(frame.assetToken))
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(1)
                                Spacer()
                                if let mg = frame.manualGrade, !mg.isNeutral {
                                    Text("\(mg.tempDeltaK)K")
                                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(palette.dialReadout)
                                }
                            }
                            .frame(width: 106)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 7. GradeStrategyCard (Deterministic Sync Targets + Night Exclusion)

    private func gradeStrategyCardView(props: [String: JSONValue]) -> some View {
        let title = props["title"]?.stringValue ?? "AG-UI 色调对齐策略"
        guard let plan = store.snapshot.gradeStrategy else {
            return AnyView(EmptyView())
        }

        let eligibleFrames = store.snapshot.eligibleFrames
        let targetTokens = Set(plan.targets.map(\.assetToken))
        let excludedMap = Dictionary(uniqueKeysWithValues: plan.excluded.map { ($0.assetToken, $0) })
        let nightExcludedCount = plan.excluded.filter { $0.reasonCode == .autoExcludedNightScene }.count

        return AnyView(
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    HStack(spacing: 5) {
                        Text("✦")
                            .foregroundStyle(palette.emeraldText)
                        Text(title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.primaryText)
                    }
                    Spacer()
                    Text("仅发 \(store.lastAuditReport.formattedPayloadSize) 摘要")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.emeraldText)
                }

                Text(
                    "将其余 \(plan.targets.count) 张日景平滑对齐 \(plan.referenceGrade.formattedTemp) 胶片色调？"
                    + (nightExcludedCount > 0 ? "已自动排除 \(nightExcludedCount) 张暖色夜景，保护暗部氛围。" : "")
                )
                .font(.system(size: 11.5))
                .foregroundStyle(palette.secondaryText)
                .lineSpacing(3)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 4), spacing: 7) {
                    ForEach(eligibleFrames.prefix(4)) { frame in
                        let isRef = frame.assetToken == plan.referenceAssetToken
                        let isSync = targetTokens.contains(frame.assetToken)
                        let excludedItem = excludedMap[frame.assetToken]
                        let previewGrade: ManualGrade? = isSync
                            ? plan.targets.first(where: { $0.assetToken == frame.assetToken })?.appliedGrade
                            : frame.manualGrade

                        ZStack(alignment: .bottomTrailing) {
                            GradedPhotoView(
                                assetToken: frame.assetToken,
                                grade: previewGrade,
                                tier: .display
                            )
                            .frame(height: 54)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(
                                        excludedItem != nil ? palette.warningAmber.opacity(0.8) : palette.border,
                                        lineWidth: excludedItem != nil ? 1.2 : 0.75
                                    )
                            )

                            Text(isRef ? "主图" : (isSync ? "同步" : (excludedItem?.reasonCode.shortBadge ?? "保持")))
                                .font(.system(size: 8.5, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.76))
                                .foregroundStyle(excludedItem != nil ? palette.warningAmber : palette.emeraldText)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .padding(3)
                        }
                        .onTapGesture {
                            onOpenDarkroom(frame.assetToken)
                        }
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        _ = store.applyGroupGradeStrategy()
                    } label: {
                        Text(plan.targets.isEmpty ? "当前无可同步日景" : "应用到 \(plan.targets.count) 张日景")
                            .font(.system(size: 12.5, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(palette.primaryButtonBg)
                            .foregroundStyle(palette.primaryButtonFg)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .disabled(plan.targets.isEmpty)

                    Button {
                        _ = store.undoLastGradeSync()
                    } label: {
                        Text("撤销")
                            .font(.system(size: 12.5, weight: .semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(palette.ghostButtonBg)
                            .foregroundStyle(palette.ghostButtonFg)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .opacity(store.canUndoGrade ? 1.0 : 0.45)
                    .disabled(!store.canUndoGrade)
                }
            }
            .padding(14)
            .background(palette.surfaceElevated)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(palette.emeraldStroke, lineWidth: 0.9)
            )
        )
    }

    private var emptyFolioPlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.stack")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(palette.secondaryText)
            Text("暂无画册页面，请导入照片或恢复京都 35mm 样片")
                .font(.system(size: 13))
                .foregroundStyle(palette.secondaryText)
            Button("恢复内置 35mm 样片") {
                store.resetToBuiltInDemo()
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(palette.primaryButtonBg)
            .foregroundStyle(palette.primaryButtonFg)
            .clipShape(Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private func frameForToken(_ token: String) -> SemanticFrame? {
        store.snapshot.frames.first(where: { $0.assetToken == token })
    }

    private func shortTokenLabel(_ token: String) -> String {
        token.split(separator: "/").last.map(String.init) ?? token
    }
}

/// Host Chrome Safety Net rendered deterministically when an invalid/hijacked A2UI payload is blocked.
public struct FallbackErrorCardView: View {
    public let alert: FallbackErrorAlert
    public let palette: DarkroomPalette
    public let onDismiss: () -> Void

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.dangerText)
                Text(alert.title)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text("FallbackErrorCard")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(palette.dangerBg)
                    .foregroundStyle(palette.dangerText)
                    .clipShape(Capsule())
            }

            Text(alert.detail)
                .font(.system(size: 11.5))
                .foregroundStyle(palette.bodyText)
                .lineSpacing(3)

            HStack {
                Text(alert.code)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.dangerText)
                    .lineLimit(1)
                Spacer()
                Button("知道了") {
                    onDismiss()
                }
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(palette.ghostButtonBg)
                .foregroundStyle(palette.primaryText)
                .clipShape(Capsule())
            }
        }
        .padding(13)
        .background(palette.surfaceElevated)
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(palette.dangerStroke, lineWidth: 1.0)
        )
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    }
}
#endif
