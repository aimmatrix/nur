import AppKit
import SwiftUI
import NurCore
import NurCat
import NurSalah
import NurShield

@main
@MainActor
enum NurMain {
    static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // menu-bar app: no Dock icon (LSUIElement in the bundle too)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let demoMenu = NSMenu(title: "Demo")

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 1. Shared wiring other modules rely on.
        NurCatProvider.shared.make = { mood, size in AnyView(NurCatView(mood: mood, size: size)) }
        AppSettings.shared.apply()
        LLMWiring.refresh()

        // 2. Feature controllers.
        SalahController.shared.start()
        ShieldController.shared.start()

        // 3. UI.
        IslandController.shared.start()
        HotKey.registerOptionSpace()
        VoiceHotKey.register()
        BreakReminder.shared.start()
        Autopilot.shared.start()
        ContextWatcher.shared.start()
        if ProcessInfo.processInfo.environment["NUR_DEMO_AUTOPILOT"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Autopilot.shared.runDemo() }
        }
        if ProcessInfo.processInfo.environment["NUR_DEMO_WATCHER"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { ContextWatcher.shared.runDemo() }
        }
        HalalPopup.shared.start()
        DemoControls.registerHotKeys()
        if ProcessInfo.processInfo.environment["NUR_LOCATE_AT_LAUNCH"] != nil {   // diagnostics: log one precise fix
            Task { @MainActor in
                do { _ = try await PreciseLocation.shared.current(timeout: 12) }
                catch { NSLog("Nur location fix failed: %@", String(describing: error)) }
            }
        }
        if ProcessInfo.processInfo.environment["NUR_DEMO_BREAK"] != nil {   // screenshots / rehearsals
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { BreakReminder.shared.present(workedMinutes: 52) }
        }
        if ProcessInfo.processInfo.environment["NUR_DEMO_CONTROLS"] != nil { DemoControls.show() }
        buildStatusItem()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NurBus.shared.island = .expanded
        return false
    }

    // MARK: Menu bar

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let img = NSImage(systemSymbolName: "moon.fill", accessibilityDescription: "Nur")
            img?.isTemplate = true
            button.image = img
            button.toolTip = "Nur"
        }
        let menu = NSMenu()
        menu.addItem(withTitle: "Open chat", action: #selector(openChat), keyEquivalent: " ")
            .keyEquivalentModifierMask = [.option]
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        let demo = NSMenuItem(title: "Demo", action: nil, keyEquivalent: "")
        demoMenu.delegate = self
        demo.submenu = demoMenu
        menu.addItem(demo)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Nur", action: #selector(quit), keyEquivalent: "q")
        for i in menu.items { i.target = self }
        item.menu = menu
        statusItem = item
        rebuildDemoMenu()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === demoMenu { rebuildDemoMenu() }
    }

    private func rebuildDemoMenu() {
        let m = demoMenu
        m.removeAllItems()
        let bus = NurBus.shared
        func add(_ title: String, _ sel: Selector, state: Bool? = nil, rep: Any? = nil) {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            i.target = self
            i.representedObject = rep
            if let state { i.state = state ? .on : .off }
            m.addItem(i)
        }
        add("Show demo controls (⌃⌥D)", #selector(toggleDemoControls), state: DemoControls.isVisible)
        m.addItem(.separator())
        add("Lock for prayer now (⌃⌥P)", #selector(simulatePrayerNow))
        add("Simulate prayer in 30 s", #selector(simulatePrayer))
        add("Simulate shield block (⌃⌥S)", #selector(simulateBlock))
        add("Show break reminder (⌃⌥B)", #selector(showBreak))
        add("Show halal pop-up", #selector(showHalalPopup))
        add("Autopilot: daily routines demo", #selector(autopilotDemo))
        add("Autopilot: context watcher demo", #selector(watcherDemo))
        m.addItem(.separator())

        let moodItem = NSMenuItem(title: "Set mood", action: nil, keyEquivalent: "")
        let moods = NSMenu()
        for mood in NurMood.allCases {
            let i = NSMenuItem(title: mood.rawValue, action: #selector(setMood(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = mood.rawValue
            i.state = bus.mood == mood ? .on : .off
            moods.addItem(i)
        }
        moodItem.submenu = moods
        m.addItem(moodItem)

        add("Kids mode", #selector(toggleKids), state: bus.kidsMode)
        add("Night", #selector(toggleNight), state: bus.appearance.night)
        add("Cycle outfit (now: \(bus.appearance.outfit.rawValue))", #selector(cycleOutfit))
        m.addItem(.separator())
        add("Reset dhikr counter", #selector(resetDhikr))
    }

    @objc private func openChat() { NurBus.shared.island = .expanded }
    @objc private func openSettings() { SettingsWindow.show() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func toggleDemoControls() { DemoControls.toggle() }
    @objc private func simulatePrayerNow() { DemoControls.run(.prayerNow) }
    @objc private func simulatePrayer() { SalahController.shared.simulatePrayer(inSeconds: 30) }
    @objc private func simulateBlock() { ShieldController.shared.simulateBlock() }
    @objc private func showHalalPopup() { HalalRadar.shared.simulate() }
    @objc private func showBreak() { DemoControls.run(.breakReminder) }
    @objc private func autopilotDemo() { Autopilot.shared.runDemo() }
    @objc private func watcherDemo() { ContextWatcher.shared.runDemo() }

    @objc private func setMood(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mood = NurMood(rawValue: raw) else { return }
        NurBus.shared.mood = mood
    }

    @objc private func toggleKids() {
        let s = AppSettings.shared
        if s.kidsMode, !ParentGate.confirm(reason: "Enter the parent PIN to turn kids mode off.") { return }
        s.kidsMode.toggle()
    }

    @objc private func toggleNight() { NurBus.shared.appearance.night.toggle() }

    @objc private func cycleOutfit() {
        let all = NurOutfit.allCases
        let i = all.firstIndex(of: NurBus.shared.appearance.outfit) ?? 0
        NurBus.shared.appearance.outfit = all[(i + 1) % all.count]
    }

    @objc private func resetDhikr() { IslandController.shared.model.resetDhikr() }
}
