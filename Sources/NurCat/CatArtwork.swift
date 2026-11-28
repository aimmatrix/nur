import NurCore
import SwiftUI

struct CatArtwork {
    let appearance: NurAppearance
    let compact: Bool

    static let ink = NurTheme.ink
    static let gold = NurTheme.gold
    static let paleGold = Color(red: 1, green: 0.89, blue: 0.55)
    static let pink = Color(red: 0.91, green: 0.57, blue: 0.54)
    static let innerEar = Color(red: 0.95, green: 0.72, blue: 0.69)
    static let white = Color(red: 1, green: 0.98, blue: 0.93)

    private let fur: Color

    init(appearance: NurAppearance, compact: Bool) {
        self.appearance = appearance
        self.compact = compact
        let raw = appearance.fur.trimmingCharacters(in: .whitespacesAndNewlines)
        let hex = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
        let rgb = hex.count == 6 ? UInt32(hex, radix: 16) ?? 0xF7F0E3 : 0xF7F0E3
        let dim = appearance.night ? 0.68 : 1
        fur = Color(
            red: Double((rgb >> 16) & 255) / 255 * dim,
            green: Double((rgb >> 8) & 255) / 255 * dim,
            blue: Double(rgb & 255) / 255 * dim
        )
    }

    private var creamWhite: Color { Self.white.opacity(appearance.night ? 0.7 : 1) }
    private var edge: Double { compact ? 5 : 3.5 }

    func draw(
        in original: GraphicsContext, size: CGSize, pose: CatPose, gaze: CGPoint?,
        effect: CatEffect, outgoing: CatEffect, progress: Double, time: Double, outgoingTime: Double, reduced: Bool,
        overlay: CatOverlay = CatOverlay()
    ) {
        var context = original
        context.scaleBy(x: size.width / 200, y: size.height / 200)
        if compact {
            context.translateBy(x: -10, y: -9)
            context.scaleBy(x: 1.12, y: 1.12)
        }

        let mat = (effect == .mat ? progress : 0) + (outgoing == .mat ? 1 - progress : 0)
        let glow = 0.18 + 0.09 * mat
        halo(in: context, at: CGPoint(x: 99, y: 104), radius: compact ? 81 : 96,
             opacity: glow * (0.92 + (reduced ? 0.04 : 0.08) * sin(time * 2.4)))
        context.fill(ellipse(94, 172, 110 - pose.rise, 15 - pose.rise * 0.28), with: .color(.black.opacity(0.29)))

        if outgoing != effect && progress < 1 {
            drawEffect(outgoing, in: context, time: outgoingTime, opacity: 1 - progress,
                       behind: true, reduced: reduced)
        }
        drawEffect(effect, in: context, time: time, opacity: outgoing == effect ? 1 : progress,
                   behind: true, reduced: reduced)

        var cat = context
        cat.translateBy(x: 0, y: -pose.rise)
        drawTail(in: cat, pose: pose, time: time)
        drawBody(in: cat, pose: pose)

        var head = cat
        head.translateBy(x: 92 + pose.headX, y: 93 + pose.headY)
        head.rotate(by: .degrees(pose.tilt))
        let headScale = (appearance.kitten ? 1.055 : 1) + 0.035 * pose.puff
        head.scaleBy(x: headScale * (1 + pose.breath * 0.24), y: headScale * (1 - pose.breath * 0.15))
        head.translateBy(x: -92, y: -93)
        drawHead(in: head, pose: pose, gaze: gaze)

        drawPaw(in: cat, pose: pose, side: -1)
        drawPaw(in: cat, pose: pose, side: 1)

        if appearance.outfit == .lantern { drawLantern(in: context, time: time, reduced: reduced) }

        if outgoing != effect && progress < 1 {
            drawEffect(outgoing, in: context, time: outgoingTime, opacity: 1 - progress,
                       behind: false, reduced: reduced)
        }
        drawEffect(effect, in: context, time: time, opacity: outgoing == effect ? 1 : progress,
                   behind: false, reduced: reduced)
        drawInteraction(overlay, in: context, reduced: reduced)
    }

    private func drawTail(in context: GraphicsContext, pose: CatPose, time: Double) {
        let curl = pose.curl
        let swish = pose.tail
        let joint = CGPoint(x: 158 - 5 * curl + swish * 0.35, y: 126 + 31 * curl)
        let tip = CGPoint(x: 146 - 17 * curl + swish, y: 101 + 68 * curl - swish * 0.28)
        let base = shape { p in
            p.m(121, 154)
            p.c(joint.x, joint.y, 146, 158, joint.x + 8, joint.y + 19)
        }
        let end = shape { p in
            p.move(to: joint)
            p.c(tip.x, tip.y, joint.x - 4, joint.y - 13 + 6 * curl,
                tip.x + 10 - 7 * curl, tip.y - 1)
        }
        var tail = base
        tail.addPath(end)
        halo(in: context, at: tip, radius: compact ? 14 : 25, opacity: 0.48 + 0.09 * sin(time * 2))
        line(tail, in: context, color: Self.ink, width: 16 + edge)
        line(tail, in: context, color: fur, width: 16 - edge)
        context.stroke(end, with: .linearGradient(
            Gradient(stops: [.init(color: fur, location: 0), .init(color: Self.gold, location: 0.54),
                             .init(color: Self.paleGold, location: 1)]),
            startPoint: joint, endPoint: tip
        ), style: StrokeStyle(lineWidth: 16 - edge, lineCap: .round, lineJoin: .round))
        if !compact {
            context.fill(ellipse(tip.x - 1.3, tip.y - 2.2, 5, 3), with: .color(Self.paleGold.opacity(0.86)))
        }
    }

    private func drawBody(in original: GraphicsContext, pose: CatPose) {
        var context = original
        let height = 1 - 0.28 * min(pose.loaf, 1.15) + pose.breath - (appearance.kitten ? 0.09 : 0)
        let width = 1 + 0.20 * pose.loaf + pose.puff * 0.09
        context.translateBy(x: 92, y: 168)
        context.scaleBy(x: width, y: height)
        context.translateBy(x: -92, y: -168)

        let body = shape { p in
            p.m(92, 105)
            p.c(125, 118, 107, 104, 119, 108)
            p.c(139, 152, 135, 131, 141, 140)
            p.c(120, 166, 138, 162, 132, 165)
            p.c(64, 166, 107, 169, 77, 169)
            p.c(47, 150, 53, 165, 47, 160)
            p.c(62, 119, 45, 138, 53, 127)
            p.c(92, 105, 70, 110, 81, 105)
            p.closeSubpath()
        }
        coat(body, in: context, from: 120, to: 170)
        let belly = shape { p in
            p.m(92, 120)
            p.c(117, 148, 108, 120, 119, 132)
            p.c(92, 161, 115, 158, 104, 162)
            p.c(68, 148, 80, 162, 69, 157)
            p.c(92, 120, 67, 133, 78, 120)
            p.closeSubpath()
        }
        context.fill(belly, with: .color(creamWhite.opacity(0.93)))
        if !compact {
            line(shape { p in
                p.m(51, 152); p.q(63, 138, 53, 142)
                p.m(134, 151); p.q(122, 138, 131, 142)
            }, in: context, color: Self.ink.opacity(0.27), width: 1.8)
        }
    }

    private func drawPaw(in original: GraphicsContext, pose: CatPose, side: Double) {
        let isLeft = side < 0
        var context = original
        let x = 92 + side * (16.5 + 6 * pose.loaf) + (isLeft ? pose.leftPawX : pose.rightPawX)
        let y = 157 + (isLeft ? pose.leftPawY : pose.rightPawY)
        let angle = side * (8 + 0.57 * (157 - y))
        let reach = smooth((hypot(x - (92 + side * 17), y - 153) - 12) / 20)
        context.translateBy(x: x, y: y)
        context.rotate(by: .degrees(angle))
        let paw = shape { p in
            p.m(-12, 4)
            p.c(0, -9, -12, -4, -7, -9)
            p.c(12, 4, 8, -9, 12, -5)
            p.c(0, 12, 12, 10, 7, 12)
            p.c(-12, 4, -8, 12, -12, 10)
            p.closeSubpath()
        }
        var silhouette = paw
        if reach > 0 {
            let lift = smooth((137 - y) / 38)
            let root = CGPoint(x: (92 + side * 24 - x) * reach, y: (143 - 13 * lift - y) * reach)
                .applying(CGAffineTransform(rotationAngle: -angle * .pi / 180))
            let arm = shape { p in
                p.m(0, 2)
                p.q(root.x, root.y, root.x * 0.42 + side * 4, root.y * 0.59)
            }
            silhouette = paw.union(arm.strokedPath(StrokeStyle(lineWidth: 15, lineCap: .round)))
        }
        coat(silhouette, in: context, from: -7, to: max(12, silhouette.boundingRect.maxY),
             width: compact ? 4 : 2.7)
        if !compact {
            line(shape { p in
                p.m(-4.3, 6.4); p.q(-4.1, 10.3, -4.9, 8.6)
                p.m(3.8, 6.4); p.q(3.6, 10.3, 4.4, 8.6)
            }, in: context, color: Self.ink.opacity(0.52), width: 1.4)
            let pad = 0.81 * smooth((127 - y) / 10)
            if pad > 0 { context.fill(ellipse(0, 1.5, 8, 5), with: .color(Self.innerEar.opacity(pad))) }
        }
    }

    private func drawHead(in context: GraphicsContext, pose: CatPose, gaze: CGPoint?) {
        drawEar(in: context, pose: pose, side: -1)
        drawEar(in: context, pose: pose, side: 1)

        let puff = pose.puff
        let head = shape { p in
            p.m(92, 48)
            p.c(140, 69, 114, 47, 131, 55)
            p.c(149 + 3 * puff, 87, 144, 75, 146, 82)
            p.q(153 + 7 * puff, 93, 150 + 6 * puff, 90)
            p.q(150 + 5 * puff, 96, 154 + 7 * puff, 95)
            p.c(144 + 3 * puff, 115, 153, 102, 150, 109)
            p.c(92, 132, 132, 128, 110, 132)
            p.c(40 - 3 * puff, 115, 74, 132, 51, 128)
            p.c(34 - 5 * puff, 96, 34, 109, 31, 102)
            p.q(31 - 7 * puff, 93, 30 - 7 * puff, 95)
            p.q(35 - 3 * puff, 87, 34 - 6 * puff, 90)
            p.c(44, 69, 38, 82, 40, 76)
            p.c(92, 48, 52, 55, 70, 47)
            p.closeSubpath()
        }
        coat(head, in: context, from: 62, to: 137)
        drawCrescent(in: context, covered: appearance.outfit == .kufi)

        for side in [-1.0, 1.0] {
            let x = 92 + side * 37
            let blush = 0.45 + pose.blush * 0.28
            if compact {
                context.fill(ellipse(x, 105, 19, 8), with: .color(Self.pink.opacity(blush)))
            } else {
                context.fill(ellipse(x, 105, 22, 11), with: .radialGradient(
                    Gradient(colors: [Self.pink.opacity(blush), Self.pink.opacity(0.3 * blush), .clear]),
                    center: CGPoint(x: x, y: 105), startRadius: 0, endRadius: 11
                ))
            }
            drawEye(in: context, pose: pose, gaze: gaze, side: side)
            if !compact {
                line(shape { p in
                    p.m(92 + side * 40, 105); p.q(92 + side * 63, 101, 92 + side * 53, 101)
                    p.m(92 + side * 41, 110); p.q(92 + side * 62, 113, 92 + side * 54, 110)
                }, in: context, color: Self.ink.opacity(0.69), width: 1.55)
                for spot in [CGPoint(x: 92 + side * 36, y: 106), CGPoint(x: 92 + side * 39, y: 111)] {
                    context.fill(ellipse(spot.x, spot.y, 1.85, 1.85), with: .color(Self.ink.opacity(0.34)))
                }
            }
        }

        drawMouth(in: context, pose: pose)
        if appearance.outfit == .kufi { drawKufi(in: context) }
    }

    private func drawEar(in original: GraphicsContext, pose: CatPose, side: Double) {
        var context = original
        let twitch = side < 0 ? pose.leftTwitch : pose.rightTwitch
        context.translateBy(x: 92 + side * 36, y: 67)
        context.scaleBy(x: -side, y: 1)
        context.rotate(by: .degrees(-pose.earsBack * 53 + pose.earsUp * 10 + twitch))
        let ear = shape { p in
            p.m(-16, 9)
            p.c(-19, -28, -21, -8, -23, -20)
            p.c(-13, -31, -18, -32, -16, -33)
            p.c(20, -11, -2, -28, 14, -20)
            p.q(15, 6, 23, -3)
            p.q(-16, 9, 1, 14)
            p.closeSubpath()
        }
        coat(ear, in: context, from: -31, to: 11)
        let inset = shape { p in
            p.m(-12, 0)
            p.c(-14, -22, -16, -7, -17, -17)
            p.q(11, -9, -2, -19)
            p.q(-12, 0, 2, -5)
            p.closeSubpath()
        }
        context.fill(inset, with: .color(Self.innerEar.opacity(appearance.night ? 0.60 : 1)))
        if !compact {
            line(shape { p in p.m(-10, -16); p.q(4, -10, -4, -15) },
                 in: context, color: Self.white.opacity(0.67), width: 1.45)
        }
    }

    private func drawEye(in original: GraphicsContext, pose: CatPose, gaze: CGPoint?, side: Double) {
        let x = 92 + side * 24.5
        let y = 91.0
        let open = min(1.21, max(0, pose.eyes))
        let expression = pose.smile
        let kitten = appearance.kitten ? 1.13 : 1.0
        let width = (compact ? 23.0 : 22.0) * kitten
        let height = 28 * open * kitten
        var context = original
        context.translateBy(x: x, y: y)
        context.rotate(by: .degrees(side * (5 - 13 * pose.brow)))
        let pupilVisibility = smooth((open - 0.06) / 0.22)

        if pupilVisibility < 1 {
            var lid = context
            lid.opacity = 1 - pupilVisibility
            let span = width * 0.43
            let bend = 6.2 - 17.4 * expression
            line(shape { p in p.m(-span, 2); p.q(span, 2, 0, bend) },
                 in: lid, color: Self.ink, width: compact ? 4.4 : 3.2)
        }
        if pupilVisibility > 0 {
            context.opacity = pupilVisibility
            let eye = ellipse(0, 0, width, max(4, height))
            if appearance.night {
                halo(in: context, at: .zero, radius: 20, opacity: 0.39)
            }
            if compact {
                context.fill(eye, with: .color(Self.gold))
            } else {
                context.fill(eye, with: .linearGradient(
                    Gradient(colors: [Color(red: 0.77, green: 0.40, blue: 0.11), Self.gold, Self.paleGold]),
                    startPoint: CGPoint(x: 0, y: -height * 0.46), endPoint: CGPoint(x: 0, y: height * 0.48)
                ))
            }
            line(eye, in: context, color: Self.ink, width: compact ? 3.1 : 2.5)
            let lookX = min(1, max(-1, gaze.map { Double($0.x) } ?? pose.lookX))
            let lookY = min(1, max(-1, gaze.map { Double($0.y) } ?? pose.lookY))
            let px = lookX * 3.9
            let py = lookY * height * 0.12 - 0.4
            var clipped = context
            clipped.clip(to: eye)
            let dilate = 1 + 0.24 * min(1.2, max(0, pose.pupil))
            clipped.fill(ellipse(px, py, width * 0.63 * dilate, height * 0.80 * min(1.12, dilate)), with: .color(Self.ink))
            clipped.fill(ellipse(px - 3.4, py - height * 0.17, compact ? 5.8 : 6.7, max(2.6, height * 0.22)),
                         with: .color(.white))
            if !compact {
                clipped.fill(ellipse(px + 4.8, py + height * 0.12, 3.4, max(1.6, height * 0.12)),
                             with: .color(Self.white.opacity(0.94)))
            }
        }
    }

    private func drawMouth(in context: GraphicsContext, pose: CatPose) {
        let nose = shape { p in
            p.m(87.1, 103.5)
            p.c(96.9, 103.5, 88.8, 101.5, 95.2, 101.5)
            p.q(92, 109.8, 98, 106.4)
            p.q(87.1, 103.5, 86, 106.4)
            p.closeSubpath()
        }
        context.fill(nose, with: .color(Self.pink))
        line(nose, in: context, color: Self.ink.opacity(0.91), width: compact ? 2.5 : 1.6)

        if pose.mouth > 0.035 {
            let amount = pose.mouth
            let width = 5 + 11 * amount
            let depth = 3.5 + 15 * amount
            let cavity = shape { p in
                p.m(92 - width, 112)
                p.q(92 + width, 112, 92, 108 - 4 * amount + 8 * pose.smile)
                p.c(92 - width, 112, 93 + width, 112 + depth, 91 - width, 112 + depth)
                p.closeSubpath()
            }
            context.fill(cavity, with: .color(Self.ink))
            if pose.tongue > 0.1 {
                var clipped = context
                clipped.clip(to: cavity)
                clipped.fill(ellipse(92, 114 + depth * 0.49, width * 1.46, depth * 0.61),
                             with: .color(Self.pink.opacity(pose.tongue)))
            }
            if pose.fangs > 0.08 {
                for side in [-1.0, 1.0] {
                    context.fill(shape { p in
                        p.m(92 + side * 4, 109); p.l(92 + side * 10, 111)
                        p.q(92 + side * 6.8, 117.5, 92 + side * 8, 118)
                        p.closeSubpath()
                    }, with: .color(Self.white.opacity(pose.fangs)))
                }
            }
        } else {
            line(shape { p in
                p.m(92, 109); p.l(92, 112)
                p.q(83.5, 113, 87, 117 + pose.smile * 2)
                p.m(92, 112)
                p.q(100.5, 113, 97, 117 + pose.smile * 2)
            }, in: context, color: Self.ink, width: compact ? 2.9 : 2.05)
        }
    }

    private func drawCrescent(in context: GraphicsContext, covered: Bool) {
        let y = covered ? 65.0 : 61
        let moon = shape { p in
            p.m(95, y - 7)
            p.c(99, y + 1, 91, y - 2, 93, y + 2)
            p.c(87, y + 5, 97, y + 6, 91, y + 8)
            p.c(95, y - 7, 80.5, y, 85.5, y - 8.5)
            p.closeSubpath()
        }
        context.fill(moon, with: .color(Self.gold))
        if !compact {
            line(moon, in: context, color: Color(red: 0.71, green: 0.43, blue: 0.15), width: 0.85)
            context.fill(ellipse(99.5, y - 4.5, 2.5, 2.5), with: .color(Self.gold))
        }
    }

    private func drawKufi(in context: GraphicsContext) {
        let crown = shape { p in
            p.m(70, 54)
            p.c(73, 36, 70, 47, 71, 39)
            p.c(110, 36, 80, 29, 104, 29)
            p.c(114, 53, 112, 39, 114, 45)
            p.q(70, 54, 91, 60)
            p.closeSubpath()
        }
        context.fill(crown, with: .color(creamWhite))
        line(crown, in: context, color: Self.ink, width: edge * 0.76)
        line(shape { p in p.m(72, 49); p.q(112, 49, 92, 54) },
             in: context, color: Self.gold, width: compact ? 4 : 3.1)
        if !compact {
            line(shape { p in p.m(79, 41); p.q(105, 41, 92, 36) },
                 in: context, color: Self.ink.opacity(0.18), width: 1.1)
        }
    }

    private func drawLantern(in original: GraphicsContext, time: Double, reduced: Bool) {
        var context = original
        context.translateBy(x: 39, y: 139)
        context.rotate(by: .degrees(reduced ? 0 : 5 * sin(time * 2.6)))
        halo(in: context, at: CGPoint(x: 0, y: 14), radius: 32, opacity: 0.63)
        line(ellipse(0, -3, 7, 7), in: context, color: Self.gold, width: 2)
        let lamp = shape { p in
            p.m(0, -1); p.q(10, 10, 6, 2); p.l(7, 24); p.q(-7, 24, 0, 28)
            p.l(-10, 10); p.q(0, -1, -6, 2); p.closeSubpath()
        }
        context.fill(lamp, with: .color(Self.paleGold))
        line(lamp, in: context, color: Self.ink, width: 2.4)
        line(shape { p in
            p.m(-9, 10); p.l(9, 10)
            p.m(-4, 11); p.l(-3, 23); p.m(4, 11); p.l(3, 23)
            p.m(-7, 23); p.l(7, 23)
        }, in: context, color: Self.gold, width: 2.3)
    }

    private func coat(_ path: Path, in context: GraphicsContext, from: Double, to: Double, width: Double? = nil) {
        context.fill(path, with: .color(fur))
        if !compact {
            context.fill(path, with: .linearGradient(
                Gradient(colors: [.white.opacity(appearance.night ? 0 : 0.04), Self.ink.opacity(0.12)]),
                startPoint: CGPoint(x: 0, y: from), endPoint: CGPoint(x: 0, y: to)
            ))
        }
        line(path, in: context, color: Self.ink, width: width ?? edge)
    }
}

func shape(_ build: (inout Path) -> Void) -> Path {
    var path = Path()
    build(&path)
    return path
}

func ellipse(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Path {
    Path(ellipseIn: CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height))
}

func line(_ path: Path, in context: GraphicsContext, color: Color, width: Double) {
    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
}

func halo(in context: GraphicsContext, at center: CGPoint, radius: Double, opacity: Double) {
    context.fill(ellipse(center.x, center.y, radius * 2, radius * 2), with: .radialGradient(
        Gradient(colors: [CatArtwork.gold.opacity(opacity), CatArtwork.gold.opacity(opacity * 0.3), .clear]),
        center: center, startRadius: 0, endRadius: radius
    ))
}

extension Path {
    mutating func m(_ x: Double, _ y: Double) { move(to: CGPoint(x: x, y: y)) }
    mutating func l(_ x: Double, _ y: Double) { addLine(to: CGPoint(x: x, y: y)) }
    mutating func q(_ x: Double, _ y: Double, _ cx: Double, _ cy: Double) {
        addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
    }
    mutating func c(_ x: Double, _ y: Double, _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) {
        addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: ax, y: ay), control2: CGPoint(x: bx, y: by))
    }
}
