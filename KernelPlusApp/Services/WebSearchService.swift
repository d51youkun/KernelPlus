import Foundation

struct WebSearchResult {
    let title: String
    let url: String
    let snippet: String
}

/// Web search without any API key. DuckDuckGo's HTML endpoint answers
/// most requests with a bot challenge (HTTP 202, no results), so Bing's
/// HTML results are the primary source and DuckDuckGo is the fallback.
/// Search is best-effort context, never a hard dependency of a reply.
enum WebSearchService {
    private static let ua = "Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    static func search(_ query: String) async -> [WebSearchResult] {
        if let r = await searchBing(query), !r.isEmpty { return r }
        if let r = await searchDDG(query), !r.isEmpty { return r }
        return []
    }

    /// Reference block appended to the system prompt, with sources the
    /// model is asked to cite.
    static func contextBlock(_ results: [WebSearchResult]) -> String {
        var lines = ["[Web search results - reference]"]
        for (i, r) in results.enumerated() {
            lines.append("\(i + 1). \(r.title)")
            lines.append("URL: \(r.url)")
            if !r.snippet.isEmpty { lines.append(r.snippet) }
        }
        lines.append("関連する場合は上記の検索結果を使い、回答の末尾に「出典：」として使ったページのURLを示してください。")
        return lines.joined(separator: "\n")
    }

    // MARK: Bing (primary)

    private static func searchBing(_ query: String) async -> [WebSearchResult]? {
        var comps = URLComponents(string: "https://www.bing.com/search")
        comps?.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "setlang", value: "ja")]
        guard let url = comps?.url, let html = await fetch(url) else { return nil }
        var results: [WebSearchResult] = []
        for block in html.components(separatedBy: "class=\"b_algo\"").dropFirst() {
            if results.count >= 5 { break }
            guard let h2 = block.range(of: "<h2"), let hrefKey = block.range(of: "href=\"", range: h2.lowerBound..<block.endIndex) else { continue }
            let afterHref = block[hrefKey.upperBound...]
            guard let hrefEnd = afterHref.firstIndex(of: "\"") else { continue }
            let rawURL = String(afterHref[..<hrefEnd])
            guard let aEnd = afterHref.range(of: "</a>") else { continue }
            let anchor = afterHref[..<aEnd.lowerBound]
            guard let tagEnd = anchor.lastIndex(of: ">") else { continue }
            let title = clean(String(anchor[anchor.index(after: tagEnd)...]))
            var snippet = ""
            if let p = block.range(of: "<p", range: aEnd.upperBound..<block.endIndex),
               let pEnd = block.range(of: "</p>", range: p.lowerBound..<block.endIndex),
               let pTagEnd = block[p.lowerBound..<pEnd.lowerBound].lastIndex(of: ">") {
                snippet = clean(String(block[block.index(after: pTagEnd)..<pEnd.lowerBound]))
            }
            if title.count > 3 {
                results.append(WebSearchResult(title: title, url: decodeBingRedirect(rawURL), snippet: snippet))
            }
        }
        return results
    }

    /// Bing result links are redirectors (bing.com/ck/a?u=a1<base64>);
    /// decode them so the model cites the real page.
    private static func decodeBingRedirect(_ raw: String) -> String {
        let decoded = decodeEntities(raw)
        guard decoded.contains("bing.com/ck/a"),
              let comps = URLComponents(string: decoded),
              let u = comps.queryItems?.first(where: { $0.name == "u" })?.value,
              u.hasPrefix("a1") else { return decoded }
        var b64 = String(u.dropFirst(2)).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        if let data = Data(base64Encoded: b64), let s = String(data: data, encoding: .utf8), s.hasPrefix("http") { return s }
        return decoded
    }

    // MARK: DuckDuckGo (fallback)

    private static func searchDDG(_ query: String) async -> [WebSearchResult]? {
        var comps = URLComponents(string: "https://html.duckduckgo.com/html/")
        comps?.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = comps?.url, let html = await fetch(url) else { return nil }
        // Titles + links from result__a anchors.
        var heads: [(String, String)] = []
        for part in html.components(separatedBy: "result__a").dropFirst() {
            if heads.count >= 5 { break }
            guard let hrefKey = part.range(of: "href=\"") else { continue }
            let after = part[hrefKey.upperBound...]
            guard let hrefEnd = after.firstIndex(of: "\""), let aEnd = after.range(of: "</a>") else { continue }
            var link = decodeEntities(String(after[..<hrefEnd]))
            if let uc = URLComponents(string: link), let uddg = uc.queryItems?.first(where: { $0.name == "uddg" })?.value { link = uddg }
            let anchor = after[..<aEnd.lowerBound]
            guard let tagEnd = anchor.lastIndex(of: ">") else { continue }
            let title = clean(String(anchor[anchor.index(after: tagEnd)...]))
            if title.count > 3 { heads.append((title, link)) }
        }
        // Snippets.
        var snippets: [String] = []
        for part in html.components(separatedBy: "result__snippet").dropFirst() {
            if snippets.count >= 5 { break }
            guard let close = part.range(of: "</a>") else { continue }
            var seg = String(part[..<close.lowerBound])
            if let gt = seg.lastIndex(of: ">") { seg = String(seg[seg.index(after: gt)...]) }
            let text = clean(seg)
            if text.count > 10 { snippets.append(text) }
        }
        guard !heads.isEmpty else { return nil }
        return heads.enumerated().map { i, h in
            WebSearchResult(title: h.0, url: h.1, snippet: i < snippets.count ? snippets[i] : "")
        }
    }

    // MARK: helpers

    private static func fetch(_ url: URL) async -> String? {
        var req = URLRequest(url: url)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 12
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let html = String(data: data, encoding: .utf8) else { return nil }
        return html
    }

    private static func clean(_ raw: String) -> String {
        let noTags = raw.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return decodeEntities(noTags).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ s: String) -> String {
        var out = s
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
        // Numeric entities &#1234;
        while let r = out.range(of: "&#\\d+;", options: .regularExpression) {
            let num = out[r].dropFirst(2).dropLast()
            if let n = Int(num), let scalar = UnicodeScalar(n) {
                out.replaceSubrange(r, with: String(Character(scalar)))
            } else { break }
        }
        return out
    }
}
