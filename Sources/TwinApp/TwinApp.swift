import AppKit
import SwiftUI
import TwinCore

@main
struct TwinApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var viewModel: TwinViewModel

    init() {
        // Without this, closing the window and quitting makes the next launch open with no window at all.
        UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true, "NSQuitAlwaysKeepsWindows": false])
        NSApplication.shared.setActivationPolicy(.regular)
        let model = TwinViewModel()
        _viewModel = State(initialValue: model)
        AppDelegate.viewModel = model
    }

    var body: some Scene {
        WindowGroup("Twin", id: "main") {
            MainView(viewModel: viewModel)
                .frame(minWidth: 900, minHeight: 620)
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Twin by Cauta") { viewModel.isShowingAbout = true }
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { viewModel.selection = .settings }
                    .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(replacing: .help) {
                Button("Setup Check") { viewModel.isShowingWelcome = true }
            }
            CommandMenu("Twins") {
                Button("Quit All Twins") { viewModel.quitAll() }
                    .keyboardShortcut("q", modifiers: [.command, .shift, .option])
                    .disabled(viewModel.runningTwinIDs.isEmpty)
                Button("Memory & Storage") { viewModel.selection = .storage }
                    .keyboardShortcut("m", modifiers: [.command, .option])
            }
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

/// Hands links back to the original apps before Twin quits, since nothing would do it afterwards.
final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static weak var viewModel: TwinViewModel?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let viewModel = Self.viewModel else { return .terminateNow }
        Task { @MainActor in
            await viewModel.links.releaseAll(twins: viewModel.twins)
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
