import Foundation

// MARK: - /api/train/*

struct TrainingStartRequest: Encodable, Sendable {
    let model_name: String
    var project_name: String? = nil
    var start_request_id: String = UUID().uuidString
    var training_type: String = "LoRA/QLoRA" // "LoRA/QLoRA", "Full Finetuning", "Continued Pretraining"
    var load_in_4bit: Bool = true
    var max_seq_length: Int = 2048
    var dataset_name: String
    var dataset_text_field: String? = nil
    var num_train_epochs: Double? = 1.0
    var max_steps: Int? = nil
    var learning_rate: Double = 2e-4
    var batch_size: Int = 2
    var gradient_accumulation_steps: Int = 4
    var warmup_steps: Int? = 5
    var weight_decay: Double = 0.01
    var optim: String = "adamw_8bit"
    var lr_scheduler_type: String = "linear"
    var packing: Bool = true
    var use_lora: Bool = true
    var lora_r: Int = 16
    var lora_alpha: Int = 16
    var lora_dropout: Double = 0.0
    var use_rslora: Bool = false
    var use_dora: Bool = false
    var gradient_checkpointing: String = "unsloth"
    var save_steps: Int = 100
    var enable_wandb: Bool = false
    var wandb_project: String? = nil
    var enable_tensorboard: Bool = false
}

struct TrainingStatusResponse: Codable, Sendable {
    let job_id: String?
    let phase: String
    let is_training_running: Bool
    let eval_enabled: Bool?
    let message: String?
    let error: String?
    let warnings: [String]?
    let current_step: Int?
    let total_steps: Int?
    let current_epoch: Double?
    let total_epochs: Double?
    let loss: Double?
    let learning_rate: Double?
    let elapsed_seconds: Double?
    let eta_seconds: Double?
    let model_name: String?
    let dataset_name: String?
    let output_dir: String?

    var progressFraction: Double {
        guard let cur = current_step, let tot = total_steps, tot > 0 else { return 0 }
        return min(1.0, max(0.0, Double(cur) / Double(tot)))
    }
}

struct LossPoint: Codable, Identifiable, Sendable {
    var id: Int { step }
    let step: Int
    let loss: Double
    let eval_loss: Double?
    let learning_rate: Double?
    let epoch: Double?
}

struct TrainingMetricsResponse: Codable, Sendable {
    let job_id: String?
    let loss_history: [LossPoint]?
    let eval_loss_history: [LossPoint]?
    let lr_history: [LossPoint]?
    let current_loss: Double?
    let min_loss: Double?
    let current_step: Int?
    let total_steps: Int?
}

struct TrainingRunRecord: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let project_name: String?
    let model_name: String?
    let dataset_name: String?
    let training_type: String?
    let status: String?
    let final_loss: Double?
    let total_steps: Int?
    let output_dir: String?
    let created_at: String?
    let duration_seconds: Double?
}

struct TrainingRunsResponse: Codable, Sendable {
    let runs: [TrainingRunRecord]
}

// MARK: - /api/export/*

struct ExportLoadCheckpointRequest: Encodable, Sendable {
    let checkpoint_path: String
}

struct ExportGGUFRequest: Encodable, Sendable {
    let save_directory: String
    let quantization_method: String
    var push_to_hub: Bool = false
    var repo_id: String? = nil
    var hf_token: String? = nil
    var op_id: String = UUID().uuidString
}

struct ExportLoRARequest: Encodable, Sendable {
    let save_directory: String
    var push_to_hub: Bool = false
    var repo_id: String? = nil
    var save_method: String = "merged_16bit"
    var op_id: String = UUID().uuidString
}

struct ExportActionResponse: Codable, Sendable {
    let status: String?
    let message: String?
    let output_path: String?
    let op_id: String?
}
