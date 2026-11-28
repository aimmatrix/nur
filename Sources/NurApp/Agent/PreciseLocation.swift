import Foundation
import CoreLocation

/// One-shot, best-accuracy location fix for "near me" questions (the salah module only keeps a
/// kilometre-level position, which is plenty for prayer times but not for finding the nearest masjid).
/// Asks for Location permission the first time. Caches a fix for 2 minutes.
@MainActor
final class PreciseLocation: NSObject, CLLocationManagerDelegate {
    static let shared = PreciseLocation()

    struct Fix: Sendable {
        let latitude: Double
        let longitude: Double
        let accuracyMeters: Double
        let place: String?          // e.g. "Whitechapel, London"
    }

    enum Problem: Error { case denied, unavailable }

    private let manager = CLLocationManager()
    private var best: CLLocation?
    private var deniedNow = false
    private var lastFix: (fix: Fix, at: Date)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    var isDenied: Bool { [.denied, .restricted].contains(manager.authorizationStatus) }

    /// Best fix within `timeout` seconds (stops early once it is within 65 m).
    func current(timeout: TimeInterval = 8) async throws -> Fix {
        if let last = lastFix, Date().timeIntervalSince(last.at) < 120 { return last.fix }
        if isDenied { throw Problem.denied }
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }

        best = nil
        deniedNow = false
        manager.startUpdatingLocation()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if deniedNow { break }
            if let b = best, b.horizontalAccuracy <= 65 { break }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        manager.stopUpdatingLocation()
        if deniedNow || isDenied { throw Problem.denied }
        guard let loc = best else { throw Problem.unavailable }

        let fix = Fix(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude,
                      accuracyMeters: loc.horizontalAccuracy, place: await Self.placeName(loc))
        lastFix = (fix, Date())
        NSLog("Nur location fix: ±%d m, %@", Int(fix.accuracyMeters.rounded()), fix.place ?? "unknown area")
        return fix
    }

    private static func placeName(_ loc: CLLocation) async -> String? {
        guard let pm = try? await CLGeocoder().reverseGeocodeLocation(loc).first else { return nil }
        let parts = [pm.subLocality ?? pm.thoroughfare, pm.locality].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let fresh = locations.filter { $0.horizontalAccuracy >= 0 && $0.timestamp.timeIntervalSinceNow > -60 }
        guard let loc = fresh.min(by: { $0.horizontalAccuracy < $1.horizontalAccuracy }) else { return }
        Task { @MainActor in
            if self.best == nil || loc.horizontalAccuracy < self.best!.horizontalAccuracy { self.best = loc }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let denied = (error as? CLError)?.code == .denied
        Task { @MainActor in if denied { self.deniedNow = true } }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if self.isDenied { self.deniedNow = true }
        }
    }
}
