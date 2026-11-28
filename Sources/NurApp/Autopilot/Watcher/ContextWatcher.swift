// ContextWatcher: notices what the user is doing (frontmost app, browser tab title + URL) and acts on its own
// through NurNudge. Polls every 3 s; AX reads happen off the main thread; rules only re-run when the
// frontmost app or tab title changes (time-based rules 3 and 4 are cheap and run every tick).
import AppKit
import ApplicationServices
import Foundation
import NurCore
import NurSalah
import NurShield

@MainActor
final class ContextWatcher {
    static let shared = ContextWatcher()

    static let enabledKey = "nur.watcher.enabled"

    private var timer: Timer?
    private var reading = false
    private var lastSignature = ""
    private var checkedRestaurants: Set<String> = []
    private var inFlight: Set<String> = []
    private var entertainmentSince: Date?

    private init() {
        UserDefaults.standard.register(defaults: [Self.enabledKey: true])
    }

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 3, repeats: true) { _ in
            Task { @MainActor in ContextWatcher.shared.tick() }
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - Tick

    private func tick() {
        guard isEnabled, !reading else { return }
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundle = app.bundleIdentifier, bundle != Bundle.main.bundleIdentifier else { return }
        let pid = app.processIdentifier
        let isBrowser = WatcherAX.browserBundles.contains(bundle)
        let needURL = isBrowser
        reading = true
        let known = lastSignature
        DispatchQueue.global(qos: .utility).async {
            let title = WatcherAX.focusedWindowTitle(pid: pid) ?? ""
            let sig = bundle + "|" + title
            // Only walk the AX tree for the URL when the tab actually changed.
            let url: String? = (needURL && sig != known) ? WatcherAX.browserURL(pid: pid) : nil
            Task { @MainActor in
                let watcher = ContextWatcher.shared
                watcher.reading = false
                watcher.handle(bundle: bundle, title: title, url: url, changed: sig != watcher.lastSignature)
                watcher.lastSignature = sig
            }
        }
    }

    private func handle(bundle: String, title: String, url: String?, changed: Bool) {
        if changed {
            let host = url.flatMap { URL(string: $0)?.host?.lowercased() } ?? ""
            if !host.isEmpty || !title.isEmpty {
                restaurantRule(url: url, host: host, title: title)
                groceryRule(host: host, title: title)
            }
            meetingHostCache = host
        }
        prayerInMeetingRule(bundle: bundle, title: title)
        lateNightRule(bundle: bundle, title: title)
    }

    private var meetingHostCache = ""

    // MARK: - Rule 1: restaurant pages

    private static let foodHosts = ["deliveroo.", "ubereats.", "just-eat.", "justeat.", "opentable.",
                                    "tripadvisor.", "google.", "maps.apple.", "thefork.", "zomato."]

    private func restaurantRule(url: String?, host: String, title: String) {
        guard Self.foodHosts.contains(where: { host.contains($0) }) else { return }
        if host.contains("google."), !(url ?? "").contains("/maps/place") { return }
        if host.contains("tripadvisor."), !(url ?? "").contains("Restaurant_Review") { return }
        var name: String?
        if let ctx = RestaurantPage.detect(url: url, title: title) { name = ctx.query }
        if name == nil { name = Self.restaurantName(fromTitle: title) }
        guard let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), n.count >= 2 else { return }
        let key = n.lowercased()
        guard !checkedRestaurants.contains(key), !inFlight.contains(key) else { return }
        checkedRestaurants.insert(key)
        runHalalCheck(name: n, id: "halal.\(key)")
    }

    /// "Dishoom Covent Garden - Google Maps" / "Nando's | Deliveroo" -> the first segment.
    static func restaurantName(fromTitle title: String) -> String? {
        let seps = [" - ", " | ", " – ", " — ", " · "]
        var s = title
        for sep in seps { if let r = s.range(of: sep) { s = String(s[..<r.lowerBound]) } }
        s = s.replacingOccurrences(of: "Order from ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " delivery", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespaces)
        let generic = ["google maps", "deliveroo", "uber eats", "just eat", "opentable", "tripadvisor", "restaurants", ""]
        return generic.contains(s.lowercased()) ? nil : s
    }

    private func runHalalCheck(name: String, id: String) {
        let key = name.lowercased()
        inFlight.insert(key)
        Task { @MainActor in
            let v = await HalalChecker.shared.check(name, latitude: nil, longitude: nil)
            self.inFlight.remove(key)
            let evidence = v.evidence.first.map { "\($0.source): \($0.detail)" } ?? v.summary
            NurNudge.shared.show(
                id: id,
                title: "\(v.placeName.isEmpty ? name : v.placeName): \(Self.label(v.level))",
                body: String(evidence.prefix(180)),
                actions: [NurNudge.Action("Details") { Self.ask("Is \(name) halal?") }]
            )
        }
    }

    static func label(_ level: HalalVerdict.Level) -> String {
        switch level {
        case .certified: return "certified halal"
        case .claimsHalal: return "says halal, no certificate found"
        case .notHalal: return "not halal"
        case .unknown: return "halal status unknown"
        }
    }

    /// Opens Nur's chat and asks a question (same path NUR_DEMO_ASK uses).
    static func ask(_ question: String) {
        NurBus.shared.island = .expanded
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            Task { @MainActor in ChatStore.shared.send(question) }
        }
    }

    // MARK: - Rule 2: grocery product pages

    private static let shopHosts = ["tesco.", "sainsburys.", "ocado.", "asda.", "amazon.", "waitrose.",
                                    "morrisons.", "iceland.", "aldi.", "lidl."]

    /// (pattern, what to call it). Word-boundary, case-insensitive.
    private static let haramTerms: [(String, String)] = [
        ("pork", "pork"), ("bacon", "pork (bacon)"), ("ham", "pork (ham)"), ("gammon", "pork (gammon)"),
        ("prosciutto", "pork (prosciutto)"), ("pancetta", "pork (pancetta)"), ("chorizo", "pork (chorizo)"),
        ("lard", "lard (pork fat)"), ("gelatine", "gelatine (usually pork)"), ("gelatin", "gelatin (usually pork)"),
        ("wine", "wine"), ("beer", "beer"), ("lager", "alcohol (lager)"), ("ale", "alcohol (ale)"),
        ("cider", "alcohol (cider)"), ("rum", "rum"), ("vodka", "vodka"), ("whisky", "whisky"),
        ("whiskey", "whiskey"), ("gin", "gin"), ("prosecco", "prosecco"), ("champagne", "champagne"),
        ("brandy", "brandy"), ("tequila", "tequila"), ("liqueur", "liqueur"),
    ]

    private static let safePhrases = ["halal", "non-alcoholic", "non alcoholic", "alcohol free", "alcohol-free",
                                      "0.0%", "root beer", "ginger beer", "wine vinegar", "cider vinegar",
                                      "beef gelatine", "bovine gelatine", "fish gelatine", "vegan", "vegetarian",
                                      "meat free", "plant based", "turkey ham", "turkey bacon", "beef bacon",
                                      "rum flavour", "wine gum", "ginger ale"]

    static func haramMatch(in title: String) -> String? {
        let t = title.lowercased()
        if safePhrases.contains(where: { t.contains($0) }) { return nil }
        for (term, label) in haramTerms {
            if t.range(of: "\\b\(term)s?\\b", options: .regularExpression) != nil { return label }
        }
        return nil
    }

    private func groceryRule(host: String, title: String) {
        guard Self.shopHosts.contains(where: { host.contains($0) }), let what = Self.haramMatch(in: title) else { return }
        let product = Self.restaurantName(fromTitle: title) ?? title
        NurNudge.shared.show(
            id: "grocery.\(product.lowercased().prefix(80))",
            title: "Check before you buy",
            body: "This looks like it contains \(what), which isn't halal.",
            actions: [NurNudge.Action("Ask Nur") { Self.ask("Is this product halal? \(product)") }],
            seconds: 15
        )
    }

    // MARK: - Rule 3: prayer started while in a meeting

    private static let meetingBundles: Set<String> = [
        "us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2", "com.apple.FaceTime",
        "com.cisco.webexmeetingsapp", "com.webex.meetingmanager", "Cisco-Systems.Spark",
    ]

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()

    private func prayerInMeetingRule(bundle: String, title: String) {
        let inMeeting = Self.meetingBundles.contains(bundle) || meetingHostCache == "meet.google.com"
            || (WatcherAX.browserBundles.contains(bundle) && title.hasPrefix("Meet - "))
        guard inMeeting else { return }
        let now = Date()
        guard let current = SalahController.shared.today.last(where: { $0.time <= now && $0.name != "Sunrise" }),
              now.timeIntervalSince(current.time) <= 20 * 60 else { return }
        let ends = SalahController.shared.next.map { Self.timeFmt.string(from: $0.time) }
        showPrayerMeeting(prayer: current.name, ends: ends, id: "meeting.\(current.name).\(Self.dayKey(now))")
    }

    private func showPrayerMeeting(prayer: String, ends: String?, id: String) {
        let tail = ends.map { "; it ends at \($0)." } ?? "."
        NurNudge.shared.show(
            id: id,
            title: "\(prayer) has started",
            body: "Pray right after this call\(tail)",
            seconds: 15
        )
    }

    // MARK: - Rule 4: late-night scrolling

    private static let entertainmentBundles: Set<String> = [
        "com.netflix.Netflix", "com.google.ios.youtube", "com.zhiliaoapp.musically", "com.burbn.instagram",
    ]
    private static let entertainmentWords = ["youtube", "tiktok", "netflix", "instagram"]

    private func lateNightRule(bundle: String, title: String) {
        let lowerTitle = title.lowercased()
        let watching = Self.entertainmentBundles.contains(bundle)
            || (WatcherAX.browserBundles.contains(bundle) && Self.entertainmentWords.contains { lowerTitle.contains($0) })
        guard watching else { entertainmentSince = nil; return }
        let now = Date()
        if entertainmentSince == nil { entertainmentSince = now }
        let hour = Calendar.current.component(.hour, from: now)
        guard hour >= 23 || hour < 4, let since = entertainmentSince, now.timeIntervalSince(since) >= 20 * 60 else { return }
        showSleep(id: "sleep.\(Self.dayKey(now.addingTimeInterval(-6 * 3600)))")
    }

    private func showSleep(id: String) {
        var fajrText = ""
        if let fajr = SalahController.shared.today.first(where: { $0.name == "Fajr" }) {
            var t = fajr.time
            if t < Date() { t = t.addingTimeInterval(24 * 3600) }  // tomorrow's Fajr (approximate)
            fajrText = " Fajr is at about \(Self.timeFmt.string(from: t))."
        }
        NurNudge.shared.show(
            id: id,
            title: "Time to rest",
            body: "It's late and you've been watching for a while.\(fajrText) Before you sleep: Bismika Allahumma amutu wa ahya (In Your name, O Allah, I die and I live).",
            arabic: "بِاسْمِكَ اللَّهُمَّ أَمُوتُ وَأَحْيَا",
            seconds: 25
        )
    }

    private static func dayKey(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    // MARK: - Demo

    /// Fires rules 1, 2 and 3 immediately (ids start with "demo." so they always show), spaced out so each is seen.
    func runDemo() {
        // Rule 2 first (instant), then 3, then 1 once the real halal check returns.
        NurNudge.shared.show(
            id: "demo.grocery",
            title: "Check before you buy",
            body: "This looks like it contains pork (bacon), which isn't halal. (Tesco Smoked Back Bacon 300g)",
            actions: [NurNudge.Action("Ask Nur") { Self.ask("Is Tesco Smoked Back Bacon halal?") }],
            seconds: 8
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) {
            Task { @MainActor in
                let now = Date()
                let slots = SalahController.shared.today
                let prayer = slots.last(where: { $0.time <= now && $0.name != "Sunrise" })?.name
                    ?? SalahController.shared.next?.name ?? "Dhuhr"
                let ends = SalahController.shared.next.map { Self.timeFmt.string(from: $0.time) }
                ContextWatcher.shared.showPrayerMeeting(prayer: prayer, ends: ends, id: "demo.meeting")
            }
        }
        let name = "Dishoom Covent Garden"
        Task { @MainActor in
            let v = await HalalChecker.shared.check(name, latitude: nil, longitude: nil)
            // Wait until the first two demo nudges have had their turn.
            try? await Task.sleep(nanoseconds: 18_000_000_000)
            let evidence = v.evidence.first.map { "\($0.source): \($0.detail)" } ?? v.summary
            NurNudge.shared.show(
                id: "demo.halal",
                title: "\(v.placeName.isEmpty ? name : v.placeName): \(Self.label(v.level))",
                body: String(evidence.prefix(180)),
                actions: [NurNudge.Action("Details") { Self.ask("Is \(name) halal?") }]
            )
        }
    }
}

// MARK: - Minimal, defensive Accessibility reads (NurShield's AXBrowser is internal to its module).

enum WatcherAX {
    static let browserBundles: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.google.Chrome", "com.google.Chrome.beta",
        "com.google.Chrome.dev", "com.google.Chrome.canary", "com.brave.Browser", "company.thebrowser.Browser",
        "com.microsoft.edgemac", "org.mozilla.firefox", "com.operasoftware.Opera", "com.vivaldi.Vivaldi",
    ]

    private static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    private static func focusedWindow(pid: pid_t) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let w = attr(app, kAXFocusedWindowAttribute as String), CFGetTypeID(w) == AXUIElementGetTypeID() else { return nil }
        return (w as! AXUIElement)
    }

    static func focusedWindowTitle(pid: pid_t) -> String? {
        guard let w = focusedWindow(pid: pid) else { return nil }
        return attr(w, kAXTitleAttribute as String) as? String
    }

    private static func urlString(_ v: CFTypeRef?) -> String? {
        if let u = v as? URL { return u.absoluteString }
        if let s = v as? String, s.hasPrefix("http") { return s }
        return nil
    }

    /// The URL of the focused tab: the window's AXDocument (Safari), else the first AXWebArea's AXURL
    /// (bounded breadth-first walk so a huge page can't stall us).
    static func browserURL(pid: pid_t) -> String? {
        guard let w = focusedWindow(pid: pid) else { return nil }
        if let u = urlString(attr(w, kAXDocumentAttribute as String)) { return u }
        var queue: [AXUIElement] = [w]
        var visited = 0
        while !queue.isEmpty, visited < 400 {
            let e = queue.removeFirst()
            visited += 1
            if (attr(e, kAXRoleAttribute as String) as? String) == "AXWebArea" {
                if let u = urlString(attr(e, "AXURL")) { return u }
                continue  // don't descend into page content
            }
            if let kids = attr(e, kAXChildrenAttribute as String) as? [AXUIElement] {
                queue.append(contentsOf: kids.prefix(40))
            }
        }
        return nil
    }
}
