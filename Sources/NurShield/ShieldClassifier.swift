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
        guard settings.enabled else { return items.prefix(200).map { ClassifyResult(id: $0.id, level: .allow) } }
        let allowedChannels = Set(settings.allowedChannels.map { $0.lowercased().trimmingCharacters(in: .whitespaces) })
        let sig = settings.classifierSignature

        var out: [String: ClassifyResult] = [:]
        var needLLM: [ClassifyItem] = []

        for item in items.prefix(200) {
            let key = Self.cacheKey(item, sig)
            if let channel = item.channel?.lowercased().trimmingCharacters(in: .whitespaces), allowedChannels.contains(channel) {
                out[item.id] = ClassifyResult(id: item.id, level: .allow, reason: "Channel is on the allowlist")
            } else if let hit = cache[key] {
                out[item.id] = ClassifyResult(id: item.id, level: hit.level, reason: hit.reason, category: hit.category)
            } else {
                let v = ShieldRules.judge(item, categories: settings.categories)
                if v.level != .allow {
                    // Rules are certain for blocks and news warnings: no LLM call.
                    let r = ClassifyResult(id: item.id, level: v.level, reason: v.reason, category: v.category)
                    remember(key, r); out[item.id] = r
                } else {
                    needLLM.append(item)
                }
            }
        }

        if !needLLM.isEmpty, let llm = llmProvider() {
            let judged = await askLLM(llm, items: needLLM, categories: settings.categories)
            for item in needLLM {
                let r = judged[item.id] ?? ClassifyResult(id: item.id, level: .allow)
                // Only cache a definite LLM answer; a timeout should be retried next time.
                if judged[item.id] != nil { remember(Self.cacheKey(item, sig), r) }
                out[item.id] = ClassifyResult(id: item.id, level: r.level, reason: r.reason, category: r.category)
            }
        } else {
            for item in needLLM {
                let r = ClassifyResult(id: item.id, level: .allow)
                remember(Self.cacheKey(item, sig), r)
                out[item.id] = r
            }
        }
        return items.prefix(200).map { (out[$0.id] ?? ClassifyResult(id: $0.id, level: .allow)).applying(kidsMode: settings.kidsMode) }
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
                group.addTask { try? await llm.complete(system: Self.llmSystem, prompt: prompt, maxTokens: 1600) }
                let timeout = llmTimeout
                group.addTask { try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000)); return nil }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first
            }
            guard let text else { continue }
            for r in Self.parseLLM(text, allowed: categories, items: chunk) { results[r.id] = r }
        }
        return results
    }

    static let llmSystem = """
    You are the content filter of Nur, a family app for Muslim households. A parent has switched on some \
    categories of content to hide from their child on YouTube. For each video choose one level:
    - "block": it clearly belongs to an enabled category (for example sexual content or nudity, gore, gambling).
    - "warn": real news or current affairs (a news outlet, or a news-style report, update, analysis or explainer) \
    about war, attacks, crime or disasters that may show violence or injuries. Use category "news". News is NOT \
    violence content: never "block" news for violence alone. But news with sexual or nudity content is still \
    "block", and anything seeking gore ("graphic", "uncensored footage", "real death", "gore") is "block" as violence.
    - "allow": everything else. Be fair: educational, Islamic, news-for-kids, sports and gaming content is fine \
    unless it clearly fits a category.
    Reply with ONLY a JSON array, no prose: \
    [{"id":"...","level":"allow|warn|block","category":"<an enabled category id, \"news\", or null>","reason":"<5 words max>"}]
    """

    static func llmPrompt(_ items: [ClassifyItem], categories: Set<ShieldCategory>) -> String {
        let cats = categories.sorted().map { "\($0.rawValue) = \($0.label)" }.joined(separator: "; ")
        struct Row: Encodable { let id: String; let title: String; let channel: String?; let description: String? }
        let rows = items.map { Row(id: $0.id, title: $0.title, channel: $0.channel, description: $0.description.map { String($0.prefix(200)) }) }
        let json = (try? JSONEncoder().encode(rows)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        return "Enabled categories: \(cats)\nVideos:\n\(json)"
    }

    /// Parses the LLM's JSON array. Accepts `level` ("allow" | "warn" | "block") or the older `block` boolean.
    /// News awareness is enforced here too: a "violence" block on a news item without gore words becomes a warning.
    static func parseLLM(_ text: String, allowed: Set<ShieldCategory>, items: [ClassifyItem]) -> [ClassifyResult] {
        guard let start = text.firstIndex(of: "["), let end = text.lastIndex(of: "]"), start < end,
              let data = String(text[start...end]).data(using: .utf8) else { return [] }
        struct Row: Decodable { let id: String; let level: String?; let block: Bool?; let category: String?; let reason: String? }
        guard let rows = try? JSONDecoder().decode([Row].self, from: data) else { return [] }
        let byId = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return rows.compactMap { row in
            guard let item = byId[row.id] else { return nil }
            let level = row.level.flatMap { ShieldLevel(rawValue: $0.lowercased().trimmingCharacters(in: .whitespaces)) }
                ?? (row.block == true ? .block : .allow)
            let catRaw = row.category?.lowercased().trimmingCharacters(in: .whitespaces)
            let cat = catRaw.flatMap(ShieldCategory.init(rawValue:))
            let why = row.reason.map { String($0.prefix(60)) }
            let newsWarning = ClassifyResult(id: row.id, level: .warn, reason: ShieldRules.newsReason, category: "news")
            switch level {
            case .block:
                guard let cat, allowed.contains(cat) else { return ClassifyResult(id: row.id, level: .allow) }
                if cat == .violence, ShieldRules.isNews(item), ShieldRules.goreTerm(in: item.title) == nil { return newsWarning }
                return ClassifyResult(id: row.id, level: .block, reason: why.map { "\(cat.label) (\($0))" } ?? cat.label,
                                      category: cat.rawValue)
            case .warn:
                // A warning is about distressing (violent) content, so it needs violence or its own category on.
                let ok = allowed.contains(.violence) || (cat.map { allowed.contains($0) } ?? false)
                guard ok else { return ClassifyResult(id: row.id, level: .allow) }
                if cat == nil || cat == .violence { return newsWarning }
                return ClassifyResult(id: row.id, level: .warn, reason: why.map { "\(cat!.label) (\($0))" } ?? cat!.label,
                                      category: cat!.rawValue)
            case .allow:
                return ClassifyResult(id: row.id, level: .allow)
            }
        }
    }
}
