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
            services: [StatusRefreshService(servers: services.servers, interval: .seconds(60))],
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
            try FileManager.default.createDirectory(atPath: configuration.configDirectory, withIntermediateDirectories: true)
        }
        let buildInfo = BuildInfo.load(resourcesDirectory: configuration.resourcesDirectory)
        logger.notice("Stark \(buildInfo.display) starting")
        let database = try await Database.open(path: inMemoryDatabase ? nil : configuration.databasePath, logger: logger)
        let secrets = try SecretBox.load(configuration: configuration, logger: logger)
        let owners = OwnerStore(database: database)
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
        // Notifications are not sent yet in 0.1.0; say so rather than imply they work.
        if let apprise = configuration.appriseURL {
            logger.info("Apprise is set to \(apprise). Stream notifications arrive in a later Stark release.")
        }
        return StarkServices(
            configuration: configuration,
            buildInfo: buildInfo,
            changelog: Changelog.load(resourcesDirectory: configuration.resourcesDirectory),
            database: database,
            owners: owners,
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
            logger: logger
        )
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
