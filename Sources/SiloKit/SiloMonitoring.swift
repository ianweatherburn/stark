import Foundation
import StarkCore

/// `GET /api/v2/admin/system/resources`: Silo's latest resource sample. Silo samples on its own
/// schedule and this read never probes hardware, so it is cheap for Silo to answer.
struct SiloResourcesBody: Decodable {
    struct System: Decodable {
        var cores: Int?
        var cpu_pct: Double?
        var load1: Double?
        var mem_total_mb: Double?
        var mem_used_mb: Double?
        var net_rx_bps: Double?
        var net_tx_bps: Double?
        var disks: [Disk]?
    }
    struct Disk: Decodable {
        var path: String?
        var role: String?
        var scratch: Bool?
        var stale: Bool?
        var unavailable: Bool?
        var used_gb: Double?
        var total_gb: Double?
    }
    struct GPU: Decodable {
        var device: String?
        var vendor: String?
        var total_busy_pct: Double?
        var video_busy_pct: Double?
        var render_busy_pct: Double?
        var vram_used_mb: Double?
        var vram_total_mb: Double?
        var sessions: Int?
    }
    struct Attribution: Decodable {
        struct Process: Decodable {
            var cpu_pct: Double?
            var resident_bytes: Double?
        }
        var process: Process?
        var sample_interval_seconds: Double?
    }
    var available: Bool?
    var stale: Bool?
    var sampled_at: String?
    var system: System?
    var gpu: [GPU]?
    var attribution: Attribution?
}

/// One page of `GET /api/v2/admin/logs/app`.
struct SiloLogPage: Decodable {
    struct Entry: Decodable {
        var id: String?
        var timestamp: String?
        var level: String?
        var message: String?
        var component: String?
        /// Extra fields, such as an API request's method, path and status.
        var attrs: [String: LogAttribute]?
    }
    var items: [Entry]?
}

/// One log attribute, kept as text whatever its JSON type. Objects and arrays are skipped.
struct LogAttribute: Decodable {
    var text: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) {
            text = value
        } else if let value = try? container.decode(Int.self) {
            text = String(value)
        } else if let value = try? container.decode(Double.self) {
            text = String(format: "%.0f", value)
        } else if let value = try? container.decode(Bool.self) {
            text = value ? "true" : "false"
        } else {
            text = nil
        }
    }
}

/// What one Silo resource read returns, ready for Stark's charts.
public struct SiloResourceReading: Sendable {
    public var sample: ResourceSample
    public var disks: [DiskUsage]
    /// How often Silo itself samples, in seconds.
    public var sampleInterval: Double?
    public var stale: Bool
}

extension SiloClient {
    /// Silo's latest resource sample, or nil when Silo has no sample to offer.
    public func resourceReading() async throws -> SiloResourceReading? {
        let body = try await get("api/v2/admin/system/resources", as: SiloResourcesBody.self)
        return Self.reading(from: body)
    }

    static func reading(from body: SiloResourcesBody, now: Date = Date()) -> SiloResourceReading? {
        guard body.available != false, let system = body.system else { return nil }
        let at = body.sampled_at.flatMap(parseDate) ?? now
        var memoryPercent: Double?
        if let used = system.mem_used_mb, let total = system.mem_total_mb, total > 0 {
            memoryPercent = used / total * 100
        }
        var processMemoryPercent: Double?
        if let resident = body.attribution?.process?.resident_bytes, let total = system.mem_total_mb, total > 0 {
            processMemoryPercent = resident / 1_048_576 / total * 100
        }
        let gpus = (body.gpu ?? []).map {
            GPUSample(
                device: $0.device, vendor: $0.vendor, busyPercent: $0.total_busy_pct, videoPercent: $0.video_busy_pct,
                renderPercent: $0.render_busy_pct, memoryUsedMB: $0.vram_used_mb, memoryTotalMB: $0.vram_total_mb, sessions: $0.sessions
            )
        }
        let sample = ResourceSample(
            at: at,
            cpuPercent: system.cpu_pct,
            processCPUPercent: body.attribution?.process?.cpu_pct,
            memoryPercent: memoryPercent,
            processMemoryPercent: processMemoryPercent,
            memoryUsedMB: system.mem_used_mb,
            memoryTotalMB: system.mem_total_mb,
            networkInBps: system.net_rx_bps,
            networkOutBps: system.net_tx_bps,
            load1: system.load1,
            cores: system.cores,
            gpus: gpus.isEmpty ? nil : gpus
        )
        let disks: [DiskUsage] = (system.disks ?? []).compactMap { disk in
            guard disk.unavailable != true, let used = disk.used_gb, let total = disk.total_gb, total > 0 else { return nil }
            return DiskUsage(
                role: disk.role ?? (disk.scratch == true ? "scratch" : "disk"), path: disk.path,
                usedGB: used, totalGB: total, scratch: disk.scratch ?? false, stale: disk.stale ?? false
            )
        }
        return SiloResourceReading(sample: sample, disks: disks, sampleInterval: body.attribution?.sample_interval_seconds, stale: body.stale ?? false)
    }

    /// The newest application log lines, newest first. `from` limits the read to lines at or
    /// after that moment, so a page that is open asks only for what is new.
    public func appLog(limit: Int = 100, from: Date? = nil, query: String? = nil) async throws -> [LogLine] {
        var items = [("limit", String(max(1, min(limit, 200))))]
        if let from {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            items.append(("from", formatter.string(from: from)))
        }
        if let query, !query.isEmpty { items.append(("q", String(query.prefix(200)))) }
        let page = try await get("api/v2/admin/logs/app", query: items, as: SiloLogPage.self)
        return Self.lines(from: page)
    }

    /// "GET /api/v2/admin/sessions 200 · 4 ms" from an API request's attributes, when it has them.
    static func requestDetail(_ attrs: [String: LogAttribute]?) -> String? {
        guard let attrs else { return nil }
        func value(_ keys: String...) -> String? { keys.lazy.compactMap { attrs[$0]?.text }.first { !$0.isEmpty } }
        guard let path = value("path", "route", "url", "uri") else { return nil }
        var text = [value("method"), path, value("status", "status_code")].compactMap { $0 }.joined(separator: " ")
        if let ms = value("duration_ms", "latency_ms", "elapsed_ms") { text += " · \(ms) ms" }
        return text
    }

    static func lines(from page: SiloLogPage) -> [LogLine] {
        (page.items ?? []).compactMap { entry in
            guard let message = entry.message else { return nil }
            let at = entry.timestamp.flatMap(parseDate) ?? Date()
            let request = requestDetail(entry.attrs)
            var line = LogLine(
                id: entry.id ?? "\(at.timeIntervalSince1970)-\(message.hashValue)",
                at: at, level: LogLine.Level(loose: entry.level), message: message, source: entry.component
            )
            line.detail = request
            line.isRequest = request != nil || message.lowercased().hasSuffix("request")
            return line
        }
    }

    /// Pauses or resumes a stream. Silo applies each command once, in order, so every command
    /// carries a new id and a sequence number that only goes up (milliseconds since 1970).
    public func setPaused(sessionID: String, paused: Bool) async throws {
        try await command(sessionID: sessionID, action: paused ? "pause" : "resume", body: [:])
    }

    /// Shows a message on the player.
    public func sendMessage(sessionID: String, text: String) async throws {
        try await command(sessionID: sessionID, action: "message", body: ["message": String(text.prefix(2048))])
    }

    private func command(sessionID: String, action: String, body extra: [String: String]) async throws {
        guard Self.isSafeID(sessionID) else { throw ServerClientError.notFound }
        var body: [String: Any] = [
            "command_id": UUID().uuidString.lowercased(),
            "sequence": Self.commandSequence(),
        ]
        for (key, value) in extra { body[key] = value }
        var headers = authHeaders()
        headers.append(("Content-Type", "application/json"))
        let response = try await transport.send(HTTPRequestData(
            method: "POST", url: baseURL.appending(path: "api/v2/admin/sessions/\(sessionID)/\(action)"),
            headers: headers, body: try JSONSerialization.data(withJSONObject: body), timeout: .seconds(12)
        ))
        try ServerClientError.check(response)
    }

    static func commandSequence(now: Date = Date()) -> Int64 {
        Int64((now.timeIntervalSince1970 * 1000).rounded(.down))
    }

    /// A single-use ticket for Silo's events socket, minted with the API key.
    public func eventsTicket() async throws -> String {
        struct Ticket: Decodable { var ticket: String }
        var headers = authHeaders()
        headers.append(("Content-Type", "application/json"))
        let response = try await transport.send(HTTPRequestData(
            method: "POST", url: baseURL.appending(path: "api/v2/events/ws-ticket"), headers: headers, body: Data("{}".utf8), timeout: .seconds(8)
        ))
        try ServerClientError.check(response)
        return try JSONDecoder().decodeBody(Ticket.self, from: response).ticket
    }

    /// The events socket address for the `sessions` channel.
    public var eventsSocketURL: URL {
        var components = URLComponents(url: baseURL.appending(path: "api/v2/events/ws"), resolvingAgainstBaseURL: false)!
        components.scheme = components.scheme == "https" ? "wss" : "ws"
        components.queryItems = [URLQueryItem(name: "channels", value: "sessions")]
        return components.url!
    }

    /// True for a frame on the sessions channel that means what's playing changed.
    public static func isSessionsEvent(_ text: String) -> Bool {
        struct Frame: Decodable {
            var type: String?
            var channel: String?
            var event: String?
        }
        guard let frame = try? JSONDecoder().decode(Frame.self, from: Data(text.utf8)) else { return false }
        guard frame.channel == "sessions" else { return false }
        return frame.type == "event" || frame.type == "snapshot"
    }
}
