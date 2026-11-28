// Nur's own overlay windows over the browser: tile covers, the full-page cover (blind + card), and the
// choreography that sends Nur out of the island to pull the blind and sit on the card.
import AppKit
import NurCore
import SwiftUI

/// A borderless panel that never activates Nur, so the browser stays the frontmost app.
final class ScreenOverlayPanel: NSPanel {
    var allowsKey = false
    /// Scrolling over a cover still scrolls the page: wheel events go on to this browser process.
    var forwardScrollTo: pid_t = 0
    override var canBecomeKey: Bool { allowsKey }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, forwardScrollTo != 0, let cg = event.cgEvent?.copy() {
            cg.postToPid(forwardScrollTo)
            return
        }
        super.sendEvent(event)
    }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .normal
        isFloatingPanel = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle, .transient]
        becomesKeyOnlyIfNeeded = true
    }
}

/// Lets the first click on an inactive panel reach its SwiftUI buttons.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    required init(rootView: Content) {
        super.init(rootView: rootView)
        sizingOptions = []          // the panel's frame is ours; never let SwiftUI resize it
    }
    @MainActor required init?(coder: NSCoder) { fatalError("not used") }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct BlurBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

enum ScreenPalette {
    static let bg = Color(red: 0.055, green: 0.051, blue: 0.071)      // #0E0D12
    static let blind = Color(red: 0.078, green: 0.071, blue: 0.098)   // #141219
    static let rail = Color(red: 0.165, green: 0.149, blue: 0.196)    // #2A2632
    static let line = Color(red: 0.227, green: 0.208, blue: 0.259)    // #3A3542
    static let gold = Color(red: 0.949, green: 0.714, blue: 0.251)    // #F2B640
    static let cream = Color(red: 0.969, green: 0.941, blue: 0.890)   // #F7F0E3
    static let soft = Color(red: 0.867, green: 0.839, blue: 0.792)    // #DDD6CA
    static let muted = Color(red: 0.725, green: 0.698, blue: 0.651)   // #B9B2A6
    static let ink = Color(red: 0.165, green: 0.137, blue: 0.125)     // #2A2320
}

/// Faint gold crescents, the pattern on Nur's blind.
private struct CrescentPattern: View {
    var opacity = 0.07
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 56
            var y: CGFloat = 0
            while y < size.height {
                var x: CGFloat = 0
                while x < size.width {
                    let outer = Path(ellipseIn: CGRect(x: x + 17, y: y + 13, width: 13, height: 13))
                    let inner = Path(ellipseIn: CGRect(x: x + 21, y: y + 11.5, width: 11, height: 11))
                    ctx.fill(outer.subtracting(inner), with: .color(ScreenPalette.gold.opacity(opacity)))
                    ctx.fill(Path(ellipseIn: CGRect(x: x + 6.6, y: y + 42.6, width: 2.8, height: 2.8)),
                             with: .color(ScreenPalette.gold.opacity(opacity * 1.4)))
                    x += step
                }
                y += step
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Tile cover

/// Which hidden tile Nur is curled up on (at most one).
@MainActor
final class TileCatModel: ObservableObject {
    @Published var catKey: String?
    @Published var fur: Color = NurTheme.cream
}

struct TileCoverView: View {
    let style: CoverStyle
    let key: String
    @ObservedObject var cat: TileCatModel
    var onTap: () -> Void

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 170 || geo.size.height < 44
            let withCat = style == .block && cat.catKey == key && geo.size.width >= 150 && geo.size.height >= 96
            ZStack {
                BlurBackground()
                if style == .block {
                    ScreenPalette.blind.opacity(0.94)
                    CrescentPattern(opacity: 0.08)
                } else {
                    ScreenPalette.bg.opacity(0.4)
                }
                if withCat {
                    let f = min(1, (geo.size.height - 40) / 110, (geo.size.width - 16) / 132)
                    VStack(spacing: 0) {
                        SpriteCatView(pose: .curl, fur: cat.fur)
                            .scaleEffect(f, anchor: .top)
                            .frame(width: 132 * f, height: 110 * f, alignment: .top)
                            .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                                    removal: .opacity))
                        Spacer(minLength: 4)
                        chip(compact: false, text: "Nur is sitting on this one")
                    }
                    .padding(.top, 6).padding(.bottom, 10)
                } else {
                    chip(compact: compact, text: style == .block ? "Hidden by Nur" : (compact ? "Sensitive · tap" : "Sensitive news · tap to view"))
                        .padding(6)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(ScreenPalette.gold.opacity(style == .block ? 0.35 : 0.55), lineWidth: 1))
            .contentShape(Rectangle())
            .onTapGesture { onTap() }
            .animation(.spring(response: 0.45, dampingFraction: 0.68), value: withCat)
        }
    }

    @ViewBuilder private func chip(compact: Bool, text: String) -> some View {
        HStack(spacing: 6) {
            if style == .warn {
                Circle().fill(ScreenPalette.gold).frame(width: 7, height: 7)
            }
            Text(text)
        }
        .font(.system(size: compact ? 10.5 : 12.5, weight: .bold, design: .rounded))
        .foregroundStyle(ScreenPalette.cream)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, compact ? 8 : 12)
        .padding(.vertical, compact ? 4 : 6)
        .background(Capsule().fill(ScreenPalette.bg.opacity(0.92)))
        .overlay(Capsule().strokeBorder(ScreenPalette.gold.opacity(0.6), lineWidth: 1))
    }
}

// MARK: - Page cover: the blind and the card

@MainActor
final class PageCoverModel: ObservableObject {
    enum Phase { case held, blind, card }
    @Published var cover: PageCover = .none
    @Published var kids = false
    /// held: the page is frosted while Nur is on the way; blind: the blind is down; card: the card is up.
    @Published var phase: Phase = .held
    @Published var animateBlind = true
    @Published var showRoller = false
    @Published var cordPulled = false
    /// Nur sits on the card's corner (drawn by the card itself, so it follows the window).
    @Published var catSeated = false
    @Published var coveredAt = Date()
    @Published var fur: Color = NurTheme.cream
    /// The card's frame in the cover's own coordinates (top-left origin).
    var cardFrame: CGRect = .zero
}

/// Where the cord hangs from the roller, from the cover's left edge.
let blindCordX: CGFloat = 64
/// Nur on the card sits with its bottom-right this far past the card's bottom-right.
let seatOffset = CGSize(width: 58, height: 4)

struct PageCoverView: View {
    @ObservedObject var model: PageCoverModel
    var onBack: () -> Void
    var onWatch: () -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                BlurBackground()
                ScreenPalette.bg.opacity(0.8)

                ZStack(alignment: .bottom) {
                    ScreenPalette.blind
                    CrescentPattern()
                    ScreenPalette.rail.frame(height: 12)
                        .overlay(alignment: .top) { ScreenPalette.gold.opacity(0.55).frame(height: 1) }
                }
                .frame(width: geo.size.width, height: model.phase == .held ? 0 : geo.size.height, alignment: .top)
                .clipped()
                .shadow(color: .black.opacity(0.45), radius: 14, y: 10)
                .animation(model.animateBlind ? .timingCurve(0.6, 0, 0.3, 1, duration: 0.9) : nil, value: model.phase)

                if model.showRoller {
                    roller(width: geo.size.width)
                        .transition(.opacity)
                }

                card
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {}    // swallow clicks on the page behind
        .animation(.easeOut(duration: 0.25), value: model.showRoller)
    }

    private func roller(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ScreenPalette.rail.frame(width: width, height: 10)
                .overlay(alignment: .bottom) { ScreenPalette.gold.opacity(0.5).frame(height: 1) }
            RoundedRectangle(cornerRadius: 3).fill(ScreenPalette.gold)
                .frame(width: 22, height: 12).offset(x: blindCordX - 11, y: -1)
            ScreenPalette.muted.frame(width: 2, height: model.cordPulled ? 140 : 112)
                .offset(x: blindCordX - 1, y: 10)
            Circle().strokeBorder(ScreenPalette.gold, lineWidth: 3)
                .frame(width: 16, height: 16)
                .offset(x: blindCordX - 8, y: (model.cordPulled ? 150 : 122))
        }
        .animation(.easeOut(duration: 0.35), value: model.cordPulled)
        .accessibilityHidden(true)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
                Image(systemName: "shield")
                    .font(.system(size: 13, weight: .bold))
                Text(model.kids ? "NUR SHIELD · KIDS" : "NUR SHIELD")
                    .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                    .tracking(1.3)
            }
            .foregroundStyle(ScreenPalette.gold)

            Text(heading)
                .font(.system(size: 26, weight: .heavy, design: .rounded))
                .foregroundStyle(ScreenPalette.cream)
                .fixedSize(horizontal: false, vertical: true)

            message
                .font(.system(size: 14.5, design: .rounded))
                .foregroundStyle(ScreenPalette.soft)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            if let detail {
                Text(detail)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(ScreenPalette.cream.opacity(0.85))
                    .lineLimit(2)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05)))
            }

            HStack(spacing: 8) {
                chip(reason, gold: true)
                chip("Covered at \(model.coveredAt.formatted(date: .omitted, time: .shortened))", gold: false)
            }

            if model.kids {
                Text(model.cover.isSite ? "Ask a parent if you think this is a mistake." : "Ask a parent if you need to watch this.")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(ScreenPalette.gold)
            }

            HStack(spacing: 10) {
                Button(action: onBack) {
                    Text("Go back")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule().fill(ScreenPalette.gold))
                        .foregroundStyle(ScreenPalette.ink)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                if canWatch {
                    Button(action: onWatch) {
                        Text("Watch anyway")
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Capsule().strokeBorder(ScreenPalette.line, lineWidth: 1))
                            .foregroundStyle(ScreenPalette.cream)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.system(size: 14.5, weight: .heavy, design: .rounded))
            .padding(.top, 4)
        }
        .padding(.horizontal, 30).padding(.top, 26).padding(.bottom, 24)
        .frame(width: 440)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(ScreenPalette.bg))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(ScreenPalette.gold.opacity(0.4), lineWidth: 1))
        .shadow(color: .black.opacity(0.55), radius: 30, y: 14)
        .opacity(model.phase == .card ? 1 : 0)
        .scaleEffect(model.phase == .card ? 1 : 0.96, anchor: .bottom)
        .animation(.spring(response: 0.45, dampingFraction: 0.72), value: model.phase)
        .allowsHitTesting(model.phase == .card)
        .background(GeometryReader { g in
            Color.clear
                .onAppear { model.cardFrame = g.frame(in: .global) }
                .onChange(of: g.frame(in: .global)) { _, f in model.cardFrame = f }
        })
        .overlay(alignment: .bottomTrailing) {
            if model.catSeated {
                SpriteCatView(pose: .sit, fur: model.fur)
                    .offset(x: seatOffset.width, y: seatOffset.height)
                    .shadow(color: .black.opacity(0.45), radius: 6, y: 5)
                    .allowsHitTesting(false)
            }
        }
    }

    private func chip(_ text: String, gold: Bool) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(gold ? ScreenPalette.gold : ScreenPalette.muted)
            .lineLimit(1)
            .padding(.horizontal, 11).padding(.vertical, 5)
            .overlay(Capsule().strokeBorder(gold ? ScreenPalette.gold.opacity(0.6) : ScreenPalette.line, lineWidth: 1))
    }

    private var canWatch: Bool {
        if case .video(_, _, _, let style, _) = model.cover { return style == .warn && !model.kids }
        return false
    }

    private var heading: String {
        switch model.cover {
        case .site: return model.kids ? "This one's not for you" : "Nur pulled the blind on this one"
        case .video(_, _, _, .warn, _): return "Sensitive news"
        case .video: return model.kids ? "This one's not for you" : "Nur hid this video"
        case .none: return ""
        }
    }

    private var message: Text {
        switch model.cover {
        case .site(let host, _):
            if model.kids { return Text("Nur covered this website. Let's find something better to do.") }
            let h = Text(host).font(.system(size: 14, weight: .semibold, design: .monospaced)).foregroundColor(ScreenPalette.cream)
            return Text("Nur covered \(h) before it loaded.")
        case .video(_, _, let reason, let style, _):
            return Text(ScreenShieldPolicy.message(style: style, kidsMode: model.kids, reason: reason))
        case .none:
            return Text("")
        }
    }

    private var reason: String {
        switch model.cover {
        case .site(_, let r): return r
        case .video(_, _, let r, .warn, _): return r.isEmpty ? "Sensitive news" : r
        case .video(_, _, let r, _, _): return r
        case .none: return ""
        }
    }

    private var detail: String? {
        if case .video(_, let title, _, _, _) = model.cover, !title.isEmpty { return title }
        return nil
    }
}

extension PageCover {
    var isSite: Bool { if case .site = self { return true }; return false }
    /// A cover the user asked for by tapping a warned tile: it opens at once, Nur does not walk out for it.
    var isFromTile: Bool { if case .video(_, _, _, _, true) = self { return true }; return false }
    /// Same thing being covered (ignores the reason text, which can change as classification settles).
    func sameTarget(as other: PageCover) -> Bool {
        switch (self, other) {
        case (.site(let a, _), .site(let b, _)): return a == b
        case (.video(let a, _, _, let s1, _), .video(let b, _, _, let s2, _)): return a == b && s1 == s2
        case (.none, .none): return true
        default: return false
        }
    }
}

// MARK: - Layer

/// Owns the overlay panels, keeps them just above the browser window, and sends Nur out to block.
@MainActor
final class ScreenOverlayLayer {
    struct Tile: Equatable {
        var key: String
        var rect: CGRect          // Cocoa coordinates, already clipped
        var style: CoverStyle
    }

    private var tiles: [String: (panel: ScreenOverlayPanel, style: CoverStyle)] = [:]
    private var pagePanel: ScreenOverlayPanel?
    private let cover = PageCoverModel()
    private let tileCat = TileCatModel()
    private let walker = ScreenCatWalker()
    private var lastCover: PageCover = .none
    private var lastCoverEnded = Date.distantPast
    private var lastJourney = Date.distantPast
    private var away = false

    var onTileTap: ((String) -> Void)?
    var onBack: (() -> Void)?
    var onWatch: (() -> Void)?
    /// Nur left the island (true) or is back in it (false).
    var onAwayChanged: ((Bool) -> Void)?
    /// Nur walked back into the island after a block.
    var onReturned: (() -> Void)?

    private var windowNumber: Int?
    /// The browser being covered (scroll events over a cover are sent to it).
    var browserPID: pid_t = 0
    var isShowingAnything: Bool { !tiles.isEmpty || pagePanel?.isVisible == true }

    init() {
        walker.onTap = { [weak self] in self?.skipToCard() }
    }

    func hideAll() {
        for (_, t) in tiles { t.panel.orderOut(nil) }
        tiles.removeAll()
        tileCat.catKey = nil
        if pagePanel?.isVisible == true { lastCover = cover.cover; lastCoverEnded = Date() }
        pagePanel?.orderOut(nil)
        cover.cover = .none
        cover.catSeated = false
        walker.hide()
        refreshAway()
    }

    /// Shows exactly these tiles (and the page cover, if any), ordered just above `windowNumber`.
    func show(tiles wanted: [Tile], page: PageCover, pageRect: CGRect?, kidsMode: Bool, above windowNumber: Int?) {
        self.windowNumber = windowNumber
        // The page cover hides the whole page, so tiles under it are not needed (and must not sit above the modal).
        let wanted = page == .none ? wanted : []
        let keys = Set(wanted.map(\.key))
        for (k, t) in tiles where !keys.contains(k) { t.panel.orderOut(nil); tiles.removeValue(forKey: k) }
        for t in wanted {
            if let existing = tiles[t.key], existing.style == t.style {
                if existing.panel.frame != t.rect { existing.panel.setFrame(t.rect, display: false) }
                if !existing.panel.isVisible { order(existing.panel, above: windowNumber) }
                continue
            }
            tiles[t.key]?.panel.orderOut(nil)
            let p = ScreenOverlayPanel()
            p.forwardScrollTo = browserPID
            let key = t.key
            p.contentView = FirstClickHostingView(rootView: TileCoverView(style: t.style, key: key, cat: tileCat) { [weak self] in
                self?.onTileTap?(key)
            })
            p.setFrame(t.rect, display: false)
            order(p, above: windowNumber)
            tiles[t.key] = (p, t.style)
        }
        placeTileCat(wanted)

        if page != .none, let pageRect {
            let panel = ensurePagePanel()
            if panel.frame != pageRect { panel.setFrame(pageRect, display: true) }
            if !panel.isVisible || cover.cover == .none {
                cover.kids = kidsMode
                if !panel.isVisible { order(panel, above: windowNumber) }
                begin(page)
            } else {
                if !page.sameTarget(as: cover.cover) { cover.coveredAt = Date() }
                if page != cover.cover { cover.cover = page }
                if cover.kids != kidsMode { cover.kids = kidsMode }
            }
        } else if let panel = pagePanel, panel.isVisible {
            end(panel)
        }
        if walker.isVisible, let p = pagePanel, p.isVisible { walker.order(above: p.windowNumber) }
        refreshAway()
    }

    /// Re-stacks every panel just above the browser window (after the browser came to the front).
    func restack(above windowNumber: Int?) {
        for (_, t) in tiles where t.panel.isVisible { order(t.panel, above: windowNumber) }
        if let p = pagePanel, p.isVisible { order(p, above: windowNumber) }
        if walker.isVisible { walker.order(above: pagePanel?.isVisible == true ? pagePanel?.windowNumber : windowNumber) }
    }

    /// Moves tiles while scrolling (no new panels).
    func move(_ frames: [String: CGRect?]) {
        for (k, r) in frames {
            guard let t = tiles[k] else { continue }
            if let r {
                if t.panel.frame != r { t.panel.setFrame(r, display: false) }
                if !t.panel.isVisible { order(t.panel, above: windowNumber) }
            } else if t.panel.isVisible {
                t.panel.orderOut(nil)
            }
        }
    }

    func movePage(_ r: CGRect) {
        if let p = pagePanel, p.isVisible, p.frame != r { p.setFrame(r, display: true) }
    }

    private func order(_ panel: NSPanel, above windowNumber: Int?) {
        if let windowNumber { panel.order(.above, relativeTo: windowNumber) } else { panel.orderFront(nil) }
    }

    private func ensurePagePanel() -> ScreenOverlayPanel {
        if let pagePanel { return pagePanel }
        let p = ScreenOverlayPanel()
        p.allowsKey = true
        p.forwardScrollTo = 0      // the page behind a full cover stays put
        p.contentView = FirstClickHostingView(rootView: PageCoverView(
            model: cover,
            onBack: { [weak self] in self?.onBack?() },
            onWatch: { [weak self] in self?.onWatch?() }))
        pagePanel = p
        return p
    }

    // MARK: Nur on a hidden tile

    /// Nur curls up on the top-most hidden tile and stays there until it scrolls away, then hops to the next one.
    private func placeTileCat(_ wanted: [Tile]) {
        let blocks = wanted.filter { $0.style == .block && $0.rect.width >= 150 && $0.rect.height >= 96 }
        var next = tileCat.catKey
        if next == nil || !blocks.contains(where: { $0.key == next }) {
            next = blocks.max(by: { $0.rect.maxY < $1.rect.maxY })?.key
        }
        guard next != tileCat.catKey else { return }
        tileCat.fur = NurBus.shared.spriteFur
        withAnimation(.spring(response: 0.45, dampingFraction: 0.68)) { tileCat.catKey = next }
    }

    // MARK: The walk

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func begin(_ page: PageCover) {
        walker.hide()
        cover.fur = NurBus.shared.spriteFur
        let again = page.sameTarget(as: lastCover) && Date().timeIntervalSince(lastCoverEnded) < 600
        if !again { cover.coveredAt = Date() }
        cover.cover = page
        cover.cordPulled = false
        cover.showRoller = false
        // Already seen this one a moment ago, a cover the user opened from a tile, or Reduce motion: no walk.
        if again || page.isFromTile || reduceMotion {
            cover.animateBlind = false
            cover.phase = .card
            cover.catSeated = true
            return
        }
        cover.animateBlind = true
        cover.phase = .held
        cover.catSeated = false
        // Wait one layout pass so the card's frame (Nur's seat) is known.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self, self.cover.cover.sameTarget(as: page), self.cover.phase == .held else { return }
            self.walkOut()
        }
    }

    /// Nur hops out of the notch, walks along the roller, tugs the cord and hops onto the card.
    private func walkOut() {
        guard let panel = pagePanel, panel.isVisible else { return }
        let page = panel.frame
        let screen = screenFor(page)
        let notchX = screen.midX
        let start = CGPoint(x: notchX, y: screen.maxY + 24)
        let seat = seatFeet(in: page)
        let short = Date().timeIntervalSince(lastJourney) < 600 || page.width < 640 || page.height < 420
        lastJourney = Date()

        let arrive = { [weak self] in
            guard let self else { return }
            self.cover.phase = .card
            self.cover.catSeated = true
            // The card draws Nur now; hide the sprite on the next pass so there is no gap.
            DispatchQueue.main.async { if self.cover.catSeated { self.walker.hide(); self.refreshAway() } }
        }

        if short {
            cover.animateBlind = false
            cover.phase = .blind
            walker.run(from: start, legs: [
                .init(to: seat, duration: 0.95, pose: .hop, arc: 70, ease: .easeOut, onEnd: arrive),
            ], above: panel.windowNumber)
            refreshAway()
            return
        }

        let walkY = page.maxY - 104
        let entry = CGPoint(x: min(max(notchX, page.minX + 120), page.maxX - 90), y: walkY)
        let corner = CGPoint(x: page.minX + 110, y: walkY)
        let tug = CGPoint(x: page.minX + blindCordX - 25.6, y: page.maxY - 219)
        let walkTime = min(2.2, max(0.35, abs(entry.x - corner.x) / 380))
        walker.run(from: start, legs: [
            .init(to: entry, duration: 0.65, pose: .hop, arc: 36, ease: .easeOut,
                  onStart: { [weak self] in self?.cover.showRoller = true }),
            .init(to: corner, duration: walkTime, pose: .walk, ease: .linear),
            .init(to: tug, duration: 0.45, pose: .hop, arc: 26, ease: .easeOut),
            .init(to: nil, duration: 1.15, pose: .tug, onStart: { [weak self] in
                guard let self else { return }
                self.cover.cordPulled = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    if self.cover.phase == .held { self.cover.phase = .blind }
                }
            }),
            .init(to: seat, duration: 0.85, pose: .hop, arc: 120, ease: .easeInOut, onEnd: arrive),
        ], above: panel.windowNumber)
        refreshAway()
    }

    /// Clicking Nur on the way: straight onto the card.
    private func skipToCard() {
        guard let panel = pagePanel, panel.isVisible, !cover.catSeated, walker.isRunning else { return }
        cover.animateBlind = false
        cover.phase = .blind
        cover.showRoller = false
        let seat = seatFeet(in: panel.frame)
        walker.redirect([
            .init(to: seat, duration: 0.5, pose: .hop, arc: 50, ease: .easeOut, onEnd: { [weak self] in
                guard let self else { return }
                self.cover.phase = .card
                self.cover.catSeated = true
                DispatchQueue.main.async { if self.cover.catSeated { self.walker.hide(); self.refreshAway() } }
            }),
        ])
    }

    /// The cover is gone (Go back, or the page changed): Nur waves and goes home to the notch.
    private func end(_ panel: ScreenOverlayPanel) {
        let page = panel.frame
        let seated = cover.catSeated
        let walking = walker.isVisible
        let from = seated ? seatFeet(in: page) : walker.feet
        lastCover = cover.cover
        lastCoverEnded = Date()
        panel.orderOut(nil)
        cover.cover = .none
        cover.catSeated = false
        cover.showRoller = false
        guard (seated || walking), !reduceMotion else {
            walker.hide()
            refreshAway()
            if seated { onReturned?() }
            return
        }
        let screen = screenFor(page)
        let home = CGPoint(x: screen.midX, y: screen.maxY + 30)
        var legs: [ScreenCatWalker.Leg] = []
        if seated { legs.append(.init(to: nil, duration: 0.75, pose: .wave)) }
        legs.append(.init(to: home, duration: 0.95, pose: .hop, arc: 90, ease: .easeIn, onEnd: { [weak self] in
            guard let self else { return }
            self.walker.hide()
            self.refreshAway()
            self.onReturned?()
        }))
        if walking { walker.redirect(legs) } else { walker.run(from: from, legs: legs, above: windowNumber) }
        refreshAway()
    }

    /// Nur's feet when sitting on the card, in screen coordinates.
    private func seatFeet(in page: CGRect) -> CGPoint {
        var card = cover.cardFrame
        if card.isEmpty {   // not measured yet: the card is centred, about 440 × 300
            card = CGRect(x: (page.width - 440) / 2, y: (page.height - 300) / 2, width: 440, height: 300)
        }
        let size = SpriteCatPose.sit.size
        let x = page.minX + card.maxX + seatOffset.width - size.width / 2
        let y = page.maxY - (card.maxY + seatOffset.height)
        return CGPoint(x: x, y: y)
    }

    private func screenFor(_ r: CGRect) -> CGRect {
        let mid = CGPoint(x: r.midX, y: r.midY)
        return (NSScreen.screens.first { $0.frame.contains(mid) } ?? NSScreen.main ?? NSScreen.screens.first)?.frame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func refreshAway() {
        let now = walker.isVisible || cover.catSeated || tileCat.catKey != nil
        guard now != away else { return }
        away = now
        onAwayChanged?(now)
    }
}
