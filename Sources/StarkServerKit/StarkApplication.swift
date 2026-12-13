import Foundation
import Hummingbird
import Logging
import PlexKit
import ServiceLifecycle
import SQLiteNIO
import StarkCore

/// Re-probes every server once a minute.
struct StatusRefreshService: Service {
    let servers: ServerManager
    let interval: Duration

    func run() async throws {
        await servers.refreshAll()
        while !Task.isShuttingDownGracefully, !Task.isCancelled {
            try await Task.sleep(for: interval)
            await servers.refreshAll()
        }
    }
}

public enum StarkApplication {
    /// Builds the services and HTTP application.
    public static func build(
        configuration: StarkConfiguration,
        logger: Logger,
        transport: (any HTTPTransport)? = nil,
        inMemoryDatabase: Bool = false
    ) async throws -> some ApplicationProtocol {
        let services = try await makeServices(configuration: configuration, logger: logger, transport: transport, inMemoryDatabase: inMemoryDatabase)
        let router = buildRouter(services)
        return Application(
            router: router,
            configuration: .init(address: .hostname(configuration.host, port: configuration.port), serverName: "Stark"),
            services: [
                StatusRefreshService(servers: services.servers, interval: .seconds(60)),
                ActivityService(monitor: services.activity),
                HealthAlertService(board: services.board, health: services.healthAlerts),
                ResourceService(monitor: services.resources),
                RealtimeService(hub: services.realtime),
                WatchHistoryService(history: services.watchHistory),
                UpdateService(checker: services.updates),
                LibraryCountService(features: services.features),
                MaintenanceService(center: services.maintenance),
                NewMediaService(collector: services.newMedia, silo: services.siloNewMedia),
                RatingsService(center: services.ratings),
            ],
            logger: logger
        )
    }

    static func makeServices(
        configuration: StarkConfiguration,
        logger: Logger,
        transport: (any HTTPTransport)?,
        inMemoryDatabase: Bool
    ) async throws -> StarkServices {
        if !inMemoryDatabase {
            try checkConfigDirectory(configuration.configDirectory)
        }
        let buildInfo = BuildInfo.load(resourcesDirectory: configuration.resourcesDirectory)
        logger.notice("Stark \(buildInfo.display) starting")
        if !configuration.localNetworks.isEmpty {
            logger.notice("Devices on \(configuration.localNetworks.map(\.description).joined(separator: ", ")) use Stark without signing in (STARK_LOCAL_NETWORKS)")
        }
        if !configuration.invalidLocalNetworks.isEmpty {
            logger.error("STARK_LOCAL_NETWORKS: ignored \(configuration.invalidLocalNetworks.joined(separator: ", ")). Use networks such as 192.168.0.0/24, no wider than /8.")
        }
        let database = try await Database.open(path: inMemoryDatabase ? nil : configuration.databasePath, logger: logger)
        let secrets = try SecretBox.load(configuration: configuration, logger: logger)
        let owners = OwnerStore(database: database)
        let users = StarkUserStore(database: database, secrets: secrets)
        let setupGate = SetupGate()
        if try await !owners.hasOwner() {
            let code = await setupGate.issueCode()
            logger.notice("""

            ================================================================
              Stark needs to be set up. Open Stark in your browser and enter
              this one-time setup code to create the owner account:

                  \(code)

              The code changes every time Stark restarts until setup is done.
            ================================================================
            """)
        }
        let clientID = try await plexClientIdentifier(database: database)
        let plexIdentity = PlexClientIdentity(clientIdentifier: clientID, version: buildInfo.version)
        let board = await StatusBoard()
        let transport = transport ?? AsyncHTTPClientTransport()
        let servers = ServerManager(
            database: database, secrets: secrets, transport: transport,
            plexIdentity: plexIdentity, board: board, logger: logger
        )
        let userClients = UserClients(users: users, servers: servers)
        let notifier = Notifier(appriseURL: configuration.appriseURL, database: database, transport: transport, logger: logger)
        if let apprise = configuration.appriseURL {
            logger.info("Apprise is set to \(apprise). Alerts you switch on for Apprise are sent through it.")
        }
        let eventFeed = await EventFeed()
        let alerts = AlertCenter(database: database, notifier: notifier, feed: eventFeed, logger: logger)
        await eventFeed.load(try await alerts.recentEvents())
        await alerts.setPosterLoader { [servers, board] serverID, image in
            guard let connection = await board.statuses[serverID]?.activeConnection,
                  let response = try? await servers.poster(serverID: serverID, path: image, connection: connection),
                  response.isSuccess, !response.body.isEmpty, response.body.count <= 5_000_000 else { return nil }
            let type = response.headers.first { $0.name.lowercased() == "content-type" }?.value.lowercased() ?? "image/jpeg"
            guard type.hasPrefix("image/"), !type.contains("svg") else { return nil }
            let ext = type.contains("png") ? "png" : type.contains("webp") ? "webp" : "jpg"
            return NotificationAttachment(data: Data(response.body), contentType: type, filename: "poster.\(ext)")
        }
        let plexWebhooks = PlexWebhookService(database: database, secrets: secrets, servers: servers, alerts: alerts, logger: logger)
        let activityBoard = await ActivityBoard()
        let watchHistory = WatchHistory(database: database, servers: servers, statusBoard: board, logger: logger)
        let activity = ActivityMonitor(servers: servers, statusBoard: board, board: activityBoard, alerts: alerts, watch: watchHistory, logger: logger)
        await plexWebhooks.onPlayback { serverID in
            // Plex sends the webhook as playback changes; give its session list a moment to catch up.
            try? await Task.sleep(for: .milliseconds(500))
            await activity.pollNow(serverID: serverID)
        }
        let ratings = RatingsCenter(database: database, servers: servers, statusBoard: board, watch: watchHistory, alerts: alerts, logger: logger)
        await ratings.attach(userClients)
        await plexWebhooks.onRating { serverID, payload in
            await ratings.plexWebhook(serverID: serverID, payload: payload)
        }
        let resources = ResourceMonitor(statusBoard: board, servers: servers, alerts: alerts, database: database, logger: logger)
        let logs = LogCenter(statusBoard: board, servers: servers, logger: logger)
        let maintenance = MaintenanceCenter(servers: servers, board: board, alerts: alerts, logger: logger)
        let newMedia = NewMediaCollector(database: database, alerts: alerts, logger: logger)
        await newMedia.setEpisodeLookup { [servers, board] serverID, section, showKey, since in
            guard let connection = await board.statuses[serverID]?.activeConnection,
                  case .plex(let plex)? = try? await servers.client(serverID: serverID, connection: connection) else { return nil }
            return try? await plex.addedEpisodes(section: section, showKey: showKey, since: since)
        }
        await plexWebhooks.setNewMedia(newMedia)
        let siloNewMedia = SiloNewMediaWatcher(servers: servers, board: board, alerts: alerts, collector: newMedia, logger: logger)
        let realtime = RealtimeHub(statusBoard: board, servers: servers, activity: activity, logs: logs, maintenance: maintenance, logger: logger)
        return StarkServices(
            configuration: configuration,
            buildInfo: buildInfo,
            changelog: Changelog.load(resourcesDirectory: configuration.resourcesDirectory),
            database: database,
            owners: owners,
            users: users,
            userClients: userClients,
            sessions: SessionStore(database: database),
            audit: AuditLog(database: database),
            setupGate: setupGate,
            loginLimiter: AttemptLimiter(),
            setupLimiter: AttemptLimiter(maxFailures: 10),
            secrets: secrets,
            transport: transport,
            plexIdentity: plexIdentity,
            plexSignIns: PlexSignIns(),
            servers: servers,
            board: board,
            notifier: notifier,
            plexWebhooks: plexWebhooks,
            alerts: alerts,
            eventFeed: eventFeed,
            activity: activity,
            activityBoard: activityBoard,
            healthAlerts: HealthAlerts(alerts: alerts),
            resources: resources,
            logs: logs,
            realtime: realtime,
            watchHistory: watchHistory,
            watchStats: WatchStats(database: database),
            updates: UpdateChecker(database: database, transport: transport, servers: servers, statusBoard: board, alerts: alerts, logger: logger),
            features: FeatureService(database: database, servers: servers, board: board, logger: logger),
            maintenance: maintenance,
            newMedia: newMedia,
            siloNewMedia: siloNewMedia,
            ratings: ratings,
            lists: ListsCenter(servers: servers, board: board, alerts: alerts, userClients: userClients, logger: logger),
            avatars: AvatarStore(database: database, servers: servers, statusBoard: board, logger: logger),
            webhookLimiter: AttemptLimiter(maxFailures: 10),
            logger: logger
        )
    }

    /// Fails with a readable explanation when the data folder is missing or not writable, the
    /// usual cause being a bind mount that Docker created as root.
    static func checkConfigDirectory(_ path: String) throws {
        let files = FileManager.default
        do {
            try files.createDirectory(atPath: path, withIntermediateDirectories: true)
        } catch {
            throw StartupError("Stark can't create its data folder \(path): \(error.localizedDescription)")
        }
        guard files.isWritableFile(atPath: path) else {
            let uid = getuid(), gid = getgid()
            throw StartupError("""
            Stark can't write to its data folder \(path). It runs as user \(uid) and group \(gid), \
            and that user needs to own the folder. On the Docker host, run: \
            sudo chown -R \(uid):\(gid) <your config folder>, then restart Stark. \
            (Docker creates a missing bind-mount folder as root, which is the usual cause.)
            """)
        }
    }

    /// A stable id for this Stark installation, shown on plex.tv as a device.
    static func plexClientIdentifier(database: Database) async throws -> String {
        if let existing = try await database.query("SELECT value FROM settings WHERE key = 'plex_client_identifier'").first?.column("value")?.string {
            return existing
        }
        let id = "stark-" + UUID().uuidString.lowercased()
        try await database.query("INSERT INTO settings (key, value) VALUES ('plex_client_identifier', ?)", [.text(id)])
        return id
    }
}

/// A startup problem the person running Stark can fix, printed without a stack trace.
public struct StartupError: Error, CustomStringConvertible {
    public let description: String
    init(_ description: String) { self.description = description }
}
