// Moves Nur around the screen: a small transparent panel that holds only the cat, flown along a list of legs
// (hops are arcs, walks are straight). Only the cat's own pixels take clicks; clicking it asks to skip ahead.
import AppKit
import NurCore
import SwiftUI

@MainActor
final class SpriteModel: ObservableObject {
    @Published var pose: SpriteCatPose = .sit
    @Published var facingRight = false
    @Published var since = Date()
    @Published var fur: Color = NurTheme.cream

    func set(_ p: SpriteCatPose, facingRight f: Bool) {
        if p != pose { pose = p; since = Date() }
        if f != facingRight { facingRight = f }
    }
}

struct SpriteHostView: View {
    @ObservedObject var model: SpriteModel
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            SpriteCatView(pose: model.pose, facingRight: model.facingRight, fur: model.fur, since: model.since)
                .shadow(color: .black.opacity(0.45), radius: 6, y: 5)
        }
        .buttonStyle(.plain)
        .help("Click Nur to skip ahead")
        .accessibilityLabel("Nur the cat. Click to skip ahead")
        .frame(width: ScreenCatWalker.box.width, height: ScreenCatWalker.box.height, alignment: .bottom)
    }
}

@MainActor
final class ScreenCatWalker {
    enum Ease {
        case linear, easeIn, easeOut, easeInOut
        func apply(_ t: Double) -> Double {
            switch self {
            case .linear: return t
            case .easeIn: return t * t
            case .easeOut: return 1 - (1 - t) * (1 - t)
            case .easeInOut: return t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
            }
        }
    }

    /// One move. `to == nil` stays in place (a pose held for `duration`).
    struct Leg {
        var to: CGPoint?
        var duration: TimeInterval
        var pose: SpriteCatPose
        var arc: CGFloat = 0
        var ease: Ease = .easeInOut
        var onStart: (() -> Void)?
        var onEnd: (() -> Void)?
    }

    /// The panel's size; Nur stands at its bottom centre.
    static let box = CGSize(width: 150, height: 130)

    let model = SpriteModel()
    var onTap: (() -> Void)?
    /// Where Nur's feet are, in Cocoa screen coordinates.
    private(set) var feet: CGPoint = .zero
    private var legs: [Leg] = []
    private var current: Leg?
    private var from: CGPoint = .zero
    private var started = Date()
    private var timer: Timer?
    private var panel: ScreenOverlayPanel?

    var isVisible: Bool { panel?.isVisible == true }
    /// True from the first leg until the last one has finished.
    var isRunning: Bool { current != nil || !legs.isEmpty }

    /// Shows Nur at `start` and runs `legs` in order.
    func run(from start: CGPoint, legs: [Leg], above windowNumber: Int?) {
        stop()
        model.fur = NurBus.shared.spriteFur
        feet = start
        place(start, lift: 0)
        order(above: windowNumber)
        self.legs = legs
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        nextLeg()
    }

    /// Drops whatever is left and runs these legs from where Nur is now.
    func redirect(_ legs: [Leg]) {
        guard timer != nil || isVisible else { return }
        if timer == nil {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        current = nil
        self.legs = legs
        nextLeg()
    }

    func hide() {
        stop()
        panel?.orderOut(nil)
    }

    func order(above windowNumber: Int?) {
        let p = ensurePanel()
        if let windowNumber, windowNumber > 0 { p.order(.above, relativeTo: windowNumber) } else { p.orderFront(nil) }
    }

    // MARK: Engine

    private func stop() {
        timer?.invalidate()
        timer = nil
        current = nil
        legs = []
    }

    private func nextLeg() {
        guard !legs.isEmpty else {
            current = nil
            timer?.invalidate()
            timer = nil
            return
        }
        let leg = legs.removeFirst()
        current = leg
        from = feet
        started = Date()
        let dx = (leg.to?.x ?? feet.x) - feet.x
        model.set(leg.pose, facingRight: abs(dx) > 2 ? dx > 0 : model.facingRight)
        leg.onStart?()
        if current != nil, leg.duration <= 0 { finish(leg) }
    }

    private func tick() {
        guard let leg = current else { return }
        let t = min(1, Date().timeIntervalSince(started) / max(0.001, leg.duration))
        let e = leg.ease.apply(t)
        let to = leg.to ?? from
        feet = CGPoint(x: from.x + (to.x - from.x) * e, y: from.y + (to.y - from.y) * e)
        place(feet, lift: leg.arc * 4 * t * (1 - t))
        if t >= 1 { finish(leg) }
    }

    private func finish(_ leg: Leg) {
        if let to = leg.to { feet = to }
        place(feet, lift: 0)
        current = nil
        leg.onEnd?()
        // onEnd may have hidden Nur (timer gone) or redirected (a new leg is current).
        if timer != nil, current == nil { nextLeg() }
    }

    private func place(_ p: CGPoint, lift: CGFloat) {
        let origin = CGPoint(x: (p.x - Self.box.width / 2).rounded(), y: (p.y + lift).rounded())
        ensurePanel().setFrameOrigin(origin)
    }

    private func ensurePanel() -> ScreenOverlayPanel {
        if let panel { return panel }
        let p = ScreenOverlayPanel()
        p.setFrame(NSRect(origin: .zero, size: Self.box), display: false)
        p.contentView = FirstClickHostingView(rootView: SpriteHostView(model: model) { [weak self] in self?.onTap?() })
        panel = p
        return p
    }
}
