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
}

struct LoadedModelEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String { model_id ?? name ?? UUID().uuidString }
    let model_id: String?
    let name: String?
    let engine: String?
    let context_length: Int?
    let resident_mib: Int?
    let gguf_variant: String?
    let is_vision: Bool?

    var displayName: String {
        name ?? model_id ?? "Unknown Model"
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
