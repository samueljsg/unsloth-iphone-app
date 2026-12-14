import Foundation

// MARK: - /api/inference/status & /api/inference/loaded-models

struct InferenceStatusResponse: Codable, Sendable {
    let load_in_flight: Bool?
    let resident_mib: Int?
    let resident_on_gpu: Bool?
    let active_model: String?
    let model_identifier: String?
    let is_gguf: Bool?
    let is_local_model: Bool?
    let gguf_variant: String?
    let memory_warning: String?
    let loading: [String]?
    let loaded: [String]?
    let multi_model_mode: String?
    let max_seq_length: Int?
    let context_length: Int?
    let engine: String?
    let is_vision: Bool?
    let is_diffusion: Bool?
    let is_audio: Bool?
    let reasoning_effort_levels: [String]?
    let reasoning_effort_default: String?
}

struct LoadedModelEntry: Codable, Identifiable, Hashable, Sendable {
    let raw_id: String?
    let model_id: String?
    let name: String?
    let engine: String?
    let owned_by: String?
    let context_length: Int?
    let max_context_length: Int?
    let resident_mib: Int?
    let gguf_variant: String?
    let quant: String?
    let is_vision: Bool?
    let loaded: Bool?

    enum CodingKeys: String, CodingKey {
        case raw_id = "id"
        case model_id, name, engine, owned_by, context_length, max_context_length
        case resident_mib, gguf_variant, quant, is_vision, loaded
    }

    var resolvedModelID: String? {
        model_id ?? raw_id ?? name
    }

    var id: String {
        resolvedModelID ?? UUID().uuidString
    }

    var resolvedQuant: String? {
        if let q = gguf_variant, !q.isEmpty { return q }
        if let q = quant, !q.isEmpty {
            // Show concise last path component if quant is a repo/folder path
            if let last = q.split(separator: "/").last {
                return String(last)
            }
            return q
        }
        return nil
    }

    var displayName: String {
        name ?? model_id ?? raw_id ?? "Unknown Model"
    }
}

struct LoadedModelsResponse: Codable, Sendable {
    let models: [LoadedModelEntry]?
    let data: [LoadedModelEntry]?

    var allModels: [LoadedModelEntry] {
        models ?? data ?? []
    }
}

// MARK: - /api/models/*

struct CachedModelRepo: Codable, Identifiable, Hashable, Sendable {
    var id: String { load_id ?? repo_id }
    let repo_id: String
    let size_bytes: Int64?
    let last_modified: Double?
    let task: String?
    let audio_type: String?
    let partial: Bool?
    let single_file: Bool?
    let load_id: String?
    let model_format: String?
    let can_chat: Bool?
    let diffusers: Bool?

    var formattedSize: String {
        guard let bytes = size_bytes else { return "—" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

struct CachedModelsResponse: Codable, Sendable {
    let cached: [CachedModelRepo]
}

struct LocalModelEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String { path ?? name ?? UUID().uuidString }
    let name: String?
    let path: String?
    let size_bytes: Int64?
    let model_format: String?
    let task: String?
    let gguf_files: [String]?

    var displayName: String {
        name ?? (path as NSString?)?.lastPathComponent ?? "Model"
    }
}

struct LocalModelsResponse: Codable, Sendable {
    let models: [LocalModelEntry]?
    let local_models: [LocalModelEntry]?

    var allModels: [LocalModelEntry] {
        models ?? local_models ?? []
    }
}

struct LoRAAdapterEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String { path ?? name ?? UUID().uuidString }
    let name: String?
    let path: String?
    let base_model: String?
    let created_at: String?
    let size_bytes: Int64?
}

struct LoRAListResponse: Codable, Sendable {
    let loras: [LoRAAdapterEntry]?
    let adapters: [LoRAAdapterEntry]?

    var allLoRAs: [LoRAAdapterEntry] {
        loras ?? adapters ?? []
    }
}

struct GGUFVariantInfo: Codable, Identifiable, Hashable, Sendable {
    var id: String { filename ?? quant ?? UUID().uuidString }
    let quant: String?
    let filename: String?
    let size_bytes: Int64?
    let recommended: Bool?

    var label: String {
        quant ?? filename ?? "GGUF"
    }

    var formattedSize: String {
        guard let size_bytes else { return "" }
        return ByteCountFormatter.string(fromByteCount: size_bytes, countStyle: .file)
    }
}

struct GGUFVariantsResponse: Codable, Sendable {
    let variants: [GGUFVariantInfo]?
}

struct DownloadProgressResponse: Codable, Sendable {
    let active: Bool?
    let status: String?
    let model_name: String?
    let filename: String?
    let downloaded_bytes: Int64?
    let total_bytes: Int64?
    let progress: Double?
    let speed_bps: Double?
    let message: String?
}

// MARK: - /api/inference/load & /unload

struct LoadModelRequest: Encodable, Sendable {
    let model_path: String
    var engine: String? = "auto"
    var max_seq_length: Int = 8192
    var load_in_4bit: Bool = true
    var is_lora: Bool = false
    var gguf_variant: String? = nil
    var cache_type_kv: String? = nil
    var gpu_memory_mode: String = "auto"
    var gpu_layers: Int = -1
    var alongside: Bool = false
    var trust_remote_code: Bool = false
    var force_reload: Bool = false
}

struct UnloadModelRequest: Encodable, Sendable {
    let model_path: String
    var force_cancel_active: Bool = false
}

struct LoadModelResponse: Codable, Sendable {
    let status: String?
    let message: String?
    let model_path: String?
    let active_model: String?
}

// MARK: - Engines (/api/engines & /api/llama)

struct EngineInfo: Codable, Identifiable, Sendable {
    var id: String { name ?? id_value ?? UUID().uuidString }
    let name: String?
    let id_value: String?
    let installed: Bool?
    let version: String?
    let status: String?
    let description: String?

    enum CodingKeys: String, CodingKey {
        case name, installed, version, status, description
        case id_value = "id"
    }
}

struct LlamaUpdateStatus: Codable, Sendable {
    let installed_version: String?
    let latest_version: String?
    let update_available: Bool?
    let backend: String?
}

// MARK: - Hugging Face Hub Search & Downloads (/api/hub/*)

enum HubModelCategory: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case llm = "Chat / LLM"
    case images = "Images"
    case video = "Video"
    case audio = "Audio / Music"
    case stt = "Speech-to-Text"

    var id: String { rawValue }

    var hfPipelineTag: String? {
        switch self {
        case .all: return nil
        case .llm: return "text-generation"
        case .images: return "text-to-image"
        case .video: return "text-to-video"
        case .audio: return "text-to-audio"
        case .stt: return "automatic-speech-recognition"
        }
    }
}

struct HFHubModelResult: Codable, Identifiable, Hashable, Sendable {
    let raw_id: String?
    let modelId: String?
    let repo_id: String?
    let pipeline_tag: String?
    let downloads: Int?
    let likes: Int?
    let tags: [String]?
    let gated: JSONValue?
    let lastModified: String?

    enum CodingKeys: String, CodingKey {
        case raw_id = "id"
        case modelId, repo_id, pipeline_tag, downloads, likes, tags, gated, lastModified
    }

    var resolvedRepoID: String {
        repo_id ?? raw_id ?? modelId ?? ""
    }

    var id: String {
        resolvedRepoID.isEmpty ? UUID().uuidString : resolvedRepoID
    }

    var isGGUF: Bool {
        resolvedRepoID.lowercased().contains("gguf")
            || (tags?.contains(where: { $0.lowercased() == "gguf" }) == true)
    }

    var formattedDownloads: String {
        Self.compactNumber(downloads)
    }

    var formattedLikes: String {
        Self.compactNumber(likes)
    }

    private static func compactNumber(_ n: Int?) -> String {
        guard let n else { return "" }
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
        if n >= 1_000 { return String(format: "%.1fK", Double(n) / 1_000) }
        return "\(n)"
    }
}

struct HubDownloadModelRequest: Encodable, Sendable {
    let repo_id: String
    var gguf_variant: String? = nil
    var transport_mode: String? = "auto"
}

struct ActiveDownloadItem: Codable, Identifiable, Sendable {
    var id: String { "\(repo_id ?? "dl")-\(variant ?? "default")" }
    let repo_id: String?
    let variant: String?
    let state: String
}

struct ActiveDownloadsListResponse: Codable, Sendable {
    let downloads: [ActiveDownloadItem]
}
