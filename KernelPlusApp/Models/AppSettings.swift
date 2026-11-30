import Foundation
struct GenerationParams: Codable, Equatable {
    var temperature: Double = 0.7
    var topP: Double = 0.95
    var topK: Int = 40
    var contextSize: Int = 8192
    var maxTokens: Int = 1024
}
struct AppSettings: Codable, Equatable {
    var params = GenerationParams()
    var defaultSystemPrompt: String = "あなたは親切なAIアシスタントです。"
    var activeModelId: UUID? = nil
    /// Long-term memory (like ChatGPT/Muse memory): saved facts about
    /// the user are injected into every conversation's system prompt.
    var useMemory: Bool = true
    /// Optional web search (DuckDuckGo) whose results are added to the
    /// prompt context for each generation.
    var webSearch: Bool = false
    /// Display name of the assistant (user-renamable, ChatGPT-style).
    var aiName: String = "KernelPlus"
    /// Developer mode: Coder models get a direct, code-first persona
    /// (no refusals/disclaimers) and lean on web search results.
    var devMode: Bool = true
    /// Developer mode tool: automatically execute ```js blocks the
    /// model writes and feed the output back (Codex-style loop).
    var autoRunJS: Bool = true

    enum CodingKeys: String, CodingKey { case params, defaultSystemPrompt, activeModelId, useMemory, webSearch, aiName, devMode, autoRunJS }
    init() {}
    // Custom decode so settings saved by older builds (without the
    // newer keys) keep working instead of resetting to defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        params = try c.decodeIfPresent(GenerationParams.self, forKey: .params) ?? GenerationParams()
        defaultSystemPrompt = try c.decodeIfPresent(String.self, forKey: .defaultSystemPrompt) ?? "あなたは親切なAIアシスタントです。"
        activeModelId = try c.decodeIfPresent(UUID.self, forKey: .activeModelId) ?? nil
        useMemory = try c.decodeIfPresent(Bool.self, forKey: .useMemory) ?? true
        webSearch = try c.decodeIfPresent(Bool.self, forKey: .webSearch) ?? false
        aiName = try c.decodeIfPresent(String.self, forKey: .aiName) ?? "KernelPlus"
        devMode = try c.decodeIfPresent(Bool.self, forKey: .devMode) ?? true
        autoRunJS = try c.decodeIfPresent(Bool.self, forKey: .autoRunJS) ?? true
    }
}
