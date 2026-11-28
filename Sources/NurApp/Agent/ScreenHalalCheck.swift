// "Halal check → Check my screen": takes a screenshot (whole screen or a dragged area), reads it on-device
// (Vision OCR), works out which restaurant it shows (Claude vision when there is a key, else the browser page
// and the biggest text on screen), then runs the halal checker with what is on the screen as extra evidence.
import AppKit
import CoreGraphics
import Vision
import NurCore
import NurShield
import NurSalah

enum ScreenHalalCheck {
    enum Mode: Sendable { case wholeScreen, selectArea }

    enum Failure: LocalizedError {
        case needsPermission
        case captureFailed(String)
        var errorDescription: String? {
            switch self {
            case .needsPermission:
                return "Nur needs Screen Recording permission to read your screen. Turn on Nur in System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen Nur."
            case .captureFailed(let why): return "I couldn't take the screenshot (\(why))."
            }
        }
    }

    struct Outcome {
        var verdict: HalalVerdict
        /// Where the restaurant's name came from, for the reply ("your screen", "the OpenTable page you had open").
        var nameSource: String?
        var name: String?
    }

    static func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Capture

    /// Takes the screenshot. Returns nil when the user pressed Esc during "select an area".
    @MainActor
    static func capture(_ mode: Mode) async throws -> NSImage? {
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()   // shows the system prompt the first time
            throw Failure.needsPermission
        }
        // Get the island out of the way first.
        NurBus.shared.island = .rest
        try? await Task.sleep(nanoseconds: 350_000_000)

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("nur-halal-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        var args = ["-x", "-t", "png"]
        switch mode {
        case .selectArea: args.append("-i")                         // drag an area; Space picks a window; Esc cancels
        case .wholeScreen: args += ["-D", String(displayUnderMouse())]
        }
        args.append(file.path)
        let status = try await run("/usr/sbin/screencapture", args)
        guard FileManager.default.fileExists(atPath: file.path) else {
            if mode == .selectArea { return nil }
            throw Failure.captureFailed("screencapture exited with \(status)")
        }
        guard let img = NSImage(contentsOf: file) else { throw Failure.captureFailed("the image could not be read") }
        return img
    }

    /// screencapture's -D number (1 = main) for the display the mouse is on.
    @MainActor
    private static func displayUnderMouse() -> Int {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        // NSEvent.mouseLocation is AppKit (y up from the bottom of the main screen); CG bounds are y down.
        let m = NSEvent.mouseLocation
        let mainH = CGDisplayBounds(CGMainDisplayID()).height
        let p = CGPoint(x: m.x, y: mainH - m.y)
        return (ids.firstIndex { CGDisplayBounds($0).contains(p) } ?? 0) + 1
    }

    private static func run(_ path: String, _ args: [String]) async throws -> Int32 {
        try await withCheckedThrowingContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            p.terminationHandler = { cont.resume(returning: $0.terminationStatus) }
            do { try p.run() } catch { cont.resume(throwing: Failure.captureFailed(error.localizedDescription)) }
        }
    }

    // MARK: Analyse

    @MainActor
    static func analyze(_ image: NSImage, mode: Mode, status: @escaping @MainActor (String) -> Void) async -> Outcome {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return Outcome(verdict: HalalVerdict(placeName: "Your screen", level: .unknown,
                                                 summary: "I couldn't read that screenshot. Try again?", evidence: [], questionsToAsk: []))
        }
        status("Reading your screen…")
        let lines = await Task.detached(priority: .userInitiated) { ocr(cg) }.value
        var screenText = lines.map(\.text).joined(separator: "\n")

        // Which restaurant? 1) Claude looking at the picture, 2) the restaurant page that was open, 3) the biggest text.
        var name: String?
        var area: String?
        var source: String?
        let browser = HalalRadar.shared.recentRestaurant(within: 90)

        if let key = AppSettings.shared.apiKey, let jpeg = jpegData(cg, maxSide: 1568) {
            status("Looking at the screenshot…")
            let client = ClaudeClient(apiKey: key, model: AppSettings.shared.model, effort: "low")
            if let r = try? await identify(client: client, jpeg: jpeg, browserHint: browser) {
                if let n = r.restaurant, !n.isEmpty { name = n; area = r.area; source = "your screen" }
                // Halal logos / certificates are pictures, not text: Claude describes them, scanned like text.
                if !r.halalSigns.isEmpty { screenText += "\n" + r.halalSigns.map { "Shows a halal sign: \($0)" }.joined(separator: "\n") }
                if !r.menuText.isEmpty { screenText += "\n" + r.menuText }
            }
        }
        if name == nil, let b = browser, mode == .wholeScreen || lines.contains(where: { $0.text.localizedCaseInsensitiveContains(b.name) }) {
            name = b.name; area = b.area; source = "the \(b.platform) page you had open"
        }
        if name == nil, let guess = guessName(lines) {
            name = guess; source = "the biggest text on your screen"
        }
        if name == nil, let b = browser {
            name = b.name; area = b.area; source = "the \(b.platform) page you had open"
        }
        if area == nil { area = postcode(in: screenText) }

        let query = name.map { n in area.map { a in n.lowercased().contains(a.lowercased()) ? n : "\(n), \(a)" } ?? n }
        status(query.map { "Checking \($0)…" } ?? "Checking what's on your screen…")
        let loc = HalalRadar.shared.location()
        let verdict = await HalalChecker.shared.check(screenText: screenText, query: query,
                                                      latitude: loc?.latitude, longitude: loc?.longitude)
        return Outcome(verdict: verdict, nameSource: source, name: name)
    }

    // MARK: Claude vision

    struct Identified { var restaurant: String?; var area: String?; var halalSigns: [String]; var menuText: String }

    static func identify(client: ClaudeClient, jpeg: Data, browserHint: RestaurantPageContext?) async throws -> Identified {
        let schema: JSON = [
            "type": "object",
            "properties": [
                "restaurant": ["type": "string", "description": "Name of the one restaurant / takeaway the screenshot is about, as written. Empty if none."],
                "area": ["type": "string", "description": "Its area, city or postcode if visible. Empty if not."],
                "halal_signs": ["type": "array", "items": ["type": "string"],
                                "description": "Halal certificates, certifier logos (HMC, HFA…) or halal badges visible as images, described briefly. Empty if none."],
                "menu_text": ["type": "string", "description": "Visible dish names or notes that mention meat, pork, alcohol or halal, copied as written (max 800 chars)."],
            ],
            "required": ["restaurant", "area", "halal_signs", "menu_text"],
            "additionalProperties": false,
        ]
        let hint = browserHint.map { "\nThe browser page that was open is \($0.platform): \($0.query)." } ?? ""
        let prompt = "This is a screenshot from my screen. I want to know if the restaurant in it is halal. Tell me which restaurant it shows and what on the screen matters for halal.\(hint)"
        let system = "You read screenshots for a halal-checking assistant. Report only what is visible; never guess a certificate that is not shown. Reply with the JSON only."
        let text = try await client.completeJSON(system: system, prompt: prompt, jpeg: jpeg, schema: schema, maxTokens: 2048)
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"),
              let j = JSON.parse(String(text[start...end])) else { return Identified(restaurant: nil, area: nil, halalSigns: [], menuText: "") }
        func s(_ k: String) -> String? { j[k]?.string.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }
        return Identified(restaurant: s("restaurant"), area: s("area"),
                          halalSigns: (j["halal_signs"]?.array ?? []).compactMap(\.string).prefix(4).map { $0 },
                          menuText: String((s("menu_text") ?? "").prefix(800)))
    }

    static func jpegData(_ cg: CGImage, maxSide: CGFloat) -> Data? {
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let scale = min(1, maxSide / max(w, h))
        let size = CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(origin: .zero, size: size))
        guard let small = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: small).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }

    // MARK: On-device reading

    struct Line: Sendable { var text: String; var box: CGRect }   // box: Vision's normalised rect (y up)

    static func ocr(_ cg: CGImage) -> [Line] {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
        return (req.results ?? []).compactMap { o in
            o.topCandidates(1).first.map { Line(text: $0.string, box: o.boundingBox) }
        }
    }

    static let uiWords: Set<String> = ["menu", "home", "search", "sign in", "log in", "login", "book", "book now", "book a table",
                                       "reserve", "order", "order now", "delivery", "collection", "reviews", "photos", "overview",
                                       "directions", "save", "share", "call", "website", "open", "closed", "open now", "about",
                                       "google maps", "maps", "opentable", "deliveroo", "uber eats", "just eat", "basket",
                                       "checkout", "add to basket", "popular", "starters", "mains", "desserts", "drinks"]

    /// The biggest text that looks like a name (headings are the restaurant's name far more often than not).
    static func guessName(_ lines: [Line]) -> String? {
        let candidates = lines.filter { l in
            let t = l.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let letters = t.filter(\.isLetter).count
            return letters >= 3 && t.count <= 40 && Double(letters) / Double(max(1, t.count)) > 0.6
                && !uiWords.contains(t.lowercased()) && !t.contains("http") && !t.contains("£") && !t.contains("$")
                && !t.contains("@") && t.split(separator: " ").count <= 6
        }
        // Prefer tall text, slightly prefer the top half of the screen.
        return candidates.max { a, b in
            a.box.height * (a.box.midY > 0.5 ? 1.15 : 1) < b.box.height * (b.box.midY > 0.5 ? 1.15 : 1)
        }?.text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.;:|-–—·")))
    }

    /// A UK postcode, e.g. "E2 7JE".
    static func postcode(in text: String) -> String? {
        guard let r = text.range(of: "\\b[A-Z]{1,2}[0-9][A-Z0-9]? ?[0-9][A-Z]{2}\\b", options: .regularExpression) else { return nil }
        return String(text[r])
    }
}
