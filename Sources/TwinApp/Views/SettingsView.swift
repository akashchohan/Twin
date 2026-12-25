import AppKit
import SwiftUI
import TwinCore

struct SettingsView: View {
    @Bindable var viewModel: TwinViewModel

    var body: some View {
        Form {
            Section("Default Twin Appearance") {
                Picker("Default Icon Style", selection: $viewModel.settings.defaultIconStyle) {
                    ForEach(IconStyleKind.allCases.filter { $0 != .customImage }) { style in
                        Text("\(style.displayName) — \(style.subtitle)").tag(style)
                    }
                }
                .onChange(of: viewModel.settings.defaultIconStyle) { _, _ in
                    viewModel.saveSettings()
                }

                TextField("Default Corner Badge", text: $viewModel.settings.defaultBadgeText)
                    .onChange(of: viewModel.settings.defaultBadgeText) { _, newValue in
                        if newValue.count > 6 {
                            viewModel.settings.defaultBadgeText = String(newValue.prefix(6))
                        }
                        viewModel.saveSettings()
                    }
                Text("You can always customize the icon style, color, badge, and ring for each twin when creating or editing it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Menu Bar") {
                Toggle("Show Twin quick switcher in menu bar", isOn: $viewModel.settings.showMenuBarExtra)
                    .onChange(of: viewModel.settings.showMenuBarExtra) { _, _ in
                        viewModel.saveSettings()
                    }
            }

            Section("Storage Locations") {
                LabeledContent("Twin Apps Folder") {
                    HStack {
                        Text(viewModel.customTwinAppsDirectory()?.path ?? viewModel.manager.paths.twinAppsDirectory.path)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("Choose…") {
                            chooseTwinsDirectory()
                        }
                        Button("Open") {
                            let target = viewModel.customTwinAppsDirectory() ?? viewModel.manager.paths.twinAppsDirectory
                            try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(target)
                        }
                    }
                }

                LabeledContent("Isolated Data Root") {
                    HStack {
                        Text(viewModel.manager.paths.instancesDirectory.path)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("Open") {
                            try? FileManager.default.createDirectory(at: viewModel.manager.paths.instancesDirectory, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(viewModel.manager.paths.instancesDirectory)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
    }

    private func chooseTwinsDirectory() {
        let panel = NSOpenPanel()
        panel.title = "Choose Folder for Twin Apps"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            viewModel.settings.customTwinsDirectory = url.path
            viewModel.saveSettings()
        }
    }
}
