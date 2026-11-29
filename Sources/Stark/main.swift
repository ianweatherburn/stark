import Foundation
import Hummingbird
import Logging
import StarkServerKit

// `Stark healthcheck` asks the running server for /api/health, so the Docker image needs no curl.
if CommandLine.arguments.dropFirst().first == "healthcheck" {
    let configuration = StarkConfiguration.fromEnvironment()
    exit(await HealthCheck.run(port: configuration.port) ? 0 : 1)
}

var logger = Logger(label: "stark")
logger.logLevel = ProcessInfo.processInfo.environment["STARK_LOG_LEVEL"].flatMap(Logger.Level.init(rawValue:)) ?? .info
let configuration = StarkConfiguration.fromEnvironment()
do {
    let app = try await StarkApplication.build(configuration: configuration, logger: logger)
    try await app.runService()
} catch let error as StartupError {
    logger.critical("\(error.description)")
    exit(1)
} catch {
    logger.critical("Stark stopped: \(String(describing: error))")
    exit(1)
}
