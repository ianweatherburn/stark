import Foundation
import Hummingbird
import HTTPTypes
import StarkCore

/// One profile on a local device's picker.
struct ProfileChoice: Codable, Sendable {
    /// nil for the owner.
    var personId: Int?
    var name: String
    var admin: Bool
    /// The profile asks for its PIN. Admins always do.
    var needsPin: Bool
    var hasAvatar: Bool
    /// The picture: `/api/auth/profiles/{avatarPersonId}/avatar`.
    var avatarPersonId: Int?
}

struct ProfilesResponse: ResponseCodable {
    var profiles: [ProfileChoice]
}

struct PickProfileRequest: Decodable {
    var personId: Int?
    var pin: String?
}

extension StarkServices {
    /// What the web app needs to know about whoever is using it.
    func me(_ context: StarkRequestContext) async throws -> MeResponse {
        guard context.session != nil, let principal = context.principal else {
            let hasOwner = try await owners.hasOwner()
            let pick = context.localNetwork && hasOwner
            return MeResponse(signedIn: false, username: nil, localNetwork: context.localNetwork, pickProfile: pick)
        }
        var can: [String] = []
        for permission in Permission.allCases where await users.allows(principal, .permission(permission)) {
            can.append(permission.rawValue)
        }
        let hasPin = (try? await users.pinHash(personID: principal.personID)) != nil
        let avatar = principal.isOwner ? try? await users.ownerPersonID() : principal.personID
        var plexPending = false
        if let person = principal.personID { plexPending = await userClients.needsPlexToken(personID: person) }
        return MeResponse(
            signedIn: true, username: principal.isOwner ? principal.name : nil,
            localNetwork: context.session?.idHash == SessionRecord.localNetwork.idHash, address: context.clientIP,
            name: principal.name, admin: principal.admin, owner: principal.isOwner, personId: principal.personID, avatarPersonId: avatar ?? nil,
            can: can, hasPin: hasPin, plexPending: plexPending
        )
    }

    /// Starts a Stark session for the owner (no person) or a Stark user, and answers as `auth/me` does.
    func startSession(_ request: Request, _ context: StarkRequestContext, personID: Int?, via: String) async throws -> Response {
        await loginLimiter.recordSuccess(context.clientIP)
        let (token, record) = try await sessions.create(userAgent: request.headers[.userAgent], ip: context.clientIP, personID: personID)
        var signedIn = context
        signedIn.session = record
        if let personID {
            guard let principal = try await users.principal(personID: personID) else { throw HTTPError(.forbidden) }
            signedIn.principal = principal
        } else if let owner = try await owners.owner() {
            signedIn.principal = .owner(owner.account.username)
        }
        await audit.record("login.succeeded", detail: "\(signedIn.principal?.name ?? "?") via \(via)", ip: context.clientIP)
        var response = try await me(signedIn).response(from: request, context: context)
        response.setCookie(sessionCookie(token, secure: configuration.secureCookies))
        return response
    }
}

/// The local device's profile picker. Public, but only on a local network.
func addProfilePickerRoutes(_ api: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    api.get("auth/profiles") { _, context -> ProfilesResponse in
        guard context.localNetwork, let owner = try await services.owners.owner() else {
            throw HTTPError(.notFound)
        }
        let ownerPerson = try? await services.users.ownerPersonID()
        var profiles = [ProfileChoice(
            personId: nil, name: owner.account.username, admin: true, needsPin: true,
            hasAvatar: ownerPerson != nil, avatarPersonId: ownerPerson ?? nil
        )]
        let rows = try await services.database.query(
            """
            SELECT u.person_id, u.admin, u.pin_hash IS NOT NULL AS has_pin, COALESCE(NULLIF(p.alias, ''), p.name) AS name
            FROM stark_users u JOIN watch_people p ON p.id = u.person_id WHERE u.allowed = 1
            ORDER BY name COLLATE NOCASE
            """
        )
        for row in rows {
            guard let id = row.column("person_id")?.integer else { continue }
            let admin = row.column("admin")?.integer == 1
            profiles.append(ProfileChoice(
                personId: id, name: row.column("name")?.string ?? "Someone", admin: admin,
                needsPin: admin || row.column("has_pin")?.integer == 1, hasAvatar: true, avatarPersonId: id
            ))
        }
        return ProfilesResponse(profiles: profiles)
    }

    /// A picker profile's picture, before anyone has signed in: only for profiles the picker lists.
    api.get("auth/profiles/{id}/avatar") { _, context -> Response in
        guard context.localNetwork, try await services.owners.hasOwner(),
              let id = context.parameters.get("id").flatMap({ Int($0) }) else { throw HTTPError(.notFound) }
        let ownerPerson = try? await services.users.ownerPersonID()
        let listed: Bool
        if id == ownerPerson ?? nil {
            listed = true
        } else {
            listed = try await services.users.principal(personID: id) != nil
        }
        guard listed, let image = try await services.avatars.image(personID: id) else {
            return Response(status: .notFound, headers: [.cacheControl: "private, max-age=3600"])
        }
        return Response(
            status: .ok,
            headers: [.contentType: image.type, .cacheControl: "private, max-age=86400", .init("X-Content-Type-Options")!: "nosniff"],
            body: .init(byteBuffer: image.data)
        )
    }

    api.post("auth/profiles/pick") { request, context -> Response in
        guard context.localNetwork, try await services.owners.hasOwner() else { throw HTTPError(.notFound) }
        let ip = context.clientIP
        if let wait = await services.loginLimiter.retryAfter(ip) {
            throw HTTPError(.tooManyRequests, headers: [.retryAfter: "\(wait)"], message: "Too many wrong PINs. Try again in \(wait) seconds.")
        }
        let body = try await request.decode(as: PickProfileRequest.self, context: context)
        let admin: Bool
        if let person = body.personId {
            guard let principal = try await services.users.principal(personID: person) else {
                throw HTTPError(.forbidden, message: "That profile can't use Stark.")
            }
            admin = principal.admin
        } else {
            admin = true
        }
        let hash = try await services.users.pinHash(personID: body.personId)
        if admin || hash != nil {
            guard let hash else {
                throw HTTPError(.forbidden, message: "This admin profile has no PIN yet. Sign in with Plex, Silo or the owner password, then set a PIN in Settings.")
            }
            guard let pin = body.pin, StarkUserStore.validPIN(pin), try await PasswordHasher.verify(pin, hash: hash) else {
                await services.loginLimiter.recordFailure(ip)
                await services.audit.record("login.failed", detail: "profile PIN", ip: ip)
                throw HTTPError(.unauthorized, message: "Wrong PIN.")
            }
        }
        return try await services.startSession(request, context, personID: body.personId, via: "profile picker")
    }
}

func addStarkUserRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    @Sendable func response() async throws -> StarkUsersResponse {
        let names = Dictionary(((try? await services.servers.all()) ?? []).map { ($0.id, $0.displayName) }, uniquingKeysWith: { first, _ in first })
        let open = await services.users.openPermissions()
        return StarkUsersResponse(
            users: try await services.users.list(serverNames: names),
            permissions: Permission.allCases.map { PermissionSetting(id: $0.rawValue, label: $0.label, help: $0.help, everyone: open.contains($0), see: $0.seeOnly) },
            ownerHasPin: try await services.users.pinHash(personID: nil) != nil
        )
    }

    group.get("stark/users") { _, _ in try await response() }

    group.put("stark/users/{personId}") { request, context -> StarkUsersResponse in
        guard let person = context.parameters.get("personId", as: Int.self) else { throw HTTPError(.badRequest) }
        let body = try await request.decode(as: StarkUserAccessRequest.self, context: context)
        if context.principal?.personID == person, !body.admin || !body.allowed {
            throw HTTPError(.conflict, message: "You can't take your own access away. Ask another admin.")
        }
        try await services.users.setAccess(personID: person, allowed: body.allowed, admin: body.admin)
        await services.audit.record("stark_user.changed", detail: "\(person) allowed=\(body.allowed) admin=\(body.admin)", ip: context.clientIP)
        return try await response()
    }

    group.put("stark/permissions") { request, context -> StarkUsersResponse in
        let body = try await request.decode(as: PermissionsRequest.self, context: context)
        _ = try await services.users.setOpen(body.everyone)
        await services.audit.record("permissions.changed", ip: context.clientIP)
        return try await response()
    }

    /// Connects a managed (Plex Home) user's own Plex profile, with its Plex Home PIN if it has one,
    /// so ratings and the heart act as them.
    group.put("auth/plex-home") { request, context -> MeResponse in
        guard let person = context.principal?.personID else {
            throw HTTPError(.conflict, message: "The owner acts as the Plex account Stark was set up with.")
        }
        struct Body: Decodable { var pin: String? }
        let body = try await request.decode(as: Body.self, context: context)
        let ip = context.clientIP
        if let wait = await services.loginLimiter.retryAfter(ip) {
            throw HTTPError(.tooManyRequests, headers: [.retryAfter: "\(wait)"], message: "Too many wrong PINs. Try again in \(wait) seconds.")
        }
        do {
            try await services.userClients.connectPlexHome(personID: person, pin: body.pin?.trimmingCharacters(in: .whitespaces))
        } catch let error as HTTPError where error.status == .forbidden {
            await services.loginLimiter.recordFailure(ip)
            throw error
        }
        await services.audit.record("plex_home.connected", detail: context.principal?.name, ip: ip)
        return try await services.me(context)
    }

    /// Sets or removes your own PIN, used on a local device's profile picker.
    group.put("auth/pin") { request, context -> MeResponse in
        guard let principal = context.principal else { throw HTTPError(.unauthorized) }
        let body = try await request.decode(as: PinRequest.self, context: context)
        let pin = body.pin.trimmingCharacters(in: .whitespaces)
        if !pin.isEmpty, !StarkUserStore.validPIN(pin) { throw HTTPError(.badRequest, message: "Use 4 to 8 digits.") }
        if principal.isOwner {
            guard let owner = try await services.owners.owner(), let password = body.password,
                  try await PasswordHasher.verify(password, hash: owner.passwordHash) else {
                throw HTTPError(.forbidden, message: "The password is wrong.")
            }
        }
        try await services.users.setPIN(personID: principal.personID, pin: pin.isEmpty ? nil : pin)
        await services.audit.record(pin.isEmpty ? "pin.removed" : "pin.set", detail: principal.name, ip: context.clientIP)
        return try await services.me(context)
    }
}

// MARK: - What each user sees

extension StarkServices {
    /// The person whose things a non-admin sees; nil for admins, who see everyone's.
    func ownPerson(_ context: StarkRequestContext) -> Int? {
        guard let principal = context.principal, !principal.admin else { return nil }
        return principal.personID
    }

    /// What a non-admin may see, read once (for a live stream that lasts a page's lifetime).
    struct Visibility: Sendable {
        var person: Int
        var reach: Set<String>
        var mine: Set<StarkUserStore.AccountKey>
        /// Everyone's Now Playing is open: every stream on their servers, not only their own.
        var allStreams = false

        func servers(_ list: [ServerStatus]) -> [ServerStatus] { list.filter { reach.contains($0.id) } }

        /// Only their own streams, on their servers.
        func activity(_ list: [ServerActivity]) -> [ServerActivity] {
            list.filter { reach.contains($0.serverID) }.map { server in
                if allStreams { return server }
                var server = server
                server.sessions = server.sessions.filter { session in
                    let key = session.facts?.userID ?? session.facts?.userName ?? session.user
                    return mine.contains(.init(serverID: server.serverID, externalID: key))
                }
                return server
            }
        }

        func events(_ list: [EventRecord]) -> [EventRecord] { list.filter { $0.personID == person } }
    }

    /// The servers whose plays a non-admin may see in History when an admin opened Everyone's
    /// history; nil for admins (everything) and while it's admin-only (their own plays).
    func everyoneHistoryReach(_ context: StarkRequestContext) async -> Set<String>? {
        guard let principal = context.principal, !principal.admin, let person = principal.personID,
              await users.allows(principal, .permission(.everyoneHistory)) else { return nil }
        return await users.servers(personID: person)
    }

    /// How a non-admin's statistics are limited; nil for admins.
    struct StatsLimit: Sendable {
        var own: Int
        var reach: Set<String>
        /// Everyone's statistics is open: every person on their servers, not only them.
        var everyone: Bool

        /// Keeps a filter to what this person may see. With everyone's statistics open, Me and
        /// Others are about them, not the owner.
        func apply(_ filter: inout StatsFilter) {
            filter.reach = reach
            if everyone {
                if filter.scope == .none {
                    switch filter.who {
                    case .me: filter.scope = .person(own)
                    case .others: filter.excludePerson = own
                    case .everyone: break
                    }
                }
            } else if case .person = filter.scope {
                filter.scope = .person(own)
            } else if filter.scope == .none {
                filter.scope = .person(own)
            }
            filter.who = .everyone
        }
    }

    func statsLimit(_ context: StarkRequestContext) async -> StatsLimit? {
        guard let principal = context.principal, !principal.admin, let person = principal.personID else { return nil }
        return StatsLimit(
            own: person, reach: await users.servers(personID: person),
            everyone: await users.allows(principal, .permission(.everyoneStats))
        )
    }

    /// nil for admins, who see everything.
    func visibility(_ context: StarkRequestContext) async -> Visibility? {
        guard let person = ownPerson(context) else { return nil }
        var allStreams = false
        if let principal = context.principal { allStreams = await users.allows(principal, .permission(.everyoneStreams)) }
        return Visibility(person: person, reach: await users.servers(personID: person), mine: await users.accounts(personID: person), allStreams: allStreams)
    }

    func visible(servers list: [ServerStatus], _ context: StarkRequestContext) async -> [ServerStatus] {
        await visibility(context)?.servers(list) ?? list
    }

    func visible(activity list: [ServerActivity], _ context: StarkRequestContext) async -> [ServerActivity] {
        await visibility(context)?.activity(list) ?? list
    }
}
