import Foundation
import StarkCore

/// Turns a server's plex.tv connection list into an ordered list of candidates to probe.
///
/// Order: local plex.direct HTTPS, local plain IP over HTTP, remote direct, and relay last.
/// The plain-IP candidate exists because routers with DNS rebinding protection block
/// `*.plex.direct` names that resolve to private addresses, which is the usual reason other
/// clients fall back to relay.
public enum PlexConnectionPlanner {
    public static func candidates(for resource: PlexResource) -> [ServerConnection] {
        var seen = Set<String>()
        var ordered: [(rank: Int, connection: ServerConnection)] = []

        func add(_ urlString: String, scope: ConnectionScope, rank: Int) {
            guard let url = URL(string: urlString), seen.insert(url.absoluteString).inserted else { return }
            ordered.append((rank, ServerConnection(url: url, scope: scope)))
        }

        for connection in resource.connections {
            if connection.relay {
                add(connection.uri, scope: .relay, rank: 40)
            } else if connection.local {
                add(connection.uri, scope: .local, rank: 10)
                if connection.IPv6 != true {
                    add("http://\(connection.address):\(connection.port)", scope: .local, rank: 11)
                }
            } else {
                add(connection.uri, scope: .remote, rank: 20)
            }
        }
        return ordered.enumerated()
            .sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }
            .map(\.element.connection)
    }

    /// Extracts the IP address encoded in a plex.direct host name, for example
    /// `192-168-1-10.0123abcd.plex.direct` gives `192.168.1.10`.
    public static func ipAddress(fromPlexDirectHost host: String) -> String? {
        guard host.hasSuffix(".plex.direct"), let label = host.split(separator: ".").first else { return nil }
        let parts = label.split(separator: "-")
        if parts.count == 4, parts.allSatisfy({ UInt8($0) != nil }) {
            return parts.joined(separator: ".")
        }
        return nil
    }
}
