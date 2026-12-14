import SwiftUI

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
