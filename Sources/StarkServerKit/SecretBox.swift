import Crypto
import Foundation
import Logging

/// Encrypts server credentials at rest with AES-GCM.
///
/// The key comes from `STARK_SECRET_KEY` or `STARK_SECRET_KEY_FILE` (a Docker secret). If neither
/// is set, Stark generates a key in the config folder and warns, because a key stored beside the
/// database protects less: anyone with a copy of `/config` can then decrypt the tokens.
public struct SecretBox: Sendable {
    public enum Failure: Error, CustomStringConvertible {
        case invalidKey(String)
        case invalidCiphertext

        public var description: String {
            switch self {
            case .invalidKey(let detail): "Invalid Stark secret key: \(detail)"
            case .invalidCiphertext: "Stored credentials could not be decrypted. Was the secret key changed?"
            }
        }
    }

    private let key: SymmetricKey

    public init(key: SymmetricKey) {
        self.key = key
    }

    public init(base64Key: String) throws {
        guard let data = Data(base64Encoded: base64Key.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw Failure.invalidKey("not valid base64")
        }
        guard data.count == 32 else {
            throw Failure.invalidKey("expected 32 bytes, got \(data.count)")
        }
        self.key = SymmetricKey(data: data)
    }

    /// Seals a value; the result is base64 of nonce, ciphertext and tag.
    public func seal(_ plaintext: Data) throws -> String {
        let box = try AES.GCM.seal(plaintext, using: key)
        guard let combined = box.combined else { throw Failure.invalidCiphertext }
        return combined.base64EncodedString()
    }

    public func open(_ sealed: String) throws -> Data {
        guard let data = Data(base64Encoded: sealed) else { throw Failure.invalidCiphertext }
        do {
            return try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key)
        } catch {
            throw Failure.invalidCiphertext
        }
    }

    public func seal<T: Encodable>(json value: T) throws -> String {
        try seal(JSONEncoder().encode(value))
    }

    public func open<T: Decodable>(json type: T.Type, from sealed: String) throws -> T {
        try JSONDecoder().decode(type, from: open(sealed))
    }

    /// Loads the key from configuration, generating one in the config folder when none is set.
    public static func load(configuration: StarkConfiguration, logger: Logger) throws -> SecretBox {
        if let base64 = configuration.secretKeyBase64 {
            return try SecretBox(base64Key: base64)
        }
        if let file = configuration.secretKeyFile {
            let contents = try String(contentsOfFile: file, encoding: .utf8)
            return try SecretBox(base64Key: contents)
        }
        let path = configuration.generatedKeyPath
        if let existing = try? String(contentsOfFile: path, encoding: .utf8) {
            logger.warning("Using the generated secret key in \(path). Set STARK_SECRET_KEY or STARK_SECRET_KEY_FILE to keep it out of the config folder.")
            return try SecretBox(base64Key: existing)
        }
        let key = SymmetricKey(size: .bits256)
        let base64 = key.withUnsafeBytes { Data($0).base64EncodedString() }
        guard FileManager.default.createFile(
            atPath: path,
            contents: Data((base64 + "\n").utf8),
            attributes: [.posixPermissions: 0o600]
        ) else {
            throw Failure.invalidKey("could not write \(path); is the config folder writable?")
        }
        logger.warning("Generated a new secret key in \(path). Move it to STARK_SECRET_KEY or a Docker secret for better protection.")
        return SecretBox(key: key)
    }
}

enum RandomToken {
    /// URL-safe random token of `bytes` random bytes.
    static func make(bytes: Int = 32) -> String {
        var generator = SystemRandomNumberGenerator()
        let data = Data((0..<bytes).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Hex SHA-256, used to store session ids so a database copy cannot be replayed as cookies.
    static func sha256Hex(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Constant-time comparison of two strings.
    static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8), b = Array(rhs.utf8)
        var difference = UInt8(a.count == b.count ? 0 : 1)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            difference |= x ^ y
        }
        return difference == 0
    }
}
