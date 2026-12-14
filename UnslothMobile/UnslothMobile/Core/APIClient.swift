import Foundation
import Security

/// Custom URLSessionDelegate supporting optional homelab self-signed TLS and mTLS PKCS#12 client certificates.
final class ProxyTLSDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    let allowSelfSigned: Bool
    let profileID: UUID
    let usesClientCert: Bool

    init(allowSelfSigned: Bool, profileID: UUID, usesClientCert: Bool) {
        self.allowSelfSigned = allowSelfSigned
        self.profileID = profileID
        self.usesClientCert = usesClientCert
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        let method = challenge.protectionSpace.authenticationMethod

        if method == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            if allowSelfSigned {
                return (.useCredential, URLCredential(trust: trust))
            }
            return (.performDefaultHandling, nil)
        }

        if method == NSURLAuthenticationMethodClientCertificate, usesClientCert {
            let p12Key = "profile.\(profileID.uuidString).p12Data"
            let passKey = "profile.\(profileID.uuidString).p12Password"
            if let p12Data = KeychainStore.shared.readData(forKey: p12Key) {
                let password = KeychainStore.shared.readString(forKey: passKey) ?? ""
                if let credential = Self.loadPKCS12Credential(data: p12Data, password: password) {
                    return (.useCredential, credential)
                }
            }
        }

        return (.performDefaultHandling, nil)
    }

    private static func loadPKCS12Credential(data: Data, password: String) -> URLCredential? {
        let options: [String: Any] = [kSecImportExportPassphrase as String: password]
        var rawItems: CFArray?
        let status = SecPKCS12Import(data as CFData, options as CFDictionary, &rawItems)
        guard status == errSecSuccess,
              let items = rawItems as? [[String: Any]],
              let first = items.first,
              let identityRef = first[kSecImportItemIdentity as String] else {
            return nil
        }
        let identity = identityRef as! SecIdentity
        let certChain = first[kSecImportItemCertChain as String] as? [SecCertificate]
        return URLCredential(identity: identity, certificates: certChain, persistence: .forSession)
    }
}

enum APIError: LocalizedError {
    case invalidURL(String)
    case noActiveServer
    case unauthorized(String)
    case httpError(Int, String)
    case decodingError(String)
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let path): return "Invalid URL: \(path)"
        case .noActiveServer: return "No Unsloth Studio server configured."
        case .unauthorized(let msg): return msg.isEmpty ? "Authentication expired. Please sign in again." : msg
        case .httpError(let code, let body): return "Server error (\(code)): \(body)"
        case .decodingError(let msg): return "Response decode error: \(msg)"
        case .networkError(let msg): return msg
        }
    }
}

/// Serializes JWT refresh calls so concurrent 401s only trigger a single `/api/auth/refresh`.
actor TokenRefreshCoordinator {
    private var inFlightRefresh: Task<String, Error>?

    func refresh(using operation: @escaping @Sendable () async throws -> String) async throws -> String {
        if let existing = inFlightRefresh {
            return try await existing.value
        }
        let task = Task { try await operation() }
        inFlightRefresh = task
        defer { inFlightRefresh = nil }
        return try await task.value
    }
}

/// Core async HTTP & SSE client for Unsloth Studio.
/// Transparently handles reverse-proxy headers, mTLS, long model-load timeouts, and automatic JWT refresh.
final class APIClient: @unchecked Sendable {
    private let lock = NSLock()
    private var profile: ServerProfile
    private var baseURLOverride: URL?
    private var session: URLSession
    private let refreshCoordinator = TokenRefreshCoordinator()

    var onAuthInvalidated: (@Sendable () -> Void)?

    init(profile: ServerProfile) {
        self.profile = profile
        self.session = Self.makeSession(for: profile)
    }

    func update(profile: ServerProfile, activeURL: URL? = nil) {
        lock.lock()
        let needsNewSession =
            self.profile.allowSelfSignedTLS != profile.allowSelfSignedTLS ||
            self.profile.usesClientCertificate != profile.usesClientCertificate ||
            self.profile.id != profile.id
        self.profile = profile
        self.baseURLOverride = activeURL
        if needsNewSession {
            let oldSession = self.session
            self.session = Self.makeSession(for: profile)
            oldSession.finishTasksAndInvalidate()
        }
        lock.unlock()
    }

    func setActiveBaseURL(_ url: URL?) {
        lock.lock()
        self.baseURLOverride = url
        lock.unlock()
    }

    var currentBaseURL: URL? {
        lock.lock()
        defer { lock.unlock() }
        return baseURLOverride ?? profile.normalizedRemoteURL ?? profile.normalizedLocalURL
    }

    private var currentProfile: ServerProfile {
        lock.lock()
        defer { lock.unlock() }
        return profile
    }

    private var currentSession: URLSession {
        lock.lock()
        defer { lock.unlock() }
        return session
    }

    private static func makeSession(for profile: ServerProfile) -> URLSession {
        let config = URLSessionConfiguration.default
        // Long timeouts because Unsloth Studio model loads (/api/inference/load) and exports can take minutes
        config.timeoutIntervalForRequest = 600
        config.timeoutIntervalForResource = 3600
        config.waitsForConnectivity = true
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let delegate = ProxyTLSDelegate(
            allowSelfSigned: profile.allowSelfSignedTLS,
            profileID: profile.id,
            usesClientCert: profile.usesClientCertificate
        )
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    // MARK: - Request Builder

    func buildRequest(
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        body: Data? = nil,
        contentType: String? = "application/json",
        includeAuth: Bool = true,
        timeout: TimeInterval? = nil
    ) throws -> URLRequest {
        guard let base = currentBaseURL else { throw APIError.noActiveServer }
        let cleanPath = path.hasPrefix("/") ? path : "/\(path)"
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw APIError.invalidURL(path)
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + cleanPath
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else {
            throw APIError.invalidURL(path)
        }

        var req = URLRequest(url: url)
        req.httpMethod = method
        if let timeout { req.timeoutInterval = timeout }
        if let body {
            req.httpBody = body
            if let contentType {
                req.setValue(contentType, forHTTPHeaderField: "Content-Type")
            }
        }
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let prof = currentProfile

        // 1. Reverse proxy headers (e.g., Cloudflare Access, Authentik, custom header token)
        if let headers = KeychainStore.shared.readCodable([ProxyHeaderPair].self, forKey: prof.proxyHeadersKey) {
            for pair in headers where !pair.name.isEmpty {
                req.setValue(pair.value, forHTTPHeaderField: pair.name)
            }
        }

        // 2. Unsloth Studio Authorization
        if includeAuth {
            switch prof.authMode {
            case .sessionJWT:
                if let token = KeychainStore.shared.readString(forKey: prof.accessTokenKey), !token.isEmpty {
                    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                }
            case .apiKey:
                if let key = KeychainStore.shared.readString(forKey: prof.apiKeyKey), !key.isEmpty {
                    req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
                }
            case .keyless:
                break
            }
        }

        return req
    }

    // MARK: - JSON Requests

    func request<T: Decodable>(
        _ type: T.Type,
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        body: (any Encodable)? = nil,
        includeAuth: Bool = true,
        timeout: TimeInterval? = nil
    ) async throws -> T {
        let encodedBody: Data? = try body.map { try JSONEncoder().encode(AnyEncodable($0)) }
        let data = try await rawData(
            path: path,
            method: method,
            queryItems: queryItems,
            body: encodedBody,
            contentType: encodedBody == nil ? nil : "application/json",
            includeAuth: includeAuth,
            timeout: timeout
        )
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let preview = String(data: data.prefix(400), encoding: .utf8) ?? "<binary>"
            throw APIError.decodingError("\(error.localizedDescription) — payload: \(preview)")
        }
    }

    func requestVoid(
        path: String,
        method: String = "POST",
        queryItems: [URLQueryItem] = [],
        body: (any Encodable)? = nil,
        includeAuth: Bool = true,
        timeout: TimeInterval? = nil
    ) async throws {
        let encodedBody: Data? = try body.map { try JSONEncoder().encode(AnyEncodable($0)) }
        _ = try await rawData(
            path: path,
            method: method,
            queryItems: queryItems,
            body: encodedBody,
            contentType: encodedBody == nil ? nil : "application/json",
            includeAuth: includeAuth,
            timeout: timeout
        )
    }

    func rawData(
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        body: Data? = nil,
        contentType: String? = "application/json",
        includeAuth: Bool = true,
        timeout: TimeInterval? = nil,
        allowRetryOn401: Bool = true
    ) async throws -> Data {
        let req = try buildRequest(
            path: path,
            method: method,
            queryItems: queryItems,
            body: body,
            contentType: contentType,
            includeAuth: includeAuth,
            timeout: timeout
        )

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await currentSession.data(for: req)
        } catch {
            throw APIError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.networkError("Invalid server response")
        }

        if http.statusCode == 401, includeAuth, allowRetryOn401, currentProfile.authMode == .sessionJWT {
            if (try? await refreshJWTToken()) != nil {
                return try await rawData(
                    path: path,
                    method: method,
                    queryItems: queryItems,
                    body: body,
                    contentType: contentType,
                    includeAuth: includeAuth,
                    timeout: timeout,
                    allowRetryOn401: false
                )
            } else {
                onAuthInvalidated?()
                throw APIError.unauthorized(extractErrorMessage(from: data))
            }
        }

        guard (200..<300).contains(http.statusCode) else {
            let message = extractErrorMessage(from: data)
            if http.statusCode == 401 {
                throw APIError.unauthorized(message)
            }
            throw APIError.httpError(http.statusCode, message)
        }

        // Unsloth Studio pads some long-running responses (/load, /unload) with leading spaces
        // (`_tunnel_safe_json`) to beat proxy timeouts. JSONDecoder ignores leading whitespace automatically.
        return data
    }

    // MARK: - Multipart File Upload

    func uploadMultipart<T: Decodable>(
        _ type: T.Type,
        path: String,
        fileField: String = "file",
        fileName: String,
        mimeType: String,
        fileData: Data,
        extraFields: [String: String] = [:]
    ) async throws -> T {
        let boundary = "UnslothMobile-\(UUID().uuidString)"
        var body = Data()

        for (key, value) in extraFields {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(key)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"\(fileField)\"; filename=\"\(fileName)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(fileData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        let data = try await rawData(
            path: path,
            method: "POST",
            body: body,
            contentType: "multipart/form-data; boundary=\(boundary)",
            timeout: 600
        )
        return try JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - SSE Streaming

    func streamSSE(
        path: String,
        method: String = "POST",
        queryItems: [URLQueryItem] = [],
        body: (any Encodable)? = nil
    ) async throws -> AsyncThrowingStream<SSEEvent, Error> {
        let encodedBody: Data? = try body.map { try JSONEncoder().encode(AnyEncodable($0)) }
        var req = try buildRequest(
            path: path,
            method: method,
            queryItems: queryItems,
            body: encodedBody,
            contentType: encodedBody == nil ? nil : "application/json",
            includeAuth: true,
            timeout: 600
        )
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        let (bytes, response) = try await currentSession.bytes(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw APIError.networkError("Invalid streaming response")
        }

        if http.statusCode == 401, currentProfile.authMode == .sessionJWT {
            if (try? await refreshJWTToken()) != nil {
                var retryReq = try buildRequest(
                    path: path,
                    method: method,
                    queryItems: queryItems,
                    body: encodedBody,
                    contentType: encodedBody == nil ? nil : "application/json",
                    includeAuth: true,
                    timeout: 600
                )
                retryReq.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                let (retryBytes, retryResp) = try await currentSession.bytes(for: retryReq)
                guard let retryHTTP = retryResp as? HTTPURLResponse, (200..<300).contains(retryHTTP.statusCode) else {
                    throw APIError.unauthorized("Session expired during stream")
                }
                return SSEStreamParser.events(from: retryBytes)
            }
            onAuthInvalidated?()
            throw APIError.unauthorized("Session expired")
        }

        guard (200..<300).contains(http.statusCode) else {
            var collected = Data()
            for try await byte in bytes {
                collected.append(byte)
                if collected.count > 4096 { break }
            }
            throw APIError.httpError(http.statusCode, extractErrorMessage(from: collected))
        }

        return SSEStreamParser.events(from: bytes)
    }

    // MARK: - Authenticated Media URL Helper

    /// Fetches authenticated binary assets (images, audio, video, avatars) via APIClient so proxy headers & JWT are always attached.
    func fetchBinary(path: String, queryItems: [URLQueryItem] = []) async throws -> Data {
        try await rawData(path: path, method: "GET", queryItems: queryItems, body: nil, contentType: nil)
    }

    // MARK: - Automatic JWT Refresh

    @discardableResult
    func refreshJWTToken() async throws -> String {
        let prof = currentProfile
        return try await refreshCoordinator.refresh { [self] in
            guard let refreshToken = KeychainStore.shared.readString(forKey: prof.refreshTokenKey),
                  !refreshToken.isEmpty else {
                throw APIError.unauthorized("Missing refresh token")
            }
            let payload = RefreshTokenRequest(refresh_token: refreshToken)
            let encoded = try JSONEncoder().encode(payload)
            let req = try self.buildRequest(
                path: "/api/auth/refresh",
                method: "POST",
                body: encoded,
                includeAuth: false,
                timeout: 20
            )
            let (data, response) = try await self.currentSession.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw APIError.unauthorized("Refresh token expired")
            }
            let token = try JSONDecoder().decode(TokenResponse.self, from: data)
            try KeychainStore.shared.save(token.access_token, forKey: prof.accessTokenKey)
            try KeychainStore.shared.save(token.refresh_token, forKey: prof.refreshTokenKey)
            return token.access_token
        }
    }

    private func extractErrorMessage(from data: Data) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let detail = json["detail"] as? String { return detail }
            if let detailObj = json["detail"] as? [String: Any],
               let message = detailObj["message"] as? String { return message }
            if let error = json["error"] as? String { return error }
            if let msg = json["message"] as? String { return msg }
        }
        let text = String(data: data.prefix(300), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (text?.isEmpty == false) ? text! : "Request failed"
    }
}

/// Type-erasing Encodable wrapper for generic JSON encoding.
private struct AnyEncodable: Encodable {
    private let _encode: (Encoder) throws -> Void
    init(_ wrapped: any Encodable) {
        self._encode = wrapped.encode(to:)
    }
    func encode(to encoder: Encoder) throws {
        try _encode(encoder)
    }
}
