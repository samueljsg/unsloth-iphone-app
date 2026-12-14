import SwiftUI
import UIKit

struct ImageGenView: View {
    @Bindable var appState: AppState

    @State private var prompt: String = ""
    @State private var negativePrompt: String = ""
    @State private var width: Int = 1024
    @State private var height: Int = 1024
    @State private var steps: Int = 20
    @State private var guidance: Double = 3.5

    @State private var gallery: [GeneratedImageItem] = []
    @State private var imageModels: [String] = []
    @State private var imageStatus: ImageStatusResponse?
    @State private var loadingModelID: String?
    @State private var isUnloadingModel: Bool = false
    @State private var loadErrorMessage: String?
    @State private var showHubSearch: Bool = false
    @State private var isGenerating: Bool = false
    @State private var livePreviewImage: UIImage?
    @State private var livePreviewSeq: Int = -1
    @State private var generateProgress: DiffusionGenerateProgressResponse?
    @State private var progressPollTask: Task<Void, Never>?
    @State private var errorMessage: String?
    @State private var inspectingImage: GeneratedImageItem?
    @State private var saveToast: String?

    private var isDiffusionLoaded: Bool {
        imageStatus?.loaded == true || appState.inferenceStatus?.is_diffusion == true
    }

    private var activeDiffusionName: String {
        imageStatus?.resolvedModelName
            ?? (appState.inferenceStatus?.is_diffusion == true ? appState.activeModelName : nil)
            ?? "Diffusion Model"
    }

    private let aspectPresets: [(String, Int, Int)] = [
        ("1:1", 1024, 1024),
        ("16:9", 1344, 768),
        ("9:16", 768, 1344),
        ("4:3", 1152, 896)
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                // Diffusion Model Status & Quick Loader
                SectionCard("Image Model", icon: "cpu") {
                    HStack {
                        StatusPill(
                            text: isDiffusionLoaded ? "Loaded: \(activeDiffusionName)" : "No Diffusion Model Loaded",
                            color: isDiffusionLoaded ? UnslothTheme.emerald : .orange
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

                        if isDiffusionLoaded {
                            Button(isUnloadingModel ? "Unloading…" : "Unload", role: .destructive) {
                                Task { await unloadDiffusionModel() }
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

                    if !isDiffusionLoaded {
                        Text("Load an image/diffusion model (such as FLUX or Qwen-Image) before generating images.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if !imageModels.isEmpty {
                            VStack(spacing: 8) {
                                ForEach(imageModels, id: \.self) { modelID in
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
                                                Task { await loadDiffusionModel(modelID) }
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

                SectionCard("Image Generation (FLUX / Diffusion)", icon: "photo.artframe") {
                    TextField("Describe the image to generate…", text: $prompt, axis: .vertical)
                        .lineLimit(2...5)
                        .padding(10)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

                    TextField("Negative prompt (optional)", text: $negativePrompt)
                        .font(.caption)
                        .padding(8)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(aspectPresets, id: \.0) { preset in
                                Button("\(preset.0) (\(preset.1)×\(preset.2))") {
                                    width = preset.1
                                    height = preset.2
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .tint(width == preset.1 && height == preset.2 ? UnslothTheme.emerald : .secondary)
                            }
                        }
                    }

                    HStack {
                        Stepper("Steps: \(steps)", value: $steps, in: 1...60)
                            .font(.caption)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("Guidance Scale").font(.caption)
                            Spacer()
                            Text(String(format: "%.1f", guidance)).font(.caption.monospacedDigit())
                        }
                        Slider(value: $guidance, in: 1.0...15.0, step: 0.5)
                    }

                    if let errorMessage {
                        Text(errorMessage).font(.caption).foregroundStyle(.red)
                    }

                    Button {
                        UIApplication.dismissKeyboard()
                        Task { await generateImage() }
                    } label: {
                        HStack {
                            Spacer()
                            if isGenerating {
                                ProgressView().tint(.white)
                                Text("Generating on GPU…").padding(.leading, 8)
                            } else {
                                Label("Generate Image", systemImage: "sparkles")
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isGenerating || prompt.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                // Live Denoising Preview & Progress Card
                if isGenerating || generateProgress?.active == true {
                    SectionCard("Live Preview", icon: "wand.and.stars") {
                        if let previewImg = livePreviewImage {
                            Image(uiImage: previewImg)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: .infinity, maxHeight: 360)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .animation(.easeInOut(duration: 0.2), value: livePreviewSeq)
                        } else {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.secondary.opacity(0.08))
                                    .frame(height: 180)
                                VStack(spacing: 8) {
                                    ProgressView()
                                    Text(phaseLabel)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        if let fraction = generateProgress?.fraction {
                            ProgressView(value: min(1.0, max(0.0, fraction)))
                                .tint(UnslothTheme.emerald)
                        } else {
                            ProgressView()
                                .tint(UnslothTheme.emerald)
                        }

                        HStack {
                            Text(progressSummaryText)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Cancel", role: .destructive) {
                                Task { await cancelImageGeneration() }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }

                // Gallery Grid
                SectionCard("Image Gallery (\(gallery.count))", icon: "photo.on.rectangle.angled") {
                    if gallery.isEmpty {
                        Text("Generated images from your Unsloth Studio server appear here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if let client = appState.apiClient {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(gallery) { item in
                                Button {
                                    inspectingImage = item
                                } label: {
                                    AuthenticatedImageView(
                                        client: client,
                                        path: "/api/inference/images/gallery/\(item.id)/file"
                                    )
                                    .frame(height: 165)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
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
            HubModelSearchSheet(appState: appState, initialCategory: .images) {
                Task { await loadAll() }
            }
        }
        .sheet(item: $inspectingImage) { item in
            NavigationStack {
                VStack(spacing: 12) {
                    if let client = appState.apiClient {
                        AuthenticatedImageView(
                            client: client,
                            path: "/api/inference/images/gallery/\(item.id)/file",
                            contentMode: .fit
                        )
                        .frame(maxHeight: 420)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    if let p = item.prompt {
                        Text(p)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                    }
                    if let saveToast {
                        Text(saveToast).font(.caption).foregroundStyle(UnslothTheme.emerald)
                    }
                    HStack(spacing: 12) {
                        Button {
                            Task { await saveToPhotos(item) }
                        } label: {
                            Label("Save to Photos", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(.borderedProminent)

                        Button(role: .destructive) {
                            Task { await deleteImage(item) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                    }
                    Spacer()
                }
                .padding()
                .navigationTitle("Generated Image")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { inspectingImage = nil }
                    }
                }
            }
        }
    }

    private func loadAll() async {
        await appState.refreshGlobalStatus()
        await loadImageStatus()
        await loadGallery()
        await loadAvailableImageModels()
    }

    private func loadImageStatus() async {
        guard let client = appState.apiClient else { return }
        if let st = try? await client.request(ImageStatusResponse.self, path: "/api/inference/images/status") {
            imageStatus = st
        }
    }

    private func loadDiffusionModel(_ modelID: String) async {
        guard let client = appState.apiClient else { return }
        loadingModelID = modelID
        loadErrorMessage = nil
        errorMessage = nil
        defer { loadingModelID = nil }

        do {
            _ = try await client.request(
                LoadModelResponse.self,
                path: "/api/inference/images/load",
                method: "POST",
                body: ImageLoadRequest(model_path: modelID),
                timeout: 600
            )
            await appState.refreshGlobalStatus()
            await loadImageStatus()
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }

    private func unloadDiffusionModel() async {
        guard let client = appState.apiClient else { return }
        isUnloadingModel = true
        loadErrorMessage = nil
        defer { isUnloadingModel = false }

        do {
            try await client.requestVoid(path: "/api/inference/images/unload", method: "POST")
            imageStatus = nil
            await appState.refreshGlobalStatus()
            await loadImageStatus()
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }

    private func loadGallery() async {
        guard let client = appState.apiClient else { return }
        if let resp = try? await client.request(ImageGalleryResponse.self, path: "/api/inference/images/gallery") {
            gallery = resp.allImages
        }
    }

    private func loadAvailableImageModels() async {
        guard let client = appState.apiClient else { return }
        var candidates: [String] = []

        if let cached = try? await client.request(CachedModelsResponse.self, path: "/api/models/cached-models") {
            for repo in cached.cached {
                let lower = repo.repo_id.lowercased()
                let taskLower = (repo.task ?? "").lowercased()
                if taskLower.contains("video") { continue }
                let isImageModel = repo.diffusers == true
                    || taskLower.contains("image")
                    || taskLower.contains("diffusion")
                    || lower.contains("flux")
                    || lower.contains("qwen-image")
                    || lower.contains("sdxl")
                    || lower.contains("sd3")
                    || lower.contains("stable-diffusion")
                    || lower.contains("z-image")
                if isImageModel {
                    let id = repo.load_id ?? repo.repo_id
                    if !candidates.contains(id) {
                        candidates.append(id)
                    }
                }
            }
        }

        // Also include any models previously used in the Image Gallery
        for item in gallery {
            if let m = item.model, !m.isEmpty, !candidates.contains(m) {
                candidates.append(m)
            }
        }

        imageModels = candidates
    }

    private var phaseLabel: String {
        if let msg = generateProgress?.message, !msg.isEmpty {
            return msg
        }
        switch generateProgress?.phase {
        case "enhance": return "Enhancing prompt…"
        case "encode": return "Encoding prompt…"
        case "denoise": return "Denoising image…"
        case "decode": return "Decoding final image…"
        default: return "Preparing diffusion pipeline…"
        }
    }

    private var progressSummaryText: String {
        var parts: [String] = []
        if let step = generateProgress?.step, let total = generateProgress?.total_steps, total > 0 {
            parts.append("Step \(step)/\(total)")
        } else {
            parts.append(phaseLabel)
        }
        if let eta = generateProgress?.eta_seconds, eta > 0 {
            parts.append("~\(Int(eta))s left")
        }
        return parts.joined(separator: " · ")
    }

    private func startProgressPolling() {
        progressPollTask?.cancel()
        progressPollTask = Task {
            while !Task.isCancelled {
                guard let client = appState.apiClient else { break }
                if let prog = try? await client.request(
                    DiffusionGenerateProgressResponse.self,
                    path: "/api/inference/images/generate-progress",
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
                    if prog.active == false && !isGenerating {
                        break
                    }
                }
                try? await Task.sleep(for: .milliseconds(550))
            }
        }
    }

    private func cancelImageGeneration() async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/inference/images/generate/cancel", method: "POST")
    }

    private func generateImage() async {
        guard let client = appState.apiClient else { return }
        isGenerating = true
        errorMessage = nil
        livePreviewImage = nil
        livePreviewSeq = -1
        generateProgress = nil
        startProgressPolling()
        defer {
            isGenerating = false
            progressPollTask?.cancel()
            generateProgress = nil
        }

        let req = ImageGenerateRequest(
            prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines),
            negative_prompt: negativePrompt.isEmpty ? nil : negativePrompt,
            width: width,
            height: height,
            steps: steps,
            guidance: guidance,
            live_preview: true
        )
        do {
            _ = try await client.request(
                ImageGenerateResponse.self,
                path: "/api/inference/images/generate",
                method: "POST",
                body: req,
                timeout: 600
            )
            await loadGallery()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveToPhotos(_ item: GeneratedImageItem) async {
        guard let client = appState.apiClient else { return }
        do {
            let data = try await client.fetchBinary(path: "/api/inference/images/gallery/\(item.id)/file")
            if let img = UIImage(data: data) {
                UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                saveToast = "Saved to iPhone Photos!"
            }
        } catch {
            saveToast = "Save failed: \(error.localizedDescription)"
        }
    }

    private func deleteImage(_ item: GeneratedImageItem) async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/inference/images/gallery/\(item.id)", method: "DELETE")
        gallery.removeAll { $0.id == item.id }
        inspectingImage = nil
    }
}
