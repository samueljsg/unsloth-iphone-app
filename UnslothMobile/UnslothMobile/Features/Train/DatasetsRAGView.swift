import SwiftUI
import UniformTypeIdentifiers

struct DatasetsRAGView: View {
    @Bindable var appState: AppState

    @State private var datasets: [LocalDatasetItem] = []
    @State private var knowledgeBases: [KnowledgeBaseItem] = []
    @State private var activeRecipeJob: DataRecipeJobStatus?
    @State private var showDatasetUploader: Bool = false
    @State private var showCreateKB: Bool = false
    @State private var newKBName: String = ""
    @State private var newKBDesc: String = ""

    // RAG Search & Document Upload
    @State private var selectedKBForUpload: KnowledgeBaseItem?
    @State private var showRAGDocUploader: Bool = false
    @State private var ragSearchQuery: String = ""
    @State private var ragResults: [RAGSearchChunk] = []
    @State private var statusBanner: String?

    var body: some View {
        List {
            if let statusBanner {
                Section {
                    Text(statusBanner)
                        .font(.caption)
                        .foregroundStyle(UnslothTheme.emerald)
                }
            }

            if let job = activeRecipeJob, let st = job.status, st != "idle" && st != "completed" {
                Section("Active Data Recipe Job") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(job.message ?? "Generating synthetic dataset…")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            StatusPill(text: st.capitalized, color: UnslothTheme.emerald)
                        }
                        if let prog = job.progress {
                            ProgressView(value: prog)
                        }
                    }
                }
            }

            // Local Training Datasets
            Section {
                if datasets.isEmpty {
                    Text("No uploaded datasets yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(datasets) { ds in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(ds.displayName).font(.subheadline.weight(.medium))
                                Spacer()
                                Text(ds.formattedSize).font(.caption2).foregroundStyle(.secondary)
                            }
                            HStack(spacing: 10) {
                                if let fmt = ds.format { Text(fmt) }
                                if let rows = ds.num_rows { Text("\(rows) rows") }
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Training Datasets (\(datasets.count))")
                    Spacer()
                    Button {
                        showDatasetUploader = true
                    } label: {
                        Label("Upload", systemImage: "arrow.up.doc")
                            .font(.caption)
                    }
                }
            }

            // RAG Knowledge Bases
            Section {
                if knowledgeBases.isEmpty {
                    Text("Create a Knowledge Base to chat over PDFs, docs, and notes.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(knowledgeBases) { kb in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(kb.name).font(.subheadline.weight(.semibold))
                                if let desc = kb.description, !desc.isEmpty {
                                    Text(desc).font(.caption2).foregroundStyle(.secondary)
                                }
                                Text("\(kb.document_count ?? 0) docs · \(kb.chunk_count ?? 0) chunks")
                                    .font(.caption2)
                                    .foregroundStyle(UnslothTheme.emerald)
                            }
                            Spacer()
                            Button {
                                selectedKBForUpload = kb
                                showRAGDocUploader = true
                            } label: {
                                Label("Add Doc", systemImage: "doc.badge.plus")
                                    .font(.caption2)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                Task { await deleteKB(kb) }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            } header: {
                HStack {
                    Text("RAG Knowledge Bases (\(knowledgeBases.count))")
                    Spacer()
                    Button {
                        showCreateKB = true
                    } label: {
                        Label("New KB", systemImage: "plus")
                            .font(.caption)
                    }
                }
            }

            // Semantic RAG Search Tester
            Section("Test RAG Semantic Search") {
                HStack {
                    TextField("Search across knowledge bases…", text: $ragSearchQuery)
                    Button("Search") {
                        Task { await runRAGSearch() }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(ragSearchQuery.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                ForEach(ragResults) { chunk in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(chunk.filename ?? "Document")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            if let score = chunk.score {
                                Text(String(format: "%.2f", score))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(UnslothTheme.emerald)
                            }
                        }
                        Text(chunk.displayText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(4)
                    }
                }
            }
        }
        .refreshable {
            await loadAll()
        }
        .task {
            await loadAll()
        }
        .fileImporter(
            isPresented: $showDatasetUploader,
            allowedContentTypes: [.json, .commaSeparatedText, .plainText, .pdf, .data]
        ) { result in
            if case .success(let url) = result {
                Task { await uploadDatasetFile(url) }
            }
        }
        .fileImporter(
            isPresented: $showRAGDocUploader,
            allowedContentTypes: [.pdf, .plainText, .json, .commaSeparatedText, .data]
        ) { result in
            if case .success(let url) = result, let kb = selectedKBForUpload {
                Task { await uploadRAGDoc(url, to: kb) }
            }
        }
        .sheet(isPresented: $showCreateKB) {
            NavigationStack {
                Form {
                    TextField("Knowledge Base Name", text: $newKBName)
                    TextField("Description (optional)", text: $newKBDesc)
                }
                .navigationTitle("New Knowledge Base")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showCreateKB = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Create") { Task { await createKB() } }
                            .disabled(newKBName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private func loadAll() async {
        guard let client = appState.apiClient else { return }
        async let dsTask: LocalDatasetsResponse? = try? client.request(LocalDatasetsResponse.self, path: "/api/datasets/local")
        async let kbTask: KnowledgeBaseListResponse? = try? client.request(KnowledgeBaseListResponse.self, path: "/api/rag/knowledge-bases")
        async let recipeTask: DataRecipeJobStatus? = try? client.request(DataRecipeJobStatus.self, path: "/api/data-recipe/jobs/current")

        let (ds, kb, rec) = await (dsTask, kbTask, recipeTask)
        if let ds { datasets = ds.datasets ?? [] }
        if let kb { knowledgeBases = kb.all }
        activeRecipeJob = rec
    }

    private func uploadDatasetFile(_ url: URL) async {
        guard let client = appState.apiClient else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return }

        do {
            _ = try await client.uploadMultipart(
                DatasetUploadResponse.self,
                path: "/api/datasets/upload",
                fileName: url.lastPathComponent,
                mimeType: "application/octet-stream",
                fileData: data
            )
            statusBanner = "Uploaded dataset \(url.lastPathComponent)"
            await loadAll()
        } catch {
            statusBanner = "Upload failed: \(error.localizedDescription)"
        }
    }

    private func createKB() async {
        guard let client = appState.apiClient else { return }
        if let created = try? await client.request(
            KnowledgeBaseItem.self,
            path: "/api/rag/knowledge-bases",
            method: "POST",
            body: CreateKnowledgeBaseRequest(name: newKBName, description: newKBDesc)
        ) {
            knowledgeBases.insert(created, at: 0)
            newKBName = ""
            newKBDesc = ""
            showCreateKB = false
        }
    }

    private func deleteKB(_ kb: KnowledgeBaseItem) async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/rag/knowledge-bases/\(kb.id)", method: "DELETE")
        knowledgeBases.removeAll { $0.id == kb.id }
    }

    private func uploadRAGDoc(_ url: URL, to kb: KnowledgeBaseItem) async {
        guard let client = appState.apiClient else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return }

        do {
            _ = try await client.uploadMultipart(
                RAGDocumentItem.self,
                path: "/api/rag/knowledge-bases/\(kb.id)/documents",
                fileName: url.lastPathComponent,
                mimeType: "application/octet-stream",
                fileData: data
            )
            statusBanner = "Added \(url.lastPathComponent) to \(kb.name)"
            await loadAll()
        } catch {
            statusBanner = "RAG upload failed: \(error.localizedDescription)"
        }
    }

    private func runRAGSearch() async {
        guard let client = appState.apiClient else { return }
        let ids = knowledgeBases.map(\.id)
        if let resp = try? await client.request(
            RAGSearchResponse.self,
            path: "/api/rag/search",
            method: "POST",
            body: RAGSearchRequest(query: ragSearchQuery, knowledge_base_ids: ids.isEmpty ? nil : ids)
        ) {
            ragResults = resp.allResults
        }
    }
}
