import Foundation

/// A platform-neutral HTTP request. The server uses AsyncHTTPClient; a future iOS app can use
/// URLSession. Server kits only ever see this protocol.
public struct HTTPRequestData: Sendable {
    public var method: String
    public var url: URL
    public var headers: [(name: String, value: String)]
    public var body: Data?
    public var timeout: Duration

    public init(
        method: String = "GET",
        url: URL,
        headers: [(name: String, value: String)] = [],
        body: Data? = nil,
        timeout: Duration = .seconds(10)
    ) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.timeout = timeout
    }
}

public struct HTTPResponseData: Sendable {
    public var status: Int
    public var headers: [(name: String, value: String)]
    public var body: Data

    public init(status: Int, headers: [(name: String, value: String)] = [], body: Data) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    public var isSuccess: Bool { (200..<300).contains(status) }
}

public protocol HTTPTransport: Sendable {
    func send(_ request: HTTPRequestData) async throws -> HTTPResponseData
}

/// Errors any server kit can raise, phrased so Stark can show them to a person.
public enum ServerClientError: Error, Sendable, Equatable, CustomStringConvertible {
    case unauthorized
    case forbidden
    case notFound
    case httpStatus(Int)
    case invalidResponse(String)
    case unreachable(String)
    /// The server turned the request down and said why (an RFC 9457 problem's detail).
    case refused(Int, String)

    public var description: String {
        switch self {
        case .unauthorized: "The server rejected the credentials."
        case .forbidden: "The credentials are valid but lack permission for this action."
        case .notFound: "The server does not offer this endpoint."
        case .httpStatus(let code): "The server answered with HTTP status \(code)."
        case .invalidResponse(let detail): "The server sent a response Stark could not read: \(detail)"
        case .unreachable(let detail): "Stark could not reach the server: \(detail)"
        case .refused(let code, let detail): "The server refused the request (HTTP \(code)): \(detail)"
        }
    }

    public static func check(_ response: HTTPResponseData) throws {
        switch response.status {
        case 200..<300: return
        case 401: throw ServerClientError.unauthorized
        case 403: throw ServerClientError.forbidden
        case 404: throw ServerClientError.notFound
        default: throw ServerClientError.httpStatus(response.status)
        }
    }

    /// Like `check`, but a 400, 409 or 422 that explains itself as a problem document
    /// (`application/problem+json`) carries its detail, so a person can see why.
    public static func checkExplained(_ response: HTTPResponseData) throws {
        if [400, 409, 422].contains(response.status),
           let problem = try? JSONDecoder().decode(Problem.self, from: response.body),
           let text = (problem.detail ?? problem.title).map({ String($0.prefix(300)) }), !text.isEmpty {
            throw ServerClientError.refused(response.status, text)
        }
        try check(response)
    }

    struct Problem: Decodable {
        var title: String?
        var detail: String?
    }
}

extension JSONDecoder {
    /// Decodes a body, turning decoding failures into a readable `ServerClientError`.
    public func decodeBody<T: Decodable>(_ type: T.Type, from response: HTTPResponseData) throws -> T {
        do {
            return try decode(type, from: response.body)
        } catch {
            throw ServerClientError.invalidResponse(String(describing: error))
        }
    }
}
