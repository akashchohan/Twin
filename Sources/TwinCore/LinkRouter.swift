import AppKit
import Foundation

/// Sends an app's links (such as `claude://`) to whichever copy the user is working in.
///
/// Many apps sign in through the browser, which hands the result back through a link. A twin and its
/// original both understand that link but macOS opens it in only one of them. While a twin is in use it
/// takes the link over, and gives it back when the original is used, when the twin has been left alone
/// for a while, or when Twin quits.
@MainActor
public final class LinkRouter {
    /// How long a twin keeps its links after the user leaves it: enough to finish signing in.
    public static let signInWindow: TimeInterval = 10 * 60

    /// Links a twin must never take: they belong to the user's browser, mail and phone apps.
    nonisolated private static let sharedSchemes: Set<String> = [
        "http", "https", "file", "ftp", "mailto", "webcal", "tel", "sms", "facetime", "facetime-audio", "about", "data", "javascript"
    ]

    private let recordURL: URL
    /// Scheme to the app that opened it before a twin took over. Saved so that a crash cannot strand a link.
    private var previousHandlers: [String: String]
    private var releaseTask: Task<Void, Never>?

    public init(paths: TwinPaths) {
        recordURL = paths.appSupportDirectory.appendingPathComponent("links.json")
        previousHandlers = (try? Data(contentsOf: recordURL)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }

    nonisolated public static func routableSchemes(in plist: [String: Any]) -> [String] {
        let types = plist["CFBundleURLTypes"] as? [[String: Any]] ?? []
        return types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
            .filter { !sharedSchemes.contains($0.lowercased()) }
    }

    /// The link types to declare in a twin. "Alternate" keeps the original as the normal choice.
    nonisolated public static func twinURLTypes(from plist: [String: Any]) -> [[String: Any]] {
        let types = plist["CFBundleURLTypes"] as? [[String: Any]] ?? []
        return types.compactMap { type in
            let schemes = routableSchemes(in: ["CFBundleURLTypes": [type]])
            guard !schemes.isEmpty else { return nil }
            var updated = type
            updated["CFBundleURLSchemes"] = schemes
            updated["LSHandlerRank"] = "Alternate"
            return updated
        }
    }

    public func schemes(for twin: TwinRecord) -> [String] {
        guard twin.mode == .nativeClone,
              let data = try? Data(contentsOf: twin.twinAppURL.appendingPathComponent("Contents/Info.plist")),
              let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
        else { return [] }
        return Self.routableSchemes(in: plist)
    }

    /// Call when the user switches to an app.
    public func appActivated(bundleIdentifier: String?, twins: [TwinRecord]) async {
        if let twin = twins.first(where: { $0.twinBundleIdentifier == bundleIdentifier }) {
            releaseTask?.cancel()
            await take(for: twin)
        } else if let original = twins.first(where: { $0.originalBundleIdentifier == bundleIdentifier }) {
            await release(schemes(for: original), twins: twins)
        } else if !previousHandlers.isEmpty {
            releaseTask?.cancel()
            releaseTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Self.signInWindow))
                guard !Task.isCancelled else { return }
                await self?.releaseAll(twins: twins)
            }
        }
    }

    public func take(for twin: TwinRecord) async {
        for scheme in schemes(for: twin) {
            guard let current = handler(of: scheme), current.standardizedFileURL != twin.twinAppURL.standardizedFileURL else { continue }
            if previousHandlers[scheme] == nil {
                previousHandlers[scheme] = isTwin(current) ? twin.originalAppPath : current.path
                save()
            }
            await setHandler(twin.twinAppURL, for: scheme)
        }
    }

    /// Returns every link to the original, including any that a twin claimed by itself when it started.
    public func releaseAll(twins: [TwinRecord]) async {
        await release(Array(Set(previousHandlers.keys).union(twins.flatMap(schemes(for:)))), twins: twins)
    }

    private func release(_ schemes: [String], twins: [TwinRecord]) async {
        for scheme in schemes {
            if let current = handler(of: scheme), isTwin(current) {
                let original = twins.first { $0.twinAppURL.standardizedFileURL == current.standardizedFileURL }?.originalAppPath
                if let path = previousHandlers[scheme] ?? original, FileManager.default.fileExists(atPath: path) {
                    await setHandler(URL(fileURLWithPath: path), for: scheme)
                }
            }
            previousHandlers[scheme] = nil
        }
        save()
    }

    private func isTwin(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/Resources/twin-config.json").path)
    }

    private func handler(of scheme: String) -> URL? {
        URL(string: "\(scheme)://").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
    }

    private func setHandler(_ app: URL, for scheme: String) async {
        try? await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: scheme)
    }

    private func save() {
        try? JSONEncoder().encode(previousHandlers).write(to: recordURL, options: [.atomic])
    }
}
