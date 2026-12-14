import Foundation

// MARK: - /api/chat/* (Unsloth Studio Chat History & Projects — camelCase)

struct StudioChatThread: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var modelType: String?
    var modelId: String?
    var modelGgufVariant: String?
    var pairId: String?
    var projectId: String?
    var archived: Bool?
    var createdAt: Int64?
    var updatedAt: Int64?
    var forkedFromThreadId: String?

    var displayDate: Date {
        let ts = updatedAt ?? createdAt ?? 0
        if ts > 1_000_000_000_000 {
            return Date(timeIntervalSince1970: Double(ts) / 1000.0)
        }
        return Date(timeIntervalSince1970: Double(ts))
    }
}

struct ChatThreadListResponse: Codable, Sendable {
    let threads: [StudioChatThread]
}

struct CreateChatThreadRequest: Encodable, Sendable {
    let id: String
    let title: String
    let modelType: String
    let modelId: String
    let projectId: String?
    let createdAt: Int64
    let updatedAt: Int64
}

struct PatchChatThreadRequest: Encodable, Sendable {
    var title: String?
    var modelId: String?
    var projectId: String?
    var archived: Bool?
}

struct StudioChatMessage: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let threadId: String
    var parentId: String?
    let role: String
    var content: JSONValue
    var attachments: JSONValue?
    var metadata: [String: JSONValue]?
    var createdAt: Int64?

    /// Extracts plain displayable text from either a string content or Unsloth/OpenAI part array.
    var extractedText: String {
        switch content {
        case .string(let s):
            return s
        case .array(let parts):
            return parts.compactMap { part -> String? in
                guard let obj = part.objectValue else { return part.stringValue }
                let type = obj["type"]?.stringValue ?? ""
                if type == "text" || type.isEmpty {
                    return obj["text"]?.stringValue
                }
                return nil
            }.joined(separator: "\n")
        default:
            return ""
        }
    }

    /// Extracts reasoning/thinking content if stored in content parts or metadata.
    var extractedReasoning: String? {
        if case .array(let parts) = content {
            let thoughts = parts.compactMap { part -> String? in
                guard let obj = part.objectValue else { return nil }
                let type = obj["type"]?.stringValue ?? ""
                if type == "reasoning" || type == "thinking" {
                    return obj["text"]?.stringValue ?? obj["reasoning"]?.stringValue
                }
                return nil
            }.joined(separator: "\n")
            if !thoughts.isEmpty { return thoughts }
        }
        if let r = metadata?["reasoning"]?.stringValue, !r.isEmpty {
            return r
        }
        return nil
    }
}

struct ChatMessageListResponse: Codable, Sendable {
    let messages: [StudioChatMessage]
}

struct ChatProject: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var instructions: String?
    var mcpServerIds: [String]?
    var workingFolder: String?
    var workingFolderDisplay: String?
    var workingFolderBranch: String?
    var sandboxWorkingFolder: Bool?
    var archived: Bool?
    var createdAt: Int64?
    var updatedAt: Int64?
}

struct ChatProjectListResponse: Codable, Sendable {
    let projects: [ChatProject]
}

struct CreateChatProjectRequest: Encodable, Sendable {
    let id: String
    let name: String
    let instructions: String
    let createdAt: Int64
    let updatedAt: Int64
}

struct ProjectFileEntry: Codable, Identifiable, Sendable {
    var id: String { name }
    let name: String
    let kind: String
    let size: Int?
    let hidden: Bool?
}

struct ProjectFileListing: Codable, Sendable {
    let root: String?
    let path: String?
    let entries: [ProjectFileEntry]
    let truncated: Bool?
}

// MARK: - /api/inference/chat/completions (Streaming Chat + Tools + Vision + Deep Research)

struct ChatCompletionMessagePayload: Encodable, Sendable {
    let role: String
    let content: JSONValue
}

struct ChatCompletionRequestPayload: Encodable, Sendable {
    let model: String
    let messages: [ChatCompletionMessagePayload]
    let stream: Bool
    let temperature: Double
    let top_p: Double
    let top_k: Int
    let min_p: Double
    let max_tokens: Int?
    let repetition_penalty: Double?
    let presence_penalty: Double?
    let enable_thinking: Bool?
    let reasoning_effort: String?
    let enable_tools: Bool?
    let enabled_tools: [String]?
    let mcp_enabled: Bool?
    let deep_research_armed: Bool?
    let confirm_tool_calls: Bool?
    let permission_mode: String?
    let image_base64: String?
    let audio_base64: String?
    let thread_id: String?
    let cancel_id: String?
    let rag_scope: [String: JSONValue]?
    let stream_options: [String: Bool]?
}

struct ChatSamplingConfig: Codable, Equatable, Sendable {
    var systemPrompt: String = ""
    var temperature: Double = 0.6
    var topP: Double = 0.95
    var topK: Int = 20
    var minP: Double = 0.01
    var maxTokens: Int = 4096
    var repetitionPenalty: Double = 1.0
    var enableThinking: Bool = true
    var reasoningEffort: String = "medium"
    var enableTools: Bool = true
    var webSearchEnabled: Bool = true
    var codeSandboxEnabled: Bool = true
    var browserUseEnabled: Bool = false
    var imageToolsEnabled: Bool = false
    var mcpEnabled: Bool = true
    var deepResearchEnabled: Bool = false
    var confirmToolCalls: Bool = true
    var memoryEnabled: Bool = true
    var selectedKnowledgeBaseId: String? = nil
}

/// Local UI representation of an in-flight or persisted chat message with rich streaming parts.
struct LocalChatMessage: Identifiable, Equatable, Sendable {
    let id: String
    let role: String
    var text: String
    var reasoning: String = ""
    var toolEvents: [ChatToolEvent] = []
    var imageData: Data? = nil
    var attachmentNames: [String] = []
    var tokensPerSecond: Double? = nil
    var totalTokens: Int? = nil
    var createdAt: Date = Date()
    var isStreaming: Bool = false
}

struct ChatToolEvent: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    var arguments: String
    var result: String?
    var status: ToolEventStatus

    enum ToolEventStatus: String, Equatable, Sendable {
        case running
        case awaitingApproval
        case completed
        case denied
        case failed
    }
}

struct ToolConfirmRequest: Encodable, Sendable {
    let tool_call_id: String
    let approved: Bool
    let always_allow: Bool?
}

struct CancelGenerationRequest: Encodable, Sendable {
    let cancel_id: String?
    let thread_id: String?
}

// MARK: - Deep Research Runs (/api/chat/research-runs)

struct ResearchRunSummary: Codable, Identifiable, Sendable {
    let id: String
    let thread_id: String?
    let status: String?
    let query: String?
    let plan: JSONValue?
}
