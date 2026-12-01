import Foundation
import Testing
@testable import SiloKit
import StarkCore

@Suite struct SiloMaintenanceTests {
    let base = URL(string: "http://silo.lan:8096")!

    static let tasks = """
    {"items":[
      {"key":"library_scan","name":"Scan libraries","description":"Looks for new files","category":"library","state":"running","progress":0.25,
       "manual_only":false,"execution_scope":"process","started_at":"2026-12-01T06:00:00.000Z",
       "triggers":[{"type":"interval","interval_ms":21600000}]},
      {"key":"database_maintenance","name":"Database maintenance","description":"Vacuum","category":"system","state":"idle","progress":0,
       "manual_only":false,"execution_scope":"process","next_run_at":"2026-12-02T03:00:00.000Z",
       "last_execution":{"task_key":"database_maintenance","started_at":"2026-12-01T03:00:00.000Z","completed_at":"2026-12-01T03:00:05.000Z",
                         "duration_ms":5000,"status":"failed","error_message":"disk full"},
       "triggers":[{"type":"weekly","day_of_week":0,"time_of_day":"03:00"},{"type":"startup"}]},
      {"key":"export","name":"Export","description":"","category":"metadata","state":"idle","progress":0,"manual_only":true,"execution_scope":"process","triggers":[]}
    ]}
    """

    @Test func readsTasks() async throws {
        let transport = SiloAdminStub(["GET /api/v2/admin/tasks": (200, Self.tasks, [])])
        let tasks = try await SiloClient(transport: transport, baseURL: base, apiKey: "sa_k").tasks()
        #expect(tasks.count == 3)
        #expect(tasks[0].running)
        #expect(tasks[0].progress == 25)
        #expect(tasks[0].schedule == "Every 6 hours")
        #expect(tasks[0].canCancel)
        #expect(tasks[0].canRun == false)
        #expect(tasks[1].schedule == "Weekly on Sunday at 03:00; When Silo starts")
        #expect(tasks[1].lastResult == "failed")
        #expect(tasks[1].lastError == "disk full")
        #expect(tasks[1].lastDurationSeconds == 5)
        #expect(tasks[1].lastRunAt == 1_796_094_005_000)
        #expect(tasks[2].schedule == "Only when started")
    }

    @Test func activitiesAreRunningTasksAndOpenJobs() async throws {
        let transport = SiloAdminStub([
            "GET /api/v2/admin/tasks": (200, Self.tasks, []),
            "GET /api/v2/admin/jobs": (200, """
            {"items":[
              {"id":"j1","kind":"library_refresh","state":"running","terminal":false,"cancelable":true,"created_at":"2026-12-01T06:01:00.000Z",
               "library_id":"lib1","library_name":"Movies","progress":{"current":50,"total":200,"unit":"items"}},
              {"id":"j2","kind":"library_refresh","state":"completed","terminal":true,"cancelable":false,"created_at":"2026-12-01T05:00:00.000Z"}]}
            """, []),
        ])
        let activities = try await SiloClient(transport: transport, baseURL: base, apiKey: "sa_k").activities()
        #expect(activities.map(\.id) == ["task:library_scan", "job:j1"])
        #expect(activities[1].title == "Library refresh")
        #expect(activities[1].subtitle == "Movies · 50 of 200 items")
        #expect(activities[1].progress == 25)
        #expect(activities[1].cancellable)
    }

    @Test func actionsAndSignOuts() async throws {
        let transport = SiloAdminStub([
            "POST /api/v2/scan": (202, #"{"status":"accepted","mode":"library","library_id":"lib1"}"#, []),
            "POST /api/v2/libraries/lib1/refresh-metadata": (202, #"{"id":"j3","kind":"library_refresh","state":"queued","terminal":false,"cancelable":true,"created_at":"2026-12-01T06:01:00.000Z"}"#, []),
            "POST /api/v2/admin/tasks/library_scan/run": (200, "{}", []),
            "POST /api/v2/admin/jobs/j1/cancel": (200, "{}", []),
            "POST /api/v2/admin/server/restart": (202, #"{"status":"restart_requested","message":"Restarting","notified_sessions":1}"#, []),
            "GET /api/v2/admin/users/u1/login-sessions": (200, """
            {"items":[{"id":"0b1c2d3e-0000-4000-8000-000000000001","current":false,"device_id":"d1","device_name":"iPhone","device_platform":"ios",
              "ip_address":"10.0.0.5","created_at":"2026-11-01T00:00:00.000Z","last_seen_at":"2026-12-01T06:00:00.000Z","expires_at":"2027-01-01T00:00:00.000Z"}]}
            """, []),
            "DELETE /api/v2/admin/users/u1/login-sessions/0b1c2d3e-0000-4000-8000-000000000001": (204, "", []),
        ])
        let client = SiloClient(transport: transport, baseURL: base, apiKey: "sa_k")
        try await client.scanLibrary(id: "lib1")
        try await client.refreshLibraryMetadata(id: "lib1", full: true)
        try await client.runTask(key: "library_scan")
        try await client.cancelActivity(id: "job:j1")
        #expect(try await client.restart(message: "Back soon") == "Restarting")
        let user = try JSONDecoder().decode(SiloManagedUser.self, from: Data(#"{"id":"u1","username":"wendy"}"#.utf8))
        let signIns = try await client.signIns(users: [user])
        let device = try #require(signIns.first?.devices.first)
        #expect(device.name == "iPhone")
        #expect(device.user == "wendy")
        #expect(device.userID == "u1")
        #expect(device.removable)
        try await client.revokeSignIn(userID: "u1", sessionID: device.id)
        let scan = try #require(transport.requests.first)
        #expect(String(decoding: scan.body ?? Data(), as: UTF8.self) == #"{"library_id":"lib1"}"#)
        let refresh = transport.requests[1]
        #expect(String(decoding: refresh.body ?? Data(), as: UTF8.self) == #"{"mode":"full"}"#)
        #expect(transport.requests.last?.method == "DELETE")
        await #expect(throws: ServerClientError.self) { try await client.cancelActivity(id: "other") }
    }
}
