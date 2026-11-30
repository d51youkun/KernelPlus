import Foundation
struct ModelEntry: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var fileName: String
    var sizeBytes: Int64 = 0
    var sourceURL: String = ""
    var addedAt: Date = Date()
    var fileURL: URL { ModelManager.modelsDirectory.appendingPathComponent(fileName) }
    var sizeText: String { ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file) }
}
struct PresetModel: Identifiable {
    var id: String { url }
    let name: String; let url: String; let note: String
    static let all: [PresetModel] = [
        .init(name: "Qwythos-9B Claude Mythos 5 1M (Q4_K_M)", url: "https://huggingface.co/empero-ai/Qwythos-9B-Claude-Mythos-5-1M-GGUF/resolve/main/Qwythos-9B-Claude-Mythos-5-1M-Q4_K_M.gguf", note: "おすすめ・9B／1Mコンテキスト・約5.6GB"),
        .init(name: "Dolphin 3.0 Llama 3.1 8B (Q4_K_M)", url: "https://huggingface.co/bartowski/Dolphin3.0-Llama3.1-8B-GGUF/resolve/main/Dolphin3.0-Llama3.1-8B-Q4_K_M.gguf", note: "検閲なし（アンセンサード）・約4.9GB"),
        .init(name: "Qwen2.5-Coder 7B Instruct (Q4_K_M)", url: "https://huggingface.co/Qwen/Qwen2.5-Coder-7B-Instruct-GGUF/resolve/main/qwen2.5-coder-7b-instruct-q4_k_m.gguf", note: "コード生成特化・アプリ開発向け・約4.7GB"),
        .init(name: "FLUX Prompt 3B (Q5_K_M)", url: "https://huggingface.co/MaziyarPanahi/llm_3_2_flux_prompt-GGUF/resolve/main/llm_3_2_flux_prompt.Q5_K_M.gguf", note: "画像生成プロンプト特化（FLUX用）・約2.3GB"),
        .init(name: "Qwen2.5 3B Instruct (Q4_K_M)", url: "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf", note: "日本語が得意・約2GB"),
        .init(name: "Qwen2.5 1.5B Instruct (Q4_K_M)", url: "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf", note: "軽量・約1GB"),
        .init(name: "Llama 3.2 3B Instruct (Q4_K_M)", url: "https://huggingface.co/bartowski/Llama-3.2-3B-Instruct-GGUF/resolve/main/Llama-3.2-3B-Instruct-Q4_K_M.gguf", note: "Meta製・約2GB"),
    ]
}
