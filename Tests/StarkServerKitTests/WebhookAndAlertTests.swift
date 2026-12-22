import Foundation
import HTTPTypes
import Hummingbird
import HummingbirdTesting
import Logging
import NIOCore
import PlexKit
import StarkCore
import Testing
@testable import StarkServerKit

/// Records requests and answers Apprise's /notify with 200.
final class RecordingTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [HTTPRequestData] = []
    var status = 200

    var requests: [HTTPRequestData] { lock.withLock { _requests } }

    func send(_ request: HTTPRequestData) async throws -> HTTPResponseData {
        lock.withLock { _requests.append(request) }
        return HTTPResponseData(status: status, body: Data("{}".utf8))
    }
}

@Suite struct WebhookAndAlertTests {
    struct Harness {
        let services: StarkServices
        let app: Application<RouterResponder<StarkRequestContext>>
        let transport: RecordingTransport
    }

    func withHarness(apprise: String? = "http://apprise:8000", _ body: (Harness) async throws -> Void) async throws {
        let configuration = StarkConfiguration(
            host: "127.0.0.1", port: 0,
            configDirectory: NSTemporaryDirectory(),
            resourcesDirectory: RouterTests.repositoryRoot,
            webDirectory: "/nonexistent",
            secretKeyBase64: Data(repeating: 7, count: 32).base64EncodedString(),
            appriseURL: apprise
        )
        var logger = Logger(label: "stark-test")
        logger.logLevel = .critical
        let transport = RecordingTransport()
        let services = try await StarkApplication.makeServices(configuration: configuration, logger: logger, transport: transport, inMemoryDatabase: true)
        let harness = Harness(
            services: services,
            app: Application(router: buildRouter(services), configuration: .init(address: .hostname("127.0.0.1", port: 0)), logger: logger),
            transport: transport
        )
        do {
            try await body(harness)
        } catch {
            try? await services.database.close()
            throw error
        }
        try await services.database.close()
    }

    /// Stores a Plex server directly, without contacting Plex.
    static func addPlexServer(_ services: StarkServices, id: String = "srv-1", uuid: String = "abc123") async throws {
        let credential = try services.secrets.seal(json: PlexCredential(serverToken: "t", accountToken: "a"))
        try await services.database.query(
            "INSERT INTO servers (id, kind, name, remote_id, connections_json, credential_sealed, details_json, created_at) VALUES (?, 'plex', 'RIVENDELL', ?, '[]', ?, '{\"hasPlexPass\":true}', 0)",
            [.text(id), .text(uuid), .text(credential)]
        )
    }

    static func signIn(_ harness: Harness, _ client: some TestClientProtocol) async throws -> String {
        let code = try #require(await harness.services.setupGate.code)
        let cookie = try await client.execute(
            uri: "/api/setup", method: .post, headers: RouterTests.json,
            body: RouterTests.body(["setupCode": code, "username": "owner", "password": "a long enough password"])
        ) { RouterTests.sessionCookie(from: $0) }
        return try #require(cookie)
    }

    static func webhookBody(event: String, uuid: String = "abc123", title: String = "Heat") -> (HTTPFields, ByteBuffer) {
        let json = """
        {"event":"\(event)","Account":{"title":"ian"},"Server":{"title":"RIVENDELL","uuid":"\(uuid)"},
         "Player":{"title":"Apple TV","local":true},"Metadata":{"type":"movie","title":"\(title)","year":1995,"librarySectionTitle":"Movies"}}
        """
        var data = Data("--BOUNDARY\r\nContent-Disposition: form-data; name=\"payload\"\r\nContent-Type: application/json\r\n\r\n".utf8)
        data.append(Data(json.utf8))
        data.append(Data("\r\n--BOUNDARY\r\nContent-Disposition: form-data; name=\"thumb\"; filename=\"p.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8))
        data.append(Data([0xFF, 0xD8, 0xFF, 0xD9]))
        data.append(Data("\r\n--BOUNDARY--\r\n".utf8))
        return ([.contentType: "multipart/form-data; boundary=BOUNDARY"], ByteBuffer(bytes: data))
    }

    @Test func webhookNeedsTheSecret() async throws {
        try await withHarness { harness in try await harness.app.test(.live) { client in
            let (headers, body) = Self.webhookBody(event: "library.new")
            try await client.execute(uri: "/api/webhooks/plex/wrong", method: .post, headers: headers, body: body) { response in
                #expect(response.status == .notFound)
            }
            let secret = try await harness.services.plexWebhooks.secret()
            #expect(secret.count >= 40)
            // Multipart from Plex passes the origin check, which refuses other non-JSON posts.
            try await client.execute(uri: "/api/webhooks/plex/\(secret)", method: .post, headers: headers, body: body) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(uri: "/api/webhooks/plex/\(secret)", method: .post, headers: RouterTests.json, body: ByteBuffer(string: "{}")) { response in
                #expect(response.status == .badRequest)
            }
            // Settings need a signed-in owner.
            try await client.execute(uri: "/api/settings/webhooks/plex", method: .get) { response in
                #expect(response.status == .unauthorized)
            }
        }}
    }

    @Test func repeatedWrongSecretsAreLockedOut() async throws {
        try await withHarness { harness in try await harness.app.test(.live) { client in
            let (headers, body) = Self.webhookBody(event: "library.new")
            for _ in 0..<10 {
                try await client.execute(uri: "/api/webhooks/plex/guess", method: .post, headers: headers, body: body) { _ in }
            }
            let secret = try await harness.services.plexWebhooks.secret()
            try await client.execute(uri: "/api/webhooks/plex/\(secret)", method: .post, headers: headers, body: body) { response in
                #expect(response.status == .tooManyRequests)
            }
        }}
    }

    @Test func alertsAreOffUntilTurnedOn() async throws {
        try await withHarness { harness in
            try await Self.addPlexServer(harness.services)
            let service = harness.services.plexWebhooks
            let payload = try PlexWebhookParser.parse(
                body: Data(Self.webhookBody(event: "library.new").1.readableBytesView),
                contentType: "multipart/form-data; boundary=BOUNDARY"
            )
            #expect(try await service.receive(payload) == .accepted(.plexLibraryNew))
            #expect(harness.transport.requests.isEmpty)
            #expect(try await harness.services.alerts.recentEvents().isEmpty)
            #expect(try await service.lastReceived()["srv-1"]?.event == "library.new")

            _ = try await harness.services.alerts.update(["plex.library.new": AlertRoute(apprise: true, events: true)])
            try await service.receive(payload)
            // Held for grouping until the quiet period passes.
            #expect(harness.transport.requests.isEmpty)
            await harness.services.newMedia.flushAll()
            let sent = try #require(harness.transport.requests.first)
            #expect(sent.url.absoluteString == "http://apprise:8000/notify/apprise")
            let json = try #require(try JSONSerialization.jsonObject(with: sent.body ?? Data()) as? [String: String])
            #expect(json["title"] == "New on RIVENDELL")
            #expect(json["body"] == "Heat (1995) added to Movies.")
            let events = try await harness.services.alerts.recentEvents()
            #expect(events.count == 1)
            #expect(events[0].apprise == "sent")
            #expect(await harness.services.eventFeed.recent.count == 1)

            // Events page only.
            _ = try await harness.services.alerts.update(["plex.library.new": AlertRoute(apprise: false, events: true)])
            // The same movie again is a repeat and sends nothing; a new one goes to Events only.
            try await service.receive(payload)
            await harness.services.newMedia.flushAll()
            #expect(try await harness.services.alerts.recentEvents().count == 1)
            try await service.receive(try PlexWebhookParser.parse(
                body: Data(Self.webhookBody(event: "library.new", title: "Ronin").1.readableBytesView),
                contentType: "multipart/form-data; boundary=BOUNDARY"
            ))
            await harness.services.newMedia.flushAll()
            #expect(harness.transport.requests.count == 1)
            #expect(try await harness.services.alerts.recentEvents().first?.apprise == "off")
        }
    }

    @Test func changesMadeInStarkAlertByDefault() async throws {
        try await withHarness { harness in
            let routes = await harness.services.alerts.routes()
            for kind in [AlertKind.itemRated, .favoriteAdded, .favoriteRemoved, .collectionAdded, .collectionRemoved] {
                #expect(routes[kind] == AlertRoute(apprise: true, events: true))
                #expect(kind.source == .ratings)
            }
            #expect(routes[.streamStarted] == AlertRoute())
            #expect(routes[.plexRate] == AlertRoute())

            let lists = harness.services.lists
            let plex = ServerStatus(id: "p", kind: .plex, name: "RIVENDELL")
            let silo = ServerStatus(id: "s", kind: .silo, name: "HOBBITON")
            await lists.raiseFavorite(plex, itemID: "10", title: "Heat", list: "Watchlist", on: true)
            await lists.raiseFavorite(silo, itemID: "m1", title: nil, list: "Favorites", on: false)
            await lists.raiseCollection(plex, itemID: "19", title: "Silo · Season 1", collection: "Sci-Fi", on: true, isNew: true)
            await lists.raiseCollection(silo, itemID: "s1", title: "Silo", collection: "Sci-Fi", on: false, isNew: false)
            let events = try await harness.services.alerts.recentEvents()
            #expect(events.map(\.kind) == ["collection.removed", "collection.added", "favorite.removed", "favorite.added"])
            #expect(events.map(\.title) == [
                "Removed Silo from Sci-Fi", "Added Silo · Season 1 to the new collection Sci-Fi",
                "Removed a title from Favorites", "Added Heat to Watchlist",
            ])
            #expect(events[3].body == "Your Plex Watchlist, from RIVENDELL.")
            #expect(events.allSatisfy { $0.apprise == "sent" })

            // Switched off: nothing is sent or listed.
            _ = try await harness.services.alerts.update(["favorite.added": AlertRoute()])
            await lists.raiseFavorite(plex, itemID: "10", title: "Heat", list: "Watchlist", on: true)
            #expect(try await harness.services.alerts.recentEvents().count == 4)
            #expect(await harness.services.alerts.routes()[.favoriteRemoved] == AlertRoute(apprise: true, events: true))
        }
    }

    @Test func unknownServersAndPlaybackDontAlert() async throws {
        try await withHarness { harness in
            try await Self.addPlexServer(harness.services)
            let all = Dictionary(uniqueKeysWithValues: AlertKind.allCases.map { ($0.rawValue, AlertRoute(apprise: true, events: true)) })
            _ = try await harness.services.alerts.update(all)
            let parse = { (event: String, uuid: String) in
                try PlexWebhookParser.parse(
                    body: Data(Self.webhookBody(event: event, uuid: uuid).1.readableBytesView),
                    contentType: "multipart/form-data; boundary=BOUNDARY"
                )
            }
            #expect(try await harness.services.plexWebhooks.receive(parse("library.new", "other")) == .unknownServer)
            #expect(try await harness.services.plexWebhooks.receive(parse("media.play", "abc123")) == .accepted(nil))
            #expect(harness.transport.requests.isEmpty)
            #expect(try await harness.services.plexWebhooks.receive(parse("admin.database.corrupted", "abc123")) == .accepted(.plexDatabaseCorrupted))
            #expect(try await harness.services.alerts.recentEvents().first?.severity == "failure")
        }
    }

    @Test func postersAreAttachedOnlyWhenSwitchedOn() async throws {
        try await withHarness { harness in
            let alerts = harness.services.alerts
            _ = try await alerts.update(["plex.library.new": AlertRoute(apprise: true, events: false)])
            await alerts.setPosterLoader { server, image in
                #expect(server == "p")
                #expect(image == "/library/metadata/9/thumb/1")
                return NotificationAttachment(data: Data([0xFF, 0xD8, 0xFF]), contentType: "image/jpeg", filename: "poster.jpg")
            }
            let alert = StarkAlert(kind: .plexLibraryNew, serverID: "p", title: "New on RIVENDELL", body: "Dune was added.",
                                   posterImage: "/library/metadata/9/thumb/1")

            // Off by default: plain JSON.
            await alerts.raise(alert)
            let plain = try #require(harness.transport.requests.last)
            #expect(plain.headers.contains { $0.name == "Content-Type" && $0.value == "application/json" })

            try await harness.services.notifier.save(NotificationSettings(appriseKey: "stark", attachPosters: true))
            await alerts.raise(alert)
            let withPoster = try #require(harness.transport.requests.last)
            let type = try #require(withPoster.headers.first { $0.name == "Content-Type" }?.value)
            #expect(type.hasPrefix("multipart/form-data; boundary="))
            #expect(withPoster.url.absoluteString == "http://apprise:8000/notify/stark")
            let body = String(decoding: try #require(withPoster.body), as: UTF8.self)
            #expect(body.contains("name=\"attach\"; filename=\"poster.jpg\""))
            #expect(body.contains("name=\"title\"\r\n\r\nNew on RIVENDELL\r\n"))
        }
    }

    @Test func eventsPageBackAndKeepAPeriod() async throws {
        try await withHarness { harness in
            let alerts = harness.services.alerts
            _ = try await alerts.update(["plex.library.new": AlertRoute(apprise: false, events: true)])
            for title in ["One", "Two", "Three"] {
                await alerts.raise(StarkAlert(kind: .plexLibraryNew, serverID: "p", title: title, body: "b"))
            }
            let first = try await alerts.recentEvents(limit: 2)
            #expect(first.map(\.title) == ["Three", "Two"])
            #expect(try await alerts.recentEvents(limit: 2, before: first.last?.id).map(\.title) == ["One"])
            #expect(try await alerts.recentEvents(since: Date().addingTimeInterval(-60)).count == 3)
            #expect(try await alerts.recentEvents(since: Date().addingTimeInterval(60)).isEmpty)
            let now = Date()
            #expect(EventsResponse.since(period: "week", now: now) == now.addingTimeInterval(-7 * 86400))
            #expect(EventsResponse.since(period: "all", now: now) == nil)
            #expect(EventsResponse.since(period: nil, now: now) == nil)
        }
    }

    @Test func eventsFilterAndClearByServer() async throws {
        try await withHarness { harness in
            let alerts = harness.services.alerts
            _ = try await alerts.update(["plex.library.new": AlertRoute(apprise: false, events: true)])
            await alerts.raise(StarkAlert(kind: .plexLibraryNew, serverID: "p", title: "Plex", body: "b"))
            await alerts.raise(StarkAlert(kind: .plexLibraryNew, serverID: "s", title: "Silo", body: "b"))
            await alerts.raise(StarkAlert(kind: .plexLibraryNew, title: "Stark", body: "b"))
            #expect(try await alerts.recentEvents(serverID: "s").map(\.title) == ["Stark", "Silo"])
            try await alerts.clearEvents(serverID: "p")
            #expect(try await alerts.recentEvents().map(\.title) == ["Stark", "Silo"])
            #expect(await harness.services.eventFeed.recent.map(\.title) == ["Stark", "Silo"])
        }
    }

    @Test func webhookPosterIsTheShowsForAnEpisode() throws {
        let json = """
        {"event":"library.new","Metadata":{"type":"episode","title":"Pilot","thumb":"/e","parentThumb":"/s","grandparentThumb":"/show"}}
        """
        let payload = try JSONDecoder().decode(PlexWebhookPayload.self, from: Data(json.utf8))
        let alert = try #require(PlexWebhookService.alert(for: payload, event: .libraryNew, serverID: "p", serverName: "W"))
        #expect(alert.posterImage == "/show")
    }

    @Test func plexRatingAlertShowsStars() throws {
        let json = """
        {"event":"media.rate","rating":7,"Account":{"title":"Ian"},"Metadata":{"type":"movie","title":"Heat","year":1995}}
        """
        let payload = try JSONDecoder().decode(PlexWebhookPayload.self, from: Data(json.utf8))
        let alert = try #require(PlexWebhookService.alert(for: payload, event: .mediaRate, serverID: "p", serverName: "RIVENDELL"))
        #expect(alert.body == "Rated ★★★½ on RIVENDELL.")
    }

    @Test func appriseThrottlesBursts() async throws {
        try await withHarness { harness in
            _ = try await harness.services.alerts.update(["plex.library.new": AlertRoute(apprise: true, events: true)])
            let now = Date()
            for index in 0..<15 {
                await harness.services.alerts.raise(StarkAlert(kind: .plexLibraryNew, title: "New \(index)", body: "b"), now: now)
            }
            #expect(harness.transport.requests.count == AlertCenter.throttleLimit)
            let events = try await harness.services.alerts.recentEvents()
            #expect(events.count == 15)
            #expect(events.first?.apprise == "throttled")
        }
    }

    @Test func withoutAppriseEventsStillRecord() async throws {
        try await withHarness(apprise: nil) { harness in
            _ = try await harness.services.alerts.update(["server.offline": AlertRoute(apprise: true, events: true)])
            await harness.services.alerts.raise(StarkAlert(kind: .serverOffline, title: "x", body: "y"))
            #expect(harness.transport.requests.isEmpty)
            #expect(try await harness.services.alerts.recentEvents().first?.apprise == "no_apprise")
        }
    }

    @Test func healthAlertsNeedTwoFailedChecks() async throws {
        try await withHarness { harness in
            _ = try await harness.services.alerts.update([
                "server.offline": AlertRoute(apprise: false, events: true),
                "server.online": AlertRoute(apprise: false, events: true),
            ])
            let health = HealthAlerts(alerts: harness.services.alerts)
            func status(_ health: ServerHealth, _ seconds: Double) -> ServerStatus {
                ServerStatus(id: "s", kind: .silo, name: "Silo", health: health, checkedAt: Date(timeIntervalSince1970: seconds))
            }
            await health.observe([status(.online, 1)])
            await health.observe([status(.offline, 2)])
            #expect(try await harness.services.alerts.recentEvents().isEmpty)
            await health.observe([status(.offline, 2)]) // same check again: not counted
            #expect(try await harness.services.alerts.recentEvents().isEmpty)
            await health.observe([status(.offline, 3)])
            #expect(try await harness.services.alerts.recentEvents().map(\.kind) == ["server.offline"])
            await health.observe([status(.offline, 4)])
            await health.observe([status(.online, 5)])
            #expect(try await harness.services.alerts.recentEvents().map(\.kind) == ["server.online", "server.offline"])
        }
    }

    static func routes(_ body: ByteBuffer) -> [String: AlertRoute] {
        struct Row: Decodable { var kind: String; var apprise: Bool; var events: Bool }
        struct Body: Decodable { var alerts: [Row] }
        let rows = (try? JSONDecoder().decode(Body.self, from: Data(buffer: body)))?.alerts ?? []
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.kind, AlertRoute(apprise: $0.apprise, events: $0.events)) })
    }

    @Test func settingsRoutes() async throws {
        try await withHarness { harness in try await harness.app.test(.live) { client in
            let session = try await Self.signIn(harness, client)
            var headers = RouterTests.json
            headers[.cookie] = session
            try await client.execute(uri: "/api/settings/alerts", method: .get, headers: [.cookie: session]) { response in
                let text = String(buffer: response.body)
                #expect(text.contains(#""kind":"stream.started""#))
                #expect(text.contains(#""appriseConfigured":true"#))
                let routes = Self.routes(response.body)
                #expect(routes["stream.started"]?.apprise == false)
                #expect(routes["rating.set"] == AlertRoute(apprise: true, events: true))
                #expect(routes.filter { $0.value.apprise }.keys.sorted() ==
                    ["collection.added", "collection.removed", "favorite.added", "favorite.removed", "rating.set"])
            }
            try await client.execute(
                uri: "/api/settings/alerts", method: .put, headers: headers,
                body: ByteBuffer(string: #"{"alerts":{"stream.started":{"apprise":true,"events":false}}}"#)
            ) { response in
                #expect(response.status == .ok)
                #expect(Self.routes(response.body)["stream.started"] == AlertRoute(apprise: true, events: false))
            }
            try await client.execute(
                uri: "/api/settings/alerts", method: .put, headers: headers,
                body: ByteBuffer(string: #"{"alerts":{"nope":{"apprise":true,"events":false}}}"#)
            ) { response in
                #expect(response.status == .badRequest)
            }
            let path = try await client.execute(uri: "/api/settings/webhooks/plex", method: .get, headers: [.cookie: session]) { response in
                _ = try JSONDecoder().decode([String: AnyCodableIgnored].self, from: Data(buffer: response.body))
                return String(buffer: response.body)
            }
            #expect(path.contains(#"webhooks\/plex\/"#))
            let old = try await harness.services.plexWebhooks.secret()
            try await client.execute(uri: "/api/settings/webhooks/plex/secret", method: .post, headers: headers, body: ByteBuffer(string: "{}")) { response in
                #expect(response.status == .ok)
            }
            #expect(try await harness.services.plexWebhooks.secret() != old)
            #expect(await !harness.services.plexWebhooks.matches(secret: old))
            try await client.execute(
                uri: "/api/settings/notifications", method: .put, headers: headers,
                body: ByteBuffer(string: #"{"appriseKey":"../admin","appriseTag":null}"#)
            ) { response in
                #expect(response.status == .badRequest)
            }
            try await client.execute(
                uri: "/api/settings/notifications", method: .put, headers: headers,
                body: ByteBuffer(string: #"{"appriseKey":"stark","appriseTag":"phones"}"#)
            ) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(uri: "/api/settings/notifications/test", method: .post, headers: headers, body: ByteBuffer(string: "{}")) { response in
                #expect(String(buffer: response.body).contains(#""sent":true"#))
            }
            let sent = try #require(harness.transport.requests.last)
            #expect(sent.url.absoluteString == "http://apprise:8000/notify/stark")
            #expect(String(decoding: sent.body ?? Data(), as: UTF8.self).contains(#""tag":"phones""#))
            try await client.execute(uri: "/api/activity", method: .get, headers: [.cookie: session]) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(uri: "/api/servers/none/poster?p=/library/x", method: .get, headers: [.cookie: session]) { response in
                #expect(response.status == .notFound)
            }
        }}
    }
}

/// Decodes any JSON value, to check a body is valid JSON.
struct AnyCodableIgnored: Decodable {
    init(from decoder: any Decoder) throws {}
}

@Suite struct StreamAlertTextTests {
    @Test func describesStreams() {
        let session = NowPlayingSession(
            id: "s:1", serverID: "s", user: "ian", title: "Pilot", subtitle: "Severance · S1 E1", state: .playing,
            positionSeconds: 1500, durationSeconds: 3000, player: .init(name: "Apple TV"), decision: .transcode
        )
        let server = ServerStatus(id: "s", kind: .plex, name: "RIVENDELL")
        let started = ActivityMonitor.alert(.streamStarted, session, server: server)
        #expect(started.title == "ian started Severance · S1 E1 · Pilot")
        #expect(started.body == "RIVENDELL · Apple TV · Transcode")
        let stopped = ActivityMonitor.alert(.streamStopped, session, server: server)
        #expect(stopped.body == "RIVENDELL · Apple TV · Transcode · 50% watched")
    }
}
