import XCTest
import NurCore
@testable import NurShield

final class ShieldRulesTests: XCTestCase {
    private let all = ShieldCategory.defaultOn

    private func hit(_ title: String, channel: String? = nil, desc: String? = nil,
                     _ cats: Set<ShieldCategory>? = nil) -> ShieldCategory? {
        ShieldRules.classify(ClassifyItem(id: "x", title: title, channel: channel, description: desc), categories: cats ?? all)?.category
    }

    func testBlocksEachCategory() {
        XCTAssertEqual(hit("Hot girls bikini try on haul"), .sexual)
        XCTAssertEqual(hit("Brutal street fight compilation"), .violence)
        XCTAssertEqual(hit("I spent $10,000 at the CASINO"), .gambling)
        XCTAssertEqual(hit("Trying every beer in Germany"), .drugs)
        XCTAssertEqual(hit("this game is f*cking hard"), .profanity)
        XCTAssertEqual(hit("Scariest jumpscare compilation"), .horror)
        XCTAssertEqual(hit("Asking strangers about their first date"), .dating)
        XCTAssertEqual(hit("Taylor Swift - Anti-Hero (Official Music Video)", cats: [.music]), .music)
    }

    private func hit(_ title: String, cats: Set<ShieldCategory>) -> ShieldCategory? { hit(title, nil, cats) }
    private func hit(_ title: String, _ channel: String?, _ cats: Set<ShieldCategory>) -> ShieldCategory? {
        ShieldRules.classify(ClassifyItem(id: "x", title: title, channel: channel), categories: cats)?.category
    }

    func testCleanTitlesPass() {
        XCTAssertNil(hit("Learn the 99 names of Allah for kids"))
        XCTAssertNil(hit("Minecraft: building a skill tree"))          // "kill" inside "skill"
        XCTAssertNil(hit("How to make the perfect hamburger"))
        XCTAssertNil(hit("I bet you can't solve this puzzle"))          // harmless "bet"
        XCTAssertNil(hit("Against all odds: the story of a marathon"))
        XCTAssertNil(hit("Essex vs Sussex cricket highlights"))         // no bare "sex" inside words
        XCTAssertNil(hit("Candy Crush level 500"))
    }

    func testMusicIsOffByDefaultAndNasheedsAreExempt() {
        XCTAssertFalse(ShieldCategory.defaultOn.contains(.music))
        XCTAssertNil(hit("Drake - God's Plan (Official Music Video)"))   // music off
        XCTAssertNil(hit("Beautiful nasheed - no music (vocals only) lyrics", cats: [.music]))
        XCTAssertNil(hit("Surah Rahman recitation", cats: [.music]))
    }

    func testDisabledCategoryIsIgnored() {
        XCTAssertNil(hit("Online casino big win", cats: [.violence]))
    }

    func testDescriptionOnlyUsesStrongTerms() {
        XCTAssertNil(hit("My day vlog", channel: nil, desc: "we went to a bar and had a beer"))
        XCTAssertEqual(hit("My day vlog", channel: nil, desc: "link to my onlyfans in bio"), .sexual)
    }

    func testClassifierUsesRulesCacheAndAllowlist() async {
        let classifier = ShieldClassifier(llm: { nil })
        var settings = ShieldSettings()
        settings.allowedChannels = ["Safe Kids TV"]
        let items = [
            ClassifyItem(id: "a", title: "Insane online casino jackpot"),
            ClassifyItem(id: "b", title: "Learning Arabic letters"),
            ClassifyItem(id: "c", title: "Gore warning", channel: "safe kids tv"),
        ]
        let r = await classifier.classify(items, settings: settings)
        XCTAssertEqual(r.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(r.map(\.block), [true, false, false])
        XCTAssertEqual(r[0].category, "gambling")
        XCTAssertNotNil(r[0].reason)

        settings.enabled = false
        let off = await classifier.classify(items, settings: settings)
        XCTAssertTrue(off.allSatisfy { !$0.block })
    }

    func testClassifierAsksLLMForWhatRulesMiss() async {
        struct FakeLLM: NurLLM {
            func complete(system: String, prompt: String, maxTokens: Int) async throws -> String {
                #"Sure: [{"id":"b","block":true,"category":"horror","reason":"creepy"},{"id":"c","block":true,"category":"music","reason":"song"}]"#
            }
        }
        let classifier = ShieldClassifier(llm: { FakeLLM() })
        let items = [ClassifyItem(id: "a", title: "Casino night"), ClassifyItem(id: "b", title: "Something unsettling"),
                     ClassifyItem(id: "c", title: "Untitled")]
        let r = await classifier.classify(items, settings: ShieldSettings())
        XCTAssertEqual(r.map(\.block), [true, true, false])   // music is not enabled, so "c" stays visible
        XCTAssertEqual(r[1].category, "horror")
    }

    func testDomainNormalize() {
        XCTAssertEqual(ShieldDomain.normalize("https://www.Example.com/path?q=1"), "example.com")
        XCTAssertEqual(ShieldDomain.normalize("sub.site.co.uk:8080"), "sub.site.co.uk")
        XCTAssertEqual(ShieldDomain.normalize("*.bet365.com"), "bet365.com")
        XCTAssertNil(ShieldDomain.normalize("not a domain"))
        XCTAssertNil(ShieldDomain.normalize("localhost"))
    }
}

final class ShieldBridgeTests: XCTestCase {
    private func request(_ method: String, _ path: String, body: String = "", origin: String? = nil) -> HTTPRequest {
        var headers = ["content-type": "application/json"]
        if let origin { headers["origin"] = origin }
        return HTTPRequest(method: method, path: path, headers: headers, body: Data(body.utf8))
    }

    private func json(_ r: HTTPResponse) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: r.body)) as? [String: Any] ?? [:]
    }

    func testParsesRequestsIncrementally() {
        let body = #"{"items":[{"id":"1","title":"hi"}]}"#
        let raw = "POST /classify?x=1 HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
        let data = Data(raw.utf8)
        XCTAssertEqual(HTTPRequest.parse(data.prefix(20)), .incomplete)
        XCTAssertEqual(HTTPRequest.parse(data.prefix(data.count - 3)), .incomplete)
        guard case .complete(let req, let consumed) = HTTPRequest.parse(data) else { return XCTFail("not parsed") }
        XCTAssertEqual(req.method, "POST")
        XCTAssertEqual(req.path, "/classify")
        XCTAssertEqual(req.headers["content-type"], "application/json")
        XCTAssertEqual(String(data: req.body, encoding: .utf8), body)
        XCTAssertEqual(consumed, data.count)
        if case .invalid = HTTPRequest.parse(Data("POST / HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n".utf8)) {} else { XCTFail("should reject") }
    }

    func testResponseSerialization() {
        let r = HTTPResponse.json(["ok": true])
        let s = String(data: r.serialized(origin: "chrome-extension://abc"), encoding: .utf8)!
        XCTAssertTrue(s.hasPrefix("HTTP/1.1 200 OK\r\n"))
        XCTAssertTrue(s.contains("Content-Type: application/json"))
        XCTAssertTrue(s.contains("Access-Control-Allow-Origin: chrome-extension://abc"))
        XCTAssertTrue(s.contains("Content-Length: \(r.body.count)"))
        XCTAssertTrue(s.hasSuffix("\r\n\r\n{\"ok\":true}"))
    }

    func testConfigEncodingUsesBridgeKeys() throws {
        var s = ShieldSettings()
        s.categories = [.gambling, .sexual]
        s.blockedDomains = ["example.com"]
        s.allowedDomains = ["school.org"]
        let data = try JSONEncoder().encode(BridgeConfig(settings: s, kidsMode: true))
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(obj["enabled"] as? Bool, true)
        XCTAssertEqual(obj["kidsMode"] as? Bool, true)
        XCTAssertEqual(obj["categories"] as? [String], ["sexual", "gambling"])
        XCTAssertEqual(obj["blockedDomains"] as? [String], ["example.com"])
        XCTAssertEqual(obj["allowlist"] as? [String], ["school.org"])
    }

    final class EventBox: @unchecked Sendable { var events: [BridgeEvent] = [] }

    private func router(_ box: EventBox) -> ShieldRouter {
        let classifier = ShieldClassifier(llm: { nil })
        return ShieldRouter(
            health: { BridgeHealth(ok: true, app: "Nur", version: 1, shieldEnabled: true) },
            config: { BridgeConfig(settings: ShieldSettings(), kidsMode: false) },
            classify: { await classifier.classify($0, settings: ShieldSettings()) },
            event: { box.events.append($0) })
    }

    func testRoutes() async {
        let box = EventBox()
        let r = router(box)

        let health = await r.handle(request("GET", "/health"))
        XCTAssertEqual(health.status, 200)
        XCTAssertEqual(json(health)["ok"] as? Bool, true)

        let config = await r.handle(request("GET", "/config", origin: "chrome-extension://abcdef"))
        XCTAssertEqual(config.status, 200)
        XCTAssertNotNil(json(config)["categories"])

        let classify = await r.handle(request("POST", "/classify", body: #"{"items":[{"id":"v1","title":"Roulette strategy that always wins","channel":"x"},{"id":"v2","title":"Wudu for kids"}]}"#))
        XCTAssertEqual(classify.status, 200)
        let results = json(classify)["results"] as? [[String: Any]]
        XCTAssertEqual(results?.count, 2)
        XCTAssertEqual(results?[0]["id"] as? String, "v1")
        XCTAssertEqual(results?[0]["block"] as? Bool, true)
        XCTAssertNotNil(results?[0]["reason"] as? String)
        XCTAssertEqual(results?[1]["block"] as? Bool, false)

        let ev = await r.handle(request("POST", "/event", body: #"{"type":"blocked_site","url":"https://bad.example","title":"bad","reason":"Gambling"}"#))
        XCTAssertEqual(ev.status, 200)
        XCTAssertEqual(box.events.first?.type, "blocked_site")

        let badEvent = await r.handle(request("POST", "/event", body: #"{"type":"party"}"#))
        XCTAssertEqual(badEvent.status, 400)
        let badBody = await r.handle(request("POST", "/classify", body: "nope"))
        XCTAssertEqual(badBody.status, 400)
        let missing = await r.handle(request("GET", "/nope"))
        XCTAssertEqual(missing.status, 404)
        let wrongMethod = await r.handle(request("GET", "/classify"))
        XCTAssertEqual(wrongMethod.status, 405)
        let preflight = await r.handle(request("OPTIONS", "/classify", origin: "chrome-extension://abc"))
        XCTAssertEqual(preflight.status, 204)
    }

    func testWebPagesCannotUseTheBridge() async {
        let box = EventBox()
        let r = router(box)
        let resp = await r.handle(request("POST", "/event", body: #"{"type":"blocked_video"}"#, origin: "https://evil.example"))
        XCTAssertEqual(resp.status, 403)
        XCTAssertTrue(box.events.isEmpty)
    }

    @MainActor
    func testControllerLogsEventsAndPersists() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nur-shield-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let bus = NurBus()
        let c = ShieldController(store: ShieldStore(directory: dir), classifier: ShieldClassifier(llm: { nil }), bus: bus)
        c.simulateBlock()
        XCTAssertEqual(c.log.count, 1)
        XCTAssertEqual(c.log.first?.kind, .blockedVideo)
        XCTAssertEqual(bus.mood, .covering)
        XCTAssertEqual(c.blockDomain("https://www.Bad-Site.com/x"), "bad-site.com")
        c.setCategory(.music, on: true)

        let reloaded = ShieldController(store: ShieldStore(directory: dir), classifier: ShieldClassifier(llm: { nil }), bus: NurBus())
        XCTAssertEqual(reloaded.log.count, 1)
        XCTAssertEqual(reloaded.settings.blockedDomains, ["bad-site.com"])
        XCTAssertTrue(reloaded.settings.categories.contains(.music))
    }

    func testToolsAreExposed() async {
        let names = await MainActor.run { ShieldController.shared.tools.map(\.name) }
        XCTAssertEqual(Set(names), ["check_restaurant_halal", "check_ingredients", "shield_status", "shield_block_domain"])
        for t in await MainActor.run(body: { ShieldController.shared.tools }) {
            XCTAssertNoThrow(try JSONSerialization.jsonObject(with: Data(t.inputSchemaJSON.utf8)), t.name)
        }
    }
}
