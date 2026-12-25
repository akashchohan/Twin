import Foundation

public final class AppScanner: Sendable {
    public let searchDirectories: [URL]
    public let excludedPrefixes: [String]

    public init(
        searchDirectories: [URL]? = nil,
        excludedPrefixes: [String] = []
    ) {
        if let searchDirectories {
            self.searchDirectories = searchDirectories
        } else {
            let home = FileManager.default.homeDirectoryForCurrentUser
            self.searchDirectories = [
                URL(fileURLWithPath: "/Applications", isDirectory: true),
                home.appendingPathComponent("Applications", isDirectory: true),
                URL(fileURLWithPath: "/System/Applications", isDirectory: true)
            ]
        }
        self.excludedPrefixes = excludedPrefixes
    }

    public func scanInstalledApps(excludingTwinAppsDir: URL? = nil, excludingSelfBundleID: String = "com.twinapp.manager") -> [InstalledAppInfo] {
        let fm = FileManager.default
        let twinDirPath = (excludingTwinAppsDir ?? TwinPaths.standard.twinAppsDirectory).standardizedFileURL.path
        var seenPaths = Set<String>()
        var results: [InstalledAppInfo] = []

        for root in searchDirectories {
            guard fm.fileExists(atPath: root.path) else { continue }
            guard let items = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for item in items {
                let stdPath = item.standardizedFileURL.path
                if stdPath == twinDirPath || stdPath.hasPrefix(twinDirPath + "/") {
                    continue
                }
                if excludedPrefixes.contains(where: { stdPath.hasPrefix($0) }) {
                    continue
                }

                if item.pathExtension.lowercased() == "app" {
                    if let info = inspectApp(at: item), info.bundleIdentifier != excludingSelfBundleID,
                       !info.bundleIdentifier.hasPrefix("com.twinapp.instance."),
                       seenPaths.insert(info.appPath).inserted {
                        results.append(info)
                    }
                } else {
                    // Check one level deep for .localized bundles (e.g. WhatsApp.localized/WhatsApp.app) and subfolders (e.g. Utilities/).
                    var isDir: ObjCBool = false
                    guard fm.fileExists(atPath: item.path, isDirectory: &isDir), isDir.boolValue else { continue }
                    guard let subItems = try? fm.contentsOfDirectory(
                        at: item,
                        includingPropertiesForKeys: [.isDirectoryKey],
                        options: [.skipsHiddenFiles]
                    ) else { continue }
                    for sub in subItems where sub.pathExtension.lowercased() == "app" {
                        let subStd = sub.standardizedFileURL.path
                        if subStd == twinDirPath || subStd.hasPrefix(twinDirPath + "/") { continue }
                        if let info = inspectApp(at: sub), info.bundleIdentifier != excludingSelfBundleID,
                           !info.bundleIdentifier.hasPrefix("com.twinapp.instance."),
                           seenPaths.insert(info.appPath).inserted {
                            results.append(info)
                        }
                    }
                }
            }
        }

        return results.filter { Self.canTwin(bundleIdentifier: $0.bundleIdentifier) }.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// Apple's own apps only run with Apple's signature, so a copy of one never opens.
    public static func canTwin(bundleIdentifier: String) -> Bool {
        !bundleIdentifier.lowercased().hasPrefix("com.apple.")
    }

    public func inspectApp(at appURL: URL) -> InstalledAppInfo? {
        let fm = FileManager.default
        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        let infoPlistURL = contentsURL.appendingPathComponent("Info.plist")
        guard fm.fileExists(atPath: infoPlistURL.path),
              let plistData = try? Data(contentsOf: infoPlistURL),
              let plist = (try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)) as? [String: Any]
        else {
            return nil
        }

        let rawExec = (plist["CFBundleExecutable"] as? String) ?? appURL.deletingPathExtension().lastPathComponent
        let execPath = contentsURL.appendingPathComponent("MacOS/\(rawExec)").path
        guard fm.fileExists(atPath: execPath) else { return nil }

        let bundleId = (plist["CFBundleIdentifier"] as? String) ?? ""
        if bundleId.isEmpty { return nil }

        let rawDisplayName = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String)
            ?? appURL.deletingPathExtension().lastPathComponent
        let cleanedName = cleanDisplayName(rawDisplayName, fallback: appURL.deletingPathExtension().lastPathComponent)

        let version = (plist["CFBundleShortVersionString"] as? String)
            ?? (plist["CFBundleVersion"] as? String)
            ?? "1.0"

        let isMAS = fm.fileExists(atPath: contentsURL.appendingPathComponent("_MASReceipt").path)
        let hasProvision = fm.fileExists(atPath: contentsURL.appendingPathComponent("embedded.provisionprofile").path)

        let urlSchemes = extractURLSchemes(from: plist)
        let engine = detectEngine(contentsURL: contentsURL, plist: plist, bundleId: bundleId, isMAS: isMAS)
        let preset = WebAppPreset.match(bundleId: bundleId, name: cleanedName)

        let recommended: TwinMode
        if isMAS && preset != nil {
            recommended = .webTwin
        } else if engine == .electron || engine == .native || engine == .chromium || engine == .firefox {
            recommended = .nativeClone
        } else if preset != nil {
            recommended = .webTwin
        } else {
            recommended = .nativeClone
        }

        return InstalledAppInfo(
            name: cleanedName,
            appPath: appURL.standardizedFileURL.path,
            bundleIdentifier: bundleId,
            version: version,
            executableName: rawExec,
            engine: engine,
            isMacAppStore: isMAS,
            hasProvisioningProfile: hasProvision,
            urlSchemes: urlSchemes,
            suggestedWebURL: preset?.urlString,
            recommendedMode: recommended
        )
    }

    private func cleanDisplayName(_ raw: String, fallback: String) -> String {
        let stripped = raw.unicodeScalars
            .filter { !$0.properties.isDefaultIgnorableCodePoint && !CharacterSet.controlCharacters.contains($0) }
            .map(String.init)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? fallback : stripped
    }

    private func extractURLSchemes(from plist: [String: Any]) -> [String] {
        guard let urlTypes = plist["CFBundleURLTypes"] as? [[String: Any]] else { return [] }
        var schemes: [String] = []
        for entry in urlTypes {
            if let list = entry["CFBundleURLSchemes"] as? [String] {
                schemes.append(contentsOf: list)
            }
        }
        return Array(Set(schemes)).sorted()
    }

    private func detectEngine(contentsURL: URL, plist: [String: Any], bundleId: String, isMAS: Bool) -> AppEngineKind {
        let fm = FileManager.default
        let frameworksURL = contentsURL.appendingPathComponent("Frameworks", isDirectory: true)
        let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)
        let macOSURL = contentsURL.appendingPathComponent("MacOS", isDirectory: true)

        // Electron check
        if fm.fileExists(atPath: frameworksURL.appendingPathComponent("Electron Framework.framework").path)
            || plist["ElectronAsarIntegrity"] != nil
            || plist["ElectronTeamID"] != nil
            || fm.fileExists(atPath: resourcesURL.appendingPathComponent("electron.icns").path)
            || fm.fileExists(atPath: resourcesURL.appendingPathComponent("app.asar").path) {
            return .electron
        }

        // Firefox / Gecko check
        if fm.fileExists(atPath: macOSURL.appendingPathComponent("libxul.dylib").path)
            || fm.fileExists(atPath: resourcesURL.appendingPathComponent("omni.ja").path)
            || bundleId.lowercased().contains("firefox")
            || bundleId.lowercased().contains("thunderbird")
            || bundleId.lowercased().contains("zen-browser") {
            return .firefox
        }

        // Chromium browser check
        let chromiumIds = [
            "com.google.chrome", "com.brave.browser", "com.microsoft.edgemac",
            "company.thebrowser.browser", "com.vivaldi.vivaldi", "com.operasoftware.opera",
            "org.chromium.chromium", "com.google.chrome.canary", "com.sigmaos.sigmaos"
        ]
        if chromiumIds.contains(where: { bundleId.lowercased().hasPrefix($0) })
            || fm.fileExists(atPath: resourcesURL.appendingPathComponent("chrome_100_percent.pak").path)
            || containsChromiumFramework(in: frameworksURL) {
            return .chromium
        }

        if isMAS {
            return .appStoreNative
        }

        return .native
    }

    private func containsChromiumFramework(in frameworksURL: URL) -> Bool {
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: frameworksURL.path) else {
            return false
        }
        return items.contains { name in
            let lower = name.lowercased()
            return lower.hasSuffix("framework.framework") && (
                lower.contains("chrome") || lower.contains("brave") || lower.contains("edge")
                || lower.contains("vivaldi") || lower.contains("chromium") || lower.contains("cef")
            )
        }
    }
}
