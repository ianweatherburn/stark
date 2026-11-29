import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// An IPv4 or IPv6 network in CIDR form, such as `192.168.0.0/24`.
public struct IPNetwork: Sendable, Hashable, CustomStringConvertible {
    let bytes: [UInt8]
    let prefixLength: Int

    /// `192.168.0.0/24`, `fd00::/64`, or a single address (a /32 or /128).
    public init?(_ text: String) {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: "/", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let address = IPNetwork.parse(String(parts[0])) else { return nil }
        let maximum = address.count * 8
        var length = maximum
        if parts.count == 2 {
            // Anything wider than a /8 (IPv4) or /16 (IPv6) is far more than a home network.
            guard let value = Int(parts[1]), ((maximum == 32 ? 8 : 16)...maximum).contains(value) else { return nil }
            length = value
        }
        self.bytes = IPNetwork.masked(address, length)
        self.prefixLength = length
    }

    public func contains(_ address: String) -> Bool {
        guard var candidate = IPNetwork.parse(address) else { return false }
        // An IPv4 client on a dual-stack socket shows up as ::ffff:a.b.c.d.
        if candidate.count == 16, bytes.count == 4, candidate[0..<10].allSatisfy({ $0 == 0 }), candidate[10] == 0xff, candidate[11] == 0xff {
            candidate = Array(candidate[12...])
        }
        guard candidate.count == bytes.count else { return false }
        return IPNetwork.masked(candidate, prefixLength) == bytes
    }

    public var description: String {
        let length = bytes.count == 4 ? INET_ADDRSTRLEN : INET6_ADDRSTRLEN
        var buffer = [CChar](repeating: 0, count: Int(length))
        let family = bytes.count == 4 ? AF_INET : AF_INET6
        _ = bytes.withUnsafeBytes { inet_ntop(family, $0.baseAddress, &buffer, socklen_t(length)) }
        let text = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return "\(text)/\(prefixLength)"
    }

    static func parse(_ text: String) -> [UInt8]? {
        // Drop an IPv6 zone such as %eth0.
        let text = text.split(separator: "%", maxSplits: 1).first.map(String.init) ?? text
        var v4 = in_addr()
        if inet_pton(AF_INET, text, &v4) == 1 {
            return withUnsafeBytes(of: &v4) { Array($0) }
        }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, text, &v6) == 1 {
            return withUnsafeBytes(of: &v6) { Array($0) }
        }
        return nil
    }

    static func masked(_ address: [UInt8], _ length: Int) -> [UInt8] {
        address.enumerated().map { index, byte in
            let bits = max(0, min(8, length - index * 8))
            return bits == 8 ? byte : byte & UInt8(truncatingIfNeeded: 0xff << (8 - bits))
        }
    }
}

/// Sign-in-free access for devices on networks the owner lists in `STARK_LOCAL_NETWORKS`.
public struct LocalNetworkAccess: Sendable {
    public let networks: [IPNetwork]

    public init(networks: [IPNetwork]) {
        self.networks = networks
    }

    public var isEnabled: Bool { !networks.isEmpty }

    /// Headers a reverse proxy adds. A request carrying any of them came through a proxy, so its
    /// socket address is the proxy's, not the viewer's, and it never gets local access.
    static let proxyHeaders = ["forwarded", "x-forwarded-for", "x-real-ip", "x-forwarded-host", "cf-connecting-ip", "true-client-ip"]

    /// True when the request comes straight from an address on a listed network.
    public func allows(address: String?, headerNames: [String]) -> Bool {
        guard isEnabled, let address else { return false }
        let names = Set(headerNames.map { $0.lowercased() })
        if Self.proxyHeaders.contains(where: names.contains) { return false }
        return networks.contains { $0.contains(address) }
    }

    /// Parses a comma or space separated list. Returns the networks and the entries it couldn't read.
    public static func parse(_ text: String?) -> (networks: [IPNetwork], invalid: [String]) {
        guard let text else { return ([], []) }
        var networks: [IPNetwork] = []
        var invalid: [String] = []
        for entry in text.split(whereSeparator: { $0 == "," || $0 == " " || $0 == ";" }) where !entry.isEmpty {
            if let network = IPNetwork(String(entry)) { networks.append(network) } else { invalid.append(String(entry)) }
        }
        return (networks, invalid)
    }
}
