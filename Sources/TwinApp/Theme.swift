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

/// A theme is an accent plus two backdrop colors for the glass to pick up.
struct TwinTheme: Identifiable, Equatable {
    let id: String
    let name: String
    let accent: Color
    let glowA: Color
    let glowB: Color

    static let all: [TwinTheme] = [
        // The colors of Cauta's ring.
        TwinTheme(id: "cauta", name: "Cauta", accent: hex("0B8F68"), glowA: hex("26E59A"), glowB: hex("08A899")),
        TwinTheme(id: "aurora", name: "Aurora", accent: hex("5B5BF0"), glowA: hex("6C63FF"), glowB: hex("19B8C4")),
        TwinTheme(id: "ocean", name: "Ocean", accent: hex("0A7AE0"), glowA: hex("1C8DF2"), glowB: hex("2FD0B5")),
        TwinTheme(id: "sunset", name: "Sunset", accent: hex("E0533D"), glowA: hex("FF7A59"), glowB: hex("C13C9A")),
        TwinTheme(id: "graphite", name: "Graphite", accent: hex("5F6673"), glowA: hex("8A93A3"), glowB: hex("5C6470"))
    ]

    static func named(_ id: String) -> TwinTheme {
        all.first { $0.id == id } ?? all[0]
    }

    static func modeColor(_ mode: TwinMode) -> Color {
        switch mode {
        case .nativeClone: return .indigo
        case .webTwin: return .teal
        case .directProfile: return .orange
        }
    }

    private static func hex(_ value: String) -> Color { CodableColor(hex: value).swiftUIColor }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = TwinTheme.all[0]
}

extension EnvironmentValues {
    var twinTheme: TwinTheme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// Soft color behind the glass. It glides when the section or theme changes and is otherwise still,
/// so an idle window costs nothing to draw.
struct ThemeBackdrop: View {
    @Environment(\.twinTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var phase: Int = 0

    var body: some View {
        GeometryReader { proxy in
            let reach = max(proxy.size.width, proxy.size.height)
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                glow(theme.glowA, radius: reach * 0.62)
                    .position(x: proxy.size.width * [0.14, 0.72, 0.38, 0.88][phase % 4], y: proxy.size.height * 0.04)
                glow(theme.glowB, radius: reach * 0.58)
                    .position(x: proxy.size.width * [0.92, 0.18, 0.80, 0.30][phase % 4], y: proxy.size.height * 0.96)
            }
            .animation(reduceMotion ? nil : .smooth(duration: 1.1), value: phase)
            .animation(.easeInOut(duration: 0.5), value: theme)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func glow(_ color: Color, radius: CGFloat) -> some View {
        RadialGradient(
            colors: [color.opacity(scheme == .dark ? 0.34 : 0.26), color.opacity(0)],
            center: .center, startRadius: 0, endRadius: radius
        )
        .frame(width: radius * 2, height: radius * 2)
    }
}

// MARK: - Glass

extension View {
    /// Liquid Glass on macOS 26 and later, a matching material on macOS 14 and 15.
    @ViewBuilder
    func glassSurface(radius: CGFloat = 18, tint: Color? = nil, interactive: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26.0, *) {
            glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background {
                shape.fill(.ultraThinMaterial)
                if let tint { shape.fill(tint) }
            }
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom)
            ))
            .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
        }
    }

    /// Fills the whole window, sidebar and toolbar included, so they read as one piece of glass.
    @ViewBuilder
    func windowBackdrop<Backdrop: View>(_ backdrop: Backdrop) -> some View {
        if #available(macOS 15.0, *) {
            containerBackground(for: .window) { backdrop }
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        } else {
            background(backdrop)
        }
    }

    @ViewBuilder
    func glassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }

    /// A quiet fill for rows that sit inside a glass surface. Glass is never stacked on glass.
    func insetSurface(radius: CGFloat = 12, tint: Color = .primary, opacity: Double = 0.05) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(tint.opacity(opacity)))
    }
}

/// Lets neighbouring glass shapes share one rendering pass.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

// MARK: - Small pieces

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
            .background(Capsule().fill(filled ? color : color.opacity(0.14)))
            .lineLimit(1)
    }
}

struct AppIcon: View {
    let image: NSImage
    let size: CGFloat

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct SheetCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassSurface(radius: 13, interactive: true)
        .accessibilityLabel("Close")
    }
}

/// The Twin mark, drawn as vectors: one tile that slides apart into two.
struct TwinMark: View {
    @Environment(\.twinTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var size: CGFloat = 84
    /// 0 is a single tile, 1 is fully separated. Leave nil to play the split once on appear.
    var separation: Double?

    @State private var played = false

    private var amount: Double { separation ?? (played ? 1 : 0) }

    var body: some View {
        let tile = size * 0.62
        let shift = size * 0.16 * amount
        ZStack {
            RoundedRectangle(cornerRadius: tile * 0.27, style: .continuous)
                .fill(LinearGradient(colors: [theme.glowB.opacity(0.55), theme.glowA.opacity(0.35)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: tile * 0.27, style: .continuous).strokeBorder(.white.opacity(0.55), lineWidth: size * 0.014))
                .frame(width: tile, height: tile)
                .rotationEffect(.degrees(7 * amount))
                .offset(x: shift, y: -shift)
            RoundedRectangle(cornerRadius: tile * 0.27, style: .continuous)
                .fill(LinearGradient(colors: [theme.glowA, theme.glowB], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: tile * 0.27, style: .continuous).strokeBorder(.white.opacity(0.4), lineWidth: size * 0.014))
                .frame(width: tile, height: tile)
                .shadow(color: theme.glowA.opacity(0.35), radius: size * 0.10, y: size * 0.05)
                .offset(x: -shift, y: shift)
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : .spring(duration: 0.8, bounce: 0.35), value: amount)
        .task {
            guard separation == nil else { return }
            try? await Task.sleep(for: .milliseconds(180))
            played = true
        }
        .accessibilityHidden(true)
    }
}
