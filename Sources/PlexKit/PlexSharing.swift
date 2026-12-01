import Foundation
import StarkCore

// Managing who a Plex server is shared with, through plex.tv.
//
// These are the plex.tv endpoints Plex Web and python-plexapi use. Plex doesn't document them, so
// they can change without notice. Most answer in XML only.

/// One element of a plex.tv XML answer: its name, attributes and children.
public struct PlexXMLElement: Sendable, Equatable {
    public var name: String
    public var attributes: [String: String]
    public var children: [PlexXMLElement]

    public subscript(_ key: String) -> String? { attributes[key] }

    public func all(_ name: String) -> [PlexXMLElement] { children.filter { $0.name == name } }

    /// Every element named `name` at any depth.
    public func descendants(_ name: String) -> [PlexXMLElement] {
        children.flatMap { ($0.name == name ? [$0] : []) + $0.descendants(name) }
    }
}

/// Reads the small, well-formed XML plex.tv sends. Foundation's XML parser needs libxml2, which
/// Stark's image doesn't carry, and these answers are only elements with attributes.
public enum PlexXML {
    public static func parse(_ data: Data) throws -> PlexXMLElement {
        guard let text = String(data: data, encoding: .utf8) else { throw ServerClientError.invalidResponse("Not UTF-8") }
        return try parse(text)
    }

    public static func parse(_ text: String) throws -> PlexXMLElement {
        var stack: [PlexXMLElement] = [PlexXMLElement(name: "#document", attributes: [:], children: [])]
        var index = text.startIndex
        while let open = text[index...].firstIndex(of: "<") {
            if text[open...].hasPrefix("<!--") {
                guard let end = text.range(of: "-->", range: open..<text.endIndex) else { break }
                index = end.upperBound
                continue
            }
            guard let close = text[open...].firstIndex(of: ">") else { throw ServerClientError.invalidResponse("Unclosed tag") }
            let inner = text[text.index(after: open)..<close]
            index = text.index(after: close)
            if inner.hasPrefix("?") || inner.hasPrefix("!") { continue }
            if inner.hasPrefix("/") {
                guard stack.count > 1 else { throw ServerClientError.invalidResponse("Unbalanced XML") }
                let done = stack.removeLast()
                stack[stack.count - 1].children.append(done)
                continue
            }
            let selfClosing = inner.hasSuffix("/")
            let body = selfClosing ? inner.dropLast() : inner
            let name = String(body.prefix { !$0.isWhitespace })
            guard !name.isEmpty else { throw ServerClientError.invalidResponse("Empty tag") }
            let element = PlexXMLElement(name: name, attributes: attributes(String(body.dropFirst(name.count))), children: [])
            if selfClosing {
                stack[stack.count - 1].children.append(element)
            } else {
                stack.append(element)
            }
        }
        guard stack.count == 1, let root = stack[0].children.first else { throw ServerClientError.invalidResponse("Unbalanced XML") }
        return root
    }

    static func attributes(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        var rest = Substring(text)
        while let equals = rest.firstIndex(of: "=") {
            let key = rest[..<equals].trimmingCharacters(in: .whitespacesAndNewlines)
            var after = rest[rest.index(after: equals)...].drop { $0.isWhitespace }
            guard let quote = after.first, quote == "\"" || quote == "'" else { break }
            after = after.dropFirst()
            guard let end = after.firstIndex(of: quote) else { break }
            if !key.isEmpty { result[key] = decode(String(after[..<end])) }
            rest = after[after.index(after: end)...]
        }
        return result
    }

    static func decode(_ value: String) -> String {
        guard value.contains("&") else { return value }
        var output = ""
        var rest = Substring(value)
        while let amp = rest.firstIndex(of: "&") {
            output += rest[..<amp]
            guard let semi = rest[amp...].firstIndex(of: ";"), rest.distance(from: amp, to: semi) <= 10 else {
                output += "&"
                rest = rest[rest.index(after: amp)...]
                continue
            }
            let entity = rest[rest.index(after: amp)..<semi]
            switch entity {
            case "amp": output += "&"
            case "lt": output += "<"
            case "gt": output += ">"
            case "quot": output += "\""
            case "apos": output += "'"
            default:
                let number = entity.hasPrefix("#x") ? UInt32(entity.dropFirst(2), radix: 16) : entity.hasPrefix("#") ? UInt32(entity.dropFirst()) : nil
                if let number, let scalar = Unicode.Scalar(number) { output.unicodeScalars.append(scalar) } else { output += "&\(entity);" }
            }
            rest = rest[rest.index(after: semi)...]
        }
        return output + rest
    }
}

/// A Plex movie or TV restriction: which content ratings and labels a friend may see.
public struct PlexContentFilter: Codable, Sendable, Equatable {
    /// Only titles with these ratings. Empty: any rating.
    public var ratings: [String]
    /// Only titles with these labels. Empty: any label.
    public var labels: [String]
    /// Never titles with these labels.
    public var excludedLabels: [String]
    /// Filter parts Stark doesn't edit, such as excluded ratings, kept as plex.tv sent them.
    public var other: [String]

    public init(ratings: [String] = [], labels: [String] = [], excludedLabels: [String] = [], other: [String] = []) {
        self.ratings = ratings
        self.labels = labels
        self.excludedLabels = excludedLabels
        self.other = other
    }

    /// plex.tv's form: `contentRating=G%2CPG|label!=Horror`.
    public init(plexString: String?) {
        self.init()
        for part in (plexString ?? "").split(separator: "|") where !part.isEmpty {
            guard let equals = part.firstIndex(of: "=") else { other.append(String(part)); continue }
            let key = part[..<equals]
            let values = Self.values(String(part[part.index(after: equals)...]))
            switch key {
            case "contentRating": ratings += values
            case "label": labels += values
            case "label!": excludedLabels += values
            default: other.append(String(part))
            }
        }
    }

    static func values(_ text: String) -> [String] {
        let decoded = text.replacingOccurrences(of: "%2C", with: ",").replacingOccurrences(of: "%2c", with: ",")
        return decoded.split(separator: ",").map { ($0.removingPercentEncoding ?? String($0)).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    public var plexString: String {
        func join(_ values: [String]) -> String {
            values.map { $0.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "|", with: "") }.joined(separator: "%2C")
        }
        var parts: [String] = []
        if !ratings.isEmpty { parts.append("contentRating=\(join(ratings))") }
        if !labels.isEmpty { parts.append("label=\(join(labels))") }
        if !excludedLabels.isEmpty { parts.append("label!=\(join(excludedLabels))") }
        return (parts + other).joined(separator: "|")
    }

    public var isEmpty: Bool { ratings.isEmpty && labels.isEmpty && excludedLabels.isEmpty && other.isEmpty }
}

/// Someone a server is shared with, from plex.tv's list of users.
public struct PlexSharedUser: Sendable, Equatable {
    public var id: Int
    public var title: String
    public var username: String?
    public var email: String?
    public var thumb: String?
    public var home: Bool
    public var allowSync: Bool
    public var allowCameraUpload: Bool
    public var allowChannels: Bool
    public var filterMovies: PlexContentFilter
    public var filterTelevision: PlexContentFilter
    /// The share of this server: its id on plex.tv, and whether it's still an invitation.
    public var shareID: Int
    public var allLibraries: Bool
    public var libraryCount: Int?
    public var pending: Bool
}

/// A library of the server as plex.tv numbers it for sharing. `key` is the server's own section key.
public struct PlexShareSection: Sendable, Equatable {
    public var id: Int
    public var key: String
    public var title: String
    public var type: String?
    public var shared: Bool

    public init(id: Int, key: String, title: String, type: String?, shared: Bool) {
        self.id = id
        self.key = key
        self.title = title
        self.type = type
        self.shared = shared
    }
}

/// An invitation the account sent that hasn't been accepted.
public struct PlexPendingInvite: Sendable, Equatable {
    public var id: Int
    public var title: String
    public var email: String?
    public var thumb: String?
    public var createdAt: Date?
    public var friend: Bool
    public var home: Bool
    public var server: Bool
    /// Machine identifiers of the servers the invitation shares.
    public var servers: [String]
}

/// The sharing settings Stark sends.
public struct PlexSharingSettings: Sendable, Equatable {
    public var allowSync: Bool
    public var allowCameraUpload: Bool
    public var allowChannels: Bool
    public var filterMovies: PlexContentFilter
    public var filterTelevision: PlexContentFilter

    public init(allowSync: Bool, allowCameraUpload: Bool, allowChannels: Bool, filterMovies: PlexContentFilter, filterTelevision: PlexContentFilter) {
        self.allowSync = allowSync
        self.allowCameraUpload = allowCameraUpload
        self.allowChannels = allowChannels
        self.filterMovies = filterMovies
        self.filterTelevision = filterTelevision
    }
}

extension PlexTVClient {
    private func xmlHeaders(_ token: String) -> [(name: String, value: String)] {
        identity.headers(token: token).map { $0.name == "Accept" ? ("Accept", "application/xml") : $0 }
    }

    private func xml(_ path: String, token: String) async throws -> PlexXMLElement {
        let response = try await transport.send(HTTPRequestData(url: Self.plexTV.appending(path: path), headers: xmlHeaders(token), timeout: .seconds(20)))
        try ServerClientError.check(response)
        return try PlexXML.parse(response.body)
    }

    private func send(_ method: String, _ url: URL, token: String, json: [String: Any]? = nil) async throws {
        var headers = xmlHeaders(token)
        var body: Data?
        if let json {
            headers.append(("Content-Type", "application/json"))
            body = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        }
        let response = try await transport.send(HTTPRequestData(method: method, url: url, headers: headers, body: body, timeout: .seconds(20)))
        try Self.checkSharing(response)
    }

    /// plex.tv explains a refused change in the body; pass that on.
    static func checkSharing(_ response: HTTPResponseData) throws {
        guard !response.isSuccess else { return }
        if (400..<500).contains(response.status), response.status != 401, response.status != 404,
           let text = String(data: response.body.prefix(2000), encoding: .utf8) {
            let message = (try? PlexXML.parse(text)).flatMap { root in
                root["error"] ?? root.descendants("error").first.flatMap { $0["message"] ?? $0["error"] }
            } ?? (try? JSONSerialization.jsonObject(with: response.body) as? [String: Any]).flatMap { json in
                ((json["errors"] as? [[String: Any]])?.first?["message"] as? String) ?? json["error"] as? String
            }
            if let message, !message.isEmpty { throw ServerClientError.invalidResponse(String(message.prefix(300))) }
        }
        try ServerClientError.check(response)
    }

    /// Everyone the account shares with who has a share of the server `machineIdentifier`.
    public func sharedUsers(token: String, machineIdentifier: String) async throws -> [PlexSharedUser] {
        let root = try await xml("api/users", token: token)
        return root.all("User").compactMap { user in
            guard let id = user["id"].flatMap(Int.init),
                  let share = user.all("Server").first(where: { $0["machineIdentifier"] == machineIdentifier }),
                  let shareID = share["id"].flatMap(Int.init) else { return nil }
            let title = [user["title"], user["username"], user["email"]].compactMap { $0 }.first { !$0.isEmpty } ?? "Plex user \(id)"
            return PlexSharedUser(
                id: id, title: title, username: user["username"].flatMap { $0.isEmpty ? nil : $0 },
                email: user["email"].flatMap { $0.isEmpty ? nil : $0 }, thumb: user["thumb"], home: user["home"] == "1",
                allowSync: user["allowSync"] == "1", allowCameraUpload: user["allowCameraUpload"] == "1", allowChannels: user["allowChannels"] == "1",
                filterMovies: PlexContentFilter(plexString: user["filterMovies"]), filterTelevision: PlexContentFilter(plexString: user["filterTelevision"]),
                shareID: shareID, allLibraries: share["allLibraries"] == "1", libraryCount: share["numLibraries"].flatMap(Int.init),
                pending: share["pending"] == "1"
            )
        }
    }

    /// The server's libraries as plex.tv numbers them for sharing.
    public func shareSections(token: String, machineIdentifier: String) async throws -> [PlexShareSection] {
        let root = try await xml("api/servers/\(Self.encode(machineIdentifier))", token: token)
        return Self.sections(root.descendants("Section"))
    }

    /// The libraries one share includes.
    public func sharedSections(token: String, machineIdentifier: String, shareID: Int) async throws -> [PlexShareSection] {
        let root = try await xml("api/servers/\(Self.encode(machineIdentifier))/shared_servers/\(shareID)", token: token)
        return Self.sections(root.descendants("Section"))
    }

    static func sections(_ elements: [PlexXMLElement]) -> [PlexShareSection] {
        elements.compactMap { section in
            guard let id = section["id"].flatMap(Int.init), let key = section["key"] else { return nil }
            return PlexShareSection(id: id, key: key, title: section["title"] ?? "Library", type: section["type"], shared: section["shared"] == "1")
        }
    }

    /// Invitations the account sent that are still open.
    public func pendingInvites(token: String) async throws -> [PlexPendingInvite] {
        let root = try await xml("api/invites/requested", token: token)
        return root.all("Invite").compactMap { invite in
            guard let id = invite["id"].flatMap(Int.init) else { return nil }
            let title = [invite["friendlyName"], invite["username"], invite["email"]].compactMap { $0 }.first { !$0.isEmpty } ?? "Invitation"
            return PlexPendingInvite(
                id: id, title: title, email: invite["email"].flatMap { $0.isEmpty ? nil : $0 }, thumb: invite["thumb"],
                createdAt: invite["createdAt"].flatMap(Double.init).map { Date(timeIntervalSince1970: $0) },
                friend: invite["friend"] == "1", home: invite["home"] == "1", server: invite["server"] == "1",
                servers: invite.all("Server").compactMap { $0["machineIdentifier"] }
            )
        }
    }

    /// Invites someone by Plex username or email to the libraries `sectionIDs` (plex.tv's ids).
    /// Plex emails the invitation.
    public func invite(token: String, machineIdentifier: String, user: String, sectionIDs: [Int], settings: PlexSharingSettings) async throws {
        try await send(
            "POST", Self.plexTV.appending(path: "api/servers/\(Self.encode(machineIdentifier))/shared_servers"), token: token,
            json: [
                "server_id": machineIdentifier,
                "shared_server": ["library_section_ids": sectionIDs, "invited_email": user] as [String: Any],
                "sharing_settings": Self.settingsJSON(settings),
            ]
        )
    }

    /// Sets which libraries a share includes.
    public func updateSharedSections(token: String, machineIdentifier: String, shareID: Int, sectionIDs: [Int]) async throws {
        try await send(
            "PUT", Self.plexTV.appending(path: "api/servers/\(Self.encode(machineIdentifier))/shared_servers/\(shareID)"), token: token,
            json: ["server_id": machineIdentifier, "shared_server": ["library_section_ids": sectionIDs] as [String: Any]]
        )
    }

    /// Sets a friend's restrictions. They apply to every server the account shares with them.
    public func updateSharingSettings(token: String, userID: Int, settings: PlexSharingSettings) async throws {
        var components = URLComponents(url: Self.plexTV.appending(path: "api/v2/sharings/\(userID)"), resolvingAgainstBaseURL: false)!
        let json = Self.settingsJSON(settings)
        components.percentEncodedQueryItems = json.keys.sorted().map { key in
            URLQueryItem(name: key, value: Self.encode(json[key] ?? ""))
        }
        try await send("PUT", components.url!, token: token)
    }

    /// Stops sharing this server with someone. Their other shares and the friendship stay.
    public func removeShare(token: String, machineIdentifier: String, shareID: Int) async throws {
        try await send("DELETE", Self.plexTV.appending(path: "api/servers/\(Self.encode(machineIdentifier))/shared_servers/\(shareID)"), token: token)
    }

    /// Withdraws an invitation.
    public func cancelInvite(token: String, invite: PlexPendingInvite) async throws {
        var components = URLComponents(url: Self.plexTV.appending(path: "api/invites/requested/\(invite.id)"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "friend", value: invite.friend ? "1" : "0"),
            URLQueryItem(name: "home", value: invite.home ? "1" : "0"),
            URLQueryItem(name: "server", value: invite.server ? "1" : "0"),
        ]
        try await send("DELETE", components.url!, token: token)
    }

    static func settingsJSON(_ settings: PlexSharingSettings) -> [String: String] {
        [
            "allowSync": settings.allowSync ? "1" : "0",
            "allowCameraUpload": settings.allowCameraUpload ? "1" : "0",
            "allowChannels": settings.allowChannels ? "1" : "0",
            "filterMovies": settings.filterMovies.plexString,
            "filterTelevision": settings.filterTelevision.plexString,
        ]
    }
}
