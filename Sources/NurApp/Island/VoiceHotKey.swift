import AppKit
import ApplicationServices
import NurCore

/// Double-tap either ⌥ Option key anywhere → open the chat and start listening.
/// Double-tap again while listening → stop and send what was heard (Nur also stops by itself once you go quiet).
///
/// Watching modifier keys in other apps needs Accessibility permission (System Settings → Privacy &
/// Security → Accessibility → Nur). We ask once at launch; until it's granted the shortcut still works
/// whenever Nur itself is frontmost.
@MainActor
enum VoiceHotKey {
    private static let optionKeyCodes: Set<UInt16> = [58, 61]   // left ⌥, right ⌥
    private static let maxTapLength: TimeInterval = 0.35    // press → release
    private static let maxGap: TimeInterval = 0.45          // first release → second press

    private static var globalMonitors: [Any] = []
    private static var localMonitors: [Any] = []
    private static var downAt: Date?
    private static var lastTapAt: Date?
    private static var lastTapKey: UInt16?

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

    private static func reset() { downAt = nil; lastTapAt = nil; lastTapKey = nil }

    private static func handleFlags(_ e: NSEvent) {
        guard optionKeyCodes.contains(e.keyCode) else { reset(); return }   // any other modifier breaks the sequence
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
        if let last = lastTapAt, lastTapKey == e.keyCode, now.timeIntervalSince(last) <= maxGap + maxTapLength {
            reset()
            fire()
        } else {
            lastTapAt = now
            lastTapKey = e.keyCode
        }
    }

    private static func fire() {
        let listener = Listener.shared
        if listener.listening {
            Task { await listener.finish() }
        } else {
            if NurBus.shared.island != .expanded { NurBus.shared.island = .expanded }
            listener.start(autoSend: true)
        }
    }
}
