import SwiftUI
import TwinCore

/// First-run setup. It checks what Twin needs and fixes what it can. Twin needs no macOS permission to
/// make, open or delete twins, so it does not ask for one here.
struct WelcomeView: View {
    let viewModel: TwinViewModel
    @State private var folderReady = false
    @State private var visibleRows = 0

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 12) {
                TwinMark(size: 92)
                Text("Welcome to Twin by Cauta")
                    .font(.system(size: 26, weight: .bold))
                Text("Use two accounts of the same app at the same time.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 4) {
                row(0, ok: folderReady, title: "Folder for your twins",
                    detail: folderReady ? "Ready, in Applications › Twin Apps." : "Twin could not create its folder in Applications.") { EmptyView() }
                row(1, ok: viewModel.keychainHealth.isHealthy, title: "Keychain", detail: keychainDetail) {
                    if !viewModel.keychainHealth.isHealthy {
                        Button("Fix") { withAnimation { viewModel.repairKeychain() } }
                            .glassButton(prominent: true)
                            .controlSize(.small)
                    }
                }
                row(2, ok: true, title: "Permissions", detail: "None needed. An app inside a twin may ask for its own, such as the microphone.") { EmptyView() }
            }
            .padding(8)
            .glassSurface(radius: 22)

            Button {
                viewModel.finishWelcome()
            } label: {
                Text("Get Started").frame(minWidth: 130)
            }
            .glassButton(prominent: true)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(32)
        .frame(width: 500)
        .background(ThemeBackdrop())
        .task {
            viewModel.checkKeychain()
            folderReady = (try? viewModel.manager.paths.ensureBaseDirectories()) != nil
                && FileManager.default.isWritableFile(atPath: viewModel.manager.paths.twinAppsDirectory.path)
            for index in 1...3 {
                try? await Task.sleep(for: .milliseconds(160))
                withAnimation(.spring(duration: 0.45, bounce: 0.25)) { visibleRows = index }
            }
        }
    }

    private var keychainDetail: String {
        let health = viewModel.keychainHealth
        guard let stray = health.strayPaths.first else {
            return health.isHealthy ? "Each twin keeps its own. Your passwords are never shared." : "Your default keychain points at a twin."
        }
        return "Your Mac still lists an old twin keychain, which can cause password prompts: \(stray)"
    }

    private func row<Action: View>(_ index: Int, ok: Bool, title: String, detail: String, @ViewBuilder action: () -> Action) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(ok ? Color.green : Color.orange)
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            action()
        }
        .padding(12)
        .opacity(visibleRows > index ? 1 : 0)
        .offset(y: visibleRows > index ? 0 : 10)
    }
}
