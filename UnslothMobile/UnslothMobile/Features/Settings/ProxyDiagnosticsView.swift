import SwiftUI
import UIKit

struct ProxyDiagnosticsView: View {
    @Bindable var appState: AppState

    @State private var remoteLatency: String = "Not tested"
    @State private var localLatency: String = "Not tested"
    @State private var authCheck: String = "Not tested"
    @State private var isRunning: Bool = false

    var body: some View {
        List {
            Section("Active Route") {
                LabeledContent("Route", value: appState.connection.activeRoute.label)
                LabeledContent("Network", value: appState.connection.isOnWiFi ? "Wi-Fi / Ethernet" : "Cellular / VPN")
                if let url = appState.connection.activeRoute.activeURL {
                    LabeledContent("Endpoint", value: url.absoluteString)
                }
                if let prof = appState.activeProfile {
                    LabeledContent("Auth Mode", value: prof.authMode.displayName)
                    LabeledContent("mTLS Client Cert", value: prof.usesClientCertificate ? "Enabled" : "Off")
                    LabeledContent("Custom Proxy Headers", value: prof.hasCustomProxyHeaders ? "Configured" : "None")
                }
            }

            Section("Live Checks") {
                LabeledContent("Remote Reverse Proxy", value: remoteLatency)
                LabeledContent("Local LAN / Tailscale", value: localLatency)
                LabeledContent("Authenticated API", value: authCheck)

                Button {
                    Task { await runDiagnostics() }
                } label: {
                    HStack {
                        if isRunning { ProgressView().controlSize(.small) }
                        Text(isRunning ? "Running Diagnostics…" : "Run Proxy & Route Test")
                    }
                }
                .disabled(isRunning)
            }

            Section("Debugging") {
                NavigationLink {
                    DebugConsoleView(appState: appState)
                } label: {
                    Label("Open Debug Console & API Logs", systemImage: "ladybug.fill")
                }
            }

            Section("Reverse Proxy Checklist") {
                Label("Disable proxy response buffering (Caddy: flush_interval -1, Nginx: proxy_buffering off) so SSE token streaming is instant.", systemImage: "bolt.horizontal.fill")
                    .font(.caption)
                Label("Set proxy read timeout to >= 600s so large GGUF model loads & exports don't hit 504/524 timeouts.", systemImage: "clock.arrow.circlepath")
                    .font(.caption)
                Label("Allow large client_max_body_size (e.g. 512M+) for dataset, PDF, image, and voice uploads.", systemImage: "arrow.up.doc.fill")
                    .font(.caption)
            }
        }
        .navigationTitle("Proxy Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .task { await runDiagnostics() }
    }

    private func runDiagnostics() async {
        guard let profile = appState.activeProfile else { return }
        isRunning = true
        defer { isRunning = false }

        if let remote = profile.normalizedRemoteURL {
            if let ms = await appState.connection.probeHealth(baseURL: remote, profile: profile, timeout: 6) {
                remoteLatency = "OK (\(ms) ms)"
            } else {
                remoteLatency = "Unreachable"
            }
        } else {
            remoteLatency = "Not configured"
        }

        if let local = profile.normalizedLocalURL {
            if let ms = await appState.connection.probeHealth(baseURL: local, profile: profile, timeout: 3) {
                localLatency = "OK (\(ms) ms)"
            } else {
                localLatency = "Unreachable"
            }
        } else {
            localLatency = "Not configured"
        }

        _ = await appState.connection.resolveBestRoute(for: profile, client: appState.apiClient)
        if let active = appState.connection.activeRoute.activeURL {
            appState.apiClient?.setActiveBaseURL(active)
        }

        if let client = appState.apiClient {
            do {
                _ = try await client.request(InferenceStatusResponse.self, path: "/api/inference/status")
                authCheck = "Authenticated OK"
            } catch {
                authCheck = "Failed: \(error.localizedDescription)"
            }
        }
    }
}

// MARK: - In-App Debug Console & API Inspector

struct DebugConsoleView: View {
    @Bindable var appState: AppState

    enum Filter: String, CaseIterable {
        case all = "All"
        case errors = "Errors"
        case chat = "Chat/SSE"
        case models = "Models"
    }

    @State private var entries: [APIDebugLogger.Entry] = []
    @State private var filter: Filter = .all
    @State private var searchText: String = ""
    @State private var expandedIDs: Set<UUID> = []
    @State private var isProbing: Bool = false
    @State private var copiedFeedback: Bool = false

    private var filteredEntries: [APIDebugLogger.Entry] {
        entries.reversed().filter { entry in
            switch filter {
            case .all: break
            case .errors:
                guard entry.level == .error else { return false }
            case .chat:
                let combined = "\(entry.category) \(entry.summary)".lowercased()
                guard entry.level == .stream || combined.contains("chat") || combined.contains("sse") || combined.contains("completions") else { return false }
            case .models:
                let combined = entry.summary.lowercased()
                guard combined.contains("model") || combined.contains("inference/status") || combined.contains("loaded") else { return false }
            }
            if !searchText.isEmpty {
                let haystack = "\(entry.summary) \(entry.detail ?? "")"
                return haystack.localizedCaseInsensitiveContains(searchText)
            }
            return true
        }
    }

    private var exportText: String {
        var header = "=== Unsloth Mobile Debug Dump ===\n"
        header += "Active Model Name: \(appState.activeModelName)\n"
        header += "Loaded Models Count: \(appState.loadedModels.count)\n"
        header += "Active Route: \(appState.connection.activeRoute.label) (\(appState.connection.activeRoute.activeURL?.absoluteString ?? "none"))\n"
        header += "Auth Mode: \(appState.activeProfile?.authMode.displayName ?? "none")\n"
        header += "=================================\n\n"
        return header + APIDebugLogger.shared.formattedDump()
    }

    var body: some View {
        List {
            Section("Quick Actions") {
                Button {
                    Task { await probeServerEndpoints() }
                } label: {
                    HStack {
                        if isProbing {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "stethoscope")
                                .foregroundStyle(UnslothTheme.emerald)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isProbing ? "Probing Server Endpoints…" : "Probe Server Endpoints")
                                .font(.subheadline.weight(.semibold))
                            Text("Fetches raw JSON from status, loaded-models, threads & cached-models")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(isProbing || appState.apiClient == nil)

                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = exportText
                        copiedFeedback = true
                    } label: {
                        Label(copiedFeedback ? "Copied!" : "Copy Logs", systemImage: copiedFeedback ? "checkmark.circle.fill" : "doc.on.doc")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    ShareLink(item: exportText) {
                        Label("Share / AirDrop", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    Button(role: .destructive) {
                        APIDebugLogger.shared.clear()
                        entries = []
                        copiedFeedback = false
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(entries.isEmpty)
                }
            }

            Section("Current App State") {
                LabeledContent("Active Model", value: appState.activeModelName)
                LabeledContent("Loaded Count", value: "\(appState.loadedModels.count)")
                if let active = appState.inferenceStatus?.active_model {
                    LabeledContent("status.active_model", value: active)
                }
                if let ident = appState.inferenceStatus?.model_identifier {
                    LabeledContent("status.model_identifier", value: ident)
                }
            }

            Section {
                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
            }

            Section("Captured Events (\(filteredEntries.count))") {
                if filteredEntries.isEmpty {
                    Text("No matching logs yet. Tap \"Probe Server Endpoints\" above or try sending a chat message, then pull to refresh.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredEntries) { entry in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(entry.level.rawValue)
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(badgeColor(entry.level).opacity(0.18), in: Capsule())
                                    .foregroundStyle(badgeColor(entry.level))
                                Text(entry.category)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(entry.timestampString)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }

                            Text(entry.summary)
                                .font(.caption.weight(.medium))

                            if let detail = entry.detail, !detail.isEmpty {
                                let isExpanded = expandedIDs.contains(entry.id)
                                Text(detail)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(isExpanded ? nil : 4)
                                    .textSelection(.enabled)

                                HStack {
                                    Button(isExpanded ? "Show Less" : "Expand Payload") {
                                        if isExpanded {
                                            expandedIDs.remove(entry.id)
                                        } else {
                                            expandedIDs.insert(entry.id)
                                        }
                                    }
                                    .font(.caption2)

                                    Spacer()

                                    Button("Copy Entry") {
                                        UIPasteboard.general.string = entry.formattedLine
                                    }
                                    .font(.caption2)
                                }
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "Filter logs or JSON")
        .navigationTitle("Debug Console")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    refreshEntries()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .refreshable {
            refreshEntries()
        }
        .onAppear {
            refreshEntries()
        }
    }

    private func badgeColor(_ level: APIDebugLogger.Level) -> Color {
        switch level {
        case .error: return .red
        case .stream: return .blue
        case .info: return UnslothTheme.emerald
        }
    }

    private func refreshEntries() {
        entries = APIDebugLogger.shared.snapshot()
        copiedFeedback = false
    }

    private func probeServerEndpoints() async {
        guard let client = appState.apiClient else { return }
        isProbing = true
        defer {
            isProbing = false
            refreshEntries()
        }

        let paths = [
            "/api/inference/status",
            "/api/inference/loaded-models",
            "/api/chat/threads",
            "/api/models/cached-models",
            "/api/system"
        ]

        for path in paths {
            do {
                let data = try await client.rawData(path: path, method: "GET", timeout: 15)
                let text = String(data: data.prefix(2500), encoding: .utf8) ?? "<binary \(data.count) bytes>"
                APIDebugLogger.shared.log(
                    "PROBE OK \(path)",
                    detail: text,
                    level: .info,
                    category: "PROBE"
                )
            } catch {
                APIDebugLogger.shared.log(
                    "PROBE FAILED \(path)",
                    detail: error.localizedDescription,
                    level: .error,
                    category: "PROBE"
                )
            }
        }
        await appState.refreshGlobalStatus()
    }
}
