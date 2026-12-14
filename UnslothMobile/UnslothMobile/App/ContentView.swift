import SwiftUI

struct ContentView: View {
    @Bindable var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            if let banner = appState.connectionBannerMessage {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(banner)
                        .font(.caption.weight(.medium))
                    Spacer()
                    Button("Retry") {
                        Task { await appState.reconnectAndBootstrap() }
                    }
                    .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.orange.opacity(0.18))
                .foregroundStyle(.orange)
            }

            TabView(selection: $appState.selectedTab) {
                ChatTabView(appState: appState)
                    .tabItem {
                        Label("Chat", systemImage: "bubble.left.and.text.bubble.right.fill")
                    }
                    .tag(MainTab.chat)

                ModelsTabView(appState: appState)
                    .tabItem {
                        Label("Models", systemImage: "cpu.fill")
                    }
                    .tag(MainTab.models)

                MediaStudioView(appState: appState)
                    .tabItem {
                        Label("Studio", systemImage: "sparkles")
                    }
                    .tag(MainTab.studio)

                TrainTabView(appState: appState)
                    .tabItem {
                        Label("Train", systemImage: "chart.line.uptrend.xyaxis")
                    }
                    .tag(MainTab.train)
                    .badge(appState.trainingStatus?.is_training_running == true ? "LIVE" : nil)

                MonitorSettingsView(appState: appState)
                    .tabItem {
                        Label("Server", systemImage: "server.rack")
                    }
                    .tag(MainTab.server)
            }
        }
    }
}
