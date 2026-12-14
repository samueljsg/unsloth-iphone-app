import Foundation

// MARK: - /api/datasets/*

struct LocalDatasetItem: Codable, Identifiable, Hashable, Sendable {
    var id: String { path ?? name ?? UUID().uuidString }
    let name: String?
    let path: String?
    let format: String?
    let size_bytes: Int64?
    let num_rows: Int?
    let columns: [String]?

    var displayName: String {
        name ?? (path as NSString?)?.lastPathComponent ?? "Dataset"
    }

    var formattedSize: String {
        guard let size_bytes else { return "" }
        return ByteCountFormatter.string(fromByteCount: size_bytes, countStyle: .file)
    }
}

struct LocalDatasetsResponse: Codable, Sendable {
    let datasets: [LocalDatasetItem]?
}

struct DatasetUploadResponse: Codable, Sendable {
    let status: String?
    let path: String?
    let filename: String?
    let message: String?
}

struct CheckDatasetFormatRequest: Encodable, Sendable {
    let dataset_name: String
    var is_vlm: Bool = false
    var train_split: String = "train"
}

struct CheckDatasetFormatResponse: Codable, Sendable {
    let format: String?
    let columns: [String]?
    let num_rows: Int?
    let sample: JSONValue?
    let valid: Bool?
    let message: String?
}

// MARK: - /api/data-recipe/*

struct DataRecipeItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String?
    let description: String?
    let updated_at: String?
    let status: String?
}

struct DataRecipeJobStatus: Codable, Sendable {
    let job_id: String?
    let status: String?
    let progress: Double?
    let message: String?
    let rows_generated: Int?
}

// MARK: - /api/rag/*

struct KnowledgeBaseItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var description: String?
    var document_count: Int?
    var chunk_count: Int?
    var created_at: String?
    var updated_at: String?
}

struct KnowledgeBaseListResponse: Codable, Sendable {
    let knowledge_bases: [KnowledgeBaseItem]?
    let items: [KnowledgeBaseItem]?

    var all: [KnowledgeBaseItem] {
        knowledge_bases ?? items ?? []
    }
}

struct CreateKnowledgeBaseRequest: Encodable, Sendable {
    let name: String
    let description: String
}

struct RAGDocumentItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let filename: String?
    let title: String?
    let status: String?
    let chunk_count: Int?
    let size_bytes: Int64?
    let created_at: String?

    var displayName: String {
        title ?? filename ?? id
    }
}

struct RAGDocumentListResponse: Codable, Sendable {
    let documents: [RAGDocumentItem]?
}

struct RAGSearchRequest: Encodable, Sendable {
    let query: String
    let knowledge_base_ids: [String]?
    var top_k: Int = 5
}

struct RAGSearchChunk: Codable, Identifiable, Sendable {
    var id: String { chunk_id ?? "\(document_id ?? "")-\(score ?? 0)" }
    let chunk_id: String?
    let document_id: String?
    let filename: String?
    let text: String?
    let content: String?
    let score: Double?

    var displayText: String {
        text ?? content ?? ""
    }
}

struct RAGSearchResponse: Codable, Sendable {
    let results: [RAGSearchChunk]?
    let chunks: [RAGSearchChunk]?

    var allResults: [RAGSearchChunk] {
        results ?? chunks ?? []
    }
}
