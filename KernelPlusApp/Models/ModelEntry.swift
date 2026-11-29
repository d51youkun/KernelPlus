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
        .init(name: "Qwen2.5 3B Instruct (Q4_K_M)", url: "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf", note: "日本語が得意・約2GB"),
        .init(name: "Qwen2.5 1.5B Instruct (Q4_K_M)", url: "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf", note: "軽量・約1GB"),
        .init(name: "Llama 3.2 3B Instruct (Q4_K_M)", url: "https://huggingface.co/bartowski/Llama-3.2-3B-Instruct-GGUF/resolve/main/Llama-3.2-3B-Instruct-Q4_K_M.gguf", note: "Meta製・約2GB"),
    ]
}
