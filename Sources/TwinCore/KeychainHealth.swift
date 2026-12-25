import Foundation

/// Finds keychain settings on the user's account that point at a twin's private keychain.
///
/// A twin's keychain belongs only in that twin's own home folder. If one ends up in the account's
/// search list, macOS consults it for every app and can ask for a password nobody knows.
public struct KeychainHealth: Equatable, Sendable {
    /// Keychain paths in the account's search list that should not be there.
    public var strayPaths: [String]
    /// Every other keychain in the list, in order. Repair keeps exactly these.
    public var keptPaths: [String]
    /// True when the account's default keychain is one of the stray entries.
    public var defaultIsStray: Bool

    public var isHealthy: Bool { strayPaths.isEmpty && !defaultIsStray }

    public static func check(paths: TwinPaths = .standard) -> KeychainHealth {
        let plistURL = paths.hostLibraryDirectory.appendingPathComponent("Preferences/com.apple.security.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
        else { return KeychainHealth(strayPaths: [], keptPaths: [], defaultIsStray: false) }

        var stray: [String] = []
        var kept: [String] = []
        for path in keychainPaths(in: plist["DLDBSearchList"], home: paths.userHomeURL) {
            if isStray(path, paths: paths) { stray.append(path) } else { kept.append(path) }
        }
        let defaults = keychainPaths(in: plist["DefaultKeychain"], home: paths.userHomeURL)
        return KeychainHealth(
            strayPaths: stray,
            keptPaths: kept,
            defaultIsStray: defaults.contains { isStray($0, paths: paths) }
        )
    }

    /// Removes only the stray entries. The user's own keychains and everything in them are untouched.
    public func repair(paths: TwinPaths = .standard) -> Bool {
        guard !isHealthy, let security = ShellRunner.findExecutable("security") else { return isHealthy }
        let login = paths.hostLibraryDirectory.appendingPathComponent("Keychains/login.keychain-db").path
        let list = keptPaths.isEmpty ? [login] : keptPaths
        var succeeded = ShellRunner.run(
            executable: security, arguments: ["list-keychains", "-d", "user", "-s"] + list
        ).succeeded
        if defaultIsStray {
            let result = ShellRunner.run(executable: security, arguments: ["default-keychain", "-d", "user", "-s", login])
            succeeded = succeeded && result.succeeded
        }
        return succeeded && KeychainHealth.check(paths: paths).isHealthy
    }

    private static func keychainPaths(in value: Any?, home: URL) -> [String] {
        guard let entries = value as? [[String: Any]] else { return [] }
        return entries.compactMap { entry in
            guard var name = entry["DbName"] as? String else { return nil }
            if name.hasPrefix("~/") { name = home.path + name.dropFirst(1) }
            // The preference file stores "login.keychain" for the file "login.keychain-db".
            if !FileManager.default.fileExists(atPath: name), name.hasSuffix(".keychain") { name += "-db" }
            return name
        }
    }

    private static func isStray(_ path: String, paths: TwinPaths) -> Bool {
        if path.hasPrefix(paths.instancesDirectory.path + "/") { return true }
        // Leftovers from test runs: a "twin-…" folder in /tmp whose keychain no longer exists.
        let inTemporaryTwinFolder = path.hasPrefix("/private/tmp/twin-") || path.hasPrefix("/tmp/twin-")
        return inTemporaryTwinFolder && !FileManager.default.fileExists(atPath: path)
    }
}
