import SwiftUI

struct CharactersView: View {
    @Bindable var appState: AppState

    private static let localCharactersKey = "unsloth.local.characters.v1"

    @State private var characters: [CharacterItem] = []
    @State private var usingLocalStorage: Bool = false
    @State private var showCreateSheet = false
    @State private var showHubSearch = false
    @State private var name = ""
    @State private var tagline = ""
    @State private var description = ""
    @State private var systemPrompt = ""
    @State private var firstMessage = ""

    private var hasChatModelLoaded: Bool {
        appState.inferenceStatus?.active_model != nil || !appState.loadedModels.isEmpty
    }

    var body: some View {
        List {
            Section("Chat Model") {
                HStack {
                    StatusPill(
                        text: hasChatModelLoaded ? "Loaded: \(appState.activeModelName)" : "No Chat Model Loaded",
                        color: hasChatModelLoaded ? UnslothTheme.emerald : .orange
                    )
                    Spacer()
                    Button {
                        showHubSearch = true
                    } label: {
                        Label("Search HF", systemImage: "magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                if usingLocalStorage {
                    Text("Saved on this iPhone (your Unsloth Studio server doesn't expose /api/characters).")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button {
                    showCreateSheet = true
                } label: {
                    Label("Create New Character", systemImage: "person.badge.plus")
                        .fontWeight(.semibold)
                }
            }

            Section("Characters (\(characters.count))") {
                if characters.isEmpty {
                    ContentUnavailableView(
                        "No Characters Yet",
                        systemImage: "person.2.wave.2",
                        description: Text("Create custom AI personas and start roleplay or specialized assistant chats.")
                    )
                } else {
                    ForEach(characters) { char in
                        HStack(spacing: 12) {
                            if !usingLocalStorage, let client = appState.apiClient {
                                AuthenticatedImageView(
                                    client: client,
                                    path: "/api/characters/\(char.id)/avatar"
                                )
                                .frame(width: 48, height: 48)
                                .clipShape(Circle())
                            } else {
                                ZStack {
                                    Circle().fill(UnslothTheme.emerald.opacity(0.18))
                                    Text(String(char.name.prefix(1)).uppercased())
                                        .font(.headline)
                                        .foregroundStyle(UnslothTheme.emerald)
                                }
                                .frame(width: 44, height: 44)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(char.name).font(.headline)
                                if let tag = char.tagline ?? char.description, !tag.isEmpty {
                                    Text(tag).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                            Spacer()
                            Button("Chat") {
                                Task { await startCharacterChat(char) }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                Task { await deleteCharacter(char) }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .refreshable { await loadCharacters() }
        .task { await loadCharacters() }
        .sheet(isPresented: $showHubSearch) {
            HubModelSearchSheet(appState: appState, initialCategory: .llm) {
                Task { await appState.refreshGlobalStatus() }
            }
        }
        .sheet(isPresented: $showCreateSheet) {
            NavigationStack {
                Form {
                    Section("Identity") {
                        TextField("Name", text: $name)
                        TextField("Tagline", text: $tagline)
                        TextField("Description", text: $description, axis: .vertical)
                    }
                    Section("System Prompt") {
                        TextEditor(text: $systemPrompt).frame(minHeight: 100)
                    }
                    Section("Opening Message") {
                        TextField("Hello! How can I help?", text: $firstMessage, axis: .vertical)
                    }
                }
                .navigationTitle("New Character")
                .navigationBarTitleDisplayMode(.inline)
                .dismissableKeyboard()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showCreateSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Create") { Task { await createCharacter() } }
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
    }

    private func loadLocalCharacters() -> [CharacterItem] {
        guard let data = UserDefaults.standard.data(forKey: Self.localCharactersKey),
              let decoded = try? JSONDecoder().decode([CharacterItem].self, from: data) else {
            return []
        }
        return decoded
    }

    private func saveLocalCharacters(_ list: [CharacterItem]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: Self.localCharactersKey)
        }
    }

    private func loadCharacters() async {
        guard let client = appState.apiClient else { return }
        if usingLocalStorage {
            characters = loadLocalCharacters()
            return
        }
        do {
            let resp = try await client.request(CharacterListResponse.self, path: "/api/characters")
            characters = resp.all
        } catch APIError.httpError(404, _) {
            usingLocalStorage = true
            characters = loadLocalCharacters()
        } catch {
            // Keep existing characters on transient errors
        }
    }

    private func createCharacter() async {
        if usingLocalStorage {
            let local = CharacterItem(
                id: UUID().uuidString.lowercased(),
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                tagline: tagline.isEmpty ? nil : tagline,
                description: description.isEmpty ? nil : description,
                system_prompt: systemPrompt.isEmpty ? nil : systemPrompt,
                first_message: firstMessage.isEmpty ? nil : firstMessage,
                tags: nil,
                created_at: .double(Date().timeIntervalSince1970)
            )
            characters.insert(local, at: 0)
            saveLocalCharacters(characters)
            name = ""; tagline = ""; description = ""; systemPrompt = ""; firstMessage = ""
            showCreateSheet = false
            return
        }
        guard let client = appState.apiClient else { return }
        let req = CreateCharacterRequest(
            name: name,
            tagline: tagline,
            description: description,
            system_prompt: systemPrompt,
            first_message: firstMessage
        )
        if let created = try? await client.request(CharacterItem.self, path: "/api/characters", method: "POST", body: req) {
            characters.insert(created, at: 0)
            name = ""; tagline = ""; description = ""; systemPrompt = ""; firstMessage = ""
            showCreateSheet = false
        }
    }

    private func deleteCharacter(_ char: CharacterItem) async {
        if usingLocalStorage {
            characters.removeAll { $0.id == char.id }
            saveLocalCharacters(characters)
            return
        }
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/characters/\(char.id)", method: "DELETE")
        characters.removeAll { $0.id == char.id }
    }

    private func startCharacterChat(_ char: CharacterItem) async {
        guard let client = appState.apiClient else { return }
        if !usingLocalStorage,
           let resp = try? await client.request(
               CharacterChatResponse.self,
               path: "/api/characters/chats",
               method: "POST",
               body: CreateCharacterChatRequest(character_id: char.id, persona_id: nil)
           ),
           let tid = resp.thread_id ?? resp.id {
            appState.activeChatThreadID = tid
            appState.selectedTab = .chat
            return
        }

        // Fallback: create a standard Unsloth Studio chat thread seeded with this character's opening message
        let newID = UUID().uuidString.lowercased()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let modelID = appState.inferenceStatus?.active_model ?? appState.loadedModels.first?.resolvedModelID ?? ""
        let req = CreateChatThreadRequest(
            id: newID,
            title: char.name,
            modelType: "base",
            modelId: modelID,
            projectId: nil,
            createdAt: nowMs,
            updatedAt: nowMs
        )
        if (try? await client.request(StudioChatThread.self, path: "/api/chat/threads", method: "POST", body: req)) != nil {
            if let intro = char.first_message, !intro.isEmpty {
                let msgID = UUID().uuidString.lowercased()
                let msg = StudioChatMessage(
                    id: msgID,
                    threadId: newID,
                    parentId: nil,
                    role: "assistant",
                    content: .array([.object(["type": .string("text"), "text": .string(intro)])]),
                    attachments: nil,
                    metadata: nil,
                    createdAt: nowMs
                )
                try? await client.requestVoid(
                    path: "/api/chat/threads/\(newID)/messages/\(msgID)",
                    method: "PUT",
                    body: msg
                )
            }
            appState.activeChatThreadID = newID
            appState.selectedTab = .chat
        }
    }
}
