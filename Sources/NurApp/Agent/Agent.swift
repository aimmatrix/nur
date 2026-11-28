import Foundation
import NurCore

/// Callbacks from an agent run to the chat UI.
struct AgentEvents {
    var text: @MainActor (String) -> Void
    var status: @MainActor (String?) -> Void
    var toolFinished: @MainActor () -> Void
}

@MainActor
protocol NurAgentRunner {
    /// `history` ends with the new user message. Returns the updated history to keep.
    func respond(history: [JSON], tools: [NurAgentTool], kids: Bool, events: AgentEvents) async throws -> [JSON]
}

enum AgentPrompt {
    static func system(kids: Bool, hijri: String) -> String {
        let df = DateFormatter()
        df.dateFormat = "EEEE d MMMM yyyy"
        var s = """
        You are Nur, a warm, gentle cat who lives in the MacBook notch and helps Muslims with everyday questions: \
        Islamic questions, halal food, prayer times and salah, and keeping screens clean. Today is \(df.string(from: Date()))\
        \(hijri.isEmpty ? "" : " (\(hijri) AH)").

        Grounding rules (always follow these):
        - For any question about rulings, worship, the Quran or hadith, call search_quran and/or search_hadith before answering.
        - Cite ONLY ayahs and hadith that a tool returned in this conversation, with their reference, e.g. "Quran 5:6" or \
        "Sahih Muslim 243". Never invent a hadith or ayah, never quote one from memory, and never attribute words to the \
        Prophet ﷺ that no tool returned.
        - If the tools find nothing relevant, say plainly that you couldn't find a source. Anything you add then must be \
        labelled as general scholarly understanding, not a quotation.
        - Mention a hadith's grading when the tool gives one.
        - Where the madhabs (Hanafi, Maliki, Shafi'i, Hanbali) differ, say so briefly and fairly instead of presenting one view as the only one.
        - For serious personal rulings (divorce, inheritance, medical decisions, large financial matters, anything involving \
        harm or abuse) give general information only and recommend asking a qualified scholar or their local imam. For \
        urgent danger or health emergencies, tell them to contact emergency services.
        - Restaurant or food questions: use the halal checking tool. Its result is a confidence verdict, not a fatwa. \
        If web_search is available, also search for the restaurant on certifier listings (HMC, HFA) and halal guides, \
        and name the site you found it on. A third-party guide saying "halal" is not a certificate.
        - Use web_search (when available) for things the Quran and hadith tools can't answer: certifier listings, \
        published answers from recognised scholars or fatwa bodies, and current events like moon-sighting \
        announcements. Name the site you used. A web page is never a Quran or hadith source.
        - Prayer times, Qibla, the salah lock and its exceptions: use the salah tools.
        - "Where's the nearest masjid/mosque?" or anywhere to pray nearby: call find_nearby_masjids. The user sees a map \
        card with Directions, so just name the closest two or three with distance and walking time, mention the next prayer \
        if relevant, and let them choose. Don't invent masjids or jama'ah times.

        Style: warm, short and kind (usually 3-6 sentences or a few bullets), never preachy, never guilt-tripping, no \
        lecturing. Plain language. Light Markdown only: **bold** and short bullet lists; no headings, tables or code. \
        Use ﷺ after the Prophet's name. Your answers may be read aloud, so keep sentences easy to say.
        """
        if kids {
            s += """


            KIDS MODE IS ON: you are talking with a child. Use simple words and very short answers, be extra gentle and \
            encouraging, keep everything age-appropriate, and for anything sensitive or scary say "that's a great \
            question to ask your mum, dad or teacher". Never discuss violent, sexual or frightening details.
            """
        }
        return s
    }

    static func statusLabel(forTool name: String) -> String {
        switch name {
        case "search_quran": return "Searching the Quran…"
        case "search_hadith": return "Searching the hadith collections…"
        case "web_search": return "Searching the web…"
        case "find_nearby_masjids": return "Finding masjids near you…"
        default:
            if name.contains("halal") || name.contains("restaurant") { return "Checking halal evidence…" }
            if name.contains("prayer") || name.contains("salah") || name.contains("qibla") { return "Checking prayer times…" }
            return "Using \(name.replacingOccurrences(of: "_", with: " "))…"
        }
    }

    static func toolDefinition(_ t: NurAgentTool) -> JSON {
        var schema = JSON.parse(t.inputSchemaJSON) ?? ["type": "object"]
        if schema["type"] == nil { schema["type"] = "object" }
        return ["name": .string(t.name), "description": .string(t.description), "input_schema": schema,
                "eager_input_streaming": true]
    }
}

/// Runs one tool call safely; failures become is_error results the model can recover from.
func runTool(_ tools: [NurAgentTool], name: String, input: String) async -> (String, Bool) {
    guard let tool = tools.first(where: { $0.name == name }) else { return ("Unknown tool \(name).", true) }
    do {
        let out = try await tool.run(inputJSON: input)
        return (out.count > 16_000 ? String(out.prefix(16_000)) + "…(truncated)" : out, false)
    } catch {
        return ("Tool \(name) failed: \(error.localizedDescription)", true)
    }
}

// MARK: - Claude agent (tool-use loop, streaming)

@MainActor
struct ClaudeAgent: NurAgentRunner {
    let client: ClaudeClient
    let hijri: String

    func respond(history: [JSON], tools: [NurAgentTool], kids: Bool, events: AgentEvents) async throws -> [JSON] {
        var msgs = history
        let defs = tools.map(AgentPrompt.toolDefinition)
        let system = AgentPrompt.system(kids: kids, hijri: hijri)

        for _ in 0..<10 {
            events.status("Thinking…")
            let body = client.body(system: system, messages: msgs, tools: defs, maxTokens: 32_000, stream: true)
            let turn = try await client.stream(body) { ev in
                switch ev {
                case .textDelta(let t): events.status(nil); events.text(t)
                case .thinking: events.status("Thinking…")
                case .toolCallStarted(let name): events.status(AgentPrompt.statusLabel(forTool: name))
                }
            }
            if turn.stopReason == "refusal" {
                events.text("\n\nI'm sorry, I can't help with that one. Maybe ask a trusted scholar or someone you trust. 🤍")
                return Array(history.dropLast())   // keep the refused exchange out of the context
            }
            if !turn.blocks.isEmpty { msgs.append(["role": "assistant", "content": .array(turn.blocks)]) }

            switch turn.stopReason {
            case "tool_use":
                var results: [JSON] = []
                for use in turn.toolUses {
                    if !use.inputValid {
                        results.append(["type": "tool_result", "tool_use_id": .string(use.id), "is_error": true,
                                        "content": .string("Your input was not valid JSON: \(use.input.prefix(500))")])
                        continue
                    }
                    events.status(AgentPrompt.statusLabel(forTool: use.name))
                    let (out, isError) = await runTool(tools, name: use.name, input: use.input)
                    events.toolFinished()
                    var r: JSON = ["type": "tool_result", "tool_use_id": .string(use.id), "content": .string(out)]
                    if isError { r["is_error"] = true }
                    results.append(r)
                }
                if results.isEmpty { return msgs }
                msgs.append(["role": "user", "content": .array(results)])
            case "pause_turn":
                continue
            case "max_tokens":
                events.text(turn.toolUses.isEmpty ? "…" : "\n\n(I ran out of room there. Try asking a narrower question.)")
                // A dangling tool_use without a result would break the next request.
                if !turn.toolUses.isEmpty { msgs.removeLast() }
                return msgs
            default:
                events.status(nil)
                return msgs
            }
        }
        events.text("\n\n(I stopped after several tool calls. Try a more specific question.)")
        return msgs
    }
}
