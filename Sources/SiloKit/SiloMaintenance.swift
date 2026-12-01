import Foundation
import StarkCore

// Silo server management: the task registry, background jobs, library scans and metadata
// refreshes, restarting the server, and accounts' sign-ins (the devices signed in to Silo).

struct SiloAdminTask: Decodable {
    struct Execution: Decodable {
        var started_at: String?
        var completed_at: String?
        var duration_ms: Double?
        var status: String?
        var error_message: String?
    }
    struct Trigger: Decodable {
        var type: String?
        var interval_ms: Double?
        var time_of_day: String?
        var day_of_week: Int?
    }
    var key: String
    var name: String?
    var description: String?
    var category: String?
    var state: String?
    var progress: Double?
    var manual_only: Bool?
    var started_at: String?
    var next_run_at: String?
    var last_execution: Execution?
    var triggers: [Trigger]?
}

struct SiloAdminJob: Decodable {
    struct Progress: Decodable {
        var current: Double?
        var total: Double?
        var unit: String?
    }
    var id: String
    var kind: String?
    var state: String?
    var terminal: Bool?
    var cancelable: Bool?
    var started_at: String?
    var created_at: String?
    var library_id: String?
    var library_name: String?
    var progress: Progress?
}

struct SiloLoginSession: Decodable {
    var id: String
    var device_id: String?
    var device_name: String?
    var device_platform: String?
    var ip_address: String?
    var created_at: String?
    var last_seen_at: String?
}

/// A Silo account's sign-ins, for the Devices list.
public struct SiloAccountSignIns: Sendable {
    public var userID: String
    public var username: String
    public var devices: [ServerDevice]
}

extension SiloClient {
    static func milliseconds(_ text: String?) -> Double? {
        guard let text, !text.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
        return date.map { $0.timeIntervalSince1970 * 1000 }
    }

    /// Silo's task registry: every task, whether it is running, when it last ran and how that went.
    public func tasks() async throws -> [ServerTask] {
        struct Collection: Decodable { var items: [SiloAdminTask] }
        let response = try await adminRequest("GET", "api/v2/admin/tasks")
        return try JSONDecoder().decodeBody(Collection.self, from: response).items.map(Self.task)
    }

    static func task(_ item: SiloAdminTask) -> ServerTask {
        let running = item.state == "running" || item.state == "cancelling"
        return ServerTask(
            id: item.key, name: item.name ?? item.key, description: item.description, category: item.category,
            schedule: schedule(item), running: running, progress: running ? percent(item.progress) : nil,
            startedAt: milliseconds(item.started_at),
            lastRunAt: milliseconds(item.last_execution?.completed_at ?? item.last_execution?.started_at),
            lastResult: item.last_execution?.status, lastError: item.last_execution?.error_message,
            lastDurationSeconds: item.last_execution?.duration_ms.map { $0 / 1000 },
            nextRunAt: milliseconds(item.next_run_at), canRun: !running, canCancel: item.state == "running"
        )
    }

    /// Silo reports progress without saying its scale; a value of at most 1 is read as a fraction.
    static func percent(_ value: Double?) -> Double? {
        guard let value, value > 0 else { return nil }
        return min(100, value <= 1 ? value * 100 : value)
    }

    static func schedule(_ item: SiloAdminTask) -> String {
        if item.manual_only == true { return "Only when started" }
        let days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let parts = (item.triggers ?? []).compactMap { trigger -> String? in
            switch trigger.type {
            case "interval": return trigger.interval_ms.map { MaintenanceText.every(seconds: $0 / 1000) }
            case "daily": return "Daily" + (trigger.time_of_day.map { " at \($0)" } ?? "")
            case "weekly":
                let day = trigger.day_of_week.flatMap { (0..<7).contains($0) ? days[$0] : nil }
                return "Weekly" + (day.map { " on \($0)" } ?? "") + (trigger.time_of_day.map { " at \($0)" } ?? "")
            case "startup": return "When Silo starts"
            default: return nil
            }
        }
        return parts.isEmpty ? "Only when started" : parts.joined(separator: "; ")
    }

    public func runTask(key: String) async throws {
        _ = try await adminRequest("POST", "api/v2/admin/tasks/\(Self.pathPart(key))/run")
    }

    public func cancelTask(key: String) async throws {
        _ = try await adminRequest("POST", "api/v2/admin/tasks/\(Self.pathPart(key))/cancel")
    }

    /// Background work in progress: running tasks and unfinished jobs (library refreshes and
    /// the like).
    public func activities() async throws -> [BackgroundActivity] {
        async let taskList = tasks()
        async let jobList = runningJobs()
        let running = try await taskList.filter(\.running).map { task in
            BackgroundActivity(id: "task:\(task.id)", kind: "task", title: task.name, subtitle: task.category.map { $0.capitalized },
                           progress: task.progress, cancellable: task.canCancel, startedAt: task.startedAt)
        }
        return running + ((try? await jobList) ?? [])
    }

    func runningJobs() async throws -> [BackgroundActivity] {
        struct Collection: Decodable { var items: [SiloAdminJob] }
        let response = try await adminRequest("GET", "api/v2/admin/jobs", query: [URLQueryItem(name: "limit", value: "50")])
        return try JSONDecoder().decodeBody(Collection.self, from: response).items.filter { $0.terminal != true }.map(Self.activity)
    }

    static func activity(_ job: SiloAdminJob) -> BackgroundActivity {
        let words = (job.kind ?? "job").replacingOccurrences(of: "_", with: " ")
        var progress: Double?
        var detail = job.library_name
        if let current = job.progress?.current, let total = job.progress?.total, total > 0 {
            progress = min(100, current / total * 100)
            let counted = "\(Int(current)) of \(Int(total))" + (job.progress?.unit.map { " \($0)" } ?? "")
            detail = [detail, counted].compactMap { $0 }.joined(separator: " · ")
        }
        return BackgroundActivity(
            id: "job:\(job.id)", kind: job.kind ?? "job", title: words.prefix(1).uppercased() + words.dropFirst(), subtitle: detail,
            progress: progress, cancellable: job.cancelable == true, libraryID: job.library_id,
            startedAt: milliseconds(job.started_at ?? job.created_at)
        )
    }

    /// Stops a running task (`task:<key>`) or job (`job:<id>`).
    public func cancelActivity(id: String) async throws {
        if id.hasPrefix("task:") {
            try await cancelTask(key: String(id.dropFirst(5)))
        } else if id.hasPrefix("job:") {
            _ = try await adminRequest("POST", "api/v2/admin/jobs/\(Self.pathPart(String(id.dropFirst(4))))/cancel")
        } else {
            throw ServerClientError.notFound
        }
    }

    /// Looks for new, changed and removed files in one library.
    public func scanLibrary(id: String) async throws {
        _ = try await adminRequest("POST", "api/v2/scan", json: ["library_id": id])
    }

    /// Stops a library's queued and running scans.
    public func cancelScan(libraryID: String) async throws {
        _ = try await adminRequest("POST", "api/v2/scan/cancel", json: ["library_id": libraryID])
    }

    /// Downloads metadata again: `full` for every item, otherwise only stale items.
    public func refreshLibraryMetadata(id: String, full: Bool) async throws {
        _ = try await adminRequest("POST", "api/v2/libraries/\(Self.pathPart(id))/refresh-metadata", json: ["mode": full ? "full" : "quick"])
    }

    /// Asks Silo to restart. Anyone watching sees `message` first.
    public func restart(message: String) async throws -> String {
        struct Answer: Decodable { var status: String?; var message: String? }
        let response = try await adminRequest("POST", "api/v2/admin/server/restart", json: [
            "title": "Server restarting", "message": String(message.prefix(1024)), "reason": "restarted_from_stark",
        ])
        let answer = try? JSONDecoder().decode(Answer.self, from: response.body)
        return answer?.message ?? answer?.status ?? "restart_requested"
    }

    /// Every account's sign-ins (one per signed-in device). Accounts are read a few at a time.
    public func signIns(users: [SiloManagedUser]) async throws -> [SiloAccountSignIns] {
        var results: [SiloAccountSignIns] = []
        var firstError: (any Error)?
        for chunk in stride(from: 0, to: users.count, by: 4).map({ Array(users[$0..<min($0 + 4, users.count)]) }) {
            await withTaskGroup(of: Result<SiloAccountSignIns, any Error>.self) { group in
                for user in chunk {
                    group.addTask {
                        do {
                            let sessions = try await self.all("api/v2/admin/users/\(Self.pathPart(user.id))/login-sessions", as: SiloLoginSession.self)
                            let name = user.username ?? user.email ?? user.id
                            return .success(SiloAccountSignIns(userID: user.id, username: name, devices: sessions.map { Self.device($0, user: name, userID: user.id) }))
                        } catch {
                            return .failure(error)
                        }
                    }
                }
                for await result in group {
                    switch result {
                    case .success(let signIns): results.append(signIns)
                    case .failure(let error): if firstError == nil { firstError = error }
                    }
                }
            }
        }
        if results.isEmpty, !users.isEmpty, let firstError { throw firstError }
        return results
    }

    static func device(_ session: SiloLoginSession, user: String, userID: String) -> ServerDevice {
        let name = session.device_name?.isEmpty == false ? session.device_name! : (session.device_platform ?? "Signed-in device")
        return ServerDevice(
            id: session.id, name: name, platform: session.device_platform, user: user, userID: userID,
            address: session.ip_address?.isEmpty == false ? session.ip_address : nil,
            lastSeenAt: milliseconds(session.last_seen_at), createdAt: milliseconds(session.created_at), removable: true
        )
    }

    /// Signs one device out of an account (revokes that login session).
    public func revokeSignIn(userID: String, sessionID: String) async throws {
        _ = try await adminRequest("DELETE", "api/v2/admin/users/\(Self.pathPart(userID))/login-sessions/\(Self.pathPart(sessionID))")
    }
}
