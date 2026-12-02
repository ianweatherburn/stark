import Foundation
import Testing
@testable import SiloKit
import StarkCore

@Suite struct SiloMonitoringTests {
    let base = URL(string: "http://silo.lan:8096")!

    static let resources = """
    {"available":true,"stale":false,"sampled_at":"2026-11-30T08:00:05.000Z",
     "system":{"cores":8,"cpu_pct":42,"load1":1.5,"mem_total_mb":16000,"mem_used_mb":8000,"net_rx_bps":1000000,"net_tx_bps":24000000,
       "disks":[{"role":"scratch","scratch":true,"used_gb":10,"total_gb":100,"stale":false},
                {"role":"library-1","path":"/media","used_gb":9500,"total_gb":10000},
                {"role":"library-2","unavailable":true,"used_gb":0,"total_gb":0}]},
     "gpu":[{"device":"/dev/dri/renderD128","vendor":"intel","total_busy_pct":30,"video_busy_pct":55,"sessions":2}],
     "attribution":{"process":{"cpu_pct":12.5,"resident_bytes":1677721600},"sample_interval_seconds":5}}
    """

    @Test func mapsResourceSample() throws {
        let body = try JSONDecoder().decode(SiloResourcesBody.self, from: Data(Self.resources.utf8))
        let reading = try #require(SiloClient.reading(from: body))
        #expect(reading.sample.cpuPercent == 42)
        #expect(reading.sample.processCPUPercent == 12.5)
        #expect(reading.sample.memoryPercent == 50)
        #expect(reading.sample.processMemoryPercent == 10)
        #expect(reading.sample.networkOutBps == 24_000_000)
        #expect(reading.sample.gpus?.first?.videoPercent == 55)
        #expect(reading.sample.gpus?.first?.sessions == 2)
        #expect(reading.disks.count == 2)
        #expect(reading.disks[1].usedPercent == 95)
        #expect(reading.disks[0].scratch)
        #expect(reading.sampleInterval == 5)
    }

    @Test func noSampleWhenUnavailable() throws {
        let body = try JSONDecoder().decode(SiloResourcesBody.self, from: Data(#"{"available":false}"#.utf8))
        #expect(SiloClient.reading(from: body) == nil)
    }

    @Test func readsLogNewestFirst() async throws {
        let transport = StubTransport([
            "/api/v2/admin/logs/app": (200, """
            {"items":[{"id":"2","timestamp":"2026-11-30T08:00:02.000Z","level":"WARN","message":"slow disk","component":"scanner"},
                      {"id":"1","timestamp":"2026-11-30T08:00:01.000Z","level":"info","message":"started"}]}
            """),
        ])
        let client = SiloClient(transport: transport, baseURL: base, apiKey: "sa_k")
        let lines = try await client.appLog(from: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(lines.map(\.id) == ["2", "1"])
        #expect(lines[0].level == .warning)
        #expect(lines[0].source == "scanner")
        let query = transport.requests.first?.url.query() ?? ""
        #expect(query.contains("from="))
        #expect(query.contains("limit=100"))
    }

    @Test func marksAPIRequestLines() async throws {
        let transport = StubTransport([
            "/api/v2/admin/logs/app": (200, """
            {"items":[{"id":"3","timestamp":"2026-11-30T08:00:03.000Z","level":"info","message":"apiv2 request","component":"apiv2",
                       "attrs":{"method":"GET","path":"/api/v2/admin/logs/app","status":200,"duration_ms":4,"nested":{"a":1}}},
                      {"id":"2","timestamp":"2026-11-30T08:00:02.000Z","level":"info","message":"apiv2 request","component":"apiv2"},
                      {"id":"1","timestamp":"2026-11-30T08:00:01.000Z","level":"info","message":"scan finished","component":"scanner"}]}
            """),
        ])
        let client = SiloClient(transport: transport, baseURL: base, apiKey: "sa_k")
        let lines = try await client.appLog()
        #expect(lines[0].isRequest == true)
        #expect(lines[0].detail == "GET /api/v2/admin/logs/app 200 · 4 ms")
        #expect(lines[1].isRequest == true && lines[1].detail == nil)
        #expect(lines[2].isRequest == false)
    }

    @Test func pauseSendsOrderedCommand() async throws {
        let transport = StubTransport(["/api/v2/admin/sessions/abc/pause": (202, #"{"outcome":"applied"}"#)])
        let client = SiloClient(transport: transport, baseURL: base, apiKey: "sa_k")
        try await client.setPaused(sessionID: "abc", paused: true)
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        let body = try #require(try JSONSerialization.jsonObject(with: request.body ?? Data()) as? [String: Any])
        #expect((body["command_id"] as? String)?.count == 36)
        #expect((body["sequence"] as? Int64 ?? 0) > 1_700_000_000_000)
    }

    @Test func messageCarriesText() async throws {
        let transport = StubTransport(["/api/v2/admin/sessions/abc/message": (202, #"{"outcome":"applied"}"#)])
        let client = SiloClient(transport: transport, baseURL: base, apiKey: "sa_k")
        try await client.sendMessage(sessionID: "abc", text: "Server restarting in 5 minutes")
        let body = try #require(try JSONSerialization.jsonObject(with: transport.requests.first?.body ?? Data()) as? [String: Any])
        #expect(body["message"] as? String == "Server restarting in 5 minutes")
    }

    @Test func refusesUnsafeSessionIDs() async {
        let client = SiloClient(transport: StubTransport([:]), baseURL: base, apiKey: "sa_k")
        await #expect(throws: ServerClientError.self) { try await client.setPaused(sessionID: "../admin", paused: true) }
    }

    @Test func sessionsFrames() {
        #expect(SiloClient.isSessionsEvent(#"{"type":"event","channel":"sessions","event":"session.started","data":{}}"#))
        #expect(SiloClient.isSessionsEvent(#"{"type":"snapshot","channel":"sessions","data":null}"#))
        #expect(!SiloClient.isSessionsEvent(#"{"type":"hello","available_channels":["sessions"]}"#))
        #expect(!SiloClient.isSessionsEvent(#"{"type":"event","channel":"catalog"}"#))
        #expect(!SiloClient.isSessionsEvent("not json"))
    }

    @Test func eventsSocketAddress() {
        let client = SiloClient(transport: StubTransport([:]), baseURL: URL(string: "https://silo.example.com")!, apiKey: "k")
        #expect(client.eventsSocketURL.absoluteString == "wss://silo.example.com/api/v2/events/ws?channels=sessions")
    }
}

@Suite struct SiloRatingsTests {
    let base = URL(string: "http://silo.lan:8096")!

    @Test func ratesClearsAndLists() async throws {
        let transport = StubTransport([
            "/api/v2/profiles": (200, #"{"items":[{"id":"p2","is_primary":false},{"id":"p1","is_primary":true}]}"#),
            "/api/v2/ratings/movie:heat-1995": (204, ""),
            "/api/v2/ratings": (200, #"{"items":[{"item_id":"movie:heat-1995","rating":9,"rated_at":"2026-12-01T10:00:00.000Z"},{"item_id":"bad id","rating":3,"rated_at":"2026-12-01T10:00:00.000Z"}],"page":{"has_more":false}}"#),
            "/api/v2/admin/users/u1/profiles": (200, #"{"items":[{"id":"p2","name":"Kid","is_primary":false,"avatar_url":"/avatars/presets/owl.png"},{"id":"p1","name":"Ian","is_primary":true,"avatar_url":"/avatars/presets/fox.png"}]}"#),
        ])
        let client = SiloClient(transport: transport, baseURL: base, apiKey: "sa_ratings")
        try await client.rate(contentID: "movie:heat-1995", rating: 7)
        try await client.rate(contentID: "movie:heat-1995", rating: nil)
        let sent = transport.requests.filter { $0.url.path().hasPrefix("/api/v2/ratings") }
        #expect(sent[0].method == "PUT" && sent[1].method == "DELETE")
        // Silo refuses a rating that names no household profile.
        #expect(sent.allSatisfy { request in request.headers.contains { $0.name == "X-Profile-Id" && $0.value == "p1" } })
        // Encoded once: Silo must see the id it gave.
        #expect(sent[0].url.absoluteString == "http://silo.lan:8096/api/v2/ratings/movie:heat-1995")
        #expect(SiloClient.pathPart("../admin") == "invalid" && SiloClient.pathPart("a/b") == "invalid")
        let body = try #require(try JSONSerialization.jsonObject(with: sent[0].body ?? Data()) as? [String: Any])
        #expect(body["rating"] as? Int == 7)
        let ratings = try await client.ratings()
        #expect(ratings.map(\.itemID) == ["movie:heat-1995"])
        #expect(ratings[0].rating == 9 && ratings[0].ratedAt != nil)
        #expect(try await client.avatarPath(userID: "u1") == "/avatars/presets/fox.png")
    }

    @Test func passesOnSilosReasonForARefusedRating() async throws {
        let transport = StubTransport([
            "/api/v2/profiles": (200, #"{"items":[{"id":"p1","is_primary":true}]}"#),
            "/api/v2/ratings/season:x-s1": (403, #"{"type":"about:blank","title":"Forbidden","status":403,"detail":"API keys can't rate."}"#),
        ])
        let client = SiloClient(transport: transport, baseURL: base, apiKey: "sa_refused")
        do {
            try await client.rate(contentID: "season:x-s1", rating: 6)
            Issue.record("expected a refusal")
        } catch ServerClientError.refused(let status, let text) {
            #expect(status == 403 && text == "API keys can't rate.")
        }
    }

    @Test func dolbyVisionAsTextOrBoolean() throws {
        struct Holder: Decodable { var flag: SiloFlag }
        for (json, on) in [(#"{"flag":"dvhe.08"}"#, true), (#"{"flag":""}"#, false), (#"{"flag":true}"#, true), (#"{"flag":"false"}"#, false)] {
            #expect(try JSONDecoder().decode(Holder.self, from: Data(json.utf8)).flag.isOn == on)
        }
    }

    @Test func avatarPathsStayOnTheServer() {
        #expect(SiloClient.serverPath("/avatars/a.png", host: "silo.lan") == "/avatars/a.png")
        #expect(SiloClient.serverPath("//evil.example/a.png", host: "silo.lan") == nil)
        #expect(SiloClient.serverPath("http://silo.lan:8096/avatars/a.png?v=2", host: "silo.lan") == "/avatars/a.png?v=2")
        #expect(SiloClient.serverPath("https://evil.example/a.png", host: "silo.lan") == nil)
    }
}
