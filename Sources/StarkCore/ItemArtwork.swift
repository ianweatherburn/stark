import Foundation

// Artwork for one title: the posters and backgrounds its server offers, which one is in use, and
// what the browser needs to show a preview. Platform-neutral, so a future iOS app can share it.

public enum ArtworkKind: String, Codable, Sendable, CaseIterable {
    case poster
    case backdrop
}

/// One poster or background the server can use for a title.
public struct ArtworkOption: Sendable, Hashable {
    /// The value the server wants back to use this image (Plex's `ratingKey`, Silo's `original_url`).
    public var value: String
    /// Where the server lets Stark fetch a preview: a server path, an https address or a `data:` URI.
    public var preview: String?
    /// Silo's provider id, sent back with the choice.
    public var provider: String?
    public var selected: Bool
    public var width: Int?
    public var height: Int?

    public init(value: String, preview: String?, provider: String? = nil, selected: Bool = false, width: Int? = nil, height: Int? = nil) {
        self.value = value
        self.preview = preview
        self.provider = provider
        self.selected = selected
        self.width = width
        self.height = height
    }
}

/// What an uploaded image is, from its first bytes. Servers take JPEG, PNG and WebP.
public enum ImageFormat: String, Sendable {
    case jpeg = "image/jpeg"
    case png = "image/png"
    case webp = "image/webp"

    public static func sniff(_ data: Data) -> ImageFormat? {
        let bytes = [UInt8](data.prefix(12))
        if bytes.count >= 3, bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF { return .jpeg }
        if bytes.count >= 8, bytes[0..<8] == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] { return .png }
        if bytes.count >= 12, bytes[0..<4] == [0x52, 0x49, 0x46, 0x46], bytes[8..<12] == [0x57, 0x45, 0x42, 0x50] { return .webp }
        return nil
    }

    public var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .png: "png"
        case .webp: "webp"
        }
    }
}

/// One title a server's agents suggest when fixing a match.
public struct MatchOption: Sendable, Hashable {
    public var title: String
    public var year: Int?
    public var summary: String?
    /// How sure the server is, 0 to 100.
    public var score: Int?
    /// A poster: a server path or an https address.
    public var thumb: String?
    /// Where the match comes from, such as TMDb.
    public var source: String?
    /// What the server wants back to use this match (Plex: guid, name, year; Silo: provider ids).
    public var apply: [String: String]

    public init(title: String, year: Int? = nil, summary: String? = nil, score: Int? = nil, thumb: String? = nil, source: String? = nil, apply: [String: String]) {
        self.title = title
        self.year = year
        self.summary = summary
        self.score = score
        self.thumb = thumb
        self.source = source
        self.apply = apply
    }
}

/// The title and year a server would search with, to start a Fix match search.
public struct MatchHint: Sendable, Hashable, Codable {
    public var title: String
    public var year: Int?
    public init(title: String, year: Int?) {
        self.title = title
        self.year = year
    }
}
