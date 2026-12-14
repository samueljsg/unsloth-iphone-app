import SwiftUI

struct TrainingConfigView: View {
    @Bindable var appState: AppState
    var onStarted: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var projectName: String = ""
    @State private var modelName: String = "unsloth/Qwen3-8B-unsloth-bnb-4bit"
    @State private var datasetName: String = ""
    @State private var trainingType: String = "LoRA/QLoRA"
    @State private var loadIn4Bit: Bool = true
    @State private var maxSeqLength: Int = 2048

    // LoRA Hyperparameters
    @State private var loraR: Int = 16
    @State private var loraAlpha: Int = 16
    @State private var loraDropout: Double = 0.0
    @State private var useRSLoRA: Bool = false
    @State private var useDoRA: Bool = false

    // Optimization
    @State private var learningRateText: String = "0.0002"
    @State private var batchSize: Int = 2
    @State private var gradAccum: Int = 4
    @State private var epochs: Double = 1.0
    @State private var maxStepsText: String = ""
    @State private var packing: Bool = true
    @State private var optimizer: String = "adamw_8bit"
    @State private var scheduler: String = "linear"
    @State private var enableWandb: Bool = false
    @State private var wandbProject: String = ""

    @State private var localDatasets: [LocalDatasetItem] = []
    @State private var isStarting: Bool = false
    @State private var errorMessage: String?

    private let trainingTypes = ["LoRA/QLoRA", "Full Finetuning", "Continued Pretraining"]
    private let optimizers = ["adamw_8bit", "adamw_torch", "paged_adamw_8bit", "sgd"]
    private let schedulers = ["linear", "cosine", "constant", "constant_with_warmup"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Model & Dataset") {
                    TextField("Project Name (optional)", text: $projectName)
                    TextField("Base Model (HF Repo or Local Path)", text: $modelName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Dataset (HF Repo or Local File)", text: $datasetName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    if !localDatasets.isEmpty {
                        Picker("Pick Local Dataset", selection: $datasetName) {
                            Text("Custom…").tag(datasetName)
                            ForEach(localDatasets) { ds in
                                Text(ds.displayName).tag(ds.path ?? ds.displayName)
                            }
                        }
                    }

                    Picker("Method", selection: $trainingType) {
                        ForEach(trainingTypes, id: \.self) { Text($0).tag($0) }
                    }
                    Toggle("Load Base in 4-bit (QLoRA)", isOn: $loadIn4Bit)
                    Stepper("Max Seq Length: \(maxSeqLength)", value: $maxSeqLength, in: 512...32768, step: 512)
                }

                if trainingType == "LoRA/QLoRA" {
                    Section("LoRA Architecture") {
                        Picker("Rank (r)", selection: $loraR) {
                            ForEach([8, 16, 32, 64, 128], id: \.self) { Text("\($0)").tag($0) }
                        }
                        Picker("Alpha", selection: $loraAlpha) {
                            ForEach([8, 16, 32, 64, 128], id: \.self) { Text("\($0)").tag($0) }
                        }
                        Toggle("Use rsLoRA", isOn: $useRSLoRA)
                        Toggle("Use DoRA", isOn: $useDoRA)
                    }
                }

                Section("Training Schedule") {
                    HStack {
                        Text("Learning Rate")
                        Spacer()
                        TextField("0.0002", text: $learningRateText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Stepper("Batch Size: \(batchSize)", value: $batchSize, in: 1...64)
                    Stepper("Grad Accumulation: \(gradAccum)", value: $gradAccum, in: 1...64)
                    Stepper(String(format: "Epochs: %.1f", epochs), value: $epochs, in: 0.5...20, step: 0.5)
                    HStack {
                        Text("Max Steps (optional)")
                        Spacer()
                        TextField("Auto", text: $maxStepsText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("Optimizer", selection: $optimizer) {
                        ForEach(optimizers, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("LR Scheduler", selection: $scheduler) {
                        ForEach(schedulers, id: \.self) { Text($0).tag($0) }
                    }
                    Toggle("Sequence Packing", isOn: $packing)
                }

                Section("Logging") {
                    Toggle("Weights & Biases (W&B)", isOn: $enableWandb)
                    if enableWandb {
                        TextField("W&B Project Name", text: $wandbProject)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).font(.caption).foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        Task { await startTraining() }
                    } label: {
                        HStack {
                            Spacer()
                            if isStarting {
                                ProgressView().tint(.white)
                            } else {
                                Label("Launch Training on Server", systemImage: "flame.fill")
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .listRowBackground(UnslothTheme.emerald)
                    .foregroundStyle(.white)
                    .disabled(isStarting || modelName.isEmpty || datasetName.isEmpty)
                }
            }
            .navigationTitle("Configure Fine-Tune")
            .navigationBarTitleDisplayMode(.inline)
            .dismissableKeyboard()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task {
                if let active = appState.inferenceStatus?.active_model, !active.isEmpty {
                    modelName = active
                }
                if let client = appState.apiClient,
                   let resp = try? await client.request(LocalDatasetsResponse.self, path: "/api/datasets/local") {
                    localDatasets = resp.datasets ?? []
                }
            }
        }
    }

    private func startTraining() async {
        guard let client = appState.apiClient else { return }
        isStarting = true
        errorMessage = nil
        defer { isStarting = false }

        let lr = Double(learningRateText) ?? 2e-4
        let maxSteps = Int(maxStepsText)

        let req = TrainingStartRequest(
            model_name: modelName.trimmingCharacters(in: .whitespacesAndNewlines),
            project_name: projectName.isEmpty ? nil : projectName,
            training_type: trainingType,
            load_in_4bit: loadIn4Bit,
            max_seq_length: maxSeqLength,
            dataset_name: datasetName.trimmingCharacters(in: .whitespacesAndNewlines),
            num_train_epochs: maxSteps == nil ? epochs : nil,
            max_steps: maxSteps,
            learning_rate: lr,
            batch_size: batchSize,
            gradient_accumulation_steps: gradAccum,
            optim: optimizer,
            lr_scheduler_type: scheduler,
            packing: packing,
            use_lora: trainingType == "LoRA/QLoRA",
            lora_r: loraR,
            lora_alpha: loraAlpha,
            lora_dropout: loraDropout,
            use_rslora: useRSLoRA,
            use_dora: useDoRA,
            enable_wandb: enableWandb,
            wandb_project: wandbProject.isEmpty ? nil : wandbProject
        )

        do {
            try await client.requestVoid(path: "/api/train/start", method: "POST", body: req)
            onStarted()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
