import AVFoundation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension Notification.Name {
    static let unslothRefreshActiveThread = Notification.Name("unsloth.refreshActiveThread")
}

struct ChatThreadView: View {
    @Bindable var appState: AppState
    @Binding var thread: StudioChatThread?
    var onThreadsChanged: () -> Void

    @State private var messages: [LocalChatMessage] = []
    @State private var inputText: String = ""
    @State private var sampling = ChatSamplingConfig()
    @State private var isStreaming: Bool = false
    @State private var currentCancelID: String?
    @State private var streamTask: Task<Void, Never>?
    @State private var errorMessage: String?

    // Attachments & Voice
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showPhotoPicker: Bool = false
    @State private var attachedImageData: Data?
    @State private var attachedFileName: String?
    @State private var attachedFileText: String?
    @State private var showFileImporter: Bool = false
    @State private var showSettingsSheet: Bool = false
    @State private var showDebugConsole: Bool = false
    @State private var suppressNextThreadReloadID: String?
    @State private var prefillStatusText: String?
    @FocusState private var isComposerFocused: Bool

    // Voice Recording -> Whisper STT & Read Aloud TTS
    @State private var isRecordingVoice: Bool = false
    @State private var isTranscribing: Bool = false
    @State private var audioRecorder: AVAudioRecorder?
    @State private var recordingURL: URL?
    @State private var ttsPlayer: AVAudioPlayer?
    @State private var speakingMessageID: String?

    var body: some View {
        VStack(spacing: 0) {
            // Active Deep Research / Error Banner
            if let errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(errorMessage).font(.caption).lineLimit(3)
                    Spacer()
                    Button("Logs") { showDebugConsole = true }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    Button { self.errorMessage = nil } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.red.opacity(0.14))
                .foregroundStyle(.red)
            }

            // Messages Scroll Area
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 14) {
                        if messages.isEmpty {
                            emptyWelcomeView
                        } else {
                            ForEach(messages) { msg in
                                ChatMessageBubble(
                                    message: msg,
                                    prefillStatus: msg.isStreaming ? prefillStatusText : nil,
                                    isSpeaking: speakingMessageID == msg.id,
                                    onCopy: { UIPasteboard.general.string = msg.text },
                                    onSpeak: { Task { await speakMessage(msg) } },
                                    onToolDecision: { toolID, approved, always in
                                        Task { await sendToolConfirmation(toolID: toolID, approved: approved, alwaysAllow: always) }
                                    }
                                )
                                .id(msg.id)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 14)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    isComposerFocused = false
                }
                .refreshable {
                    await loadMessagesForCurrentThread()
                }
                .onChange(of: messages.last?.text) { _, _ in
                    if let lastID = messages.last?.id {
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
                .onChange(of: messages.last?.reasoning) { _, _ in
                    if let lastID = messages.last?.id {
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }

            Divider()

            // Quick Feature Toggles Bar (Thinking, Web Search, Tools, Deep Research, Settings)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    featureChip(title: "Think", icon: "brain", active: sampling.enableThinking) {
                        sampling.enableThinking.toggle()
                    }
                    featureChip(title: "Web", icon: "globe", active: sampling.webSearchEnabled) {
                        sampling.webSearchEnabled.toggle()
                    }
                    featureChip(title: "Tools", icon: "wrench.and.screwdriver", active: sampling.enableTools) {
                        sampling.enableTools.toggle()
                    }
                    featureChip(title: "Research", icon: "doc.text.magnifyingglass", active: sampling.deepResearchEnabled) {
                        sampling.deepResearchEnabled.toggle()
                    }
                    featureChip(title: "MCP", icon: "puzzlepiece.extension", active: sampling.mcpEnabled) {
                        sampling.mcpEnabled.toggle()
                    }
                    Button {
                        showSettingsSheet = true
                    } label: {
                        Label("Tune", systemImage: "slider.horizontal.3")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
            }

            // Attachment Preview Strip
            if attachedImageData != nil || attachedFileName != nil {
                HStack(spacing: 10) {
                    if let data = attachedImageData, let uiImage = UIImage(data: data) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(alignment: .topTrailing) {
                                Button {
                                    attachedImageData = nil
                                    selectedPhotoItem = nil
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.white, .black.opacity(0.7))
                                }
                                .offset(x: 4, y: -4)
                            }
                    }

                    if let fileName = attachedFileName {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.fill")
                                .foregroundStyle(UnslothTheme.emerald)
                            Text(fileName)
                                .font(.caption)
                                .lineLimit(1)
                            Button {
                                attachedFileName = nil
                                attachedFileText = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(UnslothTheme.surface, in: Capsule())
                    }
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }

            // Message Composer Bar
            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    Button {
                        showPhotoPicker = true
                    } label: {
                        Label("Photo / Vision Input", systemImage: "photo")
                    }
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Attach File (PDF, CSV, Code)", systemImage: "doc.badge.plus")
                    }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 6)

                TextField("Message Unsloth Studio…", text: $inputText, axis: .vertical)
                    .focused($isComposerFocused)
                    .lineLimit(1...6)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(UnslothTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                // Voice Input (Whisper STT)
                Button {
                    Task { await toggleVoiceRecording() }
                } label: {
                    if isTranscribing {
                        ProgressView().controlSize(.small)
                            .frame(width: 34, height: 34)
                    } else {
                        Image(systemName: isRecordingVoice ? "stop.circle.fill" : "mic.circle.fill")
                            .font(.title2)
                            .foregroundStyle(isRecordingVoice ? .red : .secondary)
                    }
                }
                .padding(.bottom, 6)

                // Send or Stop Button
                if isStreaming {
                    Button {
                        Task { await stopGeneration() }
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.red)
                    }
                    .padding(.bottom, 6)
                } else {
                    Button {
                        Task { await sendMessage() }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                            .foregroundStyle(canSend ? UnslothTheme.emerald : .secondary.opacity(0.4))
                    }
                    .disabled(!canSend)
                    .padding(.bottom, 6)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(uiColor: .systemBackground))
        }
        .dismissableKeyboard()
        .onReceive(NotificationCenter.default.publisher(for: .unslothRefreshActiveThread)) { _ in
            Task { await loadMessagesForCurrentThread() }
        }
        .sheet(isPresented: $showSettingsSheet) {
            ChatSettingsSheet(appState: appState, config: $sampling)
        }
        .sheet(isPresented: $showDebugConsole) {
            NavigationStack {
                DebugConsoleView(appState: appState)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showDebugConsole = false }
                        }
                    }
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhotoItem, matching: .images)
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.plainText, .sourceCode, .json, .commaSeparatedText, .pdf, .data]
        ) { result in
            if case .success(let url) = result {
                handlePickedFile(url)
            }
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    attachedImageData = data
                }
            }
        }
        .onChange(of: thread?.id) { _, newID in
            if let newID, newID == suppressNextThreadReloadID {
                suppressNextThreadReloadID = nil
                return
            }
            Task { await loadMessagesForCurrentThread() }
        }
        .task {
            await loadMessagesForCurrentThread()
        }
    }

    private var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || attachedImageData != nil || attachedFileText != nil
    }

    private var emptyWelcomeView: some View {
        VStack(spacing: 16) {
            Spacer().frame(height: 40)
            Image(systemName: "bolt.circle.fill")
                .font(.system(size: 52))
                .foregroundStyle(UnslothTheme.emerald)
            Text("Unsloth Studio")
                .font(.title2.bold())
            Text((appState.inferenceStatus?.active_model != nil || !appState.loadedModels.isEmpty)
                 ? "Ready with \(appState.activeModelName)"
                 : "Load a model in the Models tab or start chatting with a configured provider.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                quickStarterCard("Deep Research", icon: "doc.text.magnifyingglass", prompt: "Research the latest breakthroughs in QLoRA and MoE fine-tuning.") {
                    sampling.deepResearchEnabled = true
                }
                quickStarterCard("Code Sandbox", icon: "terminal", prompt: "Write and run a Python script to benchmark matrix multiplication.") {
                    sampling.enableTools = true
                    sampling.codeSandboxEnabled = true
                }
                quickStarterCard("Web Search", icon: "globe", prompt: "Search the web for today's top open-source AI releases.") {
                    sampling.webSearchEnabled = true
                }
                quickStarterCard("Analyze Photo", icon: "camera.viewfinder", prompt: "Describe what you see in this image in detail.") {
                    // Ready for photo
                }
            }
            .padding(.top, 10)
        }
    }

    private func quickStarterCard(_ title: String, icon: String, prompt: String, prepare: @escaping () -> Void) -> some View {
        Button {
            prepare()
            inputText = prompt
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(UnslothTheme.emerald)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(prompt)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(UnslothTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func featureChip(title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? UnslothTheme.emerald.opacity(0.18) : Color.secondary.opacity(0.12), in: Capsule())
                .foregroundStyle(active ? UnslothTheme.emerald : .secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Load & Sync Thread History

    private func loadMessagesForCurrentThread() async {
        guard !isStreaming else { return }
        guard let thread else {
            messages = []
            return
        }
        guard let client = appState.apiClient else { return }
        do {
            let resp = try await client.request(
                ChatMessageListResponse.self,
                path: "/api/chat/threads/\(thread.id)/messages"
            )
            messages = resp.messages.map { m in
                LocalChatMessage(
                    id: m.id,
                    role: m.role,
                    text: m.extractedText,
                    reasoning: m.extractedReasoning ?? "",
                    createdAt: Date(timeIntervalSince1970: Double(m.createdAt ?? 0) / 1000.0)
                )
            }
        } catch {
            // Keep existing messages if thread is freshly created
        }
    }

    private func ensureServerThread(firstUserMessage: String) async -> String {
        if let existing = thread {
            return existing.id
        }
        let newID = UUID().uuidString.lowercased()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let title = String(firstUserMessage.prefix(48)).trimmingCharacters(in: .whitespacesAndNewlines)
        let modelID = appState.inferenceStatus?.active_model
            ?? appState.loadedModels.first?.resolvedModelID
            ?? ""

        let localThread = StudioChatThread(
            id: newID,
            title: title.isEmpty ? "New Chat" : title,
            modelType: "base",
            modelId: modelID,
            createdAt: nowMs,
            updatedAt: nowMs
        )
        suppressNextThreadReloadID = newID
        thread = localThread

        if let client = appState.apiClient {
            let req = CreateChatThreadRequest(
                id: newID,
                title: localThread.title,
                modelType: "base",
                modelId: modelID,
                projectId: nil,
                createdAt: nowMs,
                updatedAt: nowMs
            )
            _ = try? await client.request(StudioChatThread.self, path: "/api/chat/threads", method: "POST", body: req)
            onThreadsChanged()
        }
        return newID
    }

    private func persistMessage(_ msg: LocalChatMessage, threadID: String, parentID: String?) async {
        guard let client = appState.apiClient else { return }
        let nowMs = Int64(msg.createdAt.timeIntervalSince1970 * 1000)
        var parts: [JSONValue] = []
        if !msg.reasoning.isEmpty {
            parts.append(.object(["type": .string("reasoning"), "text": .string(msg.reasoning)]))
        }
        parts.append(.object(["type": .string("text"), "text": .string(msg.text)]))

        let payload = StudioChatMessage(
            id: msg.id,
            threadId: threadID,
            parentId: parentID,
            role: msg.role,
            content: .array(parts),
            attachments: nil,
            metadata: nil,
            createdAt: nowMs
        )
        try? await client.requestVoid(
            path: "/api/chat/threads/\(threadID)/messages/\(msg.id)",
            method: "PUT",
            body: payload
        )
    }

    // MARK: - Streaming Chat Completion

    private func sendMessage() async {
        guard let client = appState.apiClient else { return }
        let rawPrompt = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawPrompt.isEmpty || attachedImageData != nil || attachedFileText != nil else { return }

        errorMessage = nil
        let composedPrompt: String
        if let fileText = attachedFileText, let fileName = attachedFileName {
            composedPrompt = "\(rawPrompt)\n\n[Attached file: \(fileName)]\n```\n\(fileText.prefix(20000))\n```"
        } else {
            composedPrompt = rawPrompt
        }

        let imageData = attachedImageData
        let attachNames = attachedFileName.map { [$0] } ?? []

        // Clear composer and dismiss keyboard so the streaming response is easy to read
        isComposerFocused = false
        inputText = ""
        attachedImageData = nil
        selectedPhotoItem = nil
        attachedFileName = nil
        attachedFileText = nil
        prefillStatusText = nil

        let prevParentID = messages.last?.id
        let userMsg = LocalChatMessage(
            id: UUID().uuidString.lowercased(),
            role: "user",
            text: composedPrompt,
            imageData: imageData,
            attachmentNames: attachNames
        )
        messages.append(userMsg)
        // Snapshot conversation history (including userMsg) before awaiting thread creation
        let historySnapshot = messages

        let cancelID = UUID().uuidString
        currentCancelID = cancelID
        isStreaming = true

        let threadID = await ensureServerThread(firstUserMessage: rawPrompt.isEmpty ? "Image Analysis" : rawPrompt)
        await persistMessage(userMsg, threadID: threadID, parentID: prevParentID)

        let assistantID = UUID().uuidString.lowercased()
        let assistantPlaceholder = LocalChatMessage(
            id: assistantID,
            role: "assistant",
            text: "",
            isStreaming: true
        )
        messages.append(assistantPlaceholder)

        // Build OpenAI/Unsloth message history from the deterministic snapshot
        var apiMessages: [ChatCompletionMessagePayload] = []
        if !sampling.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            apiMessages.append(ChatCompletionMessagePayload(role: "system", content: .string(sampling.systemPrompt)))
        }
        for m in historySnapshot {
            // Skip empty failed assistant placeholders so they don't confuse the model
            if m.role == "assistant" && m.text.isEmpty && m.reasoning.isEmpty && m.imageData == nil {
                continue
            }
            if let img = m.imageData {
                let b64 = img.base64EncodedString()
                let parts: [JSONValue] = [
                    .object(["type": .string("text"), "text": .string(m.text.isEmpty ? "Analyze this image." : m.text)]),
                    .object(["type": .string("image_url"), "image_url": .object(["url": .string("data:image/jpeg;base64,\(b64)")])])
                ]
                apiMessages.append(ChatCompletionMessagePayload(role: m.role, content: .array(parts)))
            } else {
                apiMessages.append(ChatCompletionMessagePayload(role: m.role, content: .string(m.text)))
            }
        }

        var enabledTools: [String] = []
        if sampling.webSearchEnabled { enabledTools.append("web_search") }
        if sampling.codeSandboxEnabled { enabledTools.append("code_execution") }
        if sampling.browserUseEnabled { enabledTools.append("browser") }
        if sampling.imageToolsEnabled { enabledTools.append("image_generation") }

        var ragScope: [String: JSONValue]? = nil
        if let kbID = sampling.selectedKnowledgeBaseId {
            ragScope = ["knowledge_base_ids": .array([.string(kbID)])]
        }

        let modelName = appState.inferenceStatus?.active_model
            ?? appState.loadedModels.first?.resolvedModelID
            ?? "default"

        let resolvedReasoningEffort: String? = {
            guard sampling.enableThinking else { return nil }
            if let supported = appState.inferenceStatus?.reasoning_effort_levels, !supported.isEmpty {
                if supported.contains(sampling.reasoningEffort) {
                    return sampling.reasoningEffort
                }
                return appState.inferenceStatus?.reasoning_effort_default ?? supported.first
            }
            return sampling.reasoningEffort
        }()

        let payload = ChatCompletionRequestPayload(
            model: modelName,
            messages: apiMessages,
            stream: true,
            temperature: sampling.temperature,
            top_p: sampling.topP,
            top_k: sampling.topK,
            min_p: sampling.minP,
            max_tokens: sampling.maxTokens,
            repetition_penalty: sampling.repetitionPenalty,
            presence_penalty: 0.0,
            enable_thinking: sampling.enableThinking,
            reasoning_effort: resolvedReasoningEffort,
            enable_tools: sampling.enableTools,
            enabled_tools: (sampling.enableTools && !enabledTools.isEmpty) ? enabledTools : nil,
            mcp_enabled: sampling.mcpEnabled,
            deep_research_armed: sampling.deepResearchEnabled,
            confirm_tool_calls: sampling.enableTools ? sampling.confirmToolCalls : false,
            permission_mode: (sampling.enableTools && !sampling.confirmToolCalls) ? "off" : nil,
            image_base64: imageData?.base64EncodedString(),
            audio_base64: nil,
            thread_id: threadID,
            cancel_id: cancelID,
            rag_scope: ragScope,
            stream_options: ["include_usage": true]
        )

        let startedAt = Date()
        var tokenCounter = 0

        streamTask = Task {
            defer {
                Task { @MainActor in
                    self.isStreaming = false
                    self.currentCancelID = nil
                    self.prefillStatusText = nil
                    if let idx = self.messages.firstIndex(where: { $0.id == assistantID }) {
                        self.messages[idx].isStreaming = false
                        let finalMsg = self.messages[idx]
                        if !finalMsg.text.isEmpty || !finalMsg.reasoning.isEmpty {
                            await self.persistMessage(finalMsg, threadID: threadID, parentID: userMsg.id)
                        } else if self.errorMessage != nil {
                            self.messages.remove(at: idx)
                        }
                    }
                    self.onThreadsChanged()
                }
            }

            do {
                let stream = try await client.streamSSE(
                    path: "/api/inference/chat/completions",
                    method: "POST",
                    body: payload,
                    extraHeaders: ["X-Unsloth-Events": "1"]
                )

                var insideThinkTag = false
                var loggedEventCount = 0

                for try await event in stream {
                    if Task.isCancelled { break }
                    let raw = event.data.trimmingCharacters(in: .whitespacesAndNewlines)
                    if loggedEventCount < 5 || raw.contains("\"error\"") {
                        loggedEventCount += 1
                        APIDebugLogger.shared.log(
                            "SSE Event [\(event.event ?? "message")]",
                            detail: String(raw.prefix(600)),
                            level: raw.contains("\"error\"") ? .error : .stream,
                            category: "SSE"
                        )
                    }
                    if raw == "[DONE]" { break }
                    guard let data = raw.data(using: .utf8),
                          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                        APIDebugLogger.shared.log(
                            "SSE Non-JSON frame",
                            detail: String(raw.prefix(600)),
                            level: .error,
                            category: "SSE"
                        )
                        continue
                    }

                    await MainActor.run {
                        guard let idx = self.messages.firstIndex(where: { $0.id == assistantID }) else { return }

                        // Handle custom Unsloth Studio events (prefill progress, tool confirmation/results)
                        if let eventType = json["type"] as? String {
                            self.handleStudioEvent(type: eventType, json: json, messageIndex: idx)
                            if json["choices"] == nil {
                                return
                            }
                        }

                        // Standard OpenAI + Unsloth streaming delta
                        if let choices = json["choices"] as? [[String: Any]],
                           let first = choices.first,
                           let delta = first["delta"] as? [String: Any] {
                            if let reasoningDelta = (delta["reasoning_content"] as? String) ?? (delta["reasoning"] as? String), !reasoningDelta.isEmpty {
                                self.prefillStatusText = nil
                                self.messages[idx].reasoning += reasoningDelta
                                tokenCounter += 1
                            }
                            if let contentDelta = delta["content"] as? String, !contentDelta.isEmpty {
                                self.prefillStatusText = nil
                                tokenCounter += 1
                                // Split inline <think>...</think> blocks cleanly if model emits them inline
                                var remaining = contentDelta
                                while !remaining.isEmpty {
                                    if !insideThinkTag, let openRange = remaining.range(of: "<think>") {
                                        self.messages[idx].text += String(remaining[..<openRange.lowerBound])
                                        remaining = String(remaining[openRange.upperBound...])
                                        insideThinkTag = true
                                    } else if insideThinkTag, let closeRange = remaining.range(of: "</think>") {
                                        self.messages[idx].reasoning += String(remaining[..<closeRange.lowerBound])
                                        remaining = String(remaining[closeRange.upperBound...])
                                        insideThinkTag = false
                                    } else {
                                        if insideThinkTag {
                                            self.messages[idx].reasoning += remaining
                                        } else {
                                            self.messages[idx].text += remaining
                                        }
                                        remaining = ""
                                    }
                                }
                            }
                            if let toolCalls = delta["tool_calls"] as? [[String: Any]] {
                                for tc in toolCalls {
                                    let tcID = (tc["id"] as? String) ?? UUID().uuidString
                                    let fn = tc["function"] as? [String: Any]
                                    let name = (fn?["name"] as? String) ?? "tool"
                                    let args = (fn?["arguments"] as? String) ?? ""
                                    if let existingIdx = self.messages[idx].toolEvents.firstIndex(where: { $0.id == tcID }) {
                                        self.messages[idx].toolEvents[existingIdx].arguments += args
                                    } else {
                                        self.messages[idx].toolEvents.append(
                                            ChatToolEvent(id: tcID, name: name, arguments: args, result: nil, status: .running)
                                        )
                                    }
                                }
                            }
                        }

                        // Usage / Tokens per second
                        if let usage = json["usage"] as? [String: Any],
                           let completionTokens = usage["completion_tokens"] as? Int {
                            let elapsed = max(0.1, Date().timeIntervalSince(startedAt))
                            self.messages[idx].totalTokens = completionTokens
                            self.messages[idx].tokensPerSecond = Double(completionTokens) / elapsed
                        } else if tokenCounter > 0 {
                            let elapsed = max(0.2, Date().timeIntervalSince(startedAt))
                            self.messages[idx].tokensPerSecond = Double(tokenCounter) / elapsed
                        }
                    }
                }
            } catch {
                APIDebugLogger.shared.log(
                    "Chat stream error",
                    detail: error.localizedDescription,
                    level: .error,
                    category: "CHAT"
                )
                await MainActor.run {
                    if !Task.isCancelled {
                        self.errorMessage = error.localizedDescription
                    }
                }
            }
        }
    }

    private func handleStudioEvent(type: String, json: [String: Any], messageIndex idx: Int) {
        let tcID = (json["tool_call_id"] as? String) ?? (json["id"] as? String) ?? UUID().uuidString
        let name = (json["tool_name"] as? String) ?? (json["name"] as? String) ?? type

        switch type {
        case "generation_progress":
            if let phase = json["phase"] as? String, phase == "prefill",
               let processed = json["processed"] as? Int,
               let total = json["total"] as? Int, total > 0 {
                let pct = Int((Double(processed) / Double(total)) * 100)
                prefillStatusText = "Reading prompt (\(pct)%)…"
            }
        case "tool_approval_required", "tool_confirm":
            let args = (json["arguments"] as? String) ?? ""
            if let existing = messages[idx].toolEvents.firstIndex(where: { $0.id == tcID }) {
                messages[idx].toolEvents[existing].status = .awaitingApproval
            } else {
                messages[idx].toolEvents.append(
                    ChatToolEvent(id: tcID, name: name, arguments: args, result: nil, status: .awaitingApproval)
                )
            }
        case "tool_result":
            let output = (json["output"] as? String) ?? (json["result"] as? String) ?? ""
            if let existing = messages[idx].toolEvents.firstIndex(where: { $0.id == tcID }) {
                messages[idx].toolEvents[existing].result = output
                messages[idx].toolEvents[existing].status = .completed
            } else {
                messages[idx].toolEvents.append(
                    ChatToolEvent(id: tcID, name: name, arguments: "", result: output, status: .completed)
                )
            }
        default:
            break
        }
    }

    private func sendToolConfirmation(toolID: String, approved: Bool, alwaysAllow: Bool) async {
        guard let client = appState.apiClient else { return }
        let req = ToolConfirmRequest(tool_call_id: toolID, approved: approved, always_allow: alwaysAllow)
        try? await client.requestVoid(path: "/api/inference/tool-confirm", method: "POST", body: req)
        for mIdx in messages.indices {
            if let tIdx = messages[mIdx].toolEvents.firstIndex(where: { $0.id == toolID }) {
                messages[mIdx].toolEvents[tIdx].status = approved ? .running : .denied
            }
        }
    }

    private func stopGeneration() async {
        streamTask?.cancel()
        if let client = appState.apiClient {
            try? await client.requestVoid(
                path: "/api/inference/cancel",
                method: "POST",
                body: CancelGenerationRequest(cancel_id: currentCancelID, thread_id: thread?.id)
            )
        }
        isStreaming = false
    }

    // MARK: - File Attachment, Voice Input (Whisper STT), and Read Aloud (TTS)

    private func handlePickedFile(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        attachedFileName = url.lastPathComponent
        if let text = try? String(contentsOf: url, encoding: .utf8) {
            attachedFileText = text
        } else if let data = try? Data(contentsOf: url), let client = appState.apiClient {
            // Use Unsloth Studio's server-side /api/rag/extract-text for PDFs & binary docs
            Task {
                struct ExtractResp: Decodable { let text: String? }
                if let resp = try? await client.uploadMultipart(
                    ExtractResp.self,
                    path: "/api/rag/extract-text",
                    fileName: url.lastPathComponent,
                    mimeType: "application/octet-stream",
                    fileData: data
                ), let extracted = resp.text {
                    attachedFileText = extracted
                }
            }
        }
    }

    private func toggleVoiceRecording() async {
        if isRecordingVoice {
            audioRecorder?.stop()
            isRecordingVoice = false
            guard let recURL = recordingURL,
                  let data = try? Data(contentsOf: recURL),
                  let client = appState.apiClient else { return }
            isTranscribing = true
            defer { isTranscribing = false }
            do {
                let resp = try await client.uploadMultipart(
                    TranscriptionResponse.self,
                    path: "/api/inference/audio/transcribe",
                    fileField: "file",
                    fileName: "voice.m4a",
                    mimeType: "audio/m4a",
                    fileData: data
                )
                if let text = resp.text, !text.isEmpty {
                    inputText = inputText.isEmpty ? text : "\(inputText) \(text)"
                }
            } catch {
                errorMessage = "Transcription failed: \(error.localizedDescription)"
            }
        } else {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
                try session.setActive(true)
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("unsloth-voice-\(UUID().uuidString).m4a")
                let settings: [String: Any] = [
                    AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                    AVSampleRateKey: 16000,
                    AVNumberOfChannelsKey: 1,
                    AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
                ]
                let recorder = try AVAudioRecorder(url: url, settings: settings)
                recorder.record()
                audioRecorder = recorder
                recordingURL = url
                isRecordingVoice = true
            } catch {
                errorMessage = "Microphone unavailable: \(error.localizedDescription)"
            }
        }
    }

    private func speakMessage(_ msg: LocalChatMessage) async {
        if speakingMessageID == msg.id {
            ttsPlayer?.stop()
            speakingMessageID = nil
            return
        }
        guard let client = appState.apiClient else { return }
        speakingMessageID = msg.id
        let req = AudioSpeakRequest(
            model: appState.inferenceStatus?.active_model ?? "default",
            messages: [ChatCompletionMessagePayload(role: "user", content: .string(msg.text))],
            voice: nil,
            voice_id: nil,
            persist: false,
            stream: false
        )
        do {
            let body = try JSONEncoder().encode(req)
            let data = try await client.rawData(path: "/api/inference/audio/generate", method: "POST", body: body)
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
            let player = try AVAudioPlayer(data: data)
            ttsPlayer = player
            player.play()
        } catch {
            speakingMessageID = nil
        }
    }
}

// MARK: - Message Bubble View

struct ChatMessageBubble: View {
    let message: LocalChatMessage
    var prefillStatus: String? = nil
    let isSpeaking: Bool
    let onCopy: () -> Void
    let onSpeak: () -> Void
    let onToolDecision: (String, Bool, Bool) -> Void

    @State private var showReasoning: Bool = false

    private var isUser: Bool { message.role == "user" }
    private var isActivelyThinking: Bool {
        message.isStreaming && !message.reasoning.isEmpty && message.text.isEmpty
    }

    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 44) }

            VStack(alignment: isUser ? .trailing : .leading, spacing: 8) {
                // Attached Image
                if let imgData = message.imageData, let uiImg = UIImage(data: imgData) {
                    Image(uiImage: uiImg)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 220, maxHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                // Expandable Thinking / Reasoning Card
                if !message.reasoning.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showReasoning.toggle()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                if isActivelyThinking {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .tint(UnslothTheme.emerald)
                                } else {
                                    Image(systemName: "brain")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UnslothTheme.emerald)
                                }
                                Text(isActivelyThinking ? "Thinking…" : "Thought Process")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UnslothTheme.emerald)
                                Spacer()
                                Text(showReasoning ? "Hide" : "Show")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Image(systemName: showReasoning ? "chevron.up" : "chevron.down")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if showReasoning {
                            Text(message.reasoning)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .padding(.top, 2)
                        } else if isActivelyThinking {
                            // Subtle live 2-line preview while the model is thinking
                            Text(message.reasoning.trimmingCharacters(in: .whitespacesAndNewlines))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(10)
                    .background(UnslothTheme.emerald.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                }

                // Tool Execution / Approval Cards
                ForEach(message.toolEvents) { tool in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: tool.status == .completed ? "checkmark.circle.fill" : "wrench.and.screwdriver.fill")
                                .foregroundStyle(tool.status == .completed ? UnslothTheme.emerald : .orange)
                            Text(tool.name)
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text(tool.status.rawValue)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if !tool.arguments.isEmpty {
                            Text(tool.arguments)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(4)
                        }
                        if let result = tool.result, !result.isEmpty {
                            Text(result)
                                .font(.caption2.monospaced())
                                .lineLimit(6)
                                .padding(6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.black.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        }
                        if tool.status == .awaitingApproval {
                            HStack(spacing: 8) {
                                Button("Allow") { onToolDecision(tool.id, true, false) }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.mini)
                                Button("Always") { onToolDecision(tool.id, true, true) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                Button("Deny", role: .destructive) { onToolDecision(tool.id, false, false) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                            }
                        }
                    }
                    .padding(10)
                    .background(UnslothTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                }

                // Message Body (Markdown)
                if !message.text.isEmpty || (message.isStreaming && message.reasoning.isEmpty) {
                    Group {
                        if message.text.isEmpty {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text(prefillStatus ?? "Generating…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } else if let attributed = try? AttributedString(
                            markdown: message.text,
                            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
                        ) {
                            Text(attributed)
                        } else {
                            Text(message.text)
                        }
                    }
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        isUser ? UnslothTheme.emerald : UnslothTheme.surface,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                    .foregroundStyle(isUser ? .white : .primary)
                }

                // Assistant Action Footer (Copy, Speak, Tok/s)
                if !isUser && !message.isStreaming && !message.text.isEmpty {
                    HStack(spacing: 14) {
                        Button(action: onCopy) {
                            Image(systemName: "doc.on.doc")
                        }
                        Button(action: onSpeak) {
                            Image(systemName: isSpeaking ? "speaker.wave.3.fill" : "speaker.wave.2")
                        }
                        if let tps = message.tokensPerSecond {
                            Text(String(format: "%.1f tok/s", tps))
                                .font(.caption2.monospacedDigit())
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                }
            }

            if !isUser { Spacer(minLength: 24) }
        }
    }
}
