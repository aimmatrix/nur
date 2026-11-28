import Foundation
import NurCore
import NurSalah
import NurShield

/// Demo agent used when there is no API key. It still calls the real tools (so the source cards,
/// halal verdicts and prayer cards are genuine), then streams a canned answer that cites only
/// those sources.
@MainActor
struct OfflineAgent: NurAgentRunner {
    struct Script {
        let matches: (String) -> Bool
        let calls: [(tool: String, input: String)]
        let answer: String
        let kidsAnswer: String?
    }

    static let demoQuestions = [
        "Can I pray with nail polish on?",
        "Can I combine prayers when travelling?",
        "Is a cat's leftover water clean for wudu?",
        "Can I pray sitting down if I'm ill?",
        "Is Dishoom Shoreditch halal?",
        "When is the next prayer?",
        "Where is the nearest masjid?",
    ]

    static let scripts: [Script] = [
        Script(
            matches: { $0.contains("nail") || $0.contains("polish") },
            calls: [("search_quran", #"{"reference":"5:6"}"#), ("search_hadith", #"{"collection":"muslim","number":243}"#)],
            answer: """
            **Short answer:** with ordinary nail polish on, your wudu isn't valid, so take it off before wudu.

            In wudu, water has to reach the parts Allah lists in **Quran 5:6**: the face, the arms up to the elbows, the head and the feet. Normal polish is a waterproof layer, so the nails under it stay dry. In **Sahih Muslim 243**, the Prophet ﷺ saw a man who had left a dry spot the size of a nail and told him: "Go back and perform ablution well."

            - **All four madhabs** agree that a waterproof layer stops wudu from being complete.
            - **"Breathable" polish** is debated: some scholars accept it if water truly passes through, many stay cautious.
            - **Henna** only stains the nail, so it's fine.

            If you're not praying at the moment (for example during your period), polish is no problem at all. 🐾
            """,
            kidsAnswer: """
            Good question! When we make wudu, the water has to touch our nails. Allah tells us which parts to wash in **Quran 5:6**. Nail polish is like a raincoat for your nails, so the water can't get in. The Prophet ﷺ once told a man who missed a tiny dry spot to go back and do his wudu well (**Sahih Muslim 243**). So take the polish off before wudu, and you can wear it again after! 💅🐾
            """),
        Script(
            matches: { q in ["travel", "journey", "combin", "qasr", "shorten", "trip"].contains { q.contains($0) } },
            calls: [("search_quran", #"{"reference":"4:101"}"#), ("search_hadith", #"{"collection":"bukhari","number":1107}"#),
                    ("search_hadith", #"{"collection":"muslim","number":705}"#)],
            answer: """
            Yes, travelling brings real ease to salah.

            - **Shortening (qasr):** the 4-rak'ah prayers (Dhuhr, Asr, Isha) become 2. Allah says there is "no blame upon you for shortening the prayer" when you travel (**Quran 4:101**).
            - **Combining (jam'):** the Prophet ﷺ prayed Dhuhr with Asr, and Maghrib with Isha, together on journeys (**Sahih al-Bukhari 1107**, **Sahih Muslim 705**). Fajr is never shortened or combined.

            **Where the madhabs differ:** the Hanafi school shortens but only truly combines at Arafah and Muzdalifah; the Maliki, Shafi'i and Hanbali schools allow combining while travelling. They also differ on the minimum distance (often given as about 80 km) and on how long a stay still counts as travel.

            If the salah lock appears on your trip, just tap **Travelling** and I'll help you plan it. ✈️
            """,
            kidsAnswer: nil),
        Script(
            matches: { $0.range(of: #"\b(cats?|kittens?)\b"#, options: .regularExpression) != nil },
            calls: [("search_hadith", #"{"collection":"abudawud","number":75}"#)],
            answer: """
            Yes, it's clean! 🐱 In **Sunan Abu Dawud 75** (graded hasan sahih), Abu Qatadah tilted his wudu water so a cat could drink, then explained that the Prophet ﷺ said: "It is not unclean; it is one of those who go round among you."

            So the water is still pure and you can make wudu with it. The Hanafi school calls using it slightly disliked (makruh) when other water is easy to get, but it is still pure. Being kind to cats is part of our tradition too, which I fully support. 😸
            """,
            kidsAnswer: nil),
        Script(
            matches: { q in ["sitting", "sit down", "chair", " ill", "sick", "unwell", "injur", "can't stand"].contains { q.contains($0) } },
            calls: [("search_quran", #"{"reference":"2:286"}"#), ("search_hadith", #"{"collection":"bukhari","number":1117}"#)],
            answer: """
            Yes. Allah "does not charge a soul except [with that within] its capacity" (**Quran 2:286**). The Prophet ﷺ told Imran bin Husain, who was unwell: "Pray while standing and if you can't, pray while sitting and if you cannot do even that, then pray lying on your side" (**Sahih al-Bukhari 1117**).

            - Stand if you can, even for part of the prayer.
            - If bowing or prostrating is hard, lower your head a little for ruku' and a bit more for sujud.
            - Scholars differ on details, such as using a chair when you could sit on the floor.

            For a long-term condition, your local imam can help with the details. Get well soon. 🤍
            """,
            kidsAnswer: nil),
    ]

    func respond(history: [JSON], tools: [NurAgentTool], kids: Bool, events: AgentEvents) async throws -> [JSON] {
        let question = Self.lastUserText(history)
        let q = " " + question.lowercased()
        var answer: String

        if ["masjid", "mosque", "musalla", "place to pray", "where can i pray", "where to pray"].contains(where: { q.contains($0) }) {
            answer = await masjids(tools: tools, events: events)
        } else if q.contains("halal") || q.contains("restaurant") || q.contains("zabiha") {
            answer = await halal(question, events: events)
        } else if q.contains("next prayer") || q.contains("prayer time") || q.contains("when is") && Self.mentionsPrayer(q) {
            answer = prayerTimes()
        } else if let script = Self.scripts.first(where: { $0.matches(q) }) {
            for call in script.calls {
                events.status(AgentPrompt.statusLabel(forTool: call.tool))
                _ = await runTool(tools, name: call.tool, input: call.input)
                events.toolFinished()
                try await Task.sleep(nanoseconds: 250_000_000)
            }
            answer = (kids ? script.kidsAnswer : nil) ?? script.answer
        } else {
            answer = await searchOnly(question, tools: tools, events: events)
        }

        events.status(nil)
        try await Self.streamOut(answer, events: events)
        return history + [["role": "assistant", "content": .string(answer)]]
    }

    /// Offline demo still finds real masjids (Apple Maps needs no key), then writes a short summary.
    private func masjids(tools: [NurAgentTool], events: AgentEvents) async -> String {
        events.status(AgentPrompt.statusLabel(forTool: "find_nearby_masjids"))
        let (out, isError) = await runTool(tools, name: "find_nearby_masjids", input: "{}")
        events.toolFinished()
        guard !isError, let j = JSON.parse(out), let results = j["results"]?.array, !results.isEmpty else {
            return "I couldn't find a masjid near you right now. Check your location in Settings → Salah and try again. 🐾"
        }
        let near = j["near"]?.string ?? "you"
        var lines = ["Here are the closest masjids to \(near):", ""]
        for (i, r) in results.prefix(3).enumerated() {
            let name = r["name"]?.string ?? "Masjid"
            let km = r["distance_km"].flatMap { v -> String? in if case .double(let d) = v { return String(format: "%.1f km", d) }; return v.int.map { "\($0) km" } } ?? ""
            let walk = r["walk_minutes"]?.int.map { "about \($0) min walk" } ?? ""
            lines.append("\(i + 1). **\(name)**: \(km), \(walk)")
        }
        if let next = j["next_prayer"]?.string { lines += ["", "Next prayer: \(next)."] }
        lines += ["", "Tap **Directions** on the map card to head over. 🐾"]
        return lines.joined(separator: "\n")
    }

    static func mentionsPrayer(_ q: String) -> Bool {
        ["fajr", "dhuhr", "zuhr", "asr", "maghrib", "isha", "prayer", "salah"].contains { q.contains($0) }
    }

    static func lastUserText(_ history: [JSON]) -> String {
        for m in history.reversed() where m["role"]?.string == "user" {
            if let s = m["content"]?.string { return s }
            if let arr = m["content"]?.array {
                let t = arr.compactMap { $0["type"]?.string == "text" ? $0["text"]?.string : nil }.joined(separator: " ")
                if !t.isEmpty { return t }
            }
        }
        return ""
    }

    static func streamOut(_ text: String, events: AgentEvents) async throws {
        var chunk = ""
        for ch in text {
            chunk.append(ch)
            if ch == " " || ch == "\n" {
                events.text(chunk)
                chunk = ""
                try await Task.sleep(nanoseconds: 18_000_000)
            }
        }
        if !chunk.isEmpty { events.text(chunk) }
    }

    private func halal(_ question: String, events: AgentEvents) async -> String {
        events.status("Checking halal evidence…")
        let place = question
            .replacingOccurrences(of: #"(?i)\b(check|if|is|are|this|the|restaurant|place|halal|zabiha|can i eat at|eat at)\b"#,
                                  with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"[?:!]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if place.isEmpty { return "Tell me the restaurant's name (and area), or paste a Google Maps link, and I'll check it. 🍽️" }
        let verdict = await HalalChecker.shared.check(place, latitude: nil, longitude: nil)
        NurCardSink.shared.post(.halal(verdict))
        events.toolFinished()
        let label: String
        switch verdict.level {
        case .certified: label = "looks **certified halal**"
        case .claimsHalal: label = "**says it's halal, but I couldn't find a certificate**"
        case .notHalal: label = "**doesn't look halal**"
        case .unknown: label = "is **unclear**: I couldn't find enough evidence"
        }
        var s = "**\(verdict.placeName)** \(label). \(verdict.summary)"
        if let q = verdict.questionsToAsk.first { s += "\n\nIf you go, it's worth asking: *\(q)*" }
        s += "\n\nThis is a confidence check, not a fatwa."
        return s
    }

    private func prayerTimes() -> String {
        let salah = SalahController.shared
        if !salah.today.isEmpty { NurCardSink.shared.post(.prayerTimes(salah.today)) }
        guard let next = salah.next else { return "I couldn't work out today's prayer times yet. Check Settings → Salah for your location." }
        let tf = DateFormatter()
        tf.timeStyle = .short
        let mins = max(0, Int(next.time.timeIntervalSinceNow / 60))
        let rel = mins >= 60 ? "\(mins / 60)h \(mins % 60)m" : "\(mins)m"
        return "Next is **\(next.name)** at **\(tf.string(from: next.time))**, in \(rel). I'll give you a gentle nudge 10 minutes before. 🕌"
    }

    private func searchOnly(_ question: String, tools: [NurAgentTool], events: AgentEvents) async -> String {
        let input = JSON.object(["query": .string(question)]).encodedString()
        events.status(AgentPrompt.statusLabel(forTool: "search_quran"))
        _ = await runTool(tools, name: "search_quran", input: input)
        events.status(AgentPrompt.statusLabel(forTool: "search_hadith"))
        _ = await runTool(tools, name: "search_hadith", input: input)
        events.toolFinished()
        try? await Task.sleep(nanoseconds: 300_000_000)   // let the ledger record the hits
        let hits = Array(SourceLedger.shared.hits.prefix(3))
        let demo = Self.demoQuestions.prefix(4).map { "- \($0)" }.joined(separator: "\n")
        if hits.isEmpty {
            return """
            I couldn't find a Quran or hadith source for that, and I won't guess. 🐾

            I'm in **offline demo mode** (no Claude API key yet), so full answers need a key in Settings → General. Try one of these:
            \(demo)
            """
        }
        let list = hits.map { h -> String in
            let snippet = h.text.split(separator: " ").prefix(22).joined(separator: " ")
            return "- **\(h.reference)**: \(snippet)…"
        }.joined(separator: "\n")
        return """
        I'm in **offline demo mode** (no Claude API key yet), so I can't write a full answer, but here's what I found in the sources:

        \(list)

        These are search matches, not a ruling. Add an API key in Settings → General for a proper answer.
        """
    }
}
