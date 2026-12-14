import SwiftUI

struct ModelsTabView: View {
    @Bindable var appState: AppState

    @State private var segment: Int = 0
    @State private var cachedModels: [CachedModelRepo] = []
    @State private var localModels: [LocalModelEntry] = []
    @State private var loras: [LoRAAdapterEntry] = []
    @State private var engines: [EngineInfo] = []
    @State private var llamaStatus: LlamaUpdateStatus?
    @State private var downloadProgress: DownloadProgressResponse?

    @State private var searchText: String = ""
    @State private var customRepoInput: String = ""
    @State private var loadTargetPath: String?
    @State private var loadTargetIsLoRA: Bool = false
    @State private var showLoadSheet: Bool = false
    @State private var isLoadingData: Bool = false
    @State private var actionFeedback: String?

    var body: some View {
        NavigationStack {
            List {
                // Active Download Progress
                if let dl = downloadProgress, dl.active == true {
                    Section("Active Download") {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(dl.model_name ?? dl.filename ?? "Downloading…")
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Spacer()
                                if let pct = dl.progress {
                                    Text("\(Int(pct * 100))%").font(.caption.monospacedDigit())
                                }
                            }
                            ProgressView(value: dl.progress ?? 0)
                            if let msg = dl.message {
                                Text(msg).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // Loaded Models in VRAM
                Section("Loaded in Memory (\(appState.loadedModels.count))") {
                    if appState.loadedModels.isEmpty {
                        HStack {
                            Image(systemName: "memorychip")
                                .foregroundStyle(.secondary)
                            Text("No models currently loaded")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(appState.loadedModels) { model in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(model.displayName)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(2)
                                    HStack(spacing: 8) {
                                        if let eng = model.engine {
                                            StatusPill(text: eng, color: UnslothTheme.emerald)
                                        }
                                        if let q = model.gguf_variant {
                                            StatusPill(text: q, color: .blue)
                                        }
                                        if let mib = model.resident_mib {
                                            Text(String(format: "%.1f GB", Double(mib) / 1024.0))
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                Spacer()
                                Button("Unload", role: .destructive) {
                                    Task { await unloadModel(model.model_id ?? model.displayName) }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }

                // Quick Load Hugging Face Repo / Model ID
                Section("Quick Load from Hugging Face or Local Path") {
                    HStack {
                        TextField("e.g. unsloth/Qwen3-8B-GGUF", text: $customRepoInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.subheadline)
                        Button("Load") {
                            loadTargetPath = customRepoInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            loadTargetIsLoRA = false
                            showLoadSheet = true
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(customRepoInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                // Inventory Segment Picker
                Section {
                    Picker("Category", selection: $segment) {
                        Text("Cached").tag(0)
                        Text("Local").tag(1)
                        Text("LoRAs").tag(2)
                        Text("Engines").tag(3)
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
                }

                if segment == 0 {
                    cachedModelsSection
                } else if segment == 1 {
                    localModelsSection
                } else if segment == 2 {
                    lorasSection
                } else {
                    enginesSection
                }

                if let actionFeedback {
                    Section {
                        Text(actionFeedback)
                            .font(.caption)
                            .foregroundStyle(UnslothTheme.emerald)
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Filter models")
            .navigationTitle("Models")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await refreshAll() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .refreshable {
                await refreshAll()
            }
            .sheet(isPresented: $showLoadSheet) {
                if let path = loadTargetPath {
                    ModelLoadSheet(
                        appState: appState,
                        modelPath: path,
                        isLoRA: loadTargetIsLoRA,
                        onLoaded: {
                            showLoadSheet = false
                            Task {
                                await appState.refreshGlobalStatus()
                                await refreshAll()
                            }
                        }
                    )
                }
            }
            .task {
                await refreshAll()
            }
        }
    }

    @ViewBuilder
    private var cachedModelsSection: some View {
        let filtered = cachedModels.filter {
            searchText.isEmpty || $0.repo_id.localizedCaseInsensitiveContains(searchText)
        }
        Section("Cached Hugging Face Repos (\(filtered.count))") {
            if filtered.isEmpty {
                Text(isLoadingData ? "Loading cache…" : "No cached models found.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(filtered) { repo in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(repo.repo_id)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(2)
                            HStack(spacing: 8) {
                                Text(repo.formattedSize)
                                if let task = repo.task { Text(task) }
                                if repo.partial == true { Text("Partial").foregroundStyle(.orange) }
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Load") {
                            loadTargetPath = repo.load_id ?? repo.repo_id
                            loadTargetIsLoRA = (repo.model_format == "adapter")
                            showLoadSheet = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            Task { await deleteCached(repo.repo_id) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var localModelsSection: some View {
        let filtered = localModels.filter {
            searchText.isEmpty || $0.displayName.localizedCaseInsensitiveContains(searchText)
        }
        Section("Local Models & Folders (\(filtered.count))") {
            if filtered.isEmpty {
                Text("No local models detected in scanned folders.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(filtered) { model in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.displayName)
                                .font(.subheadline.weight(.medium))
                            if let path = model.path {
                                Text(path)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        Button("Load") {
                            loadTargetPath = model.path ?? model.displayName
                            loadTargetIsLoRA = false
                            showLoadSheet = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var lorasSection: some View {
        let filtered = loras.filter {
            searchText.isEmpty || ($0.name ?? "").localizedCaseInsensitiveContains(searchText)
        }
        Section("Fine-Tuned LoRA Adapters (\(filtered.count))") {
            if filtered.isEmpty {
                Text("No fine-tuned LoRA adapters yet. Train one in the Train tab!")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(filtered) { lora in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(lora.name ?? lora.id)
                                .font(.subheadline.weight(.medium))
                            if let base = lora.base_model {
                                Text("Base: \(base)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Load") {
                            loadTargetPath = lora.path ?? lora.name ?? lora.id
                            loadTargetIsLoRA = true
                            showLoadSheet = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var enginesSection: some View {
        Section("llama.cpp Runtime") {
            if let llamaStatus {
                LabeledContent("Backend", value: llamaStatus.backend ?? "auto")
                LabeledContent("Installed", value: llamaStatus.installed_version ?? "—")
                if llamaStatus.update_available == true {
                    Button {
                        Task { await updateLlamaCpp() }
                    } label: {
                        Label("Update llama.cpp to \(llamaStatus.latest_version ?? "latest")", systemImage: "arrow.down.circle.fill")
                    }
                }
            } else {
                Text("Checking llama.cpp status…").foregroundStyle(.secondary)
            }
        }

        Section("Inference Engines") {
            if engines.isEmpty {
                Text("No engine entries returned.").foregroundStyle(.secondary)
            } else {
                ForEach(engines) { eng in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(eng.name ?? eng.id).font(.subheadline.weight(.medium))
                            if let ver = eng.version {
                                Text(ver).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        StatusPill(
                            text: eng.installed == true ? "Installed" : (eng.status ?? "Available"),
                            color: eng.installed == true ? UnslothTheme.emerald : .secondary
                        )
                    }
                }
            }
        }
    }

    private func refreshAll() async {
        guard let client = appState.apiClient else { return }
        isLoadingData = true
        defer { isLoadingData = false }

        async let cachedTask: CachedModelsResponse? = try? client.request(CachedModelsResponse.self, path: "/api/models/cached-models")
        async let localTask: LocalModelsResponse? = try? client.request(LocalModelsResponse.self, path: "/api/models/local")
        async let lorasTask: LoRAListResponse? = try? client.request(LoRAListResponse.self, path: "/api/models/loras")
        async let llamaTask: LlamaUpdateStatus? = try? client.request(LlamaUpdateStatus.self, path: "/api/llama/update-status")
        async let dlTask: DownloadProgressResponse? = try? client.request(DownloadProgressResponse.self, path: "/api/models/download-progress")
        async let engTask: [EngineInfo]? = try? client.request([EngineInfo].self, path: "/api/engines")

        let (c, l, lr, ll, dl, eng) = await (cachedTask, localTask, lorasTask, llamaTask, dlTask, engTask)
        if let c { cachedModels = c.cached }
        if let l { localModels = l.allModels }
        if let lr { loras = lr.allLoRAs }
        if let ll { llamaStatus = ll }
        downloadProgress = dl
        if let eng { engines = eng }
        await appState.refreshGlobalStatus()
    }

    private func unloadModel(_ modelPath: String) async {
        guard let client = appState.apiClient else { return }
        do {
            try await client.requestVoid(
                path: "/api/inference/unload",
                method: "POST",
                body: UnloadModelRequest(model_path: modelPath)
            )
            actionFeedback = "Unloaded \(modelPath)"
            await appState.refreshGlobalStatus()
        } catch {
            actionFeedback = "Unload failed: \(error.localizedDescription)"
        }
    }

    private func deleteCached(_ repoID: String) async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(
            path: "/api/models/delete-cached",
            method: "DELETE",
            queryItems: [URLQueryItem(name: "repo_id", value: repoID)]
        )
        cachedModels.removeAll { $0.repo_id == repoID }
    }

    private func updateLlamaCpp() async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/llama/update", method: "POST")
        actionFeedback = "llama.cpp update started on server."
    }
}
