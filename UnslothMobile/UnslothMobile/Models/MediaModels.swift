import Foundation

// MARK: - Images (/api/inference/images/*)

struct ImageStatusResponse: Codable, Sendable {
    let loaded: Bool?
    let model: String?
    let active_model: String?
    let repo_id: String?
    let display_repo_id: String?
    let model_path: String?
    let engine: String?
    let status: String?
    let generating: Bool?
    let progress: Double?

    var resolvedModelName: String? {
        display_repo_id ?? repo_id ?? active_model ?? model ?? model_path
    }
}

struct ImageLoadRequest: Encodable, Sendable {
    let model_path: String
    var engine: String? = "diffusers"
}

struct ImageGenerateRequest: Encodable, Sendable {
    let prompt: String
    var negative_prompt: String? = nil
    var width: Int = 1024
    var height: Int = 1024
    var steps: Int = 20
    var guidance: Double = 3.5
    var live_preview: Bool = true
    var seed: Int? = nil
    var batch_size: Int = 1
    var model: String? = nil
}

struct DiffusionGenerateProgressResponse: Codable, Sendable {
    let active: Bool?
    let step: Int?
    let total_steps: Int?
    let fraction: Double?
    let eta_seconds: Double?
    let phase: String?
    let preview: String?
    let preview_seq: Int?
    let message: String?

    var decodedPreviewData: Data? {
        guard let preview, !preview.isEmpty else { return nil }
        if let comma = preview.firstIndex(of: ",") {
            let b64 = String(preview[preview.index(after: comma)...])
            return Data(base64Encoded: b64)
        }
        return Data(base64Encoded: preview)
    }
}

struct GeneratedImageItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let prompt: String?
    let negative_prompt: String?
    let model: String?
    let width: Int?
    let height: Int?
    let seed: Int?
    let created_at: JSONValue?
    let filename: String?
}

struct ImageGalleryResponse: Codable, Sendable {
    let images: [GeneratedImageItem]?
    let items: [GeneratedImageItem]?

    var allImages: [GeneratedImageItem] {
        images ?? items ?? []
    }
}

struct ImageGenerateResponse: Codable, Sendable {
    let id: String?
    let image_id: String?
    let images: [GeneratedImageItem]?
    let image_base64: String?
    let status: String?
}

// MARK: - Video (/api/inference/video/*)

struct VideoStatusResponse: Codable, Sendable {
    let loaded: Bool?
    let active_model: String?
    let repo_id: String?
    let display_repo_id: String?
    let family: String?
    let engine: String?
    let resident_mib: Int?
    let generating: Bool?
    let progress: Double?
    let status: String?

    var resolvedModelName: String? {
        display_repo_id ?? repo_id ?? active_model
    }
}

struct VideoLoadRequest: Encodable, Sendable {
    let model_path: String
}

struct VideoGenerateRequest: Encodable, Sendable {
    let prompt: String
    var negative_prompt: String? = nil
    var width: Int = 832
    var height: Int = 480
    var num_frames: Int = 49
    var fps: Int = 16
    var steps: Int = 25
    var guidance: Double = 5.0
    var live_preview: Bool = true
    var seed: Int? = nil
}

struct VideoGenerateProgressResponse: Codable, Sendable {
    let active: Bool?
    let phase: String?
    let step: Int?
    let total: Int?
    let total_steps: Int?
    let fraction: Double?
    let eta_seconds: Double?
    let preview: String?
    let preview_seq: Int?
    let error: String?
    let video_id: String?

    var resolvedTotalSteps: Int? {
        total_steps ?? total
    }

    var decodedPreviewData: Data? {
        guard let preview, !preview.isEmpty else { return nil }
        if let comma = preview.firstIndex(of: ",") {
            let b64 = String(preview[preview.index(after: comma)...])
            return Data(base64Encoded: b64)
        }
        return Data(base64Encoded: preview)
    }
}

struct GeneratedVideoItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let prompt: String?
    let model: String?
    let width: Int?
    let height: Int?
    let duration_seconds: Double?
    let duration_s: Double?
    let fps: Int?
    let created_at: JSONValue?

    var resolvedDuration: Double? {
        duration_seconds ?? duration_s
    }
}

struct VideoGalleryResponse: Codable, Sendable {
    let videos: [GeneratedVideoItem]?
    let items: [GeneratedVideoItem]?

    var allVideos: [GeneratedVideoItem] {
        videos ?? items ?? []
    }
}

struct VideoGenerateResponse: Codable, Sendable {
    let job_id: String?
    let video_id: String?
    let status: String?
    let message: String?
}

// MARK: - Audio / TTS / Whisper STT (/api/inference/audio/*)

struct AudioVoiceItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let language: String?
    let is_builtin: Bool?
    let created_at: JSONValue?
}

struct AudioVoicesResponse: Codable, Sendable {
    let voices: [AudioVoiceItem]?
}

struct AudioGalleryItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let text: String?
    let prompt: String?
    let voice: String?
    let model: String?
    let duration_seconds: Double?
    let created_at: JSONValue?
}

struct AudioGalleryResponse: Codable, Sendable {
    let items: [AudioGalleryItem]?
    let audio: [AudioGalleryItem]?

    var allItems: [AudioGalleryItem] {
        items ?? audio ?? []
    }
}

struct AudioSpeakRequest: Encodable, Sendable {
    let model: String
    let messages: [ChatCompletionMessagePayload]
    let voice: String?
    let voice_id: String?
    let persist: Bool
    let stream: Bool
}

struct AudioRunRequest: Encodable, Sendable {
    let workflow: String
    var model: String? = nil
    var text: String? = nil
    var instructions: String? = nil
    var mode: String? = nil
    var lyrics: String? = nil
    var instrumental: Bool = false
    var duration_s: Double? = nil
    var variations: Int = 1
    var cancel_id: String? = nil
}

struct AudioRunClip: Codable, Sendable {
    let id: String?
    let audio_id: String?
    let url: String?
    let duration_s: Double?

    var resolvedID: String? { id ?? audio_id }
}

struct AudioRunInlineAudio: Codable, Sendable {
    let base64: String?
    let data: String?
    let mime_type: String?
}

struct AudioRunResponse: Codable, Sendable {
    let clips: [AudioRunClip]?
    let group_id: String?
    let model: String?
    let audio: AudioRunInlineAudio?
    let warnings: [String]?
}

struct AudioCancelRequest: Encodable, Sendable {
    let cancel_id: String
}

struct TranscriptionResponse: Codable, Sendable {
    let text: String?
    let language: String?
    let duration: Double?
}

struct AudioCatalogModel: Codable, Identifiable, Hashable, Sendable {
    var id: String { repo_id }
    let repo_id: String
    let display_name: String?
    let task: String?
    let family: String?
    let downloaded: Bool?
}

struct AudioCatalogResponse: Codable, Sendable {
    let models: [AudioCatalogModel]?
}

struct SttLoadRequest: Encodable, Sendable {
    let model: String
}

struct SttStatusResponse: Codable, Sendable {
    let loaded: Bool?
    let model: String?
    let active_model: String?
    let repo_id: String?
    let engine: String?
    let device: String?
    let available: Bool?

    var resolvedModelName: String? {
        active_model ?? model ?? repo_id
    }
}

// MARK: - Characters & Personas (/api/characters/*)

struct CharacterItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var tagline: String?
    var description: String?
    var system_prompt: String?
    var first_message: String?
    var tags: [String]?
    var created_at: JSONValue?
}

struct CharacterListResponse: Codable, Sendable {
    let characters: [CharacterItem]?
    let items: [CharacterItem]?

    var all: [CharacterItem] {
        characters ?? items ?? []
    }
}

struct CreateCharacterRequest: Encodable, Sendable {
    let name: String
    let tagline: String
    let description: String
    let system_prompt: String
    let first_message: String
}

struct CreateCharacterChatRequest: Encodable, Sendable {
    let character_id: String
    let persona_id: String?
}

struct CharacterChatResponse: Codable, Sendable {
    let thread_id: String?
    let id: String?
}

// MARK: - Unified Library (/api/library)

struct LibraryItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let kind: String?
    let title: String?
    let filename: String?
    let favorite: Bool?
    let created_at: JSONValue?
}

struct LibraryListResponse: Codable, Sendable {
    let items: [LibraryItem]?
}
