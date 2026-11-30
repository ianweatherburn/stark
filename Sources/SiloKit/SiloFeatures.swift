import Foundation
import StarkCore

/// `GET /api/v2/libraries`.
struct SiloLibraryList: Decodable {
    struct Library: Decodable {
        var id: String
        var name: String?
        var type: String?
        var enabled: Bool?
        var sort_order: Int?
    }
    var items: [Library]
}

/// `GET /api/v2/admin/catalog/items`: the movies, series and episodes in enabled libraries, with their files.
struct SiloAdminItems: Decodable {
    struct Item: Decodable {
        struct Version: Decodable {
            var file_size: Int64?
            var library_id: String?
        }
        var content_id: String?
        var type: String?
        var added_at: String?
        var versions: [Version]?
    }
    var items: [Item]
    var page: SiloHistoryPage.Page?
}

/// `GET /api/v2/catalog`: one page of cards.
struct SiloCatalogCards: Decodable {
    struct Card: Decodable {
        var content_id: String?
        var type: String?
        var title: String?
        var series_title: String?
        var season_number: Int?
        var episode_number: Int?
        var year: Int?
        var added_at: String?
        var poster_url: String?
        var series_poster_url: String?
        var backdrop_url: String?
        var series_backdrop_url: String?
    }
    var items: [Card]
}

extension SiloClient {
    /// The server's movie and TV libraries, in Silo's own order. Books, podcasts and manga are left out.
    public func libraries() async throws -> [LibraryInfo] {
        Self.libraries(try await get("api/v2/libraries", as: SiloLibraryList.self).items)
    }

    static func libraries(_ items: [SiloLibraryList.Library]) -> [LibraryInfo] {
        items
            .filter { $0.enabled != false }
            .sorted { ($0.sort_order ?? .max) < ($1.sort_order ?? .max) }
            .compactMap { library in
                let kind: String
                switch library.type {
                case "movies": kind = "movie"
                case "series": kind = "show"
                case "mixed": kind = "mixed"
                default: return nil
                }
                return LibraryInfo(id: library.id, name: library.name ?? "Library", kind: kind)
            }
    }

    /// Counts a library's movies, series and episodes, adds up its file sizes and finds its
    /// oldest item, 200 items a request.
    public func libraryFacts(_ library: LibraryInfo) async throws -> LibraryFacts {
        guard Self.isSafeID(library.id) else { throw ServerClientError.notFound }
        var facts = LibraryFacts()
        var movies = 0, shows = 0, episodes = 0
        var size: Int64 = 0
        var newest: (id: String, at: Date)?
        var cursor: String?
        var pages = 0
        repeat {
            var query = [("library_id", library.id), ("limit", "200")]
            if let cursor { query.append(("cursor", cursor)) }
            let page = try await get("api/v2/admin/catalog/items", query: query, as: SiloAdminItems.self)
            for item in page.items {
                switch item.type {
                case "movie": movies += 1
                case "series": shows += 1
                case "episode": episodes += 1
                default: continue
                }
                size += (item.versions ?? []).filter { $0.library_id == nil || $0.library_id == library.id }.reduce(0) { $0 + ($1.file_size ?? 0) }
                guard let added = item.added_at.flatMap(Self.parseDate) else { continue }
                if facts.oldestAddedAt.map({ added < $0 }) ?? true { facts.oldestAddedAt = added }
                if item.type != "episode", let id = item.content_id, newest.map({ added > $0.at }) ?? true { newest = (id, added) }
            }
            cursor = page.page?.has_more == true ? page.page?.next_cursor : nil
            pages += 1
        } while cursor != nil && pages < 5000
        if library.kind != "show" { facts.movies = movies }
        if library.kind != "movie" {
            facts.shows = shows
            facts.episodes = episodes
        }
        facts.sizeBytes = size
        facts.backdropItem = newest?.id
        return facts
    }

    /// The newest movies and episodes, from Silo's catalog sorted by date added. Unlike Silo's
    /// own Recently Added, this keeps titles someone has already watched.
    public func recentlyAdded(movies: Bool, episodes: Bool, limit: Int, posterPath: (String) -> String?) async throws -> [AddedItem] {
        var cards: [SiloCatalogCards.Card] = []
        for (wanted, type) in [(movies, "movie"), (episodes, "episode")] where wanted {
            cards += try await get(
                "api/v2/catalog", query: [("type", type), ("sort", "-added_at"), ("limit", String(limit)), ("skip_total", "true")], as: SiloCatalogCards.self
            ).items
        }
        return Self.added(cards, limit: limit, posterPath: posterPath)
    }

    static func added(_ cards: [SiloCatalogCards.Card], limit: Int, posterPath: (String) -> String?) -> [AddedItem] {
        cards
            .map { ($0, $0.added_at.flatMap(parseDate)) }
            .sorted { ($0.1 ?? .distantPast) > ($1.1 ?? .distantPast) }
            .prefix(limit)
            .compactMap { card, added in
                guard let id = card.content_id, card.type == "movie" || card.type == "episode" else { return nil }
                let episode = card.type == "episode"
                return AddedItem(
                    id: id, kind: card.type ?? "movie", title: card.title ?? "Untitled",
                    show: episode ? card.series_title : nil, season: episode ? card.season_number : nil, episode: episode ? card.episode_number : nil,
                    year: card.year,
                    posterPath: ((episode ? card.series_poster_url : nil) ?? card.poster_url).flatMap { proxied($0, posterPath) },
                    backdropPath: ((episode ? card.series_backdrop_url : nil) ?? card.backdrop_url).flatMap { proxied($0, posterPath) },
                    addedAt: added
                )
            }
    }

    /// Movies and episodes played since `since` (all of them when nil), from Silo's playback
    /// history. Plays under two minutes that didn't finish are left out.
    public func historyPlays(since: Date?) async throws -> [HistoryPlay] {
        var plays: [HistoryPlay] = []
        var cursor: String?
        var pages = 0
        repeat {
            let page = try await playbackHistory(endedAfter: since, cursor: cursor)
            plays += page.items.compactMap(Self.play)
            cursor = page.page?.has_more == true ? page.page?.next_cursor : nil
            pages += 1
        } while cursor != nil && pages < 5000
        return plays
    }

    static func play(_ entry: SiloHistoryEntry) -> HistoryPlay? {
        guard let at = entry.startedAt ?? entry.endedAt, let item = entry.media_item_id else { return nil }
        let seconds = entry.played_seconds
        guard entry.completed == true || (seconds ?? 0) >= 120 else { return nil }
        let user = entry.user_id ?? entry.username ?? "unknown"
        switch entry.media_type {
        case "movie":
            return HistoryPlay(at: at, isMovie: true, itemID: item, groupKey: item, title: entry.media_title ?? "Untitled",
                               userID: user, userName: entry.username, seconds: seconds)
        case "episode":
            let show = entry.series_title ?? entry.media_title ?? "Untitled"
            return HistoryPlay(at: at, isMovie: false, itemID: item, groupKey: show, title: show, userID: user, userName: entry.username, seconds: seconds)
        default:
            return nil
        }
    }
}
