import AVKit
import SwiftUI
import UIKit

struct VideoGenView: View {
    @Bindable var appState: AppState

    @State private var prompt: String = ""
    @State private var negativePrompt: String = ""
    @State private var width: Int = 832
    @State private var height: Int = 480
    @State private var numFrames: Int = 49
    @State private var fps: Int = 16
    @State private var steps: Int = 25
    @State private var guidance: Double = 3.0

    @State private var status: VideoStatusResponse?
    @State private var videoModels: [String] = []
    @State private var loadingModelID: String?
    @State private var isUnloadingModel: Bool = false
    @State private var loadErrorMessage: String?
    @State private var showHubSearch: Bool = false

    @State private var gallery: [GeneratedVideoItem] = []
    @State private var isSubmitting: Bool = false
    @State private var livePreviewImage: UIImage?
    @State private var livePreviewSeq: Int = -1
    @State private var generateProgress: VideoGenerateProgressResponse?
    @State private var progressPollTask: Task<Void, Never>?
    @State private var errorMessage: String?
    @State private var activePlayer: AVPlayer?
    @State private var playingVideoTitle: String?

    private var isVideoLoaded: Bool {
        status?.loaded == true
    }

    private var activeVideoName: String {
        status?.resolvedModelName ?? "Video Model"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                // Video Model Status & Quick Loader
                SectionCard("Video Model", icon: "cpu") {
                    HStack {
                        StatusPill(
                            text: isVideoLoaded ? "Loaded: \(activeVideoName)" : "No Video Model Loaded",
                            color: isVideoLoaded ? UnslothTheme.emerald : .orange
                        )
                        Spacer()
                        Button {
                            UIApplication.dismissKeyboard()
                            showHubSearch = true
                        } label: {
                            Label("Search HF", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)

                        if isVideoLoaded {
                            Button(isUnloadingModel ? "Unloading…" : "Unload", role: .destructive) {
                                Task { await unloadVideoModel() }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(isUnloadingModel)
                        }
                    }

                    if let loadErrorMessage {
                        Text(loadErrorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    if !isVideoLoaded {
                        Text("Load a video model (such as LTX-2.5 or Wan) before generating videos.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if !videoModels.isEmpty {
                            VStack(spacing: 8) {
                                ForEach(videoModels, id: \.self) { modelID in
                                    HStack {
                                        Text(modelID)
                                            .font(.caption.monospaced())
                                            .lineLimit(1)
                                        Spacer()
                                        if loadingModelID == modelID {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            Button("Load") {
                                                UIApplication.dismissKeyboard()
                                                Task { await loadVideoModel(modelID) }
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .controlSize(.mini)
                                            .disabled(loadingModelID != nil)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Live Video Preview & Progress Card
                if isSubmitting || generateProgress?.active == true || status?.generating == true {
                    SectionCard("Live Video Preview", icon: "film.stack") {
                        if let previewImg = livePreviewImage {
                            Image(uiImage: previewImg)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: .infinity, maxHeight: 300)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .animation(.easeInOut(duration: 0.2), value: livePreviewSeq)
                        }
                        if let frac = generateProgress?.fraction ?? status?.progress {
                            ProgressView(value: min(1.0, max(0.0, frac)))
                                .tint(UnslothTheme.emerald)
                        } else {
                            ProgressView()
                                .tint(UnslothTheme.emerald)
                        }
                        HStack {
                            Text(videoProgressText)
                                .font(.caption.monospacedDigit())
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
                        UIApplication.dismissKeyboard()
                        Task { await generateVideo() }
                    } label: {
                        HStack {
                            Spacer()
                            if isSubmitting {
                                ProgressView().tint(.white)
                                Text("Generating Video…").padding(.leading, 8)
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
                                        if let dur = item.resolvedDuration { Text(String(format: "%.1fs", dur)) }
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
        .onTapGesture { UIApplication.dismissKeyboard() }
        .refreshable { await loadAll() }
        .task { await loadAll() }
        .onDisappear { progressPollTask?.cancel() }
        .sheet(isPresented: $showHubSearch) {
            HubModelSearchSheet(appState: appState, initialCategory: .video) {
                Task { await loadAll() }
            }
        }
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

    private var videoProgressText: String {
        var parts: [String] = []
        if let step = generateProgress?.step, let total = generateProgress?.resolvedTotalSteps, total > 0 {
            parts.append("Step \(step)/\(total)")
        } else if let phase = generateProgress?.phase, !phase.isEmpty {
            parts.append(phase.capitalized)
        } else {
            parts.append(status?.status ?? "Rendering frames on GPU…")
        }
        if let eta = generateProgress?.eta_seconds, eta > 0 {
            parts.append("~\(Int(eta))s left")
        }
        return parts.joined(separator: " · ")
    }

    private func loadAll() async {
        guard let client = appState.apiClient else { return }
        async let stTask: VideoStatusResponse? = try? client.request(VideoStatusResponse.self, path: "/api/inference/video/status")
        async let galTask: VideoGalleryResponse? = try? client.request(VideoGalleryResponse.self, path: "/api/inference/video/gallery")

        let (st, gal) = await (stTask, galTask)
        status = st
        if let gal { gallery = gal.allVideos }
        await loadAvailableVideoModels()
    }

    private func loadAvailableVideoModels() async {
        guard let client = appState.apiClient else { return }
        var candidates: [String] = []

        if let cached = try? await client.request(CachedModelsResponse.self, path: "/api/models/cached-models") {
            for repo in cached.cached {
                let lower = repo.repo_id.lowercased()
                let taskLower = (repo.task ?? "").lowercased()
                let isVideoModel = taskLower.contains("video")
                    || lower.contains("ltx")
                    || lower.contains("wan2")
                    || lower.contains("hunyuanvideo")
                    || lower.contains("cosmos")
                if isVideoModel {
                    let id = repo.load_id ?? repo.repo_id
                    if !candidates.contains(id) {
                        candidates.append(id)
                    }
                }
            }
        }

        for item in gallery {
            if let m = item.model, !m.isEmpty, !candidates.contains(m) {
                candidates.append(m)
            }
        }

        videoModels = candidates
    }

    private func loadVideoModel(_ modelID: String) async {
        guard let client = appState.apiClient else { return }
        loadingModelID = modelID
        loadErrorMessage = nil
        errorMessage = nil
        defer { loadingModelID = nil }

        do {
            _ = try await client.request(
                VideoStatusResponse.self,
                path: "/api/inference/video/load",
                method: "POST",
                body: VideoLoadRequest(model_path: modelID),
                timeout: 600
            )
            await loadAll()
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }

    private func unloadVideoModel() async {
        guard let client = appState.apiClient else { return }
        isUnloadingModel = true
        loadErrorMessage = nil
        defer { isUnloadingModel = false }

        do {
            try await client.requestVoid(path: "/api/inference/video/unload", method: "POST")
            await loadAll()
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }

    private func startProgressPolling() {
        progressPollTask?.cancel()
        progressPollTask = Task {
            while !Task.isCancelled {
                guard let client = appState.apiClient else { break }
                if let prog = try? await client.request(
                    VideoGenerateProgressResponse.self,
                    path: "/api/inference/video/generate-progress",
                    queryItems: [URLQueryItem(name: "preview", value: "true")],
                    timeout: 15
                ) {
                    generateProgress = prog
                    let seq = prog.preview_seq ?? -1
                    if seq != livePreviewSeq || livePreviewImage == nil,
                       let imgData = prog.decodedPreviewData,
                       let uiImg = UIImage(data: imgData) {
                        livePreviewSeq = seq
                        livePreviewImage = uiImg
                    }
                    if prog.active == false && !isSubmitting {
                        break
                    }
                }
                try? await Task.sleep(for: .milliseconds(700))
            }
        }
    }

    private func generateVideo() async {
        guard let client = appState.apiClient else { return }
        isSubmitting = true
        errorMessage = nil
        livePreviewImage = nil
        livePreviewSeq = -1
        generateProgress = nil
        startProgressPolling()
        defer {
            isSubmitting = false
            progressPollTask?.cancel()
            generateProgress = nil
        }

        let req = VideoGenerateRequest(
            prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines),
            negative_prompt: negativePrompt.isEmpty ? nil : negativePrompt,
            width: width,
            height: height,
            num_frames: numFrames,
            fps: fps,
            steps: steps,
            guidance: guidance,
            live_preview: true
        )
        do {
            _ = try await client.request(
                VideoGenerateResponse.self,
                path: "/api/inference/video/generate",
                method: "POST",
                body: req,
                timeout: 900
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
