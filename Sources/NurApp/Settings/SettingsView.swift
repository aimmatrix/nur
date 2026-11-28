import SwiftUI
import AppKit
import ServiceManagement
import NurCore
import NurSalah
import NurShield

/// Settings live in a plain NSWindow (more reliable than the SwiftUI Settings scene in an accessory app).
@MainActor
enum SettingsWindow {
    private static var window: NSWindow?

    static var isVisible: Bool { window?.isVisible == true }

    static func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 560),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "Nur Settings"
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: SettingsView())
            w.setContentSize(NSSize(width: 620, height: 560))
            w.center()
            window = w
        }
        if NurBus.shared.island == .expanded { NurBus.shared.island = .rest }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView().tabItem { Label("General", systemImage: "gearshape") }
            SalahSettingsView().tabItem { Label("Salah", systemImage: "moon.stars") }
            ShieldSettingsView().tabItem { Label("Shield", systemImage: "shield.lefthalf.filled") }
            AboutView().tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(minWidth: 560, minHeight: 500)
        .tint(NurTheme.gold)
    }
}

struct GeneralSettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var bus = NurBus.shared
    @State private var keyDraft = ""
    @State private var keySaved = false
    @State private var parallelDraft = ""
    @AppStorage(BreakReminder.enabledKey) private var breakReminders = true
    @AppStorage(BreakReminder.minutesKey) private var breakMinutes = 50
    @State private var parallelConfigured = WebSearchTool.isConfigured
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Claude") {
                SecureField("Anthropic API key", text: $keyDraft, prompt: Text("sk-ant-…"))
                HStack {
                    Button("Save key") {
                        settings.saveAPIKey(keyDraft)
                        keyDraft = ""
                        keySaved = true
                    }
                    .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                    if settings.keySource == .keychain {
                        Button("Remove saved key", role: .destructive) { settings.saveAPIKey(nil); keySaved = false }
                    }
                    Spacer()
                    Text(keyStatus).font(.caption).foregroundStyle(.secondary)
                }
                Picker("Model", selection: $settings.model) {
                    ForEach(AppSettings.modelPresets, id: \.self) { Text($0).tag($0) }
                    if !AppSettings.modelPresets.contains(settings.model) { Text(settings.model).tag(settings.model) }
                }
                TextField("Custom model id", text: $settings.model)
                    .font(.system(.body, design: .monospaced))
                Picker("Effort", selection: $settings.effort) {
                    ForEach(["low", "medium", "high", "xhigh", "max"], id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Speak replies aloud", isOn: $settings.speakReplies)
            }

            Section("Web search (Parallel)") {
                SecureField("Parallel API key", text: $parallelDraft, prompt: Text("Paste key"))
                HStack {
                    Button("Save key") {
                        Keychain.set("parallel-api-key", parallelDraft.trimmingCharacters(in: .whitespacesAndNewlines))
                        parallelDraft = ""
                        parallelConfigured = WebSearchTool.isConfigured
                    }
                    .disabled(parallelDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                    if parallelConfigured {
                        Button("Remove saved key", role: .destructive) {
                            Keychain.set("parallel-api-key", nil)
                            parallelConfigured = WebSearchTool.isConfigured
                        }
                    }
                    Spacer()
                    Text(parallelConfigured ? "Web search on" : "Web search off")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Break reminders") {
                Toggle("Suggest a break and a dhikr after working for a while", isOn: $breakReminders)
                Stepper(value: $breakMinutes, in: 10...180, step: 5) {
                    Text("After \(breakMinutes) minutes of continuous work")
                }
                .disabled(!breakReminders)
                Text("Five minutes away from the keyboard counts as a break and restarts the timer.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Nur") {
                ColorPicker("Fur colour", selection: Binding(
                    get: { Color(hex: settings.furHex) ?? NurTheme.cream },
                    set: { settings.furHex = $0.hexString }), supportsOpacity: false)
                HStack {
                    ForEach(["#F7F0E3", "#E8A15C", "#3B3434", "#B8B4AE", "#F5D9A8"], id: \.self) { hex in
                        Circle().fill(Color(hex: hex)!).frame(width: 20, height: 20)
                            .overlay(Circle().stroke(settings.furHex == hex ? NurTheme.gold : .gray.opacity(0.4), lineWidth: 2))
                            .onTapGesture { settings.furHex = hex }
                    }
                    Spacer()
                    Button("Reset") { settings.furHex = NurAppearance.default.fur }
                }
                Picker("Outfit", selection: $bus.appearance.outfit) {
                    ForEach(NurOutfit.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Night look", isOn: $bus.appearance.night)
            }

            Section("Kids mode") {
                Toggle("Kids mode (kitten Nur, simpler answers)", isOn: Binding(
                    get: { settings.kidsMode },
                    set: { on in
                        if on || ParentGate.confirm(reason: "Enter the parent PIN to turn kids mode off.") { settings.kidsMode = on }
                    }))
                Text(settings.hasParentPIN
                     ? "A parent PIN is set: turning kids mode off (and salah exceptions in kids mode) ask for it."
                     : "Set a parent PIN in the Salah tab. Then turning kids mode off asks for it.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("System") {
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            launchAtLogin = on
                            loginError = nil
                        } catch {
                            loginError = "Couldn't change this (\(error.localizedDescription)). Run Nur from build/Nur.app."
                        }
                    }))
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.orange) }
                Text("Open the chat anywhere with ⌥Space.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var keyStatus: String {
        _ = settings.keyRevision
        switch settings.keySource {
        case .environment: return "Using ANTHROPIC_API_KEY from the environment"
        case .file: return "Using the key in Application Support/Nur/secrets.json"
        case .keychain: return keySaved ? "Saved in your Keychain ✓" : "Using the key saved in your Keychain"
        case .none: return "No key: offline demo mode"
        }
    }
}

/// Parent PIN prompt (modal alert with a secure field).
@MainActor
enum ParentGate {
    static func confirm(reason: String) -> Bool {
        let s = AppSettings.shared
        guard s.hasParentPIN else { return true }
        let alert = NSAlert()
        alert.messageText = "Parent PIN"
        alert.informativeText = reason
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        if s.checkParentPIN(field.stringValue) { return true }
        let wrong = NSAlert()
        wrong.messageText = "That PIN isn't right."
        wrong.runModal()
        return false
    }
}

struct AboutView: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            NurCatProvider.shared.view(.idle, size: 110)
            Text("Nur").font(.system(size: 30, weight: .bold, design: .rounded))
            Text("نور · light").font(.system(size: 15, design: .rounded)).foregroundStyle(.secondary)
            Text("A gentle companion in your notch: answers with real sources, halal checks, salah reminders with mercy built in, and a cleaner screen for kids.")
                .multilineTextAlignment(.center).frame(maxWidth: 420).foregroundStyle(.secondary)
            VStack(spacing: 4) {
                Text("Quran: api.alquran.cloud (Sahih International translation)")
                Text("Hadith: fawazahmed0/hadith-api (sunnah.com numbering)")
                Text("Answers: Claude by Anthropic, or the offline demo")
            }
            .font(.caption).foregroundStyle(.secondary)
            Text("Not a fatwa. For serious personal rulings, ask a qualified scholar or your local imam.")
                .font(.caption.weight(.semibold)).foregroundStyle(NurTheme.gold)
            Text("Built for Deen Developers").font(.caption2).foregroundStyle(.tertiary)
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity)
    }
}
