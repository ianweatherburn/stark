import Foundation
import Hummingbird
import HTTPTypes
import SQLiteNIO
import StarkCore

// Other people using Stark.
//
// A Stark user is a person from the Users page: the people behind the accounts on your Plex and
// Silo servers. Nobody but the owner may sign in until an admin allows them. They sign in with
// Plex or Silo (never a Stark password), see only the servers their accounts reach, and see only
// their own Now Playing, History, Users and Events. Admin-only functions are grouped into
// permissions; an admin can open each group to everyone in Settings.
//
// The owner is the account made at setup. It isn't a person row, so it keeps working exactly as
// before, and is always an admin.

/// Who a request is from.
struct Principal: Sendable, Equatable {
    /// The person on the Users page; nil for the owner.
    var personID: Int?
    var admin: Bool
    var name: String

    var isOwner: Bool { personID == nil }

    static func owner(_ name: String) -> Principal { Principal(personID: nil, admin: true, name: name) }
}

/// Functions only admins may use, unless an admin opens them to everyone. Stark's own settings
/// (servers, Apprise, alerts, webhooks, Stark users) are always admin-only and aren't listed.
enum Permission: String, Codable, Sendable, CaseIterable {
    case streamControl = "stream_control"
    case userManagement = "user_management"
    case serverManagement = "server_management"
    case metadata
    case collections
    case monitoring
    case everyoneHistory = "everyone_history"
    case everyoneStreams = "everyone_streams"
    case everyoneStats = "everyone_stats"
    case everyoneEvents = "everyone_events"
    case serverDetails = "server_details"

    /// Information to look at, or something that changes a server or a person's access.
    var seeOnly: Bool {
        switch self {
        case .monitoring, .everyoneHistory, .everyoneStreams, .everyoneStats, .everyoneEvents, .serverDetails: true
        default: false
        }
    }

    var label: String {
        switch self {
        case .streamControl: "Stream control"
        case .userManagement: "User management"
        case .serverManagement: "Server management"
        case .metadata: "Metadata"
        case .collections: "Collections"
        case .monitoring: "Server logs"
        case .everyoneHistory: "Everyone's history"
        case .everyoneStreams: "Everyone's Now Playing"
        case .everyoneStats: "Everyone's statistics"
        case .everyoneEvents: "Everyone's events"
        case .serverDetails: "Server details"
        }
    }

    var help: String {
        switch self {
        case .streamControl: "Stop or pause anyone's stream and send a message to a player."
        case .userManagement: "Invite people, change or remove their access to a server, and link, rename or hide people on the Users page."
        case .serverManagement: "Scans, refreshes, scheduled tasks, emptying the trash, optimizing, and signing devices out."
        case .metadata: "Fix a match, change artwork, refresh or analyze a title."
        case .collections: "Add titles to collections, take them out and make new collections. Collections are shared by everyone on the server."
        case .monitoring: "Each server's own log on the Logs page, and downloading Plex's log files."
        case .everyoneHistory: "See everyone's plays in History, not only your own, on the servers your account reaches."
        case .everyoneStreams: "See everyone's streams on Now Playing, not only your own, on the servers your account reaches. Stopping or pausing them is Stream control."
        case .everyoneStats: "See everyone's statistics in Insights, every person's page, and everyone on the Users page, on the servers your account reaches."
        case .everyoneEvents: "See every event on the Events page (everyone's streams, ratings, server health, updates), not only your own."
        case .serverDetails: "See each server's background activity, scheduled tasks, signed-in devices and conversions on the Servers page. Running, cancelling or signing out is Server management."
        }
    }
}

/// What a request needs.
enum Requirement: Sendable, Equatable {
    case anyone
    case admin
    /// The owner account itself (its password).
    case owner
    case permission(Permission)
}

/// Which function each API path belongs to. Anything that changes something and isn't listed is
/// admin-only, so a new route is safe until it's classified.
enum AccessRules {
    static func requirement(method: HTTPRequest.Method, path: String) -> Requirement {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.first == "api" else { return .anyone }
        let c = Array(parts.dropFirst())
        let reading = method == .get || method == .head
        let fallback: Requirement = reading ? .anyone : .admin
        func at(_ index: Int) -> String? { index < c.count ? c[index] : nil }

        switch at(0) {
        case "auth":
            switch at(1) {
            case "password": return .owner
            case "logout", "pin", "switch", "plex-home": return .anyone
            default: return fallback
            }
        case "settings":
            return reading && at(1) == "links" ? .anyone : .admin
        case "stark", "plex", "silo":
            return .admin
        case "manage":
            return .permission(.userManagement)
        case "updates":
            return reading ? .anyone : .admin
        case "events":
            return reading ? .anyone : .admin
        case "features":
            if at(2) == "libraries", at(3) == "count", method == .post { return .anyone }
            return fallback
        case "stats":
            if at(1) == "accounts" { return .permission(.userManagement) }
            if at(1) == "people", !reading { return .permission(.userManagement) }
            return fallback
        case "servers":
            guard at(1) != nil else { return fallback }
            switch at(2) {
            case nil: return reading ? .anyone : .admin
            case "refresh", "lists", "people", "poster": return .anyone
            case "address", "name", "silo": return .admin
            case "sessions": return .permission(.streamControl)
            case "activity", "tasks", "devices", "conversions": return reading ? .permission(.serverDetails) : .permission(.serverManagement)
            case "maintenance", "libraries": return .permission(.serverManagement)
            // Server health (CPU, memory, network, disks) is for everyone: one shared sampler
            // reads each server, however many people look.
            case "resources": return reading ? .anyone : .admin
            case "logs": return .permission(.monitoring)
            case "live": return .anyone
            case "artwork": return .permission(.metadata)
            case "items":
                switch at(4) {
                case nil, "rating", "parents", "favorite": return .anyone
                case "collections": return .permission(.collections)
                case "refresh", "analyze", "artwork", "match": return .permission(.metadata)
                default: return fallback
                }
            default: return fallback
            }
        default:
            return fallback
        }
    }

    /// The server a path or query names, so a user can be kept to their own servers.
    static func serverIDs(path: String, query: String?) -> [String] {
        let c = path.split(separator: "/").map(String.init).dropFirst()
        var found: [String] = []
        let parts = Array(c)
        if parts.count >= 2, ["servers", "features", "manage"].contains(parts[0]) { found.append(parts[1]) }
        if parts.count >= 3, parts[0] == "stats", parts[1] == "poster" { found.append(parts[2]) }
        if let query, let items = URLComponents(string: "?" + query)?.queryItems {
            for item in items where item.name == "server" {
                if let value = item.value, !value.isEmpty, value != "all", value != "plex", value != "silo" { found.append(value) }
            }
        }
        return found
    }
}

/// One row on Settings > Stark users.
struct StarkUserRow: Codable, Sendable {
    struct Account: Codable, Sendable {
        var serverID: String
        var serverName: String
        var kind: String
        var name: String?
    }
    var personID: Int
    var name: String
    var accounts: [Account]
    var allowed: Bool
    var admin: Bool
    var hasPin: Bool
    /// True for the person behind a server's owner account: they're you, so they sign in as the owner.
    var isOwner: Bool
}

struct StarkUsersResponse: ResponseCodable {
    var users: [StarkUserRow]
    var permissions: [PermissionSetting]
    var ownerHasPin: Bool
}

struct PermissionSetting: Codable, Sendable {
    var id: String
    var label: String
    var help: String
    /// True when everyone may use it, not only admins.
    var everyone: Bool
    /// Information to look at, listed under "What people can see".
    var see: Bool
}

struct StarkUserAccessRequest: Decodable {
    var allowed: Bool
    var admin: Bool
}

struct PermissionsRequest: Decodable {
    var everyone: [String: Bool]
}

struct PinRequest: Decodable {
    /// 4 to 8 digits; empty removes it.
    var pin: String
    /// The owner confirms with the password.
    var password: String?
}

/// Stark users, their sign-in tokens and which servers they reach.
actor StarkUserStore {
    let database: Database
    let secrets: SecretBox

    static let permissionsKey = "stark.permissions"
    static let ownerPinKey = "stark.owner_pin"

    private var cachedOthers: Bool?
    private var cachedPermissions: Set<Permission>?
    private var serversCache: [Int: (ids: Set<String>, at: Date)] = [:]
    private var accountsCache: [Int: (keys: Set<AccountKey>, at: Date)] = [:]

    struct AccountKey: Hashable, Sendable {
        var serverID: String
        var externalID: String
    }

    init(database: Database, secrets: SecretBox) {
        self.database = database
        self.secrets = secrets
    }

    // MARK: Who

    /// The person as a principal, or nil when they may not use Stark.
    func principal(personID: Int) async throws -> Principal? {
        guard let row = try await database.query(
            """
            SELECT u.allowed, u.admin, COALESCE(NULLIF(p.alias, ''), p.name) AS name FROM stark_users u
            JOIN watch_people p ON p.id = u.person_id WHERE u.person_id = ?
            """, [.integer(personID)]
        ).first, row.column("allowed")?.integer == 1 else { return nil }
        return Principal(personID: personID, admin: row.column("admin")?.integer == 1, name: row.column("name")?.string ?? "Someone")
    }

    /// True once anyone besides the owner may sign in. Until then a local-network device is the
    /// owner, as before.
    func hasOtherUsers() async -> Bool {
        if let cachedOthers { return cachedOthers }
        let count = (try? await database.query("SELECT COUNT(*) AS n FROM stark_users WHERE allowed = 1").first?.column("n")?.integer) ?? 0
        cachedOthers = count > 0
        return count > 0
    }

    /// The person whose account on a server has this id.
    func person(serverID: String, externalID: String) async throws -> Int? {
        try await database.query(
            "SELECT person_id FROM watch_accounts WHERE server_id = ? AND external_id = ?", [.text(serverID), .text(externalID)]
        ).first?.column("person_id")?.integer
    }

    /// People with an account with this id on any server of a kind (a plex.tv account id is the
    /// same on every Plex server).
    func people(kind: ServerKind, externalID: String) async throws -> [Int] {
        try await database.query(
            """
            SELECT DISTINCT a.person_id FROM watch_accounts a JOIN servers s ON s.id = a.server_id
            WHERE s.kind = ? AND a.external_id = ?
            """, [.text(kind.rawValue), .text(externalID)]
        ).compactMap { $0.column("person_id")?.integer }
    }

    // MARK: Reach

    /// The servers a person reaches: those they have an account on, and those their sign-in listed.
    func servers(personID: Int, now: Date = Date()) async -> Set<String> {
        if let cached = serversCache[personID], now.timeIntervalSince(cached.at) < 60 { return cached.ids }
        let rows = (try? await database.query(
            """
            SELECT server_id FROM watch_accounts WHERE person_id = ?
            UNION SELECT server_id FROM user_servers WHERE person_id = ?
            """, [.integer(personID), .integer(personID)]
        )) ?? []
        let ids = Set(rows.compactMap { $0.column("server_id")?.string })
        serversCache[personID] = (ids, now)
        return ids
    }

    func addServers(personID: Int, _ ids: Set<String>) async throws {
        for id in ids {
            try await database.query("INSERT OR IGNORE INTO user_servers (person_id, server_id) VALUES (?, ?)", [.integer(personID), .text(id)])
        }
        serversCache[personID] = nil
    }

    /// The person's accounts, for keeping Now Playing to their own streams.
    func accounts(personID: Int, now: Date = Date()) async -> Set<AccountKey> {
        if let cached = accountsCache[personID], now.timeIntervalSince(cached.at) < 60 { return cached.keys }
        let rows = (try? await database.query(
            "SELECT server_id, external_id FROM watch_accounts WHERE person_id = ?", [.integer(personID)]
        )) ?? []
        let keys = Set(rows.compactMap { row -> AccountKey? in
            guard let server = row.column("server_id")?.string, let external = row.column("external_id")?.string else { return nil }
            return AccountKey(serverID: server, externalID: external)
        })
        accountsCache[personID] = (keys, now)
        return keys
    }

    /// The person's watch account on one server.
    func accountID(personID: Int, serverID: String) async throws -> Int? {
        try await database.query(
            "SELECT id FROM watch_accounts WHERE person_id = ? AND server_id = ? ORDER BY id LIMIT 1", [.integer(personID), .text(serverID)]
        ).first?.column("id")?.integer
    }

    // MARK: Admin

    func list(serverNames: [String: String]) async throws -> [StarkUserRow] {
        let ownerIDs = Set(try await ownerAccountIDs())
        let rows = try await database.query(
            """
            SELECT p.id AS person_id, COALESCE(NULLIF(p.alias, ''), p.name) AS name, a.id AS account_id, a.server_id, a.name AS account_name,
                s.kind, COALESCE(u.allowed, 0) AS allowed, COALESCE(u.admin, 0) AS admin,
                u.pin_hash IS NOT NULL AS has_pin
            FROM watch_people p
            JOIN watch_accounts a ON a.person_id = p.id
            JOIN servers s ON s.id = a.server_id
            LEFT JOIN stark_users u ON u.person_id = p.id
            ORDER BY name COLLATE NOCASE, p.id
            """
        )
        var order: [Int] = []
        var users: [Int: StarkUserRow] = [:]
        for row in rows {
            guard let person = row.column("person_id")?.integer, let server = row.column("server_id")?.string else { continue }
            if users[person] == nil {
                order.append(person)
                users[person] = StarkUserRow(
                    personID: person, name: row.column("name")?.string ?? "Someone", accounts: [],
                    allowed: row.column("allowed")?.integer == 1, admin: row.column("admin")?.integer == 1,
                    hasPin: row.column("has_pin")?.integer == 1, isOwner: false
                )
            }
            if let account = row.column("account_id")?.integer, ownerIDs.contains(account) { users[person]?.isOwner = true }
            users[person]?.accounts.append(.init(
                serverID: server, serverName: serverNames[server] ?? server,
                kind: row.column("kind")?.string ?? "", name: row.column("account_name")?.string
            ))
        }
        return order.compactMap { users[$0] }
    }

    /// The watch accounts behind each server's owner (Plex account 1, the Silo key's owner).
    func ownerAccountIDs() async throws -> [Int] {
        let rows = try await database.query(
            """
            SELECT a.id FROM watch_accounts a JOIN servers s ON s.id = a.server_id
            WHERE (s.kind = 'plex' AND a.external_id = '1')
               OR (s.kind = 'silo' AND a.external_id = (SELECT value FROM settings WHERE key = 'watch.' || s.id || '.owner'))
            """
        )
        return rows.compactMap { $0.column("id")?.integer }
    }

    /// The person the owner's own Plex or Silo account belongs to, for the owner's picture.
    func ownerPersonID() async throws -> Int? {
        guard let account = try await ownerAccountIDs().min() else { return nil }
        return try await database.query("SELECT person_id FROM watch_accounts WHERE id = ?", [.integer(account)]).first?.column("person_id")?.integer
    }

    func setAccess(personID: Int, allowed: Bool, admin: Bool, now: Date = Date()) async throws {
        guard try await database.query("SELECT id FROM watch_people WHERE id = ?", [.integer(personID)]).first != nil else {
            throw HTTPError(.notFound, message: "That person isn't on the Users page.")
        }
        try await database.query(
            """
            INSERT INTO stark_users (person_id, allowed, admin, updated_at) VALUES (?, ?, ?, ?)
            ON CONFLICT(person_id) DO UPDATE SET allowed = excluded.allowed, admin = excluded.admin, updated_at = excluded.updated_at
            """,
            [.integer(personID), .integer(allowed ? 1 : 0), .integer(allowed && admin ? 1 : 0), .float(now.timeIntervalSince1970)]
        )
        if !allowed {
            try await database.query("DELETE FROM sessions WHERE person_id = ?", [.integer(personID)])
            try await database.query("DELETE FROM user_credentials WHERE person_id = ?", [.integer(personID)])
        }
        cachedOthers = nil
    }

    // MARK: Permissions

    /// The permissions open to everyone. All are admin-only until an admin opens them.
    func openPermissions() async -> Set<Permission> {
        if let cachedPermissions { return cachedPermissions }
        var open = Set<Permission>()
        if let raw = try? await database.query("SELECT value FROM settings WHERE key = ?", [.text(Self.permissionsKey)]).first?.column("value")?.string,
           let decoded = try? JSONDecoder().decode([String].self, from: Data(raw.utf8)) {
            open = Set(decoded.compactMap(Permission.init(rawValue:)))
        }
        cachedPermissions = open
        return open
    }

    func setOpen(_ changes: [String: Bool]) async throws -> Set<Permission> {
        var open = await openPermissions()
        for (key, everyone) in changes {
            guard let permission = Permission(rawValue: key) else { throw HTTPError(.badRequest, message: "Stark has no permission called \(key).") }
            if everyone { open.insert(permission) } else { open.remove(permission) }
        }
        let json = String(decoding: try JSONEncoder().encode(open.map(\.rawValue).sorted()), as: UTF8.self)
        try await database.query(
            "INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", [.text(Self.permissionsKey), .text(json)]
        )
        cachedPermissions = open
        return open
    }

    func allows(_ principal: Principal, _ requirement: Requirement) async -> Bool {
        switch requirement {
        case .anyone: true
        case .owner: principal.isOwner
        case .admin: principal.admin
        case .permission(let permission): principal.admin ? true : await openPermissions().contains(permission)
        }
    }

    // MARK: PINs

    static func validPIN(_ pin: String) -> Bool {
        (4...8).contains(pin.count) && pin.allSatisfy { $0.isASCII && $0.isNumber }
    }

    func setPIN(personID: Int?, pin: String?) async throws {
        var hash: String?
        if let pin { hash = try await PasswordHasher.hash(pin) }
        if let personID {
            try await database.query("UPDATE stark_users SET pin_hash = ? WHERE person_id = ?", [hash.map { .text($0) } ?? .null, .integer(personID)])
        } else if let hash {
            try await database.query(
                "INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", [.text(Self.ownerPinKey), .text(hash)]
            )
        } else {
            try await database.query("DELETE FROM settings WHERE key = ?", [.text(Self.ownerPinKey)])
        }
    }

    func pinHash(personID: Int?) async throws -> String? {
        if let personID {
            return try await database.query("SELECT pin_hash FROM stark_users WHERE person_id = ?", [.integer(personID)]).first?.column("pin_hash")?.string
        }
        return try await database.query("SELECT value FROM settings WHERE key = ?", [.text(Self.ownerPinKey)]).first?.column("value")?.string
    }

    // MARK: Tokens

    /// A person's own sign-in for one scope: `plex.tv`, or a Silo server's id.
    func credential<T: Decodable>(_ type: T.Type, personID: Int, scope: String) async throws -> T? {
        guard let sealed = try await database.query(
            "SELECT sealed FROM user_credentials WHERE person_id = ? AND scope = ?", [.integer(personID), .text(scope)]
        ).first?.column("sealed")?.string else { return nil }
        return try secrets.open(json: type, from: sealed)
    }

    func storeCredential<T: Encodable>(_ value: T, personID: Int, scope: String, now: Date = Date()) async throws {
        try await database.query(
            """
            INSERT INTO user_credentials (person_id, scope, sealed, updated_at) VALUES (?, ?, ?, ?)
            ON CONFLICT(person_id, scope) DO UPDATE SET sealed = excluded.sealed, updated_at = excluded.updated_at
            """,
            [.integer(personID), .text(scope), .text(try secrets.seal(json: value)), .float(now.timeIntervalSince1970)]
        )
    }

    func forget(serverID: String) {
        serversCache.removeAll()
        accountsCache.removeAll()
    }
}

/// A Plex user's own plex.tv token, kept to act as them (ratings, Watchlist).
struct UserPlexCredential: Codable, Sendable {
    var token: String
    var accountID: Int
}

/// A Silo user's own sign-in on one server, kept to act as them (ratings, Favorites).
struct UserSiloCredential: Codable, Sendable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var accountID: String
    var profileID: String?
}
