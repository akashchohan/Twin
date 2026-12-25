import AppKit
import SwiftUI
import TwinCore

@main
struct TwinApp: App {
    @State private var viewModel = TwinViewModel()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("Twin", id: "main") {
            MainView(viewModel: viewModel)
                .frame(minWidth: 900, minHeight: 620)
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Twin From Mac App…") {
                    viewModel.selection = .browseApps
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Pick Any .app…") {
                    viewModel.pickAppFromFinder()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("New Web Twin…") {
                    viewModel.openCreateCustomWebTwin()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }
            CommandGroup(after: .sidebar) {
                Button("Refresh Installed Apps") {
                    Task { await viewModel.scanApps() }
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }

        MenuBarExtra(isInserted: $viewModel.settings.showMenuBarExtra) {
            MenuBarView(viewModel: viewModel)
        } label: {
            Label("Twin", systemImage: "square.on.square.fill")
        }
        .menuBarExtraStyle(.window)
    }
}
