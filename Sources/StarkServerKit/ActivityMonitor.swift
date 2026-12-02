import Foundation
import Logging
import ServiceLifecycle
import StarkCore

/// Keeps Now Playing current for every server and raises stream alerts.
///
/// While a browser has Stark open, or any stream alert is switched on, Stark asks each online
/// server what is playing every 5 seconds while something plays and every 15 seconds otherwise.
/// With nobody looking and no stream alerts it asks once a minute, and checks at once when a
/// browser opens Stark. A Plex playback webhook also triggers an immediate check.
///
/// While Stark has a live connection to a server (Plex's websocket or Silo's events socket, see
/// `RealtimeHub`), that server tells Stark when a stream starts, pauses, resumes or stops, so
/// Stark checks at once on each change and otherwise only every 30 seconds while something plays
/// (to refresh positions and bandwidth) and every 60 seconds otherwise.
actor ActivityMonitor {
    let servers: ServerManager
    let statusBoard: StatusBoard
    let board: ActivityBoard
    let alerts: AlertCenter
    /// Records every play for watch statistics.
    let watch: WatchHistory?
    let logger: Logger

    static let activeInterval: TimeInterval = 5
    static let idleInterval: TimeInterval = 15
    /// Nobody is looking and no stream alert needs the answer.
    static let backgroundInterval: TimeInterval = 60
    /// With a live connection: changes arrive as they happen, so these are only safety checks.
    static let liveActiveInterval: TimeInterval = 30
    static let liveIdleInterval: TimeInterval = 60
    /// At least this long between checks a live connection asks for.
    static let realtimeSpacing: TimeInterval = 2

    /// Browser tabs with Stark open and visible (open event streams).
    private(set) var viewers = 0

    private var lastPolled: [String: Date] = [:]
    /// The last sessions seen per server, to spot starts, pauses, resumes and stops.
    private var known: [String: [String: NowPlayingSession]] = [:]
    private var polling: Set<String> = []
    /// Servers with a live connection.
    private(set) var live: Set<String> = []
    private var pendingRealtime: Set<String> = []

    init(servers: ServerManager, statusBoard: StatusBoard, board: ActivityBoard, alerts: AlertCenter, watch: WatchHistory? = nil, logger: Logger) {
        self.servers = servers
        self.statusBoard = statusBoard
        self.board = board
        self.alerts = alerts
        self.watch = watch
        self.logger = logger
    }

    /// A browser opened Stark: the first one makes every server due at once.
    func viewerJoined() {
        viewers += 1
        if viewers == 1 { lastPolled.removeAll() }
    }

    func viewerLeft() {
        viewers = max(0, viewers - 1)
    }

    /// True while Now Playing needs to be current: someone is looking or a stream alert is on.
    func wantsFrequentUpdates() async -> Bool {
        if viewers > 0 { return true }
        return await streamAlertsWanted()
    }

    func setLive(_ serverID: String, _ isLive: Bool) {
        if isLive { live.insert(serverID) } else { live.remove(serverID) }
    }

    /// A live connection says what's playing changed. Checks now, or once the spacing has passed
    /// when the last check was moments ago, so a burst of messages makes one check.
    func realtimeChanged(serverID: String) async {
        guard !pendingRealtime.contains(serverID) else { return }
        let since = lastPolled[serverID].map { Date().timeIntervalSince($0) } ?? .infinity
        if since < Self.realtimeSpacing {
            pendingRealtime.insert(serverID)
            try? await Task.sleep(for: .seconds(Self.realtimeSpacing - since))
            pendingRealtime.remove(serverID)
        }
        await pollNow(serverID: serverID)
    }

    /// True when a stream alert goes to Apprise or the Events page, so changes must be seen
    /// promptly even with nobody looking.
    func streamAlertsWanted() async -> Bool {
        let routes = await alerts.routes()
        return AlertKind.allCases.contains { kind in
            guard kind.source == .streams, let route = routes[kind] else { return false }
            return route.apprise || route.events
        }
    }

    /// One pass: polls every server that is due.
    func tick(now: Date = Date()) async {
        let background = viewers == 0 ? !(await streamAlertsWanted()) : false
        let statuses = await statusBoard.snapshot
        let ids = Set(statuses.map(\.id))
        for gone in Set(known.keys).subtracting(ids) {
            known[gone] = nil
            lastPolled[gone] = nil
            await board.remove(serverID: gone)
        }
        await withTaskGroup(of: Void.self) { group in
            for status in statuses where isDue(status, now: now, background: background) {
                group.addTask { await self.poll(status) }
            }
        }
    }

    func isDue(_ status: ServerStatus, now: Date, background: Bool = false) -> Bool {
        guard let last = lastPolled[status.id] else { return true }
        let idle = known[status.id]?.isEmpty ?? true
        let interval: TimeInterval = if live.contains(status.id) {
            background || idle ? Self.liveIdleInterval : Self.liveActiveInterval
        } else if background {
            Self.backgroundInterval
        } else {
            idle ? Self.idleInterval : Self.activeInterval
        }
        return now.timeIntervalSince(last) >= interval - 0.5
    }

    /// Checks one server now, for example after a Plex playback webhook.
    func pollNow(serverID: String) async {
        guard let status = await statusBoard.statuses[serverID] else { return }
        await poll(status)
    }

    private func poll(_ status: ServerStatus) async {
        guard !polling.contains(status.id) else { return }
        polling.insert(status.id)
        defer { polling.remove(status.id) }
        lastPolled[status.id] = Date()
        guard let connection = status.activeConnection, status.health == .online || status.health == .degraded else {
            let reason = switch status.health {
            case .unauthorized: "Stark can't sign in to this server, so it can't see what's playing."
            case .unknown: "Checking the server."
            default: "The server is offline."
            }
            await board.update(ServerActivity(serverID: status.id, sessions: [], checkedAt: Date(), problem: reason))
            known[status.id] = nil
            return
        }
        do {
            let reported = try await servers.nowPlaying(serverID: status.id, connection: connection)
            // History keeps the server's own names; Now Playing and alerts show aliases.
            await watch?.observe(server: status, sessions: reported)
            let sessions = await aliased(reported, serverID: status.id)
            await board.update(ServerActivity(serverID: status.id, sessions: sessions, checkedAt: Date()))
            await compare(server: status, sessions: sessions)
        } catch {
            logger.debug("Now Playing check of \(status.name) failed: \(error)")
            var previous = await board.activity[status.id] ?? ServerActivity(serverID: status.id)
            previous.checkedAt = Date()
            previous.problem = "Stark couldn't read what's playing: \(error)"
            await board.update(previous)
        }
    }

    /// Aliases per server, by the server's user id. Cleared when an alias changes.
    private var aliasCache: [String: [String: String]] = [:]

    /// An alias or person name changed: read them again on the next check.
    func namesChanged() {
        aliasCache = [:]
    }

    /// Shows each person's alias instead of the server's username, keeping a Silo profile name.
    func aliased(_ sessions: [NowPlayingSession], serverID: String) async -> [NowPlayingSession] {
        if aliasCache[serverID] == nil { aliasCache[serverID] = await watch?.aliases(serverID: serverID) ?? [:] }
        guard let map = aliasCache[serverID], !map.isEmpty else { return sessions }
        return sessions.map { session in
            guard let id = session.facts?.userID, let alias = map[id] else { return session }
            var changed = session
            if let profile = session.facts?.profileName, !profile.isEmpty, profile != session.facts?.userName {
                changed.user = "\(alias) · \(profile)"
            } else {
                changed.user = alias
            }
            return changed
        }
    }

    /// Raises an alert for each change since the last check. The first check after Stark starts
    /// only learns what is already playing.
    private func compare(server: ServerStatus, sessions: [NowPlayingSession]) async {
        let current = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        defer { known[server.id] = current }
        guard let previous = known[server.id] else { return }
        for session in sessions {
            guard let before = previous[session.id] else {
                await alerts.raise(await owned(Self.alert(.streamStarted, session, server: server), session, server: server))
                continue
            }
            if before.state != .paused, session.state == .paused {
                await alerts.raise(await owned(Self.alert(.streamPaused, session, server: server), session, server: server))
            } else if before.state == .paused, session.state == .playing {
                await alerts.raise(await owned(Self.alert(.streamResumed, session, server: server), session, server: server))
            }
        }
        for (id, session) in previous where current[id] == nil {
            await alerts.raise(await owned(Self.alert(.streamStopped, session, server: server), session, server: server))
        }
    }

    /// Notes whose stream an alert is about, so it shows on their own Events page.
    private func owned(_ alert: StarkAlert, _ session: NowPlayingSession, server: ServerStatus) async -> StarkAlert {
        var alert = alert
        let facts = session.facts
        alert.personID = try? await watch?.personID(serverID: server.id, externalID: facts?.userID ?? facts?.userName ?? session.user) ?? nil
        return alert
    }

    static func alert(_ kind: AlertKind, _ session: NowPlayingSession, server: ServerStatus) -> StarkAlert {
        let verb = switch kind {
        case .streamStarted: "started"
        case .streamPaused: "paused"
        case .streamResumed: "resumed"
        default: "stopped"
        }
        let media = [session.subtitle.map { "\($0) · " } ?? "", session.title].joined()
        var details = [server.name]
        if let player = session.player.name ?? session.player.product { details.append(player) }
        details.append(decisionLabel(session.decision))
        if kind == .streamStopped, let position = session.positionSeconds, let duration = session.durationSeconds, duration > 0 {
            details.append("\(Int((position / duration * 100).rounded()))% watched")
        }
        return StarkAlert(
            kind: kind, serverID: server.id, serverName: server.name,
            title: "\(session.user) \(verb) \(media)",
            body: details.joined(separator: " · "),
            account: session.user, player: session.player.name, media: media,
            posterImage: session.posterPath.flatMap { URLComponents(string: $0)?.queryItems?.first { $0.name == "p" }?.value }
        )
    }

    static func decisionLabel(_ decision: NowPlayingSession.Decision) -> String {
        switch decision {
        case .directPlay: "Direct Play"
        case .directStream: "Direct Stream"
        case .transcode: "Transcode"
        case .unknown: "Playing"
        }
    }
}

/// Drives `ActivityMonitor` once a second; it decides which servers are due.
struct ActivityService: Service {
    let monitor: ActivityMonitor

    func run() async throws {
        try? await Task.sleep(for: .seconds(2))
        while !Task.isShuttingDownGracefully, !Task.isCancelled {
            await monitor.tick()
            try await Task.sleep(for: .seconds(1))
        }
    }
}

/// Raises "server offline" after two failed health checks in a row, and "back online" when a
/// server that was reported offline answers again.
actor HealthAlerts {
    let alerts: AlertCenter
    private var offlineStreak: [String: Int] = [:]
    private var lastChecked: [String: Date] = [:]
    private var reportedOffline: Set<String> = []

    static let offlineAfter = 2

    init(alerts: AlertCenter) {
        self.alerts = alerts
    }

    func observe(_ statuses: [ServerStatus]) async {
        for status in statuses {
            guard let checked = status.checkedAt, lastChecked[status.id] != checked else { continue }
            lastChecked[status.id] = checked
            switch status.health {
            case .offline:
                let streak = (offlineStreak[status.id] ?? 0) + 1
                offlineStreak[status.id] = streak
                if streak == Self.offlineAfter, !reportedOffline.contains(status.id) {
                    reportedOffline.insert(status.id)
                    await alerts.raise(StarkAlert(
                        kind: .serverOffline, serverID: status.id, serverName: status.name,
                        title: "\(status.name) is offline",
                        body: "Stark couldn't reach \(status.name) on its last \(Self.offlineAfter) checks.",
                        severity: .failure
                    ))
                }
            case .online, .degraded:
                offlineStreak[status.id] = 0
                if reportedOffline.remove(status.id) != nil {
                    await alerts.raise(StarkAlert(
                        kind: .serverOnline, serverID: status.id, serverName: status.name,
                        title: "\(status.name) is back online",
                        body: "Stark can reach \(status.name) again.",
                        severity: .success
                    ))
                }
            case .unauthorized, .unknown:
                offlineStreak[status.id] = 0
            }
        }
    }
}

/// Feeds every status change to `HealthAlerts`.
struct HealthAlertService: Service {
    let board: StatusBoard
    let health: HealthAlerts

    func run() async throws {
        let updates = await board.updates()
        await cancelWhenGracefulShutdown {
            for await snapshot in updates {
                await health.observe(snapshot)
            }
        }
    }
}
