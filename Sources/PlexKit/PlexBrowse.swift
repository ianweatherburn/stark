import Foundation
import StarkCore

/// `GET /library/sections/<id>/filters` and a filter's values: Plex lists both as directories.
struct PlexDirectoryEnvelope: Decodable {
    struct Container: Decodable {
        struct Directory: Decodable {
            var filter: String?
            var filterType: String?
            var key: String?
            var title: String?
        }
        var Directory: [Directory]?
    }
    var MediaContainer: Container
}

extension PlexMediaServerClient {
    static let browsePageSize = 100

    /// One page of a library's movies or shows, by sort title, optionally filtered. `filter` is
    /// one of the library's own filters (`genre`, `actor`, `resolution`, `hdr`…) and `value` its value.
    public func browse(section: String, shows: Bool, filter: String?, value: String?, start: Int, sort: BrowseSort = .title, descending: Bool = false,
                       posterPath: (String) -> String?) async throws -> BrowsePage {
        guard Self.isNumeric(section) else { throw ServerClientError.notFound }
        let order = sort.shelfSort.map { Self.shelfSortKey($0, descending: descending) } ?? (descending ? "titleSort:desc" : "titleSort")
        var query = [("type", shows ? "2" : "1"), ("sort", order), ("X-Plex-Container-Start", String(max(0, start))),
                     ("X-Plex-Container-Size", String(Self.browsePageSize))]
        if let filter, let value {
            guard Self.isSafeFilter(filter), Self.isSafeValue(value) else { throw ServerClientError.notFound }
            query.append((filter, value))
        }
        let container = try await get("library/sections/\(section)/all", query: query, as: PlexPageEnvelope.self, timeout: .seconds(30)).MediaContainer
        return Self.page(container, start: start, posterPath: posterPath)
    }

    static func page(_ container: PlexPageEnvelope.Container, start: Int, posterPath: (String) -> String?) -> BrowsePage {
        let items = (container.Metadata ?? []).compactMap { browseItem($0, posterPath: posterPath) }
        let read = start + (container.Metadata?.count ?? 0)
        let total = container.totalSize?.value
        let more = (container.Metadata?.count ?? 0) > 0 && (total.map { read < $0 } ?? ((container.Metadata?.count ?? 0) >= browsePageSize))
        return BrowsePage(items: items, total: total, next: more ? String(read) : nil)
    }

    static func browseItem(_ item: PlexLibraryItem, posterPath: (String) -> String?) -> BrowseItem? {
        guard let key = item.ratingKey else { return nil }
        let kind: String
        var count: Int?
        switch item.type {
        case "movie": kind = "movie"
        case "show":
            kind = "show"
            count = item.childCount?.value
        case "season":
            kind = "season"
            count = item.leafCount?.value
        case "episode": kind = "episode"
        case "collection":
            kind = "collection"
            count = item.childCount?.value
        default: return nil
        }
        let image = kind == "season" ? (item.thumb ?? item.parentThumb) : item.thumb
        return BrowseItem(
            id: key, kind: kind, title: item.title ?? "Untitled", sortTitle: item.titleSort, year: item.year?.value, count: count,
            index: kind == "season" || kind == "episode" ? item.index?.value : nil, posterPath: image.flatMap(posterPath)
        )
    }

    /// The filters a library offers, for movies or shows.
    public func browseFilters(section: String, shows: Bool) async throws -> [BrowseFilter] {
        guard Self.isNumeric(section) else { throw ServerClientError.notFound }
        let directories = try await get("library/sections/\(section)/filters", query: [("type", shows ? "2" : "1")], as: PlexDirectoryEnvelope.self)
            .MediaContainer.Directory ?? []
        return Self.withResolution(directories.compactMap { directory in
            guard let filter = directory.filter, Self.isSafeFilter(filter), let title = directory.title else { return nil }
            return BrowseFilter(key: filter, title: title, kind: directory.filterType == "boolean" ? "boolean" : "list")
        }, shows: shows)
    }

    /// Plex doesn't always list Resolution among a library's filters, though `/all` takes it. Movies
    /// filter on their own resolution; shows on their episodes' (`episode.resolution`), so a show
    /// matches when any of its episodes does.
    static func withResolution(_ filters: [BrowseFilter], shows: Bool) -> [BrowseFilter] {
        let key = shows ? "episode.resolution" : "resolution"
        guard !filters.contains(where: { $0.key == key || $0.key == "resolution" }) else { return filters }
        var filters = filters
        let title = shows ? "Episode resolution" : "Resolution"
        // In its place by title, as Plex lists the others.
        let at = filters.firstIndex { $0.title.lowercased() > title.lowercased() } ?? filters.endIndex
        filters.insert(BrowseFilter(key: key, title: title, kind: "list"), at: at)
        return filters
    }

    /// Plex's resolution values, used when the library doesn't list its own.
    static let resolutionValues = [("4k", "4K"), ("1080", "1080p"), ("720", "720p"), ("576", "576p"), ("480", "480p"), ("sd", "SD")]
        .map { BrowseFilterValue(value: $0.0, title: $0.1) }

    /// The values of one filter, such as every genre or actor in the library.
    public func browseFilterValues(section: String, shows: Bool, filter: String) async throws -> [BrowseFilterValue] {
        guard Self.isNumeric(section), Self.isSafeFilter(filter) else { throw ServerClientError.notFound }
        // "episode.resolution" lists the episodes' values (type 4).
        let episodeField = filter.hasPrefix("episode.")
        let field = episodeField ? String(filter.dropFirst("episode.".count)) : filter
        let resolution = field == "resolution"
        let directories: [PlexDirectoryEnvelope.Container.Directory]
        do {
            directories = try await get("library/sections/\(section)/\(field)", query: [("type", episodeField ? "4" : shows ? "2" : "1")],
                                        as: PlexDirectoryEnvelope.self, timeout: .seconds(30)).MediaContainer.Directory ?? []
        } catch where resolution {
            return Self.resolutionValues
        }
        let values = directories.compactMap { directory -> BrowseFilterValue? in
            guard let value = directory.key.map(Self.lastPathPart), Self.isSafeValue(value), let title = directory.title else { return nil }
            return BrowseFilterValue(value: value, title: title)
        }
        return values.isEmpty && resolution ? Self.resolutionValues : values
    }

    /// A library's collections.
    public func browseCollections(section: String, start: Int, posterPath: (String) -> String?) async throws -> BrowsePage {
        guard Self.isNumeric(section) else { throw ServerClientError.notFound }
        let container = try await get(
            "library/sections/\(section)/collections",
            query: [("X-Plex-Container-Start", String(max(0, start))), ("X-Plex-Container-Size", String(Self.browsePageSize))],
            as: PlexPageEnvelope.self, timeout: .seconds(30)
        ).MediaContainer
        return Self.page(container, start: start, posterPath: posterPath)
    }

    /// The titles in a collection, the seasons of a show, or the episodes of a season.
    public func browseChildren(of key: String, collection: Bool, start: Int, posterPath: (String) -> String?) async throws -> BrowsePage {
        guard Self.isNumeric(key) else { throw ServerClientError.notFound }
        let container = try await get(
            collection ? "library/collections/\(key)/children" : "library/metadata/\(key)/children",
            query: [("X-Plex-Container-Start", String(max(0, start))), ("X-Plex-Container-Size", String(Self.browsePageSize))],
            as: PlexPageEnvelope.self, timeout: .seconds(30)
        ).MediaContainer
        return Self.page(container, start: start, posterPath: posterPath)
    }

    static func isNumeric(_ value: String) -> Bool { !value.isEmpty && value.count <= 20 && value.allSatisfy(\.isNumber) }
    static func isSafeFilter(_ value: String) -> Bool {
        !value.isEmpty && value.count <= 40 && !value.hasPrefix(".") && !value.hasSuffix(".") && !value.contains("..")
            && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == ".") }
    }
    static func isSafeValue(_ value: String) -> Bool {
        !value.isEmpty && value.count <= 200 && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.: ".contains($0)) }
    }
    /// "/library/sections/1/genre/123" or "123" → "123".
    static func lastPathPart(_ key: String) -> String {
        String(key.split(separator: "/").last ?? Substring(key))
    }
}
