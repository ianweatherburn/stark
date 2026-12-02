import Foundation
import StarkCore

// Signing in to Stark with a Silo account: Silo's device pairing (`/api/v2/auth/device/*`). Stark
// opens a request, the person approves its code in Silo, and Stark collects the session tokens and
// reads whose account approved it. For the owner Stark signs that Silo session out again; for
// anyone else it keeps the tokens (sealed) to rate and favorite as them.

public struct SiloDeviceLogin: Sendable, Hashable {
    public var deviceCode: String
    public var userCode: String
    public var verificationURL: String
    public var verificationURLComplete: String?
    public var expiresIn: Int
    public var interval: Int
}

public enum SiloDeviceLoginState: Sendable, Hashable {
    case pending
    /// Approved: the approving account and the session's tokens.
    case approved(accountID: String, username: String, tokens: SiloTokens)
    case ended(String)
}

/// A Silo login session's tokens. The access token is short-lived; the refresh token renews it.
public struct SiloTokens: Codable, Sendable, Hashable {
    public var accessToken: String
    public var refreshToken: String?
    public var expiresIn: Int?

    public init(accessToken: String, refreshToken: String? = nil, expiresIn: Int? = nil) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresIn = expiresIn
    }
}

public struct SiloAccount: Codable, Sendable, Hashable {
    public var id: String
    public var username: String
    public var role: String?
}

struct SiloDeviceStartResponse: Decodable {
    var device_code: String
    var user_code: String
    var verification_uri: String
    var verification_uri_complete: String?
    var expires_in: Int?
    var interval: Int?
}

struct SiloDevicePollResponse: Decodable {
    struct Tokens: Decodable {
        var access_token: String
        var refresh_token: String?
        var expires_in: Int?
        var user: SiloAccount?
    }
    var status: String
    var tokens: Tokens?
}

extension SiloClient {
    /// Opens a pairing request bound to a secret Stark keeps (`binding` is base64url SHA-256 of
    /// it), so only Stark can collect it.
    public func startDeviceLogin(deviceName: String, platform: String, binding: String) async throws -> SiloDeviceLogin {
        let body: [String: Any] = [
            "device_name": deviceName, "device_platform": platform, "client_purpose": "device_login",
            "binding": binding,
        ]
        let response = try await publicPost("api/v2/auth/device/start", body)
        let start = try JSONDecoder().decodeBody(SiloDeviceStartResponse.self, from: response)
        return SiloDeviceLogin(
            deviceCode: start.device_code, userCode: start.user_code, verificationURL: start.verification_uri,
            verificationURLComplete: start.verification_uri_complete, expiresIn: start.expires_in ?? 600, interval: max(start.interval ?? 5, 2)
        )
    }

    /// `bindingSecret` is the secret itself, base64url.
    public func pollDeviceLogin(deviceCode: String, bindingSecret: String) async throws -> SiloDeviceLoginState {
        let response = try await publicPost("api/v2/auth/device/poll", ["device_code": deviceCode, "binding_secret": bindingSecret])
        return try Self.loginState(JSONDecoder().decodeBody(SiloDevicePollResponse.self, from: response))
    }

    static func loginState(_ poll: SiloDevicePollResponse) throws -> SiloDeviceLoginState {
        switch poll.status {
        case "pending": return .pending
        case "approved":
            guard let tokens = poll.tokens, let user = tokens.user else { throw ServerClientError.invalidResponse("Silo approved the sign-in without an account.") }
            return .approved(accountID: user.id, username: user.username,
                             tokens: SiloTokens(accessToken: tokens.access_token, refreshToken: tokens.refresh_token, expiresIn: tokens.expires_in))
        case "denied": return .ended("The sign-in was denied in Silo.")
        case "expired": return .ended("The code expired. Start again.")
        case "canceled": return .ended("The sign-in was cancelled.")
        default: return .ended("Silo already used this sign-in. Start again.")
        }
    }

    /// Withdraws a pairing request nobody approved.
    public func cancelDeviceLogin(deviceCode: String) async {
        _ = try? await publicPost("api/v2/auth/device/cancel", ["device_code": deviceCode])
    }

    /// The account this client's credential (API key or session token) belongs to.
    public func account() async throws -> SiloAccount {
        try JSONDecoder().decodeBody(SiloAccount.self, from: try await adminRequest("GET", "api/v2/account/me"))
    }

    /// Exchanges a refresh token for a new pair (`POST /api/v2/auth/refresh`).
    public func refresh(_ refreshToken: String) async throws -> SiloTokens {
        struct Refreshed: Decodable {
            var access_token: String
            var refresh_token: String
            var expires_in: Int
        }
        let response = try await publicPost("api/v2/auth/refresh", ["refresh_token": refreshToken])
        let fresh = try JSONDecoder().decodeBody(Refreshed.self, from: response)
        return SiloTokens(accessToken: fresh.access_token, refreshToken: fresh.refresh_token, expiresIn: fresh.expires_in)
    }

    /// Signs this client's session token out. Stark only needed it to read who approved.
    public func logout() async {
        _ = try? await adminRequest("POST", "api/v2/auth/logout")
    }

    private func publicPost(_ path: String, _ json: [String: Any]) async throws -> HTTPResponseData {
        let body = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        let response = try await transport.send(HTTPRequestData(
            method: "POST", url: baseURL.appending(path: path),
            headers: [("Accept", "application/json"), ("Content-Type", "application/json")], body: body, timeout: .seconds(10)
        ))
        try Self.checkAdmin(response)
        return response
    }
}
