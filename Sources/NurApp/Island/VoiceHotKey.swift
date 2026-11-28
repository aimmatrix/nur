import AppKit
import ApplicationServices
import NurCore

/// Double-tap Right ⌥ Option anywhere → open the chat and start listening.
/// Double-tap again while listening → stop and send what was heard.
///
/// Watching modifier keys in other apps needs Accessibility permission (System Settings → Privacy &
/// Security → Accessibility → Nur). We ask once at launch; until it's granted the shortcut still works
/// whenever Nur itself is frontmost.
@MainActor
enum VoiceHotKey {
    private static let rightOptionKeyCode: UInt16 = 61
    private static let maxTapLength: TimeInterval = 0.35    // press → release
    private static let maxGap: TimeInterval = 0.45          // first release → second press

    private static var globalMonitors: [Any] = []
    private static var localMonitors: [Any] = []
    private static var downAt: Date?
    private static var lastTapAt: Date?

    static func register() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)

        if let m = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: { e in
            Task { @MainActor in handleFlags(e) }
        }) { globalMonitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { _ in
            Task { @MainActor in reset() }
        }) { globalMonitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { e in
            handleFlags(e); return e
        }) { localMonitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { e in
            reset(); return e
        }) { localMonitors.append(m) }
    }

    private static func reset() { downAt = nil; lastTapAt = nil }

    private static func handleFlags(_ e: NSEvent) {
        guard e.keyCode == rightOptionKeyCode else { reset(); return }   // any other modifier breaks the sequence
        let now = Date()
        let others = e.modifierFlags.intersection([.command, .control, .shift, .function])
        guard others.isEmpty else { reset(); return }

        if e.modifierFlags.contains(.option) {
            downAt = now                                                    // pressed
            return
        }
        // Released.
        guard let d = downAt, now.timeIntervalSince(d) <= maxTapLength else { reset(); return }
        downAt = nil
        if let last = lastTapAt, now.timeIntervalSince(last) <= maxGap + maxTapLength {
            lastTapAt = nil
            fire()
        } else {
            lastTapAt = now
        }
    }

    private static func fire() {
        let listener = Listener.shared
        if listener.listening {
            Task {
                let text = await listener.stop().trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { ChatStore.shared.send(text) }
            }
        } else {
            if NurBus.shared.island != .expanded { NurBus.shared.island = .expanded }
            listener.start()
        }
    }
}
