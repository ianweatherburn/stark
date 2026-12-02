import Foundation
import Hummingbird
import HTTPTypes
import Logging
import NIOCore
import Observation
import PlexKit
import StarkCore

/// Everything the routes need, created once at startup.
struct StarkServices: Sendable {
    let configuration: StarkConfiguration
    let buildInfo: BuildInfo
    let changelog: Changelog
    let database: Database
    let owners: OwnerStore
    let sessions: SessionStore
    let audit: AuditLog
    let setupGate: SetupGate
    let loginLimiter: AttemptLimiter
    let setupLimiter: AttemptLimiter
    let secrets: SecretBox
    let transport: any HTTPTransport
    let plexIdentity: PlexClientIdentity
    let plexSignIns: PlexSignIns
    let servers: ServerManager
    let board: StatusBoard
    let notifier: Notifier
    let plexWebhooks: PlexWebhookService
    let alerts: AlertCenter
    let eventFeed: EventFeed
    let activity: ActivityMonitor
    let activityBoard: ActivityBoard
    let healthAlerts: HealthAlerts
    let resources: ResourceMonitor
    let logs: LogCenter
    let realtime: RealtimeHub
    let watchHistory: WatchHistory
    let watchStats: WatchStats
    let updates: UpdateChecker
    let features: FeatureService
    let maintenance: MaintenanceCenter
    let ratings: RatingsCenter
    let lists: ListsCenter
    let avatars: AvatarStore
    /// Wrong webhook secrets per address, so the secret can't be guessed by brute force.
    let webhookLimiter: AttemptLimiter
    let logger: Logger
}

/// Turns errors a person can act on into readable 4xx responses.
struct ErrorMappingMiddleware<Context: RequestContext>: RouterMiddleware {
    func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        do {
            return try await next(request, context)
        } catch let error as UserFacingError {
            throw HTTPError(HTTPResponse.Status(code: error.status), message: error.message)
        } catch let error as ServerClientError {
            throw HTTPError(.badGateway, message: error.description)
        } catch let error as DecodingError {
            context.logger.debug("Bad request body: \(error)")
            throw HTTPError(.badRequest, message: "The request body is missing a field or has the wrong format.")
        }
    }
}

func buildRouter(_ services: StarkServices) -> Router<StarkRequestContext> {
    let router = Router(context: StarkRequestContext.self)
    router.add(middleware: SecurityHeadersMiddleware(secure: services.configuration.secureCookies))
    router.add(middleware: ErrorMappingMiddleware())
    router.add(middleware: OriginCheckMiddleware(publicOrigin: services.configuration.publicOrigin))
    router.add(middleware: FileMiddleware(
        services.configuration.webDirectory,
        searchForIndexHtml: true,
        logger: services.logger
    ))
    router.add(middleware: SessionMiddleware(
        sessions: services.sessions,
        owners: services.owners,
        localAccess: LocalNetworkAccess(networks: services.configuration.localNetworks)
    ))

    let api = router.group("api")
    addPublicRoutes(api, services)
    addProviderSignInRoutes(api, services)
    addWebhookReceiver(api, services)

    let protected = api.group().add(middleware: RequireSessionMiddleware())
    addAccountRoutes(protected, services)
    addServerRoutes(protected, services)
    addPlexRoutes(protected, services)
    addSiloRoutes(protected, services)
    addEventRoutes(protected, services)
    addWebhookSettingsRoutes(protected, services)
    addMonitoringRoutes(protected, services)
    addStatsRoutes(protected, services)
    addHistoryRoutes(protected, services)
    addManageUserRoutes(protected, services)
    addUpdateRoutes(protected, services)
    addFeatureRoutes(protected, services)
    addServerManagementRoutes(protected, services)
    addItemActionRoutes(protected, services)
    addRatingRoutes(protected, services)
    addListRoutes(protected, services)
    addAvatarRoutes(protected, services)
    addLinkSettingsRoutes(protected, services)
    addSearchRoutes(protected, services)

    // Unknown /api paths are 404; any other GET serves the web app so client-side routes work.
    api.get("**") { _, _ -> Response in throw HTTPError(.notFound) }
    let indexPath = (services.configuration.webDirectory as NSString).appendingPathComponent("index.html")
    // FileMiddleware serves a file only after the route answers 404, so a path that names a file
    // (has an extension) must fall through to it instead of getting index.html.
    @Sendable func serveIndex(_ request: Request, _: StarkRequestContext) throws -> Response {
        if let last = request.uri.path.split(separator: "/").last, last.contains(".") {
            throw HTTPError(.notFound)
        }
        guard let html = FileManager.default.contents(atPath: indexPath) else {
            return Response(
                status: .ok,
                headers: [.contentType: "text/plain; charset=utf-8"],
                body: .init(byteBuffer: ByteBuffer(string: "Stark is running. The web app is not built into this image."))
            )
        }
        return Response(
            status: .ok,
            headers: [.contentType: "text/html; charset=utf-8", .cacheControl: "no-cache"],
            body: .init(byteBuffer: ByteBuffer(bytes: html))
        )
    }
    // `**` does not match the root path, so register it on its own.
    router.get("/", use: serveIndex)
    router.get("**", use: serveIndex)
    return router
}

// MARK: - Session cookie

func sessionCookie(_ token: String, secure: Bool) -> Cookie {
    Cookie(
        name: SessionStore.cookieName, value: token,
        maxAge: Int(SessionStore.absoluteLifetime), path: "/",
        secure: secure, httpOnly: true, sameSite: .strict
    )
}

func clearedSessionCookie(secure: Bool) -> Cookie {
    Cookie(name: SessionStore.cookieName, value: "", maxAge: 0, path: "/", secure: secure, httpOnly: true, sameSite: .strict)
}

// MARK: - Public

private func addPublicRoutes(_ api: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    api.get("health") { _, _ in HealthResponse(status: "ok") }

    api.get("system/version") { _, _ in services.buildInfo }

    api.get("setup/status") { _, _ in
        SetupStatusResponse(needsSetup: try await !services.owners.hasOwner(), version: services.buildInfo.version)
    }

    api.post("setup") { request, context -> Response in
        let ip = context.clientIP
        if let wait = await services.setupLimiter.retryAfter(ip) {
            throw HTTPError(.tooManyRequests, headers: [.retryAfter: "\(wait)"], message: "Too many attempts. Try again in \(wait) seconds.")
        }
        guard try await !services.owners.hasOwner() else {
            throw HTTPError(.conflict, message: "Stark is already set up. Sign in instead.")
        }
        let body = try await request.decode(as: SetupRequest.self, context: context)
        guard await services.setupGate.matches(body.setupCode) else {
            await services.setupLimiter.recordFailure(ip)
            await services.audit.record("setup.code_rejected", ip: ip)
            throw HTTPError(.forbidden, message: "The setup code is wrong. Find it in the Stark container log.")
        }
        let username = body.username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (3...64).contains(username.count) else {
            throw HTTPError(.badRequest, message: "Use a username of 3 to 64 characters.")
        }
        if let problem = PasswordPolicy.problem(with: body.password, username: username) {
            throw HTTPError(.badRequest, message: problem)
        }
        guard try await services.owners.create(username: username, password: body.password) else {
            throw HTTPError(.conflict, message: "Stark is already set up. Sign in instead.")
        }
        await services.setupGate.consume()
        await services.setupLimiter.recordSuccess(ip)
        await services.audit.record("owner.created", detail: username, ip: ip)
        services.logger.notice("Owner account created. The setup code is no longer valid.")
        let (token, _) = try await services.sessions.create(userAgent: request.headers[.userAgent], ip: ip)
        var response = try MeResponse(signedIn: true, username: username).response(from: request, context: context)
        response.status = .created
        response.setCookie(sessionCookie(token, secure: services.configuration.secureCookies))
        return response
    }

    api.post("auth/login") { request, context -> Response in
        let ip = context.clientIP
        if let wait = await services.loginLimiter.retryAfter(ip) {
            throw HTTPError(.tooManyRequests, headers: [.retryAfter: "\(wait)"], message: "Too many failed sign-ins. Try again in \(wait) seconds.")
        }
        let body = try await request.decode(as: LoginRequest.self, context: context)
        let owner = try await services.owners.owner()
        let usernameMatches = owner.map { $0.account.username.lowercased() == body.username.trimmingCharacters(in: .whitespaces).lowercased() } ?? false
        let passwordMatches = try await PasswordHasher.verify(
            body.password,
            hash: usernameMatches ? owner!.passwordHash : PasswordHasher.decoyHash
        )
        guard usernameMatches, passwordMatches, let owner else {
            await services.loginLimiter.recordFailure(ip)
            await services.audit.record("login.failed", detail: String(body.username.prefix(64)), ip: ip)
            throw HTTPError(.unauthorized, message: "Wrong username or password.")
        }
        await services.loginLimiter.recordSuccess(ip)
        await services.audit.record("login.succeeded", detail: owner.account.username, ip: ip)
        let (token, _) = try await services.sessions.create(userAgent: request.headers[.userAgent], ip: ip)
        var response = try MeResponse(signedIn: true, username: owner.account.username).response(from: request, context: context)
        response.setCookie(sessionCookie(token, secure: services.configuration.secureCookies))
        return response
    }

    api.post("auth/logout") { request, context -> Response in
        if let session = context.session {
            try await services.sessions.revoke(idHash: session.idHash)
            await services.audit.record("logout", ip: context.clientIP)
        }
        var response = Response(status: .noContent)
        response.setCookie(clearedSessionCookie(secure: services.configuration.secureCookies))
        return response
    }

    api.get("auth/me") { _, context in
        guard context.session != nil, let owner = try await services.owners.owner() else {
            return MeResponse(signedIn: false, username: nil)
        }
        return MeResponse(signedIn: true, username: owner.account.username, localNetwork: context.localNetwork, address: context.clientIP)
    }
}

// MARK: - Account

private func addAccountRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    group.get("system/changelog") { _, _ in services.changelog }

    group.post("auth/password") { request, context -> Response in
        let body = try await request.decode(as: ChangePasswordRequest.self, context: context)
        guard let owner = try await services.owners.owner(),
              try await PasswordHasher.verify(body.currentPassword, hash: owner.passwordHash)
        else {
            await services.audit.record("password.change_rejected", ip: context.clientIP)
            throw HTTPError(.forbidden, message: "The current password is wrong.")
        }
        if let problem = PasswordPolicy.problem(with: body.newPassword, username: owner.account.username) {
            throw HTTPError(.badRequest, message: problem)
        }
        try await services.owners.updatePassword(body.newPassword)
        try await services.sessions.revokeAll(except: context.session?.idHash)
        await services.audit.record("password.changed", ip: context.clientIP)
        return Response(status: .noContent)
    }
}

// MARK: - Servers

private func addServerRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    group.get("servers") { _, _ in
        ServersResponse(servers: await services.board.snapshot)
    }

    group.post("servers/{id}/refresh") { _, context in
        let id = try context.parameters.require("id")
        guard let status = try await services.servers.refresh(id: id) else { throw HTTPError(.notFound) }
        return ServerResponse(server: status)
    }

    group.put("servers/{id}/address") { request, context in
        let id = try context.parameters.require("id")
        let body = try await request.decode(as: SetServerAddressRequest.self, context: context)
        guard let status = try await services.servers.setPlexAddress(id: id, address: body.address) else { throw HTTPError(.notFound) }
        await services.audit.record("server.address_changed", detail: id, ip: context.clientIP)
        return ServerResponse(server: status)
    }

    group.put("servers/{id}/name") { request, context in
        let id = try context.parameters.require("id")
        let body = try await request.decode(as: SetServerNameRequest.self, context: context)
        guard let status = try await services.servers.setFriendlyName(id: id, name: body.name) else { throw HTTPError(.notFound) }
        await services.audit.record("server.renamed", detail: id, ip: context.clientIP)
        return ServerResponse(server: status)
    }

    group.delete("servers/{id}") { _, context -> Response in
        let id = try context.parameters.require("id")
        guard try await services.servers.remove(id: id) else { throw HTTPError(.notFound) }
        await services.resources.forget(id)
        await services.logs.forget(id)
        await services.watchHistory.forget(id)
        await services.lists.forget(id)
        await services.audit.record("server.removed", detail: id, ip: context.clientIP)
        return Response(status: .noContent)
    }
}

// MARK: - Plex

private func addPlexRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    let plexTV = PlexTVClient(transport: services.transport, identity: services.plexIdentity)

    group.post("plex/pins") { request, context in
        let body = try await request.decode(as: StartPlexPinRequest.self, context: context)
        let strong = body.mode != "link"
        let pin = try await plexTV.createPin(strong: strong)
        await services.plexSignIns.addPending(pin)
        var forward: URL?
        if let raw = body.forwardUrl, let url = URL(string: raw),
           OriginCheckMiddleware<StarkRequestContext>(publicOrigin: services.configuration.publicOrigin)
            .isAllowed(origin: "\(url.scheme ?? "http")://\(url.host() ?? "")\(url.port.map { ":\($0)" } ?? "")", host: request.head.authority) {
            forward = url
        }
        return StartPlexPinResponse(
            pinId: pin.id,
            code: pin.code,
            authUrl: strong ? plexTV.authURL(for: pin, forwardURL: forward).absoluteString : nil,
            linkUrl: strong ? nil : "https://plex.tv/link",
            expiresInSeconds: Int(PlexSignIns.lifetime)
        )
    }

    group.get("plex/pins/{id}") { _, context in
        guard let id = context.parameters.get("id", as: Int.self) else { throw HTTPError(.badRequest) }
        guard await services.plexSignIns.isPending(id) else {
            return PlexPinStatusResponse(status: "expired", signInId: nil)
        }
        let pin = try await plexTV.checkPin(id: id)
        guard let token = pin.authToken, !token.isEmpty else {
            return PlexPinStatusResponse(status: "pending", signInId: nil)
        }
        await services.plexSignIns.finishPending(id)
        let account = try await plexTV.account(token: token)
        let signInID = await services.plexSignIns.complete(sealedToken: try services.secrets.seal(Data(token.utf8)), account: account)
        await services.audit.record("plex.signed_in", detail: account.displayName, ip: context.clientIP)
        return PlexPinStatusResponse(status: "approved", signInId: signInID)
    }

    group.post("plex/signin") { request, context in
        let body = try await request.decode(as: PlexPasswordSignInRequest.self, context: context)
        let token: String
        do {
            token = try await plexTV.signIn(login: body.login, password: body.password, verificationCode: body.verificationCode)
        } catch ServerClientError.unauthorized {
            throw HTTPError(.unauthorized, message: "Plex rejected the sign-in. Check the username, password and, if you use two-factor authentication, the 6-digit code.")
        }
        let account = try await plexTV.account(token: token)
        let signInID = await services.plexSignIns.complete(sealedToken: try services.secrets.seal(Data(token.utf8)), account: account)
        await services.audit.record("plex.signed_in", detail: account.displayName, ip: context.clientIP)
        return PlexSignInResponse(signInId: signInID)
    }

    group.get("plex/signins/{signInId}/servers") { _, context in
        let signInID = try context.parameters.require("signInId")
        guard let signIn = await services.plexSignIns.completed(signInID) else {
            throw HTTPError(.gone, message: "This Plex sign-in has expired. Sign in again.")
        }
        let token = String(decoding: try services.secrets.open(signIn.sealedToken), as: UTF8.self)
        let resources = try await plexTV.servers(token: token)
        let existing = Set(try await services.servers.all().filter { $0.kind == .plex }.compactMap(\.remoteID))
        return PlexServerChoicesResponse(
            account: PlexAccountSummary(name: signIn.account.displayName, hasPlexPass: signIn.account.hasPlexPass),
            servers: resources.map { resource in
                PlexServerChoice(
                    clientIdentifier: resource.clientIdentifier,
                    name: resource.name,
                    version: resource.productVersion,
                    owned: resource.owned ?? false,
                    alreadyAdded: existing.contains(resource.clientIdentifier),
                    connections: PlexConnectionPlanner.candidates(for: resource).map {
                        .init(url: $0.url.absoluteString, scope: $0.scope)
                    }
                )
            }
        )
    }

    group.post("plex/signins/{signInId}/servers") { request, context -> Response in
        let signInID = try context.parameters.require("signInId")
        let body = try await request.decode(as: AddPlexServerRequest.self, context: context)
        guard let signIn = await services.plexSignIns.completed(signInID) else {
            throw HTTPError(.gone, message: "This Plex sign-in has expired. Sign in again.")
        }
        let token = String(decoding: try services.secrets.open(signIn.sealedToken), as: UTF8.self)
        guard let resource = try await plexTV.servers(token: token).first(where: { $0.clientIdentifier == body.clientIdentifier }) else {
            throw HTTPError(.notFound, message: "That server is no longer on this Plex account.")
        }
        let status = try await services.servers.addPlex(resource: resource, accountToken: token, account: signIn.account, manualAddress: body.address, friendlyName: body.friendlyName)
        await services.audit.record("server.added", detail: "plex \(resource.name)", ip: context.clientIP)
        var response = try ServerResponse(server: status).response(from: request, context: context)
        response.status = .created
        return response
    }
}

// MARK: - Silo

private func addSiloRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    group.post("silo/servers") { request, context -> Response in
        let body = try await request.decode(as: AddSiloServerRequest.self, context: context)
        var raw = body.url.trimmingCharacters(in: .whitespacesAndNewlines)
        while raw.hasSuffix("/") { raw.removeLast() }
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host() != nil else {
            throw HTTPError(.badRequest, message: "Enter Silo's address, for example http://192.168.1.20:8090.")
        }
        let key = body.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw HTTPError(.badRequest, message: "Paste the Silo API key.") }
        let status = try await services.servers.addSilo(url: url, apiKey: key, friendlyName: body.name)
        await services.audit.record("server.added", detail: "silo \(status.name)", ip: context.clientIP)
        var response = try ServerResponse(server: status).response(from: request, context: context)
        response.status = .created
        return response
    }
}

// MARK: - Live events

private func addEventRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    /// Server-Sent Events: a `servers` event with every status snapshot, driven by Observation,
    /// and a comment every 25 seconds to keep proxies from closing the stream. The stream ends
    /// when the session is revoked or expires.
    group.get("events") { request, context -> Response in
        // A local-network viewer has no cookie; its stream lasts until the page closes it.
        let token = context.localNetwork ? nil : request.cookies[SessionStore.cookieName]?.value
        guard token != nil || context.localNetwork else { throw HTTPError(.unauthorized) }
        let board = services.board
        let sessions = services.sessions
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let body = ResponseBody { writer in
            let (stream, continuation) = AsyncStream<String>.makeStream(bufferingPolicy: .bufferingNewest(8))
            let updates = await board.updates()
            let producer = Task {
                for await snapshot in updates {
                    guard let data = try? encoder.encode(ServersResponse(servers: snapshot)) else { continue }
                    continuation.yield("event: servers\ndata: \(String(decoding: data, as: UTF8.self))\n\n")
                }
            }
            /// Sends each change after the first value, which the page already loads itself.
            func forward<Value: Sendable>(_ updates: Observations<Value, Never>, event: String, wrap: @escaping @Sendable (Value) -> any Encodable) -> Task<Void, Never> {
                Task {
                    var first = true
                    for await value in updates {
                        if first { first = false; continue }
                        guard let data = try? encoder.encode(wrap(value)) else { continue }
                        continuation.yield("event: \(event)\ndata: \(String(decoding: data, as: UTF8.self))\n\n")
                    }
                }
            }
            let activityProducer = forward(await services.activityBoard.updates(), event: "activity") { ActivityResponse(servers: $0) }
            let eventsProducer = forward(await services.eventFeed.updates(), event: "alerts") { EventsResponse(events: $0) }
            let heartbeat = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(25))
                    if let token, (try? await sessions.validate(token: token)) == nil { break }
                    continuation.yield(": keep-alive\n\n")
                }
                continuation.finish()
            }
            // Someone is looking: Stark checks the servers often until the last viewer leaves.
            await services.activity.viewerJoined()
            func cleanUp() async {
                producer.cancel()
                activityProducer.cancel()
                eventsProducer.cancel()
                heartbeat.cancel()
                await services.activity.viewerLeft()
            }
            do {
                for await chunk in stream {
                    try await writer.write(ByteBuffer(string: chunk))
                }
                try await writer.finish(nil)
            } catch {
                await cleanUp()
                throw error
            }
            await cleanUp()
        }
        return Response(
            status: .ok,
            headers: [
                .contentType: "text/event-stream",
                .cacheControl: "no-store",
                HTTPField.Name("X-Accel-Buffering")!: "no",
            ],
            body: body
        )
    }
}
