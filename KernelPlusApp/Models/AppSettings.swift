import Foundation
struct GenerationParams: Codable, Equatable {
    var temperature: Double = 0.7
    var topP: Double = 0.95
    var topK: Int = 40
    var contextSize: Int = 4096
    var maxTokens: Int = 1024
}
struct AppSettings: Codable, Equatable {
    var params = GenerationParams()
    var defaultSystemPrompt: String = "あなたは親切なAIアシスタントです。"
    var activeModelId: UUID? = nil
}
