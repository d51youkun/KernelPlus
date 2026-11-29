import Foundation
@MainActor
final class ChatViewModel: ObservableObject {
    @Published var conversations: [Conversation] = []
    @Published var selectedId: UUID?
    @Published var settings = AppSettings()
    @Published var isGenerating = false
    @Published var statusText: String?
    /// Text of the assistant reply currently being generated. Kept OUT of
    /// the conversations array while streaming: mutating @Published
    /// conversations per flush re-rendered the sidebar and every message
    /// row, which made all UI interaction feel sluggish. The text is
    /// committed into the conversation once, when generation ends.
    @Published var streamingText: String = ""
    private var generationTask: Task<Void, Never>?
    let llama = LlamaService.shared
    let modelManager = ModelManager.shared

    var selected: Conversation? { conversations.first { $0.id == selectedId } }
    init() { load(); if conversations.isEmpty { newConversation() } }

    // MARK: conversations
    func newConversation() {
        var c = Conversation()
        c.systemPrompt = settings.defaultSystemPrompt
        c.modelId = settings.activeModelId
        conversations.insert(c, at: 0); selectedId = c.id; save()
    }
    func deleteConversation(_ c: Conversation) {
        conversations.removeAll { $0.id == c.id }
        if selectedId == c.id { selectedId = conversations.first?.id }
        save()
    }
    func select(_ c: Conversation) { selectedId = c.id }
    func updateSelected(_ mutate: (inout Conversation) -> Void) {
        guard let idx = conversations.firstIndex(where: { $0.id == selectedId }) else { return }
        mutate(&conversations[idx]); conversations[idx].updatedAt = Date(); save()
    }
    /// Mutates the selected conversation WITHOUT persisting. Used by the
    /// streaming loop: saving JSON of all conversations per token was the
    /// main cause of generation lag. Call save() once when finished.
    func mutateSelected(_ mutate: (inout Conversation) -> Void) {
        guard let idx = conversations.firstIndex(where: { $0.id == selectedId }) else { return }
        mutate(&conversations[idx])
    }
    func persist() { save() }
    var groupedByDate: [(String, [Conversation])] {
        let cal = Calendar.current
        var groups: [(String, [Conversation])] = []
        for c in conversations.sorted(by: { $0.updatedAt > $1.updatedAt }) {
            let label = cal.isDateInToday(c.updatedAt) ? "今日" : cal.isDateInYesterday(c.updatedAt) ? "昨日" : "それ以前"
            if let i = groups.firstIndex(where: { $0.0 == label }) { groups[i].1.append(c) } else { groups.append((label, [c])) }
        }
        return groups
    }
    func activeModel(for conversation: Conversation) -> ModelEntry? {
        if let id = conversation.modelId, let m = modelManager.models.first(where: { $0.id == id }) { return m }
        if let id = settings.activeModelId, let m = modelManager.models.first(where: { $0.id == id }) { return m }
        return modelManager.models.first
    }

    // MARK: generation
    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isGenerating, let conv = selected else { return }
        guard let model = activeModel(for: conv) else { statusText = "先にモデルをダウンロードしてください（左下のモデル管理から）"; return }
        updateSelected { $0.messages.append(Message(role: .user, content: trimmed)) }
        if conv.title == "新しい会話" { let t = String(trimmed.prefix(30)); updateSelected { $0.title = t } }
        updateSelected { $0.messages.append(Message(role: .assistant, content: "")) }
        isGenerating = true; statusText = "モデル読み込み中…"
        generationTask = Task {
            do {
                try await llama.loadModel(model, params: settings.params)
                statusText = nil
                guard let current = selected else { return }
                var payload: [[String: String]] = [["role": "system", "content": current.systemPrompt]]
                for m in current.messages.dropLast() where m.role != .system { payload.append(["role": m.role.rawValue, "content": m.content]) }
                let stream = llama.generate(messages: payload)
                // Buffer pieces and flush into streamingText at ~20 Hz.
                // Only streamingText is published during generation; the
                // conversations array is touched once at the end.
                streamingText = ""
                var buffer = ""
                var lastFlush = Date.distantPast
                for try await piece in stream {
                    if Task.isCancelled { break }
                    buffer += piece
                    if buffer.count >= 24 || Date().timeIntervalSince(lastFlush) > 0.05 {
                        streamingText += buffer; buffer = ""; lastFlush = Date()
                    }
                }
                if !buffer.isEmpty { streamingText += buffer }
                commitStreaming()
            } catch {
                commitStreaming()
                statusText = "エラー: \(error.localizedDescription)"
            }
            llama.generationFinished(); isGenerating = false
        }
    }
    /// Moves the streamed text into the last assistant message and
    /// persists (updateSelected saves). Called once per generation.
    private func commitStreaming() {
        let text = streamingText
        streamingText = ""
        if text.isEmpty { updateSelected { $0.updatedAt = Date() }; return }
        updateSelected { c in
            if let last = c.messages.indices.last, c.messages[last].role == .assistant { c.messages[last].content += text }
        }
    }
    func cancelGeneration() {
        generationTask?.cancel(); llama.cancel(); isGenerating = false; llama.generationFinished()
    }

    // MARK: export
    func exportMarkdown(_ conversation: Conversation) -> URL? {
        var md = "# \(conversation.title)\n\n"
        for m in conversation.messages where m.role != .system {
            md += "## \(m.role == .user ? "あなた" : "KernelPlus")\n\n\(m.content)\n\n"
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(conversation.title).md")
        do { try md.write(to: url, atomically: true, encoding: .utf8); return url } catch { return nil }
    }

    // MARK: persistence (UserDefaults + JSON)
    private func save() {
        if let data = try? JSONEncoder().encode(conversations) { UserDefaults.standard.set(data, forKey: "kp.conversations") }
        if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: "kp.settings") }
    }
    func saveSettings() { save() }
    private func load() {
        if let data = UserDefaults.standard.data(forKey: "kp.conversations"), let saved = try? JSONDecoder().decode([Conversation].self, from: data) { conversations = saved; selectedId = saved.first?.id }
        if let data = UserDefaults.standard.data(forKey: "kp.settings"), let saved = try? JSONDecoder().decode(AppSettings.self, from: data) { settings = saved }
    }
}
