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
        IdleSchedule(enabled: visible && mood == .idle && previewActivity == nil, kitten: appearance.kitten)
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: frameInterval, paused: !visible)) { timeline in
            let now = timeline.date
            let pose = animation.pose(at: now, reduced: reduceMotion, kitten: appearance.kitten)
            let speed = reduceMotion ? 0.62 : 1
            let time = max(0, now.timeIntervalSince(animation.started)) * speed
            let outgoingTime = max(0, now.timeIntervalSince(animation.previousEffectStarted)) * speed
            Canvas { context, extent in
                CatArtwork(appearance: appearance, compact: compact).draw(
                    in: context, size: extent, pose: pose, gaze: gaze ?? cursorGaze,
                    effect: animation.effect, outgoing: animation.previousEffect,
                    progress: animation.transition(at: now, reduced: reduceMotion), time: time,
                    outgoingTime: outgoingTime, reduced: reduceMotion
                )
            }
        }
        .frame(width: size, height: size)
        .background {
            WindowVisibility { windowVisible = $0 }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): hover(at: point)
            case .ended:
                cursorGaze = nil
                stroke = PetStroke()
            }
        }
        .accessibilityLabel("Nur the cat")
        .accessibilityValue(petUntil == nil ? mood.rawValue : "purring")
        .onAppear { appeared = true }
        .onDisappear {
            appeared = false
            petUntil = nil
            cursorGaze = nil
            stroke = PetStroke()
            updateAnimation()
        }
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
    }

    private func hover(at point: CGPoint) {
        let x = point.x / size
        let y = point.y / size
        if gaze == nil {
            cursorGaze = CGPoint(x: (x - 0.46) * 2.4, y: (y - 0.46) * 2.4)
        }
        let overCat = pow((x - 0.48) / 0.34, 2) + pow((y - 0.53) / 0.37, 2) < 1
        guard overCat else {
            stroke = PetStroke()
            return
        }
        let now = Date()
        if stroke.move(to: point, at: now, threshold: max(3, min(24, size * 0.105))) {
            petUntil = now.addingTimeInterval(1.45)
            updateAnimation()
            onPet?()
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

private struct WindowVisibility: NSViewRepresentable {
    let update: (Bool) -> Void

    func makeNSView(context: Context) -> Observer {
        let observer = Observer()
        observer.update = update
        return observer
    }

    func updateNSView(_ observer: Observer, context: Context) { observer.update = update }

    final class Observer: NSView {
        var update: ((Bool) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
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

        deinit { NotificationCenter.default.removeObserver(self) }
    }
}
