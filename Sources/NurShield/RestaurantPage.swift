// Works out whether a browser page is about one restaurant (Google Maps place, OpenTable, Deliveroo,
// the restaurant's own site…) and which one. Pure, no networking, so it is fully testable.
import Foundation

public struct RestaurantPageContext: Sendable, Equatable, Hashable {
    /// The restaurant's name as best we can tell, e.g. "Dishoom Shoreditch".
    public var name: String
    /// Area or city when the page says it, e.g. "London".
    public var area: String?
    /// Where the user is looking: "Google Maps", "OpenTable", or the site's host for a restaurant's own site.
    public var platform: String
    /// The page host without "www.".
    public var host: String
    /// true for booking / delivery / map / review sites (the page is surely about this restaurant);
    /// false for a guess that a site is a restaurant's own website (needs confirming against the map).
    public var isPlatform: Bool
    /// The page surely is about this one restaurant: a platform page, or an own site whose text reads like a
    /// restaurant (menu, prices, opening hours…). Unsure guesses must match the map listing's website.
    public var sure: Bool

    /// What to give HalalChecker.
    public var query: String {
        guard let area, !area.isEmpty, !name.lowercased().contains(area.lowercased()) else { return name }
        return "\(name), \(area)"
    }
    /// Stable key for de-duplicating alerts.
    public var key: String { query.lowercased() }

    public init(name: String, area: String? = nil, platform: String, host: String, isPlatform: Bool) {
        self.name = name; self.area = area; self.platform = platform; self.host = host; self.isPlatform = isPlatform
        self.sure = isPlatform
    }
}

public enum RestaurantPage {
    /// The restaurant this page is about, or nil when it is not a restaurant page.
    public static func detect(url raw: String?, title: String) -> RestaurantPageContext? {
        guard let raw, let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let fullHost = url.host?.lowercased() else { return nil }
        let host = fullHost.hasPrefix("www.") ? String(fullHost.dropFirst(4)) : fullHost
        let parts = url.pathComponents.filter { $0 != "/" }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)

        func ctx(_ name: String?, area: String? = nil, _ platform: String) -> RestaurantPageContext? {
            guard let n = name.map(tidy), n.count >= 2, !isGeneric(n) else { return nil }
            return RestaurantPageContext(name: n, area: area.map(tidy).flatMap { $0.isEmpty ? nil : $0 },
                                         platform: platform, host: host, isPlatform: true)
        }

        // Google Maps: /maps/place/Dishoom+Shoreditch/@51.52,-0.07,17z
        if hostIs(host, "google"), parts.first == "maps", parts.count >= 3, parts[1] == "place" {
            let name = parts[2].replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? parts[2]
            // "Dishoom, 7 Boundary St, London E2 7JE" → name + the rest as the area.
            let bits = name.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            return ctx(bits.first, area: bits.count > 1 ? bits.last : nil, "Google Maps")
        }
        // Apple Maps on the web: maps.apple.com/place?…&q=Dishoom or /search?query=
        if host == "maps.apple.com", let q = queryValue(url, "q") ?? queryValue(url, "name") {
            return ctx(q, "Apple Maps")
        }
        // OpenTable: /r/dishoom-shoreditch-london  (title "Dishoom Shoreditch - London, | OpenTable")
        if hostIs(host, "opentable"), parts.count >= 2, parts[0] == "r" {
            return ctx(titleName(cleanTitle) ?? slugName(parts[1]), "OpenTable")
        }
        // Resy: /cities/ldn/venues/dishoom-shoreditch
        if hostIs(host, "resy"), let i = parts.firstIndex(of: "venues"), i + 1 < parts.count {
            return ctx(titleName(cleanTitle) ?? slugName(parts[i + 1]), "Resy")
        }
        // TheFork: /restaurant/dishoom-r12345
        if hostIs(host, "thefork"), parts.first == "restaurant", parts.count >= 2 {
            let slug = parts[1].replacingOccurrences(of: "-r[0-9]+$", with: "", options: .regularExpression)
            return ctx(titleName(cleanTitle) ?? slugName(slug), "TheFork")
        }
        // SevenRooms: /reservations/dishoomshoreditch (slug often has no dashes, so prefer the title)
        if host.hasSuffix("sevenrooms.com"), parts.first == "reservations" || parts.first == "explore", parts.count >= 2 {
            return ctx(titleName(cleanTitle) ?? slugName(parts[1]), "SevenRooms")
        }
        // Quandoo, DesignMyNight, Bookatable
        if hostIs(host, "quandoo"), parts.contains(where: { $0.hasPrefix("place") || $0.contains("-") }), let last = parts.last {
            return ctx(titleName(cleanTitle) ?? slugName(last.replacingOccurrences(of: "-[0-9]+$", with: "", options: .regularExpression)), "Quandoo")
        }
        if host.hasSuffix("designmynight.com"), parts.count >= 3, let last = parts.last {
            return ctx(titleName(cleanTitle) ?? slugName(last), "DesignMyNight")
        }
        // Deliveroo: /menu/london/shoreditch/dishoom-shoreditch
        if hostIs(host, "deliveroo"), parts.first == "menu", parts.count >= 4 {
            return ctx(slugName(parts[3]), area: slugName(parts[2]), "Deliveroo")
        }
        // Uber Eats: /gb/store/dishoom-shoreditch/abc123
        if host.hasSuffix("ubereats.com"), let i = parts.firstIndex(of: "store"), i + 1 < parts.count {
            return ctx(titleName(cleanTitle) ?? slugName(parts[i + 1]), "Uber Eats")
        }
        // Just Eat: /restaurants-dishoom-shoreditch/menu
        if hostIs(host, "just-eat"), let p = parts.first(where: { $0.hasPrefix("restaurants-") }) {
            return ctx(titleName(cleanTitle) ?? slugName(String(p.dropFirst("restaurants-".count))), "Just Eat")
        }
        // TripAdvisor: /Restaurant_Review-g186338-d1234-Reviews-Dishoom-London_England.html
        if hostIs(host, "tripadvisor"), let p = parts.first(where: { $0.hasPrefix("Restaurant_Review-") }) {
            let rest = p.replacingOccurrences(of: ".html", with: "").components(separatedBy: "-Reviews-")
            if rest.count == 2 {
                let bits = rest[1].components(separatedBy: "-")
                let area = bits.count > 1 ? bits.last?.components(separatedBy: "_").first : nil
                return ctx(bits.dropLast(bits.count > 1 ? 1 : 0).joined(separator: " ").replacingOccurrences(of: "_", with: " "),
                           area: area, "Tripadvisor")
            }
        }
        // Yelp: /biz/dishoom-london-7
        if hostIs(host, "yelp"), parts.first == "biz", parts.count >= 2 {
            let slug = parts[1].replacingOccurrences(of: "-[0-9]+$", with: "", options: .regularExpression)
            return ctx(titleName(cleanTitle) ?? slugName(slug), "Yelp")
        }
        // Zomato: /london/dishoom-shoreditch/info
        if hostIs(host, "zomato"), parts.count >= 2 {
            return ctx(slugName(parts[1]), area: slugName(parts[0]), "Zomato")
        }

        // Anything else: maybe the restaurant's own website.
        return ownSite(host: host, title: cleanTitle, path: url.path)
    }

    // MARK: A restaurant's own website (a guess, confirmed later against the map)

    static let foodWords = ["restaurant", "grill", "kitchen", "cafe", "café", "bistro", "pizzeria", "pizza", "burger",
                            "steakhouse", "steak", "tandoori", "curry", "sushi", "ramen", "diner", "eatery", "brasserie",
                            "trattoria", "taverna", "dining", "menu", "book a table", "reservations", "reserve a table",
                            "takeaway", "order online", "food", "bbq", "chicken", "kebab", "shawarma", "biryani", "dim sum",
                            "noodle", "tapas", "patisserie", "bakery", "dessert"]

    /// Sites that are never one restaurant's own website.
    static let notRestaurantHosts = ["google", "bing", "duckduckgo", "yahoo", "youtube", "facebook", "instagram", "twitter",
                                     "x.com", "tiktok", "reddit", "wikipedia", "amazon", "ebay", "github", "linkedin",
                                     "bbc", "theguardian", "timeout", "eater", "netflix", "spotify", "apple.com", "icloud",
                                     "microsoft", "office", "notion", "slack", "zoom", "openai", "claude.ai", "anthropic",
                                     "chatgpt", "localhost", "127.0.0.1", "gmail", "outlook", "pinterest", "medium",
                                     "tesco", "sainsburys", "asda", "ocado", "waitrose", "bbcgoodfood", "allrecipes",
                                     "halalfoodauthority", "hmc.org.uk", "zabihah",
                                     // Platforms: their listing / search pages are not one restaurant.
                                     "deliveroo", "ubereats", "just-eat", "justeat", "opentable", "tripadvisor", "yelp",
                                     "resy", "thefork", "sevenrooms", "quandoo", "designmynight", "zomato", "foodhub",
                                     "grubhub", "doordash", "seamless", "talabat", "maps.apple.com"]

    static func ownSite(host: String, title: String, path: String) -> RestaurantPageContext? {
        guard !title.isEmpty, !notRestaurantHosts.contains(where: { host.contains($0) }) else { return nil }
        // Recipes and articles talk about food too: skip obvious blog / recipe paths.
        let p = path.lowercased()
        guard !["/recipe", "/blog", "/news", "/article", "/careers", "/jobs"].contains(where: { p.hasPrefix($0) }) else { return nil }
        let hay = (title + " " + host).lowercased()
        guard foodWords.contains(where: { hay.contains($0) }) else { return nil }
        let label = host.components(separatedBy: ".").first ?? host
        let fromHost = label.replacingOccurrences(of: "-", with: " ").capitalized
        let name = titleName(title).flatMap { isGeneric($0) ? nil : $0 } ?? fromHost
        guard name.count >= 2 else { return nil }
        return RestaurantPageContext(name: tidy(name), platform: host, host: host, isPlatform: false)
    }

    // MARK: Reading the page text

    /// How strongly the visible text reads like ONE restaurant's own page (menu with prices, opening hours, booking).
    public static func restaurantScore(text: String) -> Int {
        let t = text.lowercased()
        var score = 0
        let strong = ["our menu", "view menu", "food menu", "book a table", "reserve a table", "make a reservation",
                      "opening hours", "opening times", "order online", "order now", "allergen", "takeaway menu",
                      "dine in", "starters", "main courses", "mains", "desserts", "set menu", "lunch menu", "dinner menu",
                      "find us", "table for", "collection", "delivery"]
        score += strong.filter { t.contains($0) }.count * 2
        score += min(6, foodWords.filter { t.contains($0) }.count)
        // Prices: £12.50 / $9 / 12.50
        if let re = try? NSRegularExpression(pattern: "[£$€]\\s?\\d{1,3}(\\.\\d{2})?") {
            score += min(6, re.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) / 2)
        }
        return score
    }

    /// For a page that did not look like a restaurant from its URL and title: does its text?
    public static func detectFromText(url raw: String?, title: String, text: String) -> RestaurantPageContext? {
        guard let raw, let url = URL(string: raw), let fullHost = url.host?.lowercased() else { return nil }
        let host = fullHost.hasPrefix("www.") ? String(fullHost.dropFirst(4)) : fullHost
        guard !notRestaurantHosts.contains(where: { host.contains($0) }), restaurantScore(text: text) >= 8 else { return nil }
        let label = host.components(separatedBy: ".").first ?? host
        let name = titleName(title).flatMap { isGeneric($0) ? nil : $0 } ?? label.replacingOccurrences(of: "-", with: " ").capitalized
        var c = RestaurantPageContext(name: tidy(name), platform: host, host: host, isPlatform: false)
        c.sure = true
        return c
    }

    // MARK: Helpers

    static func hostIs(_ host: String, _ brand: String) -> Bool {
        host == "\(brand).com" || host.hasPrefix("\(brand).") || host.contains(".\(brand).")
    }

    static func queryValue(_ url: URL, _ name: String) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    /// "dishoom-shoreditch" → "Dishoom Shoreditch".
    static func slugName(_ slug: String) -> String {
        (slug.removingPercentEncoding ?? slug)
            .replacingOccurrences(of: "[-_]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces).capitalized
    }

    /// The most name-like part of a page title: "Dishoom Shoreditch - London, | OpenTable" → "Dishoom Shoreditch".
    static func titleName(_ title: String) -> String? {
        let seps = [" | ", " - ", " – ", " — ", " · ", " :: ", ": "]
        var segs = [title]
        for s in seps { segs = segs.flatMap { $0.components(separatedBy: s) } }
        let cleaned = segs.map(tidy).filter { !$0.isEmpty && !isGeneric($0) && !isPlatformWord($0) }
        return cleaned.first
    }

    static let genericNames: Set<String> = ["home", "homepage", "menu", "menus", "our menu", "food menu", "book a table",
                                            "book now", "reservations", "reserve", "order online", "order now", "welcome",
                                            "restaurant", "restaurants", "contact", "contact us", "about", "about us",
                                            "locations", "find us", "delivery", "takeaway", "london", "google maps",
                                            "official site", "official website", "gift cards", "careers", "news"]

    static func isGeneric(_ s: String) -> Bool { genericNames.contains(s.lowercased()) }

    static func isPlatformWord(_ s: String) -> Bool {
        let l = s.lowercased()
        return ["opentable", "resy", "thefork", "sevenrooms", "deliveroo", "uber eats", "just eat", "tripadvisor",
                "yelp", "zomato", "quandoo", "designmynight", "order from", "restaurant reviews", "reviews"].contains { l.contains($0) }
    }

    static func tidy(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.;:|-–—·!*")))
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }
}
