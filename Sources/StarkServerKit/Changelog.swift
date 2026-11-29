import Foundation

/// `CHANGELOG.md` parsed into structured releases, so the web app renders it without injecting
/// HTML.
public struct Changelog: Codable, Sendable, Equatable {
    public struct Section: Codable, Sendable, Equatable {
        public var title: String
        public var items: [String]
    }

    public struct Release: Codable, Sendable, Equatable {
        /// `Unreleased` or a version such as `0.1.0`.
        public var version: String
        /// `YYYY-MM-DD`, or nil for Unreleased.
        public var date: String?
        public var sections: [Section]
    }

    public var releases: [Release]

    public static func load(resourcesDirectory: String) -> Changelog {
        let path = (resourcesDirectory as NSString).appendingPathComponent("CHANGELOG.md")
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return Changelog(releases: []) }
        return parse(text)
    }

    /// Parses Keep a Changelog markdown: `## [version] - date`, `### Section`, `- item` lines.
    /// Continuation lines indented under an item are joined to it.
    public static func parse(_ text: String) -> Changelog {
        var releases: [Release] = []
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                let header = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                let parts = header.split(separator: " - ", maxSplits: 1).map {
                    $0.trimmingCharacters(in: .whitespaces)
                }
                let version = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                releases.append(Release(version: version, date: parts.count > 1 ? parts[1] : nil, sections: []))
            } else if line.hasPrefix("### "), !releases.isEmpty {
                let title = String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                releases[releases.count - 1].sections.append(Section(title: title, items: []))
            } else if trimmed.hasPrefix("- "), !releases.isEmpty, !releases[releases.count - 1].sections.isEmpty {
                let item = String(trimmed.dropFirst(2))
                let last = releases.count - 1
                releases[last].sections[releases[last].sections.count - 1].items.append(item)
            } else if !trimmed.isEmpty, line.hasPrefix("  "), !releases.isEmpty,
                      let sectionIndex = releases[releases.count - 1].sections.indices.last,
                      !releases[releases.count - 1].sections[sectionIndex].items.isEmpty {
                let last = releases.count - 1
                let itemIndex = releases[last].sections[sectionIndex].items.count - 1
                releases[last].sections[sectionIndex].items[itemIndex] += " " + trimmed
            }
        }
        return Changelog(releases: releases)
    }
}
