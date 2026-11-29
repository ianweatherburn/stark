import Foundation

/// Stark's runtime configuration, read from environment variables.
public struct StarkConfiguration: Sendable {
    /// Address and port the web server listens on. `STARK_HOST`, `STARK_PORT`.
    public var host: String
    public var port: Int
    /// Writable data folder: database and, if no key is supplied, the generated secret key.
    /// `STARK_CONFIG_DIR`, default `/config`.
    public var configDirectory: String
    /// Folder holding `VERSION` and `CHANGELOG.md`. `STARK_RESOURCES_DIR`, default `/app`.
    public var resourcesDirectory: String
    /// Folder holding the built web app. `STARK_WEB_DIR`, default `<resources>/web`.
    public var webDirectory: String
    /// Base64-encoded 32-byte key that encrypts server credentials. `STARK_SECRET_KEY`, or a file
    /// path in `STARK_SECRET_KEY_FILE` (for Docker secrets).
    public var secretKeyBase64: String?
    public var secretKeyFile: String?
    /// The origin people use to reach Stark, such as `https://stark.example.com`, when it sits
    /// behind a reverse proxy. Used for origin checks and the Plex sign-in return link.
    /// `STARK_PUBLIC_ORIGIN`.
    public var publicOrigin: String?
    /// `STARK_COOKIE_SECURE`: `true` forces the Secure cookie attribute (set it when Stark is
    /// served over HTTPS). Default `false` for plain-HTTP LAN use.
    public var secureCookies: Bool
    /// Optional Apprise API server, for example `http://apprise:8000`. `STARK_APPRISE_URL`.
    public var appriseURL: String?
    /// Networks whose devices use Stark without signing in, such as `192.168.0.0/24`.
    /// `STARK_LOCAL_NETWORKS`, comma separated. Empty (the default) means everyone signs in.
    public var localNetworks: [IPNetwork]
    /// Entries of `STARK_LOCAL_NETWORKS` that aren't valid networks; logged at start and ignored.
    public var invalidLocalNetworks: [String]

    public init(
        host: String = "0.0.0.0",
        port: Int = 8080,
        configDirectory: String = "/config",
        resourcesDirectory: String = "/app",
        webDirectory: String? = nil,
        secretKeyBase64: String? = nil,
        secretKeyFile: String? = nil,
        publicOrigin: String? = nil,
        secureCookies: Bool = false,
        appriseURL: String? = nil,
        localNetworks: [IPNetwork] = [],
        invalidLocalNetworks: [String] = []
    ) {
        self.host = host
        self.port = port
        self.configDirectory = configDirectory
        self.resourcesDirectory = resourcesDirectory
        self.webDirectory = webDirectory ?? (resourcesDirectory as NSString).appendingPathComponent("web")
        self.secretKeyBase64 = secretKeyBase64
        self.secretKeyFile = secretKeyFile
        self.publicOrigin = publicOrigin
        self.secureCookies = secureCookies
        self.appriseURL = appriseURL
        self.localNetworks = localNetworks
        self.invalidLocalNetworks = invalidLocalNetworks
    }

    public static func fromEnvironment(_ env: [String: String] = ProcessInfo.processInfo.environment) -> StarkConfiguration {
        func value(_ key: String) -> String? {
            guard let raw = env[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
            return raw
        }
        let resources = value("STARK_RESOURCES_DIR") ?? "/app"
        let local = LocalNetworkAccess.parse(value("STARK_LOCAL_NETWORKS"))
        return StarkConfiguration(
            host: value("STARK_HOST") ?? "0.0.0.0",
            port: value("STARK_PORT").flatMap(Int.init) ?? 8080,
            configDirectory: value("STARK_CONFIG_DIR") ?? "/config",
            resourcesDirectory: resources,
            webDirectory: value("STARK_WEB_DIR"),
            secretKeyBase64: value("STARK_SECRET_KEY"),
            secretKeyFile: value("STARK_SECRET_KEY_FILE"),
            publicOrigin: value("STARK_PUBLIC_ORIGIN").map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 },
            secureCookies: ["1", "true", "yes"].contains(value("STARK_COOKIE_SECURE")?.lowercased() ?? ""),
            appriseURL: value("STARK_APPRISE_URL"),
            localNetworks: local.networks,
            invalidLocalNetworks: local.invalid
        )
    }

    public var databasePath: String { (configDirectory as NSString).appendingPathComponent("stark.sqlite") }
    public var generatedKeyPath: String { (configDirectory as NSString).appendingPathComponent("secret.key") }
}
