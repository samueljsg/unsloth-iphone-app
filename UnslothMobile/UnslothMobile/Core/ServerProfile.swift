import Foundation

/// Authentication mode used to talk to Unsloth Studio itself.
enum StudioAuthMode: String, Codable, CaseIterable, Identifiable {
    case sessionJWT = "jwt"
    case apiKey = "api_key"
    case keyless = "keyless"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .sessionJWT: return "Account Login (JWT)"
        case .apiKey: return "Unsloth API Key"
        case .keyless: return "No Auth (Private LAN / Tailscale)"
        }
    }
}

/// Optional extra reverse-proxy headers (e.g., Cloudflare Access, Authentik, custom proxy token).
struct ProxyHeaderPair: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var value: String
}

/// A saved connection profile for an Unsloth Studio server.
/// Supports dual endpoints (Primary Reverse Proxy / Tailscale + optional Local LAN)
/// so the app switches transparently between home Wi-Fi and cellular.
struct ServerProfile: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String = "My Unsloth Server"
    /// Remote URL via reverse proxy or Tailscale HTTPS (e.g. https://unsloth.yourdomain.com)
    var remoteURL: String = ""
    /// Optional fast LAN/Tailscale URL used automatically when reachable on Wi-Fi
    var localURL: String = ""
    var preferLocalOnWiFi: Bool = true
    var authMode: StudioAuthMode = .sessionJWT
    var username: String = "unsloth"
    /// Allow private/self-signed TLS certificates (for homelab reverse proxies)
    var allowSelfSignedTLS: Bool = false
    /// Whether an mTLS PKCS#12 client identity is stored in Keychain for this profile
    var usesClientCertificate: Bool = false
    /// Cloudflare Access / Reverse Proxy extra headers stored in Keychain under profile key
    var hasCustomProxyHeaders: Bool = false

    var normalizedRemoteURL: URL? {
        Self.normalizeURL(remoteURL)
    }

    var normalizedLocalURL: URL? {
        Self.normalizeURL(localURL)
    }

    static func normalizeURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme: String
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            withScheme = trimmed
        } else {
            withScheme = "https://\(trimmed)"
        }
        let cleaned = withScheme.hasSuffix("/") ? String(withScheme.dropLast()) : withScheme
        return URL(string: cleaned)
    }

    // Keychain key helpers scoped to profile ID
    var accessTokenKey: String { "profile.\(id.uuidString).accessToken" }
    var refreshTokenKey: String { "profile.\(id.uuidString).refreshToken" }
    var passwordKey: String { "profile.\(id.uuidString).password" }
    var apiKeyKey: String { "profile.\(id.uuidString).apiKey" }
    var proxyHeadersKey: String { "profile.\(id.uuidString).proxyHeaders" }
    var clientCertDataKey: String { "profile.\(id.uuidString).p12Data" }
    var clientCertPassKey: String { "profile.\(id.uuidString).p12Password" }
}

/// Live route indicator shown unobtrusively in settings/diagnostics.
enum ActiveRouteKind: Equatable {
    case unknown
    case localLAN(URL)
    case remoteProxy(URL)
    case offline(String)

    var label: String {
        switch self {
        case .unknown: return "Connecting…"
        case .localLAN: return "Local LAN"
        case .remoteProxy: return "Remote Proxy"
        case .offline: return "Offline"
        }
    }

    var isConnected: Bool {
        switch self {
        case .localLAN, .remoteProxy: return true
        case .unknown, .offline: return false
        }
    }

    var activeURL: URL? {
        switch self {
        case .localLAN(let url), .remoteProxy(let url): return url
        case .unknown, .offline: return nil
        }
    }
}
