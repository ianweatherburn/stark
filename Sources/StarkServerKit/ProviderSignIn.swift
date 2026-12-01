import Crypto
import Foundation
import Hummingbird
import PlexKit
import SiloKit
import StarkCore

// Signing in to Stark with the Plex or Silo account already linked to Stark.
//
// Plex: a plex.tv PIN, approved on plex.tv; the account must be one whose token Stark holds for a
// Plex server. Silo: Silo's device pairing on one Silo server; the approving account must own that
// server's API key. Either way Stark then starts its own session, the same as a password sign-in,
// and keeps none of the tokens it was handed. Devices on STARK_LOCAL_NETWORKS still skip sign-in.
//
// Load: nothing until someone signs in. Then plex.tv is asked about the PIN every 2 seconds, or the
// Silo server about the pairing every few seconds, for at most 10 minutes, and once for the
// linked accounts.

/// Sign-ins in progress. Each is kept for at most 10 minutes, and at most 20 at once.
actor ProviderSignIns {
    struct PlexPending {
        var pinID: Int
        var createdAt: Date
    }

    struct SiloPending {
        var serverID: String
        var deviceCode: String
        var bindingSecret: String
        var createdAt: Date
        var lifetime: TimeInterval
    }

    static let lifetime: TimeInterval = 10 * 60
    static let limit = 20

    /// Keyed by a random id only the browser that started it knows, not plex.tv's guessable PIN id.
    private var plex: [String: PlexPending] = [:]
    private var silo: [String: SiloPending] = [:]
    /// Linked plex.tv account ids, read once in a while instead of on every sign-in.
    private var plexAccounts: (ids: Set<Int>, at: Date)?

    func hasRoom(now: Date = Date()) -> Bool {
        purge(now: now)
        return plex.count + silo.count < Self.limit
    }

    func addPlex(pinID: Int, now: Date = Date()) -> String {
        let id = RandomToken.make(bytes: 24)
        plex[id] = PlexPending(pinID: pinID, createdAt: now)
        return id
    }

    func plexPending(_ id: String, now: Date = Date()) -> PlexPending? {
        purge(now: now)
        return plex[id]
    }

    func finishPlex(_ id: String) { plex[id] = nil }

    func addSilo(_ pending: SiloPending) -> String {
        let id = RandomToken.make(bytes: 24)
        silo[id] = pending
        return id
    }

    func siloPending(_ id: String, now: Date = Date()) -> SiloPending? {
        purge(now: now)
        return silo[id]
    }

    func finishSilo(_ id: String) { silo[id] = nil }

    func cachedPlexAccounts(now: Date = Date()) -> Set<Int>? {
        guard let cached = plexAccounts, now.timeIntervalSince(cached.at) < 10 * 60 else { return nil }
        return cached.ids
    }

    func cachePlexAccounts(_ ids: Set<Int>, now: Date = Date()) { plexAccounts = (ids, now) }

    private func purge(now: Date) {
        plex = plex.filter { now.timeIntervalSince($0.value.createdAt) < Self.lifetime }
        silo = silo.filter { now.timeIntervalSince($0.value.createdAt) < min($0.value.lifetime, Self.lifetime) }
    }
}

struct SignInProvidersResponse: ResponseCodable {
    struct Silo: Codable, Sendable {
        var id: String
        var name: String
    }
    var plex: Bool
    var silo: [Silo]
}

struct StartPlexLoginResponse: ResponseCodable {
    var id: String
    var authUrl: String
}

struct StartSiloLoginRequest: Decodable {
    var serverId: String
}

struct StartSiloLoginResponse: ResponseCodable {
    var id: String
    var userCode: String
    var verificationUrl: String
    var verificationUrlComplete: String?
    var expiresInSeconds: Int
    var intervalSeconds: Int
}

/// While a sign-in waits for approval; a finished one answers with `MeResponse` and a cookie.
struct ProviderLoginPending: ResponseCodable {
    var status: String
}

func addProviderSignInRoutes(_ api: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    let plexTV = PlexTVClient(transport: services.transport, identity: services.plexIdentity)
    let pending = ProviderSignIns()

    @Sendable func checkAllowed(_ ip: String) async throws {
        if let wait = await services.loginLimiter.retryAfter(ip) {
            throw HTTPError(.tooManyRequests, headers: [.retryAfter: "\(wait)"], message: "Too many failed sign-ins. Try again in \(wait) seconds.")
        }
        guard try await services.owners.hasOwner() else { throw HTTPError(.conflict, message: "Set up Stark first.") }
    }

    @Sendable func startRoom() async throws {
        guard await pending.hasRoom() else {
            throw HTTPError(.tooManyRequests, message: "Too many sign-ins are waiting. Try again in a few minutes.")
        }
    }

    /// Starts a Stark session for the owner, as a password sign-in does.
    @Sendable func signIn(_ request: Request, _ context: StarkRequestContext, via: String) async throws -> Response {
        guard let owner = try await services.owners.owner() else { throw HTTPError(.conflict, message: "Set up Stark first.") }
        await services.loginLimiter.recordSuccess(context.clientIP)
        await services.audit.record("login.succeeded", detail: "\(owner.account.username) via \(via)", ip: context.clientIP)
        let (token, _) = try await services.sessions.create(userAgent: request.headers[.userAgent], ip: context.clientIP)
        var response = try MeResponse(signedIn: true, username: owner.account.username).response(from: request, context: context)
        response.setCookie(sessionCookie(token, secure: services.configuration.secureCookies))
        return response
    }

    @Sendable func refused(_ context: StarkRequestContext, _ detail: String, message: String) async -> HTTPError {
        await services.loginLimiter.recordFailure(context.clientIP)
        await services.audit.record("login.failed", detail: String(detail.prefix(120)), ip: context.clientIP)
        return HTTPError(.forbidden, message: message)
    }

    /// The plex.tv accounts Stark holds a token for, one per Plex server.
    @Sendable func linkedPlexAccounts() async -> Set<Int> {
        if let cached = await pending.cachedPlexAccounts() { return cached }
        let servers = ((try? await services.servers.all()) ?? []).filter { $0.kind == .plex }
        var tokens = Set<String>()
        for server in servers {
            if let credential = try? services.secrets.open(json: PlexCredential.self, from: server.credentialSealed) { tokens.insert(credential.accountToken) }
        }
        var ids = Set<Int>()
        for token in tokens {
            if let account = try? await plexTV.account(token: token) { ids.insert(account.id) }
        }
        if !ids.isEmpty { await pending.cachePlexAccounts(ids) }
        return ids
    }

    @Sendable func siloClient(_ serverID: String, apiKey: String?) async throws -> (SiloClient, StoredServer) {
        guard let server = try await services.servers.server(id: serverID), server.kind == .silo else {
            throw HTTPError(.notFound, message: "That Silo server isn't in Stark.")
        }
        guard let connection = await services.board.statuses[serverID]?.activeConnection else {
            throw HTTPError(.serviceUnavailable, message: "Stark can't reach \(server.displayName) right now. Sign in with your password instead.")
        }
        return (SiloClient(transport: services.transport, baseURL: connection.url, apiKey: apiKey), server)
    }

    api.get("auth/providers") { _, _ -> SignInProvidersResponse in
        guard try await services.owners.hasOwner() else { return SignInProvidersResponse(plex: false, silo: []) }
        let servers = (try? await services.servers.all()) ?? []
        return SignInProvidersResponse(
            plex: servers.contains { $0.kind == .plex },
            silo: servers.filter { $0.kind == .silo }.map { .init(id: $0.id, name: $0.displayName) }
        )
    }

    // MARK: Plex

    api.post("auth/plex/start") { _, context -> StartPlexLoginResponse in
        try await checkAllowed(context.clientIP)
        try await startRoom()
        let servers = (try? await services.servers.all()) ?? []
        guard servers.contains(where: { $0.kind == .plex }) else { throw HTTPError(.notFound, message: "No Plex server is linked to Stark.") }
        let pin = try await plexTV.createPin(strong: true)
        let id = await pending.addPlex(pinID: pin.id)
        return StartPlexLoginResponse(id: id, authUrl: plexTV.authURL(for: pin, forwardURL: nil).absoluteString)
    }

    api.post("auth/plex/{signInId}") { request, context -> Response in
        guard let id = context.parameters.get("signInId") else { throw HTTPError(.badRequest) }
        try await checkAllowed(context.clientIP)
        guard let waiting = await pending.plexPending(id) else { throw HTTPError(.gone, message: "This sign-in expired. Start again.") }
        let pin = try await plexTV.checkPin(id: waiting.pinID)
        guard let token = pin.authToken, !token.isEmpty else {
            return try ProviderLoginPending(status: "pending").response(from: request, context: context)
        }
        await pending.finishPlex(id)
        let account = try await plexTV.account(token: token)
        guard await linkedPlexAccounts().contains(account.id) else {
            throw await refused(context, "Plex \(account.displayName)", message: "\(account.displayName) isn't the Plex account linked to Stark. Sign in with the account you used to add your Plex server.")
        }
        return try await signIn(request, context, via: "Plex (\(account.displayName))")
    }

    // MARK: Silo

    api.post("auth/silo/start") { request, context -> StartSiloLoginResponse in
        try await checkAllowed(context.clientIP)
        try await startRoom()
        let body = try await request.decode(as: StartSiloLoginRequest.self, context: context)
        let (client, _) = try await siloClient(body.serverId, apiKey: nil)
        let secret = RandomToken.make(bytes: 32)
        let binding = Data(SHA256.hash(data: Data(secret.utf8))).base64URL
        let login: SiloDeviceLogin
        do {
            login = try await client.startDeviceLogin(deviceName: "Stark", platform: "Stark sign-in", binding: binding)
        } catch {
            throw HTTPError(.badGateway, message: "Silo didn't start the sign-in: \(error)")
        }
        let id = await pending.addSilo(.init(
            serverID: body.serverId, deviceCode: login.deviceCode, bindingSecret: secret, createdAt: Date(), lifetime: TimeInterval(login.expiresIn)
        ))
        return StartSiloLoginResponse(
            id: id, userCode: login.userCode, verificationUrl: login.verificationURL, verificationUrlComplete: login.verificationURLComplete,
            expiresInSeconds: min(login.expiresIn, Int(ProviderSignIns.lifetime)), intervalSeconds: login.interval
        )
    }

    api.post("auth/silo/{signInId}") { request, context -> Response in
        guard let id = context.parameters.get("signInId") else { throw HTTPError(.badRequest) }
        try await checkAllowed(context.clientIP)
        guard let waiting = await pending.siloPending(id) else { throw HTTPError(.gone, message: "This sign-in expired. Start again.") }
        let (client, server) = try await siloClient(waiting.serverID, apiKey: nil)
        let state = try await client.pollDeviceLogin(deviceCode: waiting.deviceCode, bindingSecret: waiting.bindingSecret)
        switch state {
        case .pending:
            return try ProviderLoginPending(status: "pending").response(from: request, context: context)
        case .ended(let message):
            await pending.finishSilo(id)
            throw HTTPError(.gone, message: message)
        case .approved(let accountID, let username, let accessToken):
            await pending.finishSilo(id)
            // Stark only needed the session to learn who approved; sign it out again.
            await SiloClient(transport: services.transport, baseURL: client.baseURL, apiKey: accessToken).logout()
            let credential = try services.secrets.open(json: SiloCredential.self, from: server.credentialSealed)
            let (keyed, _) = try await siloClient(waiting.serverID, apiKey: credential.apiKey)
            guard let owner = try? await keyed.account(), owner.id == accountID else {
                throw await refused(context, "Silo \(username)", message: "\(username) isn't the Silo account that owns Stark's API key on \(server.displayName). Sign in with that account.")
            }
            return try await signIn(request, context, via: "Silo (\(username) on \(server.displayName))")
        }
    }

    api.post("auth/silo/{signInId}/cancel") { _, context -> Response in
        guard let id = context.parameters.get("signInId") else { throw HTTPError(.badRequest) }
        if let waiting = await pending.siloPending(id) {
            await pending.finishSilo(id)
            if let (client, _) = try? await siloClient(waiting.serverID, apiKey: nil) { await client.cancelDeviceLogin(deviceCode: waiting.deviceCode) }
        }
        return Response(status: .noContent)
    }
}

extension Data {
    /// Base64url without padding.
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
