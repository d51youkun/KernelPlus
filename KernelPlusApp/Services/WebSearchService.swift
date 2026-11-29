import Foundation
/// Minimal web search via DuckDuckGo's HTML endpoint. Returns a plain
/// text block of the top snippets, or nil on any failure (search is
/// best-effort context, never a hard dependency of a reply).
enum WebSearchService {
    static func search(_ query: String) async -> String? {
        var comps = URLComponents(string: "https://html.duckduckgo.com/html/")
        comps?.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 10
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let html = String(data: data, encoding: .utf8) else { return nil }
        var snippets: [String] = []
        for part in html.components(separatedBy: "result__snippet").dropFirst() {
            if snippets.count >= 5 { break }
            guard let close = part.range(of: "</a>") else { continue }
            var seg = String(part[..<close.lowerBound])
            if let gt = seg.lastIndex(of: ">") { seg = String(seg[seg.index(after: gt)...]) }
            var text = seg.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            text = text.replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if text.count > 10 { snippets.append(text) }
        }
        guard !snippets.isEmpty else { return nil }
        return snippets.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    }
}
