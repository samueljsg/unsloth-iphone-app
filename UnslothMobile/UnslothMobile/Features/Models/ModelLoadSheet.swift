import SwiftUI

struct ModelLoadSheet: View {
    @Bindable var appState: AppState
    let modelPath: String
    let isLoRA: Bool
    var isDiffusion: Bool = false
    var onLoaded: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var engine: String = "auto"
    @State private var maxSeqLength: Int = 8192
    @State private var loadIn4Bit: Bool = true
    @State private var selectedGGUFVariant: String = ""
    @State private var kvCacheType: String = "f16"
    @State private var gpuMemoryMode: String = "auto"
    @State private var gpuLayers: Int = -1
    @State private var alongside: Bool = false
    @State private var trustRemoteCode: Bool = false

    @State private var ggufVariants: [GGUFVariantInfo] = []
    @State private var isLoadingModel: Bool = false
    @State private var errorMessage: String?

    private let engineChoices = ["auto", "llama.cpp", "transformers", "vllm", "mlx"]
    private let kvChoices = ["f16", "q8_0", "q4_0"]
    private let contextPresets = [2048, 4096, 8192, 16384, 32768, 65536, 131072]

    var body: some View {
        NavigationStack {
            Form {
                Section("Model Target") {
                    Text(modelPath)
                        .font(.subheadline.monospaced())
                        .textSelection(.enabled)
                    if isLoRA {
                        Label("Loading as LoRA Adapter", systemImage: "wand.and.stars")
                            .font(.caption)
                            .foregroundStyle(UnslothTheme.emerald)
                    }
                }

                if !ggufVariants.isEmpty {
                    Section("GGUF Quantization Variant") {
                        Picker("Quant", selection: $selectedGGUFVariant) {
                            Text("Auto").tag("")
                            ForEach(ggufVariants) { v in
                                Text("\(v.label) \(v.formattedSize)").tag(v.quant ?? v.filename ?? "")
                            }
                        }
                    }
                }

                Section("Runtime Configuration") {
                    Picker("Engine", selection: $engine) {
                        ForEach(engineChoices, id: \.self) { Text($0).tag($0) }
                    }

                    Picker("Context Length", selection: $maxSeqLength) {
                        ForEach(contextPresets, id: \.self) { ctx in
                            Text("\(ctx) tokens").tag(ctx)
                        }
                    }

                    Picker("KV Cache Quant", selection: $kvCacheType) {
                        ForEach(kvChoices, id: \.self) { Text($0).tag($0) }
                    }

                    Toggle("Load in 4-bit", isOn: $loadIn4Bit)
                    Toggle("Keep Existing Models Loaded (Multi-Model)", isOn: $alongside)
                    Toggle("Trust Remote Code", isOn: $trustRemoteCode)
                }

                Section("GPU Offload") {
                    Picker("GPU Memory Mode", selection: $gpuMemoryMode) {
                        Text("Auto").tag("auto")
                        Text("Manual").tag("manual")
                    }
                    if gpuMemoryMode == "manual" {
                        Stepper("GPU Layers: \(gpuLayers == -1 ? "All" : "\(gpuLayers)")", value: $gpuLayers, in: -1...128)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        Task { await performLoad() }
                    } label: {
                        HStack {
                            Spacer()
                            if isLoadingModel {
                                ProgressView().tint(.white)
                                Text("Loading into GPU…").padding(.leading, 8)
                            } else {
                                Text("Load Model").fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .listRowBackground(UnslothTheme.emerald)
                    .foregroundStyle(.white)
                    .disabled(isLoadingModel)
                }
            }
            .navigationTitle("Load Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task {
                if !isDiffusion {
                    await fetchGGUFVariants()
                }
            }
        }
    }

    private func fetchGGUFVariants() async {
        guard let client = appState.apiClient else { return }
        if let resp = try? await client.request(
            GGUFVariantsResponse.self,
            path: "/api/models/gguf-variants",
            queryItems: [URLQueryItem(name: "repo_id", value: modelPath)]
        ), let list = resp.variants {
            ggufVariants = list
            if let rec = list.first(where: { $0.recommended == true }) {
                selectedGGUFVariant = rec.quant ?? rec.filename ?? ""
            }
        }
    }

    private func performLoad() async {
        guard let client = appState.apiClient else { return }
        isLoadingModel = true
        errorMessage = nil
        defer { isLoadingModel = false }

        let req = LoadModelRequest(
            model_path: modelPath,
            engine: engine,
            max_seq_length: maxSeqLength,
            load_in_4bit: loadIn4Bit,
            is_lora: isLoRA,
            gguf_variant: selectedGGUFVariant.isEmpty ? nil : selectedGGUFVariant,
            cache_type_kv: kvCacheType,
            gpu_memory_mode: gpuMemoryMode,
            gpu_layers: gpuLayers,
            alongside: alongside,
            trust_remote_code: trustRemoteCode
        )

        do {
            if isDiffusion {
                _ = try await client.request(
                    LoadModelResponse.self,
                    path: "/api/inference/images/load",
                    method: "POST",
                    body: ImageLoadRequest(model_path: modelPath),
                    timeout: 600
                )
            } else {
                _ = try await client.request(
                    LoadModelResponse.self,
                    path: "/api/inference/load",
                    method: "POST",
                    body: req,
                    timeout: 600
                )
            }
            NotificationManager.shared.notify(title: "Model Ready", body: "\(modelPath) is loaded and ready.")
            onLoaded()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Universal Hugging Face Model Search & Catalog Sheet

struct HubModelSearchSheet: View {
    @Bindable var appState: AppState
    let initialCategory: HubModelCategory
    var onModelLoaded: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    @State private var category: HubModelCategory = .all
    @State private var query: String = ""
    @State private var sortBy: String = "downloads"
    @State private var results: [HFHubModelResult] = []
    @State private var curatedRepos: [CuratedHubItem] = []
    @State private var isSearching: Bool = false
    @State private var activeRepoAction: String?
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var llmLoadTarget: String?
    @State private var ggufPickerRepo: String?
    @State private var ggufVariants: [GGUFVariantInfo] = []
    @State private var isFetchingVariants: Bool = false

    struct CuratedHubItem: Identifiable, Hashable {
        var id: String { repoID }
        let repoID: String
        let title: String
        let subtitle: String?
        let downloaded: Bool
        let kind: HubModelCategory
    }

    var body: some View {
        NavigationStack {
            List {
                // Category & Search Controls
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Search Hugging Face (e.g. Qwen, FLUX, ACE-Step)…", text: $query)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit {
                                UIApplication.dismissKeyboard()
                                Task { await runSearch() }
                            }
                        if !query.isEmpty {
                            Button {
                                query = ""
                                results = []
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        Button("Go") {
                            UIApplication.dismissKeyboard()
                            Task { await runSearch() }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(HubModelCategory.allCases) { cat in
                                Button(cat.rawValue) {
                                    category = cat
                                    Task {
                                        await loadCuratedCatalog()
                                        if !query.trimmingCharacters(in: .whitespaces).isEmpty || !results.isEmpty {
                                            await runSearch()
                                        }
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .tint(category == cat ? UnslothTheme.emerald : .secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    Picker("Sort", selection: $sortBy) {
                        Text("Most Downloaded").tag("downloads")
                        Text("Most Liked").tag("likes")
                        Text("Recently Updated").tag("lastModified")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: sortBy) { _, _ in
                        Task { await runSearch() }
                    }
                }

                if let statusMessage {
                    Section {
                        Label(statusMessage, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(UnslothTheme.emerald)
                    }
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                // Live Hugging Face Search Results
                Section("Hugging Face Results (\(results.count))") {
                    if isSearching {
                        HStack {
                            Spacer()
                            ProgressView("Searching Hugging Face…")
                            Spacer()
                        }
                    } else if results.isEmpty {
                        Text("Search any Hugging Face repo or browse the popular results below.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(results) { model in
                            let repoID = model.resolvedRepoID
                            VStack(alignment: .leading, spacing: 6) {
                                Text(repoID)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)

                                HStack(spacing: 8) {
                                    if let tag = model.pipeline_tag, !tag.isEmpty {
                                        StatusPill(text: tag, color: UnslothTheme.emerald)
                                    }
                                    if model.isGGUF {
                                        StatusPill(text: "GGUF", color: .blue)
                                    }
                                    if !model.formattedDownloads.isEmpty {
                                        Text("↓ \(model.formattedDownloads)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    if !model.formattedLikes.isEmpty {
                                        Text("♥ \(model.formattedLikes)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                HStack(spacing: 8) {
                                    if activeRepoAction == repoID {
                                        ProgressView().controlSize(.small)
                                        Text("Working…").font(.caption2).foregroundStyle(.secondary)
                                    } else {
                                        Button {
                                            Task { await startDownloadOrPickQuant(repoID: repoID, isGGUF: model.isGGUF) }
                                        } label: {
                                            Label("Download", systemImage: "arrow.down.circle")
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)

                                        Button {
                                            Task { await loadModelForCategory(repoID: repoID, pipelineTag: model.pipeline_tag) }
                                        } label: {
                                            Label("Load", systemImage: "bolt.fill")
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                    }
                                    Spacer()
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }

                // Curated Unsloth Studio Catalog (Images / Video / Audio)
                if !curatedRepos.isEmpty {
                    Section("Unsloth Curated (\(category.rawValue))") {
                        ForEach(curatedRepos) { item in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.medium))
                                    Text(item.repoID)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    if let sub = item.subtitle, !sub.isEmpty {
                                        Text(sub)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if activeRepoAction == item.repoID {
                                    ProgressView().controlSize(.small)
                                } else {
                                    if item.downloaded {
                                        Button("Load") {
                                            Task { await loadModelForCategory(repoID: item.repoID, pipelineTag: item.kind.hfPipelineTag) }
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                    } else {
                                        Button("Load / Get") {
                                            Task { await loadModelForCategory(repoID: item.repoID, pipelineTag: item.kind.hfPipelineTag) }
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Search Hugging Face")
            .navigationBarTitleDisplayMode(.inline)
            .dismissableKeyboard()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: Binding(
                get: { llmLoadTarget != nil },
                set: { if !$0 { llmLoadTarget = nil } }
            )) {
                if let repo = llmLoadTarget {
                    ModelLoadSheet(
                        appState: appState,
                        modelPath: repo,
                        isLoRA: false,
                        onLoaded: {
                            llmLoadTarget = nil
                            onModelLoaded?()
                            dismiss()
                        }
                    )
                }
            }
            .sheet(isPresented: Binding(
                get: { ggufPickerRepo != nil },
                set: { if !$0 { ggufPickerRepo = nil } }
            )) {
                NavigationStack {
                    List {
                        if isFetchingVariants {
                            ProgressView("Fetching GGUF quantizations…")
                        } else if ggufVariants.isEmpty, let repo = ggufPickerRepo {
                            Button("Download Full Repo (\(repo))") {
                                ggufPickerRepo = nil
                                Task { await triggerDownload(repoID: repo, variant: nil) }
                            }
                        } else if let repo = ggufPickerRepo {
                            Section("Select GGUF Quantization to Download") {
                                ForEach(ggufVariants) { v in
                                    Button {
                                        let variant = v.quant ?? v.filename
                                        ggufPickerRepo = nil
                                        Task { await triggerDownload(repoID: repo, variant: variant) }
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading) {
                                                Text(v.label).font(.subheadline.weight(.medium))
                                                if let fn = v.filename {
                                                    Text(fn).font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                                                }
                                            }
                                            Spacer()
                                            if !v.formattedSize.isEmpty {
                                                Text(v.formattedSize).font(.caption).foregroundStyle(.secondary)
                                            }
                                            if v.recommended == true {
                                                StatusPill(text: "Best", color: UnslothTheme.emerald)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .navigationTitle("Choose GGUF Quant")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { ggufPickerRepo = nil }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
            }
            .task {
                category = initialCategory
                await loadCuratedCatalog()
                await runSearch()
            }
        }
    }

    private func runSearch() async {
        guard let client = appState.apiClient else { return }
        isSearching = true
        errorMessage = nil
        defer { isSearching = false }

        var items: [URLQueryItem] = [
            URLQueryItem(name: "limit", value: "25"),
            URLQueryItem(name: "sort", value: sortBy),
            URLQueryItem(name: "direction", value: "-1")
        ]
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            items.append(URLQueryItem(name: "search", value: trimmed))
        } else if category == .llm {
            items.append(URLQueryItem(name: "author", value: "unsloth"))
        }
        if let tag = category.hfPipelineTag {
            items.append(URLQueryItem(name: "pipeline_tag", value: tag))
        }

        // 1. Primary: use Unsloth Studio's built-in /api/hub/proxy/api/models relay
        do {
            let found = try await client.request(
                [HFHubModelResult].self,
                path: "/api/hub/proxy/api/models",
                queryItems: items,
                timeout: 20
            )
            results = found.filter { !$0.resolvedRepoID.isEmpty }
            return
        } catch {
            // 2. Fallback: query public Hugging Face API directly from iPhone if proxy path differs
            var comps = URLComponents(string: "https://huggingface.co/api/models")
            comps?.queryItems = items
            if let url = comps?.url {
                do {
                    let (data, _) = try await URLSession.shared.data(from: url)
                    let found = try JSONDecoder().decode([HFHubModelResult].self, from: data)
                    results = found.filter { !$0.resolvedRepoID.isEmpty }
                    return
                } catch {
                    errorMessage = "Search failed: \(error.localizedDescription)"
                }
            } else {
                errorMessage = "Search failed: \(error.localizedDescription)"
            }
        }
    }

    private func loadCuratedCatalog() async {
        guard let client = appState.apiClient else { return }
        var list: [CuratedHubItem] = []

        if category == .audio || category == .stt || category == .all {
            if let audioCat = try? await client.request(AudioCatalogResponse.self, path: "/api/inference/audio/catalog"),
               let models = audioCat.models {
                for m in models {
                    let t = (m.task ?? "").lowercased()
                    let isStt = t.contains("stt") || t.contains("asr") || t.contains("speech-recognition")
                    if category == .stt && !isStt { continue }
                    if category == .audio && isStt { continue }
                    list.append(CuratedHubItem(
                        repoID: m.repo_id,
                        title: m.display_name ?? m.repo_id,
                        subtitle: [m.task, m.family].compactMap { $0 }.joined(separator: " · "),
                        downloaded: m.downloaded == true,
                        kind: isStt ? .stt : .audio
                    ))
                }
            }
        }

        if category == .images || category == .video || category == .all {
            if let data = try? await client.rawData(path: "/api/inference/media/catalog", method: "GET", timeout: 15),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                func parseMediaArray(_ key: String, kind: HubModelCategory) {
                    guard let arr = json[key] as? [[String: Any]] else { return }
                    for obj in arr {
                        guard let repo = (obj["repo_id"] as? String) ?? (obj["id"] as? String), !repo.isEmpty else { continue }
                        let title = (obj["display_name"] as? String) ?? (obj["name"] as? String) ?? repo
                        let sub = (obj["family"] as? String) ?? (obj["task"] as? String)
                        let dl = (obj["downloaded"] as? Bool) ?? false
                        list.append(CuratedHubItem(repoID: repo, title: title, subtitle: sub, downloaded: dl, kind: kind))
                    }
                }
                if category == .images || category == .all {
                    parseMediaArray("image_models", kind: .images)
                    parseMediaArray("images", kind: .images)
                }
                if category == .video || category == .all {
                    parseMediaArray("video_models", kind: .video)
                    parseMediaArray("videos", kind: .video)
                }
            }
        }

        curatedRepos = list
    }

    private func startDownloadOrPickQuant(repoID: String, isGGUF: Bool) async {
        guard let client = appState.apiClient else { return }
        if isGGUF {
            ggufPickerRepo = repoID
            ggufVariants = []
            isFetchingVariants = true
            defer { isFetchingVariants = false }
            if let resp = try? await client.request(
                GGUFVariantsResponse.self,
                path: "/api/models/gguf-variants",
                queryItems: [URLQueryItem(name: "repo_id", value: repoID)]
            ), let variants = resp.variants {
                ggufVariants = variants
            }
        } else {
            await triggerDownload(repoID: repoID, variant: nil)
        }
    }

    private func triggerDownload(repoID: String, variant: String?) async {
        guard let client = appState.apiClient else { return }
        activeRepoAction = repoID
        errorMessage = nil
        statusMessage = nil
        defer { activeRepoAction = nil }

        do {
            try await client.requestVoid(
                path: "/api/hub/download",
                method: "POST",
                body: HubDownloadModelRequest(repo_id: repoID, gguf_variant: variant),
                timeout: 30
            )
            let label = variant.map { "\(repoID) (\($0))" } ?? repoID
            statusMessage = "Download started on server: \(label)"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadModelForCategory(repoID: String, pipelineTag: String?) async {
        guard let client = appState.apiClient else { return }
        let tag = (pipelineTag ?? "").lowercased()
        let lower = repoID.lowercased()

        let resolvedKind: HubModelCategory = {
            if category != .all { return category }
            if tag.contains("image") || lower.contains("flux") || lower.contains("qwen-image") || lower.contains("sdxl") {
                return .images
            }
            if tag.contains("video") || lower.contains("ltx") || lower.contains("wan2") {
                return .video
            }
            if tag.contains("speech-recognition") || lower.contains("whisper") || lower.contains("asr") {
                return .stt
            }
            if tag.contains("audio") || tag.contains("speech") || lower.contains("tts") || lower.contains("ace-step") || lower.contains("music") {
                return .audio
            }
            return .llm
        }()

        switch resolvedKind {
        case .images:
            activeRepoAction = repoID
            errorMessage = nil
            defer { activeRepoAction = nil }
            do {
                _ = try await client.request(
                    LoadModelResponse.self,
                    path: "/api/inference/images/load",
                    method: "POST",
                    body: ImageLoadRequest(model_path: repoID),
                    timeout: 600
                )
                await appState.refreshGlobalStatus()
                statusMessage = "Loaded image model: \(repoID)"
                onModelLoaded?()
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }

        case .video:
            activeRepoAction = repoID
            errorMessage = nil
            defer { activeRepoAction = nil }
            do {
                _ = try await client.request(
                    VideoStatusResponse.self,
                    path: "/api/inference/video/load",
                    method: "POST",
                    body: VideoLoadRequest(model_path: repoID),
                    timeout: 600
                )
                statusMessage = "Loaded video model: \(repoID)"
                onModelLoaded?()
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }

        case .stt:
            activeRepoAction = repoID
            errorMessage = nil
            defer { activeRepoAction = nil }
            do {
                _ = try await client.request(
                    SttStatusResponse.self,
                    path: "/api/inference/audio/stt/load",
                    method: "POST",
                    body: SttLoadRequest(model: repoID),
                    timeout: 300
                )
                statusMessage = "Loaded STT model: \(repoID)"
                onModelLoaded?()
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }

        case .audio, .llm, .all:
            llmLoadTarget = repoID
        }
    }
}
