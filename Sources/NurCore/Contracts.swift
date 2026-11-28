// Shared contracts between every Nur module. Do not change these signatures without
// writing the change in ARCHITECTURE.md under "Contract changes" first; other agents
// compile against them in parallel. Adding NEW types in your own module is always fine.
import Foundation
import SwiftUI

// MARK: - Cat

/// Everything Nur can be doing. Drawn by NurCat. `idle` is NOT static: the cat runs its own
/// idle life (sleeping, grooming, playing…) whenever the mood is `.idle`.
public enum NurMood: String, CaseIterable, Codable, Sendable {
    case idle          // autonomous idle life (see NurCat)
    case waking        // hover over the notch: stretch + yawn, then looks at you
    case listening
    case thinking
    case talking
    case purring       // being petted (dhikr counter)
    case prayerSoon
    case prayer        // on its prayer mat during the lock
    case prayed        // celebration after salah
    case excused       // calm nod, no guilt
    case sleepy
    case covering      // paws over eyes: blocked content
    case hiss          // swats a bad video away
    case halal
    case unsure
    case notHalal
}

public enum NurOutfit: String, CaseIterable, Codable, Sendable {
    case none, kufi, lantern
}

public struct NurAppearance: Equatable, Codable, Sendable {
    public var fur: String        // hex, e.g. "#F7F0E3"
    public var kitten: Bool       // kids mode
    public var night: Bool        // after Isha: dim + glowing eyes
    public var outfit: NurOutfit

    public init(fur: String = "#F7F0E3", kitten: Bool = false, night: Bool = false, outfit: NurOutfit = .none) {
        self.fur = fur
        self.kitten = kitten
        self.night = night
        self.outfit = outfit
    }

    public static let `default` = NurAppearance()
}

// MARK: - Island

public enum IslandState: String, Codable, Sendable {
    case rest       // notch-sized, cat peeks out
    case peek       // hover: widened, next prayer + quick actions
    case expanded   // chat panel
}

/// Global, observable app state. Any module may set `mood` / call `flash`.
@MainActor
public final class NurBus: ObservableObject {
    public static let shared = NurBus()

    @Published public var mood: NurMood = .idle
    @Published public var island: IslandState = .rest
    @Published public var appearance: NurAppearance = .default
    @Published public var kidsMode: Bool = false
    /// Short text shown next to the cat in the resting island, e.g. "Asr 42m".
    @Published public var restingTicker: String = ""

    private var flashTask: Task<Void, Never>?

    public init() {}

    /// Show a mood for a while, then return to `.idle`.
    public func flash(_ mood: NurMood, seconds: Double = 2.5) {
        flashTask?.cancel()
        self.mood = mood
        flashTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.mood = .idle
        }
    }
}

// MARK: - Agent tools

/// A tool the LLM agent can call. NurSalah and NurShield each expose some; NurApp registers them.
public protocol NurAgentTool: Sendable {
    var name: String { get }
    var description: String { get }
    /// JSON Schema object for the tool input, as a JSON string.
    var inputSchemaJSON: String { get }
    /// Runs the tool. `input` is the JSON object the model sent, as a JSON string.
    /// Returns a JSON string (or plain text) for the model.
    func run(inputJSON: String) async throws -> String
}

// MARK: - Shared LLM access

/// One-shot LLM completion. NurApp implements it (Claude API, or an offline mock when there
/// is no key) and registers it here; NurShield / NurSalah use it if present and fall back to
/// rules when it is nil.
public protocol NurLLM: Sendable {
    func complete(system: String, prompt: String, maxTokens: Int) async throws -> String
}

public final class NurLLMRegistry: @unchecked Sendable {
    public static let shared = NurLLMRegistry()
    private let lock = NSLock()
    private var _llm: NurLLM?
    public var llm: NurLLM? {
        get { lock.lock(); defer { lock.unlock() }; return _llm }
        set { lock.lock(); _llm = newValue; lock.unlock() }
    }
    public init() {}
}

// MARK: - Cat view injection

/// Modules that cannot depend on NurCat (NurSalah, NurShield) draw the cat through this.
/// NurApp sets it at launch: `NurCatProvider.shared.make = { mood, size in AnyView(NurCatView(mood: mood, size: size)) }`.
@MainActor
public final class NurCatProvider {
    public static let shared = NurCatProvider()
    public var make: ((NurMood, CGFloat) -> AnyView)?
    public init() {}
    public func view(_ mood: NurMood, size: CGFloat) -> AnyView {
        if let make { return make(mood, size) }
        return AnyView(Circle().fill(NurTheme.gold.opacity(0.6)).frame(width: size, height: size))
    }
}

// MARK: - Cards the chat can render

/// Rich results tools can hand back to the chat UI besides text for the model.
public enum NurCard: Sendable {
    case source(title: String, reference: String, text: String, url: URL?)
    case halal(HalalVerdict)
    case prayerTimes([PrayerSlot])
    /// Nearby places (e.g. masjids) with a map and directions. `origin` is where the user is.
    case places(title: String, origin: NearbyPlace.Coordinate, [NearbyPlace])
}

public struct NearbyPlace: Codable, Sendable, Hashable, Identifiable {
    public struct Coordinate: Codable, Sendable, Hashable {
        public var latitude: Double
        public var longitude: Double
        public init(latitude: Double, longitude: Double) { self.latitude = latitude; self.longitude = longitude }
    }
    public var id: String { "\(name)|\(coordinate.latitude)|\(coordinate.longitude)" }
    public var name: String
    public var address: String?
    public var coordinate: Coordinate
    public var distanceMeters: Double
    public var phone: String?
    public var url: URL?
    public init(name: String, address: String?, coordinate: Coordinate, distanceMeters: Double, phone: String? = nil, url: URL? = nil) {
        self.name = name; self.address = address; self.coordinate = coordinate
        self.distanceMeters = distanceMeters; self.phone = phone; self.url = url
    }
    /// About 80 m a minute on foot.
    public var walkingMinutes: Int { max(1, Int((distanceMeters / 80).rounded())) }
}

public struct PrayerSlot: Codable, Sendable, Hashable {
    public var name: String      // "Fajr", "Sunrise", "Dhuhr", "Asr", "Maghrib", "Isha"
    public var time: Date
    public init(name: String, time: Date) { self.name = name; self.time = time }
}

public struct HalalVerdict: Codable, Sendable, Hashable {
    public enum Level: String, Codable, Sendable {
        case certified     // on a certifier list (HMC, HFA...) or strong evidence
        case claimsHalal   // says halal, no certificate found
        case notHalal      // pork / alcohol / clear evidence
        case unknown
    }
    public struct Evidence: Codable, Sendable, Hashable {
        public var source: String
        public var detail: String
        public var url: URL?
        public init(source: String, detail: String, url: URL? = nil) { self.source = source; self.detail = detail; self.url = url }
    }
    public var placeName: String
    public var address: String?
    public var level: Level
    public var summary: String
    public var evidence: [Evidence]
    public var questionsToAsk: [String]
    /// Only some of the food is halal (halal options, halal on request), or pork is served on site.
    /// Optional so older encoded verdicts still decode; read it through `isPartial`.
    public var partial: Bool?
    public var isPartial: Bool { partial ?? false }
    public init(placeName: String, address: String? = nil, level: Level, summary: String, evidence: [Evidence], questionsToAsk: [String],
                partial: Bool = false) {
        self.placeName = placeName; self.address = address; self.level = level
        self.summary = summary; self.evidence = evidence; self.questionsToAsk = questionsToAsk
        self.partial = partial ? true : nil
    }
}

/// Tools can post cards for the chat to show alongside the model's answer.
@MainActor
public final class NurCardSink: ObservableObject {
    public static let shared = NurCardSink()
    @Published public private(set) var pending: [NurCardBox] = []
    public init() {}
    public func post(_ card: NurCard) { pending.append(NurCardBox(card: card)) }
    public func drain() -> [NurCardBox] { defer { pending.removeAll() }; return pending }
}

public struct NurCardBox: Identifiable, Sendable {
    public let id: UUID
    public let card: NurCard
    public init(card: NurCard, id: UUID = UUID()) { self.id = id; self.card = card }
}

// MARK: - Theme

public enum NurTheme {
    public static let gold = Color(red: 0.949, green: 0.714, blue: 0.251)      // #F2B640
    public static let cream = Color(red: 0.969, green: 0.941, blue: 0.890)     // #F7F0E3
    public static let ink = Color(red: 0.165, green: 0.137, blue: 0.125)       // #2A2320
    public static let notch = Color(red: 0.055, green: 0.051, blue: 0.071)     // #0E0D12
    public static let card = Color(red: 0.090, green: 0.082, blue: 0.110)      // #17151C
    public static let line = Color(red: 0.227, green: 0.208, blue: 0.259)      // #3A3542
    public static let muted = Color(red: 0.725, green: 0.698, blue: 0.651)     // #B9B2A6
    public static let prayerGreen = Color(red: 0.184, green: 0.420, blue: 0.341) // #2F6B57
}
