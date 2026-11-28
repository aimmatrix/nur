// Pure evidence logic for the halal checker: scans a restaurant web page, reads OSM tags,
// and combines them into a HalalVerdict. No networking here, so it is fully testable.
import Foundation
import NurCore

struct WebScan: Sendable, Equatable {
    struct Hit: Sendable, Equatable { var term: String; var snippet: String }
    var url: URL?
    /// Every page that was read (homepage, then menu).
    var pagesRead: [URL] = []
    var halalClaims: [Hit] = []
    var partialClaims: [Hit] = []        // "halal chicken available", "halal options"
    var certifiers: [Hit] = []           // a named certifier (HMC, HFA…)
    var genericCertified: [Hit] = []     // "halal certified" with no name
    var logos: [Hit] = []                // <img> that looks like a halal certificate / logo
    var pork: [Hit] = []
    var alcohol: [Hit] = []
    var doubtful: [Hit] = []             // gelatine, chorizo…
    var nonHalal: [Hit] = []             // "non-halal", "not halal"
    var saysNotCertified: [Hit] = []
    var saysNoPork = false
    var saysNoAlcohol = false

    var hasCertifierEvidence: Bool { !certifiers.isEmpty || !genericCertified.isEmpty || !logos.isEmpty }
    var isEmpty: Bool {
        halalClaims.isEmpty && partialClaims.isEmpty && !hasCertifierEvidence && pork.isEmpty && alcohol.isEmpty
            && doubtful.isEmpty && nonHalal.isEmpty
    }

    mutating func merge(_ o: WebScan) {
        pagesRead += o.pagesRead
        halalClaims += o.halalClaims; partialClaims += o.partialClaims; certifiers += o.certifiers
        genericCertified += o.genericCertified; logos += o.logos; pork += o.pork; alcohol += o.alcohol
        doubtful += o.doubtful; nonHalal += o.nonHalal; saysNotCertified += o.saysNotCertified
        saysNoPork = saysNoPork || o.saysNoPork; saysNoAlcohol = saysNoAlcohol || o.saysNoAlcohol
    }
}

enum HalalAnalyzer {
    // MARK: Vocabulary

    static let certifierNames: [(phrase: String, name: String)] = [
        ("halal monitoring committee", "HMC (Halal Monitoring Committee)"),
        ("hmc", "HMC (Halal Monitoring Committee)"),
        ("halal food authority", "HFA (Halal Food Authority)"),
        ("hfa", "HFA (Halal Food Authority)"),
        ("halal certification europe", "HCE (Halal Certification Europe)"),
        ("halal authority board", "HAB (Halal Authority Board)"),
        ("ifanca", "IFANCA"), ("jakim", "JAKIM"), ("muis", "MUIS"), ("isna halal", "ISNA Halal"),
        ("halal monitoring authority", "Halal Monitoring Authority"), ("hma", "Halal Monitoring Authority"),
        ("national halal centre", "National Halal Centre"),
    ]
    static let certifierMatcher = PhraseMatcher(certifierNames.map(\.phrase))
    static let genericCertMatcher = PhraseMatcher(["halal certified", "certified halal", "halal certificate", "halal certification",
                                                   "halal accredited", "accredited halal", "halal approved", "approved halal",
                                                   "certified by", "halal-certified"])
    static let halalMatcher = PhraseMatcher(["halal", "zabiha", "zabihah", "dhabiha", "hand slaughtered", "hand-slaughtered",
                                             "100% halal", "fully halal", "all our meat is halal"])
    static let partialMatcher = PhraseMatcher(["halal options", "halal option", "halal chicken available", "halal meat available",
                                               "halal on request", "ask for halal", "halal dishes available", "some halal",
                                               "halal menu available", "halal chicken only", "only our chicken is halal",
                                               "halal items", "selected halal"])
    static let porkMatcher = PhraseMatcher(["pork", "bacon", "ham", "lard", "pancetta", "prosciutto", "pulled pork", "pork belly",
                                            "pork ribs", "char siu", "guanciale", "parma ham", "serrano ham", "jamon", "jamón",
                                            "black pudding", "pork sausage", "pork sausages", "carnitas"])
    static let alcoholMatcher = PhraseMatcher(["alcohol", "alcoholic", "wine", "wines", "wine list", "beer", "beers", "lager",
                                               "lagers", "cocktail", "cocktails", "prosecco", "champagne", "whisky", "whiskey",
                                               "vodka", "gin and tonic", "gin & tonic", "soju", "craft beer", "ales",
                                               "bar menu", "fully licensed", "licensed bar", "byob", "bring your own bottle",
                                               "mojito", "sangria", "rosé", "spritz", "aperol", "bourbon", "rum"])
    static let doubtfulMatcher = PhraseMatcher(["gelatin", "gelatine", "chorizo", "pepperoni", "salami", "animal rennet", "mirin"])
    static let nonHalalMatcher = PhraseMatcher(["non-halal", "non halal", "not halal", "isn't halal", "is not halal", "aren't halal",
                                                "are not halal", "not all of our meat is halal", "not all our meat is halal"])

    /// "halal chicken burger available on request", "halal lamb option".
    static let partialRegex = try! NSRegularExpression(
        pattern: "\\bhalal(?:\\s+[a-z]+){1,3}\\s+(?:available|on request|options?|upon request)\\b", options: [.caseInsensitive])

    /// Spans that look like a bad word but say the opposite; removed before scanning.
    static let negations: [(pattern: String, flag: String)] = [
        ("\\b(?:no|zero|without|free from|free of|never|nor|not any)\\s+(?:[a-z']+\\s+){0,3}?(?:pork|bacon|ham|lard|pig)\\b", "noPork"),
        ("\\b(?:pork|bacon|lard|pig)[\\s\\-]*free\\b", "noPork"),
        ("\\b(?:no|zero|without|free from|free of|never|nor|not any)\\s+(?:[a-z']+\\s+){0,3}?(?:alcohol|alcoholic\\s+\\w+|wine|beer|liquor|booze|drinks? licen[cs]e)\\b", "noAlcohol"),
        ("\\b(?:alcohol|booze)[\\s\\-]*free\\b", "noAlcohol"),
        ("\\bnon[\\s\\-]?alcoholic\\b", "noAlcohol"),
        ("\\b(?:do not|don't|does not|doesn't|we never|never)\\s+(?:serve|sell|use|stock|cook with|allow|permit|offer)\\s+(?:[a-z']+\\s+){0,3}?(?:pork|bacon|ham|lard)\\b", "noPork"),
        ("\\b(?:do not|don't|does not|doesn't|we never|never)\\s+(?:serve|sell|use|stock|cook with|allow|permit|offer)\\s+(?:[a-z']+\\s+){0,3}?(?:alcohol|wine|beer|liquor|drinks)\\b", "noAlcohol"),
        ("\\balcohol\\s+(?:is\\s+)?(?:not|never)\\s+(?:served|sold|allowed|permitted)\\b", "noAlcohol"),
        ("\\bpork\\s+(?:is\\s+)?(?:not|never)\\s+(?:served|sold|used)\\b", "noPork"),
        ("\\b(?:beef|turkey|chicken|veal|lamb|halal)\\s+(?:bacon|ham|rashers?|pepperoni|salami|chorizo|gelatine?)\\b", ""),
        ("\\b(?:wine|malt|sherry)\\s+vinegar\\b", ""),
        ("\\b(?:ginger|root)\\s+beer\\b", ""),
        ("\\b(?:fish|halal|beef|bovine|vegetarian|vegan|plant[\\s\\-]based)\\s+gelatine?\\b", ""),
        ("\\bhamburgers?\\b", ""),
        ("\\bvirgin\\s+(?:mojitos?|cocktails?|colada|pina colada|mary|margaritas?|daiquiri)\\b", ""),
        ("\\b(?:not|isn't|aren't|aren't yet|never been|are not|is not)\\s+(?:yet\\s+)?(?:been\\s+)?(?:halal\\s+)?certified\\b", "notCertified"),
        ("\\bno\\s+halal\\s+certificate\\b", "notCertified"),
    ]
    private static let negationRegexes: [(NSRegularExpression, String)] = negations.compactMap { n in
        (try? NSRegularExpression(pattern: n.pattern, options: [.caseInsensitive])).map { ($0, n.flag) }
    }

    // MARK: HTML → text

    static func plainText(fromHTML html: String) -> String {
        var s = html
        for tag in ["script", "style", "noscript", "svg", "template"] {
            s = s.replacingOccurrences(of: "<\(tag)\\b[^>]*>[\\s\\S]*?</\(tag)>", with: " ", options: [.regularExpression, .caseInsensitive])
        }
        s = s.replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: " ", options: .regularExpression)
        // Keep meta descriptions / titles: they often carry "halal" on JS-rendered sites.
        var metas: [String] = []
        if let re = try? NSRegularExpression(pattern: "<meta[^>]+content\\s*=\\s*[\"']([^\"']{3,400})[\"'][^>]*>", options: [.caseInsensitive]) {
            for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                if let r = Range(m.range(at: 1), in: s) { metas.append(String(s[r])) }
            }
        }
        s = s.replacingOccurrences(of: "<br\\s*/?>|</p>|</div>|</li>|</h\\d>|</tr>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        s = (metas.joined(separator: "\n") + "\n" + s)
        let entities = ["&nbsp;": " ", "&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">",
                        "&rsquo;": "'", "&lsquo;": "'", "&ndash;": "-", "&mdash;": "-", "&eacute;": "é", "&#039;": "'", "&pound;": "£"]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        s = decodeNumericEntities(s)
        s = s.replacingOccurrences(of: "[ \\t\\r\\f]+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\n\\s*\\n+", with: "\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func decodeNumericEntities(_ s: String) -> String {
        guard s.contains("&#"), let re = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]{1,6});") else { return s }
        var out = ""
        var last = s.startIndex
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            guard let r = Range(m.range, in: s), let hexR = Range(m.range(at: 1), in: s), let numR = Range(m.range(at: 2), in: s) else { continue }
            out += s[last..<r.lowerBound]
            let code = UInt32(s[numR], radix: s[hexR].isEmpty ? 10 : 16)
            out += code.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? String(s[r])
            last = r.upperBound
        }
        return out + s[last...]
    }

    /// <img> / <a> attributes that look like a halal certificate or certifier logo.
    static func logoHits(inHTML html: String) -> [WebScan.Hit] {
        guard let re = try? NSRegularExpression(pattern: "<(?:img|source|a)\\b[^>]*>", options: [.caseInsensitive]) else { return [] }
        var hits: [WebScan.Hit] = []
        for m in re.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let r = Range(m.range, in: html) else { continue }
            let tag = html[r].lowercased()
            let attrs = tag.replacingOccurrences(of: "[_\\-./]", with: " ", options: .regularExpression)
            let isImage = tag.hasPrefix("<img") || tag.hasPrefix("<source")
            let named = certifierMatcher.firstMatch(in: attrs)
            let halalCert = attrs.contains("halal") && (attrs.contains("cert") || attrs.contains("logo") || attrs.contains("approved") || attrs.contains("badge"))
            if isImage, let named, attrs.contains("halal") || attrs.contains("logo") || attrs.contains("cert") {
                hits.append(.init(term: named, snippet: "Image on the page: \(String(tag.prefix(160)))"))
            } else if isImage, halalCert {
                hits.append(.init(term: "halal certificate image", snippet: "Image on the page: \(String(tag.prefix(160)))"))
            } else if !isImage, let named, tag.contains("halal") {
                hits.append(.init(term: named, snippet: "Link on the page: \(String(tag.prefix(160)))"))
            }
            if hits.count >= 3 { break }
        }
        return hits
    }

    // MARK: Scan

    static func scan(html: String, url: URL? = nil) -> WebScan {
        var scan = scanText(plainText(fromHTML: html), url: url)
        scan.logos = logoHits(inHTML: html)
        return scan
    }

    static func scanText(_ original: String, url: URL? = nil) -> WebScan {
        var out = WebScan(url: url)
        if let url { out.pagesRead = [url] }
        // Blank out negated spans (keeping offsets) so "no pork" doesn't count as pork.
        var chars = Array(original)
        let ns = NSRange(original.startIndex..., in: original)
        for (re, flag) in negationRegexes {
            for m in re.matches(in: original, range: ns) {
                guard let r = Range(m.range, in: original) else { continue }
                let lo = original.distance(from: original.startIndex, to: r.lowerBound)
                let hi = original.distance(from: original.startIndex, to: r.upperBound)
                switch flag {
                case "noPork": out.saysNoPork = true
                case "noAlcohol": out.saysNoAlcohol = true
                case "notCertified": out.saysNotCertified.append(.init(term: "not certified", snippet: original.snippet(around: r)))
                default: break
                }
                for i in lo..<min(hi, chars.count) where chars[i] != "\n" { chars[i] = " " }
            }
        }
        let text = String(chars)

        func hits(_ m: PhraseMatcher, limit: Int = 3) -> [WebScan.Hit] {
            var seen = Set<String>()
            var res: [WebScan.Hit] = []
            for h in m.matches(in: text) where seen.insert(h.term).inserted {
                res.append(.init(term: h.term, snippet: original.snippet(around: h.range)))
                if res.count >= limit { break }
            }
            return res
        }

        out.nonHalal = hits(nonHalalMatcher)
        // Remove "non-halal" spans before looking for halal claims.
        var claimChars = Array(text)
        for h in nonHalalMatcher.matches(in: text) {
            let lo = text.distance(from: text.startIndex, to: h.range.lowerBound)
            let hi = text.distance(from: text.startIndex, to: h.range.upperBound)
            for i in lo..<min(hi, claimChars.count) { claimChars[i] = " " }
        }
        let claimText = String(claimChars)
        out.halalClaims = halalMatcher.matches(in: claimText).prefix(3).map { .init(term: $0.term, snippet: original.snippet(around: $0.range)) }
        out.partialClaims = partialMatcher.matches(in: claimText).prefix(2).map { .init(term: $0.term, snippet: original.snippet(around: $0.range)) }
        if out.partialClaims.isEmpty, let m = partialRegex.firstMatch(in: claimText, range: NSRange(claimText.startIndex..., in: claimText)),
           let r = Range(m.range, in: claimText) {
            out.partialClaims.append(.init(term: String(claimText[r]).lowercased(), snippet: original.snippet(around: r)))
        }

        var certSeen = Set<String>()
        for h in certifierMatcher.matches(in: claimText) {
            // A bare acronym must appear near the word halal to count (HMC is also a hospital, HFA a bank…).
            let near = claimText.snippet(around: h.range, radius: 120).lowercased()
            let isAcronym = h.term.count <= 4
            guard !isAcronym || near.contains("halal") else { continue }
            let name = certifierNames.first { $0.phrase == h.term }?.name ?? h.term.uppercased()
            if certSeen.insert(name).inserted { out.certifiers.append(.init(term: name, snippet: original.snippet(around: h.range))) }
        }
        out.genericCertified = genericCertMatcher.matches(in: claimText).filter { h in
            h.term != "certified by" || claimText.snippet(around: h.range, radius: 60).lowercased().contains("halal")
        }.prefix(2).map { .init(term: $0.term, snippet: original.snippet(around: $0.range)) }

        out.pork = hits(porkMatcher)
        out.alcohol = hits(alcoholMatcher)
        out.doubtful = hits(doubtfulMatcher)
        return out
    }

    // MARK: Verdict

    struct Inputs: Sendable {
        var placeName: String
        var address: String?
        var osmURL: URL?
        var tags: [String: String] = [:]
        var website: URL?
        var web: WebScan?
        var websiteError: String?
        /// Text read from the user's screenshot (or the page they have open), judged alongside the website.
        var screen: WebScan?
        /// Where that text was: "on your screen", "on the Deliveroo page"…
        var screenWhere = "on your screen"
    }

    static let foodTypes: Set<String> = ["restaurant", "fast_food", "cafe", "food_court", "ice_cream", "bakery", "deli", "butcher", "confectionery"]
    static let alcoholTypes: Set<String> = ["bar", "pub", "nightclub", "biergarten", "wine_bar", "alcohol"]

    static func verdict(from i: Inputs) -> HalalVerdict {
        var evidence: [HalalVerdict.Evidence] = []
        let osm = "OpenStreetMap"
        let t = i.tags
        let dietHalal = t["diet:halal"]?.lowercased()
        let amenity = (t["amenity"] ?? t["shop"] ?? "").lowercased()

        // OSM facts
        var osmClaims = false, osmSaysNo = false, osmAlcohol = false
        if let dietHalal {
            switch dietHalal {
            case "only": osmClaims = true; evidence.append(.init(source: osm, detail: "Mapped as halal only (diet:halal=only). Community data, not a certificate.", url: i.osmURL))
            case "yes": osmClaims = true; evidence.append(.init(source: osm, detail: "Mapped as having halal food (diet:halal=yes), which may mean only some dishes.", url: i.osmURL))
            case "no": osmSaysNo = true; evidence.append(.init(source: osm, detail: "Mapped as having no halal food (diet:halal=no).", url: i.osmURL))
            default: evidence.append(.init(source: osm, detail: "diet:halal=\(dietHalal)", url: i.osmURL))
            }
        }
        if alcoholTypes.contains(amenity) {
            osmAlcohol = true
            evidence.append(.init(source: osm, detail: "Mapped as a \(amenity.replacingOccurrences(of: "_", with: " ")), so alcohol is served.", url: i.osmURL))
        }
        for key in ["drink:beer", "drink:wine", "drink:alcohol", "bar"] where t[key]?.lowercased() == "yes" {
            osmAlcohol = true
            evidence.append(.init(source: osm, detail: "Tagged \(key)=yes: alcohol is served.", url: i.osmURL))
        }
        let nameSaysHalal = i.placeName.lowercased().contains("halal")
        if nameSaysHalal { evidence.append(.init(source: osm, detail: "The name itself says \"halal\".", url: i.osmURL)) }
        if let cuisine = t["cuisine"], !cuisine.isEmpty {
            evidence.append(.init(source: osm, detail: "Cuisine: \(cuisine.replacingOccurrences(of: ";", with: ", ").replacingOccurrences(of: "_", with: " "))", url: i.osmURL))
        }

        // Website facts
        let site = "Restaurant website"
        let siteWeb = i.web
        let siteURL = siteWeb?.url ?? i.website
        if let web = siteWeb {
            for h in web.certifiers.prefix(2) { evidence.append(.init(source: site, detail: "Names a certifier, \(h.term): \"\(h.snippet)\"", url: siteURL)) }
            for h in web.logos.prefix(1) { evidence.append(.init(source: site, detail: "Certificate / logo: \(h.snippet)", url: siteURL)) }
            for h in web.genericCertified.prefix(1) where web.certifiers.isEmpty { evidence.append(.init(source: site, detail: "Says \"\(h.term)\" without naming a certifier: \"\(h.snippet)\"", url: siteURL)) }
            for h in web.saysNotCertified.prefix(1) { evidence.append(.init(source: site, detail: "Says it is not certified: \"\(h.snippet)\"", url: siteURL)) }
            for h in web.halalClaims.prefix(web.hasCertifierEvidence ? 1 : 2) { evidence.append(.init(source: site, detail: "Mentions \"\(h.term)\": \"\(h.snippet)\"", url: siteURL)) }
            for h in web.partialClaims.prefix(1) { evidence.append(.init(source: site, detail: "Only some dishes may be halal: \"\(h.snippet)\"", url: siteURL)) }
            for h in web.pork.prefix(2) { evidence.append(.init(source: site, detail: "Menu mentions \(h.term): \"\(h.snippet)\"", url: siteURL)) }
            for h in web.alcohol.prefix(2) { evidence.append(.init(source: site, detail: "Mentions \(h.term): \"\(h.snippet)\"", url: siteURL)) }
            for h in web.nonHalal.prefix(1) { evidence.append(.init(source: site, detail: "Says some food is not halal: \"\(h.snippet)\"", url: siteURL)) }
            for h in web.doubtful.prefix(2) { evidence.append(.init(source: site, detail: "Mentions \(h.term) (source unclear): \"\(h.snippet)\"", url: siteURL)) }
            if web.saysNoPork { evidence.append(.init(source: site, detail: "Says it serves no pork.", url: siteURL)) }
            if web.saysNoAlcohol { evidence.append(.init(source: site, detail: "Says it serves no alcohol.", url: siteURL)) }
            let extra = web.pagesRead.dropFirst()
            if web.isEmpty && !web.saysNoPork && !web.saysNoAlcohol {
                evidence.append(.init(source: site, detail: extra.isEmpty ? "The page says nothing about halal, pork or alcohol."
                                      : "The website says nothing about halal, pork or alcohol.", url: siteURL))
            }
            for page in extra {
                evidence.append(.init(source: site, detail: page.pathExtension.lowercased() == "pdf" ? "Also read the menu (PDF)." : "Also read the menu page.", url: page))
            }
        } else if let w = i.website {
            evidence.append(.init(source: site, detail: "Couldn't read the website\(i.websiteError.map { " (\($0))" } ?? "").", url: w))
        }

        // What's on the user's screen (a screenshot check).
        if let sc = i.screen {
            let src = i.screenWhere.prefix(1).uppercased() + i.screenWhere.dropFirst()
            for h in sc.certifiers.prefix(1) { evidence.append(.init(source: src, detail: "Shows a certifier, \(h.term): \"\(h.snippet)\"")) }
            for h in sc.genericCertified.prefix(1) where sc.certifiers.isEmpty { evidence.append(.init(source: src, detail: "Says \"\(h.term)\": \"\(h.snippet)\"")) }
            for h in sc.halalClaims.prefix(1) { evidence.append(.init(source: src, detail: "Mentions \"\(h.term)\": \"\(h.snippet)\"")) }
            for h in sc.partialClaims.prefix(1) { evidence.append(.init(source: src, detail: "Only some dishes may be halal: \"\(h.snippet)\"")) }
            for h in sc.pork.prefix(2) { evidence.append(.init(source: src, detail: "Shows \(h.term): \"\(h.snippet)\"")) }
            for h in sc.alcohol.prefix(2) { evidence.append(.init(source: src, detail: "Shows \(h.term): \"\(h.snippet)\"")) }
            for h in sc.nonHalal.prefix(1) { evidence.append(.init(source: src, detail: "Says some food is not halal: \"\(h.snippet)\"")) }
            for h in sc.doubtful.prefix(1) { evidence.append(.init(source: src, detail: "Shows \(h.term) (source unclear): \"\(h.snippet)\"")) }
        }
        var web = siteWeb
        if let sc = i.screen {
            if web == nil { web = sc } else { web!.merge(sc) }
        }

        // Decide
        let pork = !(web?.pork.isEmpty ?? true)
        let alcohol = !(web?.alcohol.isEmpty ?? true) || osmAlcohol
        let nonHalal = !(web?.nonHalal.isEmpty ?? true)
        let certified = (web?.hasCertifierEvidence ?? false) && (web?.saysNotCertified.isEmpty ?? true)
        let claims = !(web?.halalClaims.isEmpty ?? true) || !(web?.partialClaims.isEmpty ?? true) || osmClaims || nameSaysHalal
        let partial = !(web?.partialClaims.isEmpty ?? true) || dietHalal == "yes"

        let level: HalalVerdict.Level
        if pork || alcohol || nonHalal || osmSaysNo { level = .notHalal }
        else if certified { level = .certified }
        else if claims { level = .claimsHalal }
        else { level = .unknown }

        let name = i.placeName
        let screenOnly = i.osmURL == nil && i.screen != nil   // no map listing: judged from the screenshot alone
        let certOnScreen = (i.screen?.hasCertifierEvidence ?? false) && !(siteWeb?.hasCertifierEvidence ?? false)
        var summary: String
        switch level {
        case .notHalal where screenOnly:
            var why: [String] = []
            if pork { why.append("it shows \(web!.pork.map(\.term).prefix(2).joined(separator: ", "))") }
            if alcohol { why.append("it shows alcohol") }
            if nonHalal { why.append("it says some food is not halal") }
            summary = i.screenWhere == "on your screen" ? "What's on your screen doesn't look halal: \(why.joined(separator: ", "))."
                : "\(name) doesn't look halal: \(why.joined(separator: ", ")) \(i.screenWhere)."
            if claims { summary += " It does mention halal, so some dishes may be halal." }
        case .notHalal:
            var why: [String] = []
            if pork { why.append("pork is on the menu (\(web!.pork.map(\.term).prefix(2).joined(separator: ", ")))") }
            if alcohol { why.append("alcohol is served") }
            if nonHalal { why.append("it says some food is not halal") }
            if osmSaysNo { why.append("the map says it has no halal food") }
            summary = "\(name) is not a halal restaurant: \(why.joined(separator: ", "))."
            if claims { summary += " It does mention halal, so some dishes may be halal, but the restaurant as a whole is not." }
        case .certified:
            let who = web?.certifiers.first?.term ?? (web?.logos.first.map { _ in "a certifier logo" }) ?? "halal certification"
            summary = "\(name) shows \(who) \(certOnScreen ? i.screenWhere : "on its website") and I found no pork or alcohol. Certificates expire, so check the current one in the window or ask to see it."
        case .claimsHalal:
            let from = [(!(siteWeb?.halalClaims.isEmpty ?? true)) ? "its website" : nil,
                        (!(i.screen?.halalClaims.isEmpty ?? true) || !(i.screen?.partialClaims.isEmpty ?? true)) ? i.screenWhere.replacingOccurrences(of: "on ", with: "", options: .anchored) : nil,
                        (osmClaims || nameSaysHalal) && !screenOnly ? "OpenStreetMap" : nil]
                .compactMap { $0 }.joined(separator: " and ")
            summary = "\(name) says it is halal (from \(from.isEmpty ? "what I found" : from)), but I found no certificate. Ask which certifier they use."
            if partial { summary += " It may be only some dishes, not the whole menu." }
        case .unknown:
            if screenOnly {
                summary = "Nothing I could read shows whether \(name) is halal. Ask them before you order."
            } else if i.website == nil {
                summary = "I found \(name) on the map, but there's no halal information and no website to check. Ask them before you order."
            } else if i.web == nil {
                summary = "I found \(name), but I couldn't read its website and the map has no halal information. Ask them before you order."
            } else {
                let what = (web?.pagesRead.count ?? 0) > 1 ? "its website and menu" : "its website"
                summary = "I found \(name) and read \(what), but neither the map nor the site says anything about halal. Ask them before you order."
            }
        }
        if level != .notHalal, !(web?.doubtful.isEmpty ?? true) {
            summary += " Some items (\(web!.doubtful.map(\.term).prefix(2).joined(separator: ", "))) depend on their source."
        }
        if let osmURL = i.osmURL, !evidence.contains(where: { $0.url == osmURL }) {
            evidence.insert(.init(source: osm, detail: "Map listing for \(name).", url: osmURL), at: 0)
        }

        return HalalVerdict(placeName: name, address: i.address, level: level, summary: summary,
                            evidence: evidence, questionsToAsk: questions(level: level, web: web, partial: partial),
                            partial: partial && level != .notHalal)
    }

    static func questions(level: HalalVerdict.Level, web: WebScan?, partial: Bool) -> [String] {
        var q: [String] = []
        switch level {
        case .certified:
            let who = web?.certifiers.first.map { $0.term.components(separatedBy: " (").first ?? $0.term }
            q.append(who.map { "Can I see your current \($0) certificate? When does it expire?" } ?? "Which body certifies you, and can I see the current certificate?")
            q.append("Is all the meat and chicken certified, or only some items?")
            q.append("Do you serve any alcohol, or cook with wine?")
        case .claimsHalal:
            q.append("Which certifier do you use (HMC, HFA…), and can I see the certificate?")
            q.append("Is the meat hand-slaughtered (zabiha)? Is it stunned?")
            q.append(partial ? "Which dishes are halal, and are they cooked separately from the rest?" : "Is everything on the menu halal, including the chicken and burgers?")
            q.append("Do you serve pork or alcohol anywhere on the premises?")
        case .notHalal:
            q.append("Do you have a separate halal menu, cooked with separate pans, grills and oil?")
            q.append("Which meat is halal, and who supplies or certifies it?")
            q.append("Is alcohol used in any sauces or desserts?")
        case .unknown:
            q.append("Is your meat halal? Who is your supplier or certifier?")
            q.append("Do you serve pork or alcohol?")
            q.append("Can I see a halal certificate?")
        }
        if let d = web?.doubtful.first {
            // Specific beats generic: keep it even if that drops the last general question.
            q.insert("Is the \(d.term) halal (beef, chicken or fish), or pork?", at: min(2, q.count))
        }
        return Array(q.prefix(4))
    }

    // MARK: LLM summary (wording only; never evidence)

    static func llmPrompt(for v: HalalVerdict) -> String {
        let ev = v.evidence.map { "- [\($0.source)] \($0.detail)" }.joined(separator: "\n")
        return """
        Place: \(v.placeName)\(v.address.map { ", \($0)" } ?? "")
        Verdict (fixed, do not change): \(v.level.rawValue)
        Evidence collected:
        \(ev)
        Write the summary.
        """
    }

    static let llmSystem = """
    You write the 1–3 sentence summary on a halal restaurant card for a Muslim user. Use ONLY the evidence given; \
    never add facts, never claim a certificate that isn't in the evidence, and keep the verdict exactly as given. \
    Warm, plain English, no emojis, no fatwa. Reply with the summary text only.
    """
}
