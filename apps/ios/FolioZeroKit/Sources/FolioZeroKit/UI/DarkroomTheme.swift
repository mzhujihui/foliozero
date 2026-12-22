import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

/// Dual-mode editorial aesthetics: Darkroom Obsidian (#0A0A0B) & Gallery Warm Paper (#F6F4EF).
public struct DarkroomPalette: Sendable {
    public let isDark: Bool

    public init(isDark: Bool) {
        self.isDark = isDark
    }

    public var canvas: Color { isDark ? Color(hex: "#0A0A0B") : Color(hex: "#F6F4EF") }
    public var surface: Color { isDark ? Color(hex: "#141416") : Color(hex: "#FFFFFF") }
    public var surfaceElevated: Color { isDark ? Color(hex: "#16171B") : Color(hex: "#FFFFFF") }
    public var dockSurface: Color { isDark ? Color(hex: "#1C1C20").opacity(0.95) : Color(hex: "#FFFFFF").opacity(0.96) }
    public var border: Color { isDark ? Color.white.opacity(0.09) : Color(hex: "#E5E0D6") }
    public var strongBorder: Color { isDark ? Color.white.opacity(0.16) : Color(hex: "#D6CFC3") }

    public var primaryText: Color { isDark ? Color(hex: "#F4F2ED") : Color(hex: "#1A1918") }
    public var secondaryText: Color { isDark ? Color(hex: "#8E8D92") : Color(hex: "#78716C") }
    public var bodyText: Color { isDark ? Color(hex: "#D4D1CA") : Color(hex: "#292524") }
    public var brandWord: Color { isDark ? Color(hex: "#E7E3DA") : Color(hex: "#1C1917") }

    public var emeraldFill: Color { isDark ? Color(hex: "#34D399").opacity(0.14) : Color(hex: "#059669").opacity(0.10) }
    public var emeraldStroke: Color { isDark ? Color(hex: "#34D399").opacity(0.28) : Color(hex: "#059669").opacity(0.28) }
    public var emeraldText: Color { isDark ? Color(hex: "#6EE7B7") : Color(hex: "#047857") }
    public var emeraldDot: Color { isDark ? Color(hex: "#34D399") : Color(hex: "#059669") }

    public var amberFill: Color { isDark ? Color(hex: "#E8A85C").opacity(0.16) : Color(hex: "#1C1917") }
    public var amberStroke: Color { isDark ? Color(hex: "#E8A85C").opacity(0.32) : Color(hex: "#1C1917") }
    public var amberText: Color { isDark ? Color(hex: "#F6C383") : Color(hex: "#F6F4EF") }
    public var warningAmber: Color { Color(hex: "#FBBF24") }
    public var dialCyan: Color { isDark ? Color(hex: "#38BDF8") : Color(hex: "#0284C7") }
    public var dialReadout: Color { isDark ? Color(hex: "#7DD3FC") : Color(hex: "#0369A1") }

    public var primaryButtonBg: Color { isDark ? Color(hex: "#F4F2ED") : Color(hex: "#1C1917") }
    public var primaryButtonFg: Color { isDark ? Color(hex: "#0A0A0B") : Color(hex: "#F6F4EF") }
    public var ghostButtonBg: Color { isDark ? Color.white.opacity(0.08) : Color(hex: "#EAE5DC") }
    public var ghostButtonFg: Color { isDark ? Color(hex: "#D4D4D8") : Color(hex: "#292524") }

    public var dangerBg: Color { isDark ? Color(hex: "#EF4444").opacity(0.14) : Color(hex: "#DC2626").opacity(0.08) }
    public var dangerStroke: Color { isDark ? Color(hex: "#F87171").opacity(0.35) : Color(hex: "#DC2626").opacity(0.28) }
    public var dangerText: Color { isDark ? Color(hex: "#FCA5A5") : Color(hex: "#B91C1C") }
}

public extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var intVal: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&intVal)
        let r = Double((intVal & 0xFF0000) >> 16) / 255.0
        let g = Double((intVal & 0x00FF00) >> 8) / 255.0
        let b = Double(intVal & 0x0000FF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

#if canImport(UIKit)
/// Memory-safe CoreImage-graded photo view using 1024px display tier downsampling.
public struct GradedPhotoView: View {
    public let assetToken: String
    public let grade: ManualGrade?
    public let tier: AssetRenderTier
    public let bypassGrade: Bool

    @State private var renderedImage: UIImage?

    public init(
        assetToken: String,
        grade: ManualGrade?,
        tier: AssetRenderTier = .display,
        bypassGrade: Bool = false
    ) {
        self.assetToken = assetToken
        self.grade = grade
        self.tier = tier
        self.bypassGrade = bypassGrade
    }

    private var renderKey: String {
        let g = bypassGrade ? ManualGrade.neutral : (grade ?? .neutral)
        return "\(assetToken)|\(tier.rawValue)|\(g.tempDeltaK)|\(g.contrast)|\(g.fade)|\(g.grain)|\(g.exposureEv ?? 0)"
    }

    public var body: some View {
        Group {
            if let renderedImage {
                Image(uiImage: renderedImage)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(Color(hex: "#18181B"))
                    .overlay {
                        Image(systemName: "film")
                            .font(.system(size: 18, weight: .light))
                            .foregroundStyle(Color.white.opacity(0.28))
                    }
            }
        }
        .task(id: renderKey) {
            let appliedGrade = bypassGrade ? nil : grade
            let token = assetToken
            let targetTier = tier
            let image = await Task.detached(priority: .userInitiated) {
                DarkroomRenderer.shared.renderGradedUIImage(
                    for: token,
                    grade: appliedGrade,
                    tier: targetTier
                )
            }.value
            renderedImage = image
        }
    }
}
#endif
