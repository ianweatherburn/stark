import Foundation
import StarkCore

/// `GET /statistics/resources?timespan=6`: Plex's own recent CPU and memory samples, the same
/// ones the Plex Web dashboard draws. Needs Plex Pass. Plex keeps the history itself, so Stark
/// reads it only while someone looks at the chart.
struct PlexResourcesEnvelope: Decodable {
    struct Container: Decodable {
        var StatisticsResources: [Entry]?
    }
    struct Entry: Decodable {
        var at: Lenient<Double>?
        var timespan: Lenient<Double>?
        var hostCpuUtilization: Lenient<Double>?
        var processCpuUtilization: Lenient<Double>?
        var hostMemoryUtilization: Lenient<Double>?
        var processMemoryUtilization: Lenient<Double>?
    }
    var MediaContainer: Container
}

/// `GET /statistics/bandwidth?timespan=6`: bytes Plex sent per device and account per interval,
/// split by local network or not. Needs Plex Pass.
struct PlexBandwidthEnvelope: Decodable {
    struct Container: Decodable {
        var StatisticsBandwidth: [Entry]?
    }
    struct Entry: Decodable {
        var at: Lenient<Double>?
        var timespan: Lenient<Double>?
        var lan: Lenient<Bool>?
        var bytes: Lenient<Double>?
    }
    var MediaContainer: Container
}

/// A notification from Plex's websocket. Only the parts Stark reads.
struct PlexNotificationEnvelope: Decodable {
    struct Container: Decodable {
        struct Log: Decodable {
            var level: Lenient<Int>?
            var message: String?
            var source: String?
        }
        struct PlaySession: Decodable {
            var sessionKey: String?
            var state: String?
        }
        struct ActivityEntry: Decodable {
            var event: String?
            var uuid: String?
            var Activity: PlexActivityPayload?
        }
        var type: String?
        /// Plex sends log lines as `LogSentNotification`; `Log` is kept in case an older server differs.
        var LogSentNotification: [Log]?
        var Log: [Log]?
        var PlaySessionStateNotification: [PlaySession]?
        var ActivityNotification: [ActivityEntry]?
    }
    var NotificationContainer: Container
}

/// What a Plex websocket message means to Stark.
public enum PlexNotification: Sendable, Equatable {
    /// A player reported its state. Plex sends these every few seconds while something plays,
    /// mostly with only a new position, so Stark compares the state before asking for sessions.
    case playing([PlaySessionState])
    /// A transcoder started or ended.
    case activity
    /// Background work started, moved on or ended: scans, refreshes, analysis, backups.
    case backgroundActivity([PlexActivityEvent])
    case log([LogLine])
    case other
}

/// One player's state from a `playing` notification: `playing`, `paused`, `buffering` or `stopped`.
public struct PlaySessionState: Sendable, Hashable {
    public var sessionKey: String
    public var state: String

    public init(sessionKey: String, state: String) {
        self.sessionKey = sessionKey
        self.state = state
    }
}

extension PlexMediaServerClient {
    /// Recent CPU, memory and bandwidth samples, oldest first, merged per moment.
    public func resourceSamples() async throws -> [ResourceSample] {
        async let resources = get("statistics/resources", query: [("timespan", "6")], as: PlexResourcesEnvelope.self)
        async let bandwidth = try? get("statistics/bandwidth", query: [("timespan", "6")], as: PlexBandwidthEnvelope.self)
        return Self.samples(resources: try await resources, bandwidth: await bandwidth)
    }

    func get<T: Decodable>(_ path: String, query: [(String, String)], as type: T.Type, timeout: Duration = .seconds(8)) async throws -> T {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        let response = try await transport.send(HTTPRequestData(url: components.url!, headers: identity.headers(token: token), timeout: timeout))
        try ServerClientError.check(response)
        return try JSONDecoder().decodeBody(T.self, from: response)
    }

    static func samples(resources: PlexResourcesEnvelope, bandwidth: PlexBandwidthEnvelope?) -> [ResourceSample] {
        var byMoment: [Double: ResourceSample] = [:]
        for entry in resources.MediaContainer.StatisticsResources ?? [] {
            guard let at = entry.at?.value else { continue }
            let sample = ResourceSample(
                at: Date(timeIntervalSince1970: at),
                cpuPercent: entry.hostCpuUtilization?.value,
                processCPUPercent: entry.processCpuUtilization?.value,
                memoryPercent: entry.hostMemoryUtilization?.value,
                processMemoryPercent: entry.processMemoryUtilization?.value
            )
            byMoment[at] = byMoment[at].map { $0.merged(with: sample) } ?? sample
        }
        // Bytes per interval, summed over devices and accounts, then turned into bits per second.
        // Plex labels these entries with `timespan` 6, but the entries can be closer together
        // than 6 seconds, so the interval is taken from the spacing of the entries themselves.
        let entries = bandwidth?.MediaContainer.StatisticsBandwidth ?? []
        let interval = Self.bucketSeconds(entries.compactMap { $0.at?.value }, declared: entries.first?.timespan?.value)
        var lan: [Double: Double] = [:]
        var wan: [Double: Double] = [:]
        for entry in entries {
            guard let at = entry.at?.value, let bytes = entry.bytes?.value else { continue }
            if entry.lan?.value == true {
                lan[at, default: 0] += bytes
            } else {
                wan[at, default: 0] += bytes
            }
        }
        for at in Set(lan.keys).union(wan.keys) {
            let lanBps = (lan[at] ?? 0) * 8 / interval
            let wanBps = (wan[at] ?? 0) * 8 / interval
            let sample = ResourceSample(at: Date(timeIntervalSince1970: at), lanOutBps: lanBps, wanOutBps: wanBps)
            byMoment[at] = byMoment[at].map { $0.merged(with: sample) } ?? sample
        }
        return byMoment.values.sorted { $0.at < $1.at }
    }

    /// Seconds each bandwidth entry covers: the most common spacing between entries, but never
    /// more than Plex's declared `timespan`.
    static func bucketSeconds(_ times: [Double], declared: Double?) -> Double {
        let ceiling = max(1, declared ?? 6)
        let sorted = Array(Set(times)).sorted()
        let gaps = zip(sorted.dropFirst(), sorted).map { $0 - $1 }.filter { $0 > 0 }
        guard !gaps.isEmpty else { return ceiling }
        var counts: [Double: Int] = [:]
        for gap in gaps { counts[gap, default: 0] += 1 }
        let common = counts.max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }!.key
        return min(ceiling, max(1, common))
    }

    /// The websocket that carries Plex's live notifications.
    public var notificationsURL: URL {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        components.scheme = components.scheme == "https" ? "wss" : "ws"
        components.path = "/:/websockets/notifications"
        return components.url!
    }

    /// The same websocket asking only for log lines. Plex sends its log to clients that ask for
    /// it with `filters=log`, as Plex Web's console does; the plain connection carries none.
    public var logNotificationsURL: URL {
        var components = URLComponents(url: notificationsURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "filters", value: "log")]
        return components.url!
    }

    /// Headers for the websocket handshake. The token goes in a header, never the URL.
    public var notificationHeaders: [(name: String, value: String)] {
        identity.headers(token: token)
    }

    /// Reads one websocket message.
    public static func notification(from text: String, now: Date = Date()) -> PlexNotification {
        guard let container = try? JSONDecoder().decode(PlexNotificationEnvelope.self, from: Data(text.utf8)).NotificationContainer else {
            return .other
        }
        switch container.type {
        case "playing":
            return .playing((container.PlaySessionStateNotification ?? []).compactMap { entry in
                guard let key = entry.sessionKey else { return nil }
                return PlaySessionState(sessionKey: key, state: entry.state ?? "")
            })
        case "transcodeSession.start", "transcodeSession.end":
            return .activity
        case "activity":
            return .backgroundActivity((container.ActivityNotification ?? []).compactMap { entry in
                guard let uuid = entry.uuid ?? entry.Activity?.uuid else { return nil }
                let ended = ["ended", "cancelled", "canceled"].contains(entry.event ?? "")
                return PlexActivityEvent(id: uuid, ended: ended, activity: entry.Activity.map { $0.activity(fallbackID: uuid) })
            })
        case "log":
            // A random part keeps lines that arrive in the same millisecond apart.
            let batch = UUID().uuidString.prefix(8)
            let lines = ((container.LogSentNotification ?? []) + (container.Log ?? [])).enumerated().compactMap { index, entry -> LogLine? in
                guard let message = entry.message, !message.isEmpty else { return nil }
                var line = LogLine(
                    id: "\(Int(now.timeIntervalSince1970 * 1000))-\(batch)-\(index)",
                    at: now, level: Self.level(entry.level?.value), message: message, source: entry.source
                )
                // Plex logs each HTTP request twice ("Request: …", "Completed: …"), Stark's own included.
                if message.hasPrefix("Request:") || message.hasPrefix("Completed:") { line.isRequest = true }
                return line
            }
            return .log(lines)
        default:
            return .other
        }
    }

    /// Plex's levels: 0 error, 1 warning, 2 info, 3 debug, 4 verbose.
    static func level(_ value: Int?) -> LogLine.Level {
        switch value {
        case 0: .error
        case 1: .warning
        case 3, 4: .debug
        default: .info
        }
    }

    /// `GET /diagnostics/logs`: every Plex log file as one zip, for download.
    public func logArchive() async throws -> HTTPResponseData {
        let response = try await transport.send(HTTPRequestData(
            url: baseURL.appending(path: "diagnostics/logs"), headers: identity.headers(token: token).map { $0.name == "Accept" ? ("Accept", "application/zip") : $0 }, timeout: .seconds(120)
        ))
        try ServerClientError.check(response)
        return response
    }
}

/// `GET /transcode/sessions`: every transcode running on the server, for playback and in the
/// background (Optimize, Downloads and Sync).
struct PlexTranscodeEnvelope: Decodable {
    struct Container: Decodable {
        var TranscodeSession: [Entry]?
    }
    struct Entry: Decodable {
        var key: String?
        var context: String?
        var progress: Lenient<Double>?
        var speed: Lenient<Double>?
    }
    var MediaContainer: Container
}

/// A background transcode: Plex converting media for Optimize, Downloads or Sync.
public struct PlexConversion: Sendable, Equatable {
    public var key: String
    public var progress: Double?
    public var speed: Double?
}

extension PlexMediaServerClient {
    /// Transcodes that aren't feeding a player: Plex marks a player's transcode with the
    /// "streaming" context; anything else is a conversion.
    public func conversions() async throws -> [PlexConversion] {
        Self.conversions(try await get("transcode/sessions", query: [], as: PlexTranscodeEnvelope.self))
    }

    static func conversions(_ envelope: PlexTranscodeEnvelope) -> [PlexConversion] {
        (envelope.MediaContainer.TranscodeSession ?? []).compactMap { entry in
            guard let context = entry.context, context != "streaming" else { return nil }
            return PlexConversion(key: entry.key ?? UUID().uuidString, progress: entry.progress?.value, speed: entry.speed?.value)
        }
    }
}
