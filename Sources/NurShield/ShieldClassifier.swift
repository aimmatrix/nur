// Classifies YouTube tiles. Rules first (instant, certain); then, if an LLM is registered,
// one batched call for whatever the rules let through. Results are cached by title.
import Foundation
import NurCore

actor ShieldClassifier {
    private var cache: [String: ClassifyResult] = [:]
    private var cacheOrder: [String] = []
    private let maxCache = 5000
    private let llmProvider: @Sendable () -> NurLLM?
    private let llmTimeout: Double

    init(llm: @escaping @Sendable () -> NurLLM? = { NurLLMRegistry.shared.llm }, llmTimeout: Double = 8) {
        self.llmProvider = llm
        self.llmTimeout = llmTimeout
    }

    func clearCache() { cache.removeAll(); cacheOrder.removeAll() }

    func classify(_ items: [ClassifyItem], settings: ShieldSettings) async -> [ClassifyResult] {
        guard settings.enabled else { return items.map { ClassifyResult(id: $0.id, block: false) } }
        let allowedChannels = Set(settings.allowedChannels.map { $0.lowercased().trimmingCharacters(in: .whitespaces) })
        let sig = settings.classifierSignature

        var out: [String: ClassifyResult] = [:]
        var needLLM: [ClassifyItem] = []

        for item in items.prefix(200) {
            let key = Self.cacheKey(item, sig)
            if let channel = item.channel?.lowercased().trimmingCharacters(in: .whitespaces), allowedChannels.contains(channel) {
                out[item.id] = ClassifyResult(id: item.id, block: false, reason: "Channel is on the allowlist")
            } else if let hit = cache[key] {
                out[item.id] = ClassifyResult(id: item.id, block: hit.block, reason: hit.reason, category: hit.category)
            } else if let hit = ShieldRules.classify(item, categories: settings.categories) {
                let r = ClassifyResult(id: item.id, block: true, reason: hit.reason, category: hit.category.rawValue)
                remember(key, r); out[item.id] = r
            } else {
                needLLM.append(item)
            }
        }

        if !needLLM.isEmpty, let llm = llmProvider() {
            let judged = await askLLM(llm, items: needLLM, categories: settings.categories)
            for item in needLLM {
                let r = judged[item.id] ?? ClassifyResult(id: item.id, block: false)
                // Only cache a definite LLM answer; a timeout should be retried next time.
                if judged[item.id] != nil { remember(Self.cacheKey(item, sig), r) }
                out[item.id] = ClassifyResult(id: item.id, block: r.block, reason: r.reason, category: r.category)
            }
        } else {
            for item in needLLM {
                let r = ClassifyResult(id: item.id, block: false)
                remember(Self.cacheKey(item, sig), r)
                out[item.id] = r
            }
        }
        return items.prefix(200).map { out[$0.id] ?? ClassifyResult(id: $0.id, block: false) }
    }

    private func remember(_ key: String, _ r: ClassifyResult) {
        if cache[key] == nil { cacheOrder.append(key) }
        cache[key] = r
        if cacheOrder.count > maxCache {
            let drop = cacheOrder.prefix(cacheOrder.count - maxCache)
            drop.forEach { cache.removeValue(forKey: $0) }
            cacheOrder.removeFirst(drop.count)
        }
    }

    static func cacheKey(_ item: ClassifyItem, _ sig: String) -> String {
        item.title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) + "\u{1F}" + (item.channel ?? "").lowercased() + "\u{1F}" + sig
    }

    // MARK: LLM

    private func askLLM(_ llm: NurLLM, items: [ClassifyItem], categories: Set<ShieldCategory>) async -> [String: ClassifyResult] {
        var results: [String: ClassifyResult] = [:]
        for chunk in stride(from: 0, to: items.count, by: 40).map({ Array(items[$0..<min($0 + 40, items.count)]) }) {
            let prompt = Self.llmPrompt(chunk, categories: categories)
            let text: String? = await withTaskGroup(of: String?.self) { group in
                group.addTask { try? await llm.complete(system: Self.llmSystem, prompt: prompt, maxTokens: 1200) }
                let timeout = llmTimeout
                group.addTask { try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000)); return nil }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first
            }
            guard let text else { continue }
            for r in Self.parseLLM(text, allowed: categories, ids: Set(chunk.map(\.id))) { results[r.id] = r }
        }
        return results
    }

    static let llmSystem = """
    You are the content filter of Nur, a family app for Muslim households. A parent has switched on some \
    categories of content to hide from their child on YouTube. For each video decide if it clearly belongs to one \
    of the enabled categories. Be fair: educational, Islamic, news-for-kids, sports and gaming content is fine \
    unless it clearly fits a category. Reply with ONLY a JSON array, no prose: \
    [{"id":"...","block":true|false,"category":"<one of the enabled category ids or null>","reason":"<5 words max>"}]
    """

    static func llmPrompt(_ items: [ClassifyItem], categories: Set<ShieldCategory>) -> String {
        let cats = categories.sorted().map { "\($0.rawValue) = \($0.label)" }.joined(separator: "; ")
        struct Row: Encodable { let id: String; let title: String; let channel: String?; let description: String? }
        let rows = items.map { Row(id: $0.id, title: $0.title, channel: $0.channel, description: $0.description.map { String($0.prefix(200)) }) }
        let json = (try? JSONEncoder().encode(rows)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        return "Enabled categories: \(cats)\nVideos:\n\(json)"
    }

    static func parseLLM(_ text: String, allowed: Set<ShieldCategory>, ids: Set<String>) -> [ClassifyResult] {
        guard let start = text.firstIndex(of: "["), let end = text.lastIndex(of: "]"), start < end,
              let data = String(text[start...end]).data(using: .utf8) else { return [] }
        struct Row: Decodable { let id: String; let block: Bool?; let category: String?; let reason: String? }
        guard let rows = try? JSONDecoder().decode([Row].self, from: data) else { return [] }
        return rows.compactMap { row in
            guard ids.contains(row.id) else { return nil }
            let cat = row.category.flatMap(ShieldCategory.init(rawValue:))
            if row.block == true, let cat, allowed.contains(cat) {
                let why = row.reason.map { "\(cat.label) (\($0.prefix(60)))" } ?? cat.label
                return ClassifyResult(id: row.id, block: true, reason: why, category: cat.rawValue)
            }
            return ClassifyResult(id: row.id, block: false)
        }
    }
}
