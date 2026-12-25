import AppKit
import CryptoKit
import Foundation

public enum TwinManagerError: LocalizedError {
    case missingSourceApp
    case missingWebURL
    case invalidWebURL(String)
    case missingHelperBinary(String)
    case cloneFailed(String)
    case infoPlistInvalid
    case unsafeDeletionBlocked(String)
    case needsAppManagement
    case twinAppMissing(String)
    case didNotOpen(String)

    public var errorDescription: String? {
        switch self {
        case .missingSourceApp:
            return "Please choose an application to twin."
        case .missingWebURL:
            return "Please enter a valid web URL for this Web Twin."
        case .invalidWebURL(let raw):
            return "The URL “\(raw)” is not valid. Use a full address like https://web.whatsapp.com."
        case .missingHelperBinary(let name):
            return "Twin helper binary “\(name)” is missing from the app bundle."
        case .cloneFailed(let detail):
            return "Failed to clone app bundle: \(detail)"
        case .infoPlistInvalid:
            return "Could not read or update the cloned app's Info.plist."
        case .unsafeDeletionBlocked(let reason):
            return "Safety guard blocked deletion: \(reason)"
        case .needsAppManagement:
            return "macOS stopped Twin from preparing the copy. Turn on Twin in System Settings › Privacy & Security › App Management, then try again."
        case .twinAppMissing(let name):
            return "“\(name)” is no longer where Twin created it. Delete it here and create it again."
        case .didNotOpen(let name):
            return "“\(name)” did not open. Some apps refuse to run as a copy. Delete this twin and make it again as a separate profile or web version, under More options."
        }
    }
}

public struct TwinHelperBinaries: Sendable {
    public let launcherURL: URL
    public let webHostURL: URL

    public init(launcherURL: URL, webHostURL: URL) {
        self.launcherURL = launcherURL
        self.webHostURL = webHostURL
    }

    public static func bundled() -> TwinHelperBinaries? {
        let fm = FileManager.default
        let resURL = Bundle.main.resourceURL
        if let resURL {
            let launcher = resURL.appendingPathComponent("TwinLauncher")
            let webHost = resURL.appendingPathComponent("TwinWebHost")
            if fm.isExecutableFile(atPath: launcher.path) && fm.isExecutableFile(atPath: webHost.path) {
                return TwinHelperBinaries(launcherURL: launcher, webHostURL: webHost)
            }
        }
        return nil
    }
}

public final class TwinManager: @unchecked Sendable {
    public let paths: TwinPaths
    public let store: TwinStore
    public let helpers: TwinHelperBinaries?

    public init(
        paths: TwinPaths = .standard,
        helpers: TwinHelperBinaries? = TwinHelperBinaries.bundled()
    ) {
        self.paths = paths
        self.store = TwinStore(paths: paths)
        self.helpers = helpers
    }

    // MARK: - Create Twin

    public func createTwin(
        request: CreateTwinRequest,
        customAppsDirectory: URL? = nil,
        progress: (@Sendable (Double, String) -> Void)? = nil
    ) throws -> TwinRecord {
        try paths.ensureBaseDirectories()
        if let customAppsDirectory, !FileManager.default.fileExists(atPath: customAppsDirectory.path) {
            try FileManager.default.createDirectory(at: customAppsDirectory, withIntermediateDirectories: true)
        }

        let twinId = UUID()
        let cleanedDisplayName = request.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? ((request.sourceApp?.name ?? request.customWebName ?? "App") + " Twin")
            : request.displayName.trimmingCharacters(in: .whitespacesAndNewlines)

        let dataDir = paths.instanceDirectory(for: twinId)
        try prepareIsolatedDataDirectories(at: dataDir, symlinkUserFolders: request.isolationOptions.symlinkUserFolders)

        let record: TwinRecord
        switch request.mode {
        case .nativeClone:
            guard let source = request.sourceApp else { throw TwinManagerError.missingSourceApp }
            record = try buildNativeClone(
                twinId: twinId,
                source: source,
                displayName: cleanedDisplayName,
                dataDir: dataDir,
                customAppsDirectory: customAppsDirectory,
                request: request,
                progress: progress
            )
        case .webTwin:
            record = try buildWebTwin(
                twinId: twinId,
                displayName: cleanedDisplayName,
                dataDir: dataDir,
                customAppsDirectory: customAppsDirectory,
                request: request,
                progress: progress
            )
        case .directProfile:
            guard let source = request.sourceApp else { throw TwinManagerError.missingSourceApp }
            record = try buildDirectProfileTwin(
                twinId: twinId,
                source: source,
                displayName: cleanedDisplayName,
                dataDir: dataDir,
                customAppsDirectory: customAppsDirectory,
                request: request,
                progress: progress
            )
        }

        var existing = store.loadTwins()
        existing.insert(record, at: 0)
        try store.saveTwins(existing)

        progress?(0.96, "Registering with macOS…")
        registerWithLaunchServices(appURL: record.twinAppURL)
        progress?(1.0, "Ready to launch!")
        return record
    }

    private func buildNativeClone(
        twinId: UUID,
        source: InstalledAppInfo,
        displayName: String,
        dataDir: URL,
        customAppsDirectory: URL?,
        request: CreateTwinRequest,
        progress: (@Sendable (Double, String) -> Void)?
    ) throws -> TwinRecord {
        guard let launcherURL = helpers?.launcherURL,
              FileManager.default.isExecutableFile(atPath: launcherURL.path) else {
            throw TwinManagerError.missingHelperBinary("TwinLauncher")
        }

        let fm = FileManager.default
        let twinAppURL = paths.uniqueTwinAppURL(for: displayName, customDirectory: customAppsDirectory)
        let twinBundleId = paths.makeTwinBundleIdentifier(originalBundleId: source.bundleIdentifier, twinId: twinId)

        progress?(0.08, "Inspecting source entitlements…")
        let originalEntitlements = CodeSigner.extractEntitlements(from: source.appURL)

        progress?(0.18, "Cloning app bundle with APFS copy-on-write…")
        try cloneAppBundle(from: source.appURL, to: twinAppURL)

        do {
            let contentsURL = twinAppURL.appendingPathComponent("Contents", isDirectory: true)
            let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)
            let macOSURL = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
            let infoPlistURL = contentsURL.appendingPathComponent("Info.plist")

            // Strip quarantine & stale extended attributes before modifying / signing
            CodeSigner.clearExtendedAttributes(at: twinAppURL)

            progress?(0.40, "Generating custom Twin icon…")
            let baseIcon = IconRenderer.shared.sourceIcon(forAppPath: source.appPath)
            let renderedIcon = IconRenderer.shared.render(baseIcon: baseIcon, config: request.iconConfig)
            let icnsURL = resourcesURL.appendingPathComponent("TwinIcon.icns")
            try IconRenderer.shared.writeICNS(image: renderedIcon, to: icnsURL)
            try? IconRenderer.shared.savePNGPreview(image: renderedIcon, to: store.iconCacheURL(for: twinId), size: 512)

            progress?(0.55, "Patching bundle identity & isolation launcher…")
            guard let plistData = try? Data(contentsOf: infoPlistURL),
                  var plist = (try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)) as? [String: Any]
            else {
                throw TwinManagerError.infoPlistInvalid
            }

            // If original Electron/app specifies a custom .icns file (like electron.icns), replace it as well so runtime dock icons match.
            if let origIconFile = plist["CFBundleIconFile"] as? String, !origIconFile.isEmpty {
                let candidateName = origIconFile.hasSuffix(".icns") ? origIconFile : "\(origIconFile).icns"
                let origIconURL = resourcesURL.appendingPathComponent(candidateName)
                if fm.fileExists(atPath: origIconURL.path) {
                    try? fm.removeItem(at: origIconURL)
                    try? fm.copyItem(at: icnsURL, to: origIconURL)
                }
            }

            // Preserve original executable file in place so Electron finds "<Name> Helper.app" reliably.
            let originalExecName = (plist["CFBundleExecutable"] as? String) ?? source.executableName
            let targetExecPath = macOSURL.appendingPathComponent(originalExecName).path
            let launcherDestURL = macOSURL.appendingPathComponent("TwinLauncher")
            if fm.fileExists(atPath: launcherDestURL.path) {
                try fm.removeItem(at: launcherDestURL)
            }
            try fm.copyItem(at: launcherURL, to: launcherDestURL)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcherDestURL.path)

            // Patch Info.plist for full isolation and custom icon override
            plist["CFBundleIdentifier"] = twinBundleId
            plist["CFBundleDisplayName"] = displayName
            plist["CFBundleExecutable"] = "TwinLauncher"
            plist["CFBundleIconFile"] = "TwinIcon"
            plist["LSHasLocalizedDisplayName"] = false
            // Keep CFBundleName for Electron so helper discovery matches "<CFBundleName> Helper.app".
            if source.engine != .electron {
                plist["CFBundleName"] = displayName
            }
            // Remove Asset Catalog icon keys so macOS renders TwinIcon.icns instead of original Assets.car icon!
            plist.removeValue(forKey: "CFBundleIconName")
            plist.removeValue(forKey: "CFBundleIcons")
            plist.removeValue(forKey: "CFBundleIcons~ipad")

            if request.isolationOptions.stripURLSchemes {
                plist.removeValue(forKey: "CFBundleURLTypes")
            } else {
                plist["CFBundleURLTypes"] = LinkRouter.twinURLTypes(from: plist)
            }

            if request.isolationOptions.disableAutoUpdater {
                plist.removeValue(forKey: "SUFeedURL")
                plist.removeValue(forKey: "SUPublicEDKey")
                plist["SUEnableAutomaticChecks"] = false
            }

            let newPlistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try newPlistData.write(to: infoPlistURL, options: [.atomic])

            // Remove localized InfoPlist.strings display name overrides if present so the twin name always wins.
            stripLocalizedDisplayNames(in: resourcesURL)

            // Write TwinLauncher config
            let config = makeLauncherConfig(
                twinId: twinId,
                displayName: displayName,
                mode: .nativeClone,
                engine: source.engine,
                targetExecutablePath: targetExecPath,
                targetAppPath: twinAppURL.path,
                dataDir: dataDir,
                webURL: nil,
                options: request.isolationOptions,
                originalBundleId: source.bundleIdentifier,
                twinBundleId: twinBundleId
            )
            try writeLauncherConfig(config, to: resourcesURL.appendingPathComponent("twin-config.json"))
            writeHelperStamp(for: launcherURL, resources: resourcesURL)

            // Remove any Finder custom Icon\r detritus before signing so codesign --verify --strict passes cleanly.
            removeFinderIconDetritus(at: twinAppURL)
            progress?(0.72, "Re-signing twin bundle locally…")
            let isElectronOrChromium = (source.engine == .electron || source.engine == .chromium)
            try CodeSigner.resignBundleAdHoc(
                at: twinAppURL,
                originalEntitlements: originalEntitlements,
                isElectronOrChromium: isElectronOrChromium
            )
            touchDirectoryTimestamp(twinAppURL)

            progress?(0.90, "Measuring storage footprint…")
            let size = TwinStore.allocatedSize(of: twinAppURL) + TwinStore.allocatedSize(of: dataDir)

            return TwinRecord(
                id: twinId,
                displayName: displayName,
                label: request.label,
                tagColor: request.tagColor,
                mode: .nativeClone,
                engine: source.engine,
                originalAppName: source.name,
                originalAppPath: source.appPath,
                originalBundleIdentifier: source.bundleIdentifier,
                originalVersion: source.version,
                twinBundleIdentifier: twinBundleId,
                twinAppPath: twinAppURL.path,
                dataDirectoryPath: dataDir.path,
                webURL: nil,
                iconConfig: request.iconConfig,
                isolationOptions: request.isolationOptions,
                cachedDiskSizeBytes: size
            )
        } catch {
            try? safeDeleteDataDirectory(dataDir)
            try? fm.removeItem(at: twinAppURL)
            throw Self.isPermissionError(error) ? TwinManagerError.needsAppManagement : error
        }
    }

    /// macOS guards app bundles signed by other developers behind the App Management permission.
    static func isPermissionError(_ error: Error) -> Bool {
        if case CodeSignerError.signingFailed(let detail) = error {
            return detail.localizedCaseInsensitiveContains("operation not permitted")
        }
        var current: NSError? = error as NSError
        while let candidate = current {
            if candidate.domain == NSPOSIXErrorDomain && candidate.code == Int(EPERM) { return true }
            current = candidate.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    private func buildWebTwin(
        twinId: UUID,
        displayName: String,
        dataDir: URL,
        customAppsDirectory: URL?,
        request: CreateTwinRequest,
        progress: (@Sendable (Double, String) -> Void)?
    ) throws -> TwinRecord {
        guard let webHostURL = helpers?.webHostURL,
              FileManager.default.isExecutableFile(atPath: webHostURL.path) else {
            throw TwinManagerError.missingHelperBinary("TwinWebHost")
        }

        let rawURLString = (request.webURL ?? request.sourceApp?.suggestedWebURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawURLString.isEmpty else { throw TwinManagerError.missingWebURL }
        let normalizedURLString = normalizeWebURL(rawURLString)
        guard let parsed = URL(string: normalizedURLString), let scheme = parsed.scheme?.lowercased(),
              scheme == "https" || scheme == "http", parsed.host != nil else {
            throw TwinManagerError.invalidWebURL(rawURLString)
        }

        let fm = FileManager.default
        let twinAppURL = paths.uniqueTwinAppURL(for: displayName, customDirectory: customAppsDirectory)
        let origBundleId = request.sourceApp?.bundleIdentifier ?? "web.\(parsed.host ?? "app")"
        let twinBundleId = paths.makeTwinBundleIdentifier(originalBundleId: origBundleId, twinId: twinId)

        do {
            progress?(0.20, "Building Web Twin app bundle…")
            let contentsURL = twinAppURL.appendingPathComponent("Contents", isDirectory: true)
            let macOSURL = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
            let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)
            try fm.createDirectory(at: macOSURL, withIntermediateDirectories: true)
            try fm.createDirectory(at: resourcesURL, withIntermediateDirectories: true)

            let hostDest = macOSURL.appendingPathComponent("TwinWebHost")
            try fm.copyItem(at: webHostURL, to: hostDest)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hostDest.path)

            progress?(0.48, "Generating custom Twin icon…")
            let baseIcon: NSImage
            if let source = request.sourceApp {
                baseIcon = IconRenderer.shared.sourceIcon(forAppPath: source.appPath)
            } else {
                baseIcon = IconRenderer.shared.defaultWebAppIcon(name: request.customWebName ?? displayName, color: request.tagColor)
            }
            let renderedIcon = IconRenderer.shared.render(baseIcon: baseIcon, config: request.iconConfig)
            try IconRenderer.shared.writeICNS(image: renderedIcon, to: resourcesURL.appendingPathComponent("TwinIcon.icns"))
            try? IconRenderer.shared.savePNGPreview(image: renderedIcon, to: store.iconCacheURL(for: twinId), size: 512)

            let plist: [String: Any] = [
                "CFBundleDevelopmentRegion": "en",
                "CFBundleDisplayName": displayName,
                "CFBundleExecutable": "TwinWebHost",
                "CFBundleIconFile": "TwinIcon",
                "CFBundleIdentifier": twinBundleId,
                "CFBundleInfoDictionaryVersion": "6.0",
                "CFBundleName": displayName,
                "CFBundlePackageType": "APPL",
                "CFBundleShortVersionString": "1.0",
                "CFBundleVersion": "1",
                "LSMinimumSystemVersion": "14.0",
                "NSHighResolutionCapable": true,
                "NSCameraUsageDescription": "\(displayName) uses the camera for video calls and media.",
                "NSMicrophoneUsageDescription": "\(displayName) uses the microphone for calls and voice notes.",
                "NSLocalNetworkUsageDescription": "\(displayName) may connect to services on your local network.",
                "NSAppTransportSecurity": ["NSAllowsArbitraryLoads": false]
            ]
            let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try plistData.write(to: contentsURL.appendingPathComponent("Info.plist"), options: [.atomic])

            let config = makeLauncherConfig(
                twinId: twinId,
                displayName: displayName,
                mode: .webTwin,
                engine: request.sourceApp?.engine ?? .unknown,
                targetExecutablePath: hostDest.path,
                targetAppPath: twinAppURL.path,
                dataDir: dataDir,
                webURL: normalizedURLString,
                options: request.isolationOptions,
                originalBundleId: origBundleId,
                twinBundleId: twinBundleId
            )
            try writeLauncherConfig(config, to: resourcesURL.appendingPathComponent("twin-config.json"))
            writeHelperStamp(for: webHostURL, resources: resourcesURL)

            removeFinderIconDetritus(at: twinAppURL)
            progress?(0.76, "Signing Web Twin app…")
            try CodeSigner.resignSimpleApp(at: twinAppURL)
            touchDirectoryTimestamp(twinAppURL)

            let size = TwinStore.allocatedSize(of: twinAppURL) + TwinStore.allocatedSize(of: dataDir)
            return TwinRecord(
                id: twinId,
                displayName: displayName,
                label: request.label,
                tagColor: request.tagColor,
                mode: .webTwin,
                engine: request.sourceApp?.engine ?? .unknown,
                originalAppName: request.sourceApp?.name ?? (request.customWebName ?? parsed.host ?? displayName),
                originalAppPath: request.sourceApp?.appPath ?? normalizedURLString,
                originalBundleIdentifier: origBundleId,
                originalVersion: request.sourceApp?.version ?? "Web",
                twinBundleIdentifier: twinBundleId,
                twinAppPath: twinAppURL.path,
                dataDirectoryPath: dataDir.path,
                webURL: normalizedURLString,
                iconConfig: request.iconConfig,
                isolationOptions: request.isolationOptions,
                cachedDiskSizeBytes: size
            )
        } catch {
            try? safeDeleteDataDirectory(dataDir)
            try? fm.removeItem(at: twinAppURL)
            throw error
        }
    }

    private func buildDirectProfileTwin(
        twinId: UUID,
        source: InstalledAppInfo,
        displayName: String,
        dataDir: URL,
        customAppsDirectory: URL?,
        request: CreateTwinRequest,
        progress: (@Sendable (Double, String) -> Void)?
    ) throws -> TwinRecord {
        guard let launcherURL = helpers?.launcherURL,
              FileManager.default.isExecutableFile(atPath: launcherURL.path) else {
            throw TwinManagerError.missingHelperBinary("TwinLauncher")
        }

        let fm = FileManager.default
        let twinAppURL = paths.uniqueTwinAppURL(for: displayName, customDirectory: customAppsDirectory)
        let twinBundleId = paths.makeTwinBundleIdentifier(originalBundleId: source.bundleIdentifier, twinId: twinId)

        do {
            progress?(0.20, "Creating lightweight isolated launcher…")
            let contentsURL = twinAppURL.appendingPathComponent("Contents", isDirectory: true)
            let macOSURL = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
            let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)
            try fm.createDirectory(at: macOSURL, withIntermediateDirectories: true)
            try fm.createDirectory(at: resourcesURL, withIntermediateDirectories: true)

            let launcherDest = macOSURL.appendingPathComponent("TwinLauncher")
            try fm.copyItem(at: launcherURL, to: launcherDest)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcherDest.path)

            progress?(0.48, "Generating custom Twin icon…")
            let baseIcon = IconRenderer.shared.sourceIcon(forAppPath: source.appPath)
            let renderedIcon = IconRenderer.shared.render(baseIcon: baseIcon, config: request.iconConfig)
            try IconRenderer.shared.writeICNS(image: renderedIcon, to: resourcesURL.appendingPathComponent("TwinIcon.icns"))
            try? IconRenderer.shared.savePNGPreview(image: renderedIcon, to: store.iconCacheURL(for: twinId), size: 512)

            let plist: [String: Any] = [
                "CFBundleDevelopmentRegion": "en",
                "CFBundleDisplayName": displayName,
                "CFBundleExecutable": "TwinLauncher",
                "CFBundleIconFile": "TwinIcon",
                "CFBundleIdentifier": twinBundleId,
                "CFBundleInfoDictionaryVersion": "6.0",
                "CFBundleName": displayName,
                "CFBundlePackageType": "APPL",
                "CFBundleShortVersionString": source.version,
                "CFBundleVersion": "1",
                "LSMinimumSystemVersion": "14.0",
                "LSUIElement": true,
                "NSHighResolutionCapable": true
            ]
            let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try plistData.write(to: contentsURL.appendingPathComponent("Info.plist"), options: [.atomic])

            let targetExecPath = source.appURL
                .appendingPathComponent("Contents/MacOS/\(source.executableName)")
                .path
            let config = makeLauncherConfig(
                twinId: twinId,
                displayName: displayName,
                mode: .directProfile,
                engine: source.engine,
                targetExecutablePath: targetExecPath,
                targetAppPath: source.appPath,
                dataDir: dataDir,
                webURL: nil,
                options: request.isolationOptions,
                originalBundleId: source.bundleIdentifier,
                twinBundleId: twinBundleId
            )
            try writeLauncherConfig(config, to: resourcesURL.appendingPathComponent("twin-config.json"))
            writeHelperStamp(for: launcherURL, resources: resourcesURL)

            removeFinderIconDetritus(at: twinAppURL)
            progress?(0.76, "Signing launcher wrapper…")
            try CodeSigner.resignSimpleApp(at: twinAppURL)
            touchDirectoryTimestamp(twinAppURL)

            let size = TwinStore.allocatedSize(of: twinAppURL) + TwinStore.allocatedSize(of: dataDir)
            return TwinRecord(
                id: twinId,
                displayName: displayName,
                label: request.label,
                tagColor: request.tagColor,
                mode: .directProfile,
                engine: source.engine,
                originalAppName: source.name,
                originalAppPath: source.appPath,
                originalBundleIdentifier: source.bundleIdentifier,
                originalVersion: source.version,
                twinBundleIdentifier: twinBundleId,
                twinAppPath: twinAppURL.path,
                dataDirectoryPath: dataDir.path,
                webURL: nil,
                iconConfig: request.iconConfig,
                isolationOptions: request.isolationOptions,
                cachedDiskSizeBytes: size
            )
        } catch {
            try? safeDeleteDataDirectory(dataDir)
            try? fm.removeItem(at: twinAppURL)
            throw error
        }
    }

    // MARK: - Edit Appearance (Icon / Name / Tag)

    public func updateAppearance(
        for twin: TwinRecord,
        newDisplayName: String,
        newLabel: String,
        newTagColor: CodableColor,
        newIconConfig: TwinIconConfig
    ) throws -> TwinRecord {
        let fm = FileManager.default
        var updated = twin
        let trimmedName = newDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.displayName = trimmedName.isEmpty ? twin.displayName : trimmedName
        updated.label = newLabel
        updated.tagColor = newTagColor
        updated.iconConfig = newIconConfig

        let appURL = updated.twinAppURL
        let resourcesURL = appURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        let infoPlistURL = appURL.appendingPathComponent("Contents/Info.plist")

        let baseIcon: NSImage
        if twin.mode == .webTwin && !fm.fileExists(atPath: twin.originalAppPath) {
            baseIcon = IconRenderer.shared.defaultWebAppIcon(name: twin.originalAppName, color: newTagColor)
        } else if fm.fileExists(atPath: twin.originalAppPath) {
            baseIcon = IconRenderer.shared.sourceIcon(forAppPath: twin.originalAppPath)
        } else {
            baseIcon = IconRenderer.shared.defaultWebAppIcon(name: twin.originalAppName, color: newTagColor)
        }

        let rendered = IconRenderer.shared.render(baseIcon: baseIcon, config: newIconConfig)
        let icnsURL = resourcesURL.appendingPathComponent("TwinIcon.icns")
        try IconRenderer.shared.writeICNS(image: rendered, to: icnsURL)
        try? IconRenderer.shared.savePNGPreview(image: rendered, to: store.iconCacheURL(for: twin.id), size: 512)

        if let plistData = try? Data(contentsOf: infoPlistURL),
           var plist = (try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)) as? [String: Any] {
            plist["CFBundleDisplayName"] = updated.displayName
            plist["CFBundleIconFile"] = "TwinIcon"
            if twin.mode != .nativeClone || twin.engine != .electron {
                plist["CFBundleName"] = updated.displayName
            }
            plist.removeValue(forKey: "CFBundleIconName")
            plist.removeValue(forKey: "CFBundleIcons")
            plist.removeValue(forKey: "CFBundleIcons~ipad")

            let newData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try newData.write(to: infoPlistURL, options: [.atomic])
        }

        // Update embedded twin-config displayName if present
        let configURL = resourcesURL.appendingPathComponent("twin-config.json")
        if let cfgData = try? Data(contentsOf: configURL),
           var cfg = try? JSONDecoder().decode(TwinLauncherConfig.self, from: cfgData) {
            cfg.displayName = updated.displayName
            try? writeLauncherConfig(cfg, to: configURL)
        }

        removeFinderIconDetritus(at: appURL)
        CodeSigner.clearExtendedAttributes(at: appURL)
        if twin.mode == .nativeClone {
            let origEnt = CodeSigner.extractEntitlements(from: URL(fileURLWithPath: twin.originalAppPath))
            try CodeSigner.resignBundleAdHoc(
                at: appURL,
                originalEntitlements: origEnt,
                isElectronOrChromium: twin.engine == .electron || twin.engine == .chromium
            )
        } else {
            try CodeSigner.resignSimpleApp(at: appURL)
        }

        touchDirectoryTimestamp(appURL)
        registerWithLaunchServices(appURL: appURL)

        var list = store.loadTwins()
        if let idx = list.firstIndex(where: { $0.id == updated.id }) {
            list[idx] = updated
            try store.saveTwins(list)
        }
        return updated
    }

    // MARK: - Launch, Focus, Quit, Reset

    @MainActor
    public func launchTwin(_ twin: TwinRecord) async throws {
        if let running = runningApplication(for: twin) {
            running.activate(options: [])
            return
        }
        guard FileManager.default.fileExists(atPath: twin.twinAppPath) else {
            throw TwinManagerError.twinAppMissing(twin.displayName)
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.createsNewApplicationInstance = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: twin.twinAppURL, configuration: config)
        } catch {
            throw TwinManagerError.didNotOpen(twin.displayName)
        }

        var list = store.loadTwins()
        if let idx = list.firstIndex(where: { $0.id == twin.id }) {
            list[idx].lastLaunchedAt = Date()
            try? store.saveTwins(list)
        }
    }

    public func quitTwin(_ twin: TwinRecord, force: Bool = false) {
        for app in runningApplications(for: twin) {
            if force {
                app.forceTerminate()
            } else {
                app.terminate()
            }
        }
    }

    /// Asks the twin to quit, waits for it, and forces it only if it has not gone after `timeout`.
    private func quitAndWait(_ twin: TwinRecord, timeout: TimeInterval = 5) async {
        quitTwin(twin)
        let deadline = Date().addingTimeInterval(timeout)
        while !runningApplications(for: twin).isEmpty && Date() < deadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        let remaining = runningApplications(for: twin)
        guard !remaining.isEmpty else { return }
        remaining.forEach { $0.forceTerminate() }
        try? await Task.sleep(nanoseconds: 300_000_000)
    }

    public func runningApplication(for twin: TwinRecord) -> NSRunningApplication? {
        runningApplications(for: twin).first
    }

    public func runningApplications(for twin: TwinRecord) -> [NSRunningApplication] {
        if twin.mode == .directProfile {
            return directProfileApplication(for: twin).map { [$0] } ?? []
        }
        let targetStd = twin.twinAppURL.standardizedFileURL.path
        return NSWorkspace.shared.runningApplications.filter { app in
            if app.bundleIdentifier == twin.twinBundleIdentifier { return true }
            if let url = app.bundleURL, url.standardizedFileURL.path == targetStd { return true }
            return false
        }
    }

    /// An Isolated Profile twin runs the original app itself, so its bundle ID matches the user's own
    /// copy. Only the pid recorded by the launcher tells them apart, and it is checked against the
    /// launch time so that a reused pid can never point Twin at the original app.
    private func directProfileApplication(for twin: TwinRecord) -> NSRunningApplication? {
        let pidURL = twin.dataDirectoryURL.appendingPathComponent("running.pid")
        guard let text = try? String(contentsOf: pidURL, encoding: .utf8),
              let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated,
              app.bundleIdentifier == twin.originalBundleIdentifier,
              let launched = app.launchDate,
              let recorded = (try? FileManager.default.attributesOfItem(atPath: pidURL.path))?[.modificationDate] as? Date,
              abs(recorded.timeIntervalSince(launched)) < 60
        else { return nil }
        return app
    }

    public func resetTwinData(_ twin: TwinRecord) async throws {
        await quitAndWait(twin)
        try safeDeleteDataDirectory(twin.dataDirectoryURL)
        try prepareIsolatedDataDirectories(at: twin.dataDirectoryURL, symlinkUserFolders: twin.isolationOptions.symlinkUserFolders)
        try removeHostLibraryData(for: twin)
    }

    // MARK: - Uninstall Plan & Safe Complete Removal

    public func buildUninstallPlan(for twin: TwinRecord) -> UninstallPlan {
        let fm = FileManager.default
        var items: [CleanupItem] = []

        let appExists = fm.fileExists(atPath: twin.twinAppPath)
        items.append(CleanupItem(
            label: "App",
            path: twin.twinAppPath,
            sizeBytes: appExists ? TwinStore.allocatedSize(of: twin.twinAppURL) : 0,
            exists: appExists
        ))

        let dataExists = fm.fileExists(atPath: twin.dataDirectoryPath)
        items.append(CleanupItem(
            label: "Data and sign-ins",
            path: twin.dataDirectoryPath,
            sizeBytes: dataExists ? TwinStore.allocatedSize(of: twin.dataDirectoryURL) : 0,
            exists: dataExists,
            isSymlinkContainer: true
        ))

        let cacheIcon = store.iconCacheURL(for: twin.id)
        if fm.fileExists(atPath: cacheIcon.path) {
            items.append(CleanupItem(
                label: "Icon",
                path: cacheIcon.path,
                sizeBytes: TwinStore.allocatedSize(of: cacheIcon),
                exists: true
            ))
        }

        for remnant in paths.hostLibraryRemnants(for: twin.twinBundleIdentifier) {
            let exists = fm.fileExists(atPath: remnant.url.path)
            if exists {
                items.append(CleanupItem(
                    label: remnant.label,
                    path: remnant.url.path,
                    sizeBytes: TwinStore.allocatedSize(of: remnant.url),
                    exists: true
                ))
            }
        }

        let total = items.reduce(0) { $0 + $1.sizeBytes }
        return UninstallPlan(
            twin: twin,
            items: items,
            totalSizeBytes: total,
            removesWebKitDataStore: twin.mode == .webTwin
        )
    }

    public func uninstallTwin(_ twin: TwinRecord) async throws {
        // Hard safety invariants: NEVER allow touching the original app or original bundle ID.
        guard twin.twinBundleIdentifier.hasPrefix("com.twinapp.instance.") else {
            throw TwinManagerError.unsafeDeletionBlocked("Twin bundle identifier does not belong to Twin.")
        }
        guard twin.twinBundleIdentifier != twin.originalBundleIdentifier else {
            throw TwinManagerError.unsafeDeletionBlocked("Twin bundle identifier matches the original app.")
        }
        let twinStd = twin.twinAppURL.standardizedFileURL.path
        let origStd = twin.originalAppURL.standardizedFileURL.path
        guard twinStd != origStd else {
            throw TwinManagerError.unsafeDeletionBlocked("Twin app path matches the original app path.")
        }

        let instancesRootStd = paths.instancesDirectory.standardizedFileURL.path
        let dataStd = twin.dataDirectoryURL.standardizedFileURL.path
        guard dataStd.hasPrefix(instancesRootStd + "/") else {
            throw TwinManagerError.unsafeDeletionBlocked("Data directory is outside Twin's isolated Instances folder.")
        }

        // 1. Terminate running twin instances (never original!)
        await quitAndWait(twin)

        // 2. Unregister from LaunchServices before deleting
        unregisterFromLaunchServices(appURL: twin.twinAppURL)

        let fm = FileManager.default

        // 3. Delete twin .app bundle
        if fm.fileExists(atPath: twinStd) {
            try fm.removeItem(at: twin.twinAppURL)
        }

        // 4. Safely unlink symlinks first, then delete isolated data folder
        try safeDeleteDataDirectory(twin.dataDirectoryURL)

        // This removes only the link; what it pointed at is already gone.
        unlink(paths.shortLink(for: twin.id).path)
        rmdir(paths.shortLink(for: twin.id).deletingLastPathComponent().path)

        // 5. Remove cached icon preview
        let iconCache = store.iconCacheURL(for: twin.id)
        if fm.fileExists(atPath: iconCache.path) {
            try? fm.removeItem(at: iconCache)
        }

        // 6. Remove what the system keeps for this twin in ~/Library, web sign-ins included
        try removeHostLibraryData(for: twin)

        // 7. Remove record from registry
        var list = store.loadTwins()
        list.removeAll { $0.id == twin.id }
        try store.saveTwins(list)
    }

    public func cleanupOrphans(_ items: [CleanupItem]) throws {
        let fm = FileManager.default
        let appsRoot = paths.twinAppsDirectory.standardizedFileURL.path
        let instRoot = paths.instancesDirectory.standardizedFileURL.path
        for item in items {
            let std = URL(fileURLWithPath: item.path).standardizedFileURL.path
            guard std.hasPrefix(appsRoot + "/") || std.hasPrefix(instRoot + "/") else {
                throw TwinManagerError.unsafeDeletionBlocked("Orphan path is outside Twin directories.")
            }
            if !fm.fileExists(atPath: std) { continue }
            if item.isSymlinkContainer || std.hasPrefix(instRoot + "/") {
                try safeDeleteDataDirectory(URL(fileURLWithPath: std))
            } else {
                unregisterFromLaunchServices(appURL: URL(fileURLWithPath: std))
                try fm.removeItem(atPath: std)
            }
        }
    }

    // MARK: - Helpers

    /// Safely unlinks all symlinks directly inside `Home/` and `Home/Library/` before deleting `dataDir`
    /// so user files inside symlinked Desktop/Documents/Downloads are guaranteed untouched.
    public func safeDeleteDataDirectory(_ dataDir: URL) throws {
        let fm = FileManager.default
        let std = dataDir.standardizedFileURL.path
        guard fm.fileExists(atPath: std) else { return }

        let symlinkParents = [
            dataDir.appendingPathComponent("Home", isDirectory: true),
            dataDir.appendingPathComponent("Home/Library", isDirectory: true)
        ]
        for parent in symlinkParents {
            guard let children = try? fm.contentsOfDirectory(atPath: parent.path) else { continue }
            for name in children {
                let childURL = parent.appendingPathComponent(name)
                if let attrs = try? fm.attributesOfItem(atPath: childURL.path),
                   let type = attrs[.type] as? FileAttributeType,
                   type == .typeSymbolicLink {
                    unlink(childURL.path)
                }
            }
        }

        // Second pass: unlink any remaining symlinks anywhere inside dataDir without traversing into targets.
        if let enumerator = fm.enumerator(
            at: dataDir,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: []
        ) {
            for case let itemURL as URL in enumerator {
                if let vals = try? itemURL.resourceValues(forKeys: [.isSymbolicLinkKey]),
                   vals.isSymbolicLink == true {
                    unlink(itemURL.path)
                    enumerator.skipDescendants()
                }
            }
        }

        try fm.removeItem(at: dataDir)
    }

    public func prepareIsolatedDataDirectories(at dataDir: URL, symlinkUserFolders: Bool) throws {
        let fm = FileManager.default
        let homeDir = dataDir.appendingPathComponent("Home", isDirectory: true)
        let subDirs = [
            "Home/Library/Application Support",
            "Home/Library/Caches",
            "Home/Library/Preferences",
            "Home/Library/HTTPStorages",
            "Home/Library/Cookies",
            "Home/Library/WebKit",
            "Home/Library/Logs",
            "Home/Library/Saved Application State",
            "Home/Library/Containers",
            "Home/Library/Group Containers",
            "Home/Library/Keychains",
            "Home/Library/Application Scripts",
            "Home/.config",
            "Home/.local/share",
            "Home/.cache",
            "UserData",
            "Cache",
            "Profile",
            "tmp"
        ]
        for rel in subDirs {
            let url = dataDir.appendingPathComponent(rel, isDirectory: true)
            if !fm.fileExists(atPath: url.path) {
                try fm.createDirectory(at: url, withIntermediateDirectories: true)
            }
        }
        // Restrict isolated data directory to current user only (0700).
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dataDir.path)

        if symlinkUserFolders {
            let realHome = paths.userHomeURL
            let folderLinks: [(relative: String, target: URL)] = [
                ("Desktop", realHome.appendingPathComponent("Desktop")),
                ("Documents", realHome.appendingPathComponent("Documents")),
                ("Downloads", realHome.appendingPathComponent("Downloads")),
                ("Pictures", realHome.appendingPathComponent("Pictures")),
                ("Movies", realHome.appendingPathComponent("Movies")),
                ("Music", realHome.appendingPathComponent("Music")),
                ("Library/Fonts", realHome.appendingPathComponent("Library/Fonts"))
            ]
            for link in folderLinks {
                let dest = homeDir.appendingPathComponent(link.relative)
                if !fm.fileExists(atPath: dest.path) && fm.fileExists(atPath: link.target.path) {
                    try? fm.createSymbolicLink(at: dest, withDestinationURL: link.target)
                }
            }
        }
    }

    /// Installs this version's launcher or web host into twins made by an older version. The new
    /// launcher moves a twin's saved keychain over on its next launch, so nobody has to recreate one.
    /// Running twins are skipped and picked up next time.
    public func upgradeExistingTwinLaunchersIfNeeded() -> Int {
        guard let helpers else { return 0 }
        let fm = FileManager.default
        var upgradedCount = 0

        for twin in store.loadTwins() {
            let name = twin.mode == .webTwin ? "TwinWebHost" : "TwinLauncher"
            let bundled = twin.mode == .webTwin ? helpers.webHostURL : helpers.launcherURL
            let installed = twin.twinAppURL.appendingPathComponent("Contents/MacOS/\(name)")
            let stampURL = twin.twinAppURL.appendingPathComponent("Contents/Resources/twin-helper.version")
            // Signing rewrites the installed binary, so compare a stamp of the source rather than the file.
            guard fm.fileExists(atPath: installed.path), let stamp = Self.helperStamp(bundled),
                  (try? String(contentsOf: stampURL, encoding: .utf8)) != stamp,
                  runningApplications(for: twin).isEmpty
            else { continue }

            do {
                try fm.removeItem(at: installed)
                try fm.copyItem(at: bundled, to: installed)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: installed.path)
                try stamp.write(to: stampURL, atomically: true, encoding: .utf8)
                let configURL = twin.twinAppURL.appendingPathComponent("Contents/Resources/twin-config.json")
                if let data = try? Data(contentsOf: configURL),
                   var config = try? JSONDecoder().decode(TwinLauncherConfig.self, from: data) {
                    config.shortDir = paths.shortLink(for: twin.id).path
                    try writeLauncherConfig(config, to: configURL)
                }
                removeFinderIconDetritus(at: twin.twinAppURL)
                if twin.mode == .nativeClone {
                    try CodeSigner.resignBundleAdHoc(
                        at: twin.twinAppURL,
                        originalEntitlements: CodeSigner.extractEntitlements(from: twin.originalAppURL),
                        isElectronOrChromium: twin.engine == .electron || twin.engine == .chromium
                    )
                } else {
                    try CodeSigner.resignSimpleApp(at: twin.twinAppURL)
                }
                touchDirectoryTimestamp(twin.twinAppURL)
                upgradedCount += 1
            } catch {
                // Skip individual failures so the other twins still upgrade.
            }
        }
        return upgradedCount
    }

    private static func helperStamp(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func writeHelperStamp(for helper: URL, resources: URL) {
        guard let stamp = Self.helperStamp(helper) else { return }
        try? stamp.write(to: resources.appendingPathComponent("twin-helper.version"), atomically: true, encoding: .utf8)
    }

    private func cloneAppBundle(from source: URL, to destination: URL) throws {
        guard let cp = ShellRunner.findExecutable("cp") else {
            throw TwinManagerError.cloneFailed("cp utility not found")
        }
        // Try APFS copy-on-write clone first (instant, ~0 extra disk space!)
        let cow = ShellRunner.run(executable: cp, arguments: ["-cR", source.path, destination.path])
        if cow.succeeded { return }

        // Remove partial copy if any, then fallback to regular recursive copy
        try? FileManager.default.removeItem(at: destination)
        let regular = ShellRunner.run(executable: cp, arguments: ["-R", source.path, destination.path])
        if !regular.succeeded {
            if (regular.stderr + cow.stderr).localizedCaseInsensitiveContains("operation not permitted") {
                throw TwinManagerError.needsAppManagement
            }
            throw TwinManagerError.cloneFailed(regular.stderr.isEmpty ? cow.stderr : regular.stderr)
        }
    }

    private func stripLocalizedDisplayNames(in resourcesURL: URL) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: resourcesURL, includingPropertiesForKeys: [.isDirectoryKey]) else {
            return
        }
        for entry in entries where entry.pathExtension.lowercased() == "lproj" {
            let stringsURL = entry.appendingPathComponent("InfoPlist.strings")
            guard fm.fileExists(atPath: stringsURL.path),
                  let data = try? Data(contentsOf: stringsURL),
                  var dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
            else { continue }
            var changed = false
            if dict.removeValue(forKey: "CFBundleDisplayName") != nil { changed = true }
            if dict.removeValue(forKey: "CFBundleName") != nil { changed = true }
            if changed, let updated = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) {
                try? updated.write(to: stringsURL, options: [.atomic])
            }
        }
    }

    private func makeLauncherConfig(
        twinId: UUID,
        displayName: String,
        mode: TwinMode,
        engine: AppEngineKind,
        targetExecutablePath: String,
        targetAppPath: String,
        dataDir: URL,
        webURL: String?,
        options: TwinIsolationOptions,
        originalBundleId: String,
        twinBundleId: String
    ) -> TwinLauncherConfig {
        TwinLauncherConfig(
            twinId: twinId.uuidString,
            displayName: displayName,
            mode: mode.rawValue,
            engine: engine.rawValue,
            targetExecutablePath: targetExecutablePath,
            targetAppPath: targetAppPath,
            dataDir: dataDir.path,
            homeDir: dataDir.appendingPathComponent("Home").path,
            userDataDir: dataDir.appendingPathComponent("UserData").path,
            cacheDir: dataDir.appendingPathComponent("Cache").path,
            profileDir: dataDir.appendingPathComponent("Profile").path,
            tmpDir: dataDir.appendingPathComponent("tmp").path,
            shortDir: paths.shortLink(for: twinId).path,
            webURL: webURL,
            isolateHome: options.isolateHomeDirectory,
            symlinkUserFolders: options.symlinkUserFolders,
            useMockKeychain: options.useMockKeychain,
            extraArgs: options.customArguments,
            originalBundleId: originalBundleId,
            twinBundleId: twinBundleId
        )
    }

    private func writeLauncherConfig(_ config: TwinLauncherConfig, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: url, options: [.atomic])
    }

    private func normalizeWebURL(_ raw: String) -> String {
        if raw.lowercased().hasPrefix("http://") || raw.lowercased().hasPrefix("https://") {
            return raw
        }
        return "https://\(raw)"
    }

    private func touchDirectoryTimestamp(_ url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    private func removeFinderIconDetritus(at appURL: URL) {
        let iconFile = appURL.appendingPathComponent("Icon\r")
        if FileManager.default.fileExists(atPath: iconFile.path) {
            try? FileManager.default.removeItem(at: iconFile)
        }
        CodeSigner.clearExtendedAttributes(at: appURL)
    }

    private func lsRegisterPath() -> String? {
        let path = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    private func registerWithLaunchServices(appURL: URL) {
        guard let ls = lsRegisterPath() else { return }
        ShellRunner.run(executable: ls, arguments: ["-f", appURL.path])
    }

    private func unregisterFromLaunchServices(appURL: URL) {
        guard let ls = lsRegisterPath() else { return }
        ShellRunner.run(executable: ls, arguments: ["-u", appURL.path])
    }

    /// Deletes what the system keeps for this twin in the user's Library, including a web twin's cookies
    /// and sign-ins, which WebKit files under the twin's own bundle ID.
    private func removeHostLibraryData(for twin: TwinRecord) throws {
        let remnants = paths.hostLibraryRemnants(for: twin.twinBundleIdentifier)
        guard !remnants.isEmpty else { return }
        // The preferences daemon writes its cached copy back unless it is told to forget it first.
        if let defaults = ShellRunner.findExecutable("defaults") {
            ShellRunner.run(executable: defaults, arguments: ["delete", twin.twinBundleIdentifier])
        }
        for remnant in remnants where FileManager.default.fileExists(atPath: remnant.url.path) {
            try FileManager.default.removeItem(at: remnant.url)
        }
    }
}
