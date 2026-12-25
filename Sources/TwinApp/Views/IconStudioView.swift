import AppKit
import SwiftUI
import TwinCore
import UniformTypeIdentifiers

struct IconStudioView: View {
    let baseIcon: NSImage
    @Binding var config: TwinIconConfig
    var originalLabel: String = "Original"
    var twinLabel: String = "Twin"

    @State private var styleThumbnails: [IconStyleKind: NSImage] = [:]
    @State private var renderedPreview: NSImage?

    private let badgePresets = ["", "TWIN", "2", "WORK", "HOME", "PRO", "DEV"]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Side-by-side macOS Dock Preview
            dockComparisonBanner

            // Style Picker Row
            VStack(alignment: .leading, spacing: 8) {
                Text("Icon Style")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 7), spacing: 8) {
                    ForEach(IconStyleKind.allCases) { style in
                        styleTile(style)
                    }
                }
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

            // Tint Color & Contrast Controls
            if config.style == .tinted || config.style == .blackAndWhite || config.style == .twinSplit {
                HStack(spacing: 18) {
                    if config.style == .tinted {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Tint Color")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                ForEach(CodableColor.presets, id: \.name) { preset in
                                    colorDot(preset.color, selected: config.tintColor == preset.color) {
                                        config.tintColor = preset.color
                                    }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Contrast")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.0f%%", config.contrast * 100))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                        Slider(value: $config.contrast, in: 0.85...1.6)
                            .frame(maxWidth: 180)
                    }
                }
            }

            Divider()

            // Corner Badge Controls
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Corner Badge")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Toggle("Frame Ring", isOn: $config.showRing)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                HStack(spacing: 6) {
                    ForEach(badgePresets, id: \.self) { preset in
                        let isSelected = config.badgeText.uppercased() == preset
                        Button {
                            config.badgeText = preset
                        } label: {
                            Text(preset.isEmpty ? "None" : preset)
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.07))
                                )
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }

                    TextField("Custom", text: $config.badgeText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 82)
                        .onChange(of: config.badgeText) { _, newValue in
                            if newValue.count > 6 {
                                config.badgeText = String(newValue.prefix(6))
                            }
                        }
                }

                if !config.badgeText.trimmingCharacters(in: .whitespaces).isEmpty || config.showRing {
                    HStack(spacing: 18) {
                        HStack(spacing: 6) {
                            Text("Color")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            ForEach(CodableColor.presets, id: \.name) { preset in
                                colorDot(preset.color, selected: config.badgeColor == preset.color) {
                                    config.badgeColor = preset.color
                                    config.ringColor = preset.color
                                }
                            }
                        }
                        Spacer()
                        Picker("Corner", selection: $config.badgePosition) {
                            ForEach(BadgePosition.allCases) { pos in
                                Text(pos.displayName).tag(pos)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(width: 145)
                        .controlSize(.small)
                    }
                }
            }
        }
        .onAppear {
            rebuildThumbnails()
            rebuildPreview()
        }
        .onChange(of: config) { _, _ in
            rebuildPreview()
        }
        .onChange(of: baseIcon) { _, _ in
            rebuildThumbnails()
            rebuildPreview()
        }
    }

    private var dockComparisonBanner: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18)
                .fill(TwinTheme.dockShelfGradient)
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                )

            HStack(spacing: 34) {
                VStack(spacing: 7) {
                    Image(nsImage: baseIcon)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 78, height: 78)
                        .shadow(color: .black.opacity(0.16), radius: 8, y: 4)
                    Text(originalLabel)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: 110)
                }

                VStack(spacing: 4) {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    Text("VS")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.tertiary)
                }

                VStack(spacing: 7) {
                    if let preview = renderedPreview {
                        Image(nsImage: preview)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 86, height: 86)
                            .shadow(color: .black.opacity(0.24), radius: 10, y: 5)
                    } else {
                        RoundedRectangle(cornerRadius: 18)
                            .fill(Color.primary.opacity(0.08))
                            .frame(width: 86, height: 86)
                    }
                    Text(twinLabel.isEmpty ? "Twin" : twinLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .frame(maxWidth: 140)
                }
            }
            .padding(.vertical, 18)
            .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity)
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
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11)
                                .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 2 : 1)
                        )
                        .frame(height: 56)

                    if let thumb = styleThumbnails[style] {
                        Image(nsImage: thumb)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 42, height: 42)
                    } else if style == .customImage {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 20))
                            .foregroundStyle(.secondary)
                    }
                }
                Text(style.displayName)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            }
        }
        .buttonStyle(.plain)
        .help(style.subtitle)
    }

    private func colorDot(_ color: CodableColor, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Circle()
                .fill(color.swiftUIColor)
                .frame(width: 19, height: 19)
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(0.9), lineWidth: selected ? 2.5 : 0.75)
                )
                .overlay(
                    Circle()
                        .strokeBorder(Color.accentColor, lineWidth: selected ? 1.5 : 0)
                        .padding(-2)
                )
        }
        .buttonStyle(.plain)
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
            rebuildThumbnails()
            rebuildPreview()
        }
    }

    private func rebuildPreview() {
        renderedPreview = IconRenderer.shared.render(baseIcon: baseIcon, config: config, size: 256)
    }

    private func rebuildThumbnails() {
        var thumbs: [IconStyleKind: NSImage] = [:]
        for style in IconStyleKind.allCases {
            if style == .customImage && config.customImagePath == nil { continue }
            var sample = config
            sample.style = style
            sample.badgeText = ""
            sample.showRing = false
            thumbs[style] = IconRenderer.shared.render(baseIcon: baseIcon, config: sample, size: 128)
        }
        styleThumbnails = thumbs
    }
}
