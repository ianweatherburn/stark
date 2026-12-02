import Foundation
import HTTPTypes
import Hummingbird
import HummingbirdTesting
import NIOCore
import StarkCore
import Testing
@testable import StarkServerKit

@Suite struct StarkUsersTests {
    @Test func everyPathHasARequirement() {
        func rule(_ method: HTTPRequest.Method, _ path: String) -> Requirement { AccessRules.requirement(method: method, path: path) }
        // Reading is open; changing anything unlisted is admin-only.
        #expect(rule(.get, "/api/history") == .anyone)
        #expect(rule(.post, "/api/something/new") == .admin)
        #expect(rule(.get, "/api/settings/alerts") == .admin)
        #expect(rule(.get, "/api/settings/links") == .anyone)
        #expect(rule(.put, "/api/settings/links") == .admin)
        #expect(rule(.get, "/api/stark/users") == .admin)
        #expect(rule(.post, "/api/auth/password") == .owner)
        #expect(rule(.put, "/api/auth/pin") == .anyone)
        #expect(rule(.delete, "/api/events/alerts") == .admin)
        #expect(rule(.get, "/api/events/alerts") == .anyone)
        // Your own ratings and hearts.
        #expect(rule(.put, "/api/servers/p/items/10/rating") == .anyone)
        #expect(rule(.put, "/api/servers/p/items/10/favorite") == .anyone)
        #expect(rule(.post, "/api/servers/p/lists/lookup") == .anyone)
        // Permission groups.
        #expect(rule(.post, "/api/servers/p/sessions/stop") == .permission(.streamControl))
        #expect(rule(.get, "/api/manage/p") == .permission(.userManagement))
        #expect(rule(.put, "/api/stats/people/3") == .permission(.userManagement))
        #expect(rule(.post, "/api/servers/p/maintenance/clean") == .permission(.serverManagement))
        #expect(rule(.get, "/api/servers/p/tasks") == .permission(.serverDetails))
        #expect(rule(.post, "/api/servers/p/tasks/t/run") == .permission(.serverManagement))
        #expect(rule(.get, "/api/servers/p/maintenance") == .permission(.serverManagement))
        #expect(rule(.post, "/api/servers/p/items/10/match") == .permission(.metadata))
        #expect(rule(.put, "/api/servers/p/items/10/collections/5") == .permission(.collections))
        #expect(rule(.get, "/api/servers/p/logs") == .permission(.monitoring))
        #expect(rule(.get, "/api/servers/p/resources") == .anyone)
        #expect(rule(.get, "/api/servers/p/resources/history") == .anyone)
        #expect(rule(.delete, "/api/servers/p") == .admin)
        #expect(rule(.put, "/api/servers/p/name") == .admin)
        #expect(rule(.put, "/api/features/p/libraries/layout") == .admin)
        #expect(rule(.post, "/api/features/p/libraries/count") == .anyone)
    }

    @Test func findsTheServersARequestNames() {
        #expect(AccessRules.serverIDs(path: "/api/servers/p/items/1", query: nil) == ["p"])
        #expect(AccessRules.serverIDs(path: "/api/features/s/recent", query: nil) == ["s"])
        #expect(AccessRules.serverIDs(path: "/api/history", query: "server=p&period=all") == ["p"])
        #expect(AccessRules.serverIDs(path: "/api/history", query: "server=all") == [])
        #expect(AccessRules.serverIDs(path: "/api/stats/poster/s/9", query: nil) == ["s"])
        #expect(AccessRules.serverIDs(path: "/api/servers", query: nil) == [])
    }

    @Test func wideStatsStayOnReachedServers() {
        var filter = StatsFilter(period: "all", server: nil, offsetMinutes: 0)
        filter.reach = ["s", "p"]
        let plays = filter.playsClause
        #expect(plays.sql.contains("p.server_id IN (?, ?)"))
        #expect(plays.binds == [.text("p"), .text("s")])
        #expect(filter.minutesClause.sql.contains("server_id IN (?, ?)"))
        filter.reach = []
        #expect(filter.playsClause.sql.contains("0 = 1"))
    }

    @Test func onlyOwnStreamsAreVisible() {
        func session(_ id: String, user: String) -> NowPlayingSession {
            NowPlayingSession(id: id, serverID: "p", user: user, title: "Heat", state: .playing, facts: PlayFacts(userID: user))
        }
        let scope = StarkServices.Visibility(person: 7, reach: ["p"], mine: [.init(serverID: "p", externalID: "42")])
        let shown = scope.activity([
            ServerActivity(serverID: "p", sessions: [session("a", user: "42"), session("b", user: "1")]),
            ServerActivity(serverID: "s", sessions: [session("c", user: "42")]),
        ])
        #expect(shown.map(\.serverID) == ["p"])
        #expect(shown[0].sessions.map(\.id) == ["a"])
        var everyone = scope
        everyone.allStreams = true
        let all = everyone.activity([
            ServerActivity(serverID: "p", sessions: [session("a", user: "42"), session("b", user: "1")]),
            ServerActivity(serverID: "s", sessions: [session("c", user: "42")]),
        ])
        #expect(all.map(\.serverID) == ["p"] && all[0].sessions.count == 2)
    }

    /// The test client connects from 127.0.0.1, which these tests list as the local network.
    @Test func localDevicesPickAProfileOnceOthersMayUseStark() async throws {
        try await RouterTests().withHarness(localNetworks: [IPNetwork("127.0.0.0/8")!]) { harness in
            let services = harness.services
            let code = try #require(await services.setupGate.code)
            try await services.database.query(
                "INSERT INTO servers (id, kind, name, remote_id, connections_json, credential_sealed, details_json, created_at) VALUES ('p', 'plex', 'RIVENDELL', 'm', '[]', 'x', '{}', 0), ('s', 'silo', 'HOBBITON', NULL, '[]', 'x', '{}', 0)"
            )
            await services.board.update(ServerStatus(id: "p", kind: .plex, name: "RIVENDELL"))
            await services.board.update(ServerStatus(id: "s", kind: .silo, name: "HOBBITON"))
            let gavin = try await services.watchHistory.accountID(serverID: "p", externalID: "42", name: "gavin")
            _ = try await services.watchHistory.accountID(serverID: "p", externalID: "1", name: "ian")
            let person = try #require(try await services.database.query("SELECT person_id FROM watch_accounts WHERE id = ?", [.integer(gavin)]).first?.column("person_id")?.integer)
            try await harness.app.test(.live) { client in
                try await client.execute(
                    uri: "/api/setup", method: .post, headers: RouterTests.json,
                    body: RouterTests.body(["setupCode": code, "username": "owner", "password": "a long enough password"])
                ) { response in #expect(response.status == .created) }

                // Only the owner may use Stark: a local device is the owner, as before.
                try await client.execute(uri: "/api/servers", method: .get) { response in #expect(response.status == .ok) }

                // Gavin is allowed: now a local device picks a profile first.
                try await services.users.setAccess(personID: person, allowed: true, admin: false)
                try await client.execute(uri: "/api/servers", method: .get) { response in #expect(response.status == .unauthorized) }
                try await client.execute(uri: "/api/auth/me", method: .get) { response in
                    #expect(String(buffer: response.body).contains(#""pickProfile":true"#))
                }
                try await client.execute(uri: "/api/auth/profiles", method: .get) { response in
                    let text = String(buffer: response.body)
                    #expect(text.contains(#""name":"owner""#) && text.contains(#""name":"gavin""#))
                    #expect(text.contains("\"avatarPersonId\":\(person)"))
                }
                // Pictures only for profiles the picker lists.
                try await client.execute(uri: "/api/auth/profiles/9999/avatar", method: .get) { response in #expect(response.status == .notFound) }

                // The owner needs a PIN, and has none yet.
                try await client.execute(
                    uri: "/api/auth/profiles/pick", method: .post, headers: RouterTests.json, body: ByteBuffer(string: #"{"personId":null}"#)
                ) { response in #expect(response.status == .forbidden) }

                // Gavin needs none, and sees only his own server and nothing admin-only.
                let cookie = try await client.execute(
                    uri: "/api/auth/profiles/pick", method: .post, headers: RouterTests.json, body: ByteBuffer(string: "{\"personId\":\(person)}")
                ) { response in
                    #expect(response.status == .ok)
                    let text = String(buffer: response.body)
                    #expect(text.contains(#""name":"gavin""#) && text.contains(#""admin":false"#))
                    return try #require(RouterTests.sessionCookie(from: response))
                }
                try await client.execute(uri: "/api/servers", method: .get, headers: [.cookie: cookie]) { response in
                    let text = String(buffer: response.body)
                    #expect(text.contains("RIVENDELL") && !text.contains("HOBBITON"))
                }
                try await client.execute(uri: "/api/settings/alerts", method: .get, headers: [.cookie: cookie]) { response in
                    #expect(response.status == .forbidden)
                }
                try await client.execute(uri: "/api/features/s/recent", method: .get, headers: [.cookie: cookie]) { response in
                    #expect(response.status == .notFound)
                }
                try await client.execute(uri: "/api/stark/users", method: .get, headers: [.cookie: cookie]) { response in
                    #expect(response.status == .forbidden)
                }
                try await client.execute(uri: "/api/servers/p/sessions/stop", method: .post, headers: [.cookie: cookie, .contentType: "application/json"], body: ByteBuffer(string: "{}")) { response in
                    #expect(response.status == .forbidden)
                }
                // An admin opens stream control to everyone: now it gets past the permission check.
                _ = try await services.users.setOpen(["stream_control": true])
                try await client.execute(uri: "/api/servers/p/sessions/stop", method: .post, headers: [.cookie: cookie, .contentType: "application/json"], body: ByteBuffer(string: "{}")) { response in
                    #expect(response.status != .forbidden)
                }

                // Everyone's history: Gavin's History covers every play on his servers once it's open.
                try await services.database.query(
                    "INSERT INTO plays (server_id, server_kind, session_key, origin, status, account_id, user_name, title, media_type, started_at, updated_at) VALUES ('p', 'plex', 'k1', 'live', 'stopped', ?, 'ian', 'Heat', 'movie', 1, 1), ('s', 'silo', 'k2', 'live', 'stopped', NULL, 'x', 'Alien', 'movie', 2, 2)",
                    [.integer(try #require(try await services.database.query("SELECT id FROM watch_accounts WHERE external_id = '1'").first?.column("id")?.integer))]
                )
                try await client.execute(uri: "/api/history", method: .get, headers: [.cookie: cookie]) { response in
                    #expect(!String(buffer: response.body).contains("Heat"))
                }
                _ = try await services.users.setOpen(["everyone_history": true])
                try await client.execute(uri: "/api/history", method: .get, headers: [.cookie: cookie]) { response in
                    let text = String(buffer: response.body)
                    #expect(text.contains("Heat") && !text.contains("Alien"))
                }

                // Everyone's statistics: another person's page opens once it's open.
                let ian = try #require(try await services.database.query("SELECT person_id FROM watch_accounts WHERE external_id = '1'").first?.column("person_id")?.integer)
                try await client.execute(uri: "/api/stats/people/\(ian)?period=all", method: .get, headers: [.cookie: cookie]) { response in
                    #expect(response.status == .notFound)
                }
                try await client.execute(uri: "/api/users?period=all", method: .get, headers: [.cookie: cookie]) { response in
                    #expect(!String(buffer: response.body).contains(#""name":"ian""#))
                }
                _ = try await services.users.setOpen(["everyone_stats": true])
                try await client.execute(uri: "/api/stats/people/\(ian)?period=all", method: .get, headers: [.cookie: cookie]) { response in
                    #expect(response.status == .ok)
                }
                try await client.execute(uri: "/api/users?period=all", method: .get, headers: [.cookie: cookie]) { response in
                    #expect(String(buffer: response.body).contains(#""name":"ian""#))
                }

                // The owner sets a PIN (confirmed with the password) and picks with it.
                let owner = try await client.execute(
                    uri: "/api/auth/login", method: .post, headers: RouterTests.json,
                    body: RouterTests.body(["username": "owner", "password": "a long enough password"])
                ) { response in try #require(RouterTests.sessionCookie(from: response)) }
                var headers = RouterTests.json
                headers[.cookie] = owner
                try await client.execute(uri: "/api/auth/pin", method: .put, headers: headers, body: ByteBuffer(string: #"{"pin":"2468","password":"wrong"}"#)) { response in
                    #expect(response.status == .forbidden)
                }
                try await client.execute(uri: "/api/auth/pin", method: .put, headers: headers, body: ByteBuffer(string: #"{"pin":"2468","password":"a long enough password"}"#)) { response in
                    #expect(response.status == .ok)
                }
                try await client.execute(
                    uri: "/api/auth/profiles/pick", method: .post, headers: RouterTests.json, body: ByteBuffer(string: #"{"personId":null,"pin":"1111"}"#)
                ) { response in #expect(response.status == .unauthorized) }
                try await client.execute(
                    uri: "/api/auth/profiles/pick", method: .post, headers: RouterTests.json, body: ByteBuffer(string: #"{"personId":null,"pin":"2468"}"#)
                ) { response in
                    #expect(response.status == .ok)
                    #expect(String(buffer: response.body).contains(#""owner":true"#))
                }

                // Taking Gavin's access away ends his session.
                try await client.execute(uri: "/api/stark/users/\(person)", method: .put, headers: headers, body: ByteBuffer(string: #"{"allowed":false,"admin":false}"#)) { response in
                    #expect(response.status == .ok)
                    #expect(String(buffer: response.body).contains(#""allowed":false"#))
                }
                let left = try await services.database.query("SELECT COUNT(*) AS n FROM sessions WHERE person_id = ?", [.integer(person)]).first?.column("n")?.integer
                #expect(left == 0)
            }
        }
    }
}
