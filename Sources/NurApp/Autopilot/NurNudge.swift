// NurNudge: a non-activating floating card that drops down under the notch.
// Used by Autopilot (and the Watcher) to act without being asked.
import AppKit
import SwiftUI
import NurCore

@MainActor
final class NurNudge {
    static let shared = NurNudge()

    struct Action {
        let title: String
        let run: @MainActor () -> Void
        init(_ title: String, _ run: @escaping @MainActor () -> Void) {
            self.title = title
            self.run = run
        }
    }

    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?
    private var lastShown: [String: Date] = [:]
    private let dedupeWindow: TimeInterval = 6 * 3600
    private let width: CGFloat = 400
    private let defaultsKey = "nur.nudge.lastShown"

    private init() {
        if let raw = UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Double] {
            lastShown = raw.mapValues { Date(timeIntervalSince1970: $0) }
        }
    }

    func show(id: String, mood: NurMood = .talking, title: String, body: String,
              arabic: String? = nil, actions: [Action] = [], seconds: TimeInterval = 20) {
        let now = Date()
        if !id.hasPrefix("demo.") {
            if let last = lastShown[id], now.timeIntervalSince(last) < dedupeWindow { return }
            lastShown[id] = now
            lastShown = lastShown.filter { now.timeIntervalSince($0.value) < dedupeWindow }
            UserDefaults.standard.set(lastShown.mapValues { $0.timeIntervalSince1970 }, forKey: defaultsKey)
        }

        // A new nudge replaces the current one.
        if let old = panel { panel = nil; old.orderOut(nil) }
        dismissTask?.cancel()

        let view = NudgeCard(mood: mood, title: title, message: body, arabic: arabic,
                             actions: actions.prefix(3).map { $0 },
                             onAction: { [weak self] action in action.run(); self?.dismiss() },
                             onClose: { [weak self] in self?.dismiss() })
        let host = NSHostingView(rootView: view)
        host.frame.size = host.fittingSize
        let size = NSSize(width: width, height: max(host.fittingSize.height, 90))

        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = true
        p.isMovable = false
        p.contentView = host

        let (start, end) = frames(for: size)
        p.setFrame(start, display: false)
        p.alphaValue = 0
        p.orderFrontRegardless()
        panel = p

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.45
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1.35, 0.4, 1.0) // springy overshoot
            p.animator().setFrame(end, display: true)
            p.animator().alphaValue = 1
        }

        NurBus.shared.mood = mood
        NSSound(named: "Tink")?.play()

        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(seconds, 1) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        guard let p = panel else { return }
        panel = nil
        let (start, _) = frames(for: p.frame.size)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.3
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            p.animator().setFrame(start, display: true)
            p.animator().alphaValue = 0
        }, completionHandler: {
            p.orderOut(nil)
        })
        if NurBus.shared.mood != .prayer { NurBus.shared.mood = .idle }
    }

    /// Hidden (inside the notch) and shown (just below it) frames, top centre of the main screen.
    private func frames(for size: NSSize) -> (NSRect, NSRect) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let sf = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var notch: CGFloat = 32
        if #available(macOS 12.0, *), let s = screen, s.safeAreaInsets.top > 0 { notch = s.safeAreaInsets.top }
        let x = sf.midX - size.width / 2
        let shownY = sf.maxY - notch - 8 - size.height
        let hidden = NSRect(x: x, y: sf.maxY - size.height * 0.4, width: size.width, height: size.height)
        let shown = NSRect(x: x, y: shownY, width: size.width, height: size.height)
        return (hidden, shown)
    }
}

private struct NudgeCard: View {
    let mood: NurMood
    let title: String
    let message: String
    let arabic: String?
    let actions: [NurNudge.Action]
    let onAction: (NurNudge.Action) -> Void
    let onClose: () -> Void

    private let gold = Color(red: 0.949, green: 0.714, blue: 0.251)

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NurCatProvider.shared.view(mood, size: 52)
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(gold)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(action: onClose) {
                        Text("✕").font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundColor(.white.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                }
                Text(message)
                    .font(.system(size: 12.5, design: .rounded))
                    .foregroundColor(.white.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
                if let arabic, !arabic.isEmpty {
                    Text(arabic)
                        .font(.system(size: 16, design: .rounded))
                        .foregroundColor(gold.opacity(0.95))
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .environment(\.layoutDirection, .rightToLeft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !actions.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(Array(actions.enumerated()), id: \.offset) { i, action in
                            Button(action: { onAction(action) }) {
                                Text(action.title)
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(i == 0 ? .black : gold)
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Capsule().fill(i == 0 ? gold : gold.opacity(0.14)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .padding(14)
        .frame(width: 400, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(red: 0.05, green: 0.05, blue: 0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(gold.opacity(0.35), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
