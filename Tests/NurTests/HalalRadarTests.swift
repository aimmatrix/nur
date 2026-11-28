import XCTest
import NurCore
@testable import NurShield

final class RestaurantPageTests: XCTestCase {
    func testGoogleMapsPlace() {
        let c = RestaurantPage.detect(url: "https://www.google.com/maps/place/Dishoom+Shoreditch/@51.52,-0.07,17z/data=!3m1", title: "Dishoom Shoreditch - Google Maps")
        XCTAssertEqual(c?.name, "Dishoom Shoreditch")
        XCTAssertEqual(c?.platform, "Google Maps")
        XCTAssertEqual(c?.isPlatform, true)
    }

    func testGoogleMapsPlaceWithAddress() {
        let c = RestaurantPage.detect(url: "https://www.google.co.uk/maps/place/Tayyabs,+83+Fieldgate+St,+London+E1+1JU/@51.5", title: "")
        XCTAssertEqual(c?.name, "Tayyabs")
        XCTAssertEqual(c?.area, "London E1 1JU")
        XCTAssertEqual(c?.query, "Tayyabs, London E1 1JU")
    }

    func testGoogleMapsSearchIsNotAPlace() {
        XCTAssertNil(RestaurantPage.detect(url: "https://www.google.com/maps/search/restaurants+near+me", title: "Google Maps"))
        XCTAssertNil(RestaurantPage.detect(url: "https://www.google.com/search?q=dishoom", title: "dishoom - Google Search"))
    }

    func testOpenTableUsesTitle() {
        let c = RestaurantPage.detect(url: "https://www.opentable.co.uk/r/dishoom-shoreditch-london", title: "Dishoom Shoreditch - London, | OpenTable")
        XCTAssertEqual(c?.name, "Dishoom Shoreditch")
        XCTAssertEqual(c?.platform, "OpenTable")
    }

    func testDeliverooSlugAndArea() {
        let c = RestaurantPage.detect(url: "https://deliveroo.co.uk/menu/london/shoreditch/dishoom-shoreditch?day=today", title: "Dishoom Shoreditch delivery from Shoreditch - Order with Deliveroo")
        XCTAssertEqual(c?.name, "Dishoom Shoreditch")
        XCTAssertEqual(c?.area, "Shoreditch")
        XCTAssertEqual(c?.query, "Dishoom Shoreditch")   // area already in the name
    }

    func testTripadvisorAndYelp() {
        let t = RestaurantPage.detect(url: "https://www.tripadvisor.co.uk/Restaurant_Review-g186338-d1234-Reviews-Dishoom-London_England.html", title: "")
        XCTAssertEqual(t?.name, "Dishoom")
        XCTAssertEqual(t?.area, "London")
        let y = RestaurantPage.detect(url: "https://www.yelp.co.uk/biz/dishoom-london-7", title: "")
        XCTAssertEqual(y?.name, "Dishoom London")
    }

    func testOwnWebsiteGuess() {
        let c = RestaurantPage.detect(url: "https://www.karachigrill.co.uk/", title: "Karachi Grill | Authentic Pakistani food in Tooting")
        XCTAssertEqual(c?.name, "Karachi Grill")
        XCTAssertEqual(c?.host, "karachigrill.co.uk")
        XCTAssertEqual(c?.isPlatform, false)
        let menu = RestaurantPage.detect(url: "https://dishoom.com/menu", title: "Menu | Dishoom")
        XCTAssertEqual(menu?.name, "Dishoom")
    }

    func testNotRestaurants() {
        XCTAssertNil(RestaurantPage.detect(url: "https://www.youtube.com/watch?v=abc", title: "Best burger in London - YouTube"))
        XCTAssertNil(RestaurantPage.detect(url: "https://github.com/foo/bar", title: "foo/bar: a kitchen sink"))
        XCTAssertNil(RestaurantPage.detect(url: "https://example.com/docs", title: "Getting started"))
        XCTAssertNil(RestaurantPage.detect(url: "https://www.bbcgoodfood.com/recipes/chicken-curry", title: "Chicken curry recipe"))
        XCTAssertNil(RestaurantPage.detect(url: nil, title: "Dishoom"))
    }
}

final class ScreenVerdictTests: XCTestCase {
    func testScreenOnlyPorkIsNotHalal() {
        var i = HalalAnalyzer.Inputs(placeName: "What's on your screen")
        i.screen = HalalAnalyzer.scanText("Starters\nCrispy pork belly £9\nHouse red wine £7")
        let v = HalalAnalyzer.verdict(from: i)
        XCTAssertEqual(v.level, .notHalal)
        XCTAssertTrue(v.summary.hasPrefix("What's on your screen doesn't look halal"), v.summary)
        XCTAssertTrue(v.evidence.allSatisfy { $0.source == "On your screen" })
    }

    func testScreenCertifierWithMap() {
        var i = HalalAnalyzer.Inputs(placeName: "Karachi Grill", osmURL: URL(string: "https://www.openstreetmap.org/node/1"))
        i.screen = HalalAnalyzer.scanText("Karachi Grill\nAll our meat is HMC certified halal")
        let v = HalalAnalyzer.verdict(from: i)
        XCTAssertEqual(v.level, .certified)
        XCTAssertTrue(v.summary.contains("on your screen"), v.summary)
    }

    func testScreenHalalClaim() {
        var i = HalalAnalyzer.Inputs(placeName: "Grill House", osmURL: URL(string: "https://www.openstreetmap.org/node/2"))
        i.screen = HalalAnalyzer.scanText("Grill House · 100% halal")
        let v = HalalAnalyzer.verdict(from: i)
        XCTAssertEqual(v.level, .claimsHalal)
        XCTAssertTrue(v.summary.contains("your screen"), v.summary)
    }
}
