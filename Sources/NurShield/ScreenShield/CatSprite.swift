// Nur as a little sprite that leaves the island to block things: sitting, walking, hopping, tugging the blind's
// cord, waving and curling up on a hidden video. Drawn with SwiftUI paths (the island cat in NurCat cannot walk),
// in the same look: cream fur, ink outline, amber eyes, gold crescent, gold tail tip.
import AppKit
import NurCore
import SwiftUI

enum SpriteCatPose: Equatable {
    case sit, walk, hop, tug, wave, curl

    /// The size Nur is drawn at for this pose. The feet are the bottom centre of this box.
    var size: CGSize {
        switch self {
        case .sit, .tug, .wave: return CGSize(width: 96, height: 106)
        case .walk, .hop: return CGSize(width: 120, height: 86)
        case .curl: return CGSize(width: 132, height: 110)
        }
    }

    /// The artwork's own coordinate box (the SVG viewBox of the design).
    fileprivate var viewBox: CGRect {
        switch self {
        case .sit, .tug, .wave: return CGRect(x: 0, y: 0, width: 120, height: 132)
        case .walk, .hop: return CGRect(x: 0, y: 0, width: 140, height: 100)
        case .curl: return CGRect(x: 0, y: -10, width: 180, height: 150)
        }
    }
}

/// Draws one pose of Nur. `facingRight` mirrors the side-on poses (they face left as drawn).
struct SpriteCatView: View {
    var pose: SpriteCatPose
    var facingRight = false
    var fur: Color = NurTheme.cream
    /// When the pose began, so loops (legs, wave) start from their first frame.
    var since = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 40, paused: false)) { tl in
            let t = reduceMotion ? 0 : tl.date.timeIntervalSince(since)
            let blinkT = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let box = pose.viewBox
                let s = min(size.width / box.width, size.height / box.height)
                var c = ctx
                c.translateBy(x: (size.width - box.width * s) / 2, y: size.height - box.height * s)
                if facingRight && (pose == .walk || pose == .hop) {
                    c.translateBy(x: box.width * s, y: 0)
                    c.scaleBy(x: -1, y: 1)
                }
                c.scaleBy(x: s, y: s)
                c.translateBy(x: -box.minX, y: -box.minY)
                let ink = CatInk(fur: fur)
                switch pose {
                case .sit, .tug, .wave: drawSitting(c, ink, t: t, blink: blinkT)
                case .walk, .hop: drawWalking(c, ink, t: t, blink: blinkT, hop: pose == .hop)
                case .curl: drawCurled(c, ink, t: t)
                }
            }
        }
        .frame(width: pose.size.width, height: pose.size.height)
        .accessibilityHidden(true)
    }

    // MARK: Sitting (sit, tug, wave)

    private func drawSitting(_ c: GraphicsContext, _ k: CatInk, t: Double, blink: Double) {
        // Tail, swaying from its base.
        let sway = -9 * (0.5 - 0.5 * cos(2 * .pi * t / 2.6))
        var tc = c
        tc.rotate(around: CGPoint(x: 88, y: 118), degrees: sway)
        let tail = Path { p in p.move(to: pt(88, 118)); p.addQuadCurve(to: pt(112, 80), control: pt(116, 112)); p.addQuadCurve(to: pt(100, 62), control: pt(110, 66)) }
        tc.stroke(tail, with: .color(k.ink), style: .init(lineWidth: 11, lineCap: .round))
        tc.stroke(tail, with: .color(k.fur), style: .init(lineWidth: 6, lineCap: .round))
        let tip = Path { p in p.move(to: pt(110.5, 71)); p.addQuadCurve(to: pt(100, 62), control: pt(108, 64)) }
        tc.stroke(tip, with: .color(k.gold), style: .init(lineWidth: 6, lineCap: .round))

        // Body, chest, paws.
        let body = Path { p in
            p.move(to: pt(32, 128)); p.addQuadCurve(to: pt(44, 86), control: pt(26, 98))
            p.addLine(to: pt(76, 86)); p.addQuadCurve(to: pt(88, 128), control: pt(94, 98)); p.closeSubpath()
        }
        k.fillStroke(c, body, 3.5)
        c.fill(ellipse(60, 108, 12, 14), with: .color(.white.opacity(0.35)))
        k.fillStroke(c, ellipse(48, 126, 10, 6.5), 3)
        if pose == .sit { k.fillStroke(c, ellipse(72, 126, 10, 6.5), 3) }

        // Ears and head.
        k.fillStroke(c, poly([(22, 50), (26, 10), (52, 30)]), 3.5)
        k.fillStroke(c, poly([(98, 50), (94, 10), (68, 30)]), 3.5)
        c.fill(poly([(30, 36), (31, 20), (44, 31)]), with: .color(k.pink))
        c.fill(poly([(90, 36), (89, 20), (76, 31)]), with: .color(k.pink))
        k.fillStroke(c, ellipse(60, 58, 40, 33), 3.5)
        c.fill(crescent(center: pt(59.5, 36), r: 6.5, cut: pt(62.6, 34.6), cutR: 5.4), with: .color(k.gold))
        c.fill(ellipse(68.5, 32.5, 1.3, 1.3), with: .color(k.gold))

        // Face.
        switch pose {
        case .wave:
            for x in [36.0, 68.0] {
                let arc = Path { p in p.move(to: pt(x, 60)); p.addQuadCurve(to: pt(x + 16, 60), control: pt(x + 8, 53)) }
                c.stroke(arc, with: .color(k.ink), style: .init(lineWidth: 3, lineCap: .round))
            }
        case .tug:
            for x in [36.0, 68.0] {
                let arc = Path { p in p.move(to: pt(x, 58)); p.addQuadCurve(to: pt(x + 16, 58), control: pt(x + 8, 52)) }
                c.stroke(arc, with: .color(k.ink), style: .init(lineWidth: 3, lineCap: .round))
            }
        default:
            let squash = blinkScale(blink)
            for x in [44.0, 76.0] { drawEye(c, k, x: x, y: 60, r: 10.5, squash: squash) }
        }
        c.fill(ellipse(31, 70, 5, 3), with: .color(k.pink.opacity(0.6)))
        c.fill(ellipse(89, 70, 5, 3), with: .color(k.pink.opacity(0.6)))
        let nose = poly([(56.5, 70), (63.5, 70), (60, 73.6)])
        c.fill(nose, with: .color(k.nose))
        c.stroke(nose, with: .color(k.ink), style: .init(lineWidth: 1.2, lineJoin: .round))
        let mouth = Path { p in
            p.move(to: pt(60, 73.6)); p.addQuadCurve(to: pt(53.5, 75.6), control: pt(57.5, 77.6))
            p.move(to: pt(60, 73.6)); p.addQuadCurve(to: pt(66.5, 75.6), control: pt(62.5, 77.6))
        }
        c.stroke(mouth, with: .color(k.ink), style: .init(lineWidth: 2, lineCap: .round))
        let whiskers = Path { p in
            p.move(to: pt(21, 66)); p.addLine(to: pt(9, 64)); p.move(to: pt(21, 70)); p.addLine(to: pt(9, 72))
            p.move(to: pt(99, 66)); p.addLine(to: pt(111, 64)); p.move(to: pt(99, 70)); p.addLine(to: pt(111, 72))
        }
        c.stroke(whiskers, with: .color(k.ink), style: .init(lineWidth: 1.4, lineCap: .round))

        // The raised paw.
        if pose == .wave || pose == .tug {
            var pc = c
            if pose == .wave {
                pc.rotate(around: CGPoint(x: 80, y: 102), degrees: 2 + 16 * sin(2 * .pi * t / 0.9))
            } else {
                pc.translateBy(x: 0, y: 3 * (0.5 - 0.5 * cos(2 * .pi * t / 0.55)))
            }
            let arm = Path { p in
                p.move(to: pt(80, 102))
                if pose == .wave { p.addQuadCurve(to: pt(98, 74), control: pt(96, 90)) }
                else { p.addQuadCurve(to: pt(92, 56), control: pt(94, 80)) }
            }
            pc.stroke(arm, with: .color(k.ink), style: .init(lineWidth: 15, lineCap: .round))
            pc.stroke(arm, with: .color(k.fur), style: .init(lineWidth: 9.5, lineCap: .round))
        }
    }

    // MARK: Walking (walk, hop)

    private func drawWalking(_ c: GraphicsContext, _ k: CatInk, t: Double, blink: Double, hop: Bool) {
        var b = c
        if !hop { b.translateBy(x: 0, y: -2.5 * (0.5 - 0.5 * cos(2 * .pi * t / 0.34))) }
        else { b.rotate(around: CGPoint(x: 70, y: 60), degrees: 6) }

        let tail = Path { p in
            p.move(to: pt(108, 56))
            if hop { p.addQuadCurve(to: pt(138, 30), control: pt(136, 56)) } else { p.addQuadCurve(to: pt(130, 22), control: pt(132, 50)) }
        }
        b.stroke(tail, with: .color(k.ink), style: .init(lineWidth: 10, lineCap: .round))
        b.stroke(tail, with: .color(k.fur), style: .init(lineWidth: 6, lineCap: .round))
        let tip = Path { p in
            if hop { p.move(to: pt(138.6, 40)); p.addQuadCurve(to: pt(138, 30), control: pt(139, 34)) }
            else { p.move(to: pt(131.5, 32)); p.addQuadCurve(to: pt(130, 22), control: pt(131.5, 26)) }
        }
        b.stroke(tip, with: .color(k.gold), style: .init(lineWidth: 6, lineCap: .round))

        let swing = hop ? 0 : 24 * sin(2 * .pi * t / 0.68)
        func leg(_ x: Double, _ y: Double, _ w: Double, _ angle: Double, _ fill: Color) {
            var lc = b
            lc.rotate(around: CGPoint(x: x + w / 2, y: y + 2), degrees: angle)
            let r = Path(roundedRect: CGRect(x: x, y: y, width: w, height: 28), cornerRadius: w / 2)
            lc.fill(r, with: .color(fill))
            lc.stroke(r, with: .color(k.ink), lineWidth: 3)
        }
        // Far legs, body, near legs.
        leg(46, 62, 11, hop ? 38 : -swing, k.furShade)
        leg(100, 62, 11, hop ? -48 : swing, k.furShade)
        k.fillStroke(b, ellipse(82, 58, 36, hop ? 17 : 19), 3.5)
        leg(56, 64, 12, hop ? 42 : swing, k.fur)
        leg(92, 64, 12, hop ? -52 : -swing, k.fur)

        k.fillStroke(b, poly([(18, 34), (16, 6), (38, 22)]), 3.5)
        k.fillStroke(b, poly([(46, 24), (56, 4), (64, 28)]), 3.5)
        b.fill(poly([(21, 26), (20, 13), (31, 21)]), with: .color(k.pink))
        b.fill(poly([(50, 22), (55, 12), (59, 24)]), with: .color(k.pink))
        k.fillStroke(b, ellipse(40, 42, 27, 24), 3.5)
        b.fill(crescent(center: pt(41, 24.5), r: 5, cut: pt(43.4, 23.4), cutR: 4.2), with: .color(k.gold))

        let squash = blinkScale(blink)
        for x in [28.0, 50.0] { drawEye(b, k, x: x, y: 44, r: 7, squash: squash) }
        let nose = poly([(35, 53), (41, 53), (38, 56)])
        b.fill(nose, with: .color(k.nose))
        let mouth = Path { p in
            p.move(to: pt(38, 56)); p.addQuadCurve(to: pt(33, 57.5), control: pt(36, 59))
            p.move(to: pt(38, 56)); p.addQuadCurve(to: pt(43, 57.5), control: pt(40, 59))
        }
        b.stroke(mouth, with: .color(k.ink), style: .init(lineWidth: 1.6, lineCap: .round))
        let whiskers = Path { p in p.move(to: pt(15, 51)); p.addLine(to: pt(3, 49)); p.move(to: pt(15, 55)); p.addLine(to: pt(3, 57)) }
        b.stroke(whiskers, with: .color(k.ink), style: .init(lineWidth: 1.3, lineCap: .round))
    }

    // MARK: Curled up (on a hidden video)

    private func drawCurled(_ c: GraphicsContext, _ k: CatInk, t: Double) {
        var tc = c
        tc.rotate(around: CGPoint(x: 150, y: 72), degrees: 7 * (0.5 - 0.5 * cos(2 * .pi * t / 3)))
        let tail = Path { p in
            p.move(to: pt(150, 72)); p.addQuadCurve(to: pt(170, 108), control: pt(172, 78))
            p.addQuadCurve(to: pt(176, 136), control: pt(169, 124))
        }
        tc.stroke(tail, with: .color(k.ink), style: .init(lineWidth: 10, lineCap: .round))
        tc.stroke(tail, with: .color(k.fur), style: .init(lineWidth: 6, lineCap: .round))
        let tip = Path { p in p.move(to: pt(170, 124)); p.addQuadCurve(to: pt(176, 136), control: pt(170, 131)) }
        tc.stroke(tip, with: .color(k.gold), style: .init(lineWidth: 6, lineCap: .round))

        // Breathing.
        let breathe = 1 + 0.025 * sin(2 * .pi * t / 2.8)
        k.fillStroke(c, ellipse(100, 70, 58, 24 * breathe), 3.5)
        k.fillStroke(c, ellipse(46, 90, 12, 6.5), 3)
        k.fillStroke(c, ellipse(70, 92, 12, 6.5), 3)
        k.fillStroke(c, poly([(20, 40), (22, 4), (44, 22)]), 3.5)
        k.fillStroke(c, poly([(78, 40), (74, 4), (52, 22)]), 3.5)
        c.fill(poly([(26, 30), (27, 14), (37, 23)]), with: .color(k.pink))
        c.fill(poly([(72, 30), (70, 14), (60, 23)]), with: .color(k.pink))
        k.fillStroke(c, ellipse(48, 52, 34, 28), 3.5)
        c.fill(crescent(center: pt(47.5, 31), r: 5.5, cut: pt(50.3, 29.8), cutR: 4.6), with: .color(k.gold))
        let eyes = Path { p in
            p.move(to: pt(30, 56)); p.addQuadCurve(to: pt(42, 56), control: pt(36, 61))
            p.move(to: pt(54, 56)); p.addQuadCurve(to: pt(66, 56), control: pt(60, 61))
        }
        c.stroke(eyes, with: .color(k.ink), style: .init(lineWidth: 2.8, lineCap: .round))
        c.fill(ellipse(27, 64, 4.5, 2.8), with: .color(k.pink.opacity(0.6)))
        c.fill(ellipse(69, 64, 4.5, 2.8), with: .color(k.pink.opacity(0.6)))
        c.fill(poly([(45, 64), (51, 64), (48, 67)]), with: .color(k.nose))

        // A sleepy "z" drifting up.
        let zt = (t.truncatingRemainder(dividingBy: 2.4)) / 2.4
        var zc = c
        zc.opacity = zt < 0.3 ? zt / 0.3 : 1 - (zt - 0.3) / 0.7
        zc.draw(Text("z").font(.system(size: 16, weight: .heavy, design: .rounded)).foregroundStyle(k.gold),
                at: CGPoint(x: 88 + 8 * zt, y: 16 - 16 * zt))
    }

    // MARK: Pieces

    private func drawEye(_ c: GraphicsContext, _ k: CatInk, x: Double, y: Double, r: Double, squash: Double) {
        var e = c
        e.translateBy(x: x, y: y)
        e.scaleBy(x: 1, y: squash)
        e.translateBy(x: -x, y: -y)
        let s = r / 10.5
        e.fill(ellipse(x, y, r, r), with: .color(k.ink))
        e.fill(ellipse(x, y, 8.5 * s, 8.5 * s), with: .color(k.amber))
        e.fill(ellipse(x, y + 1 * s, 5.5 * s, 5.5 * s), with: .color(k.ink))
        if squash > 0.5 {
            e.fill(ellipse(x - 3 * s, y - 3.5 * s, 2.8 * s, 2.8 * s), with: .color(.white))
            e.fill(ellipse(x + 3 * s, y + 4 * s, 1.2 * s, 1.2 * s), with: .color(.white))
        }
    }

    /// 1 most of the time; a quick blink every 4.2 s.
    private func blinkScale(_ t: Double) -> Double {
        let p = t.truncatingRemainder(dividingBy: 4.2) / 4.2
        guard p > 0.93 else { return 1 }
        let q = (p - 0.93) / 0.07
        return 1 - 0.88 * sin(.pi * q)
    }
}

/// Colours for one drawing.
private struct CatInk {
    let fur: Color
    let furShade: Color
    let ink = Color(red: 0.165, green: 0.137, blue: 0.125)
    let gold = NurTheme.gold
    let pink = Color(red: 0.922, green: 0.702, blue: 0.690)
    let nose = Color(red: 0.898, green: 0.549, blue: 0.541)
    let amber = Color(red: 0.914, green: 0.643, blue: 0.145)

    init(fur: Color) {
        self.fur = fur
        let ns = NSColor(fur).usingColorSpace(.sRGB) ?? .white
        self.furShade = Color(ns.blended(withFraction: 0.08, of: .black) ?? ns)
    }

    func fillStroke(_ c: GraphicsContext, _ p: Path, _ width: CGFloat) {
        c.fill(p, with: .color(fur))
        c.stroke(p, with: .color(ink), style: .init(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

private extension GraphicsContext {
    mutating func rotate(around p: CGPoint, degrees: Double) {
        translateBy(x: p.x, y: p.y)
        rotate(by: .degrees(degrees))
        translateBy(x: -p.x, y: -p.y)
    }
}

private func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
private func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) -> Path {
    Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
}
private func poly(_ pts: [(Double, Double)]) -> Path {
    Path { p in
        p.move(to: pt(pts[0].0, pts[0].1))
        for q in pts.dropFirst() { p.addLine(to: pt(q.0, q.1)) }
        p.closeSubpath()
    }
}
private func crescent(center: CGPoint, r: Double, cut: CGPoint, cutR: Double) -> Path {
    let outer = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
    let inner = Path(ellipseIn: CGRect(x: cut.x - cutR, y: cut.y - cutR, width: cutR * 2, height: cutR * 2))
    return outer.subtracting(inner)
}

extension Color {
    /// "#F7F0E3" → Color; nil for anything else.
    init?(nurHex: String) {
        var s = nurHex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

@MainActor
extension NurBus {
    /// Nur's fur colour from the appearance settings.
    var spriteFur: Color { Color(nurHex: appearance.fur) ?? NurTheme.cream }
}
