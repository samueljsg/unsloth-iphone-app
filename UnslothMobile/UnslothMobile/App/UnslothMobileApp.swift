import SwiftUI

@main
struct UnslothMobileApp: App {
    @State private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ZStack {
                if appState.activeProfile == nil || !appState.isAuthenticated {
                    ServerSetupView(appState: appState)
                } else {
                    ContentView(appState: appState)
                }

                if appState.requireBiometricLock && !appState.isUnlocked {
                    BiometricLockView(appState: appState)
                        .transition(.opacity)
                }
            }
            .tint(UnslothTheme.emerald)
            .task {
                if appState.activeProfile != nil {
                    await appState.reconnectAndBootstrap()
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .background {
                    appState.handleEnterBackground()
                } else if newPhase == .active {
                    Task { await appState.handleReturnToForeground() }
                }
            }
        }
    }
}
