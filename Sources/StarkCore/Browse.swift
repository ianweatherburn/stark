import Foundation

/// One entry in a library listing: a movie, show, season, episode or collection.
public struct BrowseItem: Codable, Sendable, Equatable {
    public var id: String
    /// "movie", "show", "season", "episode" or "collection".
    public var kind: String
    public var title: String
    /// The title the server sorts by, such as "Act" for "The Act".
    public var sortTitle: String?
    public var year: Int?
    /// Seasons of a show, episodes of a season, or titles in a collection.
    public var count: Int?
    /// A season's or an episode's number.
    public var index: Int?
    /// Stark's address for the poster (an episode's still where it has one).
    public var posterPath: String?

    public init(id: String, kind: String, title: String, sortTitle: String? = nil, year: Int? = nil, count: Int? = nil, index: Int? = nil,
                posterPath: String? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.sortTitle = sortTitle
        self.year = year
        self.count = count
        self.index = index
        self.posterPath = posterPath
    }
}

/// One page of a listing. `next` asks for the following page; nil on the last.
public struct BrowsePage: Codable, Sendable, Equatable {
    public var items: [BrowseItem]
    public var total: Int?
    public var next: String?

    public init(items: [BrowseItem], total: Int? = nil, next: String? = nil) {
        self.items = items
        self.total = total
        self.next = next
    }
}

/// A way to narrow a library listing. A "boolean" filter is on or off; a "list" filter picks
/// one of its values.
public struct BrowseFilter: Codable, Sendable, Equatable {
    public var key: String
    public var title: String
    public var kind: String

    public init(key: String, title: String, kind: String) {
        self.key = key
        self.title = title
        self.kind = kind
    }
}

public struct BrowseFilterValue: Codable, Sendable, Equatable {
    /// What the listing is filtered by.
    public var value: String
    public var title: String

    public init(value: String, title: String) {
        self.value = value
        self.title = title
    }
}

public enum Resolution {
    /// One label per resolution, whatever spelling the server uses: "4K", "1080p", "SD"…
    public static func label(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces).lowercased(), !raw.isEmpty else { return nil }
        switch raw {
        case "4k", "2160", "2160p", "uhd": return "4K"
        case "2k", "1440", "1440p": return "2K"
        case "1080", "1080p", "1080i", "fhd": return "1080p"
        case "720", "720p", "hd": return "720p"
        case "576", "576p", "576i": return "576p"
        case "480", "480p", "480i": return "480p"
        case "sd": return "SD"
        default:
            if raw.hasSuffix("k") || raw.hasSuffix("p") { return raw.uppercased().replacingOccurrences(of: "P", with: "p") }
            return raw.allSatisfy(\.isNumber) ? "\(raw)p" : raw.uppercased()
        }
    }
}
