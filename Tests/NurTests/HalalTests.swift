import XCTest
import NurCore
@testable import NurShield

final class HalalVerdictTests: XCTestCase {
    static let certifiedPage = """
    <html><head><title>Karachi Grill | Authentic Pakistani food</title>
    <meta name="description" content="Family restaurant in Tooting. 100% halal.">
    <script>var tracking = "bacon";</script></head>
    <body>
      <nav><a href="/menu">Our Menu</a></nav>
      <h1>Welcome to Karachi Grill</h1>
      <p>All our meat and chicken is HMC certified (Halal Monitoring Committee). We do not serve alcohol.</p>
      <p>Try our famous lamb karahi and chicken tikka. Fresh mango lassi and soft drinks.</p>
      <img src="/images/hmc-logo.png" alt="HMC halal certified">
      <footer>No pork on the premises. Open daily.</footer>
    </body></html>
    """

    static let porkMenu = """
    <html><body>
      <h1>The Old Crown Kitchen</h1>
      <h2>Brunch</h2>
      <ul><li>Full English: bacon, pork sausages, black pudding, eggs</li>
          <li>Ham &amp; cheese toastie</li><li>Halal chicken burger available on request</li></ul>
      <h2>Drinks</h2><p>Our wine list and craft beer on tap. Cocktails from 5pm.</p>
    </body></html>
    """

    static let noInfoPage = """
    <html><body><h1>Sunny Side Café</h1><p>Breakfast, sandwiches, cakes and great coffee since 1998.</p>
    <p>Call us on 020 7946 0000. Find us near the station.</p></body></html>
    """

    static let claimsPage = """
    <html><body><h1>Shawarma House</h1><p>Everything here is halal! Fresh wraps and grills.</p>
    <p>We are not halal certified yet but our supplier is.</p></body></html>
    """

    private func verdict(_ html: String, name: String = "Test Place", tags: [String: String] = [:]) -> HalalVerdict {
        let url = URL(string: "https://example.com/")!
        return HalalAnalyzer.verdict(from: .init(placeName: name, address: "1 High St", osmURL: URL(string: "https://www.openstreetmap.org/node/1"),
                                                 tags: tags, website: url, web: HalalAnalyzer.scan(html: html, url: url)))
    }

    func testCertifiedPage() {
        let v = verdict(Self.certifiedPage, name: "Karachi Grill")
        XCTAssertEqual(v.level, .certified)
        XCTAssertTrue(v.summary.contains("HMC"))
        XCTAssertTrue(v.evidence.contains { $0.detail.contains("HMC") && $0.url != nil })
        XCTAssertTrue((2...4).contains(v.questionsToAsk.count))
        XCTAssertTrue(v.questionsToAsk.first!.contains("HMC"))
    }

    func testPorkMenuIsNotHalal() {
        let v = verdict(Self.porkMenu)
        XCTAssertEqual(v.level, .notHalal)
        let scan = HalalAnalyzer.scan(html: Self.porkMenu)
        XCTAssertTrue(scan.pork.contains { $0.term == "bacon" })
        XCTAssertFalse(scan.alcohol.isEmpty)
        XCTAssertFalse(scan.partialClaims.isEmpty)
        XCTAssertTrue(v.summary.lowercased().contains("pork"))
        XCTAssertTrue((2...4).contains(v.questionsToAsk.count))
    }

    func testPageWithNoInfoIsUnknown() {
        let v = verdict(Self.noInfoPage)
        XCTAssertEqual(v.level, .unknown)
        XCTAssertTrue(v.evidence.contains { $0.source == "Restaurant website" && $0.url != nil })
        XCTAssertTrue((2...4).contains(v.questionsToAsk.count))
    }

    func testClaimWithoutCertificateIsNeverCertified() {
        let v = verdict(Self.claimsPage)
        XCTAssertEqual(v.level, .claimsHalal)
        XCTAssertTrue(HalalAnalyzer.scan(html: Self.claimsPage).saysNotCertified.count == 1)
    }

    func testNegationsDoNotCountAsHaram() {
        let s = HalalAnalyzer.scanText("Pork-free kitchen. No alcohol served. Try our beef bacon, ginger beer, virgin mojito and red wine vinegar dressing. Big hamburgers.")
        XCTAssertTrue(s.pork.isEmpty, "\(s.pork)")
        XCTAssertTrue(s.alcohol.isEmpty, "\(s.alcohol)")
        XCTAssertTrue(s.saysNoPork)
        XCTAssertTrue(s.saysNoAlcohol)
    }

    func testBareAcronymNeedsHalalNearby() {
        let s = HalalAnalyzer.scanText("Proud sponsor of the HMC hospital fun run.")
        XCTAssertTrue(s.certifiers.isEmpty)
    }

    func testOSMTags() {
        let only = HalalAnalyzer.verdict(from: .init(placeName: "Tayyabs", tags: ["diet:halal": "only", "amenity": "restaurant"]))
        XCTAssertEqual(only.level, .claimsHalal)           // community tag is not a certificate
        let pub = HalalAnalyzer.verdict(from: .init(placeName: "The Red Lion", tags: ["amenity": "pub"]))
        XCTAssertEqual(pub.level, .notHalal)
        let nothing = HalalAnalyzer.verdict(from: .init(placeName: "Cafe X", tags: ["amenity": "cafe"]))
        XCTAssertEqual(nothing.level, .unknown)
        XCTAssertTrue(nothing.summary.contains("no website"))
    }

    func testGelatineAddsAQuestion() {
        let v = verdict("<p>Halal grill. Desserts: panna cotta (contains gelatine).</p>")
        XCTAssertEqual(v.level, .claimsHalal)
        XCTAssertTrue(v.questionsToAsk.contains { $0.contains("gelatine") })
        XCTAssertLessThanOrEqual(v.questionsToAsk.count, 4)
    }

    func testPickPrefersFoodPlaces() throws {
        let json = #"""
        [{"osm_type":"way","osm_id":5,"lat":"51.5","lon":"-0.07","name":"Tayyabs Street","category":"highway","type":"residential"},
         {"osm_type":"node","osm_id":7,"lat":"51.517","lon":"-0.064","name":"Tayyabs","category":"amenity","type":"restaurant",
          "address":{"house_number":"83","road":"Fieldgate Street","suburb":"Whitechapel","city":"London","postcode":"E1 1JU"}}]
        """#
        let places = try JSONDecoder().decode([NominatimPlace].self, from: Data(json.utf8))
        let p = try XCTUnwrap(HalalChecker.pick(places, latitude: nil, longitude: nil))
        XCTAssertEqual(p.osm_id, 7)
        XCTAssertEqual(p.osmURL?.absoluteString, "https://www.openstreetmap.org/node/7")
        XCTAssertEqual(p.formattedAddress, "83 Fieldgate Street, Whitechapel, London, E1 1JU")
    }

    func testMenuLinkAndWebsiteURL() {
        let base = URL(string: "https://karachigrill.example/")!
        XCTAssertEqual(HalalChecker.menuLink(in: Self.certifiedPage, base: base)?.absoluteString, "https://karachigrill.example/menu")
        XCTAssertEqual(HalalChecker.websiteURL("www.example.com")?.absoluteString, "https://www.example.com")
        XCTAssertNil(HalalChecker.websiteURL("javascript:alert(1)"))
    }

    func testEmptyQuery() async {
        let v = await HalalChecker(llm: { nil }).check("  ", latitude: nil, longitude: nil)
        XCTAssertEqual(v.level, .unknown)
    }
}

final class HalalIngredientTests: XCTestCase {
    func testENumbersAndWords() {
        let r = IngredientDatabase.lookup("Sugar, glucose syrup, beef gelatine, colour (E120), emulsifier E471, E 330, citric acid")
        XCTAssertEqual(r.overall, .haram)
        let names = r.findings.map(\.name)
        XCTAssertTrue(names.contains { $0.hasPrefix("E120") })
        XCTAssertTrue(names.contains { $0.hasPrefix("E471") })
        XCTAssertTrue(names.contains { $0.hasPrefix("E330") })
        XCTAssertTrue(names.contains("Beef gelatine"))
        XCTAssertFalse(names.contains("Gelatine"), "longer phrase should win")
        XCTAssertEqual(r.findings.first?.status, .haram)   // sorted worst first
    }

    func testSuffixedENumbers() {
        let r = IngredientDatabase.lookup("E472e, E150a and E322")
        let names = r.findings.map(\.name)
        XCTAssertTrue(names.contains { $0.hasPrefix("E472E") })
        XCTAssertTrue(names.contains { $0.hasPrefix("E150A") })
        XCTAssertTrue(names.contains { $0.hasPrefix("E322") })
    }

    func testDoubtfulAndClean() {
        XCTAssertEqual(IngredientDatabase.lookup("Wheat flour, vegetable oil, mono- and diglycerides").overall, .doubtful)
        XCTAssertEqual(IngredientDatabase.lookup("Water, sugar, pectin, citric acid, soy lecithin").overall, .noConcernsFound)
        XCTAssertEqual(IngredientDatabase.lookup("Water, salt").overall, .nothingRecognised)
        XCTAssertEqual(IngredientDatabase.lookup("Fish gelatine, red wine vinegar").overall, .noConcernsFound)
        XCTAssertEqual(IngredientDatabase.lookup("Pork gelatine").overall, .haram)
        XCTAssertEqual(IngredientDatabase.lookup("Hamburger bun").findings.count, 0)
    }

    func testIngredientToolReturnsJSON() async throws {
        let out = try await CheckIngredientsTool().run(inputJSON: #"{"text":"gelatin, E1510"}"#)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any])
        XCTAssertEqual(obj["overall"] as? String, "haram")
        XCTAssertEqual((obj["findings"] as? [Any])?.count, 2)
    }
}
