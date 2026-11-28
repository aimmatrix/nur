import AppKit
import SwiftUI
import Combine
import Carbon.HIToolbox
import NurCore
import NurShield

/// Borderless, non-activating panel that floats over the notch on every Space (including beside
/// full-screen apps). It can only become key while the chat is expanded, so the text field works
/// without the island stealing focus the rest of the time.
final class IslandPanel: NSPanel {
    var allowKey = false
    override var canBecomeKey: Bool { allowKey }
    override var canBecomeMain: Bool { false }
}

/// Owns the panel, hover/click-through tracking, gaze and state transitions.
@MainActor
final class IslandController {
    static let shared = IslandController()

    let model = IslandModel()
    private let panel: IslandPanel
    private var timer: Timer?
    private var bag = Set<AnyCancellable>()
    private var clickMonitor: Any?
    private var hoverSince: Date?
    private var outsideSince: Date?
    private var lastState: IslandState = .rest
    private var lastGaze: CGPoint?
    /// NUR_DEMO_STATE=peek|expanded (env) opens and holds that state: for screenshots and demos.
    private var pinnedState: IslandState?
    private var pinReached = false

    private init() {
        panel = IslandPanel(contentRect: NSRect(x: 0, y: 0, width: 760, height: 660),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        // Above the menu bar (also the auto-revealed one in full-screen Spaces); below menus and
        // the salah lock overlay (.screenSaver).
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        panel.becomesKeyOnlyIfNeeded = true

        let host = NSHostingView(rootView: IslandRootView(model: model))
        host.wantsLayer = true
        host.layer?.backgroundColor = .clear
        panel.contentView = host
    }

    func start() {
        model.onStateRequest = { NurBus.shared.island = $0 }
        layout()
        panel.orderFrontRegardless()

        NurBus.shared.$island.removeDuplicates().sink { [weak self] s in self?.apply(s) }.store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.layout() }.store(in: &bag)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .sink { [weak self] _ in self?.panel.orderFrontRegardless() }.store(in: &bag)

        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { _ in
            Task { @MainActor in IslandController.shared.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        if let raw = ProcessInfo.processInfo.environment["NUR_DEMO_STATE"], let s = IslandState(rawValue: raw), s != .rest {
            pinnedState = s
            // NUR_DEMO_PANE=qibla|masjids picks what the peek island shows.
            switch ProcessInfo.processInfo.environment["NUR_DEMO_PANE"] {
            case "qibla": model.pane = .qibla
            case "masjids": model.pane = .masjids
            default: break
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NurBus.shared.island = s }
            // NUR_DEMO_ASK="question" also sends a question once the chat is open.
            if s == .expanded, let q = ProcessInfo.processInfo.environment["NUR_DEMO_ASK"], !q.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { ChatStore.shared.send(q) }
            }
        }

        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
            Task { @MainActor in
                let c = IslandController.shared
                if NurBus.shared.island == .expanded,
                   !c.model.geometry.islandRect(for: .expanded).contains(NSEvent.mouseLocation) {
                    NurBus.shared.island = .rest
                }
            }
        }
    }

    func toggleChat() {
        NurBus.shared.island = NurBus.shared.island == .expanded ? .rest : .expanded
    }

    private func layout() {
        guard let screen = IslandGeometry.preferredScreen() else { return }
        var g = IslandGeometry.detect(screen)
        g.breakMode = model.breakSuggestion != nil
        model.geometry = g
        panel.setFrame(model.geometry.panelFrame, display: true)
    }

    private func apply(_ s: IslandState) {
        let previous = lastState
        lastState = s
        hoverSince = nil
        outsideSince = nil
        let bus = NurBus.shared
        switch s {
        case .expanded:
            panel.allowKey = true
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            panel.ignoresMouseEvents = false
            ChatStore.shared.focusRequest += 1
            if bus.mood == .idle || bus.mood == .sleepy { bus.flash(.waking, seconds: 1.5) }
        case .peek:
            if bus.mood == .idle || bus.mood == .sleepy { bus.mood = .waking }
            dropKey(previous: previous)
        case .rest:
            model.pane = .prayer
            if model.breakSuggestion != nil { model.breakSuggestion = nil; BreakReminder.shared.finished() }
            if HalalRadar.shared.alert != nil { HalalRadar.shared.dismiss() }
            if bus.mood == .waking || bus.mood == .purring { bus.mood = .idle }
            dropKey(previous: previous)
        }
    }

    private func dropKey(previous: IslandState) {
        panel.allowKey = false
        if panel.isKeyWindow { panel.resignKey() }
        if previous == .expanded, NSApp.isActive, !SettingsWindow.isVisible {
            NSApp.deactivate()   // hand focus back to the app the user was in
        }
        panel.orderFrontRegardless()
    }

    private func tick() {
        let mouse = NSEvent.mouseLocation
        let g = model.geometry
        let state = NurBus.shared.island
        let rect = g.islandRect(for: state)
        let inside = rect.contains(mouse)

        // Click-through everywhere except the island's visible shape.
        let wantIgnore = !inside
        if panel.ignoresMouseEvents != wantIgnore { panel.ignoresMouseEvents = wantIgnore }

        let now = Date()
        if let pin = pinnedState {
            if pin == state { pinReached = true; return updateGaze(mouse: mouse, state: state) }
            if pinReached { pinnedState = nil } else { return updateGaze(mouse: mouse, state: state) }
        }
        switch state {
        case .rest:
            if rect.insetBy(dx: -4, dy: -3).contains(mouse) || model.dropTargeted {
                if hoverSince == nil { hoverSince = now }
                if now.timeIntervalSince(hoverSince!) > 0.12 { NurBus.shared.island = .peek }
            } else {
                hoverSince = nil
            }
        case .peek:
            if rect.insetBy(dx: -12, dy: -12).contains(mouse) || model.dropTargeted || model.breakSuggestion != nil || model.geometry.halalMode {
                outsideSince = nil
            } else {
                if outsideSince == nil { outsideSince = now }
                if now.timeIntervalSince(outsideSince!) > 0.35 { NurBus.shared.island = .rest }
            }
        case .expanded:
            break
        }
        updateGaze(mouse: mouse, state: state)
    }

    private func updateGaze(mouse: CGPoint, state: IslandState) {
        let g = model.geometry
        // Gaze: unit vector from the cat towards the cursor (SwiftUI orientation: +y is down).
        let c = g.catCenter(for: state)
        let gx = max(-1, min(1, (mouse.x - c.x) / 260))
        let gy = max(-1, min(1, -(mouse.y - c.y) / 260))
        let gaze = CGPoint(x: (gx * 50).rounded() / 50, y: (gy * 50).rounded() / 50)
        if gaze != lastGaze {
            lastGaze = gaze
            GazeModel.shared.gaze = gaze
        }
    }
}

// MARK: - ⌥Space global hotkey (Carbon; needs no Accessibility permission)

@MainActor
enum HotKey {
    private static var ref: EventHotKeyRef?
    private static var handler: EventHandlerRef?

    static func registerOptionSpace() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            // Several Carbon hotkeys share this event; only handle ours ('NUR!') and pass the rest on.
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard hk.signature == OSType(0x4E55_5221) else { return OSStatus(eventNotHandledErr) }
            Task { @MainActor in IslandController.shared.toggleChat() }
            return noErr
        }, 1, &spec, nil, &handler)
        let id = EventHotKeyID(signature: OSType(0x4E55_5221), id: 1)   // 'NUR!'
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey), id, GetApplicationEventTarget(), 0, &ref)
    }
}
