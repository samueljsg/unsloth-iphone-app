import SwiftUI

struct ModelLoadSheet: View {
    @Bindable var appState: AppState
    let modelPath: String
    let isLoRA: Bool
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
                await fetchGGUFVariants()
            }
        }
    }

    private func fetchGGUFVariants() async {
        guard let client = appState.apiClient else { return }
        if let resp = try? await client.request(
            GGUFVariantsResponse.self,
            path: "/api/models/gguf-variants",
            queryItems: [URLQueryItem(name: "model_name", value: modelPath)]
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
            _ = try await client.request(
                LoadModelResponse.self,
                path: "/api/inference/load",
                method: "POST",
                body: req,
                timeout: 600
            )
            NotificationManager.shared.notify(title: "Model Ready", body: "\(modelPath) is loaded and ready for chat.")
            onLoaded()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
