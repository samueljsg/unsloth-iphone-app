import SwiftUI

struct ChatSettingsSheet: View {
    @Bindable var appState: AppState
    @Binding var config: ChatSamplingConfig
    @Environment(\.dismiss) private var dismiss

    @State private var knowledgeBases: [KnowledgeBaseItem] = []

    private let reasoningEfforts = ["none", "minimal", "low", "medium", "high", "max"]

    var body: some View {
        NavigationStack {
            Form {
                Section("System Prompt") {
                    TextEditor(text: $config.systemPrompt)
                        .frame(minHeight: 80)
                }

                Section("Sampling Parameters") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Temperature")
                            Spacer()
                            Text(String(format: "%.2f", config.temperature)).monospacedDigit()
                        }
                        Slider(value: $config.temperature, in: 0.0...2.0, step: 0.05)
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Top P")
                            Spacer()
                            Text(String(format: "%.2f", config.topP)).monospacedDigit()
                        }
                        Slider(value: $config.topP, in: 0.05...1.0, step: 0.05)
                    }

                    Stepper("Top K: \(config.topK)", value: $config.topK, in: -1...100, step: 5)
                    Stepper("Max Tokens: \(config.maxTokens)", value: $config.maxTokens, in: 256...32768, step: 256)

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Min P")
                            Spacer()
                            Text(String(format: "%.2f", config.minP)).monospacedDigit()
                        }
                        Slider(value: $config.minP, in: 0.0...0.5, step: 0.01)
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Repetition Penalty")
                            Spacer()
                            Text(String(format: "%.2f", config.repetitionPenalty)).monospacedDigit()
                        }
                        Slider(value: $config.repetitionPenalty, in: 1.0...2.0, step: 0.05)
                    }
                }

                Section("Reasoning & Thinking") {
                    Toggle("Enable Thinking", isOn: $config.enableThinking)
                    Picker("Reasoning Effort", selection: $config.reasoningEffort) {
                        ForEach(reasoningEfforts, id: \.self) { level in
                            Text(level.capitalized).tag(level)
                        }
                    }
                }

                Section("Agentic Tools & Capabilities") {
                    Toggle("Enable Tool Calling", isOn: $config.enableTools)
                    Toggle("Private Web Search", isOn: $config.webSearchEnabled)
                    Toggle("Sandboxed Python & Bash Execution", isOn: $config.codeSandboxEnabled)
                    Toggle("Browser Automation", isOn: $config.browserUseEnabled)
                    Toggle("Image Generation Tools", isOn: $config.imageToolsEnabled)
                    Toggle("MCP Servers", isOn: $config.mcpEnabled)
                    Toggle("Deep Research Mode", isOn: $config.deepResearchEnabled)
                    Toggle("Ask Before Running Tools", isOn: $config.confirmToolCalls)
                    Toggle("Personal Memory Context", isOn: $config.memoryEnabled)
                }

                if !knowledgeBases.isEmpty {
                    Section("RAG Knowledge Base Scope") {
                        Picker("Knowledge Base", selection: $config.selectedKnowledgeBaseId) {
                            Text("None").tag(Optional<String>.none)
                            ForEach(knowledgeBases) { kb in
                                Text(kb.name).tag(Optional(kb.id))
                            }
                        }
                    }
                }
            }
            .navigationTitle("Chat Parameters")
            .navigationBarTitleDisplayMode(.inline)
            .dismissableKeyboard()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                if let client = appState.apiClient,
                   let resp = try? await client.request(KnowledgeBaseListResponse.self, path: "/api/rag/knowledge-bases") {
                    knowledgeBases = resp.all
                }
            }
        }
    }
}
