import Foundation

// MARK: - Images (/api/inference/images/*)

struct ImageGenerateRequest: Encodable, Sendable {
    let prompt: String
    var negative_prompt: String? = nil
    var width: Int = 1024
    var height: Int = 1024
    var num_inference_steps: Int = 20
    var guidance_scale: Double = 3.5
    var seed: Int? = nil
    var num_images: Int = 1
    var model: String? = nil
}

struct GeneratedImageItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let prompt: String?
    let negative_prompt: String?
    let model: String?
    let width: Int?
    let height: Int?
    let seed: Int?
    let created_at: String?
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
    let generating: Bool?
    let progress: Double?
    let status: String?
}

struct VideoGenerateRequest: Encodable, Sendable {
    let prompt: String
    var negative_prompt: String? = nil
    var width: Int = 832
    var height: Int = 480
    var num_frames: Int = 49
    var fps: Int = 16
    var num_inference_steps: Int = 25
    var guidance_scale: Double = 5.0
    var seed: Int? = nil
}

struct GeneratedVideoItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let prompt: String?
    let model: String?
    let width: Int?
    let height: Int?
    let duration_seconds: Double?
    let fps: Int?
    let created_at: String?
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
    let created_at: String?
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
    let created_at: String?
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

struct TranscriptionResponse: Codable, Sendable {
    let text: String?
    let language: String?
    let duration: Double?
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
    var created_at: String?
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
    let created_at: String?
}

struct LibraryListResponse: Codable, Sendable {
    let items: [LibraryItem]?
}
