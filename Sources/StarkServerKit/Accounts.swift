import Foundation
import HummingbirdBcrypt
import NIOPosix
import SQLiteNIO

/// The single Owner account of this release.
public struct OwnerAccount: Codable, Sendable, Equatable {
    public var username: String
}

/// Password hashing on the shared thread pool, so bcrypt's deliberate cost never blocks the
/// event loops.
enum PasswordHasher {
    static let cost: UInt8 = 12

    static func hash(_ password: String) async throws -> String {
        try await NIOThreadPool.singleton.runIfActive { Bcrypt.hash(password, cost: cost) }
    }

    static func verify(_ password: String, hash: String) async throws -> Bool {
        try await NIOThreadPool.singleton.runIfActive { Bcrypt.verify(password, hash: hash) }
    }

    /// A fixed hash, verified when the username is wrong so timing does not reveal it.
    static let decoyHash = Bcrypt.hash("stark-decoy-password", cost: cost)
}

public enum PasswordPolicy {
    public static let minimumLength = 12

    /// Returns a reason the password is unacceptable, or nil.
    public static func problem(with password: String, username: String) -> String? {
        if password.count < minimumLength { return "Use at least \(minimumLength) characters." }
        if password.count > 128 { return "Use at most 128 characters." }
        if password.lowercased() == username.lowercased() { return "The password must differ from the username." }
        return nil
    }
}

/// Owner account storage.
struct OwnerStore: Sendable {
    let database: Database

    func owner() async throws -> (account: OwnerAccount, passwordHash: String)? {
        guard let row = try await database.query("SELECT username, password_hash FROM owner WHERE id = 1").first,
              let username = row.column("username")?.string,
              let hash = row.column("password_hash")?.string
        else { return nil }
        return (OwnerAccount(username: username), hash)
    }

    func hasOwner() async throws -> Bool {
        try await owner() != nil
    }

    /// Creates the owner. Fails if one exists, so setup can only ever happen once.
    func create(username: String, password: String) async throws -> Bool {
        let hash = try await PasswordHasher.hash(password)
        let rows = try await database.query(
            "INSERT INTO owner (id, username, password_hash, created_at) VALUES (1, ?, ?, ?) ON CONFLICT(id) DO NOTHING RETURNING id",
            [.text(username), .text(hash), .text(ISO8601DateFormatter().string(from: Date()))]
        )
        return !rows.isEmpty
    }

    func updatePassword(_ password: String) async throws {
        let hash = try await PasswordHasher.hash(password)
        try await database.query("UPDATE owner SET password_hash = ? WHERE id = 1", [.text(hash)])
    }
}

/// A signed-in browser session.
public struct SessionRecord: Sendable, Equatable {
    public var idHash: String
    public var createdAt: Date
    public var expiresAt: Date
    /// The Stark user (a person on the Users page) signed in; nil for the owner.
    public var personID: Int? = nil

    /// Stands in for a session on a request from a local network. It isn't stored, so revoking
    /// it does nothing.
    static var localNetwork: SessionRecord {
        SessionRecord(idHash: "local-network", createdAt: .now, expiresAt: .distantFuture)
    }
}

/// Server-side sessions. The cookie holds a random token; the database holds only its SHA-256.
struct SessionStore: Sendable {
    static let cookieName = "stark_session"
    static let absoluteLifetime: TimeInterval = 30 * 24 * 3600
    static let idleLifetime: TimeInterval = 7 * 24 * 3600

    let database: Database

    func create(userAgent: String?, ip: String?, personID: Int? = nil) async throws -> (token: String, record: SessionRecord) {
        let token = RandomToken.make()
        let now = Date()
        let record = SessionRecord(
            idHash: RandomToken.sha256Hex(token),
            createdAt: now,
            expiresAt: now.addingTimeInterval(Self.absoluteLifetime),
            personID: personID
        )
        try await database.query(
            "INSERT INTO sessions (id_hash, created_at, last_seen_at, expires_at, user_agent, ip, person_id) VALUES (?, ?, ?, ?, ?, ?, ?)",
            [
                .text(record.idHash), .float(now.timeIntervalSince1970), .float(now.timeIntervalSince1970),
                .float(record.expiresAt.timeIntervalSince1970),
                userAgent.map { .text(String($0.prefix(256))) } ?? .null,
                ip.map { .text($0) } ?? .null,
                personID.map { .integer($0) } ?? .null,
            ]
        )
        return (token, record)
    }

    /// Finds a live session and refreshes its idle timer. Expired sessions are deleted.
    func validate(token: String) async throws -> SessionRecord? {
        let idHash = RandomToken.sha256Hex(token)
        guard let row = try await database.query(
            "SELECT created_at, last_seen_at, expires_at, person_id FROM sessions WHERE id_hash = ?", [.text(idHash)]
        ).first,
            let created = row.column("created_at")?.double,
            let lastSeen = row.column("last_seen_at")?.double,
            let expires = row.column("expires_at")?.double
        else { return nil }
        let now = Date().timeIntervalSince1970
        if now >= expires || now - lastSeen >= Self.idleLifetime {
            try await revoke(idHash: idHash)
            return nil
        }
        if now - lastSeen > 60 {
            try await database.query("UPDATE sessions SET last_seen_at = ? WHERE id_hash = ?", [.float(now), .text(idHash)])
        }
        return SessionRecord(
            idHash: idHash,
            createdAt: Date(timeIntervalSince1970: created),
            expiresAt: Date(timeIntervalSince1970: expires),
            personID: row.column("person_id")?.integer
        )
    }

    func revoke(idHash: String) async throws {
        try await database.query("DELETE FROM sessions WHERE id_hash = ?", [.text(idHash)])
    }

    /// Signs the owner out of every browser, for example after a password change. Other
    /// people's sessions are theirs and stay.
    func revokeAll(except idHash: String? = nil) async throws {
        if let idHash {
            try await database.query("DELETE FROM sessions WHERE id_hash != ? AND person_id IS NULL", [.text(idHash)])
        } else {
            try await database.query("DELETE FROM sessions WHERE person_id IS NULL")
        }
    }
}

/// Limits sign-in and setup attempts per client address.
actor AttemptLimiter {
    private struct Entry {
        var failures: [Date] = []
        var lockedUntil: Date?
    }

    private var entries: [String: Entry] = [:]
    let maxFailures: Int
    let window: TimeInterval
    let lockout: TimeInterval

    init(maxFailures: Int = 5, window: TimeInterval = 15 * 60, lockout: TimeInterval = 15 * 60) {
        self.maxFailures = maxFailures
        self.window = window
        self.lockout = lockout
    }

    /// Seconds until the key may try again, or nil when allowed now.
    func retryAfter(_ key: String, now: Date = Date()) -> Int? {
        guard let until = entries[key]?.lockedUntil, until > now else { return nil }
        return Int(until.timeIntervalSince(now).rounded(.up))
    }

    func recordFailure(_ key: String, now: Date = Date()) {
        var entry = entries[key, default: Entry()]
        entry.failures = entry.failures.filter { now.timeIntervalSince($0) < window } + [now]
        if entry.failures.count >= maxFailures {
            entry.lockedUntil = now.addingTimeInterval(lockout)
            entry.failures.removeAll()
        }
        entries[key] = entry
    }

    func recordSuccess(_ key: String) {
        entries[key] = nil
    }
}

/// Audit trail of sign-ins and administrative actions, shown in the app later.
struct AuditLog: Sendable {
    let database: Database

    func record(_ event: String, detail: String? = nil, ip: String? = nil) async {
        _ = try? await database.query(
            "INSERT INTO audit_log (at, event, detail, ip) VALUES (?, ?, ?, ?)",
            [.float(Date().timeIntervalSince1970), .text(event), detail.map { .text($0) } ?? .null, ip.map { .text($0) } ?? .null]
        )
    }
}

/// The one-time code that unlocks first-run setup. It is printed to the container log and kept
/// only in memory, so a person must have access to the logs to claim the Owner account.
actor SetupGate {
    private(set) var code: String?

    func issueCode() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var generator = SystemRandomNumberGenerator()
        let raw = String((0..<12).map { _ in alphabet.randomElement(using: &generator)! })
        let formatted = stride(from: 0, to: 12, by: 4).map { start in
            let begin = raw.index(raw.startIndex, offsetBy: start)
            return String(raw[begin..<raw.index(begin, offsetBy: 4)])
        }.joined(separator: "-")
        code = formatted
        return formatted
    }

    func matches(_ candidate: String) -> Bool {
        guard let code else { return false }
        let normalized = candidate.uppercased().filter { $0.isLetter || $0.isNumber }
        return RandomToken.constantTimeEquals(normalized, code.filter { $0 != "-" })
    }

    func consume() {
        code = nil
    }
}
