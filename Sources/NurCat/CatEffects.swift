import NurCore
import SwiftUI

extension CatArtwork {
    func drawEffect(
        _ effect: CatEffect, in original: GraphicsContext, time: Double, opacity: Double,
        behind: Bool, reduced: Bool
    ) {
        guard opacity > 0.01, behind == (effect == .mat) else { return }
        let motion = reduced ? 0.25 : 1.0
        let gold = Self.gold
        var context = original
        context.opacity = opacity

        switch effect {
        case .none:
            break
        case .dreams:
            for index in 0..<(compact ? 2 : 3) {
                let offset = Double(index)
                let phase = wave(time * 1.85 - offset * 0.8)
                var letter = context
                letter.opacity *= 0.43 + phase * 0.52
                letter.draw(
                    Text("z").font(.system(size: 9 + 4 * offset, weight: .bold, design: .rounded))
                        .foregroundStyle(Self.paleGold),
                    at: CGPoint(x: 141 + 13 * offset + motion * phase * 3,
                                y: 69 - 12 * offset - motion * phase * 7)
                )
            }
        case .yarn:
            let bat = pow(wave(time * 5 - 0.3), 3)
            let x = 162 + 13 * bat * motion
            let y = 153 - 13 * bat * motion
            line(shape { p in
                p.m(x - 5, y + 6); p.c(x - 25, 172, x - 12, y + 19, x - 16, 164)
            }, in: context, color: Self.innerEar, width: 2)
            var ball = context
            ball.translateBy(x: x, y: y)
            ball.rotate(by: .degrees(time * 44 * motion))
            let silhouette = ellipse(0, 0, 23, 23)
            ball.fill(silhouette, with: .color(Self.innerEar))
            line(silhouette, in: ball, color: Self.ink, width: 2.4)
            if !compact {
                var strands = ball
                strands.clip(to: silhouette)
                line(shape { p in
                    p.m(-11, 3); p.q(5, -11, -7, -7)
                    p.m(-10, 7); p.q(9, -9, -3, -4)
                    p.m(-7, 10); p.q(11, -5, 1, 2)
                    p.m(-2, 11); p.q(12, -1, 4, 5)
                }, in: strands, color: Self.pink, width: 1.8)
            }
        case .listening:
            for index in 0..<(compact ? 2 : 3) {
                let offset = Double(index)
                let radius = 8 + offset * 6
                let strength = 0.27 + 0.73 * wave(time * 5 - offset * 0.77)
                let arc = shape { p in
                    p.m(147 + radius * 0.35, 77 - radius)
                    p.q(147 + radius * 0.35, 77 + radius, 148 + radius * 1.6, 77)
                }
                line(arc, in: context, color: gold.opacity(strength), width: compact ? 3.5 : 2.4)
            }
        case .thinking:
            for index in 0..<3 {
                let offset = Double(index)
                let radius = 4 + 2.3 * offset
                let x = 145 + 12 * offset
                let y = 59 - 10 * offset - 3 * wave(time * 2.4 - offset) * motion
                context.fill(ellipse(x, y, radius, radius), with: .color(gold.opacity(0.6 + 0.11 * offset)))
            }
            if !compact { sparkle(in: context, at: CGPoint(x: 176, y: 32), radius: 5, color: Self.paleGold) }
        case .purr:
            for side in [-1.0, 1.0] {
                for index in 0..<(compact ? 1 : 2) {
                    let offset = Double(index)
                    let x = 92 + side * (68 + offset * 6 + 1.6 * sin(time * 23) * motion)
                    let y = 111 + offset * 4
                    line(shape { p in p.m(x, y - 5); p.q(x, y + 5, x + side * 6, y) },
                         in: context, color: Self.paleGold.opacity(0.78 - 0.22 * offset),
                         width: compact ? 3.3 : 1.8)
                }
            }
            floatingHeart(in: context, x: 147, y: 48, scale: 1, time: time, motion: motion)
            if !compact {
                floatingHeart(in: context, x: 164, y: 66, scale: 0.53, time: time + 0.8, motion: motion)
            }
        case .clock:
            var clock = context
            clock.translateBy(x: 155, y: 63)
            clock.rotate(by: .degrees(sin(time * 6.9) * 13 * motion))
            halo(in: clock, at: .zero, radius: 22, opacity: 0.42)
            let rim = ellipse(0, 0, 26, 26)
            clock.fill(rim, with: .color(Self.paleGold))
            line(rim, in: clock, color: Self.ink, width: 2.4)
            line(shape { p in p.m(0, -6); p.l(0, 0); p.l(5, 2) },
                 in: clock, color: Self.ink, width: compact ? 3.3 : 2.15)
        case .mat:
            let rug = shape { p in
                p.m(56, 139); p.l(128, 139); p.q(138, 144, 134, 139)
                p.l(163, 170); p.q(158, 178, 170, 178); p.l(26, 178)
                p.q(21, 170, 14, 178); p.l(46, 144); p.q(56, 139, 50, 139); p.closeSubpath()
            }
            context.fill(rug, with: .linearGradient(
                Gradient(colors: [NurTheme.prayerGreen, Color(red: 0.15, green: 0.33, blue: 0.27)]),
                startPoint: CGPoint(x: 92, y: 139), endPoint: CGPoint(x: 92, y: 179)
            ))
            line(rug, in: context, color: gold, width: compact ? 4 : 2.4)
            if !compact {
                line(shape { p in
                    p.m(29, 171); p.l(54, 145); p.l(130, 145); p.l(155, 171); p.closeSubpath()
                    p.m(55, 173); p.l(68, 157); p.q(92, 149, 77, 152)
                    p.q(116, 157, 107, 152); p.l(129, 173)
                }, in: context, color: Self.paleGold.opacity(0.58), width: 1)
                for x in stride(from: 28.0, through: 156, by: 8) {
                    line(shape { p in p.m(x, 178); p.l(x, 181.5) },
                         in: context, color: Self.paleGold.opacity(0.8), width: 1.15)
                }
            }
        case .celebration:
            floatingHeart(in: context, x: 145, y: 50, scale: 1.26, time: time, motion: motion)
            for (index, location) in [CGPoint(x: 29, y: 72), CGPoint(x: 165, y: 86), CGPoint(x: 50, y: 32)].enumerated() {
                let shine = wave(time * 5 + Double(index) * 1.6)
                sparkle(in: context, at: location, radius: 3 + 3 * shine * motion, color: gold.opacity(0.46 + 0.54 * shine))
            }
        case .check:
            let y = 62 - 4 * wave(time * 4.4) * motion
            badge(in: context, x: 156, y: y, color: Color(red: 0.26, green: 0.63, blue: 0.43))
            line(shape { p in p.m(150, y); p.l(154, y + 4); p.l(162, y - 5) },
                 in: context, color: .white, width: compact ? 4.2 : 2.7)
        case .question:
            let y = 59 - 4 * wave(time * 3.4) * motion
            halo(in: context, at: CGPoint(x: 158, y: y), radius: 22, opacity: 0.33)
            context.draw(
                Text("?").font(.system(size: compact ? 27 : 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(Self.paleGold),
                at: CGPoint(x: 165, y: y - 6)
            )
        case .plate:
            let x = 146 + 23 * platePush(time)
            let y = 155.0
            let rim = ellipse(x, y, 27, 11)
            context.fill(rim, with: .color(Self.white))
            line(rim, in: context, color: Self.ink, width: 1.8)
            line(ellipse(x, y - 0.8, 16, 5), in: context, color: Self.ink.opacity(0.35), width: 0.9)
            let badgeY = 61 - 2 * wave(time * 4) * motion
            badge(in: context, x: 156, y: badgeY, color: Color(red: 0.76, green: 0.32, blue: 0.32))
            line(shape { p in
                p.m(151.5, badgeY - 4.5); p.l(160.5, badgeY + 4.5)
                p.m(151.5, badgeY + 4.5); p.l(160.5, badgeY - 4.5)
            }, in: context, color: .white, width: compact ? 4.2 : 2.65)
        }
    }

    private func floatingHeart(
        in original: GraphicsContext, x: Double, y: Double, scale: Double, time: Double, motion: Double
    ) {
        var context = original
        context.translateBy(x: x, y: y - 5 * wave(time * 2.9) * motion)
        context.scaleBy(x: scale, y: scale)
        context.rotate(by: .degrees(9 * sin(time * 2.6) * motion))
        let heart = shape { p in
            p.m(0, 7)
            p.c(-8, -3, -3, 3, -8, 0)
            p.c(0, -4, -8, -8, -3, -9)
            p.c(8, -3, 3, -9, 8, -8)
            p.c(0, 7, 8, 0, 3, 3)
            p.closeSubpath()
        }
        context.fill(heart, with: .color(Self.pink))
        line(heart, in: context, color: Self.innerEar, width: 1.15)
    }

    private func badge(in context: GraphicsContext, x: Double, y: Double, color: Color) {
        let circle = ellipse(x, y, 24, 24)
        context.fill(circle, with: .color(color))
        line(circle, in: context, color: Self.white.opacity(0.62), width: 1.2)
    }

    private func sparkle(in context: GraphicsContext, at point: CGPoint, radius: Double, color: Color) {
        let x = point.x
        let y = point.y
        let star = shape { p in
            p.m(x, y - radius)
            p.q(x + radius, y, x + radius * 0.16, y - radius * 0.16)
            p.q(x, y + radius, x + radius * 0.16, y + radius * 0.16)
            p.q(x - radius, y, x - radius * 0.16, y + radius * 0.16)
            p.q(x, y - radius, x - radius * 0.16, y - radius * 0.16)
            p.closeSubpath()
        }
        context.fill(star, with: .color(color))
    }
}
