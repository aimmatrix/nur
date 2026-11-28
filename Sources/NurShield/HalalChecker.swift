// Halal restaurant checker: OpenStreetMap Nominatim (find the place) + Overpass (tags) +
// the restaurant's own website (claims, certifiers, pork, alcohol). See HalalAnalysis.swift.
import Foundation
import NurCore
import PDFKit
import Vision

/// Keeps Nominatim at no more than one request per second (its usage policy).
actor RequestSpacer {
    private var last = Date.distantPast
    private let interval: TimeInterval
    init(interval: TimeInterval) { self.interval = interval }
    func wait() async {
        let gap = Date().timeIntervalSince(last)
        if gap < interval { try? await Task.sleep(nanoseconds: UInt64((interval - gap) * 1_000_000_000)) }
        last = Date()
    }
}

struct NominatimPlace: Decodable, Sendable {
    var osm_type: String?
    var osm_id: Int64?
    var lat: String?
    var lon: String?
    var display_name: String?
    var name: String?
    var category: String?
    var `class`: String?
    var type: String?
    var address: [String: String]?
    var extratags: [String: String]?

    var kind: String { category ?? `class` ?? "" }
    var isFood: Bool { kind == "amenity" && HalalAnalyzer.foodTypes.union(HalalAnalyzer.alcoholTypes).contains(type ?? "")
        || kind == "shop" && ["butcher", "bakery", "deli", "confectionery"].contains(type ?? "") }

    var osmURL: URL? {
        guard let t = osm_type, let id = osm_id else { return nil }
        let full = ["n": "node", "w": "way", "r": "relation"][String(t.prefix(1)).lowercased()] ?? t
        return URL(string: "https://www.openstreetmap.org/\(full)/\(id)")
    }

    var formattedAddress: String? {
        if let a = address {
            let street = [a["house_number"], a["road"]].compactMap { $0 }.joined(separator: " ")
            let area = a["suburb"] ?? a["neighbourhood"] ?? a["quarter"]
            let city = a["city"] ?? a["town"] ?? a["village"]
            let parts = [street.isEmpty ? nil : street, area, city, a["postcode"]].compactMap { $0 }
            if !parts.isEmpty { return parts.joined(separator: ", ") }
        }
        return display_name.map { $0.components(separatedBy: ", ").prefix(4).joined(separator: ", ") }
    }
}

public final class HalalChecker: Sendable {
    public static let shared = HalalChecker()

    static let userAgent = "Nur-hackathon-app/1.0"
    private let session: URLSession
    private let nominatimSpacer = RequestSpacer(interval: 1.1)
    private let llmProvider: @Sendable () -> NurLLM?

    init(llm: @escaping @Sendable () -> NurLLM? = { NurLLMRegistry.shared.llm }) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpAdditionalHeaders = ["User-Agent": Self.userAgent, "Accept-Language": "en-GB,en;q=0.8"]
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 25
        cfg.httpCookieAcceptPolicy = .never
        cfg.urlCache = nil
        session = URLSession(configuration: cfg)
        llmProvider = llm
    }

    public func check(_ query: String, latitude: Double?, longitude: Double?) async -> HalalVerdict {
        await checkDetailed(query, latitude: latitude, longitude: longitude).verdict
    }

    /// The verdict plus what was found: whether the place was on the map, and its website.
    public struct Result: Sendable {
        public var verdict: HalalVerdict
        public var foundOnMap: Bool
        public var website: URL?
        /// The research step (web search + LLM) produced the verdict.
        public var researched = false
    }

    /// Checks a restaurant page the user has open (HalalRadar). `pageText` is what the page shows (delivery-app tags
    /// like "Halal", menu items). For an unsure "own website" guess the map listing must point at that same site,
    /// otherwise it returns nil (it was probably not a restaurant, or a different one).
    public func check(page: RestaurantPageContext, pageText: String?, latitude: Double?, longitude: Double?) async -> HalalVerdict? {
        let text = pageText.flatMap { $0.isEmpty ? nil : $0 }
        let scan = text.map { HalalAnalyzer.scanText($0) }
        let r = await checkDetailed(page.query, latitude: latitude, longitude: longitude, screen: scan,
                                    screenWhere: page.isPlatform ? "on the \(page.platform) page" : "on its website",
                                    pageURL: "https://\(page.host)", pageText: text, area: page.area, research: page.sure)
        if !page.sure {
            func bare(_ h: String?) -> String { (h ?? "").lowercased().replacingOccurrences(of: "www.", with: "") }
            let site = bare(r.website?.host)
            guard r.foundOnMap, !site.isEmpty, site == page.host || site.hasSuffix("." + page.host) || page.host.hasSuffix("." + site) else { return nil }
        }
        // Not on the map and no research: only worth a pop-up if the page itself says something.
        if !r.foundOnMap && !r.researched {
            guard let scan, !scan.isEmpty || scan.saysNoPork || scan.saysNoAlcohol else { return nil }
            var inputs = HalalAnalyzer.Inputs(placeName: page.name)
            inputs.screen = scan
            inputs.screenWhere = page.isPlatform ? "on the \(page.platform) page" : "on its website"
            return HalalAnalyzer.verdict(from: inputs)
        }
        return r.verdict
    }

    /// Checks what is on the user's screen: text read from a screenshot (menu items, "halal" badges, certifier
    /// names) is added as evidence on top of the map and website. `query` may be empty when no name was found.
    public func check(screenText: String, query: String?, latitude: Double?, longitude: Double?) async -> HalalVerdict {
        let screen = HalalAnalyzer.scanText(screenText)
        let q = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let found: Result? = q.isEmpty ? nil : await checkDetailed(q, latitude: latitude, longitude: longitude, screen: screen,
                                                                   pageText: String(screenText.prefix(6000)))
        if let found, found.foundOnMap || found.researched { return found.verdict }
        // Nothing on the map: judge from the screen alone.
        var inputs = HalalAnalyzer.Inputs(placeName: q.isEmpty ? "What's on your screen" : q)
        inputs.screen = screen
        var v = HalalAnalyzer.verdict(from: inputs)
        if screen.isEmpty && !screen.saysNoPork && !screen.saysNoAlcohol {
            v.summary = q.isEmpty
                ? "I couldn't tell which restaurant this is, and nothing on the screen says halal, pork or alcohol. Try selecting just the restaurant's name, or ask me with its name and area."
                : "I couldn't find \(q) on the map, and nothing on the screen says halal, pork or alcohol. Ask them before you order."
        } else if !q.isEmpty {
            v.summary += " I couldn't find \(q) on the map, so this is only from what's on your screen."
        }
        return v
    }

    /// Map + website rules, then (when NurApp provides it) research: a web search and an LLM weighing everything.
    func checkDetailed(_ query: String, latitude: Double?, longitude: Double?, screen: WebScan? = nil,
                       screenWhere: String = "on your screen", pageURL: String? = nil, pageText: String? = nil,
                       area: String? = nil, research: Bool = true) async -> Result {
        var r = await rules(query, latitude: latitude, longitude: longitude, screen: screen, screenWhere: screenWhere)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return r }
        if research, let provider = HalalResearch.shared.provider {
            let input = HalalResearchInput(name: r.foundOnMap ? r.verdict.placeName : (q.components(separatedBy: ",").first ?? q),
                                           area: area ?? (q.contains(",") ? q.components(separatedBy: ",").dropFirst().joined(separator: ",").trimmingCharacters(in: .whitespaces) : nil),
                                           address: r.verdict.address, pageURL: pageURL, pageText: pageText,
                                           ruleVerdict: r.verdict, foundOnMap: r.foundOnMap)
            let v: HalalVerdict? = await withTaskGroup(of: HalalVerdict?.self) { g in
                g.addTask { await provider.research(input) }
                g.addTask { try? await Task.sleep(nanoseconds: 75_000_000_000); return nil }
                let first = await g.next() ?? nil
                g.cancelAll()
                return first
            }
            if let v { r.verdict = v; r.researched = true; return r }
        }
        // No research: let the LLM word the summary from the evidence (never as evidence).
        if r.foundOnMap, let llm = llmProvider() {
            let prompt = HalalAnalyzer.llmPrompt(for: r.verdict)
            let text: String? = await withTaskGroup(of: String?.self) { g in
                g.addTask { try? await llm.complete(system: HalalAnalyzer.llmSystem, prompt: prompt, maxTokens: 220) }
                g.addTask { try? await Task.sleep(nanoseconds: 10_000_000_000); return nil }
                let first = await g.next() ?? nil
                g.cancelAll()
                return first
            }
            if let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), text.count > 20, text.count < 700 {
                r.verdict.summary = text
            }
        }
        return r
    }

    /// OpenStreetMap (find the place, read its tags) and the restaurant's own website.
    func rules(_ query: String, latitude: Double?, longitude: Double?, screen: WebScan?, screenWhere: String) async -> Result {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            return Result(verdict: HalalVerdict(placeName: "Restaurant", level: .unknown,
                                summary: "Tell me the restaurant's name (and the area or postcode) and I'll check it.",
                                evidence: [], questionsToAsk: HalalAnalyzer.questions(level: .unknown, web: nil, partial: false)),
                          foundOnMap: false)
        }

        // 1. Find the place.
        var places: [NominatimPlace]
        do {
            places = try await nominatim(q, latitude: latitude, longitude: longitude)
            // Nominatim is picky about free text: "Dishoom Shoreditch" finds nothing, "Dishoom, Shoreditch" does.
            if places.isEmpty {
                for variant in Self.queryVariants(q) {
                    places = try await nominatim(variant, latitude: latitude, longitude: longitude)
                    if !places.isEmpty { break }
                }
            }
        } catch {
            return Result(verdict: HalalVerdict(placeName: q, level: .unknown,
                                summary: "I couldn't reach the map service (\(Self.describe(error))), so I can't check \(q) right now. Are you online? Until then, ask the restaurant directly.",
                                evidence: [.init(source: "OpenStreetMap Nominatim", detail: "Request failed: \(Self.describe(error))", url: Self.nominatimSearchURL(q))],
                                questionsToAsk: HalalAnalyzer.questions(level: .unknown, web: nil, partial: false)), foundOnMap: false)
        }
        guard let place = Self.pick(places, latitude: latitude, longitude: longitude, query: q) else {
            return Result(verdict: HalalVerdict(placeName: q, level: .unknown,
                                summary: q.contains(",") ? "I couldn't find \"\(q)\" on OpenStreetMap. Try the name as it appears on the sign, or add the postcode."
                                    : "I couldn't find \"\(q)\" on OpenStreetMap. Try adding the area or postcode, like \"\(q), E1 1JU\".",
                                evidence: [.init(source: "OpenStreetMap Nominatim", detail: "No match for \"\(q)\".", url: Self.nominatimSearchURL(q))],
                                questionsToAsk: HalalAnalyzer.questions(level: .unknown, web: nil, partial: false)), foundOnMap: false)
        }

        // 2. Tags (Overpass), falling back to Nominatim's extratags.
        var tags = place.extratags ?? [:]
        if let t = place.osm_type, let id = place.osm_id, let more = try? await overpassTags(type: t, id: id) {
            tags.merge(more) { _, new in new }
        }
        if let type = place.type, tags["amenity"] == nil, place.kind == "amenity" { tags["amenity"] = type }

        let name = tags["name"] ?? place.name.flatMap { $0.isEmpty ? nil : $0 } ?? q
        var inputs = HalalAnalyzer.Inputs(placeName: name, address: place.formattedAddress, osmURL: place.osmURL, tags: tags)

        // 3. The restaurant's own website.
        if let raw = tags["website"] ?? tags["contact:website"] ?? tags["url"] ?? tags["brand:website"],
           let site = Self.websiteURL(raw) {
            inputs.website = site
            do {
                let (html, finalURL) = try await fetchHTML(site)
                guard HalalAnalyzer.plainText(fromHTML: html).count >= 80 else {
                    throw URLError(.zeroByteResource, userInfo: [NSLocalizedDescriptionKey: "the page came back empty or needs JavaScript"])
                }
                var scan = HalalAnalyzer.scan(html: html, url: finalURL)
                if let menu = Self.menuLink(in: html, base: finalURL), menu != finalURL,
                   let (menuText, menuURL) = try? await fetchHTML(menu) {
                    var m = menu.pathExtension.lowercased() == "pdf" || menuText.hasPrefix(Self.pdfMarker)
                        ? HalalAnalyzer.scanText(String(menuText.dropFirst(Self.pdfMarker.count)), url: menuURL)
                        : HalalAnalyzer.scan(html: menuText, url: menuURL)
                    m.url = menuURL
                    scan.merge(m)
                }
                inputs.web = scan
            } catch {
                inputs.websiteError = Self.describe(error)
            }
        }

        inputs.screen = screen
        inputs.screenWhere = screenWhere
        let verdict = HalalAnalyzer.verdict(from: inputs)
        return Result(verdict: verdict, foundOnMap: true, website: inputs.website)
    }

    // MARK: Nominatim

    /// Other ways to write the query, tried in order when the original finds nothing.
    static func queryVariants(_ q: String) -> [String] {
        var out: [String] = []
        let words = q.split(separator: " ").map(String.init)
        if !q.contains(","), words.count >= 2 {
            out.append(words.dropLast().joined(separator: " ") + ", " + words.last!)
        }
        if let name = q.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespaces), name != q, !name.isEmpty {
            out.append(name)                                   // "Dishoom, Shoreditch" -> "Dishoom"
        } else if !q.contains(","), words.count >= 2 {
            out.append(words.dropLast().joined(separator: " ")) // "Dishoom Shoreditch" -> "Dishoom"
        }
        return Array(out.prefix(2))
    }

    /// The words of the query that are not in the place's name, e.g. "shoreditch". Used to pick the right branch.
    static func areaHint(query: String, name: String?) -> [String] {
        let nameWords = Set((name ?? "").lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        return query.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            .filter { $0.count > 2 && !nameWords.contains($0) && !["london", "the", "restaurant", "near"].contains($0) }
    }

    static func nominatimSearchURL(_ q: String, latitude: Double? = nil, longitude: Double? = nil) -> URL {
        var c = URLComponents(string: "https://nominatim.openstreetmap.org/search")!
        var items = [URLQueryItem(name: "q", value: q), URLQueryItem(name: "format", value: "jsonv2"),
                     URLQueryItem(name: "addressdetails", value: "1"), URLQueryItem(name: "extratags", value: "1"),
                     URLQueryItem(name: "limit", value: "8")]
        if let lat = latitude, let lon = longitude {
            let d = 0.15
            items.append(URLQueryItem(name: "viewbox", value: "\(lon - d),\(lat + d),\(lon + d),\(lat - d)"))
        }
        c.queryItems = items
        return c.url!
    }

    private func nominatim(_ q: String, latitude: Double?, longitude: Double?) async throws -> [NominatimPlace] {
        await nominatimSpacer.wait()
        let (data, resp) = try await session.data(from: Self.nominatimSearchURL(q, latitude: latitude, longitude: longitude))
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode([NominatimPlace].self, from: data)
    }

    /// Food places first; nearest to the user if we know where they are.
    static func pick(_ places: [NominatimPlace], latitude: Double?, longitude: Double?, query: String = "") -> NominatimPlace? {
        let food = places.filter(\.isFood)
        var pool = food.isEmpty ? places : food
        // Prefer the branch whose address mentions the area the user typed ("…, Shoreditch").
        let inArea = pool.filter { p in
            let hint = areaHint(query: query, name: p.name)
            let where_ = (p.display_name ?? "").lowercased()
            return !hint.isEmpty && hint.contains { where_.contains($0) }
        }
        if !inArea.isEmpty { pool = inArea }
        guard let lat = latitude, let lon = longitude else { return pool.first }
        return pool.min { a, b in
            dist(a, lat, lon) < dist(b, lat, lon)
        }
    }

    private static func dist(_ p: NominatimPlace, _ lat: Double, _ lon: Double) -> Double {
        guard let a = p.lat.flatMap(Double.init), let o = p.lon.flatMap(Double.init) else { return .infinity }
        let dx = (o - lon) * cos(lat * .pi / 180)
        return dx * dx + (a - lat) * (a - lat)
    }

    // MARK: Overpass

    private func overpassTags(type: String, id: Int64) async throws -> [String: String] {
        let full = ["n": "node", "w": "way", "r": "relation"][String(type.prefix(1)).lowercased()] ?? "node"
        var req = URLRequest(url: URL(string: "https://overpass-api.de/api/interpreter")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let ql = "[out:json][timeout:15];\(full)(\(id));out tags;"
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        req.httpBody = Data(("data=" + (ql.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")).utf8)
        req.timeoutInterval = 15
        let (data, resp) = try await session.data(for: req)
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) { throw URLError(.badServerResponse) }
        struct R: Decodable { struct E: Decodable { var tags: [String: String]? }; var elements: [E] }
        return try JSONDecoder().decode(R.self, from: data).elements.first?.tags ?? [:]
    }

    // MARK: Website

    static func websiteURL(_ raw: String) -> URL? {
        var s = raw.components(separatedBy: ";").first?.trimmingCharacters(in: .whitespaces) ?? raw
        if !s.lowercased().hasPrefix("http") { s = "https://" + s }
        guard let u = URL(string: s), let scheme = u.scheme?.lowercased(), ["http", "https"].contains(scheme), u.host != nil else { return nil }
        return u
    }

    private func fetchHTML(_ url: URL) async throws -> (String, URL) {
        var req = URLRequest(url: url)
        req.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.5", forHTTPHeaderField: "Accept")
        let (data, resp) = try await session.data(for: req)
        guard let h = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<400).contains(h.statusCode) else { throw URLError(.init(rawValue: h.statusCode), userInfo: [NSLocalizedDescriptionKey: "HTTP \(h.statusCode)"]) }
        let type = (h.value(forHTTPHeaderField: "Content-Type") ?? "text/html").lowercased()
        if type.contains("pdf") || data.starts(with: Data("%PDF".utf8)) {
            // Menus are often PDFs: read their text with PDFKit (first pages only).
            guard data.count < 15_000_000, let doc = PDFDocument(data: data) else { throw URLError(.cannotDecodeContentData) }
            var text = (0..<min(doc.pageCount, 12)).compactMap { doc.page(at: $0)?.string }.joined(separator: "\n")
            if text.trimmingCharacters(in: .whitespacesAndNewlines).count < 40 {
                text = Self.ocr(doc, maxPages: 4)   // scanned / image-only menu
            }
            return (Self.pdfMarker + text, h.url ?? url)
        }
        guard type.contains("html") || type.contains("text") else { throw URLError(.cannotDecodeContentData) }
        let slice = data.prefix(2_000_000)
        let html = String(data: slice, encoding: .utf8) ?? String(decoding: slice, as: UTF8.self)
        return (html, h.url ?? url)
    }

    /// A link to the menu on the same site, if there is one.
    static func menuLink(in html: String, base: URL) -> URL? {
        guard let re = try? NSRegularExpression(pattern: "<a\\b[^>]*href\\s*=\\s*[\"']([^\"'#]+)[\"'][^>]*>([\\s\\S]{0,1200}?)</a>", options: [.caseInsensitive]) else { return nil }
        var byText: URL?
        for m in re.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let hr = Range(m.range(at: 1), in: html), let tr = Range(m.range(at: 2), in: html) else { continue }
            let href = String(html[hr])
            // Visible link text only (inner markup is full of "menu-toggle" class names).
            let text = html[tr].replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression).lowercased()
            let hrefHit = (URL(string: href)?.path ?? href).lowercased().contains("menu")
            guard hrefHit || text.contains("menu") else { continue }
            guard let u = URL(string: href, relativeTo: base)?.absoluteURL, u.scheme?.hasPrefix("http") == true,
                  u.host?.replacingOccurrences(of: "www.", with: "") == base.host?.replacingOccurrences(of: "www.", with: "") else { continue }
            if hrefHit { return u }
            if byText == nil { byText = u }
        }
        return byText
    }

    static let pdfMarker = "\u{1}PDF\u{1}"

    /// On-device text recognition (Vision) for image-only PDF menus.
    static func ocr(_ doc: PDFDocument, maxPages: Int) -> String {
        var out: [String] = []
        for i in 0..<min(doc.pageCount, maxPages) {
            guard let page = doc.page(at: i) else { continue }
            let box = page.bounds(for: .mediaBox)
            let scale = min(2.0, 2400 / max(box.width, box.height, 1))
            let img = page.thumbnail(of: CGSize(width: box.width * scale, height: box.height * scale), for: .mediaBox)
            guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
            out.append((req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n"))
        }
        return out.joined(separator: "\n")
    }

    static func describe(_ error: Error) -> String {
        if let u = error as? URLError {
            switch u.code {
            case .notConnectedToInternet: return "no internet connection"
            case .timedOut: return "it timed out"
            case .zeroByteResource: return (u.userInfo[NSLocalizedDescriptionKey] as? String) ?? "the page came back empty"
            case .cannotFindHost, .dnsLookupFailed: return "couldn't find the server"
            case .secureConnectionFailed, .serverCertificateUntrusted: return "secure connection failed"
            default: return u.localizedDescription
            }
        }
        return error.localizedDescription
    }
}
