// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Stark",
    platforms: [
        .macOS(.v26),
        .iOS(.v26),
    ],
    products: [
        .library(name: "StarkCore", targets: ["StarkCore"]),
        .library(name: "PlexKit", targets: ["PlexKit"]),
        .library(name: "SiloKit", targets: ["SiloKit"]),
        .executable(name: "Stark", targets: ["Stark"]),
    ],
    dependencies: [
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.29.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird-auth.git", from: "2.5.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird-websocket.git", from: "2.2.0"),
        .package(url: "https://github.com/swift-server/async-http-client.git", from: "1.37.1"),
        .package(url: "https://github.com/apple/swift-crypto.git", from: "5.2.0"),
        .package(url: "https://github.com/vapor/sqlite-nio.git", from: "1.13.2"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.17.2"),
    ],
    targets: [
        // Platform-neutral domain model and protocols. Shared with a future iOS app.
        .target(name: "StarkCore"),
        // Plex: plex.tv sign-in, resources, connection ranking, Plex Media Server client.
        .target(name: "PlexKit", dependencies: ["StarkCore"]),
        // Silo: native /api/v2 client.
        .target(name: "SiloKit", dependencies: ["StarkCore"]),
        // The Docker web service: Stark's API, sign-in, storage, static web app.
        .target(
            name: "StarkServerKit",
            dependencies: [
                "StarkCore", "PlexKit", "SiloKit",
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "HummingbirdBcrypt", package: "hummingbird-auth"),
                .product(name: "HummingbirdWSClient", package: "hummingbird-websocket"),
                .product(name: "AsyncHTTPClient", package: "async-http-client"),
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "SQLiteNIO", package: "sqlite-nio"),
                .product(name: "Logging", package: "swift-log"),
            ]
        ),
        .executableTarget(name: "Stark", dependencies: ["StarkServerKit"]),
        .testTarget(name: "PlexKitTests", dependencies: ["PlexKit"]),
        .testTarget(name: "SiloKitTests", dependencies: ["SiloKit"]),
        .testTarget(
            name: "StarkServerKitTests",
            dependencies: [
                "StarkServerKit",
                .product(name: "HummingbirdTesting", package: "hummingbird"),
                .product(name: "Crypto", package: "swift-crypto"),
            ]
        ),
    ]
)
