import Foundation
import Darwin

struct MagpieEndpointInfo: Equatable {
    let lanIP: String?
    let port: Int
    let apiKey: String
    let isGatewayDetected: Bool

    /// Primary display & request URL following current LAN IP (falls back to 127.0.0.1 when offline)
    var dynamicBaseURL: String {
        let host = lanIP ?? "127.0.0.1"
        return "http://\(host):\(port)/v1"
    }

    var loopbackFallbackBaseURL: String {
        return "http://127.0.0.1:\(port)/v1"
    }
}

enum MagpieDiscovery {
    static let defaultPort = 3425
    static let defaultModel = "auto/hy4flash-free"

    static func resolve() -> MagpieEndpointInfo {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let magpieDir = home.appendingPathComponent(".config/magpie", isDirectory: true)

        let (port, gatewayFound) = readGatewayPort(in: magpieDir)
        let secret = readCallerSecret(in: magpieDir) ?? "magpie"
        let lanIP = currentPrimaryLANIPv4()

        return MagpieEndpointInfo(
            lanIP: lanIP,
            port: port,
            apiKey: secret,
            isGatewayDetected: gatewayFound
        )
    }

    private static func readGatewayPort(in dir: URL) -> (Int, Bool) {
        let gatewayURL = dir.appendingPathComponent("gateway.json")
        guard let data = try? Data(contentsOf: gatewayURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let addr = json["addr"] as? String else {
            return (defaultPort, false)
        }
        // addr format e.g. "[::]:3425" or "0.0.0.0:3425" or "127.0.0.1:3425"
        if let colonIdx = addr.lastIndex(of: ":"),
           let parsedPort = Int(addr[addr.index(after: colonIdx)...]),
           parsedPort > 0 && parsedPort <= 65535 {
            return (parsedPort, true)
        }
        return (defaultPort, true)
    }

    private static func readCallerSecret(in dir: URL) -> String? {
        let keysURL = dir.appendingPathComponent("caller-keys.json")
        guard let data = try? Data(contentsOf: keysURL),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return nil
        }
        if let lanEntry = arr.first(where: { ($0["lan"] as? Bool) == true }),
           let secret = lanEntry["secret"] as? String,
           !secret.isEmpty {
            return secret
        }
        if let firstSecret = arr.first?["secret"] as? String,
           !firstSecret.isEmpty {
            return firstSecret
        }
        return nil
    }

    /// Dynamically detects the active physical LAN IPv4 address (e.g. en0 Wi-Fi / en1 Ethernet),
    /// skipping loopback (127.*), link-local (169.254.*), and TUN/Fake-IP proxy interfaces (utun*, 198.18.*).
    static func currentPrimaryLANIPv4() -> String? {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else {
            return nil
        }
        defer { freeifaddrs(ifaddrPtr) }

        var preferredEn0: String?
        var fallbackPhysical: String?

        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = cursor {
            let interface = current.pointee
            cursor = interface.ifa_next

            let flags = Int32(interface.ifa_flags)
            guard (flags & IFF_UP) != 0,
                  (flags & IFF_RUNNING) != 0,
                  (flags & IFF_LOOPBACK) == 0,
                  let addr = interface.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) else {
                continue
            }

            let name = String(cString: interface.ifa_name)
            // Skip VPN / proxy virtual tunnels & bridge interfaces
            if name.hasPrefix("utun") || name.hasPrefix("tun") || name.hasPrefix("tap") ||
               name.hasPrefix("ipsec") || name.hasPrefix("ppp") || name.hasPrefix("awdl") ||
               name.hasPrefix("llw") || name.hasPrefix("bridge") || name.hasPrefix("lo") {
                continue
            }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let res = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard res == 0 else { continue }
            let ip = String(cString: hostname)

            // Skip loopback, link-local, and Clash/Surge benchmark Fake-IP subnet (198.18.0.0/15)
            if ip.hasPrefix("127.") || ip.hasPrefix("169.254.") ||
               ip.hasPrefix("198.18.") || ip.hasPrefix("198.19.") {
                continue
            }

            if name == "en0" {
                preferredEn0 = ip
                break
            } else if name.hasPrefix("en") && fallbackPhysical == nil {
                fallbackPhysical = ip
            }
        }

        return preferredEn0 ?? fallbackPhysical
    }
}
