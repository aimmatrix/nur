import AppKit
import Carbon.HIToolbox
import SwiftUI
import NurCore
import NurSalah
import NurShield

/// Demo controls for live presentations: a small floating panel (and global shortcuts) that trigger
/// the salah lock, the break-reminder dhikr and a shield block on cue.
///
/// The panel is pinned: it opens at launch, has no close button, and comes back if anything hides it.
/// Shortcuts work anywhere:
///   ⌃⌥P  lock the screen for prayer (3-second warning, then the lock)
///   ⌃⌥B  break reminder with a dhikr suggestion
///   ⌃⌥S  shield block
///   ⌃⌥D  bring the panel to the front
@MainActor
enum DemoControls {
    enum Action: UInt32, CaseIterable {
        case prayerNow = 1, prayerSoon, breakReminder, shieldBlock, togglePanel

        var keyCode: Int? {
            switch self {
            case .prayerNow: return kVK_ANSI_P
            case .breakReminder: return kVK_ANSI_B
            case .shieldBlock: return kVK_ANSI_S
            case .togglePanel: return kVK_ANSI_D
            case .prayerSoon: return nil
            }
        }
    }

    static let lockLeadSeconds: TimeInterval = 3
    static let breakWorkedMinutes = 52

    static func run(_ action: Action) {
        switch action {
        case .prayerNow: SalahController.shared.simulatePrayer(inSeconds: lockLeadSeconds)
        case .prayerSoon: SalahController.shared.simulatePrayer(inSeconds: 30)
        case .breakReminder: BreakReminder.shared.present(workedMinutes: breakWorkedMinutes)
        case .shieldBlock: ShieldController.shared.simulateBlock()
        case .togglePanel: toggle()
        }
    }

    // MARK: Panel

    private static var panel: NSPanel?

    static var isVisible: Bool { panel?.isVisible == true }

    /// Pinned for presentations: "toggle" only ever brings the panel back to the front.
    static func toggle() { show() }

    private static var keeper: Timer?

    /// Shows the panel now and keeps it on screen for the rest of the session.
    static func pin() {
        show()
        guard keeper == nil else { return }
        keeper = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Task { @MainActor in if !DemoControls.isVisible { DemoControls.show() } }
        }
    }

    static func show() {
        if panel == nil {
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 10),
                            styleMask: [.titled, .utilityWindow, .hudWindow, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.title = "Nur demo"
            p.isFloatingPanel = true
            p.level = .floating                       // above apps; the salah lock (screen-saver level) still covers it
            p.becomesKeyOnlyIfNeeded = true           // clicking a button never steals focus from the app you're showing
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
            p.isMovableByWindowBackground = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let host = FirstMouseHostingView(rootView: DemoControlsView())
            p.contentView = host
            p.setContentSize(host.fittingSize)
            if let screen = NSScreen.main?.visibleFrame {
                p.setFrameOrigin(NSPoint(x: screen.maxX - p.frame.width - 20, y: screen.minY + 20))
            }
            panel = p
        }
        panel?.orderFrontRegardless()
    }

    // MARK: Global shortcuts (Carbon; no Accessibility permission needed)

    private static let signature = OSType(0x4E55_5244)   // 'NURD'
    private static var refs: [EventHotKeyRef?] = []
    private static var handler: EventHandlerRef?

    static func registerHotKeys() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            // Several Carbon hotkeys share this event; only handle ours and pass the rest on.
            guard hk.signature == OSType(0x4E55_5244), let action = DemoControls.Action(rawValue: hk.id) else {
                return OSStatus(eventNotHandledErr)
            }
            Task { @MainActor in DemoControls.run(action) }
            return noErr
        }, 1, &spec, nil, &handler)
        for action in Action.allCases {
            guard let key = action.keyCode else { continue }
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey),
                                EventHotKeyID(signature: signature, id: action.rawValue),
                                GetApplicationEventTarget(), 0, &ref)
            refs.append(ref)
        }
    }
}

/// Buttons in a non-key panel should work on the first click.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct DemoControlsView: View {
    @ObservedObject private var bus = NurBus.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DemoButton(icon: "lock.fill", title: "Prayer lock now",
                       detail: "3 s warning, then the screen locks", shortcut: "⌃⌥P") { DemoControls.run(.prayerNow) }
            DemoButton(icon: "clock", title: "Prayer lock in 30 s",
                       detail: "Watch the ticker count down first", shortcut: nil) { DemoControls.run(.prayerSoon) }
            DemoButton(icon: "cup.and.saucer.fill", title: "Break reminder",
                       detail: "Worked \(DemoControls.breakWorkedMinutes) min → take a dhikr break",
                       shortcut: "⌃⌥B") { DemoControls.run(.breakReminder) }
            DemoButton(icon: "shield.lefthalf.filled", title: "Shield block",
                       detail: "Nur reacts to a blocked video", shortcut: "⌃⌥S") { DemoControls.run(.shieldBlock) }

            Divider().padding(.vertical, 2)
            HStack(spacing: 6) {
                Circle().fill(Color(red: 0.95, green: 0.71, blue: 0.25)).frame(width: 6, height: 6)
                Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Text("Pinned").font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .frame(width: 300)
    }

    private var status: String {
        let ticker = bus.restingTicker.isEmpty ? "" : " · \(bus.restingTicker)"
        return "Nur: \(bus.mood.rawValue)\(ticker)"
    }
}

private struct DemoButton: View {
    let icon: String
    let title: String
    let detail: String
    let shortcut: String?
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(red: 0.95, green: 0.71, blue: 0.25))
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold, design: .rounded))
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if let shortcut {
                    Text(shortcut).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(hover ? 0.12 : 0.06)))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
