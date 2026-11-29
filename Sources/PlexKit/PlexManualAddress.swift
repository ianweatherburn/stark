import Foundation
import StarkCore

/// Turns an address the person typed for their Plex server into connections to probe.
///
/// Accepts `192.168.1.50`, `192.168.1.50:32400`, `plex.lan`, or a full `http(s)://` URL. A
/// missing scheme means `http` and a missing port means 32400. For a plain IPv4 address, Stark
/// also tries the server's own `*.plex.direct` HTTPS name for that address, which works when Plex
/// is set to require secure connections.
public enum PlexManualAddress {
    public enum Failure: Error, CustomStringConvertible {
        case invalid(String)
        public var description: String {
            switch self {
            case .invalid(let text):
                "\"\(text)\" isn't an address Stark can use. Enter an IP address or host name, optionally with a port, such as 192.168.1.50:32400."
            }
        }
    }

    /// Normalises the typed text to a URL with scheme and port.
    public static func url(from text: String) throws -> URL {
        var raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while raw.hasSuffix("/") { raw.removeLast() }
        guard !raw.isEmpty, !raw.contains(" ") else { throw Failure.invalid(text) }
        if !raw.contains("://") { raw = "http://" + raw }
        guard var components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty
        else { throw Failure.invalid(text) }
        components.scheme = scheme
        if components.port == nil { components.port = 32400 }
        components.path = ""
        components.query = nil
        components.fragment = nil
        guard let url = components.url else { throw Failure.invalid(text) }
        return url
    }

    /// The connections to probe for a typed address, given the plex.direct host names plex.tv
    /// reported for the server (used to find the server's certificate hash).
    public static func connections(for url: URL, scope: ConnectionScope, knownConnections: [ServerConnection]) -> [ServerConnection] {
        var result = [ServerConnection(url: url, scope: scope, manual: true)]
        guard let host = url.host(), url.scheme == "http",
              host.split(separator: ".").count == 4, host.split(separator: ".").allSatisfy({ UInt8($0) != nil }),
              let hash = plexDirectHash(in: knownConnections)
        else { return result }
        let name = host.replacingOccurrences(of: ".", with: "-") + "." + hash + ".plex.direct"
        if let secure = URL(string: "https://\(name):\(url.port ?? 32400)") {
            result.append(ServerConnection(url: secure, scope: scope, manual: true))
        }
        return result
    }

    /// The certificate hash label in `a-b-c-d.<hash>.plex.direct`.
    static func plexDirectHash(in connections: [ServerConnection]) -> String? {
        for connection in connections {
            guard let host = connection.url.host(), host.hasSuffix(".plex.direct") else { continue }
            let labels = host.split(separator: ".")
            if labels.count >= 4 { return String(labels[labels.count - 3]) }
        }
        return nil
    }
}
