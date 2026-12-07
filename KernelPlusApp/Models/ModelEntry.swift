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
enum PresetCategory: String, CaseIterable {
    case recommended, chat, code, uncensored, image, web, light
    var title: String {
        switch self {
        case .recommended: return "おすすめ"
        case .chat: return "普段のチャット"
        case .code: return "コード生成"
        case .uncensored: return "検閲なし"
        case .image: return "画像"
        case .web: return "Web検索向き"
        case .light: return "軽量・高速"
        }
    }
}
struct PresetModel: Identifiable {
    var id: String { url }
    let name: String; let url: String; let note: String
    let categories: [PresetCategory]
    static func inCategory(_ c: PresetCategory) -> [PresetModel] { all.filter { $0.categories.contains(c) } }
    static let all: [PresetModel] = [
        .init(name: "Qwythos-9B Claude Mythos 5 1M 検閲なし (Q4_K)", url: "https://huggingface.co/huihui-ai/Huihui-Qwythos-9B-Claude-Mythos-5-1M-abliterated-GGUF/resolve/main/Huihui-Qwythos-9B-Claude-Mythos-5-1M-abliterated-Q4_K.gguf", note: "おすすめ・検閲なし版・9B／1Mコンテキスト・約5.8GB", categories: [.recommended, .chat, .uncensored, .web]),
        .init(name: "Qwen3.5-9B 検閲なし (Q4_K_M)", url: "https://huggingface.co/mradermacher/Huihui-Qwen3.5-9B-abliterated-GGUF/resolve/main/Huihui-Qwen3.5-9B-abliterated.Q4_K_M.gguf", note: "Qwen最新世代・検閲なし・日本語が得意・約5.6GB", categories: [.recommended, .chat, .uncensored, .web]),
        .init(name: "Metamon-Coder-9B コード特化・検閲なし (Q4_K_M)", url: "https://huggingface.co/OBLITERATUS/Ornith-1.5-9B-OBLITERATED/resolve/main/Ornith-1.5-9B-OBLITERATED-Q4_K_M.gguf", note: "コード生成特化・検閲なし・GPT-OSS風（推論と回答を分離）・9B／262Kコンテキスト・約5.8GB", categories: [.recommended, .code, .uncensored]),
        .init(name: "Qwen3-8B (Q4_K_M)", url: "https://huggingface.co/bartowski/Qwen_Qwen3-8B-GGUF/resolve/main/Qwen_Qwen3-8B-Q4_K_M.gguf", note: "思考モード対応の新世代チャット・Web検索と好相性・約5.0GB", categories: [.chat, .web]),
        .init(name: "DeepSeek-R1-Distill-Llama-8B (Q4_K_M)", url: "https://huggingface.co/bartowski/DeepSeek-R1-Distill-Llama-8B-GGUF/resolve/main/DeepSeek-R1-Distill-Llama-8B-Q4_K_M.gguf", note: "推論特化（じっくり考えるタイプ）・約4.9GB", categories: [.chat]),
        .init(name: "Dolphin 3.0 Llama 3.1 8B (Q4_K_M)", url: "https://huggingface.co/bartowski/Dolphin3.0-Llama3.1-8B-GGUF/resolve/main/Dolphin3.0-Llama3.1-8B-Q4_K_M.gguf", note: "検閲なし（アンセンサード）・約4.9GB", categories: [.chat, .uncensored]),
        .init(name: "Qwen3-8B 検閲なし v2 (Q4_K_M)", url: "https://huggingface.co/mradermacher/Huihui-Qwen3-8B-abliterated-v2-GGUF/resolve/main/Huihui-Qwen3-8B-abliterated-v2.Q4_K_M.gguf", note: "Qwen3-8Bの検閲なし版・思考モード対応・約5.0GB", categories: [.uncensored, .chat, .web]),
        .init(name: "Qwen2.5-Coder 7B 検閲なし (Q4_K_M)", url: "https://huggingface.co/bartowski/Qwen2.5-Coder-7B-Instruct-abliterated-GGUF/resolve/main/Qwen2.5-Coder-7B-Instruct-abliterated-Q4_K_M.gguf", note: "コード生成特化・検閲なし・アプリ開発向け・約4.7GB", categories: [.code, .uncensored]),
        .init(name: "FLUX Prompt 3B (Q5_K_M)", url: "https://huggingface.co/MaziyarPanahi/llm_3_2_flux_prompt-GGUF/resolve/main/llm_3_2_flux_prompt.Q5_K_M.gguf", note: "プロンプト作成専用（絵そのものはサイドバーの「画像生成」で）・約2.3GB", categories: [.image]),
        .init(name: "Qwen3-4B (Q4_K_M)", url: "https://huggingface.co/bartowski/Qwen_Qwen3-4B-GGUF/resolve/main/Qwen_Qwen3-4B-Q4_K_M.gguf", note: "軽くて速い・普段使い向け・約2.5GB", categories: [.light, .chat]),
        .init(name: "Gemma 3 4B (Q4_K_M)", url: "https://huggingface.co/bartowski/google_gemma-3-4b-it-GGUF/resolve/main/google_gemma-3-4b-it-Q4_K_M.gguf", note: "Google製・軽量・約2.5GB", categories: [.light, .chat]),
    ]
}
