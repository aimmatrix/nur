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
