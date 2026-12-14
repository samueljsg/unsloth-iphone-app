import SwiftUI
import UniformTypeIdentifiers

/// Seamless one-time onboarding & server configuration wizard.
/// Configures primary Reverse Proxy / Tailscale URL, optional fast LAN fallback,
/// proxy authentication headers or mTLS .p12 certificate, and Unsloth Studio credentials.
struct ServerSetupView: View {
    @Bindable var appState: AppState
    var editingProfile: ServerProfile? = nil
    var onDismiss: (() -> Void)? = nil

    @State private var profileName: String = "My Unsloth Server"
    @State private var remoteURL: String = ""
    @State private var localURL: String = ""
    @State private var preferLocalOnWiFi: Bool = true
    @State private var authMode: StudioAuthMode = .sessionJWT
    @State private var username: String = "unsloth"
    @State private var password: String = ""
    @State private var rememberPassword: Bool = true
    @State private var apiKey: String = ""
    @State private var allowSelfSignedTLS: Bool = false
    @State private var usesClientCertificate: Bool = false
    @State private var proxyHeaders: [ProxyHeaderPair] = []
    @State private var showServerEndpoints: Bool = true
    @State private var showAdvancedProxy: Bool = false
    @State private var showCertPicker: Bool = false
    @State private var p12Password: String = ""
    @State private var importedP12Data: Data?

    private var isReturningSignIn: Bool {
        editingProfile == nil && appState.activeProfile != nil
    }

    @State private var probeStatus: String?
    @State private var isProbing: Bool = false
    @State private var isSigningIn: Bool = false
    @State private var errorMessage: String?

    private var profileID: UUID {
        editingProfile?.id ?? appState.activeProfile?.id ?? UUID()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Image(systemName: "bolt.shield.fill")
                                .font(.title)
                                .foregroundStyle(UnslothTheme.emerald)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Unsloth Mobile")
                                    .font(.title2.bold())
                                Text("Connect to your remote Unsloth Studio server")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                }

                if isReturningSignIn && !showServerEndpoints {
                    Section("Saved Server") {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(profileName.isEmpty ? "Unsloth Server" : profileName)
                                    .font(.headline)
                                Text(!remoteURL.isEmpty ? remoteURL : localURL)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button("Edit Server") {
                                withAnimation { showServerEndpoints = true }
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                } else {
                    Section("Server Endpoints") {
                        TextField("Server Name", text: $profileName)
                        TextField("Remote Proxy or Tailscale URL", text: $remoteURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Optional Local LAN URL (auto-used on Wi-Fi)", text: $localURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !localURL.isEmpty {
                            Toggle("Prefer Local LAN on Home Wi-Fi", isOn: $preferLocalOnWiFi)
                        }

                        Button {
                            Task { await probeServer() }
                        } label: {
                            HStack {
                                if isProbing {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "antenna.radiowaves.left.and.right")
                                }
                                Text("Test Connection")
                                Spacer()
                                if let probeStatus {
                                    Text(probeStatus)
                                        .font(.caption)
                                        .foregroundStyle(probeStatus.hasPrefix("Connected") ? UnslothTheme.emerald : .orange)
                                }
                            }
                        }
                        .disabled(remoteURL.trimmingCharacters(in: .whitespaces).isEmpty && localURL.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                Section("Unsloth Studio Authentication") {
                    Picker("Auth Mode", selection: $authMode) {
                        ForEach(StudioAuthMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    switch authMode {
                    case .sessionJWT:
                        TextField("Username", text: $username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Password", text: $password)
                        Toggle("Remember Password in Keychain", isOn: $rememberPassword)
                    case .apiKey:
                        SecureField("sk-unsloth-...", text: $apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    case .keyless:
                        Text("Connects without credentials (for private Tailscale/LAN setups with auth disabled).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    DisclosureGroup("Reverse Proxy & TLS Settings", isExpanded: $showAdvancedProxy) {
                        Toggle("Trust Self-Signed / Homelab CA", isOn: $allowSelfSignedTLS)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Custom Proxy Headers")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Button("+ Add") {
                                    proxyHeaders.append(ProxyHeaderPair(name: "", value: ""))
                                }
                                .font(.caption.weight(.semibold))
                            }
                            Text("e.g. CF-Access-Client-Id, CF-Access-Client-Secret, or X-Proxy-Token")
                                .font(.caption2)
                                .foregroundStyle(.secondary)

                            ForEach($proxyHeaders) { $pair in
                                HStack(spacing: 8) {
                                    TextField("Header Name", text: $pair.name)
                                        .font(.caption.monospaced())
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                    TextField("Value", text: $pair.value)
                                        .font(.caption.monospaced())
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                    Button(role: .destructive) {
                                        proxyHeaders.removeAll { $0.id == pair.id }
                                    } label: {
                                        Image(systemName: "minus.circle.fill")
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }

                            HStack(spacing: 8) {
                                Button("Add Cloudflare Access Preset") {
                                    proxyHeaders.append(ProxyHeaderPair(name: "CF-Access-Client-Id", value: ""))
                                    proxyHeaders.append(ProxyHeaderPair(name: "CF-Access-Client-Secret", value: ""))
                                }
                                .font(.caption2)
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 4)

                        VStack(alignment: .leading, spacing: 6) {
                            Toggle("Use mTLS Client Certificate (.p12)", isOn: $usesClientCertificate)
                            if usesClientCertificate {
                                SecureField("Certificate Password (optional)", text: $p12Password)
                                Button {
                                    showCertPicker = true
                                } label: {
                                    Label(
                                        importedP12Data == nil ? "Import .p12 / .pfx Identity" : "Certificate Loaded (\(importedP12Data!.count) bytes)",
                                        systemImage: "key.viewfinder"
                                    )
                                }
                            }
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }

                Section {
                    Button {
                        Task { await connectAndSignIn() }
                    } label: {
                        HStack {
                            Spacer()
                            if isSigningIn {
                                ProgressView().tint(.white)
                            } else {
                                Text(isReturningSignIn ? "Sign In" : "Connect Seamlessly")
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .listRowBackground(UnslothTheme.emerald)
                    .foregroundStyle(.white)
                    .disabled(isSigningIn || (remoteURL.isEmpty && localURL.isEmpty))
                }
            }
            .navigationTitle(editingProfile != nil ? "Edit Server" : (isReturningSignIn ? "Sign In" : "Server Setup"))
            .navigationBarTitleDisplayMode(.inline)
            .dismissableKeyboard()
            .toolbar {
                if let onDismiss {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: onDismiss)
                    }
                }
            }
            .fileImporter(
                isPresented: $showCertPicker,
                allowedContentTypes: [.pkcs12, .data]
            ) { result in
                if case .success(let url) = result {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    importedP12Data = try? Data(contentsOf: url)
                }
            }
            .onAppear(perform: prefillFromExisting)
        }
    }

    private func prefillFromExisting() {
        let existing = editingProfile ?? appState.activeProfile
        guard let existing else { return }
        profileName = existing.name
        remoteURL = existing.remoteURL
        localURL = existing.localURL
        preferLocalOnWiFi = existing.preferLocalOnWiFi
        authMode = existing.authMode
        username = existing.username
        allowSelfSignedTLS = existing.allowSelfSignedTLS
        usesClientCertificate = existing.usesClientCertificate
        if let headers = KeychainStore.shared.readCodable([ProxyHeaderPair].self, forKey: existing.proxyHeadersKey) {
            proxyHeaders = headers
        }
        if let savedKey = KeychainStore.shared.readString(forKey: existing.apiKeyKey) {
            apiKey = savedKey
        }
        if let savedPassword = KeychainStore.shared.readString(forKey: existing.passwordKey) {
            password = savedPassword
            rememberPassword = true
        }
        if isReturningSignIn && (!existing.remoteURL.isEmpty || !existing.localURL.isEmpty) {
            showServerEndpoints = false
        }
    }

    private func buildDraftProfile() -> ServerProfile {
        ServerProfile(
            id: profileID,
            name: profileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Unsloth Server" : profileName,
            remoteURL: remoteURL.trimmingCharacters(in: .whitespacesAndNewlines),
            localURL: localURL.trimmingCharacters(in: .whitespacesAndNewlines),
            preferLocalOnWiFi: preferLocalOnWiFi,
            authMode: authMode,
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            allowSelfSignedTLS: allowSelfSignedTLS,
            usesClientCertificate: usesClientCertificate,
            hasCustomProxyHeaders: !proxyHeaders.isEmpty
        )
    }

    private func probeServer() async {
        isProbing = true
        errorMessage = nil
        probeStatus = nil
        defer { isProbing = false }

        let draft = buildDraftProfile()
        if !proxyHeaders.isEmpty {
            try? KeychainStore.shared.saveCodable(proxyHeaders, forKey: draft.proxyHeadersKey)
        }
        if let p12 = importedP12Data {
            try? KeychainStore.shared.saveData(p12, forKey: draft.clientCertDataKey)
            try? KeychainStore.shared.save(p12Password, forKey: draft.clientCertPassKey)
        }

        let route = await appState.connection.resolveBestRoute(for: draft)
        if let url = route.activeURL {
            let ms = appState.connection.lastLatencyMs ?? 0
            probeStatus = "Connected (\(route.label), \(ms)ms)"

            // Auto-detect default username from /api/auth/status
            let tempClient = APIClient(profile: draft)
            tempClient.setActiveBaseURL(url)
            if let authStatus = try? await tempClient.request(AuthStatusResponse.self, path: "/api/auth/status", includeAuth: false),
               let defUser = authStatus.default_username, !defUser.isEmpty, username.isEmpty {
                username = defUser
            }
        } else {
            probeStatus = "Unreachable"
            errorMessage = "Could not reach /api/health. Verify your reverse proxy URL, Tailscale status, or TLS settings."
        }
    }

    private func connectAndSignIn() async {
        isSigningIn = true
        errorMessage = nil
        defer { isSigningIn = false }

        let draft = buildDraftProfile()
        if let p12 = importedP12Data {
            try? KeychainStore.shared.saveData(p12, forKey: draft.clientCertDataKey)
            try? KeychainStore.shared.save(p12Password, forKey: draft.clientCertPassKey)
        }

        do {
            try await appState.signIn(
                profile: draft,
                username: username,
                password: password,
                rememberPassword: rememberPassword,
                apiKey: apiKey,
                proxyHeaders: proxyHeaders.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
            )
            onDismiss?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
