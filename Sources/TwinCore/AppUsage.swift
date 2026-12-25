import CoreServices
import Foundation

/// Which apps the user uses most. Time spent in front counts most. Until Twin has seen enough of that, the
/// order comes from the dates macOS keeps for Spotlight. It needs no permission and nothing leaves the Mac.
public struct AppUsage: Sendable, Equatable {
    /// Number of days the app was used in the last 30.
    public var recentDays: Int
    /// Days the record covers, from 7 to 30. Reinstalling an app clears its record, so a new one is short.
    public var recordedDays: Int
    public var totalUses: Int
    /// Share of the time Twin has recorded, from 0 to 1.
    public var frontShare: Double = 0

    public init(recentDays: Int, recordedDays: Int, totalUses: Int) {
        self.recentDays = recentDays
        self.recordedDays = recordedDays
        self.totalUses = totalUses
    }

    /// macOS notes a date only when an app is opened. One that stays open for days, as a chat app often does,
    /// is counted as used on each of them.
    public init(usedDates: [Date], openSince: Date?, totalUses: Int, now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        func daysAgo(_ date: Date) -> Int {
            max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: today).day ?? 0)
        }
        var days = Set(usedDates.map(daysAgo))
        if let openSince { days.formUnion(0...daysAgo(openSince)) }
        self.init(
            recentDays: days.filter { $0 < 30 }.count,
            recordedDays: min(30, max(7, (days.max() ?? 0) + 1)),
            totalUses: totalUses
        )
    }

    /// Share of the recorded days on which the app was used.
    var frequency: Double { Double(recentDays) / Double(recordedDays) }

    /// A quarter of the recorded time outweighs any number of days.
    var score: Double { frequency + 4 * frontShare }

    /// Nil for apps never opened, and for menu bar utilities, which start by themselves and have no use for a twin.
    public static func read(at appURL: URL, openSince: Date? = nil) -> AppUsage? {
        let info = NSDictionary(contentsOf: appURL.appendingPathComponent("Contents/Info.plist"))
        if (info?["LSUIElement"] as? NSNumber)?.boolValue ?? (info?["LSUIElement"] as? NSString)?.boolValue ?? false { return nil }
        let item = MDItemCreateWithURL(nil, appURL as CFURL)
        func attribute(_ name: String) -> Any? { item.flatMap { MDItemCopyAttribute($0, name as CFString) } }
        let dates = attribute("kMDItemUsedDates") as? [Date] ?? []
        guard !dates.isEmpty || openSince != nil else { return nil }
        return AppUsage(usedDates: dates, openSince: openSince, totalUses: (attribute("kMDItemUseCount") as? NSNumber)?.intValue ?? 0)
    }

    /// Paths of the most used apps, best first. Apps not used in the last 30 days are left out.
    public static func mostUsed(_ usage: [String: AppUsage], limit: Int) -> [String] {
        usage.filter { $0.value.recentDays > 0 || $0.value.frontShare > 0 }
            .sorted { a, b in
                (a.value.score, a.value.recentDays, a.value.totalUses, b.key) > (b.value.score, b.value.recentDays, b.value.totalUses, a.key)
            }
            .prefix(limit)
            .map(\.key)
    }
}
