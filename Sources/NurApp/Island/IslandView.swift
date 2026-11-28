import SwiftUI
import UniformTypeIdentifiers
import NurCore
import NurCat
import NurSalah
import NurShield

/// Notch silhouette: flat top that flares into the menu bar with concave "ears", rounded bottom.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let t = min(topRadius, r.width / 4)
        let b = min(bottomRadius, (r.height - t) / 2, (r.width - 2 * t) / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t), control: CGPoint(x: r.minX + t, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + t + b, y: r.maxY), control: CGPoint(x: r.minX + t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - b), control: CGPoint(x: r.maxX - t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct IslandRootView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var bus = NurBus.shared

    private var state: IslandState { bus.island }

    private var radii: (CGFloat, CGFloat) {
        switch state {
        case .rest: return (model.geometry.hasNotch ? 6 : 0, model.geometry.hasNotch ? 10 : 14)
        case .peek: return (12, 28)
        case .expanded: return (14, 34)
        }
    }

    var body: some View {
        let size = model.geometry.size(for: state)
        let shape = NotchShape(topRadius: radii.0, bottomRadius: radii.1)
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                shape.fill(Color.black)
                content
                    .padding(.horizontal, state == .rest ? 0 : radii.0)   // keep clear of the flared "ears"
                    .frame(width: size.width, height: size.height, alignment: .top)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(shape)
            .overlay(shape.stroke(NurTheme.gold.opacity(model.dropTargeted ? 0.9 : 0), lineWidth: 2))
            .shadow(color: .black.opacity(state == .rest ? 0 : 0.45), radius: 18, y: 8)
            .contentShape(shape)
            .onDrop(of: [.url, .fileURL, .plainText, .utf8PlainText, .text], isTargeted: $model.dropTargeted) { providers in
                handleDrop(providers)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.42, dampingFraction: 0.72), value: state)
        .animation(.easeOut(duration: 0.2), value: model.dropTargeted)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .rest:
            RestContent(model: model)
                .transition(.opacity)
        case .peek:
            PeekContent(model: model)
                .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.92, anchor: .top)).animation(.spring(response: 0.4, dampingFraction: 0.8).delay(0.05)),
                                        removal: .opacity.animation(.easeOut(duration: 0.12))))
        case .expanded:
            ChatView(island: model)
                .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.08)),
                                        removal: .opacity.animation(.easeOut(duration: 0.1))))
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let p = providers.first else { return false }
        let deliver: @Sendable (String) -> Void = { s in
            Task { @MainActor in
                NurBus.shared.island = .expanded
                ChatStore.shared.askAbout(dropped: s)
            }
        }
        if p.canLoadObject(ofClass: URL.self) {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                if url.isFileURL, let text = try? String(contentsOf: url, encoding: .utf8) {
                    deliver(String(text.prefix(4000)))
                } else {
                    deliver(url.absoluteString)
                }
            }
            return true
        }
        if p.canLoadObject(ofClass: NSString.self) {
            _ = p.loadObject(ofClass: NSString.self) { s, _ in
                if let s = s as? String { deliver(s) }
            }
            return true
        }
        return false
    }
}

// MARK: - Rest

struct RestContent: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var bus = NurBus.shared
    @ObservedObject var salah = SalahController.shared
    @ObservedObject var shield = ScreenShield.shared

    var body: some View {
        let g = model.geometry
        HStack(spacing: 0) {
            Group {
                if shield.catAway {
                    // Nur is out blocking something: an empty seat until it walks back in.
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(NurTheme.gold.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                        .frame(width: 24, height: 20)
                        .transition(.opacity)
                        .accessibilityLabel("Nur is out blocking something")
                } else {
                    LiveCat(size: 26).transition(.opacity)
                }
            }
            .frame(width: 60, height: g.notchHeight)
            .animation(.easeOut(duration: 0.2), value: shield.catAway)
            Spacer(minLength: g.notchWidth)
            TickerText(text: tickerText)
                .padding(.trailing, 6)
                .frame(width: 60, height: g.notchHeight)
        }
        .frame(height: g.notchHeight)
        .contentShape(Rectangle())
        .onTapGesture { model.setState(.expanded) }
    }

    private var tickerText: String {
        if let note = shield.islandNote { return note }
        if !bus.restingTicker.isEmpty { return bus.restingTicker }
        guard let next = salah.next else { return "" }
        return "\(next.name) \(Countdown.short(to: next.time))"
    }
}

/// Gold ticker; wraps onto two lines ("Maghrib" / "42m") when it would not fit beside the notch.
struct TickerText: View {
    let text: String
    var body: some View {
        let parts = text.split(separator: " ", maxSplits: 1).map(String.init)
        Group {
            if text.count > 7, parts.count == 2 {
                VStack(spacing: -1) {
                    Text(parts[0]).font(NurFont.rounded(9.5, .semibold))
                    Text(parts[1]).font(NurFont.rounded(10, .bold)).monospacedDigit()
                }
            } else {
                Text(text).font(NurFont.rounded(11, .bold)).monospacedDigit()
            }
        }
        .foregroundStyle(NurTheme.gold)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

enum Countdown {
    static func short(to date: Date, now: Date = Date()) -> String {
        let mins = max(0, Int(ceil(date.timeIntervalSince(now) / 60)))
        if mins >= 60 { return "\(mins / 60)h\(mins % 60 > 0 ? " \(mins % 60)m" : "")" }
        return "\(mins)m"
    }
    static func long(to date: Date, now: Date = Date()) -> String {
        let secs = max(0, Int(date.timeIntervalSince(now)))
        let h = secs / 3600, m = (secs % 3600) / 60, s = secs % 60
        if h > 0 { return "in \(h)h \(m)m" }
        if m >= 10 { return "in \(m)m" }
        return String(format: "in %d:%02d", m, s)
    }
}

// MARK: - Peek

struct PeekContent: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var bus = NurBus.shared
    @ObservedObject var salah = SalahController.shared
    @ObservedObject var radar = HalalRadar.shared

    private static let timeFmt: DateFormatter = { let f = DateFormatter(); f.timeStyle = .short; return f }()

    var body: some View {
        if let a = radar.alert {
            HalalAlertCard(alert: a)
                .padding(.horizontal, 24)
                .padding(.top, model.geometry.notchHeight + 6)
                .padding(.bottom, 14)
        } else if let d = model.breakSuggestion {
            BreakCard(model: model, dhikr: d)
                .padding(.horizontal, 24)
                .padding(.top, model.geometry.notchHeight + 6)
                .padding(.bottom, 14)
        } else {
            normalBody
        }
    }

    private var normalBody: some View {
        HStack(alignment: .center, spacing: 14) {
            LiveCat(size: 108, onTap: { model.pet() })
                .frame(width: 120, height: 120)
                .overlay(alignment: .bottom) { DhikrPill(model: model).offset(y: 10) }

            Group {
                switch model.pane {
                case .prayer: prayerInfo
                case .qibla: qibla
                case .masjids: MasjidPeekPane()
                case .halal: HalalPeekPane(model: model)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { model.setState(.expanded) }

            VStack(alignment: .trailing, spacing: 5) {
                PeekButton(title: "Ask Nur", icon: "bubble.left.and.text.bubble.right.fill", primary: true, verticalPadding: 5) {
                    model.setState(.expanded)
                }
                paneButton(.halal, title: "Halal check", icon: "fork.knife")
                paneButton(.qibla, title: "Qibla", icon: "location.north.line.fill")
                paneButton(.masjids, title: "Masjids", icon: "building.columns.fill")
            }
            .frame(width: 132)
        }
        .padding(.horizontal, 24)
        .padding(.top, model.geometry.notchHeight + 2)
        .padding(.bottom, 14)
    }

    /// Shows `pane` in the middle; tapping again goes back to the next prayer.
    private func paneButton(_ pane: IslandModel.PeekPane, title: String, icon: String) -> some View {
        let active = model.pane == pane
        return PeekButton(title: active ? "Prayer" : title, icon: active ? "clock" : icon, verticalPadding: 5) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { model.pane = active ? .prayer : pane }
        }
    }

    private var prayerInfo: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("NEXT PRAYER").font(NurFont.rounded(10, .bold)).kerning(1.2).foregroundStyle(NurTheme.muted)
                    if bus.kidsMode { Badge(text: "Kids", icon: "star.fill") }
                }
                if let next = salah.next {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(next.name).font(NurFont.rounded(30, .bold)).foregroundStyle(NurTheme.cream)
                        Text(Countdown.long(to: next.time, now: ctx.date))
                            .font(NurFont.rounded(15, .semibold)).foregroundStyle(NurTheme.gold).monospacedDigit()
                    }
                    Text("at \(Self.timeFmt.string(from: next.time))")
                        .font(NurFont.rounded(12, .medium)).foregroundStyle(NurTheme.cream.opacity(0.8))
                } else {
                    Text("Prayer times loading…").font(NurFont.rounded(18, .semibold)).foregroundStyle(NurTheme.cream)
                }
                HStack(spacing: 6) {
                    Image(systemName: "moon.stars.fill").font(.system(size: 10)).foregroundStyle(NurTheme.gold)
                    Text(salah.hijriDateText.isEmpty ? "—" : salah.hijriDateText)
                    Text("·")
                    Text(Self.timeFmt.string(from: ctx.date)).monospacedDigit()
                }
                .font(NurFont.rounded(11)).foregroundStyle(NurTheme.muted)
                .lineLimit(1)
            }
        }
    }

    private var qibla: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(NurTheme.line, lineWidth: 1.5)
                Text("N").font(NurFont.rounded(9, .bold)).foregroundStyle(NurTheme.muted).offset(y: -30)
                Image(systemName: "location.north.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(NurTheme.gold)
                    .rotationEffect(.degrees(salah.qiblaBearing))
                    .animation(.spring(response: 0.8, dampingFraction: 0.6), value: salah.qiblaBearing)
            }
            .frame(width: 76, height: 76)
            VStack(alignment: .leading, spacing: 3) {
                Text("QIBLA").font(NurFont.rounded(10, .bold)).kerning(1.2).foregroundStyle(NurTheme.muted)
                Text("\(Int(salah.qiblaBearing.rounded()))°").font(NurFont.rounded(28, .bold)).foregroundStyle(NurTheme.cream)
                Text("from true north (\(Self.compass(salah.qiblaBearing)))")
                    .font(NurFont.rounded(11)).foregroundStyle(NurTheme.muted)
            }
        }
    }

    static func compass(_ deg: Double) -> String {
        let dirs = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let i = Int(((deg.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) + 22.5) / 45) % 8
        return dirs[i]
    }
}

struct DhikrPill: View {
    @ObservedObject var model: IslandModel
    var body: some View {
        Menu {
            Section("Count this dhikr") {
                ForEach(Dhikr.all) { d in
                    Button {
                        model.choose(d)
                    } label: {
                        if d.id == model.dhikr.id {
                            Label("\(d.name)  ·  \(d.target)×", systemImage: "checkmark")
                        } else {
                            Text("\(d.name)  ·  \(d.target)×")
                        }
                    }
                }
            }
            Divider()
            Button("Reset count") { model.resetDhikr() }
        } label: {
            pillLabel
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("\(model.dhikr.transliteration): \(model.dhikr.meaning). Click to change the dhikr.")
    }

    private var pillLabel: some View {
        HStack(spacing: 5) {
            ZStack {
                Circle().stroke(NurTheme.line, lineWidth: 2)
                Circle().trim(from: 0, to: CGFloat(model.dhikrInPhase) / CGFloat(max(1, model.dhikrPhaseTarget)))
                    .stroke(NurTheme.gold, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 11, height: 11)
            Text(model.dhikrCount == 0 ? "\(model.dhikrPhase) · tap cat" : "\(model.dhikrPhase) \(model.dhikrInPhase)/\(model.dhikrPhaseTarget)")
                .font(NurFont.rounded(10, .semibold))
                .foregroundStyle(model.dhikrPhaseDone ? NurTheme.notch : NurTheme.cream)
                .monospacedDigit()
                .lineLimit(1)
            Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                .foregroundStyle(model.dhikrPhaseDone ? NurTheme.notch : NurTheme.muted)
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Capsule().fill(model.dhikrPhaseDone ? NurTheme.gold : NurTheme.card))
        .overlay(Capsule().stroke(NurTheme.line, lineWidth: 1))
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: model.dhikrCount)
    }
}

/// "You've been working for a while…" with a recommended dhikr.
struct BreakCard: View {
    @ObservedObject var model: IslandModel
    let dhikr: Dhikr

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            LiveCat(size: 96)
                .frame(width: 104, height: 104)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("You've been working for \(BreakReminder.shared.workedMinutes) min")
                        .font(NurFont.rounded(17, .bold)).foregroundStyle(NurTheme.cream)
                    Spacer()
                    Button {
                        BreakReminder.shared.finished()
                        model.breakSuggestion = nil
                        model.setState(.rest)
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(NurTheme.muted)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss")
                }
                Text("How about a short break? Rest your eyes, stretch, and try this dhikr:")
                    .font(NurFont.rounded(12)).foregroundStyle(NurTheme.muted)
                VStack(alignment: .leading, spacing: 3) {
                    Text(dhikr.arabic)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(NurTheme.gold)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .environment(\.layoutDirection, .rightToLeft)
                    Text(dhikr.transliteration).font(NurFont.rounded(13, .semibold)).foregroundStyle(NurTheme.cream)
                    Text("\(dhikr.meaning). \(dhikr.virtue)")
                        .font(NurFont.rounded(11)).foregroundStyle(NurTheme.cream.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(dhikr.source) · \(dhikr.target)×")
                        .font(NurFont.rounded(10, .semibold)).foregroundStyle(NurTheme.muted)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(NurTheme.card))
                HStack(spacing: 8) {
                    PeekButton(title: "Start dhikr", icon: "hand.tap.fill", primary: true) {
                        model.choose(dhikr)
                        model.breakSuggestion = nil
                        BreakReminder.shared.finished()
                    }
                    PeekButton(title: "Another", icon: "arrow.triangle.2.circlepath") {
                        model.breakSuggestion = BreakReminder.shared.nextSuggestion()
                    }
                    PeekButton(title: "In 10 min", icon: "clock") {
                        BreakReminder.shared.snooze(minutes: 10)
                        model.breakSuggestion = nil
                        model.setState(.rest)
                    }
                }
            }
        }
    }
}

struct PeekButton: View {
    let title: String
    let icon: String
    var primary = false
    var verticalPadding: CGFloat = 7
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11, weight: .bold))
                Text(title).font(NurFont.rounded(12, .semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(primary ? NurTheme.notch : NurTheme.cream)
            .padding(.horizontal, 11).padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(primary ? NurTheme.gold : (hover ? NurTheme.line : NurTheme.card)))
            .overlay(Capsule().stroke(NurTheme.line, lineWidth: primary ? 0 : 1))
            .scaleEffect(hover ? 1.03 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}
