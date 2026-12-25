import Foundation

/// Minutes each app spent in front, per day, for the last 30 days. It is one small file in Twin's own
/// folder and is only used to order the home screen.
public struct FrontTimeLog: Codable, Equatable, Sendable {
    /// Day (as whole days since 2001) to app path to minutes.
    private var minutes: [Int: [String: Int]] = [:]

    public init() {}

    public static func load(from url: URL) -> FrontTimeLog {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(FrontTimeLog.self, from: $0) } ?? FrontTimeLog()
    }

    public func save(to url: URL) {
        try? JSONEncoder().encode(self).write(to: url, options: [.atomic])
    }

    public mutating func addMinute(for appPath: String, at date: Date = Date()) {
        let today = Self.day(date)
        minutes[today, default: [:]][appPath, default: 0] += 1
        minutes = minutes.filter { $0.key > today - 30 }
    }

    /// Each app's share of all recorded time. Empty until ten minutes are recorded, too little to judge by.
    public func shares(at date: Date = Date()) -> [String: Double] {
        let oldest = Self.day(date) - 30
        var totals: [String: Int] = [:]
        for (day, apps) in minutes where day > oldest { totals.merge(apps, uniquingKeysWith: +) }
        let all = totals.values.reduce(0, +)
        return all < 10 ? [:] : totals.mapValues { Double($0) / Double(all) }
    }

    private static func day(_ date: Date) -> Int { Int((date.timeIntervalSinceReferenceDate / 86_400).rounded(.down)) }
}
