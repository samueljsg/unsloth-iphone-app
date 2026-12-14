import SwiftUI

struct ProjectsView: View {
    @Bindable var appState: AppState
    @Binding var projects: [ChatProject]
    var onSelectProject: (ChatProject) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showCreateSheet = false
    @State private var newName = ""
    @State private var newInstructions = ""
    @State private var inspectingProject: ChatProject?
    @State private var projectFiles: [ProjectFileEntry] = []

    var body: some View {
        NavigationStack {
            List {
                if projects.isEmpty {
                    ContentUnavailableView(
                        "No Projects",
                        systemImage: "folder.badge.plus",
                        description: Text("Organize chats, custom instructions, MCP servers, and server working folders into Projects.")
                    )
                } else {
                    ForEach(projects) { project in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Button {
                                    onSelectProject(project)
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(project.name)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        if let inst = project.instructions, !inst.isEmpty {
                                            Text(inst)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        }
                                        if let folder = project.workingFolderDisplay ?? project.workingFolder {
                                            Label(folder, systemImage: "folder")
                                                .font(.caption2)
                                                .foregroundStyle(UnslothTheme.emerald)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                Spacer()
                                Button {
                                    Task { await inspectFiles(project) }
                                } label: {
                                    Image(systemName: "doc.text.magnifyingglass")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                Task { await deleteProject(project) }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Projects")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showCreateSheet = true
                    } label: {
                        Label("New", systemImage: "plus")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showCreateSheet) {
                NavigationStack {
                    Form {
                        Section("Project Details") {
                            TextField("Project Name", text: $newName)
                            TextEditor(text: $newInstructions)
                                .frame(minHeight: 120)
                        }
                    }
                    .navigationTitle("New Project")
                    .navigationBarTitleDisplayMode(.inline)
                    .dismissableKeyboard()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showCreateSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Create") {
                                Task { await createProject() }
                            }
                            .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                }
                .presentationDetents([.medium])
            }
            .sheet(item: $inspectingProject) { proj in
                NavigationStack {
                    List(projectFiles) { entry in
                        HStack {
                            Image(systemName: entry.kind == "dir" ? "folder.fill" : "doc.text")
                                .foregroundStyle(entry.kind == "dir" ? UnslothTheme.emerald : .secondary)
                            Text(entry.name)
                                .font(.subheadline.monospaced())
                            Spacer()
                            if let size = entry.size {
                                Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .navigationTitle(proj.name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { inspectingProject = nil }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
            }
        }
    }

    private func createProject() async {
        guard let client = appState.apiClient else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let req = CreateChatProjectRequest(
            id: UUID().uuidString.lowercased(),
            name: newName.trimmingCharacters(in: .whitespacesAndNewlines),
            instructions: newInstructions,
            createdAt: nowMs,
            updatedAt: nowMs
        )
        if let created = try? await client.request(ChatProject.self, path: "/api/chat/projects", method: "POST", body: req) {
            projects.insert(created, at: 0)
            newName = ""
            newInstructions = ""
            showCreateSheet = false
        }
    }

    private func deleteProject(_ project: ChatProject) async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/chat/projects/\(project.id)", method: "DELETE")
        projects.removeAll { $0.id == project.id }
    }

    private func inspectFiles(_ project: ChatProject) async {
        guard let client = appState.apiClient else { return }
        if let listing = try? await client.request(ProjectFileListing.self, path: "/api/chat/projects/\(project.id)/files") {
            projectFiles = listing.entries
            inspectingProject = project
        }
    }
}
