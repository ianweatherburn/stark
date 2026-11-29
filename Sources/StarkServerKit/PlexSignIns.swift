import Foundation
import PlexKit

/// Plex sign-ins in progress. Tokens stay on the server: the browser only ever holds the PIN id
/// and an opaque sign-in id, and both expire after 15 minutes.
actor PlexSignIns {
    struct Pending {
        var pin: PlexPin
        var createdAt: Date
    }

    struct Completed {
        var sealedToken: String
        var account: PlexAccount
        var createdAt: Date
    }

    static let lifetime: TimeInterval = 15 * 60

    private var pending: [Int: Pending] = [:]
    private var completed: [String: Completed] = [:]

    func addPending(_ pin: PlexPin) {
        purge()
        pending[pin.id] = Pending(pin: pin, createdAt: Date())
    }

    func isPending(_ id: Int) -> Bool {
        purge()
        return pending[id] != nil
    }

    func finishPending(_ id: Int) {
        pending[id] = nil
    }

    func complete(sealedToken: String, account: PlexAccount) -> String {
        purge()
        let id = RandomToken.make(bytes: 24)
        completed[id] = Completed(sealedToken: sealedToken, account: account, createdAt: Date())
        return id
    }

    func completed(_ id: String) -> Completed? {
        purge()
        return completed[id]
    }

    func discard(_ id: String) {
        completed[id] = nil
    }

    private func purge(now: Date = Date()) {
        pending = pending.filter { now.timeIntervalSince($0.value.createdAt) < Self.lifetime }
        completed = completed.filter { now.timeIntervalSince($0.value.createdAt) < Self.lifetime }
    }
}
