import SwiftUI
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
