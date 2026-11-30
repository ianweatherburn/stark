import Foundation
import Testing
@testable import PlexKit
import StarkCore

/// Answers plex.tv requests by path and records them.
final class PlexTVStub: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let routes: [String: String]
    private(set) var requests: [HTTPRequestData] = []
    init(_ routes: [String: String]) { self.routes = routes }

    func send(_ request: HTTPRequestData) async throws -> HTTPResponseData {
        lock.withLock { requests.append(request) }
        if request.method != "GET" { return HTTPResponseData(status: 200, body: Data()) }
        guard let body = routes[request.url.path()] else { return HTTPResponseData(status: 404, body: Data()) }
        return HTTPResponseData(status: 200, body: Data(body.utf8))
    }
}

@Suite struct PlexSharingTests {
    static let users = """
    <?xml version="1.0" encoding="UTF-8"?>
    <MediaContainer friendlyName="myPlex" identifier="com.plexapp.plugins.myplex" machineIdentifier="x" totalSize="3" size="3">
      <User id="101" title="Wendy &amp; Co" username="wendyp" email="wendy@example.com" thumb="https://plex.tv/users/abc/avatar" home="0"
        allowSync="1" allowCameraUpload="0" allowChannels="1" filterMovies="contentRating=G%2CPG|label!=Horror" filterTelevision="" restricted="0">
        <Server id="555" serverId="9" machineIdentifier="machine-a" name="Rivendell" lastSeenAt="1700000000" numLibraries="2" allLibraries="0" owned="1" pending="0"/>
      </User>
      <User id="102" title="Michelle" username="michelle" email="m@example.com" home="1" allowSync="0" allowCameraUpload="0" allowChannels="0" filterMovies="" filterTelevision="">
        <Server id="556" machineIdentifier="machine-a" name="Rivendell" numLibraries="4" allLibraries="1" owned="1" pending="1"/>
      </User>
      <User id="103" title="Other" username="other">
        <Server id="557" machineIdentifier="machine-b" name="Elsewhere" numLibraries="1" allLibraries="1"/>
      </User>
    </MediaContainer>
    """

    let client = { (transport: PlexTVStub) in PlexTVClient(transport: transport, identity: PlexClientIdentity(clientIdentifier: "test", version: "0")) }

    @Test func readsXMLWithEntitiesCommentsAndNesting() throws {
        let root = try PlexXML.parse("<?xml version='1.0'?><!-- hi --><A x=\"1 &lt; 2\" y='&#65;&#x42;'><B/><C k=\"v\"><D/></C></A>")
        #expect(root.name == "A" && root["x"] == "1 < 2" && root["y"] == "AB")
        #expect(root.children.map(\.name) == ["B", "C"])
        #expect(root.descendants("D").count == 1)
        #expect(throws: (any Error).self) { try PlexXML.parse("<A><B></A>") }
    }

    @Test func filtersRoundTripAndKeepUnknownParts() {
        let filter = PlexContentFilter(plexString: "contentRating=G%2CPG|label=Kids|label!=Horror%2CGore|contentRating!=R")
        #expect(filter.ratings == ["G", "PG"])
        #expect(filter.labels == ["Kids"])
        #expect(filter.excludedLabels == ["Horror", "Gore"])
        #expect(filter.other == ["contentRating!=R"])
        #expect(filter.plexString == "contentRating=G%2CPG|label=Kids|label!=Horror%2CGore|contentRating!=R")
        #expect(PlexContentFilter(plexString: "").isEmpty)
        #expect(PlexContentFilter(ratings: ["PG-13", "a,b|c"]).plexString == "contentRating=PG-13%2Cabc")
    }

    @Test func listsOnlyThisServersShares() async throws {
        let transport = PlexTVStub(["/api/users": Self.users])
        let users = try await client(transport).sharedUsers(token: "t", machineIdentifier: "machine-a")
        #expect(users.map(\.id) == [101, 102])
        #expect(users[0].title == "Wendy & Co" && users[0].shareID == 555 && !users[0].allLibraries && users[0].libraryCount == 2)
        #expect(users[0].allowSync && users[0].allowChannels && !users[0].allowCameraUpload)
        #expect(users[0].filterMovies.ratings == ["G", "PG"] && users[0].filterMovies.excludedLabels == ["Horror"])
        #expect(users[1].pending && users[1].home && users[1].allLibraries)
        // plex.tv's sharing API answers in XML.
        #expect(transport.requests[0].headers.contains { $0.name == "Accept" && $0.value == "application/xml" })
        #expect(transport.requests[0].headers.contains { $0.name == "X-Plex-Token" && $0.value == "t" })
    }

    @Test func sectionsInvitesAndChanges() async throws {
        let transport = PlexTVStub([
            "/api/servers/machine-a": #"<MediaContainer><Server machineIdentifier="machine-a"><Section id="9001" key="1" type="movie" title="Films"/><Section id="9002" key="2" type="show" title="TV"/></Server></MediaContainer>"#,
            "/api/servers/machine-a/shared_servers/555": #"<MediaContainer><SharedServer id="555"><Section id="9001" key="1" title="Films" type="movie" shared="1"/><Section id="9002" key="2" title="TV" type="show" shared="0"/></SharedServer></MediaContainer>"#,
            "/api/invites/requested": #"<MediaContainer><Invite id="77" createdAt="1700000000" friend="1" home="0" server="1" username="" email="new@example.com" friendlyName=""><Server name="Rivendell" machineIdentifier="machine-a" numLibraries="2"/></Invite></MediaContainer>"#,
        ])
        let plexTV = client(transport)
        let all = try await plexTV.shareSections(token: "t", machineIdentifier: "machine-a")
        #expect(all.map(\.id) == [9001, 9002] && all.map(\.key) == ["1", "2"])
        let shared = try await plexTV.sharedSections(token: "t", machineIdentifier: "machine-a", shareID: 555)
        #expect(shared.filter(\.shared).map(\.key) == ["1"])
        let invites = try await plexTV.pendingInvites(token: "t")
        #expect(invites.count == 1 && invites[0].title == "new@example.com" && invites[0].servers == ["machine-a"])

        let settings = PlexSharingSettings(allowSync: true, allowCameraUpload: false, allowChannels: false,
                                           filterMovies: PlexContentFilter(ratings: ["G", "PG"]), filterTelevision: PlexContentFilter())
        try await plexTV.invite(token: "t", machineIdentifier: "machine-a", user: "friend@example.com", sectionIDs: [9001], settings: settings)
        try await plexTV.updateSharedSections(token: "t", machineIdentifier: "machine-a", shareID: 555, sectionIDs: [9001, 9002])
        try await plexTV.updateSharingSettings(token: "t", userID: 101, settings: settings)
        try await plexTV.cancelInvite(token: "t", invite: invites[0])
        try await plexTV.removeShare(token: "t", machineIdentifier: "machine-a", shareID: 555)

        let writes = transport.requests.filter { $0.method != "GET" }
        #expect(writes.map(\.method) == ["POST", "PUT", "PUT", "DELETE", "DELETE"])
        let invite = try #require(try JSONSerialization.jsonObject(with: writes[0].body ?? Data()) as? [String: Any])
        let shared0 = try #require(invite["shared_server"] as? [String: Any])
        #expect(shared0["invited_email"] as? String == "friend@example.com")
        #expect(shared0["library_section_ids"] as? [Int] == [9001])
        #expect((invite["sharing_settings"] as? [String: String])?["filterMovies"] == "contentRating=G%2CPG")
        #expect(writes[1].url.path() == "/api/servers/machine-a/shared_servers/555")
        // Settings travel in the query, encoded once more as plex.tv expects.
        #expect(writes[2].url.path() == "/api/v2/sharings/101")
        #expect(writes[2].url.query()?.contains("filterMovies=contentRating%3DG%252CPG") == true)
        #expect(writes[2].url.query()?.contains("allowSync=1") == true)
        #expect(writes[3].url.path() == "/api/invites/requested/77" && writes[3].url.query()?.contains("friend=1") == true)
        #expect(writes[4].url.path() == "/api/servers/machine-a/shared_servers/555")
    }

    @Test func refusedChangesCarryPlexsReason() {
        let response = HTTPResponseData(status: 422, body: Data(#"<Response code="422" status="Unprocessable" error="That user is already invited"/>"#.utf8))
        #expect(throws: ServerClientError.invalidResponse("That user is already invited")) { try PlexTVClient.checkSharing(response) }
        #expect(throws: ServerClientError.unauthorized) { try PlexTVClient.checkSharing(HTTPResponseData(status: 401, body: Data())) }
    }
}
