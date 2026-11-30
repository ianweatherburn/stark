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
    func libraryPage(section: String, type: Int, start: Int, size: Int) async throws -> (items: [PlexLibraryItem], total: Int?) {
        guard section.allSatisfy(\.isNumber) else { throw ServerClientError.notFound }
        let container = try await get(
            "library/sections/\(section)/all",
            query: [("type", String(type)), ("sort", "addedAt:desc"), ("X-Plex-Container-Start", String(start)), ("X-Plex-Container-Size", String(size))],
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
        while start < 1_000_000 {
            let page = try await libraryPage(section: library.id, type: itemType, start: start, size: 500)
            if start == 0, let newest = page.items.first { facts.backdropImage = newest.art ?? newest.grandparentArt ?? newest.thumb }
            for item in page.items {
                count += 1
                size += Self.fileSize(item)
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
        return facts
    }

    static func fileSize(_ item: PlexLibraryItem) -> Int64 {
        (item.Media ?? []).reduce(0) { total, media in total + (media.Part ?? []).reduce(0) { $0 + ($1.size?.value ?? 0) } }
    }

    /// The newest movies and episodes across the server's libraries.
    public func recentlyAdded(movies: Bool, episodes: Bool, limit: Int, posterPath: (String) -> String?) async throws -> [AddedItem] {
        var found: [PlexLibraryItem] = []
        for library in try await libraries() {
            if library.kind == "movie", movies { found += try await libraryPage(section: library.id, type: 1, start: 0, size: limit).items }
            if library.kind == "show", episodes { found += try await libraryPage(section: library.id, type: 4, start: 0, size: limit).items }
        }
        return Self.added(found, limit: limit, posterPath: posterPath)
    }

    static func added(_ items: [PlexLibraryItem], limit: Int, posterPath: (String) -> String?) -> [AddedItem] {
        items
            .sorted { ($0.addedAt?.value ?? 0) > ($1.addedAt?.value ?? 0) }
            .prefix(limit)
            .compactMap { item in
                guard let key = item.ratingKey else { return nil }
                let episode = item.type == "episode"
                return AddedItem(
                    id: key, kind: episode ? "episode" : "movie", title: item.title ?? "Untitled",
                    show: episode ? item.grandparentTitle : nil, season: episode ? item.parentIndex?.value : nil, episode: episode ? item.index?.value : nil,
                    year: item.year?.value,
                    posterPath: ((episode ? item.grandparentThumb ?? item.parentThumb : nil) ?? item.thumb).flatMap(posterPath),
                    backdropPath: (episode ? item.grandparentArt ?? item.art : item.art).flatMap(posterPath),
                    addedAt: item.addedAt?.value.map { Date(timeIntervalSince1970: TimeInterval($0)) }
                )
            }
    }

    /// Movies and episodes watched since `since` (all of them when nil), newest first. Plex's
    /// history holds only views watched to the end.
    public func historyPlays(since: Date?, names: [String: String]) async throws -> [HistoryPlay] {
        var plays: [HistoryPlay] = []
        var start = 0
        while start < 500_000 {
            let page = try await watchHistory(start: start, size: 500)
            var reachedEnd = false
            for entry in page.entries {
                guard let viewed = entry.viewedAt?.value else { continue }
                if let since, viewed < since.timeIntervalSince1970 { reachedEnd = true; break }
                if let play = Self.play(entry, names: names) { plays.append(play) }
            }
            start += page.entries.count
            if reachedEnd || page.entries.isEmpty || page.total.map({ start >= $0 }) == true { break }
        }
        return plays
    }

    static func play(_ entry: PlexHistoryEntry, names: [String: String]) -> HistoryPlay? {
        guard let viewed = entry.viewedAt?.value, let key = entry.ratingKey else { return nil }
        let user = entry.accountID?.value.map(String.init) ?? "unknown"
        switch entry.type {
        case "movie":
            return HistoryPlay(at: Date(timeIntervalSince1970: viewed), isMovie: true, itemID: key, groupKey: key, title: entry.title ?? "Untitled",
                               userID: user, userName: names[user], posterImage: entry.thumb)
        case "episode":
            let show = entry.seriesID ?? entry.grandparentTitle ?? key
            return HistoryPlay(at: Date(timeIntervalSince1970: viewed), isMovie: false, itemID: key, groupKey: show, title: entry.grandparentTitle ?? "Untitled",
                               userID: user, userName: names[user], posterImage: entry.poster)
        default:
            return nil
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
