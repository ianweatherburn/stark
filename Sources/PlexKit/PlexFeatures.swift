import Foundation
import StarkCore

/// `GET /library/sections/<id>/all` with paging: items and how many there are in all.
struct PlexPageEnvelope: Decodable {
    struct Container: Decodable {
        var totalSize: Lenient<Int>?
        var size: Lenient<Int>?
        var Metadata: [PlexLibraryItem]?
    }
    var MediaContainer: Container
}

extension PlexMediaServerClient {
    /// The server's movie and TV libraries. Music, photos and others are left out.
    public func libraries() async throws -> [LibraryInfo] {
        let sections = try await get("library/sections", query: [], as: PlexSectionsEnvelope.self).MediaContainer.Directory ?? []
        return Self.libraries(sections)
    }

    static func libraries(_ sections: [PlexSectionsEnvelope.Container.Directory]) -> [LibraryInfo] {
        sections.compactMap { section in
            guard let key = section.key, !key.isEmpty, key.allSatisfy(\.isNumber), let type = section.type, type == "movie" || type == "show" else { return nil }
            return LibraryInfo(id: key, name: section.title ?? "Library", kind: type, createdAt: section.createdAt?.value.map { Date(timeIntervalSince1970: $0) })
        }
    }

    /// One page of a library's movies (type 1), shows (2) or episodes (4), newest added first.
    func libraryPage(section: String, type: Int, start: Int, size: Int, sort: String = "addedAt:desc") async throws -> (items: [PlexLibraryItem], total: Int?) {
        guard section.allSatisfy(\.isNumber) else { throw ServerClientError.notFound }
        let container = try await get(
            "library/sections/\(section)/all",
            query: [("type", String(type)), ("sort", sort), ("X-Plex-Container-Start", String(start)), ("X-Plex-Container-Size", String(size))],
            as: PlexPageEnvelope.self, timeout: .seconds(60)
        ).MediaContainer
        return (container.Metadata ?? [], container.totalSize?.value)
    }

    /// Counts a library and adds up its file sizes. Plex has no library size of its own, so this
    /// reads every movie or episode, 500 at a time.
    public func libraryFacts(_ library: LibraryInfo) async throws -> LibraryFacts {
        var facts = LibraryFacts()
        let itemType = library.kind == "movie" ? 1 : 4
        var size: Int64 = 0
        var count = 0
        var start = 0
        var resolutions: [String: Int] = [:]
        while start < 1_000_000 {
            let page = try await libraryPage(section: library.id, type: itemType, start: start, size: 500)
            if start == 0, let newest = page.items.first { facts.backdropImage = newest.art ?? newest.grandparentArt ?? newest.thumb }
            for item in page.items {
                count += 1
                size += Self.fileSize(item)
                if let label = Resolution.label(item.Media?.first?.videoResolution) { resolutions[label, default: 0] += 1 }
                if let added = item.addedAt?.value {
                    let date = Date(timeIntervalSince1970: TimeInterval(added))
                    if facts.oldestAddedAt.map({ date < $0 }) ?? true { facts.oldestAddedAt = date }
                }
            }
            start += page.items.count
            if page.items.isEmpty || page.total.map({ start >= $0 }) == true { break }
        }
        if library.kind == "movie" {
            facts.movies = count
        } else {
            facts.episodes = count
            facts.shows = try await libraryPage(section: library.id, type: 2, start: 0, size: 0).total
        }
        facts.sizeBytes = size
        facts.resolutions = resolutions
        return facts
    }

    static func fileSize(_ item: PlexLibraryItem) -> Int64 {
        (item.Media ?? []).reduce(0) { total, media in total + (media.Part ?? []).reduce(0) { $0 + ($1.size?.value ?? 0) } }
    }

    /// The newest movies and episodes across the server's libraries.
    public func recentlyAdded(movies: Bool, episodes: Bool, limit: Int, posterPath: (String) -> String?) async throws -> [AddedItem] {
        var found: [PlexLibraryItem] = []
        var libraryOf: [String: String] = [:]
        for library in try await libraries() {
            var items: [PlexLibraryItem] = []
            if library.kind == "movie", movies { items = try await libraryPage(section: library.id, type: 1, start: 0, size: limit).items }
            if library.kind == "show", episodes { items = try await libraryPage(section: library.id, type: 4, start: 0, size: limit).items }
            for item in items { if let key = item.ratingKey { libraryOf[key] = library.name } }
            found += items
        }
        return Self.added(found, limit: limit, libraryOf: libraryOf, posterPath: posterPath)
    }

    /// The same title in two libraries (a 1080p and a 4K copy) shares its Plex guid: it's listed
    /// once, at its newest copy, naming every library that holds it.
    static func copyKey(_ item: PlexLibraryItem) -> String {
        if let guid = item.guid, !guid.isEmpty, !guid.hasPrefix("local://") { return guid }
        return [item.type ?? "", (item.title ?? "").lowercased(), item.year?.value.map(String.init) ?? "",
                (item.grandparentTitle ?? "").lowercased(), item.parentIndex?.value.map(String.init) ?? "", item.index?.value.map(String.init) ?? ""]
            .joined(separator: "|")
    }

    static func added(_ items: [PlexLibraryItem], limit: Int, libraryOf: [String: String] = [:], posterPath: (String) -> String?) -> [AddedItem] {
        var order: [String] = []
        var newest: [String: PlexLibraryItem] = [:]
        var libraries: [String: [String]] = [:]
        for item in items.sorted(by: { ($0.addedAt?.value ?? 0) > ($1.addedAt?.value ?? 0) }) {
            let key = copyKey(item)
            if newest[key] == nil {
                newest[key] = item
                order.append(key)
            }
            if let ratingKey = item.ratingKey, let name = libraryOf[ratingKey], !(libraries[key] ?? []).contains(name) {
                libraries[key, default: []].append(name)
            }
        }
        return order
            .prefix(limit)
            .compactMap { copy in
                guard let item = newest[copy], let key = item.ratingKey else { return nil }
                let episode = item.type == "episode"
                let held = libraries[copy] ?? []
                return AddedItem(
                    id: key, kind: episode ? "episode" : "movie", title: item.title ?? "Untitled",
                    show: episode ? item.grandparentTitle : nil, season: episode ? item.parentIndex?.value : nil, episode: episode ? item.index?.value : nil,
                    year: item.year?.value,
                    posterPath: ((episode ? item.grandparentThumb ?? item.parentThumb : nil) ?? item.thumb).flatMap(posterPath),
                    backdropPath: (episode ? item.grandparentArt ?? item.art : item.art).flatMap(posterPath),
                    addedAt: item.addedAt?.value.map { Date(timeIntervalSince1970: TimeInterval($0)) },
                    libraries: held.count > 1 ? held : nil
                )
            }
    }

    /// Lengths in seconds by rating key, 50 items a request. Items no longer on the server are left out.
    public func durations(ratingKeys: [String]) async throws -> [String: Double] {
        let keys = ratingKeys.filter { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
        var found: [String: Double] = [:]
        var index = 0
        while index < keys.count {
            let chunk = keys[index..<min(index + 50, keys.count)]
            index += 50
            let items = try await get("library/metadata/\(chunk.joined(separator: ","))", query: [], as: PlexItemEnvelope.self, timeout: .seconds(30))
                .MediaContainer.Metadata ?? []
            for item in items {
                if let key = item.ratingKey, let duration = item.duration?.value { found[key] = duration / 1000 }
            }
        }
        return found
    }
}

/// An episode Plex added, for Stark's new-media alerts.
public struct PlexAddedEpisode: Sendable, Equatable {
    public var ratingKey: String
    public var title: String?
    public var show: String?
    public var season: Int?
    public var episode: Int?
    public var addedAt: Date?
    /// The show's poster path.
    public var poster: String?
    public var library: String?

    public init(ratingKey: String, title: String? = nil, show: String? = nil, season: Int? = nil, episode: Int? = nil,
                addedAt: Date? = nil, poster: String? = nil, library: String? = nil) {
        self.ratingKey = ratingKey
        self.title = title
        self.show = show
        self.season = season
        self.episode = episode
        self.addedAt = addedAt
        self.poster = poster
        self.library = library
    }
}

extension PlexMediaServerClient {
    /// How many of a library's newest episodes Stark reads to find a show's new ones.
    static let newEpisodesPageSize = 100

    /// A show's episodes added at or after `since`. Plex's `library.new` webhook names only the
    /// show when one scan finds several episodes, so Stark asks once per show, reading the
    /// library's newest episodes (one small page) rather than every episode of the show. Without
    /// a library id it reads each TV library's newest page.
    public func addedEpisodes(section: String?, showKey: String, since: Date) async throws -> [PlexAddedEpisode] {
        var sections: [(id: String, name: String?)] = []
        if let section, section.allSatisfy(\.isNumber) {
            sections = [(section, nil)]
        } else {
            sections = try await libraries().filter { $0.kind == "show" }.map { ($0.id, $0.name) }
        }
        var found: [PlexAddedEpisode] = []
        for section in sections {
            let page = try await libraryPage(section: section.id, type: 4, start: 0, size: Self.newEpisodesPageSize)
            found += Self.addedEpisodes(page.items, showKey: showKey, since: since, library: section.name)
        }
        return found
    }

    static func addedEpisodes(_ items: [PlexLibraryItem], showKey: String, since: Date, library: String?) -> [PlexAddedEpisode] {
        items.compactMap { item in
            guard item.type == "episode", item.grandparentRatingKey == showKey, let key = item.ratingKey else { return nil }
            let added = item.addedAt?.value.map { Date(timeIntervalSince1970: TimeInterval($0)) }
            guard let added, added >= since else { return nil }
            return PlexAddedEpisode(
                ratingKey: key, title: item.title, show: item.grandparentTitle, season: item.parentIndex?.value, episode: item.index?.value,
                addedAt: added, poster: item.grandparentThumb ?? item.parentThumb ?? item.thumb, library: item.librarySectionTitle ?? library
            )
        }
    }
}
