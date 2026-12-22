import SwiftUI
import Charts

/// A2UI 1.0 原生 SwiftUI 渲染引擎。
/// 严格执行扁平组件表查表渲染、显式 `root` 校验、防环保护、三层组件隔离与确定性 `FallbackErrorCard` 降级。
public struct A2UIRendererView: View {
    public let store: A2UISurfaceStore
    public let assetStore: LocalAssetStore
    public var onAction: (String, [String: JSONValue]) -> Void
    public var onResetFallback: (() -> Void)?

    public init(
        store: A2UISurfaceStore,
        assetStore: LocalAssetStore,
        onAction: @escaping (String, [String: JSONValue]) -> Void = { _, _ in },
        onResetFallback: (() -> Void)? = nil
    ) {
        self.store = store
        self.assetStore = assetStore
        self.onAction = onAction
        self.onResetFallback = onResetFallback
    }

    public var body: some View {
        Group {
            if let surface = store.activeSurface {
                if let surfaceFallback = surface.surfaceFallback {
                    FallbackErrorCard(diagnostic: surfaceFallback, onReset: onResetFallback)
                } else if surface.isRendering, let rootId = surface.rootId {
                    renderNode(id: rootId, in: surface, visited: [])
                } else {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在构建原生 A2UI 决策台…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "square.stack.3d.up")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("请选择一个场景或导入截图开始")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
            }
        }
    }

    private func renderNode(
        id: String,
        in surface: A2UISurfaceState,
        visited: Set<String>
    ) -> AnyView {
        if visited.contains(id) {
            let diag = FallbackDiagnostic(
                code: "CYCLE_DETECTED:\(id)",
                title: "检测到组件循环引用",
                detail: "节点 \(id) 存在递归环路，已截断并安全降级。",
                nodeId: id
            )
            return AnyView(FallbackErrorCard(diagnostic: diag, onReset: onResetFallback))
        }

        if let fallback = surface.nodeFallbacks[id] {
            return AnyView(FallbackErrorCard(diagnostic: fallback, onReset: onResetFallback))
        }

        guard let node = surface.components[id] else {
            let diag = FallbackDiagnostic(
                code: "MISSING_NODE:\(id)",
                title: "未找到组件节点",
                detail: "扁平组件表中不存在节点 \(id)。",
                nodeId: id
            )
            return AnyView(FallbackErrorCard(diagnostic: diag, onReset: onResetFallback))
        }

        var nextVisited = visited
        nextVisited.insert(id)

        switch node.componentName {
        // MARK: - 6 个通用原语
        case "Stack":
            return AnyView(renderStack(node: node, surface: surface, visited: nextVisited))
        case "Text":
            return AnyView(renderText(node: node, surface: surface))
        case "Metric":
            return AnyView(renderMetric(node: node, surface: surface))
        case "Badge":
            return AnyView(renderBadge(node: node))
        case "ButtonBar":
            return AnyView(renderButtonBar(node: node))
        case "Chart":
            return AnyView(renderChart(node: node, surface: surface))

        // MARK: - 3 个领域积木
        case "WeightSliderGroup":
            return AnyView(
                WeightSliderGroupView(
                    store: store,
                    surfaceId: surface.surfaceId,
                    title: node.props["title"]?.stringValue ?? "拖动权重 · 端侧实时重排",
                    weightsPath: node.props["weightsPath"]?.stringValue ?? "/weights",
                    dimensionsPath: node.props["dimensionsPath"]?.stringValue ?? "/scoring/dimensions",
                    scoringPath: node.props["scoringPath"]?.stringValue ?? "/scoring",
                    hapticDetents: node.props["hapticDetents"]?.boolValue ?? true
                )
            )
        case "RankedSwipeList":
            return AnyView(
                RankedSwipeListView(
                    store: store,
                    assetStore: assetStore,
                    surfaceId: surface.surfaceId,
                    itemsPath: node.props["itemsPath"]?.stringValue ?? "/items",
                    scoringPath: node.props["scoringPath"]?.stringValue ?? "/scoring",
                    weightsPath: node.props["weightsPath"]?.stringValue ?? "/weights",
                    allowSwipeEliminate: node.props["allowSwipeEliminate"]?.boolValue ?? true,
                    emptyHint: node.props["emptyHint"]?.stringValue ?? "全部已淘汰，可点击下方撤销恢复"
                )
            )
        case "LocalAssetGrid":
            return AnyView(
                LocalAssetGridView(
                    store: store,
                    assetStore: assetStore,
                    surfaceId: surface.surfaceId,
                    itemsPath: node.props["itemsPath"]?.stringValue ?? "/items",
                    selectionPath: node.props["selectionPath"]?.stringValue ?? "/selection",
                    columns: max(2, min(4, node.props["columns"]?.intValue ?? 2)),
                    showQualityBadge: node.props["showQualityBadge"]?.boolValue ?? true
                )
            )

        default:
            let diag = FallbackDiagnostic(
                code: "UNKNOWN_A2UI_COMPONENT:\(node.componentName)",
                title: "未知组件已安全降级",
                detail: "渲染器拒绝渲染未注册组件 \(node.componentName)。",
                nodeId: node.id
            )
            return AnyView(FallbackErrorCard(diagnostic: diag, onReset: onResetFallback))
        }
    }

    // MARK: - 原语实现

    @ViewBuilder
    private func renderStack(
        node: A2UIComponentNode,
        surface: A2UISurfaceState,
        visited: Set<String>
    ) -> some View {
        let axis = node.props["axis"]?.stringValue ?? "vertical"
        let spacing = CGFloat(node.props["spacing"]?.doubleValue ?? 12)
        let title = node.props["title"]?.stringValue
        let childIds = node.props["children"]?.arrayValue?.compactMap(\.stringValue) ?? []

        VStack(alignment: .leading, spacing: 8) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
            }

            if axis == "horizontal" {
                HStack(alignment: .center, spacing: spacing) {
                    ForEach(childIds, id: \.self) { cid in
                        renderNode(id: cid, in: surface, visited: visited)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: spacing) {
                    ForEach(childIds, id: \.self) { cid in
                        renderNode(id: cid, in: surface, visited: visited)
                    }
                }
            }
        }
    }

    private func renderText(node: A2UIComponentNode, surface: A2UISurfaceState) -> some View {
        let raw = node.props["text"]?.stringValue ?? ""
        let resolved = resolveBoundString(raw, in: surface)
        let tone = node.props["tone"]?.stringValue ?? "primary"
        let weight = node.props["weight"]?.stringValue ?? "regular"

        return Text(resolved)
            .font(weight == "bold" || weight == "semibold" ? .subheadline.weight(.semibold) : .subheadline)
            .foregroundStyle(toneColor(tone))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func renderMetric(node: A2UIComponentNode, surface: A2UISurfaceState) -> some View {
        let label = node.props["label"]?.stringValue ?? ""
        let rawVal = node.props["value"]?.stringValue ?? ""
        let resolvedVal = resolveBoundString(rawVal, in: surface)
        let delta = node.props["delta"]?.stringValue
        let tone = node.props["tone"]?.stringValue ?? "accent"

        return VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(resolvedVal)
                .font(.headline.weight(.bold))
                .foregroundStyle(tone == "accent" ? Color.teal : toneColor(tone))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if let delta, !delta.isEmpty {
                Text(delta)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.secondary.opacity(0.1))
        )
    }

    private func renderBadge(node: A2UIComponentNode) -> some View {
        let label = node.props["label"]?.stringValue ?? ""
        let severity = node.props["severity"]?.stringValue ?? "info"
        let tint: Color = switch severity {
        case "warning": .orange
        case "danger", "error": .red
        case "success": .green
        default: .teal
        }

        return HStack(spacing: 5) {
            Image(systemName: severity == "warning" || severity == "danger" ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .font(.caption)
            Text(label)
                .font(.caption.weight(.semibold))
                .lineLimit(2)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .foregroundStyle(tint)
    }

    private func renderButtonBar(node: A2UIComponentNode) -> some View {
        let alignmentStr = node.props["alignment"]?.stringValue ?? "trailing"
        let rawActions = node.props["actions"]?.arrayValue ?? []

        return HStack(spacing: 10) {
            if alignmentStr == "trailing" {
                Spacer(minLength: 0)
            }
            ForEach(Array(rawActions.enumerated()), id: \.offset) { idx, item in
                let obj = item.objectValue ?? [:]
                let label = obj["label"]?.stringValue ?? "操作"
                let actionId = obj["actionId"]?.stringValue ?? "confirm_action"
                let payload = obj["payload"]?.objectValue ?? [:]

                if idx == 0 {
                    Button {
                        onAction(actionId, payload)
                    } label: {
                        Text(label)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                } else {
                    Button {
                        onAction(actionId, payload)
                    } label: {
                        Text(label)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(.bordered)
                }
            }
            if alignmentStr == "leading" {
                Spacer(minLength: 0)
            }
        }
    }

    private func renderChart(node: A2UIComponentNode, surface: A2UISurfaceState) -> some View {
        let title = node.props["title"]?.stringValue ?? "综合得分对比"
        let itemsPath = node.props["itemsPath"]?.stringValue ?? "/items"
        let maxItems = node.props["maxItems"]?.intValue ?? 6

        let ranked = store.rankedCandidates(
            in: surface.surfaceId,
            itemsPath: itemsPath
        )
        let displayRows = Array(ranked.filter { !$0.eliminated && !$0.filteredOut }.prefix(maxItems))

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Text("Swift Charts · 端侧实时")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if displayRows.isEmpty {
                Text("暂无可对比候选项")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                Chart(Array(displayRows.enumerated()), id: \.element.id) { index, row in
                    BarMark(
                        x: .value("得分", max(0, row.score)),
                        y: .value("候选", row.label)
                    )
                    .foregroundStyle(index == 0 ? Color.teal.gradient : Color.blue.opacity(0.65).gradient)
                    .cornerRadius(6)
                    .annotation(position: .trailing, alignment: .leading) {
                        Text(String(format: "%.1f", row.score))
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .chartXScale(domain: 0...110)
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks { _ in
                        AxisValueLabel()
                            .font(.caption)
                    }
                }
                .frame(height: CGFloat(max(110, displayRows.count * 34)))
                .animation(.snappy(duration: 0.22), value: displayRows.map(\.score))
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.secondary.opacity(0.09))
        )
    }

    private func resolveBoundString(_ raw: String, in surface: A2UISurfaceState) -> String {
        guard raw.hasPrefix("/") else { return raw }
        return JSONPointer.value(at: raw, in: surface.dataModel)?.displayString ?? "—"
    }

    private func toneColor(_ tone: String) -> Color {
        switch tone {
        case "secondary": return .secondary
        case "warning": return .orange
        case "danger": return .red
        case "success": return .green
        default: return .primary
        }
    }
}

// MARK: - 领域积木 1：WeightSliderGroup（60fps 端侧权重滑块 + 档位触觉反馈）

public struct WeightSliderGroupView: View {
    public let store: A2UISurfaceStore
    public let surfaceId: String
    public let title: String
    public let weightsPath: String
    public let dimensionsPath: String
    public let scoringPath: String
    public let hapticDetents: Bool

    @State private var detentTrigger: Int = 0
    @State private var lastBuckets: [String: Int] = [:]

    public init(
        store: A2UISurfaceStore,
        surfaceId: String,
        title: String,
        weightsPath: String,
        dimensionsPath: String,
        scoringPath: String,
        hapticDetents: Bool
    ) {
        self.store = store
        self.surfaceId = surfaceId
        self.title = title
        self.weightsPath = weightsPath
        self.dimensionsPath = dimensionsPath
        self.scoringPath = scoringPath
        self.hapticDetents = hapticDetents
    }

    public var body: some View {
        let scoring = store.scoringExpression(in: surfaceId, path: scoringPath)
        let dimensions = scoring?.dimensions ?? []
        let weights = store.weights(in: surfaceId, path: weightsPath)
        let total = max(0.0001, dimensions.reduce(0.0) { $0 + (weights[$1.key] ?? $1.defaultWeight) })

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(title, systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Text("本地重排 · 0 请求")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.teal.opacity(0.15), in: Capsule())
                    .foregroundStyle(.teal)
            }

            ForEach(dimensions) { dim in
                let rawValue = weights[dim.key] ?? dim.defaultWeight
                let sharePercent = (rawValue / total) * 100.0

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(dim.label)
                            .font(.footnote.weight(.medium))
                        Text(dim.direction == .lowerIsBetter ? "越低越优" : "越高越优")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(round(sharePercent)))%")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(.teal)
                    }

                    Slider(
                        value: Binding(
                            get: { weights[dim.key] ?? dim.defaultWeight },
                            set: { newValue in
                                store.updateWeight(
                                    key: dim.key,
                                    value: newValue,
                                    surfaceId: surfaceId,
                                    weightsPath: weightsPath
                                )
                                if hapticDetents {
                                    // 每 25% 档位触发一次细腻触觉反馈
                                    let bucket = Int(round(newValue * 4.0))
                                    if lastBuckets[dim.key] != bucket {
                                        lastBuckets[dim.key] = bucket
                                        detentTrigger += 1
                                    }
                                }
                            }
                        ),
                        in: 0...1,
                        step: 0.05
                    )
                    .tint(.teal)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.secondary.opacity(0.09))
        )
        .sensoryFeedback(.selection, trigger: detentTrigger)
    }
}

// MARK: - 领域积木 2：RankedSwipeList（实时排位卡片 + 左滑淘汰 + 风险红标 + 撤销恢复）

public struct RankedSwipeListView: View {
    public let store: A2UISurfaceStore
    public let assetStore: LocalAssetStore
    public let surfaceId: String
    public let itemsPath: String
    public let scoringPath: String
    public let weightsPath: String
    public let allowSwipeEliminate: Bool
    public let emptyHint: String

    public init(
        store: A2UISurfaceStore,
        assetStore: LocalAssetStore,
        surfaceId: String,
        itemsPath: String,
        scoringPath: String,
        weightsPath: String,
        allowSwipeEliminate: Bool,
        emptyHint: String
    ) {
        self.store = store
        self.assetStore = assetStore
        self.surfaceId = surfaceId
        self.itemsPath = itemsPath
        self.scoringPath = scoringPath
        self.weightsPath = weightsPath
        self.allowSwipeEliminate = allowSwipeEliminate
        self.emptyHint = emptyHint
    }

    public var body: some View {
        let itemsById = Dictionary(
            uniqueKeysWithValues: store.candidateItems(in: surfaceId, path: itemsPath).map { ($0.id, $0) }
        )
        let dimensions = store.scoringExpression(in: surfaceId, path: scoringPath)?.dimensions ?? []
        let ranked = store.rankedCandidates(
            in: surfaceId,
            itemsPath: itemsPath,
            scoringPath: scoringPath,
            weightsPath: weightsPath
        )
        let activeRows = ranked.filter { !$0.eliminated && !$0.filteredOut }
        let archivedRows = ranked.filter { $0.eliminated || $0.filteredOut }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("实时排位候选", systemImage: "list.number")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if !store.eliminationUndoStack.isEmpty {
                    Button {
                        withAnimation(.snappy) {
                            store.undoLastElimination(surfaceId: surfaceId)
                        }
                    } label: {
                        Label("撤销淘汰", systemImage: "arrow.uturn.backward")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if activeRows.isEmpty {
                VStack(spacing: 8) {
                    Text(emptyHint)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if !store.eliminationUndoStack.isEmpty {
                        Button("撤销上一次淘汰") {
                            withAnimation(.snappy) {
                                store.undoLastElimination(surfaceId: surfaceId)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.teal)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(20)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(activeRows.enumerated()), id: \.element.id) { index, row in
                        if let item = itemsById[row.id] {
                            SwipeableCandidateCard(
                                rank: index + 1,
                                score: row.score,
                                item: item,
                                dimensions: dimensions,
                                assetStore: assetStore,
                                allowSwipe: allowSwipeEliminate,
                                onEliminate: {
                                    withAnimation(.snappy) {
                                        store.eliminateItem(id: item.id, surfaceId: surfaceId)
                                    }
                                }
                            )
                        }
                    }
                }
                .animation(.snappy(duration: 0.26), value: activeRows.map(\.id))
            }

            if !archivedRows.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("已淘汰 / 过滤置底（\(archivedRows.count)）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)

                    ForEach(archivedRows) { row in
                        if let item = itemsById[row.id] {
                            HStack(spacing: 10) {
                                Image(systemName: row.eliminated ? "xmark.circle.fill" : "line.3.horizontal.decrease.circle.fill")
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.label)
                                        .font(.footnote.weight(.medium))
                                        .strikethrough(row.eliminated)
                                        .foregroundStyle(.secondary)
                                    Text(row.eliminated ? "已左滑淘汰" : "未通过硬过滤条件")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if row.eliminated {
                                    Button("恢复") {
                                        withAnimation(.snappy) {
                                            store.restoreItem(id: item.id, surfaceId: surfaceId)
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
            }
        }
    }
}

private struct SwipeableCandidateCard: View {
    let rank: Int
    let score: Double
    let item: CandidateItem
    let dimensions: [ScoringDimension]
    let assetStore: LocalAssetStore
    let allowSwipe: Bool
    let onEliminate: () -> Void

    @State private var dragOffsetX: CGFloat = 0

    var body: some View {
        ZStack(alignment: .trailing) {
            if allowSwipe && dragOffsetX < -10 {
                HStack {
                    Spacer()
                    Label("左滑淘汰", systemImage: "trash.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.red.opacity(0.88), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            HStack(alignment: .top, spacing: 12) {
                LocalAssetThumbnailView(
                    assetToken: item.assetToken,
                    assetStore: assetStore,
                    cornerRadius: 10
                )
                .frame(width: 68, height: 68)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 6) {
                        Text("#\(rank)")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(rank == 1 ? Color.teal : Color.secondary.opacity(0.18), in: Capsule())
                            .foregroundStyle(rank == 1 ? .white : .primary)

                        Text(item.label)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        Text(String(format: "%.1f 分", score))
                            .font(.subheadline.monospacedDigit().weight(.bold))
                            .foregroundStyle(rank == 1 ? .teal : .primary)
                    }

                    // 关键维度指标行
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(dimensions) { dim in
                                if let val = item.attributes[dim.key] {
                                    Text("\(dim.label) \(val.displayString)\(dim.unit ?? "")")
                                        .font(.caption2)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.primary.opacity(0.06), in: Capsule())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    // 风险红标
                    if !item.riskNotes.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(item.riskNotes, id: \.self) { note in
                                HStack(spacing: 3) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 9))
                                    Text(note)
                                        .font(.caption2.weight(.medium))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.red.opacity(0.13), in: Capsule())
                                .foregroundStyle(.red)
                            }
                        }
                    }

                    if allowSwipe {
                        HStack {
                            Text("左滑卡片可淘汰")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            Spacer()
                            Button(role: .destructive, action: onEliminate) {
                                Label("淘汰", systemImage: "xmark")
                                    .font(.caption2.weight(.semibold))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.red.opacity(0.85))
                        }
                    }
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.background)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(rank == 1 ? Color.teal.opacity(0.45) : Color.secondary.opacity(0.18), lineWidth: rank == 1 ? 1.5 : 1)
                    )
            )
            .offset(x: dragOffsetX)
            .gesture(
                DragGesture(minimumDistance: 16)
                    .onChanged { value in
                        guard allowSwipe else { return }
                        if value.translation.width < 0 && abs(value.translation.width) > abs(value.translation.height) {
                            dragOffsetX = max(-110, value.translation.width)
                        }
                    }
                    .onEnded { value in
                        guard allowSwipe else { return }
                        if value.translation.width < -68 {
                            onEliminate()
                        }
                        withAnimation(.snappy) {
                            dragOffsetX = 0
                        }
                    }
            )
        }
    }
}

// MARK: - 领域积木 3：LocalAssetGrid（不透明 asset:// Token 原生图片网格）

public struct LocalAssetGridView: View {
    public let store: A2UISurfaceStore
    public let assetStore: LocalAssetStore
    public let surfaceId: String
    public let itemsPath: String
    public let selectionPath: String
    public let columns: Int
    public let showQualityBadge: Bool

    public init(
        store: A2UISurfaceStore,
        assetStore: LocalAssetStore,
        surfaceId: String,
        itemsPath: String,
        selectionPath: String,
        columns: Int,
        showQualityBadge: Bool
    ) {
        self.store = store
        self.assetStore = assetStore
        self.surfaceId = surfaceId
        self.itemsPath = itemsPath
        self.selectionPath = selectionPath
        self.columns = columns
        self.showQualityBadge = showQualityBadge
    }

    public var body: some View {
        let items = store.candidateItems(in: surfaceId, path: itemsPath)
        let selectedEliminated = store.selectedEliminatedIds(in: surfaceId, path: selectionPath)
        let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 10), count: columns)

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("本地照片网格（不透明 Token）", systemImage: "square.grid.2x2")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("点击切换待删标记")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: gridColumns, spacing: 10) {
                ForEach(items) { item in
                    let isMarked = item.eliminated || selectedEliminated.contains(item.id)
                    let isDeleted = store.deletedItemIds.contains(item.id)

                    LocalAssetGridCell(
                        item: item,
                        assetStore: assetStore,
                        showQualityBadge: showQualityBadge,
                        isMarked: isMarked,
                        isDeleted: isDeleted,
                        onTap: {
                            if !isDeleted {
                                withAnimation(.snappy) {
                                    store.toggleSelectionEliminated(id: item.id, surfaceId: surfaceId)
                                }
                            }
                        }
                    )
                }
            }

            if !store.pendingDestructiveItems.isEmpty {
                destructiveTriggerBar
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.secondary.opacity(0.09))
        )
    }

    private var destructiveTriggerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("已标记 \(store.pendingDestructiveItems.count) 张待清理废片")
                    .font(.caption.weight(.semibold))
                Text("点击后由宿主弹出独立确认框，AI 无法绕过")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(role: .destructive) {
                store.requestHostDestructiveConfirmation()
            } label: {
                Label("移入最近删除", systemImage: "trash")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
        .padding(12)
        .background(Color.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct LocalAssetGridCell: View {
    let item: CandidateItem
    let assetStore: LocalAssetStore
    let showQualityBadge: Bool
    let isMarked: Bool
    let isDeleted: Bool
    let onTap: () -> Void

    var body: some View {
        let opacityValue: Double = isDeleted ? 0.35 : (isMarked ? 0.65 : 1.0)
        let statusIcon: String = isDeleted ? "trash.slash.circle.fill" : (isMarked ? "checkmark.circle.fill" : "circle")
        let statusColor: Color = isDeleted ? .secondary : (isMarked ? .red : .white)
        let borderColor: Color = (isMarked && !isDeleted) ? .red : .clear

        Button(action: onTap) {
            ZStack(alignment: .topLeading) {
                LocalAssetThumbnailView(
                    assetToken: item.assetToken,
                    assetStore: assetStore,
                    cornerRadius: 12
                )
                .frame(height: 124)
                .opacity(opacityValue)

                HStack {
                    if showQualityBadge, let sharpness = item.attributes["sharpness"]?.doubleValue {
                        Text("清晰 \(Int(round(sharpness * 100)))%")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    Spacer()
                    Image(systemName: statusIcon)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(statusColor)
                        .shadow(radius: 2)
                }
                .padding(8)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }
}
