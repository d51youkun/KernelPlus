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
        .init(name: "Qwythos-9B Claude Mythos 5 1M 検閲なし (Q4_K)", url: "https://huggingface.co/huihui-ai/Huihui-Qwythos-9B-Claude-Mythos-5-1M-abliterated-GGUF/resolve/main/Huihui-Qwythos-9B-Claude-Mythos-5-1M-abliterated-Q4_K.gguf", note: "おすすめ・検閲なし版・9B／1Mコンテキスト・約5.8GB"),
        .init(name: "Metamon-Coder-9B コード特化・検閲なし (Q4_K_M)", url: "https://huggingface.co/OBLITERATUS/Ornith-1.5-9B-OBLITERATED/resolve/main/Ornith-1.5-9B-OBLITERATED-Q4_K_M.gguf", note: "コード生成特化・検閲なし・GPT-OSS風（推論と回答を分離）・9B／262Kコンテキスト・約5.8GB"),
        .init(name: "Dolphin 3.0 Llama 3.1 8B (Q4_K_M)", url: "https://huggingface.co/bartowski/Dolphin3.0-Llama3.1-8B-GGUF/resolve/main/Dolphin3.0-Llama3.1-8B-Q4_K_M.gguf", note: "検閲なし（アンセンサード）・約4.9GB"),
        .init(name: "Qwen2.5-Coder 7B 検閲なし (Q4_K_M)", url: "https://huggingface.co/bartowski/Qwen2.5-Coder-7B-Instruct-abliterated-GGUF/resolve/main/Qwen2.5-Coder-7B-Instruct-abliterated-Q4_K_M.gguf", note: "コード生成特化・検閲なし・アプリ開発向け・約4.7GB"),
        .init(name: "FLUX Prompt 3B (Q5_K_M)", url: "https://huggingface.co/MaziyarPanahi/llm_3_2_flux_prompt-GGUF/resolve/main/llm_3_2_flux_prompt.Q5_K_M.gguf", note: "画像生成プロンプト特化（FLUX用）・約2.3GB"),
        .init(name: "Qwen3.5-9B 検閲なし (Q4_K_M)", url: "https://huggingface.co/mradermacher/Huihui-Qwen3.5-9B-abliterated-GGUF/resolve/main/Huihui-Qwen3.5-9B-abliterated.Q4_K_M.gguf", note: "Qwen最新世代・検閲なし・日本語が得意・約5.6GB"),
    ]
}
