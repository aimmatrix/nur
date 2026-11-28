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

    // MARK: Three levels: news vs violence vs gore vs explicit

    private func judge(_ title: String, channel: String? = nil, desc: String? = nil,
                       _ cats: Set<ShieldCategory>? = nil) -> ShieldRules.Verdict {
        ShieldRules.judge(ClassifyItem(id: "x", title: title, channel: channel, description: desc), categories: cats ?? all)
    }

    /// The same cases run against extension/rules.js (extension/tools/test_rules.mjs), so both rule sets stay in sync.
    func testSharedRuleCases() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("extension/tools/rule_cases.json")
        struct Case: Decodable { let title: String; let channel: String?; let categories: [String]?; let level: String; let category: String? }
        struct File: Decodable { let cases: [Case] }
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        XCTAssertGreaterThan(file.cases.count, 20)
        for c in file.cases {
            let cats = c.categories.map { Set($0.compactMap(ShieldCategory.init(rawValue:))) } ?? all
            let v = judge(c.title, channel: c.channel?.isEmpty == true ? nil : c.channel, cats)
            XCTAssertEqual(v.level.rawValue, c.level, "\(c.title) [\(c.channel ?? "")] -> \(v)")
            if let cat = c.category { XCTAssertEqual(v.category, cat, c.title) }
        }
    }

    func testNewsIsAWarningNotViolence() {
        let v = judge("Israel-Gaza war: what we know so far", channel: "BBC News")
        XCTAssertEqual(v.level, .warn)
        XCTAssertEqual(v.category, "news")
        XCTAssertEqual(v.reason, "Distressing news: may show violence or injuries")
        XCTAssertEqual(judge("Stabbing in Leeds: police appeal", channel: "ITV News").level, .warn)
        XCTAssertEqual(judge("Stabbing compilation caught on camera").level, .block)     // not news
        XCTAssertEqual(judge("War in Sudan", channel: "Middle East Eye").level, .warn)
        XCTAssertEqual(judge("Weekend weather", channel: "BBC News").level, .allow)     // news, nothing distressing
        // A disabled violence category means no news warnings either.
        XCTAssertEqual(judge("War in Sudan", channel: "Middle East Eye", [.gambling]).level, .allow)
    }

    func testGoreIsBlockedEvenFromNews() {
        XCTAssertEqual(judge("GRAPHIC: uncensored footage of the attack", channel: "Sky News").level, .block)
        XCTAssertEqual(judge("Real death caught on camera", channel: "CNN").category, "violence")
        XCTAssertEqual(judge("Graphic design tutorial").level, .allow)
        XCTAssertEqual(judge("Graphic novel review: Maus").level, .allow)
    }

    func testExplicitIsBlockedEvenFromNews() {
        XCTAssertEqual(judge("Nude protest outside the embassy", channel: "Reuters").category, "sexual")
        XCTAssertEqual(judge("Breaking: sex tape leaked", channel: "").category, "sexual")
        XCTAssertEqual(judge("Topless beach vlog").category, "sexual")
        XCTAssertEqual(judge("Essex vs Sussex cricket highlights").level, .allow)
        XCTAssertEqual(judge("Sussex sexton history").level, .allow)                    // whole words only
    }

    func testKidsModeTurnsWarningsIntoBlocks() async {
        let classifier = ShieldClassifier(llm: { nil })
        let items = [ClassifyItem(id: "n", title: "Missile strike on Kyiv kills 12", channel: "Sky News"),
                     ClassifyItem(id: "g", title: "Casino slots big win"),
                     ClassifyItem(id: "q", title: "Surah Al-Kahf recitation")]
        var settings = ShieldSettings()
        let normal = await classifier.classify(items, settings: settings)
        XCTAssertEqual(normal.map(\.level), [.warn, .block, .allow])
        XCTAssertEqual(normal.map(\.block), [false, true, false])     // older extensions show a warned item
        XCTAssertEqual(normal[0].category, "news")
        settings.kidsMode = true
        let kids = await classifier.classify(items, settings: settings)
        XCTAssertEqual(kids.map(\.level), [.warn, .block, .allow])
        XCTAssertEqual(kids.map(\.block), [true, true, false])
    }

    func testLLMOutputParsing() {
        let items = [ClassifyItem(id: "1", title: "Ukraine frontline report", channel: "BBC News"),
                     ClassifyItem(id: "2", title: "Something unsettling"),
                     ClassifyItem(id: "3", title: "Clip"),
                     ClassifyItem(id: "4", title: "A quiet walk"),
                     ClassifyItem(id: "5", title: "Old format"),
                     ClassifyItem(id: "6", title: "Frontline clip", channel: "Sky News"),
                     ClassifyItem(id: "7", title: "Graphic frontline footage", channel: "Sky News")]
        let text = #"""
        Here you go:
        [{"id":"1","level":"warn","category":"news","reason":"war report"},
         {"id":"2","level":"block","category":"horror","reason":"creepy"},
         {"id":"3","level":"block","category":"music","reason":"song"},
         {"id":"4","level":"allow","category":null,"reason":"fine"},
         {"id":"5","block":true,"category":"gambling","reason":"betting"},
         {"id":"6","level":"block","category":"violence","reason":"combat"},
         {"id":"7","level":"BLOCK","category":"violence","reason":"gore"},
         {"id":"zz","level":"block","category":"sexual"}]
        """#
        let r = Dictionary(uniqueKeysWithValues: ShieldClassifier.parseLLM(text, allowed: all, items: items).map { ($0.id, $0) })
        XCTAssertEqual(r.count, 7)                       // unknown id dropped
        XCTAssertEqual(r["1"]?.level, .warn); XCTAssertEqual(r["1"]?.category, "news")
        XCTAssertEqual(r["2"]?.level, .block); XCTAssertEqual(r["2"]?.category, "horror")
        XCTAssertEqual(r["3"]?.level, .allow)            // music not enabled
        XCTAssertEqual(r["4"]?.level, .allow)
        XCTAssertEqual(r["5"]?.level, .block)            // older {"block":true} format still works
        XCTAssertEqual(r["6"]?.level, .warn)             // news is never blocked as violence…
        XCTAssertEqual(r["7"]?.level, .block)            // …unless it is gore-seeking
        XCTAssertTrue(ShieldClassifier.parseLLM("no json here", allowed: all, items: items).isEmpty)
        XCTAssertEqual(ShieldClassifier.parseLLM(text, allowed: [.gambling], items: items).first { $0.id == "1" }?.level, .allow)
        XCTAssertTrue(ShieldClassifier.llmSystem.contains("warn"))
    }

    func testResultJSONHasLevelAndDecodesOldShape() throws {
        let data = try JSONEncoder().encode(ClassifyResult(id: "a", level: .warn, reason: "r", category: "news"))
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(obj["level"] as? String, "warn")
        XCTAssertEqual(obj["block"] as? Bool, false)
        let old = try JSONDecoder().decode(ClassifyResult.self, from: Data(#"{"id":"b","block":true}"#.utf8))
        XCTAssertEqual(old.level, .block)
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
        XCTAssertEqual(results?[0]["level"] as? String, "block")
        XCTAssertEqual(results?[1]["level"] as? String, "allow")

        let ev = await r.handle(request("POST", "/event", body: #"{"type":"blocked_site","url":"https://bad.example","title":"bad","reason":"Gambling"}"#))
        XCTAssertEqual(ev.status, 200)
        XCTAssertEqual(box.events.first?.type, "blocked_site")

        let warned = await r.handle(request("POST", "/event", body: #"{"type":"warned_video","url":"https://youtube.com/watch?v=n","title":"news","reason":"Distressing news"}"#))
        XCTAssertEqual(warned.status, 200)
        XCTAssertEqual(box.events.last?.type, "warned_video")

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

    @MainActor
    func testControllerLogsWarningsWithAnUnsureLook() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nur-shield-warn-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let bus = NurBus()
        let c = ShieldController(store: ShieldStore(directory: dir), classifier: ShieldClassifier(llm: { nil }), bus: bus)
        c.handle(BridgeEvent(type: "warned_video", url: "https://youtube.com/watch?v=n", title: "War report",
                             reason: "Distressing news", location: "watch"))
        XCTAssertEqual(c.log.first?.kind, .warnedVideo)
        XCTAssertEqual(bus.mood, .unsure)
        XCTAssertEqual(c.blocksToday, 0)                // warnings are not blocks
    }

    func testToolsAreExposed() async {
        let names = await MainActor.run { ShieldController.shared.tools.map(\.name) }
        XCTAssertEqual(Set(names), ["check_restaurant_halal", "check_ingredients", "shield_status", "shield_block_domain"])
        for t in await MainActor.run(body: { ShieldController.shared.tools }) {
            XCTAssertNoThrow(try JSONSerialization.jsonObject(with: Data(t.inputSchemaJSON.utf8)), t.name)
        }
    }
}
