import Crypto
import Foundation
import Testing
import StarkCore
@testable import StarkServerKit

@Suite struct ChangelogTests {
    @Test func parsesKeepAChangelog() {
        let text = """
        # Changelog

        Intro text is ignored.

        ## [Unreleased]

        ### Added
        - Owner account and sign-in.
        - Plex sign-in with
          plex.tv/link.

        ## [0.1.0] - 2026-11-29

        ### Fixed
        - Something.
        """
        let changelog = Changelog.parse(text)
        #expect(changelog.releases.map(\.version) == ["Unreleased", "0.1.0"])
        #expect(changelog.releases[0].date == nil)
        #expect(changelog.releases[1].date == "2026-11-29")
        #expect(changelog.releases[0].sections.first?.title == "Added")
        #expect(changelog.releases[0].sections.first?.items == ["Owner account and sign-in.", "Plex sign-in with plex.tv/link."])
        #expect(changelog.releases[1].sections.first?.items == ["Something."])
    }

    @Test func readsTheRepositoryChangelog() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let changelog = Changelog.load(resourcesDirectory: root.path)
        #expect(changelog.releases.first?.version == "Unreleased")
    }
}

@Suite struct SecretBoxTests {
    @Test func sealsAndOpens() throws {
        let box = SecretBox(key: SymmetricKey(size: .bits256))
        let sealed = try box.seal(Data("plex-token".utf8))
        #expect(!sealed.contains("plex-token"))
        #expect(String(decoding: try box.open(sealed), as: UTF8.self) == "plex-token")
    }

    @Test func rejectsAnotherKey() throws {
        let sealed = try SecretBox(key: SymmetricKey(size: .bits256)).seal(Data("x".utf8))
        #expect(throws: (any Error).self) { try SecretBox(key: SymmetricKey(size: .bits256)).open(sealed) }
    }

    @Test func rejectsShortBase64Keys() {
        #expect(throws: (any Error).self) { try SecretBox(base64Key: Data(repeating: 1, count: 16).base64EncodedString()) }
    }

    @Test func tokenHelpers() {
        let token = RandomToken.make()
        #expect(token.count >= 40)
        #expect(RandomToken.make() != token)
        #expect(RandomToken.sha256Hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(RandomToken.constantTimeEquals("same", "same"))
        #expect(!RandomToken.constantTimeEquals("same", "diff"))
        #expect(!RandomToken.constantTimeEquals("short", "longer"))
    }
}

@Suite struct AttemptLimiterTests {
    @Test func locksOutAfterRepeatedFailures() async {
        let limiter = AttemptLimiter(maxFailures: 3, window: 60, lockout: 120)
        let now = Date(timeIntervalSince1970: 1_000_000)
        for _ in 0..<2 { await limiter.recordFailure("ip", now: now) }
        #expect(await limiter.retryAfter("ip", now: now) == nil)
        await limiter.recordFailure("ip", now: now)
        let wait = await limiter.retryAfter("ip", now: now)
        #expect(wait == 120)
        #expect(await limiter.retryAfter("ip", now: now.addingTimeInterval(121)) == nil)
        #expect(await limiter.retryAfter("other", now: now) == nil)
    }

    @Test func forgetsOldFailures() async {
        let limiter = AttemptLimiter(maxFailures: 3, window: 60, lockout: 120)
        let start = Date(timeIntervalSince1970: 1_000_000)
        await limiter.recordFailure("ip", now: start)
        await limiter.recordFailure("ip", now: start)
        await limiter.recordFailure("ip", now: start.addingTimeInterval(61))
        #expect(await limiter.retryAfter("ip", now: start.addingTimeInterval(61)) == nil)
    }

    @Test func successClears() async {
        let limiter = AttemptLimiter(maxFailures: 2, window: 60, lockout: 120)
        await limiter.recordFailure("ip")
        await limiter.recordSuccess("ip")
        await limiter.recordFailure("ip")
        #expect(await limiter.retryAfter("ip") == nil)
    }
}

@Suite struct PasswordPolicyTests {
    @Test func requiresTwelveCharacters() {
        #expect(PasswordPolicy.problem(with: "short", username: "ian") != nil)
        #expect(PasswordPolicy.problem(with: "correct horse battery", username: "ian") == nil)
        #expect(PasswordPolicy.problem(with: "owner-account-1", username: "OWNER-ACCOUNT-1") != nil)
    }
}

@Suite struct BuildInfoTests {
    @Test func readsBuildStampFromEnvironment() {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let info = BuildInfo.load(resourcesDirectory: root.path, environment: [
            "STARK_BUILD_NUMBER": "42", "STARK_COMMIT": "abc1234def", "STARK_BUILD_DATE": "2026-11-29T13:00:00Z",
        ])
        #expect(info.build == "42")
        #expect(info.display.hasSuffix("build 42 (abc1234)"))
    }

    @Test func leavesOutUnknownParts() {
        let info = BuildInfo.load(resourcesDirectory: "/nonexistent", environment: ["STARK_BUILD_NUMBER": ""])
        #expect(info.build == nil)
        #expect(info.display == "0.0.0-dev")
    }
}

@Suite struct LocalNetworkTests {
    @Test func networksMatchTheirAddresses() throws {
        let lan = try #require(IPNetwork("192.168.0.0/24"))
        #expect(lan.contains("192.168.0.1"))
        #expect(lan.contains("192.168.0.254"))
        #expect(lan.contains("::ffff:192.168.0.20"))
        #expect(!lan.contains("192.168.1.5"))
        #expect(!lan.contains("10.0.0.5"))
        #expect(!lan.contains("not an address"))
        #expect(IPNetwork("192.168.0.17/24")?.description == "192.168.0.0/24")
        let single = try #require(IPNetwork("192.168.0.10"))
        #expect(single.contains("192.168.0.10"))
        #expect(!single.contains("192.168.0.11"))
        let v6 = try #require(IPNetwork("fd00:1234::/64"))
        #expect(v6.contains("fd00:1234::abcd"))
        #expect(!v6.contains("fd00:1235::1"))
        #expect(!v6.contains("192.168.0.1"))
    }

    @Test func tooWideOrBrokenNetworksAreRejected() {
        #expect(IPNetwork("0.0.0.0/0") == nil)
        #expect(IPNetwork("10.0.0.0/7") == nil)
        #expect(IPNetwork("::/0") == nil)
        #expect(IPNetwork("192.168.0.0/33") == nil)
        #expect(IPNetwork("192.168.0/24") == nil)
        let parsed = LocalNetworkAccess.parse("192.168.0.0/24, 0.0.0.0/0 fd00::/64")
        #expect(parsed.networks.count == 2)
        #expect(parsed.invalid == ["0.0.0.0/0"])
    }

    @Test func proxiedRequestsAreNeverLocal() throws {
        let access = LocalNetworkAccess(networks: [try #require(IPNetwork("192.168.0.0/24"))])
        #expect(access.allows(address: "192.168.0.50", headerNames: ["Host", "Cookie"]))
        #expect(!access.allows(address: "192.168.0.50", headerNames: ["X-Forwarded-For"]))
        #expect(!access.allows(address: "192.168.0.50", headerNames: ["forwarded"]))
        #expect(!access.allows(address: nil, headerNames: []))
        #expect(!LocalNetworkAccess(networks: []).allows(address: "192.168.0.50", headerNames: []))
    }
}

@Suite struct ActivityPacingTests {
    @Test func slowsDownWithNobodyLookingAndNoStreamAlerts() async throws {
        try await RouterTests().withHarness { harness in
            let monitor = harness.services.activity
            let server = ServerStatus(id: "s", kind: .silo, name: "Silo", health: .online)
            await monitor.pollNow(serverID: "s") // unknown server: nothing happens
            #expect(await monitor.streamAlertsWanted() == false)
            #expect(await monitor.viewers == 0)
            await monitor.viewerJoined()
            await monitor.viewerJoined()
            await monitor.viewerLeft()
            #expect(await monitor.viewers == 1)
            await monitor.viewerLeft()
            await monitor.viewerLeft()
            #expect(await monitor.viewers == 0)
            // Never checked: due either way.
            #expect(await monitor.isDue(server, now: Date(), background: true))
            _ = try await harness.services.alerts.update([AlertKind.streamStarted.rawValue: AlertRoute(apprise: false, events: true)])
            #expect(await monitor.streamAlertsWanted())
        }
    }
}
