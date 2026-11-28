import AppKit
import NurCore
import SwiftUI

/// Short, physical answers to a click. They sit on top of whatever mood the cat is in,
/// so they never wait for the 0.46 s mood blend.
enum CatReactionKind: Equatable {
    case boop      // click on the head: squeezes its eyes shut, a heart pops out
    case hop       // click on the body: a little startled hop
    case flick     // click on the tail: tail lashes, ears go back for a moment
    case peek      // click on a cat that cannot wake (sleepy mood, studio preview): one sleepy look
    case pounce    // the end of a hunt, or a click next to an awake cat: leaps and swats at it
}

struct CatReaction: Equatable {
    var kind: CatReactionKind
    var started: Date
    /// Artwork space (200 x 200), where the click landed or what the cat swats at.
    var point: CGPoint
    /// -1 = left of the cat, 1 = right.
    var side: Double
    /// Consecutive quick clicks (tasbih counting): more hearts the longer it goes.
    var combo: Int

    var duration: Double {
        switch self.kind {
        case .boop, .hop: 0.7
        case .flick: 0.9
        case .peek: 1.2
        case .pounce: 0.9
        }
    }

    /// Hearts and sparkles outlive the pose change a little.
    static let overlayTail = 0.9
}

struct CatHunt: Equatable {
    var start: Date
    var end: Date?
}

/// What the artwork draws on top of the cat for the current frame.
struct CatOverlay {
    var reaction: CatReaction?
    var reactionTime = 0.0
    var affection = 0.0
    var clock = 0.0
}

/// Everything the cursor has been doing to the cat. Pure state + pose shaping; NurCatView owns it.
struct CatInteraction {
    var reaction: CatReaction?
    var affection = 0.0
    var lastPet: Date?
    var napHover: Date?
    var overCat = false
    var hunt: CatHunt?
    var lastFast: Date?
    var huntCooldown: Date?
    var lastTap: Date?
    var combo = 0
    var lastTrack: (point: CGPoint, time: Date)?
    var seenGaze = CGPoint.zero
    var gazeFound: Date?
    var gazeLost: Date?

    // MARK: Hit regions (artwork space, rest pose)

    static func onHead(_ p: CGPoint) -> Bool { pow((p.x - 92) / 62, 2) + pow((p.y - 90) / 45, 2) < 1 }
    static func onTail(_ p: CGPoint) -> Bool { pow((p.x - 152) / 22, 2) + pow((p.y - 138) / 40, 2) < 1 }
    static func onBody(_ p: CGPoint) -> Bool { pow((p.x - 94) / 62, 2) + pow((p.y - 142) / 38, 2) < 1 }

    // MARK: Petting

    /// Affection fades once the petting stops for a few seconds.
    func affectionLevel(at now: Date) -> Double {
        guard let lastPet else { return 0 }
        return affection * (1 - smooth((now.timeIntervalSince(lastPet) - 2.5) / 2.5))
    }

    /// Returns how long this stroke keeps the cat purring: longer sessions, longer purrs.
    mutating func petted(at now: Date) -> TimeInterval {
        affection = min(1, affectionLevel(at: now) + 0.16)
        lastPet = now
        napHover = nil
        return 1.45 + 1.4 * affection
    }

    // MARK: Clicks

    mutating func registerTap(at now: Date) -> Int {
        let quick = lastTap.map { now.timeIntervalSince($0) < 0.55 } ?? false
        combo = quick ? combo + 1 : 1
        lastTap = now
        return combo
    }

    mutating func react(_ kind: CatReactionKind, at now: Date, point: CGPoint, side: Double, combo: Int = 1) {
        reaction = CatReaction(kind: kind, started: now, point: point, side: side, combo: combo)
    }

    // MARK: Gaze and hunting

    /// 0...1, eased in when a cursor appears and out when it goes, so the head never snaps.
    func gazeWeight(at now: Date) -> Double {
        if let gazeLost { return max(0, 1 - now.timeIntervalSince(gazeLost) / 0.4) }
        guard let gazeFound else { return 0 }
        return min(1, now.timeIntervalSince(gazeFound) / 0.35)
    }

    mutating func noteGaze(_ gaze: CGPoint?, at now: Date) {
        let weight = gazeWeight(at: now)
        if let gaze {
            if gazeLost != nil || gazeFound == nil {
                gazeFound = now.addingTimeInterval(-weight * 0.35)
                gazeLost = nil
            }
            seenGaze = CGPoint(x: min(1, max(-1, gaze.x)), y: min(1, max(-1, gaze.y)))
        } else if gazeLost == nil, gazeFound != nil {
            gazeLost = now.addingTimeInterval(-(1 - weight) * 0.4)
        }
    }

    func huntLevel(at now: Date) -> Double {
        guard let hunt else { return 0 }
        let rise = smooth(now.timeIntervalSince(hunt.start) / 0.3)
        guard let end = hunt.end else { return rise }
        return rise * (1 - smooth(now.timeIntervalSince(end) / 0.3))
    }

    /// How much the head turns toward the cursor in each state. Asleep, praying, thinking
    /// (looking up) and covering its eyes it ignores you.
    static func follow(mood: NurMood, activity: NurIdleActivity) -> Double {
        switch mood {
        case .idle:
            switch activity {
            case .sit, .slowBlink: 1
            case .lookAround: 0.4
            case .yawn, .stretch: 0.3
            default: 0
            }
        case .listening: 1
        case .purring: 0.9
        case .waking: 0.75
        case .talking, .prayerSoon: 0.6
        case .halal, .unsure, .prayed, .excused: 0.4
        case .notHalal: 0.25
        default: 0
        }
    }

    // MARK: Pose

    func shaped(_ base: CatPose, at now: Date, mood: NurMood, activity: NurIdleActivity, reduced: Bool) -> CatPose {
        var pose = base
        let amp = reduced ? 0.4 : 1.0
        let clock = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
        let napping = (mood == .idle && activity == .sleep) || mood == .sleepy

        // Head turns toward the cursor, not just the pupils.
        let follow = Self.follow(mood: mood, activity: activity) * smooth(gazeWeight(at: now)) * (reduced ? 0.5 : 1)
        if follow > 0 {
            pose.headX += seenGaze.x * 4.5 * follow
            pose.headY += seenGaze.y * 2.5 * follow
            pose.tilt += seenGaze.x * 5.5 * follow
        }

        // A long petting session: it starts kneading the air.
        let love = affectionLevel(at: now)
        if mood == .purring, love > 0.3 {
            let knead = smooth((love - 0.3) / 0.35) * amp
            let press = sin(clock * 7)
            pose.leftPawX -= 4 * knead
            pose.rightPawX += 4 * knead
            pose.leftPawY -= (10 + 9 * press) * knead
            pose.rightPawY -= (10 - 9 * press) * knead
        }

        // Cursor resting on a sleeping cat: an ear flicks, one sleepy eye cracks open.
        if napping, let napHover {
            let t = now.timeIntervalSince(napHover)
            let peek = smooth((t - 0.3) / 0.45)
            pose.eyes = max(pose.eyes, peek * (0.27 + 0.05 * sin(t * 2.6)))
            pose.earsUp += 0.35 * peek
            pose.rightTwitch += 11 * peek * amp * sin(t * 13) * max(0, sin(t * 2.3))
            pose.headY -= 2 * peek
        }

        // Hunting a fast cursor: crouch, ears forward, big pupils, wiggle, chatter.
        let hunting = huntLevel(at: now)
        if hunting > 0, let hunt {
            let t = now.timeIntervalSince(hunt.start)
            let h = hunting * amp
            pose.earsUp += 0.7 * hunting
            pose.earsBack *= 1 - hunting
            pose.eyes = max(pose.eyes, 1 + 0.12 * hunting)
            pose.pupil += hunting
            pose.headY += 5 * h
            pose.loaf += 0.3 * hunting
            pose.rise += 1.6 * wave(t * 17) * h
            pose.tilt += 2.5 * sin(t * 17) * h
            pose.tail += 9 * sin(t * 13) * h
            pose.mouth = max(pose.mouth, 0.12 * wave(t * 30) * hunting)
        }

        if let reaction { apply(reaction, to: &pose, at: now, amp: amp) }
        return pose
    }

    private func apply(_ reaction: CatReaction, to pose: inout CatPose, at now: Date, amp: Double) {
        let t = now.timeIntervalSince(reaction.started)
        guard t < reaction.duration else { return }
        let side = reaction.side

        switch reaction.kind {
        case .boop:
            // Snaps shut, holds the happy ^^ squint, then opens quickly (no half-lidded stare).
            let squeeze = smooth(t / 0.06) * (1 - smooth((t - 0.3) / 0.16))
            pose.eyes = min(pose.eyes, 1 - 0.98 * squeeze)
            pose.smile = max(pose.smile, squeeze)
            pose.blush = max(pose.blush, squeeze)
            pose.mouth = max(pose.mouth, 0.15 * squeeze)
            pose.headY += 4 * squeeze * amp
            pose.headX -= side * 4 * squeeze * amp
            pose.tilt -= side * 7 * squeeze * amp
            pose.earsBack += 0.35 * squeeze
            pose.earsUp += 0.5 * pulse(t, center: 0.48, width: 0.22)
        case .hop:
            let up = t < 0.5 ? sin(t / 0.5 * .pi) : 0
            pose.rise += 11 * up * amp
            pose.earsUp += 0.7 * pulse(t, center: 0.25, width: 0.45)
            pose.eyes = max(pose.eyes, 1.12 * pulse(t, center: 0.25, width: 0.45))
            pose.leftPawY -= 6 * up
            pose.rightPawY -= 6 * up
            pose.tail += 14 * sin(t * 16) * (1 - smooth(t / 0.7)) * amp
        case .flick:
            let lash = 1 - smooth(t / 0.9)
            pose.tail += 26 * sin(t * 15) * lash * amp
            pose.earsBack += 0.45 * pulse(t, center: 0.2, width: 0.4)
            pose.lookX = 0.95
            pose.lookY = 0.7
            pose.headX += 4 * pulse(t, center: 0.3, width: 0.5) * amp
            pose.tilt += 8 * pulse(t, center: 0.3, width: 0.5) * amp
        case .peek:
            let look = pulse(t, center: 0.45, width: 0.75)
            pose.eyes = max(pose.eyes, 0.5 * look)
            pose.earsUp += 0.5 * look
            pose.leftTwitch += 14 * look * sin(t * 20) * amp
            pose.rightTwitch += 14 * look * sin(t * 20 + 1) * amp
            pose.headY -= 3 * look
        case .pounce:
            let crouch = pulse(t, center: 0.08, width: 0.16)
            let leap = t > 0.1 && t < 0.52 ? sin((t - 0.1) / 0.42 * .pi) : 0
            let swipe = pulse(t, center: 0.36, width: 0.26)
            pose.loaf += 0.35 * crouch
            pose.headY += 5 * crouch * amp
            pose.rise += 15 * leap * amp
            pose.headX += side * 5 * leap * amp
            if side > 0 {
                pose.rightPawX += 28 * swipe * amp
                pose.rightPawY -= 40 * swipe
            } else {
                pose.leftPawX -= 28 * swipe * amp
                pose.leftPawY -= 40 * swipe
            }
            pose.earsUp += 0.8 * min(1, leap + swipe)
            pose.eyes = max(pose.eyes, 1.12 * (1 - smooth((t - 0.6) / 0.3)))
            pose.pupil += 1 - smooth((t - 0.5) / 0.4)
            pose.mouth = max(pose.mouth, 0.3 * swipe)
        }
    }

    func overlay(at now: Date, purring: Bool) -> CatOverlay {
        var overlay = CatOverlay()
        if let reaction {
            let t = now.timeIntervalSince(reaction.started)
            if t < reaction.duration + CatReaction.overlayTail {
                overlay.reaction = reaction
                overlay.reactionTime = t
            }
        }
        if purring { overlay.affection = affectionLevel(at: now) }
        overlay.clock = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
        return overlay
    }
}

// MARK: - Drawing

extension CatArtwork {
    func drawInteraction(_ overlay: CatOverlay, in context: GraphicsContext, reduced: Bool) {
        let motion = reduced ? 0.3 : 1.0
        if overlay.affection > 0.25 {
            drawAffection(overlay.affection, clock: overlay.clock, in: context, motion: motion)
        }
        guard let reaction = overlay.reaction else { return }
        let t = overlay.reactionTime
        let point = reaction.point

        switch reaction.kind {
        case .boop:
            let tick = 1 - smooth(t / 0.28)
            if tick > 0 {
                for angle in [-150.0, -90, -30] {
                    let radians = angle * .pi / 180
                    let inner = 9 + 7 * (1 - tick)
                    line(shape { p in
                        p.m(point.x + cos(radians) * inner, point.y + sin(radians) * inner)
                        p.l(point.x + cos(radians) * (inner + 6), point.y + sin(radians) * (inner + 6))
                    }, in: context, color: Self.paleGold.opacity(tick), width: compact ? 3.4 : 2.2)
                }
            }
            let rise = smooth(t / 1.1)
            let fade = 1 - smooth((t - 0.75) / 0.6)
            let pop = smooth(t / 0.22)
            let x = point.x + reaction.side * 10 * rise
            let y = max(16, point.y - 14 - 34 * rise * motion)
            var heart = context
            heart.opacity *= fade
            let scale: Double = 0.55 + 0.35 * pop + 0.05 * Double(min(reaction.combo, 6))
            floatingHeart(in: heart, x: x, y: y, scale: scale, time: t, motion: motion)
            if reaction.combo >= 3 {
                for side in [-1.0, 1.0] {
                    let sideX: Double = x + side * 22 * pop
                    let sideY: Double = y + 10 - 8 * rise * motion
                    floatingHeart(in: heart, x: sideX, y: sideY, scale: 0.42 * pop, time: t + side, motion: motion)
                }
            }
            if reaction.combo >= 6, !compact {
                for (index, spot) in [CGPoint(x: 38, y: 58), CGPoint(x: 150, y: 44), CGPoint(x: 160, y: 104)].enumerated() {
                    let shine = pulse(t, center: 0.25 + 0.12 * Double(index), width: 0.4)
                    sparkle(in: heart, at: spot, radius: 3 + 4 * shine, color: Self.gold.opacity(shine))
                }
            }
        case .hop:
            let land = pulse(t, center: 0.55, width: 0.28)
            if land > 0 {
                for x in [58.0, 130] {
                    sparkle(in: context, at: CGPoint(x: x, y: 170 - 4 * land * motion), radius: 2.5 + 4 * land,
                            color: Self.paleGold.opacity(0.85 * land))
                }
            }
        case .pounce:
            let hit = pulse(t, center: 0.4, width: 0.22)
            if hit > 0 { sparkle(in: context, at: point, radius: 4 + 6 * hit, color: Self.gold.opacity(hit)) }
            let ring = smooth((t - 0.34) / 0.4)
            if ring > 0, ring < 1, !compact {
                line(ellipse(point.x, point.y, 12 + 34 * ring, 12 + 34 * ring), in: context,
                     color: Self.paleGold.opacity(0.7 * (1 - ring)), width: 1.6)
            }
        case .flick:
            let lash = 1 - smooth(t / 0.6)
            if lash > 0, !compact {
                for index in 0..<2 {
                    let offset = Double(index) * 7
                    line(shape { p in
                        p.m(166 + offset, 136 + offset); p.q(174 + offset, 148 + offset, 176 + offset, 138 + offset)
                    }, in: context, color: Self.paleGold.opacity(0.8 * lash), width: 1.8)
                }
            }
        case .peek:
            break
        }
    }

    /// Hearts drifting up around the cat while a long petting session goes on.
    private func drawAffection(_ level: Double, clock: Double, in context: GraphicsContext, motion: Double) {
        let spots = [40.0, 62, 122, 28]
        let count = compact ? 1 : 1 + min(3, Int(level * 3.2))
        for index in 0..<count {
            let offset = Double(index)
            let phase = ((clock + offset * 0.83) / 2.4).truncatingRemainder(dividingBy: 1)
            var heart = context
            heart.opacity *= sin(phase * .pi) * min(1, level * 1.4)
            let x: Double = spots[index] + 6 * sin(clock * 1.7 + offset)
            let y: Double = 84 - 52 * phase * motion
            let scale: Double = 0.4 + 0.08 * offset
            floatingHeart(in: heart, x: x, y: y, scale: scale, time: clock + offset, motion: motion)
        }
    }
}

// MARK: - Studio contact sheet

/// Renders every cursor reaction as a row of frames, for `NurCatPreview --interaction-sheet <file.png>`.
@_spi(Preview) public enum NurCatInteractionSheet {
    @MainActor public static func write(to url: URL, appearance: NurAppearance = .default) throws {
        let cell = 180.0
        let times = [0.0, 0.12, 0.3, 0.5, 0.8, 1.3]
        let base = Date(timeIntervalSinceReferenceDate: 0)
        typealias Row = (title: String, mood: NurMood, activity: NurIdleActivity, setup: (inout CatInteraction) -> Void)
        let rows: [Row] = [
            ("boop x6", .idle, .sit, { $0.react(.boop, at: base, point: CGPoint(x: 112, y: 70), side: 1, combo: 6) }),
            ("hop", .idle, .sit, { $0.react(.hop, at: base, point: CGPoint(x: 90, y: 140), side: 1) }),
            ("tail flick", .idle, .sit, { $0.react(.flick, at: base, point: CGPoint(x: 150, y: 130), side: 1) }),
            ("pounce", .idle, .sit, { $0.react(.pounce, at: base, point: CGPoint(x: 175, y: 150), side: 1) }),
            ("hunt", .idle, .sit, { $0.hunt = CatHunt(start: base); $0.seenGaze = CGPoint(x: 0.8, y: 0.3); $0.gazeFound = base }),
            ("nap peek", .idle, .sleep, { $0.napHover = base.addingTimeInterval(-0.3) }),
            ("long pet", .purring, .sleep, { $0.affection = 1; $0.lastPet = base }),
            ("head follows", .listening, .sleep, { $0.seenGaze = CGPoint(x: -0.9, y: 0.4); $0.gazeFound = base.addingTimeInterval(-1) }),
        ]
        let sheet = VStack(alignment: .leading, spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                let row = rows[index]
                HStack(spacing: 0) {
                    Text(row.title).font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(NurTheme.cream).frame(width: 110, alignment: .leading)
                    ForEach(times.indices, id: \.self) { column in
                        let now = base.addingTimeInterval(times[column])
                        var interaction = CatInteraction()
                        let _ = row.setup(&interaction)
                        let animation = CatAnimation(mood: row.mood, activity: row.activity, started: base,
                                                     phaseOrigin: base, seed: 1)
                        let pose = interaction.shaped(animation.pose(at: now, reduced: false, kitten: appearance.kitten),
                                                      at: now, mood: row.mood, activity: row.activity, reduced: false)
                        let overlay = interaction.overlay(at: now, purring: row.mood == .purring)
                        Canvas { context, extent in
                            CatArtwork(appearance: appearance, compact: false).draw(
                                in: context, size: extent, pose: pose, gaze: nil, effect: animation.effect,
                                outgoing: animation.effect, progress: 1, time: times[column],
                                outgoingTime: 0, reduced: false, overlay: overlay
                            )
                        }
                        .frame(width: cell, height: cell)
                    }
                }
            }
        }
        .padding(16)
        .background(NurTheme.notch)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 1
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url)
    }
}
