// The halal checker's research step: searches the web for the restaurant (Parallel Search, or Claude's own web
// search when there is no Parallel key), then asks Claude to weigh the map data, the page the user has open, the
// restaurant's website and the search results, and give a clear verdict with sources.
import Foundation
import NurCore
import NurShield
import os

private let log = Logger(subsystem: "dev.deendevelopers.nur", category: "halal-research")

struct HalalResearcher: HalalResearching {
    let anthropicKey: String
    let model: String
    let parallelKey: String?

    /// Registers (or clears) the researcher. Needs a Claude key; web search uses Parallel when it has a key.
    @MainActor static func refresh() {
        let s = AppSettings.shared
        if let key = s.apiKey {
            HalalResearch.shared.provider = HalalResearcher(anthropicKey: key, model: s.model, parallelKey: WebSearchTool.apiKey)
        } else {
            HalalResearch.shared.provider = nil
        }
    }

    struct Found: Sendable { var title: String; var url: String; var excerpt: String }

    func research(_ input: HalalResearchInput) async -> HalalVerdict? {
        let t0 = Date()
        let client = ClaudeClient(apiKey: anthropicKey, model: model, effort: "low")
        let place = [input.name, input.area].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        var found: [Found] = []
        if let parallelKey {
            found = await search(key: parallelKey, place: place)
        }
        let prompt = Self.prompt(input, found: found)
        let text: String
        do {
            if parallelKey != nil, !found.isEmpty {
                text = try await client.completeJSON(system: Self.system, content: .string(prompt), schema: Self.schema, maxTokens: 4096)
            } else {
                // No Parallel results: let Claude search the web itself.
                text = try await client.completeWithWebSearch(
                    system: Self.system + " Search the web first (the restaurant's own site, halal certifier listings such as HMC and HFA, delivery apps, reviews). Reply with ONLY a JSON object with keys level, summary, evidence (array of {source, detail, url}), questions (array of strings), same_restaurant (boolean), partial (boolean).",
                    prompt: prompt, maxUses: 4, maxTokens: 8000)
            }
        } catch {
            log.error("research failed: \(String(describing: error), privacy: .public)")
            return nil
        }
        guard let v = Self.verdict(from: text, input: input, found: found) else {
            log.error("research returned no usable verdict")
            return nil
        }
        log.notice("researched in \(Int(Date().timeIntervalSince(t0)), privacy: .public)s: \(v.level.rawValue, privacy: .public) (\(found.count, privacy: .public) search results)")
        return v
    }

    // MARK: Search

    private func search(key: String, place: String) async -> [Found] {
        let objective = "Is the restaurant \(place) halal? Find whether its meat is halal, any halal certification (HMC, HFA or another certifier), and whether it serves pork or alcohol."
        let queries = ["\(place) halal", "\(place) halal certified HMC HFA", "\(place) menu pork"]
        let (status, j) = await WebSearchTool.search(key: key, objective: objective, queries: queries, maxResults: 8, excerptChars: 1500)
        guard status == 200, let j else {
            log.error("parallel search failed: HTTP \(status, privacy: .public)")
            return []
        }
        return (j["results"]?.array ?? []).compactMap { item in
            guard let url = item["url"]?.string else { return nil }
            let excerpt = (item["excerpts"]?.array ?? []).compactMap(\.string).joined(separator: "\n…\n")
            return Found(title: item["title"]?.string ?? url, url: url, excerpt: String(excerpt.prefix(1500)))
        }
    }

    // MARK: Prompt

    static let system = """
    You decide whether a restaurant is halal for a Muslim user, using ONLY the evidence given (and your own web \
    searches when you have the tool). Pick one level:
    - certified: a halal certifier (HMC, HFA, or another named body) lists or certifies this restaurant, or the \
    restaurant itself names its certifier.
    - claimsHalal: the restaurant, its delivery-app listing (a "Halal" tag), or reliable listings/reviews say its \
    meat is halal, but no certifier is named.
    - notHalal: it serves pork, says its meat is not halal, or reliable sources say it is not halal.
    - unknown: ONLY when nothing found says anything about its meat. Do not hide behind unknown when the evidence \
    points one way; weigh it and decide.
    Rules: make sure each piece of evidence is about THIS restaurant (same name and branch or chain); ignore other \
    places with similar names and other restaurants listed on the same page. A chain-wide policy counts for its \
    branches. Serving alcohol alone does not make the food non-halal: say so as a caveat in the summary instead. \
    When only some of the food is halal (halal options, halal on request, only some meats), or pork is served or \
    cooked on site, set partial to true and say which parts are halal; the level then describes the halal part \
    (certified if that meat is certified, else claimsHalal). If none of the meat is halal, it is notHalal. Never invent facts, certifiers or URLs. \
    The summary is 1–3 plain sentences that start with the answer, warm and direct, no emojis, not a fatwa. \
    Evidence: 2–6 short items, each naming its source and the URL it came from (only URLs given to you or found \
    by your search). Questions: 2–3 short questions the user could ask the restaurant. \
    same_restaurant: false if the evidence is about a different place than the one asked about.
    """

    static let schema: JSON = [
        "type": "object",
        "properties": [
            "level": ["type": "string", "enum": ["certified", "claimsHalal", "notHalal", "unknown"]],
            "summary": ["type": "string"],
            "evidence": ["type": "array", "items": [
                "type": "object",
                "properties": ["source": ["type": "string"], "detail": ["type": "string"], "url": ["type": "string"]],
                "required": ["source", "detail", "url"], "additionalProperties": false,
            ]],
            "questions": ["type": "array", "items": ["type": "string"]],
            "same_restaurant": ["type": "boolean"],
            "partial": ["type": "boolean"],
        ],
        "required": ["level", "summary", "evidence", "questions", "same_restaurant", "partial"],
        "additionalProperties": false,
    ]

    static func prompt(_ i: HalalResearchInput, found: [Found]) -> String {
        var p = "Restaurant: \(i.name)\n"
        if let a = i.area, !a.isEmpty { p += "Area: \(a)\n" }
        if let a = i.address { p += "Address: \(a)\n" }
        p += "Found on OpenStreetMap: \(i.foundOnMap ? "yes" : "no")\n"
        if let v = i.ruleVerdict, i.foundOnMap || !v.evidence.isEmpty {
            p += "\nWhat the map data and the restaurant's own website showed (rule-based level: \(v.level.rawValue)):\n"
            for e in v.evidence.prefix(12) { p += "- [\(e.source)] \(e.detail)\(e.url.map { " (\($0.absoluteString))" } ?? "")\n" }
        }
        if let text = i.pageText, !text.isEmpty {
            p += "\nThe page the user has open\(i.pageURL.map { " (\($0))" } ?? "") shows this text (navigation and other restaurants may be mixed in):\n<<<\n\(text.prefix(5000))\n>>>\n"
        }
        if !found.isEmpty {
            p += "\nWeb search results:\n"
            for (n, f) in found.enumerated() { p += "[\(n + 1)] \(f.title) — \(f.url)\n\(f.excerpt)\n\n" }
        }
        p += "\nIs \(i.name) halal?"
        return p
    }

    // MARK: Parse

    static func verdict(from text: String, input: HalalResearchInput, found: [Found]) -> HalalVerdict? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"),
              let j = JSON.parse(String(text[start...end])),
              let levelRaw = j["level"]?.string, let level = HalalVerdict.Level(rawValue: levelRaw),
              let summary = j["summary"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty else { return nil }
        if case .bool(false) = j["same_restaurant"] ?? .null, level != .unknown { return nil }
        let rule = input.ruleVerdict
        var evidence: [HalalVerdict.Evidence] = (j["evidence"]?.array ?? []).prefix(6).compactMap { e in
            guard let detail = e["detail"]?.string, !detail.isEmpty else { return nil }
            let url = e["url"]?.string.flatMap { $0.isEmpty ? nil : URL(string: $0) }
            return .init(source: e["source"]?.string ?? "Web", detail: detail, url: url.flatMap { $0.scheme?.hasPrefix("http") == true ? $0 : nil })
        }
        // Keep the map listing for reference.
        if let map = rule?.evidence.first(where: { $0.source == "OpenStreetMap" && $0.url != nil }),
           !evidence.contains(where: { $0.url == map.url }) {
            evidence.append(map)
        }
        let questions = (j["questions"]?.array ?? []).compactMap(\.string).filter { !$0.isEmpty }.prefix(3)
        return HalalVerdict(placeName: rule.map { input.foundOnMap ? $0.placeName : input.name } ?? input.name,
                            address: input.address, level: level, summary: summary, evidence: evidence,
                            questionsToAsk: questions.isEmpty ? (rule?.questionsToAsk ?? []) : Array(questions),
                            partial: level != .notHalal && j["partial"] == .bool(true))
    }
}
