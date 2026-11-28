import SwiftUI
import NurCore
import NurCat

struct ChatView: View {
    @ObservedObject var chat = ChatStore.shared
    @ObservedObject var bus = NurBus.shared
    @ObservedObject var listener = Listener.shared
    @ObservedObject var speaker = Speaker.shared
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var island: IslandModel
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(NurTheme.line)
            messages
            if let s = chat.status ?? listener.problem {
                HStack(spacing: 6) {
                    if chat.busy { ProgressView().controlSize(.mini).tint(NurTheme.gold) }
                    Text(s).font(NurFont.rounded(11, .medium)).foregroundStyle(NurTheme.muted)
                    Spacer()
                }
                .padding(.horizontal, 18).padding(.bottom, 4)
                .transition(.opacity)
            }
            inputBar
        }
        .onExitCommand { island.setState(.rest) }
        .onChange(of: chat.focusRequest) { _, _ in inputFocused = true }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { inputFocused = true } }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            LiveCat(size: 40, onTap: { island.pet() })
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 1) {
                Text("Nur").font(NurFont.rounded(17, .bold)).foregroundStyle(NurTheme.cream)
                Text(subtitle).font(NurFont.rounded(11)).foregroundStyle(NurTheme.muted)
            }
            if bus.kidsMode { Badge(text: "Kids", icon: "figure.and.child.holdinghands") }
            if chat.isOffline { Badge(text: "Offline demo", icon: "wifi.slash") }
            Spacer()
            HeaderButton(icon: speaker.speaking ? "speaker.wave.2.fill" : (settings.speakReplies ? "speaker.wave.2" : "speaker.slash"),
                         help: "Spoken replies") {
                if speaker.speaking { speaker.stop() } else { settings.speakReplies.toggle() }
            }
            HeaderButton(icon: "trash", help: "Clear chat") { chat.clear() }
            HeaderButton(icon: "gearshape", help: "Settings") { SettingsWindow.show() }
            HeaderButton(icon: "chevron.up", help: "Close (Esc)") { island.setState(.rest) }
        }
        .padding(.horizontal, 16)
        .padding(.top, island.geometry.notchHeight + 6)
        .padding(.bottom, 10)
    }

    private var subtitle: String {
        switch bus.mood {
        case .listening: return "Listening…"
        case .thinking: return "Thinking…"
        case .talking: return "Speaking…"
        default: return "Ask me anything, with sources"
        }
    }

    // MARK: Messages

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if chat.messages.isEmpty { welcome }
                    ForEach(chat.messages) { m in
                        MessageRow(message: m).id(m.id)
                    }
                    Color.clear.frame(height: 4).id("bottom")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.never)
            .onChange(of: chat.messages.last?.text) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: chat.messages.last?.cards.count) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Assalamu alaykum 🤍").font(NurFont.rounded(20, .bold)).foregroundStyle(NurTheme.cream)
            Text(chat.isOffline
                 ? "I'm in offline demo mode (no Claude API key). These questions work fully, with real sources:"
                 : "Ask me about salah, wudu, halal food or anything on your mind. I only quote sources I actually find.")
                .font(NurFont.rounded(13)).foregroundStyle(NurTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            FlowChips(items: OfflineAgent.demoQuestions) { chat.send($0) }
            Text("Tip: drop a link or some text onto the notch to ask about it. ⌥Space opens me anywhere, double-tap ⌥ to talk.")
                .font(NurFont.rounded(11)).foregroundStyle(NurTheme.muted.opacity(0.8))
        }
        .padding(.vertical, 8)
    }

    // MARK: Input

    private var inputBar: some View {
        HStack(spacing: 10) {
            PushToTalkButton(listener: listener) { text in
                if !text.isEmpty { chat.send(text) }
            }
            ZStack(alignment: .leading) {
                if chat.draft.isEmpty && !listener.listening {
                    Text(bus.kidsMode ? "Ask Nur a question…" : "Ask about salah, halal food, a hadith…")
                        .font(NurFont.rounded(14)).foregroundStyle(NurTheme.muted.opacity(0.7))
                }
                if listener.listening {
                    Text(listener.transcript.isEmpty ? "Listening…" : listener.transcript)
                        .font(NurFont.rounded(14)).foregroundStyle(NurTheme.gold).lineLimit(2)
                } else {
                    TextField("", text: $chat.draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(NurFont.rounded(14))
                        .foregroundStyle(NurTheme.cream)
                        .lineLimit(1...4)
                        .focused($inputFocused)
                        .onSubmit { chat.send(chat.draft) }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(NurTheme.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(inputFocused ? NurTheme.gold.opacity(0.6) : NurTheme.line, lineWidth: 1))

            Button {
                if chat.busy { chat.stop() } else { chat.send(chat.draft) }
            } label: {
                Image(systemName: chat.busy ? "stop.fill" : "arrow.up")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(NurTheme.notch)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(NurTheme.gold.opacity(chat.busy || !chat.draft.isEmpty ? 1 : 0.4)))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .padding(.top, 6)
    }
}

struct MessageRow: View {
    let message: ChatMessage

    var body: some View {
        VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 8) {
            if let image = message.image {
                Image(nsImage: image)
                    .resizable().aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 220, maxHeight: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(NurTheme.line, lineWidth: 1))
            }
            if !message.text.isEmpty || message.isStreaming {
                bubble
            }
            ForEach(message.cards) { box in
                CardView(card: box.card)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
        .animation(.spring(response: 0.45, dampingFraction: 0.75), value: message.cards.count)
    }

    @ViewBuilder private var bubble: some View {
        let isUser = message.role == .user
        Group {
            if message.text.isEmpty {
                TypingDots()
            } else {
                Text(Self.markdown(message.text))
                    .font(NurFont.rounded(14))
                    .foregroundStyle(isUser ? NurTheme.notch : (message.isError ? Color.orange : NurTheme.cream))
                    .tint(NurTheme.gold)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(isUser ? NurTheme.gold : NurTheme.card))
        .frame(maxWidth: isUser ? 460 : .infinity, alignment: isUser ? .trailing : .leading)
    }

    static func markdown(_ s: String) -> AttributedString {
        // Inline Markdown only (keeps line breaks); turn list markers and headings into plain text.
        let text = s.replacingOccurrences(of: #"(?m)^(\s*)[-*]\s+"#, with: "$1•  ", options: .regularExpression)
            .replacingOccurrences(of: #"(?m)^#{1,6}\s+"#, with: "", options: .regularExpression)
        return (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

struct TypingDots: View {
    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<3) { i in
                    Circle().fill(NurTheme.gold)
                        .frame(width: 6, height: 6)
                        .opacity(0.35 + 0.65 * max(0, sin(t * 5 - Double(i) * 0.8)))
                }
            }
            .frame(height: 18)
        }
    }
}

struct PushToTalkButton: View {
    @ObservedObject var listener: Listener
    let onText: (String) -> Void
    @State private var pressing = false

    var body: some View {
        Image(systemName: listener.listening ? "waveform" : "mic.fill")
            .font(.system(size: 14, weight: .bold))
            .symbolEffect(.variableColor.iterative, isActive: listener.listening)
            .foregroundStyle(listener.listening ? NurTheme.notch : NurTheme.gold)
            .frame(width: 34, height: 34)
            .background(Circle().fill(listener.listening ? NurTheme.gold : NurTheme.card))
            .overlay(Circle().stroke(NurTheme.line, lineWidth: 1))
            .scaleEffect(pressing ? 1.12 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: pressing)
            .help("Hold to talk, or double-tap ⌥ anywhere")
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !pressing { pressing = true; listener.start() }
                    }
                    .onEnded { _ in
                        pressing = false
                        Task { onText(await listener.stop()) }
                    }
            )
    }
}

struct Badge: View {
    let text: String
    let icon: String
    var body: some View {
        Label(text, systemImage: icon)
            .font(NurFont.rounded(10, .semibold))
            .foregroundStyle(NurTheme.gold)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Capsule().fill(NurTheme.gold.opacity(0.14)))
    }
}

struct HeaderButton: View {
    let icon: String
    let help: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(hover ? NurTheme.gold : NurTheme.muted)
                .frame(width: 28, height: 28)
                .background(Circle().fill(hover ? NurTheme.card : .clear))
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hover = $0 }
    }
}

/// Wrapping row of suggestion chips.
struct FlowChips: View {
    let items: [String]
    let onTap: (String) -> Void
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(items, id: \.self) { q in
                Button { onTap(q) } label: {
                    Text(q).font(NurFont.rounded(12, .medium)).foregroundStyle(NurTheme.cream)
                        .padding(.horizontal, 11).padding(.vertical, 7)
                        .background(Capsule().fill(NurTheme.card))
                        .overlay(Capsule().stroke(NurTheme.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxW), height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}
