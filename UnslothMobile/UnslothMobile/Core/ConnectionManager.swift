import Foundation
import Network
import Observation

/// Manages automatic, invisible routing between a fast LAN/Tailscale URL and the remote reverse proxy.
/// Monitors Wi-Fi <-> Cellular transitions via NWPathMonitor and probes `/api/health`.
@Observable
@MainActor
final class ConnectionManager {
    private(set) var activeRoute: ActiveRouteKind = .unknown
    private(set) var isOnWiFi: Bool = false
    private(set) var isNetworkAvailable: Bool = true
    private(set) var lastLatencyMs: Int?
    private(set) var lastHealthCheckAt: Date?

    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.unsloth.mobile.network.monitor")
    private var currentProfile: ServerProfile?
    private var probeTask: Task<Void, Never>?

    init() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let wifi = path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
            let online = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let changed = (self.isOnWiFi != wifi) || (self.isNetworkAvailable != online)
                self.isOnWiFi = wifi
                self.isNetworkAvailable = online
                if !online {
                    self.activeRoute = .offline("No internet connection")
                } else if changed, let profile = self.currentProfile {
                    await self.resolveBestRoute(for: profile)
                }
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    deinit {
        pathMonitor.cancel()
    }

    func configure(profile: ServerProfile) {
        currentProfile = profile
        if let remote = profile.normalizedRemoteURL {
            if case .unknown = activeRoute {
                activeRoute = .remoteProxy(remote)
            }
        } else if let local = profile.normalizedLocalURL {
            if case .unknown = activeRoute {
                activeRoute = .localLAN(local)
            }
        }
    }

    /// Probes LAN (if on Wi-Fi and configured) with a fast timeout, falling back transparently to Remote Proxy.
    @discardableResult
    func resolveBestRoute(for profile: ServerProfile, client: APIClient? = nil) async -> ActiveRouteKind {
        currentProfile = profile
        probeTask?.cancel()

        guard isNetworkAvailable else {
            activeRoute = .offline("No network connection")
            return activeRoute
        }

        let localURL = profile.normalizedLocalURL
        let remoteURL = profile.normalizedRemoteURL

        // Fast-path local LAN check when on Wi-Fi
        if isOnWiFi, profile.preferLocalOnWiFi, let localURL {
            if let ms = await probeHealth(baseURL: localURL, profile: profile, timeout: 1.5) {
                lastLatencyMs = ms
                lastHealthCheckAt = Date()
                activeRoute = .localLAN(localURL)
                return activeRoute
            }
        }

        // Primary remote reverse proxy / Tailscale URL
        if let remoteURL {
            if let ms = await probeHealth(baseURL: remoteURL, profile: profile, timeout: 6.0) {
                lastLatencyMs = ms
                lastHealthCheckAt = Date()
                activeRoute = .remoteProxy(remoteURL)
                return activeRoute
            }
        }

        // Secondary fallback to local URL even if Wi-Fi flag wasn't reported (e.g., Tailscale VPN tunnel)
        if let localURL {
            if let ms = await probeHealth(baseURL: localURL, profile: profile, timeout: 4.0) {
                lastLatencyMs = ms
                lastHealthCheckAt = Date()
                activeRoute = .localLAN(localURL)
                return activeRoute
            }
        }

        activeRoute = .offline("Server unreachable")
        return activeRoute
    }

    /// Direct lightweight `/api/health` probe honoring proxy headers & TLS settings.
    func probeHealth(baseURL: URL, profile: ServerProfile, timeout: TimeInterval) async -> Int? {
        let healthURL = baseURL.appendingPathComponent("api/health")
        var request = URLRequest(url: healthURL)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalCacheData

        // Attach reverse-proxy headers if configured
        if let headers = KeychainStore.shared.readCodable([ProxyHeaderPair].self, forKey: profile.proxyHeadersKey) {
            for pair in headers where !pair.name.isEmpty {
                request.setValue(pair.value, forHTTPHeaderField: pair.name)
            }
        }

        let delegate = ProxyTLSDelegate(
            allowSelfSigned: profile.allowSelfSignedTLS,
            profileID: profile.id,
            usesClientCert: profile.usesClientCertificate
        )
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        let start = Date()
        do {
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return nil }
            // 200 OK from /api/health, or 401/403 if reverse proxy auth is in front (server is reachable)
            if (200..<300).contains(http.statusCode) {
                return max(1, Int(Date().timeIntervalSince(start) * 1000))
            }
            return nil
        } catch {
            return nil
        }
    }
}
