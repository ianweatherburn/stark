import AsyncHTTPClient
import Foundation

public enum HealthCheck {
    /// True when `http://127.0.0.1:<port>/api/health` answers 200.
    public static func run(port: Int) async -> Bool {
        var request = HTTPClientRequest(url: "http://127.0.0.1:\(port)/api/health")
        request.method = .GET
        do {
            let response = try await HTTPClient.shared.execute(request, timeout: .seconds(3))
            return response.status == .ok
        } catch {
            return false
        }
    }
}
