// The salah lock: a borderless window on every screen at screen-saver level, on all Spaces and
// beside full-screen apps. There is ALWAYS a way out: the countdown, "I've prayed", the exceptions,
// ⌘⌥⇧L and a 3-second-hold "Emergency unlock" link.
import AppKit
import NurCore
import SwiftUI

// MARK: - Model

@MainActor
final class SalahLockModel: ObservableObject {
    enum Panel: Equatable { case excused, unwell, travelling, busy }

    let target: SalahController.Target
    let title: String
    let arabic: String
    let endsAt: Date
    let city: String
    let qibla: String
    let dots: [PrayerDot]
    let kidsMode: Bool
    let hanafi: Bool
    weak var controller: SalahController?

    @Published var panel: Panel?
    @Published var pin = ""
    @Published var message: String?
    @Published var excusedDays = 7
    @Published var travelDays = 3
    @Published var combine: Bool
    @Published var busyUntil: Date

    init(target: SalahController.Target, title: String, arabic: String, endsAt: Date, city: String, qibla: String,
         dots: [PrayerDot], kidsMode: Bool, hanafi: Bool, snoozeDefault: Date, controller: SalahController) {
        self.target = target; self.title = title; self.arabic = arabic; self.endsAt = endsAt
        self.city = city; self.qibla = qibla; self.dots = dots; self.kidsMode = kidsMode; self.hanafi = hanafi
        self.combine = !hanafi
        self.busyUntil = snoozeDefault
        self.controller = controller
    }

    func open(_ p: Panel) { panel = p; message = nil; pin = "" }

    func confirm() {
        guard let panel, let controller else { return }
        let pinArg = kidsMode ? pin : nil
        let result: (ok: Bool, message: String)
        switch panel {
        case .excused: result = controller.applyException(.excused, days: excusedDays, pin: pinArg)
        case .unwell: result = controller.applyException(.unwell, pin: pinArg)
        case .travelling: result = controller.applyException(.travelling, days: travelDays, combine: combine, pin: pinArg)
        case .busy: result = controller.applyException(.busy, until: busyUntil, pin: pinArg)
        }
        if !result.ok { message = result.message; pin = "" }
    }
}

// MARK: - Windows

private final class SalahLockWindow: NSWindow {
    /// The screen this window must exactly cover. Nothing (SwiftUI sizing included) may change that.
    var pinnedFrame: NSRect = .zero
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        pinnedFrame == .zero ? frameRect : pinnedFrame
    }
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(pinnedFrame == .zero ? frameRect : pinnedFrame, display: flag)
    }
}

@MainActor
final class SalahLockOverlay {
    private var windows: [NSWindow] = []

    func show(model: SalahLockModel) {
        hide(animated: false)
        for (i, screen) in NSScreen.screens.enumerated() {
            let w = SalahLockWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.isReleasedWhenClosed = false
            w.isOpaque = true
            w.backgroundColor = NSColor(srgbRed: 0.043, green: 0.039, blue: 0.059, alpha: 1)
            w.hasShadow = false
            w.isMovable = false
            w.animationBehavior = .none
            // The hosting view must not size the window to SwiftUI's ideal size: that made the lock taller than
            // the screen, pushing the text, buttons and emergency link below the bottom edge.
            let host = NSHostingView(rootView: SalahLockView(model: model, compact: screen.frame.height < 900))
            host.sizingOptions = []
            host.autoresizingMask = [.width, .height]
            w.contentView = host
            w.pinnedFrame = screen.frame
            w.setFrame(screen.frame, display: true)
            w.alphaValue = 0
            if i == 0 { w.makeKeyAndOrderFront(nil) } else { w.orderFrontRegardless() }
            windows.append(w)
        }
        NSApp.activate(ignoringOtherApps: true)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.6
            for w in windows { w.animator().alphaValue = 1 }
        }
    }

    func hide(animated: Bool = true) {
        let old = windows
        windows = []
        guard animated else { old.forEach { $0.orderOut(nil) }; return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.4
            for w in old { w.animator().alphaValue = 0 }
        }, completionHandler: {
            MainActor.assumeIsolated { old.forEach { $0.orderOut(nil) } }
        })
    }
}

// MARK: - Fonts / colours

enum SalahStyle {
    static let background = Color(red: 0.043, green: 0.039, blue: 0.059)   // #0B0A0F
    static let cream = NurTheme.cream
    static let gold = NurTheme.gold

    static func heading(_ size: CGFloat) -> Font {
        NSFont(name: "Baloo 2", size: size) != nil
            ? .custom("Baloo 2", size: size).weight(.bold) : .system(size: size, weight: .bold, design: .rounded)
    }

    static func body(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        NSFont(name: "Nunito", size: size) != nil
            ? .custom("Nunito", size: size).weight(weight) : .system(size: size, weight: weight, design: .rounded)
    }
}

// MARK: - View

struct SalahLockView: View {
    @ObservedObject var model: SalahLockModel
    var compact: Bool

    var body: some View {
        ZStack {
            SalahStyle.background.ignoresSafeArea()
            RadialGradient(colors: [SalahStyle.gold.opacity(0.10), .clear], center: .init(x: 0.5, y: 0.32),
                           startRadius: 10, endRadius: 520)
                .ignoresSafeArea()

            VStack(spacing: compact ? 12 : 18) {
                let catSize: CGFloat = model.panel == nil ? (compact ? 200 : 300) : (compact ? 120 : 200)
                NurCatProvider.shared.view(.prayer, size: catSize)
                    .frame(width: catSize, height: catSize)

                VStack(spacing: 4) {
                    Text("Time for \(model.title)")
                        .font(SalahStyle.heading(compact ? 44 : 60))
                        .foregroundStyle(SalahStyle.cream)
                    Text(model.arabic)
                        .font(.system(size: compact ? 28 : 36, weight: .semibold))
                        .foregroundStyle(SalahStyle.gold)
                        .environment(\.layoutDirection, .rightToLeft)
                }

                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text("\(SalahController.clock(ctx.date)) in \(model.city). Your Mac unlocks in \(SalahText.countdown(from: ctx.date, to: model.endsAt)), or as soon as you tell Nur you've prayed.")
                        .font(SalahStyle.body(compact ? 16 : 19))
                        .foregroundStyle(NurTheme.muted)
                        .multilineTextAlignment(.center)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 620)
                }

                HStack(spacing: 10) {
                    chip {
                        Image(systemName: "location.north.circle.fill").foregroundStyle(SalahStyle.gold)
                        Text(model.qibla)
                    }
                    chip {
                        HStack(spacing: 5) {
                            ForEach(Array(model.dots.enumerated()), id: \.offset) { _, d in dot(d) }
                        }
                        Text("Today \(model.dots.filter { $0 == .prayed }.count)/5")
                    }
                }

                Button(action: { model.controller?.confirmPrayed() }) {
                    Text("I've prayed")
                        .font(SalahStyle.heading(compact ? 20 : 24))
                        .foregroundStyle(NurTheme.ink)
                        .padding(.horizontal, 54)
                        .padding(.vertical, compact ? 12 : 16)
                        .background(Capsule().fill(SalahStyle.gold))
                        .shadow(color: SalahStyle.gold.opacity(0.35), radius: 18)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 4)

                if let panel = model.panel {
                    panelView(panel)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else {
                    Text("Can't pray right now?")
                        .font(SalahStyle.body(15, weight: .semibold))
                        .foregroundStyle(NurTheme.muted)
                        .padding(.top, 4)
                    HStack(spacing: 10) {
                        exceptionButton("Excused (private)", "moon.stars", .excused)
                        exceptionButton("Unwell", "cross.case", .unwell)
                        exceptionButton("Travelling", "airplane", .travelling)
                        exceptionButton("In an exam or meeting", "person.2", .busy)
                    }
                }

                Text("Excused mode is private and never shows in your stats. In Kids mode, exceptions need a parent PIN.")
                    .font(SalahStyle.body(12))
                    .foregroundStyle(NurTheme.muted.opacity(0.7))
                    .padding(.top, 6)
            }
            .padding(24)
            .animation(.easeInOut(duration: 0.25), value: model.panel)

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    EmergencyUnlockLink { model.controller?.emergencyUnlock() }
                }
            }
            .padding(22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: pieces

    private func chip<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 8, content: content)
            .font(SalahStyle.body(14, weight: .semibold))
            .foregroundStyle(SalahStyle.cream)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(NurTheme.card))
            .overlay(Capsule().stroke(NurTheme.line, lineWidth: 1))
    }

    @ViewBuilder private func dot(_ d: PrayerDot) -> some View {
        switch d {
        case .prayed: Circle().fill(SalahStyle.gold).frame(width: 9, height: 9)
        case .current: Circle().stroke(SalahStyle.gold, lineWidth: 2).frame(width: 9, height: 9)
        case .missed: Circle().fill(NurTheme.muted.opacity(0.45)).frame(width: 9, height: 9)
        case .upcoming, .past: Circle().fill(NurTheme.line).frame(width: 9, height: 9)
        }
    }

    private func exceptionButton(_ label: String, _ icon: String, _ p: SalahLockModel.Panel) -> some View {
        Button { model.open(p) } label: {
            Label(label, systemImage: icon)
                .font(SalahStyle.body(14, weight: .semibold))
                .foregroundStyle(SalahStyle.cream)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Capsule().fill(NurTheme.card))
                .overlay(Capsule().stroke(NurTheme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func panelView(_ p: SalahLockModel.Panel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            switch p {
            case .excused:
                Text("Excused").font(SalahStyle.heading(20)).foregroundStyle(SalahStyle.cream)
                Text("Locks pause quietly. Nothing about this is recorded or shown anywhere.")
                    .font(SalahStyle.body(14)).foregroundStyle(NurTheme.muted)
                Stepper("Pause for \(model.excusedDays) day\(model.excusedDays == 1 ? "" : "s")",
                        value: $model.excusedDays, in: 1...15)
                    .foregroundStyle(SalahStyle.cream)
            case .unwell:
                Text("Unwell").font(SalahStyle.heading(20)).foregroundStyle(SalahStyle.cream)
                Text("Locks pause for the rest of today. If you can, pray as you're able: sitting or lying down is fine. Get well soon.")
                    .font(SalahStyle.body(14)).foregroundStyle(NurTheme.muted)
            case .travelling:
                Text("Travelling").font(SalahStyle.heading(20)).foregroundStyle(SalahStyle.cream)
                Text(SalahRules.travelInfo).font(SalahStyle.body(13)).foregroundStyle(NurTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if model.hanafi {
                    Text(SalahRules.hanafiTravelNote).font(SalahStyle.body(13)).foregroundStyle(SalahStyle.gold)
                }
                Toggle("Combine Dhuhr + Asr and Maghrib + Isha", isOn: $model.combine)
                    .foregroundStyle(SalahStyle.cream)
                Stepper("For \(model.travelDays) day\(model.travelDays == 1 ? "" : "s")", value: $model.travelDays, in: 1...30)
                    .foregroundStyle(SalahStyle.cream)
            case .busy:
                Text("In an exam or meeting").font(SalahStyle.heading(20)).foregroundStyle(SalahStyle.cream)
                Text("Nur will lock again at the time you pick, and remind you before the prayer window ends.")
                    .font(SalahStyle.body(14)).foregroundStyle(NurTheme.muted)
                DatePicker("Remind me at", selection: $model.busyUntil,
                           in: Date()...max(Date().addingTimeInterval(60), model.target.windowEnd.addingTimeInterval(-600)),
                           displayedComponents: .hourAndMinute)
                    .foregroundStyle(SalahStyle.cream)
            }
            if model.kidsMode {
                SecureField("Parent PIN", text: $model.pin)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                    .onSubmit { model.confirm() }
            }
            if let msg = model.message {
                Text(msg).font(SalahStyle.body(13, weight: .semibold)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5))
            }
            HStack {
                Button("Back") { model.panel = nil }
                    .buttonStyle(.plain).foregroundStyle(NurTheme.muted)
                Spacer()
                Button { model.confirm() } label: {
                    Text(p == .busy ? "Snooze" : "Confirm")
                        .font(SalahStyle.body(15, weight: .bold))
                        .foregroundStyle(NurTheme.ink)
                        .padding(.horizontal, 22).padding(.vertical, 8)
                        .background(Capsule().fill(SalahStyle.gold))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .frame(width: 560)
        .background(RoundedRectangle(cornerRadius: 18).fill(NurTheme.card))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(NurTheme.line, lineWidth: 1))
    }
}

/// A quiet text link that unlocks after a 3-second hold (fills while held).
struct EmergencyUnlockLink: View {
    var action: () -> Void
    @State private var holding = false
    @State private var progress: CGFloat = 0

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(holding ? "Keep holding…" : "Emergency unlock (hold 3 s · ⌘⌥⇧L)")
                .font(SalahStyle.body(12, weight: .semibold))
                .foregroundStyle(NurTheme.muted.opacity(holding ? 1 : 0.6))
                .underline()
            GeometryReader { g in
                Capsule().fill(NurTheme.line)
                    .overlay(alignment: .leading) {
                        Capsule().fill(SalahStyle.gold).frame(width: g.size.width * progress)
                    }
            }
            .frame(width: 150, height: 3)
            .opacity(holding ? 1 : 0)
        }
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 3, maximumDistance: 40, perform: {
            holding = false
            progress = 0
            action()
        }, onPressingChanged: { pressing in
            holding = pressing
            if pressing {
                withAnimation(.linear(duration: 3)) { progress = 1 }
            } else {
                withAnimation(.easeOut(duration: 0.2)) { progress = 0 }
            }
        })
    }
}
