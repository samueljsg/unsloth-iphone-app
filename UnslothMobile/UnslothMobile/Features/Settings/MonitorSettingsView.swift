import SwiftUI
import UIKit

struct MonitorSettingsView: View {
    @Bindable var appState: AppState

    @State private var liveStats: SystemLiveResponse?
    @State private var apiKeys: [ApiKeyItem] = []
    @State private var hfTokenStatus: HFTokenStatusResponse?
    @State private var caches: [CacheEntryInfo] = []

    @State private var showAddServer = false
    @State private var editingProfile: ServerProfile?
    @State private var showCreateKeySheet = false
    @State private var newKeyName = ""
    @State private var newKeyAccess = "full"
    @State private var newlyCreatedSecret: String?
    @State private var showHFTokenSheet = false
    @State private var hfTokenInput = ""
    @State private var livePollTask: Task<Void, Never>?
    @State private var liveEndpointSupported: Bool = true

    var body: some View {
        NavigationStack {
            List {
                // Live Connection & Route Section
                Section("Active Connection") {
                    if let profile = appState.activeProfile {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(profile.name).font(.headline)
                                Text(appState.connection.activeRoute.activeURL?.absoluteString ?? profile.remoteURL)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            StatusPill(
                                text: routeBadgeText,
                                color: appState.connection.activeRoute.isConnected ? UnslothTheme.emerald : .orange
                            )
                        }

                        Button {
                            editingProfile = profile
                        } label: {
                            Label("Edit Server & Proxy Settings", systemImage: "slider.horizontal.3")
                        }

                        NavigationLink {
                            ProxyDiagnosticsView(appState: appState)
                        } label: {
                            Label("Reverse Proxy & Route Diagnostics", systemImage: "waveform.path.ecg")
                        }

                        NavigationLink {
                            DebugConsoleView(appState: appState)
                        } label: {
                            Label("Debug Console & API Inspector", systemImage: "ladybug.fill")
                        }
                    }

                    if appState.profiles.count > 1 {
                        Menu {
                            ForEach(appState.profiles) { prof in
                                Button {
                                    Task { await appState.switchProfile(to: prof) }
                                } label: {
                                    Label(prof.name, systemImage: prof.id == appState.activeProfileID ? "checkmark" : "server.rack")
                                }
                            }
                        } label: {
                            Label("Switch Server Profile", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }

                    Button {
                        showAddServer = true
                    } label: {
                        Label("Add Another Server", systemImage: "plus.circle")
                    }
                }

                // Live GPU & System Telemetry
                Section("Server Hardware Telemetry") {
                    if let sys = appState.systemInfo {
                        let resolvedGPUs = sys.resolvedGPUs
                        if !resolvedGPUs.isEmpty {
                            ForEach(resolvedGPUs) { gpu in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(gpu.name ?? "GPU \(gpu.id)")
                                            .font(.subheadline.weight(.semibold))
                                        Spacer()
                                        if let temp = gpu.temperature_c {
                                            Text("\(Int(temp))°C")
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(temp > 80 ? .orange : .secondary)
                                        }
                                    }
                                    ProgressView(value: gpu.memoryFraction)
                                        .tint(UnslothTheme.emerald)
                                    HStack {
                                        Text(String(format: "VRAM %.1f / %.1f GB", gpu.usedGB, gpu.totalGB))
                                        Spacer()
                                        if let util = gpu.resolvedUtilization {
                                            Text("Util \(Int(util))%")
                                        }
                                        if let pwr = gpu.power_draw_w {
                                            Text("\(Int(pwr))W")
                                        }
                                    }
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 3)
                            }
                        } else if let gpuName = sys.gpu_name {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(gpuName).font(.subheadline.weight(.semibold))
                                if let used = sys.vram_used_gb, let total = sys.vram_total_gb, total > 0 {
                                    ProgressView(value: min(1.0, used / total)).tint(UnslothTheme.emerald)
                                    Text(String(format: "VRAM %.1f / %.1f GB", used, total))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        if let cpu = sys.resolvedCPUPercent {
                            LabeledContent("CPU Usage", value: String(format: "%.1f%%", cpu))
                        }
                        if let ramUsed = sys.resolvedRAMUsedGB, let ramTotal = sys.resolvedRAMTotalGB {
                            LabeledContent("System RAM", value: String(format: "%.1f / %.1f GB", ramUsed, ramTotal))
                        }
                        if let backend = sys.resolvedBackend {
                            LabeledContent("Backend", value: backend.uppercased())
                        }
                        if let temp = liveStats?.cpu?.temperature_c {
                            LabeledContent("CPU Temp", value: String(format: "%.0f°C", temp))
                        }
                        if let net = liveStats?.network {
                            let down = ByteCountFormatter.string(fromByteCount: Int64(net.recv_bytes_per_s ?? 0), countStyle: .file)
                            let up = ByteCountFormatter.string(fromByteCount: Int64(net.sent_bytes_per_s ?? 0), countStyle: .file)
                            LabeledContent("Network I/O", value: "↓ \(down)/s  ↑ \(up)/s")
                        }
                        if let ver = sys.unsloth_version {
                            LabeledContent("Unsloth Version", value: ver)
                        }
                    } else {
                        Text("Loading telemetry…").foregroundStyle(.secondary)
                    }
                }

                // Studio Automation & Integrations
                Section("Studio Tools & Integrations") {
                    NavigationLink {
                        AutomationToolsView(appState: appState)
                    } label: {
                        Label("MCP Servers, Skills, Prompts & Tasks", systemImage: "puzzlepiece.extension.fill")
                    }
                }

                // API Keys
                Section {
                    if apiKeys.isEmpty {
                        Text("No API keys found.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(apiKeys) { key in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(key.name).font(.subheadline.weight(.medium))
                                    Text("sk-unsloth-\(key.key_prefix)… · \(key.access ?? "full")")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                StatusPill(text: key.is_active ? "Active" : "Revoked", color: key.is_active ? UnslothTheme.emerald : .secondary)
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    Task { await revokeAPIKey(key.id) }
                                } label: {
                                    Label("Revoke", systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("Unsloth API Keys")
                        Spacer()
                        Button("+ Mint Key") { showCreateKeySheet = true }
                            .font(.caption)
                    }
                }

                // Hugging Face & Storage Caches
                Section("Hugging Face & Server Caches") {
                    HStack {
                        Label("Hugging Face Token", systemImage: "key.fill")
                        Spacer()
                        Text(hfTokenStatus?.configured == true || hfTokenStatus?.has_token == true
                             ? (hfTokenStatus?.username ?? "Configured")
                             : "Not Set")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { showHFTokenSheet = true }

                    ForEach(caches) { cache in
                        HStack {
                            Text(cache.label ?? cache.key)
                                .font(.subheadline)
                            Spacer()
                            Text(cache.formattedSize)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !caches.isEmpty {
                        Button(role: .destructive) {
                            Task { await purgeCaches() }
                        } label: {
                            Label("Purge Temporary Server Caches", systemImage: "trash")
                        }
                    }
                }

                // Device Security & Session
                Section("iPhone Security & Session") {
                    Toggle("Require Face ID / Passcode", isOn: $appState.requireBiometricLock)

                    if let identity = appState.currentUserIdentity?.username ?? appState.activeProfile?.username, !identity.isEmpty {
                        LabeledContent("Signed in as", value: identity)
                    }

                    Button(role: .destructive) {
                        Task { await appState.signOut() }
                    } label: {
                        Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
            .navigationTitle("Server")
            .dismissableKeyboard()
            .refreshable { await refreshAll() }
            .task {
                await refreshAll()
                startLivePolling()
            }
            .onDisappear {
                livePollTask?.cancel()
            }
            .sheet(isPresented: $showAddServer) {
                ServerSetupView(appState: appState, editingProfile: nil) {
                    showAddServer = false
                }
            }
            .sheet(item: $editingProfile) { prof in
                ServerSetupView(appState: appState, editingProfile: prof) {
                    editingProfile = nil
                }
            }
            .sheet(isPresented: $showCreateKeySheet) {
                NavigationStack {
                    Form {
                        if let secret = newlyCreatedSecret {
                            Section("Copy Your New API Key Now") {
                                Text(secret)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                                Button {
                                    UIPasteboard.general.string = secret
                                } label: {
                                    Label("Copy to Clipboard", systemImage: "doc.on.doc")
                                }
                            }
                        } else {
                            Section("New API Key") {
                                TextField("Key Label (e.g. iPhone Shortcut)", text: $newKeyName)
                                Picker("Access Level", selection: $newKeyAccess) {
                                    Text("Full Access").tag("full")
                                    Text("Inference Only").tag("inference")
                                }
                            }
                        }
                    }
                    .navigationTitle("Mint API Key")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") {
                                newlyCreatedSecret = nil
                                showCreateKeySheet = false
                            }
                        }
                        if newlyCreatedSecret == nil {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Create") { Task { await createAPIKey() } }
                                    .disabled(newKeyName.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                        }
                    }
                }
                .presentationDetents([.medium])
            }
            .sheet(isPresented: $showHFTokenSheet) {
                NavigationStack {
                    Form {
                        Section("Hugging Face Access Token") {
                            SecureField("hf_...", text: $hfTokenInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                    .navigationTitle("Hugging Face Token")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showHFTokenSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") { Task { await saveHFToken() } }
                                .disabled(hfTokenInput.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                }
                .presentationDetents([.medium])
            }
        }
    }

    private var routeBadgeText: String {
        if let ms = appState.connection.lastLatencyMs, appState.connection.activeRoute.isConnected {
            return "\(appState.connection.activeRoute.label) · \(ms)ms"
        }
        return appState.connection.activeRoute.label
    }

    private func startLivePolling() {
        livePollTask?.cancel()
        guard liveEndpointSupported else { return }
        livePollTask = Task {
            while !Task.isCancelled && liveEndpointSupported {
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled, let client = appState.apiClient else { continue }
                do {
                    liveStats = try await client.request(SystemLiveResponse.self, path: "/api/system/live")
                } catch APIError.httpError(404, _) {
                    liveEndpointSupported = false
                    break
                } catch {
                    // Ignore transient polling errors
                }
            }
        }
    }

    private func refreshAll() async {
        guard let client = appState.apiClient else { return }
        await appState.refreshGlobalStatus()
        if liveEndpointSupported {
            do {
                liveStats = try await client.request(SystemLiveResponse.self, path: "/api/system/live")
            } catch APIError.httpError(404, _) {
                liveEndpointSupported = false
            } catch {
                // Ignore transient errors
            }
        }
        async let keysTask: ApiKeyListResponse? = try? client.request(ApiKeyListResponse.self, path: "/api/auth/api-keys")
        async let hfTask: HFTokenStatusResponse? = try? client.request(HFTokenStatusResponse.self, path: "/api/settings/hugging-face-token")
        async let cacheTask: CachesListResponse? = try? client.request(CachesListResponse.self, path: "/api/settings/caches")

        let (keys, hf, c) = await (keysTask, hfTask, cacheTask)
        if let keys { apiKeys = keys.allKeys }
        if let hf { hfTokenStatus = hf }
        if let c { caches = c.caches ?? [] }
    }

    private func createAPIKey() async {
        guard let client = appState.apiClient else { return }
        let req = CreateApiKeyRequest(name: newKeyName, expires_in_days: nil, access: newKeyAccess)
        if let resp = try? await client.request(CreateApiKeyResponse.self, path: "/api/auth/api-keys", method: "POST", body: req) {
            newlyCreatedSecret = resp.resolvedSecret
            newKeyName = ""
            await refreshAll()
        }
    }

    private func revokeAPIKey(_ id: Int) async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/auth/api-keys/\(id)", method: "DELETE")
        apiKeys.removeAll { $0.id == id }
    }

    private func saveHFToken() async {
        guard let client = appState.apiClient else { return }
        struct HFReq: Encodable { let token: String }
        try? await client.requestVoid(
            path: "/api/settings/hugging-face-token",
            method: "PUT",
            body: HFReq(token: hfTokenInput.trimmingCharacters(in: .whitespacesAndNewlines))
        )
        hfTokenInput = ""
        showHFTokenSheet = false
        await refreshAll()
    }

    private func purgeCaches() async {
        guard let client = appState.apiClient else { return }
        struct PurgeReq: Encodable { let keys: [String] }
        try? await client.requestVoid(
            path: "/api/settings/caches/purge",
            method: "POST",
            body: PurgeReq(keys: caches.map(\.key))
        )
        await refreshAll()
    }
}
