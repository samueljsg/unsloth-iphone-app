import Foundation
import Observation
import SwiftUI

enum MainTab: Hashable {
    case chat
    case models
    case studio
    case train
    case server
}

/// Global application coordinator holding saved server profiles, seamless connection state,
/// active authenticated APIClient, currently loaded model, and background job status.
@Observable
@MainActor
final class AppState {
    // Profiles & persistence
    private static let profilesDefaultsKey = "unsloth.server.profiles.v1"
    private static let activeProfileIDKey = "unsloth.server.activeProfileId.v1"
    private static let biometricLockKey = "unsloth.security.biometricLock.v1"

    var profiles: [ServerProfile] = []
    var activeProfileID: UUID?
    var requireBiometricLock: Bool = false {
        didSet { UserDefaults.standard.set(requireBiometricLock, forKey: Self.biometricLockKey) }
    }
    var isUnlocked: Bool = true
    var selectedTab: MainTab = .chat

    // Connection & auth
    let connection = ConnectionManager()
    var apiClient: APIClient?
    var isAuthenticated: Bool = false
    var isConnecting: Bool = false
    var connectionBannerMessage: String?
    var currentUserIdentity: AuthIdentityResponse?
    var mustChangePassword: Bool = false

    // Global live status shared across tabs
    var inferenceStatus: InferenceStatusResponse?
    var loadedModels: [LoadedModelEntry] = []
    var trainingStatus: TrainingStatusResponse?
    var systemInfo: SystemInfoResponse?
    var activeChatThreadID: String?

    private var lastTrainingPhase: String = "idle"
    private var heartbeatTask: Task<Void, Never>?
    private var didEnterBackground: Bool = false

    var activeProfile: ServerProfile? {
        guard let id = activeProfileID else { return profiles.first }
        return profiles.first(where: { $0.id == id }) ?? profiles.first
    }

    var activeModelName: String {
        inferenceStatus?.active_model
            ?? inferenceStatus?.model_identifier
            ?? inferenceStatus?.loaded?.first
            ?? loadedModels.first?.displayName
            ?? "No Model Loaded"
    }

    init() {
        requireBiometricLock = UserDefaults.standard.bool(forKey: Self.biometricLockKey)
        isUnlocked = !requireBiometricLock
        loadProfiles()
        if let profile = activeProfile {
            attachProfile(profile)
            // Optimistically restore saved session so the app opens directly into ContentView
            isAuthenticated = hasStoredCredentials(for: profile)
        }
    }

    func hasStoredCredentials(for profile: ServerProfile) -> Bool {
        switch profile.authMode {
        case .keyless:
            return true
        case .apiKey:
            return !(KeychainStore.shared.readString(forKey: profile.apiKeyKey) ?? "").isEmpty
        case .sessionJWT:
            let hasAccess = !(KeychainStore.shared.readString(forKey: profile.accessTokenKey) ?? "").isEmpty
            let hasRefresh = !(KeychainStore.shared.readString(forKey: profile.refreshTokenKey) ?? "").isEmpty
            let hasPassword = !(KeychainStore.shared.readString(forKey: profile.passwordKey) ?? "").isEmpty
            return hasAccess || hasRefresh || hasPassword
        }
    }

    // MARK: - Profile Persistence

    private func loadProfiles() {
        if let data = UserDefaults.standard.data(forKey: Self.profilesDefaultsKey),
           let decoded = try? JSONDecoder().decode([ServerProfile].self, from: data) {
            profiles = decoded
        }
        if let idStr = UserDefaults.standard.string(forKey: Self.activeProfileIDKey),
           let uuid = UUID(uuidString: idStr) {
            activeProfileID = uuid
        } else {
            activeProfileID = profiles.first?.id
        }
    }

    func saveProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: Self.profilesDefaultsKey)
        }
        if let id = activeProfileID {
            UserDefaults.standard.set(id.uuidString, forKey: Self.activeProfileIDKey)
        }
    }

    func upsertProfile(_ profile: ServerProfile, makeActive: Bool = true) {
        if let idx = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[idx] = profile
        } else {
            profiles.append(profile)
        }
        if makeActive {
            activeProfileID = profile.id
        }
        saveProfiles()
        if makeActive {
            attachProfile(profile)
        }
    }

    func deleteProfile(_ profile: ServerProfile) {
        KeychainStore.shared.delete(forKey: profile.accessTokenKey)
        KeychainStore.shared.delete(forKey: profile.refreshTokenKey)
        KeychainStore.shared.delete(forKey: profile.passwordKey)
        KeychainStore.shared.delete(forKey: profile.apiKeyKey)
        KeychainStore.shared.delete(forKey: profile.proxyHeadersKey)
        KeychainStore.shared.delete(forKey: profile.clientCertDataKey)
        KeychainStore.shared.delete(forKey: profile.clientCertPassKey)
        profiles.removeAll { $0.id == profile.id }
        if activeProfileID == profile.id {
            activeProfileID = profiles.first?.id
        }
        saveProfiles()
        if let next = activeProfile {
            attachProfile(next)
        } else {
            apiClient = nil
            isAuthenticated = false
        }
    }

    func switchProfile(to profile: ServerProfile) async {
        activeProfileID = profile.id
        saveProfiles()
        attachProfile(profile)
        await reconnectAndBootstrap()
    }

    private func attachProfile(_ profile: ServerProfile) {
        connection.configure(profile: profile)
        let client = APIClient(profile: profile)
        client.onAuthInvalidated = { [weak self] in
            Task { @MainActor [weak self] in
                self?.isAuthenticated = false
            }
        }
        apiClient = client
    }

    // MARK: - Seamless Connect, Login & Heartbeat

    func reconnectAndBootstrap() async {
        guard let profile = activeProfile else {
            isAuthenticated = false
            return
        }
        isConnecting = true
        defer { isConnecting = false }

        if apiClient == nil {
            attachProfile(profile)
        }
        guard let client = apiClient else { return }

        let route = await connection.resolveBestRoute(for: profile, client: client)
        client.update(profile: profile, activeURL: route.activeURL)

        guard route.isConnected else {
            connectionBannerMessage = "Reconnecting to \(profile.name)…"
            return
        }
        connectionBannerMessage = nil

        // Validate credentials silently (only sign out on a confirmed 401 unauthorized)
        switch profile.authMode {
        case .keyless:
            isAuthenticated = true
        case .apiKey:
            let hasKey = !(KeychainStore.shared.readString(forKey: profile.apiKeyKey) ?? "").isEmpty
            isAuthenticated = hasKey
        case .sessionJWT:
            let hasAccess = !(KeychainStore.shared.readString(forKey: profile.accessTokenKey) ?? "").isEmpty
            let hasRefresh = !(KeychainStore.shared.readString(forKey: profile.refreshTokenKey) ?? "").isEmpty
            let hasPassword = !(KeychainStore.shared.readString(forKey: profile.passwordKey) ?? "").isEmpty

            guard hasAccess || hasRefresh || hasPassword else {
                isAuthenticated = false
                break
            }

            if !hasAccess {
                do {
                    _ = try await client.refreshJWTToken()
                } catch APIError.unauthorized {
                    isAuthenticated = false
                    break
                } catch {
                    // Keep existing session state on transient network error
                    connectionBannerMessage = "Reconnecting to \(profile.name)…"
                    return
                }
            }

            do {
                let status = try await client.request(InferenceStatusResponse.self, path: "/api/inference/status")
                inferenceStatus = status
                isAuthenticated = true
            } catch APIError.unauthorized {
                // APIClient already attempted refresh + Keychain silent re-login; credentials are invalid
                isAuthenticated = false
            } catch {
                // Keep user in app on transient errors instead of forcing re-login
                isAuthenticated = true
            }
        }

        if isAuthenticated {
            await refreshGlobalStatus()
            startHeartbeat()
        }
    }

    func signIn(
        profile: ServerProfile,
        username: String,
        password: String?,
        rememberPassword: Bool = true,
        apiKey: String?,
        proxyHeaders: [ProxyHeaderPair]
    ) async throws {
        var updated = profile
        updated.username = username
        updated.hasCustomProxyHeaders = !proxyHeaders.isEmpty

        if !proxyHeaders.isEmpty {
            try KeychainStore.shared.saveCodable(proxyHeaders, forKey: updated.proxyHeadersKey)
        } else {
            KeychainStore.shared.delete(forKey: updated.proxyHeadersKey)
        }

        if updated.authMode == .apiKey, let apiKey, !apiKey.isEmpty {
            try KeychainStore.shared.save(apiKey, forKey: updated.apiKeyKey)
        }

        upsertProfile(updated, makeActive: true)
        guard let client = apiClient else { throw APIError.noActiveServer }

        let route = await connection.resolveBestRoute(for: updated, client: client)
        guard let activeURL = route.activeURL else {
            throw APIError.networkError("Could not reach server. Check URL, Tailscale, or reverse proxy settings.")
        }
        client.update(profile: updated, activeURL: activeURL)

        switch updated.authMode {
        case .sessionJWT:
            let token = try await client.request(
                TokenResponse.self,
                path: "/api/auth/login",
                method: "POST",
                body: AuthLoginRequest(username: username, password: password ?? ""),
                includeAuth: false
            )
            try KeychainStore.shared.save(token.access_token, forKey: updated.accessTokenKey)
            try KeychainStore.shared.save(token.refresh_token, forKey: updated.refreshTokenKey)
            if rememberPassword, let password, !password.isEmpty {
                try KeychainStore.shared.save(password, forKey: updated.passwordKey)
            } else if !rememberPassword {
                KeychainStore.shared.delete(forKey: updated.passwordKey)
            }
            mustChangePassword = token.must_change_password ?? false
            currentUserIdentity = AuthIdentityResponse(username: username, account_id: token.account_id, role: nil, display_name: username)
            isAuthenticated = true

        case .apiKey:
            // Verify API key against /api/inference/status
            _ = try await client.request(InferenceStatusResponse.self, path: "/api/inference/status")
            isAuthenticated = true

        case .keyless:
            _ = try await client.request(InferenceStatusResponse.self, path: "/api/inference/status")
            isAuthenticated = true
        }

        await NotificationManager.shared.requestPermissionIfNeeded()
        await refreshGlobalStatus()
        startHeartbeat()
    }

    func signOut() async {
        heartbeatTask?.cancel()
        if let client = apiClient, let profile = activeProfile {
            if profile.authMode == .sessionJWT {
                try? await client.requestVoid(path: "/api/auth/logout", method: "POST")
                KeychainStore.shared.delete(forKey: profile.accessTokenKey)
                KeychainStore.shared.delete(forKey: profile.refreshTokenKey)
                KeychainStore.shared.delete(forKey: profile.passwordKey)
            }
        }
        isAuthenticated = false
        currentUserIdentity = nil
    }

    func refreshGlobalStatus() async {
        guard let client = apiClient, isAuthenticated else { return }

        async let infTask: InferenceStatusResponse? = try? client.request(InferenceStatusResponse.self, path: "/api/inference/status")
        async let loadedTask: LoadedModelsResponse? = try? client.request(LoadedModelsResponse.self, path: "/api/inference/loaded-models")
        async let trainTask: TrainingStatusResponse? = try? client.request(TrainingStatusResponse.self, path: "/api/train/status")
        async let sysTask: SystemInfoResponse? = try? client.request(SystemInfoResponse.self, path: "/api/system")

        let (inf, loaded, train, sys) = await (infTask, loadedTask, trainTask, sysTask)
        if let inf { inferenceStatus = inf }
        if let loaded { loadedModels = loaded.allModels }
        if let sys { systemInfo = sys }

        if let train {
            // Fire local notification if training just completed or errored
            if lastTrainingPhase == "training" && (train.phase == "completed" || train.phase == "error") {
                NotificationManager.shared.notify(
                    title: train.phase == "completed" ? "Fine-Tuning Complete" : "Fine-Tuning Stopped with Error",
                    body: train.message ?? train.error ?? "Check Unsloth Mobile for results."
                )
            }
            lastTrainingPhase = train.phase
            trainingStatus = train
        }
    }

    private func startHeartbeat() {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(12))
                guard let self, !Task.isCancelled, self.isAuthenticated else { continue }
                await self.refreshGlobalStatus()
            }
        }
    }

    func handleEnterBackground() {
        didEnterBackground = true
        if requireBiometricLock {
            isUnlocked = false
        }
    }

    func handleReturnToForeground() async {
        guard didEnterBackground else { return }
        didEnterBackground = false
        guard activeProfile != nil else { return }
        await reconnectAndBootstrap()
    }
}
