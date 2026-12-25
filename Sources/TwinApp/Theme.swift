import AppKit
import SwiftUI
import TwinCore

extension CodableColor {
    var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    static let presets: [(name: String, color: CodableColor)] = [
        ("Noir", .noir),
        ("Indigo", .indigo),
        ("Emerald", .emerald),
        ("Amber", .amber),
        ("Rose", .rose),
        ("Teal", .teal),
        ("Violet", .violet),
        ("Sky", .sky)
    ]
}

enum TwinTheme {
    static let cardRadius: CGFloat = 16
    static let badgeRadius: CGFloat = 6
    static let dockShelfGradient = LinearGradient(
        colors: [
            Color.primary.opacity(0.06),
            Color.primary.opacity(0.11)
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    static func modeColor(_ mode: TwinMode) -> Color {
        switch mode {
        case .nativeClone: return Color.indigo
        case .webTwin: return Color.teal
        case .directProfile: return Color.orange
        }
    }
}

struct PillBadge: View {
    let text: String
    var color: Color = .secondary
    var filled: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(filled ? Color.white : color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(filled ? color : color.opacity(0.14))
            )
            .lineLimit(1)
    }
}
