// Offline keyword / rule classifier for video titles. Mirrored in extension/rules.js so the
// extension can still filter when the app is not running: keep both lists in sync.
import Foundation

enum ShieldRules {
    struct Hit: Equatable, Sendable {
        var category: ShieldCategory
        var term: String
        var reason: String { "\(category.label) (\"\(term)\")" }
    }

    /// Strong terms are trusted even in a description; weak ones only in the title or channel name.
    struct CategoryRules: Sendable {
        var strong: PhraseMatcher
        var weak: PhraseMatcher
    }

    static let rules: [ShieldCategory: CategoryRules] = [
        .sexual: CategoryRules(
            strong: PhraseMatcher(["porn", "porno", "pornhub", "pornography", "xxx", "nsfw", "onlyfans", "nude", "nudes",
                                   "nudity", "naked", "topless", "hentai", "sex scene", "sex scenes", "sex tape", "sex video",
                                   "stripper", "strippers", "striptease", "erotic", "erotica", "18+", "explicit scene",
                                   "camgirl", "cam girl", "fansly", "xvideos", "xhamster", "rule34", "rule 34", "milf",
                                   "lewd", "nip slip", "wardrobe malfunction", "no bra", "braless", "see through",
                                   "see-through", "softcore", "hardcore porn", "adult film", "adult video", "fetish"]),
            weak: PhraseMatcher(["sexy", "sex", "hot girls", "hot girl", "bikini", "bikinis", "lingerie", "twerk",
                                 "twerking", "thirst trap", "seductive", "seduce", "booty", "strip club", "playboy",
                                 "adult only", "adults only", "onlyfan", "try on haul", "sensual", "kissing scene",
                                 "bed scene", "body count", "hot scene", "steamy", "spicy scene", "only fans", "big boobs",
                                 "boobs", "cleavage", "panties", "thong", "bathing suit try on", "swimsuit try on",
                                 "skinny dipping", "pole dance", "pole dancing", "lap dance", "hookup culture"])),
        .violence: CategoryRules(
            strong: PhraseMatcher(["beheading", "beheaded", "graphic violence", "massacre", "execution video",
                                   "dead body", "dead bodies", "torture", "torture video", "snuff", "corpse", "corpses",
                                   "dismembered", "decapitated", "decapitation", "mutilated", "murder caught on camera",
                                   "kill compilation", "brutal murder", "brutal killing"]),
            weak: PhraseMatcher(["murder", "murdered", "brutal", "bloody", "bloodbath", "street fight", "fight compilation",
                                 "knockout compilation", "stabbing", "stabbed", "shot dead", "gunfight",
                                 "mass shooting", "killed on camera", "brutally", "school shooting", "serial killer",
                                 "true crime", "war footage", "combat footage", "gang fight", "hood fight", "bodycam",
                                 "body cam footage", "shootout", "knife attack", "beaten to death", "car crash compilation",
                                 "fatal crash", "brawl", "brawls", "most violent", "violent fight", "blood everywhere"])),
        .gambling: CategoryRules(
            strong: PhraseMatcher(["casino", "online casino", "gambling", "bet365", "stake.com", "slot machine", "roulette",
                                   "sports betting", "betting tips"]),
            weak: PhraseMatcher(["slots", "poker", "blackjack", "jackpot", "betting", "bet", "bets", "parlay", "lottery",
                                 "scratch cards", "case opening", "crash gambling", "draftkings", "fanduel", "big win",
                                 "high roller", "baccarat", "odds"])),
        .drugs: CategoryRules(
            strong: PhraseMatcher(["cocaine", "heroin", "meth", "crack cocaine", "lsd", "mdma", "ecstasy pills",
                                   "drug dealer", "getting high"]),
            weak: PhraseMatcher(["weed", "cannabis", "marijuana", "stoner", "stoned", "edibles", "vape",
                                 "vaping", "cigarette", "cigarettes", "shisha", "hookah", "drunk", "beer",
                                 "beers", "vodka", "whiskey", "whisky", "tequila", "alcohol", "cocktail", "cocktails",
                                 "wine", "wine tasting", "drinking game", "hangover", "bar crawl", "pub crawl",
                                 "brewery", "lager", "champagne", "420"])),
        .profanity: CategoryRules(
            strong: PhraseMatcher(["fuck", "fucking", "fucked", "motherfucker", "fck", "fuk", "shit", "bullshit",
                                   "bitch", "bitches", "cunt", "dick", "pussy", "asshole", "bastard", "nigga", "wtf", "stfu"]),
            weak: PhraseMatcher(["damn", "hell yeah", "crap", "pissed", "screw you", "omfg"])),
        .horror: CategoryRules(
            strong: PhraseMatcher(["horror", "jumpscare", "jump scare", "creepypasta", "exorcism", "possessed", "demonic"]),
            weak: PhraseMatcher(["scary", "haunted", "ghost", "ghosts", "demon", "demons", "paranormal", "terrifying",
                                 "nightmare", "slasher", "zombie", "zombies", "3am challenge", "at 3am", "skinwalker",
                                 "backrooms", "creepy", "killer clown", "five nights at freddy's", "fnaf", "huggy wuggy",
                                 "siren head", "smiling critters"])),
        .dating: CategoryRules(
            strong: PhraseMatcher(["tinder", "hinge date", "dating app", "hookup", "hook up", "love island"]),
            weak: PhraseMatcher(["dating", "first date", "blind date", "girlfriend", "boyfriend", "kissing",
                                 "flirting", "flirt", "rizz", "pickup lines", "pick up lines", "make out",
                                 "romance", "romantic", "valentine", "bae", "couple prank", "my gf", "my bf"])),
        .music: CategoryRules(
            strong: PhraseMatcher(["official music video", "music video", "official audio", "lyric video", "lyrics",
                                   "remix", "spotify", "vevo"]),
            weak: PhraseMatcher(["song", "songs", "album", "concert", "live performance", "cover song", "playlist",
                                 "rap", "dj", "edm", "kpop", "k-pop", "ft.",
                                 "feat.", "acoustic", "karaoke", "singing", "billboard", "top 40", "official video"])),
    ]

    /// Obfuscated swear words ("f*ck", "sh!t", "b1tch").
    private static let obfuscatedProfanity = try! NSRegularExpression(
        pattern: "(?<![\\p{L}\\p{N}])(f[\\*@#u_\\-\\.]{1,3}c?k|sh[\\*!1i]t|b[\\*!1i]tch|a[\\*s\\$]{2}hole)",
        options: [.caseInsensitive])

    /// These clean up the music rule: a nasheed or Qur'an recitation is not "music".
    private static let musicExempt = PhraseMatcher(["nasheed", "nasheeds", "quran", "qur'an", "recitation", "tilawat",
                                                    "tilawah", "adhan", "azan", "dua", "naat", "vocals only", "no music",
                                                    "without music", "voice only", "dhikr"])

    // MARK: News and gore

    /// Gore-seeking words: blocked as violence even from a news channel.
    static let goreSeeking = PhraseMatcher(["gore", "gory", "gruesome", "bestgore", "liveleak", "uncensored footage",
                                            "uncensored video", "uncensored clip", "real death", "real deaths",
                                            "death caught on camera", "deaths caught on camera", "dying on camera",
                                            "died on camera", "people dying", "death compilation", "execution video",
                                            "beheading video", "snuff", "graphic footage", "graphic video", "graphic clip",
                                            "graphic content", "graphic images", "graphic scenes", "graphic violence",
                                            "no blur", "unblurred", "dismembered", "decapitated", "decapitation"])
    /// "graphic" on its own counts as gore only next to violence or footage words ("graphic design" is fine).
    static let graphicWord = PhraseMatcher(["graphic"])
    static let footageWords = PhraseMatcher(["footage", "video", "clip", "clips", "warning", "content", "scenes",
                                             "uncensored", "fight", "attack", "shooting", "killed", "dead", "blood"])

    /// Well-known news channels (matched against the channel name).
    static let newsChannels = PhraseMatcher([
        "bbc news", "bbc world service", "bbc newsnight", "bbc news arabic", "bbc urdu", "sky news", "al jazeera english",
        "al jazeera", "aljazeera", "cnn", "cnn international", "reuters", "associated press", "ap archive", "the guardian",
        "guardian news", "channel 4 news", "itv news", "nbc news", "abc news", "abc news (australia)", "cbs news",
        "cbs evening news", "dw news", "dw", "france 24 english", "france 24", "trt world", "middle east eye", "pbs newshour",
        "lbc", "lbc news", "gb news", "times radio", "bloomberg", "bloomberg television", "bloomberg originals", "cna",
        "cna insider", "wion", "ndtv", "ndtv world", "msnbc", "fox news", "cnbc", "cnbc international", "euronews",
        "euronews english", "the telegraph", "the independent", "financial times", "the economist", "vice news",
        "wall street journal", "the wall street journal", "new york times", "the new york times", "washington post",
        "the washington post", "nbc nightly news", "good morning america", "60 minutes", "frontline pbs",
        "pbs news", "global news", "cbc news", "cbc news: the national", "ctv news", "rte news", "sbs news", "9 news australia",
        "7news australia", "trt", "anadolu", "dawn news", "geo news", "ary news", "the hindu", "india today", "aaj tak",
        "times of india", "hindustan times", "arab news", "al arabiya", "al arabiya english", "skynews",
        "sky news australia", "news18", "abc news in-depth", "trt world now", "5 news", "channel 5 news",
    ])
    /// News cues in a title or description.
    static let newsCues = PhraseMatcher(["breaking", "breaking news", "live:", "live updates", "live coverage", "news",
                                         "newsnight", "news at ten", "report", "reports", "reporting", "update", "updates",
                                         "explained", "analysis", "latest", "press conference", "killed in", "strike on",
                                         "strikes on", "ceasefire", "bulletin", "headlines", "newsroom", "correspondent",
                                         "eyewitness", "minister", "prime minister", "president", "government", "un says",
                                         "officials say", "police say", "investigation", "inquiry", "arrested", "charged with",
                                         "sentenced", "court hears", "on trial", "local news"])
    /// War / attack / crime words that make a news video distressing (warned, not hidden).
    static let distressing = PhraseMatcher(["war", "wars", "warzone", "war zone", "attack", "attacks", "attacked", "killed",
                                            "kills", "killing", "killings", "dead", "deaths", "death toll", "bomb", "bombs",
                                            "bombing", "bombings", "bombed", "airstrike", "airstrikes", "air strike",
                                            "air strikes", "strike on", "strikes on", "missile", "missiles", "drone strike",
                                            "shelling", "shot", "shooting", "shootings", "gunman", "gunmen", "gunfire",
                                            "stabbing", "stabbed", "massacre", "genocide", "invasion", "hostage",
                                            "hostages", "terror", "terrorist", "terrorism", "explosion", "blast",
                                            "casualties", "injured", "wounded", "injuries", "riot", "riots", "violence",
                                            "violent", "murder", "murdered", "conflict", "fighting", "battle", "troops",
                                            "army", "military", "assault", "raid", "crime", "abuse", "famine", "refugees"])

    static let newsReason = "Distressing news: may show violence or injuries"

    /// True when the channel is a known news outlet or the title/description reads like news.
    static func isNews(_ item: ClassifyItem) -> Bool {
        let channel = (item.channel ?? "").trimmingCharacters(in: .whitespaces)
        if !channel.isEmpty, newsChannels.contains(in: channel) { return true }
        let text = item.title + " \u{2022} " + String((item.description ?? "").prefix(300))
        return newsCues.contains(in: text)
    }

    /// The gore-seeking term in the title or channel name, if any.
    static func goreTerm(in head: String) -> String? {
        if let t = goreSeeking.firstMatch(in: head) { return t }
        if graphicWord.contains(in: head), footageWords.contains(in: head) || distressing.contains(in: head)
            || rules[.violence]?.weak.contains(in: head) == true { return "graphic" }
        return nil
    }

    // MARK: Verdict

    struct Verdict: Equatable, Sendable {
        var level: ShieldLevel
        /// A `ShieldCategory` raw value, or "news".
        var category: String?
        var term: String?
        var reason: String?

        static let allow = Verdict(level: .allow)
    }

    /// The three-level rules verdict: the first block wins, then the first warn, else allow.
    static func judge(_ item: ClassifyItem, categories: Set<ShieldCategory>) -> Verdict {
        let head = [item.title, item.channel ?? ""].joined(separator: " \u{2022} ")
        let description = String((item.description ?? "").prefix(600))
        let news = isNews(item)
        var warn: Verdict?
        // Gore-seeking titles are named as violence first, even when another category also matches ("graphic … 18+").
        if categories.contains(.violence), let t = goreTerm(in: head) { return block(.violence, t) }

        for category in ShieldCategory.allCases where categories.contains(category) {
            if category == .violence {
                guard let r = rules[.violence] else { continue }
                let hit = r.strong.firstMatch(in: head) ?? r.weak.firstMatch(in: head)
                    ?? (description.isEmpty ? nil : r.strong.firstMatch(in: description))
                if news {
                    if warn == nil, let t = hit ?? distressing.firstMatch(in: head) {
                        warn = Verdict(level: .warn, category: "news", term: t, reason: newsReason)
                    }
                    continue
                }
                if let hit { return block(.violence, hit) }
                continue
            }
            guard let hit = categoryHit(category, head: head, description: description) else { continue }
            // A scary word in a news title ("terrifying moment…") is a warning, not horror content.
            if category == .horror, news, rules[.horror]?.strong.contains(in: head) != true {
                if warn == nil { warn = Verdict(level: .warn, category: "news", term: hit, reason: newsReason) }
                continue
            }
            return block(category, hit)
        }
        return warn ?? .allow
    }

    private static func block(_ c: ShieldCategory, _ term: String) -> Verdict {
        Verdict(level: .block, category: c.rawValue, term: term, reason: Hit(category: c, term: term).reason)
    }

    private static func categoryHit(_ category: ShieldCategory, head: String, description: String) -> String? {
        guard let r = rules[category] else { return nil }
        if category == .music, musicExempt.contains(in: head) { return nil }
        if let t = r.strong.firstMatch(in: head) ?? r.weak.firstMatch(in: head) {
            if category == .gambling, isFalseGamblingHit(term: t, text: head) { return nil }
            return t
        }
        if category == .profanity, let t = obfuscated(in: head) { return t }
        if category != .music, !description.isEmpty, let t = r.strong.firstMatch(in: description) { return t }
        return nil
    }

    /// Rules only, blocks only (older callers). Returns the blocking hit, or nil for allow / warn.
    static func classify(_ item: ClassifyItem, categories: Set<ShieldCategory>) -> Hit? {
        let v = judge(item, categories: categories)
        guard v.level == .block, let c = v.category.flatMap(ShieldCategory.init(rawValue:)), let t = v.term else { return nil }
        return Hit(category: c, term: t)
    }

    private static func obfuscated(in text: String) -> String? {
        let ns = NSRange(text.startIndex..., in: text)
        guard let m = obfuscatedProfanity.firstMatch(in: text, range: ns), let r = Range(m.range, in: text) else { return nil }
        return String(text[r]).lowercased()
    }

    /// "bet" and "odds" are common in harmless titles ("I bet you can't…", "against all odds").
    private static func isFalseGamblingHit(term: String, text: String) -> Bool {
        let lower = text.lowercased()
        switch term {
        case "bet":
            return !(lower.contains("betting") || lower.contains("casino") || lower.contains("£") || lower.contains("$")
                     || lower.contains("won") || lower.contains("odds") || lower.contains("stake"))
        case "odds":
            return !(lower.contains("bet") || lower.contains("bookie") || lower.contains("bookmaker"))
        case "big win":
            return !(lower.contains("slot") || lower.contains("casino") || lower.contains("stake") || lower.contains("bet"))
        default:
            return false
        }
    }
}
