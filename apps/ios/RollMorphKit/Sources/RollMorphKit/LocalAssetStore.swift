import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public struct LocalSyntheticPreview: Equatable, Sendable {
    public let title: String
    public let subtitle: String
    public let badgeText: String
    public let symbolName: String
    public let accentHex: UInt
    public let secondaryHex: UInt
    public let simulatedBlurRadius: Double
    public let simulatedExposureBoost: Double

    public init(
        title: String,
        subtitle: String,
        badgeText: String,
        symbolName: String,
        accentHex: UInt,
        secondaryHex: UInt,
        simulatedBlurRadius: Double = 0,
        simulatedExposureBoost: Double = 0
    ) {
        self.title = title
        self.subtitle = subtitle
        self.badgeText = badgeText
        self.symbolName = symbolName
        self.accentHex = accentHex
        self.secondaryHex = secondaryHex
        self.simulatedBlurRadius = simulatedBlurRadius
        self.simulatedExposureBoost = simulatedExposureBoost
    }
}

public struct LocalAssetEntry: Identifiable, Sendable {
    public let assetToken: String
    public let syntheticPreview: LocalSyntheticPreview
    /// 用户通过前台 PhotosPicker 选入的本地原始 JPEG/PNG 数据（严格留存设备内存，0 字节出网）。
    public let localImageData: Data?

    public var id: String { assetToken }

    public init(
        assetToken: String,
        syntheticPreview: LocalSyntheticPreview,
        localImageData: Data? = nil
    ) {
        precondition(PrivacyFirewall.isValidOpaqueAssetToken(assetToken), "LocalAssetStore only accepts opaque asset:// tokens")
        self.assetToken = assetToken
        self.syntheticPreview = syntheticPreview
        self.localImageData = localImageData
    }
}

/// 端侧本地资产映射表：仅通过不透明 `asset://<batch>/<item>` Token 解析本地图片或合成样例预览。
/// 保证原图数据永不流入协议模型或网络层。
@Observable
@MainActor
public final class LocalAssetStore {
    public private(set) var entries: [String: LocalAssetEntry] = [:]
    public private(set) var userImportedTokens: [String] = []

    public init() {
        registerBuiltInPreviews()
    }

    public func entry(for assetToken: String) -> LocalAssetEntry? {
        entries[assetToken]
    }

    /// 绑定用户从前台 `PhotosPicker` 选入的图片数据，分配不透明 Token。
    @discardableResult
    public func registerUserPickedImage(
        data: Data,
        batchId: String = "local_pick",
        index: Int,
        label: String
    ) -> String {
        let token = "asset://\(batchId)/img_\(index)"
        let entry = LocalAssetEntry(
            assetToken: token,
            syntheticPreview: LocalSyntheticPreview(
                title: label,
                subtitle: "前台 PhotosPicker 本地导入",
                badgeText: "本地原图",
                symbolName: "photo.on.rectangle.angled",
                accentHex: 0x0EA5E9,
                secondaryHex: 0x1D4ED8
            ),
            localImageData: data
        )
        entries[token] = entry
        if !userImportedTokens.contains(token) {
            userImportedTokens.append(token)
        }
        return token
    }

    public func clearUserPickedImages() {
        for token in userImportedTokens {
            entries.removeValue(forKey: token)
        }
        userImportedTokens.removeAll()
    }

    private func registerBuiltInPreviews() {
        let builtIns: [LocalAssetEntry] = [
            // 场景 1：酒店比价截图样例
            LocalAssetEntry(
                assetToken: "asset://batch_hotels_01/opt_a",
                syntheticPreview: LocalSyntheticPreview(
                    title: "湖滨云栖酒店",
                    subtitle: "¥680 · 0.6km · 含双早",
                    badgeText: "4.8 ★",
                    symbolName: "building.2.crop.circle.fill",
                    accentHex: 0x0D9488,
                    secondaryHex: 0x115E59
                )
            ),
            LocalAssetEntry(
                assetToken: "asset://batch_hotels_01/opt_b",
                syntheticPreview: LocalSyntheticPreview(
                    title: "城西设计民宿",
                    subtitle: "¥460 · 3.4km · 安静 9.2",
                    badgeText: "高性价比",
                    symbolName: "house.and.flag.fill",
                    accentHex: 0x2563EB,
                    secondaryHex: 0x1E3A8A
                )
            ),
            LocalAssetEntry(
                assetToken: "asset://batch_hotels_01/opt_c",
                syntheticPreview: LocalSyntheticPreview(
                    title: "商圈网红轻奢店",
                    subtitle: "¥890 · 临街偏吵 · 超预算",
                    badgeText: "超预算",
                    symbolName: "sparkles.rectangle.stack.fill",
                    accentHex: 0xE11D48,
                    secondaryHex: 0x881337
                )
            ),
            LocalAssetEntry(
                assetToken: "asset://batch_hotels_01/opt_d",
                syntheticPreview: LocalSyntheticPreview(
                    title: "南山隐逸精品店",
                    subtitle: "¥740 · 安静 9.5 · 4.9 ★",
                    badgeText: "安静首选",
                    symbolName: "leaf.circle.fill",
                    accentHex: 0x059669,
                    secondaryHex: 0x064E3B
                )
            ),
            // 场景 2：连拍废片淘汰样例
            LocalAssetEntry(
                assetToken: "asset://batch_citywalk_02/shot_1",
                syntheticPreview: LocalSyntheticPreview(
                    title: "逆光街角 #1",
                    subtitle: "清晰 92% · 构图 88%",
                    badgeText: "锐利",
                    symbolName: "sun.max.trianglebadge.exclamationmark.fill",
                    accentHex: 0xD97706,
                    secondaryHex: 0x78350F
                )
            ),
            LocalAssetEntry(
                assetToken: "asset://batch_citywalk_02/shot_2",
                syntheticPreview: LocalSyntheticPreview(
                    title: "同机位抖动 #2",
                    subtitle: "清晰 34% · 轻微手抖",
                    badgeText: "模糊重复",
                    symbolName: "camera.metering.unknown",
                    accentHex: 0x64748B,
                    secondaryHex: 0x334155,
                    simulatedBlurRadius: 2.2
                )
            ),
            LocalAssetEntry(
                assetToken: "asset://batch_citywalk_02/shot_3",
                syntheticPreview: LocalSyntheticPreview(
                    title: "过曝抓拍 #3",
                    subtitle: "高光溢出 · 构图 61%",
                    badgeText: "过曝",
                    symbolName: "sun.max.fill",
                    accentHex: 0xEA580C,
                    secondaryHex: 0x9A3412,
                    simulatedExposureBoost: 0.25
                )
            ),
            LocalAssetEntry(
                assetToken: "asset://batch_citywalk_02/shot_4",
                syntheticPreview: LocalSyntheticPreview(
                    title: "咖啡窗景 #4",
                    subtitle: "差异度 94% · 构图 91%",
                    badgeText: "佳作",
                    symbolName: "cup.and.saucer.fill",
                    accentHex: 0x0F766E,
                    secondaryHex: 0x134E4A
                )
            )
        ]

        for entry in builtIns {
            entries[entry.assetToken] = entry
        }
    }
}

/// 端侧资产缩略图渲染器：仅接收不透明 `asset://` Token，从本地安全映射表渲染真实本地图或精美合成预览。
public struct LocalAssetThumbnailView: View {
    public let assetToken: String
    public let assetStore: LocalAssetStore
    public var cornerRadius: CGFloat = 12

    public init(assetToken: String, assetStore: LocalAssetStore, cornerRadius: CGFloat = 12) {
        self.assetToken = assetToken
        self.assetStore = assetStore
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        let entry = assetStore.entry(for: assetToken)
        Group {
            if let data = entry?.localImageData, let image = platformImage(from: data) {
                image
                    .resizable()
                    .scaledToFill()
            } else if let preview = entry?.syntheticPreview {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(
                        colors: [Color(hex: preview.accentHex), Color(hex: preview.secondaryHex)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .overlay {
                        if preview.simulatedExposureBoost > 0 {
                            Color.white.opacity(preview.simulatedExposureBoost)
                        }
                    }

                    // 细腻摄影构图辅助线与图标
                    Image(systemName: preview.symbolName)
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.28))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(10)
                        .blur(radius: preview.simulatedBlurRadius)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(preview.badgeText)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.32), in: Capsule())
                            .foregroundStyle(.white)

                        Text(preview.title)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .padding(8)
                    .blur(radius: preview.simulatedBlurRadius * 0.45)
                }
            } else {
                ZStack {
                    Color.secondary.opacity(0.15)
                    VStack(spacing: 4) {
                        Image(systemName: "lock.shield")
                            .font(.title3)
                        Text("本地占位")
                            .font(.caption2)
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private func platformImage(from data: Data) -> Image? {
        #if canImport(UIKit)
        guard let uiImage = UIImage(data: data) else { return nil }
        return Image(uiImage: uiImage)
        #elseif canImport(AppKit)
        guard let nsImage = NSImage(data: data) else { return nil }
        return Image(nsImage: nsImage)
        #else
        return nil
        #endif
    }
}

extension Color {
    init(hex: UInt, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}
