import Foundation
import MapKit
import NurCore
import NurSalah

/// "Where is the nearest masjid?" → Apple Maps search (no key) around the user's location
/// (the salah module's location: CoreLocation, else the manual city, else London).
struct FindMasjidsTool: NurAgentTool {
    let name = "find_nearby_masjids"
    let description = """
    Find the nearest masjids (mosques / Islamic centres / musallas) to the user, sorted by distance, with address, \
    distance and walking time. Shows the user a map card with Directions buttons, so in your reply just name the \
    closest two or three with their distance, mention the next prayer time if it helps them choose, and say they \
    can tap Directions. Optional `radius_km` (default 5) and `limit` (default 6).
    """
    let inputSchemaJSON = """
    {"type":"object","properties":{"radius_km":{"type":"number"},"limit":{"type":"integer"}},"additionalProperties":false}
    """

    func run(inputJSON: String) async throws -> String {
        let input = toolInput(inputJSON)
        var requested = 5.0
        switch input["radius_km"] {
        case .double(let d)?: requested = d
        case .int(let i)?: requested = Double(i)
        default: break
        }
        let radiusKm = min(30, max(1, requested))
        let limit = min(10, max(1, input["limit"]?.int ?? 6))
        let (lat, lon, city, next) = await MainActor.run {
            let s = SalahController.shared
            return (s.latitude, s.longitude, s.cityName, s.next)
        }
        var places = try await Self.search(latitude: lat, longitude: lon, radiusKm: radiusKm)
        if places.isEmpty, radiusKm < 15 {
            places = try await Self.search(latitude: lat, longitude: lon, radiusKm: 15)
        }
        places = Array(places.prefix(limit))
        let origin = NearbyPlace.Coordinate(latitude: lat, longitude: lon)
        let found = places
        if !found.isEmpty {
            await MainActor.run {
                NurCardSink.shared.post(.places(title: "Masjids near \(city)", origin: origin, found))
            }
        }
        let fmt = DateFormatter(); fmt.timeStyle = .short
        var rows: [JSON] = []
        for p in places {
            var row: [String: JSON] = [:]
            row["name"] = .string(p.name)
            row["address"] = .string(p.address ?? "")
            row["distance_km"] = .double((p.distanceMeters / 100).rounded() / 10)
            row["walk_minutes"] = .int(p.walkingMinutes)
            rows.append(.object(row))
        }
        var out: JSON = .object(["near": .string(city), "results": .array(rows)])
        if let next {
            out["next_prayer"] = .string("\(next.name) at \(fmt.string(from: next.time)), in \(max(0, Int(next.time.timeIntervalSinceNow / 60))) min")
        }
        if places.isEmpty { out["note"] = "No masjid found nearby. Suggest widening the search or checking the location in Settings → Salah." }
        return out.encodedString()
    }

    /// Two Maps searches ("mosque", "masjid"), merged, filtered to real places of worship, sorted by distance.
    static func search(latitude: Double, longitude: Double, radiusKm: Double) async throws -> [NearbyPlace] {
        let center = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        let here = CLLocation(latitude: latitude, longitude: longitude)
        var seen = Set<String>()
        var out: [NearbyPlace] = []
        for query in ["mosque", "masjid"] {
            let req = MKLocalSearch.Request()
            req.naturalLanguageQuery = query
            req.region = MKCoordinateRegion(center: center, latitudinalMeters: radiusKm * 2000, longitudinalMeters: radiusKm * 2000)
            req.resultTypes = .pointOfInterest
            guard let res = try? await MKLocalSearch(request: req).start() else { continue }
            for item in res.mapItems {
                guard let name = item.name, isMasjid(name: name, category: item.pointOfInterestCategory) else { continue }
                let c = item.placemark.coordinate
                let key = "\(name.lowercased())|\(Int(c.latitude * 2000))|\(Int(c.longitude * 2000))"
                guard seen.insert(key).inserted else { continue }
                let d = here.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
                guard d <= radiusKm * 1000 else { continue }
                let pm = item.placemark
                let street = [pm.subThoroughfare, pm.thoroughfare].compactMap { $0 }.joined(separator: " ")
                let address = [street.isEmpty ? nil : street, pm.locality, pm.postalCode].compactMap { $0 }.joined(separator: ", ")
                out.append(NearbyPlace(name: name, address: address.isEmpty ? nil : address,
                                       coordinate: .init(latitude: c.latitude, longitude: c.longitude),
                                       distanceMeters: d, phone: item.phoneNumber, url: item.url))
            }
        }
        return out.sorted { $0.distanceMeters < $1.distanceMeters }
    }

    /// Keep places of worship; drop offices, shops, exhibitions and the like.
    static func isMasjid(name: String, category: MKPointOfInterestCategory?) -> Bool {
        let n = name.lowercased()
        let excluded = ["office", "shop", "store", "exhibition", "bookshop", "school of", "restaurant", "cafe", "travel", "trust ltd", "funeral"]
        if excluded.contains(where: { n.contains($0) }) { return false }
        let words = ["mosque", "masjid", "musalla", "musallah", "jamia", "jame", "islamic centre", "islamic center",
                     "islamic cultural", "prayer room", "prayer hall", "markaz", "jamat", "jummah"]
        if words.contains(where: { n.contains($0) }) { return true }
        // A religious site that turned up for "mosque"/"masjid" with a clearly Islamic name.
        if category?.rawValue == "MKPOICategoryReligiousSite", n.contains("islam") || n.contains("muslim") { return true }
        return false
    }
}
