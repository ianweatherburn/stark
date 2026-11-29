import Foundation

/// Probes every candidate connection in parallel and picks the best one that answered.
///
/// "Best" means the most preferred scope (local before overlay, remote, then relay), and the
/// lowest latency within that scope. Relay is chosen only when nothing else answers.
public enum ConnectionProber {
    public struct Result: Sendable {
        public var probes: [ConnectionProbe]
        public var best: ConnectionProbe?
    }

    public static func probe(
        _ candidates: [ServerConnection],
        check: @escaping @Sendable (ServerConnection) async throws -> Void
    ) async -> Result {
        let probes = await withTaskGroup(of: (Int, ConnectionProbe).self) { group in
            for (index, candidate) in candidates.enumerated() {
                group.addTask {
                    let clock = ContinuousClock()
                    let start = clock.now
                    do {
                        try await check(candidate)
                        let elapsed = start.duration(to: clock.now)
                        let ms = Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
                        return (index, ConnectionProbe(connection: candidate, latencyMilliseconds: max(ms, 0), failure: nil))
                    } catch {
                        return (index, ConnectionProbe(connection: candidate, latencyMilliseconds: nil, failure: String(describing: error)))
                    }
                }
            }
            var results: [(Int, ConnectionProbe)] = []
            for await result in group { results.append(result) }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
        return Result(probes: probes, best: choose(from: probes))
    }

    public static func choose(from probes: [ConnectionProbe]) -> ConnectionProbe? {
        probes
            .filter(\.succeeded)
            .min { lhs, rhs in
                if lhs.connection.scope != rhs.connection.scope {
                    return lhs.connection.scope < rhs.connection.scope
                }
                // Within a scope, an address the person entered wins over reported ones.
                let lhsManual = lhs.connection.manual ?? false, rhsManual = rhs.connection.manual ?? false
                if lhsManual != rhsManual { return lhsManual }
                return (lhs.latencyMilliseconds ?? .max) < (rhs.latencyMilliseconds ?? .max)
            }
    }
}
