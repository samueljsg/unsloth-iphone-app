import AVKit
import SwiftUI

struct VideoGenView: View {
    @Bindable var appState: AppState

    @State private var prompt: String = ""
    @State private var negativePrompt: String = ""
    @State private var width: Int = 832
    @State private var height: Int = 480
    @State private var numFrames: Int = 49
    @State private var fps: Int = 16
    @State private var steps: Int = 25

    @State private var status: VideoStatusResponse?
    @State private var gallery: [GeneratedVideoItem] = []
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?
    @State private var activePlayer: AVPlayer?
    @State private var playingVideoTitle: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let status, status.generating == true {
                    SectionCard("Generating Video", icon: "film.stack") {
                        ProgressView(value: status.progress ?? 0)
                            .tint(UnslothTheme.emerald)
                        HStack {
                            Text(status.status ?? "Rendering frames on GPU…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Cancel", role: .destructive) {
                                Task { await cancelVideo() }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }

                SectionCard("Video Generation (Wan / LTX)", icon: "video.fill") {
                    if let active = status?.active_model {
                        StatusPill(text: "Loaded: \(active)", color: UnslothTheme.emerald)
                    }

                    TextField("Describe the video scene and motion…", text: $prompt, axis: .vertical)
                        .lineLimit(2...5)
                        .padding(10)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

                    TextField("Negative prompt (optional)", text: $negativePrompt)
                        .font(.caption)
                        .padding(8)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))

                    HStack {
                        Stepper("Frames: \(numFrames)", value: $numFrames, in: 17...161, step: 8)
                            .font(.caption)
                    }
                    HStack {
                        Stepper("FPS: \(fps)", value: $fps, in: 8...30)
                            .font(.caption)
                        Spacer()
                        Stepper("Steps: \(steps)", value: $steps, in: 5...50)
                            .font(.caption)
                    }

                    if let errorMessage {
                        Text(errorMessage).font(.caption).foregroundStyle(.red)
                    }

                    Button {
                        Task { await generateVideo() }
                    } label: {
                        HStack {
                            Spacer()
                            if isSubmitting {
                                ProgressView().tint(.white)
                            } else {
                                Label("Generate Video", systemImage: "play.rectangle.fill")
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isSubmitting || prompt.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                SectionCard("Video Gallery (\(gallery.count))", icon: "film") {
                    if gallery.isEmpty {
                        Text("Generated videos appear here. Tap any clip to stream & play natively.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(gallery) { item in
                            HStack(spacing: 12) {
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(UnslothTheme.emerald)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.prompt ?? item.id)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(2)
                                    HStack(spacing: 8) {
                                        if let w = item.width, let h = item.height { Text("\(w)×\(h)") }
                                        if let dur = item.duration_seconds { Text(String(format: "%.1fs", dur)) }
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Play") {
                                    Task { await playVideo(item) }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .padding(14)
        }
        .background(UnslothTheme.background)
        .refreshable { await loadAll() }
        .task { await loadAll() }
        .sheet(isPresented: Binding(
            get: { activePlayer != nil },
            set: { if !$0 { activePlayer?.pause(); activePlayer = nil } }
        )) {
            NavigationStack {
                Group {
                    if let player = activePlayer {
                        VideoPlayer(player: player)
                            .ignoresSafeArea(edges: .bottom)
                            .onAppear { player.play() }
                    }
                }
                .navigationTitle(playingVideoTitle ?? "Video Preview")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            activePlayer?.pause()
                            activePlayer = nil
                        }
                    }
                }
            }
        }
    }

    private func loadAll() async {
        guard let client = appState.apiClient else { return }
        async let stTask: VideoStatusResponse? = try? client.request(VideoStatusResponse.self, path: "/api/inference/video/status")
        async let galTask: VideoGalleryResponse? = try? client.request(VideoGalleryResponse.self, path: "/api/inference/video/gallery")

        let (st, gal) = await (stTask, galTask)
        status = st
        if let gal { gallery = gal.allVideos }
    }

    private func generateVideo() async {
        guard let client = appState.apiClient else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        let req = VideoGenerateRequest(
            prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines),
            negative_prompt: negativePrompt.isEmpty ? nil : negativePrompt,
            width: width,
            height: height,
            num_frames: numFrames,
            fps: fps,
            num_inference_steps: steps
        )
        do {
            _ = try await client.request(
                VideoGenerateResponse.self,
                path: "/api/inference/video/generate",
                method: "POST",
                body: req
            )
            await loadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func cancelVideo() async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/inference/video/generate/cancel", method: "POST")
        await loadAll()
    }

    private func playVideo(_ item: GeneratedVideoItem) async {
        guard let client = appState.apiClient else { return }
        do {
            let data = try await client.fetchBinary(path: "/api/inference/video/gallery/\(item.id)/file")
            let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("unsloth-vid-\(item.id).mp4")
            try data.write(to: tmpURL)
            playingVideoTitle = item.prompt ?? "Video"
            activePlayer = AVPlayer(url: tmpURL)
        } catch {
            errorMessage = "Could not load video: \(error.localizedDescription)"
        }
    }
}
