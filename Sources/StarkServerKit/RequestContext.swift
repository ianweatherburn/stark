import Foundation
import Hummingbird
import NIOCore

/// Per-request state: the client's address and, once signed in, the session.
public struct StarkRequestContext: RequestContext {
    public var coreContext: CoreRequestContextStorage
    public var session: SessionRecord?
    /// Who is signed in, once the session is checked.
    var principal: Principal?
    /// True when the request is signed in only because it comes from a local network
    /// (`STARK_LOCAL_NETWORKS`), not with a session cookie.
    public var localNetwork = false
    public let remoteAddress: SocketAddress?

    public init(source: Source) {
        self.coreContext = .init(source: source)
        self.remoteAddress = source.channel.remoteAddress
    }

    public var requestDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public var responseEncoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    /// The client IP for rate limiting and the audit log. Proxy headers are not trusted yet; the
    /// reverse-proxy release adds a trusted-proxy list.
    public var clientIP: String {
        remoteAddress?.ipAddress ?? "unknown"
    }
}
