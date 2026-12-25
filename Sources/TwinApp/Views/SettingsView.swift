import AppKit
import ServiceManagement
import SwiftUI
import TwinCore

struct SettingsView: View {
    @Bindable var viewModel: TwinViewModel
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Look") {
                LabeledContent("Theme") {
                    HStack(spacing: 12) {
                        ForEach(TwinTheme.all) { theme in
                            themeButton(theme)
                        }
                    }
                }
                Picker("Appearance", selection: $viewModel.settings.appearance) {
                    ForEach(AppearancePreference.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section("New twins") {
                Picker("Icon style", selection: $viewModel.settings.defaultIconStyle) {
                    ForEach(IconStyleKind.allCases.filter { $0 != .customImage }) { Text($0.displayName).tag($0) }
                }
                TextField("Badge", text: $viewModel.settings.defaultBadgeText)
                    .onChange(of: viewModel.settings.defaultBadgeText) { _, value in
                        if value.count > 6 { viewModel.settings.defaultBadgeText = String(value.prefix(6)) }
                    }
                LabeledContent("Folder") {
                    HStack {
                        Text((folder.path as NSString).abbreviatingWithTildeInPath)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("Change…") { chooseFolder() }
                        Button("Show") {
                            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(folder)
                        }
                    }
                }
            }

            Section {
                Toggle("Open Twin at login", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, isOn in
                        do {
                            if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            opensAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Toggle("Show Twin in the menu bar", isOn: $viewModel.settings.showMenuBarExtra)
                LabeledContent("Folder and keychain") {
                    Button("Run Setup Check") { viewModel.isShowingWelcome = true }
                }
                LabeledContent("Twin by Cauta") {
                    Button("About…") { viewModel.isShowingAbout = true }
                }
            } header: {
                Text("General")
            } footer: {
                Text("Keep Twin open while you sign in through a browser, so the sign-in returns to the right twin.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 680)
        .navigationTitle("Settings")
        .onChange(of: viewModel.settings) { viewModel.saveSettings() }
    }

    private var folder: URL {
        viewModel.customTwinAppsDirectory() ?? viewModel.manager.paths.twinAppsDirectory
    }

    private func themeButton(_ theme: TwinTheme) -> some View {
        let isSelected = viewModel.theme.id == theme.id
        return Button {
            withAnimation(.spring(duration: 0.35, bounce: 0.4)) { viewModel.settings.theme = theme.id }
        } label: {
            VStack(spacing: 4) {
                Circle()
                    .fill(LinearGradient(colors: [theme.glowA, theme.glowB], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 26, height: 26)
                    .overlay(Circle().strokeBorder(.white.opacity(0.5)))
                    .padding(3)
                    .overlay(Circle().strokeBorder(theme.accent, lineWidth: isSelected ? 2 : 0))
                Text(theme.name)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
        }
        .buttonStyle(LiftButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Folder for Twins"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            viewModel.settings.customTwinsDirectory = url.path
        }
    }
}
