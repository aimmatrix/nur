// Nur's own overlay windows over the browser: tile covers and the full-page cover with the cat modal.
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
    static let gold = Color(red: 0.949, green: 0.714, blue: 0.251)    // #F2B640
    static let cream = Color(red: 0.969, green: 0.941, blue: 0.890)   // #F7F0E3
}

// MARK: - Tile cover

struct TileCoverView: View {
    let style: CoverStyle
    var onTap: () -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack {
                BlurBackground()
                ScreenPalette.bg.opacity(style == .block ? 0.86 : 0.5)
                chip(compact: geo.size.width < 170 || geo.size.height < 44)
                    .padding(6)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(ScreenPalette.gold.opacity(style == .block ? 0.35 : 0.55), lineWidth: 1))
            .contentShape(Rectangle())
            .onTapGesture { onTap() }
        }
    }

    @ViewBuilder private func chip(compact: Bool) -> some View {
        HStack(spacing: 6) {
            if style == .block {
                NurCatProvider.shared.view(.covering, size: compact ? 16 : 22)
                Text("Hidden by Nur")
            } else {
                Circle().fill(ScreenPalette.gold).frame(width: 7, height: 7)
                Text(compact ? "Sensitive · tap" : "Sensitive news · tap to view")
            }
        }
        .font(.system(size: compact ? 10.5 : 12.5, weight: .semibold, design: .rounded))
        .foregroundStyle(ScreenPalette.cream)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, compact ? 8 : 12)
        .padding(.vertical, compact ? 4 : 7)
        .background(Capsule().fill(ScreenPalette.bg.opacity(0.92)))
        .overlay(Capsule().strokeBorder(ScreenPalette.gold.opacity(0.6), lineWidth: 1))
    }
}

// MARK: - Page cover + modal

struct PageCoverView: View {
    let cover: PageCover
    let kidsMode: Bool
    var onBack: () -> Void
    var onWatch: () -> Void

    var body: some View {
        ZStack {
            BlurBackground()
            ScreenPalette.bg.opacity(0.78)
            card.padding(24)
        }
        .contentShape(Rectangle())
        .onTapGesture {}    // swallow clicks on the page behind
    }

    private var card: some View {
        VStack(spacing: 12) {
            NurCatProvider.shared.view(catMood, size: 92)
            Text(heading)
                .font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(ScreenPalette.cream)
            Text(message)
                .font(.system(size: 14, design: .rounded)).foregroundStyle(ScreenPalette.cream.opacity(0.85))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let detail {
                Text(detail)
                    .font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(ScreenPalette.gold)
                    .multilineTextAlignment(.center).lineLimit(3)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05)))
            }
            if kidsMode {
                Text(cover.isSite ? "Ask a parent if you think this is a mistake." : "Ask a parent if you need to watch this.")
                    .font(.system(size: 12.5, design: .rounded)).foregroundStyle(ScreenPalette.cream.opacity(0.7))
            }
            HStack(spacing: 10) {
                Button(action: onBack) {
                    Text("Go back").frame(minWidth: 110).padding(.vertical, 9)
                        .background(Capsule().fill(ScreenPalette.gold))
                        .foregroundStyle(ScreenPalette.bg)
                }
                .buttonStyle(.plain)
                if canWatch {
                    Button(action: onWatch) {
                        Text("Watch anyway").frame(minWidth: 110).padding(.vertical, 9)
                            .background(Capsule().strokeBorder(ScreenPalette.cream.opacity(0.4), lineWidth: 1))
                            .foregroundStyle(ScreenPalette.cream)
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .padding(.top, 4)
        }
        .padding(.horizontal, 28).padding(.vertical, 24)
        .frame(maxWidth: 440)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(ScreenPalette.bg))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(ScreenPalette.gold.opacity(0.45), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 10)
    }

    private var canWatch: Bool {
        if case .video(_, _, _, let style, _) = cover { return style == .warn && !kidsMode }
        return false
    }

    private var catMood: NurMood {
        if case .video(_, _, _, .warn, _) = cover { return .unsure }
        return .covering
    }

    private var heading: String {
        switch cover {
        case .site: return "Nur blocked this site"
        case .video(_, _, _, .warn, _): return "Sensitive news"
        default: return "Hidden by Nur"
        }
    }

    private var message: String {
        switch cover {
        case .site(_, let reason): return "This website is blocked: \(reason)."
        case .video(_, _, let reason, let style, _): return ScreenShieldPolicy.message(style: style, kidsMode: kidsMode, reason: reason)
        case .none: return ""
        }
    }

    private var detail: String? {
        switch cover {
        case .site(let host, _): return host
        case .video(_, let title, _, _, _): return title.isEmpty ? nil : title
        case .none: return nil
        }
    }
}

extension PageCover {
    var isSite: Bool { if case .site = self { return true }; return false }
}

// MARK: - Layer

/// Owns the overlay panels and keeps them just above the browser window.
@MainActor
final class ScreenOverlayLayer {
    struct Tile: Equatable {
        var key: String
        var rect: CGRect          // Cocoa coordinates, already clipped
        var style: CoverStyle
    }

    private var tiles: [String: (panel: ScreenOverlayPanel, style: CoverStyle)] = [:]
    private var pagePanel: ScreenOverlayPanel?
    private var pageCover: PageCover = .none
    private var pageKids = false
    var onTileTap: ((String) -> Void)?
    var onBack: (() -> Void)?
    var onWatch: (() -> Void)?

    private var windowNumber: Int?
    /// The browser being covered (scroll events over a cover are sent to it).
    var browserPID: pid_t = 0
    var isShowingAnything: Bool { !tiles.isEmpty || pagePanel?.isVisible == true }

    func hideAll() {
        for (_, t) in tiles { t.panel.orderOut(nil) }
        tiles.removeAll()
        pagePanel?.orderOut(nil)
        pageCover = .none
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
            p.contentView = FirstClickHostingView(rootView: TileCoverView(style: t.style) { [weak self] in self?.onTileTap?(key) })
            p.setFrame(t.rect, display: false)
            order(p, above: windowNumber)
            tiles[t.key] = (p, t.style)
        }

        if page != .none, let pageRect {
            let panel = pagePanel ?? ScreenOverlayPanel()
            panel.allowsKey = true
            panel.forwardScrollTo = 0      // the page behind a full cover stays put
            pagePanel = panel
            if page != pageCover || pageKids != kidsMode {
                panel.contentView = FirstClickHostingView(rootView: PageCoverView(
                    cover: page, kidsMode: kidsMode,
                    onBack: { [weak self] in self?.onBack?() },
                    onWatch: { [weak self] in self?.onWatch?() }))
                pageCover = page; pageKids = kidsMode
            }
            if panel.frame != pageRect { panel.setFrame(pageRect, display: true) }
            if !panel.isVisible { order(panel, above: windowNumber) }
        } else {
            pagePanel?.orderOut(nil)
            pageCover = .none
        }
    }

    /// Re-stacks every panel just above the browser window (after the browser came to the front).
    func restack(above windowNumber: Int?) {
        for (_, t) in tiles where t.panel.isVisible { order(t.panel, above: windowNumber) }
        if let p = pagePanel, p.isVisible { order(p, above: windowNumber) }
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
}
