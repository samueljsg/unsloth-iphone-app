import Foundation

// MARK: - /api/system & /api/system/live

struct GPUDeviceMetric: Codable, Identifiable, Sendable {
    var id: Int { index ?? 0 }
    let index: Int?
    let name: String?
    let vram_total_gb: Double?
    let memory_total_gb: Double?
    let vram_used_gb: Double?
    let vram_free_gb: Double?
    let memory_total_mb: Double?
    let memory_used_mb: Double?
    let utilization_percent: Double?
    let gpu_utilization_pct: Double?
    let vram_utilization_pct: Double?
    let temperature_c: Double?
    let power_draw_w: Double?
    let power_limit_w: Double?

    var totalGB: Double {
        if let gb = vram_total_gb { return gb }
        if let gb = memory_total_gb { return gb }
        if let mb = memory_total_mb { return mb / 1024.0 }
        return 0
    }

    var usedGB: Double {
        if let gb = vram_used_gb { return gb }
        if let mb = memory_used_mb { return mb / 1024.0 }
        if let free = vram_free_gb, totalGB > 0 { return max(0, totalGB - free) }
        return 0
    }

    var resolvedUtilization: Double? {
        utilization_percent ?? gpu_utilization_pct ?? vram_utilization_pct
    }

    var memoryFraction: Double {
        guard totalGB > 0 else { return 0 }
        return min(1.0, max(0.0, usedGB / totalGB))
    }
}

struct SystemGPUGroup: Codable, Sendable {
    let available: Bool?
    let backend: String?
    let devices: [GPUDeviceMetric]?
}

struct SystemCPUSummary: Codable, Sendable {
    let logical_count: Int?
    let physical_count: Int?
    let usage_percent: Double?
    let frequency_mhz: Double?
}

struct SystemMemorySummary: Codable, Sendable {
    let total_gb: Double?
    let available_gb: Double?
    let percent_used: Double?
    let process_used_mb: Int?
    let process_tree_used_mb: Int?
}

struct SystemInfoResponse: Codable, Sendable {
    let platform: String?
    let os: String?
    let python_version: String?
    let unsloth_version: String?
    let device_backend: String?
    let cpu_percent: Double?
    let cpu_count: Int?
    let cpu: SystemCPUSummary?
    let memory: SystemMemorySummary?
    let ram_total_gb: Double?
    let ram_used_gb: Double?
    let swap_total_gb: Double?
    let swap_used_gb: Double?
    let gpu_name: String?
    let gpu_available: Bool?
    let vram_total_gb: Double?
    let vram_used_gb: Double?
    let gpus: [GPUDeviceMetric]?
    let gpu: SystemGPUGroup?
    let inference_gpu: SystemGPUGroup?
    let backend: String?
    let process_rss_mb: Int?

    var resolvedGPUs: [GPUDeviceMetric] {
        if let gpus, !gpus.isEmpty { return gpus }
        if let devs = gpu?.devices, !devs.isEmpty { return devs }
        if let devs = inference_gpu?.devices, !devs.isEmpty { return devs }
        return []
    }

    var resolvedCPUPercent: Double? {
        cpu_percent ?? cpu?.usage_percent
    }

    var resolvedRAMTotalGB: Double? {
        ram_total_gb ?? memory?.total_gb
    }

    var resolvedRAMUsedGB: Double? {
        if let ram_used_gb { return ram_used_gb }
        if let total = memory?.total_gb, let avail = memory?.available_gb {
            return max(0, total - avail)
        }
        return nil
    }

    var resolvedBackend: String? {
        backend ?? device_backend ?? gpu?.backend ?? inference_gpu?.backend
    }
}

struct SystemLiveCPU: Codable, Sendable {
    let name: String?
    let temperature_c: Double?
    let per_core_percent: [Double]?
    let load_average: [Double]?
}

struct SystemLiveIO: Codable, Sendable {
    let read_bytes_per_s: Double?
    let write_bytes_per_s: Double?
    let recv_bytes_per_s: Double?
    let sent_bytes_per_s: Double?
}

struct SystemLiveProcessRow: Codable, Identifiable, Sendable {
    var id: Int { pid }
    let pid: Int
    let name: String
    let cpu_percent: Double?
    let rss_bytes: Int64
    let threads: Int
}

struct SystemLiveProcessSummary: Codable, Sendable {
    let cpu_percent: Double?
    let threads: Int?
    let started_at: Double?
    let processes: [SystemLiveProcessRow]?
}

struct SystemLiveResponse: Codable, Sendable {
    let sampled_at: Double?
    let cpu: SystemLiveCPU?
    let disk: SystemLiveIO?
    let network: SystemLiveIO?
    let process: SystemLiveProcessSummary?
}

// MARK: - /api/mcp/servers

struct MCPServerItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var transport: String?
    var url: String?
    var command: String?
    var enabled: Bool?
    var status: String?
    var tool_count: Int?
}

struct MCPServerListResponse: Codable, Sendable {
    let servers: [MCPServerItem]?
}

struct CreateMCPServerRequest: Encodable, Sendable {
    let name: String
    let transport: String
    let url: String?
    let command: String?
    let enabled: Bool
}

// MARK: - /api/skills

struct StudioSkillItem: Codable, Identifiable, Hashable, Sendable {
    var id: String { name }
    let name: String
    let description: String?
    var enabled: Bool?
    let source: String?
}

struct StudioSkillsResponse: Codable, Sendable {
    let skills: [StudioSkillItem]?
}

// MARK: - /api/prompts/entries

struct SavedPromptEntry: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var content: String
    var list_id: String?
}

struct SavedPromptsResponse: Codable, Sendable {
    let entries: [SavedPromptEntry]?
}

// MARK: - /api/scheduled-tasks

struct ScheduledTaskItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var prompt: String?
    var schedule: String?
    var cron: String?
    var enabled: Bool?
    var last_run_at: String?
    var next_run_at: String?
}

struct ScheduledTasksResponse: Codable, Sendable {
    let tasks: [ScheduledTaskItem]?
}

struct CreateScheduledTaskRequest: Encodable, Sendable {
    let name: String
    let prompt: String
    let cron: String
    let enabled: Bool
}

// MARK: - /api/providers

struct ExternalProviderItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var provider_type: String?
    var base_url: String?
    var enabled: Bool?
    var has_api_key: Bool?
}

struct ExternalProvidersResponse: Codable, Sendable {
    let providers: [ExternalProviderItem]?
}

// MARK: - /api/settings/*

struct HFTokenStatusResponse: Codable, Sendable {
    let configured: Bool?
    let has_token: Bool?
    let username: String?
}

struct CacheEntryInfo: Codable, Identifiable, Sendable {
    var id: String { key }
    let key: String
    let label: String?
    let size_bytes: Int64?

    var formattedSize: String {
        guard let size_bytes else { return "—" }
        return ByteCountFormatter.string(fromByteCount: size_bytes, countStyle: .file)
    }
}

struct CachesListResponse: Codable, Sendable {
    let caches: [CacheEntryInfo]?
}
