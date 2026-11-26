import Darwin
import Foundation

public enum NetworkInterfaceResolver {
    public struct ResolvedAddress: Sendable, Equatable {
        public let ipAddress: String
        public let interfaceName: String
    }

    public static func localIPv4Address() -> ResolvedAddress {
        var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPointer) == 0, let firstAddr = ifaddrPointer else {
            return ResolvedAddress(ipAddress: "127.0.0.1", interfaceName: "lo0")
        }
        defer { freeifaddrs(ifaddrPointer) }

        var candidates: [ResolvedAddress] = []
        var pointer: UnsafeMutablePointer<ifaddrs>? = firstAddr

        while let current = pointer {
            defer { pointer = current.pointee.ifa_next }

            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUp, isRunning, !isLoopback else { continue }

            guard let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else {
                continue
            }

            let name = String(cString: current.pointee.ifa_name)
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard result == 0 else { continue }

            let utf8Bytes = hostname.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
            let rawIP = String(decoding: utf8Bytes, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard isValidIPv4(rawIP), !rawIP.hasPrefix("169.254.") else { continue }
            candidates.append(ResolvedAddress(ipAddress: rawIP, interfaceName: name))
        }

        if let en0 = candidates.first(where: { $0.interfaceName == "en0" }) {
            return en0
        }
        if let otherEn = candidates.first(where: { $0.interfaceName.hasPrefix("en") }) {
            return otherEn
        }
        if let fallback = candidates.first {
            return fallback
        }
        return ResolvedAddress(ipAddress: "127.0.0.1", interfaceName: "lo0")
    }

    private static func isValidIPv4(_ ip: String) -> Bool {
        let parts = ip.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            guard let value = Int(part), value >= 0, value <= 255 else { return false }
            return part.allSatisfy(\.isASCII) && part.allSatisfy(\.isNumber)
        }
    }
}
