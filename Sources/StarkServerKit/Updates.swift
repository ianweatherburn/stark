import Foundation
import Hummingbird
import Logging
import ServiceLifecycle
import StarkCore

/// Settings > Update monitoring. Off until the owner turns it on.
struct UpdateSettings: Codable, Sendable, Equatable, ResponseCodable {
    enum PlexChannel: String, Codable, Sendable { case `public`, beta }
    var enabled: Bool = false
    /// Plex's beta channel needs Plex Pass.
    var plexChannel: PlexChannel = .public
}

/// Whether one server is up to date.
struct ServerUpdate: Codable, Sendable, Equatable {
    var serverID: String
    var current: String?
    var latest: String?
    /// nil when Stark couldn't tell.
    var upToDate: Bool?
    /// Silo: commits between this build and the newest published image.
    var behindBy: Int?
    /// Silo: commits on main that no published image has yet.
    var pendingCommits: Int?
    var releasedAt: Date?
    var checkedAt: Date
    var problem: String?
    /// What changed: Plex's New and Fixed lists for the release, or Silo's commits since this build.
    var notes: [UpdateNotes]?
    /// A page with the full notes or changes.
    var notesURL: String?
}

/// One part of a release's notes, such as "New" or "Fixed".
struct UpdateNotes: Codable, Sendable, Equatable {
    var title: String
    var items: [String]
}

struct UpdateReport: ResponseCodable {
    var settings: UpdateSettings
    var servers: [ServerUpdate]
    var lastCheck: Date?
}

/// Checks once a day, while update monitoring is on, whether each server has a newer version.
///
/// - Plex: plex.tv's list of releases for Linux (public, or beta with the owner's Plex Pass
///   token). This asks plex.tv, not your Plex server.
/// - Silo: Silo publishes a Docker image (latest, build-N) from main only after its tests pass.
///   Stark reads the newest successful image build from github.com/Silo-Server/silo-server's
///   Actions and compares its build number and commit with the server's.
actor UpdateChecker {
    static let settingsKey = "updates.settings"
    static let statusKey = "updates.status"
    static let interval: TimeInterval = 86400

    let database: Database
    let transport: any HTTPTransport
    let servers: ServerManager
    let statusBoard: StatusBoard
    let alerts: AlertCenter
    let logger: Logger
    private var checking = false
    private var checkedSinceStart = false

    init(database: Database, transport: any HTTPTransport, servers: ServerManager, statusBoard: StatusBoard, alerts: AlertCenter, logger: Logger) {
        self.database = database
        self.transport = transport
        self.servers = servers
        self.statusBoard = statusBoard
        self.alerts = alerts
        self.logger = logger
    }

    func settings() async -> UpdateSettings {
        (try? await load(Self.settingsKey, as: UpdateSettings.self)) ?? UpdateSettings()
    }

    func save(_ settings: UpdateSettings) async throws {
        try await store(Self.settingsKey, settings)
    }

    func report() async -> UpdateReport {
        let stored = (try? await load(Self.statusKey, as: [String: ServerUpdate].self)) ?? [:]
        let ids = Set(await statusBoard.snapshot.map(\.id))
        return UpdateReport(
            settings: await settings(), servers: stored.values.filter { ids.contains($0.serverID) }.sorted { $0.serverID < $1.serverID },
            lastCheck: stored.values.map(\.checkedAt).max()
        )
    }

    /// Background pass: checks when monitoring is on and the last check is a day old, or at once
    /// when a server now reports a different version than the one last checked (you updated it),
    /// and once after Stark itself starts.
    func tick(now: Date = Date()) async {
        guard await settings().enabled else { return }
        let report = await report()
        let current = Dictionary(await statusBoard.snapshot.compactMap { status in status.version.map { (status.id, $0) } }, uniquingKeysWith: { a, _ in a })
        let changed = report.servers.contains { update in current[update.serverID].map { $0 != update.current } ?? false }
        let due = report.lastCheck.map { now.timeIntervalSince($0) >= Self.interval } ?? true
        let snapshot = await statusBoard.snapshot.filter { $0.kind == .plex || $0.kind == .silo }
        let allKnown = !snapshot.isEmpty && snapshot.allSatisfy { $0.version != nil }
        if due || changed || (!checkedSinceStart && allKnown) {
            checkedSinceStart = true
            await checkAll(now: now)
        }
    }

    /// Checks every server now, and raises an alert for each newly found update.
    func checkAll(now: Date = Date()) async {
        guard !checking else { return }
        checkedSinceStart = true
        checking = true
        defer { checking = false }
        let settings = await settings()
        var stored = (try? await load(Self.statusKey, as: [String: ServerUpdate].self)) ?? [:]
        for status in await statusBoard.snapshot {
            let result: ServerUpdate
            switch status.kind {
            case .plex: result = await checkPlex(status, channel: settings.plexChannel, now: now)
            case .silo: result = await checkSilo(status, now: now)
            default: continue
            }
            let before = stored[status.id]
            stored[status.id] = result
            if result.upToDate == false, before?.latest != result.latest || before?.upToDate != false {
                await alerts.raise(StarkAlert(
                    kind: .serverUpdate, serverID: status.id, serverName: status.name,
                    title: "\(status.name): update available",
                    body: status.kind == .silo
                        ? "Silo \(result.latest ?? "has a newer image") is out, \(result.behindBy.map { "\($0) \($0 == 1 ? "commit" : "commits")" } ?? "newer") ahead of this server's \(result.current ?? "build")."
                        : "Plex Media Server \(result.latest ?? "") is out. This server runs \(result.current ?? "an older version").",
                    severity: .info
                ))
            }
        }
        try? await store(Self.statusKey, stored)
    }

    // MARK: Plex

    func checkPlex(_ status: ServerStatus, channel: UpdateSettings.PlexChannel, now: Date) async -> ServerUpdate {
        var update = ServerUpdate(serverID: status.id, current: status.version, checkedAt: now)
        var components = URLComponents(string: "https://plex.tv/api/downloads/5.json")!
        var headers: [(name: String, value: String)] = [("Accept", "application/json")]
        if channel == .beta {
            components.queryItems = [URLQueryItem(name: "channel", value: "plexpass")]
            if let token = try? await servers.plexAccountToken(serverID: status.id) { headers.append(("X-Plex-Token", token)) }
        }
        do {
            let response = try await transport.send(HTTPRequestData(url: components.url!, headers: headers, timeout: .seconds(20)))
            guard response.status == 200 else { throw ServerClientError.httpStatus(response.status) }
            let release = try Self.plexRelease(response.body)
            update.latest = release.version
            update.releasedAt = release.releasedAt
            update.notes = release.notes.isEmpty ? nil : release.notes
            update.notesURL = "https://forums.plex.tv/t/plex-media-server/30447"
            if let current = status.version { update.upToDate = Self.compareVersions(current, release.version) >= 0 }
        } catch {
            update.problem = "Stark couldn't read plex.tv's list of releases (\(Self.short(error)))."
        }
        return update
    }

    /// The Linux release from plex.tv's downloads list. Docker images run the Linux build.
    static func plexRelease(_ data: Data) throws -> (version: String, releasedAt: Date?, notes: [UpdateNotes]) {
        struct Downloads: Decodable {
            struct Platform: Decodable {
                var version: String
                var release_date: Double?
                var items_added: String?
                var items_fixed: String?
            }
            var computer: [String: Platform]
        }
        let downloads = try JSONDecoder().decode(Downloads.self, from: data)
        guard let linux = downloads.computer["Linux"] ?? downloads.computer.values.first else {
            throw ServerClientError.invalidResponse("no Linux release listed")
        }
        var notes: [UpdateNotes] = []
        let added = noteLines(linux.items_added), fixed = noteLines(linux.items_fixed)
        if !added.isEmpty { notes.append(UpdateNotes(title: "New", items: added)) }
        if !fixed.isEmpty { notes.append(UpdateNotes(title: "Fixed", items: fixed)) }
        return (linux.version, linux.release_date.map { Date(timeIntervalSince1970: $0) }, notes)
    }

    /// Plex lists notes one per line, some starting with "- " or "(Area) ". At most 100 lines.
    static func noteLines(_ text: String?) -> [String] {
        guard let text else { return [] }
        return text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .map { $0.hasPrefix("- ") ? String($0.dropFirst(2)) : $0 }
            .filter { !$0.isEmpty }
            .prefix(100)
            .map { String($0.prefix(500)) }
    }

    /// Compares "1.43.6.11212-abcdef" style versions by their numbers. Negative when `a` is older.
    static func compareVersions(_ a: String, _ b: String) -> Int {
        func numbers(_ value: String) -> [Int] {
            let head = value.split(separator: "-").first.map(String.init) ?? value
            return head.split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
        }
        let left = numbers(a), right = numbers(b)
        for index in 0..<max(left.count, right.count) {
            let l = index < left.count ? left[index] : 0, r = index < right.count ? right[index] : 0
            if l != r { return l < r ? -1 : 1 }
        }
        return 0
    }

    // MARK: Silo

    func checkSilo(_ status: ServerStatus, now: Date) async -> ServerUpdate {
        var update = ServerUpdate(serverID: status.id, current: status.version, checkedAt: now)
        guard let revision = status.version.flatMap(Self.revision) else {
            update.problem = "Silo didn't report which revision it was built from."
            return update
        }
        let build = status.version.flatMap(Self.buildNumber)
        do {
            // Silo publishes an image (latest, build-N) only after its tests pass, so main is often
            // ahead of anything you can pull. Compare with the newest published image instead.
            let image = try await newestSiloImage()
            update.latest = "build \(image.build)"
            update.releasedAt = image.date
            let sameCommit = image.sha.lowercased().hasPrefix(revision.lowercased())
            if sameCommit || (build.map { $0 >= image.build } ?? false) {
                update.upToDate = true
                update.behindBy = 0
            } else {
                let compare = try Self.siloCompare(try await github("compare/\(revision)...\(image.sha)"))
                update.upToDate = compare.aheadBy == 0
                update.behindBy = compare.aheadBy
                if compare.aheadBy > 0 {
                    update.notes = compare.changes.isEmpty ? nil : [UpdateNotes(title: "Changes", items: compare.changes)]
                    update.notesURL = "https://github.com/Silo-Server/silo-server/compare/\(revision)...\(image.sha)"
                }
            }
            // Commits on main that no published image has yet. Informational only.
            if let pending = try? Self.siloCompare(try await github("compare/\(image.sha)...main")) {
                update.pendingCommits = pending.aheadBy
            }
        } catch {
            update.problem = "Stark couldn't compare this build with Silo's published images (\(Self.short(error)))."
        }
        return update
    }

    /// The newest Silo image you can pull: `latest` on GitHub's container registry, read from the
    /// labels Silo's build gives it (its build-N version and the commit it was built from). Four
    /// small requests, once a day; the registry lets anyone read a public image.
    func newestSiloImage() async throws -> (build: Int, sha: String, date: Date?) {
        let registry = "https://ghcr.io/v2/silo-server/silo-server"
        let token = try Self.registryToken(try await fetch("https://ghcr.io/token?scope=repository:silo-server/silo-server:pull", headers: []))
        let auth = ("Authorization", "Bearer \(token)")
        let accept = ("Accept", [
            "application/vnd.oci.image.index.v1+json", "application/vnd.docker.distribution.manifest.list.v2+json",
            "application/vnd.oci.image.manifest.v1+json", "application/vnd.docker.distribution.manifest.v2+json",
        ].joined(separator: ", "))
        var manifest = try await fetch("\(registry)/manifests/latest", headers: [auth, accept])
        if let platform = try Self.platformManifest(manifest) {
            manifest = try await fetch("\(registry)/manifests/\(platform)", headers: [auth, accept])
        }
        let config = try Self.configDigest(manifest)
        // The registry answers with a redirect to its storage; the token isn't passed on there.
        return try Self.siloImageLabels(try await fetch("\(registry)/blobs/\(config)", headers: [auth]))
    }

    private func github(_ path: String) async throws -> Data {
        try await fetch("https://api.github.com/repos/Silo-Server/silo-server/\(path)", headers: [("Accept", "application/vnd.github+json")])
    }

    private func fetch(_ address: String, headers: [(String, String)]) async throws -> Data {
        guard let url = URL(string: address) else { throw ServerClientError.invalidResponse("bad address") }
        let response = try await transport.send(HTTPRequestData(
            url: url, headers: headers.map { (name: $0.0, value: $0.1) } + [("User-Agent", "Stark")], timeout: .seconds(20)
        ))
        guard response.status == 200 else { throw ServerClientError.httpStatus(response.status) }
        return response.body
    }

    static func registryToken(_ data: Data) throws -> String {
        struct Token: Decodable { var token: String }
        return try JSONDecoder().decode(Token.self, from: data).token
    }

    /// For a multi-platform image, the digest of its linux/amd64 image (else the first real one).
    static func platformManifest(_ data: Data) throws -> String? {
        struct Index: Decodable {
            struct Entry: Decodable {
                struct Platform: Decodable { var os: String?; var architecture: String? }
                var digest: String
                var platform: Platform?
            }
            var manifests: [Entry]?
        }
        guard let entries = try JSONDecoder().decode(Index.self, from: data).manifests else { return nil }
        let real = entries.filter { $0.platform?.os == "linux" }
        guard let chosen = real.first(where: { $0.platform?.architecture == "amd64" }) ?? real.first else {
            throw ServerClientError.invalidResponse("no Linux image")
        }
        guard chosen.digest.hasPrefix("sha256:"), chosen.digest.allSatisfy({ $0.isLetter || $0.isNumber || $0 == ":" }) else {
            throw ServerClientError.invalidResponse("odd digest")
        }
        return chosen.digest
    }

    static func configDigest(_ data: Data) throws -> String {
        struct Manifest: Decodable {
            struct Config: Decodable { var digest: String }
            var config: Config
        }
        let digest = try JSONDecoder().decode(Manifest.self, from: data).config.digest
        guard digest.hasPrefix("sha256:"), digest.allSatisfy({ $0.isLetter || $0.isNumber || $0 == ":" }) else {
            throw ServerClientError.invalidResponse("odd digest")
        }
        return digest
    }

    /// The build number (`org.opencontainers.image.version`, "build-N") and commit
    /// (`org.opencontainers.image.revision`) Silo's build labels its image with.
    static func siloImageLabels(_ data: Data) throws -> (build: Int, sha: String, date: Date?) {
        struct Blob: Decodable {
            struct Config: Decodable { var Labels: [String: String]? }
            var config: Config?
            var created: String?
        }
        let blob = try JSONDecoder().decode(Blob.self, from: data)
        let labels = blob.config?.Labels ?? [:]
        guard let build = labels["org.opencontainers.image.version"].flatMap(buildNumber),
              let sha = labels["org.opencontainers.image.revision"], sha.count >= 7, sha.allSatisfy(\.isHexDigit) else {
            throw ServerClientError.invalidResponse("the newest Silo image has no build number")
        }
        let created = labels["org.opencontainers.image.created"] ?? blob.created
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let plain = created.flatMap { formatter.date(from: $0) }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return (build, sha, plain ?? created.flatMap { formatter.date(from: $0) })
    }

    /// The build number in Silo's build text, such as "build 3105 (0a631fb9)".
    static func buildNumber(_ version: String) -> Int? {
        guard let range = version.range(of: "build[ -]?[0-9]+", options: [.regularExpression, .caseInsensitive]) else { return nil }
        return Int(version[range].filter(\.isNumber))
    }

    /// The hex revision in Silo's build text, such as "build 3105 (0a631fb9)".
    static func revision(_ version: String) -> String? {
        guard let range = version.range(of: "[0-9a-f]{7,40}", options: .regularExpression) else { return nil }
        return String(version[range])
    }

    static func siloCompare(_ data: Data) throws -> (aheadBy: Int, latest: String?, latestDate: Date?, changes: [String]) {
        struct Compare: Decodable {
            struct Commit: Decodable {
                struct Detail: Decodable {
                    struct Person: Decodable { var date: String? }
                    var committer: Person?
                    var message: String?
                }
                var sha: String
                var commit: Detail?
            }
            var ahead_by: Int
            var commits: [Commit]?
            var base_commit: Commit?
        }
        let compare = try JSONDecoder().decode(Compare.self, from: data)
        let newest = compare.commits?.last ?? compare.base_commit
        let date = newest?.commit?.committer?.date.flatMap { ISO8601DateFormatter().date(from: $0) }
        // Each commit's first line, newest first, leaving out merge commits. At most 100.
        let changes = (compare.commits ?? []).reversed()
            .compactMap { $0.commit?.message?.split(whereSeparator: \.isNewline).first.map { String($0.prefix(300)) } }
            .filter { !$0.hasPrefix("Merge ") }
            .prefix(100)
        return (compare.ahead_by, newest?.sha, date, Array(changes))
    }

    /// A short reason for a failed check, without TLS internals.
    static func short(_ error: Error) -> String {
        switch error as? ServerClientError {
        case .httpStatus(403)?, .forbidden?: return "refused, possibly a rate limit; Stark tries again tomorrow"
        case .httpStatus(404)?, .notFound?: return "not found"
        case .httpStatus(let code)?: return "HTTP \(code)"
        case .unreachable?: return "couldn't connect"
        case .invalidResponse?: return "unexpected reply"
        default: return "couldn't connect"
        }
    }

    // MARK: Storage

    private func load<T: Decodable>(_ key: String, as type: T.Type) async throws -> T? {
        guard let raw = try await database.query("SELECT value FROM settings WHERE key = ?", [.text(key)]).first?.column("value")?.string else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(T.self, from: Data(raw.utf8))
    }

    private func store<T: Encodable>(_ key: String, _ value: T) async throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let json = String(decoding: try encoder.encode(value), as: UTF8.self)
        try await database.query(
            "INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", [.text(key), .text(json)]
        )
    }
}

/// Checks for updates once a day while update monitoring is on.
struct UpdateService: Service {
    let checker: UpdateChecker

    func run() async throws {
        try? await Task.sleep(for: .seconds(60))
        while !Task.isShuttingDownGracefully, !Task.isCancelled {
            await checker.tick()
            try await Task.sleep(for: .seconds(600))
        }
    }
}

func addUpdateRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    group.get("updates") { _, _ -> UpdateReport in
        await services.updates.report()
    }

    group.put("updates/settings") { request, context -> UpdateReport in
        let settings = try await request.decode(as: UpdateSettings.self, context: context)
        let before = await services.updates.settings()
        try await services.updates.save(settings)
        await services.audit.record("updates.settings", detail: "\(settings.enabled ? "on" : "off"), plex \(settings.plexChannel.rawValue)", ip: context.clientIP)
        // Turning it on, or changing Plex's channel, checks at once.
        if settings.enabled, !before.enabled || before.plexChannel != settings.plexChannel {
            await services.updates.checkAll()
        }
        return await services.updates.report()
    }

    group.post("updates/check") { _, _ -> UpdateReport in
        await services.updates.checkAll()
        return await services.updates.report()
    }
}
