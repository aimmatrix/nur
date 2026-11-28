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
    can tap Directions. It uses the Mac's precise location; if the result has `location_note`, tell the user \
    briefly how to turn precise location on. Optional `radius_km` (default 5) and `limit` (default 6).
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
        let found = try await Self.nearby(radiusKm: radiusKm, limit: limit)
        let places = found.places
        let city = found.near
        let precise = found.precise
        let locationNote = found.locationNote
        let next = found.next
        if !places.isEmpty {
            await MainActor.run {
                NurCardSink.shared.post(.places(title: found.title, origin: found.origin, places))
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
        if let precise {
            out["location"] = .string("precise fix, accurate to about \(Int(precise.accuracyMeters.rounded())) m")
        } else if let locationNote {
            out["location_note"] = .string(locationNote)
        }
        if let next {
            out["next_prayer"] = .string("\(next.name) at \(fmt.string(from: next.time)), in \(max(0, Int(next.time.timeIntervalSinceNow / 60))) min")
        }
        if places.isEmpty { out["note"] = "No masjid found nearby. Suggest widening the search or checking the location in Settings → Salah." }
        return out.encodedString()
    }

    /// Where the user is and the masjids around them. Shared by the chat tool and the island's Masjids pane.
    struct Nearby: Sendable {
        let places: [NearbyPlace]
        let origin: NearbyPlace.Coordinate
        let near: String                 // "Whitechapel, London", or the Settings city
        let title: String                // map card title
        let precise: PreciseLocation.Fix?
        let locationNote: String?        // set when this fell back to the Settings city
        let next: PrayerSlot?
    }

    /// Precise GPS/Wi-Fi fix first, else the salah module's (kilometre-level) location; widens to 15 km if nothing is close.
    static func nearby(radiusKm: Double = 5, limit: Int = 6) async throws -> Nearby {
        let precise: PreciseLocation.Fix?
        var locationNote: String?
        do {
            precise = try await PreciseLocation.shared.current()
        } catch PreciseLocation.Problem.denied {
            precise = nil
            locationNote = "Location is off for Nur, so this is searched from the city in Settings → Salah. Turn on System Settings → Privacy & Security → Location Services → Nur for exact results."
        } catch {
            precise = nil
            locationNote = "Couldn't get a precise location fix, so this is searched from the city in Settings → Salah."
        }
        let (salahLat, salahLon, salahCity, next) = await MainActor.run {
            let s = SalahController.shared
            return (s.latitude, s.longitude, s.cityName, s.next)
        }
        let lat = precise?.latitude ?? salahLat
        let lon = precise?.longitude ?? salahLon
        let near = precise?.place ?? (precise != nil ? "you" : salahCity)
        var places = try await search(latitude: lat, longitude: lon, radiusKm: radiusKm)
        if places.isEmpty, radiusKm < 15 {
            places = try await search(latitude: lat, longitude: lon, radiusKm: 15)
        }
        let title = precise.map { "Masjids near \($0.place ?? "you") · ±\(Int($0.accuracyMeters.rounded())) m" }
            ?? "Masjids near \(near) (approximate location)"
        return Nearby(places: Array(places.prefix(limit)), origin: .init(latitude: lat, longitude: lon), near: near,
                      title: title, precise: precise, locationNote: locationNote, next: next)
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
