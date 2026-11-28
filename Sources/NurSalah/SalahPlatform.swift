// macOS plumbing for NurSalah: JSON storage, location, notifications, sounds,
// screen-share / presentation detection and the ⌘⌥⇧L escape hotkey.
import AppKit
import Carbon.HIToolbox
import CoreLocation
import Foundation
import UserNotifications

// MARK: - JSON store (Application Support/Nur)

struct SalahStore {
    let directory: URL

    static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Nur", isDirectory: true)
    }

    init(directory: URL = SalahStore.defaultDirectory) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(T.self, from: data)
    }

    func save<T: Encodable>(_ value: T, _ name: String) {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? e.encode(value) else { return }
        try? data.write(to: url(name), options: .atomic)
    }

    static let settingsFile = "salah-settings.json"
    static let statsFile = "salah-stats.json"
    static let privateFile = "salah-private.json"   // exceptions (excused mode etc.); never shown in stats
}

// MARK: - Location

@MainActor
final class SalahLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    var onUpdate: ((Double, Double, String?) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.distanceFilter = 5_000
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: return
        default: break
        }
        manager.startUpdatingLocation()
    }

    func stop() { manager.stopUpdatingLocation() }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            let s = self.manager.authorizationStatus
            if s == .authorizedAlways || s == .authorized { self.manager.startUpdatingLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let lat = loc.coordinate.latitude, lon = loc.coordinate.longitude
        Task { @MainActor in
            self.onUpdate?(lat, lon, nil)
            self.geocoder.reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lon)) { marks, _ in
                let name = marks?.first?.locality ?? marks?.first?.administrativeArea
                Task { @MainActor in if let name { self.onUpdate?(lat, lon, name) } }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    /// Offline table for common UK cities, then CLGeocoder (online) for anything else.
    static let builtinCities: [String: (Double, Double)] = [
        "london": (51.5074, -0.1278), "birmingham": (52.4862, -1.8904), "manchester": (53.4808, -2.2426),
        "bradford": (53.7960, -1.7594), "leicester": (52.6369, -1.1398), "leeds": (53.8008, -1.5491),
        "glasgow": (55.8642, -4.2518), "edinburgh": (55.9533, -3.1883), "luton": (51.8787, -0.4200),
        "liverpool": (53.4084, -2.9916), "sheffield": (53.3811, -1.4701), "cardiff": (51.4816, -3.1791),
        "bristol": (51.4545, -2.5879), "blackburn": (53.7486, -2.4875), "slough": (51.5105, -0.5950),
        "oxford": (51.7520, -1.2577), "cambridge": (52.2053, 0.1218), "newcastle": (54.9783, -1.6178),
        "nottingham": (52.9548, -1.1581), "coventry": (52.4068, -1.5197), "bolton": (53.5769, -2.4282),
        "dewsbury": (53.6910, -1.6290), "preston": (53.7632, -2.7031), "belfast": (54.5973, -5.9301),
    ]

    static func resolveCity(_ name: String, completion: @escaping @MainActor ((Double, Double, String)?) -> Void) {
        let key = name.trimmingCharacters(in: .whitespaces).lowercased()
        if let hit = builtinCities[key] {
            completion((hit.0, hit.1, name.trimmingCharacters(in: .whitespaces).capitalized))
            return
        }
        CLGeocoder().geocodeAddressString(name) { marks, _ in
            let result: (Double, Double, String)? = marks?.first?.location.map {
                ($0.coordinate.latitude, $0.coordinate.longitude, marks?.first?.locality ?? name)
            }
            Task { @MainActor in completion(result) }
        }
    }
}

// MARK: - Notifications + sound

@MainActor
enum SalahNotifier {
    /// UNUserNotificationCenter crashes in an unbundled SwiftPM executable, so only use it inside a .app.
    static var canNotify: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    static func requestAuthorization() {
        guard canNotify else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(title: String, body: String, id: String = UUID().uuidString) {
        guard canNotify else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = nil   // the gentle chime is played by us, not the banner
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
    }

    private static var player: NSSound?

    static func playPrayerSound(_ mode: SalahSoundMode, directory: URL) {
        switch mode {
        case .silent: return
        case .adhan:
            for ext in ["m4a", "mp3", "aiff", "wav"] {
                let url = directory.appendingPathComponent("adhan.\(ext)")
                if FileManager.default.fileExists(atPath: url.path), let s = NSSound(contentsOf: url, byReference: true) {
                    player = s; s.play(); return
                }
            }
            fallthrough
        case .chime:
            let s = NSSound(named: NSSound.Name("Glass")) ?? NSSound(named: NSSound.Name("Purr"))
            s?.volume = 0.6
            player = s
            s?.play()
        }
    }

    static func softTick() {
        let s = NSSound(named: NSSound.Name("Tink"))
        s?.volume = 0.3
        s?.play()
    }
}

// MARK: - Screen share / presentation detection (best effort)

@MainActor
enum PresentationDetector {
    static let meetingApps: Set<String> = [
        "us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2", "com.cisco.webexmeetingsapp",
        "com.webex.meetingmanager", "Cisco-Systems.Spark", "com.apple.FaceTime", "com.hnc.Discord",
        "com.loom.desktop", "com.obsproject.obs-studio", "com.around.Around", "com.tuple.app",
    ]
    static let presenterApps: Set<String> = [
        // Full-screen browsers are NOT here on purpose (a full-screen video shouldn't dodge the lock);
        // a browser meeting is caught by the "full screen while a call app is open" rule instead.
        "com.apple.iWork.Keynote", "com.microsoft.Powerpoint", "com.figma.Desktop", "com.pitch.pitch",
        "com.apple.iWork.Pages", "com.google.Slides",
    ]

    /// true → don't lock now; nudge in the notch and try again later.
    static func shouldDefer() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier else { return false }
        if id == Bundle.main.bundleIdentifier { return false }
        let full = hasFullScreenWindow(pid: app.processIdentifier)
        if meetingApps.contains(id) { return true }              // in a call (and maybe sharing)
        if presenterApps.contains(id) && full { return true }    // slides / full-screen browser presentation
        if full && isAnyMeetingAppRunning() { return true }      // full screen while a call app is open
        return false
    }

    static func isAnyMeetingAppRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains { meetingApps.contains($0.bundleIdentifier ?? "") }
    }

    static func hasFullScreenWindow(pid: pid_t) -> Bool {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return false }
        let screens = NSScreen.screens.map { $0.frame.size }
        for w in info {
            guard (w[kCGWindowOwnerPID as String] as? Int32) == pid,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let width = b["Width"], let height = b["Height"] else { continue }
            if screens.contains(where: { width >= $0.width && height >= $0.height }) { return true }
        }
        return false
    }
}

// MARK: - ⌘⌥⇧L global escape hotkey (Carbon; needs no Accessibility permission)

@MainActor
final class SalahEscapeHotKey {
    static var action: (() -> Void)?
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var localMonitor: Any?

    func register(_ action: @escaping () -> Void) {
        Self.action = action
        if ref == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                // Several Carbon hotkeys share this event; only handle ours ('NURL') and pass the rest on.
                var hk = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
                guard hk.signature == OSType(0x4E55_524C) else { return OSStatus(eventNotHandledErr) }
                DispatchQueue.main.async { MainActor.assumeIsolated { SalahEscapeHotKey.action?() } }
                return noErr
            }, 1, &spec, nil, &handler)
            let id = EventHotKeyID(signature: OSType(0x4E55_524C), id: 1)   // 'NURL'
            RegisterEventHotKey(UInt32(kVK_ANSI_L), UInt32(cmdKey | optionKey | shiftKey), id,
                                GetApplicationEventTarget(), 0, &ref)
        }
        if localMonitor == nil {
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                if mods.contains([.command, .option, .shift]), event.charactersIgnoringModifiers?.lowercased() == "l" {
                    SalahEscapeHotKey.action?()
                    return nil
                }
                return event
            }
        }
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        ref = nil; handler = nil; localMonitor = nil
        Self.action = nil
    }
}
