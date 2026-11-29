import Foundation

/// The running build's version, read from the `VERSION` file and build-time environment.
public struct BuildInfo: Codable, Sendable, Equatable {
    /// Semantic version from `VERSION`, for example `0.1.0`.
    public var version: String
    /// Build number: the count of commits in the built history, from `STARK_BUILD_NUMBER`. It goes
    /// up with every commit, while `version` changes only when a release is made.
    public var build: String?
    /// Short git commit hash, from `STARK_COMMIT` (set by the Docker build).
    public var commit: String?
    /// ISO 8601 build time, from `STARK_BUILD_DATE`.
    public var buildDate: String?

    public init(version: String, build: String? = nil, commit: String?, buildDate: String?) {
        self.version = version
        self.build = build
        self.commit = commit
        self.buildDate = buildDate
    }

    /// `0.1.0 build 42 (abc1234)`, leaving out what is unknown.
    public var display: String {
        var text = version
        if let build { text += " build \(build)" }
        if let commit { text += " (\(commit.prefix(7)))" }
        return text
    }

    public static func load(resourcesDirectory: String, environment: [String: String] = ProcessInfo.processInfo.environment) -> BuildInfo {
        let path = (resourcesDirectory as NSString).appendingPathComponent("VERSION")
        let version = (try? String(contentsOfFile: path, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        func env(_ key: String) -> String? {
            guard let value = environment[key], !value.isEmpty else { return nil }
            return value
        }
        return BuildInfo(
            version: (version?.isEmpty == false ? version : nil) ?? "0.0.0-dev",
            build: env("STARK_BUILD_NUMBER"),
            commit: env("STARK_COMMIT"),
            buildDate: env("STARK_BUILD_DATE")
        )
    }
}
