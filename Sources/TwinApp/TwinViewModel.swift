import AppKit
import Foundation
import Observation
import TwinCore
import UniformTypeIdentifiers

enum SidebarDestination: Hashable {
    case allTwins
    case running
    case browseApps
    case tag(String)
    case storage
    case settings
}

enum AppsFilter: String, CaseIterable, Identifiable {
    case all = "All Apps"
    case multiAccount = "Multi-Account"
    case electron = "Electron"
    case browsers = "Browsers"
    case appStore = "App Store"

    var id: String { rawValue }
}

@MainActor
@Observable
final class TwinViewModel {
    let manager: TwinManager
    let scanner: AppScanner

    var twins: [TwinRecord] = []
    var installedApps: [InstalledAppInfo] = []
    var runningTwinIDs: Set<UUID> = []
    var twinIcons: [UUID: NSImage] = [:]
    var appIcons: [String: NSImage] = [:]
    var settings: TwinSettings

    var selection: SidebarDestination? = .allTwins
    var searchText: String = ""
    var appsFilter: AppsFilter = .all
    var useGridView: Bool = true
    var isScanningApps: Bool = false

    // Modal state
    var createSheetApp: InstalledAppInfo?
    var isShowingCreateSheet: Bool = false
    var isCustomWebModeForCreate: Bool = false
    var editingTwin: TwinRecord?
    var uninstallPlan: UninstallPlan?
    var inspectingTwin: TwinRecord?
    var orphanItems: [CleanupItem] = []

    // Feedback
    var statusToast: String?
    var errorMessage: String?

    private var workspaceObservers: [NSObjectProtocol] = []

    init() {
        let mgr = TwinManager()
        self.manager = mgr
        self.scanner = AppScanner()
        self.settings = mgr.store.loadSettings()
        self.twins = mgr.store.loadTwins()
        refreshRunningState()
        loadCachedIcons()
        startWorkspaceMonitoring()
        Task {
            let upgraded = await Task.detached(priority: .utility) { [mgr] in
                mgr.upgradeExistingTwinLaunchersIfNeeded()
            }.value
            if upgraded > 0 {
                showToast("Updated \(upgraded) twin\(upgraded == 1 ? "" : "s") with isolated Keychain support")
            }
            await scanApps()
        }
    }

    var availableTags: [String] {
        var seen = Set<String>()
        var list: [String] = []
        for twin in twins {
            let trimmed = twin.label.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && seen.insert(trimmed).inserted {
                list.append(trimmed)
            }
        }
        return list.sorted()
    }

    var totalDiskBytes: Int64 {
        twins.reduce(0) { $0 + ($1.cachedDiskSizeBytes ?? 0) }
    }

    var filteredTwins: [TwinRecord] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return twins.filter { twin in
            switch selection {
            case .running:
                if !runningTwinIDs.contains(twin.id) { return false }
            case .tag(let tag):
                if twin.label != tag { return false }
            default:
                break
            }
            if query.isEmpty { return true }
            return twin.displayName.lowercased().contains(query)
                || twin.originalAppName.lowercased().contains(query)
                || twin.label.lowercased().contains(query)
                || twin.mode.displayName.lowercased().contains(query)
        }
    }

    var filteredApps: [InstalledAppInfo] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return installedApps.filter { app in
            switch appsFilter {
            case .all:
                break
            case .multiAccount:
                if app.suggestedWebURL == nil && app.engine != .electron && app.engine != .chromium { return false }
            case .electron:
                if app.engine != .electron { return false }
            case .browsers:
                if app.engine != .chromium && app.engine != .firefox && !app.bundleIdentifier.lowercased().contains("safari") { return false }
            case .appStore:
                if !app.isMacAppStore { return false }
            }
            if query.isEmpty { return true }
            return app.name.lowercased().contains(query)
                || app.bundleIdentifier.lowercased().contains(query)
                || app.engine.label.lowercased().contains(query)
        }
    }

    var popularApps: [InstalledAppInfo] {
        let priority = ["Claude", "WhatsApp", "ChatGPT", "Telegram", "Discord", "Slack", "Google Chrome", "Spotify", "Notion", "Microsoft Teams"]
        var found: [InstalledAppInfo] = []
        for target in priority {
            if let match = installedApps.first(where: { $0.name.lowercased() == target.lowercased() }) {
                found.append(match)
            }
        }
        if found.isEmpty {
            return Array(installedApps.prefix(6))
        }
        return Array(found.prefix(6))
    }

    func twinCount(for app: InstalledAppInfo) -> Int {
        twins.filter { $0.originalBundleIdentifier == app.bundleIdentifier }.count
    }

    func icon(for twin: TwinRecord) -> NSImage {
        if let cached = twinIcons[twin.id] { return cached }
        let cacheURL = manager.store.iconCacheURL(for: twin.id)
        if let disk = NSImage(contentsOf: cacheURL) {
            twinIcons[twin.id] = disk
            return disk
        }
        if FileManager.default.fileExists(atPath: twin.twinAppPath) {
            let ws = NSWorkspace.shared.icon(forFile: twin.twinAppPath)
            twinIcons[twin.id] = ws
            return ws
        }
        let fallback = IconRenderer.shared.defaultWebAppIcon(name: twin.displayName, color: twin.tagColor)
        return IconRenderer.shared.render(baseIcon: fallback, config: twin.iconConfig, size: 256)
    }

    func icon(for app: InstalledAppInfo) -> NSImage {
        if let cached = appIcons[app.appPath] { return cached }
        let icon = IconRenderer.shared.sourceIcon(forAppPath: app.appPath)
        icon.size = NSSize(width: 128, height: 128)
        appIcons[app.appPath] = icon
        return icon
    }

    func scanApps() async {
        isScanningApps = true
        let scannerRef = scanner
        let customDir = customTwinAppsDirectory()
        let scanned = await Task.detached(priority: .userInitiated) {
            scannerRef.scanInstalledApps(excludingTwinAppsDir: customDir)
        }.value
        installedApps = scanned
        isScanningApps = false
    }

    func reloadTwins() {
        twins = manager.store.loadTwins()
        refreshRunningState()
        loadCachedIcons()
    }

    func refreshDiskSizes() async {
        let current = twins
        let sizes: [(UUID, Int64)] = await Task.detached(priority: .utility) {
            current.map { twin in
                let size = TwinStore.allocatedSize(of: twin.twinAppURL) + TwinStore.allocatedSize(of: twin.dataDirectoryURL)
                return (twin.id, size)
            }
        }.value
        var updated = twins
        for (id, bytes) in sizes {
            if let idx = updated.firstIndex(where: { $0.id == id }) {
                updated[idx].cachedDiskSizeBytes = bytes
            }
        }
        twins = updated
        try? manager.store.saveTwins(updated)
    }

    func refreshRunningState() {
        var ids = Set<UUID>()
        for twin in twins {
            if manager.runningApplication(for: twin) != nil {
                ids.insert(twin.id)
            }
        }
        runningTwinIDs = ids
    }

    func openCreateTwin(for app: InstalledAppInfo) {
        createSheetApp = app
        isCustomWebModeForCreate = false
        isShowingCreateSheet = true
    }

    func openCreateCustomWebTwin() {
        createSheetApp = nil
        isCustomWebModeForCreate = true
        isShowingCreateSheet = true
    }

    func pickAppFromFinder() {
        let panel = NSOpenPanel()
        panel.title = "Choose an Application to Twin"
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let info = scanner.inspectApp(at: url) {
            openCreateTwin(for: info)
        } else {
            errorMessage = "That file does not appear to be a valid macOS application bundle."
        }
    }

    func createTwin(request: CreateTwinRequest, progress: @escaping @Sendable (Double, String) -> Void) async throws -> TwinRecord {
        let mgr = manager
        let customDir = customTwinAppsDirectory()
        let record = try await Task.detached(priority: .userInitiated) {
            try mgr.createTwin(request: request, customAppsDirectory: customDir, progress: progress)
        }.value
        reloadTwins()
        selection = .allTwins
        showToast("Created “\(record.displayName)”")
        return record
    }

    func updateAppearance(twin: TwinRecord, name: String, label: String, tagColor: CodableColor, iconConfig: TwinIconConfig) async throws {
        let mgr = manager
        let updated = try await Task.detached(priority: .userInitiated) {
            try mgr.updateAppearance(for: twin, newDisplayName: name, newLabel: label, newTagColor: tagColor, newIconConfig: iconConfig)
        }.value
        twinIcons.removeValue(forKey: updated.id)
        reloadTwins()
        showToast("Updated “\(updated.displayName)”")
    }

    func launch(_ twin: TwinRecord) {
        do {
            try manager.launchTwin(twin)
            refreshRunningState()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func quit(_ twin: TwinRecord, force: Bool = false) {
        manager.quitTwin(twin, force: force)
        Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            refreshRunningState()
        }
    }

    func revealAppInFinder(_ twin: TwinRecord) {
        guard FileManager.default.fileExists(atPath: twin.twinAppPath) else {
            errorMessage = "Twin app bundle was moved or deleted from \(twin.twinAppPath)."
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([twin.twinAppURL])
    }

    func openDataFolder(_ twin: TwinRecord) {
        guard FileManager.default.fileExists(atPath: twin.dataDirectoryPath) else {
            errorMessage = "Isolated data folder does not exist yet. Launch the twin once to create it."
            return
        }
        NSWorkspace.shared.open(twin.dataDirectoryURL)
    }

    func resetData(_ twin: TwinRecord) {
        Task {
            do {
                try await manager.resetTwinData(twin)
                await refreshDiskSizes()
                refreshRunningState()
                showToast("Reset all session data for “\(twin.displayName)”")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func requestUninstall(_ twin: TwinRecord) {
        let plan = manager.buildUninstallPlan(for: twin)
        uninstallPlan = plan
    }

    func confirmUninstall(plan: UninstallPlan, includeHostRemnants: Bool) async {
        do {
            try await manager.uninstallTwin(plan.twin, includeHostRemnants: includeHostRemnants)
            twinIcons.removeValue(forKey: plan.twin.id)
            if inspectingTwin?.id == plan.twin.id { inspectingTwin = nil }
            reloadTwins()
            uninstallPlan = nil
            showToast("Uninstalled “\(plan.twin.displayName)” and removed all its files")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func scanOrphans() {
        orphanItems = manager.store.findOrphans(knownTwins: twins)
    }

    func cleanupOrphans() {
        do {
            try manager.cleanupOrphans(orphanItems)
            let count = orphanItems.count
            orphanItems = []
            showToast("Cleaned up \(count) orphaned item\(count == 1 ? "" : "s")")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveSettings() {
        try? manager.store.saveSettings(settings)
    }

    func customTwinAppsDirectory() -> URL? {
        guard let custom = settings.customTwinsDirectory, !custom.isEmpty else { return nil }
        return URL(fileURLWithPath: custom, isDirectory: true)
    }

    private func loadCachedIcons() {
        for twin in twins {
            let url = manager.store.iconCacheURL(for: twin.id)
            if let img = NSImage(contentsOf: url) {
                twinIcons[twin.id] = img
            }
        }
    }

    private func showToast(_ message: String) {
        statusToast = message
        Task {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if statusToast == message {
                statusToast = nil
            }
        }
    }

    private func startWorkspaceMonitoring() {
        let center = NSWorkspace.shared.notificationCenter
        let launchObs = center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshRunningState() }
        }
        let termObs = center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshRunningState() }
        }
        workspaceObservers = [launchObs, termObs]
    }
}
