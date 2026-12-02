import Foundation
import StarkCore

// Managing Silo accounts: their restrictions and libraries, signup invite codes, and new accounts.

/// An account as Silo's admin API describes it.
public struct SiloManagedUser: Decodable, Sendable, Equatable {
    public var id: String
    public var username: String?
    public var email: String?
    public var role: String?
    public var is_owner: Bool?
    public var enabled: Bool?
    public var last_active_at: String?
    public var created_at: String?
    /// The libraries the account may open; empty or missing means all.
    public var library_ids: [String]?
    public var download_allowed: Bool?
    public var transcode_allowed: Bool?
    public var max_streams: Int?
    public var max_transcodes: Int?
    public var max_playback_quality: String?
    public var max_remote_stream_bitrate_kbps: Int?
    public var access_group_id: String?
    public var effective_policy: Policy?

    /// What applies after access groups and server defaults.
    public struct Policy: Decodable, Sendable, Equatable {
        public var library_ids: [String]?
        public var download_allowed: Bool?
        public var transcode_allowed: Bool?
        public var max_streams: Int?
        public var max_transcodes: Int?
        public var max_playback_quality: String?
        public var max_remote_stream_bitrate_kbps: Int?
    }
}

public struct SiloProfile: Decodable, Sendable, Equatable {
    public var id: String
    public var name: String?
    public var is_primary: Bool?
    public var is_child: Bool?
    /// Highest age rating the profile may watch, 1 to 21; nil means no limit.
    public var max_advisory_age: Int?
}

public struct SiloInviteCode: Decodable, Sendable, Equatable {
    public var id: String
    public var code: String?
    public var label: String?
    public var enabled: Bool?
    public var max_uses: Int?
    public var use_count: Int?
    public var created_at: String?
}

/// Changes to an account. Nil leaves a setting as it is; `libraryIDs` of nil means all libraries.
public struct SiloUserChanges: Sendable, Equatable {
    public var enabled: Bool?
    public var libraryIDs: [String]?
    public var setLibraries: Bool
    public var downloadAllowed: Bool??
    public var transcodeAllowed: Bool??
    public var maxStreams: Int??
    public var maxTranscodes: Int??
    public var maxPlaybackQuality: String??
    public var maxRemoteBitrateKbps: Int??

    public init(
        enabled: Bool? = nil, libraryIDs: [String]? = nil, setLibraries: Bool = false, downloadAllowed: Bool?? = .none,
        transcodeAllowed: Bool?? = .none, maxStreams: Int?? = .none, maxTranscodes: Int?? = .none, maxPlaybackQuality: String?? = .none,
        maxRemoteBitrateKbps: Int?? = .none
    ) {
        self.enabled = enabled
        self.libraryIDs = libraryIDs
        self.setLibraries = setLibraries
        self.downloadAllowed = downloadAllowed
        self.transcodeAllowed = transcodeAllowed
        self.maxStreams = maxStreams
        self.maxTranscodes = maxTranscodes
        self.maxPlaybackQuality = maxPlaybackQuality
        self.maxRemoteBitrateKbps = maxRemoteBitrateKbps
    }
}

/// The members `PUT /admin/users/{id}` takes, which Stark copies from the account before changing it.
let siloUserWritableKeys: Set<String> = [
    "access_group_id", "audio_transcode_allowed", "break_glass", "download_allowed", "download_transcode_allowed", "email", "enabled",
    "library_ids", "max_local_stream_bitrate_kbps", "max_playback_quality", "max_profiles", "max_remote_stream_bitrate_kbps", "max_streams",
    "max_transcodes", "permissions", "requests_allowed", "require_password_change", "role", "transcode_allowed", "username",
]

extension SiloClient {
    private struct Page<Item: Decodable>: Decodable {
        var items: [Item]
        var page: SiloHistoryPage.Page?
    }

    func adminRequest(_ method: String, _ path: String, query: [URLQueryItem] = [], json: Any? = nil, headers extra: [(name: String, value: String)] = []) async throws -> HTTPResponseData {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var headers = authHeaders() + extra
        var body: Data?
        if let json {
            headers.append(("Content-Type", "application/json"))
            body = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        }
        let response = try await transport.send(HTTPRequestData(method: method, url: components.url!, headers: headers, body: body, timeout: .seconds(15)))
        try Self.checkAdmin(response)
        return response
    }

    /// Silo explains a refused change in `{"error": {"message": ...}}`; pass that on.
    static func checkAdmin(_ response: HTTPResponseData) throws {
        guard !response.isSuccess else { return }
        if [400, 409, 412, 422, 428].contains(response.status),
           let json = try? JSONSerialization.jsonObject(with: response.body) as? [String: Any] {
            let error = json["error"] as? [String: Any]
            if let message = (error?["message"] as? String) ?? (json["message"] as? String) ?? (json["error"] as? String), !message.isEmpty {
                throw ServerClientError.invalidResponse(String(message.prefix(300)))
            }
        }
        try ServerClientError.check(response)
    }

    func all<Item: Decodable>(_ path: String, as: Item.Type) async throws -> [Item] {
        var items: [Item] = []
        var cursor: String?
        repeat {
            let response = try await adminRequest("GET", path, query: [URLQueryItem(name: "limit", value: "200")] + (cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? []))
            let page = try JSONDecoder().decodeBody(Page<Item>.self, from: response)
            items += page.items
            cursor = page.page?.has_more == true ? page.page?.next_cursor : nil
        } while cursor != nil && items.count < 10_000
        return items
    }

    public func managedUsers() async throws -> [SiloManagedUser] {
        try await all("api/v2/admin/users", as: SiloManagedUser.self)
    }

    public func managedUser(id: String) async throws -> SiloManagedUser {
        try JSONDecoder().decodeBody(SiloManagedUser.self, from: try await adminRequest("GET", "api/v2/admin/users/\(Self.pathPart(id))"))
    }

    public func profiles(userID: String) async throws -> [SiloProfile] {
        let response = try await adminRequest("GET", "api/v2/admin/users/\(Self.pathPart(userID))/profiles")
        if let list = try? JSONDecoder().decode([SiloProfile].self, from: response.body) { return list }
        return try JSONDecoder().decodeBody(Page<SiloProfile>.self, from: response).items
    }

    /// Changes an account. Silo replaces the whole account and checks it hasn't changed since Stark
    /// read it, so Stark reads it, changes only what was asked, and sends it back with its ETag.
    public func updateUser(id: String, changes: SiloUserChanges) async throws {
        let path = "api/v2/admin/users/\(Self.pathPart(id))"
        let current = try await adminRequest("GET", path)
        guard var body = try JSONSerialization.jsonObject(with: current.body) as? [String: Any] else {
            throw ServerClientError.invalidResponse("Account isn't an object")
        }
        body = body.filter { siloUserWritableKeys.contains($0.key) }
        if let enabled = changes.enabled { body["enabled"] = enabled }
        if changes.setLibraries { body["library_ids"] = changes.libraryIDs.map { $0 as Any } ?? NSNull() }
        func set<T>(_ key: String, _ value: T??) {
            switch value {
            case .none: break
            case .some(.none): body[key] = NSNull()
            case .some(.some(let value)): body[key] = value
            }
        }
        set("download_allowed", changes.downloadAllowed)
        set("transcode_allowed", changes.transcodeAllowed)
        set("max_streams", changes.maxStreams)
        set("max_transcodes", changes.maxTranscodes)
        set("max_playback_quality", changes.maxPlaybackQuality)
        set("max_remote_stream_bitrate_kbps", changes.maxRemoteBitrateKbps)
        let etag = current.headers.first { $0.name.lowercased() == "etag" }?.value ?? "*"
        _ = try await adminRequest("PUT", path, json: body, headers: [("If-Match", etag)])
    }

    /// Sets the highest age rating a profile may watch; nil removes the limit.
    public func setProfileMaxAge(userID: String, profileID: String, maxAge: Int?) async throws {
        _ = try await adminRequest(
            "PATCH", "api/v2/admin/users/\(Self.pathPart(userID))/profiles/\(Self.pathPart(profileID))",
            json: ["max_advisory_age": maxAge.map { $0 as Any } ?? NSNull()]
        )
    }

    public func deleteUser(id: String) async throws {
        _ = try await adminRequest("DELETE", "api/v2/admin/users/\(Self.pathPart(id))", headers: [("If-Match", "*")])
    }

    /// Creates an account with a default profile. The person changes the password when they first sign in.
    public func createUser(username: String, password: String, email: String?, libraryIDs: [String]?) async throws -> SiloManagedUser {
        var body: [String: Any] = [
            "username": username, "password": password, "role": "user", "create_default_profile": true, "require_password_change": true,
        ]
        if let email, !email.isEmpty { body["email"] = email }
        if let libraryIDs { body["library_ids"] = libraryIDs }
        return try JSONDecoder().decodeBody(SiloManagedUser.self, from: try await adminRequest("POST", "api/v2/admin/users", json: body))
    }

    public func inviteCodes() async throws -> [SiloInviteCode] {
        try await all("api/v2/admin/invite-codes", as: SiloInviteCode.self)
    }

    /// Whether this Silo lets people sign up with an invite code.
    public func inviteSignupEnabled() async throws -> Bool {
        struct Signup: Decodable { var enabled: Bool? }
        let response = try await transport.send(HTTPRequestData(url: baseURL.appending(path: "api/v2/auth/signup"), headers: [("Accept", "application/json")]))
        try ServerClientError.check(response)
        return try JSONDecoder().decodeBody(Signup.self, from: response).enabled ?? false
    }

    public func createInviteCode(label: String, maxUses: Int) async throws -> SiloInviteCode {
        try JSONDecoder().decodeBody(
            SiloInviteCode.self, from: try await adminRequest("POST", "api/v2/admin/invite-codes", json: ["label": label, "max_uses": maxUses])
        )
    }

    public func deleteInviteCode(id: String) async throws {
        _ = try await adminRequest("DELETE", "api/v2/admin/invite-codes/\(Self.pathPart(id))")
    }

    /// One path segment for `URL.appending(path:)`, which percent-encodes it itself. Encoding here
    /// too sent ids such as `movie:heat-1995` as `movie%253Aheat-1995`, which Silo doesn't know.
    /// A value that would leave its segment ("/", "." or "..") becomes one that matches nothing.
    static func pathPart(_ value: String) -> String {
        guard !value.isEmpty, !value.contains("/"), !value.contains("\\"), value != ".", value != ".." else { return "invalid" }
        return value
    }
}

/// A library as account access lists it: every enabled library, of any type.
public struct SiloAccessLibrary: Sendable, Equatable {
    public var id: String
    public var name: String
    public var type: String?
}

extension SiloClient {
    public func accessLibraries() async throws -> [SiloAccessLibrary] {
        let response = try await transport.send(HTTPRequestData(url: baseURL.appending(path: "api/v2/libraries"), headers: authHeaders(), timeout: .seconds(15)))
        try ServerClientError.check(response)
        return try JSONDecoder().decodeBody(SiloLibraryList.self, from: response).items
            .filter { $0.enabled != false }
            .sorted { ($0.sort_order ?? .max) < ($1.sort_order ?? .max) }
            .map { SiloAccessLibrary(id: $0.id, name: $0.name ?? "Library", type: $0.type) }
    }
}
