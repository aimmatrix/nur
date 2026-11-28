import AppKit
import NurCore
import SwiftUI

public struct NurCatView: View {
    private let mood: NurMood
    private let appearance: NurAppearance
    private let size: CGFloat
    private let gaze: CGPoint?
    private let onPet: (() -> Void)?
    private let previewActivity: NurIdleActivity?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animation: CatAnimation
    @State private var activity: NurIdleActivity
    @State private var appeared = false
    @State private var windowVisible = false
    @State private var petUntil: Date?
    @State private var cursorGaze: CGPoint?
    @State private var stroke = PetStroke()
    @State private var interaction = CatInteraction()
    @State private var huntToken = 0
    @State private var idleEpoch = 0

    public init(
        mood: NurMood, appearance: NurAppearance = .default, size: CGFloat = 120,
        gaze: CGPoint? = nil, onPet: (() -> Void)? = nil
    ) {
        self.init(mood: mood, appearance: appearance, size: size, gaze: gaze,
                  onPet: onPet, previewActivity: nil)
    }

    @_spi(Preview) public init(
        mood: NurMood, appearance: NurAppearance = .default, size: CGFloat = 120,
        gaze: CGPoint? = nil, onPet: (() -> Void)? = nil, previewActivity: NurIdleActivity?
    ) {
        self.mood = mood
        self.appearance = appearance
        self.size = max(1, size)
        self.gaze = gaze
        self.onPet = onPet
        self.previewActivity = previewActivity
        let first = previewActivity ?? .sleep
        _activity = State(initialValue: first)
        _animation = State(initialValue: CatAnimation(mood: mood, activity: first))
    }

    private var visible: Bool { appeared && windowVisible }
    private var compact: Bool { size <= 40 }
    private var frameInterval: TimeInterval {
        if reduceMotion { return 1.0 / 10 }
        if compact { return 1.0 / 15 }
        return 1.0 / (size >= 240 ? 30 : 24)
    }

    private var idleSchedule: IdleSchedule {
        IdleSchedule(enabled: visible && mood == .idle && previewActivity == nil, kitten: appearance.kitten,
                     epoch: idleEpoch)
    }

    /// Praying, covering its eyes or swatting a bad video: the cat stays on task and ignores the cursor.
    private var responsive: Bool { ![.prayer, .covering, .hiss].contains(mood) }
    private var napping: Bool { petUntil == nil && ((mood == .idle && activity == .sleep) || mood == .sleepy) }
    private var canWake: Bool { petUntil == nil && mood == .idle && activity == .sleep && idleSchedule.enabled }
    private var canHunt: Bool {
        visible && responsive && petUntil == nil && ((mood == .idle && activity != .sleep) || mood == .waking)
    }

    public var body: some View {
        lifecycle(pointer(artwork))
    }

    private var artwork: some View {
        TimelineView(.animation(minimumInterval: frameInterval, paused: !visible)) { timeline in
            let now = timeline.date
            let pose = interaction.shaped(
                animation.pose(at: now, reduced: reduceMotion, kitten: appearance.kitten), at: now,
                mood: animation.mood, activity: animation.activity, reduced: reduceMotion
            )
            let overlay = interaction.overlay(at: now, purring: animation.mood == .purring)
            let speed = reduceMotion ? 0.62 : 1
            let time = max(0, now.timeIntervalSince(animation.started)) * speed
            let outgoingTime = max(0, now.timeIntervalSince(animation.previousEffectStarted)) * speed
            Canvas { context, extent in
                CatArtwork(appearance: appearance, compact: compact).draw(
                    in: context, size: extent, pose: pose, gaze: gaze ?? cursorGaze,
                    effect: animation.effect, outgoing: animation.previousEffect,
                    progress: animation.transition(at: now, reduced: reduceMotion), time: time,
                    outgoingTime: outgoingTime, reduced: reduceMotion, overlay: overlay
                )
            }
        }
        .frame(width: size, height: size)
        .background {
            WindowBridge(update: { windowVisible = $0 }, click: { tap(at: $0) })
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func pointer(_ content: some View) -> some View {
        content
            .contentShape(Rectangle())
                .onContinuousHover { phase in
                switch phase {
                case .active(let point): hover(at: point)
                case .ended:
                    cursorGaze = nil
                    if gaze == nil { noteGaze(nil) }
                    stroke = PetStroke()
                    interaction.overCat = false
                    interaction.napHover = nil
                }
            }
            .onChange(of: gaze) { _, next in noteGaze(next) }
            .accessibilityLabel("Nur the cat")
            .accessibilityValue(petUntil == nil ? mood.rawValue : "purring")
            .accessibilityAction(named: "Pet Nur") { if responsive { pet(at: Date()) } }
            .accessibilityAction(named: "Boop Nur") { handleTap(art: CGPoint(x: 92, y: 88)) }
            .onAppear { appeared = true }
            .onDisappear {
                appeared = false
                petUntil = nil
                cursorGaze = nil
                stroke = PetStroke()
                interaction = CatInteraction()
                updateAnimation()
            }
    }

    private func lifecycle(_ content: some View) -> some View {
        content
            .onChange(of: mood) { _, next in
                if next == .idle { activity = previewActivity ?? .sleep }
                updateAnimation()
            }
            .onChange(of: previewActivity) { _, next in
                activity = next ?? .sleep
                updateAnimation()
            }
            .task(id: idleSchedule) {
                guard idleSchedule.enabled else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(activity.duration)) }
                    catch { return }
                    guard !Task.isCancelled else { return }
                    activity = NurIdleActivity.next(after: activity, kitten: idleSchedule.kitten)
                    updateAnimation()
                }
            }
            .task(id: petUntil) {
                guard let deadline = petUntil else { return }
                do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) }
                catch { return }
                guard petUntil == deadline, !Task.isCancelled else { return }
                petUntil = nil
                updateAnimation()
            }
            .task(id: interaction.napHover) {
                // Leave the cursor resting on a sleeping cat and it wakes up for you.
                guard let start = interaction.napHover, canWake else { return }
                do { try await Task.sleep(for: .seconds(1.9)) }
                catch { return }
                guard interaction.napHover == start, canWake, !Task.isCancelled else { return }
                wake()
            }
            .task(id: huntToken) {
                guard huntToken > 0 else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(80)) }
                    catch { return }
                    guard let hunt = interaction.hunt, hunt.end == nil else { return }
                    let now = Date()
                    if !canHunt || now.timeIntervalSince(hunt.start) > 6 {
                        interaction.hunt?.end = now
                        return
                    }
                    // The cursor stopped: pounce on it (only after a real stalk, not one flick).
                    if now.timeIntervalSince(interaction.lastFast ?? hunt.start) > 0.26 {
                        interaction.hunt?.end = now
                        interaction.huntCooldown = now.addingTimeInterval(1.6)
                        if now.timeIntervalSince(hunt.start) > 0.5 {
                            let target = interaction.seenGaze
                            interaction.react(.pounce, at: now,
                                              point: CGPoint(x: 92 + target.x * 75, y: 120 + target.y * 50),
                                              side: target.x < 0 ? -1 : 1)
                        }
                        return
                    }
                }
            }
    }

    private func hover(at point: CGPoint) {
        let now = Date()
        let x = point.x / size
        let y = point.y / size
        let overCat = pow((x - 0.48) / 0.34, 2) + pow((y - 0.53) / 0.37, 2) < 1
        interaction.overCat = overCat
        if gaze == nil {
            let local = CGPoint(x: (x - 0.46) * 2.4, y: (y - 0.46) * 2.4)
            cursorGaze = local
            noteGaze(local, at: now)
        }
        if !overCat || !napping {
            interaction.napHover = nil
        } else if interaction.napHover == nil {
            interaction.napHover = now
        }
        guard overCat else {
            stroke = PetStroke()
            return
        }
        guard responsive else { return }
        if stroke.move(to: point, at: now, threshold: max(3, min(24, size * 0.105))) {
            pet(at: now)
        }
    }

    private func pet(at now: Date) {
        petUntil = now.addingTimeInterval(interaction.petted(at: now))
        updateAnimation()
        onPet?()
    }

    private func tap(at location: CGPoint) {
        var art = CGPoint(x: location.x / size * 200, y: location.y / size * 200)
        if compact { art = CGPoint(x: (art.x + 10) / 1.12, y: (art.y + 9) / 1.12) }
        handleTap(art: art)
    }

    private func handleTap(art: CGPoint) {
        guard responsive else { return }
        let now = Date()
        let combo = interaction.registerTap(at: now)
        let side: Double = art.x < 92 ? -1 : 1
        if canWake {
            wake()
        } else if napping {
            interaction.react(.peek, at: now, point: art, side: side)
        } else if CatInteraction.onHead(art) {
            interaction.react(.boop, at: now, point: art, side: side, combo: combo)
        } else if CatInteraction.onTail(art) {
            interaction.react(.flick, at: now, point: art, side: 1)
        } else if CatInteraction.onBody(art) {
            interaction.react(.hop, at: now, point: art, side: side)
        } else if canHunt {
            interaction.hunt = nil
            interaction.react(.pounce, at: now, point: art, side: side)
        }
    }

    private func wake() {
        interaction.napHover = nil
        activity = .stretch
        idleEpoch += 1
        updateAnimation()
    }

    /// Records where the cursor is and starts a hunt when it darts past an awake cat.
    private func noteGaze(_ next: CGPoint?, at now: Date = Date()) {
        interaction.noteGaze(next, at: now)
        guard let next else {
            interaction.lastTrack = nil
            return
        }
        let previous = interaction.lastTrack
        interaction.lastTrack = (next, now)
        guard canHunt, !interaction.overCat, abs(next.x) < 0.97, abs(next.y) < 0.97,
              interaction.huntCooldown.map({ now > $0 }) ?? true,
              let previous else { return }
        let elapsed = now.timeIntervalSince(previous.time)
        guard elapsed > 0.004, elapsed < 0.3 else { return }
        let speed = hypot(next.x - previous.point.x, next.y - previous.point.y) / elapsed
        guard speed > 3.2 else { return }
        interaction.lastFast = now
        if interaction.hunt == nil || interaction.hunt?.end != nil {
            interaction.hunt = CatHunt(start: now)
            huntToken += 1
        }
    }

    private func updateAnimation() {
        let effectiveMood = petUntil == nil ? mood : .purring
        guard animation.mood != effectiveMood || (effectiveMood == .idle && animation.activity != activity) else { return }
        animation = animation.switching(to: effectiveMood, activity: activity, at: Date(),
                                        reduced: reduceMotion, kitten: appearance.kitten)
    }
}

private struct IdleSchedule: Equatable {
    let enabled: Bool
    let kitten: Bool
    /// Bumped when the cursor wakes the cat, so the next activity is timed from the wake-up.
    let epoch: Int
}

/// A deliberate reversal counts, while entering, pointing, or moving in one direction does not.
private struct PetStroke {
    var origin: CGPoint?
    var axis: CGVector?
    var extreme = 0.0
    var direction = 1.0
    var lastMove: Date?

    mutating func move(to point: CGPoint, at now: Date, threshold: CGFloat) -> Bool {
        if let lastMove, now.timeIntervalSince(lastMove) > 0.65 { self = PetStroke() }
        lastMove = now
        guard let origin else {
            self.origin = point
            return false
        }

        let dx = point.x - origin.x
        let dy = point.y - origin.y
        guard let axis else {
            let distance = hypot(dx, dy)
            guard distance >= threshold else { return false }
            axis = CGVector(dx: dx / distance, dy: dy / distance)
            extreme = distance
            return false
        }

        let projected = dx * axis.dx + dy * axis.dy
        let delta = (projected - extreme) * direction
        if delta >= 0 { extreme = projected }
        if delta <= -threshold {
            direction *= -1
            extreme = projected
            return true
        }
        return false
    }
}

/// Tracks window visibility and sees clicks on the cat. Clicks are read with a local event monitor
/// that passes every event on untouched, so the host's own SwiftUI taps (open the island, count
/// tasbih) keep working: a SwiftUI gesture here would compete with them.
private struct WindowBridge: NSViewRepresentable {
    let update: (Bool) -> Void
    let click: (CGPoint) -> Void

    func makeNSView(context: Context) -> Observer {
        let observer = Observer()
        observer.update = update
        observer.click = click
        return observer
    }

    func updateNSView(_ observer: Observer, context: Context) {
        observer.update = update
        observer.click = click
    }

    final class Observer: NSView {
        var update: ((Bool) -> Void)?
        var click: ((CGPoint) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            if window != nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                    MainActor.assumeIsolated { self?.handle(event) }
                    return event
                }
            }
            if let window {
                for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                             NSWindow.didDeminiaturizeNotification, NSWindow.didChangeScreenNotification] {
                    NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: name, object: window)
                }
            }
            refresh()
        }

        @objc private func refresh() {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let visible = self.window.map { $0.isVisible && $0.occlusionState.contains(.visible) } ?? false
                self.update?(visible)
            }
        }

        private func handle(_ event: NSEvent) {
            guard let window, event.window === window, !isHiddenOrHasHiddenAncestor else { return }
            let point = convert(event.locationInWindow, from: nil)
            guard bounds.contains(point) else { return }
            click?(CGPoint(x: point.x, y: isFlipped ? point.y : bounds.height - point.y))
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}
