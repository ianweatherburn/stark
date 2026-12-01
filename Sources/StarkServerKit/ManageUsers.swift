import Foundation
import Hummingbird
import HTTPTypes
import PlexKit
import SiloKit
import StarkCore

// Manage Users: who each server is shared with, their libraries and restrictions, invitations,
// and removing access. Plex changes go to plex.tv with the owner's account; Silo changes go to
// Silo's admin API with Stark's key. Nothing here runs unless the Manage Users page asks.

struct ManagedLibrary: Codable, Sendable, Equatable {
    var id: String
    var name: String
    var type: String?
}

struct ManagedUserSummary: Codable, Sendable {
    var id: String
    var name: String
    /// The person's alias in Stark, shown before the server's name.
    var alias: String?
    /// Username or email, when it differs from the name.
    var detail: String?
    var thumb: String?
    /// "active", "pending" (Plex: invitation not yet accepted) or "disabled" (Silo).
    var status: String
    /// Nil when the user may open every library.
    var libraryCount: Int?
    var restricted: Bool
    var home: Bool
    var owner: Bool
    var admin: Bool
    var personID: Int?
}

struct ManagedInvite: Codable, Sendable {
    var id: String
    var name: String
    var detail: String?
    var createdAt: Double?
    /// Silo invite codes: the code and how often it was used.
    var code: String?
    var uses: Int?
    var maxUses: Int?
}

struct ManageServerResponse: ResponseCodable {
    var serverID: String
    var kind: ServerKind
    var users: [ManagedUserSummary]
    var invites: [ManagedInvite]
    var libraries: [ManagedLibrary]
    /// Silo: whether people can sign up with an invite code.
    var signupEnabled: Bool?
    /// Silo: the address people sign up at.
    var signupURL: String?
}

/// Plex friends' restrictions. Plex applies them to every server the owner shares with the friend.
struct PlexRestrictions: Codable, Sendable, Equatable {
    var allowDownloads: Bool
    var allowCameraUpload: Bool
    var allowLiveTV: Bool
    var movies: PlexContentFilter
    var television: PlexContentFilter
}

struct SiloProfileLimit: Codable, Sendable, Equatable {
    var id: String
    var name: String
    var primary: Bool
    var maxAge: Int?
}

/// Silo account restrictions. Nil follows the server's default, shown in `defaults`.
struct SiloRestrictions: Codable, Sendable, Equatable {
    var enabled: Bool
    var downloadAllowed: Bool?
    var transcodeAllowed: Bool?
    var maxStreams: Int?
    var maxTranscodes: Int?
    var maxQuality: String?
    var maxRemoteBitrateKbps: Int?
    var profiles: [SiloProfileLimit]
    var defaults: Defaults?

    struct Defaults: Codable, Sendable, Equatable {
        var downloadAllowed: Bool?
        var transcodeAllowed: Bool?
        var maxStreams: Int?
        var maxTranscodes: Int?
        var maxQuality: String?
        var maxRemoteBitrateKbps: Int?
    }
}

struct ManagedUserDetail: ResponseCodable {
    var user: ManagedUserSummary
    /// Nil: every library.
    var libraryIDs: [String]?
    var plex: PlexRestrictions?
    var silo: SiloRestrictions?
}

struct ManagedUserUpdate: Decodable {
    var allLibraries: Bool
    var libraryIDs: [String]?
    var plex: PlexRestrictions?
    var silo: SiloRestrictions?
}

struct InviteRequest: Decodable {
    /// "plex", "code" (Silo invite code) or "account" (new Silo account).
    var kind: String
    var user: String?
    var allLibraries: Bool?
    var libraryIDs: [String]?
    var allowDownloads: Bool?
    var label: String?
    var maxUses: Int?
    var username: String?
    var password: String?
    var email: String?
}

struct InviteResponse: ResponseCodable {
    var message: String
    var code: String?
    var signupURL: String?
}

struct ManageUsers: Sendable {
    let servers: ServerManager
    let board: StatusBoard
    let stats: WatchStats

    enum Target {
        case plex(PlexTVClient, token: String, machine: String, name: String)
        case silo(SiloClient, name: String, url: URL)
    }

    func target(_ serverID: String) async throws -> Target {
        guard let server = try await servers.server(id: serverID) else { throw HTTPError(.notFound) }
        switch server.kind {
        case .plex:
            guard let token = try await servers.plexAccountToken(serverID: serverID), let machine = server.remoteID else {
                throw HTTPError(.conflict, message: "Stark has no plex.tv sign-in for \(server.displayName). Remove and add the server again with your Plex account.")
            }
            return .plex(PlexTVClient(transport: servers.transport, identity: servers.plexIdentity), token: token, machine: machine, name: server.displayName)
        case .silo:
            guard let connection = await board.statuses[serverID]?.activeConnection else {
                throw HTTPError(.serviceUnavailable, message: "Stark can't reach \(server.displayName) right now.")
            }
            guard case .silo(let client) = try await servers.client(serverID: serverID, connection: connection) else { throw HTTPError(.notFound) }
            return .silo(client, name: server.displayName, url: connection.url)
        case .jellyfin:
            throw HTTPError(.notImplemented, message: "Stark can't manage Jellyfin users yet.")
        }
    }

    static func readable(_ error: any Error) -> any Error {
        if error is HTTPError { return error }
        switch error as? ServerClientError {
        case .invalidResponse(let message)?: return HTTPError(.unprocessableContent, message: message)
        case .unauthorized?, .forbidden?: return HTTPError(.badGateway, message: "The server refused Stark's credentials for this. On Silo, the API key must belong to an admin account.")
        case .notFound?: return HTTPError(.notFound, message: "That user or invitation isn't there any more.")
        case .httpStatus(let code)?: return HTTPError(.badGateway, message: "The server answered with HTTP status \(code).")
        default: return HTTPError(.badGateway, message: "The server didn't answer: \(error)")
        }
    }

    // MARK: Reading

    func overview(_ serverID: String) async throws -> ManageServerResponse {
        do {
            switch try await target(serverID) {
            case .plex(let plexTV, let token, let machine, _):
                async let usersRead = plexTV.sharedUsers(token: token, machineIdentifier: machine)
                async let invitesRead = plexTV.pendingInvites(token: token)
                async let sectionsRead = plexTV.shareSections(token: token, machineIdentifier: machine)
                let (users, invites, sections) = try await (usersRead, invitesRead, sectionsRead)
                var summaries: [ManagedUserSummary] = []
                for user in users {
                    summaries.append(await plexSummary(user, serverID: serverID, sectionCount: sections.count))
                }
                return ManageServerResponse(
                    serverID: serverID, kind: .plex, users: summaries.sorted { $0.name.lowercased() < $1.name.lowercased() },
                    invites: invites.filter { $0.servers.contains(machine) || ($0.servers.isEmpty && $0.server) }.map { invite in
                        ManagedInvite(id: String(invite.id), name: invite.title, detail: invite.email == invite.title ? nil : invite.email,
                                      createdAt: invite.createdAt.map { $0.timeIntervalSince1970 * 1000 })
                    },
                    libraries: sections.map { ManagedLibrary(id: $0.key, name: $0.title, type: $0.type) }
                )
            case .silo(let silo, _, let url):
                async let usersRead = silo.managedUsers()
                async let librariesRead = silo.accessLibraries()
                let (users, libraries) = try await (usersRead, librariesRead)
                let codes = (try? await silo.inviteCodes()) ?? []
                let signup = try? await silo.inviteSignupEnabled()
                var summaries: [ManagedUserSummary] = []
                for user in users {
                    summaries.append(await siloSummary(user, serverID: serverID))
                }
                return ManageServerResponse(
                    serverID: serverID, kind: .silo, users: summaries.sorted { $0.owner != $1.owner ? $0.owner : $0.name.lowercased() < $1.name.lowercased() },
                    invites: codes.filter { code in code.enabled != false && (code.max_uses.map { limit in (code.use_count ?? 0) < limit || limit == 0 } ?? true) }.map { code in
                        ManagedInvite(id: code.id, name: code.label?.isEmpty == false ? code.label! : "Invite code", detail: nil,
                                      createdAt: code.created_at.flatMap(Self.date).map { $0.timeIntervalSince1970 * 1000 },
                                      code: code.code, uses: code.use_count, maxUses: code.max_uses)
                    },
                    libraries: libraries.map { ManagedLibrary(id: $0.id, name: $0.name, type: $0.type) },
                    signupEnabled: signup, signupURL: url.absoluteString
                )
            }
        } catch {
            throw Self.readable(error)
        }
    }

    func plexSummary(_ user: PlexSharedUser, serverID: String, sectionCount: Int) async -> ManagedUserSummary {
        let restricted = !user.filterMovies.isEmpty || !user.filterTelevision.isEmpty
        return ManagedUserSummary(
            id: String(user.id), name: user.title, detail: [user.username, user.email].compactMap { $0 }.first { $0 != user.title },
            thumb: user.thumb, status: user.pending ? "pending" : "active",
            libraryCount: user.allLibraries ? nil : user.libraryCount, restricted: restricted, home: user.home, owner: false, admin: false,
            personID: try? await stats.personID(serverID: serverID, userID: String(user.id), name: user.username ?? user.title)
        )
    }

    func siloSummary(_ user: SiloManagedUser, serverID: String) async -> ManagedUserSummary {
        let name = user.username ?? user.email ?? "Silo user"
        let libraries = user.library_ids ?? []
        let restricted = user.download_allowed == false || user.transcode_allowed == false || user.max_streams != nil
            || user.max_transcodes != nil || (user.max_playback_quality ?? "").isEmpty == false || user.max_remote_stream_bitrate_kbps != nil
        return ManagedUserSummary(
            id: user.id, name: name, detail: user.email == name ? nil : user.email, thumb: nil,
            status: user.enabled == false ? "disabled" : "active", libraryCount: libraries.isEmpty ? nil : libraries.count,
            restricted: restricted, home: false, owner: user.is_owner == true, admin: user.role == "admin",
            personID: try? await stats.personID(serverID: serverID, userID: user.id, name: user.username)
        )
    }

    func detail(_ serverID: String, userID: String) async throws -> ManagedUserDetail {
        do {
            switch try await target(serverID) {
            case .plex(let plexTV, let token, let machine, _):
                guard let user = try await plexTV.sharedUsers(token: token, machineIdentifier: machine).first(where: { String($0.id) == userID }) else {
                    throw HTTPError(.notFound, message: "That person no longer has access to this server.")
                }
                let all = try await plexTV.shareSections(token: token, machineIdentifier: machine)
                let shared = try await plexTV.sharedSections(token: token, machineIdentifier: machine, shareID: user.shareID).filter(\.shared)
                return ManagedUserDetail(
                    user: await plexSummary(user, serverID: serverID, sectionCount: all.count),
                    libraryIDs: user.allLibraries ? nil : shared.map(\.key),
                    plex: PlexRestrictions(allowDownloads: user.allowSync, allowCameraUpload: user.allowCameraUpload, allowLiveTV: user.allowChannels,
                                           movies: user.filterMovies, television: user.filterTelevision)
                )
            case .silo(let silo, _, _):
                let user = try await silo.managedUser(id: userID)
                let profiles = (try? await silo.profiles(userID: userID)) ?? []
                let policy = user.effective_policy
                return ManagedUserDetail(
                    user: await siloSummary(user, serverID: serverID),
                    libraryIDs: (user.library_ids ?? []).isEmpty ? nil : user.library_ids,
                    silo: SiloRestrictions(
                        enabled: user.enabled ?? true, downloadAllowed: user.download_allowed, transcodeAllowed: user.transcode_allowed,
                        maxStreams: user.max_streams, maxTranscodes: user.max_transcodes,
                        maxQuality: (user.max_playback_quality ?? "").isEmpty ? nil : user.max_playback_quality,
                        maxRemoteBitrateKbps: user.max_remote_stream_bitrate_kbps,
                        profiles: profiles.map { SiloProfileLimit(id: $0.id, name: $0.name ?? "Profile", primary: $0.is_primary == true, maxAge: $0.max_advisory_age) },
                        defaults: policy.map {
                            .init(downloadAllowed: $0.download_allowed, transcodeAllowed: $0.transcode_allowed, maxStreams: $0.max_streams,
                                  maxTranscodes: $0.max_transcodes, maxQuality: $0.max_playback_quality, maxRemoteBitrateKbps: $0.max_remote_stream_bitrate_kbps)
                        }
                    )
                )
            }
        } catch {
            throw Self.readable(error)
        }
    }

    // MARK: Changing

    func update(_ serverID: String, userID: String, _ update: ManagedUserUpdate) async throws {
        let libraryIDs = update.allLibraries ? nil : Array(Set(update.libraryIDs ?? [])).sorted()
        if let libraryIDs, libraryIDs.isEmpty {
            throw HTTPError(.badRequest, message: "Choose at least one library, or remove this person's access instead.")
        }
        do {
            switch try await target(serverID) {
            case .plex(let plexTV, let token, let machine, _):
                guard let id = Int(userID),
                      let user = try await plexTV.sharedUsers(token: token, machineIdentifier: machine).first(where: { $0.id == id }) else {
                    throw HTTPError(.notFound, message: "That person no longer has access to this server.")
                }
                let sections = try await plexTV.shareSections(token: token, machineIdentifier: machine)
                let wanted = try Self.sectionIDs(libraryIDs, sections: sections)
                try await plexTV.updateSharedSections(token: token, machineIdentifier: machine, shareID: user.shareID, sectionIDs: wanted)
                if let plex = update.plex {
                    try await plexTV.updateSharingSettings(token: token, userID: id, settings: Self.settings(plex))
                }
            case .silo(let silo, _, _):
                let current = try await silo.managedUser(id: userID)
                if current.is_owner == true { throw HTTPError(.forbidden, message: "Change the server owner's own account in Silo.") }
                var changes = SiloUserChanges(libraryIDs: libraryIDs, setLibraries: true)
                if let silo = update.silo {
                    changes.enabled = silo.enabled
                    changes.downloadAllowed = .some(silo.downloadAllowed)
                    changes.transcodeAllowed = .some(silo.transcodeAllowed)
                    changes.maxStreams = .some(silo.maxStreams.flatMap { $0 > 0 ? min($0, 100) : nil })
                    changes.maxTranscodes = .some(silo.maxTranscodes.flatMap { $0 >= 0 ? min($0, 100) : nil })
                    changes.maxPlaybackQuality = .some(silo.maxQuality.flatMap { ["1080p", "2160p", "720p", "4k"].contains($0) ? $0 : nil })
                    changes.maxRemoteBitrateKbps = .some(silo.maxRemoteBitrateKbps.flatMap { $0 > 0 ? min($0, 1_000_000) : nil })
                }
                try await silo.updateUser(id: userID, changes: changes)
                if let wanted = update.silo?.profiles {
                    let existing = (try? await silo.profiles(userID: userID)) ?? []
                    for profile in wanted {
                        guard let old = existing.first(where: { $0.id == profile.id }) else { continue }
                        let age = profile.maxAge.map { max(1, min(21, $0)) }
                        if old.max_advisory_age != age { try await silo.setProfileMaxAge(userID: userID, profileID: profile.id, maxAge: age) }
                    }
                }
            }
        } catch {
            throw Self.readable(error)
        }
    }

    /// Stops sharing a Plex server with someone, or deletes a Silo account.
    func remove(_ serverID: String, userID: String) async throws {
        do {
            switch try await target(serverID) {
            case .plex(let plexTV, let token, let machine, _):
                guard let user = try await plexTV.sharedUsers(token: token, machineIdentifier: machine).first(where: { String($0.id) == userID }) else {
                    throw HTTPError(.notFound, message: "That person no longer has access to this server.")
                }
                try await plexTV.removeShare(token: token, machineIdentifier: machine, shareID: user.shareID)
            case .silo(let silo, _, _):
                let user = try await silo.managedUser(id: userID)
                if user.is_owner == true { throw HTTPError(.forbidden, message: "Stark won't delete the server owner's account.") }
                try await silo.deleteUser(id: userID)
            }
        } catch {
            throw Self.readable(error)
        }
    }

    func invite(_ serverID: String, _ request: InviteRequest) async throws -> InviteResponse {
        let libraryIDs = request.allLibraries == false ? Array(Set(request.libraryIDs ?? [])).sorted() : nil
        if let libraryIDs, libraryIDs.isEmpty { throw HTTPError(.badRequest, message: "Choose at least one library.") }
        do {
            switch (try await target(serverID), request.kind) {
            case (.plex(let plexTV, let token, let machine, let name), "plex"):
                let user = (request.user ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard (2...254).contains(user.count), !user.contains(where: { $0.isWhitespace || $0 == "/" }) else {
                    throw HTTPError(.badRequest, message: "Enter the person's Plex username or email address.")
                }
                let sections = try await plexTV.shareSections(token: token, machineIdentifier: machine)
                let ids = try Self.sectionIDs(libraryIDs, sections: sections)
                let settings = PlexSharingSettings(allowSync: request.allowDownloads ?? false, allowCameraUpload: false, allowChannels: false,
                                                   filterMovies: PlexContentFilter(), filterTelevision: PlexContentFilter())
                try await plexTV.invite(token: token, machineIdentifier: machine, user: user, sectionIDs: ids, settings: settings)
                return InviteResponse(message: "Plex emailed \(user) an invitation to \(name). It shows under Pending until they accept.")
            case (.silo(let silo, let name, let url), "code"):
                let label = (request.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let uses = max(1, min(100, request.maxUses ?? 1))
                let code = try await silo.createInviteCode(label: String((label.isEmpty ? "Invited from Stark" : label).prefix(80)), maxUses: uses)
                return InviteResponse(message: "Share this code. They sign up on \(name) with it.", code: code.code, signupURL: url.absoluteString)
            case (.silo(let silo, let name, _), "account"):
                let username = (request.username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let password = request.password ?? ""
                guard (2...64).contains(username.count), !username.contains(where: \.isWhitespace) else {
                    throw HTTPError(.badRequest, message: "Choose a username of 2 to 64 characters without spaces.")
                }
                guard (8...256).contains(password.count) else { throw HTTPError(.badRequest, message: "Choose a temporary password of at least 8 characters.") }
                let email = request.email?.trimmingCharacters(in: .whitespacesAndNewlines)
                _ = try await silo.createUser(username: username, password: password, email: email?.isEmpty == true ? nil : email, libraryIDs: libraryIDs)
                return InviteResponse(message: "Created \(username) on \(name). Silo asks them to change the password when they first sign in.")
            default:
                throw HTTPError(.badRequest, message: "That kind of invitation doesn't apply to this server.")
            }
        } catch {
            throw Self.readable(error)
        }
    }

    func cancelInvite(_ serverID: String, inviteID: String) async throws {
        do {
            switch try await target(serverID) {
            case .plex(let plexTV, let token, _, _):
                guard let invite = try await plexTV.pendingInvites(token: token).first(where: { String($0.id) == inviteID }) else {
                    throw HTTPError(.notFound, message: "That invitation isn't pending any more.")
                }
                try await plexTV.cancelInvite(token: token, invite: invite)
            case .silo(let silo, _, _):
                try await silo.deleteInviteCode(id: inviteID)
            }
        } catch {
            throw Self.readable(error)
        }
    }

    // MARK: Helpers

    /// plex.tv's section ids for the server's section keys; nil means every library.
    static func sectionIDs(_ keys: [String]?, sections: [PlexShareSection]) throws -> [Int] {
        guard let keys else { return sections.map(\.id) }
        let ids = keys.compactMap { key in sections.first { $0.key == key }?.id }
        guard ids.count == keys.count else { throw HTTPError(.badRequest, message: "A chosen library isn't on this server any more. Reload and try again.") }
        return ids
    }

    static func settings(_ plex: PlexRestrictions) -> PlexSharingSettings {
        func clean(_ filter: PlexContentFilter) -> PlexContentFilter {
            func list(_ values: [String]) -> [String] {
                Array(values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && $0.count <= 100 }.prefix(100))
            }
            return PlexContentFilter(ratings: list(filter.ratings), labels: list(filter.labels), excludedLabels: list(filter.excludedLabels),
                                     other: Array(filter.other.filter { $0.count <= 2000 }.prefix(20)))
        }
        return PlexSharingSettings(allowSync: plex.allowDownloads, allowCameraUpload: plex.allowCameraUpload, allowChannels: plex.allowLiveTV,
                                   filterMovies: clean(plex.movies), filterTelevision: clean(plex.television))
    }

    static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    static func validID(_ value: String?) throws -> String {
        guard let value, (1...100).contains(value.count), value.allSatisfy({ $0.isLetter || $0.isNumber || "-_.".contains($0) }) else {
            throw HTTPError(.badRequest)
        }
        return value
    }
}

func addManageUserRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    let manage = ManageUsers(servers: services.servers, board: services.board, stats: services.watchStats)

    group.get("manage/{server}") { _, context -> ManageServerResponse in
        let server = try ManageUsers.validID(context.parameters.get("server"))
        var overview = try await manage.overview(server)
        let aliases = await services.watchHistory.aliases(serverID: server)
        for index in overview.users.indices { overview.users[index].alias = aliases[overview.users[index].id] }
        return overview
    }

    group.get("manage/{server}/users/{user}") { _, context -> ManagedUserDetail in
        try await manage.detail(try ManageUsers.validID(context.parameters.get("server")), userID: try ManageUsers.validID(context.parameters.get("user")))
    }

    group.put("manage/{server}/users/{user}") { request, context -> Response in
        let server = try ManageUsers.validID(context.parameters.get("server"))
        let user = try ManageUsers.validID(context.parameters.get("user"))
        let body = try await request.decode(as: ManagedUserUpdate.self, context: context)
        try await manage.update(server, userID: user, body)
        await services.audit.record("users.updated", detail: "\(server) \(user)", ip: context.clientIP)
        return Response(status: .noContent)
    }

    group.delete("manage/{server}/users/{user}") { _, context -> Response in
        let server = try ManageUsers.validID(context.parameters.get("server"))
        let user = try ManageUsers.validID(context.parameters.get("user"))
        try await manage.remove(server, userID: user)
        await services.audit.record("users.removed", detail: "\(server) \(user)", ip: context.clientIP)
        return Response(status: .noContent)
    }

    group.post("manage/{server}/invites") { request, context -> InviteResponse in
        let server = try ManageUsers.validID(context.parameters.get("server"))
        let body = try await request.decode(as: InviteRequest.self, context: context)
        let result = try await manage.invite(server, body)
        // Never record the temporary password.
        await services.audit.record("users.invited", detail: "\(server) \(body.kind) \(body.user ?? body.username ?? body.label ?? "")", ip: context.clientIP)
        return result
    }

    group.delete("manage/{server}/invites/{invite}") { _, context -> Response in
        let server = try ManageUsers.validID(context.parameters.get("server"))
        let invite = try ManageUsers.validID(context.parameters.get("invite"))
        try await manage.cancelInvite(server, inviteID: invite)
        await services.audit.record("users.invite_cancelled", detail: "\(server) \(invite)", ip: context.clientIP)
        return Response(status: .noContent)
    }
}
