import XCTest
import NurCore
@testable import NurShield
@testable import NurApp

final class HalalLiveEvalTmp: XCTestCase {
    func testLive() async throws {
        guard ProcessInfo.processInfo.environment["NUR_LIVE_EVAL"] != nil else { throw XCTSkip("live only") }
        let key = try XCTUnwrap(LocalSecrets.get("anthropic"))
        let cases = ["Tayyabs, Whitechapel", "Lahore Kebab House, Whitechapel", "Dishoom Shoreditch",
                     "Hawksmoor Spitalfields", "Shake Shack Covent Garden", "Gaucho Piccadilly"]
        for q in cases {
            HalalResearch.shared.provider = nil
            let rules = await HalalChecker.shared.check(q, latitude: 51.515, longitude: -0.072)
            HalalResearch.shared.provider = HalalResearcher(anthropicKey: key, model: "claude-opus-5-5", parallelKey: LocalSecrets.get("parallel"))
            let t0 = Date()
            let v = await HalalChecker.shared.check(q, latitude: 51.515, longitude: -0.072)
            print("=== \(q)\n  rules: \(rules.level.rawValue)\n  research: \(v.level.rawValue) in \(Int(Date().timeIntervalSince(t0)))s\n  \(v.summary)")
            for e in v.evidence { print("   - [\(e.source)] \(e.detail) \(e.url?.absoluteString ?? "")") }
        }
    }
}
