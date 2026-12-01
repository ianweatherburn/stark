import Foundation
import Testing
@testable import PlexKit
import StarkCore

@Suite struct PlexMaintenanceTests {
    @Test func readsActivityMessages() {
        let message = PlexMediaServerClient.notification(from: """
        {"NotificationContainer":{"type":"activity","size":2,"ActivityNotification":[
          {"event":"updated","uuid":"a1","Activity":{"uuid":"a1","type":"library.update.section","cancellable":true,"userID":1,
            "title":"Scanning Movies","subtitle":"The Matrix","progress":42,"Context":{"librarySectionID":"3"}}},
          {"event":"ended","uuid":"a2","Activity":{"uuid":"a2","type":"media.generate.bif","cancellable":false,"title":"","progress":100,
            "Context":{"librarySectionID":4}}}]}}
        """)
        guard case .backgroundActivity(let events) = message else { Issue.record("expected activity"); return }
        #expect(events.count == 2)
        #expect(events[0].ended == false)
        #expect(events[0].activity?.title == "Scanning Movies")
        #expect(events[0].activity?.progress == 42)
        #expect(events[0].activity?.cancellable == true)
        #expect(events[0].activity?.libraryID == "3")
        #expect(events[1].ended)
        #expect(events[1].activity?.title == "Analysing media")
        #expect(events[1].activity?.libraryID == "4")
    }

    @Test func readsButlerTasks() throws {
        let envelope = try JSONDecoder().decode(PlexButlerEnvelope.self, from: Data("""
        {"ButlerTasks":{"ButlerTask":[
          {"name":"BackupDatabase","interval":3,"scheduleRandomized":false,"enabled":true,"title":"Backup Database","description":"Create a backup"},
          {"name":"DeepMediaAnalysis","interval":1,"scheduleRandomized":true,"enabled":false,"title":"Perform extensive media analysis"},
          {"name":"bad name!","interval":1}]}}
        """.utf8))
        let tasks = PlexMediaServerClient.tasks(from: envelope)
        #expect(tasks.map(\.id) == ["BackupDatabase", "DeepMediaAnalysis"])
        #expect(tasks[0].schedule == "Every 3 days, in the maintenance window")
        #expect(tasks[1].schedule == "Every day, at a random time in the maintenance window")
        #expect(tasks[1].enabled == false)
        let wrapped = try JSONDecoder().decode(PlexButlerEnvelope.self, from: Data(#"{"MediaContainer":{"ButlerTasks":{"ButlerTask":[{"name":"CleanOldBundles"}]}}}"#.utf8))
        #expect(PlexMediaServerClient.tasks(from: wrapped).map(\.id) == ["CleanOldBundles"])
    }

    @Test func accountDevicesNeverOfferToRemoveStarkOrAServer() throws {
        let root = try PlexXML.parse("""
        <MediaContainer size="3">
          <Device name="Living room TV" product="Plex for Apple TV" productVersion="8.40" platform="tvOS" platformVersion="18.1"
                  clientIdentifier="atv" provides="client,player" id="11" lastSeenAt="1800000000" createdAt="1700000000" token="secret"
                  publicAddress="1.2.3.4"><Connection uri="http://192.168.0.20:32500"/></Device>
          <Device name="HOBBITON" product="Plex Media Server" clientIdentifier="pms" provides="server" id="12" lastSeenAt="1800000100"/>
          <Device name="Stark" product="Stark" clientIdentifier="stark-test" provides="" id="13" lastSeenAt="1799999999"/>
        </MediaContainer>
        """)
        let devices = PlexTVClient.devices(from: root, ownClientIdentifier: "stark-test", accountName: nil)
        #expect(devices.map(\.id) == ["12", "11", "13"])
        let tv = try #require(devices.first { $0.id == "11" })
        #expect(tv.removable)
        #expect(tv.platform == "tvOS 18.1")
        #expect(tv.lastSeenAt == 1_800_000_000_000)
        #expect(tv.address == "1.2.3.4")
        #expect(devices.first { $0.id == "12" }?.removable == false)
        let stark = try #require(devices.first { $0.id == "13" })
        #expect(stark.removable == false)
        #expect(stark.current)
    }

    @Test func libraryActionsUseTheRightCalls() async throws {
        let transport = RecordingPlexTransport()
        let client = PlexMediaServerClient(
            transport: transport, identity: PlexClientIdentity(clientIdentifier: "stark-test", version: "0.5.0"),
            baseURL: URL(string: "http://plex.lan:32400")!, token: "t"
        )
        try await client.libraryAction(.scan, sectionKey: "2")
        try await client.libraryAction(.refresh, sectionKey: "2")
        try await client.libraryAction(.emptyTrash, sectionKey: "2")
        try await client.libraryAction(.cancel, sectionKey: "2")
        try await client.serverAction(.optimizeDatabase)
        try await client.runButlerTask("BackupDatabase")
        await #expect(throws: ServerClientError.self) { try await client.libraryAction(.scan, sectionKey: "../x") }
        await #expect(throws: ServerClientError.self) { try await client.runButlerTask("../x") }
        let sent = transport.sent.map { "\($0.method) \($0.url.path())\($0.url.query().map { "?\($0)" } ?? "")" }
        #expect(sent == [
            "GET /library/sections/2/refresh", "GET /library/sections/2/refresh?force=1", "PUT /library/sections/2/emptyTrash",
            "DELETE /library/sections/2/refresh", "PUT /library/optimize?async=1", "POST /butler/BackupDatabase",
        ])
    }

    @Test func schedulesReadNaturally() {
        #expect(MaintenanceText.every(seconds: 86_400) == "Every day")
        #expect(MaintenanceText.every(seconds: 7 * 86_400) == "Every 7 days")
        #expect(MaintenanceText.every(seconds: 6 * 3600) == "Every 6 hours")
        #expect(MaintenanceText.every(seconds: 1800) == "Every 30 minutes")
    }
}

final class RecordingPlexTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [HTTPRequestData] = []
    var sent: [HTTPRequestData] { lock.withLock { requests } }

    func send(_ request: HTTPRequestData) async throws -> HTTPResponseData {
        lock.withLock { requests.append(request) }
        return HTTPResponseData(status: 200, body: Data())
    }
}
