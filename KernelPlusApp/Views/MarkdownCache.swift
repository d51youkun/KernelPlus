import SwiftUI

/// Caches Markdown parsing results across renders.
/// AttributedString(markdown:) is expensive; re-parsing every message on
/// every SwiftUI render pass (selection changes, stats ticks, streaming
/// updates) made the whole UI feel like it was running at half speed.
final class MarkdownCache {
    static let shared = MarkdownCache()
    private final class Box {
        let value: AttributedString
        init(_ v: AttributedString) { value = v }
    }
    private let cache = NSCache<NSString, Box>()
    private init() { cache.countLimit = 300 }

    func attributed(for content: String) -> AttributedString {
        let key = content as NSString
        if let hit = cache.object(forKey: key) { return hit.value }
        let parsed = (try? AttributedString(markdown: content)) ?? AttributedString(content)
        cache.setObject(Box(parsed), forKey: key)
        return parsed
    }
}
