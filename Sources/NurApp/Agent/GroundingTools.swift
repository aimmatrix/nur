import Foundation
import NurCore

/// A source a grounding tool actually returned. The chat shows a card for each source the final
/// answer cites (so we never show cards for sources the model didn't use).
struct SourceHit: Sendable, Hashable {
    enum Kind: String, Sendable { case quran, hadith, web }
    var kind: Kind
    var title: String          // "Al-Ma'idah 5:6" / "Sahih Muslim 243"
    var reference: String      // "Quran 5:6" / "Sahih Muslim 243"
    var text: String
    var url: URL?
    var grade: String?
    /// Lower-cased fragments; the answer cites this source if it contains ALL of one group.
    var citeKeys: [[String]]

    var card: NurCard { .source(title: title, reference: reference, text: text, url: url) }

    func isCited(in answer: String) -> Bool {
        let a = answer.lowercased()
        return citeKeys.contains { group in group.allSatisfy { a.contains($0) } }
    }
}

/// Sources found during the current answer.
@MainActor
final class SourceLedger {
    static let shared = SourceLedger()
    private(set) var hits: [SourceHit] = []
    func reset() { hits.removeAll() }
    func record(_ new: [SourceHit]) {
        for h in new where !hits.contains(where: { $0.reference == h.reference }) { hits.append(h) }
    }
}

private let httpSession: URLSession = {
    let c = URLSessionConfiguration.default
    c.timeoutIntervalForRequest = 20
    c.requestCachePolicy = .returnCacheDataElseLoad
    return URLSession(configuration: c)
}()

private func fetchJSON(_ url: URL) async throws -> JSON {
    let (data, resp) = try await httpSession.data(from: url)
    guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    return try JSONDecoder().decode(JSON.self, from: data)
}

private let stopwords: Set<String> = [
    "the", "a", "an", "is", "it", "i", "can", "do", "does", "my", "me", "of", "to", "in", "on", "and", "or", "for",
    "with", "what", "when", "how", "why", "are", "was", "be", "if", "about", "allowed", "permissible", "islam",
    "muslim", "quran", "hadith", "should", "you", "your", "we", "our", "they", "this", "that", "there", "say", "says",
    "while", "wearing", "still", "have", "has", "at", "as", "by", "from", "any", "which", "who", "will", "would",
]

/// Light synonym expansion: everyday words → the vocabulary of the English translations.
private let synonyms: [String: [String]] = [
    "wudu": ["ablution"], "wudhu": ["ablution"], "ablution": ["ablution"],
    "salah": ["prayer"], "salat": ["prayer"], "namaz": ["prayer"], "pray": ["prayer"], "praying": ["prayer"],
    "travel": ["journey"], "travelling": ["journey"], "traveling": ["journey"], "trip": ["journey"],
    "combine": ["together", "combined"], "combining": ["together", "combined"],
    "sick": ["ill"], "unwell": ["ill"], "illness": ["ill"],
    "fasting": ["fast"], "sawm": ["fast"], "ramadan": ["ramadhan", "fast"],
    "cat": ["cat"], "cats": ["cat"], "kitten": ["cat"],
    "nail": ["nail"], "nails": ["nail"], "polish": ["nail"],
    "mother": ["mother"], "parents": ["parents"], "charity": ["charity", "sadaqa"], "zakat": ["zakat", "alms"],
]

func searchTerms(_ query: String) -> [String] {
    let words = query.lowercased()
        .components(separatedBy: CharacterSet.alphanumerics.inverted)
        .filter { $0.count > 2 && !stopwords.contains($0) }
    var out: [String] = []
    for w in words {
        for t in synonyms[w] ?? [w] where !out.contains(t) { out.append(t) }
    }
    return Array(out.prefix(6))
}

// MARK: - search_quran

/// Quran search + ayah lookup via api.alquran.cloud, Sahih International translation (`en.sahih`).
struct SearchQuranTool: NurAgentTool {
    let name = "search_quran"
    let description = """
    Look up Quran ayahs (Sahih International English translation). Either pass `reference` like "5:6" or \
    "2:255-257" to fetch exact ayahs, or `query` with a few English keywords (e.g. "ablution prayer") to search the \
    translation. Returns ayah references, surah names, translation text and quran.com links. Only cite ayahs \
    returned here.
    """
    let inputSchemaJSON = """
    {"type":"object","properties":{"query":{"type":"string","description":"English keywords to search for"},\
    "reference":{"type":"string","description":"Surah:ayah or surah:start-end, e.g. 5:6"}},"additionalProperties":false}
    """

    func run(inputJSON: String) async throws -> String {
        let input = toolInput(inputJSON)
        var hits: [SourceHit] = []
        if let ref = input["reference"]?.string, !ref.isEmpty {
            hits = try await Self.lookup(ref)
        } else if let q = input["query"]?.string, !q.isEmpty {
            hits = try await Self.search(q)
        } else {
            return #"{"error":"Pass either reference or query."}"#
        }
        await SourceLedger.shared.record(hits)
        if hits.isEmpty { return #"{"results":[],"note":"No ayah matched. Tell the user no Quran source was found."}"# }
        let arr: [JSON] = hits.map {
            ["reference": .string($0.reference), "surah": .string($0.title), "translation": .string($0.text),
             "url": .string($0.url?.absoluteString ?? "")]
        }
        return JSON.object(["results": .array(arr), "translation": "Sahih International"]).encodedString()
    }

    static func hit(surah: Int, ayah: Int, surahName: String, text: String) -> SourceHit {
        SourceHit(kind: .quran, title: "\(surahName) \(surah):\(ayah)", reference: "Quran \(surah):\(ayah)", text: text,
                  url: URL(string: "https://quran.com/\(surah)/\(ayah)"), grade: nil,
                  citeKeys: [["\(surah):\(ayah)"]])
    }

    static func lookup(_ ref: String) async throws -> [SourceHit] {
        let parts = ref.replacingOccurrences(of: " ", with: "").split(separator: ":")
        guard parts.count == 2, let s = Int(parts[0]) else { return [] }
        let range = parts[1].split(separator: "-").compactMap { Int($0) }
        guard let first = range.first else { return [] }
        let last = min(range.count > 1 ? range[1] : first, first + 9)
        var out: [SourceHit] = []
        for a in first...last {
            do {
                let j = try await fetchJSON(URL(string: "https://api.alquran.cloud/v1/ayah/\(s):\(a)/en.sahih")!)
                guard let d = j["data"], let text = d["text"]?.string else { continue }
                out.append(hit(surah: s, ayah: a, surahName: d["surah"]?["englishName"]?.string ?? "Surah \(s)", text: text))
            } catch {
                if let offline = OfflineSources.quran["\(s):\(a)"] { out.append(offline) } else { throw error }
            }
        }
        return out
    }

    static func search(_ q: String) async throws -> [SourceHit] {
        let terms = searchTerms(q)
        guard !terms.isEmpty else { return [] }
        var scores: [String: (hit: SourceHit, score: Int)] = [:]
        var anyNetwork = false
        for t in terms.prefix(4) {
            guard let enc = t.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let url = URL(string: "https://api.alquran.cloud/v1/search/\(enc)/all/en.sahih") else { continue }
            guard let j = try? await fetchJSON(url) else { continue }
            anyNetwork = true
            for m in j["data"]?["matches"]?.array ?? [] {
                guard let s = m["surah"]?["number"]?.int, let a = m["numberInSurah"]?.int, let text = m["text"]?.string else { continue }
                let h = hit(surah: s, ayah: a, surahName: m["surah"]?["englishName"]?.string ?? "Surah \(s)", text: text)
                scores[h.reference, default: (h, 0)].score += 1
            }
        }
        if !anyNetwork {
            // Offline: search the small built-in set so the demo still works.
            return OfflineSources.quran.values.filter { h in terms.contains { h.text.lowercased().contains($0) } }
                .sorted { $0.reference < $1.reference }
        }
        return scores.values.sorted { $0.score != $1.score ? $0.score > $1.score : $0.hit.reference < $1.hit.reference }
            .prefix(5).map(\.hit)
    }
}

// MARK: - search_hadith

/// Hadith search over the fawazahmed0 hadith-api (free, no key, served from cdn.jsdelivr.net).
/// Whole English editions are downloaded once and cached on disk, then searched locally.
/// Numbers are the sunnah.com numbering (the API's `arabicnumber`).
struct SearchHadithTool: NurAgentTool {
    let name = "search_hadith"
    let description = """
    Search authentic hadith collections in English (Sahih al-Bukhari, Sahih Muslim, Sunan Abu Dawud, Jami \
    at-Tirmidhi, Sunan an-Nasa'i, Sunan Ibn Majah). Pass `query` (English keywords, e.g. "combine prayers journey") \
    and optionally `collection` (bukhari, muslim, abudawud, tirmidhi, nasai, ibnmajah). Or pass `collection` + \
    `number` (sunnah.com numbering) to fetch one hadith. Returns the reference, grade where known, text and a \
    sunnah.com link. Only cite hadith returned here.
    """
    let inputSchemaJSON = """
    {"type":"object","properties":{"query":{"type":"string"},\
    "collection":{"type":"string","enum":["bukhari","muslim","abudawud","tirmidhi","nasai","ibnmajah"]},\
    "number":{"type":"integer","description":"Hadith number (sunnah.com numbering)"}},"additionalProperties":false}
    """

    func run(inputJSON: String) async throws -> String {
        let input = toolInput(inputJSON)
        let collection = input["collection"]?.string
        var hits: [SourceHit]
        if let c = collection, let n = input["number"]?.int {
            hits = await HadithStore.shared.lookup(collection: c, number: n)
        } else if let q = input["query"]?.string, !q.isEmpty {
            let cols = collection.map { [$0] } ?? ["bukhari", "muslim", "abudawud"]
            hits = await HadithStore.shared.search(q, collections: cols)
        } else {
            return #"{"error":"Pass query, or collection + number."}"#
        }
        await SourceLedger.shared.record(hits)
        if hits.isEmpty { return #"{"results":[],"note":"No hadith matched. Tell the user no hadith source was found; do not quote one from memory."}"# }
        let arr: [JSON] = hits.map {
            ["reference": .string($0.reference), "grade": .string($0.grade ?? "not graded in this dataset"),
             "text": .string($0.text), "url": .string($0.url?.absoluteString ?? "")]
        }
        return JSON.object(["results": .array(arr)]).encodedString()
    }
}

actor HadithStore {
    static let shared = HadithStore()

    struct Hadith: Sendable {
        let number: String      // sunnah.com number, e.g. "243" or "705"
        let text: String
        let lower: String
        let grade: String?
    }

    static let names: [String: (title: String, keys: [String])] = [
        "bukhari": ("Sahih al-Bukhari", ["bukhari"]),
        "muslim": ("Sahih Muslim", ["muslim"]),
        "abudawud": ("Sunan Abu Dawud", ["dawud"]),
        "tirmidhi": ("Jami at-Tirmidhi", ["tirmidhi"]),
        "nasai": ("Sunan an-Nasa'i", ["nasa"]),
        "ibnmajah": ("Sunan Ibn Majah", ["majah"]),
    ]

    private var loaded: [String: [Hadith]] = [:]

    private var cacheDir: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("dev.deendevelopers.nur/hadith", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func collection(_ c: String) async -> [Hadith]? {
        if let h = loaded[c] { return h }
        guard Self.names[c] != nil else { return nil }
        let file = cacheDir.appendingPathComponent("eng-\(c).json")
        var data = try? Data(contentsOf: file)
        if data == nil,
           let url = URL(string: "https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@1/editions/eng-\(c).min.json"),
           let (d, r) = try? await httpSession.data(from: url), (r as? HTTPURLResponse)?.statusCode == 200 {
            try? d.write(to: file)
            data = d
        }
        guard let data, let j = try? JSONDecoder().decode(JSON.self, from: data) else { return nil }
        let list: [Hadith] = (j["hadiths"]?.array ?? []).compactMap { h in
            guard let text = h["text"]?.string, text.count > 40 else { return nil }
            let arabic = h["arabicnumber"].flatMap { v -> String? in
                if let s = v.string { return s }
                if let i = v.int { return String(i) }
                return nil
            }
            let num = (arabic ?? h["hadithnumber"]?.int.map(String.init) ?? "")
                .split(separator: ".").first.map(String.init) ?? ""
            let grades = (h["grades"]?.array ?? []).compactMap { g -> String? in
                guard let n = g["name"]?.string, let gr = g["grade"]?.string else { return nil }
                return "\(gr) (\(n))"
            }
            let defaultGrade = (c == "bukhari" || c == "muslim") ? "Sahih" : nil
            return Hadith(number: num, text: text, lower: text.lowercased(),
                          grade: grades.isEmpty ? defaultGrade : grades.prefix(2).joined(separator: "; "))
        }
        loaded[c] = list
        return list
    }

    private func hit(_ c: String, _ h: Hadith) -> SourceHit {
        let meta = Self.names[c] ?? (c, [c])
        return SourceHit(kind: .hadith, title: "\(meta.title) \(h.number)", reference: "\(meta.title) \(h.number)",
                         text: h.text, url: URL(string: "https://sunnah.com/\(c):\(h.number)"), grade: h.grade,
                         citeKeys: meta.keys.map { [$0, h.number] })
    }

    func lookup(collection c: String, number n: Int) async -> [SourceHit] {
        guard let list = await collection(c) else {
            return OfflineSources.hadith["\(c):\(n)"].map { [$0] } ?? []
        }
        guard let h = list.first(where: { $0.number == String(n) }) else { return [] }
        return [hit(c, h)]
    }

    func search(_ q: String, collections: [String]) async -> [SourceHit] {
        let terms = searchTerms(q)
        guard !terms.isEmpty else { return [] }
        var scored: [(SourceHit, Int)] = []
        var anyLoaded = false
        for c in collections {
            guard let list = await collection(c) else { continue }
            anyLoaded = true
            var seen = Set<String>()
            for h in list {
                let score = terms.reduce(0) { $0 + (h.lower.contains($1) ? 1 : 0) }
                let needed = min(terms.count, terms.count >= 3 ? terms.count - 1 : terms.count)
                guard score >= needed, seen.insert(h.number).inserted else { continue }
                // Prefer shorter, focused narrations among equal scores.
                scored.append((hit(c, h), score * 10_000 - min(h.text.count, 9_999)))
            }
        }
        if !anyLoaded {
            return OfflineSources.hadith.values.filter { h in terms.allSatisfy { h.text.lowercased().contains($0) } }
                .sorted { $0.reference < $1.reference }
        }
        return scored.sorted { $0.1 > $1.1 }.prefix(5).map(\.0)
    }
}

/// A few verified sources bundled for when the network is down during a demo. Texts were fetched
/// from the same APIs (en.sahih; fawazahmed0 eng editions) on 2026-11-28.
enum OfflineSources {
    static let quran: [String: SourceHit] = {
        let list: [(Int, Int, String, String)] = [
            (5, 6, "Al-Ma'idah", "O you who have believed, when you rise to [perform] prayer, wash your faces and your forearms to the elbows and wipe over your heads and wash your feet to the ankles. And if you are in a state of janabah, then purify yourselves. But if you are ill or on a journey or one of you comes from the place of relieving himself or you have contacted women and do not find water, then seek clean earth and wipe over your faces and hands with it. Allah does not intend to make difficulty for you, but He intends to purify you and complete His favor upon you that you may be grateful."),
            (4, 101, "An-Nisaa", "And when you travel throughout the land, there is no blame upon you for shortening the prayer, [especially] if you fear that those who disbelieve may disrupt [or attack] you. Indeed, the disbelievers are ever to you a clear enemy."),
            (2, 286, "Al-Baqara", "Allah does not charge a soul except [with that within] its capacity. It will have [the consequence of] what [good] it has gained, and it will bear [the consequence of] what [evil] it has earned. \"Our Lord, do not impose blame upon us if we have forgotten or erred. Our Lord, and lay not upon us a burden like that which You laid upon those before us. Our Lord, and burden us not with that which we have no ability to bear. And pardon us; and forgive us; and have mercy upon us. You are our protector, so give us victory over the disbelieving people.\""),
            (2, 185, "Al-Baqara", "The month of Ramadhan [is that] in which was revealed the Qur'an, a guidance for the people and clear proofs of guidance and criterion. So whoever sights [the new moon of] the month, let him fast it; and whoever is ill or on a journey - then an equal number of other days. Allah intends for you ease and does not intend for you hardship and [wants] for you to complete the period and to glorify Allah for that [to] which He has guided you; and perhaps you will be grateful."),
        ]
        var d: [String: SourceHit] = [:]
        for (s, a, n, t) in list { d["\(s):\(a)"] = SearchQuranTool.hit(surah: s, ayah: a, surahName: n, text: t) }
        return d
    }()

    static let hadith: [String: SourceHit] = {
        let list: [(String, Int, String, String)] = [
            ("muslim", 243, "Sahih", "Jabir reported:'Umar b. Khattab said that a person performed ablution and left a small part equal to the space of a nail (unwashed). The Apostle of Allah (ﷺ) saw that and said: Go back and perform ablution well. He then went back (performed ablution well) and offered the prayer"),
            ("bukhari", 1107, "Sahih", "Narrated Ibn `Abbas: Allah's Messenger (ﷺ) used to offer the Zuhr and `Asr prayers together on journeys, and also used to offer the Maghrib and `Isha' prayers together. Narrated Anas bin Malik: The Prophet (ﷺ) used to offer the Maghrib and the `Isha' prayers together on journeys"),
            ("muslim", 705, "Sahih", "Ibn 'Abbas reported that the Messenger of Allah (ﷺ) combined the prayers as he set on a journey in the expedition to Tabuk. He combined the noon prayer with the afternoon prayer and the sunset prayer with the 'Isha' prayer. Sa'id (one of the rawis) said to Ibn 'Abbas:What prompted him to do this? He said: He wanted that his Ummah should not be put to (unnecessary) hardship"),
            ("bukhari", 1117, "Sahih", "Narrated `Imran bin Husain: I had piles, so I asked the Prophet (ﷺ) about the prayer. He said, \"Pray while standing and if you can't, pray while sitting and if you cannot do even that, then pray Lying on your side"),
            ("abudawud", 75, "Hasan Sahih (Al-Albani)", "Narrated AbuQatadah: Kabshah, daughter of Ka'b ibn Malik and wife of Ibn AbuQatadah, reported: AbuQatadah visited (me) and I poured out water for him for ablution. A cat came and drank some of it and he tilted the vessel for it until it drank some of it. Kabshah said: He saw me looking at him; he asked me: Are you surprised, my niece? I said: Yes. He then reported the Messenger of Allah (ﷺ) as saying: It is not unclean; it is one of those (males or females) who go round among you"),
        ]
        var d: [String: SourceHit] = [:]
        for (c, n, g, t) in list {
            let meta = HadithStore.names[c]!
            d["\(c):\(n)"] = SourceHit(kind: .hadith, title: "\(meta.title) \(n)", reference: "\(meta.title) \(n)", text: t,
                                       url: URL(string: "https://sunnah.com/\(c):\(n)"), grade: g,
                                       citeKeys: meta.keys.map { [$0, String(n)] })
        }
        return d
    }()
}
