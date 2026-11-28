import SwiftUI
import MapKit
import NurCore
import NurSalah
import NurShield

enum NurFont {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

struct CardView: View {
    let card: NurCard

    var body: some View {
        switch card {
        case let .source(title, reference, text, url):
            SourceCard(title: title, reference: reference, text: text, url: url)
        case .halal(let verdict):
            HalalVerdictCard(verdict: verdict)
        case .prayerTimes(let slots):
            PrayerTimesCard(slots: slots)
        case let .places(title, origin, places):
            PlacesCard(title: title, origin: origin, places: places)
        }
    }
}

struct SourceCard: View {
    let title: String
    let reference: String
    let text: String
    let url: URL?
    @State private var expanded = false

    var isQuran: Bool { reference.hasPrefix("Quran") }
    var host: String { (url?.host ?? "").replacingOccurrences(of: "www.", with: "") }
    /// Quran and hadith cards come from the grounding tools; anything else is a web result.
    var isWeb: Bool { !isQuran && !host.isEmpty && !host.hasSuffix("sunnah.com") }
    var icon: String { isQuran ? "book.closed.fill" : (isWeb ? "globe" : "text.quote") }
    var siteLabel: String { isQuran ? "quran.com" : (isWeb ? host : "sunnah.com") }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NurTheme.gold)
                Text(reference)
                    .font(NurFont.rounded(13, .bold))
                    .foregroundStyle(NurTheme.gold)
                if title != reference {
                    Text(title).font(NurFont.rounded(11, .medium)).foregroundStyle(NurTheme.muted).lineLimit(1)
                }
                Spacer(minLength: 4)
                if let url {
                    Link(destination: url) {
                        HStack(spacing: 3) {
                            Text(siteLabel)
                            Image(systemName: "arrow.up.right")
                        }
                        .font(NurFont.rounded(11, .semibold))
                        .foregroundStyle(NurTheme.cream.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(text)
                .font(isWeb ? NurFont.rounded(13) : .system(size: 13, design: .serif))
                .foregroundStyle(NurTheme.cream.opacity(0.92))
                .lineLimit(expanded ? nil : 4)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if text.count > 330 {
                Button(expanded ? "Show less" : "Read more") { withAnimation(.snappy) { expanded.toggle() } }
                    .buttonStyle(.plain)
                    .font(NurFont.rounded(11, .semibold))
                    .foregroundStyle(NurTheme.gold.opacity(0.9))
            }
            if isQuran {
                Text("Translation: Sahih International").font(NurFont.rounded(10)).foregroundStyle(NurTheme.muted.opacity(0.8))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(NurTheme.card))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(NurTheme.gold).frame(width: 3).padding(.vertical, 12)
        }
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(NurTheme.line, lineWidth: 1))
    }
}

struct PrayerTimesCard: View {
    let slots: [PrayerSlot]
    @ObservedObject private var salah = SalahController.shared

    private static let tf: DateFormatter = { let f = DateFormatter(); f.timeStyle = .short; return f }()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "clock.fill").foregroundStyle(NurTheme.gold)
                Text("Prayer times").font(NurFont.rounded(13, .bold)).foregroundStyle(NurTheme.gold)
                Spacer()
                Text(salah.hijriDateText).font(NurFont.rounded(11)).foregroundStyle(NurTheme.muted)
            }
            HStack(spacing: 6) {
                ForEach(slots, id: \.self) { slot in
                    let isNext = salah.next?.name == slot.name && salah.next?.time == slot.time
                    VStack(spacing: 3) {
                        Text(slot.name).font(NurFont.rounded(11, .semibold))
                        Text(Self.tf.string(from: slot.time)).font(NurFont.rounded(12, .bold)).monospacedDigit()
                    }
                    .foregroundStyle(isNext ? NurTheme.notch : NurTheme.cream)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(isNext ? NurTheme.gold : NurTheme.notch))
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(NurTheme.card))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(NurTheme.line, lineWidth: 1))
    }
}


/// Nearest masjids: a small map, then each place with distance, walking time and directions.
struct PlacesCard: View {
    let title: String
    let origin: NearbyPlace.Coordinate
    let places: [NearbyPlace]
    @State private var selected: String?

    private func coord(_ c: NearbyPlace.Coordinate) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: c.latitude, longitude: c.longitude)
    }

    private var region: MKCoordinateRegion {
        let lats = places.map(\.coordinate.latitude) + [origin.latitude]
        let lons = places.map(\.coordinate.longitude) + [origin.longitude]
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max(0.01, (lats.max()! - lats.min()!) * 1.5),
                                    longitudeDelta: max(0.01, (lons.max()! - lons.min()!) * 1.5))
        return MKCoordinateRegion(center: center, span: span)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "building.columns.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(NurTheme.gold)
                Text(title).font(NurFont.rounded(13, .bold)).foregroundStyle(NurTheme.gold)
                Spacer()
                Text("Apple Maps").font(NurFont.rounded(10, .semibold)).foregroundStyle(NurTheme.muted)
            }
            Map(initialPosition: .region(region)) {
                Annotation("You", coordinate: coord(origin)) {
                    Circle().fill(Color.blue).frame(width: 12, height: 12).overlay(Circle().stroke(.white, lineWidth: 2))
                }
                ForEach(Array(places.enumerated()), id: \.element.id) { i, p in
                    Marker("\(i + 1). \(p.name)", systemImage: "moon.stars.fill", coordinate: coord(p.coordinate))
                        .tint(selected == p.id ? NurTheme.gold : NurTheme.prayerGreen)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .frame(height: 170)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            ForEach(Array(places.enumerated()), id: \.element.id) { i, p in
                HStack(alignment: .center, spacing: 10) {
                    Text("\(i + 1)")
                        .font(NurFont.rounded(12, .bold)).foregroundStyle(NurTheme.notch)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(i == 0 ? NurTheme.gold : NurTheme.cream.opacity(0.75)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name).font(NurFont.rounded(13, .semibold)).foregroundStyle(NurTheme.cream).lineLimit(1)
                        Text([Self.distance(p.distanceMeters), "~\(p.walkingMinutes) min walk", p.address].compactMap { $0 }.joined(separator: " · "))
                            .font(NurFont.rounded(11)).foregroundStyle(NurTheme.muted).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Link(destination: Self.appleMaps(p)) {
                        Label("Directions", systemImage: "figure.walk")
                            .font(NurFont.rounded(11, .semibold))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Capsule().fill(i == 0 ? NurTheme.gold : NurTheme.card))
                            .foregroundStyle(i == 0 ? NurTheme.notch : NurTheme.cream)
                            .overlay(Capsule().stroke(NurTheme.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("Walking directions in Apple Maps")
                    Link(destination: Self.googleMaps(p)) {
                        Image(systemName: "globe").font(.system(size: 11, weight: .semibold)).foregroundStyle(NurTheme.muted)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help("Open in Google Maps")
                }
                .contentShape(Rectangle())
                .onHover { inside in selected = inside ? p.id : (selected == p.id ? nil : selected) }
            }
            Text("Distances are straight-line estimates. Check jama'ah times with the masjid.")
                .font(NurFont.rounded(10)).foregroundStyle(NurTheme.muted.opacity(0.8))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(NurTheme.card))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(NurTheme.line, lineWidth: 1))
    }

    static func distance(_ m: Double) -> String {
        m < 1000 ? "\(Int((m / 10).rounded() * 10)) m" : String(format: "%.1f km", m / 1000)
    }

    static func appleMaps(_ p: NearbyPlace) -> URL {
        var c = URLComponents(string: "https://maps.apple.com/")!
        c.queryItems = [URLQueryItem(name: "daddr", value: "\(p.coordinate.latitude),\(p.coordinate.longitude)"),
                        URLQueryItem(name: "q", value: p.name), URLQueryItem(name: "dirflg", value: "w")]
        return c.url!
    }

    static func googleMaps(_ p: NearbyPlace) -> URL {
        var c = URLComponents(string: "https://www.google.com/maps/dir/")!
        c.queryItems = [URLQueryItem(name: "api", value: "1"),
                        URLQueryItem(name: "destination", value: "\(p.coordinate.latitude),\(p.coordinate.longitude)"),
                        URLQueryItem(name: "travelmode", value: "walking")]
        return c.url!
    }
}
