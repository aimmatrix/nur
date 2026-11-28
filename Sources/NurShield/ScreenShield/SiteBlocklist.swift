// Which websites the screen shield covers. The built-in lists mirror DEFAULT_BLOCKLIST and HOST_KEYWORDS in
// extension/rules.js exactly (Tests/NurTests/ScreenShieldTests.swift checks that they match).
import Foundation

enum SiteBlocklist {
    /// Built-in site block list, grouped by the category that switches it on.
    static let defaultBlocklist: [ShieldCategory: [String]] = [
        .sexual: ["pornhub.com", "xvideos.com", "xnxx.com", "xhamster.com", "redtube.com", "youporn.com", "tube8.com",
                  "spankbang.com", "eporner.com", "beeg.com", "porn.com", "brazzers.com", "onlyfans.com", "fansly.com", "manyvids.com",
                  "chaturbate.com", "stripchat.com", "livejasmin.com", "bongacams.com", "cam4.com", "myfreecams.com", "camsoda.com",
                  "motherless.com", "rule34.xxx", "e-hentai.org", "nhentai.net", "hentaihaven.xxx", "literotica.com", "xhamster.desi",
                  "pornpics.com", "sxyprn.com", "thisvid.com", "hqporner.com", "erome.com"],
        .gambling: ["bet365.com", "williamhill.com", "paddypower.com", "betfair.com", "skybet.com", "ladbrokes.com",
                    "coral.co.uk", "betway.com", "betfred.com", "betvictor.com", "unibet.com", "unibet.co.uk", "bwin.com", "888.com",
                    "888casino.com", "888poker.com", "pokerstars.com", "pokerstars.uk", "stake.com", "stake.us", "roobet.com",
                    "draftkings.com", "fanduel.com", "casumo.com", "leovegas.com", "jackpotjoy.com", "mrgreen.com", "grosvenorcasinos.com",
                    "1xbet.com", "gamdom.com", "csgoempire.com", "rollbit.com", "bc.game", "betmgm.com", "pinnacle.com",
                    "national-lottery.co.uk", "tombola.co.uk", "mecca.com", "galabingo.com", "virginbet.com", "boylesports.com"],
        .dating: ["tinder.com", "bumble.com", "hinge.co", "match.com", "pof.com", "plentyoffish.com", "okcupid.com",
                  "grindr.com", "badoo.com", "zoosk.com", "eharmony.com", "eharmony.co.uk", "ashleymadison.com", "feeld.co",
                  "happn.com", "adultfriendfinder.com", "meetme.com", "skout.com"],
    ]

    /// Host keywords that are blocked anywhere in a domain name (only when their category is on).
    static let hostKeywords: [ShieldCategory: [String]] = [
        .sexual: ["porn", "xxx", "hentai", "xvideo", "sexcam", "livesex", "camgirl", "nsfw"],
        .gambling: ["casino", "gambling", "sportsbet", "betting"],
    ]

    /// The host of a web URL ("https://www.Bet365.com/x" -> "bet365.com"), or nil for non-web URLs.
    static func host(of url: String) -> String? {
        guard let comps = URLComponents(string: url), let scheme = comps.scheme?.lowercased(),
              scheme == "http" || scheme == "https", var h = comps.host?.lowercased(), !h.isEmpty else { return nil }
        if h.hasPrefix("www.") { h.removeFirst(4) }
        while h.hasSuffix(".") { h.removeLast() }
        return h
    }

    static func matches(_ host: String, _ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }

    /// True when the parent's allowlist covers this host (the allowlist wins over everything).
    static func isAllowlisted(host: String, settings: ShieldSettings) -> Bool {
        settings.allowedDomains.contains { matches(host, $0) }
    }

    /// Why this page's site is blocked, or nil when it may be shown.
    static func blockReason(url: String, settings: ShieldSettings) -> String? {
        guard settings.enabled, let h = host(of: url), !isAllowlisted(host: h, settings: settings) else { return nil }
        if settings.blockedDomains.contains(where: { matches(h, $0) }) { return "On your family block list" }
        for c in ShieldCategory.allCases where settings.categories.contains(c) {
            if defaultBlocklist[c]?.contains(where: { matches(h, $0) }) == true { return c.label }
        }
        for c in ShieldCategory.allCases where settings.categories.contains(c) {
            if hostKeywords[c]?.contains(where: { h.contains($0) }) == true { return c.label }
        }
        return nil
    }
}
