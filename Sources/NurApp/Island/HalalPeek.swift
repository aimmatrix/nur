import SwiftUI
import Combine
import NurCore
import NurShield
import NurSalah

/// Shows HalalRadar's pop-ups in the island: drops it open with the verdict, then tucks away again
/// after a while unless the cursor is on it.
@MainActor
final class HalalPopup {
    static let shared = HalalPopup()
    private var bag = Set<AnyCancellable>()
    private var shownAt: Date?
    private var timer: Timer?

    func start() {
        HalalRadar.shared.location = {
            let s = SalahController.shared
            return (s.latitude, s.longitude)
        }
        HalalRadar.shared.start()
        HalalRadar.shared.$alert.removeDuplicates().sink { [weak self] a in self?.changed(a) }.store(in: &bag)
    }

    private func changed(_ alert: HalalRadar.Alert?) {
        let model = IslandController.shared.model
        model.geometry.halalMode = alert != nil
        timer?.invalidate(); timer = nil
        guard alert != nil else {
            shownAt = nil
            if NurBus.shared.island == .peek, !model.geometry.islandRect(for: .peek).insetBy(dx: -12, dy: -12).contains(NSEvent.mouseLocation) {
                NurBus.shared.island = .rest
            }
            return
        }
        // Never interrupt the chat or the salah lock; the alert waits in the peek island.
        if NurBus.shared.island != .expanded { NurBus.shared.island = .peek }
        shownAt = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { HalalPopup.shared.tick() }
        }
    }

    private func tick() {
        guard let a = HalalRadar.shared.alert, let at = shownAt else { return }
        let model = IslandController.shared.model
        let hovering = model.geometry.islandRect(for: .peek).insetBy(dx: -12, dy: -12).contains(NSEvent.mouseLocation)
        if hovering { shownAt = Date(); return }    // reading it: keep it open
        let keep: TimeInterval = a.verdict.level == .certified ? 9 : 16
        if Date().timeIntervalSince(at) > keep { HalalRadar.shared.dismiss() }
    }

    /// "Details": the full verdict card in the chat.
    func openDetails(_ a: HalalRadar.Alert) {
        HalalRadar.shared.dismiss()
        ChatStore.shared.showHalal(a.verdict, seenOn: a.page.platform)
        NurBus.shared.island = .expanded
    }
}

extension HalalVerdict {
    var islandHeadline: String {
        guard isPartial, level == .certified || level == .claimsHalal else { return level.islandHeadline }
        return "isn't fully halal"
    }
}

extension HalalVerdict.Level {
    var islandHeadline: String {
        switch self {
        case .certified: return "is halal certified"
        case .claimsHalal: return "says it's halal"
        case .notHalal: return "might not be halal"
        case .unknown: return "might not be halal"
        }
    }
    var islandColor: Color {
        switch self {
        case .certified: return Color(red: 0.184, green: 0.561, blue: 0.357)
        case .claimsHalal: return Color(red: 0.902, green: 0.604, blue: 0.180)
        case .notHalal: return Color(red: 0.851, green: 0.325, blue: 0.310)
        case .unknown: return Color(red: 0.62, green: 0.6, blue: 0.64)
        }
    }
    var islandIcon: String {
        switch self {
        case .certified: return "checkmark.seal.fill"
        case .claimsHalal: return "exclamationmark.circle.fill"
        case .notHalal: return "xmark.octagon.fill"
        case .unknown: return "questionmark.circle.fill"
        }
    }
    var islandMood: NurMood {
        switch self {
        case .certified: return .halal
        case .notHalal: return .notHalal
        case .claimsHalal, .unknown: return .unsure
        }
    }
}

/// "Hey, Dishoom might not be halal" — the pop-up inside the peek island.
struct HalalAlertCard: View {
    let alert: HalalRadar.Alert

    var body: some View {
        let v = alert.verdict
        HStack(alignment: .top, spacing: 16) {
            NurCatProvider.shared.view(v.isPartial ? .unsure : v.level.islandMood, size: 92)
                .frame(width: 100, height: 100)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Seen on \(alert.page.platform)".uppercased())
                        .font(NurFont.rounded(10, .bold)).kerning(1.1).foregroundStyle(NurTheme.muted)
                    Spacer()
                    Button { HalalRadar.shared.dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(NurTheme.muted)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain).help("Dismiss")
                }
                HStack(spacing: 7) {
                    Image(systemName: v.isPartial ? "exclamationmark.triangle.fill" : v.level.islandIcon)
                        .foregroundStyle(v.isPartial ? HalalVerdict.Level.claimsHalal.islandColor : v.level.islandColor)
                    (Text(v.level == .certified && !v.isPartial ? "" : "Hey, ") + Text(v.placeName).bold() + Text(" \(v.islandHeadline)"))
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
                .font(NurFont.rounded(17, .semibold)).foregroundStyle(NurTheme.cream)
                Text(v.summary)
                    .font(NurFont.rounded(12)).foregroundStyle(NurTheme.cream.opacity(0.82))
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    PeekButton(title: "Details", icon: "list.bullet.rectangle.fill", primary: true) {
                        HalalPopup.shared.openDetails(alert)
                    }
                    .frame(width: 118)
                    PeekButton(title: "Not on \(alert.page.isPlatform ? alert.page.platform : "this site")", icon: "bell.slash.fill") {
                        HalalRadar.shared.mute(host: alert.page.host)
                    }
                    .help("Stop checking restaurants on \(alert.page.host). Turn it back on in Settings → Shield.")
                }
            }
        }
    }
}

/// The middle of the peek island after tapping "Halal check": check the screen, an area, or type a name.
struct HalalPeekPane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var radar = HalalRadar.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("HALAL CHECK").font(NurFont.rounded(10, .bold)).kerning(1.2).foregroundStyle(NurTheme.muted)
            if let page = radar.recentRestaurant(within: 120) {
                Text("You're looking at **\(page.name)** on \(page.platform)")
                    .font(NurFont.rounded(12)).foregroundStyle(NurTheme.cream).lineLimit(1).minimumScaleFactor(0.8)
            } else {
                Text("Screenshot a restaurant and I'll check it")
                    .font(NurFont.rounded(12)).foregroundStyle(NurTheme.cream).lineLimit(1).minimumScaleFactor(0.8)
            }
            HStack(spacing: 6) {
                PeekButton(title: "My screen", icon: "camera.viewfinder", primary: true, verticalPadding: 6) {
                    ChatStore.shared.checkScreenForHalal(.wholeScreen)
                }
                PeekButton(title: "Select area", icon: "crop", verticalPadding: 6) {
                    ChatStore.shared.checkScreenForHalal(.selectArea)
                }
            }
            PeekButton(title: "Type a restaurant name", icon: "keyboard", verticalPadding: 5) {
                ChatStore.shared.draft = "Check if this restaurant is halal: "
                model.setState(.expanded)
                ChatStore.shared.focusRequest += 1
            }
        }
        .onTapGesture {}   // keep taps here from opening the chat
    }
}
