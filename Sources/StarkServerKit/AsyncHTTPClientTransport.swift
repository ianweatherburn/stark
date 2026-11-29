import AsyncHTTPClient
import Foundation
import NIOCore
import NIOHTTP1
import StarkCore

/// `HTTPTransport` on Linux, backed by AsyncHTTPClient.
public struct AsyncHTTPClientTransport: HTTPTransport {
    let client: HTTPClient
    let maxBodyBytes: Int

    public init(client: HTTPClient = .shared, maxBodyBytes: Int = 8 * 1024 * 1024) {
        self.client = client
        self.maxBodyBytes = maxBodyBytes
    }

    public func send(_ request: HTTPRequestData) async throws -> HTTPResponseData {
        var outgoing = HTTPClientRequest(url: request.url.absoluteString)
        outgoing.method = HTTPMethod(rawValue: request.method)
        for header in request.headers {
            outgoing.headers.add(name: header.name, value: header.value)
        }
        if let body = request.body {
            outgoing.body = .bytes(ByteBuffer(bytes: body))
        }
        let timeout = TimeAmount.milliseconds(
            request.timeout.components.seconds * 1000 + request.timeout.components.attoseconds / 1_000_000_000_000_000
        )
        do {
            let response = try await client.execute(outgoing, timeout: timeout)
            let buffer = try await response.body.collect(upTo: maxBodyBytes)
            return HTTPResponseData(
                status: Int(response.status.code),
                headers: response.headers.map { (name: $0.name, value: $0.value) },
                body: Data(buffer.readableBytesView)
            )
        } catch let error as HTTPClientError {
            throw ServerClientError.unreachable(String(describing: error))
        } catch let error as ServerClientError {
            throw error
        } catch {
            throw ServerClientError.unreachable(String(describing: error))
        }
    }
}
