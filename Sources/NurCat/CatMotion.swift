import Foundation
import NurCore

@_spi(Preview) public enum NurIdleActivity: String, CaseIterable, Sendable {
    case sleep, groom, slowBlink, lookAround, play, chaseTail, knead, stretch, yawn, sit

    var duration: Double {
        switch self {
        case .sleep: 10.5
        case .groom, .play: 4.8
        case .slowBlink, .lookAround, .knead, .sit: 4.2
        case .chaseTail: 3.8
        case .stretch, .yawn: 3.5
        }
    }

    static func next(after previous: Self, kitten: Bool) -> Self {
        let choices: [(Self, Int)] = [
            (.sleep, 80), (.groom, 9), (.slowBlink, 7), (.lookAround, 7),
            (.play, kitten ? 19 : 10), (.chaseTail, kitten ? 12 : 5),
            (.knead, 7), (.stretch, 7), (.yawn, 5), (.sit, 10)
        ]
        let available = choices.filter { $0.0 != previous }
        var roll = Int.random(in: 0..<available.reduce(0) { $0 + $1.1 })
        for (activity, weight) in available {
            if roll < weight { return activity }
            roll -= weight
        }
        return .sleep
    }
}

enum CatEffect: Equatable {
    case none, dreams, yarn, listening, thinking, purr, clock, mat, celebration, check, question, plate

    init(mood: NurMood, activity: NurIdleActivity) {
        switch mood {
        case .idle: self = activity == .sleep ? .dreams : activity == .play ? .yarn : .none
        case .listening: self = .listening
        case .thinking: self = .thinking
        case .purring: self = .purr
        case .prayerSoon: self = .clock
        case .prayer: self = .mat
        case .prayed: self = .celebration
        case .sleepy: self = .dreams
        case .halal: self = .check
        case .unsure: self = .question
        case .notHalal: self = .plate
        default: self = .none
        }
    }
}

struct CatPose {
    var rise = 0.0
    var headX = 0.0
    var headY = 0.0
    var tilt = 0.0
    var loaf = 0.0
    var puff = 0.0
    var breath = 0.0
    var eyes = 1.0
    var smile = 0.0
    var mouth = 0.0
    var tongue = 0.0
    var fangs = 0.0
    var blush = 0.0
    var earsBack = 0.0
    var earsUp = 0.0
    var leftTwitch = 0.0
    var rightTwitch = 0.0
    var tail = 0.0
    var curl = 0.0
    var leftPawX = 0.0
    var leftPawY = 0.0
    var rightPawX = 0.0
    var rightPawY = 0.0
    var lookX = 0.0
    var lookY = 0.0
    var brow = 0.0
    var pupil = 0.0

    private static let channels: [WritableKeyPath<Self, Double>] = [
        \.rise, \.headX, \.headY, \.tilt, \.loaf, \.puff, \.breath, \.eyes, \.smile, \.mouth,
        \.tongue, \.fangs, \.blush, \.earsBack, \.earsUp, \.leftTwitch, \.rightTwitch, \.tail,
        \.curl, \.leftPawX, \.leftPawY, \.rightPawX, \.rightPawY, \.lookX, \.lookY, \.brow, \.pupil
    ]

    func blended(to next: Self, progress: Double) -> Self {
        var pose = self
        for channel in Self.channels {
            pose[keyPath: channel] += (next[keyPath: channel] - self[keyPath: channel]) * progress
        }
        return pose
    }
}

struct CatAnimation {
    var mood: NurMood
    var activity: NurIdleActivity = .sleep
    var started = Date()
    var phaseOrigin = Date()
    var seed = Double.random(in: 0..<4096)
    var wakingFromSleep = false
    var previousPose: CatPose?
    var previousEffect: CatEffect = .none
    var previousEffectStarted = Date()

    var effect: CatEffect { CatEffect(mood: mood, activity: activity) }

    func switching(to mood: NurMood, activity: NurIdleActivity, at now: Date, reduced: Bool, kitten: Bool) -> Self {
        var next = self
        next.previousPose = pose(at: now, reduced: reduced, kitten: kitten)
        next.previousEffect = effect
        next.previousEffectStarted = started
        next.wakingFromSleep = self.mood == .sleepy
            || (self.mood == .idle && self.activity == .sleep)
        next.mood = mood
        next.activity = activity
        next.started = now
        return next
    }

    func transition(at now: Date, reduced: Bool) -> Double {
        guard previousPose != nil else { return 1 }
        return smooth((now.timeIntervalSince(started)) / (reduced ? 0.24 : 0.46))
    }

    func pose(at now: Date, reduced: Bool, kitten: Bool) -> CatPose {
        let elapsed = max(0, now.timeIntervalSince(started))
        let life = max(0, now.timeIntervalSince(phaseOrigin))
        let time = reduced ? elapsed * 0.62 : elapsed
        let amplitude = reduced ? 0.25 : 1.0
        let energy = kitten ? 1.18 : 1
        var pose = CatPose()
        pose.breath = amplitude * sin(life * 2.25 + seed) * 0.022
        pose.tail = amplitude * energy * (5 * sin(life * 2.15 + seed) + 2 * sin(life * 3.9))
        pose.lookX = 0.22 * sin(life * 0.81 + seed)
        pose.lookY = 0.10 * sin(life * 0.67)
        pose.leftTwitch = amplitude * twitch(life + 0.35, salt: 2) * 12
        pose.rightTwitch = amplitude * twitch(life + 2.1, salt: 3) * 12

        switch mood {
        case .idle:
            switch activity {
            case .sleep:
                settle(&pose, life: life, amplitude: amplitude)
            case .groom:
                let lick = wave(time * 8)
                let wipe = smooth((sin(time * 3.1 - 0.4) + 0.35) / 1.1)
                pose.leftPawX = 19 - 29 * wipe
                pose.leftPawY = -47 - 31 * wipe + 6 * lick
                pose.headX = -5
                pose.headY = 4
                pose.tilt = -9 * amplitude
                pose.eyes = 0.11
                pose.smile = 0.6
                pose.mouth = (1 - wipe) * lick * 0.26
                pose.tongue = (1 - wipe) * lick
                pose.curl = 0.7
            case .slowBlink:
                pose.eyes = 1 - 0.99 * pulse(time, center: 1.6, width: 1.05)
                pose.smile = 0.55
                pose.headY = 3 * wave(time * 1.8)
            case .lookAround:
                pose.lookX = sin(time * 1.93) * 0.92
                pose.lookY = -0.2 + sin(time * 2.5) * 0.41
                pose.headX = pose.lookX * 6 * amplitude
                pose.tilt = pose.lookX * 8 * amplitude
            case .play:
                let bat = pow(wave(time * 5), 3)
                pose.rightPawX = 21 + 18 * bat
                pose.rightPawY = -19 - 34 * bat
                pose.headX = 4 + 3 * bat * amplitude
                pose.tilt = 8 * amplitude
                pose.lookX = 0.94
                pose.lookY = 0.65
                pose.rise = 5 * bat * energy * amplitude
                pose.earsUp = 0.45
                pose.tail *= 1.85
            case .chaseTail:
                let chase = sin(time * 6)
                pose.curl = 0.45 + 0.21 * chase
                pose.headX = (12 + 6 * chase) * amplitude
                pose.tilt = (19 + 10 * chase) * amplitude
                pose.lookX = 0.95
                pose.lookY = 0.82
                pose.tail += 17 * chase * amplitude
                pose.rise = 8 * wave(time * 6) * amplitude
                pose.rightPawX = 13 + 6 * chase
                pose.rightPawY = -14 - 9 * chase
            case .knead:
                let press = sin(time * 7)
                pose.leftPawX = -5
                pose.rightPawX = 5
                pose.leftPawY = -12 - 12 * press
                pose.rightPawY = -12 + 12 * press
                pose.eyes = 0.14
                pose.smile = 0.76
                pose.headY = 3 * wave(time * 14) * amplitude
            case .stretch:
                stretch(&pose, amount: pulse(time, center: 1.45, width: 1.4), amplitude: amplitude)
            case .yawn:
                let yawn = pulse(time, center: 1.32, width: 0.92)
                pose.mouth = 0.94 * yawn
                pose.tongue = yawn
                pose.eyes = 1 - 0.94 * yawn
                pose.headY = -5 * yawn * amplitude
                pose.tilt = -7 * yawn * amplitude
            case .sit:
                pose.curl = 1
                pose.tilt = 4 * sin(time * 1.3) * amplitude
                pose.smile = 0.44
            }
        case .waking:
            if wakingFromSleep {
                let awake = smooth(time / 1.15)
                settle(&pose, life: life, amplitude: amplitude)
                pose.loaf *= 1 - awake
                pose.curl *= 1 - awake
                pose.headY *= 1 - awake
                pose.tilt *= 1 - awake
                pose.eyes = awake * (0.74 + 0.26 * wave(time * 29) * (1 - awake)) + 0.26 * awake * awake
                let yawn = pulse(time, center: 0.95, width: 0.62)
                pose.mouth = yawn
                pose.tongue = yawn
                pose.eyes *= 1 - 0.84 * yawn
                stretch(&pose, amount: pulse(time, center: 0.78, width: 0.75), amplitude: amplitude)
            }
            pose.earsUp = 0.55
        case .listening:
            pose.eyes = 1.16
            pose.earsUp = 0.9
            pose.headY = -3
            pose.tail *= 0.6
        case .thinking:
            pose.lookX = 0.74
            pose.lookY = -0.83
            pose.tilt = (9 + 2 * sin(time * 2.8)) * amplitude
            pose.earsUp = 0.40
            pose.tail += amplitude * 13 * pow(wave(time * 3), 6)
        case .talking:
            pose.mouth = 0.10 + 0.61 * wave(time * 15) * (0.64 + 0.36 * wave(time * 4.5))
            pose.headY = 2.2 * sin(time * 10) * amplitude
            pose.blush = 0.25
        case .purring:
            happy(&pose)
            pose.headX = sin(time * 31) * 0.85 * amplitude
            pose.curl = 0.6
        case .prayerSoon:
            pose.earsUp = 1
            pose.eyes = 1.09
            pose.tilt = -4 * sin(time * 3.4) * amplitude
        case .prayer:
            pose.eyes = 0
            pose.smile = 0.34
            pose.curl = 0.55
            pose.tail *= 0.36
            pose.headY = 1.6 * wave(time * 1.8)
        case .prayed:
            happy(&pose)
            pose.rise = hop(time, period: 1.78) * 13 * amplitude
            pose.tilt = 7 * sin(time * 3.5) * amplitude
            pose.leftPawY = -5
            pose.rightPawY = -8
        case .excused:
            pose.eyes = 0.04
            pose.smile = 0.47
            pose.headY = 6 * pow(wave(time * 2.7), 2) * amplitude
            pose.loaf = 0.24
            pose.curl = 0.69
        case .sleepy:
            settle(&pose, life: life, amplitude: amplitude)
            pose.loaf = 0.44
            pose.headY = 7 + 5 * wave(time * 2.8) * amplitude
            pose.eyes = 0.28 * pow(wave(time * 2.2 + 0.8), 2)
        case .covering:
            pose.earsBack = 0.72
            pose.headY = 3
            pose.eyes = 0
            pose.leftPawX = -6
            pose.rightPawX = 6
            pose.leftPawY = -65
            pose.rightPawY = -65
            pose.tilt = 3 * sin(time * 4.2) * amplitude
        case .hiss:
            let swat = pulse(time.truncatingRemainder(dividingBy: 2.5), center: 0.43, width: 0.29)
            pose.earsBack = 1
            pose.puff = 0.92 + 0.08 * sin(time * 5)
            pose.brow = 1
            pose.eyes = 0.66
            pose.mouth = 0.54 + 0.17 * wave(time * 8)
            pose.fangs = 1
            pose.rightPawX = 17 + 53 * swat * (reduced ? 0.42 : 1)
            pose.rightPawY = -15 - 30 * swat
            pose.tilt = -8 * swat * amplitude
            pose.tail *= 1.9
        case .halal:
            happy(&pose)
            pose.rise = hop(time + 0.12, period: 1.58) * 12 * amplitude
            pose.earsUp = 0.48
        case .unsure:
            pose.tilt = (14 + 3 * sin(time * 3)) * (reduced ? 0.65 : 1)
            pose.lookX = 0.66
            pose.lookY = -0.48
            pose.brow = -0.32
        case .notHalal:
            let push = platePush(time)
            pose.earsBack = 0.85
            pose.brow = 0.53
            pose.eyes = 0.7
            pose.rightPawX = 16 + 25 * push
            pose.rightPawY = -15
            pose.lookX = 0.90
            pose.lookY = 0.52
            pose.headX = 4 * push * amplitude
        }

        if pose.eyes > 0.35 && !reduced {
            pose.eyes *= 1 - 0.97 * blink(life)
        }

        if let previousPose {
            let progress = transition(at: now, reduced: reduced)
            if progress < 1 { return previousPose.blended(to: pose, progress: progress) }
        }
        return pose
    }

    private func blink(_ time: Double) -> Double {
        let window = floor(time / 5.2)
        let center = 0.58 + variation(window, salt: 1) * 3.75
        let offset = time - window * 5.2
        let first = pulse(offset, center: center, width: 0.145)
        let second = variation(window, salt: 7) > 0.78 ? pulse(offset, center: center + 0.30, width: 0.11) : 0
        return max(first, second)
    }

    private func twitch(_ time: Double, salt: Double) -> Double {
        let window = floor(time / 4.6)
        let center = 0.55 + variation(window, salt: salt) * 3.4
        let offset = time - window * 4.6 - center
        return pulse(offset, center: 0, width: 0.28) * cos(offset * 27)
    }

    private func variation(_ window: Double, salt: Double) -> Double {
        let value = sin(window * 78.233 + seed * 12.9898 + salt * 34.41) * 43758.5453
        return value - floor(value)
    }

    private func settle(_ pose: inout CatPose, life: Double, amplitude: Double) {
        pose.loaf = 1
        pose.curl = 1
        pose.headY = 11
        pose.tilt = -6 * (0.66 + 0.34 * amplitude)
        pose.eyes = 0
        pose.smile = 0.30
        pose.breath = amplitude * sin(life * 1.65 + seed) * 0.03
        pose.tail *= 0.39
    }

    private func happy(_ pose: inout CatPose) {
        pose.eyes = 0
        pose.smile = 1
        pose.mouth = 0.21
        pose.tongue = 0.64
        pose.blush = 1
    }

    private func stretch(_ pose: inout CatPose, amount: Double, amplitude: Double) {
        pose.loaf += 0.64 * amount
        pose.leftPawX -= 27 * amount
        pose.rightPawX += 29 * amount
        pose.leftPawY -= 4 * amount
        pose.rightPawY -= 4 * amount
        pose.headY += 7 * amount * amplitude
        pose.earsUp += 0.58 * amount
        pose.tilt -= 9 * amount * amplitude
    }
}

func smooth(_ value: Double) -> Double {
    let bounded = min(1, max(0, value))
    return bounded * bounded * (3 - 2 * bounded)
}

func wave(_ angle: Double) -> Double { 0.5 + 0.5 * sin(angle) }

func pulse(_ time: Double, center: Double, width: Double) -> Double {
    smooth(1 - abs(time - center) / width)
}

func platePush(_ time: Double) -> Double {
    let cycle = time.truncatingRemainder(dividingBy: 2.4)
    return smooth((cycle - 0.22) / 0.38) * (1 - smooth((cycle - 1.30) / 0.93))
}

private func hop(_ time: Double, period: Double) -> Double {
    let cycle = time.truncatingRemainder(dividingBy: period)
    let phase = min(1, cycle / 0.55)
    return sin(phase * .pi)
}
