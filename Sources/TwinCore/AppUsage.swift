import CoreServices
import Foundation

/// Which apps the user opens most, from the usage dates macOS already keeps for Spotlight.
/// It needs no permission, and nothing is stored or sent anywhere.
public struct AppUsage: Sendable, Equatable {
    /// Number of days the app was used in the last 30.
    public var recentDays: Int
    public var totalUses: Int
    public var lastUsed: Date

    public init(recentDays: Int, totalUses: Int, lastUsed: Date) {
        self.recentDays = recentDays
        self.totalUses = totalUses
        self.lastUsed = lastUsed
    }

    /// Nil for apps never opened, and for menu bar utilities, which start by themselves and have no use for a twin.
    public static func read(at appURL: URL, now: Date = Date()) -> AppUsage? {
        let info = NSDictionary(contentsOf: appURL.appendingPathComponent("Contents/Info.plist"))
        if (info?["LSUIElement"] as? NSNumber)?.boolValue ?? (info?["LSUIElement"] as? NSString)?.boolValue ?? false { return nil }
        guard let item = MDItemCreateWithURL(nil, appURL as CFURL),
              let lastUsed = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date else { return nil }
        let days = MDItemCopyAttribute(item, "kMDItemUsedDates" as CFString) as? [Date] ?? []
        let monthAgo = now.addingTimeInterval(-30 * 24 * 60 * 60)
        return AppUsage(
            recentDays: days.filter { $0 > monthAgo }.count,
            totalUses: (MDItemCopyAttribute(item, "kMDItemUseCount" as CFString) as? NSNumber)?.intValue ?? 0,
            lastUsed: lastUsed
        )
    }

    /// Paths of the most used apps, best first. Apps not opened in the last 30 days are left out.
    public static func mostUsed(_ usage: [String: AppUsage], limit: Int) -> [String] {
        usage.filter { $0.value.recentDays > 0 }
            .sorted { a, b in
                (a.value.recentDays, a.value.totalUses, a.value.lastUsed, b.key) > (b.value.recentDays, b.value.totalUses, b.value.lastUsed, a.key)
            }
            .prefix(limit)
            .map(\.key)
    }
}
