import SwiftUI
import UIKit

struct AutomationToolsView: View {
    @Bindable var appState: AppState

    @State private var segment = 0
    @State private var mcpServers: [MCPServerItem] = []
    @State private var skills: [StudioSkillItem] = []
    @State private var prompts: [SavedPromptEntry] = []
    @State private var tasks: [ScheduledTaskItem] = []
    @State private var providers: [ExternalProviderItem] = []

    @State private var showAddMCP = false
    @State private var newMCPName = ""
    @State private var newMCPURL = ""
    @State private var showAddTask = false
    @State private var newTaskName = ""
    @State private var newTaskPrompt = ""
    @State private var newTaskCron = "0 9 * * *"
    @State private var statusMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $segment) {
                Text("MCP").tag(0)
                Text("Skills").tag(1)
                Text("Prompts").tag(2)
                Text("Tasks").tag(3)
                Text("Providers").tag(4)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            List {
                if let statusMessage {
                    Section {
                        Text(statusMessage).font(.caption).foregroundStyle(UnslothTheme.emerald)
                    }
                }

                switch segment {
                case 0:
                    mcpSection
                case 1:
                    skillsSection
                case 2:
                    promptsSection
                case 3:
                    tasksSection
                default:
                    providersSection
                }
            }
            .refreshable { await loadAll() }
        }
        .navigationTitle("Tools & Integrations")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if segment == 0 {
                    Button { showAddMCP = true } label: { Image(systemName: "plus") }
                } else if segment == 3 {
                    Button { showAddTask = true } label: { Image(systemName: "plus") }
                }
            }
        }
        .task { await loadAll() }
        .sheet(isPresented: $showAddMCP) {
            NavigationStack {
                Form {
                    TextField("Server Name", text: $newMCPName)
                    TextField("SSE / HTTP URL", text: $newMCPURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                }
                .navigationTitle("Add MCP Server")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showAddMCP = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") { Task { await addMCP() } }
                            .disabled(newMCPName.isEmpty || newMCPURL.isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showAddTask) {
            NavigationStack {
                Form {
                    TextField("Task Name", text: $newTaskName)
                    TextField("Cron (e.g. 0 9 * * *)", text: $newTaskCron)
                        .font(.body.monospaced())
                    TextEditor(text: $newTaskPrompt)
                        .frame(minHeight: 100)
                }
                .navigationTitle("New Scheduled Task")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showAddTask = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Create") { Task { await addTask() } }
                            .disabled(newTaskName.isEmpty || newTaskPrompt.isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    @ViewBuilder
    private var mcpSection: some View {
        Section("MCP Servers (\(mcpServers.count))") {
            if mcpServers.isEmpty {
                Text("No MCP servers configured.").foregroundStyle(.secondary)
            } else {
                ForEach(mcpServers) { srv in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(srv.name).font(.subheadline.weight(.semibold))
                            Text(srv.url ?? srv.command ?? srv.transport ?? "mcp")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if let tools = srv.tool_count {
                            StatusPill(text: "\(tools) tools", color: UnslothTheme.emerald)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            Task { await deleteMCP(srv.id) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var skillsSection: some View {
        Section("Studio Skills (\(skills.count))") {
            if skills.isEmpty {
                Text("No skills installed on server.").foregroundStyle(.secondary)
            } else {
                ForEach(skills) { skill in
                    Toggle(isOn: Binding(
                        get: { skill.enabled ?? true },
                        set: { newValue in Task { await toggleSkill(skill, enabled: newValue) } }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(skill.name).font(.subheadline.weight(.medium))
                            if let desc = skill.description {
                                Text(desc).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var promptsSection: some View {
        Section("Saved Prompts (\(prompts.count))") {
            if prompts.isEmpty {
                Text("No saved prompts yet.").foregroundStyle(.secondary)
            } else {
                ForEach(prompts) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(entry.title).font(.subheadline.weight(.semibold))
                            Spacer()
                            Button {
                                UIPasteboard.general.string = entry.content
                                statusMessage = "Copied prompt \"\(entry.title)\""
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .buttonStyle(.borderless)
                        }
                        Text(entry.content)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var tasksSection: some View {
        Section("Scheduled Tasks (\(tasks.count))") {
            if tasks.isEmpty {
                Text("No scheduled tasks configured.").foregroundStyle(.secondary)
            } else {
                ForEach(tasks) { task in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(task.name).font(.subheadline.weight(.semibold))
                            Text(task.cron ?? task.schedule ?? "")
                                .font(.caption2.monospaced())
                                .foregroundStyle(UnslothTheme.emerald)
                            if let prompt = task.prompt {
                                Text(prompt).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                        Spacer()
                        Button("Run") {
                            Task { await runTaskNow(task.id) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            Task { await deleteTask(task.id) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var providersSection: some View {
        Section("Bridged External Providers (\(providers.count))") {
            if providers.isEmpty {
                Text("No external cloud providers bridged.").foregroundStyle(.secondary)
            } else {
                ForEach(providers) { prov in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(prov.name).font(.subheadline.weight(.semibold))
                            Text(prov.base_url ?? prov.provider_type ?? "")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        StatusPill(
                            text: prov.enabled == false ? "Disabled" : "Active",
                            color: prov.enabled == false ? .secondary : UnslothTheme.emerald
                        )
                    }
                }
            }
        }
    }

    private func loadAll() async {
        guard let client = appState.apiClient else { return }
        async let mTask: MCPServerListResponse? = try? client.request(MCPServerListResponse.self, path: "/api/mcp/servers/")
        async let sTask: StudioSkillsResponse? = try? client.request(StudioSkillsResponse.self, path: "/api/skills")
        async let pTask: SavedPromptsResponse? = try? client.request(SavedPromptsResponse.self, path: "/api/prompts/entries")
        async let tTask: ScheduledTasksResponse? = try? client.request(ScheduledTasksResponse.self, path: "/api/scheduled-tasks")
        async let prTask: ExternalProvidersResponse? = try? client.request(ExternalProvidersResponse.self, path: "/api/providers/")

        let (m, s, p, t, pr) = await (mTask, sTask, pTask, tTask, prTask)
        if let m { mcpServers = m.servers ?? [] }
        if let s { skills = s.skills ?? [] }
        if let p { prompts = p.entries ?? [] }
        if let t { tasks = t.tasks ?? [] }
        if let pr { providers = pr.providers ?? [] }
    }

    private func addMCP() async {
        guard let client = appState.apiClient else { return }
        let req = CreateMCPServerRequest(name: newMCPName, transport: "sse", url: newMCPURL, command: nil, enabled: true)
        try? await client.requestVoid(path: "/api/mcp/servers/", method: "POST", body: req)
        newMCPName = ""; newMCPURL = ""
        showAddMCP = false
        await loadAll()
    }

    private func deleteMCP(_ id: String) async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/mcp/servers/\(id)", method: "DELETE")
        mcpServers.removeAll { $0.id == id }
    }

    private func toggleSkill(_ skill: StudioSkillItem, enabled: Bool) async {
        guard let client = appState.apiClient else { return }
        struct ToggleReq: Encodable { let enabled: Bool }
        try? await client.requestVoid(path: "/api/skills/\(skill.name)/enabled", method: "PUT", body: ToggleReq(enabled: enabled))
        if let idx = skills.firstIndex(where: { $0.id == skill.id }) {
            skills[idx].enabled = enabled
        }
    }

    private func addTask() async {
        guard let client = appState.apiClient else { return }
        let req = CreateScheduledTaskRequest(name: newTaskName, prompt: newTaskPrompt, cron: newTaskCron, enabled: true)
        try? await client.requestVoid(path: "/api/scheduled-tasks", method: "POST", body: req)
        newTaskName = ""; newTaskPrompt = ""
        showAddTask = false
        await loadAll()
    }

    private func runTaskNow(_ id: String) async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/scheduled-tasks/\(id)/run", method: "POST")
        statusMessage = "Triggered scheduled task!"
    }

    private func deleteTask(_ id: String) async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/scheduled-tasks/\(id)", method: "DELETE")
        tasks.removeAll { $0.id == id }
    }
}
