import Foundation
import Hummingbird
import StarkCore

// Search across every server and library, from the search box in the title bar. Each search asks
// each online server once (Plex `/hubs/search`, Silo's catalog search); nothing runs until someone
// types, and the browser waits for a pause in typing before it asks.

struct SearchServerResult: Codable, Sendable {
    var serverID: String
    var hits: [SearchHit]
    /// Why this server has no results, when it couldn't be searched.
    var problem: String?
}

struct SearchResponse: ResponseCodable {
    var query: String
    var servers: [SearchServerResult]
}

extension FeatureService {
    func search(_ text: String, serverIDs: [String]) async -> [SearchServerResult] {
        await withTaskGroup(of: (Int, SearchServerResult).self) { group in
            for (index, serverID) in serverIDs.enumerated() {
                group.addTask {
                    do {
                        let (_, client) = try await self.client(serverID)
                        let poster: (String) -> String? = { ServerManager.posterPath(serverID: serverID, imagePath: $0) }
                        let hits: [SearchHit]
                        switch client {
                        case .plex(let plex): hits = try await plex.search(text, posterPath: poster)
                        case .silo(let silo): hits = try await silo.search(text, posterPath: poster)
                        }
                        return (index, SearchServerResult(serverID: serverID, hits: hits))
                    } catch let error as UserFacingError {
                        return (index, SearchServerResult(serverID: serverID, hits: [], problem: error.message))
                    } catch {
                        return (index, SearchServerResult(serverID: serverID, hits: [], problem: "The server didn't answer the search."))
                    }
                }
            }
            var results: [(Int, SearchServerResult)] = []
            for await result in group { results.append(result) }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}

func addSearchRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    group.get("search") { request, context -> SearchResponse in
        guard let text = SearchHit.cleanQuery(request.uri.queryParameters.get("q")) else {
            throw HTTPError(.badRequest, message: "Type at least 2 characters.")
        }
        let statuses = await services.visible(servers: services.board.snapshot, context).filter { $0.kind == .plex || $0.kind == .silo }
        var ids = statuses.map(\.id)
        if let only = request.uri.queryParameters.get("server"), only != "all" { ids = ids.filter { $0 == only } }
        return SearchResponse(query: text, servers: await services.features.search(text, serverIDs: ids))
    }
}
