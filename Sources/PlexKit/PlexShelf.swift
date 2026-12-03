import Foundation
import StarkCore

// Now Playing > Media: a row of movies or shows, sorted by Plex. Each row is one small read per
// library (the row's length), except shows by newest episode, which reads the newest episodes
// 100 at a time until it has enough shows (at most 5 pages a library).

extension PlexMediaServerClient {
    static let shelfEpisodePage = 100
    static let shelfEpisodePages = 5

    /// Plex's sort key for a Media row.
    static func shelfSortKey(_ sort: ShelfSort, descending: Bool) -> String {
        let key: String
        switch sort {
        case .lastEpisode: key = "episode.addedAt"
        case .added: key = "addedAt"
        case .released: key = "originallyAvailableAt"
        case .rating: key = "audienceRating"
        }
        return descending ? key + ":desc" : key
    }

    public func shelf(kind: String, sort: ShelfSort, descending: Bool, limit: Int, posterPath: (String) -> String?) async throws -> [ShelfItem] {
        let shows = kind == "show"
        let sort = shows || sort != .lastEpisode ? sort : .added
        var perLibrary: [[ShelfItem]] = []
        for library in try await libraries() where library.kind == (shows ? "show" : "movie") {
            if shows, sort == .lastEpisode, descending {
                perLibrary.append(try await newestEpisodeShows(library: library, limit: limit, posterPath: posterPath))
            } else {
                let items = try await libraryPage(
                    section: library.id, type: shows ? 2 : 1, start: 0, size: limit, sort: Self.shelfSortKey(sort, descending: descending)
                ).items
                perLibrary.append(items.compactMap { Self.shelfItem($0, library: library.name, posterPath: posterPath) })
            }
        }
        return Self.mergedShelf(perLibrary, sort: sort, descending: descending, limit: limit)
    }

    /// The shows with the newest episodes in one library, newest first, from its newest episodes.
    func newestEpisodeShows(library: LibraryInfo, limit: Int, posterPath: (String) -> String?) async throws -> [ShelfItem] {
        var episodes: [PlexLibraryItem] = []
        for page in 0..<Self.shelfEpisodePages {
            let items = try await libraryPage(section: library.id, type: 4, start: page * Self.shelfEpisodePage, size: Self.shelfEpisodePage).items
            episodes += items
            if items.count < Self.shelfEpisodePage || Self.showsFromEpisodes(episodes, library: library.name, posterPath: posterPath).count >= limit { break }
        }
        return Self.showsFromEpisodes(episodes, library: library.name, posterPath: posterPath)
    }

    /// Each show once, at its newest episode, newest first.
    static func showsFromEpisodes(_ episodes: [PlexLibraryItem], library: String, posterPath: (String) -> String?) -> [ShelfItem] {
        var seen: Set<String> = []
        var shows: [ShelfItem] = []
        for episode in episodes.sorted(by: { ($0.addedAt?.value ?? 0) > ($1.addedAt?.value ?? 0) }) {
            guard let show = episode.grandparentRatingKey, !seen.contains(show) else { continue }
            seen.insert(show)
            shows.append(ShelfItem(
                id: show, kind: "show", title: episode.grandparentTitle ?? "Untitled",
                posterPath: (episode.grandparentThumb ?? episode.parentThumb ?? episode.thumb).flatMap(posterPath),
                lastEpisodeAt: episode.addedAt?.value.map { Date(timeIntervalSince1970: TimeInterval($0)) },
                lastSeason: episode.parentIndex?.value, lastEpisode: episode.index?.value,
                libraries: [library]
            ))
        }
        return shows
    }

    static func shelfItem(_ item: PlexLibraryItem, library: String, posterPath: (String) -> String?) -> ShelfItem? {
        guard let key = item.ratingKey else { return nil }
        return ShelfItem(
            id: key, kind: item.type == "show" ? "show" : "movie", title: item.title ?? "Untitled", year: item.year?.value,
            posterPath: item.thumb.flatMap(posterPath),
            addedAt: item.addedAt?.value.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            releaseDate: item.originallyAvailableAt, rating: item.audienceRating?.value,
            libraries: [library]
        )
    }

    /// Libraries' rows as one: interleaved (so a sort Stark can't compare keeps each library's
    /// order), sorted, and each title once (a copy in a second library adds its library name).
    static func mergedShelf(_ rows: [[ShelfItem]], sort: ShelfSort, descending: Bool, limit: Int) -> [ShelfItem] {
        var interleaved: [ShelfItem] = []
        for index in 0..<(rows.map(\.count).max() ?? 0) {
            for row in rows where index < row.count { interleaved.append(row[index]) }
        }
        var order: [String] = []
        var merged: [String: ShelfItem] = [:]
        for item in ShelfItem.ordered(interleaved, by: sort, descending: descending) {
            let key = [item.kind, item.title.lowercased(), item.year.map(String.init) ?? ""].joined(separator: "|")
            if var kept = merged[key] {
                for library in item.libraries ?? [] where !(kept.libraries ?? []).contains(library) {
                    kept.libraries = (kept.libraries ?? []) + [library]
                }
                merged[key] = kept
            } else {
                merged[key] = item
                order.append(key)
            }
        }
        return order.prefix(limit).compactMap { key in
            guard var item = merged[key] else { return nil }
            if (item.libraries?.count ?? 0) < 2 { item.libraries = nil }
            return item
        }
    }
}
