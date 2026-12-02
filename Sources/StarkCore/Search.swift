import Foundation

/// One title found by a search across a server's libraries.
public struct SearchHit: Codable, Sendable, Equatable {
    public var id: String
    /// "movie", "show" or "episode".
    public var kind: String
    public var title: String
    /// For an episode: the show and episode number.
    public var subtitle: String?
    public var year: Int?
    public var library: String?
    public var posterPath: String?

    public init(id: String, kind: String, title: String, subtitle: String? = nil, year: Int? = nil, library: String? = nil, posterPath: String? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.year = year
        self.library = library
        self.posterPath = posterPath
    }

    /// Search text as servers take it: trimmed, 2 to 100 characters.
    public static func cleanQuery(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), (2...100).contains(trimmed.count) else { return nil }
        return trimmed
    }
}
