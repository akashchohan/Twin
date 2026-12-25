import Foundation

public final class TwinStore: @unchecked Sendable {
    public let paths: TwinPaths
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(paths: TwinPaths = .standard) {
        self.paths = paths
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    public func loadTwins() -> [TwinRecord] {
        guard let data = try? Data(contentsOf: paths.registryFileURL) else { return [] }
        guard let records = try? decoder.decode([TwinRecord].self, from: data) else {
            // Keep an unreadable list: the next save would otherwise overwrite every twin's record.
            try? data.write(to: unreadableRegistryURL, options: [.atomic])
            return []
        }
        return records.sorted { $0.createdAt > $1.createdAt }
    }

    public func saveTwins(_ twins: [TwinRecord]) throws {
        try paths.ensureBaseDirectories()
        let data = try encoder.encode(twins)
        try data.write(to: paths.registryFileURL, options: [.atomic])
    }

    public func loadSettings() -> TwinSettings {
        guard let data = try? Data(contentsOf: paths.settingsFileURL),
              let settings = try? decoder.decode(TwinSettings.self, from: data)
        else { return TwinSettings() }
        return settings
    }

    public func saveSettings(_ settings: TwinSettings) throws {
        try paths.ensureBaseDirectories()
        let data = try encoder.encode(settings)
        try data.write(to: paths.settingsFileURL, options: [.atomic])
    }

    private var unreadableRegistryURL: URL {
        paths.registryFileURL.deletingPathExtension().appendingPathExtension("unreadable.json")
    }

    public func iconCacheURL(for id: UUID) -> URL {
        paths.iconsCacheDirectory.appendingPathComponent("\(id.uuidString).png")
    }

    /// Computes actual disk bytes used without following symlinks (critical for APFS & symlinked Desktop/Downloads).
    public static func allocatedSize(of url: URL) -> Int64 {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return 0 }

        var isDir: ObjCBool = false
        let attrs = try? fm.attributesOfItem(atPath: url.path)
        if let type = attrs?[.type] as? FileAttributeType, type == .typeSymbolicLink {
            return 0
        }
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey])
            return Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? values?.fileSize ?? 0)
        }

        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: keys, options: []) else {
            return 0
        }

        var total: Int64 = 0
        for case let itemURL as URL in enumerator {
            guard let values = try? itemURL.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            if values.isRegularFile == true {
                total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
            }
        }
        return total
    }

    public static func formattedBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: max(0, bytes))
    }

    /// Scans twinAppsDirectory & instancesDirectory for orphaned items not present in twins.json.
    public func findOrphans(knownTwins: [TwinRecord]) -> [CleanupItem] {
        let fm = FileManager.default
        // If the list could not be read, every twin would look like a leftover. Report none instead.
        guard !fm.fileExists(atPath: unreadableRegistryURL.path) else { return [] }
        let knownIDs = Set(knownTwins.map(\.id.uuidString))
        let knownAppPaths = Set(knownTwins.map { URL(fileURLWithPath: $0.twinAppPath).standardizedFileURL.path })
        let knownInstancePaths = Set(knownTwins.map { URL(fileURLWithPath: $0.dataDirectoryPath).standardizedFileURL.path })
        var orphans: [CleanupItem] = []

        if let apps = try? fm.contentsOfDirectory(at: paths.twinAppsDirectory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for app in apps where app.pathExtension.lowercased() == "app" {
                let std = app.standardizedFileURL.path
                if !knownAppPaths.contains(std) {
                    // Only list apps we clearly created (have twin-config.json)
                    let marker = app.appendingPathComponent("Contents/Resources/twin-config.json")
                    if fm.fileExists(atPath: marker.path) {
                        orphans.append(CleanupItem(label: "Orphan Twin App", path: std, sizeBytes: Self.allocatedSize(of: app), exists: true))
                    }
                }
            }
        }

        if let instances = try? fm.contentsOfDirectory(at: paths.instancesDirectory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for inst in instances {
                let std = inst.standardizedFileURL.path
                if !knownInstancePaths.contains(std) && !knownIDs.contains(inst.lastPathComponent) {
                    orphans.append(CleanupItem(label: "Orphan Data Folder", path: std, sizeBytes: Self.allocatedSize(of: inst), exists: true, isSymlinkContainer: true))
                }
            }
        }

        return orphans
    }
}
