import Foundation

/// One moment of a server's resource use, in the same shape for Plex and Silo. Every value is
/// optional: each server reports a different subset, and the UI draws only what is present.
public struct ResourceSample: Codable, Sendable, Hashable {
    public var at: Date
    /// Whole machine (or container, when a CPU limit binds), 0 to 100.
    public var cpuPercent: Double?
    /// The media server's own process, 0 to 100.
    public var processCPUPercent: Double?
    public var memoryPercent: Double?
    public var processMemoryPercent: Double?
    public var memoryUsedMB: Double?
    public var memoryTotalMB: Double?
    /// Network throughput in bits per second.
    public var networkInBps: Double?
    public var networkOutBps: Double?
    /// Plex: what Plex sent to players on the local network and outside it, bits per second.
    public var lanOutBps: Double?
    public var wanOutBps: Double?
    /// 1-minute load average and core count (Silo).
    public var load1: Double?
    public var cores: Int?
    public var gpus: [GPUSample]?

    public init(
        at: Date, cpuPercent: Double? = nil, processCPUPercent: Double? = nil, memoryPercent: Double? = nil,
        processMemoryPercent: Double? = nil, memoryUsedMB: Double? = nil, memoryTotalMB: Double? = nil,
        networkInBps: Double? = nil, networkOutBps: Double? = nil, lanOutBps: Double? = nil, wanOutBps: Double? = nil,
        load1: Double? = nil, cores: Int? = nil, gpus: [GPUSample]? = nil
    ) {
        self.at = at
        self.cpuPercent = cpuPercent
        self.processCPUPercent = processCPUPercent
        self.memoryPercent = memoryPercent
        self.processMemoryPercent = processMemoryPercent
        self.memoryUsedMB = memoryUsedMB
        self.memoryTotalMB = memoryTotalMB
        self.networkInBps = networkInBps
        self.networkOutBps = networkOutBps
        self.lanOutBps = lanOutBps
        self.wanOutBps = wanOutBps
        self.load1 = load1
        self.cores = cores
        self.gpus = gpus
    }

    /// Fills the values this sample lacks from another sample of the same moment.
    public func merged(with other: ResourceSample) -> ResourceSample {
        var result = self
        result.cpuPercent = cpuPercent ?? other.cpuPercent
        result.processCPUPercent = processCPUPercent ?? other.processCPUPercent
        result.memoryPercent = memoryPercent ?? other.memoryPercent
        result.processMemoryPercent = processMemoryPercent ?? other.processMemoryPercent
        result.memoryUsedMB = memoryUsedMB ?? other.memoryUsedMB
        result.memoryTotalMB = memoryTotalMB ?? other.memoryTotalMB
        result.networkInBps = networkInBps ?? other.networkInBps
        result.networkOutBps = networkOutBps ?? other.networkOutBps
        result.lanOutBps = lanOutBps ?? other.lanOutBps
        result.wanOutBps = wanOutBps ?? other.wanOutBps
        result.load1 = load1 ?? other.load1
        result.cores = cores ?? other.cores
        result.gpus = gpus ?? other.gpus
        return result
    }
}

/// One GPU at one moment (Silo only; Plex's API reports no GPU use).
public struct GPUSample: Codable, Sendable, Hashable {
    public var device: String?
    public var vendor: String?
    public var busyPercent: Double?
    public var videoPercent: Double?
    public var renderPercent: Double?
    public var memoryUsedMB: Double?
    public var memoryTotalMB: Double?
    /// Hardware-accelerated streams using this GPU.
    public var sessions: Int?

    public init(
        device: String? = nil, vendor: String? = nil, busyPercent: Double? = nil, videoPercent: Double? = nil,
        renderPercent: Double? = nil, memoryUsedMB: Double? = nil, memoryTotalMB: Double? = nil, sessions: Int? = nil
    ) {
        self.device = device
        self.vendor = vendor
        self.busyPercent = busyPercent
        self.videoPercent = videoPercent
        self.renderPercent = renderPercent
        self.memoryUsedMB = memoryUsedMB
        self.memoryTotalMB = memoryTotalMB
        self.sessions = sessions
    }
}

/// Space on one filesystem the media server uses (Silo only).
public struct DiskUsage: Codable, Sendable, Hashable {
    /// `scratch` for the transcode folder, `library-1`, `library-2`… for media roots.
    public var role: String
    public var path: String?
    public var usedGB: Double
    public var totalGB: Double
    public var scratch: Bool
    /// The last reading is carried forward because the disk didn't answer in time.
    public var stale: Bool

    public init(role: String, path: String? = nil, usedGB: Double, totalGB: Double, scratch: Bool = false, stale: Bool = false) {
        self.role = role
        self.path = path
        self.usedGB = usedGB
        self.totalGB = totalGB
        self.scratch = scratch
        self.stale = stale
    }

    public var usedPercent: Double { totalGB > 0 ? usedGB / totalGB * 100 : 0 }
}

/// One line from a media server's log.
public struct LogLine: Codable, Sendable, Hashable, Identifiable {
    public enum Level: String, Codable, Sendable, Comparable, CaseIterable {
        case debug, info, warning, error

        var rank: Int {
            switch self {
            case .debug: 0
            case .info: 1
            case .warning: 2
            case .error: 3
            }
        }

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rank < rhs.rank }

        /// Reads the level names Plex, Silo and common loggers use.
        public init(loose text: String?) {
            switch text?.lowercased() {
            case "error", "err", "fatal", "critical", "crit", "panic", "0": self = .error
            case "warn", "warning", "1": self = .warning
            case "debug", "trace", "verbose", "3", "4": self = .debug
            default: self = .info
            }
        }
    }

    public var id: String
    public var at: Date
    public var level: Level
    public var message: String
    /// Component or source, such as Silo's `component` or Plex's source file.
    public var source: String?
    /// More about the line, such as an API request's method, path and status.
    public var detail: String?
    /// An API request the server logged. Stark's own reads are among them, so the page can hide them.
    public var isRequest: Bool?

    public init(id: String, at: Date, level: Level, message: String, source: String? = nil) {
        self.id = id
        self.at = at
        self.level = level
        self.message = message
        self.source = source
    }
}
