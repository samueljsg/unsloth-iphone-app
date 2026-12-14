import LocalAuthentication
import SwiftUI

struct BiometricLockView: View {
    @Bindable var appState: AppState
    @Environment(\.scenePhase) private var scenePhase
    @State private var authError: String?
    @State private var isAuthenticating: Bool = false
    @State private var hasAutoPrompted: Bool = false

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "faceid")
                    .font(.system(size: 54))
                    .foregroundStyle(UnslothTheme.emerald)
                Text("Unsloth Mobile Locked")
                    .font(.title2.bold())
                Text("Authenticate to access your remote Unsloth Studio server.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                if let authError {
                    Text(authError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                Button("Unlock with Face ID / Passcode") {
                    authenticate()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isAuthenticating)
            }
        }
        .onAppear {
            if scenePhase == .active && !hasAutoPrompted {
                hasAutoPrompted = true
                authenticate()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active && !hasAutoPrompted && !appState.isUnlocked {
                hasAutoPrompted = true
                authenticate()
            }
        }
    }

    private func authenticate() {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        authError = nil

        let context = LAContext()
        var error: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock Unsloth Mobile") { success, err in
                Task { @MainActor in
                    isAuthenticating = false
                    if success {
                        appState.isUnlocked = true
                    } else if let err {
                        authError = err.localizedDescription
                    }
                }
            }
        } else {
            isAuthenticating = false
            appState.isUnlocked = true
        }
    }
}
