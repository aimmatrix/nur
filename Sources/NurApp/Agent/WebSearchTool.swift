import Foundation
import NurCore

/// Web search through the Parallel Search API (https://api.parallel.ai/v1beta/search).
/// Key: PARALLEL_API_KEY env var, else the Keychain item "parallel-api-key" (Settings → General).
/// Used for things the Quran/hadith tools can't answer: halal certification listings, restaurant info,
/// scholars' published fatwas, current dates (e.g. moon sighting announcements).
struct WebSearchTool: NurAgentTool {
    let name = "web_search"
    let description = """
    Search the live web (Parallel Search). Use it for: halal certification listings (HMC, HFA, zabihah) and \
    restaurant details, published answers from recognised scholars or fatwa bodies, and current events such as \
    moon-sighting announcements. Pass `objective` (what you want to find out, in a sentence) and optionally up to \
    3 short `queries`. Returns titles, URLs and excerpts. Cite the site you used. Never treat a web page as a \
    Quran or hadith source: use search_quran / search_hadith for those.
    """
    let inputSchemaJSON = """
    {"type":"object","properties":{"objective":{"type":"string","description":"What you want to find out"},\
    "queries":{"type":"array","items":{"type":"string"},"maxItems":3,"description":"Short keyword queries"}},\
    "required":["objective"],"additionalProperties":false}
    """

    static var apiKey: String? {
        if let env = ProcessInfo.processInfo.environment["PARALLEL_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !env.isEmpty { return env }
        if let k = LocalSecrets.get("parallel") { return k }
        return Keychain.get("parallel-api-key")
    }

    static var isConfigured: Bool { apiKey != nil }

    /// One Parallel Search request. Returns the HTTP status and the decoded body.
    static func search(key: String, objective: String, queries: [String], maxResults: Int, excerptChars: Int = 1200) async -> (Int, JSON?) {
        var body: JSON = [
            "objective": .string(objective),
            "max_results": .int(maxResults),
            "excerpts": ["max_chars_per_result": .int(excerptChars)],
        ]
        if !queries.isEmpty { body["search_queries"] = .array(queries.map { JSON.string($0) }) }
        var r = URLRequest(url: URL(string: "https://api.parallel.ai/v1beta/search")!)
        r.httpMethod = "POST"
        r.timeoutInterval = 30
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.setValue(key, forHTTPHeaderField: "x-api-key")
        r.setValue("search-extract-2025-10-10", forHTTPHeaderField: "parallel-beta")
        r.httpBody = body.encodedString().data(using: .utf8)
        guard let (data, resp) = try? await URLSession.shared.data(for: r) else { return (0, nil) }
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, try? JSONDecoder().decode(JSON.self, from: data))
    }

    func run(inputJSON: String) async throws -> String {
        let input = toolInput(inputJSON)
        guard let objective = input["objective"]?.string, !objective.isEmpty else {
            return #"{"error":"Pass an objective."}"#
        }
        guard let key = Self.apiKey else {
            return #"{"error":"Web search isn't set up (no Parallel API key). Answer without it and say so."}"#
        }
        let queries = (input["queries"]?.array ?? []).compactMap(\.string).prefix(3)
        let status: Int
        let j: JSON?
        (status, j) = await Self.search(key: key, objective: objective, queries: Array(queries), maxResults: 6)
        guard status == 200, let j else {
            return #"{"error":"Web search failed (HTTP \#(status)). Answer without it and say so."}"#
        }

        var results: [JSON] = []
        var hits: [SourceHit] = []
        for item in j["results"]?.array ?? [] {
            guard let urlString = item["url"]?.string, let url = URL(string: urlString) else { continue }
            let title = item["title"]?.string ?? url.host ?? urlString
            let excerpt = (item["excerpts"]?.array ?? []).compactMap(\.string).joined(separator: "\n…\n")
            let trimmed = String(excerpt.prefix(1200))
            // Card text: drop short menu/navigation lines ("Plan", "Go"...) so the card shows real sentences.
            let readable = trimmed.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.count >= 40 }.joined(separator: " ")
            results.append(["title": .string(title), "url": .string(urlString), "excerpt": .string(trimmed)])
            let host = (url.host ?? urlString).replacingOccurrences(of: "www.", with: "")
            hits.append(SourceHit(kind: .web, title: title, reference: host, text: String((readable.isEmpty ? trimmed : readable).prefix(400)),
                                  url: url, grade: nil, citeKeys: [[host.lowercased()]]))
        }
        await SourceLedger.shared.record(hits)
        if results.isEmpty { return #"{"results":[],"note":"Nothing found on the web."}"# }
        return JSON.object(["results": .array(results)]).encodedString()
    }
}
