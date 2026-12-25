import Foundation

public enum CodeSignerError: LocalizedError {
    case codesignUnavailable
    case signingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .codesignUnavailable:
            return "The macOS codesign tool could not be found."
        case .signingFailed(let detail):
            return "Code signing failed: \(detail)"
        }
    }
}

public enum CodeSigner {
    /// Entitlement keys that must be stripped when ad-hoc re-signing a cloned app,
    /// because they require a matching Apple provisioning profile or Team ID.
    private static let restrictedExactKeys: Set<String> = [
        "keychain-access-groups",
        "com.apple.application-identifier",
        "application-identifier",
        "com.apple.developer.team-identifier",
        "com.apple.security.application-groups",
        "com.apple.security.app-sandbox",
        "com.apple.security.inherit",
        "com.apple.security.get-task-allow",
        "aps-environment",
        "com.apple.developer.associated-domains",
        "com.apple.developer.aps-environment",
        "com.apple.developer.applesignin",
        "com.apple.developer.networking.wifi-info",
        "com.apple.developer.networking.networkextension",
        "com.apple.developer.system-extension.install",
        "com.apple.developer.endpoint-security.client",
        "com.apple.developer.virtualization",
        "com.apple.developer.kernel.extended-virtual-addressing",
        "com.apple.developer.kernel.increased-memory-limit",
        "com.apple.security.files.user-selected.read-only",
        "com.apple.security.files.user-selected.read-write",
        "com.apple.security.files.downloads.read-write",
        "com.apple.security.files.bookmarks.app-scope",
        "com.apple.security.files.bookmarks.document-scope",
        "com.apple.security.network.client",
        "com.apple.security.network.server"
    ]

    private static let restrictedPrefixes: [String] = [
        "com.apple.developer.",
        "com.apple.security.temporary-exception.",
        "com.apple.private.",
        "com.apple.security.exception."
    ]

    public static func stripRestrictedEntitlements(from raw: [String: Any], ensureJIT: Bool) -> [String: Any] {
        var safe: [String: Any] = [:]
        for (key, value) in raw {
            if restrictedExactKeys.contains(key) { continue }
            if restrictedPrefixes.contains(where: { key.hasPrefix($0) }) { continue }
            safe[key] = value
        }
        if ensureJIT {
            safe["com.apple.security.cs.allow-jit"] = true
            safe["com.apple.security.cs.allow-unsigned-executable-memory"] = true
            safe["com.apple.security.cs.disable-library-validation"] = true
            safe["com.apple.security.cs.allow-dyld-environment-variables"] = true
        }
        return safe
    }

    public static func extractEntitlements(from appOrBinaryURL: URL) -> [String: Any] {
        let fm = FileManager.default

        // 1. Try codesign CLI first
        if let codesign = ShellRunner.findExecutable("codesign") {
            let tmpURL = fm.temporaryDirectory.appendingPathComponent("twin-ent-\(UUID().uuidString).plist")
            defer { try? fm.removeItem(at: tmpURL) }
            let res = ShellRunner.run(executable: codesign, arguments: ["-d", "--entitlements", tmpURL.path, "--xml", appOrBinaryURL.path])
            if res.succeeded, let data = try? Data(contentsOf: tmpURL),
               let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
               !dict.isEmpty {
                return dict
            }
        }

        // 2. Fallback: extract embedded XML entitlements plist directly from Mach-O binary
        let binaryURL = resolveExecutableURL(for: appOrBinaryURL)
        guard let data = try? Data(contentsOf: binaryURL, options: [.mappedIfSafe]) else {
            return [:]
        }
        return parseEmbeddedEntitlementsXML(from: data)
    }

    public static func parseEmbeddedEntitlementsXML(from binaryData: Data) -> [String: Any] {
        guard let startMarker = "<!DOCTYPE plist".data(using: .utf8),
              let endMarker = "</plist>".data(using: .utf8)
        else { return [:] }

        var searchRange = binaryData.startIndex..<binaryData.endIndex
        while let start = binaryData.range(of: startMarker, options: [], in: searchRange) {
            guard let end = binaryData.range(of: endMarker, options: [], in: start.lowerBound..<binaryData.endIndex) else {
                break
            }
            let slice = binaryData[start.lowerBound..<end.upperBound]
            if let dict = (try? PropertyListSerialization.propertyList(from: slice, options: [], format: nil)) as? [String: Any] {
                let keys = Set(dict.keys)
                let looksLikeEntitlements = keys.contains(where: {
                    $0.hasPrefix("com.apple.security.") || $0.hasPrefix("com.apple.developer.")
                    || $0 == "keychain-access-groups" || $0 == "com.apple.application-identifier"
                })
                if looksLikeEntitlements {
                    return dict
                }
            }
            searchRange = end.upperBound..<binaryData.endIndex
        }
        return [:]
    }

    public static func clearExtendedAttributes(at url: URL) {
        if let xattr = ShellRunner.findExecutable("xattr") {
            ShellRunner.run(executable: xattr, arguments: ["-cr", url.path])
        }
    }

    public static func resignBundleAdHoc(
        at appURL: URL,
        originalEntitlements: [String: Any],
        isElectronOrChromium: Bool
    ) throws {
        guard let codesign = ShellRunner.findExecutable("codesign") else {
            throw CodeSignerError.codesignUnavailable
        }
        let fm = FileManager.default
        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)

        // Remove stale provisioning profiles and old signature directories
        let provisionURL = contentsURL.appendingPathComponent("embedded.provisionprofile")
        if fm.fileExists(atPath: provisionURL.path) {
            try? fm.removeItem(at: provisionURL)
        }
        let sigURL = contentsURL.appendingPathComponent("_CodeSignature")
        if fm.fileExists(atPath: sigURL.path) {
            try? fm.removeItem(at: sigURL)
        }

        // Write safe entitlements plist
        let safeEntitlements = stripRestrictedEntitlements(from: originalEntitlements, ensureJIT: isElectronOrChromium)
        let helperEntitlements = stripRestrictedEntitlements(from: [:], ensureJIT: isElectronOrChromium)

        let mainEntURL = fm.temporaryDirectory.appendingPathComponent("twin-main-ent-\(UUID().uuidString).plist")
        let helperEntURL = fm.temporaryDirectory.appendingPathComponent("twin-helper-ent-\(UUID().uuidString).plist")
        defer {
            try? fm.removeItem(at: mainEntURL)
            try? fm.removeItem(at: helperEntURL)
        }

        let mainEntData = try PropertyListSerialization.data(fromPropertyList: safeEntitlements, format: .xml, options: 0)
        try mainEntData.write(to: mainEntURL)

        let helperEntData = try PropertyListSerialization.data(fromPropertyList: helperEntitlements, format: .xml, options: 0)
        try helperEntData.write(to: helperEntURL)

        // Gather nested code objects inside-out (deepest path first!)
        let nestedDirs = ["Frameworks", "Helpers", "PlugIns", "XPCServices", "Library"]
        var nestedTargets: [(url: URL, isAppOrXPC: Bool, depth: Int)] = []

        for sub in nestedDirs {
            let dirURL = contentsURL.appendingPathComponent(sub, isDirectory: true)
            guard fm.fileExists(atPath: dirURL.path) else { continue }
            guard let enumerator = fm.enumerator(
                at: dirURL,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for case let fileURL as URL in enumerator {
                let vals = try? fileURL.resourceValues(forKeys: [.isSymbolicLinkKey])
                if vals?.isSymbolicLink == true { continue }
                let ext = fileURL.pathExtension.lowercased()
                let isNestedBundle = ["framework", "app", "appex", "xpc", "bundle", "plugin"].contains(ext)
                let isMachOLib = ["dylib", "so"].contains(ext)
                if isNestedBundle || isMachOLib {
                    let depth = fileURL.pathComponents.count
                    nestedTargets.append((url: fileURL, isAppOrXPC: ["app", "appex", "xpc"].contains(ext), depth: depth))
                    // Remove nested provisioning profile / _CodeSignature on helper bundles
                    if isNestedBundle {
                        let nestedProv = fileURL.appendingPathComponent("Contents/embedded.provisionprofile")
                        if fm.fileExists(atPath: nestedProv.path) { try? fm.removeItem(at: nestedProv) }
                        let nestedSig = fileURL.appendingPathComponent("Contents/_CodeSignature")
                        if fm.fileExists(atPath: nestedSig.path) { try? fm.removeItem(at: nestedSig) }
                    }
                }
            }
        }

        // Sign deepest items first so parent seals cover child signatures.
        nestedTargets.sort { $0.depth > $1.depth }
        for target in nestedTargets {
            var args = ["--force", "--sign", "-", "--timestamp=none"]
            if target.isAppOrXPC && isElectronOrChromium && !helperEntitlements.isEmpty {
                args.append(contentsOf: ["--entitlements", helperEntURL.path])
            }
            args.append(target.url.path)
            _ = ShellRunner.run(executable: codesign, arguments: args)
        }

        // Sign any auxiliary executables inside Contents/MacOS/ (other than the main launcher)
        let macOSDir = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
        if let macItems = try? fm.contentsOfDirectory(at: macOSDir, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]) {
            for item in macItems {
                let vals = try? item.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard vals?.isRegularFile == true, vals?.isSymbolicLink != true else { continue }
                var args = ["--force", "--sign", "-", "--timestamp=none"]
                if !safeEntitlements.isEmpty {
                    args.append(contentsOf: ["--entitlements", mainEntURL.path])
                }
                args.append(item.path)
                let res = ShellRunner.run(executable: codesign, arguments: args)
                if !res.succeeded {
                    throw CodeSignerError.signingFailed("\(item.lastPathComponent): \(res.stderr)")
                }
            }
        }

        // Finally sign the outer .app bundle
        var outerArgs = ["--force", "--sign", "-", "--timestamp=none"]
        if !safeEntitlements.isEmpty {
            outerArgs.append(contentsOf: ["--entitlements", mainEntURL.path])
        }
        outerArgs.append(appURL.path)
        let outerRes = ShellRunner.run(executable: codesign, arguments: outerArgs)
        if !outerRes.succeeded {
            throw CodeSignerError.signingFailed(outerRes.stderr)
        }
    }

    public static func resignSimpleApp(at appURL: URL, entitlements: [String: Any]? = nil) throws {
        guard let codesign = ShellRunner.findExecutable("codesign") else {
            throw CodeSignerError.codesignUnavailable
        }
        let fm = FileManager.default
        var entURL: URL?
        defer {
            if let entURL { try? fm.removeItem(at: entURL) }
        }

        var args = ["--force", "--deep", "--sign", "-", "--timestamp=none"]
        if let entitlements, !entitlements.isEmpty {
            let tmp = fm.temporaryDirectory.appendingPathComponent("twin-simple-ent-\(UUID().uuidString).plist")
            let data = try PropertyListSerialization.data(fromPropertyList: entitlements, format: .xml, options: 0)
            try data.write(to: tmp)
            entURL = tmp
            args.append(contentsOf: ["--entitlements", tmp.path])
        }
        args.append(appURL.path)

        let res = ShellRunner.run(executable: codesign, arguments: args)
        if !res.succeeded {
            throw CodeSignerError.signingFailed(res.stderr)
        }
    }

    public static func verifySignature(at appURL: URL) -> Bool {
        guard let codesign = ShellRunner.findExecutable("codesign") else { return false }
        let res = ShellRunner.run(executable: codesign, arguments: ["--verify", "--deep", "--strict", appURL.path])
        return res.succeeded
    }

    private static func resolveExecutableURL(for url: URL) -> URL {
        if url.pathExtension.lowercased() == "app" {
            let plistURL = url.appendingPathComponent("Contents/Info.plist")
            if let data = try? Data(contentsOf: plistURL),
               let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
               let exec = plist["CFBundleExecutable"] as? String {
                return url.appendingPathComponent("Contents/MacOS/\(exec)")
            }
        }
        return url
    }
}
