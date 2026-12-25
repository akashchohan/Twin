import AppKit
import SwiftUI
import TwinCore
import UniformTypeIdentifiers

/// Lets a rendered image cross back from a background task. Each one is created there and then only read.
private struct RenderedImage: @unchecked Sendable {
    let image: NSImage
}

struct IconStudioView: View {
    let baseIcon: NSImage
    @Binding var config: TwinIconConfig
    var originalLabel: String = "Original"
    var twinLabel: String = "Twin"
    /// 0 to 1 while the twin is being created, nil otherwise.
    var progress: Double?

    @Environment(\.twinTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var styleThumbnails: [IconStyleKind: NSImage] = [:]
    @State private var renderedPreview: NSImage?
    @State private var hasSplit = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            pairPreview

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(IconStyleKind.allCases) { styleTile($0) }
            }

            // Custom Image Picker when Custom style selected
            if config.style == .customImage {
                HStack {
                    Button {
                        pickCustomImage()
                    } label: {
                        Label(config.customImagePath == nil ? "Choose Image…" : "Replace Image…", systemImage: "photo.badge.plus")
                    }
                    if let path = config.customImagePath {
                        Text(URL(fileURLWithPath: path).lastPathComponent)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
            }

            if config.style == .tinted {
                HStack(spacing: 4) {
                    ForEach(CodableColor.presets, id: \.name) { preset in
                        ColorDot(preset: preset, isSelected: config.tintColor == preset.color) { config.tintColor = preset.color }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .task(id: PreviewKey(config: config, base: ObjectIdentifier(baseIcon))) {
            // Dragging the contrast slider changes this many times a second; only draw when it settles.
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled else { return }
            await renderPreview()
        }
        .task(id: ObjectIdentifier(baseIcon)) { await renderThumbnails() }
        .onChange(of: config.customImagePath) { Task { await renderThumbnails() } }
    }

    /// The original and its twin. They start stacked and slide apart, and the twin fills in as it is made.
    private var pairPreview: some View {
        let distance: CGFloat = hasSplit ? 66 : 0
        return ZStack {
            iconColumn(baseIcon, label: originalLabel, isTwin: false)
                .offset(x: -distance)
            iconColumn(renderedPreview ?? baseIcon, label: twinLabel.isEmpty ? "Twin" : twinLabel, isTwin: true)
                .offset(x: distance)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .glassSurface(radius: 24)
        .task {
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.35)) { hasSplit = true }
        }
    }

    private func iconColumn(_ image: NSImage, label: String, isTwin: Bool) -> some View {
        VStack(spacing: 8) {
            ZStack {
                AppIcon(image: image, size: 84)
                    .opacity(isTwin && progress != nil ? 0.45 : 1)
                    .shadow(color: .black.opacity(0.22), radius: 9, y: 5)
                if isTwin, let progress {
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 52, height: 52)
                        .animation(.smooth(duration: 0.4), value: progress)
                }
            }
            Text(label)
                .font(.system(size: 12, weight: isTwin ? .semibold : .regular))
                .foregroundStyle(isTwin ? .primary : .secondary)
                .lineLimit(1)
                .frame(maxWidth: 124)
                .opacity(hasSplit ? 1 : 0)
        }
    }

    private func styleTile(_ style: IconStyleKind) -> some View {
        let isSelected = config.style == style
        return Button {
            if style == .customImage && config.customImagePath == nil {
                config.style = style
                pickCustomImage()
            } else {
                config.style = style
            }
        } label: {
            VStack(spacing: 5) {
                Group {
                    if let thumb = styleThumbnails[style] {
                        AppIcon(image: thumb, size: 42)
                    } else {
                        Image(systemName: style == .customImage ? "photo.badge.plus" : "app")
                            .font(.system(size: 20))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .insetSurface(radius: 14, tint: isSelected ? theme.accent : .primary, opacity: isSelected ? 0.20 : 0.05)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.accent, lineWidth: isSelected ? 2 : 0))
                Text(style.displayName)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .animation(.spring(duration: 0.25, bounce: 0.3), value: isSelected)
        }
        .buttonStyle(LiftButtonStyle())
        .help(style.subtitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func pickCustomImage() {
        let panel = NSOpenPanel()
        panel.title = "Choose Custom Twin Icon Image"
        panel.allowedContentTypes = [.png, .jpeg, .icns, .tiff, .heic]
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            config.customImagePath = url.path
            config.style = .customImage
        }
    }

    private struct PreviewKey: Equatable {
        let config: TwinIconConfig
        let base: ObjectIdentifier
    }

    private func renderPreview() async {
        let base = RenderedImage(image: baseIcon)
        let current = config
        renderedPreview = await Task.detached(priority: .userInitiated) {
            RenderedImage(image: IconRenderer.shared.render(baseIcon: base.image, config: current, size: 256))
        }.value.image
    }

    private func renderThumbnails() async {
        let base = RenderedImage(image: baseIcon)
        let current = config
        let rendered = await Task.detached(priority: .userInitiated) {
            var result: [IconStyleKind: RenderedImage] = [:]
            for style in IconStyleKind.allCases {
                if style == .customImage && current.customImagePath == nil { continue }
                var sample = current
                sample.style = style
                sample.badgeText = ""
                sample.showRing = false
                result[style] = RenderedImage(image: IconRenderer.shared.render(baseIcon: base.image, config: sample, size: 96))
            }
            return result
        }.value
        styleThumbnails = rendered.mapValues(\.image)
    }
}

struct ColorDot: View {
    let preset: (name: String, color: CodableColor)
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(preset.color.swiftUIColor)
                .frame(width: 18, height: 18)
                .overlay(Circle().strokeBorder(.white.opacity(0.6)))
                .padding(3)
                .overlay(Circle().strokeBorder(preset.color.swiftUIColor, lineWidth: isSelected ? 2 : 0))
        }
        .buttonStyle(.plain)
        .help(preset.name)
        .accessibilityLabel(preset.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct BadgeEditor: View {
    @Binding var config: TwinIconConfig

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField("Badge", text: $config.badgeText, prompt: Text("None"))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                    .onChange(of: config.badgeText) { _, value in
                        if value.count > 6 { config.badgeText = String(value.prefix(6)) }
                    }
                Picker("Position", selection: $config.badgePosition) {
                    ForEach(BadgePosition.allCases) { Text($0.displayName).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Spacer()
                Toggle("Ring", isOn: $config.showRing)
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            HStack(spacing: 4) {
                ForEach(CodableColor.presets, id: \.name) { preset in
                    ColorDot(preset: preset, isSelected: config.badgeColor == preset.color) {
                        config.badgeColor = preset.color
                        config.ringColor = preset.color
                    }
                }
            }
            if [.tinted, .blackAndWhite, .twinSplit].contains(config.style) {
                Slider(value: $config.contrast, in: 0.85...1.6) { Text("Contrast") }
                    .frame(maxWidth: 260)
            }
        }
    }
}
