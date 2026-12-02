import Foundation
import StarkCore

/// `GET /status/sessions/history/all`: Plex's own record of finished views. It lists only
/// what was watched to the end, with no duration, player or stream details.
struct PlexHistoryEnvelope: Decodable {
    struct Container: Decodable {
        var totalSize: Lenient<Int>?
        var size: Lenient<Int>?
        var Metadata: [PlexHistoryEntry]?
    }
    var MediaContainer: Container
}

public struct PlexHistoryEntry: Decodable, Sendable {
    public var historyKey: String?
    public var ratingKey: String?
    public var grandparentKey: String?
    public var librarySectionID: Lenient<Int>?
    public var title: String?
    public var grandparentTitle: String?
    public var type: String?
    public var thumb: String?
    public var parentThumb: String?
    public var grandparentThumb: String?
    public var index: Lenient<Int>?
    public var parentIndex: Lenient<Int>?
    public var viewedAt: Lenient<Double>?
    public var accountID: Lenient<Int>?
    public var deviceID: Lenient<Int>?

    /// The show's rating key from `/library/metadata/123`.
    public var seriesID: String? { grandparentKey.map { String($0.split(separator: "/").last ?? "") }.flatMap { $0.isEmpty ? nil : $0 } }
    public var poster: String? { (type == "episode" ? grandparentThumb : nil) ?? (type == "track" ? parentThumb : nil) ?? thumb }
}

/// `GET /accounts`: the accounts that use this server, by the ids its sessions use.
struct PlexAccountsEnvelope: Decodable {
    struct Container: Decodable {
        struct Account: Decodable {
            var id: Lenient<Int>?
            var name: String?
            var thumb: String?
        }
        var Account: [Account]?
    }
    var MediaContainer: Container
}

extension PlexMediaServerClient {
    /// One page of finished views, newest first, and how many there are in all.
    public func watchHistory(start: Int, size: Int = 200) async throws -> (entries: [PlexHistoryEntry], total: Int?) {
        let container = try await get(
            "status/sessions/history/all",
            query: [("sort", "viewedAt:desc"), ("X-Plex-Container-Start", String(start)), ("X-Plex-Container-Size", String(size))],
            as: PlexHistoryEnvelope.self, timeout: .seconds(30)
        ).MediaContainer
        return (container.Metadata ?? [], container.totalSize?.value)
    }

    /// Account names by the server's account id.
    public func accounts() async throws -> [String: String] {
        let accounts = try await get("accounts", query: [], as: PlexAccountsEnvelope.self).MediaContainer.Account ?? []
        var names: [String: String] = [:]
        for account in accounts {
            guard let id = account.id?.value, let name = account.name, !name.isEmpty else { continue }
            names[String(id)] = name
        }
        return names
    }

    /// Each account's avatar on plex.tv, by the server's account id, where the server lists one.
    public func accountThumbs() async throws -> [String: String] {
        let accounts = try await get("accounts", query: [], as: PlexAccountsEnvelope.self).MediaContainer.Account ?? []
        var thumbs: [String: String] = [:]
        for account in accounts {
            guard let id = account.id?.value, let thumb = account.thumb, thumb.hasPrefix("https://") else { continue }
            thumbs[String(id)] = thumb
        }
        return thumbs
    }

    /// Library names by section id.
    public func librarySections() async throws -> [String: String] {
        let sections = try await get("library/sections", query: [], as: PlexSectionsEnvelope.self).MediaContainer.Directory ?? []
        var names: [String: String] = [:]
        for section in sections {
            if let key = section.key, let title = section.title { names[key] = title }
        }
        return names
    }
}

/// A person the Plex account shares with, from plex.tv.
public struct PlexFriend: Decodable, Sendable {
    public var id: Int
    public var uuid: String?
    public var title: String?
    public var username: String?
    public var email: String?
    /// The person's plex.tv avatar.
    public var thumb: String?
}

/// A member of the account's Plex Home, from plex.tv. Managed users are only here, not among friends.
public struct PlexHomeUser: Decodable, Sendable {
    public var id: Int
    public var uuid: String?
    public var title: String?
    public var thumb: String?
    /// The profile has a Plex Home PIN.
    public var `protected`: Bool?
    /// The Home's admin (the owner).
    public var admin: Bool?
}

extension PlexTVClient {
    /// The members of the account's Plex Home, the owner included. Empty without a Plex Home.
    public func homeUsers(token: String) async throws -> [PlexHomeUser] {
        let response = try await transport.send(HTTPRequestData(
            url: Self.plexTV.appending(path: "api/v2/home/users"),
            headers: identity.headers(token: token)
        ))
        if response.status == 404 { return [] }
        try ServerClientError.check(response)
        struct Home: Decodable { var users: [PlexHomeUser]? }
        if let home = try? JSONDecoder().decodeBody(Home.self, from: response), let users = home.users { return users }
        return (try? JSONDecoder().decodeBody([PlexHomeUser].self, from: response)) ?? []
    }

    /// Switches to a Plex Home member, as Plex's own profile switcher does, and returns that
    /// member's plex.tv token. `pin` is their Plex Home PIN when the profile has one; a wrong or
    /// missing PIN is refused by plex.tv (401 or 403).
    public func switchHomeUser(_ user: PlexHomeUser, pin: String?, token: String) async throws -> String {
        func url(_ path: String) -> URL {
            var components = URLComponents(url: Self.plexTV.appending(path: path), resolvingAgainstBaseURL: false)!
            if let pin, !pin.isEmpty { components.queryItems = [URLQueryItem(name: "pin", value: pin)] }
            return components.url!
        }
        struct Switched: Decodable { var authToken: String?; var authenticationToken: String? }
        if let uuid = user.uuid {
            let response = try await transport.send(HTTPRequestData(
                method: "POST", url: url("api/v2/home/users/\(uuid)/switch"), headers: identity.headers(token: token)
            ))
            if response.status != 404 {
                try ServerClientError.check(response)
                let body = try JSONDecoder().decodeBody(Switched.self, from: response)
                if let found = body.authToken ?? body.authenticationToken { return found }
            }
        }
        // The older endpoint, by numeric id; it answers in XML.
        let response = try await transport.send(HTTPRequestData(
            method: "POST", url: url("api/home/users/\(user.id)/switch"), headers: identity.headers(token: token)
        ))
        try ServerClientError.check(response)
        if let body = try? JSONDecoder().decodeBody(Switched.self, from: response), let found = body.authToken ?? body.authenticationToken {
            return found
        }
        let xml = try PlexXML.parse(response.body)
        guard let found = ([xml] + xml.descendants("user")).compactMap({ $0.attributes["authenticationToken"] ?? $0.attributes["authToken"] }).first else {
            throw ServerClientError.invalidResponse("plex.tv switched profiles but sent no token")
        }
        return found
    }

    /// The people this account shares its servers with. Their ids match the server's account ids.
    public func friends(token: String) async throws -> [PlexFriend] {
        let response = try await transport.send(HTTPRequestData(
            url: Self.plexTV.appending(path: "api/v2/friends"),
            headers: identity.headers(token: token)
        ))
        try ServerClientError.check(response)
        return try JSONDecoder().decodeBody([PlexFriend].self, from: response)
    }
}
