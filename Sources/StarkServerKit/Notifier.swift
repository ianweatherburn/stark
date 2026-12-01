import Foundation
import Logging
import StarkCore

/// How Stark sends notifications through an Apprise API server. Saved in the settings table.
struct NotificationSettings: Codable, Sendable, Equatable {
    /// The Apprise configuration key that holds your notification URLs (`/notify/<key>`).
    var appriseKey: String = "apprise"
    /// Optional Apprise tag, so only some of the services in that configuration are notified.
    var appriseTag: String?
    /// Attach the media poster to Apprise alerts about a title. Off unless switched on (nil = off,
    /// so settings saved before this existed still decode).
    var attachPosters: Bool?

    static let settingsKey = "notification_settings"

    /// Keys and tags are short identifiers; anything else is refused before it reaches a URL.
    static func isValidKey(_ value: String) -> Bool {
        (1...64).contains(value.count) && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }
    }

    static func isValidTag(_ value: String) -> Bool {
        (1...128).contains(value.count) && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_., &+".contains($0)) }
    }
}

/// One notification, whatever caused it.
struct StarkNotification: Sendable, Equatable {
    enum Severity: String, Sendable {
        case info, success, warning, failure
    }

    var title: String
    var body: String
    var severity: Severity = .info
}

/// An image sent with a notification.
struct NotificationAttachment: Sendable, Equatable {
    var data: Data
    var contentType: String
    var filename: String
}

enum NotifyOutcome: Sendable, Equatable {
    case sent
    case notConfigured
    case failed(String)

    /// Stored with each webhook event and shown on the Events page.
    var recordValue: String {
        switch self {
        case .sent: "sent"
        case .notConfigured: "no_apprise"
        case .failed(let detail): "failed: \(detail)"
        }
    }
}

/// Sends notifications to the Apprise API server in `STARK_APPRISE_URL`, using a saved Apprise
/// configuration key (`POST /notify/<key>`). Apprise is optional: without it, nothing is sent.
actor Notifier {
    let appriseURL: URL?
    let database: Database
    let transport: any HTTPTransport
    let logger: Logger

    init(appriseURL: String?, database: Database, transport: any HTTPTransport, logger: Logger) {
        var url = appriseURL.flatMap(URL.init(string:))
        if let raw = appriseURL, url?.scheme == nil || url?.host() == nil {
            logger.warning("STARK_APPRISE_URL \(raw) is not a full address such as http://apprise:8000. Notifications are off.")
            url = nil
        }
        self.appriseURL = url
        self.database = database
        self.transport = transport
        self.logger = logger
    }

    nonisolated var isConfigured: Bool { appriseURL != nil }

    func settings() async -> NotificationSettings {
        guard let raw = try? await database.query("SELECT value FROM settings WHERE key = ?", [.text(NotificationSettings.settingsKey)]).first?.column("value")?.string,
              let decoded = try? JSONDecoder().decode(NotificationSettings.self, from: Data(raw.utf8))
        else { return NotificationSettings() }
        return decoded
    }

    func save(_ settings: NotificationSettings) async throws {
        let json = String(decoding: try JSONEncoder().encode(settings), as: UTF8.self)
        try await database.query(
            "INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            [.text(NotificationSettings.settingsKey), .text(json)]
        )
    }

    func send(_ notification: StarkNotification, attachment: NotificationAttachment? = nil) async -> NotifyOutcome {
        guard let appriseURL else { return .notConfigured }
        let settings = await settings()
        var payload: [String: String] = [
            "title": notification.title,
            "body": notification.body,
            "type": notification.severity.rawValue,
            "format": "text",
        ]
        if let tag = settings.appriseTag, !tag.isEmpty { payload["tag"] = tag }
        let url = appriseURL.appending(path: "notify").appending(path: settings.appriseKey)
        let request: HTTPRequestData
        if let attachment {
            // Apprise API takes files as a multipart form, with the message in plain fields.
            let boundary = "stark-" + UUID().uuidString
            request = HTTPRequestData(
                method: "POST", url: url,
                headers: [("Content-Type", "multipart/form-data; boundary=\(boundary)"), ("Accept", "application/json")],
                body: Self.multipart(payload, attachment: attachment, boundary: boundary),
                timeout: .seconds(30)
            )
        } else {
            request = HTTPRequestData(
                method: "POST", url: url,
                headers: [("Content-Type", "application/json"), ("Accept", "application/json")],
                body: try? JSONSerialization.data(withJSONObject: payload),
                timeout: .seconds(15)
            )
        }
        do {
            let response = try await transport.send(request)
            // Apprise answers 204 when the key has no configuration, so only other 2xx mean sent.
            if response.isSuccess, response.status != 204 { return .sent }
            let reason = Self.reason(response)
            if attachment != nil, response.status == 400 {
                // Apprise refuses a whole message over its attachment (attachments switched off with
                // APPRISE_ATTACH_SIZE=0, too large, or no writable attachment folder). Send it
                // without the poster rather than lose the alert.
                logger.warning("Apprise refused the poster for \"\(notification.title)\"\(reason.map { ": \($0)" } ?? ""). Sending it without the poster.")
                return await send(notification, attachment: nil)
            }
            let detail = Self.explain(status: response.status, key: settings.appriseKey)
            logger.warning("Apprise did not send \"\(notification.title)\": \(detail)\(reason.map { " Apprise said: \($0)" } ?? "")")
            return .failed(detail)
        } catch {
            logger.warning("Apprise did not send \"\(notification.title)\": \(error)")
            return .failed("Stark couldn't reach Apprise at \(appriseURL.absoluteString).")
        }
    }

    /// Apprise's own words for a refusal: its JSON `error`, or a short plain-text body.
    static func reason(_ response: HTTPResponseData) -> String? {
        if let object = try? JSONSerialization.jsonObject(with: response.body) as? [String: Any],
           let error = (object["error"] ?? object["detail"]) as? String, !error.isEmpty {
            return String(error.prefix(300))
        }
        guard let text = String(data: response.body, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty, text.count <= 300, !text.contains("<") else { return nil }
        return text
    }

    /// A multipart form with each field and the attachment as the `attach` file.
    static func multipart(_ fields: [String: String], attachment: NotificationAttachment, boundary: String) -> Data {
        var data = Data()
        func line(_ text: String) { data.append(Data((text + "\r\n").utf8)) }
        for (name, value) in fields.sorted(by: { $0.key < $1.key }) {
            line("--\(boundary)")
            line("Content-Disposition: form-data; name=\"\(name)\"")
            line("")
            line(value)
        }
        line("--\(boundary)")
        line("Content-Disposition: form-data; name=\"attach\"; filename=\"\(attachment.filename)\"")
        line("Content-Type: \(attachment.contentType)")
        line("")
        data.append(attachment.data)
        line("")
        line("--\(boundary)--")
        return data
    }

    /// Apprise API status codes, in words.
    static func explain(status: Int, key: String) -> String {
        switch status {
        case 204: "Apprise has no configuration saved under the key \"\(key)\"."
        case 400: "Apprise refused the request (HTTP 400)."
        case 404: "Apprise has no configuration under the key \"\(key)\", or the tag matched nothing."
        case 424: "Apprise couldn't deliver to one or more of your services (HTTP 424). Check the Apprise log."
        default: "Apprise answered with HTTP \(status)."
        }
    }
}
