import SwiftUI

struct CharactersView: View {
    @Bindable var appState: AppState

    @State private var characters: [CharacterItem] = []
    @State private var showCreateSheet = false
    @State private var name = ""
    @State private var tagline = ""
    @State private var description = ""
    @State private var systemPrompt = ""
    @State private var firstMessage = ""

    var body: some View {
        List {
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
                            if let client = appState.apiClient {
                                AuthenticatedImageView(
                                    client: client,
                                    path: "/api/characters/\(char.id)/avatar"
                                )
                                .frame(width: 48, height: 48)
                                .clipShape(Circle())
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

    private func loadCharacters() async {
        guard let client = appState.apiClient else { return }
        if let resp = try? await client.request(CharacterListResponse.self, path: "/api/characters") {
            characters = resp.all
        }
    }

    private func createCharacter() async {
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
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/characters/\(char.id)", method: "DELETE")
        characters.removeAll { $0.id == char.id }
    }

    private func startCharacterChat(_ char: CharacterItem) async {
        guard let client = appState.apiClient else { return }
        if let resp = try? await client.request(
            CharacterChatResponse.self,
            path: "/api/characters/chats",
            method: "POST",
            body: CreateCharacterChatRequest(character_id: char.id, persona_id: nil)
        ), let tid = resp.thread_id ?? resp.id {
            appState.activeChatThreadID = tid
            appState.selectedTab = .chat
        }
    }
}
