import Foundation
struct Conversation: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String = "新しい会話"
    var messages: [Message] = []
    var systemPrompt: String = "あなたは親切なAIアシスタントです。"
    var modelId: UUID? = nil
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
}
