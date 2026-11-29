import Foundation
import Observation

/// The live status of every configured server, as one observable model.
///
/// On the server, `updates()` turns changes into an async sequence that feeds the browser's live
/// event stream. In a future SwiftUI app the same model drives views directly.
@MainActor
@Observable
public final class StatusBoard {
    public private(set) var statuses: [String: ServerStatus] = [:]

    public init() {}

    public func update(_ status: ServerStatus) {
        statuses[status.id] = status
    }

    public func remove(id: String) {
        statuses[id] = nil
    }

    /// A sorted snapshot, stable for display.
    public var snapshot: [ServerStatus] {
        statuses.values.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    /// Emits the current snapshot, then a new one after every change to `statuses`.
    public func updates() -> Observations<[ServerStatus], Never> {
        Observations { self.snapshot }
    }
}
