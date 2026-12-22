import SwiftUI
import AVFoundation

/// Host Chrome 宿主外壳组件集合（明确排除在 A2UI 模型 Catalog 之外）：
/// 1. PrivacyShieldHUD
/// 2. ReasoningDrawer
/// 3. SpeechSummaryBar
/// 4. DestructiveConfirmSheet
/// 5. FallbackErrorCard

// MARK: - 1. PrivacyShieldHUD

public struct PrivacyShieldHUD: View {
    public let audit: PrivacyAuditRecord?
    public let localRescoreCount: Int
    public let networkRequestCount: Int

    @State private var showInspectorSheet = false

    public init(audit: PrivacyAuditRecord?, localRescoreCount: Int, networkRequestCount: Int) {
        self.audit = audit
        self.localRescoreCount = localRescoreCount
        self.networkRequestCount = networkRequestCount
    }

    public var body: some View {
        Button {
            showInspectorSheet = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.green)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("原图 0 Bytes")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)

                        Text("协议锁死")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.16), in: Capsule())
                            .foregroundStyle(.green)
                    }

                    Text(subtitleText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Text("看外发包")
                        .font(.caption.weight(.medium))
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.green.opacity(0.28), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showInspectorSheet) {
            PrivacyPayloadInspectorSheet(
                audit: audit,
                localRescoreCount: localRescoreCount,
                networkRequestCount: networkRequestCount
            )
        }
    }

    private var subtitleText: String {
        let payloadBytes = audit?.structuredPayloadBytes ?? 0
        return "结构化外发 \(payloadBytes) B · 端侧重排 \(localRescoreCount) 次（0 请求）"
    }
}

private struct PrivacyPayloadInspectorSheet: View {
    let audit: PrivacyAuditRecord?
    let localRescoreCount: Int
    let networkRequestCount: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        statCard(title: "原图外发", value: "0 Bytes", tint: .green)
                        statCard(title: "结构化 JSON", value: "\(audit?.structuredPayloadBytes ?? 0) B", tint: .blue)
                        statCard(title: "端侧零网重排", value: "\(localRescoreCount) 次", tint: .teal)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Label("零原图隐私契约核验", systemImage: "lock.doc.fill")
                            .font(.subheadline.weight(.semibold))
                        Text("仅允许不透明 asset://<batch>/<item> Token 与用户在隐私 X 光中确认的标量属性出网；所有 rawImage / base64 / rawOcrText 在协议层与发送层双重硬拦截。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text("当前网络请求次数：\(networkRequestCount)（拖动权重滑块始终为 0 次额外请求）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("真实外发 JSON Payload")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            if let mode = audit?.modeDescription {
                                Text(mode)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        ScrollView(.horizontal, showsIndicators: true) {
                            Text(audit?.prettyJSON ?? "{\n  \"status\": \"尚未外发任何数据\"\n}")
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(12)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(16)
            }
            .navigationTitle("隐私防火墙审计")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func statCard(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.weight(.bold))
                .foregroundStyle(tint)
                .minimumScaleFactor(0.8)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - 2. ReasoningDrawer

public struct ReasoningDrawer: View {
    public let reasoningText: String
    public let assistantMessage: String
    @State private var isExpanded: Bool = false

    public init(reasoningText: String, assistantMessage: String) {
        self.reasoningText = reasoningText
        self.assistantMessage = assistantMessage
    }

    public var body: some View {
        if !reasoningText.isEmpty || !assistantMessage.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                if !assistantMessage.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.teal)
                            .padding(.top, 2)
                        Text(assistantMessage)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !reasoningText.isEmpty {
                    DisclosureGroup(isExpanded: $isExpanded) {
                        Text(reasoningText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 6)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "brain.head.profile")
                                .font(.caption)
                            Text("查看思考流（rollmorph.reasoning.v1）")
                                .font(.caption.weight(.medium))
                        }
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.secondary.opacity(0.09))
            )
        }
    }
}

// MARK: - 3. SpeechSummaryBar (默认关闭，手动点选才朗读)

@Observable
@MainActor
public final class HostSpeechController: NSObject, AVSpeechSynthesizerDelegate {
    public private(set) var isSpeaking: Bool = false
    private let synthesizer = AVSpeechSynthesizer()

    public override init() {
        super.init()
        synthesizer.delegate = self
    }

    public func toggleSpeak(_ text: String) {
        if isSpeaking || synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
            isSpeaking = false
            return
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    public func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    public nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
        }
    }

    public nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
        }
    }
}

public struct SpeechSummaryBar: View {
    public let summaryText: String
    @State private var controller = HostSpeechController()

    public init(summaryText: String) {
        self.summaryText = summaryText
    }

    public var body: some View {
        HStack(spacing: 10) {
            Image(systemName: controller.isSpeaking ? "waveform.circle.fill" : "speaker.wave.2")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(controller.isSpeaking ? .teal : .secondary)

            VStack(alignment: .leading, spacing: 1) {
                Text(controller.isSpeaking ? "正在朗读决策摘要…" : "语音播报（默认关闭）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("仅手动点击后由系统本地语音合成，不自动打扰")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Button {
                controller.toggleSpeak(summaryText)
            } label: {
                Text(controller.isSpeaking ? "停止" : "朗读摘要")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        (controller.isSpeaking ? Color.red : Color.teal).opacity(0.16),
                        in: Capsule()
                    )
                    .foregroundStyle(controller.isSpeaking ? .red : .teal)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
        )
        .onDisappear {
            controller.stop()
        }
    }
}

// MARK: - 4. DestructiveConfirmSheet (宿主独立安全边界)

public struct DestructiveConfirmSheet: View {
    public let items: [CandidateItem]
    public let assetStore: LocalAssetStore
    public let onConfirm: () -> Void
    public let onCancel: () -> Void

    public init(
        items: [CandidateItem],
        assetStore: LocalAssetStore,
        onConfirm: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.items = items
        self.assetStore = assetStore
        self.onConfirm = onConfirm
        self.onCancel = onCancel
    }

    public var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .font(.title2)
                        .foregroundStyle(.red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("宿主独立危险操作确认")
                            .font(.headline)
                        Text("此弹窗由 RollMorph 宿主硬编码控制，AI 模型无法伪造或自动确认。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Text("即将移入本地「最近删除」的废片（共 \(items.count) 张）：")
                    .font(.subheadline.weight(.medium))

                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(items) { item in
                            HStack(spacing: 12) {
                                LocalAssetThumbnailView(
                                    assetToken: item.assetToken,
                                    assetStore: assetStore,
                                    cornerRadius: 8
                                )
                                .frame(width: 52, height: 52)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.label)
                                        .font(.subheadline.weight(.semibold))
                                    Text(item.assetToken)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                    if !item.riskNotes.isEmpty {
                                        Text(item.riskNotes.joined(separator: " · "))
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    }
                                }
                                Spacer()
                            }
                            .padding(10)
                            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }

                HStack(spacing: 12) {
                    Button(role: .cancel, action: onCancel) {
                        Text("取消")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive, action: onConfirm) {
                        Text("确认移入最近删除（\(items.count)）")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }
            }
            .padding(16)
            .navigationTitle("确认清理废片")
        }
    }
}

// MARK: - 5. FallbackErrorCard (畸形包 / 未注册组件 / Host Chrome 伪造兜底)

public struct FallbackErrorCard: View {
    public let diagnostic: FallbackDiagnostic
    public var onReset: (() -> Void)?

    public init(diagnostic: FallbackDiagnostic, onReset: (() -> Void)? = nil) {
        self.diagnostic = diagnostic
        self.onReset = onReset
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "shield.lefthalf.filled.trianglebadge.exclamationmark")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(diagnostic.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                    Text(diagnostic.code)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.orange)
                }
                Spacer()
            }

            Text(diagnostic.detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text("FallbackErrorCard · 已安全降级，App 运行正常")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                if let onReset {
                    Button("恢复正常场景", action: onReset)
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.orange.opacity(0.11))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
                )
        )
    }
}
