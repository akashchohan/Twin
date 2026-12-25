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
                        PillBadge(text: twin.mode.plainName, color: TwinTheme.modeColor(twin.mode))
                        PillBadge(text: twin.engine.label, color: .secondary)
                    }
                }
                Spacer()
                SheetCloseButton { dismiss() }
            }
            .padding(22)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    infoGroup("Where it lives") {
                        infoRow("App", twin.twinAppPath)
                        infoRow("Data", twin.dataDirectoryPath)
                        infoRow("Bundle ID", twin.twinBundleIdentifier)
                        if let webURL = twin.webURL { infoRow("Website", webURL) }
                    }
                    infoGroup("Copied from") {
                        infoRow("App", twin.originalAppPath)
                        infoRow("Version", twin.originalVersion)
                    }
                    if twin.mode != .webTwin {
                        infoGroup("Separation") {
                            ruleRow("Separate settings and sign-ins", enabled: twin.isolationOptions.isolateHomeDirectory)
                            ruleRow("Private keychain", enabled: twin.isolationOptions.isolateHomeDirectory)
                            ruleRow("Shares Desktop, Documents and Downloads", enabled: twin.isolationOptions.symlinkUserFolders)
                            if twin.mode == .nativeClone {
                                ruleRow("Browser sign-ins return here", enabled: !twin.isolationOptions.stripURLSchemes)
                                ruleRow("Automatic updates off", enabled: twin.isolationOptions.disableAutoUpdater)
                            }
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 18)
            }
            .scrollContentBackground(.hidden)

            HStack(spacing: 10) {
                Button("Show in Finder") { viewModel.revealAppInFinder(twin) }
                Button("Open Data Folder") { viewModel.openDataFolder(twin) }
                Spacer()
                Button("Delete…", role: .destructive) {
                    dismiss()
                    viewModel.requestUninstall(twin)
                }
            }
            .glassButton()
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
        }
        .frame(width: 540, height: 500)
        .background(ThemeBackdrop(phase: 3))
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
            .glassSurface(radius: 16)
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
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
