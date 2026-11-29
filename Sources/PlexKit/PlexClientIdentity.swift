import Foundation

/// How Stark identifies itself to plex.tv and Plex Media Server. The client identifier must be
/// stable for one Stark installation, because plex.tv lists it as a device on the account.
public struct PlexClientIdentity: Sendable, Hashable {
    public var clientIdentifier: String
    public var product: String
    public var version: String
    public var device: String
    public var platform: String

    public init(
        clientIdentifier: String,
        product: String = "Stark",
        version: String,
        device: String = "Docker",
        platform: String = "Linux"
    ) {
        self.clientIdentifier = clientIdentifier
        self.product = product
        self.version = version
        self.device = device
        self.platform = platform
    }

    /// The `X-Plex-*` headers every Plex request carries.
    public func headers(token: String? = nil) -> [(name: String, value: String)] {
        var headers: [(name: String, value: String)] = [
            ("Accept", "application/json"),
            ("X-Plex-Client-Identifier", clientIdentifier),
            ("X-Plex-Product", product),
            ("X-Plex-Version", version),
            ("X-Plex-Device", device),
            ("X-Plex-Device-Name", product),
            ("X-Plex-Platform", platform),
        ]
        if let token {
            headers.append(("X-Plex-Token", token))
        }
        return headers
    }
}
