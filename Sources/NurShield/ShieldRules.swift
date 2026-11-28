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
            strong: PhraseMatcher(["porn", "porno", "pornhub", "xxx", "nsfw", "onlyfans", "nude", "nudes", "nudity",
                                   "naked", "hentai", "sex scene", "sex tape", "stripper", "striptease", "erotic", "18+"]),
            weak: PhraseMatcher(["sexy", "sex", "hot girls", "hot girl", "bikini", "lingerie", "twerk", "twerking",
                                 "thirst trap", "seductive", "booty", "strip club", "playboy", "adult only", "onlyfan",
                                 "try on haul", "sensual", "kissing scene", "bed scene", "uncensored", "body count"])),
        .violence: CategoryRules(
            strong: PhraseMatcher(["gore", "beheading", "beheaded", "graphic violence", "massacre", "execution video",
                                   "dead body", "dead bodies", "torture", "snuff"]),
            weak: PhraseMatcher(["murder", "murdered", "brutal", "bloody", "street fight", "fight compilation",
                                 "knockout compilation", "stabbing", "stabbed", "shot dead", "gunfight",
                                 "mass shooting", "killed on camera", "brutally", "school shooting", "serial killer",
                                 "true crime", "war footage", "combat footage", "gang fight", "hood fight"])),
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

    /// Classifies one item with rules only. Returns the first hit among `categories`, or nil.
    static func classify(_ item: ClassifyItem, categories: Set<ShieldCategory>) -> Hit? {
        let head = [item.title, item.channel ?? ""].joined(separator: " \u{2022} ")
        let description = String((item.description ?? "").prefix(600))

        for category in ShieldCategory.allCases where categories.contains(category) {
            guard let r = rules[category] else { continue }
            if category == .music, musicExempt.contains(in: head) { continue }
            if let t = r.strong.firstMatch(in: head) ?? r.weak.firstMatch(in: head) {
                if category == .gambling, isFalseGamblingHit(term: t, text: head) { continue }
                return Hit(category: category, term: t)
            }
            if category == .profanity, let t = obfuscated(in: head) { return Hit(category: .profanity, term: t) }
            if !description.isEmpty, let t = r.strong.firstMatch(in: description) {
                if category == .music { continue }   // descriptions credit music too often
                return Hit(category: category, term: t)
            }
        }
        return nil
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
