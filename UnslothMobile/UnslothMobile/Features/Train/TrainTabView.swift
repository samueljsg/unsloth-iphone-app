import Charts
import SwiftUI

struct TrainTabView: View {
    @Bindable var appState: AppState

    @State private var selectedSection: Int = 0
    @State private var metrics: TrainingMetricsResponse?
    @State private var runs: [TrainingRunRecord] = []
    @State private var showNewRunSheet: Bool = false
    @State private var exportCheckpointPath: String?
    @State private var showExportSheet: Bool = false
    @State private var pollTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Train Section", selection: $selectedSection) {
                    Text("Monitor").tag(0)
                    Text("Datasets & RAG").tag(1)
                    Text("History").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)

                if selectedSection == 0 {
                    trainingMonitorView
                } else if selectedSection == 1 {
                    DatasetsRAGView(appState: appState)
                } else {
                    trainingHistoryView
                }
            }
            .navigationTitle("Fine-Tuning")
            .dismissableKeyboard()
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        exportCheckpointPath = appState.trainingStatus?.output_dir ?? runs.first?.output_dir
                        showExportSheet = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Export Model")

                    Button {
                        showNewRunSheet = true
                    } label: {
                        Label("New Run", systemImage: "plus.circle.fill")
                    }
                }
            }
            .sheet(isPresented: $showNewRunSheet) {
                TrainingConfigView(appState: appState) {
                    showNewRunSheet = false
                    selectedSection = 0
                    Task { await refreshTrainingState() }
                }
            }
            .sheet(isPresented: $showExportSheet) {
                ExportSheetView(appState: appState, initialCheckpoint: exportCheckpointPath ?? "")
            }
            .task {
                await refreshTrainingState()
                startLivePolling()
            }
            .onDisappear {
                pollTask?.cancel()
            }
        }
    }

    private var trainingMonitorView: some View {
        ScrollView {
            VStack(spacing: 14) {
                let status = appState.trainingStatus

                // Active Status Card
                SectionCard("Active Training Pipeline", icon: "flame.fill") {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(status?.model_name ?? "No Active Job")
                                .font(.headline)
                                .lineLimit(2)
                            if let ds = status?.dataset_name {
                                Text("Dataset: \(ds)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        StatusPill(
                            text: (status?.phase ?? "idle").replacingOccurrences(of: "_", with: " ").capitalized,
                            color: phaseColor(status?.phase ?? "idle")
                        )
                    }

                    if let msg = status?.message, !msg.isEmpty {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let err = status?.error, !err.isEmpty {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    if status?.is_training_running == true || (status?.total_steps ?? 0) > 0 {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: status?.progressFraction ?? 0)
                                .tint(UnslothTheme.emerald)
                            HStack {
                                Text("Step \(status?.current_step ?? 0) / \(status?.total_steps ?? 0)")
                                Spacer()
                                if let loss = status?.loss ?? metrics?.current_loss {
                                    Text(String(format: "Loss %.4f", loss))
                                }
                                if let eta = status?.eta_seconds, eta > 0 {
                                    Text("ETA \(formatDuration(eta))")
                                }
                            }
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 10) {
                        if status?.is_training_running == true {
                            Button(role: .destructive) {
                                Task { await stopTraining() }
                            } label: {
                                Label("Stop", systemImage: "stop.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            Button {
                                showNewRunSheet = true
                            } label: {
                                Label("Start New Fine-Tune", systemImage: "play.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)

                            Button("Reset") {
                                Task { await resetTraining() }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

                // Live Loss Curve (Swift Charts)
                SectionCard("Training Loss Curve", icon: "chart.xyaxis.line") {
                    let history = metrics?.loss_history ?? []
                    if history.isEmpty {
                        Text("Loss curve will plot live here once steps begin.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 150)
                    } else {
                        Chart(history) { point in
                            LineMark(
                                x: .value("Step", point.step),
                                y: .value("Loss", point.loss)
                            )
                            .foregroundStyle(UnslothTheme.emerald)
                            .interpolationMethod(.catmullRom)

                            AreaMark(
                                x: .value("Step", point.step),
                                y: .value("Loss", point.loss)
                            )
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [UnslothTheme.emerald.opacity(0.28), .clear],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        }
                        .frame(height: 190)

                        HStack {
                            if let cur = metrics?.current_loss {
                                LabeledContent("Current", value: String(format: "%.4f", cur))
                            }
                            Spacer()
                            if let minL = metrics?.min_loss {
                                LabeledContent("Best", value: String(format: "%.4f", minL))
                            }
                        }
                        .font(.caption.monospacedDigit())
                    }
                }

                // Quick Actions Card
                SectionCard("Post-Training Actions", icon: "shippingbox.fill") {
                    HStack(spacing: 10) {
                        Button {
                            exportCheckpointPath = status?.output_dir ?? runs.first?.output_dir
                            showExportSheet = true
                        } label: {
                            Label("Export GGUF / LoRA", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            appState.selectedTab = .models
                        } label: {
                            Label("Test in Chat", systemImage: "bubble.left.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding(14)
        }
        .background(UnslothTheme.background)
        .refreshable {
            await refreshTrainingState()
        }
    }

    private var trainingHistoryView: some View {
        List {
            if runs.isEmpty {
                ContentUnavailableView(
                    "No Past Runs",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Completed fine-tuning jobs on your server will appear here.")
                )
            } else {
                ForEach(runs) { run in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(run.project_name ?? run.model_name ?? run.id)
                                .font(.headline)
                                .lineLimit(1)
                            Spacer()
                            StatusPill(
                                text: (run.status ?? "done").capitalized,
                                color: phaseColor(run.status ?? "completed")
                            )
                        }
                        if let model = run.model_name {
                            Text(model).font(.caption).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 12) {
                            if let ds = run.dataset_name { Text(ds) }
                            if let loss = run.final_loss { Text(String(format: "Loss %.4f", loss)) }
                            if let steps = run.total_steps { Text("\(steps) steps") }
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                        if let outDir = run.output_dir {
                            Button {
                                exportCheckpointPath = outDir
                                showExportSheet = true
                            } label: {
                                Label("Export Checkpoint", systemImage: "square.and.arrow.up")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            Task { await deleteRun(run.id) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .refreshable {
            await refreshTrainingState()
        }
    }

    private func phaseColor(_ phase: String) -> Color {
        switch phase.lowercased() {
        case "training", "training_drafter", "loading_model", "loading_dataset", "configuring":
            return UnslothTheme.emerald
        case "completed":
            return .blue
        case "error":
            return .red
        case "stopped":
            return .orange
        default:
            return .secondary
        }
    }

    private func formatDuration(_ seconds: Double) -> String {
        let s = Int(seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let rem = s % 60
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m \(rem)s" }
        return "\(rem)s"
    }

    private func startLivePolling() {
        pollTask?.cancel()
        pollTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { break }
                if appState.trainingStatus?.is_training_running == true {
                    await refreshTrainingState()
                }
            }
        }
    }

    private func refreshTrainingState() async {
        guard let client = appState.apiClient else { return }
        await appState.refreshGlobalStatus()
        async let metricsTask: TrainingMetricsResponse? = try? client.request(TrainingMetricsResponse.self, path: "/api/train/metrics")
        async let runsTask: TrainingRunsResponse? = try? client.request(TrainingRunsResponse.self, path: "/api/train/runs")

        let (m, r) = await (metricsTask, runsTask)
        if let m { metrics = m }
        if let r { runs = r.runs }
    }

    private func stopTraining() async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/train/stop", method: "POST")
        await refreshTrainingState()
    }

    private func resetTraining() async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/train/reset", method: "POST")
        await refreshTrainingState()
    }

    private func deleteRun(_ id: String) async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/train/runs/\(id)", method: "DELETE")
        runs.removeAll { $0.id == id }
    }
}
