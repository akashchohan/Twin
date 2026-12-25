import Foundation

/// Where the user left off: the screen they were on and the twins that were open.
public struct SessionState: Codable, Equatable, Sendable {
    public var screen: String
    public var openTwins: Set<UUID>

    public init(screen: String = "", openTwins: Set<UUID> = []) {
        self.screen = screen
        self.openTwins = openTwins
    }

    public static func load(from url: URL) -> SessionState {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(SessionState.self, from: $0) } ?? SessionState()
    }

    public func save(to url: URL) {
        try? JSONEncoder().encode(self).write(to: url, options: [.atomic])
    }
}
