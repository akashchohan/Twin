import Foundation

public struct TwinPaths: Sendable {
    public let userHomeURL: URL
    public let twinAppsDirectory: URL
    public let appSupportDirectory: URL
    public let instancesDirectory: URL
    public let registryFileURL: URL
    public let settingsFileURL: URL
    public let frontTimeFileURL: URL
    public let sessionFileURL: URL
    public let iconsCacheDirectory: URL
    public let hostLibraryDirectory: URL

    public init(
        userHomeURL: URL = FileManager.default.homeDirectoryForCurrentUser,
        twinAppsDirectory: URL? = nil,
        appSupportDirectory: URL? = nil
    ) {
        self.userHomeURL = userHomeURL
        let resolvedApps = twinAppsDirectory ?? userHomeURL
            .appendingPathComponent("Applications", isDirectory: true)
            .appendingPathComponent("Twin Apps", isDirectory: true)
        let resolvedSupport = appSupportDirectory ?? userHomeURL
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("Twin", isDirectory: true)
        self.twinAppsDirectory = resolvedApps
        self.appSupportDirectory = resolvedSupport
        self.instancesDirectory = resolvedSupport.appendingPathComponent("Instances", isDirectory: true)
        self.registryFileURL = resolvedSupport.appendingPathComponent("twins.json")
        self.settingsFileURL = resolvedSupport.appendingPathComponent("settings.json")
        self.frontTimeFileURL = resolvedSupport.appendingPathComponent("app-time.json")
        self.sessionFileURL = resolvedSupport.appendingPathComponent("session.json")
        self.iconsCacheDirectory = resolvedSupport.appendingPathComponent("Icons", isDirectory: true)
        self.hostLibraryDirectory = userHomeURL.appendingPathComponent("Library", isDirectory: true)
    }

    public static let standard = TwinPaths()

    public func ensureBaseDirectories() throws {
        let fm = FileManager.default
        for dir in [twinAppsDirectory, appSupportDirectory, instancesDirectory, iconsCacheDirectory] {
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
            }
        }
    }

    public func instanceDirectory(for id: UUID) -> URL {
        instancesDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    /// A short link to a twin's data folder. Apps create sockets inside their data and temporary folders,
    /// and macOS rejects a socket path over 103 characters, which the full path exceeds on its own.
    public func shortLink(for id: UUID) -> URL {
        userHomeURL.appendingPathComponent(".twin", isDirectory: true)
            .appendingPathComponent(String(id.uuidString.prefix(8)).lowercased())
    }

    public func sanitizeFileName(_ raw: String) -> String {
        let disallowed = CharacterSet(charactersIn: "/:\\?*\"<>|")
        let stripped = raw
            .unicodeScalars
            .filter { !$0.properties.isDefaultIgnorableCodePoint && !CharacterSet.controlCharacters.contains($0) }
            .map { disallowed.contains($0) ? "-" : String($0) }
            .joined()
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
        return stripped.isEmpty ? "Twin App" : stripped
    }

    public func uniqueTwinAppURL(for displayName: String, customDirectory: URL? = nil) -> URL {
        let baseDir = customDirectory ?? twinAppsDirectory
        let safe = sanitizeFileName(displayName)
        var candidate = baseDir.appendingPathComponent("\(safe).app", isDirectory: true)
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = baseDir.appendingPathComponent("\(safe) \(counter).app", isDirectory: true)
            counter += 1
        }
        return candidate
    }

    public func makeTwinBundleIdentifier(originalBundleId: String, twinId: UUID) -> String {
        let short = twinId.uuidString.replacingOccurrences(of: "-", with: "").prefix(8).lowercased()
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-."))
        var sanitized = originalBundleId
            .lowercased()
            .unicodeScalars
            .map { allowed.contains($0) ? String($0) : "-" }
            .joined()
            .trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
        if sanitized.isEmpty { sanitized = "app" }
        // Keep well under macOS limits while guaranteeing uniqueness and zero prefix clash with originalBundleId.
        if sanitized.count > 48 {
            sanitized = String(sanitized.prefix(48)).trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
        }
        return "com.twinapp.instance.\(short).\(sanitized)"
    }

    /// Host ~/Library remnants strictly scoped to the twin's unique bundle identifier.
    public func hostLibraryRemnants(for twinBundleId: String) -> [(label: String, url: URL)] {
        guard twinBundleId.hasPrefix("com.twinapp.instance.") else {
            return []
        }
        let lib = hostLibraryDirectory
        return [
            ("Preferences", lib.appendingPathComponent("Preferences/\(twinBundleId).plist")),
            ("Caches", lib.appendingPathComponent("Caches/\(twinBundleId)")),
            ("Saved State", lib.appendingPathComponent("Saved Application State/\(twinBundleId).savedState")),
            ("HTTP Storage", lib.appendingPathComponent("HTTPStorages/\(twinBundleId)")),
            ("HTTP Cookies", lib.appendingPathComponent("HTTPStorages/\(twinBundleId).binarycookies")),
            ("WebKit Data", lib.appendingPathComponent("WebKit/\(twinBundleId)")),
            ("Container", lib.appendingPathComponent("Containers/\(twinBundleId)")),
            ("App Support", lib.appendingPathComponent("Application Support/\(twinBundleId)")),
            ("Logs", lib.appendingPathComponent("Logs/\(twinBundleId)")),
            ("Cookies", lib.appendingPathComponent("Cookies/\(twinBundleId).binarycookies"))
        ]
    }
}
