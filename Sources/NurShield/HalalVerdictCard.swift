import SwiftUI
import NurCore

enum ShieldPalette {
    static let bg = Color(red: 0.055, green: 0.051, blue: 0.071)          // #0E0D12
    static let card = Color(red: 0.090, green: 0.082, blue: 0.110)        // #17151C
    static let line = Color(red: 0.227, green: 0.208, blue: 0.259)        // #3A3542
    static let certified = Color(red: 0.184, green: 0.561, blue: 0.357)   // #2F8F5B
    static let amber = Color(red: 0.902, green: 0.604, blue: 0.180)       // #E69A2E
    static let red = Color(red: 0.851, green: 0.325, blue: 0.310)         // #D9534F
    static let grey = Color(red: 0.478, green: 0.459, blue: 0.502)        // #7A7580
}

extension HalalVerdict.Level {
    var label: String {
        switch self {
        case .certified: return "Certified halal"
        case .claimsHalal: return "Says halal, no certificate found"
        case .notHalal: return "Not halal"
        case .unknown: return "Unknown"
        }
    }
    var symbol: String {
        switch self {
        case .certified: return "checkmark.seal.fill"
        case .claimsHalal: return "exclamationmark.circle.fill"
        case .notHalal: return "xmark.octagon.fill"
        case .unknown: return "questionmark.circle.fill"
        }
    }
    var color: Color {
        switch self {
        case .certified: return ShieldPalette.certified
        case .claimsHalal: return ShieldPalette.amber
        case .notHalal: return ShieldPalette.red
        case .unknown: return ShieldPalette.grey
        }
    }
    /// Text colour on the pill; dark ink on amber for contrast, white elsewhere.
    var onColor: Color { self == .claimsHalal ? NurTheme.ink : .white }
}

extension HalalVerdict {
    /// The pill text: "Halal options only" when just some of the food is halal.
    var cardLabel: String {
        guard isPartial, level == .certified || level == .claimsHalal else { return level.label }
        return level == .certified ? "Certified halal meat, not fully halal" : "Halal options only"
    }
}

public struct HalalVerdictCard: View {
    let verdict: HalalVerdict
    @State private var showAllEvidence = false

    public init(verdict: HalalVerdict) { self.verdict = verdict }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Level pill: icon + text, never colour alone.
            HStack(spacing: 6) {
                Image(systemName: verdict.level.symbol)
                Text(verdict.cardLabel).fontWeight(.semibold)
            }
            .font(.system(size: 12, design: .rounded))
            .foregroundStyle(verdict.level.onColor)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(verdict.level.color))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Verdict: \(verdict.cardLabel)")

            VStack(alignment: .leading, spacing: 2) {
                Text(verdict.placeName)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(NurTheme.cream)
                if let address = verdict.address {
                    Label(address, systemImage: "mappin.and.ellipse")
                        .font(.system(size: 11.5, design: .rounded))
                        .foregroundStyle(NurTheme.muted)
                }
            }

            Text(verdict.summary)
                .font(.system(size: 13, design: .rounded))
                .foregroundStyle(NurTheme.cream)
                .fixedSize(horizontal: false, vertical: true)

            if !verdict.evidence.isEmpty {
                section("What I found")
                let shown = showAllEvidence ? verdict.evidence : Array(verdict.evidence.prefix(4))
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, ev in
                        evidenceRow(ev)
                    }
                }
                if verdict.evidence.count > 4 {
                    Button(showAllEvidence ? "Show less" : "Show all \(verdict.evidence.count)") { showAllEvidence.toggle() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(NurTheme.gold)
                }
            }

            if !verdict.questionsToAsk.isEmpty {
                section("Ask them")
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(verdict.questionsToAsk, id: \.self) { q in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: "bubble.left.fill").font(.system(size: 9)).foregroundStyle(NurTheme.gold)
                            Text(q).font(.system(size: 12.5, design: .rounded)).foregroundStyle(NurTheme.cream)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            Text("A confidence check from public sources, not a fatwa.")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(NurTheme.muted)
        }
        .padding(14)
        .frame(maxWidth: 420, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ShieldPalette.card))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(ShieldPalette.line, lineWidth: 1))
    }

    private func section(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10.5, weight: .bold, design: .rounded))
            .tracking(0.8)
            .foregroundStyle(NurTheme.gold)
    }

    @ViewBuilder private func evidenceRow(_ ev: HalalVerdict.Evidence) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(ev.source).font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(NurTheme.muted)
                if let url = ev.url {
                    Link(destination: url) {
                        HStack(spacing: 2) {
                            Text(url.host?.replacingOccurrences(of: "www.", with: "") ?? "link")
                            Image(systemName: "arrow.up.right.square")
                        }
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundStyle(NurTheme.gold)
                    }
                    .help(url.absoluteString)
                }
            }
            Text(ev.detail)
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(NurTheme.cream.opacity(0.92))
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 8)
        .overlay(alignment: .leading) { Rectangle().fill(ShieldPalette.line).frame(width: 2) }
    }
}

#if DEBUG
#Preview("Halal verdicts") {
    ScrollView {
        VStack(spacing: 12) {
            HalalVerdictCard(verdict: HalalVerdict(placeName: "Tayyabs", address: "83-89 Fieldgate Street, Whitechapel, London, E1 1JU",
                                                   level: .claimsHalal, summary: "Tayyabs says it is halal, but I found no certificate.",
                                                   evidence: [.init(source: "OpenStreetMap", detail: "diet:halal=only", url: URL(string: "https://www.openstreetmap.org/node/1"))],
                                                   questionsToAsk: ["Which certifier do you use?", "Is the meat hand-slaughtered?"]))
            HalalVerdictCard(verdict: HalalVerdict(placeName: "The Pig & Whistle", level: .notHalal, summary: "Serves pork and alcohol.", evidence: [], questionsToAsk: []))
        }.padding()
    }
    .frame(width: 460, height: 600)
    .background(ShieldPalette.bg)
}
#endif
