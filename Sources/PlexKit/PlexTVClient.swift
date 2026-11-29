import Foundation
import StarkCore

/// Talks to plex.tv: PIN sign-in, password sign-in, the account, and the account's servers.
public struct PlexTVClient: Sendable {
    public static let plexTV = URL(string: "https://plex.tv")!
    public static let clientsPlexTV = URL(string: "https://clients.plex.tv")!

    let transport: any HTTPTransport
    let identity: PlexClientIdentity

    public init(transport: any HTTPTransport, identity: PlexClientIdentity) {
        self.transport = transport
        self.identity = identity
    }

    private var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// Starts a sign-in. `strong: true` gives a long code for the app.plex.tv redirect;
    /// `strong: false` gives a 4-character code to type at plex.tv/link.
    public func createPin(strong: Bool) async throws -> PlexPin {
        var components = URLComponents(url: Self.plexTV.appending(path: "api/v2/pins"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "strong", value: strong ? "true" : "false")]
        let response = try await transport.send(HTTPRequestData(
            method: "POST",
            url: components.url!,
            headers: identity.headers()
        ))
        try ServerClientError.check(response)
        return try decoder.decodeBody(PlexPin.self, from: response)
    }

    /// Polls a PIN. `authToken` is set once the person has approved the sign-in.
    public func checkPin(id: Int) async throws -> PlexPin {
        let response = try await transport.send(HTTPRequestData(
            url: Self.plexTV.appending(path: "api/v2/pins/\(id)"),
            headers: identity.headers()
        ))
        try ServerClientError.check(response)
        return try decoder.decodeBody(PlexPin.self, from: response)
    }

    /// The app.plex.tv page where the person approves a strong PIN.
    public func authURL(for pin: PlexPin, forwardURL: URL?) -> URL {
        var fragment = "?clientID=\(Self.encode(identity.clientIdentifier))&code=\(Self.encode(pin.code))"
        fragment += "&context%5Bdevice%5D%5Bproduct%5D=\(Self.encode(identity.product))"
        if let forwardURL {
            fragment += "&forwardUrl=\(Self.encode(forwardURL.absoluteString))"
        }
        return URL(string: "https://app.plex.tv/auth#\(fragment)")!
    }

    /// Signs in with a plex.tv username or email and password. `verificationCode` is the 2FA
    /// code when the account uses two-factor authentication. Stark never stores the password.
    public func signIn(login: String, password: String, verificationCode: String?) async throws -> String {
        var form = [("login", login), ("password", password), ("rememberMe", "true")]
        if let verificationCode, !verificationCode.isEmpty {
            form.append(("verificationCode", verificationCode))
        }
        let body = form.map { "\(Self.encode($0.0))=\(Self.encode($0.1))" }.joined(separator: "&")
        var headers = identity.headers()
        headers.append(("Content-Type", "application/x-www-form-urlencoded"))
        let response = try await transport.send(HTTPRequestData(
            method: "POST",
            url: Self.plexTV.appending(path: "api/v2/users/signin"),
            headers: headers,
            body: Data(body.utf8)
        ))
        try ServerClientError.check(response)
        struct SignIn: Decodable { var authToken: String }
        return try decoder.decodeBody(SignIn.self, from: response).authToken
    }

    /// The signed-in account, including whether it has Plex Pass.
    public func account(token: String) async throws -> PlexAccount {
        let response = try await transport.send(HTTPRequestData(
            url: Self.plexTV.appending(path: "api/v2/user"),
            headers: identity.headers(token: token)
        ))
        try ServerClientError.check(response)
        return try decoder.decodeBody(PlexAccount.self, from: response)
    }

    /// The servers on the account, with every known connection including relay.
    public func servers(token: String) async throws -> [PlexResource] {
        var components = URLComponents(
            url: Self.clientsPlexTV.appending(path: "api/v2/resources"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "includeHttps", value: "1"),
            URLQueryItem(name: "includeRelay", value: "1"),
            URLQueryItem(name: "includeIPv6", value: "1"),
        ]
        let response = try await transport.send(HTTPRequestData(
            url: components.url!,
            headers: identity.headers(token: token)
        ))
        try ServerClientError.check(response)
        return try decoder.decodeBody([PlexResource].self, from: response).filter(\.isServer)
    }

    static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
