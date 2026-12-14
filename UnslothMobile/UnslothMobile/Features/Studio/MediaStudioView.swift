import SwiftUI

struct MediaStudioView: View {
    @Bindable var appState: AppState
    @State private var selectedMode: Int = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Studio Mode", selection: $selectedMode) {
                    Text("Images").tag(0)
                    Text("Video").tag(1)
                    Text("Audio").tag(2)
                    Text("Characters").tag(3)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)

                switch selectedMode {
                case 0:
                    ImageGenView(appState: appState)
                case 1:
                    VideoGenView(appState: appState)
                case 2:
                    AudioStudioView(appState: appState)
                default:
                    CharactersView(appState: appState)
                }
            }
            .navigationTitle("Studio")
            .dismissableKeyboard()
        }
    }
}
