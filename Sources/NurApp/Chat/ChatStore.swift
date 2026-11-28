import AppKit
import Foundation
import SwiftUI
import NurCore
import NurSalah
import NurShield

struct ChatMessage: Identifiable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    var text: String
    var cards: [NurCardBox] = []
    var isStreaming = false
    var isError = false
    /// A screenshot the user asked about (halal screen check).
    var image: NSImage? = nil
}

/// Chat state + agent orchestration. One conversation, kept for the app session.
@MainActor
final class ChatStore: ObservableObject {
    static let shared = ChatStore()

    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var busy = false
    @Published private(set) var status: String?
    @Published var draft = ""
    /// Bumped to ask the chat view to focus its text field.
    @Published var focusRequest = 0

    private var history: [JSON] = []
    private var task: Task<Void, Never>?

    var isOffline: Bool { AppSettings.shared.apiKey == nil }

    var allTools: [NurAgentTool] {
        [SearchQuranTool(), SearchHadithTool(), FindMasjidsTool()] + (WebSearchTool.isConfigured ? [WebSearchTool()] : []) + SalahController.shared.tools + ShieldController.shared.tools
    }

    func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        draft = ""
        Speaker.shared.stop()
        messages.append(ChatMessage(role: .user, text: text))
        messages.append(ChatMessage(role: .assistant, text: "", isStreaming: true))
        let idx = messages.count - 1
        history.append(["role": "user", "content": .string(text)])
        busy = true
        status = "Thinking…"
        NurBus.shared.mood = .thinking
        SourceLedger.shared.reset()
        _ = NurCardSink.shared.drain()

        let settings = AppSettings.shared
        let kids = NurBus.shared.kidsMode
        let agent: NurAgentRunner
        if let key = settings.apiKey {
            agent = ClaudeAgent(client: ClaudeClient(apiKey: key, model: settings.model, effort: settings.effort),
                                hijri: SalahController.shared.hijriDateText)
        } else {
            agent = OfflineAgent()
        }
        let events = AgentEvents(
            text: { [weak self] t in
                guard let self, idx < self.messages.count else { return }
                self.messages[idx].text += t
            },
            status: { [weak self] s in self?.status = s },
            toolFinished: { [weak self] in self?.collectCards(into: idx) })

        let tools = allTools
        let snapshot = history
        task = Task { [weak self] in
            do {
                let updated = try await agent.respond(history: snapshot, tools: tools, kids: kids, events: events)
                self?.finish(idx, history: updated, error: nil)
            } catch is CancellationError {
                self?.finish(idx, history: snapshot.dropLast().map { $0 }, error: nil)
            } catch {
                self?.finish(idx, history: snapshot.dropLast().map { $0 }, error: error)
            }
        }
    }

    func stop() { task?.cancel() }

    func clear() {
        stop()
        Speaker.shared.stop()
        messages.removeAll()
        history.removeAll()
    }

    /// The island's Masjids pane → "Map": show the full map card as a Q&A pair, also added to the
    /// history so the user can ask follow-ups ("which one has parking?").
    func showMasjids(_ r: FindMasjidsTool.Nearby) {
        guard !busy, !r.places.isEmpty else { return }
        let question = "Where is the nearest masjid?"
        var lines = ["Here are the masjids closest to \(r.near):"]
        for (i, p) in r.places.prefix(3).enumerated() {
            lines.append("\(i + 1). \(p.name), \(PlacesCard.distance(p.distanceMeters)) (~\(p.walkingMinutes) min walk)")
        }
        lines.append("Tap Directions for walking directions.")
        if let note = r.locationNote { lines.append(note) }
        let answer = lines.joined(separator: "\n")
        messages.append(ChatMessage(role: .user, text: question))
        messages.append(ChatMessage(role: .assistant, text: answer,
                                    cards: [NurCardBox(card: .places(title: r.title, origin: r.origin, r.places))]))
        history.append(["role": "user", "content": .string(question)])
        history.append(["role": "assistant", "content": .string(answer)])
    }

    /// The halal radar's "Details": the full verdict card as a Q&A pair (in the history for follow-ups).
    func showHalal(_ v: HalalVerdict, seenOn platform: String) {
        guard !busy else { return }
        let question = "Is \(v.placeName) halal?"
        let answer = "I checked \(v.placeName) when you opened it on \(platform). \(v.summary)"
        messages.append(ChatMessage(role: .user, text: question))
        messages.append(ChatMessage(role: .assistant, text: answer, cards: [NurCardBox(card: .halal(v))]))
        history.append(["role": "user", "content": .string(question)])
        history.append(["role": "assistant", "content": .string(Self.halalHistory(v, answer: answer))])
    }

    /// "Halal check → My screen / Select area": screenshot, read it, check the restaurant, answer in the chat.
    func checkScreenForHalal(_ mode: ScreenHalalCheck.Mode) {
        guard !busy else { NurBus.shared.island = .expanded; return }
        busy = true
        status = "Taking a screenshot…"
        task = Task { [weak self] in
            let image: NSImage?
            do {
                image = try await ScreenHalalCheck.capture(mode)
            } catch {
                guard let self else { return }
                self.busy = false; self.status = nil
                let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.messages.append(ChatMessage(role: .assistant, text: "⚠️ " + msg, isError: true))
                NurBus.shared.island = .expanded
                NurBus.shared.flash(.unsure)
                if case ScreenHalalCheck.Failure.needsPermission = error { ScreenHalalCheck.openScreenRecordingSettings() }
                return
            }
            guard let self else { return }
            guard let image else {   // Esc while selecting
                self.busy = false; self.status = nil
                return
            }
            Speaker.shared.stop()
            let question = mode == .selectArea ? "Is this restaurant halal? (I selected part of my screen)" : "Is this restaurant halal? (screenshot of my screen)"
            self.messages.append(ChatMessage(role: .user, text: "Is this halal?", image: image))
            self.messages.append(ChatMessage(role: .assistant, text: "", isStreaming: true))
            let idx = self.messages.count - 1
            NurBus.shared.island = .expanded
            NurBus.shared.mood = .thinking
            let out = await ScreenHalalCheck.analyze(image, mode: mode) { [weak self] s in self?.status = s }
            let v = out.verdict
            var answer: String
            if let name = out.name, let src = out.nameSource {
                answer = "I read your screen and found **\(name)** (from \(src)). \(v.summary)"
            } else {
                answer = v.summary
            }
            if v.level == .unknown || v.level == .claimsHalal { answer += " The questions below are worth asking them." }
            if idx < self.messages.count {
                self.messages[idx].text = answer
                self.messages[idx].cards = [NurCardBox(card: .halal(v))]
                self.messages[idx].isStreaming = false
            }
            self.history.append(["role": "user", "content": .string(question)])
            self.history.append(["role": "assistant", "content": .string(Self.halalHistory(v, answer: answer))])
            self.busy = false
            self.status = nil
            NurBus.shared.flash(v.isPartial ? .unsure : v.level.islandMood, seconds: 3)
            if AppSettings.shared.speakReplies { Speaker.shared.speak(answer.replacingOccurrences(of: "**", with: ""), kids: NurBus.shared.kidsMode) }
        }
    }

    /// The assistant turn kept in the history: the reply plus the evidence, so follow-ups can use it.
    private static func halalHistory(_ v: HalalVerdict, answer: String) -> String {
        let ev = v.evidence.prefix(8).map { "- [\($0.source)] \($0.detail)" }.joined(separator: "\n")
        return "\(answer)\n\n(Halal check result: \(v.level.rawValue) for \(v.placeName)\(v.address.map { ", \($0)" } ?? ""). Evidence:\n\(ev))"
    }

    /// Ask about something dropped on the island (a link or some text).
    func askAbout(dropped: String) {
        let s = dropped.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        let prompt: String
        if s.hasPrefix("http"), s.lowercased().contains("google") && s.lowercased().contains("map") {
            prompt = "Is this restaurant halal? \(s)"
        } else if s.hasPrefix("http") {
            prompt = "Can you tell me about this link from an Islamic point of view? \(s)"
        } else {
            prompt = "Can you help me understand this?\n\n\(s.prefix(4000))"
        }
        send(prompt)
    }

    private func collectCards(into idx: Int) {
        guard idx < messages.count else { return }
        let fresh = NurCardSink.shared.drain()
        if !fresh.isEmpty { messages[idx].cards.append(contentsOf: fresh) }
    }

    private func finish(_ idx: Int, history updated: [JSON], error: Error?) {
        history = updated
        busy = false
        status = nil
        guard idx < messages.count else { return }
        collectCards(into: idx)
        messages[idx].isStreaming = false
        if let error {
            let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            messages[idx].text += (messages[idx].text.isEmpty ? "" : "\n\n") + "⚠️ " + msg
            messages[idx].isError = true
            NurBus.shared.flash(.unsure)
            return
        }
        // Source cards for every source the answer actually cites.
        let answer = messages[idx].text
        for hit in SourceLedger.shared.hits where hit.isCited(in: answer) {
            messages[idx].cards.append(NurCardBox(card: hit.card))
        }
        if messages[idx].text.isEmpty && messages[idx].cards.isEmpty { messages[idx].text = "…" }

        if AppSettings.shared.speakReplies, !answer.isEmpty {
            Speaker.shared.speak(answer, kids: NurBus.shared.kidsMode)
        } else if NurBus.shared.mood == .thinking {
            NurBus.shared.mood = .idle
        }
    }
}
