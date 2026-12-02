import Foundation
import Logging
import PlexKit
import ServiceLifecycle
import SiloKit
import SQLiteNIO
import StarkCore

/// Every play on every server, kept forever for watch statistics.
///
/// Where the plays come from, without extra load on Plex or Silo:
/// - Live: each Now Playing check (`ActivityMonitor`) passes its sessions here. With the Plex
///   websocket and Silo events socket open, those checks happen on each change and otherwise
///   every 30 seconds while something plays and every 60 seconds when nothing does.
/// - Silo: its own playback history, which measures watch time exactly. Stark imports all of it
///   once, then reads only new entries a little after a stream ends, and every 30 minutes.
/// - Plex: its own history lists only finished views, with no duration or player. Stark imports
///   the views from before it started recording, once.
actor WatchHistory {
    let database: Database
    let servers: ServerManager
    let statusBoard: StatusBoard
    let logger: Logger

    /// A play being followed live.
    struct Tracker {
        var playID: Int
        var lastSeen: Date
        var position: Double?
        var state: NowPlayingSession.State
        /// The title being played. Some apps keep one session id for every title they play.
        var itemID: String?
    }

    private var trackers: [String: [String: Tracker]] = [:]
    /// Servers whose first live check since Stark started has run.
    private var seen: Set<String> = []
    private var syncing: Set<String> = []
    private var lastSync: [String: Date] = [:]
    private var lastAccountSync: [String: Date] = [:]
    private var pendingSync: [String: Date] = [:]

    static let syncInterval: TimeInterval = 30 * 60
    static let accountSyncInterval: TimeInterval = 6 * 60 * 60
    /// Silo writes a play to its history a little after the stream ends.
    static let afterEndDelay: TimeInterval = 90
    /// A gap longer than this between checks isn't counted as watched or paused time.
    static let maxStep: TimeInterval = 180
    /// Watched this far through counts as finished, as Plex does.
    static let completedFraction = 0.9

    init(database: Database, servers: ServerManager, statusBoard: StatusBoard, logger: Logger) {
        self.database = database
        self.servers = servers
        self.statusBoard = statusBoard
        self.logger = logger
    }

    // MARK: Live

    /// Records what a Now Playing check found on one server.
    func observe(server: ServerStatus, sessions: [NowPlayingSession], now: Date = Date()) async {
        do {
            if !seen.contains(server.id) {
                seen.insert(server.id)
                try await resumeTrackers(serverID: server.id, now: now)
                if try await setting("watch.\(server.id).since") == nil {
                    try await setSetting("watch.\(server.id).since", String(now.timeIntervalSince1970))
                }
            }
            var current = trackers[server.id] ?? [:]
            var present: Set<String> = []
            for session in sessions {
                let key = Self.sessionKey(session)
                present.insert(key)
                if let tracker = current[key], let item = session.mediaID, let before = tracker.itemID, item != before {
                    // Same session id, new title (autoplay, or an app that reuses its id): a new play.
                    try await finishLive(tracker.playID, endedAt: now)
                    let id = try await startLive(server: server, session: session, now: now)
                    current[key] = Tracker(playID: id, lastSeen: now, position: session.positionSeconds, state: session.state, itemID: item)
                } else if var tracker = current[key] {
                    let step = min(now.timeIntervalSince(tracker.lastSeen), Self.maxStep)
                    var watched = 0.0, paused = 0.0
                    if tracker.state == .paused {
                        paused = step
                    } else if let before = tracker.position, let after = session.positionSeconds {
                        // A jump further than playback could go is a seek, not watching.
                        let advance = after - before
                        watched = advance > 0 && advance <= step * 2 + 15 ? min(step, advance) : 0
                    } else {
                        watched = step
                    }
                    try await updateLive(tracker.playID, session: session, watched: watched, paused: paused, now: now)
                    tracker.lastSeen = now
                    tracker.position = session.positionSeconds ?? tracker.position
                    tracker.state = session.state
                    tracker.itemID = session.mediaID ?? tracker.itemID
                    current[key] = tracker
                } else {
                    let id = try await startLive(server: server, session: session, now: now)
                    current[key] = Tracker(playID: id, lastSeen: now, position: session.positionSeconds, state: session.state, itemID: session.mediaID)
                }
            }
            var ended = false
            for (key, tracker) in current where !present.contains(key) {
                try await finishLive(tracker.playID, endedAt: tracker.lastSeen)
                current[key] = nil
                ended = true
            }
            trackers[server.id] = current
            try await recordMinute(serverID: server.id, sessions: sessions, now: now)
            if ended, server.kind == .silo {
                pendingSync[server.id] = now.addingTimeInterval(Self.afterEndDelay)
            }
        } catch {
            logger.error("Couldn't record plays for \(server.name): \(error)")
        }
    }

    /// The key a play is stored under: the server's own session id.
    static func sessionKey(_ session: NowPlayingSession) -> String {
        let prefix = "\(session.serverID):"
        return session.id.hasPrefix(prefix) ? String(session.id.dropFirst(prefix.count)) : session.id
    }

    /// After a restart, picks up plays that were still active, and closes them if they ended.
    private func resumeTrackers(serverID: String, now: Date) async throws {
        let rows = try await database.query(
            "SELECT id, session_key, updated_at, position_seconds, item_id FROM plays WHERE server_id = ? AND status = 'active'", [.text(serverID)]
        )
        var current: [String: Tracker] = [:]
        for row in rows {
            guard let id = row.column("id")?.integer, let key = row.column("session_key")?.string,
                  let updated = row.column("updated_at")?.double else { continue }
            let last = Date(timeIntervalSince1970: updated)
            if now.timeIntervalSince(last) > Self.maxStep {
                try await finishLive(id, endedAt: last)
            } else {
                current[key] = Tracker(
                    playID: id, lastSeen: last, position: row.column("position_seconds")?.double, state: .playing, itemID: row.column("item_id")?.string
                )
            }
        }
        trackers[serverID] = current
    }

    private func startLive(server: ServerStatus, session: NowPlayingSession, now: Date) async throws -> Int {
        let facts = session.facts ?? PlayFacts()
        let account = try await accountID(
            serverID: server.id, externalID: facts.userID ?? facts.userName ?? session.user, name: facts.userName ?? session.user
        )
        let started = min(session.startedAt ?? now, now)
        try await retireReusedKey(serverID: server.id, key: Self.sessionKey(session), itemID: session.mediaID, now: now)
        let rows = try await database.query(
            """
            INSERT INTO plays (server_id, server_kind, session_key, origin, status, account_id, user_name, profile_name, started_at, updated_at,
                watched_seconds, paused_seconds, duration_seconds, position_seconds, media_type, item_id, title, series_id, series_title,
                season, episode, year, library_id, library_name, poster_image, decision, transcode_reasons, source_resolution,
                output_resolution, bitrate_kbps, player, product, platform, address, location)
            VALUES (?, ?, ?, 'live', 'active', ?, ?, ?, ?, ?, 0, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (server_id, session_key) DO UPDATE SET status = CASE WHEN plays.origin = 'live' THEN 'active' ELSE plays.status END,
                updated_at = excluded.updated_at
            RETURNING id
            """,
            [
                .text(server.id), .text(server.kind.rawValue), .text(Self.sessionKey(session)), .integer(account),
                text(facts.userName ?? session.user), text(facts.profileName),
                .float(started.timeIntervalSince1970), .float(now.timeIntervalSince1970),
                real(session.durationSeconds), real(session.positionSeconds), text(session.mediaType), text(session.mediaID),
                text(session.title, 300), text(facts.seriesID), text(facts.seriesTitle, 300), int(facts.season), int(facts.episode),
                int(facts.year), text(facts.libraryID), text(facts.libraryName), text(facts.posterImage, 500),
                .text(session.decision.rawValue), text(Self.reasonsText(facts.transcodeReasons), 500),
                text(facts.sourceResolution), text(facts.outputResolution), int(session.bitrateKbps),
                text(session.player.name), text(session.player.product), text(session.player.platform),
                text(session.player.address), text(session.location),
            ]
        )
        guard let id = rows.first?.column("id")?.integer else { throw WatchHistoryError.notStored }
        return id
    }

    /// How long after a play stops the same title on the same session continues it, as after a
    /// short drop-out. Later, or with another title, it's a new play.
    static let resumeWindow: TimeInterval = 600

    /// Plex apps often send one session id for everything they play, and a server reuses its
    /// session numbers after a restart. A stored play under the same id is continued only when it
    /// is the same title and still active or just stopped; otherwise it keeps its own row under a
    /// new key, so the new play gets a row of its own instead of overwriting an old one.
    func retireReusedKey(serverID: String, key: String, itemID: String?, now: Date) async throws {
        guard let row = try await database.query(
            "SELECT id, item_id, status, updated_at FROM plays WHERE server_id = ? AND session_key = ?", [.text(serverID), .text(key)]
        ).first, let id = row.column("id")?.integer else { return }
        let sameItem = itemID != nil && row.column("item_id")?.string == itemID
        let updated = row.column("updated_at")?.double ?? 0
        let recent = row.column("status")?.string == "active" || now.timeIntervalSince1970 - updated <= Self.resumeWindow
        if sameItem && recent { return }
        try await database.query("UPDATE plays SET session_key = session_key || ':' || id WHERE id = ?", [.integer(id)])
    }

    private func updateLive(_ id: Int, session: NowPlayingSession, watched: Double, paused: Double, now: Date) async throws {
        let facts = session.facts ?? PlayFacts()
        // A transcode later in the play wins: it's the reason that matters for quality.
        try await database.query(
            """
            UPDATE plays SET updated_at = ?, watched_seconds = COALESCE(watched_seconds, 0) + ?, paused_seconds = COALESCE(paused_seconds, 0) + ?,
                position_seconds = COALESCE(?, position_seconds), duration_seconds = COALESCE(?, duration_seconds),
                decision = CASE WHEN decision = 'transcode' THEN decision ELSE ? END,
                transcode_reasons = COALESCE(?, transcode_reasons), output_resolution = COALESCE(?, output_resolution),
                source_resolution = COALESCE(source_resolution, ?), bitrate_kbps = MAX(COALESCE(bitrate_kbps, 0), COALESCE(?, 0)),
                library_id = COALESCE(library_id, ?), library_name = COALESCE(library_name, ?)
            WHERE id = ? AND origin = 'live'
            """,
            [
                .float(now.timeIntervalSince1970), .float(watched), .float(paused), real(session.positionSeconds), real(session.durationSeconds),
                .text(session.decision.rawValue), text(Self.reasonsText(facts.transcodeReasons), 500), text(facts.outputResolution),
                text(facts.sourceResolution), int(session.bitrateKbps), text(facts.libraryID), text(facts.libraryName), .integer(id),
            ]
        )
    }

    private func finishLive(_ id: Int, endedAt: Date) async throws {
        try await database.query(
            """
            UPDATE plays SET status = 'stopped', ended_at = ?, completed = CASE
                WHEN duration_seconds > 0 AND position_seconds >= duration_seconds * ? THEN 1 ELSE 0 END
            WHERE id = ? AND status = 'active'
            """,
            [.float(endedAt.timeIntervalSince1970), .float(Self.completedFraction), .integer(id)]
        )
    }

    /// Streams, transcodes and bandwidth for the current minute, keeping the busiest check.
    private func recordMinute(serverID: String, sessions: [NowPlayingSession], now: Date) async throws {
        guard !sessions.isEmpty else { return }
        let minute = Int(now.timeIntervalSince1970 / 60)
        let total = sessions.reduce(0) { $0 + ($1.bitrateKbps ?? 0) }
        let lan = sessions.filter { $0.location == "lan" || $0.player.local == true }.reduce(0) { $0 + ($1.bitrateKbps ?? 0) }
        try await database.query(
            """
            INSERT INTO stream_minutes (minute, server_id, streams, transcodes, bandwidth_kbps, lan_kbps, wan_kbps) VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (minute, server_id) DO UPDATE SET streams = MAX(streams, excluded.streams), transcodes = MAX(transcodes, excluded.transcodes),
                bandwidth_kbps = MAX(bandwidth_kbps, excluded.bandwidth_kbps), lan_kbps = MAX(lan_kbps, excluded.lan_kbps),
                wan_kbps = MAX(wan_kbps, excluded.wan_kbps)
            """,
            [
                .integer(minute), .text(serverID), .integer(sessions.count),
                .integer(sessions.filter { $0.decision == .transcode }.count), .integer(total), .integer(lan), .integer(total - lan),
            ]
        )
    }

    static func reasonsText(_ reasons: [String]?) -> String? {
        guard let reasons, !reasons.isEmpty else { return nil }
        return reasons.joined(separator: "\n")
    }

    // MARK: Accounts and people

    /// The account's row, created with its own person when new.
    /// The person behind an account already known to Stark.
    func personID(serverID: String, externalID: String) async throws -> Int? {
        try await database.query(
            "SELECT person_id FROM watch_accounts WHERE server_id = ? AND external_id = ?", [.text(serverID), .text(externalID)]
        ).first?.column("person_id")?.integer
    }

    func accountID(serverID: String, externalID: String, name: String?, email: String? = nil) async throws -> Int {
        if let row = try await database.query(
            "SELECT id, name, email FROM watch_accounts WHERE server_id = ? AND external_id = ?", [.text(serverID), .text(externalID)]
        ).first, let id = row.column("id")?.integer {
            if (name != nil && name != row.column("name")?.string) || (email != nil && email != row.column("email")?.string) {
                try await database.query(
                    "UPDATE watch_accounts SET name = COALESCE(?, name), email = COALESCE(?, email) WHERE id = ?",
                    [text(name), text(email?.lowercased()), .integer(id)]
                )
            }
            return id
        }
        let display = name?.isEmpty == false ? name! : "Unknown user"
        let person = try await database.query(
            "INSERT INTO watch_people (name, created_at) VALUES (?, ?) RETURNING id", [.text(display), .float(Date().timeIntervalSince1970)]
        ).first?.column("id")?.integer
        guard let person else { throw WatchHistoryError.notStored }
        let id = try await database.query(
            "INSERT INTO watch_accounts (server_id, external_id, name, email, person_id) VALUES (?, ?, ?, ?, ?) RETURNING id",
            [.text(serverID), .text(externalID), text(name), text(email?.lowercased()), .integer(person)]
        ).first?.column("id")?.integer
        guard let id else { throw WatchHistoryError.notStored }
        try await autoLink()
        return id
    }

    /// Puts accounts on different servers under one person when they share an email address, or
    /// failing that the same name. Accounts someone linked or unlinked by hand are left alone.
    func autoLink() async throws {
        let rows = try await database.query(
            "SELECT a.id, a.server_id, a.name, a.email, a.person_id, a.linked_by FROM watch_accounts a ORDER BY a.id", []
        )
        struct Account { var id: Int; var server: String; var name: String?; var email: String?; var person: Int; var manual: Bool }
        let accounts = rows.compactMap { row -> Account? in
            guard let id = row.column("id")?.integer, let server = row.column("server_id")?.string,
                  let person = row.column("person_id")?.integer else { return nil }
            return Account(id: id, server: server, name: row.column("name")?.string, email: row.column("email")?.string,
                           person: person, manual: row.column("linked_by")?.string == "manual")
        }
        var personOf = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.person) })
        for key in [\Account.email, \Account.name] {
            var firstByKey: [String: Account] = [:]
            for account in accounts where !account.manual {
                guard let raw = account[keyPath: key]?.trimmingCharacters(in: .whitespaces).lowercased(), !raw.isEmpty else { continue }
                guard let first = firstByKey[raw] else { firstByKey[raw] = account; continue }
                // Only across servers: two accounts on one server are two people.
                guard first.server != account.server, personOf[account.id] != personOf[first.id] else { continue }
                let from = personOf[account.id]!, to = personOf[first.id]!
                let toServers = Set(accounts.filter { personOf[$0.id] == to }.map(\.server))
                let fromServers = Set(accounts.filter { personOf[$0.id] == from }.map(\.server))
                guard toServers.isDisjoint(with: fromServers) else { continue }
                for other in accounts where personOf[other.id] == from && !other.manual { personOf[other.id] = to }
                try await database.query("UPDATE watch_accounts SET person_id = ? WHERE person_id = ? AND linked_by = 'auto'", [.integer(to), .integer(from)])
            }
        }
        try await database.query("DELETE FROM watch_people WHERE id NOT IN (SELECT person_id FROM watch_accounts)", [])
    }

    /// Moves an account to another person, or to a person of its own when `personID` is nil.
    func link(accountID: Int, personID: Int?) async throws {
        guard let row = try await database.query("SELECT name FROM watch_accounts WHERE id = ?", [.integer(accountID)]).first else {
            throw WatchHistoryError.notFound
        }
        var target = personID
        if let personID {
            guard try await !database.query("SELECT id FROM watch_people WHERE id = ?", [.integer(personID)]).isEmpty else { throw WatchHistoryError.notFound }
        } else {
            target = try await database.query(
                "INSERT INTO watch_people (name, created_at) VALUES (?, ?) RETURNING id",
                [.text(row.column("name")?.string ?? "Unknown user"), .float(Date().timeIntervalSince1970)]
            ).first?.column("id")?.integer
        }
        guard let target else { throw WatchHistoryError.notStored }
        try await database.query("UPDATE watch_accounts SET person_id = ?, linked_by = 'manual' WHERE id = ?", [.integer(target), .integer(accountID)])
        try await database.query("DELETE FROM watch_people WHERE id NOT IN (SELECT person_id FROM watch_accounts)", [])
    }

    /// Sets or clears a person's alias.
    func setAlias(personID: Int, alias: String?) async throws {
        let rows = try await database.query(
            "UPDATE watch_people SET alias = ? WHERE id = ? RETURNING id", [alias.map { .text(String($0.prefix(60))) } ?? .null, .integer(personID)]
        )
        if rows.isEmpty { throw WatchHistoryError.notFound }
    }

    /// Hides a person from the Users page, or shows them again.
    func setHidden(personID: Int, hidden: Bool) async throws {
        let rows = try await database.query(
            "UPDATE watch_people SET hidden = ? WHERE id = ? RETURNING id", [.integer(hidden ? 1 : 0), .integer(personID)]
        )
        if rows.isEmpty { throw WatchHistoryError.notFound }
    }

    /// The name to show for each account on a server, by the server's user id: the person's
    /// alias when set, otherwise nil (the server's own name stands).
    func aliases(serverID: String) async -> [String: String] {
        let rows = (try? await database.query(
            "SELECT a.external_id, w.alias FROM watch_accounts a JOIN watch_people w ON w.id = a.person_id WHERE a.server_id = ? AND w.alias IS NOT NULL AND w.alias != ''",
            [.text(serverID)]
        )) ?? []
        var result: [String: String] = [:]
        for row in rows {
            if let id = row.column("external_id")?.string, let alias = row.column("alias")?.string { result[id] = alias }
        }
        return result
    }

    func rename(personID: Int, name: String) async throws {
        let rows = try await database.query("UPDATE watch_people SET name = ? WHERE id = ? RETURNING id", [.text(String(name.prefix(100))), .integer(personID)])
        if rows.isEmpty { throw WatchHistoryError.notFound }
    }

    // MARK: Server history

    private var namesCleaned = false

    /// Decodes device and app names stored URL-encoded before Stark decoded them, such as
    /// "Plezy%20tvOS".
    func cleanEncodedNames() async {
        for column in ["player", "product", "platform"] {
            do {
                for row in try await database.query("SELECT DISTINCT \(column) AS value FROM plays WHERE \(column) LIKE '%\\%%' ESCAPE '\\'", []) {
                    guard let value = row.column("value")?.string, let decoded = PlayFacts.decodedName(value), decoded != value else { continue }
                    try await database.query("UPDATE plays SET \(column) = ? WHERE \(column) = ?", [.text(decoded), .text(value)])
                }
            } catch {
                logger.info("Couldn't tidy stored \(column) names: \(error)")
            }
        }
    }

    /// Background pass: imports and catches up with each server's own history when due.
    func tick(now: Date = Date()) async {
        if !namesCleaned {
            namesCleaned = true
            await cleanEncodedNames()
        }
        let statuses = await statusBoard.snapshot
        for status in statuses where status.activeConnection != nil && (status.health == .online || status.health == .degraded) {
            let due = pendingSync[status.id].map { $0 <= now }
                ?? (lastSync[status.id].map { now.timeIntervalSince($0) >= Self.syncInterval } ?? true)
            if due {
                pendingSync[status.id] = nil
                await sync(status, now: now)
            }
        }
    }

    private func sync(_ status: ServerStatus, now: Date) async {
        guard !syncing.contains(status.id), let connection = status.activeConnection else { return }
        syncing.insert(status.id)
        defer { syncing.remove(status.id) }
        lastSync[status.id] = now
        do {
            let client = try await servers.client(serverID: status.id, connection: connection)
            if lastAccountSync[status.id].map({ now.timeIntervalSince($0) >= Self.accountSyncInterval }) ?? true {
                lastAccountSync[status.id] = now
                await syncAccounts(status, client: client)
            }
            switch client {
            case .silo(let silo): try await syncSilo(status, client: silo)
            case .plex(let plex):
                try await importPlex(status, client: plex)
                try await fillPlexLengths(status, client: plex)
            }
        } catch {
            logger.info("Watch history from \(status.name) not read: \(error)")
        }
    }

    /// Account names, emails and pictures, so plays show names and a person's accounts can be linked.
    private func syncAccounts(_ status: ServerStatus, client: ServerClient) async {
        do {
            switch client {
            case .silo(let silo):
                for user in try await silo.users() {
                    let id = try await accountID(serverID: status.id, externalID: user.id, name: user.username, email: user.email)
                    // History's and Users' "Me" is the owner's plays.
                    if user.is_owner == true { try await setSetting("watch.\(status.id).owner", user.id) }
                    if let path = try? await silo.avatarPath(userID: user.id) { try await setAvatar(accountID: id, url: path) }
                }
            case .plex(let plex):
                let names = (try? await plex.accounts()) ?? [:]
                var emails: [String: String] = [:]
                var thumbs = (try? await plex.accountThumbs()) ?? [:]
                if let token = try? await servers.plexAccountToken(serverID: status.id) {
                    let plexTV = PlexTVClient(transport: servers.transport, identity: servers.plexIdentity)
                    for friend in (try? await plexTV.friends(token: token)) ?? [] {
                        if let email = friend.email { emails[String(friend.id)] = email }
                        if let thumb = friend.thumb { thumbs[String(friend.id)] = thumb }
                    }
                    // Managed users of a Plex Home aren't friends; their pictures are listed here.
                    let home = (try? await plexTV.homeUsers(token: token)) ?? []
                    for member in home {
                        if let thumb = member.thumb, thumbs[String(member.id)] == nil { thumbs[String(member.id)] = thumb }
                    }
                    logger.info("Plex Home pictures on \(status.name): \(home.map { "\($0.title ?? "?") (account \($0.id)\($0.thumb == nil ? ", no picture" : ""))" }.joined(separator: ", "))")
                    // The server owner is account 1 on the server.
                    if let owner = try? await plexTV.account(token: token) {
                        if let email = owner.email { emails["1"] = email }
                        if let thumb = owner.thumb { thumbs["1"] = thumb }
                    }
                }
                var pictured = 0
                for (id, name) in names {
                    let account = try await accountID(serverID: status.id, externalID: id, name: name, email: emails[id])
                    if let thumb = thumbs[id], AvatarStore.isPlexAvatar(thumb) {
                        try await setAvatar(accountID: account, url: thumb)
                        pictured += 1
                    } else if let thumb = thumbs[id] {
                        let host = URL(string: thumb)?.host() ?? "an unreadable address"
                        logger.info("No picture for \(name) (account \(id)) on \(status.name): it's on \(host), which Stark doesn't fetch from")
                    } else {
                        logger.info("No picture for \(name) (account \(id)) on \(status.name): the server, plex.tv friends and Plex Home list none for this account")
                    }
                }
                // Pictures for accounts the server's account list leaves out (some Plex Home users
                // have no name there) but whose plays Stark has recorded.
                for (id, thumb) in thumbs where names[id] == nil && AvatarStore.isPlexAvatar(thumb) {
                    guard let row = try await database.query(
                        "SELECT id FROM watch_accounts WHERE server_id = ? AND external_id = ?", [.text(status.id), .text(id)]
                    ).first, let account = row.column("id")?.integer else { continue }
                    try await setAvatar(accountID: account, url: thumb)
                    pictured += 1
                }
                logger.info("Accounts on \(status.name): \(names.count), \(pictured) with a picture from plex.tv")
            }
            try await autoLink()
        } catch {
            logger.info("Accounts on \(status.name) not read: \(error)")
        }
    }

    /// Where an account's picture is; a changed picture is fetched again.
    func setAvatar(accountID: Int, url: String) async throws {
        let changed = try await database.query(
            "UPDATE watch_accounts SET avatar_url = ? WHERE id = ? AND COALESCE(avatar_url, '') != ? RETURNING id",
            [.text(String(url.prefix(500))), .integer(accountID), .text(String(url.prefix(500)))]
        )
        if !changed.isEmpty { try await database.query("DELETE FROM avatars WHERE account_id = ?", [.integer(accountID)]) }
    }

    /// Imports Silo's history once, then reads only what ended since the last read.
    private func syncSilo(_ status: ServerStatus, client: SiloClient) async throws {
        let key = "watch.\(status.id).silo_after"
        var after = try await setting(key).flatMap(Double.init).map { Date(timeIntervalSince1970: $0) }
        // 0.7.0: read the last week again once, for plays a reused session id hid. Storing is idempotent.
        let rereadKey = "watch.\(status.id).silo_reread_070"
        if let current = after, try await setting(rereadKey) == nil {
            after = min(current, Date().addingTimeInterval(-7 * 86400))
            try await setSetting(rereadKey, "1")
        }
        var cursor: String?
        var newest = after
        var pages = 0
        repeat {
            let page = try await client.playbackHistory(endedAfter: after, cursor: cursor)
            for entry in page.items {
                try await storeSilo(entry, server: status)
                if let ended = entry.endedAt, ended > (newest ?? .distantPast) { newest = ended }
            }
            cursor = page.page?.has_more == true ? page.page?.next_cursor : nil
            pages += 1
        } while cursor != nil && pages < 1000
        // Overlap a few minutes: entries can arrive slightly out of order, and storing is idempotent.
        if let newest { try await setSetting(key, String(newest.addingTimeInterval(-300).timeIntervalSince1970)) }
        if after == nil { logger.info("Imported Silo's watch history from \(status.name)") }
    }

    func storeSilo(_ entry: SiloHistoryEntry, server: ServerStatus) async throws {
        guard let started = entry.startedAt else { return }
        let ended = entry.endedAt ?? started
        let account = try await accountID(serverID: server.id, externalID: entry.user_id ?? entry.username ?? "unknown", name: entry.username)
        let decision = entry.decision
        let reasons = entry.adaptation_reasons.map { $0.map(SiloClient.reasonLabel) }
        let source = PlayFacts.normalizedResolution(entry.source_resolution)
        let output = decision == .transcode ? PlayFacts.normalizedResolution(entry.target_resolution) ?? source : source
        let location: String? = entry.stream_location == "local" ? "lan" : (entry.stream_location == "remote" ? "wan" : nil)
        let completed: Bool = entry.completed ?? {
            guard let duration = entry.duration_seconds, duration > 0, let position = entry.end_position_seconds else { return false }
            return position >= duration * Self.completedFraction
        }()
        try await database.query(
            """
            INSERT INTO plays (server_id, server_kind, session_key, origin, status, account_id, user_name, profile_name, started_at, ended_at,
                updated_at, watched_seconds, paused_seconds, duration_seconds, position_seconds, completed, media_type, item_id, title,
                series_title, season, episode, library_id, library_name, decision, transcode_reasons, source_resolution, output_resolution,
                bitrate_kbps, product, platform, address, location)
            VALUES (?, 'silo', ?, 'history', 'stopped', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (server_id, session_key) DO UPDATE SET origin = 'history', status = 'stopped', account_id = excluded.account_id,
                user_name = excluded.user_name, profile_name = excluded.profile_name, started_at = excluded.started_at,
                ended_at = excluded.ended_at, updated_at = excluded.updated_at, watched_seconds = excluded.watched_seconds,
                paused_seconds = COALESCE(excluded.paused_seconds, plays.paused_seconds),
                duration_seconds = COALESCE(excluded.duration_seconds, plays.duration_seconds),
                position_seconds = COALESCE(excluded.position_seconds, plays.position_seconds), completed = excluded.completed,
                library_id = COALESCE(excluded.library_id, plays.library_id), library_name = COALESCE(excluded.library_name, plays.library_name),
                decision = CASE WHEN excluded.decision = 'unknown' THEN plays.decision ELSE excluded.decision END,
                transcode_reasons = COALESCE(excluded.transcode_reasons, plays.transcode_reasons),
                source_resolution = COALESCE(excluded.source_resolution, plays.source_resolution),
                output_resolution = COALESCE(excluded.output_resolution, plays.output_resolution),
                bitrate_kbps = COALESCE(plays.bitrate_kbps, excluded.bitrate_kbps),
                platform = COALESCE(excluded.platform, plays.platform), product = COALESCE(excluded.product, plays.product),
                address = COALESCE(excluded.address, plays.address), location = COALESCE(excluded.location, plays.location)
            """,
            [
                .text(server.id), .text(entry.session_id), .integer(account), text(entry.username),
                text(entry.profile_name.flatMap { $0 == entry.username ? nil : $0 }),
                .float(started.timeIntervalSince1970), .float(ended.timeIntervalSince1970), .float(ended.timeIntervalSince1970),
                real(entry.played_seconds ?? max(0, ended.timeIntervalSince(started) - (entry.paused_seconds ?? 0))),
                real(entry.paused_seconds), real(entry.duration_seconds), real(entry.end_position_seconds), .integer(completed ? 1 : 0),
                text(entry.media_type), text(entry.media_item_id), text(entry.media_title, 300),
                text(entry.media_type == "episode" ? entry.series_title : nil, 300), int(entry.season_number), int(entry.episode_number),
                text(entry.library_id), text(entry.library_name), .text(decision.rawValue), text(Self.reasonsText(reasons), 500),
                text(source), text(output), int(entry.target_bitrate_kbps ?? entry.source_bitrate_kbps),
                text(PlayFacts.decodedName(entry.client_name)), text(PlayFacts.decodedName(entry.device_platform)), text(entry.client_ip), text(location),
            ]
        )
    }

    /// Imports Plex's finished views from before Stark started recording, once.
    private func importPlex(_ status: ServerStatus, client: PlexMediaServerClient) async throws {
        let doneKey = "watch.\(status.id).plex_imported"
        guard try await setting(doneKey) == nil else { return }
        let since = try await setting("watch.\(status.id).since").flatMap(Double.init) ?? Date().timeIntervalSince1970
        let libraries = (try? await client.librarySections()) ?? [:]
        let names = (try? await client.accounts()) ?? [:]
        var start = 0
        var stored = 0
        while start < 500_000 {
            let page = try await client.watchHistory(start: start, size: 200)
            for entry in page.entries {
                guard let key = entry.historyKey, let viewed = entry.viewedAt?.value, viewed < since else { continue }
                let accountKey = entry.accountID?.value.map(String.init) ?? "unknown"
                let account = try await accountID(serverID: status.id, externalID: accountKey, name: names[accountKey])
                let library = entry.librarySectionID?.value.map(String.init)
                try await database.query(
                    """
                    INSERT OR IGNORE INTO plays (server_id, server_kind, session_key, origin, status, account_id, user_name, started_at, ended_at,
                        updated_at, completed, media_type, item_id, title, series_id, series_title, season, episode, library_id, library_name,
                        poster_image)
                    VALUES (?, 'plex', ?, 'import', 'stopped', ?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    [
                        .text(status.id), .text("history:\(key)"), .integer(account), text(names[accountKey]),
                        .float(viewed), .float(viewed), .float(viewed), text(entry.type), text(entry.ratingKey), text(entry.title, 300),
                        text(entry.type == "episode" ? entry.seriesID : nil), text(entry.type == "episode" ? entry.grandparentTitle : nil, 300),
                        int(entry.type == "episode" ? entry.parentIndex?.value : nil), int(entry.type == "episode" ? entry.index?.value : nil),
                        text(library), text(library.flatMap { libraries[$0] }), text(entry.poster, 500),
                    ]
                )
                stored += 1
            }
            start += page.entries.count
            if page.entries.isEmpty || page.total.map({ start >= $0 }) == true { break }
        }
        try await setSetting(doneKey, String(Date().timeIntervalSince1970))
        logger.info("Imported \(stored) finished views from \(status.name)'s Plex history")
    }

    /// Most items whose length one pass looks up: 10 requests of 50 every 30 minutes at most.
    static let lengthsPerPass = 500

    /// Plex's history has no time watched, so an imported play counts as the full length of what
    /// was watched. Looks each item's length up once, a few hundred items a pass, and stores it
    /// on the play; 0 marks an item Plex no longer has, so Stark doesn't ask again.
    func fillPlexLengths(_ status: ServerStatus, client: PlexMediaServerClient) async throws {
        let keys = try await database.query(
            """
            SELECT DISTINCT item_id FROM plays WHERE server_id = ? AND origin = 'import' AND duration_seconds IS NULL AND item_id IS NOT NULL
            LIMIT \(Self.lengthsPerPass)
            """, [.text(status.id)]
        ).compactMap { $0.column("item_id")?.string }
        guard !keys.isEmpty else { return }
        let found = try await client.durations(ratingKeys: keys)
        for key in keys {
            try await database.query(
                "UPDATE plays SET duration_seconds = ? WHERE server_id = ? AND origin = 'import' AND item_id = ? AND duration_seconds IS NULL",
                [.float(found[key] ?? 0), .text(status.id), .text(key)]
            )
        }
        logger.info("Looked up \(found.count) of \(keys.count) lengths for plays imported from \(status.name)")
    }

    /// Forgets a removed server's live state. Its history stays, so statistics keep it.
    func forget(_ serverID: String) {
        trackers[serverID] = nil
        seen.remove(serverID)
        lastSync[serverID] = nil
        lastAccountSync[serverID] = nil
        pendingSync[serverID] = nil
    }

    // MARK: Helpers

    private func setting(_ key: String) async throws -> String? {
        try await database.query("SELECT value FROM settings WHERE key = ?", [.text(key)]).first?.column("value")?.string
    }

    private func setSetting(_ key: String, _ value: String) async throws {
        try await database.query(
            "INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT (key) DO UPDATE SET value = excluded.value", [.text(key), .text(value)]
        )
    }

    private nonisolated func text(_ value: String?, _ limit: Int = 200) -> SQLiteData {
        guard let value, !value.isEmpty else { return .null }
        return .text(String(value.prefix(limit)))
    }

    private nonisolated func real(_ value: Double?) -> SQLiteData { value.map { .float($0) } ?? .null }
    private nonisolated func int(_ value: Int?) -> SQLiteData { value.map { .integer($0) } ?? .null }
}

enum WatchHistoryError: Error {
    case notStored
    case notFound
}

/// Reads each server's own history when due: once a minute it checks what's due.
struct WatchHistoryService: Service {
    let history: WatchHistory

    func run() async throws {
        try? await Task.sleep(for: .seconds(20))
        while !Task.isShuttingDownGracefully, !Task.isCancelled {
            await history.tick()
            try await Task.sleep(for: .seconds(30))
        }
    }
}
