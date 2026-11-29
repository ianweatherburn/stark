import Foundation
import Hummingbird
import HTTPTypes

/// Adds security headers to every response.
struct SecurityHeadersMiddleware<Context: RequestContext>: RouterMiddleware {
    let secure: Bool

    func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        var response = try await next(request, context)
        let csp = [
            "default-src 'self'",
            "script-src 'self'",
            "style-src 'self' 'unsafe-inline'",
            "img-src 'self' data:",
            "connect-src 'self'",
            "font-src 'self'",
            "object-src 'none'",
            "base-uri 'none'",
            "form-action 'self'",
            "frame-ancestors 'none'",
        ].joined(separator: "; ")
        response.headers[.contentSecurityPolicy] = csp
        response.headers[.xContentTypeOptions] = "nosniff"
        response.headers[HTTPField.Name("X-Frame-Options")!] = "DENY"
        response.headers[HTTPField.Name("Referrer-Policy")!] = "no-referrer"
        response.headers[HTTPField.Name("Permissions-Policy")!] = "camera=(), microphone=(), geolocation=()"
        response.headers[HTTPField.Name("Cross-Origin-Opener-Policy")!] = "same-origin"
        if secure {
            response.headers[.strictTransportSecurity] = "max-age=31536000"
        }
        if request.uri.path.hasPrefix("/api/"), response.headers[.cacheControl] == nil {
            response.headers[.cacheControl] = "no-store"
        }
        return response
    }
}

/// Refuses state-changing API requests from other origins and non-JSON bodies.
///
/// SameSite=Strict cookies already stop cross-site requests from carrying the session; this is a
/// second, independent check.
struct OriginCheckMiddleware<Context: RequestContext>: RouterMiddleware {
    let publicOrigin: String?
    static var webhookPrefix: String { "/api/webhooks/" }

    func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        let unsafeMethods: Set<HTTPRequest.Method> = [.post, .put, .patch, .delete]
        guard unsafeMethods.contains(request.method), request.uri.path.hasPrefix("/api/") else {
            return try await next(request, context)
        }
        // Plex posts multipart webhooks from the server, not a browser. That route takes no
        // cookie and is protected by the secret in its path instead.
        if request.method == .post, request.uri.path.hasPrefix(Self.webhookPrefix) {
            return try await next(request, context)
        }
        if let origin = request.headers[.origin] {
            guard isAllowed(origin: origin, host: request.head.authority) else {
                throw HTTPError(.forbidden, message: "Cross-origin request refused.")
            }
        } else if let site = request.headers[HTTPField.Name("Sec-Fetch-Site")!], site != "same-origin", site != "none" {
            throw HTTPError(.forbidden, message: "Cross-site request refused.")
        }
        if request.method != .delete,
           let type = request.headers[.contentType],
           !type.lowercased().hasPrefix("application/json") {
            throw HTTPError(.unsupportedMediaType, message: "Send JSON.")
        }
        return try await next(request, context)
    }

    func isAllowed(origin: String, host: String?) -> Bool {
        if let publicOrigin, origin == publicOrigin { return true }
        guard let host, let url = URL(string: origin), let originHost = url.host() else { return false }
        let originAuthority = url.port.map { "\(originHost):\($0)" } ?? originHost
        return originAuthority.lowercased() == host.lowercased()
    }
}

/// Loads the session from the cookie when present. Does not require one. Without a session, a
/// request straight from a listed local network counts as the owner, once the owner exists.
struct SessionMiddleware: RouterMiddleware {
    typealias Context = StarkRequestContext
    let sessions: SessionStore
    let owners: OwnerStore
    let localAccess: LocalNetworkAccess

    func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        var context = context
        if let token = request.cookies[SessionStore.cookieName]?.value, !token.isEmpty {
            context.session = try await sessions.validate(token: token)
        }
        // A local device counts as local even with a cookie left from an earlier sign-in, so the
        // page shows the same thing either way.
        if localAccess.allows(address: context.remoteAddress?.ipAddress, headerNames: request.headers.map { $0.name.canonicalName }),
           try await owners.hasOwner() {
            context.localNetwork = true
            if context.session == nil { context.session = SessionRecord.localNetwork }
        }
        return try await next(request, context)
    }
}

/// Requires a signed-in Owner.
struct RequireSessionMiddleware: RouterMiddleware {
    typealias Context = StarkRequestContext

    func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        guard context.session != nil else {
            throw HTTPError(.unauthorized, message: "Sign in to Stark first.")
        }
        return try await next(request, context)
    }
}
