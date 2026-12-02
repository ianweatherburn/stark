import Foundation
import Hummingbird

/// Which outside links Media details shows. Stored in Stark's settings, so every device sees the
/// same choice. Links are plain addresses built in the browser; showing them costs the servers
/// nothing.
public struct LinkSettings: Codable, Sendable, Equatable, ResponseEncodable {
    public var imdb: Bool
    public var tmdb: Bool
    public var tvdb: Bool
    public var rottenTomatoes: Bool
    /// Open in Plex or Silo.
    public var openInServer: Bool

    public init(imdb: Bool = true, tmdb: Bool = true, tvdb: Bool = true, rottenTomatoes: Bool = true, openInServer: Bool = true) {
        self.imdb = imdb
        self.tmdb = tmdb
        self.tvdb = tvdb
        self.rottenTomatoes = rottenTomatoes
        self.openInServer = openInServer
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        imdb = try container.decodeIfPresent(Bool.self, forKey: .imdb) ?? true
        tmdb = try container.decodeIfPresent(Bool.self, forKey: .tmdb) ?? true
        tvdb = try container.decodeIfPresent(Bool.self, forKey: .tvdb) ?? true
        rottenTomatoes = try container.decodeIfPresent(Bool.self, forKey: .rottenTomatoes) ?? true
        openInServer = try container.decodeIfPresent(Bool.self, forKey: .openInServer) ?? true
    }

    static let key = "links.settings"

    static func load(_ database: Database) async -> LinkSettings {
        guard let raw = try? await database.query("SELECT value FROM settings WHERE key = ?", [.text(key)]).first?.column("value")?.string,
              let settings = try? JSONDecoder().decode(LinkSettings.self, from: Data(raw.utf8)) else { return LinkSettings() }
        return settings
    }

    func save(_ database: Database) async throws {
        let json = String(decoding: try JSONEncoder().encode(self), as: UTF8.self)
        try await database.query(
            "INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", [.text(Self.key), .text(json)]
        )
    }
}

func addLinkSettingsRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    group.get("settings/links") { _, _ -> LinkSettings in
        await LinkSettings.load(services.database)
    }

    group.put("settings/links") { request, context -> LinkSettings in
        let settings = try await request.decode(as: LinkSettings.self, context: context)
        try await settings.save(services.database)
        let shown = [("IMDb", settings.imdb), ("TMDb", settings.tmdb), ("TVDB", settings.tvdb), ("Rotten Tomatoes", settings.rottenTomatoes), ("Open in", settings.openInServer)]
            .filter(\.1).map(\.0).joined(separator: ", ")
        await services.audit.record("links.settings", detail: shown.isEmpty ? "none" : shown, ip: context.clientIP)
        return settings
    }
}
