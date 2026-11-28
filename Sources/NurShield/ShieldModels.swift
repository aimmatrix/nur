// Content shield: settings, block log and the JSON shapes of the local bridge.
import Foundation

/// The kinds of content a parent can switch on. Raw values are what the bridge and extension use.
public enum ShieldCategory: String, CaseIterable, Codable, Sendable, Identifiable, Comparable {
    case sexual        // sexual content / nudity
    case violence      // violence / gore
    case gambling
    case drugs         // drugs / alcohol / smoking
    case profanity
    case horror
    case dating
    case music         // off by default: a parent's choice

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .sexual: return "Sexual content / nudity"
        case .violence: return "Violence / gore"
        case .gambling: return "Gambling"
        case .drugs: return "Drugs / alcohol"
        case .profanity: return "Swearing"
        case .horror: return "Horror"
        case .dating: return "Dating / romance"
        case .music: return "Music"
        }
    }

    public var symbol: String {
        switch self {
        case .sexual: return "eye.slash"
        case .violence: return "bolt.trianglebadge.exclamationmark"
        case .gambling: return "suit.spade"
        case .drugs: return "wineglass"
        case .profanity: return "text.bubble"
        case .horror: return "theatermasks"
        case .dating: return "heart"
        case .music: return "music.note"
        }
    }

    public static let defaultOn: Set<ShieldCategory> = Set(allCases.filter { $0 != .music })

    public static func < (a: ShieldCategory, b: ShieldCategory) -> Bool {
        (allCases.firstIndex(of: a) ?? 0) < (allCases.firstIndex(of: b) ?? 0)
    }
}

/// What the shield does with one video: show it, show it behind a soft warning, or hide it.
public enum ShieldLevel: String, Codable, Sendable, Comparable {
    case allow, warn, block

    private var rank: Int { self == .allow ? 0 : self == .warn ? 1 : 2 }
    public static func < (a: ShieldLevel, b: ShieldLevel) -> Bool { a.rank < b.rank }
}

public struct ShieldSettings: Codable, Sendable, Equatable {
    public var enabled: Bool = true
    public var kidsMode: Bool = false
    public var categories: Set<ShieldCategory> = ShieldCategory.defaultOn
    public var blockedDomains: [String] = []
    public var allowedDomains: [String] = []
    public var allowedChannels: [String] = []

    public init() {}

    /// Changes whenever the classifier's answer could change (used as a cache key).
    var classifierSignature: String {
        (enabled ? "1" : "0") + categories.sorted().map(\.rawValue).joined(separator: ",")
            + "|" + allowedChannels.map { $0.lowercased() }.sorted().joined(separator: ",")
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        kidsMode = try c.decodeIfPresent(Bool.self, forKey: .kidsMode) ?? false
        categories = try c.decodeIfPresent(Set<ShieldCategory>.self, forKey: .categories) ?? ShieldCategory.defaultOn
        blockedDomains = try c.decodeIfPresent([String].self, forKey: .blockedDomains) ?? []
        allowedDomains = try c.decodeIfPresent([String].self, forKey: .allowedDomains) ?? []
        allowedChannels = try c.decodeIfPresent([String].self, forKey: .allowedChannels) ?? []
    }
}

public struct ShieldBlockEntry: Codable, Sendable, Identifiable, Hashable {
    public enum Kind: String, Codable, Sendable {
        case blockedVideo = "blocked_video"
        case blockedSite = "blocked_site"
        case warnedVideo = "warned_video"
    }
    public var id: UUID
    public var date: Date
    public var kind: Kind
    public var url: String?
    public var title: String?
    public var reason: String
    /// "watch", "feed", "shorts", "site" or "demo".
    public var location: String?
    /// Who saw it: "screen" (Nur's built-in screen shield) or nil (the browser extension).
    public var source: String?

    public init(id: UUID = UUID(), date: Date = Date(), kind: Kind, url: String?, title: String?, reason: String,
                location: String? = nil, source: String? = nil) {
        self.id = id; self.date = date; self.kind = kind; self.url = url
        self.title = title; self.reason = reason; self.location = location; self.source = source
    }
}

// MARK: - Bridge JSON

public struct BridgeConfig: Codable, Sendable, Equatable {
    public var app: String = "Nur"
    public var version: Int = 1
    public var enabled: Bool
    public var kidsMode: Bool
    public var categories: [String]
    public var blockedDomains: [String]
    public var allowlist: [String]
    public var allowedChannels: [String]

    init(settings: ShieldSettings, kidsMode: Bool) {
        enabled = settings.enabled
        self.kidsMode = kidsMode
        categories = settings.categories.sorted().map(\.rawValue)
        blockedDomains = settings.blockedDomains
        allowlist = settings.allowedDomains
        allowedChannels = settings.allowedChannels
    }
}

public struct ClassifyItem: Codable, Sendable, Hashable {
    public var id: String
    public var title: String
    public var channel: String?
    public var description: String?
    public init(id: String, title: String, channel: String? = nil, description: String? = nil) {
        self.id = id; self.title = title; self.channel = channel; self.description = description
    }
}

public struct ClassifyRequest: Codable, Sendable {
    public var items: [ClassifyItem]
}

public struct ClassifyResult: Codable, Sendable, Hashable {
    public var id: String
    /// Kept for older extensions: true means "hide it". A warn is `false` (or `true` in kids mode).
    public var block: Bool
    public var reason: String?
    /// A `ShieldCategory` raw value, or "news" for a distressing-news warning.
    public var category: String?
    public var level: ShieldLevel

    public init(id: String, block: Bool, reason: String? = nil, category: String? = nil, level: ShieldLevel? = nil) {
        self.id = id; self.block = block; self.reason = reason; self.category = category
        self.level = level ?? (block ? .block : .allow)
    }

    public init(id: String, level: ShieldLevel, reason: String? = nil, category: String? = nil) {
        self.init(id: id, block: level == .block, reason: reason, category: category, level: level)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        block = try c.decodeIfPresent(Bool.self, forKey: .block) ?? false
        reason = try c.decodeIfPresent(String.self, forKey: .reason)
        category = try c.decodeIfPresent(String.self, forKey: .category)
        level = try c.decodeIfPresent(ShieldLevel.self, forKey: .level) ?? (block ? .block : .allow)
    }

    /// Kids mode: a warning behaves like a block (no "Watch anyway"), so `block` turns true. `level` stays "warn".
    func applying(kidsMode: Bool) -> ClassifyResult {
        var r = self
        r.block = level == .block || (kidsMode && level == .warn)
        return r
    }
}

public struct ClassifyResponse: Codable, Sendable {
    public var results: [ClassifyResult]
}

public struct BridgeEvent: Codable, Sendable {
    public var type: String          // "blocked_video" | "blocked_site" | "warned_video"
    public var url: String?
    public var title: String?
    public var reason: String?
    public var location: String?     // optional: "watch" | "feed" | "shorts" | "site"
    public var source: String? = nil  // "screen" for Nur's screen shield; the extension leaves it out

    static let types: Set<String> = ["blocked_video", "blocked_site", "warned_video"]
}

enum ShieldDomain {
    /// "https://www.Example.com/path" -> "example.com". Returns nil if it does not look like a domain.
    static func normalize(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
        if let i = s.firstIndex(where: { "/?#".contains($0) }) { s = String(s[..<i]) }
        if let at = s.lastIndex(of: "@") { s = String(s[s.index(after: at)...]) }
        if let colon = s.firstIndex(of: ":") { s = String(s[..<colon]) }
        if s.hasPrefix("*.") { s.removeFirst(2) }
        if s.hasPrefix("www.") { s.removeFirst(4) }
        while s.hasSuffix(".") { s.removeLast() }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        guard s.contains("."), !s.hasPrefix("."), !s.contains(".."), s.count <= 253,
              s.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return s
    }
}
