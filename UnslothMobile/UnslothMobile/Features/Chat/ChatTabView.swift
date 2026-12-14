import SwiftUI

struct ChatTabView: View {
    @Bindable var appState: AppState

    @State private var threads: [StudioChatThread] = []
    @State private var projects: [ChatProject] = []
    @State private var selectedThread: StudioChatThread?
    @State private var selectedProjectFilter: ChatProject?
    @State private var showThreadsSheet: Bool = false
    @State private var showProjectsSheet: Bool = false
    @State private var showModelQuickPicker: Bool = false
    @State private var showHubSearch: Bool = false
    @State private var searchText: String = ""
    @State private var isLoadingThreads: Bool = false

    var filteredThreads: [StudioChatThread] {
        threads.filter { thread in
            if thread.archived == true { return false }
            if let proj = selectedProjectFilter, thread.projectId != proj.id {
                return false
            }
            if !searchText.isEmpty {
                return thread.title.localizedCaseInsensitiveContains(searchText)
            }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            ChatThreadView(
                appState: appState,
                thread: $selectedThread,
                onThreadsChanged: { Task { await loadThreadsAndProjects() } }
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showThreadsSheet = true
                    } label: {
                        Image(systemName: "sidebar.left")
                    }
                    .accessibilityLabel("Chat History")
                }

                ToolbarItem(placement: .principal) {
                    Button {
                        showModelQuickPicker = true
                    } label: {
                        VStack(spacing: 1) {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill((appState.inferenceStatus?.active_model != nil || !appState.loadedModels.isEmpty) ? UnslothTheme.emerald : .orange)
                                    .frame(width: 7, height: 7)
                                Text(shortModelName(appState.activeModelName))
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            if let routeLabel = routeSublabel {
                                Text(routeLabel)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if selectedThread != nil {
                        Button {
                            NotificationCenter.default.post(name: .unslothRefreshActiveThread, object: nil)
                            Task { await loadThreadsAndProjects() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .accessibilityLabel("Refresh Chat")
                    }

                    Button {
                        showProjectsSheet = true
                    } label: {
                        Image(systemName: "folder")
                    }
                    .accessibilityLabel("Projects")

                    Button {
                        createNewLocalThread()
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel("New Chat")
                }
            }
            .sheet(isPresented: $showThreadsSheet) {
                threadsDrawerSheet
            }
            .onChange(of: showThreadsSheet) { _, isPresented in
                if isPresented {
                    Task { await loadThreadsAndProjects() }
                }
            }
            .sheet(isPresented: $showProjectsSheet) {
                ProjectsView(appState: appState, projects: $projects) { chosenProject in
                    selectedProjectFilter = chosenProject
                    showProjectsSheet = false
                    showThreadsSheet = true
                }
            }
            .sheet(isPresented: $showModelQuickPicker) {
                quickModelPickerSheet
            }
            .sheet(isPresented: $showHubSearch) {
                HubModelSearchSheet(appState: appState, initialCategory: .llm) {
                    Task { await appState.refreshGlobalStatus() }
                }
            }
            .task {
                await loadThreadsAndProjects()
            }
            .onChange(of: appState.activeChatThreadID) { _, newID in
                guard let newID else { return }
                Task {
                    await loadThreadsAndProjects()
                    if let match = threads.first(where: { $0.id == newID }) {
                        selectedThread = match
                    }
                }
            }
        }
    }

    private var routeSublabel: String? {
        if let vram = appState.inferenceStatus?.resident_mib, vram > 0 {
            let gb = Double(vram) / 1024.0
            return String(format: "%.1f GB VRAM", gb)
        }
        return appState.connection.activeRoute.isConnected ? nil : appState.connection.activeRoute.label
    }

    private var threadsDrawerSheet: some View {
        NavigationStack {
            List {
                if !projects.isEmpty {
                    Section("Project Filter") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                Button("All Chats") {
                                    selectedProjectFilter = nil
                                }
                                .buttonStyle(.bordered)
                                .tint(selectedProjectFilter == nil ? UnslothTheme.emerald : .secondary)

                                ForEach(projects) { project in
                                    Button(project.name) {
                                        selectedProjectFilter = project
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(selectedProjectFilter?.id == project.id ? UnslothTheme.emerald : .secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    }
                }

                Section("Conversations (\(filteredThreads.count))") {
                    if isLoadingThreads && filteredThreads.isEmpty {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    } else if filteredThreads.isEmpty {
                        ContentUnavailableView(
                            "No Conversations",
                            systemImage: "bubble.left.and.bubble.right",
                            description: Text("Start a new chat with your loaded Unsloth model.")
                        )
                    } else {
                        ForEach(filteredThreads) { thread in
                            Button {
                                selectedThread = thread
                                showThreadsSheet = false
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(thread.title)
                                            .font(.body.weight(selectedThread?.id == thread.id ? .semibold : .regular))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(thread.displayDate, style: .relative)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let model = thread.modelId, !model.isEmpty {
                                        Text(shortModelName(model))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    Task { await deleteThread(thread) }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                Button {
                                    Task { await forkThread(thread) }
                                } label: {
                                    Label("Fork", systemImage: "tuningfork")
                                }
                                .tint(.indigo)
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search chats")
            .navigationTitle("Chat History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("New Chat") {
                        createNewLocalThread()
                        showThreadsSheet = false
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Task { await loadThreadsAndProjects() }
                    } label: {
                        if isLoadingThreads {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .accessibilityLabel("Refresh Conversations")
                    .disabled(isLoadingThreads)

                    Button("Done") { showThreadsSheet = false }
                }
            }
            .dismissableKeyboard()
            .refreshable {
                await loadThreadsAndProjects()
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var quickModelPickerSheet: some View {
        NavigationStack {
            List {
                Section("Currently Loaded") {
                    if appState.loadedModels.isEmpty {
                        Text("No model loaded in VRAM")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(appState.loadedModels) { model in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(model.displayName)
                                        .font(.subheadline.weight(.medium))
                                    HStack(spacing: 8) {
                                        if let q = model.resolvedQuant {
                                            Text(q)
                                        }
                                        if let ctx = model.context_length {
                                            Text("Ctx \(ctx)")
                                        }
                                        if let eng = model.engine {
                                            Text(eng)
                                        }
                                        if let mib = model.resident_mib {
                                            Text(String(format: "%.1f GB", Double(mib) / 1024.0))
                                        }
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if appState.inferenceStatus?.active_model == model.resolvedModelID || appState.loadedModels.count == 1 {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(UnslothTheme.emerald)
                                }
                            }
                        }
                    }
                }

                Section {
                    Button {
                        showModelQuickPicker = false
                        showHubSearch = true
                    } label: {
                        Label("Search Hugging Face Models…", systemImage: "magnifyingglass")
                    }

                    Button {
                        showModelQuickPicker = false
                        appState.selectedTab = .models
                    } label: {
                        Label("Load or Manage Local Models…", systemImage: "cpu")
                    }
                }
            }
            .navigationTitle("Active Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showModelQuickPicker = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func createNewLocalThread() {
        selectedThread = nil
    }

    private func loadThreadsAndProjects() async {
        guard let client = appState.apiClient else { return }
        isLoadingThreads = true
        defer { isLoadingThreads = false }

        async let threadsResp: ChatThreadListResponse? = try? client.request(ChatThreadListResponse.self, path: "/api/chat/threads")
        async let projResp: ChatProjectListResponse? = try? client.request(ChatProjectListResponse.self, path: "/api/chat/projects")

        let (tRes, pRes) = await (threadsResp, projResp)
        if let tRes {
            threads = tRes.threads.sorted { ($0.updatedAt ?? $0.createdAt ?? 0) > ($1.updatedAt ?? $1.createdAt ?? 0) }
        }
        if let pRes {
            projects = pRes.projects
        }
    }

    private func deleteThread(_ thread: StudioChatThread) async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(
            path: "/api/chat/threads",
            method: "DELETE",
            queryItems: [URLQueryItem(name: "thread_id", value: thread.id)]
        )
        threads.removeAll { $0.id == thread.id }
        if selectedThread?.id == thread.id {
            selectedThread = nil
        }
    }

    private func forkThread(_ thread: StudioChatThread) async {
        guard let client = appState.apiClient else { return }
        struct ForkPayload: Encodable { let title: String }
        if let forked = try? await client.request(
            StudioChatThread.self,
            path: "/api/chat/threads/\(thread.id)/fork",
            method: "POST",
            body: ForkPayload(title: "\(thread.title) (Fork)")
        ) {
            threads.insert(forked, at: 0)
            selectedThread = forked
            showThreadsSheet = false
        }
    }

    private func shortModelName(_ full: String) -> String {
        if let last = full.split(separator: "/").last {
            return String(last)
        }
        return full
    }
}
