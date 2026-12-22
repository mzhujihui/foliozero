import SwiftUI

/// 高颜值「隐私 X 光透视」左右对比滑块。
/// 左侧展示本地原图截图，右侧展示端侧正则自动打码红框与结构化提取绿框；
/// 支持直接点击图片任意区域手动补打码，并实时预览 0 字节原图外发 JSON。
public struct PrivacyXRaySliderView: View {
    @State private var splitRatio: CGFloat = 0.52
    @State private var redactionRegions: [RedactionRegion]
    @State private var extractedFields: [ExtractedFieldBox]
    @State private var userConfirmedRedaction: Bool = true
    @State private var showJSONPreview: Bool = false

    public var onConfirmAndLaunch: ((OutboundPrivacyPayload) -> Void)?

    public init(onConfirmAndLaunch: ((OutboundPrivacyPayload) -> Void)? = nil) {
        self.onConfirmAndLaunch = onConfirmAndLaunch

        let sampleObservations: [RecognizedTextObservation] = [
            RecognizedTextObservation(
                text: "入住人：林先生 13800138000",
                normalizedRect: CGRect(x: 0.08, y: 0.22, width: 0.72, height: 0.095)
            ),
            RecognizedTextObservation(
                text: "联系邮箱：lin.travel@example.com",
                normalizedRect: CGRect(x: 0.08, y: 0.34, width: 0.76, height: 0.085)
            ),
            RecognizedTextObservation(
                text: "证件核验：330106199205184321",
                normalizedRect: CGRect(x: 0.08, y: 0.45, width: 0.78, height: 0.085)
            )
        ]
        let scan = OnDeviceRedactionEngine.detectRegions(from: sampleObservations)
        _redactionRegions = State(initialValue: scan.regions)

        _extractedFields = State(initialValue: [
            ExtractedFieldBox(
                key: "price_cny",
                displayLabel: "价格",
                valueText: "¥680 / 晚",
                normalizedRect: CGRect(x: 0.08, y: 0.62, width: 0.40, height: 0.11)
            ),
            ExtractedFieldBox(
                key: "rating",
                displayLabel: "口碑评分",
                valueText: "4.8 分",
                normalizedRect: CGRect(x: 0.52, y: 0.62, width: 0.38, height: 0.11)
            ),
            ExtractedFieldBox(
                key: "quiet_score",
                displayLabel: "安静度",
                valueText: "8.6 / 10",
                normalizedRect: CGRect(x: 0.08, y: 0.77, width: 0.40, height: 0.11)
            ),
            ExtractedFieldBox(
                key: "distance_km",
                displayLabel: "距景区",
                valueText: "0.6 km",
                normalizedRect: CGRect(x: 0.52, y: 0.77, width: 0.38, height: 0.11)
            )
        ])
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 顶部说明栏
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label("隐私 X 光透视核验", systemImage: "viewfinder.rectangular")
                        .font(.headline)
                    Text("左右拖动滑块对比原图与脱敏层；点击画面任意区域可手动补打码。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(activeRedactionCount) 处已打码")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.red.opacity(0.14), in: Capsule())
                    .foregroundStyle(.red)
            }

            // 左右 X 光对比主画布
            GeometryReader { geo in
                let size = geo.size
                let dividerX = max(24, min(size.width - 24, size.width * splitRatio))

                ZStack(alignment: .leading) {
                    // 底层：右侧「端侧脱敏 + 结构化提取层」
                    redactedXRayCanvas(size: size)

                    // 顶层裁剪：左侧「仅留本机的原始截图层」
                    originalScreenshotCanvas(size: size)
                        .mask(
                            HStack(spacing: 0) {
                                Rectangle().frame(width: dividerX)
                                Spacer(minLength: 0)
                            }
                        )

                    // 左右角标
                    VStack {
                        HStack {
                            Text("本地原图（不出手机）")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.black.opacity(0.62), in: Capsule())
                                .foregroundStyle(.white)
                            Spacer()
                            Text("X 光脱敏与提取层")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.teal.opacity(0.88), in: Capsule())
                                .foregroundStyle(.white)
                        }
                        .padding(10)
                        Spacer()
                    }
                    .allowsHitTesting(false)

                    // 荧光分割线与拖拽把手
                    ZStack {
                        Rectangle()
                            .fill(Color.teal)
                            .frame(width: 2.5, height: size.height)
                            .shadow(color: .teal.opacity(0.5), radius: 6)

                        Circle()
                            .fill(.background)
                            .frame(width: 34, height: 34)
                            .overlay(
                                Circle().strokeBorder(Color.teal, lineWidth: 2.5)
                            )
                            .overlay(
                                Image(systemName: "arrow.left.and.right")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.teal)
                            )
                            .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                    }
                    .position(x: dividerX, y: size.height / 2)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let clamped = max(0.08, min(0.92, value.location.x / max(1, size.width)))
                                splitRatio = clamped
                            }
                    )
                }
                .contentShape(Rectangle())
                .onTapGesture { location in
                    // 点击画布空白处：手动补打码红框；点击已有手动框：切换开关
                    let normPoint = CGPoint(
                        x: location.x / max(1, size.width),
                        y: location.y / max(1, size.height)
                    )
                    if let hitIndex = redactionRegions.firstIndex(where: { $0.normalizedRect.contains(normPoint) }) {
                        withAnimation(.snappy) {
                            if redactionRegions[hitIndex].kind == .manual {
                                redactionRegions.remove(at: hitIndex)
                            } else {
                                redactionRegions[hitIndex].isRedacted.toggle()
                            }
                        }
                    } else {
                        withAnimation(.snappy) {
                            let manual = OnDeviceRedactionEngine.makeManualRegion(atNormalizedPoint: normPoint)
                            redactionRegions.append(manual)
                        }
                    }
                }
            }
            .frame(height: 310)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.24), lineWidth: 1)
            )

            // 脱敏项标签与手动管理
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("已识别敏感区域（点选画面可手动补打码，点击红框可切换）")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if redactionRegions.contains(where: { $0.kind == .manual }) {
                        Button("清除手动框") {
                            withAnimation(.snappy) {
                                redactionRegions.removeAll { $0.kind == .manual }
                            }
                        }
                        .font(.caption2.weight(.semibold))
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(redactionRegions) { region in
                            HStack(spacing: 4) {
                                Image(systemName: region.isRedacted ? "eye.slash.fill" : "eye")
                                    .font(.caption2)
                                Text(region.kind.rawValue)
                                    .font(.caption2.weight(.semibold))
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                (region.isRedacted ? Color.red : Color.secondary).opacity(0.14),
                                in: Capsule()
                            )
                            .foregroundStyle(region.isRedacted ? .red : .secondary)
                        }
                    }
                }
            }

            // 协议确认开关与一键生成决策台
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $userConfirmedRedaction) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("我已核验脱敏结果（userConfirmedRedaction）")
                            .font(.subheadline.weight(.semibold))
                        Text("关闭时隐私防火墙会硬拦截所有外发请求")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(.teal)

                HStack(spacing: 10) {
                    Button {
                        showJSONPreview.toggle()
                    } label: {
                        Label(showJSONPreview ? "收起 JSON" : "预览外发 JSON", systemImage: "curlybraces")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    if let onConfirmAndLaunch {
                        Button {
                            let payload = BuiltInFixtures.compareHotelsPayload
                            let confirmedPayload = OutboundPrivacyPayload(
                                batchId: payload.batchId,
                                modeHint: payload.modeHint,
                                userConfirmedRedaction: userConfirmedRedaction,
                                userGoal: payload.userGoal,
                                items: payload.items
                            )
                            onConfirmAndLaunch(confirmedPayload)
                        } label: {
                            Label("确认并生成决策台", systemImage: "sparkles")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(userConfirmedRedaction ? .teal : .gray)
                    }
                }

                if showJSONPreview {
                    let previewText = previewOutboundJSON()
                    ScrollView(.horizontal, showsIndicators: true) {
                        Text(previewText)
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(10)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(14)
            .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var activeRedactionCount: Int {
        redactionRegions.filter(\.isRedacted).count
    }

    /// 左侧：模拟用户刚截下的酒店订单比价截图（含敏感信息，仅留本机）。
    private func originalScreenshotCanvas(size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [Color(hex: 0x0F172A), Color(hex: 0x1E293B)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "building.2.fill")
                        .foregroundStyle(.teal)
                    Text("湖滨云栖酒店 · 订单预确认截图")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                }
                .padding(.top, 36)
                .padding(.horizontal, 18)

                Spacer()
            }

            // 在对应归一化坐标绘制模拟原始文本
            ForEach(redactionRegions.filter { $0.kind != .manual }) { region in
                let rect = denormalize(region.normalizedRect, in: size)
                Text(region.localPreviewText)
                    .font(.caption.monospaced())
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 8)
                    .frame(width: rect.width, height: rect.height, alignment: .leading)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                    .position(x: rect.midX, y: rect.midY)
            }

            ForEach(extractedFields) { field in
                let rect = denormalize(field.normalizedRect, in: size)
                VStack(alignment: .leading, spacing: 2) {
                    Text(field.displayLabel)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.65))
                    Text(field.valueText)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 8)
                .frame(width: rect.width, height: rect.height, alignment: .leading)
                .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                .position(x: rect.midX, y: rect.midY)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// 右侧：端侧 X 光透视层（敏感信息红框遮蔽，结构化指标绿框高亮）。
    private func redactedXRayCanvas(size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [Color(hex: 0x042F2E), Color(hex: 0x0F172A)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // X 光细网格背景
            Canvas { context, canvasSize in
                var path = Path()
                let step: CGFloat = 22
                var x: CGFloat = 0
                while x <= canvasSize.width {
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: canvasSize.height))
                    x += step
                }
                var y: CGFloat = 0
                while y <= canvasSize.height {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: canvasSize.width, y: y))
                    y += step
                }
                context.stroke(path, with: .color(.teal.opacity(0.14)), lineWidth: 0.6)
            }

            // 敏感信息红框（自动 + 手动）
            ForEach(redactionRegions) { region in
                let rect = denormalize(region.normalizedRect, in: size)
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(region.isRedacted ? Color.red.opacity(0.86) : Color.red.opacity(0.16))
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.red, style: StrokeStyle(lineWidth: 1.5, dash: region.isRedacted ? [] : [4, 3]))

                    HStack(spacing: 4) {
                        Image(systemName: region.isRedacted ? "lock.fill" : "exclamationmark.circle")
                            .font(.caption2)
                        Text(region.isRedacted ? "\(region.kind.rawValue)已脱敏" : "点击打码")
                            .font(.caption2.weight(.bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                }
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
            }

            // 允许出网的结构化指标绿框
            ForEach(extractedFields) { field in
                let rect = denormalize(field.normalizedRect, in: size)
                VStack(alignment: .leading, spacing: 1) {
                    Text(field.key)
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.green)
                    Text("\(field.displayLabel): \(field.valueText)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .frame(width: rect.width, height: rect.height, alignment: .leading)
                .background(Color.green.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.green.opacity(0.85), lineWidth: 1.4)
                )
                .position(x: rect.midX, y: rect.midY)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func denormalize(_ rect: CGRect, in size: CGSize) -> CGRect {
        CGRect(
            x: rect.origin.x * size.width,
            y: rect.origin.y * size.height,
            width: rect.width * size.width,
            height: rect.height * size.height
        )
    }

    private func previewOutboundJSON() -> String {
        let base = BuiltInFixtures.compareHotelsPayload
        let candidate = OutboundPrivacyPayload(
            batchId: base.batchId,
            modeHint: base.modeHint,
            userConfirmedRedaction: userConfirmedRedaction,
            userGoal: base.userGoal,
            items: base.items
        )
        do {
            let (_, audit) = try PrivacyFirewall.prepareAuthorizedOutboundData(payload: candidate)
            return audit.prettyJSON
        } catch {
            return "// 防火墙拦截：\n// \(error.localizedDescription)"
        }
    }
}
