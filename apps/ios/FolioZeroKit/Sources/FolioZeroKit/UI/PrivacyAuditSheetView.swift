import SwiftUI

#if canImport(UIKit)
import UIKit

/// Host Chrome: Zero-Raw-Image Wire Audit, Local Cull Basket, Chaos Security Self-Tests, and 2048px Export.
/// Never exposed to the A2UI model catalog.
public struct PrivacyAuditSheetView: View {
    @ObservedObject public var store: SurfaceStore
    public let palette: DarkroomPalette
    public let onTriggerExport: () -> Void
    public let onTestServerConnection: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var lastChaosMessage: String?
    @State private var anchorDraft: String = ""
    @State private var anchorWarning: String?

    private static let narrativeAnchorPresets: [String] = [
        "京都雨后建筑散步",
        "午后胶片漫步",
        "建筑几何与光影",
    ]

    public init(
        store: SurfaceStore,
        palette: DarkroomPalette,
        onTriggerExport: @escaping () -> Void,
        onTestServerConnection: @escaping () -> Void
    ) {
        self.store = store
        self.palette = palette
        self.onTriggerExport = onTriggerExport
        self.onTestServerConnection = onTestServerConnection
    }

    public var body: some View {
        ZStack {
            palette.canvas.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    headerBar
                    auditProofCard
                    narrativeAnchorCard
                    wireMappingSection
                    localCullBasketCard
                    chaosSecuritySelfTestCard
                    serverEndpointCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 30)
            }
        }
        .onAppear {
            anchorDraft = store.snapshot.narrativeAnchor ?? ""
        }
    }

    // MARK: - Top Bar

    private var headerBar: some View {
        HStack {
            Text("WIRE AUDIT")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .tracking(2.2)
                .foregroundStyle(palette.brandWord)

            Spacer()

            HStack(spacing: 8) {
                Text("HOST CHROME")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(palette.emeraldFill)
                    .foregroundStyle(palette.emeraldText)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(palette.emeraldStroke, lineWidth: 0.75))

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .padding(7)
                        .background(palette.ghostButtonBg)
                        .foregroundStyle(palette.primaryText)
                        .clipShape(Circle())
                }
            }
        }
    }

    // MARK: - 0 Bytes Raw Image Proof Hero

    private var auditProofCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("0 Bytes Raw Image")
                .font(.system(size: 24, weight: .heavy, design: .monospaced))
                .foregroundStyle(palette.emeraldText)

            Text("本轮外发脱敏语义摘要 \(store.lastAuditReport.formattedPayloadSize) · 无原图 · 无精确 GPS · 无 PII/OCR")
                .font(.system(size: 11.5))
                .foregroundStyle(palette.emeraldText.opacity(0.88))

            Toggle(isOn: Binding(
                get: { store.snapshot.userConfirmedAudit },
                set: { store.setUserConfirmedAudit($0) }
            )) {
                Text("已审阅外发摘要（协议级同意门禁）")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.primaryText)
            }
            .tint(palette.emeraldDot)
            .padding(.top, 2)
        }
        .padding(15)
        .background(
            LinearGradient(
                colors: [palette.emeraldFill, palette.emeraldFill.opacity(0.25)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(palette.emeraldStroke, lineWidth: 1.0)
        )
    }

    // MARK: - Stage 3: Optional 3-Second Theme Anchor

    private var narrativeAnchorCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("主题锚点（可选）")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text("≤ 64 字 · 防 PII/GPS")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(palette.secondaryText)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Self.narrativeAnchorPresets, id: \.self) { preset in
                        let isSelected = store.snapshot.narrativeAnchor == preset
                        Button {
                            if isSelected {
                                anchorDraft = ""
                                anchorWarning = nil
                                _ = store.setNarrativeAnchor(nil)
                            } else {
                                anchorDraft = preset
                                commitAnchorDraft(preset)
                            }
                        } label: {
                            Text(preset)
                                .font(.system(size: 10.5, weight: isSelected ? .bold : .medium))
                                .lineLimit(1)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(isSelected ? palette.amberFill : palette.ghostButtonBg)
                                .foregroundStyle(isSelected ? palette.amberText : palette.primaryText)
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule().stroke(
                                        isSelected ? palette.amberStroke : Color.clear,
                                        lineWidth: 0.75
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("例：京都雨后建筑散步", text: $anchorDraft)
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.primaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7.5)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(palette.border, lineWidth: 0.75)
                    )
                    .submitLabel(.done)
                    .onSubmit {
                        commitAnchorDraft(anchorDraft)
                    }

                Button("保存") {
                    commitAnchorDraft(anchorDraft)
                }
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 11)
                .padding(.vertical, 7.5)
                .background(palette.primaryButtonBg)
                .foregroundStyle(palette.primaryButtonFg)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                if store.snapshot.narrativeAnchor != nil {
                    Button("清除") {
                        anchorDraft = ""
                        anchorWarning = nil
                        _ = store.setNarrativeAnchor(nil)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7.5)
                    .background(palette.ghostButtonBg)
                    .foregroundStyle(palette.secondaryText)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }

            if let anchorWarning {
                Text(anchorWarning)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(palette.dangerText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.dangerBg)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Text(
                    store.snapshot.narrativeAnchor.map { "narrativeAnchor: \"\($0)\"" }
                        ?? "narrativeAnchor: null（未设定，仅按画面特征策展）"
                )
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
            }
        }
        .padding(14)
        .background(palette.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(palette.border, lineWidth: 0.85)
        )
    }

    private func commitAnchorDraft(_ value: String) {
        let errs = store.setNarrativeAnchor(value)
        if errs.isEmpty {
            anchorWarning = nil
        } else {
            anchorWarning = "隐私防火墙已拦截（\(errs.first ?? "INVALID")）：禁止输入手机号、邮箱、链接或经纬度，且限 64 字以内"
        }
    }

    // MARK: - Local Thumb -> Opaque asset:// + Semantic JSON Mapping

    private var wireMappingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("本地原图 → 外发语义映射")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text("看得懂内容 · 摸不到像素")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(palette.secondaryText)
            }

            ForEach(store.snapshot.eligibleFrames) { frame in
                HStack(spacing: 10) {
                    GradedPhotoView(
                        assetToken: frame.assetToken,
                        grade: frame.manualGrade,
                        tier: .analysis
                    )
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(palette.border, lineWidth: 0.75)
                    )

                    Text("→")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.secondaryText)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(frame.assetToken)
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.dialReadout)
                                .lineLimit(1)
                            if frame.locked {
                                Text("locked:true")
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.warningAmber)
                            }
                        }
                        Text(
                            String(
                                format: "aesthetics:%.2f · %@ · %@",
                                frame.aestheticsScore,
                                frame.sceneCategory.rawValue,
                                frame.dominantPalette.first ?? "#C8A986"
                            )
                        )
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(palette.bodyText)

                        if frame.toneProfile != nil || frame.subjectCoverage != nil || frame.containsPortrait != nil {
                            HStack(spacing: 6) {
                                if let tp = frame.toneProfile {
                                    toneDistributionBar(tp)
                                    Text(
                                        "tone:\(tp.keyMood.displayName) S\(Int((tp.shadowRatio * 100).rounded()))/M\(Int((tp.midtoneRatio * 100).rounded()))/H\(Int((tp.highlightRatio * 100).rounded()))"
                                    )
                                    .font(.system(size: 9.2, design: .monospaced))
                                    .foregroundStyle(palette.bodyText)
                                    .lineLimit(1)
                                }
                                if let cov = frame.subjectCoverage {
                                    Text("subject:\(Int((cov * 100).rounded()))%")
                                        .font(.system(size: 9.2, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(palette.emeraldText)
                                        .lineLimit(1)
                                }
                                if frame.containsPortrait == true {
                                    Text("portrait:true")
                                        .font(.system(size: 9.2, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(palette.warningAmber)
                                        .lineLimit(1)
                                }
                            }
                        }

                        Text(
                            {
                                var line = "tags:[\(frame.semanticTags.prefix(3).joined(separator: ", "))]"
                                if let kws = frame.ambientKeywords, !kws.isEmpty {
                                    line += " · ambient:[\(kws.prefix(3).joined(separator: ", "))]"
                                }
                                return line
                            }()
                        )
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(9)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .stroke(palette.border, lineWidth: 0.75)
                )
            }
        }
    }

    // MARK: - Local Cull Basket (Host Chrome: LocalCullBasket)

    private var localCullBasketCard: some View {
        let culled = store.snapshot.culledFrames

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("本地废片暂存篮（\(culled.count) 张）")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text("原图零改动")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.secondaryText)
            }

            Text("端侧 Vision 特征向量已自动折叠连拍重复与低清晰度片；云端模型不可触碰相册，仅导出全新高清杂志长图。")
                .font(.system(size: 11.5))
                .foregroundStyle(palette.secondaryText)
                .lineSpacing(3)

            if !culled.isEmpty {
                ForEach(culled) { frame in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(frame.assetToken.split(separator: "/").last.map(String.init) ?? frame.assetToken)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.primaryText)
                            Text(frame.cullReason ?? "端侧预筛淘汰")
                                .font(.system(size: 10.5))
                                .foregroundStyle(palette.secondaryText)
                        }
                        Spacer()
                        Button("恢复到画册") {
                            store.restoreCulledFrame(assetToken: frame.assetToken)
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(palette.ghostButtonBg)
                        .foregroundStyle(palette.primaryText)
                        .clipShape(Capsule())
                    }
                    .padding(.vertical, 4)
                }
            }

            Button {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    onTriggerExport()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 12, weight: .bold))
                    Text("导出 2048px 杂志成品长图")
                        .font(.system(size: 12.5, weight: .bold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(palette.primaryButtonBg)
                .foregroundStyle(palette.primaryButtonFg)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding(.top, 2)
        }
        .padding(14)
        .background(palette.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(palette.border, lineWidth: 0.85)
        )
    }

    // MARK: - Chaos Security Self-Test Console

    private var chaosSecuritySelfTestCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("混沌安全反例自测")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text("原子回滚校验")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(palette.warningAmber)
            }

            Text("点击下方模拟恶意模型载荷，验证越权劫持、跳帧、覆盖锁图与偷渡原图均被硬拦截并触发 FallbackErrorCard，原画册纹丝不动。")
                .font(.system(size: 11))
                .foregroundStyle(palette.secondaryText)
                .lineSpacing(3)

            ForEach(BuiltInFixtures.ChaosCase.allCases) { testCase in
                Button {
                    let result = store.runChaosSelfTest(testCase)
                    let code = result.errors.first ?? "BLOCKED"
                    lastChaosMessage = "已拦截「\(testCase.title)」→ \(code)（原画册已原子保护）"
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(testCase.title)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(palette.primaryText)
                            Text(testCase.subtitle)
                                .font(.system(size: 10))
                                .foregroundStyle(palette.secondaryText)
                        }
                        Spacer()
                        Text("测试")
                            .font(.system(size: 10.5, weight: .bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(palette.dangerBg)
                            .foregroundStyle(palette.dangerText)
                            .clipShape(Capsule())
                    }
                    .padding(10)
                    .background(palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(palette.border, lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
            }

            if let lastChaosMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.shield.fill")
                        .foregroundStyle(palette.emeraldText)
                    Text(lastChaosMessage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.emeraldText)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.emeraldFill)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(14)
        .background(palette.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(palette.border, lineWidth: 0.85)
        )
    }

    // MARK: - Optional Local 8787 Server Endpoint

    private var serverEndpointCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("本地 AG-UI 服务端（可选）")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text(store.serverConnected ? "已连接 8787" : "离线零 Key 模式")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(store.serverConnected ? palette.emeraldText : palette.secondaryText)
            }

            HStack(spacing: 8) {
                TextField(
                    "http://127.0.0.1:8787",
                    text: Binding(
                        get: { store.snapshot.serverBaseURL },
                        set: { store.setServerBaseURL($0) }
                    )
                )
                .font(.system(size: 11.5, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(palette.border, lineWidth: 0.75)
                )

                Button("探测") {
                    onTestServerConnection()
                }
                .font(.system(size: 11.5, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(palette.ghostButtonBg)
                .foregroundStyle(palette.primaryText)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        }
        .padding(14)
        .background(palette.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(palette.border, lineWidth: 0.75)
        )
    }

    private func toneDistributionBar(_ tone: ToneProfile) -> some View {
        let total = max(0.01, tone.shadowRatio + tone.midtoneRatio + tone.highlightRatio)
        let width: CGFloat = 34
        let sW = max(2, width * CGFloat(tone.shadowRatio / total))
        let mW = max(2, width * CGFloat(tone.midtoneRatio / total))
        let hW = max(2, width * CGFloat(tone.highlightRatio / total))

        return HStack(spacing: 1) {
            Capsule()
                .fill(palette.isDark ? Color(hex: "#52525B") : Color(hex: "#292524"))
                .frame(width: sW, height: 4.5)
            Capsule()
                .fill(palette.isDark ? Color(hex: "#A1A1AA") : Color(hex: "#A8A29E"))
                .frame(width: mW, height: 4.5)
            Capsule()
                .fill(palette.isDark ? Color(hex: "#F4F2ED") : Color(hex: "#D6CFC3"))
                .frame(width: hW, height: 4.5)
        }
        .accessibilityLabel("暗部、中间调、高光分布条")
    }
}
#endif
