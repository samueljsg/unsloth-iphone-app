import LocalAuthentication
import SwiftUI

struct BiometricLockView: View {
    @Bindable var appState: AppState
    @State private var authError: String?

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
                }

                Button("Unlock with Face ID / Passcode") {
                    authenticate()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .onAppear(perform: authenticate)
    }

    private func authenticate() {
        let context = LAContext()
        var error: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock Unsloth Mobile") { success, err in
                Task { @MainActor in
                    if success {
                        appState.isUnlocked = true
                    } else if let err {
                        authError = err.localizedDescription
                    }
                }
            }
        } else {
            appState.isUnlocked = true
        }
    }
}
