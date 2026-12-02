import Foundation
import Hummingbird
import StarkCore

// Request and response bodies of Stark's own API.

struct HealthResponse: ResponseCodable { var status: String }

struct SetupStatusResponse: ResponseCodable {
    var needsSetup: Bool
    var version: String
}

struct SetupRequest: Decodable {
    var setupCode: String
    var username: String
    var password: String
}

struct LoginRequest: Decodable {
    var username: String
    var password: String
}

struct ChangePasswordRequest: Decodable {
    var currentPassword: String
    var newPassword: String
}

struct MeResponse: ResponseCodable {
    var signedIn: Bool
    var username: String?
    /// Signed in only because the device is on a local network, so there's nothing to sign out of.
    var localNetwork = false
    /// The address Stark sees for this device, so the owner can check `STARK_LOCAL_NETWORKS`.
    var address: String?
    /// The name shown for whoever is signed in: the owner's username or the person's alias or name.
    var name: String?
    var admin = false
    var owner = false
    var personId: Int?
    /// Whose picture to show (`/api/people/{id}/avatar`): the person, or the owner's own account.
    var avatarPersonId: Int?
    /// The admin-only functions (`Permission` ids) this user may use.
    var can: [String] = []
    var hasPin = false
    /// Has a Plex account but no plex.tv token yet (a managed user whose profile has a PIN, or
    /// someone who hasn't signed in with Plex): Settings offers to connect it.
    var plexPending = false
    /// A local-network device that must pick whose Stark it is before anything else.
    var pickProfile = false
}

struct ServersResponse: ResponseCodable {
    var servers: [ServerStatus]
}

struct ServerResponse: ResponseCodable {
    var server: ServerStatus
}

struct StartPlexPinRequest: Decodable {
    /// `redirect` (app.plex.tv approval page) or `link` (4-character code at plex.tv/link).
    var mode: String
    /// Where app.plex.tv sends the person back to after approving. Must be on Stark's origin.
    var forwardUrl: String?
}

struct StartPlexPinResponse: ResponseCodable {
    var pinId: Int
    var code: String
    var authUrl: String?
    var linkUrl: String?
    var expiresInSeconds: Int
}

struct PlexPinStatusResponse: ResponseCodable {
    /// `pending`, `approved` or `expired`.
    var status: String
    var signInId: String?
}

struct PlexPasswordSignInRequest: Decodable {
    var login: String
    var password: String
    var verificationCode: String?
}

struct PlexSignInResponse: ResponseCodable {
    var signInId: String
}

struct PlexAccountSummary: ResponseCodable {
    var name: String
    var hasPlexPass: Bool
}

struct PlexServerChoice: ResponseCodable {
    struct Connection: Codable, Sendable {
        var url: String
        var scope: ConnectionScope
    }

    var clientIdentifier: String
    var name: String
    var version: String?
    var owned: Bool
    var alreadyAdded: Bool
    var connections: [Connection]
}

struct PlexServerChoicesResponse: ResponseCodable {
    var account: PlexAccountSummary
    var servers: [PlexServerChoice]
}

struct AddPlexServerRequest: Decodable {
    var clientIdentifier: String
    /// Optional address on the person's network, such as `192.168.1.50:32400`.
    var address: String?
    /// Optional name to show instead of the server's own name.
    var friendlyName: String?
}

struct SetServerNameRequest: Decodable {
    /// Friendly name, or nil or empty to use the server's own name again.
    var name: String?
}

struct SetServerAddressRequest: Decodable {
    /// Address to use, or nil or empty to clear it.
    var address: String?
}

struct AddSiloServerRequest: Decodable {
    var url: String
    var apiKey: String
    /// Optional friendly name.
    var name: String?
}

extension BuildInfo: ResponseCodable {}
extension Changelog: ResponseCodable {}
