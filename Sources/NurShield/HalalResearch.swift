// Optional deep check for HalalChecker: web search + an LLM that weighs every piece of evidence.
// NurApp provides it (Parallel search + Claude); without it HalalChecker uses its rules only.
import Foundation
import NurCore

public struct HalalResearchInput: Sendable {
    public var name: String
    public var area: String?
    public var address: String?
    /// The page the user had open (platform / restaurant site) and its visible text, if any.
    public var pageURL: String?
    public var pageText: String?
    /// What the map + website rules found, and their level.
    public var ruleVerdict: HalalVerdict?
    public var foundOnMap: Bool
}

public protocol HalalResearching: Sendable {
    /// A verdict from the evidence plus a web search, or nil if research failed (rules are used instead).
    func research(_ input: HalalResearchInput) async -> HalalVerdict?
}

public final class HalalResearch: @unchecked Sendable {
    public static let shared = HalalResearch()
    private let lock = NSLock()
    private var _provider: HalalResearching?
    public var provider: HalalResearching? {
        get { lock.lock(); defer { lock.unlock() }; return _provider }
        set { lock.lock(); _provider = newValue; lock.unlock() }
    }
}
