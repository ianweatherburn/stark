import Foundation
import Hummingbird
import PlexKit
import SiloKit
import StarkCore

// Acting as a Stark user rather than the owner: their ratings, their Watchlist or Favorites.
//
// Plex: the user's plex.tv token (kept from their sign-in) reaches plex.tv for the Watchlist, and
// plex.tv's resource list gives their own access token for each server shared with them. Silo:
// their Silo session from signing in, renewed with its refresh token when it runs out.
//
// Load: plex.tv's resource list is read once per user per hour while Stark runs; a Silo refresh
// happens only when the user acts after their access token ran out.

actor UserClients {
    let users: StarkUserStore
    let servers: ServerManager

    private var plexServerTokens: [Int: (tokens: [String: String], at: Date)] = [:]
    static let resourceLifetime: TimeInterval = 3600

    init(users: StarkUserStore, servers: ServerManager) {
        self.users = users
        self.servers = servers
    }

    static let noPlexToken = "Sign in to Stark with Plex once, so Stark can act as your Plex account."

    /// The user's plex.tv token: kept from their Plex sign-in, or, for a managed (Plex Home) user,
    /// fetched once through the owner's Plex Home.
    func plexTVToken(personID: Int) async throws -> String {
        if let credential = try await users.credential(UserPlexCredential.self, personID: personID, scope: "plex.tv") {
            return credential.token
        }
        return try await connectPlexHome(personID: personID, pin: nil)
    }

    /// Whether the person has a Plex account but no plex.tv token yet: a managed user whose
    /// profile needs its Plex Home PIN, or someone who hasn't signed in with Plex.
    func needsPlexToken(personID: Int) async -> Bool {
        if (try? await users.credential(UserPlexCredential.self, personID: personID, scope: "plex.tv")) != nil { return false }
        for key in await users.accounts(personID: personID) {
            if (try? await servers.server(id: key.serverID))?.kind == .plex { return true }
        }
        return false
    }

    /// The signed-in person's own token from the owner's Plex Home, as Plex's profile switcher
    /// gets it. Only for that person's own Home profile; `pin` is its Plex Home PIN if it has one.
    /// Kept (sealed) like a Plex sign-in, so plex.tv is asked once.
    @discardableResult
    func connectPlexHome(personID: Int, pin: String?) async throws -> String {
        let plexTV = PlexTVClient(transport: servers.transport, identity: servers.plexIdentity)
        for key in await users.accounts(personID: personID) {
            guard let server = try await servers.server(id: key.serverID), server.kind == .plex,
                  let accountID = Int(key.externalID),
                  let ownerToken = try await servers.plexAccountToken(serverID: key.serverID) else { continue }
            guard let member = try await plexTV.homeUsers(token: ownerToken).first(where: { $0.id == accountID && $0.admin != true }) else { continue }
            if member.protected == true, (pin ?? "").isEmpty {
                throw HTTPError(.conflict, message: "Your Plex profile has a PIN. Enter it under Settings > Account, Plex profile, so Stark can act as you.")
            }
            let token: String
            do {
                token = try await plexTV.switchHomeUser(member, pin: pin, token: ownerToken)
            } catch ServerClientError.unauthorized, ServerClientError.forbidden {
                throw HTTPError(.forbidden, message: "Plex didn't accept that PIN.")
            }
            try await users.storeCredential(UserPlexCredential(token: token, accountID: accountID), personID: personID, scope: "plex.tv")
            plexServerTokens[personID] = nil
            return token
        }
        throw HTTPError(.conflict, message: Self.noPlexToken)
    }

    /// A client acting as the user on a server.
    func client(personID: Int, status: ServerStatus) async throws -> ServerClient {
        guard let connection = status.activeConnection, status.health != .offline else {
            throw HTTPError(.serviceUnavailable, message: "Stark can't reach \(status.name) right now.")
        }
        switch status.kind {
        case .plex:
            let token = try await plexServerToken(personID: personID, serverID: status.id)
            return .plex(PlexMediaServerClient(transport: servers.transport, identity: servers.plexIdentity, baseURL: connection.url, token: token))
        case .silo:
            let token = try await siloAccessToken(personID: personID, serverID: status.id, baseURL: connection.url)
            return .silo(SiloClient(transport: servers.transport, baseURL: connection.url, apiKey: token))
        default:
            throw HTTPError(.notFound)
        }
    }

    private func plexServerToken(personID: Int, serverID: String, now: Date = Date()) async throws -> String {
        guard let machine = try await servers.server(id: serverID)?.remoteID else { throw HTTPError(.notFound) }
        if let cached = plexServerTokens[personID], now.timeIntervalSince(cached.at) < Self.resourceLifetime, let token = cached.tokens[machine] {
            return token
        }
        let plexTV = PlexTVClient(transport: servers.transport, identity: servers.plexIdentity)
        let resources = try await plexTV.servers(token: try await plexTVToken(personID: personID))
        var tokens: [String: String] = [:]
        for resource in resources {
            if let token = resource.accessToken { tokens[resource.clientIdentifier] = token }
        }
        plexServerTokens[personID] = (tokens, now)
        guard let token = tokens[machine] else {
            throw HTTPError(.forbidden, message: "Your Plex account doesn't reach this server.")
        }
        return token
    }

    private func siloAccessToken(personID: Int, serverID: String, baseURL: URL, now: Date = Date()) async throws -> String {
        guard var credential = try await users.credential(UserSiloCredential.self, personID: personID, scope: serverID) else {
            throw HTTPError(.conflict, message: "Sign in to Stark with this Silo server once, so Stark can act as your Silo account.")
        }
        if credential.expiresAt.timeIntervalSince(now) > 30 { return credential.accessToken }
        let fresh: SiloTokens
        do {
            fresh = try await SiloClient(transport: servers.transport, baseURL: baseURL, apiKey: nil).refresh(credential.refreshToken)
        } catch {
            throw HTTPError(.conflict, message: "Your Silo sign-in ran out. Sign out of Stark and sign in with Silo again.")
        }
        credential.accessToken = fresh.accessToken
        credential.refreshToken = fresh.refreshToken ?? credential.refreshToken
        credential.expiresAt = now.addingTimeInterval(TimeInterval(fresh.expiresIn ?? 600))
        try await users.storeCredential(credential, personID: personID, scope: serverID)
        return credential.accessToken
    }

    func forget(personID: Int) {
        plexServerTokens[personID] = nil
    }
}
