import SwiftUI

struct ExportSheetView: View {
    @Bindable var appState: AppState
    let initialCheckpoint: String
    @Environment(\.dismiss) private var dismiss

    @State private var checkpointPath: String = ""
    @State private var exportFormat: String = "gguf" // gguf | lora | merged_16bit
    @State private var ggufQuant: String = "Q4_K_M"
    @State private var saveDirectory: String = "exports/mobile_export"
    @State private var pushToHub: Bool = false
    @State private var hfRepoID: String = ""

    @State private var isExporting: Bool = false
    @State private var logs: [String] = []
    @State private var errorMessage: String?

    private let ggufQuants = ["Q4_K_M", "Q5_K_M", "Q6_K", "Q8_0", "Q4_0", "Q3_K_M", "F16", "BF16"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Checkpoint") {
                    TextField("Checkpoint / Output Directory", text: $checkpointPath)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.subheadline.monospaced())
                }

                Section("Export Format") {
                    Picker("Target", selection: $exportFormat) {
                        Text("GGUF (llama.cpp)").tag("gguf")
                        Text("Merged 16-bit").tag("merged_16bit")
                        Text("LoRA Adapter Only").tag("lora")
                    }
                    .pickerStyle(.segmented)

                    if exportFormat == "gguf" {
                        Picker("Quantization", selection: $ggufQuant) {
                            ForEach(ggufQuants, id: \.self) { Text($0).tag($0) }
                        }
                    }

                    TextField("Save Directory on Server", text: $saveDirectory)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("Hugging Face Hub") {
                    Toggle("Push Export to Hugging Face Hub", isOn: $pushToHub)
                    if pushToHub {
                        TextField("username/my-finetuned-model", text: $hfRepoID)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).font(.caption).foregroundStyle(.red)
                    }
                }

                if !logs.isEmpty {
                    Section("Export Logs") {
                        ScrollView {
                            Text(logs.joined(separator: "\n"))
                                .font(.caption2.monospaced())
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 160)
                    }
                }

                Section {
                    Button {
                        Task { await runExport() }
                    } label: {
                        HStack {
                            Spacer()
                            if isExporting {
                                ProgressView().tint(.white)
                                Text("Exporting…").padding(.leading, 8)
                            } else {
                                Label("Start Export", systemImage: "shippingbox.fill")
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .listRowBackground(UnslothTheme.emerald)
                    .foregroundStyle(.white)
                    .disabled(isExporting || saveDirectory.isEmpty)
                }
            }
            .navigationTitle("Export Model")
            .navigationBarTitleDisplayMode(.inline)
            .dismissableKeyboard()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear {
                if checkpointPath.isEmpty {
                    checkpointPath = initialCheckpoint
                }
            }
        }
    }

    private func runExport() async {
        guard let client = appState.apiClient else { return }
        isExporting = true
        errorMessage = nil
        logs = ["Starting export…"]
        defer { isExporting = false }

        do {
            if !checkpointPath.trimmingCharacters(in: .whitespaces).isEmpty {
                logs.append("Loading checkpoint \(checkpointPath)…")
                try await client.requestVoid(
                    path: "/api/export/load-checkpoint",
                    method: "POST",
                    body: ExportLoadCheckpointRequest(checkpoint_path: checkpointPath),
                    timeout: 600
                )
            }

            if exportFormat == "gguf" {
                logs.append("Converting to GGUF (\(ggufQuant))…")
                let resp = try await client.request(
                    ExportActionResponse.self,
                    path: "/api/export/export/gguf",
                    method: "POST",
                    body: ExportGGUFRequest(
                        save_directory: saveDirectory,
                        quantization_method: ggufQuant,
                        push_to_hub: pushToHub,
                        repo_id: pushToHub ? hfRepoID : nil
                    ),
                    timeout: 600
                )
                logs.append(resp.message ?? "GGUF export finished: \(resp.output_path ?? saveDirectory)")
            } else {
                logs.append("Exporting \(exportFormat)…")
                let resp = try await client.request(
                    ExportActionResponse.self,
                    path: "/api/export/export/lora",
                    method: "POST",
                    body: ExportLoRARequest(
                        save_directory: saveDirectory,
                        push_to_hub: pushToHub,
                        repo_id: pushToHub ? hfRepoID : nil,
                        save_method: exportFormat
                    ),
                    timeout: 600
                )
                logs.append(resp.message ?? "Export finished: \(resp.output_path ?? saveDirectory)")
            }
            NotificationManager.shared.notify(title: "Model Export Complete", body: "Saved to \(saveDirectory)")
        } catch {
            errorMessage = error.localizedDescription
            logs.append("Error: \(error.localizedDescription)")
        }
    }
}
