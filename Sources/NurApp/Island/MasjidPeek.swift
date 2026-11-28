import SwiftUI
import NurCore

/// Nearest-masjid search for the peek island. Results are kept for 10 minutes so hovering the
/// notch again does not search Apple Maps again; a search keeps running if the island closes.
@MainActor
final class MasjidFinder: ObservableObject {
    static let shared = MasjidFinder()

    enum Phase {
        case idle
        case searching
        case found(FindMasjidsTool.Nearby)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    private var foundAt: Date?
    private var task: Task<Void, Never>?

    /// Search unless there are fresh results (or a search is already running).
    func refreshIfStale(force: Bool = false) {
        if task != nil { return }
        if !force, case .found = phase, let at = foundAt, Date().timeIntervalSince(at) < 600 { return }
        phase = .searching
        task = Task { [weak self] in
            let next: Phase
            do {
                let r = try await FindMasjidsTool.nearby(radiusKm: 5, limit: 6)
                next = r.places.isEmpty ? .failed("No masjid found within 15 km.") : .found(r)
            } catch {
                next = .failed("Couldn't search Apple Maps. Check your connection.")
            }
            guard let self else { return }
            self.phase = next
            if case .found = next { self.foundAt = Date() } else { self.foundAt = nil }
            self.task = nil
        }
    }

    /// Open the chat with the full map card (and remember it, so follow-up questions have context).
    func showInChat() {
        guard case .found(let r) = phase else { return }
        ChatStore.shared.showMasjids(r)
        NurBus.shared.island = .expanded
    }
}

/// The middle of the peek island when "Masjids" is chosen: the three closest, tap one for walking directions.
struct MasjidPeekPane: View {
    @ObservedObject var finder = MasjidFinder.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            header
            switch finder.phase {
            case .idle, .searching:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Finding masjids near you…").font(NurFont.rounded(13, .semibold)).foregroundStyle(NurTheme.cream)
                }
                .frame(maxHeight: .infinity)
            case .failed(let message):
                VStack(alignment: .leading, spacing: 6) {
                    Text(message).font(NurFont.rounded(12)).foregroundStyle(NurTheme.cream.opacity(0.85))
                    Button("Try again") { finder.refreshIfStale(force: true) }
                        .buttonStyle(.plain)
                        .font(NurFont.rounded(12, .semibold)).foregroundStyle(NurTheme.gold)
                }
                .frame(maxHeight: .infinity)
            case .found(let r):
                ForEach(Array(r.places.prefix(3).enumerated()), id: \.element.id) { i, p in
                    MasjidPeekRow(index: i, place: p)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { finder.refreshIfStale() }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("NEAREST MASJIDS").font(NurFont.rounded(10, .bold)).kerning(1.2).foregroundStyle(NurTheme.muted)
                .fixedSize()
            if case .found(let r) = finder.phase {
                let area = r.near.split(separator: ",").first.map(String.init) ?? r.near
                Text(r.precise == nil ? "· approx." : "· \(area)")
                    .font(NurFont.rounded(10, .semibold)).foregroundStyle(NurTheme.muted.opacity(0.8))
                    .lineLimit(1)
                    .help(r.locationNote ?? "Searched around your precise location")
                Spacer(minLength: 4)
                Button { finder.showInChat() } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "map.fill").font(.system(size: 9, weight: .bold))
                        Text("Map").font(NurFont.rounded(10, .bold))
                    }
                    .foregroundStyle(NurTheme.gold)
                }
                .buttonStyle(.plain)
                .help("Open the map with all nearby masjids")
            }
        }
    }
}

private struct MasjidPeekRow: View {
    let index: Int
    let place: NearbyPlace
    @State private var hover = false

    var body: some View {
        Link(destination: PlacesCard.appleMaps(place)) {
            HStack(spacing: 8) {
                Text("\(index + 1)")
                    .font(NurFont.rounded(10, .bold)).foregroundStyle(NurTheme.notch)
                    .frame(width: 17, height: 17)
                    .background(Circle().fill(index == 0 ? NurTheme.gold : NurTheme.cream.opacity(0.75)))
                VStack(alignment: .leading, spacing: 0) {
                    Text(place.name).font(NurFont.rounded(12, .semibold)).foregroundStyle(NurTheme.cream).lineLimit(1)
                    Text("\(PlacesCard.distance(place.distanceMeters)) · ~\(place.walkingMinutes) min walk")
                        .font(NurFont.rounded(10)).foregroundStyle(NurTheme.muted).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "figure.walk")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(hover ? NurTheme.gold : NurTheme.muted)
            }
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? NurTheme.card : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .help("Walking directions to \(place.name) in Apple Maps")
    }
}
