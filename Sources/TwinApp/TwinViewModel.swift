import AppKit
import Foundation
import Observation
import TwinCore
import UniformTypeIdentifiers

enum SidebarDestination: Hashable {
    case allTwins
    case browseApps
    case tag(String)
    case storage
    case settings

    /// The name this screen is remembered by between launches.
    var savedName: String {
        switch self {
        case .allTwins: return "twins"
        case .browseApps: return "apps"
        case .storage: return "storage"
        case .settings: return "settings"
        case .tag(let tag): return "tag:" + tag
        }
    }

    /// Falls back to the home screen for an unknown name or a tag that no twin has any more.
    init(savedName: String, tags: [String]) {
        switch savedName {
        case "apps": self = .browseApps
        case "storage": self = .storage
        case "settings": self = .settings
        case let name where name.hasPrefix("tag:") && tags.contains(String(name.dropFirst(4))): self = .tag(String(name.dropFirst(4)))
        default: self = .allTwins
        }
    }
}

/// Lets an icon cross back from a background task. Each one is made there and then only read.
private struct LoadedIcon: @unchecked Sendable {
    let image: NSImage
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
    let links: LinkRouter

    var twins: [TwinRecord] = []
    var installedApps: [InstalledAppInfo] = []
    /// The eight apps used most in the last 30 days, best first.
    var frequentApps: [InstalledAppInfo] = []
    var runningTwinIDs: Set<UUID> = []
    /// Live memory per running twin, helper processes included.
    var memoryByTwin: [UUID: Int64] = [:]
    var launchingTwinIDs: Set<UUID> = []
    var keychainHealth: KeychainHealth
    var settings: TwinSettings

    var selection: SidebarDestination? = .allTwins { didSet { saveSession() } }
    /// Twins that were open last time and are closed now. Offered on the home screen until answered.
    var twinsToReopen: [TwinRecord] = []
    var searchText: String = ""
    var appsFilter: AppsFilter = .all
    var isScanningApps: Bool = false

    // Modal state
    var createSheetApp: InstalledAppInfo?
    var isShowingCreateSheet: Bool = false
    var isCustomWebModeForCreate: Bool = false
    var editingTwin: TwinRecord?
    var uninstallPlan: UninstallPlan?
    var inspectingTwin: TwinRecord?
    var resettingTwin: TwinRecord?
    var orphanItems: [CleanupItem] = []
    var isShowingWelcome: Bool = false
    var isShowingAbout: Bool = false

    // Feedback
    var statusToast: String?
    var errorMessage: String?

    // Icons are kept small and dropped under memory pressure. They are not observed state, because
    // filling the cache while a view draws would otherwise make every view draw again.
    @ObservationIgnored private let twinIcons = NSCache<NSUUID, NSImage>()
    @ObservationIgnored private let appIcons = NSCache<NSString, NSImage>()
    @ObservationIgnored private var frontTime: FrontTimeLog
    /// During a restart twins close before Twin does, so what was open is kept as it was when that began.
    @ObservationIgnored private var keepSessionUntil = Date.distantPast
    @ObservationIgnored private var lastActive: [UUID: Date] = [:]
    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []

    init() {
        // TWIN_DEV_HOME runs the app against a throwaway home folder, for development and screenshots.
        let devHome = ProcessInfo.processInfo.environment["TWIN_DEV_HOME"]
        let paths = devHome.map { TwinPaths(userHomeURL: URL(fileURLWithPath: $0, isDirectory: true)) } ?? .standard
        let mgr = TwinManager(paths: paths)
        self.manager = mgr
        self.scanner = AppScanner()
        self.links = LinkRouter(paths: paths)
        self.frontTime = FrontTimeLog.load(from: paths.frontTimeFileURL)
        let loaded = mgr.store.loadSettings()
        self.settings = loaded
        self.twins = mgr.store.loadTwins()
        self.keychainHealth = KeychainHealth.check(paths: paths)
        self.isShowingWelcome = !loaded.hasFinishedWelcome
        appIcons.countLimit = 300
        restoreSession()
        startWorkspaceMonitoring()
        Task {
            await links.releaseAll(twins: twins)
            let upgraded = await Task.detached(priority: .utility) { [mgr] in
                mgr.upgradeExistingTwinLaunchersIfNeeded()
            }.value
            if upgraded > 0 {
                showToast("Updated \(upgraded) twin\(upgraded == 1 ? "" : "s") to this version")
            }
            await scanApps()
        }
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                self?.quitIdleTwins()
                self?.recordFrontApp()
            }
        }
    }

    private func restoreSession() {
        let last = SessionState.load(from: manager.paths.sessionFileURL)
        refreshRunningState()
        twinsToReopen = twins.filter { last.openTwins.contains($0.id) && !runningTwinIDs.contains($0.id) }
        selection = SidebarDestination(savedName: last.screen, tags: availableTags)
        if let section = ProcessInfo.processInfo.environment["TWIN_DEV_SECTION"] { openDevSection(section) }
    }

    private func saveSession() {
        guard Date() > keepSessionUntil else { return }
        SessionState(screen: (selection ?? .allTwins).savedName, openTwins: runningTwinIDs).save(to: manager.paths.sessionFileURL)
    }

    func reopenTwins() {
        let closed = twinsToReopen
        twinsToReopen = []
        closed.forEach(launch)
    }

    /// Opens a given screen at launch, so screenshots can be taken without clicking around.
    private func openDevSection(_ name: String) {
        switch name {
        case "apps": selection = .browseApps
        case "storage": selection = .storage
        case "settings": selection = .settings
        case "create":
            createSheetApp = scanner.inspectApp(at: URL(fileURLWithPath: "/Applications/GitHub Desktop.app"))
            isShowingCreateSheet = createSheetApp != nil
        case "web": openCreateCustomWebTwin()
        case "edit": editingTwin = twins.first
        case "details": inspectingTwin = twins.first
        case "about": isShowingAbout = true
        case "reopen": reopenTwins()
        case "welcome": isShowingWelcome = true
        case "delete": if let twin = twins.first { requestUninstall(twin) }
        default: break
        }
    }

    var theme: TwinTheme { TwinTheme.named(settings.theme) }

    var totalMemoryBytes: Int64 { memoryByTwin.values.reduce(0, +) }

    var runningTwins: [TwinRecord] {
        twins.filter { runningTwinIDs.contains($0.id) }
            .sorted { (memoryByTwin[$0.id] ?? 0) > (memoryByTwin[$1.id] ?? 0) }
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
        // Running twins come first; otherwise the newest-first order is kept.
        let ordered = twins.filter { runningTwinIDs.contains($0.id) } + twins.filter { !runningTwinIDs.contains($0.id) }
        return ordered.filter { twin in
            if case .tag(let tag) = selection, twin.label != tag { return false }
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

    private var popularApps: [InstalledAppInfo] {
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
        let key = twin.id as NSUUID
        if let cached = twinIcons.object(forKey: key) { return cached }
        let image: NSImage
        if let saved = IconRenderer.shared.thumbnail(ofImageAt: manager.store.iconCacheURL(for: twin.id), pixels: 192) {
            image = saved
        } else if FileManager.default.fileExists(atPath: twin.twinAppPath) {
            image = IconRenderer.shared.thumbnail(forAppPath: twin.twinAppPath, pixels: 192)
        } else {
            let fallback = IconRenderer.shared.defaultWebAppIcon(name: twin.displayName, color: twin.tagColor)
            image = IconRenderer.shared.render(baseIcon: fallback, config: twin.iconConfig, size: 192)
        }
        twinIcons.setObject(image, forKey: key)
        return image
    }

    func icon(for app: InstalledAppInfo) -> NSImage {
        let key = app.appPath as NSString
        if let cached = appIcons.object(forKey: key) { return cached }
        let image = IconRenderer.shared.thumbnail(forAppPath: app.appPath, pixels: 96)
        appIcons.setObject(image, forKey: key)
        return image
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
        loadAppIcons()
        await refreshFrequentApps()
    }

    /// Reads every icon in the background, so that scrolling the list never waits for the disk.
    private func loadAppIcons() {
        let paths = installedApps.map(\.appPath).filter { appIcons.object(forKey: $0 as NSString) == nil }
        Task { [weak self] in
            for path in paths {
                let icon = await Task.detached(priority: .userInitiated) {
                    LoadedIcon(image: IconRenderer.shared.thumbnail(forAppPath: path, pixels: 96))
                }.value
                self?.appIcons.setObject(icon.image, forKey: path as NSString)
            }
        }
    }

    /// Runs once a minute. Time away from the Mac is not counted.
    private func recordFrontApp() {
        guard let anyInput = CGEventType(rawValue: ~0),
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput) < 5 * 60,
              let path = NSWorkspace.shared.frontmostApplication?.bundleURL?.path,
              installedApps.contains(where: { $0.appPath == path }) else { return }
        frontTime.addMinute(for: path)
        frontTime.save(to: manager.paths.frontTimeFileURL)
    }

    func refreshFrequentApps() async {
        // TWIN_DEV_APPS lists app names to show instead, so screenshots do not reveal what is really used.
        if let names = ProcessInfo.processInfo.environment["TWIN_DEV_APPS"] {
            frequentApps = names.split(separator: ",").compactMap { name in installedApps.first { $0.name == name } }
            return
        }
        let apps = installedApps
        guard !apps.isEmpty else { return }
        let openSince = NSWorkspace.shared.runningApplications.reduce(into: [String: Date]()) { result, app in
            if app.activationPolicy == .regular, let path = app.bundleURL?.path { result[path] = app.launchDate }
        }
        let shares = frontTime.shares()
        let paths = await Task.detached(priority: .utility) {
            let usage = apps.reduce(into: [String: AppUsage]()) { result, app in
                guard var entry = AppUsage.read(at: app.appURL, openSince: openSince[app.appPath]) else { return }
                entry.frontShare = shares[app.appPath] ?? 0
                result[app.appPath] = entry
            }
            return AppUsage.mostUsed(usage, limit: 8)
        }.value
        let found = paths.compactMap { path in apps.first { $0.appPath == path } }
        // A new Mac, or one with Spotlight off, has no history: suggest well-known apps instead.
        frequentApps = found.isEmpty ? popularApps : found
    }

    func reloadTwins() {
        twins = manager.store.loadTwins()
        refreshRunningState()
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
        guard ids != runningTwinIDs else { return }
        for id in ids.subtracting(runningTwinIDs) { lastActive[id] = Date() }
        runningTwinIDs = ids
        twinsToReopen.removeAll { ids.contains($0.id) }
        saveSession()
        memoryByTwin = memoryByTwin.filter { ids.contains($0.key) }
    }

    /// Samples memory off the main thread. Views call this only while they are on screen.
    func refreshMemory() async {
        var rootByTwin: [UUID: pid_t] = [:]
        for twin in twins where runningTwinIDs.contains(twin.id) {
            rootByTwin[twin.id] = manager.runningApplication(for: twin)?.processIdentifier
        }
        let roots = rootByTwin
        let totals = await Task.detached(priority: .utility) {
            ProcessMemory.footprints(of: Set(roots.values))
        }.value
        let updated = roots.compactMapValues { totals[$0] }
        if updated != memoryByTwin { memoryByTwin = updated }
    }

    func pollMemory() async {
        while !Task.isCancelled {
            if NSApp.windows.contains(where: { $0.isVisible && $0.occlusionState.contains(.visible) }) {
                await refreshMemory()
            }
            try? await Task.sleep(for: .seconds(4))
        }
    }

    /// Quits twins left in the background for longer than the chosen time. Off unless the user turns it on.
    private func quitIdleTwins() {
        guard settings.sleepAfterMinutes > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(settings.sleepAfterMinutes) * 60)
        for twin in runningTwins {
            guard let app = manager.runningApplication(for: twin) else { continue }
            if app.isActive {
                lastActive[twin.id] = Date()
            } else if let seen = lastActive[twin.id], seen < cutoff {
                manager.quitTwin(twin)
            }
        }
    }

    func quitAll() {
        let running = runningTwins
        running.forEach { manager.quitTwin($0) }
        showToast("Asked \(running.count) twin\(running.count == 1 ? "" : "s") to quit")
    }

    func checkKeychain() {
        keychainHealth = KeychainHealth.check(paths: manager.paths)
    }

    func repairKeychain() {
        let fixed = keychainHealth.repair(paths: manager.paths)
        checkKeychain()
        if fixed {
            showToast("Keychain list repaired")
        } else {
            errorMessage = "The keychain list could not be changed. Open Keychain Access and remove the entry shown there."
        }
    }

    func finishWelcome() {
        settings.hasFinishedWelcome = true
        saveSettings()
        isShowingWelcome = false
    }

    func openAppManagementSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles") {
            NSWorkspace.shared.open(url)
        }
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
            guard AppScanner.canTwin(bundleIdentifier: info.bundleIdentifier) else {
                errorMessage = "\(info.name) is made by Apple and only runs as the original, so it cannot have a twin."
                return
            }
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
        twinIcons.removeObject(forKey: updated.id as NSUUID)
        reloadTwins()
        showToast("Updated “\(updated.displayName)”")
    }

    func launch(_ twin: TwinRecord) {
        guard launchingTwinIDs.insert(twin.id).inserted else { return }
        Task {
            do {
                let wasRunning = runningTwinIDs.contains(twin.id)
                try await manager.launchTwin(twin)
                if !wasRunning {
                    // An app that rejects being copied opens and closes straight away. Say so.
                    try? await Task.sleep(for: .seconds(2.5))
                    if manager.runningApplication(for: twin) == nil {
                        throw TwinManagerError.didNotOpen(twin.displayName)
                    }
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            launchingTwinIDs.remove(twin.id)
            refreshRunningState()
        }
    }

    func quit(_ twin: TwinRecord, force: Bool = false) {
        manager.quitTwin(twin, force: force)
        guard !force else { return }
        Task {
            try? await Task.sleep(for: .seconds(5))
            if manager.runningApplication(for: twin) != nil {
                showToast("“\(twin.displayName)” is still open. It may be waiting for an answer.")
            }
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
        let mgr = manager
        Task {
            // Measuring a large data folder can take a moment, so keep it off the main thread.
            uninstallPlan = await Task.detached(priority: .userInitiated) { mgr.buildUninstallPlan(for: twin) }.value
        }
    }

    func confirmUninstall(plan: UninstallPlan) async {
        do {
            await links.releaseAll(twins: twins)
            try await manager.uninstallTwin(plan.twin)
            twinIcons.removeObject(forKey: plan.twin.id as NSUUID)
            twinsToReopen.removeAll { $0.id == plan.twin.id }
            if inspectingTwin?.id == plan.twin.id { inspectingTwin = nil }
            reloadTwins()
            uninstallPlan = nil
            showToast("Deleted “\(plan.twin.displayName)” and all its files")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func scanOrphans() {
        let store = manager.store
        let known = twins
        Task {
            orphanItems = await Task.detached(priority: .utility) { store.findOrphans(knownTwins: known) }.value
        }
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
        let activeObs = center.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            Task { @MainActor in
                guard let self, let pid else { return }
                for twin in self.runningTwins where self.manager.runningApplication(for: twin)?.processIdentifier == pid {
                    self.lastActive[twin.id] = Date()
                }
            }
        }
        let linkObs = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleIdentifier = app?.bundleIdentifier
            Task { @MainActor in
                guard let self else { return }
                await self.links.appActivated(bundleIdentifier: bundleIdentifier, twins: self.twins)
            }
        }
        let powerObs = center.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.saveSession()
                self?.keepSessionUntil = Date().addingTimeInterval(2 * 60)
            }
        }
        workspaceObservers = [launchObs, termObs, activeObs, linkObs, powerObs]
    }
}
