import Foundation
/// Long-term memory, ChatGPT/Muse style: short facts about the user
/// that persist across all conversations and are injected into the
/// system prompt. Stored as a plain string array in UserDefaults.
final class MemoryStore: ObservableObject {
    static let shared = MemoryStore()
    @Published var items: [String] = [] { didSet { persist() } }
    private let key = "kp.memories"
    init() { items = UserDefaults.standard.stringArray(forKey: key) ?? [] }

    func add(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !items.contains(t) else { return }
        items.append(t)
    }
    func remove(at offsets: IndexSet) { items.remove(atOffsets: offsets) }
    private func persist() { UserDefaults.standard.set(items, forKey: key) }

    /// Block appended to the system prompt when memory is enabled.
    var promptBlock: String {
        guard !items.isEmpty else { return "" }
        return "\n\n[User memory - saved facts about the user]\n" + items.map { "- " + $0 }.joined(separator: "\n")
    }
}
