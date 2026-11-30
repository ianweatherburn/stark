import Foundation
import Hummingbird
import Logging
import ServiceLifecycle
import StarkCore

/// When the resource alerts fire.
enum ResourceThresholds {
    /// CPU or memory at or above this, on every reading for `busyMinutes`.
    static let busyPercent = 90.0
    static let busyMinutes = 5.0
    /// Below this the CPU or memory alert can fire again.
    static let busyClearPercent = 80.0
    /// A Silo disk at or above this full.
    static let diskPercent = 90.0
    static let diskClearPercent = 85.0
}

/// Monitor's 12 hour, 24 hour and 7 day charts.
struct ResourceHistory: ResponseCodable {
    var serverID: String
    var samples: [ResourceSample]
    /// How many seconds each sample covers.
    var bucketSeconds: Int
}

/// What the Monitor page draws for one server.
struct ResourceReport: ResponseCodable {
    var serverID: String
    var samples: [ResourceSample]
    /// Pass back as `after` to get only readings added or changed since this report.
    var cursor: Int
    /// True when `samples` is everything Stark holds, so the page should replace what it has.
    var reset: Bool
    var disks: [DiskUsage]?
    /// How often the page should ask, in seconds. Stark reads the server no more often than this.
    var refreshSeconds: Int
    /// Set when the server can't give readings, with the reason.
    var problem: String?
    var requirement: CapabilityRequirement?
}

/// Reads CPU, memory, network, GPU and disk use.
///
/// - While viewed: Silo every 5 seconds (it samples on its own schedule and this read never
///   probes hardware); Plex every 6 seconds, the interval of Plex's own history, which each read
///   returns whole, so a chart is full as soon as it opens.
/// - Nobody looking: once a minute (Silo every 30 seconds while a resource alert is on), so
///   Monitor can show the last 12 hours, 24 hours or 7 days.
///
/// Several browser tabs share one read: the page asks Stark, and Stark asks the server at most
/// once per interval. The last 30 minutes are kept in memory for the live charts; each finished
/// minute is averaged and written to the database, which keeps 7 days.
actor ResourceMonitor {
    let statusBoard: StatusBoard
    let servers: ServerManager
    let alerts: AlertCenter
    let logger: Logger

    static let keep: TimeInterval = 30 * 60
    /// How long the per-minute history is kept.
    static let keepMinutes: TimeInterval = 7 * 86400
    /// How often each server is read when nobody is looking, for the history.
    static let recordInterval: TimeInterval = 60
    static let alertKinds: [AlertKind] = [.resourceCPU, .resourceMemory, .resourceDisk]

    private var history: [String: [ResourceSample]] = [:]
    /// A counter per server that goes up with each read, and the count at which each reading (by
    /// time) last changed. Plex returns CPU, memory and bandwidth readings for different moments,
    /// and its history can fill in moments before the newest one, so the page asks by this
    /// counter rather than by time.
    private var revision: [String: Int] = [:]
    private var changed: [String: [Date: Int]] = [:]
    private var disks: [String: [DiskUsage]] = [:]
    private var problems: [String: String] = [:]
    private var lastRead: [String: Date] = [:]
    private var reading: [String: Task<Void, Never>] = [:]
    private var raised: Set<String> = []
    let database: Database?
    /// The newest minute written to the database, per server.
    private var recorded: [String: Int] = [:]
    private var lastPrune: Date = .distantPast

    init(statusBoard: StatusBoard, servers: ServerManager, alerts: AlertCenter, database: Database? = nil, logger: Logger) {
        self.statusBoard = statusBoard
        self.servers = servers
        self.alerts = alerts
        self.database = database
        self.logger = logger
    }

    static func viewInterval(_ kind: ServerKind) -> TimeInterval { kind == .plex ? 6 : 5 }
    static func alertInterval(_ kind: ServerKind) -> TimeInterval { kind == .plex ? 60 : 30 }

    /// The readings for the Monitor page. Reads the server first when the last read is older
    /// than the page's interval.
    func report(serverID: String, after: Int? = nil, now: Date = Date()) async throws -> ResourceReport {
        guard let status = await statusBoard.statuses[serverID] else { throw HTTPError(.notFound) }
        let interval = Self.viewInterval(status.kind)
        if let blocked = Self.unavailable(status) {
            return ResourceReport(serverID: serverID, samples: [], cursor: 0, reset: true, refreshSeconds: 30, problem: blocked.message, requirement: blocked.requirement)
        }
        if isDue(serverID, interval: interval, now: now) {
            await read(status)
        }
        return storedReport(serverID: serverID, after: after, refreshSeconds: Int(interval))
    }

    /// What Stark holds for a server, without reading it.
    func storedReport(serverID: String, after: Int?, refreshSeconds: Int = 5) -> ResourceReport {
        var samples = history[serverID] ?? []
        let current = revision[serverID] ?? 0
        let reset = after == nil || after! > current
        if !reset, let after {
            let marks = changed[serverID] ?? [:]
            samples = samples.filter { (marks[$0.at] ?? 0) > after }
        }
        return ResourceReport(
            serverID: serverID, samples: samples, cursor: current, reset: reset, disks: disks[serverID],
            refreshSeconds: refreshSeconds, problem: problems[serverID]
        )
    }


    /// Why a server can't give readings now, if it can't.
    static func unavailable(_ status: ServerStatus) -> (message: String, requirement: CapabilityRequirement?)? {
        guard status.activeConnection != nil, status.health == .online || status.health == .degraded else {
            return ("\(status.name) is \(status.health == .unauthorized ? "refusing Stark's credentials" : "offline"), so Stark can't read its resources.", nil)
        }
        let capability = status.capabilities.first { $0.capability == .resourceStatistics }
        guard let capability, capability.available else {
            switch capability?.requirement {
            case .plexPass:
                return ("CPU, memory and bandwidth charts for Plex need Plex Pass on the server owner's account.", .plexPass)
            case .adminCredential:
                return ("Stark needs an admin API key to read \(status.name)'s resources.", .adminCredential)
            default:
                return ("\(status.name) doesn't report its resource use.", .notSupported)
            }
        }
        return nil
    }

    private func isDue(_ serverID: String, interval: TimeInterval, now: Date) -> Bool {
        guard let last = lastRead[serverID] else { return true }
        return now.timeIntervalSince(last) >= interval - 0.5
    }

    /// True when a resource alert goes to Apprise or the Events page.
    func alertsWanted() async -> Bool {
        let routes = await alerts.routes()
        return Self.alertKinds.contains { routes[$0].map { $0.apprise || $0.events } ?? false }
    }

    /// Background pass: reads each server once a minute for the history, more often for alerts.
    func tick(now: Date = Date()) async {
        let alerting = await alertsWanted()
        let statuses = await statusBoard.snapshot
        for status in statuses where Self.unavailable(status) == nil {
            let interval = alerting ? min(Self.alertInterval(status.kind), Self.recordInterval) : Self.recordInterval
            if isDue(status.id, interval: interval, now: now) { await read(status) }
        }
        let ids = Set(statuses.map(\.id))
        for gone in Set(history.keys).subtracting(ids) { forget(gone) }
        if now.timeIntervalSince(lastPrune) > 3600, let database {
            lastPrune = now
            _ = try? await database.query(
                "DELETE FROM resource_minutes WHERE minute < ?", [.integer(Int((now.timeIntervalSince1970 - Self.keepMinutes) / 60))]
            )
        }
    }

    // MARK: History

    /// Averages each finished minute not yet written and stores it.
    func record(serverID: String, now: Date = Date()) async {
        guard let database else { return }
        let current = Int(now.timeIntervalSince1970 / 60)
        let after = recorded[serverID] ?? (current - 31)
        var byMinute: [Int: [ResourceSample]] = [:]
        for sample in history[serverID] ?? [] {
            let minute = Int(sample.at.timeIntervalSince1970 / 60)
            if minute > after, minute < current { byMinute[minute, default: []].append(sample) }
        }
        guard !byMinute.isEmpty else { return }
        let encoder = JSONEncoder()
        for (minute, samples) in byMinute {
            let average = Self.average(samples, at: Date(timeIntervalSince1970: Double(minute) * 60))
            guard let data = try? encoder.encode(average), let json = String(data: data, encoding: .utf8) else { continue }
            _ = try? await database.query(
                "INSERT OR REPLACE INTO resource_minutes (server_id, minute, sample) VALUES (?, ?, ?)",
                [.text(serverID), .integer(minute), .text(json)]
            )
        }
        recorded[serverID] = byMinute.keys.max()
    }

    /// The last `hours` of history, averaged into buckets so a chart gets at most about 720 points.
    func history(serverID: String, hours: Int, now: Date = Date()) async throws -> ResourceHistory {
        let hours = max(1, min(168, hours))
        let bucket = hours <= 12 ? 60 : hours <= 24 ? 120 : 900
        guard let database else { return ResourceHistory(serverID: serverID, samples: [], bucketSeconds: bucket) }
        let from = Int((now.timeIntervalSince1970 - Double(hours) * 3600) / 60)
        let decoder = JSONDecoder()
        var buckets: [Int: [ResourceSample]] = [:]
        for row in try await database.query(
            "SELECT minute, sample FROM resource_minutes WHERE server_id = ? AND minute >= ? ORDER BY minute", [.text(serverID), .integer(from)]
        ) {
            guard let minute = row.column("minute")?.integer, let json = row.column("sample")?.string,
                  let sample = try? decoder.decode(ResourceSample.self, from: Data(json.utf8)) else { continue }
            buckets[minute * 60 / bucket, default: []].append(sample)
        }
        let samples = buckets.keys.sorted().compactMap { key in
            buckets[key].map { Self.average($0, at: Date(timeIntervalSince1970: Double(key * bucket))) }
        }
        return ResourceHistory(serverID: serverID, samples: samples, bucketSeconds: bucket)
    }

    /// The mean of each reading, field by field; GPUs by position.
    static func average(_ samples: [ResourceSample], at: Date) -> ResourceSample {
        func mean(_ get: (ResourceSample) -> Double?) -> Double? {
            let values = samples.compactMap(get)
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        let gpuCount = samples.map { $0.gpus?.count ?? 0 }.max() ?? 0
        let gpus: [GPUSample]? = gpuCount == 0 ? nil : (0..<gpuCount).map { index in
            let these = samples.compactMap { $0.gpus.flatMap { index < $0.count ? $0[index] : nil } }
            func gmean(_ get: (GPUSample) -> Double?) -> Double? {
                let values = these.compactMap(get)
                return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
            }
            var gpu = these.last ?? GPUSample()
            gpu.busyPercent = gmean(\.busyPercent)
            gpu.videoPercent = gmean(\.videoPercent)
            gpu.renderPercent = gmean(\.renderPercent)
            gpu.memoryUsedMB = gmean(\.memoryUsedMB)
            return gpu
        }
        return ResourceSample(
            at: at, cpuPercent: mean(\.cpuPercent), processCPUPercent: mean(\.processCPUPercent), memoryPercent: mean(\.memoryPercent),
            processMemoryPercent: mean(\.processMemoryPercent), memoryUsedMB: mean(\.memoryUsedMB), memoryTotalMB: mean(\.memoryTotalMB),
            networkInBps: mean(\.networkInBps), networkOutBps: mean(\.networkOutBps), lanOutBps: mean(\.lanOutBps), wanOutBps: mean(\.wanOutBps),
            load1: mean(\.load1), cores: samples.last?.cores, gpus: gpus
        )
    }

    func forget(_ serverID: String) {
        recorded[serverID] = nil
        if let database {
            Task { _ = try? await database.query("DELETE FROM resource_minutes WHERE server_id = ?", [.text(serverID)]) }
        }
        history[serverID] = nil
        revision[serverID] = nil
        changed[serverID] = nil
        disks[serverID] = nil
        problems[serverID] = nil
        lastRead[serverID] = nil
    }

    /// One read, shared by every caller that arrives while it runs.
    private func read(_ status: ServerStatus) async {
        if let running = reading[status.id] {
            await running.value
            return
        }
        lastRead[status.id] = Date()
        let task = Task { await self.performRead(status) }
        reading[status.id] = task
        await task.value
        reading[status.id] = nil
    }

    private func performRead(_ status: ServerStatus) async {
        guard let connection = status.activeConnection else { return }
        do {
            let result = try await servers.resources(serverID: status.id, connection: connection)
            store(result, serverID: status.id)
            await record(serverID: status.id)
            problems[status.id] = result.samples.isEmpty && (history[status.id] ?? []).isEmpty
                ? "\(status.name) hasn't taken a resource reading yet." : nil
            await checkThresholds(status)
        } catch let error as ServerClientError where status.kind == .plex && (error == .unauthorized || error == .forbidden) {
            problems[status.id] = "Plex refused. CPU, memory and bandwidth charts need Plex Pass."
        } catch {
            logger.debug("Resource read of \(status.name) failed: \(error)")
            problems[status.id] = "Stark couldn't read \(status.name)'s resources: \(error)"
        }
    }

    func store(_ result: ResourceReading, serverID: String, now: Date = Date()) {
        var samples = history[serverID] ?? []
        let rev = (revision[serverID] ?? 0) + 1
        revision[serverID] = rev
        var marks = changed[serverID] ?? [:]
        for sample in result.samples {
            marks[sample.at] = rev
            if let index = samples.lastIndex(where: { $0.at == sample.at }) {
                samples[index] = sample.merged(with: samples[index])
            } else {
                samples.append(sample)
            }
        }
        samples.sort { $0.at < $1.at }
        samples.removeAll { now.timeIntervalSince($0.at) > Self.keep }
        marks = marks.filter { now.timeIntervalSince($0.key) <= Self.keep }
        history[serverID] = samples
        changed[serverID] = marks
        if let found = result.disks { disks[serverID] = found }
    }

    // MARK: Thresholds

    private func checkThresholds(_ status: ServerStatus, now: Date = Date()) async {
        let routes = await alerts.routes()
        func on(_ kind: AlertKind) -> Bool { routes[kind].map { $0.apprise || $0.events } ?? false }
        let samples = history[status.id] ?? []
        for (kind, label, value) in [
            (AlertKind.resourceCPU, "CPU", { (s: ResourceSample) in s.cpuPercent }),
            (AlertKind.resourceMemory, "Memory", { (s: ResourceSample) in s.memoryPercent }),
        ] {
            let key = "\(status.id)|\(kind.rawValue)"
            switch Self.busyState(samples.compactMap { s in value(s).map { (s.at, $0) } }, now: now) {
            case .busy(let average) where on(kind) && !raised.contains(key):
                raised.insert(key)
                await alerts.raise(StarkAlert(
                    kind: kind, serverID: status.id, serverName: status.name,
                    title: "\(status.name): \(label.lowercased()) at \(Int(average.rounded()))%",
                    body: "\(label) has been at \(Int(ResourceThresholds.busyPercent))% or more for \(Int(ResourceThresholds.busyMinutes)) minutes.",
                    severity: .warning
                ))
            case .clear:
                raised.remove(key)
            default:
                break
            }
        }
        for disk in disks[status.id] ?? [] {
            let key = "\(status.id)|disk|\(disk.role)"
            if disk.usedPercent >= ResourceThresholds.diskPercent, on(.resourceDisk), !raised.contains(key) {
                raised.insert(key)
                let name = Self.diskName(disk)
                await alerts.raise(StarkAlert(
                    kind: .resourceDisk, serverID: status.id, serverName: status.name,
                    title: "\(status.name): \(name) is \(Int(disk.usedPercent.rounded()))% full",
                    body: String(format: "%.0f GB free of %.0f GB.", disk.totalGB - disk.usedGB, disk.totalGB),
                    severity: .warning
                ))
            } else if disk.usedPercent < ResourceThresholds.diskClearPercent {
                raised.remove(key)
            }
        }
    }

    static func diskName(_ disk: DiskUsage) -> String {
        if disk.scratch { return "the transcode folder" }
        if disk.role.hasPrefix("library-") { return "library disk \(disk.role.dropFirst("library-".count))" }
        return disk.path ?? disk.role
    }

    enum BusyState: Equatable {
        case busy(average: Double)
        case clear
        case unknown
    }

    /// Busy when every reading in the last `busyMinutes` is at or above the threshold and the
    /// readings cover that whole time; clear when the newest reading is below the clear level.
    static func busyState(_ values: [(Date, Double)], now: Date) -> BusyState {
        guard let newest = values.last else { return .unknown }
        if newest.1 < ResourceThresholds.busyClearPercent { return .clear }
        let window = ResourceThresholds.busyMinutes * 60
        let recent = values.filter { now.timeIntervalSince($0.0) <= window }
        guard recent.count >= 3, let oldest = values.first(where: { now.timeIntervalSince($0.0) <= window + 90 }),
              now.timeIntervalSince(oldest.0) >= window - 60,
              recent.allSatisfy({ $0.1 >= ResourceThresholds.busyPercent })
        else { return .unknown }
        return .busy(average: recent.map(\.1).reduce(0, +) / Double(recent.count))
    }
}

/// Drives the background reads for the history and resource alerts.
struct ResourceService: Service {
    let monitor: ResourceMonitor

    func run() async throws {
        try? await Task.sleep(for: .seconds(5))
        while !Task.isShuttingDownGracefully, !Task.isCancelled {
            await monitor.tick()
            try await Task.sleep(for: .seconds(2))
        }
    }
}
