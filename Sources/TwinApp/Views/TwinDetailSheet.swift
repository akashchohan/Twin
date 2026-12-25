import SwiftUI
import TwinCore

struct TwinDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let viewModel: TwinViewModel
    let twin: TwinRecord

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: viewModel.icon(for: twin))
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(twin.displayName)
                        .font(.system(size: 18, weight: .bold))
                    HStack(spacing: 6) {
                        PillBadge(text: twin.label, color: twin.tagColor.swiftUIColor)
                        PillBadge(text: twin.mode.displayName, color: TwinTheme.modeColor(twin.mode))
                        PillBadge(text: twin.engine.label, color: .secondary)
                    }
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
            .padding(22)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    infoGroup("Isolation Verification") {
                        infoRow("Twin Bundle ID", twin.twinBundleIdentifier)
                        infoRow("Original Bundle ID", twin.originalBundleIdentifier)
                        infoRow("App Bundle Path", twin.twinAppPath)
                        infoRow("Original App Path", twin.originalAppPath)
                        infoRow("Isolated Data Folder", twin.dataDirectoryPath)
                        if let webURL = twin.webURL {
                            infoRow("Web URL", webURL)
                        }
                        infoRow("Total Disk Usage", TwinStore.formattedBytes(twin.cachedDiskSizeBytes ?? 0))
                    }

                    if twin.mode != .webTwin {
                        infoGroup("Active Isolation Rules") {
                            ruleRow("Isolated HOME & ~/Library", enabled: twin.isolationOptions.isolateHomeDirectory)
                            ruleRow("Safe Desktop/Documents/Downloads Symlinks", enabled: twin.isolationOptions.symlinkUserFolders)
                            ruleRow("URL Schemes Stripped (No Link Clash)", enabled: twin.isolationOptions.stripURLSchemes)
                            ruleRow("Auto-Updater Disabled", enabled: twin.isolationOptions.disableAutoUpdater)
                            ruleRow("Isolated Mock Keychain Flag", enabled: twin.isolationOptions.useMockKeychain)
                        }
                    }
                }
                .padding(22)
            }

            Divider()

            HStack(spacing: 10) {
                Button("Reveal App") { viewModel.revealAppInFinder(twin) }
                    .buttonStyle(.bordered)
                Button("Open Data Folder") { viewModel.openDataFolder(twin) }
                    .buttonStyle(.bordered)
                Spacer()
                Button("Edit Appearance") {
                    dismiss()
                    viewModel.editingTwin = twin
                }
                .buttonStyle(.bordered)
                Button(role: .destructive) {
                    dismiss()
                    viewModel.requestUninstall(twin)
                } label: {
                    Text("Uninstall…")
                }
                .buttonStyle(.bordered)
                .tint(.red)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
        }
        .frame(width: 580, height: 520)
    }

    private func infoGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            VStack(spacing: 6) {
                content()
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 11).fill(Color.primary.opacity(0.04)))
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 130, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func ruleRow(_ label: String, enabled: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: enabled ? "checkmark.circle.fill" : "minus.circle")
                .foregroundStyle(enabled ? .green : .secondary)
                .font(.system(size: 12))
            Text(label)
                .font(.system(size: 12))
            Spacer()
        }
    }
}
