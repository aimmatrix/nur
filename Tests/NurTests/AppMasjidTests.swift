import XCTest
import MapKit
@testable import NurApp
import NurCore

final class AppMasjidTests: XCTestCase {
    func testFilterKeepsMasjidsAndDropsOffices() {
        let religious = MKPointOfInterestCategory(rawValue: "MKPOICategoryReligiousSite")
        XCTAssertTrue(FindMasjidsTool.isMasjid(name: "East London Mosque", category: religious))
        XCTAssertTrue(FindMasjidsTool.isMasjid(name: "Goodge Street Mosque", category: nil))
        XCTAssertTrue(FindMasjidsTool.isMasjid(name: "Masjid-e-Umar", category: nil))
        XCTAssertTrue(FindMasjidsTool.isMasjid(name: "Mayfair Islamic Centre", category: religious))
        XCTAssertFalse(FindMasjidsTool.isMasjid(name: "Muslim World League London Office", category: religious))
        XCTAssertFalse(FindMasjidsTool.isMasjid(name: "Exhibition Islam", category: nil))
        XCTAssertFalse(FindMasjidsTool.isMasjid(name: "St Paul's Cathedral", category: religious))
    }

    func testWalkingMinutes() {
        let p = NearbyPlace(name: "M", address: nil, coordinate: .init(latitude: 0, longitude: 0), distanceMeters: 800)
        XCTAssertEqual(p.walkingMinutes, 10)
    }

    /// Live Apple Maps search around central London (skipped when offline).
    func testLiveSearchLondon() async throws {
        let places = try await FindMasjidsTool.search(latitude: 51.5074, longitude: -0.1278, radiusKm: 5)
        try XCTSkipIf(places.isEmpty, "Maps search returned nothing (offline?)")
        XCTAssertEqual(places.map(\.distanceMeters), places.map(\.distanceMeters).sorted())
        XCTAssertTrue(places.allSatisfy { $0.distanceMeters <= 5000 })
        print("Nearest:", places.prefix(4).map { "\($0.name) \(Int($0.distanceMeters)) m" })
    }
}
